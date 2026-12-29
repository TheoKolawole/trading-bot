from contextlib import contextmanager
from contextvars import ContextVar
import csv
import io
import json
import logging
import math
from pathlib import Path
import sqlite3
import threading
import time
from datetime import datetime, timezone
from typing import Any, Iterator, Optional

from . import config

logger = logging.getLogger("trading_dashboard.db")
_LOCK = threading.RLock()
_CURRENT_DB_PATH: ContextVar[Path] = ContextVar("trading_dashboard_db_path", default=config.DB_PATH)
_CURRENT_WS_ID: ContextVar[str] = ContextVar("trading_dashboard_ws_id", default=config.DEFAULT_WORKSPACE_ID)
_CONNS: dict[Path, sqlite3.Connection] = {}


def _connect(db_path: Path) -> sqlite3.Connection:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(db_path), check_same_thread=False, timeout=15.0)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL;")
    conn.execute("PRAGMA synchronous=NORMAL;")
    conn.execute("PRAGMA foreign_keys=ON;")
    return conn


@contextmanager
def use_db(db_path: Path, workspace_id: Optional[str] = None) -> Iterator[None]:
    tok = _CURRENT_DB_PATH.set(db_path)
    ws_tok = _CURRENT_WS_ID.set(workspace_id) if workspace_id is not None else None
    try:
        yield
    finally:
        if ws_tok is not None:
            _CURRENT_WS_ID.reset(ws_tok)
        _CURRENT_DB_PATH.reset(tok)


def get_db(db_path: Optional[Path] = None) -> sqlite3.Connection:
    target = db_path or _CURRENT_DB_PATH.get()
    with _LOCK:
        conn = _CONNS.get(target)
        if conn is None:
            conn = _connect(target)
            _init_schema(conn)
            _CONNS[target] = conn
        return conn


def init_all_dbs() -> None:
    for ws in config.WORKSPACES:
        get_db(ws.db_path)


def _ensure_column(conn: sqlite3.Connection, table: str, col: str, ddl: str) -> None:
    cols = {r["name"] for r in conn.execute(f"PRAGMA table_info({table})").fetchall()}
    if col not in cols:
        conn.execute(f"ALTER TABLE {table} ADD COLUMN {col} {ddl}")
        logger.info("Migrated table %s: added column %s", table, col)


