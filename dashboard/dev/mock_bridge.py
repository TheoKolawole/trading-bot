"""Local mock of the MT5 Dashboard_Bridge_EA output for UI development & visual QA.

Writes realistic `state.json`, `heartbeats/`, `history.json` and `events/*.jsonl`
files into one bridge directory per workspace and keeps `state.json` live
(random-walk quotes, floating P&L, margin) so the Command Center can be exercised
without MetaTrader. It also acks commands so Pause/Resume buttons work.

Usage (see dashboard/dev/README.md):
    python dashboard/dev/mock_bridge.py --root .mock --workspaces ict,apex
"""
from __future__ import annotations

import argparse
import json
import math
import random
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

SYMBOLS = {
    "EURUSDm": (1.0850, 5, 0.0001),
    "GBPUSDm": (1.2710, 5, 0.0001),
    "USDJPYm": (151.40, 3, 0.01),
    "XAUUSDm": (2345.0, 2, 0.1),
    "USTECm": (18250.0, 2, 1.0),
    "US500m": (5230.0, 2, 1.0),
}

STRATS = {
    "ict": [(610200, "ICT Forex Silver Bullet", "ICT_Forex_SilverBullet_EA"),
            (620200, "ICT Forex 2022 Mentorship", "ICT_Forex_2022_EA"),
            (630200, "ICT Futures Silver Bullet", "ICT_Futures_SilverBullet_EA"),
            (515200, "MTF Trend Pullback", "MTF_TrendPullback_EA"),
            (710100, "Session Range Breakout", "SessionRangeBreakout_EA"),
            (900001, "Dashboard Manual Desk", "Dashboard_Manual")],
    "apex": [(2050247, "Portfolio MA Top-6 (2.40R)", "PortfolioMA_EA"),
             (750635, "AMR Gold Rebound (2.30R)", "ApexMultiRegime_EA"),
             (740430, "PBRK Gold M30 Squeeze (2.40R)", "PortfolioBreakout_EA"),
             (740434, "PMR GBPUSD H1 Pullback (2.30R)", "PortfolioMeanRev_EA")],
    "lab2": [(20261102, "PoolA EURUSDm M30 (2.22R)", "PoolA_Core_EA"),
             (20261401, "PoolD USDCADm H1 (2.24R)", "PoolD_Core_EA"),
             (20261302, "PoolC AUDJPYm M30 (2.12R)", "PoolC_MeanRevert_EA"),
             (20261101, "TrendPullback EURCADm M30 (2.22R)", "TrendPullback_MTF_EA"),
             (20261205, "PoolB NZDUSDm H1 (2.38R)", "PoolB_MeanRev_EA"),
             (20261303, "PoolC CADJPYm M15 (2.15R)", "PoolC_MeanRevert_EA")],
}
EXIT_REASONS = ["TP", "SL", "SL", "EA_EXIT", "BE", "TRAIL", "EOD_FLATTEN", "MANUAL"]


