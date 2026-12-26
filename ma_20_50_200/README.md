# Moving Average 20/50/200, Multi-Timeframe Pullback & Portfolio MA Suite

Three native, non-repainting **MQL5 Expert Advisors** targeting single-symbol swing trend continuation (`MA_20_50_200_EA`), intraday multi-timeframe trend pullbacks (`MTF_TrendPullback_EA`), and native multi-symbol portfolio trend execution (`PortfolioMA_EA`).

> **Demo-First Safety Lock:** All EAs default to `InpAllowLiveTrading = false` and refuse to initialize on real accounts until explicitly enabled after Strategy Tester and Demo forward-testing.

---

## Files & Presets (`48` `.set` files total)

```text
ma_20_50_200/
├── src/
│   ├── MA_20_50_200_EA.mq5         # Magic 2050200 (2050201–2050202) — Single-TF 20/50/200 MA (5 presets)
│   ├── MTF_TrendPullback_EA.mq5    # Magic 515200  (515201–515203) — Multi-TF H1/H4 -> M5/M15/H1 (6 presets)
│   └── PortfolioMA_EA.mq5          # Magic 2050210 (2050211–2050247) — Native Multi-Symbol 20/50/200 Portfolio (37 presets)
└── presets/                        # 48 presets total (all verified 1-to-1 with .mq5 inputs)
```

### 1. Frozen Option B Portfolio Selection
- **`pma_h1_top6_r20_rr24.set`** (`PortfolioMA_EA.mq5`, `Magic 2050247`, `H1`): Frozen IS portfolio sleeve — Top-6 clean non-`EURJPYm` FX pairs (`USDJPYm`, `NZDUSDm`, `USDCADm`, `GBPUSDm`, `AUDJPYm`, `USDCHFm`), `07:00–19:00` UTC, `20/50/200` EMA + `FastSlope`, `ADX >= 23`, `H4 20/50` + `D1 EMA(50)` alignment, `SL=1.5 ATR`, `TP=3.6 ATR` (`2.40R`), zero BE/partial/trail, `0.20%` risk per trade, `MaxGlobal=4`, `MaxPerCcy=2`.

---

## Strategy Overview

### `MA_20_50_200_EA.mq5` (`Magic 2050200`, `5` presets)
- Supports **Trend-Filtered Crossover**, **Triple Alignment**, and **Pullback-to-MA** modes on `20/50/200` EMA/SMA with `ADX(14)` filter, ATR/fixed SL & TP, ATR-scaled Break-Even & Trailing Stop, equity `%` risk sizing (`BotBridge_PipSize`), spread filter, daily loss circuit breaker, and `15m`-bucket tester equity CSV export (`InpTesterEquityFile`).

| Preset | Magic | TF | Summary |
| :--- | :---: | :---: | :--- |
| `eurusd_h1_default.set` | `2050200` | `H1` | Default H1 demo preset |
| `h4_option1_crossover.set` | `2050200` | `H4` | H4 trend-filtered crossover |
| `h4_option2_pullback_adx.set` | `2050200` | `H4` | Pullback-to-MA + ADX >= 20 + ATR trail |
| `ma_h1_trend_rr2.set` | `2050201` | `H1` | TP>SL H1 crossover candidate (`2.0R`, `0.30%` risk) |
| `ma_h1_pullback_rr2.set` | `2050202` | `H1` | TP>SL H1 pullback + ADX candidate (`2.17R`, `0.30%` risk) |

### `MTF_TrendPullback_EA.mq5` (`Magic 515200`, `6` presets)
- **Higher-Timeframe Trend (`H1`/`H4`, closed bars `[1]`/`[2]`):** `20/50/200` EMA stack, fast-EMA slope, `Close` vs `50` EMA, and `ADX(14)`.
- **Execution Timeframe (`M5`, `M15`, or `H1`):** Pullback-to-EMA + RSI dip, LTF EMA crossover, or hybrid trigger with spread-to-SL guard, daily trade cap, consecutive-loss pause, and `2.5%` daily loss circuit breaker.

