#!/usr/bin/env bash
# Provision a completely isolated secondary ("lab") MT5 + Dashboard environment
# alongside an existing primary ICT stack on the same Linux x86_64 VPS.
#
# Uses docker-compose.lab.yml + .env.lab with distinct container names, volumes,
# bridge subnet (172.30.0.0/24), and localhost ports (6081/5901/8086) so it never
# interferes with forex-mt5-suite / trading-bot-dashboard.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

STRATEGY_FILTER=""

while [ $# -gt 0 ]; do
    case "$1" in
        --strategy)
            STRATEGY_FILTER="$2"
            shift 2
            ;;
        *)
            echo "Unknown option: $1" >&2
            echo "Usage: $0 [--strategy <folder_or_ea.mq5>]" >&2
            exit 2
            ;;
    esac
done

if [ "$(uname -m)" != "x86_64" ]; then
    echo "ERROR: MetaTrader 5 under Wine requires an x86_64 (amd64) Linux VPS (detected: $(uname -m))."
    exit 1
fi

DOCKER_CMD="docker"
if ! docker info >/dev/null 2>&1; then
    DOCKER_CMD="sudo docker"
fi

# 1. Generate .env.lab with random credentials if not present
if [ ! -f .env.lab ]; then
    cp .env.lab.example .env.lab
    VNC_PW="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 16)"
    DASH_PW="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 20)"
    DASH_SEC="$(openssl rand -hex 32)"

    sed -i "s|^VNC_PASSWORD=.*|VNC_PASSWORD=${VNC_PW}|" .env.lab
    sed -i "s|^DASHBOARD_PASSWORD=.*|DASHBOARD_PASSWORD=${DASH_PW}|" .env.lab
    sed -i "s|^DASHBOARD_SESSION_SECRET=.*|DASHBOARD_SESSION_SECRET=${DASH_SEC}|" .env.lab
    chmod 600 .env.lab
    echo "==> Created .env.lab (chmod 600) with generated credentials."
else
    echo "==> Existing .env.lab detected; preserving your settings."
fi

# Load non-empty variables for preflight checks
set -a
# shellcheck disable=SC1091
source .env.lab
set +a

LAB_MT5_CONTAINER="${LAB_MT5_CONTAINER:-forex-mt5-lab}"
NOVNC_PORT="${NOVNC_PORT:-6081}"
VNC_PORT="${VNC_PORT:-5901}"
DASHBOARD_PORT="${DASHBOARD_PORT:-8086}"
LAB_SUBNET="${LAB_SUBNET:-172.30.0.0/24}"

# 2. Pre-flight port, swap, and subnet checks
SWAP_MB="$(awk '/SwapTotal/ {printf "%d", $2/1024}' /proc/meminfo)"
if [ "${SWAP_MB}" -eq 0 ]; then
    echo "WARNING: Host swap is 0 MB. Adding a 2-4 GB swapfile is strongly recommended before running two MT5 stacks."
fi

for P in "${NOVNC_PORT}" "${VNC_PORT}" "${DASHBOARD_PORT}"; do
    if ss -tln 2>/dev/null | grep -qE ":${P}\b"; then
        if ! ${DOCKER_CMD} ps --format '{{.Names}} {{.Ports}}' | grep -qE "(${LAB_MT5_CONTAINER}|${LAB_DASHBOARD_CONTAINER:-trading-bot-lab-dashboard}).*:${P}->"; then
            echo "ERROR: Port ${P} is already in use by another process/container. Update .env.lab before proceeding." >&2
            exit 1
        fi
    fi
done

if ${DOCKER_CMD} network ls --format '{{.Name}}' | while read -r NET; do
    [ "${NET}" = "${LAB_NETWORK_NAME:-trading_lab_isolated_net}" ] && continue
    ${DOCKER_CMD} network inspect "${NET}" --format '{{range .IPAM.Config}}{{.Subnet}}{{end}}' 2>/dev/null
