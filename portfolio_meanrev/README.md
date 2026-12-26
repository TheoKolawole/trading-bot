# Native Multi-Symbol Portfolio EA (`PortfolioMeanRev_EA.mq5` v1.30)

A native multi-symbol **Mean-Reversion & Macro-Trend-Aligned Pullback Portfolio Expert Advisor** (`MagicNumber = 740400`) engineered to scan an entire FX/CFD watchlist from a single chart while natively enforcing shared equity sizing, global concurrency caps, and net currency exposure deduplication inside both Live/Demo trading and MT5 Strategy Tester (`Model=4`).

---

## Core Portfolio & Risk Architecture

1. **Native Multi-Symbol Scanner (`InpSymbolsCSV`):**
   - Selects and initializes per-symbol indicator handles (`iBands`, `iRSI`, `iATR`, `iADX` on `InpSignalTF` plus `iADX` and `iMA` on `InpTrendTF`) in `OnInit()`.
   - Evaluates signals strictly on **closed bars (`[1]`, `[2]`)** per symbol using per-symbol `lastBarTime` tracking.
   - Gracefully skips unavailable broker symbols without failing initialization unless zero valid symbols exist.
2. **Correlation & Concurrency Guardrails:**
   - **Max 1 position per symbol** for `InpMagicNumber`.
   - **`InpMaxGlobalPositions`:** Caps simultaneous open positions across the portfolio (default `2–3`).
   - **`InpMaxPerCurrency`:** Parses base/quote 3-letter currencies (e.g., `EURUSDm` → `EUR`/`USD`) and blocks stacking same-direction net exposure on any single currency across open positions.
3. **Regime, Macro-Trend & Tail-Risk Filters:**
   - **Optional Macro-Trend Alignment (`InpTrendAlignMode`):** `TREND_ALIGN_WITH_MACRO` (`1`) restricts entries strictly to macro-trend direction; `TREND_ALIGN_NO_EXTREME_COUNTER` (`2`) blocks counter-macro fades only when `H4` macro is strongly trending (`macroADX1 >= InpMacroBlockADX`), preserving range trades in flat/mild markets.
   - **Entry Trigger Modes (`InpEntryMode`):** `ENTRY_BB_AND_RSI` (`0`), `ENTRY_RSI_OR_BB_PULLBACK` (`1`), `ENTRY_SWEEP_RECLAIM` (`2`), `ENTRY_SWEEP_OR_BB_RECLAIM` (`3`), `ENTRY_TREND_EMA_PULLBACK` (`4`, Signal-TF EMA stack + pullback zone + rejection close), and `ENTRY_SWEEP_IN_TREND` (`5`, trend-aligned swing sweep + reclaim close), plus `InpMinClosePosPct` and `InpMinCandleBodyATR`.
   - **Multi-TF ADX, Slope & DI Gate:** Supports both range caps (`InpMaxH1ADX`, `InpMaxLTFADX`, `InpBlockRisingH1ADX`) and trend-quality gates (`InpMacroMinADX`, `InpMacroRequireSlope`, `InpMacroRequireDI`, `InpUseD1Align` closed-bar `D1 EMA(50)` alignment & slope, `InpMinH1ADX`, `InpHtfRequireDI`, `InpHtfRequirePriceSide`, `InpMinLTFADX`, `InpLtfRequireDI`, `InpRequireSigEMAAlign`, `InpRequireSig200Align`).
   - **Bandwidth & Spike Filters:** Enforces `[InpMinBBWidthATR, InpMaxBBWidthATR]` and rejects oversized breakout/news candles (`InpMaxSignalBarATR`, `InpMaxCandleBodyATR`).
   - **Calendar & Session Protection:** Uses `Common\Files\mt5_high_impact_news.csv` (`InpUseNewsFilter`, `InpNewsBufferMins`), broker server session hours (`InpStartHour`–`InpEndHour`), daily rollover blackout (`InpRolloverStartHour`–`InpRolloverEndHour`), Friday cutoff, daily loss circuit breaker (`InpMaxDailyLossPct`), and per-symbol/global consecutive-loss cooldowns.
