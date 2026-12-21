import base64
import hashlib
import hmac
import json
import secrets
import time
from collections import defaultdict, deque
from typing import Optional

from fastapi import Cookie, Header, HTTPException, Request, WebSocket

from . import config

COOKIE_NAME = "tbot_session"
_RUNTIME_SECRET = config.DASHBOARD_SESSION_SECRET or secrets.token_hex(32)

# Sliding-window brute-force limiter: max 5 failed logins per IP per 15 minutes
_FAILED_LOGINS: dict[str, deque[float]] = defaultdict(deque)
MAX_FAILURES = 5
WINDOW_SECONDS = 900


def get_client_ip(request: Request) -> str:
    real_ip = request.headers.get("x-real-ip")
    if real_ip:
        return real_ip.strip()
    fwd = request.headers.get("x-forwarded-for")
    if fwd:
        return fwd.split(",")[0].strip()
    return request.client.host if request.client else "unknown"


def check_rate_limit(ip: str) -> None:
    now = time.time()
    q = _FAILED_LOGINS[ip]
    while q and (now - q[0]) > WINDOW_SECONDS:
        q.popleft()
    if len(q) >= MAX_FAILURES:
        retry_after = int(WINDOW_SECONDS - (now - q[0])) + 1
        raise HTTPException(
            status_code=429,
            detail=f"Too many failed login attempts. Try again in {retry_after}s.",
        )


def record_login_failure(ip: str) -> None:
    _FAILED_LOGINS[ip].append(time.time())


def clear_login_failures(ip: str) -> None:
    _FAILED_LOGINS.pop(ip, None)


def hash_password(password: str, salt_hex: Optional[str] = None) -> str:
    salt = bytes.fromhex(salt_hex) if salt_hex else secrets.token_bytes(16)
    dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, 200_000)
    return f"pbkdf2_sha256:200000:{salt.hex()}:{dk.hex()}"


def verify_credentials(username: str, password: str) -> bool:
    if not hmac.compare_digest(username.strip(), config.DASHBOARD_USERNAME):
        return False

    if config.DASHBOARD_PASSWORD_HASH:
        try:
            sep = ":" if ":" in config.DASHBOARD_PASSWORD_HASH else "$"
            algo, iters_s, salt_hex, expected_hex = config.DASHBOARD_PASSWORD_HASH.split(sep, 3)
            if algo != "pbkdf2_sha256":
                return False
            dk = hashlib.pbkdf2_hmac(
                "sha256", password.encode("utf-8"), bytes.fromhex(salt_hex), int(iters_s)
            )
            return hmac.compare_digest(dk.hex(), expected_hex)
        except Exception:
            return False

    if not config.DASHBOARD_PASSWORD:
        return False
    return hmac.compare_digest(password, config.DASHBOARD_PASSWORD)


def _sign(payload_b64: str) -> str:
    return hmac.new(
        _RUNTIME_SECRET.encode("utf-8"),
        payload_b64.encode("ascii"),
        hashlib.sha256,
    ).hexdigest()


def create_session_token(username: str) -> str:
    payload = {
        "u": username,
        "iat": int(time.time()),
        "exp": int(time.time()) + config.SESSION_TTL_SECONDS,
        "n": secrets.token_hex(8),
    }
    raw = json.dumps(payload, separators=(",", ":")).encode("utf-8")
    b64 = base64.urlsafe_b64encode(raw).decode("ascii")
    return f"{b64}.{_sign(b64)}"


def verify_session_token(token: Optional[str]) -> Optional[dict]:
    if not token or "." not in token:
        return None
    try:
        b64, sig = token.rsplit(".", 1)
        if not hmac.compare_digest(_sign(b64), sig):
            return None
        data = json.loads(base64.urlsafe_b64decode(b64.encode("ascii")).decode("utf-8"))
        if int(data.get("exp", 0)) < int(time.time()):
            return None
        return data
    except Exception:
        return None


def require_auth(tbot_session: Optional[str] = Cookie(default=None)) -> dict:
    sess = verify_session_token(tbot_session)
    if not sess:
        raise HTTPException(status_code=401, detail="Authentication required")
    return sess


def require_csrf(
    request: Request,
    x_requested_with: Optional[str] = Header(default=None),
) -> None:
    if request.method in ("POST", "PUT", "PATCH", "DELETE"):
        if x_requested_with != "TradingDashboard":
            raise HTTPException(status_code=403, detail="Missing CSRF guard header")


def verify_ws_auth(ws: WebSocket) -> Optional[dict]:
    token = ws.cookies.get(COOKIE_NAME)
    return verify_session_token(token)
