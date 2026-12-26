# Multi-Strategy Forex Trading Bot Suite (MT5 + Dockerized Wine on Linux VPS)

A modular portfolio of **16 production-hardened MQL5 Expert Advisors** (**15 trading EAs** across **9 complementary market-regime suites** + `Dashboard_Bridge_EA`) packaged with **198 curated `.set` presets** (`197` trading + `1` Bridge), a unified **Dockerized Ubuntu + WineHQ Staging + MetaTrader 5 + noVNC v1.5.0** runtime, and a **FastAPI + SQLite + WebSocket Web Command Center Dashboard**.

> **Quick References:**
>
> - [`docs/README.md`](./docs/README.md) — Documentation hub indexing every manual, strategy guide, and setup spec.
> - [`docs/SYSTEM_DOCUMENTATION.md`](./docs/SYSTEM_DOCUMENTATION.md) — Comprehensive **plain-English + technical** manual detailing every trading setup, ICT algorithm, mathematical rule, risk guard, bridge telemetry, and `Model=4` real-tick benchmark results.
> - [`docs/TRADING_GUIDE.md`](./docs/TRADING_GUIDE.md) — Human go-to handbook for `.set` presets and ICT inputs.
> - [`docs/AGENT_SETUP_SPEC.md`](./docs/AGENT_SETUP_SPEC.md) + [`AGENTS.md`](./AGENTS.md) — AI-agent provisioning & engineering specification.

> **Demo-First Safety Lock:** Every Expert Advisor ships with `InpAllowLiveTrading = false` by default and refuses to initialize on a live/real broker account until you explicitly enable it after Strategy Tester and Demo forward-testing.

---

## Repository Architecture

