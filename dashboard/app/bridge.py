import asyncio
import json
import os
import time
import uuid
from pathlib import Path
from typing import Any

from fastapi import WebSocket

from . import config, db


class MT5BridgeClient:
    """Async manager for FILE_COMMON trading_bridge state, history, events & commands."""

    def __init__(self) -> None:
        self.latest_state: dict[str, Any] = {}
        self.latest_heartbeats: list[dict[str, Any]] = []
        self._last_history_mtime: float = 0.0
        self._ws_clients: set[WebSocket] = set()
        self._task: asyncio.Task | None = None

    def ensure_dirs(self) -> None:
        for sub in ("commands", "acks", "events", "heartbeats"):
            try:
                (config.BRIDGE_DIR / sub).mkdir(parents=True, exist_ok=True)
            except Exception:
                pass

    def _read_json_safe(self, path: Path) -> Any:
        try:
            if not path.exists():
                return None
            raw = path.read_text(encoding="utf-8", errors="ignore").strip()
            if not raw:
                return None
            return json.loads(raw)
        except Exception:
            return None

    def read_state_now(self) -> dict[str, Any]:
        data = self._read_json_safe(config.BRIDGE_DIR / "state.json")
        if isinstance(data, dict):
            self.latest_state = data
        now = int(time.time())
        ts_ep = int(self.latest_state.get("ts_epoch") or 0)
        age = (now - ts_ep) if ts_ep > 0 else 999999
        online = age <= 15
        return {
            **self.latest_state,
            "bridge_online": online,
            "bridge_age_sec": age if ts_ep > 0 else None,
            "heartbeats": self.read_heartbeats_now(),
        }

    def read_heartbeats_now(self) -> list[dict[str, Any]]:
        hb_dir = config.BRIDGE_DIR / "heartbeats"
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
        hpath = config.BRIDGE_DIR / "history.json"
        if not hpath.exists():
            return
        try:
            mtime = hpath.stat().st_mtime
            if mtime <= self._last_history_mtime:
                return
            data = self._read_json_safe(hpath)
            if isinstance(data, dict) and isinstance(data.get("trades"), list):
                db.upsert_history_trades(data["trades"])
                self._last_history_mtime = mtime
        except Exception:
            pass

    def tail_event_logs(self) -> int:
        ev_dir = config.BRIDGE_DIR / "events"
        if not ev_dir.exists():
            return 0
        ingested = 0
        for p in sorted(ev_dir.glob("events_*.jsonl"))[-7:]:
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
                    new_offset = fh.tell()
                # Process only complete newline-terminated lines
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
                    except Exception:
                        continue
                db.set_file_offset(p.name, actual_offset)
            except Exception:
                continue
        return ingested

    async def send_command(self, action: str, params: dict[str, Any], timeout_sec: float = 8.0) -> dict[str, Any]:
        self.ensure_dirs()
        cmd_id = uuid.uuid4().hex[:14]
        lines = [f"cmd_id={cmd_id}", f"action={action}"]
        for k, v in params.items():
            if v is None:
                continue
            sv = str(v).replace("\r", " ").replace("\n", " ")
            lines.append(f"{k}={sv}")

        cmd_dir = config.BRIDGE_DIR / "commands"
        ack_path = config.BRIDGE_DIR / "acks" / f"ack_{cmd_id}.json"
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

        # Timeout: clean up unprocessed command if still pending
        try:
            dst_path.unlink(missing_ok=True)
        except Exception:
            pass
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

                await self.broadcast_state(state)
            except Exception:
                pass
            await asyncio.sleep(1.0)

    def start(self) -> None:
        if self._task is None or self._task.done():
            self._task = asyncio.create_task(self._poll_loop())

    async def stop(self) -> None:
        if self._task:
            self._task.cancel()
            try:
                await self._task
            except Exception:
                pass


bridge = MT5BridgeClient()