4. **High-Winrate Position-Level Exits (No Partial TP):**
   - **Structural SL:** `Max(InpSLATRMult * ATR, RecentSwing + InpSwingBufferATR * ATR)` clamped within `[InpMinSLATR, InpMaxSLATR]`.
   - **Calibrated Mean-Reversion TP:** `TP_FIXED_RR` (`InpTPtoSLRatio * slDist`, e.g., `0.68R–0.80R`) or `TP_MIDBAND_CAP` (`Min(MidBandDist, InpTPtoSLRatio * slDist)` bounded below by `InpMinTPtoSLRatio`).
   - **Active Protection:** Tick-safe Break-Even using preserved initial `1R` (`InpBETriggerR`, `InpBELockR`), closed-bar `InpMaxHoldBars` Time-Stop, optional `InpUseRSIRevertExit` (100% close in profit when RSI reverts to mean), and optional losing-trade `InpExitOnADXSpike` exit.

---

## Frozen Option B Continuous IS Portfolio Sleeves (`portfolio_meanrev/`, 4 Presets)

The following **4 Track B presets** are frozen in the Option B Continuous IS portfolio (`PF = 2.0241`, `11.55/mo`, `Payoff = 2.3076`, `EqDD = 2.23%`, `BalDD = 1.48%`; `2022.01.01–2025.12.20`, `Model=1`, zero BE/partial/early clipping, zero `EURJPYm`):

1. **`pbrk_m30_sqz_xau_day_rr24.set`** (`PortfolioBreakout_EA.mq5`, `Magic 740430`): `XAUUSDm` M30 Keltner/BB Squeeze Breakout (`07–17 UTC`, non-overlapping with `18–21 UTC` Gold rebound, `2.40R`).
2. **`pmr_h1_gbpusd_pb_rr22.set`** (`PortfolioMeanRev_EA.mq5`, `Magic 740434`): `GBPUSDm` H1 `ENTRY_TREND_EMA_PULLBACK` (`D1 EMA50 + H4 ADX>=24 + H1 ADX>=22`, `2.30R`).
3. **`pmr_m30_sweep_top5_rr23.set`** (`PortfolioMeanRev_EA.mq5`, `Magic 740435`): `EURUSDm,CHFJPYm,USDCHFm,USDJPYm,AUDUSDm` M30 `ENTRY_SWEEP_IN_TREND` (`D1 EMA50`, `2.30R`).
4. **`pmr_h1_sweep_top4_rr23.set`** (`PortfolioMeanRev_EA.mq5`, `Magic 740436`): `CHFJPYm,GBPUSDm,USDJPYm,USDCADm` H1 `ENTRY_SWEEP_IN_TREND` (`D1 EMA50`, `2.30R`).

---

## Included `PortfolioMeanRev_EA` Presets (`presets/`, 26 of 41 Total Presets)

