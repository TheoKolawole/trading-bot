# Trading Bot Go-To Reference Guide (EAs & `.set` Inputs)

Your personal, plain-English handbook for every **Expert Advisor (EA)** and **`.set` preset** in this repository — prioritizing **ICT Silver Bullet** and **ICT 2022 Mentorship** (`v1.22`, Forex + Futures/Indices/Gold), followed by your 5 companion non-ICT EAs.

> For deep technical formulas, exact ICT algorithms, and full `Model=4` Real-Tick IS/OOS performance tables, see [`SYSTEM_DOCUMENTATION.md`](./SYSTEM_DOCUMENTATION.md).

---

## 1. Quick Start Rules (Read This First)

### A. Lowercase vs. Capitalized `.set` Files in MT5
When you click **Inputs → Right-Click → Load** in MT5 Strategy Tester, you will see two kinds of `.set` files:

- **Lowercase `2–3 KB` files (`fx_*`, `fut_*`, `london_*`, `turtle_*`, `meanrev_*`, `mtf_*`, `h4_*`, `eurusd_*`) → LOAD THESE.** These are your curated strategy presets.
- **Capitalized `4–9 KB` files (`ICT_Forex_SilverBullet_EA.set`, `ICT_Futures_2022_EA.set`, etc.) → IGNORE THESE.** MT5 automatically saves/overwrites those files every time you click **Start** to remember your last test settings.

### B. Strategy Tester Checklist
1. Press **`Ctrl + R`** in MT5 to open Strategy Tester → choose **Single**.
2. Select the EA (`.ex5`), Symbol (e.g., `EURUSDm`), and Timeframe (`M15` for `ict_forex` validated setups, `M5` for `ict_futures`).
3. **Modeling:**
   - Use **`1 minute OHLC`** when screening new pairs/presets (fast & saves VPS disk space).
   - Use **`Every tick based on real ticks`** for final verification on your top candidates *(note: on Exness Demo `Exness-MT5Trial9`, real ticks start `2026.01.01`; earlier years use synthetic ticks)*.
4. **Date & Forward:** Set `2–3 years` and **Forward = `1/3`** so the final year is strictly out-of-sample.
5. **Inputs tab:** Right-click → **Load** → choose a lowercase `.set` preset.
6. **One-time News Filter cache (required once per 24h for news-filtered backtests):** Drag any `ICT_Forex_*` or `ICT_Futures_*` EA onto **one live Demo chart** for ~5 seconds so it exports MT5's calendar history to `Common\Files\mt5_high_impact_news.csv`. Check the **Experts** tab for `[NEWS CACHE] Exported ...`.

### C. Deploying After Edits on VPS
```bash
cd /opt/trading-bot
./scripts/deploy_eas.sh                # Compile all 10 EAs & install all 30 presets
./scripts/deploy_eas.sh ict_forex      # Forex ICT only
./scripts/deploy_eas.sh ict_futures    # Futures ICT only
```
Then in MT5 **Navigator**: right-click **Expert Advisors → Refresh**.

### D. Connecting the Web Command Center Dashboard
To stream live performance, pause/start any EA, track MFE/MAE excursions, and execute manual trades from your phone or browser:
1. Open **any 1 extra chart** in MT5 (e.g., `EURUSDm H1`).
2. Drag **`Dashboard_Bridge_EA`** onto that chart, load **`bridge_default.set`**, check **Allow Algo Trading** on the Common tab, and click **OK**.
3. Keep `Dashboard_Bridge_EA` running on that 1 chart (do not switch its EA) — the dashboard will switch from `BRIDGE: OFFLINE` to **`BRIDGE: LIVE`** within 2 seconds and automatically sync all historical trades, open positions, and live EA heartbeats.

---

## 2. Master Portfolio Map (All 9 EAs + Dashboard Bridge, Zero Magic Collisions)

Every EA uses a unique `InpMagicNumber` so you can safely run multiple EAs on the same account without them interfering with each other's trades.

