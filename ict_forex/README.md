# Forex ICT Algorithmic Trading Models (Silver Bullet & ICT 2022 Mentorship Model)

Modular, non-repainting **MQL5 Expert Advisors (`v1.21`)** implementing two flagship **ICT (Inner Circle Trader)** models with exact mathematical **America/New_York (EST/EDT) DST conversion**, true **`17:00-NY` Trading Day `PDH/PDL`** (immune to GMT+0 Sunday candles), **optional MTF (`M15`/`H1`) or chart-TF structural swings & Relative Equal Highs/Lows (`EQH`/`EQL`)**, cross-pair **`SMT` divergence**, optional Turtle-Soup reclaim sweeps, V/W-reversal Market Structure Shift (`MSS`), Order Block + FVG (`OB+FVG`) calibrated retest/limit execution, unswept Draw-on-Liquidity (`DOL`) & major barrier guards, and Smart 2-Tier Economic Calendar filtering.

> **Safety Notice:** Both EAs ship with `InpAllowLiveTrading = false` by default and refuse to initialize on real/live accounts until thoroughly validated in MT5 Strategy Tester (with out-of-sample Forward testing) and Demo forward-testing.

---

## Architecture & Shared Core Library

```text
ict_forex/
├── include/
│   └── ICTForex/
│       ├── ICTForex_Time.mqh         # Broker -> UTC -> America/New_York (exact US & EU DST rules), SB windows, Killzones, NY Midnight Open
│       ├── ICTForex_Structure.mqh    # Non-repainting fractal swings, PDH/PDL/PWH/PWL/Asian/London liquidity pools, sweeps, displacement + MSS, FVG, P/D & OTE
│       ├── ICTForex_Risk.mqh         # Dynamic % equity sizing, partial TP, R-based Break-Even, ATR trailing, pending-order pre-fill invalidation, daily loss & streak breakers
│       ├── ICTForex_NewsFilter.mqh   # Native MT5 Economic Calendar high-impact news blackout + auto FILE_COMMON CSV cache for Strategy Tester
│       └── ICTForex_Visuals.mqh      # Chart drawings (FVG boxes, 50% CE lines, MSS & swept liquidity lines — auto-disabled in optimization)
├── src/
│   ├── ICT_Forex_SilverBullet_EA.mq5 # Magic 610200 — Strict 1-hour NY Silver Bullet windows
│   └── ICT_Forex_2022_EA.mq5         # Magic 620200 — 4-step ICT 2022 Mentorship Model
├── presets/
│   ├── fx_sb_m5_london_nyam.set              # Silver Bullet M15 Champion (EURUSDm): H4 EMA bias, Lon+NYAM+NYPM, Partial 60%@0.80R + BE 0.90R -> 2.0R
│   ├── fx_sb_m5_nyam_strict_liq.set          # Silver Bullet M5: NY AM only, H1 bias, Opposing Liquidity TP + Partial TP
│   ├── fx_sb_m5_retest_confirm.set           # Silver Bullet M5: Retest-close market confirmation across all 3 windows
│   ├── fx_sb_m5_eurusd_london_nyam_retest.set # Silver Bullet M5: Retest-close on London + NY AM only
│   ├── fx_ict2022_m5_h1_default.set          # ICT 2022 M15 Champion (GBPUSDm): H1 EMA bias, NY AM+PM KZ, OB+FVG Confluence, Partial 65%@0.75R + BE 0.85R -> 1.95R
│   ├── fx_ict2022_m5_h1_retest.set           # ICT 2022 M5: H1 bias + KZ setup using confirmed closed-bar retest entry
│   ├── fx_ict2022_m15_h4_swing.set           # ICT 2022 M15 Champion (EURUSDm): H4 EMA bias, Lon+NYAM+NYPM KZ, Partial 60%@0.80R + BE 0.90R -> 1.85R
│   └── fx_ict2022_m5_neutral_kz.set          # ICT 2022 M5: Neutral-bias pure sweep reversals, 50% FVG CE, 2.5R TP
└── README.md
```