| Preset | Signal → Trend / Macro TF | Max Global / Per Ccy | Target Mode & Risk | Intended Profile |
| :--- | :---: | :---: | :--- | :--- |
| `portfolio_mr_m15_8pair.set` | `M15 → H1` | `3 / 1` | `TP_FIXED_RR` (`0.75R`), `0.30%` | Balanced 8-pair intraday range mean reversion |
| `portfolio_mr_m15_conservative.set` | `M15 → H1` | `2 / 1` | `TP_MIDBAND_CAP` (`0.70R`), `0.25%` | Stricter `2.2σ` / `26/74` RSI & lower ADX threshold |
| `portfolio_mr_h1_swing.set` | `H1 → H4` | `3 / 1` | `TP_FIXED_RR` (`0.80R`), `0.35%` | Lower-frequency H1 swing mean reversion |
| `portfolio_mr_m15_trend_pullback.set` | `M15 → H4 Macro` | `4 / 1` | `TP_FIXED_RR` (`0.70R`), `0.25%` | 10-pair H4-aligned pullback (`EntryMode=1`, `RSI(5) 20/80`) |
| `portfolio_mr_m30_trend_pullback.set` | `M30 → H4 Macro` | `4 / 1` | `TP_FIXED_RR` (`0.72R`), `0.25%` | 10-pair H4-aligned pullback on M30 (`RSI(7) 25/75`) |
| `portfolio_mr_h1_trend_pullback.set` | `H1 → H4 Macro` | `4 / 1` | `TP_FIXED_RR` (`0.75R`), `0.25%` | 10-pair H4-aligned swing pullback on H1 (`RSI(7) 28/72`) |
| `portfolio_mr_m15_asian_fade.set` | `M15 → H1` | `4 / 1` | `TP_FIXED_RR` (`0.68R`), `0.25%` | 10-pair Asian/quiet session fade (`19:00–07:00`, rollover blocked) |
| `portfolio_mr_h1_14pair_reclaim.set` | `H1 → H4` | `5 / 1` | `TP_FIXED_RR` (`0.65R`), `0.25%` | 14-pair H1 hybrid BB/Sweep Reclaim (`EntryMode=3`, `Align=2`, no BE) |
| `portfolio_mr_m30_14pair_reclaim.set` | `M30 → H1/H4` | `5 / 1` | `TP_FIXED_RR` (`0.65R`), `0.25%` | 14-pair M30 hybrid BB/Sweep Reclaim (`ClosePos>=0.55`, no BE) |
| `portfolio_mr_m30_sweep_only.set` | `M30 → H1/H4` | `5 / 1` | `TP_FIXED_RR` (`0.65R`), `0.25%` | 14-pair M30 pure Turtle-Soup sweep reclaim (`EntryMode=2`, `RSI 40/60`) |
| `pmr_h1_macro_pullback_rr15.set` | `H1 → H4 Macro` | `4 / 1` | `TP_FIXED_RR` (`1.60R`), `0.25%` | **`TP > SL` Candidate (`Magic 740401`)**: 10-pair H4-macro-aligned pullback (`EntryMode=1`, no BE/RSI revert) |
| `pmr_m30_sweep_macro_rr16.set` | `M30 → H1/H4 Macro` | `4 / 1` | `TP_FIXED_RR` (`1.60R`), `0.25%` | **`TP > SL` Candidate (`Magic 740402`)**: 14-pair H4-macro-aligned Turtle-Soup sweep reclaim (`EntryMode=2`, no BE/RSI revert) |
| `pmr_h1_trend_ema_pb_rr20.set` | `H1 → H1/H4 Macro` | `4 / 1` | `TP_FIXED_RR` (`2.00R`), `0.20%` | **`TP > SL` Trend Pullback (`Magic 740403`)**: 8 trending FX pairs, H4 Macro ADX/Slope/DI + H1 20/50/200 EMA stack (`EntryMode=4`, 07–20h, no time-stop) |
| `pmr_m30_trend_pb_rr18.set` | `M30 → H1/H4 Macro` | `3 / 1` | `TP_FIXED_RR` (`1.80R`), `0.18%` | **`TP > SL` M30 Trend Pullback (`Magic 740404`)**: 9 trending FX pairs, H4+H1 ADX/DI/Price + M30 EMA stack (`EntryMode=4`, BE @ `1.25R`) |
| `pmr_h1_sweep_trend_rr18.set` | `H1 → H1/H4 Macro` | `3 / 1` | `TP_FIXED_RR` (`1.80R`), `0.20%` | **`TP > SL` Trend Sweep Reclaim (`Magic 740405`)**: 8 trending FX pairs, H4 ADX/Slope/DI + H1 EMA stack (`EntryMode=5`, 12-bar sweep reclaim) |
| `pmr_h1_trend_pb_v2_rr22.set` | `H1 → H1/H4 Macro` | `3 / 1` | `TP_FIXED_RR` (`2.20R`), `0.22%` | **`Option B v2` Trend Pullback (`Magic 740423`)**: 6 clean FX pairs (no `EURJPYm`), H4 20/50 + H1 20/50/200 + ADX>=22 + DI, zero BE/early exit |
| `pmr_h1_sweep_trend_v2_rr22.set` | `H1 → H1/H4 Macro` | `3 / 1` | `TP_FIXED_RR` (`2.20R`), `0.22%` | **`Option B v2` Trend Sweep Reclaim (`Magic 740424`)**: 6 clean FX pairs (no `EURJPYm`), 8-bar sweep + EMA20 reclaim + H4 20/50 + H1 ADX>=20 + DI, zero BE/early exit |
| `pmr_h1_trend_pb_v3_rr22.set` | `H1 → H1/H4/D1` | `3 / 1` | `TP_FIXED_RR` (`2.20R`), `0.22%` | **`Option B v3` Trend Pullback (`Magic 740427`)**: `GBPUSDm,USDJPYm,XAUUSDm`, D1 EMA50 + H4 ADX>=22 + H1 ADX>=22 + Body>=0.35 + ClosePos>=0.60, zero BE/early exit |
| `pmr_h1_sweep_curated_rr22.set` | `H1 → H1/H4/D1` | `3 / 1` | `TP_FIXED_RR` (`2.20R`), `0.22%` | **`Option B` Curated H1 Sweep-in-Trend (`Magic 740428`)**: `GBPUSDm,USDJPYm,CHFJPYm,XAUUSDm`, 10-bar sweep + D1 EMA50 + H4 20/50 + H1 ADX>=20 + DI, zero BE/early exit |
| `pmr_m30_sweep_curated_rr22.set` | `M30 → H1/H4/D1` | `3 / 1` | `TP_FIXED_RR` (`2.20R`), `0.22%` | **`Option B` Curated M30 Sweep-in-Trend (`Magic 740429`)**: `GBPUSDm,USDJPYm,CHFJPYm,XAUUSDm`, 12-bar sweep + D1 EMA50 + H4 20/50 + H1 ADX>=20 + DI, zero BE/early exit |
| `pmr_h1_sweep_fx10_rr22.set` | `H1 → H1/H4/D1` | `4 / 1` | `TP_FIXED_RR` (`2.20R`), `0.22%` | **`Option B` 10-FX H1 Sweep-in-Trend (`Magic 740432`)**: 10 clean FX pairs (no `EURJPYm`/`XAUUSDm`), 10-bar sweep + D1 EMA50 + H4/H1 ADX>=18 + ClosePos>=0.45 |
| `pmr_m30_sweep_fx8_rr22.set` | `M30 → H1/H4/D1` | `4 / 1` | `TP_FIXED_RR` (`2.20R`), `0.22%` | **`Option B` 8-FX M30 Sweep-in-Trend (`Magic 740433`)**: 8 clean FX pairs (no `EURJPYm`/`XAUUSDm`), 12-bar sweep + D1 EMA50 + H4/H1 ADX>=18 + ClosePos>=0.45 |
| `pmr_h1_gbpusd_pb_rr22.set` | `H1 → H1/H4/D1` | `1 / 1` | `TP_FIXED_RR` (`2.30R`), `0.22%` | **[FROZEN IS] `Option B` GBPUSD-Only H1 Trend Pullback (`Magic 740434`)**: `GBPUSDm` ONLY (`Swap=0`), D1 EMA50 + H4 ADX>=24 + H1 ADX>=22 + Body>=0.40 + ClosePos>=0.62 |
| `pmr_m30_sweep_top5_rr23.set` | `M30 → H1/H4/D1` | `4 / 1` | `TP_FIXED_RR` (`2.30R`), `0.22%` | **[FROZEN IS] `Option B` Top-5 M30 Sweep-in-Trend (`Magic 740435`)**: `EURUSDm,CHFJPYm,USDCHFm,USDJPYm,AUDUSDm`, 12-bar sweep + ClosePos>=0.40 + D1 EMA50, `2.30R` |
| `pmr_h1_sweep_top4_rr23.set` | `H1 → H1/H4/D1` | `4 / 1` | `TP_FIXED_RR` (`2.30R`), `0.22%` | **[FROZEN IS] `Option B` Top-4 H1 Sweep-in-Trend (`Magic 740436`)**: `CHFJPYm,GBPUSDm,USDJPYm,USDCADm`, 10-bar sweep + D1 EMA50 + H4/H1 ADX>=18, `2.30R` |
| `pmr_h1_gbpusd_pb_rr24.set` | `H1 → H1/H4/D1` | `1 / 1` | `TP_FIXED_RR` (`2.40R`), `0.22%` | **`Option B` GBPUSD-Only H1 Trend Pullback (`Magic 740437`)**: `GBPUSDm` ONLY (`Swap=0`), D1 EMA50 + H4 ADX>=24 + H1 ADX>=22 + Body>=0.40 + ClosePos>=0.62, `2.40R` |

