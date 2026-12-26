#!/usr/bin/env python3
"""Unit tests for scripts/lab_tester/ (parse_report, aggregate_portfolio, run_tester)."""

from __future__ import annotations

import os
import sys
import tempfile
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
LAB_TESTER_DIR = os.path.join(REPO_ROOT, "scripts", "lab_tester")
if LAB_TESTER_DIR not in sys.path:
    sys.path.insert(0, LAB_TESTER_DIR)

import aggregate_portfolio
import parse_report
import run_tester


def _make_mt5_report_html(
    *,
    expert: str = "TestPortfolio_EA",
    symbol: str = "EURUSDm",
    timeframe: str = "M15",
    from_date: str = "2025.12.21",
    to_date: str = "2026.12.20",
    history_quality: str = "100%",
    initial_deposit: str = "10 000.00",
    net_profit: str = "1 200.00",
    gross_profit: str = "1 800.00",
    gross_loss: str = "-600.00",
    profit_factor: str = "3.00",
    total_trades: str = "240",
    profit_trades_cell: str = "204 (85.00%)",
    loss_trades_cell: str = "36 (15.00%)",
    bal_dd_rel: str = "1.20% (120.00)",
    eq_dd_rel: str = "1.85% (185.00)",
    deals_rows: list[tuple[str, int, str, str, str, float, float, int, float, float, float, float, str]] | None = None,
) -> str:
    deal_trs = []
    if deals_rows:
        for row in deals_rows:
            t, did, sym, typ, direc, vol, price, oid, comm, swap, prof, bal, cmt = row
            deal_trs.append(
                f"<tr><td>{t}</td><td>{did}</td><td>{sym}</td><td>{typ}</td><td>{direc}</td>"
                f"<td>{vol if vol != '' else ''}</td><td>{price if price != '' else ''}</td>"
                f"<td>{oid if oid != '' else ''}</td><td>{comm:.2f}</td><td>{swap:.2f}</td>"
                f"<td>{prof:.2f}</td><td>{bal:.2f}</td><td>{cmt}</td></tr>"
            )
    deals_html = "\n".join(deal_trs)
    return f"""<!DOCTYPE html>
<html>
<head><title>Strategy Tester Report</title></head>
<body>
<table>
  <tr><td colspan="3">Expert:</td><td colspan="10"><b>{expert}</b></td></tr>
  <tr><td colspan="3">Symbol:</td><td colspan="10"><b>{symbol}</b></td></tr>
  <tr><td colspan="3">Period:</td><td colspan="10"><b>{timeframe} ({from_date} - {to_date})</b></td></tr>
  <tr><td colspan="3">Company:</td><td colspan="10"><b>Exness Technologies Ltd</b></td></tr>
  <tr><td colspan="3">Currency:</td><td colspan="10"><b>USD</b></td></tr>
  <tr><td colspan="3">Initial Deposit:</td><td colspan="10"><b>{initial_deposit}</b></td></tr>
  <tr><td colspan="13"><b>Results</b></td></tr>
  <tr><td colspan="3">History Quality:</td><td><b>{history_quality}</b></td></tr>
  <tr><td colspan="3">Total Net Profit:</td><td><b>{net_profit}</b></td>
      <td colspan="3">Balance Drawdown Absolute:</td><td><b>0.00</b></td>
      <td colspan="3">Equity Drawdown Absolute:</td><td><b>10.00</b></td></tr>
  <tr><td colspan="3">Gross Profit:</td><td><b>{gross_profit}</b></td>
      <td colspan="3">Balance Drawdown Maximal:</td><td><b>120.00 (1.20%)</b></td>
      <td colspan="3">Equity Drawdown Maximal:</td><td><b>185.00 (1.85%)</b></td></tr>
  <tr><td colspan="3">Gross Loss:</td><td><b>{gross_loss}</b></td>
      <td colspan="3">Balance Drawdown Relative:</td><td><b>{bal_dd_rel}</b></td>
      <td colspan="3">Equity Drawdown Relative:</td><td><b>{eq_dd_rel}</b></td></tr>
  <tr><td colspan="3">Profit Factor:</td><td><b>{profit_factor}</b></td></tr>
  <tr><td colspan="3">Total Trades:</td><td><b>{total_trades}</b></td></tr>
  <tr><td colspan="3">Total Deals:</td><td><b>{len(deals_rows or [])}</b></td>
      <td colspan="3">Profit Trades (% of total):</td><td><b>{profit_trades_cell}</b></td>
      <td colspan="3">Loss Trades (% of total):</td><td><b>{loss_trades_cell}</b></td></tr>
  <tr><th colspan="13"><b>Deals</b></th></tr>
  <tr>
    <td><b>Time</b></td><td><b>Deal</b></td><td><b>Symbol</b></td><td><b>Type</b></td>
    <td><b>Direction</b></td><td><b>Volume</b></td><td><b>Price</b></td><td><b>Order</b></td>
    <td><b>Commission</b></td><td><b>Swap</b></td><td><b>Profit</b></td><td><b>Balance</b></td><td><b>Comment</b></td>
  </tr>
  {deals_html}
</table>
</body>
</html>
"""