| Priority | EA File | Folder | Magic | Market & Style | Best TF | Preset Prefix |
| :---: | :--- | :--- | :---: | :--- | :---: | :--- |
| **1** | **`ICT_Forex_SilverBullet_EA.mq5`** | `ict_forex/` | `610200` | Forex ICT 1-hour NY Silver Bullet windows | `M15`, `M5` | `fx_sb_*.set` (4) |
| **1** | **`ICT_Forex_2022_EA.mq5`** | `ict_forex/` | `620200` | Forex ICT 2022 Sweep → MSS → P/D FVG | `M5`, `M15` | `fx_ict2022_*.set` (4) |
| **1** | **`ICT_Futures_SilverBullet_EA.mq5`** | `ict_futures/` | `630200` | Indices/Gold/Futures ICT Silver Bullet | `M5`, `M15` | `fut_sb_*.set` (3) |
| **1** | **`ICT_Futures_2022_EA.mq5`** | `ict_futures/` | `640200` | Indices/Gold/Futures ICT 2022 + EOD Flatten | `M5`, `M15` | `fut_ict2022_*.set` (3) |
| 2 | `MTF_TrendPullback_EA.mq5` | `ma_20_50_200/` | `515200` | `H1` 20/50/200 trend → `M15`/`M5` entry | `M15`, `M5` | `mtf_*.set` (3) |
| 2 | `MA_20_50_200_EA.mq5` | `ma_20_50_200/` | `2050200` | Single-TF 20/50/200 crossover / pullback | `H4`, `H1` | `eurusd_*`, `h4_*.set` (3) |
| 2 | `SessionRangeBreakout_EA.mq5` | `session_range_breakout/` | `710100` | Asian/Pre-NY box → London/NY breakout | `M15` | `london_*`, `ny_*.set` (3) |
| 2 | `DonchianTurtle_EA.mq5` | `donchian_turtle_breakout/` | `720200` | Turtle 20/10 & 55/20 channel breakout | `H1`, `H4` | `turtle_*.set` (3) |
| 2 | `BollingerRSI_MeanRev_EA.mq5` | `bollinger_rsi_mean_reversion/` | `730300` | Low-ADX Bollinger + RSI range reversion | `M15`, `H1` | `meanrev_*.set` (3) |
| **★** | **`Dashboard_Bridge_EA.mq5`** | `bridge/` | `900001` | Web Dashboard live bridge, MFE/MAE & manual execution | Any 1 chart | `bridge_default.set` (1) |

---

## 3. Priority Deep Dive: ICT Silver Bullet EAs

- **Forex EA:** `ict_forex/src/ICT_Forex_SilverBullet_EA.mq5` (`Magic 610200`)
- **Futures / Index / Gold CFD EA:** `ict_futures/src/ICT_Futures_SilverBullet_EA.mq5` (`Magic 630200`)

### How the Bot Thinks (Step by Step)
1. **Window Check (New York Time, Auto US DST):** Only looks for new setups inside enabled 1-hour Silver Bullet windows:
   - **London Open SB:** `03:00 – 04:00 NY`
   - **NY AM SB:** `10:00 – 11:00 NY`
   - **NY PM SB:** `14:00 – 15:00 NY`
   - Max `1` filled trade per window.
2. **News & Risk Gate:** Blocks new setups during High-Impact Economic Calendar blackouts (`30m before / 15m after` by default), excessive spread, daily loss cap, or consecutive-loss pause.
3. **Liquidity Sweep:** Checks if price recently swept a tracked pool (`PDH/PDL`, `Asian H/L`, `London H/L`, confirmed swings; Futures adds `Overnight Globex H/L`, `09:30–10:00 Opening Range H/L`, `NY AM & Lunch H/L`).
4. **Displacement + MSS + FVG (Closed Bars Only):** Requires a strong impulsive 3-candle Fair Value Gap (`Body >= InpMinDispBodyATR × ATR`) breaking the opposing confirmed fractal swing (`MSS`).
5. **Entry Execution:**
   - **Retest-Close (`InpEntryStyle = 1`, Proven Best):** Arms the FVG zone and waits for a **closed candle** to wick/dip into the FVG and close back in the trade direction → enters at market.
   - **Limit Order (`InpEntryStyle = 0`):** Places a pending `BUY_LIMIT` / `SELL_LIMIT` at the FVG edge/25%/50%. Automatically cancels if price runs away (`InpInvalidatePreFillRR`) before filling, breaches SL, or the window + grace period ends.
6. **SL, TP & Exit:** Places SL beyond the **Sweep Extreme** (or FVG Candle 1) + ATR buffer, validates minimum target (`10` pips Forex / `15` handles NQ / `5` handles ES & Gold), and manages Partial TP / Break-Even / Trail if enabled. Futures also force-flattens before CME close (`16:45 NY`).

### Forex Silver Bullet Presets (`ict_forex/presets/fx_sb_*.set`)

| Preset File | Windows | Entry Style | SL / TP & Management | Bias & Extras | When to Use |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`fx_sb_m5_london_nyam.set`** | London + NY AM + NY PM (`45m` Grace) | **Limit Order** (`0`, `25%` FVG) | Sweep Extreme SL (`MinSL 13p / 1.8× ATR`), `2.0R` TP, **Partial `60%@0.80R` + BE `0.90R/+0.10R`** | **`H4 20/50` EMA Bias** | **`Model=4` Real-Tick Verified (`EURUSDm M15`)**: `PF 1.84 IS / 1.71 OOS`, `Pos WR 65.1% / 69.6%`, `DD <= 2.3%` |
| **`fx_sb_m5_eurusd_london_nyam_retest.set`** | London + NY AM *(NY PM off)* | **Retest-Close** (`1`) | Sweep SL (`0`), Fixed `2.2R` TP, no BE/Partial | Neutral bias | `M5` Retest-Close alternative |
| **`fx_sb_m5_retest_confirm.set`** | London + NY AM + **NY PM** | **Retest-Close** (`1`) | Sweep SL (`0`), Fixed `2.2R` TP, max `3`/day | Neutral bias | Higher-frequency Retest-Close across all 3 windows |
| **`fx_sb_m5_nyam_strict_liq.set`** | **NY AM only** | **Limit Order** (`0`, 25% into FVG) | FVG Candle-1 SL (`1`), **Opposing Liquidity TP (`2.5R`)** | **`H1` EMA Bias** + Premium/Discount + Partial TP + BE | Ultra-selective single-window NY AM liquidity model |

