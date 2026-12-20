#!/usr/bin/env bash
# Deploy and compile all Expert Advisors + presets across all strategy folders
# (or target a single strategy folder / .mq5 file passed as $1).
#
# Usage:
#   ./scripts/deploy_eas.sh                            # Deploy & compile all strategies
#   ./scripts/deploy_eas.sh session_range_breakout     # Deploy & compile one strategy folder
#   ./scripts/deploy_eas.sh DonchianTurtle_EA.mq5      # Deploy & compile one specific EA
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
TARGET_FILTER="${1:-}"

if ! docker ps --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}"; then
    echo "ERROR: Container '${CONTAINER_NAME}' is not running."
    echo "Start it first with: docker compose up -d"
    exit 1
fi

echo "==> Deploying strategies into container '${CONTAINER_NAME}' (filter='${TARGET_FILTER:-ALL}')..."

docker exec -e TARGET_FILTER="${TARGET_FILTER}" "${CONTAINER_NAME}" bash -euo pipefail -c '
    WINEPREFIX="${WINEPREFIX:-/config/.wine}"

    MT5_EXE="$(find "${WINEPREFIX}/drive_c/Program Files" "${WINEPREFIX}/drive_c/Program Files (x86)" \
        -maxdepth 3 -type f -iname "terminal64.exe" 2>/dev/null | head -n 1 || true)"

    if [ -z "${MT5_EXE}" ]; then
        echo "ERROR: terminal64.exe not found inside Wine prefix. Wait for first-boot MT5 install to finish."
        exit 1
    fi

    MT5_DIR="$(dirname "${MT5_EXE}")"
    INCLUDE_DIR="${MT5_DIR}/MQL5/Include"
    EXPERTS_DIR="${MT5_DIR}/MQL5/Experts"
    PRESETS_DIR="${MT5_DIR}/MQL5/Presets"
    TESTER_PRESETS_DIR="${MT5_DIR}/MQL5/Profiles/Tester"
    METAEDITOR_EXE="$(find "${MT5_DIR}" -maxdepth 1 -type f -iname "metaeditor64.exe" 2>/dev/null | head -n 1 || true)"

    if [ -z "${METAEDITOR_EXE}" ] || [ ! -f "${METAEDITOR_EXE}" ]; then
        echo "ERROR: MetaEditor64.exe not found in ${MT5_DIR}."
        exit 1
    fi

    # Wait up to 90s on fresh boot for terminal64.exe to unpack MQL5 Standard Library (Trade.mqh)
    for _ in $(seq 1 45); do
        if [ -f "${MT5_DIR}/MQL5/Include/Trade/Trade.mqh" ]; then
            break
        fi
        echo "Waiting for MT5 to finish unpacking MQL5/Include/Trade/Trade.mqh..."
        sleep 2
    done

    if [ ! -f "${MT5_DIR}/MQL5/Include/Trade/Trade.mqh" ]; then
        echo "ERROR: MQL5/Include/Trade/Trade.mqh not unpacked yet. Ensure terminal64.exe has started."
        exit 1
    fi

    mkdir -p "${INCLUDE_DIR}" "${EXPERTS_DIR}" "${PRESETS_DIR}" "${TESTER_PRESETS_DIR}"

    EA_FILES=()
    PRESET_COUNT=0

    for STRAT_DIR in /workspace/strategies/*; do
        [ -d "${STRAT_DIR}" ] || continue
        STRAT_NAME="$(basename "${STRAT_DIR}")"

        if [ -n "${TARGET_FILTER}" ] && [[ "${TARGET_FILTER}" != *.mq5 ]] && [ "${TARGET_FILTER}" != "${STRAT_NAME}" ]; then
            continue
        fi

        if [ -d "${STRAT_DIR}/include" ]; then
            cp -a "${STRAT_DIR}/include/." "${INCLUDE_DIR}/"
        fi

        if [ -d "${STRAT_DIR}/include" ]; then
            cp -rf "${STRAT_DIR}/include/." "${MT5_DIR}/MQL5/Include/"
        fi

        if [ -d "${STRAT_DIR}/presets" ] && ls "${STRAT_DIR}/presets/"*.set >/dev/null 2>&1; then
            for SET_FILE in "${STRAT_DIR}/presets/"*.set; do
                cp -f "${SET_FILE}" "${PRESETS_DIR}/"
                cp -f "${SET_FILE}" "${TESTER_PRESETS_DIR}/"
                PRESET_COUNT=$((PRESET_COUNT + 1))
            done
        fi

        if [ -d "${STRAT_DIR}/src" ]; then
            for MQ5_FILE in "${STRAT_DIR}/src/"*.mq5; do
                [ -f "${MQ5_FILE}" ] || continue
                if [[ "${TARGET_FILTER}" == *.mq5 ]] && [ "$(basename "${MQ5_FILE}")" != "${TARGET_FILTER}" ]; then
                    continue
                fi
                EA_FILES+=("${MQ5_FILE}")
            done
        fi
    done

    echo "==> Installed ${PRESET_COUNT} preset (.set) file(s) into MQL5/Presets and MQL5/Profiles/Tester."

    if [ "${#EA_FILES[@]}" -eq 0 ]; then
        echo "ERROR: No .mq5 files matched filter '\''${TARGET_FILTER}'\''."
        exit 1
    fi

    cd "${MT5_DIR}"
    FAILED=0

    for SRC_PATH in "${EA_FILES[@]}"; do
        EA_FILE="$(basename "${SRC_PATH}")"
        EA_STEM="${EA_FILE%.mq5}"
        EX5_PATH="${EXPERTS_DIR}/${EA_STEM}.ex5"
        LOG_UNIX="${EXPERTS_DIR}/${EA_STEM}.log"

        echo ""
        echo "==> Compiling ${EA_FILE}..."
        cp -f "${SRC_PATH}" "${EXPERTS_DIR}/${EA_FILE}"
        rm -f "${EX5_PATH}" "${LOG_UNIX}"

        DISPLAY="${DISPLAY:-:99}" WINEDEBUG=-all \
            timeout 90 wine "${METAEDITOR_EXE}" /portable \
                "/compile:MQL5\\Experts\\${EA_FILE}" \
                "/inc:MQL5" \
                "/log:MQL5\\Experts\\${EA_STEM}.log" || true

        for _ in $(seq 1 20); do
            if ! pgrep -fi "metaeditor64.exe" >/dev/null 2>&1; then
                break
            fi
            sleep 1
        done

        DECODED_LOG=""
        if [ -f "${LOG_UNIX}" ]; then
            DECODED_LOG="$(iconv -f UTF-16LE -t UTF-8 "${LOG_UNIX}" 2>/dev/null | tr -d "\r" || tr -d "\000\r" < "${LOG_UNIX}")"
            echo "${DECODED_LOG}" | grep -E "compiling|warning|error|Result:" || echo "${DECODED_LOG}"
        fi

        if [ -f "${EX5_PATH}" ] && echo "${DECODED_LOG}" | grep -q "Result: 0 errors"; then
            echo "==> SUCCESS: ${EA_STEM}.ex5 ($(stat -c%s "${EX5_PATH}") bytes)"
        else
            echo "ERROR: Compilation failed for ${EA_FILE}."
            FAILED=1
        fi
    done

    if [ "${FAILED}" -ne 0 ]; then
        exit 1
    fi

    echo ""
    echo "==> All ${#EA_FILES[@]} Expert Advisor(s) compiled cleanly! In MT5 Navigator: right-click Expert Advisors -> Refresh."
'
