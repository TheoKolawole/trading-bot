# AGENTS.md — Project Documentation for AI Agents

Read this first. It gives the full picture of the repository. Per-strategy details are in each folder's `README.md`. The source of truth is always the `.mq5` code.

## 1. What this project is

A suite of **9 MQL5 Expert Advisors (EAs)** for MetaTrader 5 (forex, index CFDs, gold, and futures). They cover 6 strategy families. They run in a **Docker container** (Ubuntu 22.04 + WineHQ Staging + MT5 + Xvfb/x11vnc/noVNC) on a Linux VPS.

There is no Python or Node application. Everything is MQL5 code plus shell and Docker glue.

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
│   └── backup_mt5.sh         Archives MT5 config, profiles, presets and logs
├── installers/               Optional broker-specific mt5setup.exe
├── bridge/                   Dashboard_Bridge_EA (Magic 900001) + shared include/BotBridge/BotBridge.mqh
├── dashboard/                FastAPI + SQLite + WebSocket Command Center (Performance, EA Pause/Start, Trade Desk & Logs)
├── ma_20_50_200/             MA_20_50_200_EA + MTF_TrendPullback_EA
├── session_range_breakout/   SessionRangeBreakout_EA
├── donchian_turtle_breakout/ DonchianTurtle_EA
├── bollinger_rsi_mean_reversion/ BollingerRSI_MeanRev_EA
├── ict_forex/                ICT_Forex_SilverBullet_EA + ICT_Forex_2022_EA + include/ICTForex/*.mqh
└── ict_futures/              ICT_Futures_SilverBullet_EA + ICT_Futures_2022_EA + include/ICTFutures/*.mqh
```

Each strategy folder contains only strategy assets: `src/` (`.mq5` files), `presets/` (`.set` files), `README.md`, and optionally `include/` (shared `.mqh` modules). All Docker, Compose, and deploy/backup scripts live once at the repository root.

## 3. EA catalogue

| EA | Magic | Regime | TFs | Presets (29 in total) |
|---|---|---|---|---|
| `ma_20_50_200/src/MA_20_50_200_EA.mq5` (848 lines) | 2050200 | Trend crossover, triple alignment, pullback to MA (20/50/200) with an ADX filter | H1, H4 | eurusd_h1_default, h4_option1_crossover, h4_option2_pullback_adx |
| `ma_20_50_200/src/MTF_TrendPullback_EA.mq5` (990) | 515200 | H1 trend (EMA stack, slope, ADX≥20) → M5/M15 trigger (pullback+RSI, LTF EMA cross, or hybrid) | M5, M15 | mtf_m15_h1_3pair, mtf_m15_h1_cross, mtf_m5_h1_single |
| `session_range_breakout/src/SessionRangeBreakout_EA.mq5` (1198) | 710100 | Asian or pre-NY box → London/NY breakout (closed-bar or OCO stop orders) | M15 | london_m15_closed_breakout, london_m15_oco_stop_orders, ny_overlap_m15_breakout |
| `donchian_turtle_breakout/src/DonchianTurtle_EA.mq5` (1025) | 720200 | Turtle System 1 (20/10) and System 2 (55/20), ATR units, pyramiding | H1, H4 | turtle_sys1_h1_single_unit, turtle_sys1_h4_pyramiding, turtle_sys2_h4_macro_trend |
| `bollinger_rsi_mean_reversion/src/BollingerRSI_MeanRev_EA.mq5` (897) | 730300 | Bollinger + RSI mean reversion in low-ADX ranges | M15, H1 | meanrev_m15_reentry_midband, meanrev_h1_swing_range, meanrev_m15_asian_quiet |
| `ict_forex/src/ICT_Forex_SilverBullet_EA.mq5` (v1.22) | 610200 | ICT Silver Bullet: 1-hour NY windows, Tue–Thu weekly profile, 17:00-NY PDH/PDL, confirmed MSS, smart news | M5, M15 | fx_sb_m5_london_nyam, fx_sb_m5_nyam_strict_liq, fx_sb_m5_retest_confirm, fx_sb_m5_eurusd_london_nyam_retest |
| `ict_forex/src/ICT_Forex_2022_EA.mq5` (v1.22) | 620200 | ICT 2022: H1 EMA/Structure bias, Tue–Thu weekly profile, sweep → confirmed MSS → P/D FVG, unswept DOL, smart news | M5, M15 | fx_ict2022_m5_h1_default, fx_ict2022_m5_h1_retest, fx_ict2022_m15_h4_swing, fx_ict2022_m5_neutral_kz |
| `ict_futures/src/ICT_Futures_SilverBullet_EA.mq5` (v1.22) | 630200 | Futures/Indices ICT Silver Bullet (Handles/Ticks, Tue–Thu profile, same-day ONH/ONL & 09:30 OR, EOD flatten) | M5, M15 | fut_sb_nq_ustec_m5_retest, fut_sb_es_us500_m5_retest, fut_sb_gold_xau_m5_retest |
| `ict_futures/src/ICT_Futures_2022_EA.mq5` (v1.22) | 640200 | Futures/Indices ICT 2022 (H1 EMA/Structure, Tue–Thu profile, ONH/ONL, 09:30 OR, Skip Lunch, EOD flatten, smart news) | M5, M15 | fut_ict2022_nq_ustec_m5_retest, fut_ict2022_es_us500_m5_retest, fut_ict2022_gold_xau_m5_retest |
| `bridge/src/Dashboard_Bridge_EA.mq5` | 900001 | Live MT5 ↔ Web Dashboard Bridge (1s state, MFE/MAE, deal history, Pause/Start, Manual Trade Desk) | Any | bridge_default |

**Magic numbers must stay unique.** This is what lets all 9 EAs share one account without managing each other's positions. Never reuse one. Every EA filters positions and orders by its own magic number.

### Shared Dashboard Bridge (`bridge/include/BotBridge/BotBridge.mqh`)
- Imported by all 9 trading EAs + `Dashboard_Bridge_EA.mq5`. Automatically installs via `scripts/deploy_eas.sh` into `MQL5/Include/BotBridge/`.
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
./scripts/deploy_eas.sh                          # compile all 9 and install 29 presets
./scripts/deploy_eas.sh session_range_breakout   # one strategy only
```

Or use `./scripts/setup_vps.sh`, which does all of this and auto-tunes CPU/RAM.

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
