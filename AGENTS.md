# AGENTS.md — Project Documentation for AI Agents

Read this first. It gives the full picture of the repository. Per-strategy details are in each folder's `README.md`. The source of truth is always the `.mq5` code.

## 1. What this project is

A suite of **15 trading MQL5 Expert Advisors** (+ `Dashboard_Bridge_EA`, **16 EAs total**) with **198 `.set` presets** (`197` trading + `1` Bridge) for MetaTrader 5 (forex, index CFDs, gold, and futures). They run in a **Docker container** (Ubuntu 22.04 + WineHQ Staging + MT5 + Xvfb/x11vnc/noVNC) on a Linux VPS, paired with a FastAPI Command Center (`dashboard/`) and headless Lab Strategy Tester tooling (`scripts/lab_tester/` + `tests/test_lab_tester.py`).

Broker symbols seen in the presets and docs use an Exness-style suffix (e.g. `GBPUSDm`, `USDJPYm`).

## 2. Repository layout

```text
trading-bot/
├── README.md                 Human deployment guide (VPS, noVNC, backtesting advice)
├── AGENTS.md                 This file
├── docs/
│   ├── README.md             Master documentation index
│   ├── SYSTEM_DOCUMENTATION.md  Full natural + technical system manual (ICT setups, rules, migration)
│   ├── TRADING_GUIDE.md      Human go-to reference for EAs, .set presets & ICT input dictionary
│   └── AGENT_SETUP_SPEC.md   Full step-by-step setup & deployment specification for AI agents (Phases 0-7 + gates)
├── docker-compose.yml        Service mt5-wine / container forex-mt5-suite
├── .env.example              TZ, VNC_PASSWORD, CPU/MEM limits, MT5 installer
├── docker/Dockerfile         Ubuntu 22.04, winehq-staging 12.0~rc3 (pinned and held), noVNC v1.5.0, user `trader` (uid 1000)
├── docker/start.sh           Xvfb :99 → fluxbox → x11vnc → websockify/noVNC → MT5 /portable watchdog; SIGTERM cleanup via wineserver -k
├── scripts/
│   ├── setup_vps.sh          One-shot VPS bootstrap: installs Docker, writes .env, tunes limits, builds, deploys
│   ├── deploy_eas.sh         Compiles EAs with MetaEditor and installs presets (all, or one folder as argument)
│   ├── backup_mt5.sh         Archives MT5 config, profiles, presets and logs
│   └── lab_tester/           Headless Lab Strategy Tester (`run_tester.py`, `parse_report.py`, `aggregate_portfolio.py`)
├── tests/                    Python unit tests (`test_lab_tester.py`) for parser, runner & portfolio aggregator
├── installers/               Optional broker-specific mt5setup.exe
├── bridge/                   Dashboard_Bridge_EA (Magic 900001) + shared include/BotBridge/BotBridge.mqh
├── dashboard/                FastAPI + SQLite + WebSocket Command Center (Performance, EA Pause/Start, Trade Desk & Logs)
├── ma_20_50_200/             MA_20_50_200_EA + MTF_TrendPullback_EA + PortfolioMA_EA (48 presets)
├── session_range_breakout/   SessionRangeBreakout_EA (19 presets)
├── donchian_turtle_breakout/ DonchianTurtle_EA (8 presets)
├── bollinger_rsi_mean_reversion/ BollingerRSI_MeanRev_EA (5 presets)
├── portfolio_meanrev/        PortfolioMeanRev_EA + PortfolioBreakout_EA (41 presets)
├── apex_multi_asset/         ApexMultiAsset_EA (10 presets)
├── apex_multi_regime/        ApexMultiRegime_EA + ApexPortfolio_EA (52 presets)
├── ict_forex/                ICT_Forex_SilverBullet_EA + ICT_Forex_2022_EA + include/ICTForex/*.mqh (8 presets)
└── ict_futures/              ICT_Futures_SilverBullet_EA + ICT_Futures_2022_EA + include/ICTFutures/*.mqh (6 presets)
```