### Futures / Index / Gold Silver Bullet Presets (`ict_futures/presets/fut_sb_*.set`)

| Preset File | Target Instrument | Windows | Entry / Bias / Structure | SL / TP & Management | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`fut_sb_nq_ustec_m5_retest.set`** | Nasdaq-100 (`USTECm`, `NQ`, `MNQ`) | NY AM (`10–11 NY`) | Limit Edge (`0`), `H1` EMA Bias, `M15` Swings + `EQH/EQL` | `2.0× ATR` SL (`Min 8h / 0.65 ATR`), `1.65R` TP, BE `0.85R/+0.30R` | **`Model=4` IS & `Model=1` OOS Verified**: `WR 64.5% / 66.7%`, `PF 1.52–1.58 / 1.73`, EOD flatten `16:45 NY` |
| **`fut_sb_es_us500_m5_retest.set`** | S&P 500 (`US500m`, `ES`, `MES`) | NY AM + NY PM | Limit Edge (`0`), `H1` EMA in **NY PM only**, `M15` Swings + `EQH/EQL` + **`OB=true`** | `2.0× ATR` SL (`Min 2h / 0.65 ATR`), `1.75R` TP, BE `0.75R/+0.20R` | **`Model=4` Real-Tick Verified**: `PF 1.59 IS / 2.14 OOS`, `WR 61.5% / 71.4%`, `DD <= 4.0%` |
| **`fut_sb_gold_xau_m5_retest.set`** | Gold (`XAUUSDm`, `GC`, `MGC`) | **London + NY AM** | Retest-Close (`1`), Neutral bias | `3` handles / `4.5× ATR`, `2.2R` TP | Tailored to London/NY Gold liquidity hours |

---

## 4. Priority Deep Dive: ICT 2022 Mentorship EAs

- **Forex EA:** `ict_forex/src/ICT_Forex_2022_EA.mq5` (`Magic 620200`)
- **Futures / Index / Gold CFD EA:** `ict_futures/src/ICT_Futures_2022_EA.mq5` (`Magic 640200`)

### How It Differs From Silver Bullet
1. **Wider Trading Hours (Killzones instead of 1-hour windows):**
   - **Forex Killzones:** London `02:00–05:00 NY`, NY AM `07:00–11:00 NY`, optional NY PM `13:30–16:00 NY`.
   - **Futures Killzones:** NY AM `09:35–12:00 NY` *(skips the `09:30` opening-bell whip)*, strictly skips **NY Lunch (`12:00–13:30 NY`)**, NY PM `13:30–15:45 NY` *(London `02:00–05:00 NY` used for Gold)*.
2. **Mandatory Liquidity Sweep + Dealing Range:** Tracks `PWH/PWL` in addition to daily/session pools, and enforces **Discount (`<= 50%`) for Buys** / **Premium (`>= 50%`) for Sells** (plus optional strict **OTE `0.618–0.786`** Fibonacci retracement).
3. **Opposing Liquidity Targeting:** Aims for the nearest opposing liquidity pool within `[MinLiquidityRR, MaxLiquidityRR]` (`2.0R–4.0R`), falling back to `InpDefaultRR` (`2.5R`), with optional **Partial TP (`50%` at `1.5R`) + Break-Even**.

### Forex ICT 2022 Presets (`ict_forex/presets/fx_ict2022_*.set`)

| Preset File | TF & Killzones | Entry Style | Bias & Confluence | Target & Management | When to Use |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`fx_ict2022_m15_h4_swing.set`** | **`M15`** (Lon + NY AM + NY PM) | **Limit Order** (`0`, `25%` FVG) | **`H4 20/50` EMA** (`1`) | `1.85R` TP, **Partial `60%@0.80R` + BE `0.90R/+0.15R`** | **`EURUSDm M15` `Model=4` Real-Tick Champion**: `PF 1.97 IS / 1.58 OOS`, `Pos WR 69.2% / 68.2%`, `DD <= 3.5%` |
| **`fx_ict2022_m5_h1_default.set`** | **`M15`** (NY AM `07–12` + NY PM) | **Limit Order** (`0`, `25%` FVG) | **`H1 20/50` EMA** + **`OB=true`** | `1.95R` TP, **Partial `65%@0.75R` + BE `0.85R/+0.15R`** | **`GBPUSDm M15` `Model=4` Real-Tick Champion**: `PF 1.92 IS / 1.72 OOS`, `Pos WR 68.2% / 68.2%`, `DD <= 3.0%` |
| **`fx_ict2022_m5_h1_retest.set`** | `M5` (London + NY AM) | **Retest-Close** (`1`) | **`H1` EMA** (`1`) | Opposing Liquidity (`2.5R`), Partial TP + BE at `1.5R` | `M5` Retest-Close alternative |
| **`fx_ict2022_m5_neutral_kz.set`** | `M5` (London + NY AM) | **Limit Order** (`0`, `50%` CE) | **Neutral** (`0`) | Fixed `2.5R` TP, **no Partial/BE** | Pure counter-trend sweep reversals in both directions |

