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

            # Static revamped SPA assets & security headers
            for path in (
                "/",
                "/static/styles.css",
                "/static/boot.js",
                "/static/charts.js",
                "/static/core.js",
                "/static/inspector.js",
                "/static/pages.js",
                "/static/app.js",
            ):
                resp = client.get(path)
                self.assertEqual(resp.status_code, 200, path)
                self.assertIn("no-store", resp.headers.get("cache-control", ""))
                self.assertIn("default-src 'self'", resp.headers.get("content-security-policy", ""))

            # Seed trades and verify /api/trades + extended compute_analytics fields
            now_ep = int(__import__("time").time())
            with db.use_db(self.ict_db, "ict"):
                db.upsert_history_trades(
                    [
                        {
                            "position_id": 1001,
                            "magic": 610200,
                            "strategy": "ICT Forex Silver Bullet",
                            "symbol": "EURUSDm",
                            "side": "BUY",
                            "volume": 0.10,
                            "entry_price": 1.0800,
                            "exit_price": 1.0840,
                            "initial_sl": 1.0780,
                            "tp": 1.0840,
                            "entry_time": "2026-12-20T10:00:00Z",
                            "exit_time": "2026-12-20T12:00:00Z",
                            "entry_epoch": now_ep - 3600 * 48,
                            "exit_epoch": now_ep - 3600 * 46,
                            "duration_sec": 7200,
                            "gross_profit": 200.0,
                            "net_profit": 198.0,
                            "realized_r": 2.0,
                            "mfe_r": 2.4,
                            "mae_r": 0.3,
                            "exit_reason": "TP",
                        },
                        {
                            "position_id": 1002,
                            "magic": 620200,
                            "strategy": "ICT Forex 2022 Mentorship",
                            "symbol": "GBPUSDm",
                            "side": "SELL",
                            "volume": 0.10,
                            "entry_price": 1.2700,
                            "exit_price": 1.2720,
                            "initial_sl": 1.2720,
                            "entry_time": "2026-12-21T10:00:00Z",
                            "exit_time": "2026-12-21T11:00:00Z",
                            "entry_epoch": now_ep - 3600 * 24,
                            "exit_epoch": now_ep - 3600 * 23,
                            "duration_sec": 3600,
                            "gross_profit": -100.0,
                            "net_profit": -101.0,
                            "realized_r": -1.0,
                            "mfe_r": 0.4,
                            "mae_r": 1.0,
                            "exit_reason": "SL",
                        },
                    ]
                )

            tr_all = client.get("/api/trades?workspace=ict&days=30").json()
            self.assertEqual(len(tr_all["trades"]), 2)
            tr_eur = client.get("/api/trades?workspace=ict&days=30&symbol=EURUSDm").json()
            self.assertEqual([t["position_id"] for t in tr_eur["trades"]], [1001])

            an = client.get("/api/analytics?workspace=ict&days=30").json()["analytics"]
            k = an["kpis"]
            self.assertGreater(k["payoff_ratio"], 1.9)
            self.assertGreater(k["recovery_factor"], 0.9)
            self.assertEqual(k["max_consec_wins"], 1)
            self.assertEqual(k["avg_win_r"], 2.0)
            self.assertEqual(k["avg_loss_r"], -1.0)
            self.assertEqual(k["best_trade"]["symbol"], "EURUSDm")
            self.assertEqual(k["worst_trade"]["symbol"], "GBPUSDm")
            self.assertEqual(len(an["daily_pnl"]), 2)
            self.assertGreaterEqual(len(an["monthly"]), 1)
            self.assertEqual(len(an["r_distribution"]), 15)
            self.assertIn("win_loss_comparison", an)
            self.assertEqual(an["win_loss_comparison"]["avg_win_usd"], 198.0)
            self.assertEqual(an["win_loss_comparison"]["avg_loss_usd"], 101.0)

            ws_sum = client.get("/api/workspaces/summary").json()
            self.assertEqual(len(ws_sum["workspaces"]), 2)

            td_detail = client.get("/api/trades/1001?workspace=ict").json()
            self.assertEqual(td_detail["kind"], "closed")
            self.assertEqual(td_detail["risk"]["risk_usd"], 99.0)
            self.assertEqual(td_detail["risk"]["expected_profit_usd"], 198.0)

            # Live position enrichment & detail endpoint
            with open(self.ict_bridge / "state.json", "r+", encoding="utf-8") as fh:
                st = json.load(fh)
                st["positions"] = [
                    {
                        "ticket": 99001,
                        "magic": 610200,
                        "strategy": "ICT_Forex_SilverBullet_EA",
                        "symbol": "EURUSDm",
                        "side": "BUY",
                        "volume": 0.10,
                        "open_price": 1.0800,
                        "current_price": 1.0820,
                        "sl": 1.0780,
                        "tp": 1.0840,
                        "profit": 20.0,
                        "swap": 0.0,
                        "open_time": "2026-12-29T10:00:00Z",
                        "open_epoch": now_ep - 600,
                        "comment": "SB_EU_M5",
                        "current_r": 1.0,
                        "mfe_r": 1.2,
                        "mae_r": 0.2,
                    }
                ]
                fh.seek(0)
                json.dump(st, fh)
                fh.truncate()

            pos_detail = client.get("/api/positions/99001?workspace=ict").json()
            self.assertEqual(pos_detail["kind"], "open")
            self.assertEqual(pos_detail["timeframe"], "M5")
            self.assertEqual(pos_detail["comment"], "SB_EU_M5")
            self.assertEqual(pos_detail["risk"]["risk_usd"], 20.0)
            self.assertEqual(pos_detail["risk"]["equity_risk_usd"], 40.0)
            self.assertEqual(pos_detail["risk"]["expected_profit_usd"], 40.0)
            self.assertEqual(pos_detail["risk"]["planned_rr"], 2.0)

            ov_live = client.get("/api/overview?workspace=ict").json()
            self.assertEqual(ov_live["state"]["portfolio_risk"]["total_current_risk_usd"], 20.0)
            self.assertEqual(ov_live["state"]["portfolio_risk"]["total_equity_risk_usd"], 40.0)

        for conn in list(db._CONNS.values()):
            conn.close()
        db._CONNS.clear()


if __name__ == "__main__":
    unittest.main()
