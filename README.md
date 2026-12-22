# Multi-Strategy Forex Trading Bot Suite (MT5 + Dockerized Wine on Linux VPS)

A modular portfolio of **10 production-hardened MQL5 Expert Advisors** (9 trading EAs across **6 complementary market-regime strategies** + `Dashboard_Bridge_EA`) packaged with **30 curated `.set` presets**, a unified **Dockerized Ubuntu + WineHQ Staging + MetaTrader 5 + noVNC v1.5.0** runtime, and a **FastAPI + SQLite + WebSocket Web Command Center Dashboard**.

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
│   ├── deploy_eas.sh                    # Compiles all 10 EAs (or 1 target strategy) & installs all 30 presets
│   ├── attach_charts.sh                 # Enables AutoTrading & attaches all 8 validated ICT + Bridge charts
│   ├── backup_mt5.sh                    # Archives MT5 config, chart profiles, presets, logs & news CSV
│   ├── restore_mt5.sh                   # Restores a backup_mt5.sh archive into forex_mt5_suite_data
│   └── remote_deploy.ps1                # One-command Windows -> Linux VPS fresh install or backup migration
├── bridge/                              # MT5 <-> Web Dashboard Bridge (`Dashboard_Bridge_EA`, Magic 900001) & `BotBridge.mqh`
├── dashboard/                           # FastAPI + SQLite + WebSocket Web Command Center (Performance, EA Pause/Start, Trade Desk & Logs)
├── ma_20_50_200/                        # Suite 1: 20/50/200 MA & Multi-Timeframe H1 -> M5/M15
│   ├── src/MA_20_50_200_EA.mq5          #   Magic 2050200
│   ├── src/MTF_TrendPullback_EA.mq5     #   Magic 515200
│   └── presets/ (6 .set files)
├── session_range_breakout/              # Suite 2: Asian/Pre-NY Box -> London & NY Session Breakout
│   ├── src/SessionRangeBreakout_EA.mq5  #   Magic 710100
│   └── presets/ (3 .set files)
├── donchian_turtle_breakout/            # Suite 3: Donchian / Turtle System 1 (20/10) & System 2 (55/20)
│   ├── src/DonchianTurtle_EA.mq5        #   Magic 720200
│   └── presets/ (3 .set files)
├── bollinger_rsi_mean_reversion/        # Suite 4: Bollinger + RSI + Low-ADX Mean Reversion
│   ├── src/BollingerRSI_MeanRev_EA.mq5  #   Magic 730300
│   └── presets/ (3 .set files)
├── ict_forex/                           # Suite 5: Forex ICT Silver Bullet & ICT 2022 Mentorship Models
│   ├── include/ICTForex/                #   Shared NY DST Time, Structure/FVG/MSS, Risk, NewsFilter & Visuals library
│   ├── src/ICT_Forex_SilverBullet_EA.mq5 #  Magic 610200
│   ├── src/ICT_Forex_2022_EA.mq5        #   Magic 620200
│   └── presets/ (8 fx_*.set files)
├── ict_futures/                         # Suite 6: Futures & Index/Gold CFD ICT Silver Bullet & 2022 Models
│   ├── include/ICTFutures/              #   Self-contained Handle/Tick engine, ONH/ONL, 09:30 OR, NewsFilter & EOD flatten
│   ├── src/ICT_Futures_SilverBullet_EA.mq5 # Magic 630200
│   ├── src/ICT_Futures_2022_EA.mq5      #   Magic 640200
│   └── presets/ (6 .set files)
├── docker-compose.yml                   # Isolated bridge network, localhost-only VNC, multi-core limits
└── .env.example                         # Environment & multi-core resource configuration template
```

---

## Strategy Portfolio Matrix (Zero Magic-Number Overlap)

All 10 EAs (`9` trading EAs + `Dashboard_Bridge_EA`) use distinct `MagicNumber` identifiers so they can run **simultaneously on the same MT5 account** to diversify across trending, breakout, ranging, Forex ICT, and Futures/Indices ICT regimes:

| Strategy Folder                                                             | Expert Advisor                    | Magic Number | Market Regime                                  | Recommended Timeframes | Presets Included                                                                                                                    |
| :-------------------------------------------------------------------------- | :-------------------------------- | :----------: | :--------------------------------------------- | :--------------------: | :---------------------------------------------------------------------------------------------------------------------------------- |
| [`ma_20_50_200/`](./ma_20_50_200/README.md)                                 | `MA_20_50_200_EA.mq5`             |  `2050200`   | Swing Trend Crossover / Pullback               |       `H1`, `H4`       | `eurusd_h1_default.set`, `h4_option1_crossover.set`, `h4_option2_pullback_adx.set`                                                  |
| [`ma_20_50_200/`](./ma_20_50_200/README.md)                                 | `MTF_TrendPullback_EA.mq5`        |   `515200`   | Intraday Multi-TF (`H1` Trend → `M5`/`M15`)    |      `M15`, `M5`       | `mtf_m15_h1_3pair.set`, `mtf_m15_h1_cross.set`, `mtf_m5_h1_single.set`                                                              |
| [`session_range_breakout/`](./session_range_breakout/README.md)             | `SessionRangeBreakout_EA.mq5`     |   `710100`   | Time-Based Session Liquidity Expansion         |         `M15`          | `london_m15_closed_breakout.set`, `london_m15_oco_stop_orders.set`, `ny_overlap_m15_breakout.set`                                   |
| [`donchian_turtle_breakout/`](./donchian_turtle_breakout/README.md)         | `DonchianTurtle_EA.mq5`           |   `720200`   | Structural Channel Breakout & Pyramiding       |       `H1`, `H4`       | `turtle_sys1_h1_single_unit.set`, `turtle_sys1_h4_pyramiding.set`, `turtle_sys2_h4_macro_trend.set`                                 |
| [`bollinger_rsi_mean_reversion/`](./bollinger_rsi_mean_reversion/README.md) | `BollingerRSI_MeanRev_EA.mq5`     |   `730300`   | Low-ADX Range / Consolidation Reversion        |      `M15`, `H1`       | `meanrev_m15_reentry_midband.set`, `meanrev_h1_swing_range.set`, `meanrev_m15_asian_quiet.set`                                      |
| [`ict_forex/`](./ict_forex/README.md)                                       | `ICT_Forex_SilverBullet_EA.mq5`   |   `610200`   | Forex ICT Silver Bullet (1h NY Windows)        |      `M5`, `M15`       | `fx_sb_m5_london_nyam.set`, `fx_sb_m5_nyam_strict_liq.set`, `fx_sb_m5_retest_confirm.set`, `fx_sb_m5_eurusd_london_nyam_retest.set` |
| [`ict_forex/`](./ict_forex/README.md)                                       | `ICT_Forex_2022_EA.mq5`           |   `620200`   | Forex ICT 2022 Sweep → MSS → P/D FVG           |      `M5`, `M15`       | `fx_ict2022_m5_h1_default.set`, `fx_ict2022_m5_h1_retest.set`, `fx_ict2022_m15_h4_swing.set`, `fx_ict2022_m5_neutral_kz.set`        |
| [`ict_futures/`](./ict_futures/README.md)                                   | `ICT_Futures_SilverBullet_EA.mq5` |   `630200`   | Futures/Indices ICT Silver Bullet (NQ/ES/Gold) |      `M5`, `M15`       | `fut_sb_nq_ustec_m5_retest.set`, `fut_sb_es_us500_m5_retest.set`, `fut_sb_gold_xau_m5_retest.set`                                   |
| [`ict_futures/`](./ict_futures/README.md)                                   | `ICT_Futures_2022_EA.mq5`         |   `640200`   | Futures/Indices ICT 2022 (ONH/ONL + 09:30 OR)  |      `M5`, `M15`       | `fut_ict2022_nq_ustec_m5_retest.set`, `fut_ict2022_es_us500_m5_retest.set`, `fut_ict2022_gold_xau_m5_retest.set`                    |
| [`bridge/`](./bridge/README.md)                                             | `Dashboard_Bridge_EA.mq5`         |   `900001`   | Live MT5 ↔ Web Dashboard Bridge & Manual Desk  |       Any chart        | `bridge_default.set`                                                                                                                |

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
4. Waits for first-boot MT5 portable setup and compiles **all 10 Expert Advisors** + installs **all 30 `.set` presets** into both `MQL5/Presets/` and `MQL5/Profiles/Tester/`.
5. With `--attach-charts`, automatically enables `AutoTrading` and attaches all 8 validated charts (`EURUSDm M15` ×2, `GBPUSDm M15`, `US500m M5` ×2, `USTECm M5` ×2, `Dashboard_Bridge_EA`); with `--restore <archive>`, restores your saved backup automatically.

### Option B — Manual Control

```bash
cp .env.example .env
nano .env                      # Set VNC_PASSWORD, DASHBOARD_* auth, and CPU_LIMIT / MEM_LIMIT
chmod 600 .env
docker compose up -d --build
./scripts/deploy_eas.sh        # Compile all 10 EAs (or pass one folder, e.g. ./scripts/deploy_eas.sh ict_forex)
```

### Option C — Migrating or Cloning to Another VPS

Use the automated restore flag (`./scripts/setup_vps.sh --restore <backup.tar.gz>`) or run [`remote_deploy.ps1`](./scripts/remote_deploy.ps1) with `-BackupFile` from Windows:

1. On the source VPS, run `./scripts/backup_mt5.sh` (creates `backups/mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz`).
2. Run `.\scripts\remote_deploy.ps1 -TargetHost NEW_VPS_IP -User ubuntu -BackupFile .\mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz` (or copy the backup to the new VPS and run `./scripts/setup_vps.sh --restore /path/to/backup.tar.gz` / `./scripts/restore_mt5.sh`). See [`docs/SYSTEM_DOCUMENTATION.md`](./docs/SYSTEM_DOCUMENTATION.md#20-setting-up-elsewhere-or-migrating-to-a-new-vps) for details.

### Option C — Migrating or Cloning to Another VPS

To clone your already-configured MT5 charts, `AutoTrading` state, broker `Config/`, `.ex5` binaries, and `.set` presets onto a new `x86_64` VPS:
Use the automated restore flag (`./scripts/setup_vps.sh --restore <backup.tar.gz>`) or run [`remote_deploy.ps1`](./scripts/remote_deploy.ps1) with `-BackupFile` from Windows:

1. On the source VPS, run `./scripts/backup_mt5.sh` (creates `backups/mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz`).
2. Copy the repo (`.env.example` → `.env` configured with `chmod 600`) and backup file to the new VPS, then run `./scripts/setup_vps.sh`.
3. Stop `forex-mt5-suite`, extract the backup into `/config/.wine/drive_c/Program Files/MetaTrader 5` inside the `forex_mt5_suite_data` volume, and restart `forex-mt5-suite`. See [`SYSTEM_DOCUMENTATION.md`](./SYSTEM_DOCUMENTATION.md#20-setting-up-elsewhere-or-migrating-to-a-new-vps) for exact commands.
4. Run `.\scripts\remote_deploy.ps1 -TargetHost NEW_VPS_IP -User ubuntu -BackupFile .\mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz` (or copy the backup to the new VPS and run `./scripts/setup_vps.sh --restore /path/to/backup.tar.gz` / `./scripts/restore_mt5.sh`). See [`SYSTEM_DOCUMENTATION.md`](./SYSTEM_DOCUMENTATION.md#20-setting-up-elsewhere-or-migrating-to-a-new-vps) for details.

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