---

## Broker Timezone & Exact NY DST Handling

ICT windows are defined in **New York Local Time (`America/New_York`)**, which shifts between **EST (UTC-5)** and **EDT (UTC-4)** on the 2nd Sunday of March and 1st Sunday of November.

`ICTForex_Time.mqh` converts every historical and live candle timestamp using exact mathematical DST formulas (zero lookahead, works identically across multi-year Strategy Tester backtests):

| Broker Server Type | `InpBrokerBaseGMTOffset` | `InpBrokerDSTMode` |
| :--- | :--- | :--- |
| **Exness (Default)** | `0` | `BROKER_DST_NONE` (`0`) |
| **IC Markets / Pepperstone / FTMO (US-aligned EET)** | `2` | `BROKER_DST_US` (`1`) |
| **EU-DST EET Brokers** | `2` | `BROKER_DST_EU` (`2`) |

---

## Model 1: `ICT_Forex_SilverBullet_EA.mq5` (`Magic 610200`)

1. **Strict 1-Hour NY Windows:**
   - **London Open Silver Bullet:** `03:00 – 04:00 NY`
   - **NY AM Silver Bullet:** `10:00 – 11:00 NY`
   - **NY PM Silver Bullet:** `14:00 – 15:00 NY`
   - Maximum `1` filled trade per window (restart-safe via MT5 deal history).
2. **Liquidity Sweep + Displacement MSS + FVG:**
   - Checks for a fresh pre-window or in-window sweep of `PDH/PDL`, `Asian H/L`, `London H/L`, or confirmed structural swings, followed by a displaced Fair Value Gap (`body >= 0.80 × ATR`, `body/range >= 0.50`, `gap >= 0.25 × ATR`) with closed-bar `MSS`.
3. **Execution & Pre-Fill Invalidation:**
   - **Limit Mode (default):** Places a `BUY_LIMIT` / `SELL_LIMIT` at FVG Near Edge, 25% inside, or 50% Consequent Encroachment (using `ORDER_TIME_GTC` for universal broker compatibility, with exact expiry enforced on tick). Automatically cancels unfilled orders if price hits `1.5R` before retracing, breaches SL, or the window + grace period expires.
   - **Retest-Close Mode:** Waits for a closed candle wick into the FVG + directional rejection close.
   - Enforces ICT's minimum draw-on-liquidity floor (`InpMinTargetPips = 10.0`).

---

## Model 2: `ICT_Forex_2022_EA.mq5` (`Magic 620200`)

Implements the strict 4-step **ICT 2022 Mentorship** sequence:

1. **Context & Killzone:** Configurable bias (`HTF EMA`, `NY Midnight Open`, `Both`, or `Neutral`) within active **London (`02:00–05:00 NY`)**, **NY AM (`07:00–11:00 NY`)**, and **NY PM (`13:30–16:00 NY`)** Killzones.
2. **Mandatory Liquidity Sweep:** Raids fresh external/session liquidity (`PDH/PDL`, `PWH/PWL`, `Asian H/L`, `London H/L`, or confirmed structural swings).
3. **Displacement + MSS + FVG + Dealing Range:** Requires a closed break of the opposing confirmed swing (`MSS`) with an unmitigated displacement FVG, then checks **Discount (`<= 50%`) for Buys** and **Premium (`>= 50%`) for Sells** (plus optional strict **OTE `0.618–0.786`** confluence).
4. **FVG Entry & Opposing Liquidity Target:** Places limit or retest-close entry, puts structural SL beyond the **Sweep Extreme** + ATR buffer, and targets the nearest **Opposing Liquidity Pool** within `[2.0R, 4.0R]` (falling back cleanly to `2.5R`), with optional **Partial TP** (`50%` at `1.5R`) and **Break-Even**.

---

## High-Impact Economic News Blackout Filter (`ICTForex_NewsFilter.mqh`)

Both Forex ICT EAs include an integrated **native MT5 Economic Calendar blackout filter** (`InpUseNewsFilter = true` by default — zero external DLLs or WebRequest URLs required):