Each strategy folder contains only strategy assets: `src/` (`.mq5` files), `presets/` (`.set` files), `README.md`, and optionally `include/` (shared `.mqh` modules). All Docker, Compose, and deploy/backup scripts live once at the repository root.

## 3. EA catalogue (15 trading / 16 total)

| EA | Magic | Regime | TFs | Presets (197 trading / 198 with Bridge) |
|---|---|---|---|---|
| `ma_20_50_200/src/MA_20_50_200_EA.mq5` | 2050200–2050202 | Trend crossover, triple alignment, pullback to MA (20/50/200) with ADX filter | H1, H4 | `5` presets (`eurusd_h1_default`, `h4_option1_crossover`, `h4_option2_pullback_adx`, `ma_h1_pullback_rr2`, `ma_h1_trend_rr2`) |
| `ma_20_50_200/src/MTF_TrendPullback_EA.mq5` | 515200–515203 | H1 trend (EMA stack, slope, ADX≥20) → M5/M15 trigger (pullback+RSI, LTF EMA cross, or hybrid) | M5, M15 | `6` presets (`mtf_m15_h1_3pair`, `mtf_m15_h1_cross`, `mtf_m5_h1_single`, `mtf_m15_h1_cross_rr2`, `mtf_m15_h1_rr2`, `mtf_h1_h4_cross_rr22`) |
| `ma_20_50_200/src/PortfolioMA_EA.mq5` | 2050211–2050247 | Native multi-symbol H1/H4/D1 20/50/200 EMA crossover & pullback portfolio (`.mq5` base `2050210`) | M15, M30, H1 | `37` presets (`pma_*`, incl. frozen IS `pma_h1_top6_r20_rr24`) |
| `session_range_breakout/src/SessionRangeBreakout_EA.mq5` | 710100–710116 | Asian or pre-NY box → London/NY breakout (closed-bar or OCO stop orders) | M15 | `19` presets (`london_*`, `ny_*`, `srb_*`, incl. frozen IS `srb_ny_ustec_pure_rr22`) |
| `donchian_turtle_breakout/src/DonchianTurtle_EA.mq5` | 720200–720205 | Turtle System 1 (20/10) and System 2 (55/20), ATR units, pyramiding | H1, H4 | `8` presets (`turtle_*`) |
| `bollinger_rsi_mean_reversion/src/BollingerRSI_MeanRev_EA.mq5` | 730300–730302 | Bollinger + RSI mean reversion in low-ADX ranges | M15, H1 | `5` presets (`meanrev_*`) |
| `portfolio_meanrev/src/PortfolioMeanRev_EA.mq5` | 740400–740437 | Native multi-symbol BB/RSI + sweep-in-trend + H1 trend pullback, currency/global caps, calibrated R:R | M15, M30, H1 | `26` presets (`portfolio_mr_*`, `pmr_*`, incl. frozen IS `pmr_h1_gbpusd_pb_rr22`, `pmr_m30_sweep_top5_rr23`, `pmr_h1_sweep_top4_rr23`) |
| `portfolio_meanrev/src/PortfolioBreakout_EA.mq5` | 740410–740431 | Native multi-symbol Keltner/BB squeeze breakout with HTF ADX/EMA alignment | M30, H1 | `15` presets (`pbrk_*`, incl. frozen IS `pbrk_m30_sqz_xau_day_rr24`) |
| `apex_multi_asset/src/ApexMultiAsset_EA.mq5` | 750500–750509 | Multi-asset 4-sleeve (XAU rebound, US500/USTEC WPR, NY Flush, Asian Fade) | H1, H4 | `10` presets (`apex_*`) |
| `apex_multi_regime/src/ApexMultiRegime_EA.mq5` (v2.30) | 750600–750636 | Multi-regime 5-sleeve: XAU rebound, D1/H4 index pullbacks, vol-gated MR, D1 CS-PB | H1, H4, D1 | `37` presets (`amr_*`, incl. frozen IS `amr_gold_18_21_wpr80_rr23`, `amr_jp225_d1_pure_rr22`) |
| `apex_multi_regime/src/ApexPortfolio_EA.mq5` (v1.11) | 750700–750714 | Consolidated `TP > SL` multi-asset portfolio (FX Trend, CS-PB, Gold, Indices H4, NY Breakout) | M15, H1, H4 | `15` presets (`ap_*`) |
| `ict_forex/src/ICT_Forex_SilverBullet_EA.mq5` (v1.22) | 610200 | ICT Silver Bullet: 1-hour NY windows, Tue–Thu weekly profile, 17:00-NY PDH/PDL, confirmed MSS, smart news | M5, M15 | `4` `fx_sb_*` presets |
| `ict_forex/src/ICT_Forex_2022_EA.mq5` (v1.22) | 620200 | ICT 2022: H1 EMA/Structure bias, Tue–Thu weekly profile, sweep → confirmed MSS → P/D FVG, unswept DOL, smart news | M5, M15 | `4` `fx_ict2022_*` presets |
| `ict_futures/src/ICT_Futures_SilverBullet_EA.mq5` (v1.22) | 630200 | Futures/Indices ICT Silver Bullet (Handles/Ticks, Tue–Thu profile, same-day ONH/ONL & 09:30 OR, EOD flatten) | M5, M15 | `3` `fut_sb_*` presets |
| `ict_futures/src/ICT_Futures_2022_EA.mq5` (v1.22) | 640200 | Futures/Indices ICT 2022 (H1 EMA/Structure, Tue–Thu profile, ONH/ONL, 09:30 OR, Skip Lunch, EOD flatten, smart news) | M5, M15 | `3` `fut_ict2022_*` presets |
| `bridge/src/Dashboard_Bridge_EA.mq5` | 900001 | Live MT5 ↔ Web Dashboard Bridge (1s state, MFE/MAE, deal history, Pause/Start, Manual Trade Desk) | Any | `1` preset (`bridge_default`) |

