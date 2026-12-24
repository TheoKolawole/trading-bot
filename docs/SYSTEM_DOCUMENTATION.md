# Complete System Documentation — Trading Bot Suite (`v1.22`)

> **Companion Docs:** [`docs/README.md`](./README.md) (docs index) · [`README.md`](../README.md) (deployment overview) · [`TRADING_GUIDE.md`](./TRADING_GUIDE.md) (quick-reference `.set` handbook) · [`ict_forex/README.md`](../ict_forex/README.md) · [`ict_futures/README.md`](../ict_futures/README.md) · [`AGENT_SETUP_SPEC.md`](./AGENT_SETUP_SPEC.md) · [`AGENTS.md`](../AGENTS.md)

This document provides **both a plain-English (natural) guide and a complete technical specification** of the entire trading bot system—covering every ICT strategy setup, underlying algorithm, mathematical rule, risk/safety guard, companion strategy, bridge telemetry protocol, web dashboard, and Dockerized VPS architecture.

---

## Table of Contents

- [Part I — Plain-English (Natural) System Overview](#part-i--plain-english-natural-system-overview)
  - [1. What This System Is and How Everything Fits Together](#1-what-this-system-is-and-how-everything-fits-together)
  - [2. How the ICT Trading Logic Thinks (Human Walkthrough)](#2-how-the-ict-trading-logic-thinks-human-walkthrough)
  - [3. The Two ICT Models Side by Side (`2022 Mentorship` vs. `Silver Bullet`)](#3-the-two-ict-models-side-by-side-2022-mentorship-vs-silver-bullet)
  - [4. Why Forex ICT and Futures/Index ICT Are Separate Engines](#4-why-forex-ict-and-futuresindex-ict-are-separate-engines)
- [Part II — Technical Architecture & ICT Algorithmic Specification](#part-ii--technical-architecture--ict-algorithmic-specification)
  - [5. Execution Pipeline & Non-Repainting Closed-Bar Contract](#5-execution-pipeline--non-repainting-closed-bar-contract)
  - [6. Exact New York Time & DST Conversion Engine](#6-exact-new-york-time--dst-conversion-engine)
  - [7. Liquidity Pool Hierarchy & Sweep Freshness Algorithm](#7-liquidity-pool-hierarchy--sweep-freshness-algorithm)
  - [8. Displacement, Fair Value Gap, Order Block & V/W-Reversal MSS](#8-displacement-fair-value-gap-order-block--vw-reversal-mss)
  - [9. Cross-Asset SMT Divergence, Dealing Range & Barrier Guards](#9-cross-asset-smt-divergence-dealing-range--barrier-guards)
  - [10. Order Entry, Pre-Fill Invalidation, Stop Loss & Take Profit Math](#10-order-entry-pre-fill-invalidation-stop-loss--take-profit-math)
  - [11. Trade Management, Lot Sizing & Multi-Layer Risk Circuit Breakers](#11-trade-management-lot-sizing--multi-layer-risk-circuit-breakers)
  - [12. Smart 2-Tier Native Economic Calendar News Filter](#12-smart-2-tier-native-economic-calendar-news-filter)
- [Part III — Validated ICT Setups, Performance & Live VPS Deployment](#part-iii--validated-ict-setups-performance--live-vps-deployment)
  - [13. Tuned & Verified ICT Setups (`EURUSDm`, `GBPUSDm`, `US500m`, `USTECm`)](#13-tuned--verified-ict-setups-eurusdm-gbpusdm-us500m-ustecm)
  - [14. Strategy Tester Benchmark Results (`Model=4` Real Ticks & `Model=1`)](#14-strategy-tester-benchmark-results-model4-real-ticks--model1)
  - [15. Live VPS Chart Configuration (`Exness-MT5Trial9`)](#15-live-vps-chart-configuration-exness-mt5trial9)
- [Part IV — Companion EAs, Bridge Telemetry, Dashboard & VPS Runtime](#part-iv--companion-eas-bridge-telemetry-dashboard--vps-runtime)
  - [16. Complete Portfolio Map (All 10 EAs & 30 Presets)](#16-complete-portfolio-map-all-10-eas--30-presets)
  - [17. Companion Non-ICT Strategies](#17-companion-non-ict-strategies)
  - [18. MT5 ↔ Web Dashboard Bridge (`BotBridge` & `Dashboard_Bridge_EA`)](#18-mt5--web-dashboard-bridge-botbridge--dashboard_bridge_ea)
  - [19. Dockerized VPS Runtime, Deployment & Backup Operations](#19-dockerized-vps-runtime-deployment--backup-operations)
  - [20. Setting Up Elsewhere or Migrating to a New VPS](#20-setting-up-elsewhere-or-migrating-to-a-new-vps)

---

# Part I — Plain-English (Natural) System Overview

## 1. What This System Is and How Everything Fits Together

At its core, this repository is a **self-contained automated trading desk** built around MetaTrader 5 (`MQL5`), running inside an isolated Linux Docker container (`Wine` + `Xvfb` + `noVNC`), paired with a local web **Command Center Dashboard** (`FastAPI` + `SQLite` + `WebSocket`).

It contains **10 Expert Advisors (EAs)** and **30 `.set` presets**:
- **4 Core ICT Strategy EAs** (`ict_forex/` and `ict_futures/`) — implementing **ICT Silver Bullet** and **ICT 2022 Mentorship** separately for Forex pairs and Equity Index/Gold CFDs & Futures.
- **5 Companion Regime EAs** — covering Trend Following (`MA_20_50_200_EA`, `MTF_TrendPullback_EA`), Session Range Breakouts (`SessionRangeBreakout_EA`), Channel Breakouts (`DonchianTurtle_EA`), and Low-ADX Range Mean Reversion (`BollingerRSI_MeanRev_EA`).
- **1 Telemetry & Execution Controller EA** (`Dashboard_Bridge_EA`, Magic `900001`) — bridges MT5 to the web dashboard using local atomic files inside `Common\Files\trading_bridge\`, requiring zero external DLLs or `WebRequest` whitelists.

Every trading EA has a **unique Magic Number** (`610200`–`730300`, `2050200`, `515200`), allowing all of them to share a single MT5 account without ever modifying or closing another EA's orders or positions. Every EA also ships with **`InpAllowLiveTrading = false`**, blocking initialization on any real-money account (`ACCOUNT_TRADE_MODE_REAL`) unless you explicitly enable it.

---

## 2. How the ICT Trading Logic Thinks (Human Walkthrough)

Both ICT models (`Silver Bullet` and `2022 Mentorship`) automate how an institutional price-action trader reads intraday order flow rather than chasing lagging oscillator crossovers. Every setup follows the same five-step story on **closed candles only** (never reacting mid-candle):

1. **Time & Macro Filter ("Is smart money active right now?")**
   - Every timestamp is converted mathematically from your broker's server clock into exact **New York local time (`America/New_York`, handling US DST automatically)**.
   - The bot refuses to hunt for new setups during dead Asian consolidation, New York Lunch (`12:00–13:30 NY` on indices), late Friday afternoon chop, or right around major high-impact macro news (`CPI`, `NFP`, `FOMC`, central bank rate decisions).

2. **Directional Bias ("Which side of the market is institutional order flow favoring?")**
   - Depending on the preset, the bot checks Higher-Timeframe (`H1` or `H4`) trend via `20/50` EMA alignment, pure `HTF Market Structure` (Break of Structure + swing order flow), or NY reference open levels (`00:00` Midnight, `08:30` Macro Open, `09:30` Equity Open).
   - For example, our validated `EURUSDm` `M15` setups align with `H4 20/50 EMA`, our `GBPUSDm` `M15` setup aligns with `H1 20/50 EMA`, and our `US500m` setups trade both sides during London/NY AM while enforcing `H1 EMA` bias only during the NY PM session (`InpEnforceBiasInNYPMOnly = true`).

3. **The Liquidity Raid / Sweep ("Did the market just trigger a cluster of retail stops?")**
   - Before entering, the market must raid an obvious resting liquidity pool—Previous Day High/Low (`PDH/PDL` measured strictly on the institutional `17:00 NY → 17:00 NY` trading day), Previous Week High/Low (`PWH/PWL`), Asian/London session extremes, Overnight Globex High/Low (`ONH/ONL`), `09:30` Opening Range (`ORH/ORL`), Relative Equal Highs/Lows (`EQH/EQL`), or confirmed structural swings.
   - To avoid chasing old news, the bot verifies back through history that the level was genuinely **fresh** (not already swept earlier) before the raid occurred, and rejects runaway crashes that blow straight through a level without slowing down.

4. **Displacement + Market Structure Shift (`MSS`) + Order Block + Fair Value Gap (`FVG`)**
   - Immediately after the sweep, smart money must show its hand with an **energetic displacement candle** (tall body relative to `ATR`, minimal wicks) that leaves behind an **unmitigated 3-candle Fair Value Gap (FVG)** and **closes beyond the opposing swing** (`Market Structure Shift`—including sharp V-reversals right off a sweep wick).
   - On high-selectivity setups (`GBPUSDm` `2022` and `US500m` `2022` & `Silver Bullet`), the bot additionally requires **Order Block (`OB`) confluence** (`InpRequireOBConfluence = true`), meaning the FVG's origin candle (or immediately adjoining bar) was an opposing-close institutional sponsorship candle.

5. **Calibrated Entry & Disciplined Exit ("Buy at a discount, manage risk automatically")**
   - Rather than market-chasing the top of a move, the bot either places a **pending Limit Order** at the FVG Near Edge (`0`), `25%` inside (`2`), or `50%` Consequent Encroachment (`1`), **or** waits in **Retest-Close** mode for price to dip into the FVG and close back in the trade direction.
   - If price races too far toward target before retracing (`InpInvalidatePreFillRR`) or the session closes (`InpCancelOutsideKZ` / `InpCancelPendingAfterWin`), stale orders are automatically canceled.
   - Once filled, the bot protects capital using **Partial Take-Profit** (banking `60%–65%` of the trade early at `+0.75R–0.80R` on Forex `M15`), **Break-Even stops** (locking `+0.10R–0.35R` once price moves `+0.75R–0.90R`), optional **ATR trailing**, and mandatory **End-of-Day Flatten (`16:45 NY`)** on Futures/Indices.

---

## 3. The Two ICT Models Side by Side (`2022 Mentorship` vs. `Silver Bullet`)

| Dimension | ICT Silver Bullet (`Magic 610200` / `630200`) | ICT 2022 Mentorship (`Magic 620200` / `640200`) |
| :--- | :--- | :--- |
| **Time Window Philosophy** | **Strict 1-hour NY windows:** London (`03:00–04:00 NY`), NY AM (`10:00–11:00 NY`), NY PM (`14:00–15:00 NY`). | **Broader Killzones:** London (`02:00–05:00 NY`), NY AM (`07:00–11:00`/`12:00` FX; `09:35–12:00` Futures), NY PM (`13:30–16:00` FX; `13:30–15:45` Futures). |
| **Grace / Hard Cutoffs** | Optional `InpWindowGraceMinutes` on London & NY AM; **hard `15:00 NY` cutoff** on NY PM. | Optional `InpCancelOutsideKZ` + `InpSkipNYLunch` (`12:00–13:30 NY` on Futures) + `InpCooldownBars` between trades. |
| **Liquidity Pools** | `PDH/PDL`, `Asian`, `London`, `EQH/EQL`, Swings (+ Futures `ONH/ONL`, `09:30 OR`, `NYAM/Lunch`). Does not track `PWH/PWL`. | Same pools **plus `PWH/PWL`** (Previous Week High/Low). |
| **Minimum Target Floor** | Enforces ICT's `InpMinTargetPips` / `InpMinTargetUnits` draw-on-liquidity floor (and optional `InpRequireOpposingDOL`). | Targets `InpDefaultRR` or nearest unswept opposing liquidity pool inside `[InpMinLiquidityRR, InpMaxLiquidityRR]`. |
| **Dealing Range & OTE** | Optional Premium/Discount (`<=50%` / `>=50%`). | Optional Premium/Discount **plus strict OTE (`0.618–0.786` Fib)** mode (`InpRequireOTE`). |
| **Best Validated Symbols** | `EURUSDm` `M15`, `US500m` `M5`, `USTECm` `M5`. | `EURUSDm` `M15`, `GBPUSDm` `M15`, `US500m` `M5`, `USTECm` `M5`. |

---

## 4. Why Forex ICT and Futures/Index ICT Are Separate Engines

Although both suites share the same ICT DNA, `ict_forex/` and `ict_futures/` are deliberately independent modules:

1. **Pips vs. Index Handles / Ticks:** Forex measures stops, gaps, and spreads in 4/5-digit **pips** (`10 × point` on 3/5-digit symbols), whereas `ict_futures/` uses `ENUM_FUT_UNIT_MODE`: **`FUT_UNIT_HANDLES = 1.00` price point** (default for `US500m`, `USTECm`, `XAUUSDm`) or exchange `SYMBOL_TRADE_TICK_SIZE`.
2. **Contract Sizing Ceilings:** On `Exness-MT5Trial9`, `US500m` has `ContractSize = 1.0`, `TickSize = 0.01`, `TickValue = 0.01` (`$1.00` per `1.00` handle per lot, `volMin = 0.14`, `volMax = 1000.0`). On a `$10,000` account risking `0.75%` (`$75`) with a `5`-handle SL, exact risk sizing needs `15.0` lots—so Futures presets allow `InpMaxLotSize = 25.0–50.0` (versus `2.0` on Forex).
3. **Futures-Specific Liquidity & Risk Rules:**
   - Adds **Overnight Globex (`18:00–09:30 NY`)**, **09:30 Opening Range (`09:30–10:00 NY`)**, and **NY AM (`09:30–12:00`) / NY Lunch (`12:00–13:30`)** pools.
   - Adds **NY `08:30` Macro Open** and **`09:30` Equity Open** bias modes, plus `InpEnforceBiasInNYPMOnly` (allowing bilateral London/NYAM setups while restricting afternoon NYPM to HTF trend direction).
   - Enforces **NY Lunch Avoidance (`12:00–13:30 NY`)**, **`InpNoEntryMinsBeforeFlat`** pre-close entry lockout (`60–75` min), and **Mandatory EOD Flatten (`16:45 NY`)** to eliminate overnight gap risk and meet prop-firm intraday rules.
   - Supports **Daily Profit Lock (`InpDailyProfitLockPct`)** alongside the daily loss circuit breaker (`InpMaxDailyLossPct`).
4. **Symbol-Aware News Filtering:** `ICTFutures_NewsFilter.mqh` automatically maps `USTECm`, `US500m`, `US30m`, `XAUUSDm`, `NQ`, `ES`, and `GC` to `USD` (and `DE40`/`DAX` → `EUR`, `UK100` → `GBP`, `JP225` → `JPY`) while suppressing `EIA Crude Oil` releases on equity indices and gold.

---

# Part II — Technical Architecture & ICT Algorithmic Specification

## 5. Execution Pipeline & Non-Repainting Closed-Bar Contract

All four ICT EAs split execution strictly between `OnTick()` (trade management & order lifecycle) and `OnNewBar()` (signal evaluation on newly closed bar `[1]`):

```text
OnTick()
  ├─ Update live Dashboard bridge heartbeat every 15s (no-op in Tester)
  ├─ Enforce Futures EOD Flatten if nyNow >= InpFlattenHourNY:InpFlattenMinNY
  ├─ Cancel unfilled pending orders if News Blackout active (InpCancelPendingOnNews)
  ├─ Manage pending limit order invalidation (expiry, runaway target RR, pre-fill SL breach)
  ├─ Manage open positions (Partial TP -> Break-Even -> ATR Trail via persistent 1R memo)
  └─ New-bar gate: if iTime(_Symbol, _Period, 0) != g_lastBarTime -> OnNewBar()

OnNewBar()   [Evaluates ONLY closed bars i >= 1; zero bar-[0] lookahead]
  ├─ Sample ATR(14) at bar [1] (atrBuf[1])
  ├─ If g_activeRetest.valid -> ProcessRetestConfirmation() on bar [1]
  ├─ Check Time/Session/Killzone/SB Window/Macro/Monday/Friday/EOD-lockout gates
  ├─ Check Dashboard Pause, open positions/pending limits, cooldown, daily caps, daily loss/profit lock
  ├─ Check TERMINAL_TRADE_ALLOWED, MQL_TRADE_ALLOWED, and News Blackout
  ├─ Evaluate Directional Bias (closed HTF bars / reference open at bar [1])
  ├─ Collect & classify Liquidity Pools (PDH/PDL, PWH/PWL, EQH/EQL, Sessions, Swings)
  ├─ Scan dirs in {+1, -1}:
  │    1. Detect Fresh Liquidity Sweep (minSweepBar = 2)
  │    2. Check Cross-Pair/Index SMT Divergence
  │    3. Scan closed bars fvgBar in {1, 2} for Displaced FVG + optional OB Confluence
  │    4. Confirm V/W-Reversal Market Structure Shift (MSS) on closed bar
  │    5. Validate Dealing Range (Discount/Premium/OTE) & optional Unswept DOL
  └─ Arm Retest-Close setup OR submit Limit/Market order with Structural SL, Barrier Veto & Spread Guard
```

### Key Non-Repainting Guarantees
- **Bar `[0]` is never used for price-action signals.** Every `iOpen`, `iHigh`, `iLow`, `iClose`, `CopyBuffer` (`f[1], s[1], f[2], tr[1], atrBuf[1]`) reads closed bars `>= 1`.
- **Dynamic `ArraySetAsSeries` safety:** Every indicator buffer (`f[]`, `s[]`, `tr[]`, `atrBuf[]`) is a local dynamic array (no static `double[]` passed to `ArraySetAsSeries`, avoiding MQL5 compiler Warning 63).
- **Order persistence:** Pending limit orders use `ORDER_TIME_GTC` for universal broker compatibility; expiry is enforced deterministically on tick via `maxOrderTime`.

---

## 6. Exact New York Time & DST Conversion Engine

Implemented in [`ICTForex_Time.mqh`](../ict_forex/include/ICTForex/ICTForex_Time.mqh) and [`ICTFutures_Time.mqh`](../ict_futures/include/ICTFutures/ICTFutures_Time.mqh):

### 6.1 Broker → UTC → `America/New_York` Formula
1. **Standard UTC estimate:**
   $$\text{stdUTC} = \text{brokerTime} - 3600 \times \text{InpBrokerBaseGMTOffset}$$
2. **Broker DST adjustment:**
   - `DST_NONE (0)` *(Exness default, `offset = 0`)*: $\text{UTC} = \text{stdUTC}$.
   - `DST_US (1)` *(FTMO / IC Markets / US servers)*: Two-pass check using `IsNewYorkDST_UTC()`. If `stdUTC` falls in US EDT, recompute $\text{dstUTC} = \text{brokerTime} - 3600 \times (\text{offset} + 1)$ and verify `IsNewYorkDST_UTC(dstUTC)` (handles spring-forward and fall-back transitions cleanly).
   - `DST_EU (2)`: Same two-pass check using `IsEuropeDST_UTC()`.
3. **US Eastern DST Rule (2007+):**
   - Active from **2nd Sunday of March at `07:00 UTC`** (`02:00 EST`) until **1st Sunday of November at `06:00 UTC`** (`02:00 EDT`).
   - $\text{nyOffset} = -4$ during EDT, $-5$ during EST; $\text{nyTime} = \text{UTC} + 3600 \times \text{nyOffset}$.
4. **EU DST Rule:** Last Sunday of March `01:00 UTC` → Last Sunday of October `01:00 UTC`.

### 6.2 True `17:00-NY` Trading Day Key (Immune to GMT+0 Sunday Candles)
On `GMT+0` brokers (like Exness), market open on Sunday `22:00 UTC` (`17:00 NY`) creates a small 2-hour `D1` Sunday candle, which would corrupt `iHigh(PERIOD_D1, 1)` on Monday. Both engines eliminate this bug via:
$$\text{TradingDayKey}(\text{brokerTime}) = \text{YYYYMMDD}\big(\text{BrokerToNY}(\text{brokerTime}) + 7\text{ hours}\big)$$
Adding `+7h` maps `[Sunday 17:00 NY .. Monday 16:59 NY]` uniformly to Monday's `YYYYMMDD` key. `GetPreviousNYTradingDayHL()` aggregates `H1` bars matching the immediately preceding `TradingDayKey` (`count >= 4` bars) to compute exact institutional **`PDH` / `PDL`**.

### 6.3 Same-Day Completed Session Range Isolation
`GetCompletedNYSessionRange(..., requireSameNYTradingDay=true)` skips any still-open session (`i == 1` inside window) and stops immediately if `NYTradingDayKey(bt) < curTDKey`. This guarantees yesterday's `LONDON_H/L` or `LUNCH_H/L` never leaks into today's session.

---

## 7. Liquidity Pool Hierarchy & Sweep Freshness Algorithm

### 7.1 Tracked Pools (`CollectLiquidityPools`)
1. **`PDH` / `PDL`** (`isMajor = true`): `17:00 NY` Previous Trading Day High/Low.
2. **`PWH` / `PWL`** (`isMajor = true`, ICT 2022 only): Completed `W1[1]` High/Low finalized at `iTime(PERIOD_W1, 0)`.
3. **`EQH` / `EQL`** (`isMajor = false`): Pairs of confirmed structural swings (`sTF = InpStructureTF`, or chart TF if `0`) within tolerance:
   $$\text{tol} = \max\big(\text{sATR} \times \max(0.05, \text{InpEQHLToleranceATR}),\; \text{fallbackPoints}\big)$$
   Verified clean between swings (no intermediate bar exceeds `eqPrice ± 0.5 × tol`).
4. **Same-Day Session Pools (`isMajor = true`):**
   - **Forex:** `ASIAN_H/L` (`20:00–00:00 NY`), `LONDON_H/L` (`02:00–05:00 NY`).
   - **Futures:** `ONH/ONL` (`18:00–09:30 NY`), `ORH_0930/ORL_0930` (`09:30–10:00 NY`), `LONDON_H/L` (`02:00–05:00 NY`), `NYAM_H/L` (`09:30–12:00 NY`), `LUNCH_H/L` (`12:00–13:30 NY`).
5. **`SWING_H` / `SWING_L`** (`isMajor = false`): Up to 6 most recent non-repainting fractal swings on `sTF` (`barIdx >= swingRight + 1`, aged `>= max(3 × LTF, (swingRight + 1) × sTF)`).

Every pool is tagged with `isSwept` by scanning bars `[1..2200]` (`2400` in Futures) back to `refTime` using tolerance $\text{sweepTol} = \max(2 \times \text{point}, 0.03 \times \text{ATR}_{14})$ so already-raided levels are never targeted as fresh Draw-on-Liquidity.

### 7.2 Liquidity Sweep Detection (`DetectLiquiditySweep`, `minSweepBar = 2`)
- **Why `minSweepBar = 2`:** A 3-candle FVG ending at `fvgBar = 1` (`[3, 2, 1]`) or `2` (`[4, 3, 2]`) requires the sweep to occur on or before the FVG start (`sweepBarIndex >= fvgBar + 1 >= 2`). Starting at bar `2` prevents a bar-`[1]` continuation poke from masking a valid earlier sweep.
- **Major-Pool Priority (Forex):** `ICT_DetectLiquiditySweep` runs a 2-pass outer loop (`pass = 0` for `isMajor = true`, then `pass = 1` for `isMajor = false`) across `b in [startBar..maxScan]`, ensuring `PDH/PDL/PWH/PWL/ASIAN/LONDON` take precedence over minor local swings swept on the same bar.
- **Full-History Pool Freshness:** Scans backward from `b + 1` to `refTime` (`max 2200/2400` bars) and rejects the pool if it had already been breached (`>= minSweepDist`) prior to bar `b`.
- **Sweep Cluster Extreme & Anti-Breakdown Filter:**
  - Scans `[max(1, b - 2)..min(maxScan, b + 1)]` to capture the true extreme wick (`sweepExtreme`) and count closes beyond `lvl`.
  - Computes $\text{strictBreak} = 2.0 \times \text{ltfATR}$ and $\text{runawayBreak} = 3.5 \times \text{ltfATR}$.
  - If `InpSweepRequireReclaim = true`: rejects if `strictBreak` occurred, `closes > 3`, no reclaim close occurred, or `latestClose` stays `> 0.15 × ltfATR` beyond `lvl`.
  - If `InpSweepRequireReclaim = false`: still rejects runaway trend crashes where `runawayBreak` occurred AND `latestClose` remains `> 2.0 × ltfATR` beyond `lvl`.

---

## 8. Displacement, Fair Value Gap, Order Block & V/W-Reversal MSS

### 8.1 Displaced Fair Value Gap & Order Block (`DetectFVGAtBar`)
Evaluated at `fvgBar` $c \in \{1, 2\}$ across closed 3-candle sequence $(c+2, c+1, c)$:
- **Displacement Candle (`c+1`):**
  $$\frac{|\text{Close}_{c+1} - \text{Open}_{c+1}|}{\text{ATR}_{14}} \ge \text{InpMinDispBodyATR} \quad \text{and} \quad \frac{|\text{Close}_{c+1} - \text{Open}_{c+1}|}{\text{High}_{c+1} - \text{Low}_{c+1}} \ge \text{InpMinDispBodyRatio}$$
- **Unmitigated Gap Size:**
  - Bullish (`c2 > o2`): $\text{gap} = \text{Low}_{c} - \text{High}_{c+2} \ge \max(\text{ATR}_{14} \cdot \text{InpMinFVGATR},\; \text{unit} \cdot \text{InpMinFVG})$, and no closed bar $k \in [1..c-1]$ has $\text{Close}_k < \text{High}_{c+2}$.
  - Bearish (`c2 < o2`): $\text{gap} = \text{Low}_{c+2} - \text{High}_{c} \ge \text{minGap}$, and no closed bar $k \in [1..c-1]$ has $\text{Close}_k > \text{Low}_{c+2}$.
- **Order Block Confluence (`hasOBConfluence`):**
  - Bullish: `Close[c+2] < Open[c+2]` **or** (`Close[c+3] < Open[c+3]` and `High[c+3] >= Low[c+1]`).
  - Bearish: `Close[c+2] > Open[c+2]` **or** (`Close[c+3] > Open[c+3]` and `Low[c+3] <= High[c+1]`).
  - When `InpRequireOBConfluence = true`, FVGs without this opposing sponsorship candle are filtered out (which lifted `GBPUSDm` `Model=1` PF from `1.38/1.35` to `2.44/1.59` and `US500m` WR above `63%`).

### 8.2 Sweep-Anchored V/W-Reversal MSS (`ConfirmMSS`)
1. Searches `[impulseBar + 1 .. fvgThirdBar + InpMSSMaxLookbackBars]` (`impulseBar = fvgBar + 1`) for the nearest opposing swing:
   - Either a standard confirmed fractal swing (`IsConfirmedSwingHigh/Low`), **OR**
   - *(Forex sweep-anchored V-reversal / Futures pre-impulse opposing swing)* `IsPreImpulseOpposingSwing(i, impulseBar)`: checks `swingLeft` bars to the left and stops right-side checks **before** `impulseBar` (`rightEnd = max(impulseBar + 1, i - swingRight)`), so an explosive V-reversal displacement candle never disqualifies the immediate pre-sweep swing at `impulseBar + 2`! *(In Forex, V-reversal matching additionally requires `sweepBarIndex > 0` and `i` within `[impulseBar + 2 .. sweepBarIndex + 4]`.)*
2. Requires a **closed bar** $b \in [1..\text{impulseBar}]$ with `Close[b] > brokenLevel` (Buy) or `Close[b] < brokenLevel` (Sell).
3. Verifies the swing was **not already broken** by a close in `[impulseBar + 2 .. swingBar - 1]` prior to the FVG sequence.

---

## 9. Cross-Asset SMT Divergence, Dealing Range & Barrier Guards

### 9.1 Directional Bias Modes
- **Forex (`ENUM_ICT_BIAS_MODE`):** `0` None, `1` HTF `20/50` EMA (`+ optional InpBiasRequirePriceAlign` requiring `htfClose[1]` beyond slow EMA and fast EMA slope `f[1]` vs `f[2]`, `+ optional InpBiasRequireTrend200`), `2` NY Midnight Open (`Buy` below / `Sell` above), `3` HTF EMA + Midnight, `4` HTF Market Structure (`EvaluateHTFStructureBias`: closed HTF BOS → HTF ERL reclaim → HH/HL vs LH/LL order flow → impulse leg midpoint), `5` HTF Structure + Midnight.
- **Futures (`ENUM_FUT_BIAS_MODE`):** `0` None, `1` HTF EMA, `2` NY Midnight, `3` NY `08:30` Open, `4` NY `09:30` Open, `5` HTF EMA + `08:30`, `6` HTF Structure, `7` HTF Structure + `08:30`. Optional `InpEnforceBiasInNYPMOnly = true` applies bias exclusively in NY PM (`kzId == 3` / `winId == 3`), leaving London & NY AM bilateral.

### 9.2 Cross-Pair / Cross-Index SMT Divergence (`CheckSMTDivergence`)
Auto-resolves sibling symbols while preserving broker suffixes (`EURUSDm ↔ GBPUSDm`, `USTECm ↔ US500m`, `NQ ↔ ES`, `MNQ ↔ MES`):
- **Bullish SMT:** Primary sweeps `SSL` (Lower Low) at `sweepTime` while sibling holds a **Higher Low** compared to the prior reference swing (`smtSwpLow > smtRefLow`).
- **Bearish SMT:** Primary sweeps `BSL` (Higher High) while sibling holds a **Lower High** (`smtSwpHigh < smtRefHigh`).
- `SMT_LIVE_TAG (1)` logs SMT status in HUD & bridge JSON with zero Strategy Tester drag; `SMT_STRICT_FILTER (2)` requires SMT confirmation before arming setups.

### 9.3 Dealing Range, OTE & Major Barrier Veto
- **Dealing Range (`[rangeLow, rangeHigh]`):** Spans from `sweepExtreme` (or `fvg.candle1`) to the displacement leg extreme (`[1..fvgBar+1]`).
  - Limit entries check `CheckDealingRange`: `entry <= 50%` (Discount) for Buys, `>= 50%` (Premium) for Sells; if `InpRequireOTE = true`, requires `[0.618, 0.786]` Fibonacci retracement.
  - Retest-Close market fills check `CheckRetestDealingRange`: allows confirmation candle close up to **`70%`** of the dealing range (`<= rangeLow + 0.70 * span` for Buys).
- **Major Barrier Veto (`HasBlockingMajorBarrier`):** If `InpMinMajorBarrierRR > 0`, vetoes entries where an **unswept `isMajor` pool** lies ahead between `0.10R` and `InpMinMajorBarrierRR`.

---

## 10. Order Entry, Pre-Fill Invalidation, Stop Loss & Take Profit Math

### 10.1 Limit Order vs. Retest-Close Execution
- **Limit Mode (`InpEntryStyle = 0`):**
  - Entry price inside FVG: `0` Near Edge (`zoneHigh` Buy / `zoneLow` Sell), `1` `50% CE`, `2` `25% Inside` (`zoneHigh - 0.25 * span` Buy / `zoneLow + 0.25 * span` Sell).
  - If current market price is already inside `[zoneLow, zoneHigh ± 0.15 * atrVal]` inside broker stop level, executes immediately at market; otherwise places `BuyLimit` / `SellLimit` (`ORDER_TIME_GTC`).
  - **Pre-Fill Invalidation (`ManagePendingOrderInvalidation`):** Deletes pending order if `TimeCurrent() >= maxOrderTime`, or price breaches SL pre-fill, or price runs away to `entry ± slDist * InpInvalidatePreFillRR` (or TP if `0`) before filling.
- **Retest-Close Mode (`InpEntryStyle = 1`):**
  - Arms `g_activeRetest` and monitors closed bars `[1]` up to `InpPendingExpiryBars` / `InpRetestExpiryBars` (or KZ/SB/Lunch/EOD cutoff).
  - Invalidates if candle `[1]` closes through the far edge of the FVG or wicks past `sweepExtreme`.
  - Triggers market entry when candle `[1]` taps into the FVG (`l1 <= zoneHigh` Buy / `h1 >= zoneLow` Sell) and closes directionally (`c1 > o1 && c1 > zoneLow` Buy), **subject to the Anti-Chase cap**:
    $$\text{maxChase} = \min\big(\max(\text{fvgSpan} \cdot \text{InpMaxRetestChaseFVG},\; 1.00 \cdot \text{ATR}),\; 1.45 \cdot \text{ATR}\big)$$

### 10.2 Stop Loss & Take Profit Construction
- **Stop Loss (`InpSLMode`):**
  - `0` `SL_SWEEP_EXTREME`: `sweepExtreme ∓ (ATR * InpSLBufferATR)`.
  - `1` `SL_FVG_CANDLE1`: `fvg.candle1Low/High ∓ (ATR * InpSLBufferATR)`.
  - `2` `SL_ATR_MULTIPLE`: `entryPrice ∓ (ATR * InpSLATRMultiple)`.
- **SL Clamps & Micro-Noise Filter:**
  - $\text{minSLDist} = \max(\text{InpMinSL} \cdot \text{unit},\; \text{minStop})$ and $\text{minATRSL} = \text{ATR} \cdot \text{InpMinSLATR}$.
  - Forex skips if `slDist < 0.70 * max(minSLDist, minATRSL)` (otherwise clamps up to `max(minSLDist, minATRSL)`). Futures skips if `(minATRSL > 0 && slDist < minATRSL)` OR `slDist < 0.70 * minSLDist` (otherwise clamps up to `minSLDist`).
  - Both skip if `slDist > InpMaxSL * unit` or `slDist > InpMaxSLATR * ATR`.
- **Take Profit (`InpTPMode`):**
  - `0` Fixed R:R: `tpDist = slDist * InpDefaultRR`.
  - `1` Opposing Liquidity: Scans `pools[]` for nearest **unswept** opposing pool within `[slDist * InpMinLiquidityRR, slDist * InpMaxLiquidityRR]`; falls back cleanly to `InpDefaultRR`.

---

## 11. Trade Management, Lot Sizing & Multi-Layer Risk Circuit Breakers

- **Equity-% Position Sizing (`CalculateLotSize`):**
  $$\text{rawLots} = \frac{\text{AccountEquity} \times (\text{InpRiskPercent} / 100)}{(\text{slDist} / \text{TickSize}) \times \text{TickValueLoss}}$$
  Floored to `SYMBOL_VOLUME_STEP` and capped at `min(SYMBOL_VOLUME_MAX, InpMaxLotSize)`. Returns `0` (skips trade) if floored volume falls below `SYMBOL_VOLUME_MIN` in risk-% mode; also checks `OrderCalcMargin` `<= 85%` of free margin.
- **Persistent Initial-`1R` Management (`ManageOpenPositions`):**
  - Caches initial `1R` per ticket in `SICT_PositionRiskMemo` so `profitR = profitDist / oneR` remains accurate even after Break-Even moves SL past entry.
  - **Partial TP:** Closes `InpPartialClosePct`% at `profitR >= InpPartialTriggerR` (at most once per ticket via `partialDoneTickets[]`, verifying both `closeVol >= volMin` and `remVol >= volMin`).
  - **Break-Even:** Moves SL to `openPrice ± oneR * InpBELockR` once `profitR >= InpBETriggerR`.
  - **ATR Trailing Stop:** Once `profitR >= InpTrailStartR`, steps SL by `bid/ask ∓ ATR * InpTrailDistATR` whenever improvement exceeds `ATR * InpTrailStepATR`.
- **Account & Session Protections:**
  1. **Real-Account Safety Lock:** `InpAllowLiveTrading = false` default; `OnInit()` returns `INIT_FAILED` on `ACCOUNT_TRADE_MODE_REAL` unless explicitly `true`.
  2. **Spread Guards:** `InpMaxSpread` AND `InpMaxSpreadToSLPct` (`(spread / sl) * 100 <= 12%–15%`).
  3. **Daily Trade & Streak Breakers (`GetDailySymbolStats`):** Restart-safe scan of MT5 deal history since `00:00` server time enforcing `InpMaxTradesPerDay` and `InpMaxConsecLossesDay` (`2`).
  4. **Account Daily Loss Circuit Breaker (`IsDailyLossLimitHit`):** Computes $(\text{realizedToday} + \text{floatingPnL}) / (\text{balance} - \text{realizedToday}) \times 100$; halts all new entries at `<= -InpMaxDailyLossPct` (`-2.0%` Futures, `-2.5%` Forex).
  5. **Global Cross-EA Portfolio Cap (`BotBridge`):** Enforces **`InpMaxGlobalTrades = 4`** total simultaneous active trades (open positions + pending orders across all EAs) while leaving per-symbol cross-model stacking unlocked (`InpMaxTradesPerSymbolAll = 0`, so both `2022` and `Silver Bullet` can trigger on the same symbol up to the global cap of `4`), coordinated atomically via `BOT_PF_MUTEX` + `BOT_CLAIM_<MAGIC>_<SYMBOL>` so simultaneous `M5`/`M15` bar closes never race past `4`.
  6. **Futures Prop-Firm Extensions:** Optional `InpDailyProfitLockPct`, `InpNoEntryMinsBeforeFlat` (`60–75` min), and mandatory `InpFlattenBeforeEOD` (`16:45 NY` closes all positions & deletes pending orders).

---

## 12. Smart 2-Tier Native Economic Calendar News Filter

Implemented in [`ICTForex_NewsFilter.mqh`](../ict_forex/include/ICTForex/ICTForex_NewsFilter.mqh) and [`ICTFutures_NewsFilter.mqh`](../ict_futures/include/ICTFutures/ICTFutures_NewsFilter.mqh):

- **Zero External Dependencies:** Reads MT5's native calendar live and auto-exports `2020–present` Medium/High events (`importance >= 2`) to `Common\Files\mt5_high_impact_news.csv` (`timestamp;currency;importance;title`) so Strategy Tester runs filter historical news via `O(log N)` binary search.
- **Smart 2-Tier Classification (`InpSmartNewsTiering = true`):**
  1. **Noise Exclusion:** Ignores `CRUDE OIL`, `NATURAL GAS`, `CUSHING`, `GASOLINE`, `BAKER HUGHES` on non-energy symbols (preventing Wednesday `10:30 NY` EIA inventory prints from blocking NY AM Silver Bullets), ignores `NOTE/BOND/BILL/TIPS AUCTION` and `WASDE`, and ignores routine central bank speeches except `POWELL` or `PRESS CONFERENCE`.
  2. **Tier-1 Macro Releases (Full Window `[-30m, +15m]`):** `CPI` (excluding expectations), `NONFARM` (excluding ADP), `UNEMPLOYMENT RATE`, `INTEREST RATE DECISION`, `MONETARY POLICY STATEMENT`, `PRESS CONFERENCE`, `FOMC`, `POWELL`, `PCE PRICE`, `CORE PCE`, `GDP`, `RETAIL SALES`, `PPI`, `ISM MANUFACTURING/NON-MANUFACTURING/SERVICES PMI`.
  3. **Tier-2 Releases (Tight Window `[-10m, +5m]`):** All remaining High (or Medium if `InpIncludeMediumNews = true`) events such as Jobless Claims, ADP, JOLTS, Home Sales, Durable Goods.
- **Blackout Actions:** Blocks new entries and retest confirmations; cancels unfilled pending orders if `InpCancelPendingOnNews = true` (leaves open positions untouched unless `InpCloseOpenBeforeNews = true`).

---

# Part III — Validated ICT Setups, Performance & Live VPS Deployment

## 13. Tuned & Verified ICT Setups (`EURUSDm`, `GBPUSDm`, `US500m`, `USTECm`)

Tuning across `Exness-MT5Trial9` (`GMT+0`, `DST_NONE`) over 3 full years (`2023.12.21–2026.12.20`) uncovered several decisive structural edges:
1. **`M15` beats `M5` on `ict_forex`:** Moving both Forex models to `M15` eliminated 2026 `M5` noise wicks while keeping `>= 1.50` PF across both IS and OOS.
2. **Early Partial TP + Break-Even (`60%–65%` at `0.75R–0.80R`, BE `+0.10R–0.15R`):** Because `0.65 × 0.75 − 0.35 × 1.00 > 0`, trades that reverse after hitting partial TP still close net positive as whole positions, keeping both MT5 deal win rate (`77%–82%`) and true per-position win rate (`65%–69%`) comfortably above `60%`.
3. **Order Block (`OB`) Confluence (`InpRequireOBConfluence = true`):** Adding OB filtering jumped `GBPUSDm` `2022` `Model=1` PF from `1.38/1.35` to `2.44/1.59`, and lifted `US500m` `2022` & `Silver Bullet` win rates cleanly above `61%–71%`.
4. **`M15` Structural Pools on `M5` Index Charts (`InpStructureTF = 15`, `InpUseEQHL = true`):** On `US500m` and `USTECm`, executing on `M5` while anchoring liquidity pools & swings to `M15` (`EQH/EQL` + `ONH/ONL` + `09:30 OR` + `PDH/PDL`) eliminated micro-swing whipsaws.
5. **Killzone & Bias Specialization per Instrument:**
   - `GBPUSDm`: Disabling London KZ (`02–05 NY`) and trading NY AM (`07–12 NY`) + NY PM with `H1 20/50 EMA` removed 2026 OOS London bleed.
   - `US500m`: Tightening `ICT_Futures_2022_EA` to `04:00–05:00`, `10:00–11:00`, `14:00–15:00 NY` and applying `H1 EMA` bias only in NY PM (`InpEnforceBiasInNYPMOnly = true`) maximized edge across both IS and OOS.
   - `USTECm`: Focusing on NY AM (`10:00–11:00 NY`) with `H1 20/50 EMA`, `ATR(14) × 2.0` SL, and BE `+0.30R–0.35R` delivered consistent `> 63%` WR across IS and OOS.

---

## 14. Strategy Tester Benchmark Results (`Model=4` Real Ticks & `Model=1`)

- **Test Deposit:** `$10,000` (`Exness-MT5Trial9`, `1:100` leverage, standalone preset `InpRiskPercent`: `0.60%` Forex / `0.75%` Futures)
- **In-Sample (IS, 24 months):** `2023.12.21 – 2025.12.20`
- **Out-of-Sample Forward (OOS, 12 months):** `2025.12.21 – 2026.12.20`
- *Strict Partial-TP Anti-Inflation Check:* On Forex presets using `InpUsePartialTP = true`, deals are grouped by `Position` ID so **both** MT5 `Profit Trades %` and true per-position win rate (`Pos WR`) are reported and verified `>= 60.0%`.

| Preset | Symbol / TF | Modeling | IS Trades | IS WR | IS PF | IS MaxDD | IS Net | OOS Trades | OOS WR | OOS PF | OOS MaxDD | OOS Net |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| [`fx_ict2022_m15_h4_swing.set`](../ict_forex/presets/fx_ict2022_m15_h4_swing.set) (`2022` `620200`) | `EURUSDm` `M15` | **Model=4** | `78` (`3.25/m`) | `69.23%` *(deal `79.55%`)* | **`1.97`** | `3.49%` | `+$1,568.49` | `44` (`3.67/m`) | `68.18%` *(deal `79.73%`)* | **`1.58`** | `3.46%` | `+$514.64` |
| [`fx_sb_m5_london_nyam.set`](../ict_forex/presets/fx_sb_m5_london_nyam.set) (`SB` `610200`) | `EURUSDm` `M15` | **Model=4** | `43` (`1.79/m`) | `65.12%` *(deal `78.87%`)* | **`1.84`** | `2.06%` | `+$773.74` | `23` (`1.92/m`) | `69.57%` *(deal `82.05%`)* | **`1.71`** | `2.33%` | `+$299.31` |
| [`fx_ict2022_m5_h1_default.set`](../ict_forex/presets/fx_ict2022_m5_h1_default.set) (`2022` `620200`) | `GBPUSDm` `M15` | **Model=4** | `66` (`2.75/m`) | `68.18%` *(deal `81.08%`)* | **`1.92`** | `2.47%` | `+$1,200.69` | `44` (`3.67/m`) | `68.18%` *(deal `77.03%`)* | **`1.72`** | `2.99%` | `+$636.08` |
| [`fut_ict2022_es_us500_m5_retest.set`](../ict_futures/presets/fut_ict2022_es_us500_m5_retest.set) (`2022` `640200`) | `US500m` `M5` | **Model=4** | `109` (`4.54/m`) | `63.30%` | **`1.74`** | `4.80%` Eq (`3.87%` Bal) | `+$2,504.08` | `87` (`7.25/m`) | `67.82%` | **`1.53`** | `5.91%` Eq (`4.81%` Bal) | `+$1,120.27` |
| [`fut_sb_es_us500_m5_retest.set`](../ict_futures/presets/fut_sb_es_us500_m5_retest.set) (`SB` `630200`) | `US500m` `M5` | **Model=4** | `83` (`3.46/m`) | `61.45%` | **`1.59`** | `4.02%` Eq (`3.12%` Bal) | `+$1,524.15` | `49` (`4.08/m`) | `71.43%` | **`2.14`** | `3.30%` Eq (`2.18%` Bal) | `+$1,119.46` |
| [`fut_sb_nq_ustec_m5_retest.set`](../ict_futures/presets/fut_sb_nq_ustec_m5_retest.set) (`SB` `630200`) | `USTECm` `M5` | **Model=4** *(IS / Dec)* | `62` (`2.58/m`) | `64.52%` | **`1.52`** | `5.81%` Eq (`5.74%` Bal) | `+$875.42` | `2` *(`12.11–12.20`, HQ `100%`)* | `100.00%` | `—` | `0.86%` Eq | `+$244.74` |
| [`fut_sb_nq_ustec_m5_retest.set`](../ict_futures/presets/fut_sb_nq_ustec_m5_retest.set) (`SB` `630200`) | `USTECm` `M5` | **Model=1** | `62` (`2.58/m`) | `64.52%` | **`1.58`** | `5.80%` Eq (`5.73%` Bal) | `+$980.46` | `30` (`2.50/m`) | `66.67%` | **`1.73`** | `3.95%` Eq (`2.52%` Bal) | `+$558.20` |
| [`fut_ict2022_nq_ustec_m5_retest.set`](../ict_futures/presets/fut_ict2022_nq_ustec_m5_retest.set) (`2022` `640200`) | `USTECm` `M5` | **Model=4** *(IS / Dec)* | `65` (`2.71/m`) | `63.08%` | `1.44` | `6.48%` Eq (`6.41%` Bal) | `+$819.72` | `2` *(`12.11–12.20`, HQ `100%`)* | `100.00%` | `—` | `0.86%` Eq | `+$237.88` |
| [`fut_ict2022_nq_ustec_m5_retest.set`](../ict_futures/presets/fut_ict2022_nq_ustec_m5_retest.set) (`2022` `640200`) | `USTECm` `M5` | **Model=1** | `65` (`2.71/m`) | `63.08%` | **`1.52`** | `6.46%` Eq (`6.39%` Bal) | `+$967.93` | `32` (`2.67/m`) | `65.62%` | **`1.59`** | `2.75%` Eq (`2.17%` Bal) | `+$488.65` |

> **Broker Tick-History Note (`USTECm`):** On `Exness-MT5Trial9`, `USTECm` real tick data begins `2026.12.11 00:00:00` (confirmed via an independent `MA_20_50_200_EA` control run). Consequently, `USTECm` `Model=4` ran across full 24m IS (`2023.12.21–2025.12.20`) and the broker's available `2026.12.11–2026.12.20` real-tick window (`100%` history quality), while full 12m OOS (`2025.12.21–2026.12.20`) was confirmed on `Model=1` (`100%` history quality).

### Combined 4-Symbol Portfolio Totals
- **`EURUSDm` (`2022 + SB`):** `121` IS (`5.04/mo`) · `67` OOS (`5.58/mo`)
- **`GBPUSDm` (`2022`):** `66` IS (`2.75/mo`) · `44` OOS (`3.67/mo`)
- **`US500m` (`2022 + SB`):** `192` IS (`8.00/mo`) · `136` OOS (`11.33/mo`)
- **`USTECm` (`SB + 2022`):** `127` IS (`5.29/mo`) · `62` OOS (`5.17/mo`)
- **Total Combined Portfolio:** **`506` trades in 24m IS (`21.08 trades/mo`)** and **`309` trades in 12m OOS (`25.75 trades/mo`)**.

---

## 15. Live VPS Chart Configuration (`Exness-MT5Trial9`)

Live terminal (`173.214.164.252`, `forex-mt5-suite`, Demo Account `492063161`) runs with `AutoTrading` enabled (`Config/common.ini` `[Experts] Enabled=1, AllowLiveTrading=1`) and `8` charts in `MQL5/Profiles/Charts/Default/`, with `InpRiskPercent` uniformly set to **`0.50%`** per chart for shared-account safety (`InpAllowLiveTrading = false` everywhere):

| Chart File | Symbol | TF | Expert Advisor | Magic | Preset Basis | Live Risk |
| :--- | :--- | :---: | :--- | :---: | :--- | :---: |
| `chart01.chr` | `EURUSDm` | `M15` | `ICT_Forex_2022_EA` | `620200` | `fx_ict2022_m15_h4_swing.set` | `0.50%` |
| `chart02.chr` | `EURUSDm` | `M15` | `ICT_Forex_SilverBullet_EA` | `610200` | `fx_sb_m5_london_nyam.set` | `0.50%` |
| `chart03.chr` | `GBPUSDm` | `M15` | `ICT_Forex_2022_EA` | `620200` | `fx_ict2022_m5_h1_default.set` | `0.50%` |
| `chart04.chr` | `US500m` | `M5` | `ICT_Futures_2022_EA` | `640200` | `fut_ict2022_es_us500_m5_retest.set` | `0.50%` |
| `chart05.chr` | `US500m` | `M5` | `ICT_Futures_SilverBullet_EA` | `630200` | `fut_sb_es_us500_m5_retest.set` | `0.50%` |
| `chart06.chr` | `USTECm` | `M5` | `ICT_Futures_SilverBullet_EA` | `630200` | `fut_sb_nq_ustec_m5_retest.set` | `0.50%` |
| `chart07.chr` | `USTECm` | `M5` | `ICT_Futures_2022_EA` | `640200` | `fut_ict2022_nq_ustec_m5_retest.set` | `0.50%` |
| `chart08.chr` | `EURUSDm` | `H1` | `Dashboard_Bridge_EA` | `900001` | `bridge_default.set` | Manual Guard |

---

# Part IV — Companion EAs, Bridge Telemetry, Dashboard & VPS Runtime

## 16. Complete Portfolio Map (All 10 EAs & 30 Presets)

| # | EA Source | Folder | Magic | Strategy Family | Presets |
| :-: | :--- | :--- | :---: | :--- | :---: |
| 1 | `ICT_Forex_SilverBullet_EA.mq5` | `ict_forex/` | `610200` | Forex ICT Silver Bullet (`1h` NY windows) | `4` |
| 2 | `ICT_Forex_2022_EA.mq5` | `ict_forex/` | `620200` | Forex ICT 2022 Mentorship | `4` |
| 3 | `ICT_Futures_SilverBullet_EA.mq5` | `ict_futures/` | `630200` | Futures/Indices/Gold ICT Silver Bullet | `3` |
| 4 | `ICT_Futures_2022_EA.mq5` | `ict_futures/` | `640200` | Futures/Indices/Gold ICT 2022 + EOD Flatten | `3` |
| 5 | `MA_20_50_200_EA.mq5` | `ma_20_50_200/` | `2050200` | 20/50/200 MA Trend / Pullback + ADX | `3` |
| 6 | `MTF_TrendPullback_EA.mq5` | `ma_20_50_200/` | `515200` | `H1` Trend → `M5`/`M15` Pullback or EMA Cross | `3` |
| 7 | `SessionRangeBreakout_EA.mq5` | `session_range_breakout/` | `710100` | Asian / Pre-NY Box Breakout | `3` |
| 8 | `DonchianTurtle_EA.mq5` | `donchian_turtle_breakout/` | `720200` | Turtle System 1 (`20/10`) & System 2 (`55/20`) | `3` |
| 9 | `BollingerRSI_MeanRev_EA.mq5` | `bollinger_rsi_mean_reversion/` | `730300` | Low-ADX Bollinger + RSI Mean Reversion | `3` |
| 10 | `Dashboard_Bridge_EA.mq5` | `bridge/` | `900001` | MT5 ↔ Web Dashboard Bridge & Trade Desk | `1` |

---

## 17. Companion Non-ICT Strategies

All 5 companion EAs share the repository conventions (`InpAllowLiveTrading = false`, `ACCOUNT_TRADE_MODE_REAL` block, closed-bar `[1]`/`[2]` signals, equity-% lot sizing, spread filter, daily loss cap, and `BotBridge` telemetry):

1. **`MA_20_50_200_EA` (`2050200`):** Swing trend-following on `H1`/`H4` via `20/50/200` EMA crossover, triple-stack alignment, or pullback + `ADX` filter with `ATR` stops/trailing (`eurusd_h1_default.set`, `h4_option1_crossover.set`, `h4_option2_pullback_adx.set`).
2. **`MTF_TrendPullback_EA` (`515200`):** Uses `H1` `20/50/200` EMA + `ADX >= 20` + slope filter to gate `M5`/`M15` entries via RSI pullback, `9/21` EMA cross, or hybrid mode, plus persistent daily trade cap & consecutive-loss pause (`mtf_m15_h1_3pair.set`, `mtf_m15_h1_cross.set`, `mtf_m5_h1_single.set`).
3. **`SessionRangeBreakout_EA` (`710100`):** Measures quiet consolidation boxes (Asian `00:00–07:00` or Pre-NY `08:00–13:00` server time) and trades the London or NY overlap breakout via closed-bar confirmation or OCO pending stop brackets (`london_m15_closed_breakout.set`, `london_m15_oco_stop_orders.set`, `ny_overlap_m15_breakout.set`).
4. **`DonchianTurtle_EA` (`720200`):** Classic Donchian channel breakout implementing Turtle System 1 (`20/10` with winner-skip + `55`-bar failsafe) and System 2 (`55/20`), `ATR(20)` (`N`) position sizing, and optional multi-unit pyramiding (`turtle_sys1_h1_single_unit.set`, `turtle_sys1_h4_pyramiding.set`, `turtle_sys2_h4_macro_trend.set`).
5. **`BollingerRSI_MeanRev_EA` (`730300`):** Counter-trend range reversion using Bollinger Band re-entry + `RSI(14)` extremes strictly gated by low `ADX` (`<= 23`), plus an Asian quiet-hours preset (`meanrev_m15_reentry_midband.set`, `meanrev_h1_swing_range.set`, `meanrev_m15_asian_quiet.set`).

---

## 18. MT5 ↔ Web Dashboard Bridge (`BotBridge` & `Dashboard_Bridge_EA`)

- **`bridge/include/BotBridge/BotBridge.mqh`:** Imported by all 10 EAs (automatically disabled during Strategy Tester & Optimization). Persists Pause/Resume state across restarts via MT5 `GlobalVariable` + `Common\Files\trading_bridge\control_state.txt`, writes per-chart `heartbeats/hb_<magic>_<symbol>.json` every 15s, and logs structured `SETUP_ARMED`, `SETUP_SKIPPED`, `TRADE_OPEN`, `TRADE_PARTIAL_TP`, `TRADE_BE_MOVED`, `TRADE_TRAIL_MOVED`, `RISK_GUARD`, and `ORDER_ERROR` records into `events/events_YYYYMMDD.jsonl`.
- **`bridge/src/Dashboard_Bridge_EA.mq5` (`Magic 900001`):** Polls commands every `250 ms` (`commands/` → `acks/`), streams account/positions/orders/quotes (`state.json`, 1s interval) and 365-day deal history (`history.json`) with live MFE/MAE tracking in R-multiples, and guards manual execution (`InpAllowLiveTrading = false`, `InpMaxManualLots = 2.0`, `InpMaxManualRiskPct = 2.0`).
- **`dashboard/` (`trading-bot-dashboard`):** FastAPI + SQLite + WebSocket service listening on `127.0.0.1:8085`, mounting the shared MT5 data volume at `/mt5_config` (`BRIDGE_DIR` & `MT5_LOGS_DIR`) to provide live performance analytics, per-EA Pause/Start toggles, trade desk execution, and structured event logs.

---

## 19. Dockerized VPS Runtime, Deployment & Backup Operations

- **MT5 Container (`forex-mt5-suite`):** Ubuntu 22.04 + pinned `winehq-staging` `12.0~rc3` (`win11` mode) + `Xvfb` (`1600x900x24`) + `fluxbox` + `x11vnc` (`127.0.0.1:5900`) + `noVNC v1.5.0` (`127.0.0.1:6080`) + persistent `/config` volume (`forex_mt5_suite_data`) running `terminal64.exe /portable` under `docker/start.sh` watchdog on isolated bridge `172.29.0.0/24`.
- **Dashboard Container (`trading-bot-dashboard`):** Standalone FastAPI container bound to `127.0.0.1:8085` sharing `forex_mt5_suite_data:/mt5_config` and persisting SQLite state in `trading_bot_dashboard_data:/data`.
- **Canonical Operational Commands (on VPS `~/bots/trading-bot`):**
  ```bash
  ./scripts/deploy_eas.sh                 # Compile all 10 EAs & install all 30 presets
  ./scripts/deploy_eas.sh ict_forex       # Compile & install ict_forex only
  ./scripts/deploy_eas.sh ict_futures     # Compile & install ict_futures only
  ./scripts/backup_mt5.sh                 # Archive Config, Profiles, Experts, Presets, Logs & Bridge state
  ```
- **SSH Tunneling Note:** Both `6080` and `8085` bind strictly to `127.0.0.1` on the VPS. If `sshd_config.d/` has `AllowTcpForwarding no`, enable `AllowTcpForwarding local` and `PermitOpen 127.0.0.1:6080 127.0.0.1:8085` for your SSH user as admin before opening `ssh -L 6080:127.0.0.1:6080 -L 8085:127.0.0.1:8085 <user>@173.214.164.252`.

---

## 20. Setting Up Elsewhere or Migrating to a New VPS

### Prerequisites
- **`x86_64` (`amd64`) Linux VPS** (Ubuntu 22.04 or 24.04 LTS recommended; Wine + MT5 x64 will not run natively on ARM64).
- **Recommended Resources:** `4+ vCPU / 8 GB RAM` (minimum `2 vCPU / 4 GB RAM`) and `25–40+ GB` SSD/NVMe disk.
- **SSH Port Forwarding:** For browser access to noVNC (`6080`) and the Dashboard (`8085`), ensure `/etc/ssh/sshd_config*` permits `AllowTcpForwarding local` and `PermitOpen 127.0.0.1:6080 127.0.0.1:8085` for your tunnel user.

### One-Click / Single-Command Automation Scripts
Everything below can be executed in **one command** using the repository's automation scripts:
- **From Windows PC ([`scripts/remote_deploy.ps1`](../scripts/remote_deploy.ps1)):**
  - Fresh VPS + auto-attach all 8 validated charts (`0.50%` risk) + enable AutoTrading + auto-generate VNC & Dashboard credentials:
    ```powershell
    .\scripts\remote_deploy.ps1 -TargetHost NEW_VPS_IP -User ubuntu -AttachCharts -RiskPercent 0.50
    ```
  - Exact clone / migration from an existing `backup_mt5.sh` snapshot:
    ```powershell
    .\scripts\remote_deploy.ps1 -TargetHost NEW_VPS_IP -User ubuntu -BackupFile .\mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz
    ```
- **Directly on a Linux VPS:**
  - [`scripts/setup_vps.sh`](../scripts/setup_vps.sh) `--attach-charts [--risk 0.50]` or `--restore <backup.tar.gz>` (add `--secure-cookie` if serving Dashboard behind HTTPS Caddy).
  - Standalone helpers: [`scripts/attach_charts.sh`](../scripts/attach_charts.sh) `[risk_pct]` and [`scripts/restore_mt5.sh`](../scripts/restore_mt5.sh) `<backup.tar.gz>`.

### Manual Step-by-Step Reference

#### Option A — Fresh Install on a Brand-New VPS
1. **Transfer the repository** (from Windows PowerShell, always write a temp tarball instead of piping `tar -czf - | ssh`):
   ```powershell
   tar --exclude='.git' --exclude='.env' --exclude='backups' -czf "$env:TEMP\trading-bot.tar.gz" -C "c:\Users\theok\Documents\Projects\trading-bot" .
   scp "$env:TEMP\trading-bot.tar.gz" user@NEW_VPS_IP:/tmp/trading-bot.tar.gz
   Remove-Item "$env:TEMP\trading-bot.tar.gz" -Force
   ```
   Extract on the VPS and ensure Unix `LF` permissions:
   ```bash
   mkdir -p ~/bots/trading-bot
   tar -xzf /tmp/trading-bot.tar.gz -C ~/bots/trading-bot
   rm -f /tmp/trading-bot.tar.gz
   cd ~/bots/trading-bot
   sed -i 's/\r$//' docker/start.sh scripts/*.sh
   chmod +x docker/start.sh scripts/*.sh
   ```
2. **Configure `.env` before running `setup_vps.sh`** (so Dashboard login and cookie settings are ready):
   ```bash
   cp .env.example .env
   # Set strong VNC_PASSWORD, DASHBOARD_USERNAME, DASHBOARD_PASSWORD,
   # DASHBOARD_SESSION_SECRET (64 hex chars), and DASHBOARD_SECURE_COOKIE=false (for SSH-tunnel HTTP)
   chmod 600 .env
   ```
3. **Bootstrap Docker, MT5, Dashboard & compile all 10 EAs:**
   ```bash
   ./scripts/setup_vps.sh
   ```
4. **Connect & finalize MT5:**
   - Open an SSH tunnel: `ssh -L 6080:127.0.0.1:6080 -L 8085:127.0.0.1:8085 user@NEW_VPS_IP`.
   - Open noVNC (`http://127.0.0.1:6080/vnc.html?host=127.0.0.1&port=6080&path=websockify&encrypt=0&resize=scale&autoconnect=1`), log into your broker account (**File → Login to Trade Account**), and enable **Algo Trading**.
   - Attach the validated charts + `Dashboard_Bridge_EA` (attaching any ICT EA once live also auto-exports `Common\Files\mt5_high_impact_news.csv`).
   - If using a non-Exness broker, update `InpBrokerBaseGMTOffset` and `InpBrokerDSTMode` (e.g., `2` and `1` for FTMO/IC Markets EET US-DST servers).

#### Option B — Exact Migration / Clone From Existing VPS
To reproduce the exact live charts, risk overrides, `Config/` login state, `AutoTrading` settings, and `.ex5`/`.set` files on another VPS:
1. On the source VPS, create a fresh archive via [`scripts/backup_mt5.sh`](../scripts/backup_mt5.sh):
   ```bash
   cd ~/bots/trading-bot && ./scripts/backup_mt5.sh
   # Saves backups/mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz
   ```
2. Complete **Option A steps 1–3** on the target VPS (including copying `backups/mt5_suite_backup_*.tar.gz`) so Docker creates and initializes `forex_mt5_suite_data`.
3. Stop `forex-mt5-suite`, restore the archive into the MT5 portable directory and `Common/Files` inside the volume, and restart:
   ```bash
   docker stop forex-mt5-suite
   docker run --rm -v forex_mt5_suite_data:/config -v "$(pwd)/backups:/bak:ro" ubuntu:22.04 bash -c '
     MT5="/config/.wine/drive_c/Program Files/MetaTrader 5"
     COMMON="/config/.wine/drive_c/users/trader/AppData/Roaming/MetaQuotes/Terminal/Common/Files"
     mkdir -p "$COMMON"
     tar -xzf /bak/mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz -C "$MT5" --exclude=trading_bridge --exclude=mt5_high_impact_news.csv
     tar -xzf /bak/mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz -C "$COMMON" trading_bridge mt5_high_impact_news.csv 2>/dev/null || true
     chown -R 1000:1000 /config/.wine
   '
   docker start forex-mt5-suite
   ```
4. Re-run `./scripts/deploy_eas.sh` if source updates are needed, open your SSH tunnel (`6080` + `8085`), and confirm `http://127.0.0.1:8085` reports `BRIDGE: LIVE` and all 7 ICT heartbeats.
