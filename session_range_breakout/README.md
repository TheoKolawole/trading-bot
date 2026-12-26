# London & NY Session Range Breakout Bot (`SessionRangeBreakout_EA.mq5`)

An institutional-style **Session Range Breakout Expert Advisor** (`MagicNumber = 710100` base, `710101–710116` portfolio presets) that measures consolidation boxes (Asian session before London open, or London morning range before New York open) and trades confirmed liquidity expansion breakouts.

> **Demo-First Safety Lock:** Defaults to `InpAllowLiveTrading = false` and refuses to initialize on real accounts unless explicitly enabled.

---

## Key Features

1. **Two Execution Modes (`InpExecMode`):**
   - **`SRB_EXEC_CLOSED_CANDLE` (Default — Anti-Fakeout):** Waits for a candle opening at or after `rangeEnd` to **close** outside `BoxHigh + Buffer` (or `BoxLow - Buffer`), validated by minimum breakout candle body (`InpMinBreakoutBodyATR`), maximum overshoot guard (`InpMaxOvershootBoxMult`), `ADX(14)` momentum, and `H1`/`H4 EMA(200)` macro trend alignment.
   - **`SRB_EXEC_OCO_STOPS` (Pending Stop Bracket):** Places `BuyStop` and `SellStop` pending orders as soon as the session box completes, automatically cancels the opposite pending order on trigger (**OCO**), and expires unfilled orders at `InpTradeCutoffHour`.
2. **Box Quality & Scale-Aware Pip Handling:**
   - Skips holiday/illiquid gaps (`InpMinRangeBars`), abnormally dead ranges (`InpMinRangePips`), and exhausted overnight ranges (`InpMaxRangePips` and `InpMaxRangeATRMult`).
   - Uses `SRB_PipSize()` (wrapping `BotBridge_PipSize()`) so FX (`3`/`5` digits), Gold, US indices (`USTECm`, `US500m`, `US30m`), and European/Asian indices (`DE30m`, `UK100m`, `JP225m`, `AUS200m`) map cleanly to pips or `1.0` index point.
3. **Flexible SL, TP, Partial Close & Rollover Flatten:**
   - **SL Modes:** Opposite box edge (`SRB_SL_OPPOSITE_BOX`), box midpoint (`SRB_SL_BOX_MIDPOINT`), or `ATR` multiple (`SRB_SL_ATR_MULTIPLE`), clamped to `[InpMinSLPips, InpMaxSLPips]`.
   - **TP Modes:** Reward-to-Risk multiple, box height extension, or `ATR` multiple.
   - **End-of-Day & Losing-Only Flatten (`InpCloseAtDayEnd` / `InpEODCloseLosingOnly`):** Optionally flattens all trades before midnight rollover, or closes only losing/flat trades (`prof + swap <= 0`) when both `InpCloseAtDayEnd=true` and `InpEODCloseLosingOnly=true`.
4. **Full Safety Stack:**
   - Dynamic `%` equity sizing, `InpMaxSpreadPips` + `InpMaxSpreadToSLPct`, daily trade cap, portfolio open-position cap, restart-safe `2.5%` daily loss circuit breaker, `15m`-bucket tester equity CSV export, and `InpAllowLiveTrading = false` demo lock.

---

## Frozen Option B Portfolio Selection
- **`srb_ny_ustec_pure_rr22.set`** (`Magic 710106`, `USTECm` `M15`): Frozen IS portfolio sleeve — Pre-NY box (`08:00–13:00` UTC, cutoff `19:00`), strict closed-candle breakout (`H1 EMA200 + ADX>=20 + Body>=0.35 ATR + FreshBreak`), `MaxRangePips=75`, `MaxSLPips=55`, `2.20R` TP, `InpCloseAtDayEnd=false`, `InpCloseBeforeWeekend=true`, zero partial/BE/trail, `0.22%` risk.

---

## Included Presets (`19` `.set` files in `presets/`, all verified 1-to-1 with `.mq5` inputs)