**Magic numbers must stay unique.** This is what lets all 16 EAs share one account without managing each other's positions. Never reuse one. Every EA filters positions and orders by its own magic number.

### Shared Dashboard Bridge (`bridge/include/BotBridge/BotBridge.mqh`)
- Imported by all 15 trading EAs + `Dashboard_Bridge_EA.mq5`. Automatically installs via `scripts/deploy_eas.sh` into `MQL5/Include/BotBridge/`.
- Zero-overhead no-op in MT5 Strategy Tester / Optimization so backtests are never paused or polluted by live controls.
- Provides persisted Pause/Resume (`GlobalVariable` + `Common\Files\trading_bridge\control_state.txt`), 15s heartbeats, and structured JSONL signal/skip/fill logging (`Common\Files\trading_bridge\events\events_YYYYMMDD.jsonl`).

### ICT shared libraries (`ict_forex/include/ICTForex/` & `ict_futures/include/ICTFutures/`)
- `ICTForex_Time.mqh` / `ICTFutures_Time.mqh`: New York time with exact DST handling, `17:00-NY` trading-day `PDH/PDL` (immune to GMT+0 Sunday candles), same-day session pool isolation, killzones, ICT algorithmic Macros, Silver Bullet windows, and NY reference opens.
- `ICTForex_Structure.mqh` / `ICTFutures_Structure.mqh`: MTF structural swings (`InpStructureTF`), Relative Equal Highs/Lows (`EQH/EQL`), full-history sweep freshness, Turtle-Soup reclaim filter, V/W-reversal pre-impulse MSS, Order Block + FVG detection, cross-pair/index `SMT` divergence, and unswept `DOL` & major barrier guards.
- `ICTForex_Risk.mqh` / `ICTFutures_Risk.mqh`: lot/contract sizing, persistent initial-`1R` Partial TP/BE/trailing, EOD flatten, and daily loss/streak breakers.
- `ICTForex_NewsFilter.mqh` / `ICTFutures_NewsFilter.mqh`: Smart 2-Tier native MT5 Economic Calendar blackout (ignores Crude Oil/Auctions on FX/Indices, `-30m/+15m` Tier-1 macro releases, `-10m/+5m` Tier-2 releases + auto `Common\Files\mt5_high_impact_news.csv` cache for Strategy Tester).
- `ICTForex_Visuals.mqh` (`ict_forex` only): chart drawing.

