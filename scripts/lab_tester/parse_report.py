#!/usr/bin/env python3
"""
MT5 Strategy Tester HTML Report Parser (.htm UTF-16LE / UTF-8).

Extracts summary metrics, asserts History Quality >= 99% and exact FromDate-ToDate
range, reconstructs true closed positions via FIFO in->out deal pairing (preventing
partial-TP winrate inflation), and computes Position-level Winrate %, Trades/Month,
Profit Factor, Equity/Balance Drawdown Relative %, and per-symbol breakdown.
"""

from __future__ import annotations

import argparse
import calendar
import datetime as dt
import json
import os
import re
import sys
from collections import defaultdict, deque
from html.parser import HTMLParser
from typing import Any


class ReportParseError(Exception):
    """Raised when an MT5 report cannot be decoded or is missing required sections."""


class ReportValidationError(Exception):
    """Raised when a report fails History Quality or date range assertions."""


def decode_report_bytes(raw: bytes) -> str:
    """Decode UTF-16LE/BE (with or without BOM) or UTF-8 HTML report bytes."""
    if not raw:
        raise ReportParseError("Empty report file.")
    if raw.startswith(b"\xff\xfe") or raw.startswith(b"\xfe\xff"):
        return raw.decode("utf-16")
    if raw.startswith(b"\xef\xbb\xbf"):
        return raw.decode("utf-8-sig")
    # Heuristic for BOM-less UTF-16LE (common in some exports)
    sample = raw[:200]
    if b"\x00" in sample:
        null_even = sum(1 for i in range(0, len(sample), 2) if sample[i : i + 1] == b"\x00")
        null_odd = sum(1 for i in range(1, len(sample), 2) if sample[i : i + 1] == b"\x00")
        if null_odd > null_even * 2:
            return raw.decode("utf-16-le")
        if null_even > null_odd * 2:
            return raw.decode("utf-16-be")
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError:
        return raw.decode("latin-1")


def read_report_text(path: str) -> str:
    with open(path, "rb") as f:
        return decode_report_bytes(f.read())