done | grep -qx "${LAB_SUBNET}"; then
    echo "ERROR: Subnet ${LAB_SUBNET} collides with an existing Docker network. Change LAB_SUBNET in .env.lab." >&2
    exit 1
fi

chmod +x docker/start.sh scripts/*.sh

# 2b. Pre-fetch mt5setup.exe on host if missing (avoids rootless-Docker bind-mount write permission error)
MT5_INSTALLER="${MT5_INSTALLER:-mt5setup.exe}"
MT5_AUTO_INSTALL="${MT5_AUTO_INSTALL:-true}"
MT5_DOWNLOAD_URL="${MT5_DOWNLOAD_URL:-https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5setup.exe}"
if [ ! -f "installers/${MT5_INSTALLER}" ] && [ "${MT5_AUTO_INSTALL}" = "true" ] && [ "${MT5_INSTALLER}" = "mt5setup.exe" ]; then
    echo "==> Downloading mt5setup.exe into ./installers/ on host..."
    curl -fSL "${MT5_DOWNLOAD_URL}" -o "installers/${MT5_INSTALLER}"
fi

# 3. Build and start isolated lab containers
echo "==> Starting isolated lab stack (${LAB_MT5_CONTAINER} + ${LAB_DASHBOARD_CONTAINER:-trading-bot-lab-dashboard})..."
${DOCKER_CMD} compose -f docker-compose.lab.yml --env-file .env.lab up -d --build

# 4. Wait for MetaTrader 5 installation & Standard Library unpacking inside the lab container
echo "==> Waiting for MetaTrader 5 portable installation inside '${LAB_MT5_CONTAINER}'..."
READY=0
for i in $(seq 1 90); do
    if ${DOCKER_CMD} exec "${LAB_MT5_CONTAINER}" bash -c '
        W="${WINEPREFIX:-/config/.wine}"
        T="$(find "$W/drive_c/Program Files" "$W/drive_c/Program Files (x86)" -maxdepth 3 -type f -iname "terminal64.exe" 2>/dev/null | head -n 1 || true)"
        [ -n "$T" ] && [ -f "$(dirname "$T")/MQL5/Include/Trade/Trade.mqh" ]
    ' 2>/dev/null; then
        READY=1
        echo "==> Lab MetaTrader 5 is ready (after $((i*5))s)!"
        break
    fi
    sleep 5
done

if [ "${READY}" -ne 1 ]; then
    echo "WARNING: Lab MT5 has not finished initializing yet. Check 'docker logs -f ${LAB_MT5_CONTAINER}' and then run 'CONTAINER_NAME=${LAB_MT5_CONTAINER} ./scripts/deploy_eas.sh'."
    exit 0
fi

# 5. Compile EAs & install presets into the lab container only
if [ -n "${STRATEGY_FILTER}" ]; then
    CONTAINER_NAME="${LAB_MT5_CONTAINER}" ./scripts/deploy_eas.sh "${STRATEGY_FILTER}"
else
    CONTAINER_NAME="${LAB_MT5_CONTAINER}" ./scripts/deploy_eas.sh
fi

echo ""
echo "=================================================================="
echo " Isolated Lab Environment Ready!"
echo " 1. Show lab credentials:"
echo "      grep -E '^(VNC_PASSWORD|DASHBOARD_USERNAME|DASHBOARD_PASSWORD)=' ${ROOT_DIR}/.env.lab"
echo " 2. Open SSH tunnel (separate ports from primary ICT stack):"
echo "      ssh -L ${NOVNC_PORT}:127.0.0.1:${NOVNC_PORT} -L ${DASHBOARD_PORT}:127.0.0.1:${DASHBOARD_PORT} $(whoami)@YOUR_VPS_IP"
echo " 3. Open in browser:"
echo "      Lab MT5 GUI:   http://127.0.0.1:${NOVNC_PORT}/vnc.html?host=127.0.0.1&port=${NOVNC_PORT}&path=websockify&encrypt=0&resize=scale&autoconnect=1"
echo "      Lab Dashboard: http://127.0.0.1:${DASHBOARD_PORT}"
echo "=================================================================="
