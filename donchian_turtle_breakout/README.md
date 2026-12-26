# Donchian / Turtle Channel Breakout Bot (`DonchianTurtle_EA.mq5`)

A systematic **Donchian Channel / Turtle Trend-Following Expert Advisor** (`MagicNumber = 720200` base, `720201–720205` portfolio presets) implementing both **System 1 (`20`/`10`)** and **System 2 (`55`/`20`)** rules adapted for modern Forex and index execution.

> **Demo-First Safety Lock:** Defaults to `InpAllowLiveTrading = false` and refuses to initialize on real accounts unless explicitly enabled.

---

## Key Features

1. **System 1, System 2 & Custom Donchian Modes (`InpSystemMode`):**
   - **`TURTLE_SYS1_20_10`:** `20`-bar entry channel, `10`-bar opposite exit channel, plus optional **System 1 Winner-Skip Filter (`InpUseSys1WinnerSkip`)** with **55-bar Failsafe override** and automatic bar-count reset (`InpSkipResetBars`).
   - **`TURTLE_SYS2_55_20`:** `55`-bar entry channel, `20`-bar exit channel for macro trends.
   - **`TURTLE_CUSTOM`:** Any user-defined entry/exit channel periods.
2. **Anti-Wick Closed-Bar vs. Classic Intrabar Execution (`InpExecMode`):**
   - **`TURTLE_EXEC_BAR_CLOSE` (Default):** Evaluates closed bar `[1]` strictly against prior completed bars `[2 .. N+1]` (zero lookahead) with minimum candle-body confirmation.
   - **`TURTLE_EXEC_INTRABAR`:** Touch entry against completed bars `[1 .. N]`.
3. **Turtle Volatility (`N`) Unit Sizing & Controlled Pyramiding (`1..4` Units):**
   - Sizes each unit using `N = ATR(20)` and configurable hard stop (`InpStopATRMult × N`) + optional fixed R:R TP (`InpTPATRMult`).
   - Optional pyramiding (`InpMaxUnits = 1..4`) adds units every `+0.5 × N` in profit (`InpPyramidStepATR`) and synchronizes earlier units' stops (`InpSyncPyramidStops = true`).
4. **Regime, ADX & Volatility Compression/Expansion Filters:**
   - Macro `200 EMA` filter, optional `H4 EMA(20) > EMA(50)` alignment (`InpMacroUseH4EMA`), `ADX(14)` + rising ADX (`InpRequireRisingADX`), ATR expansion (`InpUseATRExpansion`), and prior-bar ATR squeeze compression (`InpUseATRCompression`).

---

## Included Presets (`8` `.set` files in `presets/`, all verified 1-to-1 with `.mq5` inputs)

| Preset | Magic | TF | System & Key Filters | Pyramiding / Risk | Best Pairs |
| :--- | :---: | :---: | :--- | :---: | :--- |
| `turtle_sys1_h1_single_unit.set` | `720200` | `H1` | System 1 (`20/10`) + Session Filter + Exit Channel Trail | `1` unit (`0.75%`) | `EURUSDm`, `GBPUSDm`, `USDJPYm`, `AUDUSDm` |
| `turtle_sys1_h4_pyramiding.set` | `720200` | `H4` | System 1 (`20/10`) + Winner-Skip + `55` Failsafe | Up to `3` units (`0.50%`) | `EURUSDm`, `GBPUSDm`, `USDJPYm` |
| `turtle_sys2_h4_macro_trend.set` | `720200` | `H4` | System 2 (`55/20`) Macro Trend Follower | Up to `2` units (`0.60%`) | Major & Cross FX |
| `turtle_sys1_h1_rr_single.set` | `720201` | `H1` | System 1 (`20/10`), `SL=1.5×N`, `TP=3.5×N` (`2.33R`) + Exit Trail | `1` unit (`0.30%`) | `EURUSDm`, `GBPUSDm`, `USDJPYm`, `AUDUSDm` |
| `turtle_sys2_h4_single.set` | `720202` | `H4` | System 2 (`55/20`), `SL=2.0×N`, `TP=4.0×N` (`2.0R`) + Exit Trail | `1` unit (`0.30%`) | Major & Cross FX, Indices |
| `turtle_sys1_h1_pure_rr2.set` | `720203` | `H1` | Pure `2.17R` Sys1 (`SL=1.5N`, `TP=3.25N`), Rising `ADX>=22`, no early exit clip | `1` unit (`0.25%`) | `USDJPYm`, `EURUSDm`, `GBPUSDm` |
| `turtle_h1_squeeze_rr2.set` | `720204` | `H1` | Volatility Squeeze (`ATR Comp <= 0.95` + H4 Macro `200 EMA`), `SL=1.5N`, `TP=3.3N` (`2.20R`) | `1` unit (`0.22%`) | `USDJPYm`, `USTECm` |
| `turtle_h1_strict_sqz_rr22.set` | `720205` | `H1` | Strict H4 Squeeze (`H4 EMA20/50 + Rising ADX>=22 + ATR Comp<=0.88 + Body>=0.35N`), `2.20R` | `1` unit (`0.22%`) | `USDJPYm`, `USTECm` |
