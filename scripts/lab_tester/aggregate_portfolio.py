#!/usr/bin/env python3
"""
Portfolio Evaluator & Aggregator for MT5 Strategy Tester Reports.

Supports two strictly validated modes:
  1. Primary (Single Multi-Symbol Portfolio EA Report):
     Directly validates an official MT5 multi-symbol OOS .htm report.
  2. Fallback (Separate Single-Symbol Runs + Mandatory MQL_TESTER Per-Bar Equity CSVs):
     Requires a per-bar floating equity CSV for EVERY run, enforces FIFO in->out
     pairing with max 1 position/symbol and 0 partial closes, merges overlapping
     floating equity chronologically across all runs, and rejects un-simulated
     cross-symbol concurrency caps.
"""

from __future__ import annotations

import argparse
import csv
import datetime as dt
import json
import os
import re
import sys
from collections import defaultdict
from typing import Any

# Support both module import and direct script execution
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from parse_report import (
    ReportParseError,
    ReportValidationError,
    compute_payoff_metrics,
    compute_period_months,
    parse_report,
)


class PortfolioAggregationError(Exception):
    """Raised when portfolio inputs violate mandatory equity-curve or pairing rules."""


DEFAULT_TARGETS = {
    "min_position_winrate_pct": 80.0,
    "min_deal_winrate_pct": 80.0,
    "min_profit_factor": 2.0,
    "max_equity_dd_rel_pct": 3.0,
    "max_balance_dd_rel_pct": 3.0,
    "min_trades_per_month": 20.0,
}


def _matches_pattern(pattern: str, text: str) -> bool:
    if not pattern or not text:
        return False
    try:
        return re.search(pattern, text, re.IGNORECASE) is not None
    except re.error:
        return pattern.lower() in text.lower()


def _is_payoff_exempt(patterns: list[str] | None, *candidates: str) -> bool:
    if not patterns:
        return False
    expanded: list[str] = []
    for c in candidates:
        if not c:
            continue
        expanded.append(c)
        base = os.path.basename(c)
        if base:
            expanded.append(base)
            stem = os.path.splitext(base)[0]
            if stem:
                expanded.append(stem)
    for pat in patterns:
        if any(_matches_pattern(pat, cand) for cand in expanded):
            return True
    return False


def _payoff_passes(
    pr: float | None,
    positions: int,
    min_payoff_ratio: float = 1.0,
) -> bool:
    if positions <= 0:
        return False
    if pr is None:
        return True
    if min_payoff_ratio == 1.0:
        return pr > 1.0
    return pr >= min_payoff_ratio


def evaluate_gates(
    metrics: dict[str, Any],
    targets: dict[str, float] | None = None,
    *,
    require_payoff_gt_1: bool = False,
) -> dict[str, Any]:
    t = dict(DEFAULT_TARGETS)
    req_payoff = require_payoff_gt_1
    min_payoff = 1.0
    if targets:
        for k, v in targets.items():
            if k == "require_payoff_gt_1":
                req_payoff = req_payoff or bool(v)
            elif k == "min_payoff_ratio":
                min_payoff = float(v)
                t[k] = min_payoff
                req_payoff = True
            else:
                t[k] = v

    checks: dict[str, bool] = {
        "position_winrate_ok": metrics["position_winrate_pct"] >= t["min_position_winrate_pct"],
        "deal_winrate_ok": metrics["deal_winrate_pct"] >= t["min_deal_winrate_pct"],
        "profit_factor_ok": (
            metrics["profit_factor"] is not None and metrics["profit_factor"] >= t["min_profit_factor"]
        ),
        "equity_dd_ok": metrics["equity_drawdown_relative_pct"] < t["max_equity_dd_rel_pct"],
        "balance_dd_ok": metrics["balance_drawdown_relative_pct"] < t["max_balance_dd_rel_pct"],
        "trades_per_month_ok": metrics["trades_per_month"] >= t["min_trades_per_month"],
    }
    if req_payoff:
        portfolio_pr = metrics.get("payoff_ratio")
        portfolio_pos = int(metrics.get("positions", 0))
        portfolio_payoff_ok = _payoff_passes(portfolio_pr, portfolio_pos, min_payoff)
        run_payoffs = metrics.get("run_payoffs")
        if run_payoffs is not None:
            def _run_ok(rp: dict[str, Any]) -> bool:
                if rp.get("exempt"):
                    return True
                if "payoff_ratio" in rp and "positions" in rp:
                    return bool(rp.get("payoff_ok", True)) and _payoff_passes(
                        rp.get("payoff_ratio"), int(rp["positions"]), min_payoff
                    )
                return bool(rp.get("payoff_ok"))

            checks["payoff_ok"] = (
                len(run_payoffs) > 0
                and all(_run_ok(rp) for rp in run_payoffs)
                and portfolio_payoff_ok
            )
        else:
            exempt = bool(metrics.get("payoff_exempt", False))
            checks["payoff_ok"] = exempt or portfolio_payoff_ok
    return {
        "passed": all(checks.values()),
        "checks": checks,
        "targets": t,
    }


