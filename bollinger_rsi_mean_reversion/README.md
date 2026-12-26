# Bollinger Bands + RSI + Low-ADX Mean-Reversion Bot (`BollingerRSI_MeanRev_EA.mq5`)

A regime-filtered **Mean-Reversion Expert Advisor** (`MagicNumber = 730300`) designed to capture rotational range profits during the ~65–70% of market hours when Forex pairs consolidate, directly diversifying trend-following and breakout systems.

---

## How It Avoids Classic Mean-Reversion Blowups

Naive Bollinger/RSI bots lose money when they fade genuine breakouts, news spikes, or midnight rollover spread expansions. `BollingerRSI_MeanRev_EA.mq5` enforces **6 independent regime & tail-risk guards** before any fade is allowed:

1. **Low-ADX & Anti-Surge Filter:** Requires `ADX(14) <= InpMaxADX` (default `23.0`) **and** blocks entries if ADX surged more than `InpMaxADXSurge` (`+4.0`) over the prior 2 bars (early breakout acceleration).
2. **Bollinger Bandwidth Bounds:** Skips microscopic dead squeezes (`< 1.8× ATR`, where spread eats the reversion target) and runaway volatility expansions (`> 6.5× ATR`).
3. **200-EMA Macro Drift Guard:** Measures `200 EMA` drift over `InpMacroSlopeBars` (`10` bars) and blocks counter-trend fades when the macro trend is sloping steeply against the trade, or when price is stretched `> 6× ATR` from the `200 EMA`.
4. **News / Impulse Candle Guard:** Blocks entries whenever the signal candle's high-low range exceeds `2.5× ATR` (e.g., CPI / NFP / central-bank vertical bars).
5. **Rollover Blackout (`23:00–01:00` Server Time):** Suspends both new entries and tick-based exits during daily bank rollover spread widening.
6. **Spread-to-Target Ratio Guard:** Requires at least `InpMinTargetPips` distance to the Bollinger Middle Band and skips any setup where current spread exceeds `22%` of the expected reversion distance.

---

## Entry & Dynamic Mean-Exit Mechanics

- **Entry Modes (`InpEntryMode`):**
  - **`MR_ENTRY_BAND_REENTRY` (Default):** Waits for price to pierce the outer Bollinger Band with oversold/overbought `RSI(14)` (`<= 30` / `>= 70`) and **close back inside the band** with a directional reversal candle (`close < middle` for Buy, `close > middle` for Sell).
  - **`MR_ENTRY_WICK_REJECTION`:** Enters on an outer-band pierce + RSI extreme with a rejection wick `>= 35%` of total candle range.
- **Dynamic Target Modes (`InpTPMode`):**
  - **`MR_TP_DYNAMIC_MIDBAND` (Default):** Exits cleanly as soon as live price reverts to the `20 SMA` Bollinger Middle Band (while keeping an emergency hard TP on the broker server).
  - **`MR_TP_OPPOSITE_BAND`:** Targets full range rotation to the opposite outer band, locking Break-Even as soon as price reaches the Middle Band.
  - **`MR_TP_FIXED_ATR`:** Fixed `ATR` multiple Take Profit.
- **Time-Stop (`InpMaxHoldBars`):** Automatically closes stagnant trades that fail to revert within `16–24` bars so capital isn't trapped before a regime shift.

---

## Included Presets (`presets/`, 5 Total Presets)

| Preset | Chart TF | Target Mode | Session | Best Pairs |
| :--- | :---: | :--- | :--- | :--- |
| `meanrev_m15_reentry_midband.set` | `M15` | Dynamic Middle Band (`20`-bar Time-Stop) | All day (excl. `23:00–01:00` rollover) | `EURUSDm`, `GBPUSDm`, `AUDUSDm`, `EURGBPm` |
| `meanrev_h1_swing_range.set` | `H1` | Opposite Band (`2.2σ`) + Mid-Band Break-Even | Swing (`24`-bar Time-Stop) | `EURUSDm`, `EURGBPm`, `AUDNZDm`, `USDCHFm` |
| `meanrev_m15_asian_quiet.set` | `M15` | Dynamic Middle Band + Auto-Flatten at `07:00` | `21:00–07:00` Pre-London Quiet Range | `EURUSDm`, `GBPUSDm`, `AUDUSDm` |
| `meanrev_h1_fixed_rr15.set` | `H1` | **`MR_TP_FIXED_ATR` (`TP > SL`: `SL=1.30×ATR`, `TP=2.10×ATR`, `Magic 730301`, `0.25%` risk)** | All day (excl. `23:00–01:00` rollover) | `EURUSDm`, `EURGBPm`, `AUDNZDm`, `USDCHFm` |
| `meanrev_h1_range_rr21.set` | `H1` | **`MR_TP_FIXED_ATR` (`2.15R`: `SL=1.30×ATR`, `TP=2.80×ATR`, `MaxHold=0`, `Magic 730302`, `0.22%` risk)** | All day (excl. `23:00–01:00` rollover) | `EURGBPm` |
