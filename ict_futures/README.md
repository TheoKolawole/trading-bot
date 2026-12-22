# ICT Futures & Index/Gold CFD Models (Silver Bullet & ICT 2022 Mentorship)

Purpose-built **MQL5 Expert Advisors (`v1.22`)** translating **ICT Silver Bullet** and the **ICT 2022 Mentorship Model** specifically for **Futures (`NQ`/`MNQ`, `ES`/`MES`, `YM`, `GC`/`MGC`, `CL`)** and **Futures-tracking Index & Metal CFDs (`USTECm`, `US500m`, `US30m`, `XAUUSDm`, `USOILm`)** — featuring true `17:00-NY` `PDH/PDL`, same-day `ONH/ONL` & `09:30` Opening Range isolation, chart-TF or MTF structural swings & `EQH`/`EQL`, Index `SMT` divergence (`USTEC`<->`US500`), ICT Macro windows, unswept `DOL` & major barrier guards, Order Block confluence (`InpRequireOBConfluence`), session-scoped HTF bias (`InpEnforceBiasInNYPMOnly`), calibrated retest anti-chase, Smart 2-Tier News filtering (ignoring `EIA Crude Oil` on Equity Indices), and pre-EOD entry cutoffs.

> **Demo-First Safety Lock:** Both EAs default to `InpAllowLiveTrading = false` and refuse to initialize on real accounts until validated in Strategy Tester and Demo forward-testing.

---

## Why Separate From Forex ICT (`ict_forex/`)?

1. **Handle / Tick Unit Engine (`FUT_UNIT_HANDLES` = `1.00` pt, `FUT_UNIT_TICKS` = `TickSize`):** Replaces Forex pip math with index handles/dollars (`15` handles on NQ/USTEC, `5` handles on ES/US500 and Gold/XAUUSD) plus ATR ceilings (`InpMaxSLATR`) that automatically scale across low- and high-VIX regimes.
2. **CME / NYSE Equity Liquidity Pools:** Tracks **Overnight Globex High/Low (`ONH/ONL`, `18:00–09:30 NY`)**, **09:30 Opening Range / Judas Swing (`ORH/ORL`, `09:30–10:00 NY`)**, **NY AM (`09:30–12:00 NY`)**, **NY Lunch (`12:00–13:30 NY`)**, **London (`02:00–05:00 NY`)**, **PDH/PDL**, **PWH/PWL**, and confirmed fractal swings.
3. **Futures Session Controls & Prop-Firm EOD Rules:**
   - Skips the `09:30` opening-bell spike (`09:35 NY` start) and strictly skips choppy **NY Lunch (`12:00–13:30 NY`)**.
   - **Mandatory EOD Flatten (`16:45 NY` default):** Closes all open positions and cancels pending orders before CME daily maintenance (`17:00 NY`) / overnight gap exposure.
   - Optional **Daily Profit Lock (`InpDailyProfitLockPct`)** alongside **Daily Loss Circuit Breaker (`2.0%`)** and consecutive-loss pause (`2`).
   - Supports **NY `08:30` Macro Open** and **NY `09:30` RTH Equity Open** bias levels alongside `H1`/`H4` EMA bias.
4. **Confirmed Retest-Close Default:** Defaults to `FUT_ENTRY_RETEST_CLOSE` + `FUT_SL_SWEEP_EXTREME` (proven in backtesting to avoid blind limit-order adverse selection), with `FUT_ENTRY_LIMIT_ORDER` selectable via input.

---

## Files & Presets

```text
ict_futures/
├── include/ICTFutures/
│   ├── ICTFutures_Time.mqh      # Exact NY DST, Silver Bullet, Futures Killzones, 08:30/09:30/00:00 reference opens
│   ├── ICTFutures_Structure.mqh # ONH/ONL, ORH/ORL, NYAM, Lunch, London, PDH/PDL, Sweeps, MSS, FVG, P/D & OTE
│   ├── ICTFutures_Risk.mqh      # Handle/Tick unit engine, contract/lot sizing, Partial TP, BE, EOD flatten & guards
│   └── ICTFutures_NewsFilter.mqh # Native MT5 Economic Calendar high-impact news blackout + shared FILE_COMMON CSV cache
├── src/
│   ├── ICT_Futures_SilverBullet_EA.mq5  # Magic 630200
│   └── ICT_Futures_2022_EA.mq5          # Magic 640200
├── presets/
│   ├── fut_sb_nq_ustec_m5_retest.set       # Nasdaq-100 (USTECm / NQ / MNQ) Silver Bullet M5
│   ├── fut_sb_es_us500_m5_retest.set       # S&P 500 (US500m / ES / MES) Silver Bullet M5
│   ├── fut_sb_gold_xau_m5_retest.set       # Gold (XAUUSDm / GC / MGC) Silver Bullet M5
│   ├── fut_ict2022_nq_ustec_m5_retest.set  # Nasdaq-100 ICT 2022 Model M5
│   ├── fut_ict2022_es_us500_m5_retest.set  # S&P 500 ICT 2022 Model M5
│   └── fut_ict2022_gold_xau_m5_retest.set  # Gold ICT 2022 Model M5
└── README.md
```