| Preset | Magic | TFs | Summary |
| :--- | :---: | :---: | :--- |
| `mtf_m15_h1_3pair.set` | `515200` | `M15 <- H1` | Default M15 pullback + H1 20/50/200 trend |
| `mtf_m15_h1_cross.set` | `515200` | `M15 <- H1` | M15 9/21 EMA cross filtered by H1 trend |
| `mtf_m5_h1_single.set` | `515200` | `M5 <- H1` | M5 execution + H1 trend single-pair setup |
| `mtf_m15_h1_rr2.set` | `515201` | `M15 <- H1` | TP>SL M15 pullback+RSI (`2.25R`, `0.30%` risk) |
| `mtf_m15_h1_cross_rr2.set` | `515202` | `M15 <- H1` | TP>SL M15 9/21 cross (`2.33R`, `0.30%` risk) |
| `mtf_h1_h4_cross_rr22.set` | `515203` | `H1 <- H4` | H4 trend -> H1 9/21 EMA cross (`2.20R`, `06–20` UTC, no BE/trail) |

### `PortfolioMA_EA.mq5` (`Magic 2050210` base, `37` presets)
- Native single-chart multi-symbol scanner enforcing per-symbol, per-currency net directional (`InpMaxPerCurrency`), and global position (`InpMaxGlobalPositions`) caps, strict `TP > SL`, closed-bar `ADX/DI`, optional `H4` (`InpUseHTFTrendFilter`) and `D1 EMA` (`InpUseD1TrendFilter`, `InpD1EMAPeriod`) trend alignment, and optional `Common\Files` news blackout.

