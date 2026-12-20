#!/usr/bin/env bash
# One-command bootstrap for a fresh x86_64 Ubuntu 22.04 / 24.04+ Linux VPS:
# 1. Installs Docker Engine & Compose plugin if not already installed
# 2. Creates .env with a generated 16-character VNC_PASSWORD (chmod 600) and auto-tuned CPU/RAM caps
# 3. Builds and starts the isolated forex-mt5-suite container
# 4. Waits for first-boot MetaTrader 5 installation and compiles all 5 Expert Advisors
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

if [ "$(uname -m)" != "x86_64" ]; then
    echo "ERROR: MetaTrader 5 under Wine requires an x86_64 (amd64) Linux VPS (detected: $(uname -m))."
    exit 1
fi

# 1. Ensure Docker & Docker Compose exist
if ! command -v docker >/dev/null 2>&1; then
    echo "==> Docker not found. Installing official Docker Engine..."
    curl -fsSL https://get.docker.com | sudo sh
    sudo usermod -aG docker "${USER}" || true
fi

DOCKER_CMD="docker"
if ! docker info >/dev/null 2>&1; then
    DOCKER_CMD="sudo docker"
fi

# 2. Create & auto-tune .env based on actual VPS vCPUs and RAM if .env does not exist
if [ ! -f .env ]; then
    cp .env.example .env
    VNC_PW="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 16)"

    TOTAL_CPUS="$(nproc)"
    TOTAL_MEM_MB="$(awk '/MemTotal/ {printf "%d", $2/1024}' /proc/meminfo)"

    # Leave ~15-20% CPU & ~1 GB RAM headroom for host OS / co-hosted services
    CPU_CAP="$(awk -v c="${TOTAL_CPUS}" 'BEGIN { cap = (c > 1) ? c * 0.85 : 0.75; printf "%.2f", cap }')"
    MEM_CAP_MB=$(( TOTAL_MEM_MB > 2400 ? TOTAL_MEM_MB - 1024 : TOTAL_MEM_MB * 60 / 100 ))
    SWAP_CAP_MB=$(( MEM_CAP_MB + 2048 ))
    SHM_MB=$(( MEM_CAP_MB >= 3500 ? 1024 : 512 ))

    sed -i "s|^VNC_PASSWORD=.*|VNC_PASSWORD=${VNC_PW}|" .env
    sed -i "s|^CPU_LIMIT=.*|CPU_LIMIT=${CPU_CAP}|" .env
    sed -i "s|^MEM_LIMIT=.*|MEM_LIMIT=${MEM_CAP_MB}m|" .env
    sed -i "s|^MEMSWAP_LIMIT=.*|MEMSWAP_LIMIT=${SWAP_CAP_MB}m|" .env
    sed -i "s|^SHM_SIZE=.*|SHM_SIZE=${SHM_MB}m|" .env
    chmod 600 .env
    echo "==> Created .env (chmod 600) tuned for ${TOTAL_CPUS} vCPU / ${TOTAL_MEM_MB} MB RAM (Container cap: ${CPU_CAP} CPUs, ${MEM_CAP_MB}m RAM)."
else
    echo "==> Existing .env detected; preserving your settings."
fi

chmod +x docker/start.sh scripts/deploy_eas.sh scripts/backup_mt5.sh

# 3. Build and start the container
echo "==> Building and starting forex-mt5-suite..."
${DOCKER_CMD} compose up -d --build

# 4. Wait for MetaTrader 5 first-boot install & Standard Library unpacking
echo "==> Waiting for MetaTrader 5 portable installation & Standard Library unpacking..."
READY=0
for i in $(seq 1 90); do
    if ${DOCKER_CMD} exec forex-mt5-suite bash -c '
        W="${WINEPREFIX:-/config/.wine}"
        T="$(find "$W/drive_c/Program Files" "$W/drive_c/Program Files (x86)" -maxdepth 3 -type f -iname "terminal64.exe" 2>/dev/null | head -n 1 || true)"
        [ -n "$T" ] && [ -f "$(dirname "$T")/MQL5/Include/Trade/Trade.mqh" ]
    ' 2>/dev/null; then
        READY=1
        echo "==> MetaTrader 5 is ready (after $((i*5))s)!"
        break
    fi
    sleep 5
done

if [ "${READY}" -ne 1 ]; then
    echo "WARNING: MT5 has not finished initializing yet. Check 'docker logs -f forex-mt5-suite' and then run './scripts/deploy_eas.sh'."
    exit 0
fi

# 5. Deploy & compile all 5 Expert Advisors and 15 presets
CONTAINER_NAME="forex-mt5-suite" ./scripts/deploy_eas.sh

echo ""
echo "=================================================================="
echo " Setup Complete!"
echo " 1. Show VNC password:  grep '^VNC_PASSWORD=' ${ROOT_DIR}/.env"
echo " 2. From your PC, open SSH tunnel:"
echo "      ssh -L 6080:127.0.0.1:6080 $(whoami)@YOUR_VPS_IP"
echo " 3. Open browser:"
echo "      http://127.0.0.1:6080/vnc.html?host=127.0.0.1&port=6080&path=websockify&encrypt=0&resize=scale&autoconnect=1"
echo "=================================================================="