Both suites remain self-contained: Forex ICT EAs `#include <ICTForex/...>` (`MQL5/Include/ICTForex/`) and Futures ICT EAs `#include <ICTFutures/...>` (`MQL5/Include/ICTFutures/`). Root `scripts/deploy_eas.sh` automatically installs each strategy's `include/` folder (whether `/workspace/strategies` is bind-mounted or staged via `docker cp`). Check `scripts/deploy_eas.sh` before changing include paths.

## 4. Conventions shared by all EAs

Keep these when you add or modify an EA. They are what makes the EAs consistent.

1. **Input prefix `Inp`**. Preset files (`.set`) are plain `Name=value` lines with `;` comments. Names must match the `input` declarations exactly. If you rename or add an input, update **all** presets of that EA.
2. **Live-trading safety lock:** `InpAllowLiveTrading=false` by default. `OnInit` refuses to start on a real account (`ACCOUNT_TRADE_MODE_REAL`) unless it is true. **Never default this to true and never remove the check.**
3. **Signals use closed bars only** (index `[1]`, `[2]`). This avoids repainting and keeps backtests and live trading consistent.
4. **Risk:** equity-% lot sizing (`InpLotMode`, `InpRiskPercent`, `InpFixedLots`, `InpMaxLotSize`). Volume is normalized to the symbol's min, max and step.
5. **Guards:** spread filter (pips, or % of SL in the MTF EA), daily loss circuit breaker (`InpMaxDailyLossPct`), session filter, Friday cutoff, slippage cap. The MTF EA adds a daily trade cap that survives restarts, a pause after consecutive losses and a max-positions cap.
6. **Trade management:** ATR- or pip-based SL/TP, break-even and trailing stop, chart HUD (`InpShowChartHUD`).
7. Orders go through `CTrade` (`<Trade/Trade.mqh>`). The comment field is `InpTradeComment`.
8. **Pip handling** must work for 3/5-digit and JPY symbols. Reuse each EA's existing helper and do not hard-code point sizes.
9. **Time:** broker server time is used for sessions. The ICT EAs convert to New York time with DST. Session hours in presets are in broker server time. Check the broker's GMT offset before changing them.

## 5. Build, deploy and run

Target environment: Linux x86_64 VPS (4 vCPU / 8 GB recommended, 2 / 4 GB minimum) with Docker.

```bash
cp .env.example .env              # set VNC_PASSWORD, limits; chmod 600
docker compose up -d --build
./scripts/deploy_eas.sh                          # compile all 15 trading EAs (+ Bridge, 16 total) and install 198 presets
./scripts/deploy_eas.sh session_range_breakout   # one strategy only
```

Or use `./scripts/setup_vps.sh`, which does all of this and auto-tunes CPU/RAM.

### Lab Strategy Tester Automation (`scripts/lab_tester/` & `tests/test_lab_tester.py`)
- `scripts/lab_tester/run_tester.py`: Fail-closed headless MT5 Strategy Tester runner (`CONTAINER_NAME=forex-mt5-lab` enforced, `flock`-serialized inside `/config/mt5_tester_work`, never touches `forex-mt5-suite`).
- `scripts/lab_tester/parse_report.py`: Parses UTF-16LE/UTF-8 MT5 HTML reports, verifies `History Quality >= 99%` and exact date ranges, and reconstructs FIFO position-level winrate, payoff ratio, trades/month, PF, and per-symbol metrics.
- `scripts/lab_tester/aggregate_portfolio.py`: Aggregates multi-run equity CSVs (`InpTesterEquityFile`) and HTML reports chronologically, enforcing `--tp-gt-sl-mode --min-payoff 1.80 --min-trades-per-month 10.0 --min-pf 1.90` and drawdown limits.
- `tests/test_lab_tester.py`: Python `unittest` suite validating `parse_report.py`, `aggregate_portfolio.py`, and `run_tester.py`.

