import asyncio
import json
import logging
import os
import time
import uuid
from pathlib import Path
from typing import Any, Optional

from fastapi import WebSocket

from . import config, db

logger = logging.getLogger("trading_dashboard.bridge")


class MT5BridgeClient:
    """Async manager for one MT5 FILE_COMMON trading_bridge workspace."""

    def __init__(self, ws_cfg: Optional[config.WorkspaceConfig] = None) -> None:
        self.ws_cfg = ws_cfg or config.WORKSPACES[0]
        self.latest_state: dict[str, Any] = {}
        self.latest_heartbeats: list[dict[str, Any]] = []
        self._last_history_mtime: float = 0.0
        self._last_prune_ts: float = 0.0
        self._ws_clients: set[WebSocket] = set()
        self._task: asyncio.Task | None = None
        # Telemetry pipeline health metrics
        self.events_ingested_total: int = 0
        self.event_parse_errors: int = 0
        self.state_read_errors: int = 0
        self.last_event_ingested_ts: int = 0
        self.last_history_sync_ts: int = 0

    @property
    def bridge_dir(self) -> Path:
        return self.ws_cfg.bridge_dir

    @property
    def mt5_logs_dir(self) -> Path:
        return self.ws_cfg.mt5_logs_dir

    @property
    def mql5_logs_dir(self) -> Path:
        return self.ws_cfg.mql5_logs_dir

    def ensure_dirs(self) -> None:
        for sub in ("commands", "acks", "events", "heartbeats"):
            try:
                (self.bridge_dir / sub).mkdir(parents=True, exist_ok=True)
            except Exception as exc:
                logger.warning("[%s] Could not ensure bridge subdir %s: %s", self.ws_cfg.id, sub, exc)

    def _read_json_safe(self, path: Path) -> Any:
        try:
            if not path.exists():
                return None
            raw = path.read_text(encoding="utf-8", errors="ignore").strip()
            if not raw:
                return None
            return json.loads(raw)
        except Exception as exc:
            self.state_read_errors += 1
            logger.debug("[%s] Transient JSON read error on %s: %s", self.ws_cfg.id, path.name, exc)
            return None

    def read_state_now(self) -> dict[str, Any]:
        data = self._read_json_safe(self.bridge_dir / "state.json")
        if isinstance(data, dict):
            self.latest_state = data
        now = int(time.time())
        ts_ep = int(self.latest_state.get("ts_epoch") or 0)
        age = (now - ts_ep) if ts_ep > 0 else 999999
        online = age <= 15
        hbs = self.read_heartbeats_now()
        raw_positions = self.latest_state.get("positions") or []
        quotes = self.latest_state.get("quotes") or []
        account = self.latest_state.get("account") or {}
        try:
            with db.use_db(self.ws_cfg.db_path, self.ws_cfg.id):
                enriched_positions, portfolio_risk = db.enrich_live_positions(
                    raw_positions, hbs, quotes, account
                )
        except Exception as exc:
            logger.debug("[%s] Position enrichment skipped: %s", self.ws_cfg.id, exc)
            enriched_positions = raw_positions
            portfolio_risk = {}
        return {
            **self.latest_state,
            "positions": enriched_positions,
            "portfolio_risk": portfolio_risk,
            "workspace": self.ws_cfg.id,
            "workspace_label": self.ws_cfg.label,
            "bridge_online": online,
            "bridge_age_sec": age if ts_ep > 0 else None,
            "heartbeats": hbs,
        }

    def read_heartbeats_now(self) -> list[dict[str, Any]]:
        hb_dir = self.bridge_dir / "heartbeats"
        out: list[dict[str, Any]] = []
        now = int(time.time())
        if hb_dir.exists():
            for p in sorted(hb_dir.glob("hb_*.json")):
                d = self._read_json_safe(p)
                if isinstance(d, dict):
                    ep = int(d.get("ts_epoch") or 0)
                    age = max(0, now - ep) if ep > 0 else 999999
                    d["age_sec"] = age
                    d["online"] = age <= 60
                    out.append(d)
        self.latest_heartbeats = out
        return out

    def sync_history_if_updated(self) -> None:
        hpath = self.bridge_dir / "history.json"
        if not hpath.exists():
            return
        try:
            mtime = hpath.stat().st_mtime
            if mtime <= self._last_history_mtime:
                return
            data = self._read_json_safe(hpath)
            if isinstance(data, dict) and isinstance(data.get("trades"), list):
                with db.use_db(self.ws_cfg.db_path):
                    n = db.upsert_history_trades(data["trades"])
                self._last_history_mtime = mtime
                self.last_history_sync_ts = int(time.time())
                logger.info("[%s] Synced %d closed trades from history.json", self.ws_cfg.id, n)
        except Exception as exc:
            logger.warning("[%s] Failed syncing history.json: %s", self.ws_cfg.id, exc)

    def tail_event_logs(self) -> int:
        ev_dir = self.bridge_dir / "events"
        if not ev_dir.exists():
            return 0
        ingested = 0
        with db.use_db(self.ws_cfg.db_path):
            for p in sorted(ev_dir.glob("events_*.jsonl"))[-14:]:
                try:
                    size = p.stat().st_size
                    offset = db.get_file_offset(p.name)
                    if size < offset:
                        offset = 0
                    if size == offset:
                        continue
                    with p.open("rb") as fh:
                        fh.seek(offset)
                        chunk = fh.read()
                    last_nl = chunk.rfind(b"\n")
                    if last_nl < 0:
                        continue
                    complete = chunk[: last_nl + 1]
                    actual_offset = offset + len(complete)
                    for raw_line in complete.splitlines():
                        line = raw_line.decode("utf-8", errors="ignore").strip()
                        if not line:
                            continue
                        try:
                            rec = json.loads(line)
                            if isinstance(rec, dict):
                                db.ingest_event_record(rec)
                                ingested += 1
                                self.events_ingested_total += 1
                                self.last_event_ingested_ts = int(time.time())
                        except Exception as exc:
                            self.event_parse_errors += 1
                            logger.warning("[%s] Malformed JSONL event in %s: %s | line=%s", self.ws_cfg.id, p.name, exc, line[:160])
                            continue
                    db.set_file_offset(p.name, actual_offset)
                except Exception as exc:
                    logger.warning("[%s] Error tailing event log %s: %s", self.ws_cfg.id, p.name, exc)
                    continue
        return ingested

    def _mt5_log_dir_for(self, source: str) -> Path:
        return self.mql5_logs_dir if source == "experts" else self.mt5_logs_dir

    def _decode_mt5_log(self, raw: bytes) -> str:
        """MT5 under Wine writes UTF-16LE (with or without BOM) or UTF-8 logs."""
        if raw.startswith((b"\xff\xfe", b"\xfe\xff")) or (len(raw) >= 4 and raw[1:2] == b"\x00"):
            try:
                return raw.decode("utf-16-le", errors="ignore").lstrip("\ufeff")
            except Exception:
                pass
        return raw.decode("utf-8", errors="ignore").lstrip("\ufeff")

    def read_mt5_logs(
        self,
        source: str = "experts",
        filename: str | None = None,
        lines: int = 200,
        search: str | None = None,
    ) -> dict[str, Any]:
        log_dir = self._mt5_log_dir_for(source)
        if not log_dir.exists():
            return {"source": source, "dir_exists": False, "files": [], "selected": None, "lines": []}

        log_files = sorted(
            [p for p in log_dir.glob("*.log") if p.is_file()],
            key=lambda p: p.stat().st_mtime,
            reverse=True,
        )[:30]
        file_list = [
            {"name": p.name, "size_kb": round(p.stat().st_size / 1024.0, 1)}
            for p in log_files
        ]
        if not log_files:
            return {"source": source, "dir_exists": True, "files": [], "selected": None, "lines": []}

        target = log_files[0]
        if filename:
            safe_name = Path(filename).name
            if safe_name.endswith(".log"):
                candidate = log_dir / safe_name
                if candidate.exists() and candidate.is_file():
                    target = candidate

        try:
            max_bytes = 512 * 1024
            size = target.stat().st_size
            with target.open("rb") as fh:
                if size > max_bytes:
                    fh.seek(size - max_bytes)
                    # Align UTF-16LE 2-byte boundary
                    if (size - max_bytes) % 2 == 1:
                        fh.read(1)
                raw = fh.read()
            text = self._decode_mt5_log(raw)
            all_lines = [ln.rstrip("\r") for ln in text.splitlines() if ln.strip()]
            if search:
                q = search.lower()
                all_lines = [ln for ln in all_lines if q in ln.lower()]
            tail = all_lines[-max(10, min(lines, 1000)) :]
            tail.reverse()  # newest first for quick triage
            return {
                "source": source,
                "dir_exists": True,
                "files": file_list,
                "selected": target.name,
                "total_matched": len(all_lines),
                "lines": tail,
            }
        except Exception as exc:
            logger.warning("Failed reading MT5 log %s: %s", target, exc)
            return {
                "source": source,
                "dir_exists": True,
                "files": file_list,
                "selected": target.name,
                "lines": [f"Error reading log: {exc}"],
            }

    def get_telemetry_health(self) -> dict[str, Any]:
        state = self.read_state_now()
        ev_dir = self.bridge_dir / "events"
        ev_files = sorted(ev_dir.glob("events_*.jsonl")) if ev_dir.exists() else []
        total_ev_kb = round(sum(p.stat().st_size for p in ev_files) / 1024.0, 1) if ev_files else 0.0
        with db.use_db(self.ws_cfg.db_path):
            db_stats = db.get_db_stats()
        return {
            "workspace": self.ws_cfg.id,
            "workspace_label": self.ws_cfg.label,
            "bridge_online": state.get("bridge_online", False),
            "bridge_age_sec": state.get("bridge_age_sec"),
            "bridge_version": state.get("bridge_version", "unknown"),
            "heartbeats_online": sum(1 for h in state.get("heartbeats") or [] if h.get("online")),
            "heartbeats_total": len(state.get("heartbeats") or []),
            "event_files_count": len(ev_files),
            "event_files_size_kb": total_ev_kb,
            "events_ingested_since_boot": self.events_ingested_total,
            "event_parse_errors": self.event_parse_errors,
            "state_read_errors": self.state_read_errors,
            "last_event_ingested_ts": self.last_event_ingested_ts,
            "last_history_sync_ts": self.last_history_sync_ts,
            "mt5_logs_available": self.mt5_logs_dir.exists(),
            "mql5_logs_available": self.mql5_logs_dir.exists(),
            "db": db_stats,
        }

    async def send_command(self, action: str, params: dict[str, Any], timeout_sec: float = 8.0) -> dict[str, Any]:
        self.ensure_dirs()
        cmd_id = uuid.uuid4().hex[:14]
        lines = [f"cmd_id={cmd_id}", f"action={action}"]
        for k, v in params.items():
            if v is None:
                continue
            sv = str(v).replace("\r", " ").replace("\n", " ")
            lines.append(f"{k}={sv}")

        cmd_dir = self.bridge_dir / "commands"
        ack_path = self.bridge_dir / "acks" / f"ack_{cmd_id}.json"
        tmp_path = cmd_dir / f"cmd_{cmd_id}.tmp"
        dst_path = cmd_dir / f"cmd_{cmd_id}.txt"

        payload = "\n".join(lines) + "\n"
        tmp_path.write_text(payload, encoding="utf-8")
        os.replace(tmp_path, dst_path)

        deadline = time.monotonic() + timeout_sec
        while time.monotonic() < deadline:
            if ack_path.exists():
                ack = self._read_json_safe(ack_path)
                try:
                    ack_path.unlink(missing_ok=True)
                except Exception:
                    pass
                if isinstance(ack, dict):
                    return ack
            await asyncio.sleep(0.15)

        try:
            dst_path.unlink(missing_ok=True)
        except Exception:
            pass
        logger.warning("Command %s (%s) timed out waiting for Dashboard_Bridge_EA", action, cmd_id)
        return {
            "cmd_id": cmd_id,
            "ok": False,
            "action": action,
            "message": "Timed out waiting for MT5 Dashboard_Bridge_EA. Ensure Dashboard_Bridge_EA is attached to a chart with Algo Trading ON.",
        }

    def register_ws(self, ws: WebSocket) -> None:
        self._ws_clients.add(ws)

    def unregister_ws(self, ws: WebSocket) -> None:
        self._ws_clients.discard(ws)

    async def broadcast_state(self, state_payload: dict[str, Any]) -> None:
        if not self._ws_clients:
            return
        msg = json.dumps({"type": "state", "data": state_payload})
        dead = []
        for ws in list(self._ws_clients):
            try:
                await ws.send_text(msg)
            except Exception:
                dead.append(ws)
        for ws in dead:
            self._ws_clients.discard(ws)

    async def _poll_loop(self) -> None:
        self.ensure_dirs()
        while True:
            try:
                state = self.read_state_now()
                self.sync_history_if_updated()
                self.tail_event_logs()

                with db.use_db(self.ws_cfg.db_path):
                    acc = state.get("account")
                    if state.get("bridge_online") and isinstance(acc, dict) and acc.get("balance", 0) > 0:
                        db.record_equity_snapshot(
                            int(state.get("ts_epoch") or time.time()),
                            str(state.get("ts_utc") or ""),
                            float(acc.get("balance") or 0.0),
                            float(acc.get("equity") or 0.0),
                            float(acc.get("profit") or 0.0),
                            len(state.get("positions") or []),
                        )

                    now = time.time()
                    if now - self._last_prune_ts >= 21600:  # Every 6 hours
                        self._last_prune_ts = now
                        db.prune_old_records()

                await self.broadcast_state(state)
            except Exception as exc:
                logger.exception("[%s] Unhandled error in MT5BridgeClient poll loop: %s", self.ws_cfg.id, exc)
            await asyncio.sleep(1.0)

    def start(self) -> None:
        if self._task is None or self._task.done():
            self._task = asyncio.create_task(self._poll_loop())

    async def stop(self) -> None:
        if self._task:
            self._task.cancel()
            try:
                await self._task
            except (asyncio.CancelledError, Exception):
                pass
            self._task = None


class MT5BridgeManager:
    """Manages one MT5BridgeClient per configured portfolio workspace."""

    def __init__(self, workspaces: Optional[list[config.WorkspaceConfig]] = None) -> None:
        cfgs = workspaces or config.WORKSPACES
        self._clients: dict[str, MT5BridgeClient] = {w.id: MT5BridgeClient(w) for w in cfgs}
        self.default_id: str = cfgs[0].id

    def get(self, workspace_id: Optional[str] = None) -> MT5BridgeClient:
        key = workspace_id or self.default_id
        if key not in self._clients:
            raise KeyError(f"Unknown workspace: {key}")
        return self._clients[key]

    def start(self) -> None:
        for client in self._clients.values():
            client.start()

    async def stop(self) -> None:
        for client in self._clients.values():
            await client.stop()


bridge_manager = MT5BridgeManager()
bridge = bridge_manager.get()