def iso(ts: float) -> str:
    return datetime.fromtimestamp(ts, tz=timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def fmt(sym: str, v: float) -> float:
    return round(v, SYMBOLS[sym][1])


def build_history(ws: str, rng: random.Random, days: int = 100) -> list[dict]:
    now = time.time()
    trades, pid = [], 5_000_000 + (0 if ws == "ict" else 1_000_000)
    strats = STRATS[ws]
    for d in range(days, 0, -1):
        day = now - d * 86400
        if datetime.fromtimestamp(day, tz=timezone.utc).weekday() >= 5:
            continue
        for _ in range(rng.choice([0, 1, 1, 2, 3, 4])):
            magic, label, _ea = rng.choice(strats)
            sym = rng.choice(list(SYMBOLS))
            side = rng.choice(["BUY", "SELL"])
            entry_ep = int(day + rng.randint(6, 20) * 3600 + rng.randint(0, 3599))
            dur = rng.randint(240, 3600 * 9)
            win = rng.random() < 0.46
            r = round(rng.uniform(1.8, 2.6), 2) if win else round(-rng.uniform(0.85, 1.0), 2)
            if rng.random() < 0.08:
                r = round(rng.uniform(-0.2, 0.4), 2)
            risk_usd = rng.uniform(40, 90)
            net = round(r * risk_usd, 2)
            mfe = round(max(r, 0) + rng.uniform(0.1, 1.2), 2) if r > 0 else round(rng.uniform(0.0, 1.1), 2)
            mae = round(rng.uniform(0.05, 0.5), 2) if r > 0 else round(rng.uniform(0.7, 1.0), 2)
            base, dg, pip = SYMBOLS[sym]
            ep = round(base * (1 + rng.uniform(-0.01, 0.01)), dg)
            sgn = 1 if side == "BUY" else -1
            init_sl = round(ep - sgn * 15 * pip, dg)
            tp_px = round(ep + sgn * 15 * pip * 2.2, dg)
            pid += 1
            exit_reason = "TP" if r >= 1.8 else ("SL" if r <= -0.8 else rng.choice(EXIT_REASONS))
            cur_sl = round(ep + sgn * 1 * pip, dg) if exit_reason in ("BE", "TRAIL") else init_sl
            trades.append({
                "position_id": pid, "magic": magic, "strategy": label, "symbol": sym, "side": side,
                "volume": round(rng.choice([0.05, 0.1, 0.2, 0.5]), 2),
                "entry_price": ep, "exit_price": round(ep + sgn * r * 15 * pip, dg),
                "sl": cur_sl, "initial_sl": init_sl, "tp": tp_px,
                "entry_time": iso(entry_ep), "exit_time": iso(entry_ep + dur),
                "entry_epoch": entry_ep, "exit_epoch": entry_ep + dur, "duration_sec": dur,
                "gross_profit": net + 1.4, "commission": -1.2, "swap": -0.2, "fee": 0.0, "net_profit": net,
                "realized_r": r, "mfe_r": mfe, "mae_r": mae, "mfe_usd": round(mfe * risk_usd, 2),
                "mae_usd": round(mae * risk_usd, 2), "out_deals": rng.choice([1, 1, 2]),
                "exit_reason": exit_reason, "comment": label[:20],
            })
    return trades


def build_events(ws: str, rng: random.Random, days: int = 6) -> dict[str, list[dict]]:
    out: dict[str, list[dict]] = {}
    now = time.time()
    reasons = ["SPREAD_TOO_WIDE", "NEWS_BLACKOUT", "RETEST_EXPIRED", "NO_SWEEP", "OUTSIDE_KILLZONE", "DAILY_LOSS_CAP", "ADX_LOW"]
    for d in range(days, -1, -1):
        base = now - d * 86400
        key = datetime.fromtimestamp(base, tz=timezone.utc).strftime("%Y%m%d")
        rows = []
        for _ in range(rng.randint(25, 60)):
            magic, label, ea = rng.choice(STRATS[ws])
            sym = rng.choice(list(SYMBOLS))
            ts = base - rng.randint(0, 80000)
            ev = rng.choices(
                ["SETUP_ARMED", "SETUP_SKIPPED", "TRADE_OPENED", "TRADE_BE_MOVED", "TRADE_TRAIL_MOVED",
                 "TRADE_PARTIAL_TP", "PENDING_CANCELED", "ORDER_ERROR", "RISK_CIRCUIT_BREAKER", "EOD_FLATTEN"],
                [14, 30, 8, 5, 5, 3, 3, 1, 1, 1])[0]
            row = {"ts_utc": iso(ts), "event": ev, "magic": magic, "ea": ea, "symbol": sym, "tf": "PERIOD_M15",
                   "direction": rng.choice(["BUY", "SELL"]), "ticket": rng.randint(9_000_000, 9_999_999),
                   "reason": rng.choice(reasons) + ": filter" if ev == "SETUP_SKIPPED" else ev.lower().replace("_", " "),
                   "data": {"adx": round(rng.uniform(12, 38), 1), "spread": round(rng.uniform(0.1, 2.5), 2),
                            "ob": rng.choice([True, False]), "sweep": rng.choice(["PDH", "PDL", "ASIA_H"])}}
            rows.append(row)
        rows.sort(key=lambda r: r["ts_utc"])
        out[key] = rows
    return out


class Mock:
    def __init__(self, root: Path, ws: str, seed: int) -> None:
        self.ws = ws
        self.bridge = root / ws / "trading_bridge"
        self.logs = root / ws / "logs"
        self.rng = random.Random(seed)
        for sub in ("commands", "acks", "events", "heartbeats"):
            (self.bridge / sub).mkdir(parents=True, exist_ok=True)
        (self.logs / "MQL5" / "Logs").mkdir(parents=True, exist_ok=True)
        self.prices = {s: v[0] for s, v in SYMBOLS.items()}
        self.paused: dict[str, bool] = {}
        self.global_paused = False
        self.balance = 10_000.0
        self.history = build_history(ws, self.rng)
        self.balance += sum(t["net_profit"] for t in self.history)
        self.positions = []
        pos_events = []
        tfs = ["PERIOD_M5", "PERIOD_M15", "PERIOD_M30", "PERIOD_H1"]
        for i in range(5):
            magic, label, ea_name = self.rng.choice(STRATS[ws])
            sym = list(SYMBOLS)[i % len(SYMBOLS)]
            base, dg, pip = SYMBOLS[sym]
            side = self.rng.choice(["BUY", "SELL"])
            sgn = 1 if side == "BUY" else -1
            op = base * (1 - self.rng.uniform(-0.0008, 0.0008))
            stop = 18 * pip
            vol = self.rng.choice([0.07, 0.1, 0.15, 0.2])
            open_ep = int(time.time()) - self.rng.randint(1200, 32000)
            tk = 9_100_000 + i
            tf = tfs[i % len(tfs)]
            sl_orig = op - sgn * stop
            tp_px = op + sgn * stop * 2.2
            risk_usd = round(18.0 * vol * 10, 2)
            # Make position #0 already moved to Break-Even into slight locked profit!
            sl_ov = (op + sgn * 4 * pip) if i == 0 else None
            self.positions.append({
                "ticket": tk, "magic": magic, "strategy": ea_name, "symbol": sym,
                "side": side, "volume": vol, "open_price": op, "stop": stop,
                "open_epoch": open_ep, "sl_override": sl_ov, "comment": f"{ea_name[:12]}_{side[0]}",
            })
            pos_events.append({
                "ts_utc": iso(open_ep), "event": "TRADE_OPENED", "magic": magic, "ea": ea_name,
                "symbol": sym, "tf": tf, "direction": side, "ticket": tk,
                "reason": f"Sweep=PDL | OB=1 | SMT=0 | {ea_name[:10]}",
                "data": {
                    "ticket": tk, "order_kind": "MARKET" if i % 2 == 0 else "PENDING",
                    "lots": vol, "req_price": round(op, dg), "fill_price": round(op, dg),
                    "sl": round(sl_orig, dg), "tp": round(tp_px, dg),
                    "sl_dist": round(stop, dg), "tp_dist": round(stop * 2.2, dg),
                    "sl_units": 18.0, "tp_units": 39.6,
                    "slippage_pips": round(self.rng.uniform(0.0, 0.3), 2),
                    "slippage_points": round(self.rng.uniform(0.0, 3.0), 1),
                    "spread_pips": round(self.rng.uniform(0.5, 1.4), 1),
                    "atr": round(6.5 * pip, dg), "planned_rr": 2.2,
                    "risk_money_est": risk_usd, "risk_pct_est": round(risk_usd / max(self.balance, 1) * 100, 2),
                    "equity": round(self.balance, 2), "balance": round(self.balance, 2),
                    "free_margin": round(self.balance * 0.94, 2),
                    "context": f"Sweep=PDL | OB=1 | {ea_name[:12]}_{side[0]}",
                    "features": {
                        "strategy_family": ea_name, "mode": "SWEEP_RETEST",
                        "atr_pips": 6.5, "sl_atr": 2.75, "rsi": round(self.rng.uniform(35, 65), 1),
                        "h1_adx": round(self.rng.uniform(18, 34), 1), "ob": True, "smt": i % 2 == 0,
                    },
                },
            })
            pos_events.append({
                "ts_utc": iso(open_ep + 1), "event": "DEAL_FILLED", "magic": magic, "ea": ea_name,
                "symbol": sym, "tf": tf, "direction": side, "ticket": tk,
                "reason": f"Filled {vol:.2f} {sym} @ {op:.{dg}f} (Pos #{tk} | slip=0.10p | EA)",
                "data": {"position_id": tk, "deal": tk + 500, "order": tk, "volume": vol,
                         "fill_price": round(op, dg), "sl": round(sl_orig, dg), "tp": round(tp_px, dg),
                         "slippage_pips": 0.1, "spread_pips": 0.8, "deal_reason": "EA"},
            })
            if i == 0:
                pos_events.append({
                    "ts_utc": iso(open_ep + 3600), "event": "TRADE_BE_MOVED", "magic": magic, "ea": ea_name,
                    "symbol": sym, "tf": tf, "direction": side, "ticket": tk,
                    "reason": f"SL {sl_orig:.{dg}f} -> {sl_ov:.{dg}f} (+1.05R)",
                    "data": {"ticket": tk, "old_sl": round(sl_orig, dg), "new_sl": round(sl_ov, dg), "profit_r": 1.05},
                })
        self.orders = [{"ticket": 9_200_001, "magic": STRATS[ws][0][0], "strategy": STRATS[ws][0][1], "symbol": "EURUSDm",
                        "type": "ORDER_TYPE_BUY_LIMIT", "volume": 0.1, "price": 1.0820, "sl": 1.0800, "tp": 1.0880,
                        "setup_time": iso(time.time() - 1800), "comment": "ICT"}]
        (self.bridge / "history.json").write_text(json.dumps({"trades": self.history}))
        ev_map = build_events(ws, self.rng)
        today_key = datetime.fromtimestamp(time.time(), tz=timezone.utc).strftime("%Y%m%d")
        ev_map.setdefault(today_key, []).extend(pos_events)
        ev_map[today_key].sort(key=lambda r: r["ts_utc"])
        for key, rows in ev_map.items():
            (self.bridge / "events" / f"events_{key}.jsonl").write_text("\n".join(json.dumps(r) for r in rows) + "\n")
        (self.logs / "MQL5" / "Logs" / "20260101.log").write_text(
            "\n".join(f"0\t{iso(time.time()-i*60)}\tExperts\tICT_Forex_2022_EA EURUSDm,M15: heartbeat ok #{i}" for i in range(60)))

    def process_commands(self) -> None:
        for p in sorted((self.bridge / "commands").glob("cmd_*.txt")):
            try:
                kv = dict(
                    line.split("=", 1) for line in p.read_text(encoding="utf-8").splitlines() if "=" in line
                )
            except Exception:
                continue
            kind = kv.get("action")
            cid = kv.get("cmd_id") or p.stem
            params = {k: (int(v) if v.isdigit() else v) for k, v in kv.items()}
            msg = "OK"
            if kind == "PAUSE_ALL":
                self.global_paused = True
            elif kind == "RESUME_ALL":
                self.global_paused = False
                self.paused.clear()
            elif kind == "PAUSE_EA":
                self.paused[str(params.get("magic"))] = True
            elif kind == "RESUME_EA":
                self.paused.pop(str(params.get("magic")), None)
            elif kind == "CLOSE_POSITION":
                tk = params.get("ticket")
                pct = float(kv.get("close_pct", "100"))
                if pct < 99.9:
                    for x in self.positions:
                        if x["ticket"] == tk:
                            x["volume"] = max(0.01, round(x["volume"] * (1.0 - pct / 100.0), 2))
                else:
                    self.positions = [x for x in self.positions if x["ticket"] != tk]
            elif kind == "MOVE_BE":
                tk = params.get("ticket")
                lock = float(kv.get("lock_pips", "0.5"))
                for x in self.positions:
                    if x["ticket"] == tk:
                        pip = SYMBOLS[x["symbol"]][2]
                        sgn = 1 if x["side"] == "BUY" else -1
                        x["sl_override"] = x["open_price"] + sgn * lock * pip
            elif kind == "MODIFY_POSITION":
                tk = params.get("ticket")
                for x in self.positions:
                    if x["ticket"] == tk:
                        if "sl" in kv:
                            x["sl_override"] = float(kv["sl"])
                        if "tp" in kv:
                            x["tp_override"] = float(kv["tp"])
            elif kind == "PLACE_TRADE":
                sym = kv.get("symbol", "EURUSDm")
                if sym in SYMBOLS:
                    _, dg, pip = SYMBOLS[sym]
                    side = kv.get("side", "BUY")
                    otype = kv.get("order_type", "MARKET")
                    vol = float(kv.get("lots", "0.1"))
                    sl_pips = float(kv.get("sl_pips", "15") or 15)
                    if otype == "MARKET":
                        tk = 9_150_000 + len(self.positions) + 1
                        self.positions.append({
                            "ticket": tk, "magic": 900001, "strategy": "Dashboard Manual Desk", "symbol": sym,
                            "side": side, "volume": round(vol, 2), "open_price": self.prices[sym],
                            "stop": max(sl_pips, 1.0) * pip, "open_epoch": int(time.time()),
                            "sl_override": float(kv["sl_price"]) if float(kv.get("sl_price", "0")) > 0 else None,
                            "tp_override": float(kv["tp_price"]) if float(kv.get("tp_price", "0")) > 0 else None,
                        })
                    else:
                        tk = 9_250_000 + len(self.orders) + 1
                        self.orders.append({
                            "ticket": tk, "magic": 900001, "strategy": "Dashboard Manual Desk", "symbol": sym,
                            "type": f"ORDER_TYPE_{otype}", "volume": round(vol, 2),
                            "price": float(kv.get("entry_price") or self.prices[sym]),
                            "sl": float(kv.get("sl_price") or 0), "tp": float(kv.get("tp_price") or 0),
                            "setup_time": iso(time.time()), "comment": kv.get("comment", "Dash_Manual"),
                        })
            elif kind == "CANCEL_ORDER":
                self.orders = [x for x in self.orders if x["ticket"] != params.get("ticket")]
            elif kind == "FLATTEN_ALL":
                self.positions, self.orders = [], []
            msg = f"{kind} executed (mock)"
            (self.bridge / "acks" / f"ack_{cid}.json").write_text(
                json.dumps({"cmd_id": cid, "ok": True, "action": kind, "message": msg})
            )
            p.unlink(missing_ok=True)

    def tick(self) -> None:
        for s, (base, dg, pip) in SYMBOLS.items():
            self.prices[s] *= 1 + self.rng.gauss(0, 0.00012)
        quotes, floating, positions = [], 0.0, []
        for s, (base, dg, pip) in SYMBOLS.items():
            sp = {"EURUSDm": 0.8, "GBPUSDm": 1.1, "USDJPYm": 1.0, "XAUUSDm": 2.4, "USTECm": 1.8, "US500m": 0.9}[s]
            mid = self.prices[s]
            quotes.append({"symbol": s, "bid": fmt(s, mid - sp * pip / 2), "ask": fmt(s, mid + sp * pip / 2),
                           "spread_pips": sp, "digits": dg, "point": pip / 10, "pip_size": pip,
                           "vol_min": 0.01, "vol_max": 100, "vol_step": 0.01})
        for p in self.positions:
            s = p["symbol"]
            dg, pip = SYMBOLS[s][1], SYMBOLS[s][2]
            cur = self.prices[s]
            sgn = 1 if p["side"] == "BUY" else -1
            pips = (cur - p["open_price"]) * sgn / pip
            risk_pips = p["stop"] / pip
            r = pips / risk_pips
            pl = round(pips * p["volume"] * 10, 2)
            floating += pl
            p.setdefault("mfe", 0.0)
            p.setdefault("mae", 0.0)
            p["mfe"] = max(p["mfe"], r)
            p["mae"] = max(p["mae"], -r)
            sl_px = p["sl_override"] if p.get("sl_override") is not None else (p["open_price"] - sgn * p["stop"])
            tp_px = p["tp_override"] if p.get("tp_override") is not None else (p["open_price"] + sgn * p["stop"] * 2.2)
            positions.append({
                "ticket": p["ticket"], "magic": p["magic"], "strategy": p["strategy"], "symbol": s, "side": p["side"],
                "volume": p["volume"], "open_price": fmt(s, p["open_price"]), "current_price": fmt(s, cur),
                "sl": fmt(s, sl_px) if sl_px else 0.0, "tp": fmt(s, tp_px) if tp_px else 0.0,
                "profit": pl, "swap": -0.4, "open_time": iso(p["open_epoch"]), "open_epoch": p["open_epoch"],
                "comment": p.get("comment") or "mock", "current_r": round(r, 2), "mfe_r": round(max(p["mfe"], 0), 2),
                "mae_r": round(max(p["mae"], 0), 2)})
        equity = self.balance + floating
        margin = sum(p["volume"] * 1200 for p in self.positions)
        now = time.time()
        state = {
            "ts_utc": iso(now), "ts_epoch": int(now), "ts_server": iso(now), "bridge_version": "1.10",
            "account": {"login": 51234567 if self.ws == "ict" else 51234999, "broker": "Mock Broker Ltd",
                        "server": "Mock-Demo", "trade_mode": "DEMO", "currency": "USD",
                        "balance": round(self.balance, 2), "equity": round(equity, 2), "profit": round(floating, 2),
                        "margin": round(margin, 2), "margin_free": round(equity - margin, 2),
                        "margin_level": round(equity / margin * 100, 2) if margin else 0.0, "leverage": 500,
                        "algo_trading": True, "allow_live_manual": False, "max_manual_lots": 2.0,
                        "max_manual_risk_pct": 2.0},
            "controls": {"global_paused": self.global_paused, "paused_magics": self.paused},
            "positions": positions, "orders": self.orders, "quotes": quotes,
        }
        tmp = self.bridge / "state.json.tmp"
        tmp.write_text(json.dumps(state))
        try:
            tmp.replace(self.bridge / "state.json")
        except OSError:  # Windows: target briefly locked by the reader; retry next tick
            pass
        for i, (magic, label, ea) in enumerate(STRATS[self.ws][:-1]):
            sym = list(SYMBOLS)[i % len(SYMBOLS)]
            hb = {"ts_epoch": int(now) - (0 if i != 3 else 400), "magic": magic, "ea": ea,
                  "symbol": sym, "tf": "PERIOD_M15" if i % 2 else "PERIOD_H1",
                  "status": "PAUSED" if self.paused.get(str(magic)) or self.global_paused else "ACTIVE",
                  "detail": "NEXT: USD CPI Release (03h14m)" if i == 0 else f"Scanning {sym} · ADX 24.5",
                  "spread_pips": 0.8 + i * 0.2, "atr": round(SYMBOLS[sym][2] * 7.2, SYMBOLS[sym][1]), "reason": ""}
            (self.bridge / "heartbeats" / f"hb_{magic}.json").write_text(json.dumps(hb))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=".mock")
    ap.add_argument("--workspaces", default="ict,apex")
    ap.add_argument("--once", action="store_true")
    a = ap.parse_args()
    root = Path(a.root).resolve()
    mocks = [Mock(root, w.strip(), 7 + i * 13) for i, w in enumerate(a.workspaces.split(","))]
    print(f"[mock] bridge roots under {root}")
    for m in mocks:
        m.tick()
    if a.once:
        return
    while True:
        for m in mocks:
            m.process_commands()
            m.tick()
        time.sleep(1.0)


if __name__ == "__main__":
    main()
