#!/usr/bin/env bash
# Deploy and compile ICT Futures EAs (include/ICTFutures/*.mqh, src/*.mq5, presets/*.set)
# into the shared running MetaTrader 5 Wine container without restarting MT5.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
EA_FILTER="${1:-}"

if [ -z "${CONTAINER_NAME:-}" ]; then
    if docker ps --format '{{.Names}}' | grep -qx "forex-mt5-wine"; then
        CONTAINER_NAME="forex-mt5-wine"
    elif docker ps --format '{{.Names}}' | grep -qx "forex-mt5-suite"; then
        CONTAINER_NAME="forex-mt5-suite"
    else
        CONTAINER_NAME="forex-mt5-wine"
    fi
fi

if ! docker ps --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}"; then
    echo "ERROR: Container '${CONTAINER_NAME}' is not running."
    exit 1
fi

echo "==> Staging ICT Futures files into container '${CONTAINER_NAME}'..."
docker exec "${CONTAINER_NAME}" bash -euo pipefail -c 'rm -rf /tmp/ict_fut_stage && mkdir -p /tmp/ict_fut_stage/include/ICTFutures /tmp/ict_fut_stage/src /tmp/ict_fut_stage/presets'

docker cp "${PROJECT_DIR}/include/ICTFutures/." "${CONTAINER_NAME}:/tmp/ict_fut_stage/include/ICTFutures/"
docker cp "${PROJECT_DIR}/src/."                "${CONTAINER_NAME}:/tmp/ict_fut_stage/src/"
docker cp "${PROJECT_DIR}/presets/."            "${CONTAINER_NAME}:/tmp/ict_fut_stage/presets/"

docker exec -u root "${CONTAINER_NAME}" chown -R trader:trader /tmp/ict_fut_stage

docker exec -e EA_TARGET="${EA_FILTER}" "${CONTAINER_NAME}" bash -euo pipefail -c '
    WINEPREFIX="${WINEPREFIX:-/config/.wine}"

    MT5_EXE="$(find "${WINEPREFIX}/drive_c/Program Files" "${WINEPREFIX}/drive_c/Program Files (x86)" \
        -maxdepth 3 -type f -iname "terminal64.exe" 2>/dev/null | head -n 1 || true)"

    if [ -z "${MT5_EXE}" ]; then
        echo "ERROR: terminal64.exe not found inside Wine prefix."
        exit 1
    fi

    MT5_DIR="$(dirname "${MT5_EXE}")"
    INCLUDE_DIR="${MT5_DIR}/MQL5/Include/ICTFutures"
    EXPERTS_DIR="${MT5_DIR}/MQL5/Experts"
    PRESETS_DIR="${MT5_DIR}/MQL5/Presets"
    TESTER_PRESETS_DIR="${MT5_DIR}/MQL5/Profiles/Tester"
    METAEDITOR_EXE="$(find "${MT5_DIR}" -maxdepth 1 -type f -iname "metaeditor64.exe" 2>/dev/null | head -n 1 || true)"

    mkdir -p "${INCLUDE_DIR}" "${EXPERTS_DIR}" "${PRESETS_DIR}" "${TESTER_PRESETS_DIR}"

    echo "==> Installing shared ICTFutures includes -> ${INCLUDE_DIR}/"
    cp -f /tmp/ict_fut_stage/include/ICTFutures/*.mqh "${INCLUDE_DIR}/"

    echo "==> Installing ICT Futures presets -> ${PRESETS_DIR}/ and ${TESTER_PRESETS_DIR}/"
    cp -f /tmp/ict_fut_stage/presets/*.set "${PRESETS_DIR}/"
    cp -f /tmp/ict_fut_stage/presets/*.set "${TESTER_PRESETS_DIR}/"

    if [ -n "${EA_TARGET}" ]; then
        EA_FILES=("/tmp/ict_fut_stage/src/${EA_TARGET}")
    else
        EA_FILES=(/tmp/ict_fut_stage/src/*.mq5)
    fi

    if [ -z "${METAEDITOR_EXE}" ] || [ ! -f "${METAEDITOR_EXE}" ]; then
        echo "ERROR: MetaEditor64.exe not found in ${MT5_DIR}."
        exit 1
    fi

    cd "${MT5_DIR}"
    FAILED=0

    for SRC_PATH in "${EA_FILES[@]}"; do
        if [ ! -f "${SRC_PATH}" ]; then
            echo "ERROR: Source not found: ${SRC_PATH}"
            FAILED=1
            continue
        fi

        EA_FILE="$(basename "${SRC_PATH}")"
        EA_STEM="${EA_FILE%.mq5}"
        EX5_PATH="${EXPERTS_DIR}/${EA_STEM}.ex5"
        LOG_UNIX="${EXPERTS_DIR}/${EA_STEM}.log"

        echo ""
        echo "==> Deploying ${EA_FILE} -> ${EXPERTS_DIR}/${EA_FILE}"
        cp -f "${SRC_PATH}" "${EXPERTS_DIR}/${EA_FILE}"
        rm -f "${EX5_PATH}" "${LOG_UNIX}"

        echo "==> Compiling ${EA_FILE} with MetaEditor64..."
        DISPLAY="${DISPLAY:-:99}" WINEDEBUG=-all \
            timeout 60 wine "${METAEDITOR_EXE}" /portable \
                "/compile:MQL5\\Experts\\${EA_FILE}" \
                "/inc:MQL5" \
                "/log:MQL5\\Experts\\${EA_STEM}.log" || true

        for _ in $(seq 1 20); do
            if ! pgrep -fi "metaeditor64.exe" >/dev/null 2>&1; then
                break
            fi
            sleep 1
        done

        if [ -f "${LOG_UNIX}" ]; then
            echo "--- MetaEditor Compile Log (${EA_FILE}) ---"
            iconv -f UTF-16LE -t UTF-8 "${LOG_UNIX}" 2>/dev/null | tr -d "\r" || tr -d "\000\r" < "${LOG_UNIX}"
            echo "-------------------------------------------"
            if iconv -f UTF-16LE -t UTF-8 "${LOG_UNIX}" 2>/dev/null | grep -Eq "Result: [1-9][0-9]* error"; then
                echo "ERROR: Compilation reported errors for ${EA_FILE}."
                FAILED=1
            fi
        fi

        if [ -f "${EX5_PATH}" ]; then
            echo "==> SUCCESS: ${EA_STEM}.ex5 ($(stat -c%s "${EX5_PATH}") bytes)"
        else
            echo "ERROR: Compiled binary ${EX5_PATH} was not created."
            FAILED=1
        fi
    done

    rm -rf /tmp/ict_fut_stage

    if [ "${FAILED}" -ne 0 ]; then
        exit 1
    fi

    echo ""
    echo "==> All ICT Futures EAs compiled cleanly! In MT5 Navigator: right-click Expert Advisors -> Refresh."
'