Deploy via the root script:

```bash
cd /opt/trading-bot
./scripts/deploy_eas.sh ict_futures
```

---

## High-Impact Economic News Blackout Filter (`ICTFutures_NewsFilter.mqh`)

Both Futures ICT EAs include an integrated **native MT5 Economic Calendar blackout filter** (`InpUseNewsFilter = true` by default — zero external DLLs or WebRequest URLs required):

- **Default Window:** Blocks new entries and retest confirmations **`30` minutes before** (`InpNewsMinsBefore`) and **`15` minutes after** (`InpNewsMinsAfter`) **High-Impact** events (CPI, NFP, FOMC, PPI, ISM, GDP). Optional Medium-impact filtering via `InpIncludeMediumNews`.
- **Automatic Currency Detection:** Automatically maps US indices & metals (`USTECm`, `US500m`, `US30m`, `XAUUSDm`, `NQ`, `ES`, `GC`, `CL`) to **`USD`** (and `DE40`/`DAX` → `EUR`, `UK100` → `GBP`, `JP225` → `JPY`), or override via `InpNewsCurrencies`.
- **Pre-News Risk Management:** Cancels pending limit/retest setups on blackout (`InpCancelPendingOnNews = true`), with optional forced exit of open positions (`InpCloseOpenBeforeNews = false` by default).
- **Strategy Tester Historical Cache (`FILE_COMMON`):** Attach any updated ICT EA once to a live/demo chart to auto-export MT5's historical calendar (`2020–present`) to `Common\Files\mt5_high_impact_news.csv` (shared seamlessly with Strategy Tester agents via `O(log N)` binary search).

---

## Broker Timezone Quick Reference

| Broker | `InpBrokerBaseGMTOffset` | `InpBrokerDSTMode` |
| :--- | :---: | :---: |
| **Exness (`USTECm`, `US500m`, `XAUUSDm`)** *(Default)* | `0` | `FUT_DST_NONE` (`0`) |
| **EET / US-Aligned CFD Brokers (FTMO, IC Markets, Eightcap)** | `2` | `FUT_DST_US` (`1`) |
| **US Eastern MT5 Futures Brokers** | `-5` | `FUT_DST_US` (`1`) |
| **US Central (CME) MT5 Futures Brokers** | `-6` | `FUT_DST_US` (`1`) |

---

## Verified Strategy Tester Performance (`v1.22`, `M5`, `$10,000` Account, `0.75%` Risk)

- **IS Window (24m):** `2023.12.21 – 2025.12.20`
- **OOS Window (12m):** `2025.12.21 – 2026.12.20`
- **Exness-MT5Trial9 `USTECm` Tick Note:** Real ticks (`Model=4`) on `USTECm` begin on `2026.12.11` for 2026 (MetaTester `Core 1` disconnects across `2025.12.21–2026.12.10` under `Model=4`), so `USTECm` 12m OOS is verified on `Model=1` (`1 minute OHLC`, `100.0%` history quality) plus `Model=4` over `2026.12.11–2026.12.20` (`100.0%` history quality).

| Preset | Symbol | Model | IS Trades | IS WR | IS PF | IS EqDD | IS Net | OOS Trades | OOS WR | OOS PF | OOS EqDD | OOS Net |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `fut_ict2022_es_us500_m5_retest.set` | `US500m` | `Model=4` | `109` (`4.54/mo`) | `63.30%` | `1.74` | `4.80%` | `+$2,504.08` | `87` (`7.25/mo`) | `67.82%` | `1.53` | `5.91%` | `+$1,120.27` |
| `fut_sb_es_us500_m5_retest.set` | `US500m` | `Model=4` | `83` (`3.46/mo`) | `61.45%` | `1.59` | `4.02%` | `+$1,524.15` | `49` (`4.08/mo`) | `71.43%` | `2.14` | `3.30%` | `+$1,119.46` |
| `fut_sb_nq_ustec_m5_retest.set` | `USTECm` | `Model=4` (IS / Dec) | `62` (`2.58/mo`) | `64.52%` | `1.52` | `5.81%` | `+$875.42` | `2` *(12.11–12.20)* | `100.00%` | `—` | `0.86%` | `+$244.74` |
| `fut_sb_nq_ustec_m5_retest.set` | `USTECm` | `Model=1` | `62` (`2.58/mo`) | `64.52%` | `1.58` | `5.80%` | `+$980.46` | `30` (`2.50/mo`) | `66.67%` | `1.73` | `3.95%` | `+$558.20` |
| `fut_ict2022_nq_ustec_m5_retest.set` | `USTECm` | `Model=4` (IS / Dec) | `65` (`2.71/mo`) | `63.08%` | `1.44` | `6.48%` | `+$819.72` | `2` *(12.11–12.20)* | `100.00%` | `—` | `0.86%` | `+$237.88` |
| `fut_ict2022_nq_ustec_m5_retest.set` | `USTECm` | `Model=1` | `65` (`2.71/mo`) | `63.08%` | `1.52` | `6.46%` | `+$967.93` | `32` (`2.67/mo`) | `65.62%` | `1.59` | `2.75%` | `+$488.65` |