### Futures / Index / Gold ICT 2022 Presets (`ict_futures/presets/fut_ict2022_*.set`)

| Preset File | Target Instrument | Killzones | Entry / Bias / Structure | SL Cap (`ATR`) / Target & Management |
| :--- | :--- | :--- | :--- | :--- |
| **`fut_ict2022_es_us500_m5_retest.set`** | S&P 500 (`US500m`, `ES`, `MES`) | Lon (`04–05`), NYAM (`10–11`), NYPM (`14–15`) | Limit Edge (`0`), `H1` EMA in **NY PM only**, `M15` Swings + `EQH/EQL` + **`OB=true`** | `2.0× ATR` SL (`Min 2h / 0.65 ATR`), `1.75R` TP + BE `0.75R/+0.20R` (**`Model=4` Real-Tick Verified**: `PF 1.74 / 1.53`, `WR 63.3% / 67.8%`) |
| **`fut_ict2022_nq_ustec_m5_retest.set`** | Nasdaq-100 (`USTECm`, `NQ`, `MNQ`) | NY AM (`10:00–11:00 NY`) | Limit Edge (`0`), `H1` EMA, `M15` Swings + `EQH/EQL` | `2.0× ATR` SL (`Min 8h / 0.65 ATR`), `1.90R` TP + BE `0.85R/+0.35R` + ATR Trail (**`Model=1` Verified**: `PF 1.52 / 1.59`, `WR 63.1% / 65.6%`) |
| **`fut_ict2022_gold_xau_m5_retest.set`** | Gold (`XAUUSDm`, `GC`, `MGC`) | **London (`02:00–05:00`) + NY AM (`08:00–11:30`)** | Retest-Close (`1`) + `H1` EMA | Min `3`h / `4.5× ATR`, Opposing Liq (`2.5R`) + Partial/BE |

---

## 5. Complete ICT `.set` Input Dictionary (Every Parameter Explained)

> **Reading Numeric Codes in `.set` Files:** MT5 stores dropdown menus as numbers (`0`, `1`, `2`, ...) and timeframes as MT5 integers (`PERIOD_M5 = 5`, `PERIOD_M15 = 15`, `PERIOD_H1 = 16385`, `PERIOD_H4 = 16388`). Everything is decoded below.

### Group A — Broker Timezone → New York Time (Auto US DST)

| Input | Meaning | Values / Broker Guide |
| :--- | :--- | :--- |
| `InpUnitMode` *(Futures only)* | Price unit for Min/Max SL, FVG & spread | `0` = **Handles (`1.00` pt)** *(default)*, `1` = **Ticks** (`TickSize`) |
| `InpBrokerBaseGMTOffset` | Broker's **winter** GMT offset | **Exness = `0`**, IC Markets / Pepperstone / FTMO = `2`, US Eastern = `-5`, CME Central = `-6` |
| `InpBrokerDSTMode` | Does your broker server clock shift for DST? | `0` = **NONE** *(Exness — stays GMT+0 all year)*, `1` = **US DST** *(FTMO/IC Markets/US brokers)*, `2` = **EU DST** |

### Group B — Sessions, Silver Bullet Windows, Killzones & EOD Flatten

| Input | Applies To | Plain-English Meaning |
| :--- | :--- | :--- |
| `InpTradeLondonSB` / `InpTradeNYAMSB` / `InpTradeNYPMSB` | Silver Bullet | Turn on/off the 1-hour windows: London (`03–04 NY`), NY AM (`10–11 NY`), NY PM (`14–15 NY`). |
| `InpWindowGraceMinutes` | Silver Bullet | Extra minutes after London/NY AM window close (`20`) for fill; NY PM (`14–15 NY`) enforces a hard `15:00 NY` cutoff. |
| `InpCancelPendingAfterWin` | Silver Bullet | If `true`, cancels unfilled limits once window + grace expires. |
| `InpMaxTradesPerWindow` | Silver Bullet | Max filled trades per 1-hour SB window (`1` = true Silver Bullet rule). |
| `InpAvoidFridayNYPM` | Silver Bullet | Skips Friday `14:00–15:00 NY` pre-weekend chop. |
| `InpUseKillzones` / `InpUseICTMacroFilter` | ICT 2022 | Restricts new setups to active Killzones and optional ICT Macro windows (`09:35–10:30`, `15:00–15:45 NY`, etc.). |
| `InpTradeLondonKZ` / `InpTradeNYAMKZ` / `InpTradeNYPMKZ` | ICT 2022 | Toggle London, NY AM, and NY PM Killzones. |
| `InpLondonStartHourNY` / `InpLondonEndHourNY` *(Forex)* | Forex ICT 2022 | Killzone start/end hours in NY time (`2`–`5`, `7`–`11`). |
| `Inp*StartMinNY` / `Inp*EndMinNY` *(Futures)* | Futures ICT 2022 | Minute-of-day in NY time (`120`=`02:00`, `300`=`05:00`, `575`=`09:35`, `720`=`12:00`, `810`=`13:30`, `945`=`15:45`). |
| `InpSkipNYLunch` | Futures ICT 2022 | Blocks new entries during choppy `12:00–13:30 NY` lunch hour. |
| `InpCancelOutsideKZ` | ICT 2022 | Cancel unfilled pending orders if Killzone ends before fill. |
| `InpAvoidFridayLate` / `InpFridayCutoffHourNY` | ICT 2022 | Blocks new entries after Friday cutoff (`12` = Noon NY). |
| `InpFlattenBeforeEOD` / `InpFlattenHourNY` / `InpFlattenMinNY` | Futures EAs | Force-closes all positions & cancels orders before CME daily close (default `16:45 NY`). |
| `InpNoEntryMinsBeforeFlat` | Futures EAs | Blocks opening new trades within `60–90` minutes of EOD flatten so positions aren't chopped at close. |