class TestParseReport(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp_dir = self._tmp.name

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _write_report(self, name: str, html: str, encoding: str = "utf-16") -> str:
        p = os.path.join(self.tmp_dir, name)
        with open(p, "wb") as f:
            f.write(html.encode(encoding))
        return p

    def test_utf16le_bom_parsing_and_exact_metrics(self) -> None:
        deals = [
            ("2025.12.21 00:00:00", 1, "", "balance", "", "", "", "", 0.0, 0.0, 10000.0, 10000.0, ""),
            ("2026.01.05 10:00:00", 2, "EURUSDm", "buy", "in", 0.20, 1.10000, 2, -0.70, 0.0, 0.0, 9999.30, "entry1"),
            ("2026.01.05 12:00:00", 3, "EURUSDm", "sell", "out", 0.20, 1.10250, 3, -0.70, 0.0, 50.0, 10048.60, ""),
            ("2026.01.06 08:00:00", 4, "GBPUSDm", "sell", "in", 0.10, 1.25000, 4, -0.35, 0.0, 0.0, 10048.25, "entry2"),
            ("2026.01.06 11:00:00", 5, "GBPUSDm", "buy", "out", 0.10, 1.25150, 5, -0.35, -0.20, -15.0, 10032.70, ""),
            # Break-even trade (net_pnl <= 0 -> not a win)
            ("2026.01.07 09:00:00", 6, "EURUSDm", "buy", "in", 0.10, 1.10500, 6, 0.0, 0.0, 0.0, 10032.70, "entry3"),
            ("2026.01.07 10:00:00", 7, "EURUSDm", "sell", "out", 0.10, 1.10500, 7, 0.0, 0.0, 0.0, 10032.70, ""),
        ]
        html = _make_mt5_report_html(
            symbol="EURUSDm",
            deals_rows=deals,
            total_trades="3",
            profit_trades_cell="1 (33.33%)",
            loss_trades_cell="2 (66.67%)",
        )
        path = self._write_report("utf16_rep.htm", html, encoding="utf-16")
        res = parse_report.parse_report(path, expected_from="2025.12.21", expected_to="2026.12.20")

        self.assertEqual(res["history_quality_pct"], 100.0)
        self.assertEqual(res["initial_deposit"], 10000.0)
        self.assertEqual(res["period_months"], 12.0)
        self.assertEqual(res["position_count"], 3)
        self.assertEqual(res["position_wins"], 1)
        self.assertEqual(res["position_losses"], 2)
        self.assertAlmostEqual(res["position_winrate_pct"], 33.3333, places=3)
        self.assertAlmostEqual(res["trades_per_month"], 0.25, places=4)
        self.assertEqual(res["partial_close_count"], 0)
        self.assertIn("EURUSDm", res["per_symbol"])
        self.assertIn("GBPUSDm", res["per_symbol"])
        self.assertAlmostEqual(res["per_symbol"]["EURUSDm"]["net_profit"], 48.60, places=2)
        self.assertAlmostEqual(res["per_symbol"]["GBPUSDm"]["net_profit"], -15.90, places=2)

    def test_partial_tp_does_not_inflate_position_winrate(self) -> None:
        # 1 trade split into 3 partial TP 'out' deals (+10, +10, +10) and 1 full loser (-40):
        # Deal-level winrate = 3/4 = 75.0%, true position-level winrate = 1/2 = 50.0%!
        deals = [
            ("2025.12.21 00:00:00", 1, "", "balance", "", "", "", "", 0.0, 0.0, 10000.0, 10000.0, ""),
            ("2026.02.01 10:00:00", 2, "EURUSDm", "buy", "in", 0.30, 1.10000, 2, 0.0, 0.0, 0.0, 10000.0, "p1"),
            ("2026.02.01 11:00:00", 3, "EURUSDm", "sell", "out", 0.10, 1.10100, 3, 0.0, 0.0, 10.0, 10010.0, "tp1"),
            ("2026.02.01 12:00:00", 4, "EURUSDm", "sell", "out", 0.10, 1.10100, 4, 0.0, 0.0, 10.0, 10020.0, "tp2"),
            ("2026.02.01 13:00:00", 5, "EURUSDm", "sell", "out", 0.10, 1.10100, 5, 0.0, 0.0, 10.0, 10030.0, "tp3"),
            ("2026.02.02 10:00:00", 6, "EURUSDm", "buy", "in", 0.30, 1.10000, 6, 0.0, 0.0, 0.0, 10030.0, "p2"),
            ("2026.02.02 14:00:00", 7, "EURUSDm", "sell", "out", 0.30, 1.09867, 7, 0.0, 0.0, -40.0, 9990.0, "sl"),
        ]
        html = _make_mt5_report_html(deals_rows=deals, profit_trades_cell="3 (75.00%)", total_trades="4")
        path = self._write_report("partial_tp.htm", html, encoding="utf-8")
        res = parse_report.parse_report(path)

        self.assertEqual(res["out_deal_count"], 4)
        self.assertAlmostEqual(res["out_deal_winrate_pct"], 75.0, places=2)
        self.assertEqual(res["position_count"], 2)
        self.assertAlmostEqual(res["position_winrate_pct"], 50.0, places=2)
        self.assertEqual(res["partial_close_count"], 1)

    def test_history_quality_and_date_assertions(self) -> None:
        html_low_hq = _make_mt5_report_html(history_quality="94%")
        p_hq = self._write_report("low_hq.htm", html_low_hq)
        with self.assertRaises(parse_report.ReportValidationError):
            parse_report.parse_report(p_hq, min_history_quality=99.0)

        html_bad_dt = _make_mt5_report_html(from_date="2026.12.11", to_date="2026.12.20")
        p_dt = self._write_report("bad_dt.htm", html_bad_dt)
        with self.assertRaises(parse_report.ReportValidationError):
            parse_report.parse_report(p_dt, expected_from="2025.12.21", expected_to="2026.12.20")

    def test_is_period_exact_24_months(self) -> None:
        self.assertEqual(parse_report.compute_period_months("2023.12.21", "2025.12.20"), 24.0)
        self.assertEqual(parse_report.compute_period_months("2025.12.21", "2026.12.20"), 12.0)

    def test_payoff_metrics_mixed_win_only_and_no_wins(self) -> None:
        # Mixed: 2 wins (+60, +30 -> avg_win=45.0) and 2 losses/BE (-20, 0 -> avg_loss=10.0) => payoff=4.5
        mixed_deals = [
            ("2025.12.21 00:00:00", 1, "", "balance", "", "", "", "", 0.0, 0.0, 10000.0, 10000.0, ""),
            ("2026.01.05 10:00:00", 2, "EURUSDm", "buy", "in", 0.10, 1.1000, 2, 0.0, 0.0, 0.0, 10000.0, "w1"),
            ("2026.01.05 12:00:00", 3, "EURUSDm", "sell", "out", 0.10, 1.1060, 3, 0.0, 0.0, 60.0, 10060.0, ""),
            ("2026.01.06 10:00:00", 4, "EURUSDm", "buy", "in", 0.10, 1.1000, 4, 0.0, 0.0, 0.0, 10060.0, "w2"),
            ("2026.01.06 12:00:00", 5, "EURUSDm", "sell", "out", 0.10, 1.1030, 5, 0.0, 0.0, 30.0, 10090.0, ""),
            ("2026.01.07 10:00:00", 6, "EURUSDm", "buy", "in", 0.10, 1.1000, 6, 0.0, 0.0, 0.0, 10090.0, "l1"),
            ("2026.01.07 12:00:00", 7, "EURUSDm", "sell", "out", 0.10, 1.0980, 7, 0.0, 0.0, -20.0, 10070.0, ""),
            ("2026.01.08 10:00:00", 8, "EURUSDm", "buy", "in", 0.10, 1.1000, 8, 0.0, 0.0, 0.0, 10070.0, "be"),
            ("2026.01.08 12:00:00", 9, "EURUSDm", "sell", "out", 0.10, 1.1000, 9, 0.0, 0.0, 0.0, 10070.0, ""),
        ]
        p_mix = self._write_report("mix.htm", _make_mt5_report_html(deals_rows=mixed_deals), encoding="utf-8")
        res_mix = parse_report.parse_report(p_mix)
        self.assertAlmostEqual(res_mix["avg_win"], 45.0, places=4)
        self.assertAlmostEqual(res_mix["avg_loss"], 10.0, places=4)
        self.assertAlmostEqual(res_mix["payoff_ratio"], 4.5, places=4)
        self.assertAlmostEqual(res_mix["per_symbol"]["EURUSDm"]["avg_win"], 45.0, places=4)
        self.assertAlmostEqual(res_mix["per_symbol"]["EURUSDm"]["avg_loss"], 10.0, places=4)
        self.assertAlmostEqual(res_mix["per_symbol"]["EURUSDm"]["payoff_ratio"], 4.5, places=4)
        summary = parse_report.format_summary(res_mix)
        self.assertIn("PayoffRatio=4.50", summary)

        # Win-only: avg_loss == 0 and avg_win > 0 => payoff_ratio is None
        win_only_deals = mixed_deals[:3]
        p_win = self._write_report("win_only.htm", _make_mt5_report_html(deals_rows=win_only_deals), encoding="utf-8")
        res_win = parse_report.parse_report(p_win)
        self.assertAlmostEqual(res_win["avg_win"], 60.0, places=4)
        self.assertEqual(res_win["avg_loss"], 0.0)
        self.assertIsNone(res_win["payoff_ratio"])
        self.assertIn("PayoffRatio=INF", parse_report.format_summary(res_win))

        # No wins: avg_win == 0 => payoff_ratio == 0.0
        loss_only_deals = [
            ("2025.12.21 00:00:00", 1, "", "balance", "", "", "", "", 0.0, 0.0, 10000.0, 10000.0, ""),
            ("2026.01.07 10:00:00", 2, "EURUSDm", "buy", "in", 0.10, 1.1000, 2, 0.0, 0.0, 0.0, 10000.0, "l1"),
            ("2026.01.07 12:00:00", 3, "EURUSDm", "sell", "out", 0.10, 1.0980, 3, 0.0, 0.0, -25.0, 9975.0, ""),
        ]
        p_loss = self._write_report("loss_only.htm", _make_mt5_report_html(deals_rows=loss_only_deals), encoding="utf-8")
        res_loss = parse_report.parse_report(p_loss)
        self.assertEqual(res_loss["avg_win"], 0.0)
        self.assertAlmostEqual(res_loss["avg_loss"], 25.0, places=4)
        self.assertEqual(res_loss["payoff_ratio"], 0.0)


class TestAggregatePortfolio(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp_dir = self._tmp.name

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _build_deals_for_target(
        self, sym: str, wins: int, losses: int, win_amt: float, loss_amt: float, *, interleave: bool = False
    ) -> list[tuple[str, int, str, str, str, float, float, int, float, float, float, float, str]]:
        rows = [("2025.12.21 00:00:00", 1, "", "balance", "", "", "", "", 0.0, 0.0, 10000.0, 10000.0, "")]
        bal = 10000.0
        did = 2
        total = wins + losses
        if interleave:
            outcomes: list[float] = []
            w_rem, l_rem = wins, losses
            while w_rem > 0 or l_rem > 0:
                if w_rem > 0:
                    outcomes.append(win_amt)
                    w_rem -= 1
                if l_rem > 0:
                    outcomes.append(-abs(loss_amt))
                    l_rem -= 1
        else:
            outcomes = [win_amt if idx < wins else -abs(loss_amt) for idx in range(total)]

        for idx, pnl in enumerate(outcomes):
            day = (idx % 25) + 1
            mon = (idx // 25) + 1
            t_in = f"2026.{mon:02d}.{day:02d} 10:00:00"
            t_out = f"2026.{mon:02d}.{day:02d} 12:00:00"
            rows.append((t_in, did, sym, "buy", "in", 0.10, 1.1000, did, 0.0, 0.0, 0.0, bal, "open"))
            did += 1
            bal += pnl
            rows.append((t_out, did, sym, "sell", "out", 0.10, 1.1010, did, 0.0, 0.0, pnl, bal, "close"))
            did += 1
        return rows

    def test_single_multi_symbol_report_pass(self) -> None:
        # 252 trades over 12m (21/mo), 216 wins (+20 = +4320), 36 losses (-45 = -1620) -> WR 85.71%, PF 2.67
        deals = self._build_deals_for_target("EURUSDm", wins=216, losses=36, win_amt=20.0, loss_amt=45.0)
        html = _make_mt5_report_html(
            expert="MultiSymbolPortfolio_EA",
            symbol="EURUSDm",
            net_profit="2 700.00",
            gross_profit="4 320.00",
            gross_loss="-1 620.00",
            profit_factor="2.67",
            total_trades="252",
            profit_trades_cell="216 (85.71%)",
            loss_trades_cell="36 (14.29%)",
            bal_dd_rel="1.50% (150.00)",
            eq_dd_rel="2.10% (210.00)",
            deals_rows=deals,
        )
        rep = os.path.join(self.tmp_dir, "multi_oos.htm")
        with open(rep, "wb") as f:
            f.write(html.encode("utf-16"))

        res = aggregate_portfolio.validate_multi_symbol_report(rep)
        self.assertTrue(res["gate"]["passed"])
        self.assertGreaterEqual(res["metrics"]["position_winrate_pct"], 80.0)
        self.assertGreaterEqual(res["metrics"]["trades_per_month"], 20.0)

    def test_fallback_requires_equity_csv_and_computes_overlapping_dd(self) -> None:
        deals_a = self._build_deals_for_target("EURUSDm", wins=110, losses=15, win_amt=20.0, loss_amt=40.0)
        deals_b = self._build_deals_for_target("GBPUSDm", wins=110, losses=15, win_amt=20.0, loss_amt=40.0)

        rep_a = os.path.join(self.tmp_dir, "a.htm")
        rep_b = os.path.join(self.tmp_dir, "b.htm")
        with open(rep_a, "wb") as f:
            f.write(_make_mt5_report_html(symbol="EURUSDm", deals_rows=deals_a, profit_trades_cell="110 (88.00%)").encode("utf-16"))
        with open(rep_b, "wb") as f:
            f.write(_make_mt5_report_html(symbol="GBPUSDm", deals_rows=deals_b, profit_trades_cell="110 (88.00%)").encode("utf-16"))

        # Missing equity CSV must fail-closed
        with self.assertRaises(aggregate_portfolio.PortfolioAggregationError):
            aggregate_portfolio.aggregate_single_symbol_runs([(rep_a, ""), (rep_b, "")])

        # Overlapping floating drawdown: both symbols dip -200 simultaneously at 2026.06.01 11:00 -> combined -400 on 10000 = 4.0% (>= 3.0% gate fail!)
        eq_a = os.path.join(self.tmp_dir, "eq_a.csv")
        eq_b = os.path.join(self.tmp_dir, "eq_b.csv")
        with open(eq_a, "w", encoding="utf-8") as f:
            f.write("time,equity\n2026.01.01 00:00,10000.0\n2026.06.01 11:00,9800.0\n2026.12.20 00:00,11600.0\n")
        with open(eq_b, "w", encoding="utf-8") as f:
            f.write("time,equity\n2026.01.01 00:00,10000.0\n2026.06.01 11:00,9800.0\n2026.12.20 00:00,11600.0\n")

        res = aggregate_portfolio.aggregate_single_symbol_runs([(rep_a, eq_a), (rep_b, eq_b)])
        self.assertAlmostEqual(res["metrics"]["equity_drawdown_relative_pct"], 4.0, places=2)
        self.assertFalse(res["gate"]["passed"])
        self.assertFalse(res["gate"]["checks"]["equity_dd_ok"])
        self.assertTrue(res["gate"]["checks"]["position_winrate_ok"])
        self.assertTrue(res["gate"]["checks"]["profit_factor_ok"])
        self.assertTrue(res["gate"]["checks"]["trades_per_month_ok"])

    def test_tp_gt_sl_mode_and_payoff_exempt(self) -> None:
        # Locked baseline: high WR (83.33%), low payoff (20 / 45 = 0.4444 < 1.0), 30 pos (2.5/mo)
        deals_base = self._build_deals_for_target("XAUUSDm", wins=25, losses=5, win_amt=20.0, loss_amt=45.0, interleave=True)
        # Complementary TP>SL run: 50% WR (< 80%), payoff 50 / 20 = 2.5 (> 1.0), 240 pos (20/mo)
        deals_good = self._build_deals_for_target("EURUSDm", wins=120, losses=120, win_amt=50.0, loss_amt=20.0, interleave=True)
        # Bad complementary run: 80% WR, payoff 20 / 20 = 1.0 (not > 1.0!)
        deals_bad = self._build_deals_for_target("GBPUSDm", wins=192, losses=48, win_amt=20.0, loss_amt=20.0, interleave=True)

        rep_base = os.path.join(self.tmp_dir, "amr_xau_rebound.htm")
        rep_good = os.path.join(self.tmp_dir, "trend_eur.htm")
        rep_bad = os.path.join(self.tmp_dir, "scalp_gbp.htm")
        eq_base = os.path.join(self.tmp_dir, "amr_xau_equity.csv")
        eq_good = os.path.join(self.tmp_dir, "trend_eur_equity.csv")
        eq_bad = os.path.join(self.tmp_dir, "scalp_gbp_equity.csv")

        with open(rep_base, "wb") as f:
            f.write(_make_mt5_report_html(expert="ApexMultiRegime_EA", symbol="XAUUSDm", deals_rows=deals_base, profit_trades_cell="25 (83.33%)").encode("utf-16"))
        with open(rep_good, "wb") as f:
            f.write(_make_mt5_report_html(expert="TrendPullback_EA", symbol="EURUSDm", deals_rows=deals_good, profit_trades_cell="120 (50.00%)").encode("utf-16"))
        with open(rep_bad, "wb") as f:
            f.write(_make_mt5_report_html(expert="Scalp_EA", symbol="GBPUSDm", deals_rows=deals_bad, profit_trades_cell="192 (80.00%)").encode("utf-16"))

        for eq in (eq_base, eq_good, eq_bad):
            with open(eq, "w", encoding="utf-8") as f:
                f.write("time,equity\n2025.12.21 00:00,10000.0\n2026.06.01 00:00,10050.0\n2026.12.20 00:00,10200.0\n")

        # Default targets preserve 80% WR requirement and reject 50% WR run
        res_default = aggregate_portfolio.aggregate_single_symbol_runs([(rep_base, eq_base), (rep_good, eq_good)])
        self.assertFalse(res_default["gate"]["passed"])
        self.assertFalse(res_default["gate"]["checks"]["position_winrate_ok"])

        # CLI --tp-gt-sl-mode + --payoff-exempt amr_xau passes despite < 80% WR
        rc_pass = aggregate_portfolio.main(
            [
                "--pair", f"{rep_base},{eq_base}",
                "--pair", f"{rep_good},{eq_good}",
                "--tp-gt-sl-mode",
                "--payoff-exempt", "amr_xau",
            ]
        )
        self.assertEqual(rc_pass, 0)

        # Without exemption, baseline's payoff_ratio < 1.0 causes payoff_ok=False
        res_no_exempt = aggregate_portfolio.aggregate_single_symbol_runs(
            [(rep_base, eq_base), (rep_good, eq_good)],
            targets={"min_position_winrate_pct": 0.0, "min_deal_winrate_pct": 0.0},
            require_payoff_gt_1=True,
        )
        self.assertFalse(res_no_exempt["gate"]["passed"])
        self.assertFalse(res_no_exempt["gate"]["checks"]["payoff_ok"])

        # Complementary run with payoff_ratio <= 1.0 fails even with --payoff-exempt amr_xau
        res_bad = aggregate_portfolio.aggregate_single_symbol_runs(
            [(rep_base, eq_base), (rep_bad, eq_bad)],
            targets={"min_position_winrate_pct": 0.0, "min_deal_winrate_pct": 0.0},
            require_payoff_gt_1=True,
            payoff_exempt=["amr_xau"],
        )
        self.assertFalse(res_bad["gate"]["passed"])
        self.assertFalse(res_bad["gate"]["checks"]["payoff_ok"])
        self.assertTrue(res_bad["metrics"]["run_payoffs"][0]["exempt"])
        self.assertFalse(res_bad["metrics"]["run_payoffs"][1]["payoff_ok"])

        # CLI --min-winrate overrides both min_position_winrate_pct and min_deal_winrate_pct
        rc_min_wr = aggregate_portfolio.main(
            [
                "--pair", f"{rep_base},{eq_base}",
                "--pair", f"{rep_good},{eq_good}",
                "--min-winrate", "50.0",
            ]
        )
        self.assertEqual(rc_min_wr, 0)

    def test_min_payoff_and_option_b_cli_overrides(self) -> None:
        # Preserve DEFAULT_TARGETS invariants
        self.assertEqual(aggregate_portfolio.DEFAULT_TARGETS["min_trades_per_month"], 20.0)
        self.assertEqual(aggregate_portfolio.DEFAULT_TARGETS["min_profit_factor"], 2.0)
        self.assertEqual(aggregate_portfolio.DEFAULT_TARGETS["min_position_winrate_pct"], 80.0)
        self.assertEqual(aggregate_portfolio.DEFAULT_TARGETS["min_deal_winrate_pct"], 80.0)
        self.assertNotIn("min_payoff_ratio", aggregate_portfolio.DEFAULT_TARGETS)

        # Run A: 144 trades over 12m (12.0/mo), 72 wins (+36), 72 losses (-20) => payoff=1.80, PF=1.80 (wait: make PF=1.95: 78w @ 39, 78l @ 20 => 156 trades = 13.0/mo, payoff=1.95, PF=1.95)
        # Let's build exact Option B case:
        # Run 1 (USDJPYm): 48 wins (+36 = 1728), 44 losses (-20 = -880) -> 92 pos (7.67/mo), payoff=1.80, PF=1.9636
        # Run 2 (EURJPYm): 28 wins (+36 = 1008), 26 losses (-20 = -520) -> 54 pos (4.50/mo), payoff=1.80, PF=1.9385
        # Combined: 146 pos (12.17/mo), payoff=1.80, PF=2736/1400=1.9543 (< 2.0, >= 1.90)
        deals_1 = self._build_deals_for_target("USDJPYm", wins=48, losses=44, win_amt=36.0, loss_amt=20.0, interleave=True)
        deals_2 = self._build_deals_for_target("EURJPYm", wins=28, losses=26, win_amt=36.0, loss_amt=20.0, interleave=True)
        # Run 3 (GBPUSDm): payoff = 1.45 (29.0 / 20.0), > 1.0 but < 1.80
        deals_mid = self._build_deals_for_target("GBPUSDm", wins=40, losses=20, win_amt=29.0, loss_amt=20.0, interleave=True)

        rep_1 = os.path.join(self.tmp_dir, "optb_uj.htm")
        rep_2 = os.path.join(self.tmp_dir, "optb_ej.htm")
        rep_mid = os.path.join(self.tmp_dir, "optb_gu_mid.htm")
        eq_1 = os.path.join(self.tmp_dir, "optb_uj_eq.csv")
        eq_2 = os.path.join(self.tmp_dir, "optb_ej_eq.csv")
        eq_mid = os.path.join(self.tmp_dir, "optb_gu_eq.csv")

        with open(rep_1, "wb") as f:
            f.write(_make_mt5_report_html(expert="PortfolioMA_EA", symbol="USDJPYm", deals_rows=deals_1).encode("utf-16"))
        with open(rep_2, "wb") as f:
            f.write(_make_mt5_report_html(expert="PortfolioMA_EA", symbol="EURJPYm", deals_rows=deals_2).encode("utf-16"))
        with open(rep_mid, "wb") as f:
            f.write(_make_mt5_report_html(expert="PortfolioMA_EA", symbol="GBPUSDm", deals_rows=deals_mid).encode("utf-16"))
        for eq in (eq_1, eq_2, eq_mid):
            with open(eq, "w", encoding="utf-8") as f:
                f.write("time,equity\n2025.12.21 00:00,10000.0\n2026.06.01 00:00,10050.0\n2026.12.20 00:00,10200.0\n")

        # Default --tp-gt-sl-mode fails because trades/mo=12.17 < 20.0 and PF=1.9543 < 2.0
        rc_default_tp = aggregate_portfolio.main(
            [
                "--pair", f"{rep_1},{eq_1}",
                "--pair", f"{rep_2},{eq_2}",
                "--tp-gt-sl-mode",
            ]
        )
        self.assertEqual(rc_default_tp, 2)

        # Option B overrides pass with exact payoff=1.80, trades/mo=12.17 >= 10.0, PF=1.9543 >= 1.90
        rc_optb_pass = aggregate_portfolio.main(
            [
                "--pair", f"{rep_1},{eq_1}",
                "--pair", f"{rep_2},{eq_2}",
                "--tp-gt-sl-mode",
                "--min-payoff", "1.80",
                "--min-trades-per-month", "10.0",
                "--min-pf", "1.90",
            ]
        )
        self.assertEqual(rc_optb_pass, 0)

        # Fails when --min-pf 2.0 is kept (PF=1.9543 < 2.0)
        rc_pf_fail = aggregate_portfolio.main(
            [
                "--pair", f"{rep_1},{eq_1}",
                "--pair", f"{rep_2},{eq_2}",
                "--tp-gt-sl-mode",
                "--min-payoff", "1.80",
                "--min-trades-per-month", "10.0",
                "--min-pf", "2.00",
            ]
        )
        self.assertEqual(rc_pf_fail, 2)

        # Fails when a run has payoff_ratio = 1.45 (even though > 1.0)
        res_mid_fail = aggregate_portfolio.aggregate_single_symbol_runs(
            [(rep_1, eq_1), (rep_mid, eq_mid)],
            targets={
                "min_position_winrate_pct": 0.0,
                "min_deal_winrate_pct": 0.0,
                "min_trades_per_month": 10.0,
                "min_profit_factor": 1.90,
            },
            require_payoff_gt_1=True,
            min_payoff_ratio=1.80,
        )
        self.assertFalse(res_mid_fail["gate"]["passed"])
        self.assertFalse(res_mid_fail["gate"]["checks"]["payoff_ok"])
        self.assertTrue(res_mid_fail["metrics"]["run_payoffs"][0]["payoff_ok"])
        self.assertFalse(res_mid_fail["metrics"]["run_payoffs"][1]["payoff_ok"])
        self.assertEqual(res_mid_fail["gate"]["targets"]["min_payoff_ratio"], 1.80)

        # CLI check with payoff_ratio=1.45 run fails
        rc_mid_cli_fail = aggregate_portfolio.main(
            [
                "--pair", f"{rep_1},{eq_1}",
                "--pair", f"{rep_mid},{eq_mid}",
                "--tp-gt-sl-mode",
                "--min-payoff", "1.80",
                "--min-trades-per-month", "10.0",
                "--min-pf", "1.90",
            ]
        )
        self.assertEqual(rc_mid_cli_fail, 2)

        # Overall portfolio payoff_ratio check catches Simpson's paradox even if every individual run >= 1.80
        deals_sx_a = self._build_deals_for_target("AUDJPYm", wins=10, losses=90, win_amt=18.0, loss_amt=10.0, interleave=True)
        deals_sx_b = self._build_deals_for_target("CADJPYm", wins=90, losses=10, win_amt=1.8, loss_amt=1.0, interleave=True)
        rep_sxa = os.path.join(self.tmp_dir, "sxa.htm")
        rep_sxb = os.path.join(self.tmp_dir, "sxb.htm")
        with open(rep_sxa, "wb") as f:
            f.write(_make_mt5_report_html(expert="EA_A", symbol="AUDJPYm", deals_rows=deals_sx_a).encode("utf-16"))
        with open(rep_sxb, "wb") as f:
            f.write(_make_mt5_report_html(expert="EA_B", symbol="CADJPYm", deals_rows=deals_sx_b).encode("utf-16"))

        res_sx = aggregate_portfolio.aggregate_single_symbol_runs(
            [(rep_sxa, eq_1), (rep_sxb, eq_2)],
            targets={"min_position_winrate_pct": 0.0, "min_deal_winrate_pct": 0.0, "min_payoff_ratio": 1.80},
        )
        self.assertTrue(all(rp["payoff_ok"] for rp in res_sx["metrics"]["run_payoffs"]))
        self.assertLess(res_sx["metrics"]["payoff_ratio"], 1.80)
        self.assertFalse(res_sx["gate"]["checks"]["payoff_ok"])
        self.assertFalse(res_sx["gate"]["passed"])

        # validate_multi_symbol_report respects min_payoff_ratio parameter
        res_multi_fail = aggregate_portfolio.validate_multi_symbol_report(
            rep_mid,
            targets={"min_position_winrate_pct": 0.0, "min_deal_winrate_pct": 0.0, "min_trades_per_month": 1.0, "min_profit_factor": 1.0},
            min_payoff_ratio=1.80,
        )
        self.assertFalse(res_multi_fail["gate"]["checks"]["payoff_ok"])
        self.assertFalse(res_multi_fail["gate"]["passed"])

        res_multi_pass = aggregate_portfolio.validate_multi_symbol_report(
            rep_1,
            targets={"min_position_winrate_pct": 0.0, "min_deal_winrate_pct": 0.0, "min_trades_per_month": 1.0, "min_profit_factor": 1.0},
            min_payoff_ratio=1.80,
        )
        self.assertTrue(res_multi_pass["gate"]["checks"]["payoff_ok"])
        self.assertTrue(res_multi_pass["gate"]["passed"])

    def test_per_symbol_accumulation_across_overlapping_runs(self) -> None:
        # Two separate EAs both trading EURUSDm:
        # Run 1: 6 wins (+50 = +300), 4 losses (-20 = -80) -> net +220, 10 pos
        # Run 2: 8 wins (+40 = +320), 2 losses (-25 = -50) -> net +270, 10 pos
        # Combined EURUSDm: 20 pos, 14 wins (70%), 6 losses, gp=620, gl=-130, net=490, pf=4.7692, 1.67/mo
        deals_1 = self._build_deals_for_target("EURUSDm", wins=6, losses=4, win_amt=50.0, loss_amt=20.0)
        deals_2 = self._build_deals_for_target("EURUSDm", wins=8, losses=2, win_amt=40.0, loss_amt=25.0)

        rep_1 = os.path.join(self.tmp_dir, "eur1.htm")
        rep_2 = os.path.join(self.tmp_dir, "eur2.htm")
        eq_1 = os.path.join(self.tmp_dir, "eur1_eq.csv")
        eq_2 = os.path.join(self.tmp_dir, "eur2_eq.csv")
        with open(rep_1, "wb") as f:
            f.write(_make_mt5_report_html(expert="EA1", symbol="EURUSDm", deals_rows=deals_1).encode("utf-16"))
        with open(rep_2, "wb") as f:
            f.write(_make_mt5_report_html(expert="EA2", symbol="EURUSDm", deals_rows=deals_2).encode("utf-16"))
        for eq in (eq_1, eq_2):
            with open(eq, "w", encoding="utf-8") as f:
                f.write("time,equity\n2025.12.21 00:00,10000.0\n2026.12.20 00:00,10200.0\n")

        res = aggregate_portfolio.aggregate_single_symbol_runs([(rep_1, eq_1), (rep_2, eq_2)])
        sym_stats = res["metrics"]["per_symbol"]["EURUSDm"]
        self.assertEqual(sym_stats["positions"], 20)
        self.assertEqual(sym_stats["wins"], 14)
        self.assertEqual(sym_stats["losses"], 6)
        self.assertAlmostEqual(sym_stats["net_profit"], 490.0, places=2)
        self.assertAlmostEqual(sym_stats["gross_profit"], 620.0, places=2)
        self.assertAlmostEqual(sym_stats["gross_loss"], -130.0, places=2)
        self.assertAlmostEqual(sym_stats["position_winrate_pct"], 70.0, places=2)
        self.assertAlmostEqual(sym_stats["profit_factor"], round(620.0 / 130.0, 4), places=4)
        self.assertAlmostEqual(sym_stats["trades_per_month"], round(20 / 12.0, 2), places=2)


class TestRunTesterContract(unittest.TestCase):
    def test_stale_csv_cleanup_before_terminal_launch(self) -> None:
        script = run_tester.build_run_script(
            work_dir="/config/mt5_tester_work",
            report_rel="out.htm",
            stem="out",
            ini_b64="AA==",
            timeout_sec=60,
        )
        clean_cmd = "find \"$WORK/MQL5/Files\" \"$WORK/Tester\" -type f -name '*.csv' -delete"
        self.assertIn(clean_cmd, script)
        self.assertLess(script.index(clean_cmd), script.index("terminal64.exe"))
    def test_fail_closed_container_guard(self) -> None:
        orig = os.environ.get("CONTAINER_NAME")
        try:
            os.environ.pop("CONTAINER_NAME", None)
            with self.assertRaises(run_tester.TesterRunnerError):
                run_tester.enforce_lab_isolation()
            os.environ["CONTAINER_NAME"] = "forex-mt5-suite"
            with self.assertRaises(run_tester.TesterRunnerError):
                run_tester.enforce_lab_isolation()
            os.environ["CONTAINER_NAME"] = "forex-mt5-lab"
            run_tester.enforce_lab_isolation()
        finally:
            if orig is None:
                os.environ.pop("CONTAINER_NAME", None)
            else:
                os.environ["CONTAINER_NAME"] = orig

    def test_tester_ini_utf16le_bom_and_strip_experts_prefix(self) -> None:
        raw = run_tester.build_tester_ini(
            expert="Experts\\MyEA.ex5",
            preset="my_preset.set",
            symbol="EURUSDm",
            timeframe="M15",
            model=4,
            from_date="2023.12.21",
            to_date="2025.12.20",
            report_name="out.htm",
        )
        self.assertTrue(raw.startswith(b"\xff\xfe"))
        txt = raw.decode("utf-16")
        self.assertIn("Expert=MyEA.ex5\r\n", txt)
        self.assertIn("Optimization=0\r\n", txt)
        self.assertIn("Model=4\r\n", txt)
        self.assertIn("ShutdownTerminal=1\r\n", txt)
        self.assertIn("Server=Exness-MT5Trial9\r\n", txt)


if __name__ == "__main__":
    unittest.main()
