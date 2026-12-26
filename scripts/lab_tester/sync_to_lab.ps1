<#
.SYNOPSIS
    Safely packages and syncs local repository changes ONLY into /home/trading/bots/trading-bot-lab
    on trading@173.214.164.252, normalizing Unix LF line endings on scripts/MQL5/YAML/preset files.

.DESCRIPTION
    Strict isolation guardrails:
      - TargetHost is restricted to 173.214.164.252 (user: trading)
      - RemoteDir is restricted exclusively to /home/trading/bots/trading-bot-lab
      - Never touches /home/trading/bots/trading-bot or forex-mt5-suite
      - Excludes .git, .env, .env.lab, backups, and local caches
#>
[CmdletBinding()]
param(
    [string]$TargetHost = "173.214.164.252",
    [string]$User = "trading",
    [string]$RemoteDir = "/home/trading/bots/trading-bot-lab"
)

$ErrorActionPreference = "Stop"

# Fail-closed isolation checks
if ($TargetHost -ne "173.214.164.252") {
    throw "Isolation violation: TargetHost must be 173.214.164.252 (got '$TargetHost')."
}
if ($User -ne "trading") {
    throw "Isolation violation: User must be 'trading' (got '$User')."
}
if ($RemoteDir -ne "/home/trading/bots/trading-bot-lab") {
    throw "Isolation violation: RemoteDir must be '/home/trading/bots/trading-bot-lab' (got '$RemoteDir')."
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Stamp = [guid]::NewGuid().ToString("N")
$TempTar = Join-Path $env:TEMP ("trading_bot_lab_sync_" + $Stamp + ".tar.gz")
$RemoteTar = "/tmp/trading_bot_lab_sync_${Stamp}.tar.gz"

try {
    Write-Host "==> Packaging repository from $RepoRoot (excluding .git, .env, .env.lab, backups)..."
    tar `
        --exclude='.git' `
        --exclude='.env' `
        --exclude='.env.lab' `
        --exclude='backups' `
        --exclude='__pycache__' `
        --exclude='.pytest_cache' `
        --exclude='*.pyc' `
        -czf $TempTar -C $RepoRoot .
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to create repository archive."
    }

    Write-Host "==> Uploading archive to ${User}@${TargetHost}:${RemoteTar}..."
    scp -o "ConnectTimeout=15" $TempTar "${User}@${TargetHost}:${RemoteTar}"
    if ($LASTEXITCODE -ne 0) {
        throw "SCP upload failed."
    }

    $RemoteScript = @'
set -euo pipefail
TARGET_DIR="$1"
REMOTE_TAR="$2"
if [ "${TARGET_DIR}" != "/home/trading/bots/trading-bot-lab" ]; then
    echo "FATAL: Refusing to extract outside /home/trading/bots/trading-bot-lab" >&2
    exit 1
fi
mkdir -p "${TARGET_DIR}"
tar -xzf "${REMOTE_TAR}" -C "${TARGET_DIR}"
rm -f "${REMOTE_TAR}"

python3 - "${TARGET_DIR}" <<'PYEOF'
import os, sys
root = sys.argv[1]
exts = {".sh", ".yml", ".yaml", ".mq5", ".mqh", ".set", ".py"}
count = 0
for dirpath, dirnames, filenames in os.walk(root):
    dirnames[:] = [d for d in dirnames if d not in {".git", "backups", "__pycache__"}]
    for fn in filenames:
        if any(fn.endswith(ext) for ext in exts) or fn in {"Dockerfile", ".env.lab.example", ".env.example"}:
            p = os.path.join(dirpath, fn)
            with open(p, "rb") as f:
                data = f.read()
            if b"\x00" in data:
                continue
            norm = data.replace(b"\r\n", b"\n")
            if norm != data:
                with open(p, "wb") as f:
                    f.write(norm)
                count += 1
print(f"Normalized LF on {count} file(s) under {root}")
PYEOF

chmod +x "${TARGET_DIR}/docker/start.sh" "${TARGET_DIR}"/scripts/*.sh 2>/dev/null || true
if [ -d "${TARGET_DIR}/scripts/lab_tester" ]; then
    chmod +x "${TARGET_DIR}"/scripts/lab_tester/*.sh "${TARGET_DIR}"/scripts/lab_tester/*.py 2>/dev/null || true
fi
echo "==> Lab sync complete into ${TARGET_DIR}."
'@

    $RemoteScript.Replace("`r`n", "`n") | ssh -o "ConnectTimeout=15" "${User}@${TargetHost}" "tr -d '\r' | bash -s -- '${RemoteDir}' '${RemoteTar}'"
    if ($LASTEXITCODE -ne 0) {
        throw "Remote extraction/normalization failed."
    }
}
finally {
    if (Test-Path -LiteralPath $TempTar) {
        Remove-Item -LiteralPath $TempTar -Force -ErrorAction SilentlyContinue
    }
}