```text
trading-bot/
├── docs/
│   ├── README.md                        # Master documentation index
│   ├── SYSTEM_DOCUMENTATION.md          # Complete plain-English + technical system manual
│   ├── TRADING_GUIDE.md                 # Human go-to handbook for .set presets & ICT inputs
│   └── AGENT_SETUP_SPEC.md              # Step-by-step AI-agent VPS provisioning spec
├── docker/
│   ├── Dockerfile                       # Ubuntu 22.04 + WineHQ Staging 12.0 + noVNC v1.5.0
│   └── start.sh                         # 1600x900x24 Xvfb, x11vnc, websockify, MT5 /portable watchdog
├── scripts/
│   ├── setup_vps.sh                     # One-command fresh VPS bootstrap (auto-tunes .env, builds MT5+Dashboard, compiles EAs)
│   ├── deploy_eas.sh                    # Compiles all 16 EAs (or 1 target strategy) & installs all 198 presets
│   ├── attach_charts.sh                 # Enables AutoTrading & attaches all 8 validated ICT + Bridge charts
│   ├── backup_mt5.sh                    # Archives MT5 config, chart profiles, presets, logs & news CSV
│   ├── restore_mt5.sh                   # Restores a backup_mt5.sh archive into forex_mt5_suite_data
│   ├── remote_deploy.ps1                # One-command Windows -> Linux VPS fresh install or backup migration
│   └── lab_tester/                      # Headless Lab Strategy Tester automation (`run_tester.py`, `parse_report.py`, `aggregate_portfolio.py`)
├── tests/
│   └── test_lab_tester.py               # Unit tests for Lab Strategy Tester parser, runner & portfolio aggregator
├── bridge/                              # MT5 <-> Web Dashboard Bridge (`Dashboard_Bridge_EA`, Magic 900001) & `BotBridge.mqh`
├── dashboard/                           # FastAPI + SQLite + WebSocket Web Command Center (Performance, EA Pause/Start, Trade Desk & Logs)
├── ma_20_50_200/                        # Suite 1: 20/50/200 MA, MTF H1->M5/M15 & Native Multi-Symbol Portfolio MA
│   ├── src/MA_20_50_200_EA.mq5          #   Magic 2050200–2050202
│   ├── src/MTF_TrendPullback_EA.mq5     #   Magic 515200–515203
│   ├── src/PortfolioMA_EA.mq5           #   Magic 2050211–2050247 (.mq5 base 2050210)
│   └── presets/ (48 .set files)
├── session_range_breakout/              # Suite 2: Asian/Pre-NY Box -> London & NY Session Breakout
│   ├── src/SessionRangeBreakout_EA.mq5  #   Magic 710100–710116
│   └── presets/ (19 .set files)
├── donchian_turtle_breakout/            # Suite 3: Donchian / Turtle System 1 (20/10) & System 2 (55/20)
│   ├── src/DonchianTurtle_EA.mq5        #   Magic 720200–720205
│   └── presets/ (8 .set files)
├── bollinger_rsi_mean_reversion/        # Suite 4: Bollinger + RSI + Low-ADX Mean Reversion
│   ├── src/BollingerRSI_MeanRev_EA.mq5  #   Magic 730300–730302
│   └── presets/ (5 .set files)
├── portfolio_meanrev/                   # Suite 5: Native Multi-Symbol Mean-Reversion, Sweep Reclaim & Squeeze Breakout
│   ├── src/PortfolioMeanRev_EA.mq5      #   Magic 740400–740437 (26 presets)
│   ├── src/PortfolioBreakout_EA.mq5     #   Magic 740410–740431 (15 presets)
│   └── presets/ (41 .set files)
├── ict_forex/                           # Suite 6: Forex ICT Silver Bullet & ICT 2022 Mentorship Models
│   ├── include/ICTForex/                #   Shared NY DST Time, Structure/FVG/MSS, Risk, NewsFilter & Visuals library
│   ├── src/ICT_Forex_SilverBullet_EA.mq5 #  Magic 610200
│   ├── src/ICT_Forex_2022_EA.mq5        #   Magic 620200
│   └── presets/ (8 fx_*.set files)
├── ict_futures/                         # Suite 7: Futures & Index/Gold CFD ICT Silver Bullet & 2022 Models
│   ├── include/ICTFutures/              #   Self-contained Handle/Tick engine, ONH/ONL, 09:30 OR, NewsFilter & EOD flatten
│   ├── src/ICT_Futures_SilverBullet_EA.mq5 # Magic 630200
│   ├── src/ICT_Futures_2022_EA.mq5      #   Magic 640200
│   └── presets/ (6 .set files)
├── apex_multi_asset/                    # Suite 8: Native Multi-Asset 4-Sleeve Gold/Indices/FX Portfolio
│   ├── src/ApexMultiAsset_EA.mq5        #   Magic 750500–750509
│   └── presets/ (10 .set files)
├── apex_multi_regime/                   # Suite 9: Multi-Regime & Consolidated TP > SL Multi-Asset Portfolios
│   ├── src/ApexMultiRegime_EA.mq5       #   Magic 750600–750636 (37 presets)
│   ├── src/ApexPortfolio_EA.mq5         #   Magic 750700–750714 (15 presets)
│   └── presets/ (52 .set files)
├── docker-compose.yml                   # Isolated bridge network, localhost-only VNC, multi-core limits
└── .env.example                         # Environment & multi-core resource configuration template
```

---

## Strategy Portfolio Matrix (Zero Magic-Number Overlap)

