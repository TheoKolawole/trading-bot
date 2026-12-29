"""Run the Command Center locally against the mock MT5 bridge (no MetaTrader needed).

    python dashboard/dev/run_dev.py            # http://127.0.0.1:8085  (admin / admin)

Requires: pip install -r dashboard/requirements.txt
State is written under dashboard/dev/.mock (git-ignored).
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
DASH = HERE.parent
ROOT = HERE / ".mock"


def main() -> None:
    port = os.getenv("PORT", "8085")
    ws = [
        {"id": "ict", "label": "ICT Suite", "description": "ICT Forex & Futures",
         "bridge_dir": str(ROOT / "ict" / "trading_bridge"), "mt5_logs_dir": str(ROOT / "ict" / "logs"),
         "mql5_logs_dir": str(ROOT / "ict" / "logs" / "MQL5" / "Logs"), "db_path": str(ROOT / "ict.db")},
        {"id": "apex", "label": "Apex High-RR", "description": "Asymmetric 2.2R-2.4R portfolio",
         "bridge_dir": str(ROOT / "apex" / "trading_bridge"), "mt5_logs_dir": str(ROOT / "apex" / "logs"),
         "mql5_logs_dir": str(ROOT / "apex" / "logs" / "MQL5" / "Logs"), "db_path": str(ROOT / "apex.db")},
        {"id": "lab2", "label": "Lab2 High-RR", "description": "14-Pair Asymmetric >=2.1R Forex Portfolio",
         "bridge_dir": str(ROOT / "lab2" / "trading_bridge"), "mt5_logs_dir": str(ROOT / "lab2" / "logs"),
         "mql5_logs_dir": str(ROOT / "lab2" / "logs" / "MQL5" / "Logs"), "db_path": str(ROOT / "lab2.db")},
    ]
    env = {
        **os.environ,
        "DASHBOARD_WORKSPACES_JSON": json.dumps(ws),
        "DASHBOARD_USERNAME": "admin",
        "DASHBOARD_PASSWORD": "admin",
        "DASHBOARD_SECURE_COOKIE": "false",
        "DASHBOARD_SESSION_SECRET": "dev-only-secret",
        "DB_PATH": str(ROOT / "ict.db"),
    }
    ROOT.mkdir(parents=True, exist_ok=True)
    mock = subprocess.Popen([sys.executable, str(HERE / "mock_bridge.py"), "--root", str(ROOT), "--workspaces", "ict,apex,lab2"], env=env)
    try:
        subprocess.run(
            [sys.executable, "-m", "uvicorn", "app.main:app", "--host", "127.0.0.1", "--port", port],
            cwd=str(DASH), env=env, check=False,
        )
    finally:
        mock.terminate()


if __name__ == "__main__":
    main()