class _TableRowParser(HTMLParser):
    """Extracts <tr> rows as lists of cleaned cell text strings."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.rows: list[list[str]] = []
        self._in_tr = False
        self._in_cell = False
        self._cur_row: list[str] = []
        self._cur_cell: list[str] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        t = tag.lower()
        if t == "tr":
            self._in_tr = True
            self._cur_row = []
        elif t in ("td", "th") and self._in_tr:
            self._in_cell = True
            self._cur_cell = []
        elif t == "br" and self._in_cell:
            self._cur_cell.append(" ")

    def handle_endtag(self, tag: str) -> None:
        t = tag.lower()
        if t in ("td", "th") and self._in_cell:
            text = "".join(self._cur_cell).replace("\xa0", " ")
            text = re.sub(r"\s+", " ", text).strip()
            self._cur_row.append(text)
            self._in_cell = False
        elif t == "tr" and self._in_tr:
            if any(cell != "" for cell in self._cur_row):
                self.rows.append(self._cur_row)
            self._in_tr = False

    def handle_data(self, data: str) -> None:
        if self._in_cell:
            self._cur_cell.append(data)


def parse_mt5_float(val: str) -> float:
    """Parse MT5 numeric strings like '10 000.00', '-25.08', '1,234.56'."""
    cleaned = val.replace("\xa0", "").replace(" ", "").strip()
    if not cleaned:
        return 0.0
    # Handle comma thousands separator if '.' is decimal separator
    if "," in cleaned and "." in cleaned:
        cleaned = cleaned.replace(",", "")
    elif "," in cleaned and "." not in cleaned:
        # European decimal comma fallback
        cleaned = cleaned.replace(",", ".")
    return float(cleaned)


def parse_count_and_pct(val: str) -> tuple[int, float]:
    """Parse strings like '3 (75.00%)' or '165 (82.50%)'."""
    m = re.search(r"([-+]?\d[\d\s,]*)\s*\(\s*([-+]?\d+(?:[.,]\d+)?)\s*%\s*\)", val)
    if not m:
        raise ReportParseError(f"Could not parse count/percentage from '{val}'")
    cnt = int(parse_mt5_float(m.group(1)))
    pct = parse_mt5_float(m.group(2))
    return cnt, pct


def parse_dd_relative(val: str) -> tuple[float, float]:
    """Parse MT5 relative drawdown strings like '0.25% (25.08)' or '2.15% (215.00)'."""
    m = re.search(r"([-+]?\d+(?:[.,]\d+)?)\s*%\s*\(\s*([-+]?[\d\s.,]+)\s*\)", val)
    if not m:
        raise ReportParseError(f"Could not parse relative drawdown from '{val}'")
    pct = parse_mt5_float(m.group(1))
    amount = parse_mt5_float(m.group(2))
    return pct, amount


def parse_dd_maximal(val: str) -> tuple[float, float]:
    """Parse MT5 maximal drawdown strings like '25.08 (0.25%)'."""
    m = re.search(r"([-+]?[\d\s.,]+)\s*\(\s*([-+]?\d+(?:[.,]\d+)?)\s*%\s*\)", val)
    if not m:
        raise ReportParseError(f"Could not parse maximal drawdown from '{val}'")
    amount = parse_mt5_float(m.group(1))
    pct = parse_mt5_float(m.group(2))
    return amount, pct


def compute_period_months(from_date: str, to_date: str) -> float:
    """
    Compute exact duration in months for inclusive MT5 date ranges [from_date, to_date].
    For exact calendar spans like 2025.12.21 - 2026.12.20 (end+1d == 2026.12.21),
    returns exact integer months (12.0, 24.0, 36.0); otherwise uses days / 30.4375.
    """
    d1 = dt.datetime.strptime(from_date, "%Y.%m.%d").date()
    d2 = dt.datetime.strptime(to_date, "%Y.%m.%d").date()
    if d2 < d1:
        raise ReportParseError(f"Invalid period: ToDate {to_date} < FromDate {from_date}")
    end_excl = d2 + dt.timedelta(days=1)
    if end_excl.day == d1.day:
        return float((end_excl.year - d1.year) * 12 + (end_excl.month - d1.month))
    # Handle end-of-month alignment (e.g. Jan 31 -> Feb 28/29)
    last_dom = calendar.monthrange(end_excl.year, end_excl.month)[1]
    if d1.day > last_dom and end_excl.day == 1:
        return float((end_excl.year - d1.year) * 12 + (end_excl.month - d1.month) - 1)
    return (end_excl - d1).days / 30.4375


def _extract_kv_metrics(rows: list[list[str]]) -> dict[str, str]:
    kv: dict[str, str] = {}
    for row in rows:
        i = 0
        while i < len(row) - 1:
            cell = row[i]
            if cell.endswith(":"):
                key = cell[:-1].strip()
                val = row[i + 1].strip()
                if key not in kv or val:
                    kv[key] = val
                i += 2
            else:
                i += 1
    return kv


def _extract_deals(rows: list[list[str]]) -> list[dict[str, Any]]:
    header_idx = -1
    col_map: dict[str, int] = {}
    for idx, row in enumerate(rows):
        lower = [c.lower() for c in row]
        if "time" in lower and "deal" in lower and "symbol" in lower and "direction" in lower and "profit" in lower:
            header_idx = idx
            col_map = {c.lower(): pos for pos, c in enumerate(row)}
            break

    if header_idx == -1:
        return []

    deals: list[dict[str, Any]] = []
    for row in rows[header_idx + 1 :]:
        if len(row) < 11:
            continue
        deal_str = row[col_map["deal"]] if col_map["deal"] < len(row) else ""
        if not re.fullmatch(r"\d+", deal_str):
            continue
        time_str = row[col_map["time"]]
        if not re.match(r"\d{4}\.\d{2}\.\d{2}\s+\d{2}:\d{2}:\d{2}", time_str):
            continue

        def _get(name: str, default: str = "") -> str:
            pos = col_map.get(name, -1)
            return row[pos] if 0 <= pos < len(row) else default

        deals.append(
            {
                "time": time_str,
                "deal": int(deal_str),
                "symbol": _get("symbol"),
                "type": _get("type").lower(),
                "direction": _get("direction").lower(),
                "volume": parse_mt5_float(_get("volume", "0")),
                "price": parse_mt5_float(_get("price", "0")),
                "order": _get("order"),
                "commission": parse_mt5_float(_get("commission", "0")),
                "swap": parse_mt5_float(_get("swap", "0")),
                "profit": parse_mt5_float(_get("profit", "0")),
                "balance": parse_mt5_float(_get("balance", "0")),
                "comment": _get("comment"),
            }
        )
    return deals


def pair_deals_fifo(deals: list[dict[str, Any]]) -> dict[str, Any]:
    """
    Reconstruct true closed positions from MT5 Deals table using FIFO in->out pairing.

    Partial exits (multiple 'out' deals closing one 'in' entry) are aggregated into
    a single closed position so partial-TP splitting never inflates winrate.
    """
    open_queues: dict[str, deque[dict[str, Any]]] = defaultdict(deque)
    closed_positions: list[dict[str, Any]] = []
    max_concurrent_per_symbol: dict[str, int] = defaultdict(int)
    initial_deposit = 0.0
    out_deal_count = 0
    out_deal_wins = 0

    for d in deals:
        dtype = d["type"]
        direction = d["direction"]
        symbol = d["symbol"]

        if dtype == "balance":
            if initial_deposit == 0.0 and d["profit"] > 0:
                initial_deposit = d["profit"]
            continue

        if dtype not in ("buy", "sell"):
            continue

        def _open_lot(vol: float, comm: float) -> None:
            lot = {
                "symbol": symbol,
                "side": dtype,
                "open_time": d["time"],
                "open_deal": d["deal"],
                "orig_volume": vol,
                "rem_volume": vol,
                "entry_price": d["price"],
                "entry_commission": comm,
                "exit_legs": [],
            }
            open_queues[symbol].append(lot)
            if len(open_queues[symbol]) > max_concurrent_per_symbol[symbol]:
                max_concurrent_per_symbol[symbol] = len(open_queues[symbol])

        def _close_against_queue(close_vol: float, comm: float, swap: float, profit: float) -> float:
            nonlocal out_deal_count, out_deal_wins
            out_deal_count += 1
            if (profit + comm + swap) > 0.0:
                out_deal_wins += 1

            rem_to_close = close_vol
            q = open_queues[symbol]
            while rem_to_close > 1e-9 and q:
                lot = q[0]
                matched = min(lot["rem_volume"], rem_to_close)
                frac = matched / close_vol if close_vol > 0 else 1.0
                lot["exit_legs"].append(
                    {
                        "close_time": d["time"],
                        "close_deal": d["deal"],
                        "volume": matched,
                        "price": d["price"],
                        "profit": profit * frac,
                        "commission": comm * frac,
                        "swap": swap * frac,
                    }
                )
                lot["rem_volume"] -= matched
                rem_to_close -= matched

                if lot["rem_volume"] <= 1e-9:
                    q.popleft()
                    gross_leg_profit = sum(leg["profit"] for leg in lot["exit_legs"])
                    total_comm = lot["entry_commission"] + sum(leg["commission"] for leg in lot["exit_legs"])
                    total_swap = sum(leg["swap"] for leg in lot["exit_legs"])
                    net_pnl = gross_leg_profit + total_comm + total_swap
                    closed_positions.append(
                        {
                            "symbol": symbol,
                            "side": lot["side"],
                            "open_time": lot["open_time"],
                            "close_time": lot["exit_legs"][-1]["close_time"],
                            "volume": lot["orig_volume"],
                            "entry_price": lot["entry_price"],
                            "exit_price": lot["exit_legs"][-1]["price"],
                            "gross_profit_raw": gross_leg_profit,
                            "commission": total_comm,
                            "swap": total_swap,
                            "net_pnl": net_pnl,
                            "exit_leg_count": len(lot["exit_legs"]),
                            "is_partial_closed": len(lot["exit_legs"]) > 1,
                        }
                    )
            return rem_to_close

        if direction == "in":
            _open_lot(d["volume"], d["commission"])
        elif direction in ("out", "out by"):
            _close_against_queue(d["volume"], d["commission"], d["swap"], d["profit"])
        elif direction == "in/out":
            # Netting reversal: closes all/available opposite volume first, remaining opens new side
            q = open_queues[symbol]
            open_vol = sum(item["rem_volume"] for item in q)
            close_portion = min(d["volume"], open_vol)
            new_portion = max(0.0, d["volume"] - close_portion)
            close_frac = close_portion / d["volume"] if d["volume"] > 0 else 0.0
            if close_portion > 1e-9:
                _close_against_queue(
                    close_portion,
                    d["commission"] * close_frac,
                    d["swap"],
                    d["profit"],
                )
            if new_portion > 1e-9:
                _open_lot(new_portion, d["commission"] * (1.0 - close_frac))

    unclosed = sum(len(q) for q in open_queues.values())
    partial_close_count = sum(1 for p in closed_positions if p["is_partial_closed"])
    pos_wins = sum(1 for p in closed_positions if p["net_pnl"] > 0.0)
    pos_losses = len(closed_positions) - pos_wins
    pos_wr = (pos_wins / len(closed_positions) * 100.0) if closed_positions else 0.0
    deal_wr = (out_deal_wins / out_deal_count * 100.0) if out_deal_count else 0.0

    return {
        "initial_deposit_from_deals": initial_deposit,
        "closed_positions": closed_positions,
        "position_count": len(closed_positions),
        "position_wins": pos_wins,
        "position_losses": pos_losses,
        "position_winrate_pct": round(pos_wr, 4),
        "out_deal_count": out_deal_count,
        "out_deal_wins": out_deal_wins,
        "out_deal_winrate_pct": round(deal_wr, 4),
        "partial_close_count": partial_close_count,
        "unclosed_positions": unclosed,
        "max_concurrent_per_symbol": dict(max_concurrent_per_symbol),
    }


def compute_payoff_metrics(positions: list[dict[str, Any]]) -> tuple[float, float, float | None]:
    """
    Compute closed-position payoff metrics:
      - avg_win: mean net_pnl across winning positions (net_pnl > 0), 0.0 if 0 wins
      - avg_loss: mean abs(net_pnl) across losing/BE positions (net_pnl <= 0), 0.0 if 0 losses
      - payoff_ratio: avg_win / avg_loss (None if avg_loss == 0 and avg_win > 0, 0.0 if no wins)
    """
    win_pnls = [p["net_pnl"] for p in positions if p["net_pnl"] > 0.0]
    loss_pnls = [abs(p["net_pnl"]) for p in positions if p["net_pnl"] <= 0.0]
    avg_win_raw = (sum(win_pnls) / len(win_pnls)) if win_pnls else 0.0
    avg_loss_raw = (sum(loss_pnls) / len(loss_pnls)) if loss_pnls else 0.0
    if not win_pnls:
        payoff_ratio: float | None = 0.0
    elif avg_loss_raw == 0.0:
        payoff_ratio = None
    else:
        payoff_ratio = round(avg_win_raw / avg_loss_raw, 4)
    return round(avg_win_raw, 4), round(avg_loss_raw, 4), payoff_ratio


def parse_report(
    path: str,
    *,
    min_history_quality: float = 99.0,
    expected_from: str | None = None,
    expected_to: str | None = None,
    strict: bool = True,
) -> dict[str, Any]:
    """Parse an MT5 Strategy Tester .htm report and return structured metrics."""
    html_text = read_report_text(path)
    parser = _TableRowParser()
    parser.feed(html_text)
    rows = parser.rows
    if not rows:
        raise ReportParseError(f"No HTML table rows found in '{path}'.")

    kv = _extract_kv_metrics(rows)

    # Period parsing: e.g. 'M15 (2025.12.21 - 2026.12.20)'
    period_raw = kv.get("Period", "")
    m_period = re.search(r"^([A-Za-z0-9]+)\s*\(\s*(\d{4}\.\d{2}\.\d{2})\s*-\s*(\d{4}\.\d{2}\.\d{2})\s*\)", period_raw)
    if not m_period:
        raise ReportParseError(f"Could not parse Period from '{period_raw}' in '{path}'.")
    timeframe, from_date, to_date = m_period.group(1), m_period.group(2), m_period.group(3)
    months = compute_period_months(from_date, to_date)

    # History Quality
    hq_raw = kv.get("History Quality", "")
    m_hq = re.search(r"([-+]?\d+(?:[.,]\d+)?)\s*%", hq_raw)
    if not m_hq:
        raise ReportParseError(f"Could not parse History Quality from '{hq_raw}' in '{path}'.")
    history_quality = parse_mt5_float(m_hq.group(1))

    if strict:
        if history_quality < min_history_quality:
            raise ReportValidationError(
                f"History Quality {history_quality:.2f}% < required {min_history_quality:.2f}% in '{path}'."
            )
        if expected_from and from_date != expected_from:
            raise ReportValidationError(
                f"FromDate '{from_date}' != expected '{expected_from}' in '{path}'."
            )
        if expected_to and to_date != expected_to:
            raise ReportValidationError(
                f"ToDate '{to_date}' != expected '{expected_to}' in '{path}'."
            )

    net_profit = parse_mt5_float(kv.get("Total Net Profit", "0"))
    gross_profit = parse_mt5_float(kv.get("Gross Profit", "0"))
    gross_loss = parse_mt5_float(kv.get("Gross Loss", "0"))
    profit_factor = parse_mt5_float(kv.get("Profit Factor", "0"))
    total_trades = int(parse_mt5_float(kv.get("Total Trades", "0")))
    initial_deposit = parse_mt5_float(kv.get("Initial Deposit", "10000"))

    profit_trades_cnt, profit_trades_pct = (
        parse_count_and_pct(kv["Profit Trades (% of total)"])
        if "Profit Trades (% of total)" in kv
        else (0, 0.0)
    )
    bal_dd_rel_pct, bal_dd_rel_amt = (
        parse_dd_relative(kv["Balance Drawdown Relative"])
        if "Balance Drawdown Relative" in kv
        else (0.0, 0.0)
    )
    eq_dd_rel_pct, eq_dd_rel_amt = (
        parse_dd_relative(kv["Equity Drawdown Relative"])
        if "Equity Drawdown Relative" in kv
        else (0.0, 0.0)
    )
    bal_dd_max_amt, bal_dd_max_pct = (
        parse_dd_maximal(kv["Balance Drawdown Maximal"])
        if "Balance Drawdown Maximal" in kv
        else (0.0, 0.0)
    )
    eq_dd_max_amt, eq_dd_max_pct = (
        parse_dd_maximal(kv["Equity Drawdown Maximal"])
        if "Equity Drawdown Maximal" in kv
        else (0.0, 0.0)
    )

    deals = _extract_deals(rows)
    fifo = pair_deals_fifo(deals)

    # Prefer FIFO closed positions for trades/month (handles multi-symbol & partial-TP accurately);
    # fallback to MT5 Total Trades if Deals table wasn't present in a truncated fixture.
    eff_positions = fifo["position_count"] if deals else total_trades
    trades_per_month = (eff_positions / months) if months > 0 else 0.0

    avg_win, avg_loss, payoff_ratio = compute_payoff_metrics(fifo["closed_positions"])

    # Per-symbol breakdown
    by_sym_raw: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for pos in fifo["closed_positions"]:
        by_sym_raw[pos["symbol"]].append(pos)

    per_symbol: dict[str, Any] = {}
    for sym, plist in sorted(by_sym_raw.items()):
        wins = sum(1 for p in plist if p["net_pnl"] > 0.0)
        losses = len(plist) - wins
        gp = sum(p["net_pnl"] for p in plist if p["net_pnl"] > 0.0)
        gl = sum(p["net_pnl"] for p in plist if p["net_pnl"] <= 0.0)
        npnl = gp + gl
        pf = (gp / abs(gl)) if gl < 0 else (float("inf") if gp > 0 else 0.0)
        sym_avg_win, sym_avg_loss, sym_payoff = compute_payoff_metrics(plist)
        per_symbol[sym] = {
            "positions": len(plist),
            "wins": wins,
            "losses": losses,
            "position_winrate_pct": round(wins / len(plist) * 100.0, 2) if plist else 0.0,
            "net_profit": round(npnl, 2),
            "gross_profit": round(gp, 2),
            "gross_loss": round(gl, 2),
            "profit_factor": round(pf, 4) if pf != float("inf") else None,
            "avg_win": sym_avg_win,
            "avg_loss": sym_avg_loss,
            "payoff_ratio": sym_payoff,
            "trades_per_month": round(len(plist) / months, 2) if months > 0 else 0.0,
            "partial_close_count": sum(1 for p in plist if p["is_partial_closed"]),
        }

    return {
        "report_path": os.path.abspath(path),
        "expert": kv.get("Expert", ""),
        "symbol": kv.get("Symbol", ""),
        "company": kv.get("Company", ""),
        "currency": kv.get("Currency", ""),
        "timeframe": timeframe,
        "from_date": from_date,
        "to_date": to_date,
        "period_months": round(months, 4),
        "history_quality_pct": history_quality,
        "initial_deposit": initial_deposit,
        "net_profit": net_profit,
        "gross_profit": gross_profit,
        "gross_loss": gross_loss,
        "profit_factor": profit_factor,
        "total_trades_mt5": total_trades,
        "profit_trades_mt5_count": profit_trades_cnt,
        "profit_trades_mt5_pct": profit_trades_pct,
        "balance_drawdown_relative_pct": bal_dd_rel_pct,
        "balance_drawdown_relative_amt": bal_dd_rel_amt,
        "equity_drawdown_relative_pct": eq_dd_rel_pct,
        "equity_drawdown_relative_amt": eq_dd_rel_amt,
        "balance_drawdown_maximal_amt": bal_dd_max_amt,
        "balance_drawdown_maximal_pct": bal_dd_max_pct,
        "equity_drawdown_maximal_amt": eq_dd_max_amt,
        "equity_drawdown_maximal_pct": eq_dd_max_pct,
        "position_count": fifo["position_count"],
        "position_wins": fifo["position_wins"],
        "position_losses": fifo["position_losses"],
        "position_winrate_pct": fifo["position_winrate_pct"],
        "avg_win": avg_win,
        "avg_loss": avg_loss,
        "payoff_ratio": payoff_ratio,
        "out_deal_count": fifo["out_deal_count"],
        "out_deal_winrate_pct": fifo["out_deal_winrate_pct"],
        "partial_close_count": fifo["partial_close_count"],
        "unclosed_positions": fifo["unclosed_positions"],
        "max_concurrent_per_symbol": fifo["max_concurrent_per_symbol"],
        "trades_per_month": round(trades_per_month, 4),
        "per_symbol": per_symbol,
        "closed_positions": fifo["closed_positions"],
    }


def format_summary(parsed: dict[str, Any]) -> str:
    pr_s = f"{parsed['payoff_ratio']:.2f}" if parsed.get("payoff_ratio") is not None else "INF"
    lines = [
        f"Report: {os.path.basename(parsed['report_path'])} | Expert={parsed['expert']} | "
        f"Symbol={parsed['symbol']} {parsed['timeframe']} ({parsed['from_date']} - {parsed['to_date']}, {parsed['period_months']:.2f}m)",
        f"History Quality: {parsed['history_quality_pct']:.1f}% | Initial Deposit: {parsed['initial_deposit']:.2f} {parsed['currency']}",
        f"Net Profit: {parsed['net_profit']:.2f} (Gross +{parsed['gross_profit']:.2f} / {parsed['gross_loss']:.2f}) | PF: {parsed['profit_factor']:.2f}",
        f"Positions: {parsed['position_count']} ({parsed['trades_per_month']:.2f}/mo) | "
        f"Position WR: {parsed['position_winrate_pct']:.2f}% | MT5 Profit Trades: {parsed['profit_trades_mt5_pct']:.2f}% | "
        f"Partial Closes: {parsed['partial_close_count']}",
        f"Payoff: AvgWin={parsed.get('avg_win', 0.0):.2f} | AvgLoss={parsed.get('avg_loss', 0.0):.2f} | PayoffRatio={pr_s}",
        f"Max DD Relative -> Equity: {parsed['equity_drawdown_relative_pct']:.2f}% ({parsed['equity_drawdown_relative_amt']:.2f}) | "
        f"Balance: {parsed['balance_drawdown_relative_pct']:.2f}% ({parsed['balance_drawdown_relative_amt']:.2f})",
    ]
    if parsed["per_symbol"]:
        lines.append("Per-Symbol Breakdown:")
        for sym, s in parsed["per_symbol"].items():
            pf_s = f"{s['profit_factor']:.2f}" if s["profit_factor"] is not None else "INF"
            sym_pr_s = f"{s['payoff_ratio']:.2f}" if s.get("payoff_ratio") is not None else "INF"
            lines.append(
                f"  - {sym}: {s['positions']} pos ({s['trades_per_month']:.2f}/mo), "
                f"PosWR={s['position_winrate_pct']:.2f}%, Payoff={sym_pr_s}, Net={s['net_profit']:.2f}, PF={pf_s}"
            )
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Parse MT5 Strategy Tester .htm report.")
    ap.add_argument("report", help="Path to MT5 Strategy Tester .htm report")
    ap.add_argument("--expected-from", default=None, help="Expected FromDate YYYY.MM.DD")
    ap.add_argument("--expected-to", default=None, help="Expected ToDate YYYY.MM.DD")
    ap.add_argument("--min-history-quality", type=float, default=99.0, help="Minimum History Quality % (default 99.0)")
    ap.add_argument("--no-strict", action="store_true", help="Do not fail on History Quality or date assertions")
    ap.add_argument("--json", action="store_true", help="Output JSON (omits closed_positions unless --include-positions)")
    ap.add_argument("--include-positions", action="store_true", help="Include closed_positions array in JSON output")
    args = ap.parse_args(argv)

    try:
        res = parse_report(
            args.report,
            min_history_quality=args.min_history_quality,
            expected_from=args.expected_from,
            expected_to=args.expected_to,
            strict=not args.no_strict,
        )
    except (ReportParseError, ReportValidationError, OSError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    if args.json:
        out = dict(res)
        if not args.include_positions:
            out.pop("closed_positions", None)
        print(json.dumps(out, indent=2))
    else:
        print(format_summary(res))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