Runtime facts:
- Container `forex-mt5-suite`, volume `forex_mt5_suite_data` mounted at `/config`. It holds the Wine prefix, MT5 and the broker login, so it must persist.
- Strategy folders are mounted **read-only** at `/workspace/strategies/<folder>`. Scripts copy sources into the MT5 data folder (`MQL5/Experts`) and compile them with MetaEditor under Wine. Presets go to `MQL5/Presets/` and `MQL5/Profiles/Tester/`.
- VNC (5900) and noVNC (6080) bind to `127.0.0.1` only. Access is by SSH tunnel: `ssh -L 6080:127.0.0.1:6080 user@VPS`, then `http://127.0.0.1:6080/vnc.html?...autoconnect=1`.
- MT5 runs in `/portable` mode. The first start auto-installs from `installers/mt5setup.exe` or the MetaQuotes download URL (`MT5_AUTO_INSTALL`).
- Isolated bridge network `172.29.0.0/24`, `no-new-privileges`, healthcheck on Xvfb and websockify, 15 MB x 3 log rotation.
- Wine is deliberately pinned to staging `12.0~rc3~jammy-1` and held. Do not bump it without testing, because MT5 has Wine-version quirks.

**Compiling and testing happen inside MT5 (MetaEditor / Strategy Tester) under Wine.** There is no local compiler or unit test suite on Windows. After editing a `.mq5`, you can only really check it by compiling through `deploy_eas.sh` and reading the MetaEditor log. Check the log for 0 errors. Treat warnings with care.

## 6. Testing guidance

- The Strategy Tester is the main validation tool. Use 3+ years of data. Screen with "1 minute OHLC", then confirm with "Every tick based on real ticks". Use Forward = 1/3 for out-of-sample.
- Known results from the docs: MA EA H4 crossover preset reported PF 1.45 on GBPUSDm and 1.22 on USDJPYm (3-year backtest).
- When you run several EAs together, reduce `InpRiskPercent` to about 0.5% per EA.
- Never test or run on a real account. Use demo accounts only until the user says otherwise.

## 7. Rules for agents working here

- Don't break the safety lock, the magic number uniqueness or closed-bar signal logic.
- Keep presets and `input` declarations in sync. Add new inputs with safe defaults.
- Keep file encoding as is. The files contain mixed Unicode in comments and READMEs. If a Windows terminal shows garbled box-drawing characters, that is a display problem and not a file problem. Don't "fix" it.
- Shell scripts need **LF** line endings (see root `.gitattributes`). CRLF breaks them in the Linux container.
- Never commit `.env` or a real VNC password. Only `.env.example` belongs in git.
- Update the matching strategy `README.md` and the root `README.md` tables (counts of EAs and presets) when you add an EA or preset. Also update `docker-compose.yml` mounts and `deploy_eas.sh` if you add a new strategy folder, and give it a new unique magic number.
- Ask the user before changing live-trading behavior, risk defaults or Docker security settings.

## 8. How to add a new strategy (checklist)

1. Create `<name>/src/<Name>_EA.mq5`, `<name>/presets/*.set` and `<name>/README.md`.
2. Pick an unused magic number and add it to the table in section 3.
3. Copy the standard blocks from an existing EA: inputs, safety lock, spread/daily-loss guards, lot sizing and HUD.
4. Add a read-only volume mount in `docker-compose.yml`.
5. Make sure `deploy_eas.sh` discovers the folder, then run it and confirm it compiles with 0 errors.
6. Backtest, then forward-test on demo.
7. Update the root `README.md` and this file.

## 9. Suggested reading order for a new agent

1. This file (`AGENTS.md`), then [`docs/AGENT_SETUP_SPEC.md`](./docs/AGENT_SETUP_SPEC.md) if provisioning or deploying on a VPS.
2. [`docs/TRADING_GUIDE.md`](./docs/TRADING_GUIDE.md), [`docs/SYSTEM_DOCUMENTATION.md`](./docs/SYSTEM_DOCUMENTATION.md), and the strategy `README.md` for the EA you will touch.
3. The EA's `OnInit`, `OnTick` and signal functions, and its `.set` presets.
4. `scripts/deploy_eas.sh`, to see exactly how your change will be compiled and installed.
