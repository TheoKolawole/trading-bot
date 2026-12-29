from contextlib import asynccontextmanager
import logging
from pathlib import Path
from typing import Literal, Optional

from fastapi import Depends, FastAPI, HTTPException, Query, Request, Response, WebSocket, WebSocketDisconnect
from fastapi.responses import FileResponse, PlainTextResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from . import auth, config, db
from .bridge import MT5BridgeClient, bridge_manager

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s [%(name)s] %(message)s",
)
logger = logging.getLogger("trading_dashboard.api")

STATIC_DIR = Path(__file__).resolve().parent.parent / "static"


@asynccontextmanager
async def lifespan(_app: FastAPI):
    db.init_all_dbs()
    bridge_manager.start()
    try:
        yield
    finally:
        await bridge_manager.stop()


async def get_workspace_client(workspace: Optional[str] = Query(default=None)):
    try:
        client = bridge_manager.get(workspace)
    except KeyError:
        raise HTTPException(status_code=404, detail=f"Unknown portfolio workspace: {workspace}")
    with db.use_db(client.ws_cfg.db_path, client.ws_cfg.id):
        yield client


def _workspace_list_payload() -> list[dict]:
    return [
        {"id": w.id, "label": w.label, "description": w.description}
        for w in config.WORKSPACES
    ]


app = FastAPI(title="Trading Bot Command Center", version="1.0.0", docs_url=None, redoc_url=None, lifespan=lifespan)


@app.middleware("http")
async def security_headers_middleware(request: Request, call_next):
    resp: Response = await call_next(request)
    resp.headers["X-Frame-Options"] = "DENY"
    resp.headers["X-Content-Type-Options"] = "nosniff"
    resp.headers["Referrer-Policy"] = "no-referrer"
    resp.headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()"
    resp.headers["Content-Security-Policy"] = (
        "default-src 'self'; "
        "script-src 'self'; "
        "style-src 'self' 'unsafe-inline'; "
        "img-src 'self' data:; "
        "connect-src 'self' ws: wss:; "
        "frame-ancestors 'none'"
    )
    if request.url.path == "/" or request.url.path.startswith("/static/"):
        resp.headers["Cache-Control"] = "no-store, max-age=0"
    return resp


# --- Pydantic Request Schemas
class LoginRequest(BaseModel):
    username: str = Field(..., min_length=1, max_length=64)
    password: str = Field(..., min_length=1, max_length=128)


class PlaceTradeRequest(BaseModel):
    symbol: str = Field(..., min_length=3, max_length=24)
    side: Literal["BUY", "SELL"]
    order_type: Literal["MARKET", "BUY_LIMIT", "SELL_LIMIT", "BUY_STOP", "SELL_STOP"] = "MARKET"
    lot_mode: Literal["FIXED", "RISK_PCT"] = "RISK_PCT"
    lots: float = Field(default=0.01, gt=0.0, le=50.0)
    risk_pct: float = Field(default=0.5, gt=0.0, le=5.0)
    entry_price: float = Field(default=0.0, ge=0.0)
    sl_price: float = Field(default=0.0, ge=0.0)
    sl_pips: float = Field(default=0.0, ge=0.0)
    tp_price: float = Field(default=0.0, ge=0.0)
    tp_rr: float = Field(default=0.0, ge=0.0)
    comment: str = Field(default="Dash_Manual", max_length=28)


class ClosePositionRequest(BaseModel):
    close_pct: float = Field(default=100.0, gt=0.0, le=100.0)


class ModifyPositionRequest(BaseModel):
    sl: Optional[float] = Field(default=None, ge=0.0)
    tp: Optional[float] = Field(default=None, ge=0.0)


class MoveBERequest(BaseModel):
    lock_pips: float = Field(default=0.5, ge=0.0, le=50.0)


class FlattenRequest(BaseModel):
    confirm: str
    magic: int = 0


def _enforce_live_safety_or_403(state: dict, action: str, user: str, ip: str) -> None:
    acc = state.get("account") or {}
    if acc.get("trade_mode") == "REAL" and not config.DASHBOARD_ALLOW_LIVE_TRADING:
        msg = "REAL account execution blocked by DASHBOARD_ALLOW_LIVE_TRADING=false"
        db.log_audit(user, ip, action, False, msg)
        raise HTTPException(status_code=403, detail=msg)


