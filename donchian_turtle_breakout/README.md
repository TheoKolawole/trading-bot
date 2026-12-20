# Donchian / Turtle Channel Breakout Bot (`DonchianTurtle_EA.mq5`)

A systematic **Donchian Channel / Turtle Trend-Following Expert Advisor** (`MagicNumber = 720200`) implementing both **System 1 (`20`/`10`)** and **System 2 (`55`/`20`)** rules adapted for modern Forex execution.

---

## Why Donchian / Turtle Complements Moving Average Bots

- **Zero Moving-Average Crossover Lag:** Enters directly on structural price breakouts above the prior `20`-bar or `55`-bar high/low rather than waiting for two lagging averages to cross after a large portion of the move has already occurred.
- **Uncapped Asymmetric Winners:** Instead of capping trends at a fixed Take Profit, positions ride the entire macro move while trailing a server-side Stop Loss along the opposite `10`-bar or `20`-bar Donchian exit channel.

---

## Key Features

1. **System 1, System 2 & Custom Donchian Modes (`InpSystemMode`):**
   - **`TURTLE_SYS1_20_10`:** `20`-bar entry channel, `10`-bar opposite exit channel, plus optional authentic **System 1 Winner-Skip Filter (`InpUseSys1WinnerSkip`)** with **55-bar Failsafe override** and automatic deadlock-proof bar-count reset (`InpSkipResetBars`).
   - **`TURTLE_SYS2_55_20`:** `55`-bar entry channel, `20`-bar exit channel for major multi-week macro trends.
   - **`TURTLE_CUSTOM`:** Any user-defined entry/exit channel periods.
2. **Anti-Wick Closed-Bar vs. Classic Intrabar Execution (`InpExecMode`):**
   - **`TURTLE_EXEC_BAR_CLOSE` (Default):** Evaluates closed bar `[1]` strictly against prior completed bars `[2 .. N+1]` (zero lookahead) with minimum candle-body confirmation to filter false liquidity sweeps.
   - **`TURTLE_EXEC_INTRABAR`:** Classic Richard Dennis / Curtis Faith touch entry against completed bars `[1 .. N]`.
3. **Turtle Volatility (`N`) Unit Sizing & Controlled Pyramiding (`1..4` Units):**
   - Sizes each unit using `N = ATR(20)` and an initial hard stop of `2.0 × N`.
   - Optional pyramiding (`InpMaxUnits = 1..4`) adds units every `+0.5 × N` in profit (`InpPyramidStepATR`) and **synchronizes earlier units' Stop Losses** (`InpSyncPyramidStops = true`) up/down to the newest unit's `2N` stop so combined worst-case risk stays bounded.
4. **Server-Side Donchian Trailing Stop:**
   - `InpTrailHardSLToExitChannel = true` continuously updates the broker-side `POSITION_SL` along the `10`/`20`-bar exit channel, protecting open profits even during network outages.
5. **Modern Forex Regime Filters:**
   - `200 EMA` macro trend filter, `ADX(14)` momentum filter, and **ATR Volatility Expansion (`ATR[1] / AvgATR >= 1.00`)** to avoid dead-market false breakouts.

---

## Included Presets (`presets/`)

| Preset | Chart TF | System | Pyramiding | Best Pairs |
| :--- | :---: | :--- | :---: | :--- |
| `turtle_sys1_h1_single_unit.set` | `H1` | System 1 (`20/10`) + Session Filter | `1` unit (`0.75%` risk) | `EURUSDm`, `GBPUSDm`, `USDJPYm`, `AUDUSDm` |
| `turtle_sys1_h4_pyramiding.set` | `H4` | System 1 (`20/10`) + Winner-Skip + `55` Failsafe | Up to `3` units (`0.50%`/unit) | `EURUSDm`, `GBPUSDm`, `USDJPYm` |
| `turtle_sys2_h4_macro_trend.set` | `H4` | System 2 (`55/20`) Macro Trend | Up to `2` units (`0.60%`/unit) | Major & Cross Forex Pairs |