---

## Institutional Breakout Portfolio (`PortfolioBreakout_EA.mq5` v1.00, Magic `740410+`, 15 of 41 Total Presets)

Dedicated multi-symbol **`TP > SL` (`>= 1.60R`)** breakout portfolio EA supporting FX, Gold (`XAUUSDm`), and Indices (`USTECm`, `US500m`, `JP225m`) with currency exposure caps, `0` partial closes, `>= 1.25R` Break-Even, `15m`-bucket Tester Equity CSV, and `rc=10018` safety:

- **Engine Mode 0 (`PBRK_SQUEEZE_BREAKOUT`):** Detects Bollinger/Keltner volatility compression over `InpSqueezeLookback` bars followed by a decisive closed-bar breakout (`Close[1]` outside band + `Body[1] >= InpMinBodyATR * ATR` + close position filter) aligned with `H4` (`EMA 20/50/200`, `ADX >= 20`, `+DI/-DI`) and optional `H1` mid-TF alignment during London/NY hours (`07–19 UTC`).
- **Engine Mode 1 (`PBRK_ASIAN_JUDAS_CONT`):** Measures the `00:00–07:00 UTC` Asian box, waits during `07:00–16:00 UTC` for a clean one-sided sweep of the Asian extreme followed by a decisive reclaim/continuation candle aligned with `H4`/`H1` trend bias.