def _init_schema(conn: sqlite3.Connection) -> None:
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS trades (
            position_id        INTEGER PRIMARY KEY,
            magic              INTEGER NOT NULL DEFAULT 0,
            strategy           TEXT NOT NULL DEFAULT '',
            symbol             TEXT NOT NULL DEFAULT '',
            side               TEXT NOT NULL DEFAULT '',
            volume             REAL NOT NULL DEFAULT 0,
            entry_price        REAL NOT NULL DEFAULT 0,
            exit_price         REAL NOT NULL DEFAULT 0,
            sl                 REAL NOT NULL DEFAULT 0,
            initial_sl         REAL NOT NULL DEFAULT 0,
            tp                 REAL NOT NULL DEFAULT 0,
            entry_time         TEXT NOT NULL DEFAULT '',
            exit_time          TEXT NOT NULL DEFAULT '',
            entry_epoch        INTEGER NOT NULL DEFAULT 0,
            exit_epoch         INTEGER NOT NULL DEFAULT 0,
            duration_sec       INTEGER NOT NULL DEFAULT 0,
            gross_profit       REAL NOT NULL DEFAULT 0,
            commission         REAL NOT NULL DEFAULT 0,
            swap               REAL NOT NULL DEFAULT 0,
            fee                REAL NOT NULL DEFAULT 0,
            net_profit         REAL NOT NULL DEFAULT 0,
            realized_r         REAL NOT NULL DEFAULT 0,
            mfe_r              REAL,
            mae_r              REAL,
            mfe_usd            REAL,
            mae_usd            REAL,
            capture_efficiency REAL,
            giveback_r         REAL,
            out_deals          INTEGER NOT NULL DEFAULT 1,
            slippage_pips      REAL,
            slippage_points    REAL,
            spread_pips        REAL,
            exit_reason        TEXT NOT NULL DEFAULT '',
            comment            TEXT NOT NULL DEFAULT '',
            context_json       TEXT NOT NULL DEFAULT '{}'
        );
        CREATE INDEX IF NOT EXISTS idx_trades_exit_epoch ON trades(exit_epoch DESC);
        CREATE INDEX IF NOT EXISTS idx_trades_magic ON trades(magic);
        CREATE INDEX IF NOT EXISTS idx_trades_symbol ON trades(symbol);

        CREATE TABLE IF NOT EXISTS equity_snapshots (
            id              INTEGER PRIMARY KEY AUTOINCREMENT,
            ts_epoch        INTEGER NOT NULL,
            ts_utc          TEXT NOT NULL,
            balance         REAL NOT NULL,
            equity          REAL NOT NULL,
            floating_pnl    REAL NOT NULL,
            open_positions  INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX IF NOT EXISTS idx_eq_ts ON equity_snapshots(ts_epoch DESC);

        CREATE TABLE IF NOT EXISTS activity_logs (
            id              INTEGER PRIMARY KEY AUTOINCREMENT,
            ts_utc          TEXT NOT NULL,
            ts_server       TEXT NOT NULL DEFAULT '',
            ts_epoch        INTEGER NOT NULL DEFAULT 0,
            severity        TEXT NOT NULL DEFAULT 'INFO',
            event           TEXT NOT NULL,
            magic           INTEGER NOT NULL DEFAULT 0,
            ea              TEXT NOT NULL DEFAULT '',
            symbol          TEXT NOT NULL DEFAULT '',
            tf              TEXT NOT NULL DEFAULT '',
            direction       TEXT NOT NULL DEFAULT '',
            ticket          INTEGER NOT NULL DEFAULT 0,
            account         INTEGER NOT NULL DEFAULT 0,
            reason          TEXT NOT NULL DEFAULT '',
            data_json       TEXT NOT NULL DEFAULT '{}'
        );
        CREATE INDEX IF NOT EXISTS idx_act_id ON activity_logs(id DESC);
        CREATE INDEX IF NOT EXISTS idx_act_event ON activity_logs(event);
        CREATE INDEX IF NOT EXISTS idx_act_magic ON activity_logs(magic);

        CREATE TABLE IF NOT EXISTS audit_logs (
            id              INTEGER PRIMARY KEY AUTOINCREMENT,
            ts_utc          TEXT NOT NULL,
            ts_epoch        INTEGER NOT NULL,
            username        TEXT NOT NULL,
            ip              TEXT NOT NULL,
            action          TEXT NOT NULL,
            ok              INTEGER NOT NULL DEFAULT 1,
            detail          TEXT NOT NULL DEFAULT '',
            payload_json    TEXT NOT NULL DEFAULT '{}'
        );
        CREATE INDEX IF NOT EXISTS idx_audit_id ON audit_logs(id DESC);

        CREATE TABLE IF NOT EXISTS file_offsets (
            filename        TEXT PRIMARY KEY,
            byte_offset     INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS open_trade_meta (
            ticket          INTEGER PRIMARY KEY,
            slippage_pips   REAL,
            slippage_points REAL,
            spread_pips     REAL,
            context_json    TEXT NOT NULL DEFAULT '{}',
            ts_epoch        INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS closed_trade_meta (
            position_id        INTEGER PRIMARY KEY,
            mfe_r              REAL,
            mae_r              REAL,
            mfe_usd            REAL,
            mae_usd            REAL,
            realized_r         REAL,
            capture_efficiency REAL,
            giveback_r         REAL,
            initial_sl         REAL,
            exit_reason        TEXT NOT NULL DEFAULT '',
            ts_epoch           INTEGER NOT NULL DEFAULT 0
        );
        """
    )

    # Safe backward-compatible column migrations for existing live databases
    for col, ddl in (
        ("initial_sl", "REAL NOT NULL DEFAULT 0"),
        ("fee", "REAL NOT NULL DEFAULT 0"),
        ("mfe_usd", "REAL"),
        ("mae_usd", "REAL"),
        ("capture_efficiency", "REAL"),
        ("giveback_r", "REAL"),
        ("out_deals", "INTEGER NOT NULL DEFAULT 1"),
        ("slippage_points", "REAL"),
    ):
        _ensure_column(conn, "trades", col, ddl)

    for col, ddl in (
        ("severity", "TEXT NOT NULL DEFAULT 'INFO'"),
        ("ticket", "INTEGER NOT NULL DEFAULT 0"),
        ("account", "INTEGER NOT NULL DEFAULT 0"),
    ):
        _ensure_column(conn, "activity_logs", col, ddl)

    _ensure_column(conn, "open_trade_meta", "slippage_points", "REAL")

    # Indexes on newly migrated columns
    conn.execute("CREATE INDEX IF NOT EXISTS idx_act_severity ON activity_logs(severity);")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_act_symbol ON activity_logs(symbol);")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_act_ticket ON activity_logs(ticket);")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_act_ts_epoch ON activity_logs(ts_epoch DESC);")
    conn.commit()


def _parse_iso_epoch(ts_str: str) -> int:
    if not ts_str:
        return int(time.time())
    try:
        dt = datetime.fromisoformat(ts_str.replace("Z", "+00:00"))
        return int(dt.timestamp())
    except Exception:
        return int(time.time())


def _infer_severity(event: str, raw_sev: Any = None) -> str:
    if isinstance(raw_sev, str) and raw_sev.strip():
        return raw_sev.strip().upper()
    ev = event.upper()
    if any(k in ev for k in ("ERROR", "REJECT", "FAIL", "BLOCK")):
        return "ERROR"
    if any(k in ev for k in ("RISK", "HALT", "FLATTEN")):
        return "RISK"
    if any(k in ev for k in ("SKIP", "PAUSE", "CANCEL")):
        return "WARN"
    if any(k in ev for k in ("TRADE_", "ORDER_FILLED", "POSITION_", "PYRAMID_")):
        return "TRADE"
    if any(k in ev for k in ("SETUP_", "BOX_", "SIGNAL")):
        return "SIGNAL"
    return "INFO"


def log_audit(
    username: str,
    ip: str,
    action: str,
    ok: bool,
    detail: str,
    payload: Optional[dict] = None,
) -> None:
    now_epoch = int(time.time())
    now_utc = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    with _LOCK:
        conn = get_db()
        conn.execute(
            """
            INSERT INTO audit_logs (ts_utc, ts_epoch, username, ip, action, ok, detail, payload_json)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                now_utc,
                now_epoch,
                username,
                ip,
                action,
                1 if ok else 0,
                detail[:500],
                json.dumps(payload or {}, default=str)[:2000],
            ),
        )
        conn.commit()


def record_equity_snapshot(
    ts_epoch: int, ts_utc: str, balance: float, equity: float, floating_pnl: float, open_pos: int
) -> None:
    with _LOCK:
        conn = get_db()
        last = conn.execute(
            "SELECT ts_epoch, balance, equity, open_positions FROM equity_snapshots ORDER BY id DESC LIMIT 1"
        ).fetchone()
        if last is not None:
            same_vals = (
                abs(last["balance"] - balance) < 0.01
                and abs(last["equity"] - equity) < 0.01
                and last["open_positions"] == open_pos
            )
            if same_vals and (ts_epoch - last["ts_epoch"]) < 300:
                return
            if (ts_epoch - last["ts_epoch"]) < 30 and abs(last["balance"] - balance) < 0.01:
                return
        conn.execute(
            """
            INSERT INTO equity_snapshots (ts_epoch, ts_utc, balance, equity, floating_pnl, open_positions)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (ts_epoch, ts_utc, round(balance, 2), round(equity, 2), round(floating_pnl, 2), open_pos),
        )
        conn.execute(
            """
            DELETE FROM equity_snapshots
            WHERE id NOT IN (SELECT id FROM equity_snapshots ORDER BY id DESC LIMIT 50000)
            """
        )
        conn.commit()


def prune_old_records(max_activity_rows: int = 100000) -> None:
    with _LOCK:
        conn = get_db()
        row = conn.execute("SELECT COUNT(*) AS c FROM activity_logs").fetchone()
        if row and int(row["c"]) > max_activity_rows:
            conn.execute(
                """
                DELETE FROM activity_logs
                WHERE id NOT IN (SELECT id FROM activity_logs ORDER BY id DESC LIMIT ?)
                """,
                (max_activity_rows,),
            )
            logger.info("Pruned activity_logs to %d newest rows", max_activity_rows)
        conn.execute(
            """
            DELETE FROM open_trade_meta
            WHERE ticket NOT IN (SELECT ticket FROM open_trade_meta ORDER BY ts_epoch DESC LIMIT 50000)
            """
        )
        conn.execute(
            """
            DELETE FROM closed_trade_meta
            WHERE position_id NOT IN (SELECT position_id FROM closed_trade_meta ORDER BY ts_epoch DESC LIMIT 50000)
            """
        )
        conn.commit()


def upsert_history_trades(trades: list[dict]) -> int:
    if not trades:
        return 0
    count = 0
    with _LOCK:
        conn = get_db()
        for t in trades:
            pos_id = int(t.get("position_id") or 0)
            if pos_id <= 0:
                continue
            magic = int(t.get("magic") or 0)
            strat = t.get("strategy") or config.strategy_label(magic)

            # Pull entry metadata (slippage, spread, structured features)
            meta = conn.execute(
                "SELECT slippage_pips, slippage_points, spread_pips, context_json FROM open_trade_meta WHERE ticket = ?",
                (pos_id,),
            ).fetchone()
            slip_meta = meta["slippage_pips"] if meta else None
            slip_pts_meta = meta["slippage_points"] if meta else None
            sp_meta = meta["spread_pips"] if meta else None
            ctx_meta = meta["context_json"] if meta else "{}"

            # Pull closed-trade excursion staging metadata (prevents race condition!)
            cmeta = conn.execute(
                """
                SELECT mfe_r, mae_r, mfe_usd, mae_usd, realized_r, capture_efficiency,
                       giveback_r, initial_sl, exit_reason
                FROM closed_trade_meta WHERE position_id = ?
                """,
                (pos_id,),
            ).fetchone()

            mfe_r = t.get("mfe_r") if t.get("mfe_r") is not None else (cmeta["mfe_r"] if cmeta else None)
            mae_r = t.get("mae_r") if t.get("mae_r") is not None else (cmeta["mae_r"] if cmeta else None)
            mfe_usd = t.get("mfe_usd") if t.get("mfe_usd") is not None else (cmeta["mfe_usd"] if cmeta else None)
            mae_usd = t.get("mae_usd") if t.get("mae_usd") is not None else (cmeta["mae_usd"] if cmeta else None)
            realized_r = float(t.get("realized_r") or 0.0)
            if realized_r == 0.0 and cmeta and cmeta["realized_r"]:
                realized_r = float(cmeta["realized_r"])

            init_sl = float(t.get("initial_sl") or t.get("sl") or 0.0)
            if init_sl <= 0.0 and cmeta and cmeta["initial_sl"]:
                init_sl = float(cmeta["initial_sl"])

            cap_eff = cmeta["capture_efficiency"] if cmeta else None
            giveback_r = cmeta["giveback_r"] if cmeta else None
            if mfe_r is not None:
                if giveback_r is None:
                    giveback_r = round(float(mfe_r) - realized_r, 3)
                if cap_eff is None and float(mfe_r) > 0.05:
                    cap_eff = round(realized_r / float(mfe_r), 3)

            exit_reason = str(t.get("exit_reason") or "")
            if not exit_reason and cmeta and cmeta["exit_reason"]:
                exit_reason = str(cmeta["exit_reason"])

            conn.execute(
                """
                INSERT INTO trades (
                    position_id, magic, strategy, symbol, side, volume,
                    entry_price, exit_price, sl, initial_sl, tp, entry_time, exit_time,
                    entry_epoch, exit_epoch, duration_sec,
                    gross_profit, commission, swap, fee, net_profit, realized_r,
                    mfe_r, mae_r, mfe_usd, mae_usd, capture_efficiency, giveback_r, out_deals,
                    slippage_pips, slippage_points, spread_pips, exit_reason, comment, context_json
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(position_id) DO UPDATE SET
                    magic = excluded.magic,
                    strategy = excluded.strategy,
                    exit_price = excluded.exit_price,
                    exit_time = excluded.exit_time,
                    exit_epoch = excluded.exit_epoch,
                    duration_sec = excluded.duration_sec,
                    gross_profit = excluded.gross_profit,
                    commission = excluded.commission,
                    swap = excluded.swap,
                    fee = excluded.fee,
                    net_profit = excluded.net_profit,
                    initial_sl = CASE WHEN trades.initial_sl = 0 THEN excluded.initial_sl ELSE trades.initial_sl END,
                    realized_r = CASE WHEN trades.realized_r = 0 THEN excluded.realized_r ELSE trades.realized_r END,
                    mfe_r = COALESCE(trades.mfe_r, excluded.mfe_r),
                    mae_r = COALESCE(trades.mae_r, excluded.mae_r),
                    mfe_usd = COALESCE(trades.mfe_usd, excluded.mfe_usd),
                    mae_usd = COALESCE(trades.mae_usd, excluded.mae_usd),
                    capture_efficiency = COALESCE(trades.capture_efficiency, excluded.capture_efficiency),
                    giveback_r = COALESCE(trades.giveback_r, excluded.giveback_r),
                    out_deals = MAX(trades.out_deals, excluded.out_deals),
                    exit_reason = CASE WHEN excluded.exit_reason != '' THEN excluded.exit_reason ELSE trades.exit_reason END,
                    slippage_pips = COALESCE(trades.slippage_pips, excluded.slippage_pips),
                    slippage_points = COALESCE(trades.slippage_points, excluded.slippage_points),
                    spread_pips = COALESCE(trades.spread_pips, excluded.spread_pips),
                    context_json = CASE WHEN trades.context_json IN ('', '{}') THEN excluded.context_json ELSE trades.context_json END
                """,
                (
                    pos_id,
                    magic,
                    strat,
                    str(t.get("symbol") or ""),
                    str(t.get("side") or ""),
                    float(t.get("volume") or 0.0),
                    float(t.get("entry_price") or 0.0),
                    float(t.get("exit_price") or 0.0),
                    float(t.get("sl") or 0.0),
                    init_sl,
                    float(t.get("tp") or 0.0),
                    str(t.get("entry_time") or ""),
                    str(t.get("exit_time") or ""),
                    int(t.get("entry_epoch") or 0),
                    int(t.get("exit_epoch") or 0),
                    int(t.get("duration_sec") or 0),
                    float(t.get("gross_profit") or 0.0),
                    float(t.get("commission") or 0.0),
                    float(t.get("swap") or 0.0),
                    float(t.get("fee") or 0.0),
                    float(t.get("net_profit") or 0.0),
                    realized_r,
                    mfe_r,
                    mae_r,
                    mfe_usd,
                    mae_usd,
                    cap_eff,
                    giveback_r,
                    int(t.get("out_deals") or 1),
                    slip_meta,
                    slip_pts_meta,
                    sp_meta,
                    exit_reason,
                    str(t.get("comment") or ""),
                    ctx_meta,
                ),
            )
            count += 1
        conn.commit()
    return count


def ingest_event_record(rec: dict) -> None:
    event = str(rec.get("event") or "INFO")
    severity = _infer_severity(event, rec.get("severity"))
    ts_utc = str(rec.get("ts_utc") or datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))
    ts_srv = str(rec.get("ts_server") or "")
    ts_ep = _parse_iso_epoch(ts_utc)
    magic = int(rec.get("magic") or 0)
    ea = str(rec.get("ea") or config.strategy_label(magic))
    symbol = str(rec.get("symbol") or "")
    tf = str(rec.get("tf") or "")
    direction = str(rec.get("direction") or "")
    reason = str(rec.get("reason") or "")
    account = int(rec.get("account") or 0)
    data = rec.get("data") if isinstance(rec.get("data"), dict) else {}
    ticket = int(rec.get("ticket") or data.get("position_id") or data.get("ticket") or 0)
    data_str = json.dumps(data, default=str)

    with _LOCK:
        conn = get_db()
        conn.execute(
            """
            INSERT INTO activity_logs (
                ts_utc, ts_server, ts_epoch, severity, event, magic, ea,
                symbol, tf, direction, ticket, account, reason, data_json
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (ts_utc, ts_srv, ts_ep, severity, event, magic, ea, symbol, tf, direction, ticket, account, reason, data_str),
        )

        # Enrich open-trade metadata on TRADE_OPENED (EA submission) and ORDER_FILLED (actual broker fill)
        if event == "TRADE_OPENED" and data.get("ticket"):
            tk = int(data["ticket"])
            conn.execute(
                """
                INSERT OR REPLACE INTO open_trade_meta (ticket, slippage_pips, slippage_points, spread_pips, context_json, ts_epoch)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (
                    tk,
                    data.get("slippage_pips"),
                    data.get("slippage_points"),
                    data.get("spread_pips"),
                    data_str,
                    ts_ep,
                ),
            )
        elif event in ("DEAL_FILLED", "ORDER_FILLED") and data.get("position_id"):
            pid = int(data["position_id"])
            ord_id = int(data.get("order") or data.get("order_id") or 0)
            existing = conn.execute(
                "SELECT slippage_pips, slippage_points, spread_pips, context_json FROM open_trade_meta WHERE ticket = ?",
                (pid,),
            ).fetchone()
            # If pending order had a different order ticket from position_id, inherit its entry features!
            if not existing and ord_id > 0 and ord_id != pid:
                existing = conn.execute(
                    "SELECT slippage_pips, slippage_points, spread_pips, context_json FROM open_trade_meta WHERE ticket = ?",
                    (ord_id,),
                ).fetchone()

            ctx_merged = existing["context_json"] if existing else data_str
            slip_pips = data.get("slippage_pips")
            if slip_pips is None and existing:
                slip_pips = existing["slippage_pips"]
            slip_pts = data.get("slippage_points")
            if slip_pts is None and existing:
                slip_pts = existing["slippage_points"]
            sp_pips = data.get("spread_pips")
            if sp_pips is None and existing:
                sp_pips = existing["spread_pips"]

            conn.execute(
                """
                INSERT OR REPLACE INTO open_trade_meta (ticket, slippage_pips, slippage_points, spread_pips, context_json, ts_epoch)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (pid, slip_pips, slip_pts, sp_pips, ctx_merged, ts_ep),
            )
            conn.execute(
                """
                UPDATE trades
                SET slippage_pips = COALESCE(?, slippage_pips),
                    slippage_points = COALESCE(?, slippage_points),
                    spread_pips = COALESCE(?, spread_pips),
                    context_json = CASE WHEN context_json IN ('', '{}') THEN ? ELSE context_json END
                WHERE position_id = ?
                """,
                (slip_pips, slip_pts, sp_pips, ctx_merged, pid),
            )
        elif event == "TRADE_CLOSED" and data.get("position_id"):
            pid = int(data["position_id"])
            mfe_r = data.get("mfe_r")
            mae_r = data.get("mae_r")
            mfe_usd = data.get("mfe_usd")
            mae_usd = data.get("mae_usd")
            realized_r = float(data.get("realized_r") or 0.0)
            cap_eff = data.get("capture_efficiency")
            if cap_eff is None and data.get("capture_pct") is not None:
                cap_eff = round(float(data["capture_pct"]) / 100.0, 3)
            giveback_r = data.get("giveback_r")
            if giveback_r is None and mfe_r is not None:
                giveback_r = round(float(mfe_r) - realized_r, 3)
            init_sl = data.get("initial_sl")
            close_reason = str(data.get("close_reason") or "")

            # Persist into closed_trade_meta so even if history.json arrives later, MFE/MAE is never lost!
            conn.execute(
                """
                INSERT OR REPLACE INTO closed_trade_meta (
                    position_id, mfe_r, mae_r, mfe_usd, mae_usd, realized_r,
                    capture_efficiency, giveback_r, initial_sl, exit_reason, ts_epoch
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (pid, mfe_r, mae_r, mfe_usd, mae_usd, realized_r, cap_eff, giveback_r, init_sl, close_reason, ts_ep),
            )
            conn.execute(
                """
                UPDATE trades
                SET mfe_r = COALESCE(?, mfe_r),
                    mae_r = COALESCE(?, mae_r),
                    mfe_usd = COALESCE(?, mfe_usd),
                    mae_usd = COALESCE(?, mae_usd),
                    capture_efficiency = COALESCE(?, capture_efficiency),
                    giveback_r = COALESCE(?, giveback_r),
                    initial_sl = CASE WHEN initial_sl = 0 AND ? IS NOT NULL THEN ? ELSE initial_sl END,
                    realized_r = CASE WHEN ? != 0 THEN ? ELSE realized_r END,
                    exit_reason = CASE WHEN ? != '' THEN ? ELSE exit_reason END
                WHERE position_id = ?
                """,
                (
                    mfe_r,
                    mae_r,
                    mfe_usd,
                    mae_usd,
                    cap_eff,
                    giveback_r,
                    init_sl,
                    init_sl,
                    realized_r,
                    realized_r,
                    close_reason,
                    close_reason,
                    pid,
                ),
            )
        conn.commit()


def get_file_offset(filename: str) -> int:
    with _LOCK:
        row = get_db().execute(
            "SELECT byte_offset FROM file_offsets WHERE filename = ?", (filename,)
        ).fetchone()
        return int(row["byte_offset"]) if row else 0


def set_file_offset(filename: str, offset: int) -> None:
    with _LOCK:
        conn = get_db()
        conn.execute(
            "INSERT OR REPLACE INTO file_offsets (filename, byte_offset) VALUES (?, ?)",
            (filename, offset),
        )
        conn.commit()


def get_db_health_stats() -> dict[str, Any]:
    target = _CURRENT_DB_PATH.get()
    with _LOCK:
        conn = get_db(target)
        counts = {}
        for tbl in ("trades", "activity_logs", "audit_logs", "equity_snapshots", "open_trade_meta", "closed_trade_meta"):
            r = conn.execute(f"SELECT COUNT(*) AS c FROM {tbl}").fetchone()
            counts[tbl] = int(r["c"]) if r else 0
    db_size_kb = round(target.stat().st_size / 1024.0, 1) if target.exists() else 0.0
    return {"counts": counts, "db_size_kb": db_size_kb}


get_db_stats = get_db_health_stats


def get_trades(
    magic: Optional[int] = None,
    symbol: Optional[str] = None,
    days: int = 365,
    limit: int = 200,
) -> list[dict]:
    since_ep = int(time.time()) - days * 86400 if days > 0 else 0
    q = "SELECT * FROM trades WHERE exit_epoch >= ?"
    params: list[Any] = [since_ep]
    if magic is not None:
        q += " AND magic = ?"
        params.append(magic)
    if symbol:
        q += " AND symbol = ?"
        params.append(symbol)
    q += " ORDER BY exit_epoch DESC LIMIT ?"
    params.append(limit)
    with _LOCK:
        rows = get_db().execute(q, params).fetchall()
    return [dict(r) for r in rows]


def get_equity_curve(days: int = 90) -> list[dict]:
    since_ep = int(time.time()) - days * 86400 if days > 0 else 0
    with _LOCK:
        rows = get_db().execute(
            """
            SELECT ts_epoch, ts_utc, balance, equity, floating_pnl, open_positions
            FROM equity_snapshots
            WHERE ts_epoch >= ?
            ORDER BY ts_epoch ASC
            """,
            (since_ep,),
        ).fetchall()
    pts = [dict(r) for r in rows]
    if len(pts) > 400:
        step = len(pts) / 400.0
        pts = [pts[int(i * step)] for i in range(399)] + [pts[-1]]
    return pts


def get_activity_logs(
    event: Optional[str] = None,
    severity: Optional[str] = None,
    magic: Optional[int] = None,
    symbol: Optional[str] = None,
    ticket: Optional[int] = None,
    days: int = 0,
    search: Optional[str] = None,
    limit: int = 200,
) -> list[dict]:
    q = "SELECT * FROM activity_logs WHERE 1=1"
    params: list[Any] = []
    if days > 0:
        q += " AND ts_epoch >= ?"
        params.append(int(time.time()) - days * 86400)
    if event:
        q += " AND event = ?"
        params.append(event)
    if severity:
        q += " AND severity = ?"
        params.append(severity.upper())
    if magic is not None:
        q += " AND magic = ?"
        params.append(magic)
    if symbol:
        q += " AND symbol = ?"
        params.append(symbol)
    if ticket is not None and ticket > 0:
        q += " AND ticket = ?"
        params.append(ticket)
    if search:
        q += " AND (reason LIKE ? OR ea LIKE ? OR symbol LIKE ? OR event LIKE ? OR data_json LIKE ?)"
        like = f"%{search}%"
        params.extend([like, like, like, like, like])
    q += " ORDER BY id DESC LIMIT ?"
    params.append(limit)
    with _LOCK:
        rows = get_db().execute(q, params).fetchall()
    out = []
    for r in rows:
        d = dict(r)
        d["level"] = d.get("severity") or "INFO"
        try:
            d["data"] = json.loads(d.pop("data_json", "{}"))
        except Exception:
            d["data"] = {}
        out.append(d)
    return out


def get_log_facets(days: int = 30) -> dict[str, Any]:
    since_ep = int(time.time()) - days * 86400 if days > 0 else 0
    with _LOCK:
        conn = get_db()
        ev_rows = conn.execute(
            "SELECT event, COUNT(*) AS cnt FROM activity_logs WHERE ts_epoch >= ? GROUP BY event ORDER BY cnt DESC",
            (since_ep,),
        ).fetchall()
        sym_rows = conn.execute(
            "SELECT DISTINCT symbol FROM activity_logs WHERE ts_epoch >= ? AND symbol != '' ORDER BY symbol ASC",
            (since_ep,),
        ).fetchall()
        sev_rows = conn.execute(
            "SELECT severity, COUNT(*) AS cnt FROM activity_logs WHERE ts_epoch >= ? GROUP BY severity ORDER BY cnt DESC",
            (since_ep,),
        ).fetchall()
    return {
        "events": [{"event": r["event"], "count": int(r["cnt"])} for r in ev_rows],
        "symbols": [r["symbol"] for r in sym_rows],
        "severities": {r["severity"]: int(r["cnt"]) for r in sev_rows},
    }


def get_audit_logs(limit: int = 100) -> list[dict]:
    with _LOCK:
        rows = get_db().execute(
            "SELECT * FROM audit_logs ORDER BY id DESC LIMIT ?", (limit,)
        ).fetchall()
    out = []
    for r in rows:
        d = dict(r)
        d["ok"] = bool(d["ok"])
        try:
            d["payload"] = json.loads(d.pop("payload_json", "{}"))
        except Exception:
            d["payload"] = {}
        out.append(d)
    return out


def _extract_features(ctx_json: str) -> dict[str, Any]:
    try:
        obj = json.loads(ctx_json or "{}")
        if isinstance(obj, dict):
            feats = obj.get("features")
            if isinstance(feats, dict):
                return feats
    except Exception:
        pass
    return {}


def compute_analytics(days: int = 365, magic: Optional[int] = None, symbol: Optional[str] = None) -> dict:
    trades = get_trades(magic=magic, symbol=symbol, days=days, limit=5000)
    trades_asc = list(reversed(trades))

    total = len(trades_asc)
    wins = [t for t in trades_asc if t["net_profit"] > 0]
    losses = [t for t in trades_asc if t["net_profit"] < 0]
    gross_win = sum(t["net_profit"] for t in wins)
    gross_loss = abs(sum(t["net_profit"] for t in losses))
    net_pnl = sum(t["net_profit"] for t in trades_asc)
    win_rate = (len(wins) / total * 100.0) if total else 0.0
    profit_factor = (gross_win / gross_loss) if gross_loss > 0 else (99.0 if gross_win > 0 else 0.0)
    avg_win = (gross_win / len(wins)) if wins else 0.0
    avg_loss = (gross_loss / len(losses)) if losses else 0.0
    expectancy_usd = (net_pnl / total) if total else 0.0

    r_vals = [t["realized_r"] for t in trades_asc if t["realized_r"] != 0]
    expectancy_r = (sum(r_vals) / len(r_vals)) if r_vals else 0.0
    total_r = sum(r_vals)

    # Equity curve from closed trades + Max Drawdown + Consecutive Losses
    cum = 0.0
    peak = 0.0
    max_dd = 0.0
    cur_cl = 0
    max_cl = 0
    trade_curve = []
    for idx, t in enumerate(trades_asc, 1):
        cum += t["net_profit"]
        if cum > peak:
            peak = cum
        dd = peak - cum
        if dd > max_dd:
            max_dd = dd
        if t["net_profit"] < 0:
            cur_cl += 1
            if cur_cl > max_cl:
                max_cl = cur_cl
        else:
            cur_cl = 0
        trade_curve.append(
            {
                "n": idx,
                "exit_time": t["exit_time"],
                "cum_pnl": round(cum, 2),
                "dd": round(dd, 2),
                "symbol": t["symbol"],
                "strategy": t["strategy"],
                "net_profit": round(t["net_profit"], 2),
            }
        )

    sharpe = 0.0
    if total >= 3:
        pnls = [t["net_profit"] for t in trades_asc]
        mean_p = sum(pnls) / total
        var = sum((x - mean_p) ** 2 for x in pnls) / (total - 1)
        std = math.sqrt(var)
        if std > 0:
            sharpe = (mean_p / std) * math.sqrt(min(total, 252))

    # MFE / MAE / Giveback / Capture Efficiency & Slippage stats
    mfe_vals = [t["mfe_r"] for t in trades_asc if t["mfe_r"] is not None]
    mae_vals = [t["mae_r"] for t in trades_asc if t["mae_r"] is not None]
    win_mfe = [t["mfe_r"] for t in wins if t["mfe_r"] is not None]
    loss_mfe = [t["mfe_r"] for t in losses if t["mfe_r"] is not None]
    win_mae = [t["mae_r"] for t in wins if t["mae_r"] is not None]
    givebacks = [t["giveback_r"] for t in trades_asc if t.get("giveback_r") is not None]
    win_caps = [t["capture_efficiency"] * 100.0 for t in wins if t.get("capture_efficiency") is not None and t["capture_efficiency"] > 0]
    slips = [t["slippage_pips"] for t in trades_asc if t["slippage_pips"] is not None]
    spreads = [t["spread_pips"] for t in trades_asc if t["spread_pips"] is not None]
    durations = [t["duration_sec"] for t in trades_asc if t["duration_sec"] > 0]

    # Breakdown by Strategy (scoped to active workspace, while keeping any traded magics)
    by_strat: dict[int, dict] = {}
    for s in config.strategies_for_workspace(_CURRENT_WS_ID.get()):
        by_strat[s["magic"]] = {
            "magic": s["magic"],
            "label": s["label"],
            "family": s["family"],
            "trades": 0,
            "wins": 0,
            "losses": 0,
            "gross_win": 0.0,
            "gross_loss": 0.0,
            "net_pnl": 0.0,
            "total_r": 0.0,
        }
    for t in trades_asc:
        m = int(t["magic"])
        if m not in by_strat:
            by_strat[m] = {
                "magic": m,
                "label": config.strategy_label(m),
                "family": "Other",
                "trades": 0,
                "wins": 0,
                "losses": 0,
                "gross_win": 0.0,
                "gross_loss": 0.0,
                "net_pnl": 0.0,
                "total_r": 0.0,
            }
        b = by_strat[m]
        b["trades"] += 1
        b["net_pnl"] += t["net_profit"]
        b["total_r"] += t["realized_r"]
        if t["net_profit"] > 0:
            b["wins"] += 1
            b["gross_win"] += t["net_profit"]
        elif t["net_profit"] < 0:
            b["losses"] += 1
            b["gross_loss"] += abs(t["net_profit"])

    strat_rows = []
    for b in by_strat.values():
        b["win_rate"] = round((b["wins"] / b["trades"] * 100.0) if b["trades"] else 0.0, 1)
        b["profit_factor"] = round(
            (b["gross_win"] / b["gross_loss"]) if b["gross_loss"] > 0 else (99.0 if b["gross_win"] > 0 else 0.0),
            2,
        )
        b["net_pnl"] = round(b["net_pnl"], 2)
        b["total_r"] = round(b["total_r"], 2)
        strat_rows.append(b)
    strat_rows.sort(key=lambda x: (-x["trades"], -x["net_pnl"]))

    # Breakdown by Symbol
    by_sym: dict[str, dict] = {}
    for t in trades_asc:
        sym = t["symbol"] or "UNKNOWN"
        b = by_sym.setdefault(sym, {"symbol": sym, "trades": 0, "wins": 0, "losses": 0, "net_pnl": 0.0, "total_r": 0.0})
        b["trades"] += 1
        b["net_pnl"] += t["net_profit"]
        b["total_r"] += t["realized_r"]
        if t["net_profit"] > 0:
            b["wins"] += 1
        elif t["net_profit"] < 0:
            b["losses"] += 1
    sym_rows = [
        {
            **b,
            "win_rate": round(b["wins"] / b["trades"] * 100.0, 1) if b["trades"] else 0.0,
            "net_pnl": round(b["net_pnl"], 2),
            "total_r": round(b["total_r"], 2),
        }
        for b in sorted(by_sym.values(), key=lambda x: -x["net_pnl"])
    ]

    # Breakdown by Exit Reason & Direction
    by_exit: dict[str, dict] = {}
    by_dir: dict[str, dict] = {}
    for t in trades_asc:
        er = t.get("exit_reason") or "UNKNOWN"
        be = by_exit.setdefault(er, {"reason": er, "trades": 0, "wins": 0, "losses": 0, "net_pnl": 0.0, "total_r": 0.0})
        be["trades"] += 1
        be["net_pnl"] += t["net_profit"]
        be["total_r"] += t["realized_r"]
        if t["net_profit"] > 0:
            be["wins"] += 1
        elif t["net_profit"] < 0:
            be["losses"] += 1

        sd = t.get("side") or "UNKNOWN"
        bd = by_dir.setdefault(sd, {"side": sd, "trades": 0, "wins": 0, "losses": 0, "net_pnl": 0.0, "total_r": 0.0})
        bd["trades"] += 1
        bd["net_pnl"] += t["net_profit"]
        bd["total_r"] += t["realized_r"]
        if t["net_profit"] > 0:
            bd["wins"] += 1
        elif t["net_profit"] < 0:
            bd["losses"] += 1

    exit_rows = [
        {
            **b,
            "win_rate": round(b["wins"] / b["trades"] * 100.0, 1) if b["trades"] else 0.0,
            "avg_r": round(b["total_r"] / b["trades"], 2) if b["trades"] else 0.0,
            "net_pnl": round(b["net_pnl"], 2),
            "total_r": round(b["total_r"], 2),
        }
        for b in sorted(by_exit.values(), key=lambda x: -x["trades"])
    ]
    dir_rows = [
        {
            **b,
            "win_rate": round(b["wins"] / b["trades"] * 100.0, 1) if b["trades"] else 0.0,
            "avg_r": round(b["total_r"] / b["trades"], 2) if b["trades"] else 0.0,
            "net_pnl": round(b["net_pnl"], 2),
            "total_r": round(b["total_r"], 2),
        }
        for b in sorted(by_dir.values(), key=lambda x: x["side"])
    ]

    # Confluence / Feature Attribution from structured context_json.features
    attr_keys = ("ob", "smt", "sweep", "entry_exec", "tp_type", "entry_mode", "trigger_mode", "exec_mode", "system_mode", "is_pyramid")
    feat_buckets: dict[str, dict] = {}
    for t in trades_asc:
        feats = _extract_features(t.get("context_json") or "{}")
        for k in attr_keys:
            if k not in feats:
                continue
            v = feats[k]
            if v is None or v == "":
                continue
            tag = f"{k}={str(v).lower() if isinstance(v, bool) else v}"
            fb = feat_buckets.setdefault(tag, {"tag": tag, "key": k, "trades": 0, "wins": 0, "net_pnl": 0.0, "total_r": 0.0})
            fb["trades"] += 1
            fb["net_pnl"] += t["net_profit"]
            fb["total_r"] += t["realized_r"]
            if t["net_profit"] > 0:
                fb["wins"] += 1

    feature_attribution = [
        {
            **b,
            "win_rate": round(b["wins"] / b["trades"] * 100.0, 1) if b["trades"] else 0.0,
            "avg_r": round(b["total_r"] / b["trades"], 2) if b["trades"] else 0.0,
            "net_pnl": round(b["net_pnl"], 2),
            "total_r": round(b["total_r"], 2),
        }
        for b in sorted(feat_buckets.values(), key=lambda x: (-x["trades"], -x["net_pnl"]))[:20]
    ]

    # Breakdown by Entry Hour (UTC) & Weekday
    by_hour = {h: {"hour": h, "trades": 0, "wins": 0, "net_pnl": 0.0} for h in range(24)}
    day_names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    by_day = {i: {"day": day_names[i], "trades": 0, "wins": 0, "net_pnl": 0.0} for i in range(7)}
    for t in trades_asc:
        if t["entry_epoch"] > 0:
            dt = datetime.fromtimestamp(t["entry_epoch"], tz=timezone.utc)
            bh = by_hour[dt.hour]
            bh["trades"] += 1
            bh["net_pnl"] = round(bh["net_pnl"] + t["net_profit"], 2)
            if t["net_profit"] > 0:
                bh["wins"] += 1
            bd = by_day[dt.weekday()]
            bd["trades"] += 1
            bd["net_pnl"] = round(bd["net_pnl"] + t["net_profit"], 2)
            if t["net_profit"] > 0:
                bd["wins"] += 1

    # Signal Funnel, Skip Analytics & Management Counts (NOW properly filtered by magic & symbol!)
    since_ep = int(time.time()) - days * 86400 if days > 0 else 0
    ev_q = "SELECT event, reason, COUNT(*) as cnt FROM activity_logs WHERE ts_epoch >= ?"
    ev_params: list[Any] = [since_ep]
    if magic is not None:
        ev_q += " AND magic = ?"
        ev_params.append(magic)
    if symbol:
        ev_q += " AND symbol = ?"
        ev_params.append(symbol)
    ev_q += " GROUP BY event, reason ORDER BY cnt DESC"

    with _LOCK:
        ev_rows = get_db().execute(ev_q, ev_params).fetchall()

    funnel_counts: dict[str, int] = {}
    skip_reasons: dict[str, int] = {}
    for r in ev_rows:
        ev = r["event"]
        funnel_counts[ev] = funnel_counts.get(ev, 0) + int(r["cnt"])
        if ev == "SETUP_SKIPPED":
            code = (r["reason"] or "OTHER").split(":")[0].strip()
            skip_reasons[code] = skip_reasons.get(code, 0) + int(r["cnt"])

    skip_rows = [{"reason": k, "count": v} for k, v in sorted(skip_reasons.items(), key=lambda x: -x[1])]

    management_stats = {
        "be_moves": funnel_counts.get("TRADE_BE_MOVED", 0) + funnel_counts.get("TRADE_BE_MANUAL", 0),
        "trail_moves": funnel_counts.get("TRADE_TRAIL_MOVED", 0),
        "partial_tps": funnel_counts.get("TRADE_PARTIAL_TP", 0) + funnel_counts.get("TRADE_PARTIAL_CLOSE", 0) + funnel_counts.get("TRADE_PARTIAL_CLOSED", 0),
        "signal_exits": funnel_counts.get("TRADE_SIGNAL_EXIT", 0),
        "eod_flattens": funnel_counts.get("EOD_FLATTEN", 0),
        "pending_canceled": funnel_counts.get("PENDING_CANCELED", 0),
        "order_errors": funnel_counts.get("ORDER_ERROR", 0) + funnel_counts.get("TRADE_REJECTED", 0),
        "risk_halts": funnel_counts.get("RISK_CIRCUIT_BREAKER", 0),
        "avg_giveback_r": round(sum(givebacks) / len(givebacks), 2) if givebacks else None,
        "avg_capture_pct": round(sum(win_caps) / len(win_caps), 1) if win_caps else None,
        "avg_win_capture_pct": round(sum(win_caps) / len(win_caps), 1) if win_caps else None,
    }

    # Scatter points for MFE vs MAE
    mfe_mae_points = [
        {
            "position_id": t["position_id"],
            "symbol": t["symbol"],
            "strategy": t["strategy"],
            "mfe_r": round(t["mfe_r"], 2),
            "mae_r": round(t["mae_r"], 2),
            "realized_r": round(t["realized_r"], 2),
            "net_profit": round(t["net_profit"], 2),
        }
        for t in trades_asc
        if t["mfe_r"] is not None and t["mae_r"] is not None
    ][-150:]

    # Automated Learning & Platform Improvement Insights
    insights: list[dict] = []
    if total == 0:
        insights.append(
            {
                "level": "info",
                "title": "Collecting Baseline Telemetry",
                "text": "No closed trades recorded in the selected window yet. Keep Dashboard_Bridge_EA attached so every signal, filter skip, fill slippage, trade-management move, and MFE/MAE excursion is logged automatically.",
            }
        )
    else:
        if loss_mfe and (sum(loss_mfe) / len(loss_mfe)) >= 0.9:
            avg_lmfe = sum(loss_mfe) / len(loss_mfe)
            insights.append(
                {
                    "level": "warn",
                    "title": "Losing Trades Reached Strong Profit Before Reversing",
                    "text": f"Stopped-out trades averaged +{avg_lmfe:.2f}R MFE before reversing. Test enabling Partial TP or Break-Even around +{max(0.8, avg_lmfe - 0.15):.2f}R in Strategy Tester.",
                }
            )
        if win_caps and (sum(win_caps) / len(win_caps)) < 60.0:
            avg_cap = sum(win_caps) / len(win_caps)
            insights.append(
                {
                    "level": "tip",
                    "title": f"Low Winner Profit Capture ({avg_cap:.0f}% of Peak MFE)",
                    "text": f"Winning trades only captured {avg_cap:.0f}% of their peak favorable move on average. Review trailing stop distance or partial profit targets.",
                }
            )
        elif win_mfe and r_vals:
            avg_wmfe = sum(win_mfe) / len(win_mfe)
            win_rs = [t["realized_r"] for t in wins if t["realized_r"] > 0]
            avg_win_r = sum(win_rs) / max(1, len(win_rs))
            if avg_wmfe > avg_win_r + 0.5:
                insights.append(
                    {
                        "level": "tip",
                        "title": "Winners Leaving Uncaptured R on the Table",
                        "text": f"Winning trades averaged +{avg_wmfe:.2f}R peak MFE vs +{avg_win_r:.2f}R realized. Consider trailing a runner portion instead of hard-capping TP.",
                    }
                )
        if slips and (sum(slips) / len(slips)) > 0.5:
            insights.append(
                {
                    "level": "warn",
                    "title": "Elevated Entry Slippage Detected",
                    "text": f"Average live entry slippage is {sum(slips)/len(slips):.2f} pips. Check broker latency or prefer Limit/Retest entries outside volatile news bursts.",
                }
            )
        if max_cl >= 5:
            insights.append(
                {
                    "level": "warn",
                    "title": f"Losing Streak Warning ({max_cl} in a row)",
                    "text": "Verify InpMaxConsecLossesDay=2 and keep per-trade risk at 0.40%-0.75% when running multiple strategies simultaneously.",
                }
            )
        worst_hours = [h for h in by_hour.values() if h["trades"] >= 3 and h["net_pnl"] < 0]
        if worst_hours:
            wh = min(worst_hours, key=lambda x: x["net_pnl"])
            insights.append(
                {
                    "level": "tip",
                    "title": f"Weakest Entry Hour: {wh['hour']:02d}:00 UTC",
                    "text": f"Entries during {wh['hour']:02d}:00 UTC netted ${wh['net_pnl']:.2f} across {wh['trades']} trades ({wh['wins']} wins). Inspect if this overlaps low-liquidity chop or NY Lunch.",
                }
            )
        # Confluence edge detection (e.g. OB=true vs OB=false)
        ob_t = feat_buckets.get("ob=true")
        ob_f = feat_buckets.get("ob=false")
        if ob_t and ob_f and ob_t["trades"] >= 5 and ob_f["trades"] >= 5:
            wr_t = ob_t["wins"] / ob_t["trades"] * 100.0
            wr_f = ob_f["wins"] / ob_f["trades"] * 100.0
            if wr_t - wr_f >= 12.0:
                insights.append(
                    {
                        "level": "tip",
                        "title": f"Order Block Confluence Boosts Win Rate (+{wr_t - wr_f:.0f}%)",
                        "text": f"Setups with OB confluence won {wr_t:.1f}% ({ob_t['trades']} trades) vs {wr_f:.1f}% without OB ({ob_f['trades']} trades). Consider testing stricter OB confluence filtering.",
                    }
                )

    if management_stats["order_errors"] > 0:
        insights.append(
            {
                "level": "warn",
                "title": f"{management_stats['order_errors']} Broker Order Error(s) Logged",
                "text": "Filter Activity Logs by ORDER_ERROR to inspect retcodes, stops levels, spread spikes, or margin issues.",
            }
        )
    armed = funnel_counts.get("SETUP_ARMED", 0)
    expired = skip_reasons.get("RETEST_EXPIRED", 0) + skip_reasons.get("RETEST_EXPIRED_OR_LUNCH", 0) + skip_reasons.get("RETEST_EXPIRED_OR_CUTOFF", 0)
    if armed >= 5 and expired / armed >= 0.55:
        insights.append(
            {
                "level": "tip",
                "title": f"High Retest Expiration Rate ({expired}/{armed} Armed Setups)",
                "text": "Over 55% of armed ICT setups expired before printing a retest close. Compare InpRetestExpiryBars=14 or testing Limit Near Edge on the affected pair.",
            }
        )

    # Extended professional performance statistics (additive, backwards compatible)
    cur_cw = 0
    max_cw = 0
    for t in trades_asc:
        if t["net_profit"] > 0:
            cur_cw += 1
            max_cw = max(max_cw, cur_cw)
        else:
            cur_cw = 0
    payoff_ratio = (avg_win / avg_loss) if avg_loss > 0 else (99.0 if avg_win > 0 else 0.0)
    recovery_factor = (net_pnl / max_dd) if max_dd > 0 else (99.0 if net_pnl > 0 else 0.0)
    win_rs_list = [t["realized_r"] for t in wins if t["realized_r"]]
    loss_rs_list = [t["realized_r"] for t in losses if t["realized_r"]]
    best_trade = max(trades_asc, key=lambda x: x["net_profit"]) if trades_asc else None
    worst_trade = min(trades_asc, key=lambda x: x["net_profit"]) if trades_asc else None

    def _trade_brief(t: Optional[dict]) -> Optional[dict]:
        if not t:
            return None
        return {
            "symbol": t["symbol"],
            "strategy": t["strategy"],
            "side": t["side"],
            "net_profit": round(t["net_profit"], 2),
            "realized_r": round(t["realized_r"], 2),
            "exit_time": t["exit_time"],
        }

    daily_map: dict[str, dict] = {}
    for t in trades_asc:
        ep = int(t["exit_epoch"] or 0)
        if ep <= 0:
            continue
        dkey = datetime.fromtimestamp(ep, tz=timezone.utc).strftime("%Y-%m-%d")
        d = daily_map.setdefault(dkey, {"date": dkey, "trades": 0, "wins": 0, "net_pnl": 0.0, "total_r": 0.0})
        d["trades"] += 1
        d["net_pnl"] += t["net_profit"]
        d["total_r"] += t["realized_r"]
        if t["net_profit"] > 0:
            d["wins"] += 1
    daily_pnl = [
        {**d, "net_pnl": round(d["net_pnl"], 2), "total_r": round(d["total_r"], 2)}
        for d in sorted(daily_map.values(), key=lambda x: x["date"])
    ]

    # Realized-R distribution histogram (0.5R buckets, clamped to [-3R, +4R])
    r_edges = [x / 2.0 for x in range(-6, 9)]  # -3.0 .. 4.0
    r_hist = [{"lo": e, "hi": e + 0.5, "count": 0} for e in r_edges]
    for t in trades_asc:
        r = t["realized_r"]
        idx = int(math.floor(r * 2.0)) + 6
        idx = max(0, min(len(r_hist) - 1, idx))
        r_hist[idx]["count"] += 1

    month_map: dict[str, dict] = {}
    for d in daily_pnl:
        mk = d["date"][:7]
        m_ = month_map.setdefault(mk, {"month": mk, "trades": 0, "wins": 0, "net_pnl": 0.0, "total_r": 0.0})
        m_["trades"] += d["trades"]
        m_["wins"] += d["wins"]
        m_["net_pnl"] += d["net_pnl"]
        m_["total_r"] += d["total_r"]
    monthly = [
        {**m_, "net_pnl": round(m_["net_pnl"], 2), "total_r": round(m_["total_r"], 2)}
        for m_ in sorted(month_map.values(), key=lambda x: x["month"])
    ]

    return {
        "kpis": {
            "total_trades": total,
            "payoff_ratio": round(payoff_ratio, 2),
            "recovery_factor": round(recovery_factor, 2),
            "max_consec_wins": max_cw,
            "avg_win_r": round(sum(win_rs_list) / len(win_rs_list), 2) if win_rs_list else None,
            "avg_loss_r": round(sum(loss_rs_list) / len(loss_rs_list), 2) if loss_rs_list else None,
            "best_trade": _trade_brief(best_trade),
            "worst_trade": _trade_brief(worst_trade),
            "wins": len(wins),
            "losses": len(losses),
            "win_rate": round(win_rate, 1),
            "net_pnl": round(net_pnl, 2),
            "gross_win": round(gross_win, 2),
            "gross_loss": round(gross_loss, 2),
            "profit_factor": round(profit_factor, 2),
            "expectancy_usd": round(expectancy_usd, 2),
            "expectancy_r": round(expectancy_r, 2),
            "total_r": round(total_r, 2),
            "avg_win": round(avg_win, 2),
            "avg_loss": round(avg_loss, 2),
            "max_dd_usd": round(max_dd, 2),
            "max_consec_losses": max_cl,
            "sharpe": round(sharpe, 2),
            "avg_hold_min": round((sum(durations) / len(durations) / 60.0), 1) if durations else 0.0,
            "avg_mfe_r": round(sum(mfe_vals) / len(mfe_vals), 2) if mfe_vals else None,
            "avg_mae_r": round(sum(mae_vals) / len(mae_vals), 2) if mae_vals else None,
            "avg_win_mae_r": round(sum(win_mae) / len(win_mae), 2) if win_mae else None,
            "avg_loss_mfe_r": round(sum(loss_mfe) / len(loss_mfe), 2) if loss_mfe else None,
            "avg_giveback_r": round(sum(givebacks) / len(givebacks), 2) if givebacks else None,
            "avg_win_capture_pct": round(sum(win_caps) / len(win_caps), 1) if win_caps else None,
            "avg_slippage_pips": round(sum(slips) / len(slips), 2) if slips else None,
            "avg_spread_pips": round(sum(spreads) / len(spreads), 2) if spreads else None,
        },
        "trade_curve": trade_curve,
        "by_strategy": strat_rows,
        "by_symbol": sym_rows,
        "by_exit_reason": exit_rows,
        "by_direction": dir_rows,
        "by_feature": feature_attribution,
        "feature_attribution": feature_attribution,
        "by_hour": list(by_hour.values()),
        "by_day": list(by_day.values()),
        "funnel_counts": funnel_counts,
        "skip_reasons": skip_rows,
        "management_stats": management_stats,
        "mfe_mae_points": mfe_mae_points,
        "daily_pnl": daily_pnl,
        "monthly": monthly,
        "r_distribution": r_hist,
        "insights": insights,
    }


def export_trades_csv(
    days: int = 365,
    magic: Optional[int] = None,
    symbol: Optional[str] = None,
) -> str:
    trades = get_trades(magic=magic, symbol=symbol, days=days, limit=10000)
    buf = io.StringIO()
    fields = [
        "position_id", "magic", "strategy", "symbol", "side", "volume",
        "entry_time", "exit_time", "duration_sec", "entry_price", "exit_price",
        "sl", "initial_sl", "tp", "gross_profit", "commission", "swap", "fee", "net_profit",
        "realized_r", "mfe_r", "mae_r", "mfe_usd", "mae_usd", "capture_efficiency", "giveback_r",
        "out_deals", "slippage_pips", "slippage_points", "spread_pips",
        "exit_reason", "comment", "context_json",
    ]
    w = csv.DictWriter(buf, fieldnames=fields, extrasaction="ignore")
    w.writeheader()
    for t in trades:
        w.writerow(t)
    return buf.getvalue()


def export_ml_dataset_jsonl(
    days: int = 365,
    magic: Optional[int] = None,
    symbol: Optional[str] = None,
) -> str:
    """Export ML/research-ready JSONL: closed trades joined with entry features & in-trade management timeline."""
    trades = get_trades(magic=magic, symbol=symbol, days=days, limit=5000)
    if not trades:
        return ""

    tickets = [int(t["position_id"]) for t in trades if int(t.get("position_id") or 0) > 0]
    timeline_by_ticket: dict[int, list[dict]] = {}
    if tickets:
        with _LOCK:
            conn = get_db()
            # Chunk IN queries safely under SQLite variable limit
            for i in range(0, len(tickets), 400):
                chunk = tickets[i : i + 400]
                placeholders = ",".join("?" for _ in chunk)
                rows = conn.execute(
                    f"""
                    SELECT ts_utc, severity, event, ticket, direction, reason, data_json
                    FROM activity_logs
                    WHERE ticket IN ({placeholders})
                    ORDER BY id ASC
                    """,
                    chunk,
                ).fetchall()
                for r in rows:
                    tk = int(r["ticket"])
                    try:
                        data_obj = json.loads(r["data_json"] or "{}")
                    except Exception:
                        data_obj = {}
                    timeline_by_ticket.setdefault(tk, []).append(
                        {
                            "ts_utc": r["ts_utc"],
                            "severity": r["severity"],
                            "event": r["event"],
                            "direction": r["direction"],
                            "reason": r["reason"],
                            "data": data_obj,
                        }
                    )

    out_lines: list[str] = []
    for t in trades:
        pid = int(t["position_id"])
        rec = dict(t)
        ctx_raw = rec.pop("context_json", "{}")
        try:
            rec["entry_telemetry"] = json.loads(ctx_raw or "{}")
        except Exception:
            rec["entry_telemetry"] = {}
        rec["features"] = _extract_features(ctx_raw)
        rec["lifecycle_events"] = timeline_by_ticket.get(pid, [])
        out_lines.append(json.dumps(rec, default=str))
    return "\n".join(out_lines) + "\n"