### Group C — Liquidity Pools, Sweeps, Displacement, MSS & FVG

| Input | Plain-English Meaning | Tuning Effect |
| :--- | :--- | :--- |
| `InpRequireLiquiditySweep` | Require price to raid a liquidity high/low before taking an FVG. | `false` = more trades, lower quality. |
| `InpSweepLookbackBars` | How many closed bars back to search for a recent sweep (`18–24`). | Higher = allows older sweeps. |
| `InpMinSweepPips` / `InpMinSweepUnits` | Minimum wick pierce beyond the liquidity level to count as a sweep. | Higher = filters tiny 1-tick pokes. |
| `InpSweepRequireReclaim` | Require the sweep bar (or latest bar) to close back inside the level. | `true` = stricter fakeout confirmation. |
| `InpUsePDHL` / `InpUsePWHL` | Track True `17:00-NY` Previous Trading Day High/Low (immune to GMT+0 Sunday mini-bars) & Previous Week High/Low. | Major institutional liquidity magnets. |
| `InpUseAsianHL` / `InpUseLondonHL` | Track same-NY-day completed Asian (`20–00 NY`) and London (`02–05 NY`) session extremes. | Core Forex intraday liquidity pools. |
| `InpUseOvernightHL` / `InpUseOpeningRangeHL` / `InpUseNYAMAndLunchHL` | *(Futures)* Track same-NY-day Globex Overnight (`18:00–09:30 NY`), `09:30–10:00` Opening Range, and NY AM/Lunch extremes. | Core CME equity index liquidity pools. |
| `InpStructureTF` / `InpUseEQHL` / `InpEQHLToleranceATR` | Collect structural swings & **Relative Equal Highs/Lows (`EQH`/`EQL`)** (`0` = current chart TF recommended on `M5`; set `15` for stricter `M15` swing filtering). | Captures retail double-top/bottom stop clusters (`EQH`/`EQL`) as magnets/targets without choking `M5` trade flow. |
| `InpSMTMode` / `InpSMTSymbol` | Cross-pair **Smart Money Technique (`SMT`)** divergence (`EURUSDm`<->`GBPUSDm`, `USTECm`<->`US500m`): `0`=Off, `1`=Live Tag, `2`=Strict Filter. | Premier institutional accumulation/distribution confirmation. |
| `InpUseSwingLiquidity` / `InpSwingLookbackBars` / `InpSwingLeft` / `InpSwingRight` | Track confirmed fractal swing highs/lows (`Left=2, Right=2` = non-repainting 5-bar fractal). | Smaller Left/Right = more swings detected. |
| `InpRequireMSS` / `InpMSSMaxLookbackBars` | Require a closed candle break of the opposing confirmed swing (`MSS`). | Core ICT structure shift check. |
| `InpMinDispBodyATR` | Minimum middle-candle body size as a multiple of `ATR(14)` (`0.75–0.90`). | Lower (`0.60`) = more trades; higher = only explosive moves. |
| `InpMinDispBodyRatio` | Minimum body-to-total-range ratio (`0.45–0.50`, filters dojis/wicks). | Higher = cleaner full-body displacement candles. |
| `InpMinFVGATR` / `InpMinFVGPips` *(or `Units`)* | Minimum Fair Value Gap size (both ATR multiple AND absolute floor). | Lower = accepts smaller FVGs (more trades). |
| `InpRequireOBConfluence` | Require the FVG origin candle (`c+2` or overlapping `c+3`) to be an opposing-close **Order Block**. | `true` lifts selectivity & win rate (`GBPUSDm`, `US500m`). |
| `InpRequirePremiumDisc` | Require entry in **Discount (`<=50%`)** for Buys and **Premium (`>=50%`)** for Sells. | Core ICT 2022 rule (`true`); off in Silver Bullet. |
| `InpRequireOTE` *(ICT 2022)* | Require strict **Optimal Trade Entry (`0.618–0.786` Fib)** retracement. | `true` = very few, ultra-deep entries. |

### Group D — Directional Bias Filter