- **Default Window:** Blocks new entries and retest confirmations **`30` minutes before** (`InpNewsMinsBefore`) and **`15` minutes after** (`InpNewsMinsAfter`) **High-Impact** events (`CALENDAR_IMPORTANCE_HIGH`, e.g., CPI, NFP, FOMC, ECB/BoE/BoJ rate decisions). Set `InpIncludeMediumNews = true` to also filter Medium-impact events.
- **Automatic Currency Detection:** Automatically tracks currencies relevant to the chart symbol (`EUR,USD` for `EURUSDm`, `GBP,USD` for `GBPUSDm`, `USD,JPY` for `USDJPYm`), or override explicitly with `InpNewsCurrencies` (e.g., `"USD,EUR"`).
- **Pre-News Risk Management:** Cancels unfilled pending limit orders and pending retest setups entering a blackout (`InpCancelPendingOnNews = true`), with optional forced exit of open positions (`InpCloseOpenBeforeNews = false` by default).
- **Strategy Tester Historical Cache (`FILE_COMMON`):** Because MT5 disables `CalendarValueHistory()` inside Strategy Tester agents, attaching any updated ICT EA once to a live/demo chart automatically exports MT5's multi-year Medium/High calendar history (`2020–present`) to `Common\Files\mt5_high_impact_news.csv` (refreshed every 24 hours). Strategy Tester agents read this shared file automatically via `O(log N)` binary search.

---

## Deployment to Shared MT5 VPS Container

Both EAs deploy cleanly into your existing `forex-mt5-wine` container without restarting MT5 or interfering with `ma_20_50_200` EAs (`Magic 2050200` / `515200`):

```bash
cd /opt/trading-bot
./scripts/deploy_eas.sh ict_forex
```

Then in MT5 **Navigator**: right-click **Expert Advisors → Refresh**.

---

## Strategy Tester Backtesting Guide

1. Open **Strategy Tester** (`Ctrl + R`), pick `ICT_Forex_SilverBullet_EA.ex5` or `ICT_Forex_2022_EA.ex5`.
2. Set **Modeling:** `1 minute OHLC` (or `Every tick based on real ticks` for final validation), **Date:** `2–3 years`, and **Forward:** `1/3` (out-of-sample check).
3. On **Inputs**, right-click → **Load** → choose any of the 8 `fx_sb_*.set` or `fx_ict2022_*.set` presets (pre-configured for Exness `GMT+0`).
4. *(For news-filtered backtests)* Attach any ICT EA once to a live Demo chart so it exports `Common\Files\mt5_high_impact_news.csv`, then run Strategy Tester.
5. Recommended validated pairs & timeframes: `EURUSDm` and `GBPUSDm` on **`M15`** (`Model=4` Real-Tick verified across 24m IS `2023.12.21–2025.12.20` and 12m OOS `2025.12.21–2026.12.20`):
   - `EURUSDm` `M15` (`fx_ict2022_m15_h4_swing.set`): IS `78` pos, `69.23%` posWR (`79.55%` dealWR), PF `1.97`, DD `3.49%`, Net `+$1,568.49` | OOS `44` pos, `68.18%` posWR (`79.73%` dealWR), PF `1.58`, DD `3.46%`, Net `+$514.64`.
   - `EURUSDm` `M15` (`fx_sb_m5_london_nyam.set`): IS `43` pos, `65.12%` posWR (`78.87%` dealWR), PF `1.84`, DD `2.06%`, Net `+$773.74` | OOS `23` pos, `69.57%` posWR (`82.05%` dealWR), PF `1.71`, DD `2.33%`, Net `+$299.31`.
   - `GBPUSDm` `M15` (`fx_ict2022_m5_h1_default.set`): IS `66` pos, `68.18%` posWR (`81.08%` dealWR), PF `1.92`, DD `2.47%`, Net `+$1,200.69` | OOS `44` pos, `68.18%` posWR (`77.03%` dealWR), PF `1.72`, DD `2.99%`, Net `+$636.08`.
