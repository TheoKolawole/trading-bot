#!/usr/bin/env python3
"""
Headless MT5 Strategy Tester Automation Runner for forex-mt5-lab ONLY.

Fail-closed isolation invariants:
  - Requires CONTAINER_NAME=forex-mt5-lab explicitly in environment.
  - Never references forex-mt5-suite or /home/trading/bots/trading-bot.
  - Enforces strict 1-at-a-time concurrency via flock.
  - Executes inside /config/mt5_tester_work (same-volume hardlink mirror) with
    ShutdownTerminal=1 so docker/start.sh's live terminal watchdog is undisturbed.
  - Supports Model=1 screening and explicit two-pass Optimization=0 Model=4
    (IS: 2023.12.21-2025.12.20, OOS: 2025.12.21-2026.12.20).
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import shlex
import subprocess
import sys
from typing import Any

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from parse_report import ReportParseError, ReportValidationError, format_summary, parse_report

LAB_CONTAINER = "forex-mt5-lab"
MT5_DIR = "/config/.wine/drive_c/Program Files/MetaTrader 5"
WORK_DIR = "/config/mt5_tester_work"
LOCK_PATH = "/tmp/forex_mt5_lab_tester.lock"

IS_FROM = "2023.12.21"
IS_TO = "2025.12.20"
OOS_FROM = "2025.12.21"
OOS_TO = "2026.12.20"


class TesterRunnerError(Exception):
    """Raised on isolation failure, container errors, or MT5 execution failure."""


def enforce_lab_isolation() -> None:
    cname = os.environ.get("CONTAINER_NAME", "")
    if cname != LAB_CONTAINER:
        raise TesterRunnerError(
            f"Fail-closed: CONTAINER_NAME must be '{LAB_CONTAINER}' (got '{cname or '<unset>'}')."
        )


def _run_cmd(cmd: list[str], *, input_bytes: bytes | None = None, timeout: int = 120) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(cmd, input=input_bytes, capture_output=True, timeout=timeout)


def _docker_exec(script: str, *, timeout: int = 120) -> subprocess.CompletedProcess[bytes]:
    return _run_cmd(
        ["docker", "exec", "-i", LAB_CONTAINER, "bash", "-s"],
        input_bytes=script.encode("utf-8"),
        timeout=timeout,
    )


def ensure_container_running() -> None:
    res = _run_cmd(["docker", "ps", "--format", "{{.Names}}"], timeout=15)
    if res.returncode != 0:
        raise TesterRunnerError(f"docker ps failed: {res.stderr.decode(errors='replace')}")
    names = {ln.strip() for ln in res.stdout.decode(errors="replace").splitlines() if ln.strip()}
    if LAB_CONTAINER not in names:
        raise TesterRunnerError(f"Container '{LAB_CONTAINER}' is not running.")


def sync_tester_workspace() -> None:
    """
    Create or refresh /config/mt5_tester_work inside forex-mt5-lab without disturbing
    the live terminal or wiping cached tick/bar history in mt5_tester_work/Bases.
    """
    script = f"""set -euo pipefail
MT5={shlex.quote(MT5_DIR)}
WORK={shlex.quote(WORK_DIR)}
if [ ! -f "$MT5/terminal64.exe" ]; then
    echo "ERROR: Live MT5 not found at $MT5" >&2
    exit 1
