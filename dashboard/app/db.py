import csv
import io
import json
import math
import sqlite3
import threading
import time
from datetime import datetime, timezone
from typing import Any, Optional

from . import config

_LOCK = threading.RLock()


def _connect() -> sqlite3.Connection:
    config.DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(config.DB_PATH), check_same_thread=False, timeout=15.0)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL;")
    conn.execute("PRAGMA synchronous=NORMAL;")
    conn.execute("PRAGMA foreign_keys=ON;")
    return conn


_CONN: Optional[sqlite3.Connection] = None


def get_db() -> sqlite3.Connection:
    global _CONN
    with _LOCK:
        if _CONN is None:
            _CONN = _connect()
            _init_schema(_CONN)
        return _CONN


def _init_schema(conn: sqlite3.Connection) -> None:
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS trades (
            position_id     INTEGER PRIMARY KEY,
            magic           INTEGER NOT NULL DEFAULT 0,
            strategy        TEXT NOT NULL DEFAULT '',
            symbol          TEXT NOT NULL DEFAULT '',
            side            TEXT NOT NULL DEFAULT '',
            volume          REAL NOT NULL DEFAULT 0,
            entry_price     REAL NOT NULL DEFAULT 0,
            exit_price      REAL NOT NULL DEFAULT 0,
            sl              REAL NOT NULL DEFAULT 0,
            tp              REAL NOT NULL DEFAULT 0,
            entry_time      TEXT NOT NULL DEFAULT '',
            exit_time       TEXT NOT NULL DEFAULT '',
            entry_epoch     INTEGER NOT NULL DEFAULT 0,
            exit_epoch      INTEGER NOT NULL DEFAULT 0,
            duration_sec    INTEGER NOT NULL DEFAULT 0,
            gross_profit    REAL NOT NULL DEFAULT 0,
            commission      REAL NOT NULL DEFAULT 0,
            swap            REAL NOT NULL DEFAULT 0,
            net_profit      REAL NOT NULL DEFAULT 0,
            realized_r      REAL NOT NULL DEFAULT 0,
            mfe_r           REAL,
            mae_r           REAL,
            slippage_pips   REAL,
            spread_pips     REAL,
            exit_reason     TEXT NOT NULL DEFAULT '',
            comment         TEXT NOT NULL DEFAULT '',
            context_json    TEXT NOT NULL DEFAULT '{}'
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
            event           TEXT NOT NULL,
            magic           INTEGER NOT NULL DEFAULT 0,
            ea              TEXT NOT NULL DEFAULT '',
            symbol          TEXT NOT NULL DEFAULT '',
            tf              TEXT NOT NULL DEFAULT '',
            direction       TEXT NOT NULL DEFAULT '',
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
            spread_pips     REAL,
            context_json    TEXT NOT NULL DEFAULT '{}',
            ts_epoch        INTEGER NOT NULL DEFAULT 0
        );
        """
    )
    conn.commit()


def _parse_iso_epoch(ts_str: str) -> int:
    if not ts_str:
        return int(time.time())
    try:
        dt = datetime.fromisoformat(ts_str.replace("Z", "+00:00"))
        return int(dt.timestamp())
    except Exception:
        return int(time.time())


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
        # Keep last 50,000 snapshots (~months of granular data)
        conn.execute(
            """
            DELETE FROM equity_snapshots
            WHERE id NOT IN (SELECT id FROM equity_snapshots ORDER BY id DESC LIMIT 50000)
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

            # Pull any open-trade slippage/context metadata captured on entry
            meta = conn.execute(
                "SELECT slippage_pips, spread_pips, context_json FROM open_trade_meta WHERE ticket = ?",
                (pos_id,),
            ).fetchone()
            slip_meta = meta["slippage_pips"] if meta else None
            sp_meta = meta["spread_pips"] if meta else None
            ctx_meta = meta["context_json"] if meta else "{}"

            conn.execute(
                """
                INSERT INTO trades (
                    position_id, magic, strategy, symbol, side, volume,
                    entry_price, exit_price, sl, tp, entry_time, exit_time,
                    entry_epoch, exit_epoch, duration_sec,
                    gross_profit, commission, swap, net_profit, realized_r,
                    slippage_pips, spread_pips, exit_reason, comment, context_json
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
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
                    net_profit = excluded.net_profit,
                    realized_r = CASE WHEN trades.realized_r = 0 THEN excluded.realized_r ELSE trades.realized_r END,
                    exit_reason = CASE WHEN excluded.exit_reason != '' THEN excluded.exit_reason ELSE trades.exit_reason END,
                    slippage_pips = COALESCE(trades.slippage_pips, excluded.slippage_pips),
                    spread_pips = COALESCE(trades.spread_pips, excluded.spread_pips)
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
                    float(t.get("tp") or 0.0),
                    str(t.get("entry_time") or ""),
                    str(t.get("exit_time") or ""),
                    int(t.get("entry_epoch") or 0),
                    int(t.get("exit_epoch") or 0),
                    int(t.get("duration_sec") or 0),
                    float(t.get("gross_profit") or 0.0),
                    float(t.get("commission") or 0.0),
                    float(t.get("swap") or 0.0),
                    float(t.get("net_profit") or 0.0),
                    float(t.get("realized_r") or 0.0),
                    slip_meta,
                    sp_meta,
                    str(t.get("exit_reason") or ""),
                    str(t.get("comment") or ""),
                    ctx_meta,
                ),
            )
            count += 1
        conn.commit()
    return count


def ingest_event_record(rec: dict) -> None:
    event = str(rec.get("event") or "INFO")
    ts_utc = str(rec.get("ts_utc") or datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))
    ts_srv = str(rec.get("ts_server") or "")
    ts_ep = _parse_iso_epoch(ts_utc)
    magic = int(rec.get("magic") or 0)
    ea = str(rec.get("ea") or config.strategy_label(magic))
    symbol = str(rec.get("symbol") or "")
    tf = str(rec.get("tf") or "")
    direction = str(rec.get("direction") or "")
    reason = str(rec.get("reason") or "")
    data = rec.get("data") if isinstance(rec.get("data"), dict) else {}
    data_str = json.dumps(data, default=str)

    with _LOCK:
        conn = get_db()
        conn.execute(
            """
            INSERT INTO activity_logs (ts_utc, ts_server, ts_epoch, event, magic, ea, symbol, tf, direction, reason, data_json)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (ts_utc, ts_srv, ts_ep, event, magic, ea, symbol, tf, direction, reason, data_str),
        )

        # Enrich open/closed trade telemetry (slippage, spread, MFE/MAE)
        if event == "TRADE_OPENED" and data.get("ticket"):
            tk = int(data["ticket"])
            conn.execute(
                """
                INSERT OR REPLACE INTO open_trade_meta (ticket, slippage_pips, spread_pips, context_json, ts_epoch)
                VALUES (?, ?, ?, ?, ?)
                """,
                (
                    tk,
                    data.get("slippage_pips"),
                    data.get("spread_pips"),
                    data_str,
                    ts_ep,
                ),
            )
        elif event == "TRADE_CLOSED" and data.get("position_id"):
            pid = int(data["position_id"])
            conn.execute(
                """
                UPDATE trades
                SET mfe_r = COALESCE(?, mfe_r),
                    mae_r = COALESCE(?, mae_r),
                    realized_r = CASE WHEN ? != 0 THEN ? ELSE realized_r END,
                    exit_reason = CASE WHEN ? != '' THEN ? ELSE exit_reason END
                WHERE position_id = ?
                """,
                (
                    data.get("mfe_r"),
                    data.get("mae_r"),
                    float(data.get("realized_r") or 0.0),
                    float(data.get("realized_r") or 0.0),
                    str(data.get("close_reason") or ""),
                    str(data.get("close_reason") or ""),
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
    # Downsample to <= 400 points for crisp frontend rendering
    if len(pts) > 400:
        step = len(pts) / 400.0
        pts = [pts[int(i * step)] for i in range(399)] + [pts[-1]]
    return pts


def get_activity_logs(
    event: Optional[str] = None,
    magic: Optional[int] = None,
    symbol: Optional[str] = None,
    search: Optional[str] = None,
    limit: int = 200,
) -> list[dict]:
    q = "SELECT * FROM activity_logs WHERE 1=1"
    params: list[Any] = []
    if event:
        q += " AND event = ?"
        params.append(event)
    if magic is not None:
        q += " AND magic = ?"
        params.append(magic)
    if symbol:
        q += " AND symbol = ?"
        params.append(symbol)
    if search:
        q += " AND (reason LIKE ? OR ea LIKE ? OR symbol LIKE ? OR data_json LIKE ?)"
        like = f"%{search}%"
        params.extend([like, like, like, like])
    q += " ORDER BY id DESC LIMIT ?"
    params.append(limit)
    with _LOCK:
        rows = get_db().execute(q, params).fetchall()
    out = []
    for r in rows:
        d = dict(r)
        try:
            d["data"] = json.loads(d.pop("data_json", "{}"))
        except Exception:
            d["data"] = {}
        out.append(d)
    return out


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

    # Sharpe estimate per trade
    sharpe = 0.0
    if total >= 3:
        pnls = [t["net_profit"] for t in trades_asc]
        mean_p = sum(pnls) / total
        var = sum((x - mean_p) ** 2 for x in pnls) / (total - 1)
        std = math.sqrt(var)
        if std > 0:
            sharpe = (mean_p / std) * math.sqrt(min(total, 252))

    # MFE / MAE & Slippage stats
    mfe_vals = [t["mfe_r"] for t in trades_asc if t["mfe_r"] is not None]
    mae_vals = [t["mae_r"] for t in trades_asc if t["mae_r"] is not None]
    win_mfe = [t["mfe_r"] for t in wins if t["mfe_r"] is not None]
    loss_mfe = [t["mfe_r"] for t in losses if t["mfe_r"] is not None]
    win_mae = [t["mae_r"] for t in wins if t["mae_r"] is not None]
    slips = [t["slippage_pips"] for t in trades_asc if t["slippage_pips"] is not None]
    durations = [t["duration_sec"] for t in trades_asc if t["duration_sec"] > 0]

    # Breakdown by Strategy
    by_strat: dict[int, dict] = {}
    for s in config.STRATEGIES:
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

    # Signal Funnel & Skip Analytics from activity_logs
    since_ep = int(time.time()) - days * 86400 if days > 0 else 0
    with _LOCK:
        conn = get_db()
        ev_rows = conn.execute(
            """
            SELECT event, reason, COUNT(*) as cnt
            FROM activity_logs
            WHERE ts_epoch >= ?
            GROUP BY event, reason
            ORDER BY cnt DESC
            """,
            (since_ep,),
        ).fetchall()

    funnel_counts: dict[str, int] = {}
    skip_reasons: dict[str, int] = {}
    for r in ev_rows:
        ev = r["event"]
        funnel_counts[ev] = funnel_counts.get(ev, 0) + int(r["cnt"])
        if ev == "SETUP_SKIPPED":
            code = (r["reason"] or "OTHER").split(":")[0].strip()
            skip_reasons[code] = skip_reasons.get(code, 0) + int(r["cnt"])

    skip_rows = [{"reason": k, "count": v} for k, v in sorted(skip_reasons.items(), key=lambda x: -x[1])]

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

    # Automated Learning Insights
    insights: list[dict] = []
    if total == 0:
        insights.append(
            {
                "level": "info",
                "title": "Collecting Baseline Telemetry",
                "text": "No closed trades recorded in the selected window yet. Keep Dashboard_Bridge_EA attached so every signal, skip, fill slippage, and MFE/MAE excursion is logged automatically.",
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
        if win_mfe and r_vals:
            avg_wmfe = sum(win_mfe) / len(win_mfe)
            avg_win_r = sum(t["realized_r"] for t in wins if t["realized_r"] > 0) / max(1, len([t for t in wins if t["realized_r"] > 0]))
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
    armed = funnel_counts.get("SETUP_ARMED", 0)
    expired = skip_reasons.get("RETEST_EXPIRED", 0)
    if armed >= 5 and expired / armed >= 0.55:
        insights.append(
            {
                "level": "tip",
                "title": f"High Retest Expiration Rate ({expired}/{armed} Armed Setups)",
                "text": "Over 55% of armed ICT setups expired before printing a retest close. Compare InpRetestExpiryBars=14 or testing Limit Near Edge on the affected pair.",
            }
        )

    return {
        "kpis": {
            "total_trades": total,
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
            "avg_slippage_pips": round(sum(slips) / len(slips), 2) if slips else None,
        },
        "trade_curve": trade_curve,
        "by_strategy": strat_rows,
        "by_symbol": sym_rows,
        "by_hour": list(by_hour.values()),
        "by_day": list(by_day.values()),
        "funnel_counts": funnel_counts,
        "skip_reasons": skip_rows,
        "mfe_mae_points": mfe_mae_points,
        "insights": insights,
    }


def export_trades_csv(days: int = 365) -> str:
    trades = get_trades(days=days, limit=10000)
    buf = io.StringIO()
    fields = [
        "position_id", "magic", "strategy", "symbol", "side", "volume",
        "entry_time", "exit_time", "duration_sec", "entry_price", "exit_price",
        "sl", "tp", "gross_profit", "commission", "swap", "net_profit",
        "realized_r", "mfe_r", "mae_r", "slippage_pips", "spread_pips",
        "exit_reason", "comment",
    ]
    w = csv.DictWriter(buf, fieldnames=fields, extrasaction="ignore")
    w.writeheader()
    for t in trades:
        w.writerow(t)
    return buf.getvalue()
