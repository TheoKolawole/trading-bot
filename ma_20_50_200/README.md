# Moving Average 20/50/200 & Multi-Timeframe Pullback Suite

Two native, non-repainting **MQL5 Expert Advisors** targeting swing trend continuation (`H1`/`H4`) and intraday multi-timeframe trend pullbacks (`H1` → `M5`/`M15`).

> **Demo-First Safety Lock:** Both EAs default to `InpAllowLiveTrading = false` and refuse to initialize on real accounts until explicitly enabled after Strategy Tester and Demo forward-testing.

---

## Files & Presets

```text
ma_20_50_200/
├── src/
│   ├── MA_20_50_200_EA.mq5         # Magic 2050200 — Single-TF 20/50/200 MA (Crossover, Alignment, Pullback + ADX)
│   └── MTF_TrendPullback_EA.mq5    # Magic 515200  — Multi-TF (H1/H4 20/50/200+ADX trend -> M5/M15 execution)
├── presets/
│   ├── eurusd_h1_default.set       # MA_20_50_200_EA H1 default preset
│   ├── h4_option1_crossover.set    # MA_20_50_200_EA H4 crossover preset (no trail, 2x/4x ATR)
│   ├── h4_option2_pullback_adx.set # MA_20_50_200_EA H4 pullback + ADX + ATR trail preset
│   ├── mtf_m15_h1_3pair.set        # MTF_TrendPullback_EA M15 + H1 preset (~2-3 trades/day across 3 pairs)
│   ├── mtf_m15_h1_cross.set        # MTF_TrendPullback_EA M15 9/21 cross filtered by H1 trend
│   └── mtf_m5_h1_single.set        # MTF_TrendPullback_EA M5 + H1 single-pair preset (1-3 trades/day)
└── README.md
```

---

## Strategy Overview

### 1. `MA_20_50_200_EA.mq5` (`Magic 2050200`)
- Supports **Trend-Filtered Crossover**, **Triple Alignment**, and **Pullback-to-MA** modes on `20/50/200` EMA/SMA with `ADX(14)` filter, ATR/fixed SL & TP, ATR-scaled Break-Even & Trailing Stop, equity `%` risk sizing, spread filter, and daily loss circuit breaker.

### 2. `MTF_TrendPullback_EA.mq5` (`Magic 515200`)
- **Higher-Timeframe Trend (`H1` default, strictly closed bars `[1]`/`[2]`):** `20/50/200` EMA stack, fast-EMA slope, `Close` vs `50` EMA, and `ADX(14) >= 20`.
- **Execution Timeframe (`M5` or `M15`, closed bars `[1]`/`[2]`):** Selectable **Pullback-to-EMA + RSI Dip + Rejection Close** (`TRIGGER_PULLBACK_RSI`), **HTF-Aligned LTF EMA Crossover** (`TRIGGER_LTF_EMA_CROSS`), or **Hybrid** (`TRIGGER_PULLBACK_OR_X`).
- **Intraday Guardrails:** London/NY session filter (`07:00–19:00`), Friday cutoff, `ATR` min/max volatility bounds, **Spread-to-SL `%` guard** (`<= 15%`), restart-safe daily trade cap (`2–3`/day), consecutive-loss pause (`2`), portfolio max-positions cap (`3`), and `2.5%` daily loss circuit breaker.

---

## Deployment & Backtesting

Deploy and compile using the unified root script (see root [`README.md`](../README.md) for Docker/VPS setup and noVNC access):

```bash
cd /opt/trading-bot
./scripts/deploy_eas.sh ma_20_50_200
```

In MT5 **Strategy Tester** (`Ctrl + R`), load any preset from `presets/` via **Inputs → Right-Click → Load**, test over 3+ years with **Forward = `1/3`**, and validate final candidates using **`Every tick based on real ticks`**.
