# London & NY Session Range Breakout Bot (`SessionRangeBreakout_EA.mq5`)

An institutional-style **Session Range Breakout Expert Advisor** (`MagicNumber = 710100`) that measures consolidation boxes (such as the Asian session before London open, or the London morning range before New York open) and trades confirmed liquidity expansion breakouts.

---

## Why Session Range Breakouts Work Well on Retail Forex Accounts

- **High Signal-to-Spread Ratio:** Because targets are typically `25–60+` pips (`2.0R` or `1.5×` box height) and frequency is capped at `1` clean trade per pair per session, broker spread and VPS network latency have minimal impact on expectancy.
- **Stateless & Restart-Safe Range Engine:** Uses `CopyRates()` across `[rangeStart, rangeEnd - 1]` (supporting both same-day windows like `00:00–07:00` and overnight wrap-around windows like `22:00–06:00`), so container or terminal restarts mid-morning immediately reconstruct the exact daily box.

---

## Key Features

1. **Two Execution Modes (`InpExecMode`):**
   - **`SRB_EXEC_CLOSED_CANDLE` (Default — Anti-Fakeout):** Waits for a candle opening at or after `rangeEnd` to **close** outside `BoxHigh + Buffer` (or `BoxLow - Buffer`), validated by minimum breakout candle body (`InpMinBreakoutBodyATR`), maximum overshoot guard (`InpMaxOvershootBoxMult` so news spikes aren't chased late), `ADX(14)` momentum, and `H1 EMA(200)` macro trend alignment.
   - **`SRB_EXEC_OCO_STOPS` (Pending Stop Bracket):** Places `BuyStop` and `SellStop` pending orders as soon as the session box completes, automatically cancels the opposite pending order when one triggers (**One-Cancels-the-Other**), and removes any unfilled orders at `InpTradeCutoffHour`.
2. **Box Quality Filters:**
   - Skips holiday/illiquid gaps (`InpMinRangeBars`), abnormally dead ranges (`InpMinRangePips`), and already-exhausted overnight sessions (`InpMaxRangePips` and `InpMaxRangeATRMult`).
3. **Flexible SL, TP, Partial Close & Rollover Flatten:**
   - **SL Modes:** Opposite box edge (`SRB_SL_OPPOSITE_BOX`), box midpoint (`SRB_SL_BOX_MIDPOINT`), or `ATR` multiple (`SRB_SL_ATR_MULTIPLE`), clamped to `[InpMinSLPips, InpMaxSLPips]`.
   - **TP Modes:** Reward-to-Risk multiple (`2.0R`), box height extension (`1.5×`), or `ATR` multiple.
   - **Partial Take-Profit & Break-Even:** Automatically closes `50%` at `+1.0R` and locks Stop Loss above/below entry (`+1.5` pips), letting the runner target `+2.0R`.
   - **End-of-Day Flatten (`InpCloseAtDayEnd`):** Closes intraday positions at `21:30` server time before midnight rollover spread spikes and swap charges.
4. **Full Safety Stack:**
   - Dynamic `%` equity sizing, `InpMaxSpreadPips` + `InpMaxSpreadToSLPct`, daily trade cap, portfolio open-position cap, restart-safe `2.5%` daily loss circuit breaker, visual on-chart session box rectangles, and `InpAllowLiveTrading = false` demo lock.

---

## Included Presets (`presets/`)

| Preset | Chart TF | Window (Server Time) | Mode | Best Pairs |
| :--- | :---: | :---: | :--- | :--- |
| `london_m15_closed_breakout.set` | `M15` | Box `00:00–07:00`, Trade `07:00–16:00` | Closed-Candle + H1 EMA200 + ADX | `EURUSDm`, `GBPUSDm`, `USDJPYm` |
| `london_m15_oco_stop_orders.set` | `M15` | Box `00:00–07:00`, Expiry `16:00` | OCO `BuyStop`/`SellStop` + Midpoint SL (`2.2R`) | `GBPUSDm`, `EURUSDm` |
| `ny_overlap_m15_breakout.set` | `M15` | Box `08:00–13:00`, Trade `13:00–19:00` | Closed-Candle NY Open Breakout | `EURUSDm`, `GBPUSDm`, `USDCADm`, `USDJPYm` |

> **Broker Timezone Note:** Check your broker's server timezone in MT5 **Market Watch** (`GMT+0` or `GMT+2/+3`). Adjust `InpRangeStartHour` / `InpRangeEndHour` so `RangeEnd` aligns with **07:00–08:00 London time**.
