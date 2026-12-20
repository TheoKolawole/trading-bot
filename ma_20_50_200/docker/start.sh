#!/usr/bin/env bash
set -euo pipefail

export DISPLAY="${DISPLAY:-:99}"
export WINEPREFIX="${WINEPREFIX:-/config/.wine}"
export WINEARCH="${WINEARCH:-win64}"
export WINEDEBUG="${WINEDEBUG:--all}"
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-mscoree,mshtml=}"

SCREEN_RESOLUTION="${SCREEN_RESOLUTION:-1024x768x16}"
VNC_PASSWORD="${VNC_PASSWORD:-changeme_now}"
MT5_INSTALLER="${MT5_INSTALLER:-mt5setup.exe}"
MT5_AUTO_INSTALL="${MT5_AUTO_INSTALL:-true}"
MT5_DOWNLOAD_URL="${MT5_DOWNLOAD_URL:-https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5setup.exe}"

log() {
    echo "[$(date -u '+%Y-%m-%d %H:%M:%S UTC')] $*"
}

PIDS=()

cleanup() {
    log "Shutdown signal received. Stopping MetaTrader 5 and Wine cleanly..."
    wineserver -k 2>/dev/null || true
    for pid in "${PIDS[@]:-}"; do
        kill "$pid" 2>/dev/null || true
    done
    wait 2>/dev/null || true
    log "Shutdown complete."
    exit 0
}

trap cleanup SIGTERM SIGINT

# 1. Start virtual framebuffer display (Xvfb)
rm -f /tmp/.X99-lock /tmp/.X11-unix/X99
log "Starting Xvfb on ${DISPLAY} (${SCREEN_RESOLUTION})..."
Xvfb "${DISPLAY}" -screen 0 "${SCREEN_RESOLUTION}" -ac +extension GLX +render -noreset &
PIDS+=($!)

for _ in $(seq 1 30); do
    if [ -S /tmp/.X11-unix/X99 ]; then
        break
    fi
    sleep 0.5
done

# 2. Start Fluxbox window manager
log "Starting Fluxbox window manager..."
fluxbox >/tmp/fluxbox.log 2>&1 &
PIDS+=($!)

# 3. Configure VNC password & start x11vnc + noVNC
if [ -z "${VNC_PASSWORD}" ]; then
    log "ERROR: VNC_PASSWORD must not be empty."
    exit 1
fi

mkdir -p /home/trader/.vnc
x11vnc -storepasswd "${VNC_PASSWORD}" /home/trader/.vnc/passwd >/dev/null

log "Starting x11vnc on port 5900..."
x11vnc -display "${DISPLAY}" \
       -rfbauth /home/trader/.vnc/passwd \
       -rfbport 5900 \
       -forever \
       -shared \
       -noxdamage \
       -bg -o /tmp/x11vnc.log

log "Starting noVNC (websockify) on port 6080..."
websockify --web=/usr/share/novnc/ 6080 127.0.0.1:5900 >/tmp/novnc.log 2>&1 &
PIDS+=($!)

# 4. Initialize Wine prefix on first boot (Windows 11 mode, skipping Mono/Gecko popups)
if [ ! -f "${WINEPREFIX}/system.reg" ]; then
    log "Initializing Wine prefix at ${WINEPREFIX} (Windows 11 mode)..."
    mkdir -p "${WINEPREFIX}"
    wineboot --init
    wineserver -w
    winecfg -v=win11 >/dev/null 2>&1 || true
    wineserver -w
fi

# Helper: locate terminal64.exe (works for MetaQuotes or any broker-branded MT5 folder)
find_mt5_terminal() {
    find "${WINEPREFIX}/drive_c/Program Files" "${WINEPREFIX}/drive_c/Program Files (x86)" \
        -maxdepth 3 -type f -iname "terminal64.exe" 2>/dev/null | head -n 1 || true
}

# 5. Install MetaTrader 5 if not already installed
MT5_EXE="$(find_mt5_terminal)"
if [ -z "${MT5_EXE}" ]; then
    INSTALLER_PATH="/installers/${MT5_INSTALLER}"
    if [ ! -f "${INSTALLER_PATH}" ]; then
        log "Installer ${INSTALLER_PATH} not found. Downloading official MT5 installer..."
        curl -fSL "${MT5_DOWNLOAD_URL}" -o "${INSTALLER_PATH}"
    else
        log "Using mounted broker installer: ${INSTALLER_PATH}"
    fi

    log "Launching MT5 installer via Wine..."
    if [ "${MT5_AUTO_INSTALL}" = "true" ]; then
        wine "${INSTALLER_PATH}" /auto >/tmp/mt5_install.log 2>&1 &
    else
        wine "${INSTALLER_PATH}" >/tmp/mt5_install.log 2>&1 &
    fi
    INSTALLER_PID=$!

    # Wait for terminal64.exe + metaeditor64.exe to be installed (up to 6 minutes)
    for _ in $(seq 1 72); do
        MT5_EXE="$(find_mt5_terminal)"
        if [ -n "${MT5_EXE}" ]; then
            MT5_DIR="$(dirname "${MT5_EXE}")"
            ME_EXE="$(find "${MT5_DIR}" -maxdepth 1 -type f -iname "metaeditor64.exe" 2>/dev/null | head -n 1 || true)"
            if [ -n "${ME_EXE}" ] && ! pgrep -f "${MT5_INSTALLER}" >/dev/null 2>&1; then
                log "MT5 installation completed at: ${MT5_DIR}"
                break
            fi
        fi
        sleep 5
    done

    # Stop any non-portable terminal instance auto-launched by the installer
    kill "${INSTALLER_PID}" 2>/dev/null || true
    wineserver -k 2>/dev/null || true
    sleep 3
    MT5_EXE="$(find_mt5_terminal)"
fi

if [ -z "${MT5_EXE}" ]; then
    log "WARNING: terminal64.exe was not found yet. Open noVNC (port 6080) to complete MT5 installation manually."
    while true; do
        sleep 10
        MT5_EXE="$(find_mt5_terminal)"
        if [ -n "${MT5_EXE}" ]; then
            log "Detected newly installed MT5 at: ${MT5_EXE}"
            break
        fi
    done
fi

# 6. Watchdog loop: launch and keep MetaTrader 5 running in portable mode
log "Found MetaTrader 5 at: ${MT5_EXE}"
while true; do
    log "Starting MetaTrader 5 terminal (/portable)..."
    wine "${MT5_EXE}" /portable >/tmp/mt5_terminal.log 2>&1 || true
    log "MetaTrader 5 exited. Restarting in 5 seconds..."
    sleep 5
done
