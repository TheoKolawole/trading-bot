#!/usr/bin/env bash
# Backup MT5 config, chart profiles, compiled EAs, presets, and logs.
set -euo pipefail

if [ -z "${CONTAINER_NAME:-}" ]; then
    if docker ps --format '{{.Names}}' | grep -qx "forex-mt5-suite"; then
        CONTAINER_NAME="forex-mt5-suite"
    elif docker ps --format '{{.Names}}' | grep -qx "forex-mt5-wine"; then
        CONTAINER_NAME="forex-mt5-wine"
    else
        CONTAINER_NAME="forex-mt5-suite"
    fi
fi
BACKUP_DIR="${BACKUP_DIR:-./backups}"
TIMESTAMP="$(date -u '+%Y%m%d_%H%M%S')"
OUT_FILE="${BACKUP_DIR}/mt5_suite_backup_${TIMESTAMP}.tar.gz"

mkdir -p "${BACKUP_DIR}"

if ! docker ps --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}"; then
    echo "ERROR: Container '${CONTAINER_NAME}' is not running."
    exit 1
fi

echo "==> Backing up MT5 profiles, config, presets, logs, and structured bridge telemetry to ${OUT_FILE}..."

docker exec "${CONTAINER_NAME}" bash -euo pipefail -c '
    WINEPREFIX="${WINEPREFIX:-/config/.wine}"
    MT5_EXE="$(find "${WINEPREFIX}/drive_c/Program Files" "${WINEPREFIX}/drive_c/Program Files (x86)" \
        -maxdepth 3 -type f -iname "terminal64.exe" 2>/dev/null | head -n 1 || true)"
    if [ -z "${MT5_EXE}" ]; then
        echo "ERROR: MetaTrader 5 installation not found." >&2
        exit 1
    fi
    MT5_DIR="$(dirname "${MT5_EXE}")"
    BRIDGE_PARENT="${WINEPREFIX}/drive_c/users/trader/AppData/Roaming/MetaQuotes/Terminal/Common/Files"

    TAR_ARGS=(
        -czf -
        --ignore-failed-read
        -C "${MT5_DIR}"
        Config
        config
        Profiles
        profiles
        MQL5/Experts
        MQL5/Presets
        MQL5/Profiles/Charts
        MQL5/Profiles/Tester
        MQL5/Logs
        MQL5/logs
        logs
    )
    if [ -d "${BRIDGE_PARENT}/trading_bridge" ]; then
        TAR_ARGS+=(-C "${BRIDGE_PARENT}" trading_bridge)
    fi
    if [ -f "${BRIDGE_PARENT}/mt5_high_impact_news.csv" ]; then
        TAR_ARGS+=(-C "${BRIDGE_PARENT}" mt5_high_impact_news.csv)
    fi
    tar "${TAR_ARGS[@]}" 2>/dev/null || true
' > "${OUT_FILE}"

echo "==> Backup saved: ${OUT_FILE} ($(du -h "${OUT_FILE}" | cut -f1))"