def _parse_timestamp(raw: str) -> dt.datetime:
    s = raw.strip()
    for fmt in ("%Y.%m.%d %H:%M:%S", "%Y.%m.%d %H:%M", "%Y-%m-%d %H:%M:%S", "%Y-%m-%d %H:%M"):
        try:
            return dt.datetime.strptime(s, fmt)
        except ValueError:
            continue
    raise PortfolioAggregationError(f"Unrecognized timestamp format in equity CSV: '{raw}'")


def load_equity_csv(csv_path: str) -> list[tuple[dt.datetime, float]]:
    """
    Load mandatory MQL_TESTER per-bar floating equity CSV.
    Accepts comma/semicolon/tab delimiters and header or headerless rows containing
    timestamp + equity (supports columns like time,equity or time,balance,equity).
    """
    if not csv_path or not os.path.isfile(csv_path):
        raise PortfolioAggregationError(f"Mandatory MQL_TESTER per-bar floating equity CSV missing: '{csv_path}'")

    with open(csv_path, "r", encoding="utf-8-sig", errors="replace") as f:
        lines = [ln.strip() for ln in f if ln.strip()]

    if not lines:
        raise PortfolioAggregationError(f"Equity CSV is empty: '{csv_path}'")

    sample = lines[0]
    delim = ";" if ";" in sample else ("\t" if "\t" in sample else ",")
    reader = csv.reader(lines, delimiter=delim)
    rows = [r for r in reader if r]

    header = [c.strip().lower() for c in rows[0]]
    time_idx = 0
    eq_idx = 1
    start_row = 0

    # Detect header row if first cell is not a timestamp
    is_header = False
    try:
        _parse_timestamp(rows[0][0])
    except PortfolioAggregationError:
        is_header = True

    if is_header:
        start_row = 1
        for i, col in enumerate(header):
            if col in ("time", "timestamp", "datetime", "date"):
                time_idx = i
            elif col in ("equity", "floating_equity"):
                eq_idx = i
        if "equity" not in header and "floating_equity" not in header and len(header) >= 3:
            # Fallback if header is e.g. dt,bal,eq
            eq_idx = len(header) - 1

    series: list[tuple[dt.datetime, float]] = []
    for row in rows[start_row:]:
        if len(row) <= max(time_idx, eq_idx):
            continue
        ts = _parse_timestamp(row[time_idx])
        val = float(row[eq_idx].replace(" ", "").replace(",", "."))
        series.append((ts, val))

    if not series:
        raise PortfolioAggregationError(f"No valid equity data rows in '{csv_path}'")

    series.sort(key=lambda x: x[0])
    return series


def compute_relative_drawdown(values: list[float]) -> tuple[float, float]:
    """Return (max_relative_dd_pct, max_dd_amount) from a chronological equity/balance series."""
    if not values:
        return 0.0, 0.0
    peak = values[0]
    max_dd_pct = 0.0
    max_dd_amt = 0.0
    for v in values:
        if v > peak:
            peak = v
        if peak > 0:
            dd_amt = peak - v
            dd_pct = (dd_amt / peak) * 100.0
            if dd_pct > max_dd_pct:
                max_dd_pct = dd_pct
            if dd_amt > max_dd_amt:
                max_dd_amt = dd_amt
    return round(max_dd_pct, 4), round(max_dd_amt, 2)


