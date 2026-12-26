#!/usr/bin/env bash
# Fail-closed wrapper for Lab Strategy Tester execution on forex-mt5-lab only.
set -euo pipefail

if [ "${CONTAINER_NAME:-}" != "forex-mt5-lab" ]; then
    echo "ERROR: CONTAINER_NAME must be explicitly set to 'forex-mt5-lab' (got '${CONTAINER_NAME:-<unset>}')." >&2
    echo "Usage: CONTAINER_NAME=forex-mt5-lab $0 [run_tester.py args...]" >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

if [ "${ROOT_DIR}" != "/home/trading/bots/trading-bot-lab" ] && [ "${ALLOW_NON_VPS_TEST:-0}" != "1" ]; then
    echo "ERROR: Must execute inside /home/trading/bots/trading-bot-lab (got '${ROOT_DIR}')." >&2
    exit 1
fi

exec python3 "${SCRIPT_DIR}/run_tester.py" "$@"