| Input | Exact `.set` Enum Values |
| :--- | :--- |
| `InpBiasMode` *(Forex)* | `0` = **None**, `1` = **HTF EMA**, `2` = **NY Midnight Open**, `3` = **HTF EMA + Midnight**, **`4` = ICT HTF Structure**, **`5` = ICT Structure + Midnight** |
| `InpBiasMode` *(Futures)* | `0` = **None**, `1` = **HTF EMA**, `2` = **NY Midnight**, `3` = **NY `08:30`**, `4` = **NY `09:30`**, `5` = **EMA + `08:30`**, **`6` = ICT HTF Structure**, **`7` = ICT Structure + `08:30`** |
| `InpBiasHTF` | Higher timeframe for EMA bias (`16385` = `H1`, `16388` = `H4`). |
| `InpBiasFastEMA` / `InpBiasSlowEMA` | Fast/Slow EMAs on `InpBiasHTF` (default `20` / `50`). |
| `InpBiasRequireTrend200` *(ICT 2022)* | If `true`, also requires price aligned with HTF `200 EMA`. |
| `InpBiasRequirePriceAlign` *(Forex)* | If `true`, requires `htfClose[1]` beyond Slow EMA and Fast EMA slope (`f[1]` vs `f[2]`) aligned with direction. |
| `InpEnforceBiasInNYPMOnly` *(Futures)* | If `true`, allows both directions during London/NY AM and enforces HTF directional bias strictly during NY PM (`kzId == 3` / `winId == 3`). |

### Group E — Entry Style, Stop Loss & Take Profit

| Input | Exact `.set` Values & Plain-English Meaning |
| :--- | :--- |
| `InpEntryStyle` | `0` = **Limit Order** (pending limit sitting in FVG), `1` = **Retest-Close** *(waits for closed rejection candle into FVG — proven stronger in your tests!)*. |
| `InpFVGEntryPrice` | Used for Limit Orders: `0` = **Near Edge** (highest fill rate), `1` = **50% CE** (best R:R, fewest fills), `2` = **25% Inside FVG** (balanced). |
| `InpRetestExpiryBars` / `InpPendingExpiryBars` | Max `M5` bars to wait for an armed retest or pending limit before expiring (`10–12` bars = `50–60` min on `M5`). |
| `InpMaxRetestChaseFVG` | Retest-Close anti-chase cap (`1.50` = keeps strong momentum rejections `<= 1.5× FVG` / `1.0× ATR`, rejects extreme runaway chases `> 1.45× ATR` or `> 70%` of the dealing range). |
| `InpInvalidatePreFillRR` | Cancels an unfilled setup if price already ran `1.5R` toward target before retracing (`0` = off). Prevents chasing stale FVGs. |
| `InpSLMode` | `0` = **Sweep Extreme** *(widest, safest — used in all Retest presets)*, `1` = **FVG Candle 1 Extreme** (tighter), `2` = **ATR Multiple**. |
| `InpSLBufferATR` / `InpSLATRMultiple` | Extra stop buffer beyond structure (`0.20 × ATR`), or pure ATR multiplier if `InpSLMode = 2`. |
| `InpMinSLPips` / `InpMinSLATR` / `InpMaxSLPips` / `InpMaxSLATR` *(Forex)* | Skips micro-noise stops (`< 70%` of `max(MinSLPips, ATR*MinSLATR)`) and oversized stops (`> MaxSLPips` or `> MaxSLATR × ATR`). |
| `InpMinSLUnits` / `InpMinSLATR` / `InpMaxSLUnits` / `InpMaxSLATR` *(Futures)* | `InpMinSLATR` (`0.75–0.80× ATR`) filters tight index micro-chop; `InpMaxSLATR` (`4.0–4.5× ATR`) scales ceiling dynamically. |
| `InpTPMode` | `0` = **Fixed R:R** (`InpDefaultRR`), `1` = **Unswept Opposing Liquidity Pool** (targets nearest unswept PDH/PDL/EQH/EQL/Session/Swing within `[MinLiquidityRR, MaxLiquidityRR]`). |
| `InpRequireOpposingDOL` / `InpMinMajorBarrierRR` | Optional pre-entry unswept `DOL` requirement + **Major Barrier Veto** (`1.10R` skips entries blocked directly ahead by unswept `PDH/PDL/ONH/EQH`). |
| `InpDefaultRR` | Default Reward-to-Risk target (`2.2` Silver Bullet, `2.5–3.0` ICT 2022). |
| `InpMinTargetPips` / `InpMinTargetUnits` *(SB)* | ICT Silver Bullet minimum draw-on-liquidity floor (`10p` Forex, `15h` NQ, `5h` ES/Gold). |
| `InpMinLiquidityRR` / `InpMaxLiquidityRR` | Acceptable R:R band for opposing liquidity targets (`1.8–3.5R` or `2.0–4.0R`). |

### Group F — Trade Management (Partial TP, Break-Even, Trailing)

| Input | Plain-English Meaning |
| :--- | :--- |
| `InpUsePartialTP` / `InpPartialTriggerR` / `InpPartialClosePct` | Closes e.g. `50%` of the position once profit reaches `+1.5R`. *(Off in Silver Bullet retest winner to let full size hit `2.2R`.)* |
| `InpUseBreakEven` / `InpBETriggerR` / `InpBELockR` | Moves SL to entry `+ 0.10R` once profit hits trigger R. *(Caution: premature BE often lowers total profit on `M5` pullbacks.)* |
| `InpUseATRTrail` / `InpTrailStartR` / `InpTrailDistATR` / `InpTrailStepATR` | Activates an ATR trailing stop after `+1.8–2.0R`. |

