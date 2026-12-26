# Apex Multi-Asset 4-Sleeve High-Winrate Portfolio (`ApexMultiAsset_EA.mq5` v1.00)

A native multi-asset, multi-timeframe **4-Sleeve Portfolio Expert Advisor** (`MagicNumber = 750500`) combining four uncorrelated high-winrate edges across Gold, Global Equity Indices, and Forex from a single chart with strictly closed-bar logic, zero partial closes, and shared account drawdown controls.

---

## Strategy Sleeves

1. **Sleeve 1 — Gold `H1` `WPR(10)` Trend Pullback (`XAUUSDm`):**
   - Long-only when `Close[1] > EMA(200)[1]` and `EMA(200)[1] > EMA(200)[6]`.
   - Entry on `WPR(10)[1] < -90`, excluding `05:00` and `14:00` GMT+0 server hours.
   - `SL = 3.5 * H1 ATR(14)`, `TP = 0.45R`, `MaxHold = 36` H1 bars.
2. **Sleeve 2 — Global Equity Indices `H4` Pullbacks (`US500m, USTECm, AUS200m, UK100m`):**
   - `US500m` & `USTECm` `H4 RSI(2) < 10` (`Close > EMA(50) > EMA(200)`), profit-only exit on `RSI(2) > 65`.
   - `USTECm` `H4 WPR(10)` bidirectional (`<-90` Long / `>-10` Short), profit-only exit on `Close > High[1]` / `< Low[1]`.
   - `AUS200m` `H4 WPR(10) < -90` Long-only, profit-only exit on `Close > SMA(5)`.
   - `UK100m` `H4 WPR(10) < -90` Long-only, profit-only exit on `Close > High[1]`.
   - `SL = 2.5–3.0 * H4 ATR(14)`, safety TP `1.5R`, `MaxHold = 24` H4 bars.
3. **Sleeve 3 — FX NY-Open (`13:00–14:00` GMT+0) `H4+D1` Flush Reversal:**
   - Captures institutional NY-open reversals after a `0.75–2.40 * D1 ATR` intraday flush against the prevailing `H4 EMA(50)` + `D1 EMA(20)` trend, confirmed by an `H1` reversal bar (`|body| >= 0.15 * H1 ATR`).
   - `SL = 1.0 * D1 ATR(14)`, `TP = 0.55R`, max 1 entry/symbol/day.
4. **Sleeve 4 — FX Asian/London `H1` Overshoot & `H4` Swing Exhaustion:**
   - **4A (`02:00–11:00` GMT+0, `G12`):** `H4 ADX(14) < 25`, `|H1 Z-Score(20)| >= 2.0`, `H1 RSI(14) <= 21 / >= 79`, `SL = 2.0 * D1 ATR`, `TP = 0.50R`.
   - **4B (`01:00–21:00` GMT+0, `MAJ7`):** `H4 |Z-Score(20)| >= 2.3` & `H4 RSI(14) <= 26 / >= 74` in last 2 closed H4 bars + `H1` confirmation close past `EMA(13)`, `SL = 1.5 * D1 ATR`, `TP = 0.50R`.

---

## Included Presets (`presets/`, 10 Presets, Magic `750500–750509`)

| Preset | Magic | Active Sleeves | Risk Allocation |
|---|---|---|---|
| `apex_4sleeve_full.set` | `750500` | All 4 Sleeves (Gold + Indices + 3 FX Sleeves) | `0.45%` Metals/Indices, `0.25%` FX |
| `apex_ustec_rsi.set` | `750501` | `USTECm` H4 RSI(2) Pullback | `0.38%` |
| `apex_fx_nyflush.set` | `750502` | FX NY-Open Flush Reversal (22 Pairs) | `0.25%` |
| `apex_fx_asian.set` | `750503` | FX Asian/London H1 Overshoot | `0.25%` |
| `apex_fx_h4swing.set` | `750504` | FX H4 Swing Exhaustion + H1 EMA13 | `0.25%` |
| `apex_fx_nyflush_rr.set` | `750505` | **TP > SL** FX NY-Open Flush Reversal (`1.80R`, `SL=0.75×D1 ATR`) | `0.20%` |
| `apex_gold_h1_rr.set` | `750506` | **TP > SL** Gold H1 WPR(10) Trend Pullback (`1.80R`, `SL=1.60×H1 ATR`) | `0.24%` |
| `apex_idx_h4_rr.set` | `750507` | **TP > SL** Indices H4 Pullbacks (`1.80R` Fixed TP, `MaxIdx=2`, No Sub-1R Exit) | `0.22%` |
| `apex_fx_3sleeve.set` | `750508` | Sleeves 3 & 4 Only (FX NY-Flush + Asian H1 + H4 Swing) | `0.25%` |
| `apex_metals_indices.set` | `750509` | Sleeves 1 & 2 Only (Gold + US500 + USTEC + AUS200 + UK100) | `0.45%` |