| Preset | Magic | TF | Window (Server Time) | Mode & Key Parameters | Best Symbols |
| :--- | :---: | :---: | :---: | :--- | :--- |
| `london_m15_closed_breakout.set` | `710100` | `M15` | `00:00–07:00` -> `16:00` | Closed-Candle + H1 EMA200 + ADX + Partial/BE | `EURUSDm`, `GBPUSDm`, `USDJPYm` |
| `london_m15_oco_stop_orders.set` | `710100` | `M15` | `00:00–07:00` -> `16:00` | OCO `BuyStop`/`SellStop` + Midpoint SL `2.2R` | `GBPUSDm`, `EURUSDm` |
| `ny_overlap_m15_breakout.set` | `710100` | `M15` | `08:00–13:00` -> `19:00` | Closed-Candle NY Open Breakout | `EURUSDm`, `GBPUSDm`, `USDCADm`, `USDJPYm` |
| `srb_london_m15_rr2.set` | `710101` | `M15` | `00:00–07:00` -> `16:00` | `2.0R`, no partial/BE, EOD `21:30`, `0.30%` risk | FX Majors |
| `srb_ny_m15_rr2.set` | `710102` | `M15` | `08:00–13:00` -> `19:00` | `2.0R`, no partial/BE, EOD `21:45`, `0.25%` risk | FX Majors |
| `srb_ny_idx_m15_rr2.set` | `710103` | `M15` | `08:00–13:00` -> `19:00` | ATR SL (`1.5x`), `2.0R`, EOD losing-only `21:45` | Indices & Gold |
| `srb_ny_fx_m15_rr2_hold.set` | `710104` | `M15` | `08:00–13:00` -> `19:00` | ATR SL (`1.5x`), `2.0R`, Mon–Thu hold + weekend flat | FX Majors |
| `srb_ldn_fx_m15_rr2_hold.set` | `710105` | `M15` | `00:00–07:00` -> `16:00` | ATR SL (`1.5x`), `2.0R`, Mon–Thu hold + weekend flat | FX Majors |
| **`srb_ny_ustec_pure_rr22.set`** | **`710106`** | **`M15`** | **`08:00–13:00` -> `19:00`** | **Frozen IS Sleeve:** `MaxBox=75`, `MaxSL=55`, `H1 EMA200`, `ADX>=20`, `2.20R` | **`USTECm`** |
| `srb_ny_ustec_strict_rr24.set` | `710107` | `M15` | `08:00–13:00` -> `19:00` | Strict `ADX>=23`, `Body>=0.40`, `2.40R`, Mon–Thu hold | `USTECm` |
| `srb_ny_ustec_box_rr22.set` | `710108` | `M15` | `08:00–13:00` -> `19:00` | Relaxed caps `MaxBox=250`, `MaxSL=200`, `2.20R` | `USTECm` |
| `srb_ny_ustec_mod_rr22.set` | `710109` | `M15` | `08:00–13:00` -> `19:00` | Moderate caps `MaxBox=125`, `MaxSL=90`, `ADX>=21`, `2.20R` | `USTECm` |
| `srb_ny_usdjpy_strict_rr22.set` | `710110` | `M15` | `08:00–13:00` -> `19:00` | `H1 EMA200 + ADX>=20 + Body>=0.35 + Fresh`, `2.20R` | `USDJPYm` |
| `srb_ldn_gbpusd_strict_rr22.set` | `710111` | `M15` | `00:00–07:00` -> `16:00` | `H1 EMA200 + ADX>=20 + Body>=0.35 + Fresh`, `2.20R` | `GBPUSDm` |
| `srb_ldn_de30_strict_rr22.set` | `710112` | `M15` | `00:00–07:00` -> `16:00` | `DE30m` `1.0pt` pip, `MaxBox=150`, `MaxSL=110`, `2.20R` | `DE30m` |
| `srb_ny_jp225_pure_rr22.set` | `710113` | `M15` | `08:00–13:00` -> `19:00` | `JP225m` `1.0pt` pip, `MaxBox=220`, `MaxSL=160`, `2.20R` | `JP225m` |
| `srb_ldn_gbpusd_h4_rr22.set` | `710114` | `M15` | `00:00–07:00` -> `16:00` | `H4 EMA200`, `ADX>=24`, `Body>=0.45`, `MaxBox=55/3.5xATR`, `2.20R` | `GBPUSDm` |
| `srb_ny_usdjpy_h4_rr22.set` | `710115` | `M15` | `08:00–13:00` -> `19:00` | `H4 EMA200`, `ADX>=24`, `Body>=0.45`, EOD losing-only `21:45`, `2.20R` | `USDJPYm` |
| `srb_ny_ustec_h4_rr22.set` | `710116` | `M15` | `08:00–13:00` -> `19:00` | `MaxBox=95`, `MaxSL=70`, `H1 EMA200`, `ADX>=21`, `2.20R` | `USTECm` |

> **Broker Timezone Note:** Exness server time is `GMT+0`. On `GMT+2/+3` brokers, shift `InpRangeStartHour` / `InpRangeEndHour` so `RangeEnd` aligns with **07:00 London** (`00–07` box) or **13:00 NY pre-open** (`08–13` box).
