# AGENT_SETUP_SPEC.md — End-to-End Setup & Deployment Specification for AI Agents

> **Audience:** Autonomous AI coding/DevOps agents (Antigravity, Claude Code, Cursor, Codex, etc.) tasked with provisioning, deploying, verifying, or migrating this MetaTrader 5 trading-bot suite on a Linux VPS.
> **Companion Docs:** Read [`../AGENTS.md`](../AGENTS.md) for codebase architecture & EA rules, [`TRADING_GUIDE.md`](./TRADING_GUIDE.md) for EA/preset semantics, and [`SYSTEM_DOCUMENTATION.md`](./SYSTEM_DOCUMENTATION.md) for complete system & migration details.

---

## 1. Objective & Definition of Done

Your job is to provision an **isolated, reproducible, headless-accessible MetaTrader 5 runtime** inside Docker + Wine on an `x86_64` Linux VPS, compile all **9 MQL5 Expert Advisors** with **`0 errors, 0 warnings`**, install all **29 curated `.set` presets** into both live and Strategy Tester paths, verify container health and security isolation, and hand the user a ready-to-connect SSH-tunneled noVNC URL — **without disturbing any co-hosted services on the VPS**.

Setup is **NOT complete** until every item in **Section 9 (Final Verification Gate)** passes.

---

## 2. Non-Negotiable Invariants (NEVER Violate)