def validate_multi_symbol_report(
    report_path: str,
    *,
    expected_from: str | None = "2025.12.21",
    expected_to: str | None = "2026.12.20",
    min_history_quality: float = 99.0,
    targets: dict[str, float] | None = None,
    require_payoff_gt_1: bool = False,
    payoff_exempt: list[str] | None = None,
    min_payoff_ratio: float = 1.0,
) -> dict[str, Any]:
    merged_targets = dict(targets) if targets else {}
    effective_min_payoff = (
        float(merged_targets["min_payoff_ratio"])
        if ("min_payoff_ratio" in merged_targets and min_payoff_ratio == 1.0)
        else float(min_payoff_ratio)
    )
    if min_payoff_ratio != 1.0 or "min_payoff_ratio" in merged_targets:
        merged_targets["min_payoff_ratio"] = effective_min_payoff
    effective_req_payoff = require_payoff_gt_1 or ("min_payoff_ratio" in merged_targets)

    parsed = parse_report(
        report_path,
        min_history_quality=min_history_quality,
        expected_from=expected_from,
        expected_to=expected_to,
        strict=True,
    )
    exempt = _is_payoff_exempt(payoff_exempt, report_path, parsed["expert"])
    pr = parsed["payoff_ratio"]
    run_payoff_ok = exempt or _payoff_passes(pr, parsed["position_count"], effective_min_payoff)
    run_payoffs = [
        {
            "report_path": parsed["report_path"],
            "equity_csv_path": "",
            "expert": parsed["expert"],
            "symbol": parsed["symbol"],
            "positions": parsed["position_count"],
            "avg_win": parsed["avg_win"],
            "avg_loss": parsed["avg_loss"],
            "payoff_ratio": pr,
            "exempt": exempt,
            "payoff_ok": run_payoff_ok,
        }
    ]
    metrics = {
        "mode": "single_multi_symbol_report",
        "expert": parsed["expert"],
        "from_date": parsed["from_date"],
        "to_date": parsed["to_date"],
        "period_months": parsed["period_months"],
        "history_quality_pct": parsed["history_quality_pct"],
        "initial_deposit": parsed["initial_deposit"],
        "net_profit": parsed["net_profit"],
        "gross_profit": parsed["gross_profit"],
        "gross_loss": parsed["gross_loss"],
        "profit_factor": parsed["profit_factor"],
        "positions": parsed["position_count"],
        "position_winrate_pct": parsed["position_winrate_pct"],
        "deal_winrate_pct": parsed["profit_trades_mt5_pct"],
        "avg_win": parsed["avg_win"],
        "avg_loss": parsed["avg_loss"],
        "payoff_ratio": pr,
        "payoff_exempt": exempt,
        "run_payoffs": run_payoffs,
        "equity_drawdown_relative_pct": parsed["equity_drawdown_relative_pct"],
        "balance_drawdown_relative_pct": parsed["balance_drawdown_relative_pct"],
        "trades_per_month": parsed["trades_per_month"],
        "partial_close_count": parsed["partial_close_count"],
        "per_symbol": parsed["per_symbol"],
    }
    gate = evaluate_gates(
        metrics,
        merged_targets or None,
        require_payoff_gt_1=effective_req_payoff,
    )
    return {"metrics": metrics, "gate": gate}


