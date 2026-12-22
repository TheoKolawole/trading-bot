#!/usr/bin/env bash
# Restore an MT5 backup tarball created by scripts/backup_mt5.sh into the active
# forex-mt5-suite volume (Config/, MQL5/Profiles/Charts/, Experts/, Presets/, Bridge, News CSV).
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <path/to/mt5_suite_backup_YYYYMMDD_HHMMSS.tar.gz>" >&2
    exit 2
fi

BACKUP_FILE="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
if [ ! -f "${BACKUP_FILE}" ]; then
    echo "ERROR: Backup archive not found: ${BACKUP_FILE}" >&2
    exit 1
fi

if [ -z "${CONTAINER_NAME:-}" ]; then
    if docker ps -a --format '{{.Names}}' | grep -qx "forex-mt5-suite"; then
        CONTAINER_NAME="forex-mt5-suite"
    elif docker ps -a --format '{{.Names}}' | grep -qx "forex-mt5-wine"; then
        CONTAINER_NAME="forex-mt5-wine"
    else
        CONTAINER_NAME="forex-mt5-suite"
    fi
fi

if ! docker ps -a --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}"; then
    echo "ERROR: Container '${CONTAINER_NAME}' does not exist. Run ./scripts/setup_vps.sh first." >&2
    exit 1
fi

VOLUME_NAME="$(docker inspect "${CONTAINER_NAME}" --format '{{range .Mounts}}{{if eq .Destination "/config"}}{{.Name}}{{end}}{{end}}')"
if [ -z "${VOLUME_NAME}" ]; then
    echo "ERROR: Could not detect Docker volume mounted at /config for '${CONTAINER_NAME}'." >&2
    exit 1
fi

echo "==> Stopping '${CONTAINER_NAME}' before restoring '${BACKUP_FILE}' into volume '${VOLUME_NAME}'..."
docker stop "${CONTAINER_NAME}" >/dev/null

docker run --rm \
    -v "${VOLUME_NAME}:/config" \
    -v "$(dirname "${BACKUP_FILE}"):/bak:ro" \
    ubuntu:22.04 \
    bash -euo pipefail -c '
        ARCHIVE="/bak/$(basename "'"${BACKUP_FILE}"'")"
        WINEPREFIX="${WINEPREFIX:-/config/.wine}"
        MT5_EXE="$(find "${WINEPREFIX}/drive_c/Program Files" "${WINEPREFIX}/drive_c/Program Files (x86)" \
            -maxdepth 3 -type f -iname "terminal64.exe" 2>/dev/null | head -n 1 || true)"
        if [ -z "${MT5_EXE}" ]; then
            echo "ERROR: MetaTrader 5 installation not found inside /config volume." >&2
            exit 1
        fi
        MT5_DIR="$(dirname "${MT5_EXE}")"
        COMMON_FILES="${WINEPREFIX}/drive_c/users/trader/AppData/Roaming/MetaQuotes/Terminal/Common/Files"
        mkdir -p "${COMMON_FILES}"

        tar -xzf "${ARCHIVE}" -C "${MT5_DIR}" --exclude=trading_bridge --exclude=mt5_high_impact_news.csv
        tar -xzf "${ARCHIVE}" -C "${COMMON_FILES}" trading_bridge 2>/dev/null || true
        tar -xzf "${ARCHIVE}" -C "${COMMON_FILES}" mt5_high_impact_news.csv 2>/dev/null || true
        chown -R 1000:1000 "${WINEPREFIX}"
    '

echo "==> Starting '${CONTAINER_NAME}'..."
docker start "${CONTAINER_NAME}" >/dev/null

for _ in $(seq 1 20); do
    STATUS="$(docker inspect "${CONTAINER_NAME}" --format '{{.State.Health.Status}}' 2>/dev/null || echo "starting")"
    [ "${STATUS}" = "healthy" ] && break
    sleep 3
done

echo "==> Restore complete (${CONTAINER_NAME}: $(docker inspect "${CONTAINER_NAME}" --format '{{.State.Health.Status}}' 2>/dev/null || echo "running"))."