### Group G — High-Impact Economic News Blackout Filter

| Input | Default | Plain-English Meaning |
| :--- | :---: | :--- |
| `InpUseNewsFilter` | `true` | Master toggle for native MT5 Economic Calendar news avoidance. |
| `InpSmartNewsTiering` | `true` | **Smart 2-Tier Filtering:** Ignores `EIA Crude Oil` & Treasury Auctions on FX/Indices, uses full `-30/+15m` for Tier-1 (`CPI/NFP/FOMC/Rates/PCE/GDP/ISM`) and tight `-10/+5m` for Tier-2 releases. |
| `InpNewsMinsBefore` | `30` | Minutes **before** a high-impact release to block new entries. |
| `InpNewsMinsAfter` | `15` | Minutes **after** a release to wait for spreads to normalize. |
| `InpIncludeMediumNews` | `false` | `false` = Red/High-Impact only (CPI, NFP, FOMC, Rate Decisions); `true` also blocks Orange/Medium events. |
| `InpCancelPendingOnNews` | `true` | Automatically cancels unfilled pending orders / armed retests when blackout begins. |
| `InpCloseOpenBeforeNews` | `false` | Keep `false` to let open trades ride their SL/TP; set `true` to force-close open trades entering blackout. |
| `InpNewsCurrencies` | *(empty)* | Leave blank to auto-detect from symbol (`EUR,USD` for `EURUSDm`; `USD` for `USTECm`/`XAUUSDm`), or enter comma-separated ISO codes (e.g., `USD,EUR`). |

### Group H — Risk Sizing, Spread Guards, Circuit Breakers & Safety Lock

| Input | Plain-English Meaning |
| :--- | :--- |
| `InpATRPeriod` | Volatility lookback period (`14`). |
| `InpLotMode` | `0` = **Risk % of Equity** *(recommended — automatically shrinks lot size on wider stops)*, `1` = **Fixed Lots**. |
| `InpRiskPercent` / `InpFixedLots` / `InpMaxLotSize` | Risk per trade (`0.75%` standalone; drop to **`0.40%–0.50%`** when running 3+ EAs together) and hard lot ceiling. |
| `InpMaxSpreadPips` / `InpMaxSpreadUnits` | Skips entry if current spread exceeds this cap (`2.0p` Forex). |
| `InpMaxSpreadToSLPct` | Skips entry if spread eats more than `12–15%` of your stop-loss distance (crucial anti-spread-drag guard!). |
| `InpCooldownBars` *(ICT 2022)* | Minimum bars to wait between trades on the same symbol (`4–6`). |
| `InpMaxTradesPerDay` | Hard cap on filled trades per day per symbol (`2–3`). |
| `InpMaxConsecLossesDay` | Pauses that symbol for the rest of the day after `2` straight losses. |
| `InpMaxPortfolioPositions` | Max simultaneous open positions sharing this EA's Magic Number (`2–3`). |
| `InpMaxGlobalTrades` / `InpMaxTradesPerSymbolAll` | Global cross-EA caps (`4` max simultaneous active trades across the whole account; per-symbol cross-model limit `0 = Off` so `2022` and `Silver Bullet` can both trade a symbol within the global cap of `4`). |
| `InpMaxDailyLossPct` | Account-wide daily drawdown circuit breaker (`2.0%–2.5%` stops new entries until next day). |
| `InpDailyProfitLockPct` *(Futures)* | Optional prop-firm daily profit lock (`0.0` = off; e.g., `3.0` stops trading once up `+3%` on the day). |
| `InpMaxSlippagePoints` | Max allowed execution deviation in broker points (`15` Forex, `50` Futures). |
| **`InpAllowLiveTrading`** | **SAFETY LOCK — ALWAYS `false` by default.** EA refuses to run on a Real account until you explicitly change this to `true`. |
| `InpMagicNumber` / `InpTradeComment` | Unique EA identifier + order tag visible in MT5 History & Journal. |
| `InpDrawVisuals` / `InpShowChartHUD` | Draws FVG boxes/MSS/Sweep lines and live top-left status HUD (auto-disabled during optimization for speed). |

---

## 6. Practical Tuning Playbook ("If You Want X, Change Y")