All 16 EAs (`15` trading EAs + `Dashboard_Bridge_EA`) use distinct `MagicNumber` identifiers (`169` unique magic numbers across `198` `.set` files — `197` trading + `1` Bridge; legacy baseline presets share each EA's base magic) so they can run **simultaneously on the same MT5 account** to diversify across trending, breakout, ranging, multi-symbol mean reversion/sweep reclaim, Forex ICT, Futures/Indices ICT, and multi-asset/multi-regime portfolios:

| Strategy Folder | Expert Advisor | Magic Range | Market Regime | Timeframes | Presets Included |
| :--- | :--- | :---: | :--- | :---: | :--- |
| [`ma_20_50_200/`](./ma_20_50_200/README.md) | `MA_20_50_200_EA.mq5` | `2050200–2050202` | Swing Trend Crossover / Pullback | `H1`, `H4` | `5` presets (`eurusd_h1_default.set`, `h4_option1_crossover.set`, `ma_h1_trend_rr2.set`, etc.) |
| [`ma_20_50_200/`](./ma_20_50_200/README.md) | `MTF_TrendPullback_EA.mq5` | `515200–515203` | Intraday Multi-TF (`H1` Trend → `M5`/`M15`) | `M15`, `M5` | `6` presets (`mtf_m15_h1_3pair.set`, `mtf_h1_h4_cross_rr22.set` uses `515203`, etc.) |
| [`ma_20_50_200/`](./ma_20_50_200/README.md) | `PortfolioMA_EA.mq5` | `2050211–2050247` | Multi-Symbol H1/H4/D1 Trend Portfolio | `H1`, `M30`, `M15` | `37` presets (`pma_*`, incl. frozen `pma_h1_top6_r20_rr24.set`) |
| [`session_range_breakout/`](./session_range_breakout/README.md) | `SessionRangeBreakout_EA.mq5` | `710100–710116` | Time-Based Session Liquidity Expansion | `M15` | `19` presets (incl. frozen `srb_ny_ustec_pure_rr22.set`) |
| [`donchian_turtle_breakout/`](./donchian_turtle_breakout/README.md) | `DonchianTurtle_EA.mq5` | `720200–720205` | Structural Channel Breakout & Pyramiding | `H1`, `H4` | `8` presets (`turtle_sys1_h1_single_unit.set`, `turtle_sys1_h1_pure_rr2.set`, etc.) |
| [`bollinger_rsi_mean_reversion/`](./bollinger_rsi_mean_reversion/README.md) | `BollingerRSI_MeanRev_EA.mq5` | `730300–730302` | Low-ADX Range / Consolidation Reversion | `M15`, `H1` | `5` presets (`meanrev_m15_reentry_midband.set`, `meanrev_h1_fixed_rr15.set`, etc.) |
| [`portfolio_meanrev/`](./portfolio_meanrev/README.md) | `PortfolioMeanRev_EA.mq5` | `740400–740437` | Multi-Symbol Mean Reversion, Pullback & Sweep Reclaim | `M15`, `M30`, `H1` | `26` presets (incl. frozen `pmr_h1_gbpusd_pb_rr22.set`, `pmr_m30_sweep_top5_rr23.set`, `pmr_h1_sweep_top4_rr23.set`) |
| [`portfolio_meanrev/`](./portfolio_meanrev/README.md) | `PortfolioBreakout_EA.mq5` | `740410–740431` | Multi-Symbol Keltner/BB Squeeze Breakout | `M30`, `H1` | `15` presets (incl. frozen `pbrk_m30_sqz_xau_day_rr24.set`) |
| [`ict_forex/`](./ict_forex/README.md) | `ICT_Forex_SilverBullet_EA.mq5` | `610200` | Forex ICT Silver Bullet (1h NY Windows) | `M5`, `M15` | `4` `fx_sb_*.set` presets |
| [`ict_forex/`](./ict_forex/README.md) | `ICT_Forex_2022_EA.mq5` | `620200` | Forex ICT 2022 Sweep → MSS → P/D FVG | `M5`, `M15` | `4` `fx_ict2022_*.set` presets |
| [`ict_futures/`](./ict_futures/README.md) | `ICT_Futures_SilverBullet_EA.mq5` | `630200` | Futures/Indices ICT Silver Bullet (NQ/ES/Gold) | `M5`, `M15` | `3` `fut_sb_*.set` presets |
| [`ict_futures/`](./ict_futures/README.md) | `ICT_Futures_2022_EA.mq5` | `640200` | Futures/Indices ICT 2022 (ONH/ONL + 09:30 OR) | `M5`, `M15` | `3` `fut_ict2022_*.set` presets |
| [`apex_multi_asset/`](./apex_multi_asset/README.md) | `ApexMultiAsset_EA.mq5` | `750500–750509` | Multi-Asset 4-Sleeve Portfolio (Gold, Indices, FX) | `H1`, `H4` (`D1`) | `10` presets (`apex_4sleeve_full.set` .. `apex_metals_indices.set`) |
| [`apex_multi_regime/`](./apex_multi_regime/README.md) | `ApexMultiRegime_EA.mq5` | `750600–750636` | Multi-Regime 5-Sleeve Portfolio (XAU, IDX, VOL-MR, CS-PB) | `H1`, `H4`, `D1` | `37` presets (incl. frozen `amr_gold_18_21_wpr80_rr23.set`, `amr_jp225_d1_pure_rr22.set`) |
| [`apex_multi_regime/`](./apex_multi_regime/README.md) | `ApexPortfolio_EA.mq5` | `750700–750714` | Consolidated `TP > SL` Multi-Asset Portfolio | `M15`, `H1`, `H4` | `15` presets (`ap_full_rr.set` .. `ap_optionb_v4_1821.set`) |
| [`bridge/`](./bridge/README.md) | `Dashboard_Bridge_EA.mq5` | `900001` | Live MT5 ↔ Web Dashboard Bridge & Manual Desk | Any chart | `1` preset (`bridge_default.set`) |

---

## Validated Option B `1:2+ R:R` 8-Sleeve Portfolio

Eight non-overlapping `TP >= 2.0 × SL` (`2.20R–2.40R`) sleeves with **zero BE/partial/early profit clipping** and **zero `EURJPYm`** were frozen strictly on Continuous In-Sample (`2022.01.01–2025.12.20`, `Model=1`) and verified untouched on Blind Out-of-Sample (`2025.12.21–2026.12.20`, `Model=1`) plus supported 2026 `Model=4` real-tick windows:

| Sleeve | Folder / EA | Preset | Magic | Instruments & Setup |
| :---: | :--- | :--- | :---: | :--- |
| 1 | `ma_20_50_200/` (`PortfolioMA_EA.mq5`) | `pma_h1_top6_r20_rr24.set` | `2050247` | Top-6 FX `H1` EMA 20/50/200 + H4/D1 align (`2.40R`, `0.20%`) |
| 2 | `session_range_breakout/` (`SessionRangeBreakout_EA.mq5`) | `srb_ny_ustec_pure_rr22.set` | `710106` | `USTECm` `M15` Pre-NY box breakout (`2.20R`, `0.22%`) |
| 3 | `portfolio_meanrev/` (`PortfolioBreakout_EA.mq5`) | `pbrk_m30_sqz_xau_day_rr24.set` | `740430` | `XAUUSDm` `M30` `07–17 UTC` Keltner/BB squeeze breakout (`2.40R`, `0.22%`) |
| 4 | `portfolio_meanrev/` (`PortfolioMeanRev_EA.mq5`) | `pmr_h1_gbpusd_pb_rr22.set` | `740434` | `GBPUSDm` `H1` trend EMA pullback (`2.30R`, `0.22%`) |
| 5 | `portfolio_meanrev/` (`PortfolioMeanRev_EA.mq5`) | `pmr_m30_sweep_top5_rr23.set` | `740435` | Top-5 FX `M30` sweep-in-trend (`2.30R`, `0.22%`) |
| 6 | `portfolio_meanrev/` (`PortfolioMeanRev_EA.mq5`) | `pmr_h1_sweep_top4_rr23.set` | `740436` | Top-4 FX `H1` sweep-in-trend (`2.30R`, `0.22%`) |
| 7 | `apex_multi_regime/` (`ApexMultiRegime_EA.mq5`) | `amr_gold_18_21_wpr80_rr23.set` | `750635` | `XAUUSDm` `H1` `18–21 UTC` WPR<-80 + ADX<=35 + D1 EMA20>50 (`2.30R`, `0.25%`) |
| 8 | `apex_multi_regime/` (`ApexMultiRegime_EA.mq5`) | `amr_jp225_d1_pure_rr22.set` | `750621` | `JP225m` `D1` RSI(2)<10 + EMA50>200 (`2.20R`, `0.25%`) |

- **Continuous In-Sample (`2022.01.01–2025.12.20`, `Model=1`):** **`PF = 2.0241`**, **`11.55 trades/mo`**, **`Payoff = 2.3076`**, **`EqDD = 2.23%`**, **`BalDD = 1.48%`** (`[PASS]`).
- **Blind Out-of-Sample (`2025.12.21–2026.12.20`, `Model=1`, untouched):** **`+$1,432.67 (+14.33%)`**, **`PF = 1.8715`**, **`10.75 trades/mo`**, **`Payoff = 2.2910`**, **`EqDD = 2.00%`**, **`BalDD = 1.23%`**.
- **Real-Tick Validation (`Model=4` where `.tkc` history exists):** FX sleeve `pma_top6_m4` scored **`+$425.74`**, **`PF = 1.75`**, **`43` trades**.

---

## Deploying on Your Larger RAM & CPU Linux VPS

### Recommended VPS Specs

- **Architecture:** `x86_64` (`amd64`) Ubuntu 22.04 or 24.04 LTS _(Wine requires x86_64, not ARM)_
- **CPU & RAM:** **4+ vCPU / 8 GB RAM** (ideal for multi-core parallel Strategy Tester optimization + running multiple charts smoothly; **2 vCPU / 4 GB RAM** minimum)
- **Disk:** **40+ GB NVMe/SSD** (gives plenty of room for multi-year Exness/broker real-tick history caches)

### Option A — One-Command Automated Setup (`setup_vps.sh` or `remote_deploy.ps1`)

**From your Windows PC (one command over SSH):**

```powershell
# Fresh VPS install + automatically attach all 8 validated ICT + Bridge charts (0.50% risk):
.\scripts\remote_deploy.ps1 -TargetHost YOUR_VPS_IP -User ubuntu -AttachCharts

# Or exact migration from an existing VPS backup:
.\scripts\remote_deploy.ps1 -TargetHost YOUR_VPS_IP -User ubuntu -BackupFile .\mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz
```

**Or directly on the VPS:**

```bash
git clone <YOUR_REPO_URL> /opt/trading-bot
cd /opt/trading-bot
chmod +x scripts/*.sh docker/start.sh
./scripts/setup_vps.sh --attach-charts --risk 0.50
```

`setup_vps.sh` automatically:

1. Installs Docker Engine + Compose if missing.
2. Generates `.env` (`chmod 600`) with random `VNC_PASSWORD`, `DASHBOARD_PASSWORD`, and `DASHBOARD_SESSION_SECRET`, sets `DASHBOARD_SECURE_COOKIE=false` (overridable via `--secure-cookie`), and auto-tunes `CPU_LIMIT`, `MEM_LIMIT`, and `SHM_SIZE` to your VPS hardware.
3. Builds and starts both `forex-mt5-suite` and `trading-bot-dashboard` on an isolated bridge network (`172.29.0.0/24`).
4. Waits for first-boot MT5 portable setup and compiles **all 16 Expert Advisors** + installs **all 198 `.set` presets** into both `MQL5/Presets/` and `MQL5/Profiles/Tester/`.
5. With `--attach-charts`, automatically enables `AutoTrading` and attaches all 8 validated charts (`EURUSDm M15` ×2, `GBPUSDm M15`, `US500m M5` ×2, `USTECm M5` ×2, `Dashboard_Bridge_EA`); with `--restore <archive>`, restores your saved backup automatically.

### Option B — Manual Control

```bash
cp .env.example .env
nano .env                      # Set VNC_PASSWORD, DASHBOARD_* auth, and CPU_LIMIT / MEM_LIMIT
chmod 600 .env
docker compose up -d --build
./scripts/deploy_eas.sh        # Compile all 16 EAs (or pass one folder, e.g. ./scripts/deploy_eas.sh ict_forex)
```

### Option C — Migrating or Cloning to Another VPS

To clone your already-configured MT5 charts, `AutoTrading` state, broker `Config/`, `.ex5` binaries, and `.set` presets onto a new `x86_64` VPS, use the automated restore flag (`./scripts/setup_vps.sh --restore <backup.tar.gz>`) or run [`remote_deploy.ps1`](./scripts/remote_deploy.ps1) with `-BackupFile` from Windows:

1. On the source VPS, run `./scripts/backup_mt5.sh` (creates `backups/mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz`).
2. Run `.\scripts\remote_deploy.ps1 -TargetHost NEW_VPS_IP -User ubuntu -BackupFile .\mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz` (or copy the backup to the new VPS and run `./scripts/setup_vps.sh --restore /path/to/backup.tar.gz` / `./scripts/restore_mt5.sh`). See [`docs/SYSTEM_DOCUMENTATION.md`](./docs/SYSTEM_DOCUMENTATION.md#20-setting-up-elsewhere-or-migrating-to-a-new-vps) for details.

---

## Connecting via SSH-Tunneled noVNC & Dashboard

Ports `6080` (noVNC), `5900` (VNC), and `8085` (Command Center Dashboard) bind strictly to `127.0.0.1` on the VPS so they are never exposed to the public internet.

1. Retrieve your VNC / Dashboard credentials:
   ```bash
   grep -E '^(VNC_PASSWORD|DASHBOARD_USERNAME|DASHBOARD_PASSWORD)=' /opt/trading-bot/.env
   ```
2. Open an SSH tunnel from your local PC _(requires `AllowTcpForwarding local` / `PermitOpen 127.0.0.1:6080 127.0.0.1:8085` in `sshd`)_:
   ```bash
   ssh -L 6080:127.0.0.1:6080 -L 8085:127.0.0.1:8085 user@YOUR_VPS_IP
   ```
3. Open in your browser:
   - **MT5 GUI (noVNC):** `http://127.0.0.1:6080/vnc.html?host=127.0.0.1&port=6080&path=websockify&encrypt=0&resize=scale&autoconnect=1`
   - **Admin Dashboard:** `http://127.0.0.1:8085` _(set `DASHBOARD_SECURE_COOKIE=false` in `.env` when using HTTP over SSH tunnel)_

---

## Backtesting & Portfolio Allocation Best Practices

1. **Out-of-Sample Forward Validation:** In MT5 Strategy Tester (`Ctrl+R`), test over **3+ years** with **Modeling = `1 minute OHLC`** (for fast screening) followed by **`Every tick based on real ticks`** (for final spread/slippage validation), and set **Forward = `1/3`** so the final year is strictly out-of-sample.
2. **Multi-Core Speed:** On a 4-vCPU or 8-vCPU VPS, check the **Agents** tab in Strategy Tester — MT5 automatically utilizes all local cores in parallel (`SHM_SIZE=1g` and `PIDS_LIMIT=1024` in `docker-compose.yml` are pre-sized for multi-agent runs).
3. **Balanced Portfolio Risk:** When running multiple EAs together on one account (e.g., `SessionRangeBreakout_EA` on `M15` + `DonchianTurtle_EA` on `H4` + `BollingerRSI_MeanRev_EA` on `M15`), dial per-trade risk to **`0.50%`** per EA so simultaneous signals across uncorrelated strategies stay comfortable and well below your daily loss circuit breaker.