def aggregate_single_symbol_runs(
    runs: list[tuple[str, str]],
    *,
    expected_from: str | None = "2025.12.21",
    expected_to: str | None = "2026.12.20",
    min_history_quality: float = 99.0,
    base_deposit: float | None = None,
    targets: dict[str, float] | None = None,
    require_payoff_gt_1: bool = False,
    payoff_exempt: list[str] | None = None,
    min_payoff_ratio: float = 1.0,
) -> dict[str, Any]:
    """
    Aggregate separate single-symbol Strategy Tester runs using mandatory per-bar
    floating equity CSVs.

    `runs` is a list of (report_htm_path, equity_csv_path) tuples.
    """
    if not runs:
        raise PortfolioAggregationError("At least one (report_htm, equity_csv) run is required.")

    merged_targets = dict(targets) if targets else {}
    effective_min_payoff = (
        float(merged_targets["min_payoff_ratio"])
        if ("min_payoff_ratio" in merged_targets and min_payoff_ratio == 1.0)
        else float(min_payoff_ratio)
    )
    if min_payoff_ratio != 1.0 or "min_payoff_ratio" in merged_targets:
        merged_targets["min_payoff_ratio"] = effective_min_payoff
    effective_req_payoff = require_payoff_gt_1 or ("min_payoff_ratio" in merged_targets)

    parsed_runs: list[dict[str, Any]] = []
    run_payoffs: list[dict[str, Any]] = []
    equity_series_list: list[tuple[float, list[tuple[dt.datetime, float]]]] = []

    ref_from: str | None = expected_from
    ref_to: str | None = expected_to

    for report_path, equity_csv_path in runs:
        if not equity_csv_path:
            raise PortfolioAggregationError(
                f"Run '{report_path}' has no equity CSV. Mandatory MQL_TESTER per-bar floating equity CSV is required."
            )
        p = parse_report(
            report_path,
            min_history_quality=min_history_quality,
            expected_from=ref_from,
            expected_to=ref_to,
            strict=True,
        )
        if ref_from is None:
            ref_from = p["from_date"]
        if ref_to is None:
            ref_to = p["to_date"]
        if p["from_date"] != ref_from or p["to_date"] != ref_to:
            raise PortfolioAggregationError(
                f"Run '{report_path}' period {p['from_date']}-{p['to_date']} mismatches {ref_from}-{ref_to}."
            )
        if p["partial_close_count"] > 0:
            raise PortfolioAggregationError(
                f"Run '{report_path}' contains {p['partial_close_count']} partial close(s); "
                "fallback portfolio aggregation forbids partial closes."
            )
        for sym, max_c in p["max_concurrent_per_symbol"].items():
            if max_c > 1:
                raise PortfolioAggregationError(
                    f"Run '{report_path}' had {max_c} concurrent open positions on '{sym}'; "
                    "fallback portfolio aggregation requires max 1 position/symbol."
                )

        eq_series = load_equity_csv(equity_csv_path)
        parsed_runs.append(p)
        equity_series_list.append((p["initial_deposit"], eq_series))

        exempt = _is_payoff_exempt(payoff_exempt, report_path, equity_csv_path, p["expert"])
        pr = p["payoff_ratio"]
        run_payoff_ok = exempt or _payoff_passes(pr, p["position_count"], effective_min_payoff)
        run_payoffs.append(
            {
                "report_path": p["report_path"],
                "equity_csv_path": os.path.abspath(equity_csv_path),
                "expert": p["expert"],
                "symbol": p["symbol"],
                "positions": p["position_count"],
                "avg_win": p["avg_win"],
                "avg_loss": p["avg_loss"],
                "payoff_ratio": pr,
                "exempt": exempt,
                "payoff_ok": run_payoff_ok,
            }
        )

    deposit = base_deposit if base_deposit is not None else parsed_runs[0]["initial_deposit"]
    months = compute_period_months(ref_from, ref_to)  # type: ignore[arg-type]

    # Merge chronological union of all bar timestamps across all runs
    all_timestamps = sorted({ts for _, s in equity_series_list for ts, _ in s})
    n_runs = len(equity_series_list)
    cursors = [0] * n_runs
    current_eq = [init_dep for init_dep, _ in equity_series_list]
    combined_equity_curve: list[float] = [deposit]

    for ts in all_timestamps:
        for i in range(n_runs):
            _, s = equity_series_list[i]
            idx = cursors[i]
            while idx < len(s) and s[idx][0] <= ts:
                current_eq[i] = s[idx][1]
                idx += 1
            cursors[i] = idx
        total_pnl_delta = sum(current_eq[i] - equity_series_list[i][0] for i in range(n_runs))
        combined_equity_curve.append(deposit + total_pnl_delta)

    eq_dd_pct, eq_dd_amt = compute_relative_drawdown(combined_equity_curve)

    # Merge closed positions chronologically for balance DD & trade metrics
    all_positions: list[dict[str, Any]] = []
    total_out_deals = 0
    total_out_wins = 0
    per_symbol: dict[str, Any] = {}
    by_sym_positions: dict[str, list[dict[str, Any]]] = defaultdict(list)

    for p in parsed_runs:
        all_positions.extend(p["closed_positions"])
        for pos in p["closed_positions"]:
            by_sym_positions[pos["symbol"]].append(pos)
        total_out_deals += p["out_deal_count"]
        total_out_wins += round(p["out_deal_winrate_pct"] / 100.0 * p["out_deal_count"])
        for sym, sdata in p["per_symbol"].items():
            if sym not in per_symbol:
                per_symbol[sym] = {
                    "positions": sdata["positions"],
                    "wins": sdata["wins"],
                    "losses": sdata["losses"],
                    "net_profit": sdata["net_profit"],
                    "gross_profit": sdata["gross_profit"],
                    "gross_loss": sdata["gross_loss"],
                    "partial_close_count": sdata["partial_close_count"],
                }
            else:
                acc = per_symbol[sym]
                acc["positions"] += sdata["positions"]
                acc["wins"] += sdata["wins"]
                acc["losses"] += sdata["losses"]
                acc["net_profit"] += sdata["net_profit"]
                acc["gross_profit"] += sdata["gross_profit"]
                acc["gross_loss"] += sdata["gross_loss"]
                acc["partial_close_count"] += sdata["partial_close_count"]

    for sym, acc in sorted(per_symbol.items()):
        pos_cnt = acc["positions"]
        gp = acc["gross_profit"]
        gl = acc["gross_loss"]
        acc["net_profit"] = round(acc["net_profit"], 2)
        acc["gross_profit"] = round(gp, 2)
        acc["gross_loss"] = round(gl, 2)
        acc["position_winrate_pct"] = round(acc["wins"] / pos_cnt * 100.0, 2) if pos_cnt else 0.0
        sym_pf = (gp / abs(gl)) if gl < 0 else (float("inf") if gp > 0 else 0.0)
        acc["profit_factor"] = round(sym_pf, 4) if sym_pf != float("inf") else None
        acc["trades_per_month"] = round(pos_cnt / months, 2) if months > 0 else 0.0
        if by_sym_positions.get(sym):
            sym_avg_win, sym_avg_loss, sym_payoff = compute_payoff_metrics(by_sym_positions[sym])
        else:
            sym_avg_win = round(gp / acc["wins"], 4) if acc["wins"] > 0 else 0.0
            sym_avg_loss = round(abs(gl) / acc["losses"], 4) if acc["losses"] > 0 else 0.0
            if acc["wins"] == 0:
                sym_payoff = 0.0
            elif sym_avg_loss == 0.0:
                sym_payoff = None
            else:
                sym_payoff = round(sym_avg_win / sym_avg_loss, 4)
        acc["avg_win"] = sym_avg_win
        acc["avg_loss"] = sym_avg_loss
        acc["payoff_ratio"] = sym_payoff

    all_positions.sort(key=lambda pos: (_parse_timestamp(pos["close_time"]), _parse_timestamp(pos["open_time"])))
    bal = deposit
    balance_curve = [bal]
    for pos in all_positions:
        bal += pos["net_pnl"]
        balance_curve.append(bal)

    bal_dd_pct, bal_dd_amt = compute_relative_drawdown(balance_curve)

    gross_profit = sum(pos["net_pnl"] for pos in all_positions if pos["net_pnl"] > 0.0)
    gross_loss = sum(pos["net_pnl"] for pos in all_positions if pos["net_pnl"] <= 0.0)
    net_profit = gross_profit + gross_loss
    pf = (gross_profit / abs(gross_loss)) if gross_loss < 0 else (float("inf") if gross_profit > 0 else 0.0)
    pos_count = len(all_positions)
    pos_wins = sum(1 for pos in all_positions if pos["net_pnl"] > 0.0)
    pos_wr = (pos_wins / pos_count * 100.0) if pos_count else 0.0
    deal_wr = (total_out_wins / total_out_deals * 100.0) if total_out_deals else pos_wr
    trades_per_month = (pos_count / months) if months > 0 else 0.0
    avg_win, avg_loss, payoff_ratio = compute_payoff_metrics(all_positions)

    metrics = {
        "mode": "aggregated_single_symbol_with_equity_csv",
        "run_count": len(parsed_runs),
        "from_date": ref_from,
        "to_date": ref_to,
        "period_months": round(months, 4),
        "min_history_quality_pct": min(p["history_quality_pct"] for p in parsed_runs),
        "initial_deposit": deposit,
        "net_profit": round(net_profit, 2),
        "gross_profit": round(gross_profit, 2),
        "gross_loss": round(gross_loss, 2),
        "profit_factor": round(pf, 4) if pf != float("inf") else None,
        "positions": pos_count,
        "position_wins": pos_wins,
        "position_losses": pos_count - pos_wins,
        "position_winrate_pct": round(pos_wr, 4),
        "deal_winrate_pct": round(deal_wr, 4),
        "avg_win": avg_win,
        "avg_loss": avg_loss,
        "payoff_ratio": payoff_ratio,
        "run_payoffs": run_payoffs,
        "equity_drawdown_relative_pct": eq_dd_pct,
        "equity_drawdown_relative_amt": eq_dd_amt,
        "balance_drawdown_relative_pct": bal_dd_pct,
        "balance_drawdown_relative_amt": bal_dd_amt,
        "trades_per_month": round(trades_per_month, 4),
        "partial_close_count": 0,
        "per_symbol": per_symbol,
    }
    gate = evaluate_gates(
        metrics,
        merged_targets or None,
        require_payoff_gt_1=effective_req_payoff,
    )
    return {"metrics": metrics, "gate": gate}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Evaluate multi-symbol EA report or aggregate single-symbol runs with equity CSVs.")
    ap.add_argument("--multi-symbol-report", default=None, help="Path to single Native Multi-Symbol Portfolio EA .htm report")
    ap.add_argument(
        "--pair",
        action="append",
        default=[],
        help="Single-symbol run pair formatted as '<report.htm>,<equity.csv>' (repeatable)",
    )
    ap.add_argument("--manifest", default=None, help="JSON file list of {'report': ..., 'equity_csv': ...}")
    ap.add_argument("--expected-from", default="2025.12.21", help="Expected FromDate (default OOS 2025.12.21)")
    ap.add_argument("--expected-to", default="2026.12.20", help="Expected ToDate (default OOS 2026.12.20)")
    ap.add_argument("--any-dates", action="store_true", help="Skip strict FromDate/ToDate matching")
    ap.add_argument("--min-history-quality", type=float, default=99.0, help="Minimum History Quality %")
    ap.add_argument("--base-deposit", type=float, default=None, help="Shared base deposit for fallback aggregation")
    ap.add_argument(
        "--min-winrate",
        type=float,
        default=None,
        help="Override both min_position_winrate_pct and min_deal_winrate_pct targets",
    )
    ap.add_argument(
        "--min-trades-per-month",
        type=float,
        default=None,
        help="Override min_trades_per_month target (default 20.0)",
    )
    ap.add_argument(
        "--min-pf",
        type=float,
        default=None,
        help="Override min_profit_factor target (default 2.0)",
    )
    ap.add_argument(
        "--tp-gt-sl-mode",
        action="store_true",
        help="Enable TP > SL mode (sets min winrate targets to 0.0 and requires per-run and portfolio payoff_ratio > 1.0 or >= --min-payoff)",
    )
    ap.add_argument(
        "--min-payoff",
        type=float,
        default=None,
        help="Minimum payoff_ratio target (defaults to 1.0 with --tp-gt-sl-mode: pr > 1.0 when 1.0, pr >= min_payoff when > 1.0)",
    )
    ap.add_argument(
        "--payoff-exempt",
        action="append",
        default=[],
        help="Substring/regex pattern (e.g. amr_xau / amr_gold_rebound) exempt from per-run payoff_ratio > 1.0 check (repeatable)",
    )
    ap.add_argument("--json", action="store_true", help="Output JSON")
    args = ap.parse_args(argv)

    exp_from = None if args.any_dates else args.expected_from
    exp_to = None if args.any_dates else args.expected_to

    targets: dict[str, float] = {}
    require_payoff_gt_1 = False
    min_payoff_ratio = 1.0
    if args.tp_gt_sl_mode:
        targets["min_position_winrate_pct"] = 0.0
        targets["min_deal_winrate_pct"] = 0.0
        targets["min_payoff_ratio"] = 1.0
        require_payoff_gt_1 = True
    if args.min_payoff is not None:
        min_payoff_ratio = args.min_payoff
        targets["min_payoff_ratio"] = args.min_payoff
        require_payoff_gt_1 = True
    if args.min_winrate is not None:
        targets["min_position_winrate_pct"] = args.min_winrate
        targets["min_deal_winrate_pct"] = args.min_winrate
    if args.min_trades_per_month is not None:
        targets["min_trades_per_month"] = args.min_trades_per_month
    if args.min_pf is not None:
        targets["min_profit_factor"] = args.min_pf

    try:
        if args.multi_symbol_report:
            result = validate_multi_symbol_report(
                args.multi_symbol_report,
                expected_from=exp_from,
                expected_to=exp_to,
                min_history_quality=args.min_history_quality,
                targets=targets or None,
                require_payoff_gt_1=require_payoff_gt_1,
                payoff_exempt=args.payoff_exempt,
                min_payoff_ratio=min_payoff_ratio,
            )
        else:
            runs: list[tuple[str, str]] = []
            if args.manifest:
                with open(args.manifest, "r", encoding="utf-8") as f:
                    items = json.load(f)
                for item in items:
                    runs.append((item["report"], item.get("equity_csv", "")))
            for p in args.pair:
                if "," not in p:
                    raise PortfolioAggregationError(f"Invalid --pair '{p}'; expected '<report.htm>,<equity.csv>'")
                rep, eq = p.split(",", 1)
                runs.append((rep.strip(), eq.strip()))
            if not runs:
                raise PortfolioAggregationError("Specify --multi-symbol-report, --manifest, or --pair.")
            result = aggregate_single_symbol_runs(
                runs,
                expected_from=exp_from,
                expected_to=exp_to,
                min_history_quality=args.min_history_quality,
                base_deposit=args.base_deposit,
                targets=targets or None,
                require_payoff_gt_1=require_payoff_gt_1,
                payoff_exempt=args.payoff_exempt,
                min_payoff_ratio=min_payoff_ratio,
            )
    except (PortfolioAggregationError, ReportParseError, ReportValidationError, OSError, KeyError, json.JSONDecodeError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    if args.json:
        print(json.dumps(result, indent=2))
    else:
        m = result["metrics"]
        g = result["gate"]
        status = "PASS" if g["passed"] else "FAIL"
        print(
            f"[{status}] Mode={m['mode']} | Period={m['from_date']}..{m['to_date']} ({m['period_months']:.2f}m)\n"
            f"  Net={m['net_profit']:.2f} | PF={m['profit_factor']} | "
            f"Pos={m['positions']} ({m['trades_per_month']:.2f}/mo)\n"
            f"  PosWR={m['position_winrate_pct']:.2f}% | DealWR={m['deal_winrate_pct']:.2f}% | "
            f"Payoff={m.get('payoff_ratio')} | EqDD={m['equity_drawdown_relative_pct']:.2f}% | "
            f"BalDD={m['balance_drawdown_relative_pct']:.2f}%\n"
            f"  Checks={g['checks']}"
        )

    return 0 if result["gate"]["passed"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