fi
if [ ! -d "$WORK" ] || [ ! -f "$WORK/terminal64.exe" ]; then
    rm -rf "$WORK"
    mkdir -p "$WORK"
    cp -al "$MT5"/* "$WORK"/
    rm -rf "$WORK/Config" "$WORK/Bases" "$WORK/logs" "$WORK/Tester" "$WORK/Profiles" "$WORK/MQL5"
    cp -a "$MT5/Config" "$WORK/Config"
    cp -a "$MT5/Bases" "$WORK/Bases"
    cp -a "$MT5/Profiles" "$WORK/Profiles"
    cp -a "$MT5/MQL5" "$WORK/MQL5"
    mkdir -p "$WORK/logs" "$WORK/Tester"
else
    # Refresh Config auth/servers if Exness-MT5Trial9 not yet present in WORK/Bases
    if [ ! -d "$WORK/Bases/Exness-MT5Trial9" ] && [ -d "$MT5/Bases/Exness-MT5Trial9" ]; then
        cp -a "$MT5/Config/." "$WORK/Config/"
        cp -a "$MT5/Bases/Exness-MT5Trial9" "$WORK/Bases/Exness-MT5Trial9"
    else
        # Always keep servers.dat & accounts.dat synced if updated
        [ -f "$MT5/Config/servers.dat" ] && cp -f "$MT5/Config/servers.dat" "$WORK/Config/servers.dat"
        [ -f "$MT5/Config/accounts.dat" ] && cp -f "$MT5/Config/accounts.dat" "$WORK/Config/accounts.dat" || true
    fi
    # Always refresh compiled EAs, includes, and presets (--remove-destination avoids hardlink collisions)
    mkdir -p "$WORK/MQL5/Experts" "$WORK/MQL5/Include" "$WORK/MQL5/Presets" "$WORK/MQL5/Profiles/Tester"
    cp -rf --remove-destination "$MT5/MQL5/Experts/." "$WORK/MQL5/Experts/"
    cp -rf --remove-destination "$MT5/MQL5/Include/." "$WORK/MQL5/Include/"
    cp -rf --remove-destination "$MT5/MQL5/Presets/." "$WORK/MQL5/Presets/"
    cp -rf --remove-destination "$MT5/MQL5/Profiles/Tester/." "$WORK/MQL5/Profiles/Tester/"
    mkdir -p "$WORK/logs" "$WORK/Tester"
fi
"""
    res = _docker_exec(script, timeout=120)
    if res.returncode != 0:
        raise TesterRunnerError(
            f"Failed syncing tester workspace:\n{res.stdout.decode(errors='replace')}\n{res.stderr.decode(errors='replace')}"
        )


def build_tester_ini(
    *,
    expert: str,
    symbol: str,
    timeframe: str,
    model: int,
    from_date: str,
    to_date: str,
    report_name: str,
    preset: str = "",
    deposit: int = 10000,
    currency: str = "USD",
    leverage: int = 100,
    execution_mode: int = 0,
    login: str = "492081756",
    password: str = "@Test1234",
    server: str = "Exness-MT5Trial9",
) -> bytes:
    """Build UTF-16LE BOM tester.ini bytes with CRLF line endings."""
    clean_expert = expert.strip()
    # MT5 already resolves relative to MQL5\Experts\; strip redundant prefix if passed
    for prefix in ("Experts\\", "Experts/", "MQL5\\Experts\\", "MQL5/Experts/"):
        if clean_expert.startswith(prefix):
            clean_expert = clean_expert[len(prefix) :]
            break

    lines = [
        "[Common]",
        f"Login={login}",
        f"Password={password}",
        f"Server={server}",
        "KeepPrivate=1",
        "NewsEnable=1",
        "[Tester]",
        f"Expert={clean_expert}",
    ]
    if preset:
        lines.append(f"ExpertParameters={os.path.basename(preset)}")
    lines.extend(
        [
            f"Symbol={symbol}",
            f"Period={timeframe}",
            f"Model={model}",
            f"ExecutionMode={execution_mode}",
            "Optimization=0",
            f"FromDate={from_date}",
            f"ToDate={to_date}",
            f"Deposit={deposit}",
            f"Currency={currency}",
            f"Leverage={leverage}",
            f"Report={report_name}",
            "ReplaceReport=1",
            "ShutdownTerminal=1",
            "",
        ]
    )
    text = "\r\n".join(lines)
    return b"\xff\xfe" + text.encode("utf-16-le")


def _safe_slug(s: str) -> str:
    return re.sub(r"[^A-Za-z0-9._-]+", "_", s).strip("_")


def build_run_script(
    *,
    work_dir: str,
    report_rel: str,
    stem: str,
    ini_b64: str,
    timeout_sec: int,
) -> str:
    """Build the bash script executed inside forex-mt5-lab for a single tester run."""
    return f"""set -euo pipefail
WORK={shlex.quote(work_dir)}
rm -f "$WORK/{report_rel}" "$WORK/{stem}"*.png
rm -f "$WORK/logs/"*.log "$WORK/Tester/logs/"*.log
find "$WORK/MQL5/Files" "$WORK/Tester" -type f -name '*.csv' -delete 2>/dev/null || true
printf '%s' {shlex.quote(ini_b64)} | base64 -d > "$WORK/tester.ini"
export DISPLAY="${{DISPLAY:-:99}}"
export WINEPREFIX="${{WINEPREFIX:-/config/.wine}}"
export WINEARCH=win64
export WINEDEBUG=-all
export WINEDLLOVERRIDES="mscoree,mshtml="
cd "$WORK"
RC=0
timeout {int(timeout_sec)} wine "$WORK/terminal64.exe" /portable "/config:Z:\\config\\mt5_tester_work\\tester.ini" >/tmp/mt5_tester_stdout.log 2>&1 || RC=$?
if [ ! -f "$WORK/{report_rel}" ]; then
    echo "ERROR: Report $WORK/{report_rel} not generated (wine rc=$RC)." >&2
    TLOG=$(ls -t "$WORK/Tester/logs/"*.log 2>/dev/null | head -n 1 || true)
    if [ -n "$TLOG" ]; then
        echo "=== Tester Log ===" >&2
        (iconv -f UTF-16LE -t UTF-8 "$TLOG" 2>/dev/null || cat "$TLOG") | tail -n 40 >&2
    fi
    LLOG=$(ls -t "$WORK/logs/"*.log 2>/dev/null | head -n 1 || true)
    if [ -n "$LLOG" ]; then
        echo "=== Terminal Log ===" >&2
        (iconv -f UTF-16LE -t UTF-8 "$LLOG" 2>/dev/null || cat "$LLOG") | tail -n 40 >&2
    fi
    exit 1
fi
echo "REPORT_READY=$WORK/{report_rel}"
"""


def execute_single_run(
    *,
    expert: str,
    symbol: str,
    timeframe: str,
    model: int,
    from_date: str,
    to_date: str,
    preset: str = "",
    deposit: int = 10000,
    leverage: int = 100,
    out_dir: str = "",
    timeout_sec: int = 900,
    min_history_quality: float = 99.0,
    strict: bool = True,
    login: str = "492081756",
    password: str = "@Test1234",
    server: str = "Exness-MT5Trial9",
) -> dict[str, Any]:
    enforce_lab_isolation()
    ensure_container_running()
    sync_tester_workspace()

    if not out_dir:
        out_dir = os.path.join(REPO_ROOT, "lab_reports")
    os.makedirs(out_dir, exist_ok=True)

    stem = _safe_slug(f"{os.path.splitext(os.path.basename(expert))[0]}_{symbol}_{timeframe}_M{model}_{from_date}_{to_date}")
    report_rel = f"{stem}.htm"
    ini_bytes = build_tester_ini(
        expert=expert,
        symbol=symbol,
        timeframe=timeframe,
        model=model,
        from_date=from_date,
        to_date=to_date,
        report_name=report_rel,
        preset=preset,
        deposit=deposit,
        leverage=leverage,
        login=login,
        password=password,
        server=server,
    )

    # Write tester.ini inside WORK_DIR via base64 to preserve exact UTF-16LE BOM bytes
    import base64

    ini_b64 = base64.b64encode(ini_bytes).decode("ascii")
    run_script = build_run_script(
        work_dir=WORK_DIR,
        report_rel=report_rel,
        stem=stem,
        ini_b64=ini_b64,
        timeout_sec=timeout_sec,
    )
    res = _docker_exec(run_script, timeout=timeout_sec + 60)
    if res.returncode != 0:
        raise TesterRunnerError(
            f"Strategy Tester run failed:\n{res.stdout.decode(errors='replace')}\n{res.stderr.decode(errors='replace')}"
        )

    local_report = os.path.join(out_dir, report_rel)
    cp_res = _run_cmd(["docker", "cp", f"{LAB_CONTAINER}:{WORK_DIR}/{report_rel}", local_report], timeout=30)
    if cp_res.returncode != 0:
        raise TesterRunnerError(f"docker cp failed for report: {cp_res.stderr.decode(errors='replace')}")

    # Also copy any MQL_TESTER equity CSV exported under MQL5/Files or Tester Agent Files
    find_csv = _docker_exec(
        f"find {shlex.quote(WORK_DIR)}/MQL5/Files {shlex.quote(WORK_DIR)}/Tester -type f -name '*.csv' 2>/dev/null || true",
        timeout=20,
    )
    exported_csvs: list[str] = []
    for remote_csv in find_csv.stdout.decode(errors="replace").splitlines():
        remote_csv = remote_csv.strip()
        if not remote_csv:
            continue
        dst_csv = os.path.join(out_dir, f"{stem}__{os.path.basename(remote_csv)}")
        if _run_cmd(["docker", "cp", f"{LAB_CONTAINER}:{remote_csv}", dst_csv], timeout=20).returncode == 0:
            exported_csvs.append(dst_csv)

    parsed = parse_report(
        local_report,
        min_history_quality=min_history_quality,
        expected_from=from_date if strict else None,
        expected_to=to_date if strict else None,
        strict=strict,
    )
    parsed["exported_csvs"] = exported_csvs
    return parsed


def run_with_lock(fn: Any, *args: Any, **kwargs: Any) -> Any:
    """Acquire exclusive POSIX flock on Linux host so only 1 Strategy Tester runs at once."""
    if os.name == "posix":
        import fcntl

        with open(LOCK_PATH, "w", encoding="utf-8") as lockf:
            fcntl.flock(lockf.fileno(), fcntl.LOCK_EX)
            try:
                return fn(*args, **kwargs)
            finally:
                fcntl.flock(lockf.fileno(), fcntl.LOCK_UN)
    return fn(*args, **kwargs)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Run MT5 Strategy Tester inside forex-mt5-lab.")
    ap.add_argument("--expert", required=True, help="Compiled EA filename under MQL5/Experts (e.g. BollingerRSI_MeanRev_EA.ex5)")
    ap.add_argument("--preset", default="", help="Preset .set filename under MQL5/Profiles/Tester")
    ap.add_argument("--symbol", required=True, help="Broker symbol (e.g. EURUSDm)")
    ap.add_argument("--timeframe", default="M15", help="Chart timeframe (M5, M15, M30, H1, H4, D1)")
    ap.add_argument(
        "--mode",
        choices=("screen", "single", "two-pass"),
        default="screen",
        help="'screen' (Model=1), 'single' (custom Model/dates), or 'two-pass' (Model=4 IS 24m + OOS 12m)",
    )
    ap.add_argument("--model", type=int, default=None, help="MT5 modeling mode (1=1m OHLC, 4=Every tick based on real ticks)")
    ap.add_argument("--from-date", default=OOS_FROM, help="Start date YYYY.MM.DD (for screen/single)")
    ap.add_argument("--to-date", default=OOS_TO, help="End date YYYY.MM.DD (for screen/single)")
    ap.add_argument("--deposit", type=int, default=10000, help="Initial deposit (default 10000)")
    ap.add_argument("--leverage", type=int, default=100, help="Leverage (default 100)")
    ap.add_argument("--out-dir", default="", help="Output directory for .htm reports and CSVs")
    ap.add_argument("--timeout", type=int, default=900, help="Timeout seconds per pass (default 900)")
    ap.add_argument("--min-history-quality", type=float, default=99.0, help="Minimum History Quality % (default 99.0)")
    ap.add_argument("--no-strict", action="store_true", help="Do not fail on History Quality or date mismatch")
    ap.add_argument("--json", action="store_true", help="Emit JSON output")
    args = ap.parse_args(argv)

    try:
        enforce_lab_isolation()
        if args.mode == "two-pass":
            model = 4 if args.model is None else args.model
            is_res = run_with_lock(
                execute_single_run,
                expert=args.expert,
                symbol=args.symbol,
                timeframe=args.timeframe,
                model=model,
                from_date=IS_FROM,
                to_date=IS_TO,
                preset=args.preset,
                deposit=args.deposit,
                leverage=args.leverage,
                out_dir=args.out_dir,
                timeout_sec=args.timeout,
                min_history_quality=args.min_history_quality,
                strict=not args.no_strict,
            )
            oos_res = run_with_lock(
                execute_single_run,
                expert=args.expert,
                symbol=args.symbol,
                timeframe=args.timeframe,
                model=model,
                from_date=OOS_FROM,
                to_date=OOS_TO,
                preset=args.preset,
                deposit=args.deposit,
                leverage=args.leverage,
                out_dir=args.out_dir,
                timeout_sec=args.timeout,
                min_history_quality=args.min_history_quality,
                strict=not args.no_strict,
            )
            payload: dict[str, Any] = {"mode": "two-pass", "model": model, "in_sample": is_res, "out_of_sample": oos_res}
            if args.json:
                out_copy = {
                    "mode": "two-pass",
                    "model": model,
                    "in_sample": {k: v for k, v in is_res.items() if k != "closed_positions"},
                    "out_of_sample": {k: v for k, v in oos_res.items() if k != "closed_positions"},
                }
                print(json.dumps(out_copy, indent=2))
            else:
                print("=== IN-SAMPLE (24m) ===")
                print(format_summary(is_res))
                print("\n=== OUT-OF-SAMPLE (12m) ===")
                print(format_summary(oos_res))
        else:
            model = 1 if (args.mode == "screen" and args.model is None) else (4 if args.model is None else args.model)
            res = run_with_lock(
                execute_single_run,
                expert=args.expert,
                symbol=args.symbol,
                timeframe=args.timeframe,
                model=model,
                from_date=args.from_date,
                to_date=args.to_date,
                preset=args.preset,
                deposit=args.deposit,
                leverage=args.leverage,
                out_dir=args.out_dir,
                timeout_sec=args.timeout,
                min_history_quality=args.min_history_quality,
                strict=not args.no_strict,
            )
            if args.json:
                out_copy = {k: v for k, v in res.items() if k != "closed_positions"}
                print(json.dumps(out_copy, indent=2))
            else:
                print(format_summary(res))
    except (TesterRunnerError, ReportParseError, ReportValidationError, OSError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