# --- Health (unauthenticated for Docker healthcheck)
@app.get("/health")
async def health():
    return {"status": "ok"}


# --- Auth Endpoints
@app.post("/api/auth/login", dependencies=[Depends(auth.require_csrf)])
async def login(body: LoginRequest, request: Request, response: Response):
    ip = auth.get_client_ip(request)
    auth.check_rate_limit(ip)

    if not auth.verify_credentials(body.username, body.password):
        auth.record_login_failure(ip)
        db.log_audit(body.username, ip, "LOGIN", False, "Invalid credentials")
        raise HTTPException(status_code=401, detail="Invalid username or password")

    auth.clear_login_failures(ip)
    token = auth.create_session_token(body.username.strip())
    response.set_cookie(
        key=auth.COOKIE_NAME,
        value=token,
        max_age=config.SESSION_TTL_SECONDS,
        httponly=True,
        secure=config.DASHBOARD_SECURE_COOKIE,
        samesite="strict",
        path="/",
    )
    db.log_audit(body.username.strip(), ip, "LOGIN", True, "Session created")
    return {"ok": True, "username": body.username.strip()}


@app.post("/api/auth/logout", dependencies=[Depends(auth.require_csrf)])
async def logout(request: Request, response: Response, sess: dict = Depends(auth.require_auth)):
    ip = auth.get_client_ip(request)
    response.delete_cookie(key=auth.COOKIE_NAME, path="/")
    db.log_audit(sess["u"], ip, "LOGOUT", True, "Session ended")
    return {"ok": True}


@app.get("/api/auth/me")
async def auth_me(sess: dict = Depends(auth.require_auth)):
    return {
        "authenticated": True,
        "username": sess["u"],
        "allow_live_trading": config.DASHBOARD_ALLOW_LIVE_TRADING,
        "default_workspace": config.DEFAULT_WORKSPACE_ID,
        "workspaces": _workspace_list_payload(),
    }


@app.get("/api/workspaces")
async def api_workspaces(_sess: dict = Depends(auth.require_auth)):
    return {
        "default_workspace": config.DEFAULT_WORKSPACE_ID,
        "workspaces": _workspace_list_payload(),
    }


@app.get("/api/workspaces/summary")
async def api_workspaces_summary(_sess: dict = Depends(auth.require_auth)):
    """Lightweight live pulse across all configured portfolio workspaces."""
    out = []
    for w in config.WORKSPACES:
        client = bridge_manager.get(w.id)
        st = client.read_state_now()
        acc = st.get("account") or {}
        ctrls = st.get("controls") or {}
        pos = st.get("positions") or []
        pr = st.get("portfolio_risk") or {}
        out.append(
            {
                "id": w.id,
                "label": w.label,
                "description": w.description,
                "bridge_online": bool(st.get("bridge_online")),
                "global_paused": bool(ctrls.get("global_paused")),
                "trade_mode": acc.get("trade_mode") or "DEMO",
                "currency": acc.get("currency") or "USD",
                "balance": acc.get("balance"),
                "equity": acc.get("equity"),
                "floating_pnl": acc.get("profit"),
                "open_positions": len(pos),
                "current_risk_usd": pr.get("total_current_risk_usd"),
                "expected_profit_usd": pr.get("total_expected_profit_usd"),
            }
        )
    return {"workspaces": out}


