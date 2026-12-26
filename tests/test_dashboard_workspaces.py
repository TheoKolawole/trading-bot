import importlib.util
import json
import os
import pathlib
import sys
import tempfile
import unittest

HAS_FASTAPI = importlib.util.find_spec("fastapi") is not None


class TestDashboardWorkspaces(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        root = pathlib.Path(self._tmp.name)

        self.ict_bridge = root / "ict" / "trading_bridge"
        self.apex_bridge = root / "apex" / "trading_bridge"
        for b, login, bal in (
            (self.ict_bridge, 111111, 10000.0),
            (self.apex_bridge, 492081756, 5000.0),
        ):
            (b / "heartbeats").mkdir(parents=True, exist_ok=True)
            (b / "events").mkdir(parents=True, exist_ok=True)
            (b / "state.json").write_text(
                json.dumps(
                    {
                        "ts_utc": "2026-12-26T17:00:00Z",
                        "ts_epoch": 9999999999,
                        "bridge_version": "1.10",
                        "account": {
                            "login": login,
                            "server": "Exness-MT5Trial9",
                            "trade_mode": "DEMO",
                            "balance": bal,
                            "equity": bal,
                            "profit": 0.0,
                            "algo_trading": True,
                        },
                        "controls": {"global_paused": False, "paused_magics": {}},
                        "positions": [],
                        "orders": [],
                        "quotes": [],
                    }
                ),
                encoding="utf-8",
            )

        self.ict_db = root / "db_ict.sqlite"
        self.apex_db = root / "db_apex.sqlite"

        os.environ["DASHBOARD_USERNAME"] = "admin"
        os.environ["DASHBOARD_PASSWORD"] = "testpass123"
        os.environ["DASHBOARD_SECURE_COOKIE"] = "false"
        os.environ["DASHBOARD_WORKSPACES_JSON"] = json.dumps(
            [
                {
                    "id": "ict",
                    "label": "ICT Suite",
                    "description": "ICT",
                    "bridge_dir": str(self.ict_bridge),
                    "db_path": str(self.ict_db),
                },
                {
                    "id": "apex",
                    "label": "Apex High-RR",
                    "description": "Apex",
                    "bridge_dir": str(self.apex_bridge),
                    "db_path": str(self.apex_db),
                },
            ]
        )

        for mod in list(sys.modules):
            if mod == "dashboard" or mod.startswith("dashboard."):
                del sys.modules[mod]

    def tearDown(self) -> None:
        for mod in list(sys.modules):
            if mod == "dashboard" or mod.startswith("dashboard."):
                del sys.modules[mod]
        os.environ.pop("DASHBOARD_WORKSPACES_JSON", None)
        self._tmp.cleanup()

    def test_workspace_config_and_sqlite_isolation(self) -> None:
        from dashboard.app import config, db  # noqa: WPS433

        self.assertEqual([w.id for w in config.WORKSPACES], ["ict", "apex"])
        self.assertEqual([w.label for w in config.WORKSPACES], ["ICT Suite", "Apex High-RR"])

        db.init_all_dbs()
        with db.use_db(self.ict_db):
            db.log_audit("admin", "127.0.0.1", "ICT_ACTION", True, "ict only")
        with db.use_db(self.apex_db):
            db.log_audit("admin", "127.0.0.1", "APEX_ACTION", True, "apex only")

        with db.use_db(self.ict_db):
            ict_actions = [r["action"] for r in db.get_audit_logs()]
        with db.use_db(self.apex_db):
            apex_actions = [r["action"] for r in db.get_audit_logs()]

        self.assertEqual(ict_actions, ["ICT_ACTION"])
        self.assertEqual(apex_actions, ["APEX_ACTION"])

        for conn in list(db._CONNS.values()):
            conn.close()
        db._CONNS.clear()

    @unittest.skipUnless(HAS_FASTAPI, "fastapi not installed in host Python")
    def test_single_login_switches_workspaces_over_http(self) -> None:
        from fastapi.testclient import TestClient  # noqa: WPS433
        from dashboard.app import db, main  # noqa: WPS433

        with TestClient(main.app) as client:
            r = client.post(
                "/api/auth/login",
                json={"username": "admin", "password": "testpass123"},
                headers={"X-Requested-With": "TradingDashboard"},
            )
            self.assertEqual(r.status_code, 200)

            me = client.get("/api/auth/me").json()
            self.assertEqual([w["id"] for w in me["workspaces"]], ["ict", "apex"])
            self.assertEqual([w["label"] for w in me["workspaces"]], ["ICT Suite", "Apex High-RR"])

            ov_ict = client.get("/api/overview?workspace=ict").json()
            ov_apex = client.get("/api/overview?workspace=apex").json()
            self.assertEqual(ov_ict["state"]["account"]["login"], 111111)
            self.assertEqual(ov_apex["state"]["account"]["login"], 492081756)

            bad = client.get("/api/overview?workspace=nope")
            self.assertEqual(bad.status_code, 404)

        for conn in list(db._CONNS.values()):
            conn.close()
        db._CONNS.clear()


if __name__ == "__main__":
    unittest.main()
