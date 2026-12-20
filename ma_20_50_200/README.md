# Forex 20/50/200 MA Crossover Bot (MT5 + Dockerized Wine on Linux VPS)

A native **MQL5 Expert Advisor** (`MA_20_50_200_EA.mq5`) packaged with a **Dockerized Ubuntu + Wine + MetaTrader 5 + noVNC** runtime for 24/5 execution on a Linux VPS.

> **Safety Notice:** Algorithmic trading involves real financial risk. This bot ships with `InpAllowLiveTrading = false` by default so it will **only** run in Strategy Tester or on a **Demo account** until you explicitly enable live trading.

---

## Project Structure

```text
trading-bot/
├── docker/
│   ├── Dockerfile              # Ubuntu 22.04 + WineHQ Staging 12.0 + Xvfb + Fluxbox + x11vnc + noVNC
│   └── start.sh                # Display, VNC, MT5 auto-install, and terminal watchdog
├── src/
│   ├── MA_20_50_200_EA.mq5         # Single-TF 20/50/200 MA EA (Crossover, Alignment, Pullback + ADX)
│   └── MTF_TrendPullback_EA.mq5    # Multi-TF EA (H1/H4 20/50/200+ADX trend -> M5/M15 execution)
├── presets/
│   ├── eurusd_h1_default.set       # MA_20_50_200_EA default preset
│   ├── h4_option1_crossover.set    # MA_20_50_200_EA H4 crossover preset (no trail, 2x/4x ATR)
│   ├── h4_option2_pullback_adx.set # MA_20_50_200_EA H4 pullback + ADX + ATR trail preset
│   ├── mtf_m15_h1_3pair.set        # MTF_TrendPullback_EA M15 + H1 preset (~2-3 trades/day across 3 pairs)
│   ├── mtf_m5_h1_single.set        # MTF_TrendPullback_EA M5 + H1 single-pair preset (1-3 trades/day)
│   └── mtf_m15_h1_cross.set        # MTF_TrendPullback_EA M15 9/21 cross filtered by H1 trend
├── scripts/
│   ├── deploy_ea.sh                # Copies & compiles all .mq5 EAs (or a target EA) + presets via MetaEditor
│   └── backup_mt5.sh               # Exports MT5 profiles, config, presets, and logs
├── installers/                 # Drop your broker's custom mt5setup.exe here (optional)
├── docker-compose.yml          # Localhost-bound VNC/noVNC, persistent volume, auto-restart
├── .env.example                # Environment configuration template
└── README.md
```

---

## Strategy Overview

### 1. `MA_20_50_200_EA.mq5` (Single-Timeframe — `Magic 2050200`)
- Supports **Trend-Filtered Crossover**, **Triple Alignment**, and **Pullback-to-MA** modes on `20/50/200` EMA/SMA with `ADX(14)` filter, ATR/fixed SL & TP, ATR-scaled Break-Even & Trailing Stop, equity `%` risk sizing, spread filter, daily loss circuit breaker, and `InpAllowLiveTrading = false` safety lock.

### 2. `MTF_TrendPullback_EA.mq5` (Multi-Timeframe `H1 → M5/M15` — `Magic 515200`)
- **Higher-Timeframe Trend (`H1` default, strictly closed bars `[1]`/`[2]`):** `20/50/200` EMA stack, fast-EMA slope, `Close` vs `50` EMA, and `ADX(14) >= 20`.
- **Execution Timeframe (`M5` or `M15`, closed bars `[1]`/`[2]`):** Selectable **Pullback-to-EMA + RSI Dip + Rejection Close** (`TRIGGER_PULLBACK_RSI`), **HTF-Aligned LTF EMA Crossover** (`TRIGGER_LTF_EMA_CROSS`), or **Hybrid** (`TRIGGER_PULLBACK_OR_X`).
- **Intraday Guardrails:** London/NY session filter (`07:00–19:00`), Friday cutoff, `ATR` min/max volatility bounds, **Spread-to-SL `%` guard** (`<= 15%`), restart-safe daily trade cap (`2–3`/day), consecutive-loss pause (`2`), portfolio max-positions cap (`3`), `2.5%` daily loss circuit breaker, and `InpAllowLiveTrading = false`.

---

## Linux VPS Requirements

- **OS:** Ubuntu 22.04 / 24.04 LTS (x86_64 — Wine requires x86_64, not ARM)
- **Specs:** **2 vCPU**, **2–4 GB RAM**, **20+ GB SSD**
- **Software:** Docker Engine + Docker Compose plugin (`docker compose`)

---

## Step-by-Step Deployment Guide

### 1. Copy Project to Your Linux VPS

Upload this folder to your VPS (for example via `git` or `scp`):