# --- Overview, EAs & Analytics
@app.get("/api/overview")
async def api_overview(
    days: int = Query(default=90, ge=1, le=3650),
    client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    state = client.read_state_now()
    analytics = db.compute_analytics(days=days)
    equity_curve = db.get_equity_curve(days=days)
    recent_trades = db.enrich_trades_list(db.get_trades(days=days, limit=50))
    return {
        "workspace": client.ws_cfg.id,
        "workspace_label": client.ws_cfg.label,
        "state": state,
        "analytics": analytics,
        "equity_curve": equity_curve,
        "recent_trades": recent_trades,
        "strategies": config.strategies_for_workspace(client.ws_cfg.id),
    }


@app.get("/api/analytics")
async def api_analytics(
    days: int = Query(default=365, ge=1, le=3650),
    magic: Optional[int] = Query(default=None),
    symbol: Optional[str] = Query(default=None),
    client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    return {
        "workspace": client.ws_cfg.id,
        "analytics": db.compute_analytics(days=days, magic=magic, symbol=symbol),
        "trades": db.get_trades(magic=magic, symbol=symbol, days=days, limit=250),
        "equity_curve": db.get_equity_curve(days=days),
    }


@app.get("/api/trades")
async def api_trades(
    days: int = Query(default=90, ge=0, le=3650),
    magic: Optional[int] = Query(default=None),
    symbol: Optional[str] = Query(default=None),
    limit: int = Query(default=1000, ge=1, le=5000),
    enrich: bool = Query(default=True),
    _client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    """Closed-trade journal feed (newest first) used by the Journal tab."""
    rows = db.get_trades(magic=magic, symbol=symbol, days=days, limit=limit)
    return {
        "trades": db.enrich_trades_list(rows) if enrich else rows,
        "strategies": config.strategies_for_workspace(_client.ws_cfg.id),
    }


@app.get("/api/positions/{ticket}")
async def api_position_detail(
    ticket: int,
    client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    """Comprehensive live + historical detail for an open position (falls back to closed trade)."""
    state = client.read_state_now()
    detail = db.get_open_position_detail(ticket, state)
    if not detail:
        raise HTTPException(status_code=404, detail=f"Position #{ticket} not found")
    return detail


@app.get("/api/trades/{position_id}")
async def api_trade_detail(
    position_id: int,
    client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    """Comprehensive detail for a closed trade (falls back to open position if still live)."""
    detail = db.get_closed_trade_detail(position_id)
    if not detail:
        state = client.read_state_now()
        detail = db.get_open_position_detail(position_id, state)
    if not detail:
        raise HTTPException(status_code=404, detail=f"Trade #{position_id} not found")
    return detail


@app.get("/api/eas")
async def api_eas(
    client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    state = client.read_state_now()
    controls = state.get("controls") or {}
    global_paused = bool(controls.get("global_paused"))
    paused_map = controls.get("paused_magics") or {}
    hbs = state.get("heartbeats") or []
    positions = state.get("positions") or []
    analytics = db.compute_analytics(days=365)
    perf_map = {r["magic"]: r for r in analytics["by_strategy"]}

    ws_strategies = config.strategies_for_workspace(client.ws_cfg.id)
    eas_out = []
    known_magics = {int(s["magic"]) for s in ws_strategies}
    for s in ws_strategies:
        m = s["magic"]
        m_hbs = [h for h in hbs if int(h.get("magic") or 0) == m]
        m_pos = [p for p in positions if int(p.get("magic") or 0) == m]
        is_paused = global_paused or bool(paused_map.get(str(m), False))
        eas_out.append(
            {
                **s,
                "paused": is_paused,
                "individually_paused": bool(paused_map.get(str(m), False)),
                "instances": m_hbs,
                "online_charts": sum(1 for h in m_hbs if h.get("online")),
                "open_positions": len(m_pos),
                "floating_pnl": round(sum(float(p.get("profit") or 0.0) for p in m_pos), 2),
                "open_risk_usd": round(sum(float(p.get("current_risk_usd") or 0.0) for p in m_pos), 2),
                "expected_profit_usd": round(sum(float(p.get("expected_profit_usd") or 0.0) for p in m_pos), 2),
                "stats": perf_map.get(m, {}),
            }
        )
    # Also surface any live EA heartbeats whose magic is not statically listed
    for h in hbs:
        m = int(h.get("magic") or 0)
        if m <= 0 or m in known_magics:
            continue
        known_magics.add(m)
        m_hbs = [x for x in hbs if int(x.get("magic") or 0) == m]
        m_pos = [p for p in positions if int(p.get("magic") or 0) == m]
        is_paused = global_paused or bool(paused_map.get(str(m), False))
        eas_out.append(
            {
                "magic": m,
                "name": h.get("ea") or f"EA_{m}",
                "label": config.strategy_label(m),
                "family": "Discovered Live",
                "regime": h.get("reason") or h.get("symbol") or "",
                "default_tf": str(h.get("tf") or "").replace("PERIOD_", ""),
                "controllable": True,
                "paused": is_paused,
                "individually_paused": bool(paused_map.get(str(m), False)),
                "instances": m_hbs,
                "online_charts": sum(1 for x in m_hbs if x.get("online")),
                "open_positions": len(m_pos),
                "floating_pnl": round(sum(float(p.get("profit") or 0.0) for p in m_pos), 2),
                "stats": perf_map.get(m, {}),
            }
        )
    ws_id = client.ws_cfg.id
    eas_out.sort(
        key=lambda e: (
            0 if (e.get("online_charts", 0) > 0 or len(e.get("instances") or []) > 0) else 1,
            0 if (
                (ws_id == "apex" and e.get("family") == "Apex High-RR")
                or (ws_id == "lab2" and e.get("family") == "Lab2 High-RR")
                or (ws_id == "ict" and str(e.get("family", "")).startswith("ICT"))
            ) else 1,
        )
    )
    return {
        "workspace": client.ws_cfg.id,
        "global_paused": global_paused,
        "bridge_online": state.get("bridge_online", False),
        "eas": eas_out,
    }


# --- EA Pause / Resume Controls
@app.post("/api/eas/{magic}/pause", dependencies=[Depends(auth.require_csrf)])
async def pause_ea(
    magic: int,
    request: Request,
    client: MT5BridgeClient = Depends(get_workspace_client),
    sess: dict = Depends(auth.require_auth),
):
    ip = auth.get_client_ip(request)
    res = await client.send_command("PAUSE_EA", {"magic": magic})
    db.log_audit(sess["u"], ip, "PAUSE_EA", bool(res.get("ok")), str(res.get("message")), {"magic": magic})
    if not res.get("ok"):
        raise HTTPException(status_code=502, detail=res.get("message", "Bridge error"))
    return res


@app.post("/api/eas/{magic}/resume", dependencies=[Depends(auth.require_csrf)])
async def resume_ea(
    magic: int,
    request: Request,
    client: MT5BridgeClient = Depends(get_workspace_client),
    sess: dict = Depends(auth.require_auth),
):
    ip = auth.get_client_ip(request)
    res = await client.send_command("RESUME_EA", {"magic": magic})
    db.log_audit(sess["u"], ip, "RESUME_EA", bool(res.get("ok")), str(res.get("message")), {"magic": magic})
    if not res.get("ok"):
        raise HTTPException(status_code=502, detail=res.get("message", "Bridge error"))
    return res


@app.post("/api/eas/pause-all", dependencies=[Depends(auth.require_csrf)])
async def pause_all(
    request: Request,
    client: MT5BridgeClient = Depends(get_workspace_client),
    sess: dict = Depends(auth.require_auth),
):
    ip = auth.get_client_ip(request)
    res = await client.send_command("PAUSE_ALL", {})
    db.log_audit(sess["u"], ip, "PAUSE_ALL", bool(res.get("ok")), str(res.get("message")))
    if not res.get("ok"):
        raise HTTPException(status_code=502, detail=res.get("message", "Bridge error"))
    return res


@app.post("/api/eas/resume-all", dependencies=[Depends(auth.require_csrf)])
async def resume_all(
    request: Request,
    client: MT5BridgeClient = Depends(get_workspace_client),
    sess: dict = Depends(auth.require_auth),
):
    ip = auth.get_client_ip(request)
    res = await client.send_command("RESUME_ALL", {})
    db.log_audit(sess["u"], ip, "RESUME_ALL", bool(res.get("ok")), str(res.get("message")))
    if not res.get("ok"):
        raise HTTPException(status_code=502, detail=res.get("message", "Bridge error"))
    return res


# --- Trade Execution & Position Management
@app.post("/api/trade/place", dependencies=[Depends(auth.require_csrf)])
async def place_trade(
    body: PlaceTradeRequest,
    request: Request,
    client: MT5BridgeClient = Depends(get_workspace_client),
    sess: dict = Depends(auth.require_auth),
):
    ip = auth.get_client_ip(request)
    state = client.read_state_now()
    _enforce_live_safety_or_403(state, "PLACE_TRADE", sess["u"], ip)

    res = await client.send_command("PLACE_TRADE", body.model_dump())
    db.log_audit(sess["u"], ip, "PLACE_TRADE", bool(res.get("ok")), str(res.get("message")), body.model_dump())
    if not res.get("ok"):
        raise HTTPException(status_code=400, detail=res.get("message", "Trade failed"))
    return res


@app.post("/api/positions/{ticket}/close", dependencies=[Depends(auth.require_csrf)])
async def close_position(
    ticket: int,
    body: ClosePositionRequest,
    request: Request,
    client: MT5BridgeClient = Depends(get_workspace_client),
    sess: dict = Depends(auth.require_auth),
):
    ip = auth.get_client_ip(request)
    state = client.read_state_now()
    _enforce_live_safety_or_403(state, "CLOSE_POSITION", sess["u"], ip)

    res = await client.send_command("CLOSE_POSITION", {"ticket": ticket, "close_pct": body.close_pct})
    db.log_audit(
        sess["u"], ip, "CLOSE_POSITION", bool(res.get("ok")), str(res.get("message")),
        {"ticket": ticket, "close_pct": body.close_pct},
    )
    if not res.get("ok"):
        raise HTTPException(status_code=400, detail=res.get("message", "Close failed"))
    return res


@app.post("/api/positions/{ticket}/modify", dependencies=[Depends(auth.require_csrf)])
async def modify_position(
    ticket: int,
    body: ModifyPositionRequest,
    request: Request,
    client: MT5BridgeClient = Depends(get_workspace_client),
    sess: dict = Depends(auth.require_auth),
):
    ip = auth.get_client_ip(request)
    state = client.read_state_now()
    _enforce_live_safety_or_403(state, "MODIFY_POSITION", sess["u"], ip)

    params = {"ticket": ticket}
    if body.sl is not None:
        params["sl"] = body.sl
    if body.tp is not None:
        params["tp"] = body.tp
    res = await client.send_command("MODIFY_POSITION", params)
    db.log_audit(sess["u"], ip, "MODIFY_POSITION", bool(res.get("ok")), str(res.get("message")), params)
    if not res.get("ok"):
        raise HTTPException(status_code=400, detail=res.get("message", "Modify failed"))
    return res


@app.post("/api/positions/{ticket}/be", dependencies=[Depends(auth.require_csrf)])
async def move_be(
    ticket: int,
    body: MoveBERequest,
    request: Request,
    client: MT5BridgeClient = Depends(get_workspace_client),
    sess: dict = Depends(auth.require_auth),
):
    ip = auth.get_client_ip(request)
    state = client.read_state_now()
    _enforce_live_safety_or_403(state, "MOVE_BE", sess["u"], ip)

    res = await client.send_command("MOVE_BE", {"ticket": ticket, "lock_pips": body.lock_pips})
    db.log_audit(
        sess["u"], ip, "MOVE_BE", bool(res.get("ok")), str(res.get("message")),
        {"ticket": ticket, "lock_pips": body.lock_pips},
    )
    if not res.get("ok"):
        raise HTTPException(status_code=400, detail=res.get("message", "BE move failed"))
    return res


@app.post("/api/orders/{ticket}/cancel", dependencies=[Depends(auth.require_csrf)])
async def cancel_order(
    ticket: int,
    request: Request,
    client: MT5BridgeClient = Depends(get_workspace_client),
    sess: dict = Depends(auth.require_auth),
):
    ip = auth.get_client_ip(request)
    state = client.read_state_now()
    _enforce_live_safety_or_403(state, "CANCEL_ORDER", sess["u"], ip)

    res = await client.send_command("CANCEL_ORDER", {"ticket": ticket})
    db.log_audit(sess["u"], ip, "CANCEL_ORDER", bool(res.get("ok")), str(res.get("message")), {"ticket": ticket})
    if not res.get("ok"):
        raise HTTPException(status_code=400, detail=res.get("message", "Cancel failed"))
    return res


@app.post("/api/emergency/flatten", dependencies=[Depends(auth.require_csrf)])
async def emergency_flatten(
    body: FlattenRequest,
    request: Request,
    client: MT5BridgeClient = Depends(get_workspace_client),
    sess: dict = Depends(auth.require_auth),
):
    ip = auth.get_client_ip(request)
    if body.confirm.strip().upper() != "FLATTEN":
        raise HTTPException(status_code=400, detail="Type FLATTEN to confirm emergency close.")
    state = client.read_state_now()
    _enforce_live_safety_or_403(state, "FLATTEN_ALL", sess["u"], ip)

    res = await client.send_command("FLATTEN_ALL", {"magic": body.magic}, timeout_sec=12.0)
    db.log_audit(sess["u"], ip, "FLATTEN_ALL", bool(res.get("ok")), str(res.get("message")), {"magic": body.magic})
    if not res.get("ok"):
        raise HTTPException(status_code=502, detail=res.get("message", "Flatten failed"))
    return res


# --- Detailed Activity Logs, MT5 Native Logs, Audit Logs & Data Exports
@app.get("/api/logs")
async def api_logs(
    event: Optional[str] = Query(default=None),
    severity: Optional[str] = Query(default=None),
    level: Optional[str] = Query(default=None),
    magic: Optional[int] = Query(default=None),
    symbol: Optional[str] = Query(default=None),
    ticket: Optional[int] = Query(default=None),
    search: Optional[str] = Query(default=None),
    days: int = Query(default=0, ge=0, le=3650),
    limit: int = Query(default=200, ge=1, le=1000),
    _client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    sev = severity or level
    return {
        "logs": db.get_activity_logs(
            event=event,
            severity=sev,
            magic=magic,
            symbol=symbol,
            ticket=ticket,
            days=days,
            search=search,
            limit=limit,
        ),
        "facets": db.get_log_facets(days=days if days > 0 else 30),
    }


@app.get("/api/logs/mt5")
async def api_mt5_logs(
    source: Literal["experts", "terminal"] = Query(default="experts"),
    filename: Optional[str] = Query(default=None),
    search: Optional[str] = Query(default=None),
    lines: int = Query(default=200, ge=10, le=1000),
    client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    return client.read_mt5_logs(source=source, filename=filename, lines=lines, search=search)


@app.get("/api/telemetry/health")
async def api_telemetry_health(
    client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    return client.get_telemetry_health()


@app.get("/api/audit")
async def api_audit(
    limit: int = Query(default=100, ge=1, le=500),
    _client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    return {"audit": db.get_audit_logs(limit=limit)}


@app.get("/api/trades/export.csv")
async def export_trades_csv(
    days: int = Query(default=365, ge=1, le=3650),
    magic: Optional[int] = Query(default=None),
    symbol: Optional[str] = Query(default=None),
    _client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    csv_text = db.export_trades_csv(days=days, magic=magic, symbol=symbol)
    return PlainTextResponse(
        content=csv_text,
        media_type="text/csv",
        headers={"Content-Disposition": "attachment; filename=trading_bot_trades.csv"},
    )


@app.get("/api/dataset/export.jsonl")
async def export_dataset_jsonl(
    days: int = Query(default=365, ge=1, le=3650),
    magic: Optional[int] = Query(default=None),
    symbol: Optional[str] = Query(default=None),
    _client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    jsonl_text = db.export_ml_dataset_jsonl(days=days, magic=magic, symbol=symbol)
    return PlainTextResponse(
        content=jsonl_text,
        media_type="application/x-ndjson",
        headers={"Content-Disposition": "attachment; filename=trading_bot_ml_dataset.jsonl"},
    )


@app.get("/api/logs/export.json")
async def export_logs_json(
    event: Optional[str] = Query(default=None),
    severity: Optional[str] = Query(default=None),
    level: Optional[str] = Query(default=None),
    magic: Optional[int] = Query(default=None),
    symbol: Optional[str] = Query(default=None),
    days: int = Query(default=0, ge=0, le=3650),
    limit: int = Query(default=2000, ge=1, le=10000),
    _client: MT5BridgeClient = Depends(get_workspace_client),
    _sess: dict = Depends(auth.require_auth),
):
    sev = severity or level
    return {
        "exported_logs": db.get_activity_logs(
            event=event, severity=sev, magic=magic, symbol=symbol, days=days, limit=limit
        )
    }


# --- Authenticated Live WebSocket Stream
@app.websocket("/ws/live")
async def ws_live(ws: WebSocket):
    sess = auth.verify_ws_auth(ws)
    if not sess:
        await ws.close(code=4401)
        return
    workspace_id = ws.query_params.get("workspace")
    try:
        client = bridge_manager.get(workspace_id)
    except KeyError:
        await ws.close(code=4404)
        return
    await ws.accept()
    client.register_ws(ws)
    try:
        # Send immediate initial snapshot
        await ws.send_json({"type": "state", "data": client.read_state_now()})
        while True:
            # Keepalive / ignore pings
            await ws.receive_text()
    except WebSocketDisconnect:
        pass
    except Exception:
        pass
    finally:
        client.unregister_ws(ws)


# --- Static SPA Frontend
app.mount("/static", StaticFiles(directory=str(STATIC_DIR)), name="static")


@app.get("/")
async def serve_index():
    return FileResponse(STATIC_DIR / "index.html")