| Preset | Magic | TF | Summary |
| :--- | :---: | :---: | :--- |
| `pma_h1_16pair_rr2.set` | `2050211` | `H1` | 16-pair 20/50/200 cross (`2.0R`, `MaxPerCcy=2`) |
| `pma_h1_16pair_strict.set` | `2050212` | `H1` | 16-pair strict (`ADX>=24`, `RisingADX`, `H4 20/50`, `2.17R`) |
| `pma_m30_16pair_h4align.set` | `2050213` | `M30` | 16-pair M30 + H4 stack (`2.0R`, `0.20%` risk) |
| `pma_h1_curated_rr2.set` | `2050214` | `H1` | Curated 9 FX pairs (`2.0R`, `0.22%` risk) |
| `pma_h1_curated_be.set` | `2050215` | `H1` | Curated 9 FX + `XAUUSDm` (`2.5R` + late BE/trail) |
| `pma_m30_curated_h1align.set` | `2050216` | `M30` | Curated 10-symbol M30 + H1 align (`2.0R`, `0.18%` risk) |
| `pma_m15_curated_h1align.set` | `2050217` | `M15` | Curated 10-symbol M15 + H1 align (`2.20R` + BE) |
| `pma_h1_all26_scan.set` | `2050218` | `H1` | Round 3 broad 22-symbol scan |
| `pma_h1_fast12_30_h4.set` | `2050219` | `H1` | Fast `12/30/200` + H4 20/50 + BE (`2.20R`) |
| `pma_h1_strict_curated.set` | `2050220` | `H1` | Curated 11-symbol + H4 20/50 + BE (`2.20R`) |
| `pma_h1_10_25_strict.set` | `2050221` | `H1` | Strict `10/25/150` + H4 20/50 + `RisingADX>=24` (`2.20R`) |
| `pma_h1_scan_fx10.set` | `2050222` | `H1` | Round 4 10-cross FX scan (`2.0R`) |
| `pma_h1_scan_idx8.set` | `2050223` | `H1` | Round 4 8-symbol indices & silver scan (`2.0R`) |
| `pma_h1_top8_hi_be.set` | `2050224` | `H1` | Top-8 FX + H4 20/50 + late BE (`2.50R`) |
| `pma_h1_agrade_rr22.set` | `2050225` | `H1` | Top-6 FX + H4 20/50 (`2.20R`, no BE/trail) |
| `pma_h1_agrade_nofilter.set` | `2050226` | `H1` | Top-7 FX without H4/slope filter (`2.20R`) |
| `pma_h1_strict_top7.set` | `2050227` | `H1` | Strict Top-7 FX (`ADX>=24`, `RisingADX`, `H4 20/50`, `2.20R`) |
| `pma_h1_top5_rr22.set` | `2050228` | `H1` | Top-5 FX + H4 20/50 (`ADX>=23`, `2.20R`, no BE/trail) |
| `pma_h1_strict_top6.set` | `2050229` | `H1` | Strict Top-6 FX (`ADX>=23`, `RisingADX`, `H4 20/50`, `2.20R`) |
| `pma_h4_agrade_rr22.set` | `2050230` | `H4` | H4 20/50/200 12-symbol portfolio (`ADX>=20`, `2.20R`) |
| `pma_h1_top4_24h_rr22.set` | `2050231` | `H1` | Top-4 FX 24h (`H4 20/50`, `ADX>=23`, `2.20R`) |
| `pma_h1_elite6_rr22.set` | `2050232` | `H1` | Elite-6 FX (`06–20` UTC, `ADX>=24`, `H4 20/50`, `2.20R`) |
| `pma_h1_pullback_h4_rr22.set` | `2050233` | `H1` | Elite-6 H4-aligned pullback to 20 EMA (`EntryMode=2`, `2.20R`) |
| `pma_h1_top6_noej_rr22.set` | `2050234` | `H1` | Non-EURJPY Top-6 FX (`USDJPY/NZDUSD/GBPUSD/USDCAD/AUDJPY/CHFJPY`) + H4 + D1 EMA50 (`2.20R`) |
| `pma_h1_strict_noej_rr22.set` | `2050235` | `H1` | Non-EURJPY Top-6 FX + H4 full stack `20>50>200` (`ADX>=20`, `2.20R`) |
| `pma_h1_idx_h4align_rr22.set` | `2050236` | `H1` | Indices & Silver 24h (`USTEC/DE30/UK100/JP225/US500/XAGUSD`) + H4 + D1 (`2.20R`) |
| `pma_h1_top5_noej_rr22.set` | `2050237` | `H1` | Non-EURJPY/CHFJPY Top-5 FX + H4 + D1 EMA50 (`ADX>=23`, `2.20R`) |
| `pma_h1_scan18_rr22.set` | `2050238` | `H1` | Uncapped 18-pair FX scan (`MaxGlobal=0`, `MaxPerCcy=0`) + H4 + D1 (`2.20R`) |
| `pma_h1_xau_rr22.set` | `2050239` | `H1` | `XAUUSDm` 24h + H4 + D1 EMA50 (`ADX>=23`, `2.20R`, zero swap) |
| `pma_m30_top5_h4d1_rr22.set` | `2050240` | `M30` | M30 Top-5 + H4 + D1 EMA50 (`ADX>=25`, `Cooldown=8`, `2.20R`) |
| `pma_h1_12_30_top5_rr22.set` | `2050241` | `H1` | Fast `12/30/200` Top-5 + H4 + D1 EMA50 (`ADX>=23`, `2.20R`) |
| `pma_h1_scan9a_rr22.set` | `2050242` | `H1` | Uncapped 9-pair FX scan A (`EURUSD..GBPCAD`) + H4 + D1 (`2.20R`) |
| `pma_h1_scan9b_rr22.set` | `2050243` | `H1` | Uncapped 9-pair FX scan B (`GBPCHF..CADJPY`) + H4 + D1 (`2.20R`) |
| `pma_h1_top5_0620_rr22.set` | `2050244` | `H1` | Top-5 FX extended `06–20` UTC (`ADX>=22`) + H4 + D1 (`2.20R`) |
| `pma_h1_top5_rr24.set` | `2050245` | `H1` | Top-5 FX (`07–19` UTC, `ADX>=23`) + H4 + D1 at **`2.40R`** (`SL=1.5/TP=3.6`) |
| `pma_h1_top6_rr24.set` | `2050246` | `H1` | Top-6 FX (Top-5 + `USDCHFm`) + H4 + D1 at **`2.40R`** (`0.22%` risk) |
| **`pma_h1_top6_r20_rr24.set`** | **`2050247`** | **`H1`** | **Frozen IS Option B Sleeve:** Top-6 FX (Top-5 + `USDCHFm`) + H4 + D1 at **`2.40R`** (`0.20%` risk) |

---

## Deployment & Backtesting

Deploy and compile using the unified root script (see root [`README.md`](../README.md) for Docker/VPS setup and noVNC access):

```bash
cd /opt/trading-bot
./scripts/deploy_eas.sh ma_20_50_200
```

In MT5 **Strategy Tester** (`Ctrl + R`), load any preset from `presets/` via **Inputs → Right-Click → Load**, test over 3+ years with **Forward = `1/3`**, and validate final candidates using **`Every tick based on real ticks`**.