```bash
scp -r trading-bot user@YOUR_VPS_IP:~/trading-bot
ssh user@YOUR_VPS_IP
cd ~/trading-bot
```

### 2. Configure `.env` (and Optional Broker Installer)

```bash
cp .env.example .env
nano .env
```

Set a strong `VNC_PASSWORD`.

*(Optional)* If your Forex broker provides a custom `mt5setup.exe`, place it inside `./installers/` and set `MT5_INSTALLER=your_broker_mt5setup.exe` in `.env`. Otherwise the container automatically downloads the official MetaQuotes installer on first boot.

### 3. Build and Start the Container

```bash
chmod +x scripts/deploy_ea.sh scripts/backup_mt5.sh
docker compose up -d --build
docker compose logs -f
```

> First build downloads WineHQ Staging (~5–6 minutes). Subsequent startups take a few seconds because the Wine prefix and MT5 installation persist in the `forex_mt5_wine_data` Docker volume.

### VPS Isolation Safeguards

The `docker-compose.yml` is configured to coexist safely alongside other production services on the same VPS:
- **Isolated Network:** Dedicated bridge network `trading_bot_isolated_net` (`172.28.0.0/24`), completely separated from other Docker networks.
- **Resource & OOM Caps:** `cpus: 0.65`, `cpu_shares: 256`, `mem_limit: 900m`, `memswap_limit: 1700m`, `oom_score_adj: 500`, `pids_limit: 256`, `no-new-privileges:true`.
- **Localhost-Only GUI Ports:** `127.0.0.1:6080` (noVNC) and `127.0.0.1:5900` (VNC) are unreachable from the public internet.

### 4. Access MT5 Securely Over an SSH Tunnel (noVNC)

Ports `6080` and `5900` are bound strictly to `127.0.0.1` on the VPS so VNC is **never exposed to the public internet**.

From your **local computer**, open an SSH tunnel:

```bash
ssh -L 6080:127.0.0.1:6080 user@YOUR_VPS_IP
```

Then open your local browser to:

```text
http://127.0.0.1:6080/vnc.html
```

Enter your `VNC_PASSWORD` to view the MetaTrader 5 desktop.

### 5. Log Into Your Broker Demo Account

Inside MT5 (via noVNC):
1. Click **File → Open an Account** (or **File → Login to Trade Account**).
2. Search for your broker server and sign in with your **Demo** credentials.
3. Enable the **Algo Trading** toolbar button (must show a green play icon).

### 6. Deploy & Compile the Expert Advisor

Back in your VPS SSH terminal:

```bash
./scripts/deploy_ea.sh
```

This copies `src/MA_20_50_200_EA.mq5` and `presets/*.set` into MT5's portable `MQL5/` folder and compiles the EA headlessly using `metaeditor64.exe`.

Verify the output ends with `SUCCESS: Compiled binary ready`.

### 7. Backtest in MT5 Strategy Tester

1. In MT5 (via noVNC), press **`Ctrl + R`** to open **Strategy Tester**.
2. Choose **Single**, select `MA_20_50_200_EA`, symbol `EURUSD`, timeframe `H1`, and modeling **`Every tick based on real ticks`** (or `1 minute OHLC`).
3. On the **Inputs** tab, right-click → **Load** → select `eurusd_h1_default.set`.
4. Run over at least 2 years of history and review the **Backtest**, **Graph**, and **Journal** tabs.

### 8. Forward-Test on Demo

1. Open your target chart (e.g., `EURUSD` `H1`).
2. In the **Navigator** panel, right-click **Expert Advisors → Refresh**.
3. Drag `MA_20_50_200_EA` onto the chart, check **Allow Algo Trading** on the Common tab, load your `.set` preset on the Inputs tab, and click **OK**.
4. Confirm the HUD in the top-left of the chart shows `[DEMO/TEST]` and `[ACTIVE]`.
5. Test reboot resilience:
   ```bash
   docker compose restart
   ```
   Verify MT5 restarts automatically with your chart and EA intact.

---

## Operations & Maintenance

- **Check container status & logs:**
  ```bash
  docker compose ps
  docker compose logs --tail=100 mt5-wine
  ```
- **Update EA code after edits:**
  Edit `src/MA_20_50_200_EA.mq5`, run `./scripts/deploy_ea.sh`, and refresh/re-attach in MT5.
- **Backup MT5 config, presets, and logs:**
  ```bash
  ./scripts/backup_mt5.sh
  ```
- **Go-Live Checklist (only after 1–2+ weeks of clean Demo forward-testing):**
  - Verify broker spread and execution slippage match your backtest assumptions.
  - Review `InpRiskPercent` (start conservatively at `0.25%–0.5%`), `InpMaxLotSize`, and `InpMaxDailyLossPct`.
  - Log into your live account in MT5 and explicitly change `InpAllowLiveTrading` to `true`.