| Goal | What to Adjust | Trade-Off to Keep in Mind |
| :--- | :--- | :--- |
| **Get `1–2` trades almost every day** | **Don't loosen 1 chart** — instead run **4–6 validated charts** (`ICT_Forex_SilverBullet_EA` on 2–3 pairs + `ICT_Forex_2022_EA` + `MTF_TrendPullback_EA`) at **`0.40%–0.50%` risk each**. | Keeps every individual entry high quality while multiplying daily opportunities. |
| **More Silver Bullet setups on 1 pair** | Switch to `fx_sb_m5_retest_confirm.set` (adds NY PM), tighten `InpNewsMinsBefore=15` / `InpNewsMinsAfter=10`, and optionally lower `InpMinDispBodyATR=0.60`, `InpMinFVGPips=0.8`, `InpRetestExpiryBars=14`. | Re-test over 3 years + 2026 real ticks before using on Demo. |
| **Fewer stop-outs on `USTECm` / `US500m` / `XAUUSDm`** | Test on **`M15`** instead of `M5`, keep `InpEntryStyle=1` (Retest-Close), `InpSLMode=0` (Sweep Extreme), `InpMaxSLUnits=0.0`, and `InpMaxSLATR=4.5`. | Larger stops reduce CFD spread friction and NY open whipsaws. |
| **Avoid losing a winner back to SL** | Enable `InpUsePartialTP=true` (`1.5R`, `50%`) + `InpUseBreakEven=true` (`1.5R`, `0.10R`). | Smooths psychology & drawdown, though may slightly trim peak upside on runners. |
| **Move from Demo to Live safely** | Confirm 4–8 weeks of live Demo results match Strategy Tester, start at **`0.25%–0.50%`** risk, verify broker `InpBrokerBaseGMTOffset` / `InpBrokerDSTMode`, then flip `InpAllowLiveTrading=true`. | Never enable live trading before Demo execution matches backtest spreads/slippage. |

---

## 7. Quick Reference: Your Other 5 Non-ICT EAs

All 5 share the same safety conventions (`InpAllowLiveTrading=false`, closed-bar signals, equity-% lot sizing, spread filter, daily loss circuit breaker, and chart HUD).

### 1. `MTF_TrendPullback_EA.mq5` (`Magic 515200` — `ma_20_50_200/`)
- **Idea:** `H1` `20/50/200` EMA + `ADX >= 20` defines the trend; `M15` or `M5` triggers entries via pullback+RSI or `9/21` EMA cross.
- **Presets:**
  - `mtf_m15_h1_cross.set` — `M15` `9/21` cross aligned with `H1` trend *(tested `+$1,387` across `249` trades on `EURUSDm`)*
  - `mtf_m15_h1_3pair.set` — `M15` pullback+RSI tuned for running 3 pairs (`EURUSDm`, `GBPUSDm`, `USDJPYm`)
  - `mtf_m5_h1_single.set` — Faster `M5` pullback+RSI single-pair setup

### 2. `MA_20_50_200_EA.mq5` (`Magic 2050200` — `ma_20_50_200/`)
- **Idea:** Classic single-timeframe `20/50/200` EMA trend crossover, triple alignment, or pullback + `ADX` filter.
- **Presets:**
  - `h4_option1_crossover.set` — `H4` trend-filtered crossover (`2× ATR` SL / `4× ATR` TP, no premature trail; tested PF `1.45` on `GBPUSDm` and `1.27` on `EURUSDm`)
  - `h4_option2_pullback_adx.set` — `H4` pullback-to-MA + `ADX >= 20` + ATR trailing
  - `eurusd_h1_default.set` — `H1` default crossover preset

### 3. `SessionRangeBreakout_EA.mq5` (`Magic 710100` — `session_range_breakout/`)
- **Idea:** Measures a quiet range box (Asian `00:00–07:00` or Pre-NY `08:00–13:00` server time) and trades the London/NY expansion breakout.
- **Presets (Best on `GBPUSDm M15`):**
  - `london_m15_closed_breakout.set` — Asian box → closed `M15` candle breakout
  - `london_m15_oco_stop_orders.set` — Asian box → OCO pending BuyStop/SellStop bracket
  - `ny_overlap_m15_breakout.set` — Pre-NY box → New York overlap breakout

### 4. `DonchianTurtle_EA.mq5` (`Magic 720200` — `donchian_turtle_breakout/`)
- **Idea:** Authentic Richard Dennis Turtle Trading channel breakouts (`20/10` System 1 and `55/20` System 2) with ATR (`N`) stops and optional pyramiding.
- **Presets (`H1` / `H4` on trending pairs like `USDJPYm`, `EURUSDm`, `GBPUSDm`):**
  - `turtle_sys1_h1_single_unit.set` — System 1 (`20/10`) single unit on `H1`
  - `turtle_sys1_h4_pyramiding.set` — Full System 1 (`20/10` + winner-skip + `55` failsafe + 3-unit pyramiding) on `H4`
  - `turtle_sys2_h4_macro_trend.set` — System 2 (`55/20`) slow macro trend follower on `H4`

### 5. `BollingerRSI_MeanRev_EA.mq5` (`Magic 730300` — `bollinger_rsi_mean_reversion/`)
- **Idea:** Buys/sells stretched Bollinger Band re-entries confirmed by extreme `RSI(14)` **only when `ADX` is low** (ranging/choppy markets where trend bots lose).
- **Presets (`EURUSDm`, `GBPUSDm`):**
  - `meanrev_m15_reentry_midband.set` — `M15` BB re-entry + `RSI 30/70` + `ADX <= 23` → dynamic mid-band exit
  - `meanrev_h1_swing_range.set` — `H1` wider `2.2` StdDev swing reversion → opposite band target + mid-band BE
  - `meanrev_m15_asian_quiet.set` — `M15` Asian-session (`21:00–07:00`) quiet range scalper with `07:00` auto-flatten