1. **Architecture:** Target host **MUST** be `x86_64` (`amd64`) Linux. Wine + MT5 x64 will not run natively on ARM64 (`aarch64`). Abort and inform the user if `uname -m` is not `x86_64`.
2. **Wine Version Pin:** `docker/Dockerfile` pins and holds `winehq-staging=12.0~rc3~jammy-1` in `win11` mode (`WINEARCH=win64`). **Do NOT upgrade to Wine 10/11 stable or unpin** — stable Wine triggers MT5's anti-debug guard (`"A debugger has been found running in your system"`).
3. **Modern noVNC (`v1.5.0`) + IPv4 `127.0.0.1:5900`:** `docker/Dockerfile` installs noVNC `v1.5.0` from GitHub tarball (NOT Ubuntu 22.04's obsolete `novnc` apt package, which hangs endlessly on modern Chromium/Firefox), and `docker/start.sh` points `websockify` explicitly to `127.0.0.1:5900` (NOT `localhost:5900`, which breaks on IPv6 `::1`).
4. **Strict Network & Host Isolation:**
   - Ports `6080` (noVNC) and `5900` (VNC) **MUST** bind to `127.0.0.1` only — never `0.0.0.0`.
   - Container runs as non-root user `trader` (`uid 1000`) with `no-new-privileges:true` and log rotation (`15m × 3`).
   - Uses an isolated Docker bridge subnet (`172.29.0.0/24` by default). Check existing VPS Docker subnets before starting; change only if colliding.
   - **NEVER restart, stop, prune images of, or alter co-hosted services/databases** on a shared VPS.
5. **Demo-First Safety Lock:** Every EA **MUST** retain `InpAllowLiveTrading = false` by default and keep the `ACCOUNT_TRADE_MODE_REAL` block in `OnInit()`. Never enable live trading without explicit user authorization.
6. **Secrets Hygiene:** Never commit `.env` or real `VNC_PASSWORD` values to Git, logs, or docs. Set `.env` permissions to `chmod 600`.
7. **LF Line Endings:** Every `.sh`, `Dockerfile`, `.yml`, `.mq5`, `.mqh`, and `.set` file **MUST** use Unix `LF` (`\n`) line endings — never `CRLF` (`\r\n`).
8. **MetaEditor Under Running MT5:** **NEVER** run `wineserver -w` or `wineserver -k` during EA deployment while `terminal64.exe` is running (it blocks forever or kills the live terminal). Compile hot with `metaeditor64.exe` and poll `pgrep -fi metaeditor64.exe`.

---

## 3. Phase 0 — Pre-Flight VPS Audit (Run Before Changing Anything)

SSH into the target VPS and run a read-only audit:

```bash
uname -m
cat /etc/os-release | grep PRETTY_NAME
nproc
free -h
df -h /
command -v docker && docker --version && docker compose version || echo "DOCKER_MISSING"
sudo docker ps -a --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" 2>/dev/null || true
sudo docker network ls 2>/dev/null || true
ss -tlnp 2>/dev/null | grep -E ':(5900|6080)\b' || echo "PORTS_FREE"
```

### Pre-Flight Decision Gates

| Check | Requirement | Action if Failed |
| :--- | :--- | :--- |
| `uname -m` | Must be `x86_64` | **STOP.** Inform user MT5 under Wine requires `x86_64` VPS. |
| Free Disk (`df -h /`) | **`>= 15 GB`** free recommended (`10 GB` hard min) | Warn user before building (Wine image ~4.3 GB + MT5 + tick caches ~2–5 GB). |
| RAM + Swap (`free -h`) | Min `2 GB` RAM (`4–8 GB` ideal); add `2–3 GB` swap if RAM `< 4 GB` | Ask user before adding swap on a shared VPS, or cap `MEM_LIMIT` conservatively (see Phase 2). |
| Subnet `172.29.0.0/24` | Check `docker network inspect` on existing networks | If `172.29.0.0/24` is already used, pick an unused `/24` (e.g., `172.30.0.0/24`) in `docker-compose.yml`. |
| Ports `5900` / `6080` | Must be free on `127.0.0.1` | If occupied, override `NOVNC_PORT` / `VNC_PORT` in `.env` (keep `127.0.0.1:` binding). |
| Existing MT5 Container | Check if `forex-mt5-suite` or `forex-mt5-wine` already exists | If already running with active MT5 login, **do NOT recreate or wipe its `/config` volume** — sync code and deploy hot via `scripts/deploy_eas.sh`. |

---

## 4. Phase 1 — Transfer Repository & Verify Integrity

Recommended install path on VPS: **`/opt/trading-bot`**.

### Option A — Git Clone (Preferred on VPS with Git access)
```bash
sudo mkdir -p /opt/trading-bot && sudo chown "$USER:$USER" /opt/trading-bot
git clone <REPO_URL> /opt/trading-bot
cd /opt/trading-bot
```

### Option B — Tarball + SCP From Local Machine
> **Windows PowerShell Pitfall:** NEVER pipe `tar -czf - | ssh ...` from Windows PowerShell 5.1 (text-stream encoding corrupts gzip bytes). Always write the archive to a temporary file, `scp` it, extract on Linux, and delete both temporary archives.

```powershell
# From Windows PowerShell:
tar --exclude='.git' --exclude='.env' -czf "$env:TEMP\trading-bot.tar.gz" -C "C:\path\to\trading-bot" .
scp "$env:TEMP\trading-bot.tar.gz" user@VPS_IP:/tmp/trading-bot.tar.gz
Remove-Item "$env:TEMP\trading-bot.tar.gz" -Force
```
```bash
# On VPS:
sudo mkdir -p /opt/trading-bot && sudo chown "$USER:$USER" /opt/trading-bot
tar -xzf /tmp/trading-bot.tar.gz -C /opt/trading-bot/
rm -f /tmp/trading-bot.tar.gz
```

### Phase 1 Gate (Must Pass)
```bash
cd /opt/trading-bot
# Strip accidental CRLF from shell scripts & ensure executable bits
sed -i 's/\r$//' docker/start.sh scripts/*.sh
chmod +x docker/start.sh scripts/*.sh
# Verify all 6 strategy suites + bridge (10 EAs, 30 presets) exist
find . -maxdepth 3 -name "*.mq5" | sort | wc -l    # MUST equal 10
find . -maxdepth 3 -name "*.set" | sort | wc -l    # MUST equal 30
```

---

## 5. Phase 2 — Configure `.env` & Resource Caps

You can either run `./scripts/setup_vps.sh` (automated one-shot for a **dedicated** fresh VPS — installs Docker, auto-tunes `.env`, builds, waits for MT5, and compiles all 9 EAs) **OR** perform Phases 2–4 manually when installing on a **co-hosted / shared** VPS where tighter resource caps and isolation matter.

### Manual `.env` Creation
```bash
cd /opt/trading-bot
cp .env.example .env
VNC_PW="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 20)"
sed -i "s|^VNC_PASSWORD=.*|VNC_PASSWORD=${VNC_PW}|" .env
chmod 600 .env
```

### Resource Sizing Matrix (Match to VPS Hardware)

| VPS Profile | `CPU_LIMIT` | `MEM_LIMIT` | `MEMSWAP_LIMIT` | `SHM_SIZE` | `SCREEN_RESOLUTION` | Notes |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **Shared / Small (1–2 vCPU, 1.5–2 GB RAM)** | `0.65`–`1.20` | `900m` | `1700m` | `256m` | `1280x800x16` | Also add `cpu_shares: 256` & `oom_score_adj: 500` in compose override so co-hosted DBs win OOM priority. |
| **Standard Dedicated (2 vCPU, 4 GB RAM)** | `1.70` | `3072m` | `5120m` | `512m` | `1600x900x24` | Smooth single-agent backtesting + 24/5 Demo charts. |
| **Recommended Dedicated (4+ vCPU, 8+ GB RAM)** | `3.50` | `5g` | `7g` | `1g` | `1600x900x24` | Fast multi-core Strategy Tester optimizations (`PIDS_LIMIT=1024`). |

*(Optional)* If the user provides a broker-specific MT5 installer (e.g., Exness/FTMO `mt5setup.exe`), place it in `/opt/trading-bot/installers/` and set `MT5_INSTALLER=<filename>.exe` in `.env`. Otherwise leave `MT5_INSTALLER=mt5setup.exe` and `MT5_AUTO_INSTALL=true` to download MetaQuotes' official installer automatically.

---

## 6. Phase 3 — Build Image, Start Container & Verify MT5 Boot

```bash
cd /opt/trading-bot
docker compose up -d --build
```

> First build takes ~4–6 minutes (downloads Ubuntu 22.04 packages, noVNC v1.5.0, and WineHQ Staging 12.0~rc3). First boot initializes `/config/.wine` in `win11` mode and installs MT5 into `/config/.wine/drive_c/Program Files/MetaTrader 5/` (persisted in named Docker volume `forex_mt5_suite_data`).

### Phase 3 Gate (Wait & Assert All 4 Checks)
```bash
# 1. Container running & healthy (Xvfb + websockify active)
docker ps --filter "name=forex-mt5-suite" --format "{{.Names}} {{.Status}}"
# Expect: healthy

# 2. Ports strictly bound to 127.0.0.1 (NEVER 0.0.0.0)
docker port forex-mt5-suite
# Expect: 5900/tcp -> 127.0.0.1:5900 and 6080/tcp -> 127.0.0.1:6080

# 3. Verify MT5 binaries & unpacked Standard Library (Trade.mqh) exist
docker exec forex-mt5-suite bash -c '
  MT5="/config/.wine/drive_c/Program Files/MetaTrader 5"
  ls -lh "$MT5/terminal64.exe" "$MT5/MetaEditor64.exe" "$MT5/MQL5/Include/Trade/Trade.mqh"
'

# 4. Verify terminal64.exe is alive in /portable mode
docker exec forex-mt5-suite pgrep -af "terminal64.exe"
```

*Fallback if `terminal64.exe` is still missing after 6 minutes:* Check `docker logs --tail=80 forex-mt5-suite` and `/tmp/mt5_install.log` inside the container. Some broker-branded installers ignore `/auto` and display a Next/Finish GUI wizard — in that case, instruct the user to open noVNC (Phase 5) and click Next once.

---

## 7. Phase 4 — Compile All 9 EAs & Install All 29 Presets

Run the canonical root deploy script:

```bash
cd /opt/trading-bot
./scripts/deploy_eas.sh
```

How `scripts/deploy_eas.sh` works:
- Auto-detects `forex-mt5-suite` (or `forex-mt5-wine` on legacy setups).
- Uses `/workspace/strategies/*` if bind-mounted; otherwise automatically stages strategy directories into `/tmp/deploy_stage` via `docker cp` + `chown trader:trader` and cleans up on exit.
- Copies `ict_forex/include/ICTForex/*.mqh` → `MQL5/Include/ICTForex/` and `ict_futures/include/ICTFutures/*.mqh` → `MQL5/Include/ICTFutures/`.
- Copies all **29 `.set` presets** into **BOTH**:
  - `MQL5/Presets/` *(used when attaching an EA to a live chart)*
  - `MQL5/Profiles/Tester/` *(used when clicking Load in Strategy Tester)*
- Compiles each `.mq5` from inside `MT5_DIR` using space-free relative paths (`/compile:MQL5\Experts\<EA>.mq5 /inc:MQL5 /log:MQL5\Experts\<EA>.log`), decodes the UTF-16LE MetaEditor log, and fails non-zero unless `Result: 0 errors` and `<EA>.ex5` exist.

### Phase 4 Gate (Must Pass — Strictly `0 errors, 0 warnings`)
```bash
docker exec forex-mt5-suite bash -c '
  MT5="/config/.wine/drive_c/Program Files/MetaTrader 5"
  echo "EX5 count: $(ls "$MT5/MQL5/Experts/"*.ex5 | wc -l)"
  ls -lh "$MT5/MQL5/Experts/"*.ex5
  echo "ICT includes:"
  ls "$MT5/MQL5/Include/ICTForex/" "$MT5/MQL5/Include/ICTFutures/"
  echo "Presets count: $(ls "$MT5/MQL5/Presets/"*.set | wc -l)"
  echo "Tester presets count: $(ls "$MT5/MQL5/Profiles/Tester/"*.set | grep -vE "^[A-Z]" | wc -l)"
'
```
Assert:
- **9 `.ex5` files** present:
  1. `MA_20_50_200_EA.ex5` (`Magic 2050200`)
  2. `MTF_TrendPullback_EA.ex5` (`Magic 515200`)
  3. `SessionRangeBreakout_EA.ex5` (`Magic 710100`)
  4. `DonchianTurtle_EA.ex5` (`Magic 720200`)
  5. `BollingerRSI_MeanRev_EA.ex5` (`Magic 730300`)
  6. `ICT_Forex_SilverBullet_EA.ex5` (`Magic 610200`)
  7. `ICT_Forex_2022_EA.ex5` (`Magic 620200`)
  8. `ICT_Futures_SilverBullet_EA.ex5` (`Magic 630200`)
  9. `ICT_Futures_2022_EA.ex5` (`Magic 640200`)
  10. `Dashboard_Bridge_EA.ex5` (`Magic 900001` — connects MT5 to `trading-bot-dashboard`)
- **30 `.set` files** in `MQL5/Presets/` and all **30** copied to `MQL5/Profiles/Tester/`.
- Zero compiler errors and zero compiler warnings in MetaEditor logs.

---

## 8. Phase 5 — User Handoff: Broker Login & News Filter Initialization

An AI agent **cannot** supply the user's broker credentials or click through broker login unless explicitly instructed. Provide the user these exact 4 steps:

1. **Open SSH tunnel from local computer:**
   ```bash
   ssh -L 6080:127.0.0.1:6080 <USER>@<VPS_IP>
   ```
2. **Open noVNC in browser:**
   ```text
   http://127.0.0.1:6080/vnc.html?host=127.0.0.1&port=6080&path=websockify&encrypt=0&resize=scale&autoconnect=1
   ```
   Retrieve password securely via `grep '^VNC_PASSWORD=' /opt/trading-bot/.env`.
3. **In MT5 GUI:**
   - **File → Login to Trade Account** → connect to **Demo** account first.
   - Click **Algo Trading** toolbar button (green play arrow).
   - Right-click **Navigator → Expert Advisors → Refresh** to see all 9 EAs.
   - Confirm broker server GMT offset & DST mode (`Exness = GMT+0 / DST NONE`; `FTMO/IC Markets = GMT+2 / US DST`) and match `InpBrokerBaseGMTOffset` / `InpBrokerDSTMode` in presets.
4. **One-Time Historical News Cache Export (for ICT Strategy Tester backtests):**
   - Drag `ICT_Forex_SilverBullet_EA` (or any ICT EA) onto one live Demo chart (e.g., `EURUSDm M5`) for 5 seconds.
   - Because MT5 disables `CalendarValueHistory()` inside Strategy Tester agents, attaching once live exports multi-year Medium/High events (`2020–present`) to:
     `/config/.wine/drive_c/users/trader/AppData/Roaming/MetaQuotes/Terminal/Common/Files/mt5_high_impact_news.csv`
   - Verify export succeeded:
     ```bash
     docker exec forex-mt5-suite bash -c '
       CSV="/config/.wine/drive_c/users/trader/AppData/Roaming/MetaQuotes/Terminal/Common/Files/mt5_high_impact_news.csv"
       [ -s "$CSV" ] && echo "NEWS_CSV_OK ($(wc -l < "$CSV") events)" || echo "NEWS_CSV_NOT_EXPORTED_YET"
     '
     ```

---

## 9. Final Verification Gate & Handoff Report

Before marking setup complete, run and confirm every check:

| # | Check | Pass Criteria |
| :-: | :--- | :--- |
| 1 | Container status | `Up ... (healthy)` (`Xvfb`, `x11vnc`, `websockify`, `terminal64.exe` running) |
| 2 | Localhost port binding | `5900` and `6080` bound strictly to `127.0.0.1` |
| 3 | Co-hosted services | Unchanged uptime & healthy status for all pre-existing containers |
| 4 | Compiled binaries | All **9** `.ex5` files built with **`0 errors, 0 warnings`** |
| 5 | Presets | All **29** `.set` files present in both `MQL5/Presets/` and `MQL5/Profiles/Tester/` |
| 6 | Safety lock | `grep -rn "InpAllowLiveTrading\s*=\s*true" */src/ */presets/` returns **0 matches** |
| 7 | `.env` permissions | `600` (`-rw-------`), not tracked by Git |
| 8 | Disk headroom | `df -h /` shows `< 80%` used (alert user if `>= 85%`) |

---

## 10. Ongoing Agent Maintenance & Coding Standards

### A. Before Editing & Recompiling Any `.mq5` / `.mqh` / `.set`
Run static validation locally before uploading to the VPS:
1. **LF-only line endings** across all modified files.
2. **Balanced delimiters** (`()`, `{}`, `[]`) outside comments/strings.
3. **Zero static `double` arrays passed to `ArraySetAsSeries`** — always declare dynamic arrays (`double buf[];`) to avoid MQL5 Warning 63.
4. **100% Preset-to-Input Parity:** Every `input` variable (`Inp*`, excluding `input group`) declared in an `.mq5` file must appear with exact spelling in **every** `.set` preset belonging to that EA (including blank string inputs like `InpNewsCurrencies=`).
5. **Broker Portability:** Always use `ORDER_TIME_GTC` for pending limit/stop orders and enforce exact expiration inside `OnTick()` (some brokers reject `ORDER_TIME_SPECIFIED`).
6. **Unique Magic Numbers:** Never reuse `2050200`, `515200`, `710100`, `720200`, `730300`, `610200`, `620200`, `630200`, `640200`.
7. **Hot Deploy Without Restarting MT5:** Upload changed strategy folder and run `./scripts/deploy_eas.sh <strategy_folder>` — never restart the container just to update an EA.

### B. Reading MT5 Logs Programmatically (UTF-16LE Encoding!)
All MT5 runtime and Strategy Tester logs are **UTF-16LE** (with BOM `\xff\xfe`):
- Terminal log: `<MT5_DIR>/logs/YYYYMMDD.log`
- Live EA `Experts` log: `<MT5_DIR>/MQL5/Logs/YYYYMMDD.log`
- Strategy Tester summary log: `<MT5_DIR>/Tester/logs/YYYYMMDD.log`
- Strategy Tester agent detailed log: `<MT5_DIR>/Tester/Agent-127.0.0.1-3000/logs/YYYYMMDD.log`

Always decode with `iconv -f UTF-16LE -t UTF-8` or Python `raw.decode("utf-16-le", "ignore")`.

### C. Disk Hygiene on Small VPS Hosts
Real-tick downloads (`Bases/<Broker>/ticks/`) and Strategy Tester copies (`Tester/bases/<Broker>/ticks/`) can grow to several GB quickly and cause `Disk full (112)` errors.
- Safe to purge while MT5 is idle: unused crypto tick caches (`BTC*`, `ETH*`, `XRP*`, etc.), duplicate `Tester/bases/<Broker>/ticks/`, and `Tester/cache/*`.
- **NEVER delete** `Config/`, `Profiles/`, `MQL5/Experts/`, `MQL5/Presets/`, or active `Common/Files/mt5_high_impact_news.csv`.
- Take backups before major upgrades with `./scripts/backup_mt5.sh`.

---

## 11. Known Failure Modes & Exact Fixes

| Symptom | Root Cause | Exact Fix |
| :--- | :--- | :--- |
| `"A debugger has been found running in your system"` | Wine 10/11 stable anti-debug bug | Pin `winehq-staging=12.0~rc3~jammy-1` + `winecfg -v=win11` (already in `docker/Dockerfile`). |
| noVNC browser tab spins endlessly ("Loading...") | Ubuntu 22.04 apt `novnc` (2018) or `websockify` targeting IPv6 `localhost` | Use noVNC `v1.5.0` tarball + `websockify ... 6080 127.0.0.1:5900` (already in `docker/`). |
| MetaEditor compile hangs forever | Running `wineserver -w` while `terminal64.exe` is alive, or space-containing paths | `cd "${MT5_DIR}"`, pass `/compile:MQL5\Experts\<EA>.mq5`, wait via `pgrep -fi metaeditor64.exe`. |
| Preset missing in Strategy Tester `Load` dialog | Preset copied only to `MQL5/Presets/` | Always copy `.set` files to **both** `MQL5/Presets/` AND `MQL5/Profiles/Tester/`. |
| ICT Strategy Tester logs `NO_CSV_CACHE` / skips news filter | `CalendarValueHistory()` returns `0` inside MT5 Tester agents | Attach any ICT EA once to a live Demo chart to auto-export `Common\Files\mt5_high_impact_news.csv`. |
| Futures ICT skips almost all 2026 setups | Hardcoded `InpMaxSLUnits` too small for higher index prices (e.g., NQ ~29,800) | Keep `InpMaxSLUnits=0.0` and govern max SL dynamically via `InpMaxSLATR=4.0–4.5`. |
| `US500m` / symbol throws `Disk full (112)` during tick sync | Multi-GB crypto + duplicate `Tester/bases/` tick caches | Clear unused crypto tick caches & `Tester/bases/<Broker>/ticks/`; screen with `1 minute OHLC`. |
| Capitalized `8–9 KB` `<EA_Name>.set` files appear in `Tester` | MT5 auto-saves last-run input state into `MQL5/Profiles/Tester/` | Normal MT5 behavior; always instruct user to load lowercase `2–3 KB` curated presets. |