| Preset | Signal → HTF | Max Global / Per Ccy | Target Mode & Risk | Intended Profile |
| :--- | :---: | :---: | :--- | :--- |
| `pbrk_h1_squeeze_rr22.set` | `H1 → H4` | `4 / 1` | `2.20R` (`BE @ 1.35R`), `0.18%` | **`Magic 740411`**: 12-symbol (FX + XAU + USTEC/US500/JP225) H1 Squeeze Breakout |
| `pbrk_m30_squeeze_rr20.set` | `M30 → H1/H4` | `4 / 1` | `2.00R` (`BE @ 1.35R`), `0.18%` | **`Magic 740412`**: 12-symbol M30 Squeeze Breakout with H4 + H1 alignment |
| `pbrk_m30_judas_rr20.set` | `M30 → H1/H4` | `3 / 1` | `2.00R` (`BE @ 1.35R`), `0.18%` | **`Magic 740413`**: 8-symbol Asian-Box Judas Fakeout -> Continuation |
| `pbrk_m30_judas_agrade_rr22.set` | `M30 → H1/H4` | `3 / 1` | `2.20R` (`BE OFF`), `0.22%` | **`Magic 740414`**: 8 A-grade FX Asian-Box Judas Fakeout -> Continuation |
| `pbrk_m15_judas_agrade_rr22.set` | `M15 → H1/H4` | `3 / 1` | `2.20R` (`BE OFF`), `0.20%` | **`Magic 740415`**: 8 A-grade FX M15 Asian-Box Judas Fakeout -> Continuation |
| `pbrk_m30_xau_squeeze_rr22.set` | `M30 → H1/H4` | `2 / 1` | `2.20R` (`BE OFF`), `0.22%` | **`Magic 740416`**: `XAUUSDm,USDJPYm` M30 Bollinger Squeeze Breakout |
| `pbrk_m15_judas_jpy_eur.set` | `M15 → H4` | `3 / 1` | `2.20R` (`BE OFF`), `0.22%` | **`Magic 740417`**: Curated JPY/EURUSD M15 Asian-Box Judas Fakeout (`H4 ADX>=16`) |
| `pbrk_m30_judas_jpy_eur.set` | `M30 → H4` | `3 / 1` | `2.20R` (`BE OFF`), `0.22%` | **`Magic 740418`**: Curated JPY/EURUSD M30 Asian-Box Judas Fakeout (`H4 ADX>=16`) |
| `pbrk_h1_squeeze_keltner.set` | `H1 → H4` | `3 / 1` | `2.20R` (`BE OFF`), `0.20%` | **`Magic 740419`**: 6-symbol Keltner+BB Squeeze Breakout (`H4 ADX>=22`) |
| `pbrk_m30_sqz_idx_gold_rr22.set` | `M30 → H1/H4` | `3 / 1` | `2.20R` (`BE OFF`), `0.22%` | **`Magic 740421`**: `XAUUSDm,USTECm,US500m,JP225m,DE30m` M30 Keltner/BB Squeeze (`H1` + `H4 ADX>=20`, `Body>=0.40`) |
| `pbrk_h1_sqz_fx_noej_rr22.set` | `H1 → H4` | `3 / 1` | `2.20R` (`BE OFF`), `0.22%` | **`Magic 740422`**: 6 clean FX pairs (no `EURJPYm`) H1 Keltner+BB Squeeze (`H4 ADX>=22`, `Body>=0.40`) |
| `pbrk_m30_sqz_xau_day_rr22.set` | `M30 → H1/H4` | `1 / 1` | `2.20R` (`BE OFF`), `0.22%` | **`Magic 740425`**: `XAUUSDm` ONLY M30 Keltner/BB Squeeze (`07–17h`, non-overlapping with 18–20h Gold rebound, `H4 ADX>=20`) |
| `pbrk_m30_sqz_xau_strict_rr22.set` | `M30 → H1/H4` | `1 / 1` | `2.30R` (`BE OFF`), `0.22%` | **`Magic 740426`**: `XAUUSDm` ONLY M30 Strict Keltner/BB Squeeze (`07–20h`, `H4 ADX>=22`, `MaxSqz=2.40`, `Body>=0.45`) |
| `pbrk_m30_sqz_xau_day_rr24.set` | `M30 → H1/H4` | `1 / 1` | `2.40R` (`BE OFF`), `0.22%` | **[FROZEN IS] `Magic 740430`**: `XAUUSDm` ONLY M30 Keltner/BB Squeeze (`07–17h`, `H4 ADX>=21`, `H1 ADX>=18`, `TPRatio=2.40`) |
| `pbrk_m30_sqz_xau_fx_rr22.set` | `M30 → H1/H4` | `3 / 1` | `2.20R` (`BE OFF`), `0.22%` | **`Magic 740431`**: `XAUUSDm,USDCADm,GBPUSDm` M30 Keltner/BB Squeeze (`07–17h`, `H4 ADX>=21`, `H1 ADX>=18`, `TPRatio=2.20`) |
