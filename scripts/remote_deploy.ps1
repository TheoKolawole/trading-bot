<#
.SYNOPSIS
    One-command deployment or migration of the Trading Bot Suite from Windows to a Linux x86_64 VPS.

.EXAMPLE
    # Fresh VPS install + automatically attach all 8 validated charts at 0.50% risk:
    .\scripts\remote_deploy.ps1 -TargetHost 173.214.164.252 -User trading -AttachCharts

.EXAMPLE
    # Exact clone / migration using a backup tarball created by scripts/backup_mt5.sh:
    .\scripts\remote_deploy.ps1 -TargetHost 173.214.164.252 -User trading -BackupFile .\mt5_suite_backup_20261222_115116.tar.gz
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$TargetHost,

    [string]$User = "ubuntu",
    [string]$RemoteDir = "~/bots/trading-bot",
    [switch]$AttachCharts,
    [double]$RiskPercent = 0.50,
    [string]$BackupFile = "",
    [switch]$SecureCookie
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$TempRepoTar = Join-Path $env:TEMP ("trading_bot_deploy_" + [guid]::NewGuid().ToString("N") + ".tar.gz")

if ($BackupFile -and -not (Test-Path -LiteralPath $BackupFile)) {
    throw "BackupFile not found: $BackupFile"
}

try {
    Write-Host "==> Packaging repository from $RepoRoot ..."
    tar --exclude='.git' --exclude='.env' --exclude='backups' -czf $TempRepoTar -C $RepoRoot .
    if ($LASTEXITCODE -ne 0) { throw "Failed to create repository archive." }

    Write-Host "==> Uploading repository tarball to ${User}@${TargetHost} ..."
    scp -o "ConnectTimeout=15" $TempRepoTar "${User}@${TargetHost}:/tmp/trading_bot_repo.tar.gz"
    if ($LASTEXITCODE -ne 0) { throw "SCP upload failed." }

    $RemoteBackupArg = ""
    if ($BackupFile) {
        $BackupName = [System.IO.Path]::GetFileName($BackupFile)
        Write-Host "==> Uploading backup archive $BackupName ..."
        scp -o "ConnectTimeout=15" $BackupFile "${User}@${TargetHost}:/tmp/${BackupName}"
        if ($LASTEXITCODE -ne 0) { throw "Backup SCP upload failed." }
        $RemoteBackupArg = "--restore /tmp/$BackupName"
    }
    elseif ($AttachCharts) {
        $RiskStr = $RiskPercent.ToString("0.00", [System.Globalization.CultureInfo]::InvariantCulture)
        $RemoteBackupArg = "--attach-charts --risk $RiskStr"
    }

    $CookieFlag = if ($SecureCookie) { "--secure-cookie" } else { "" }

    $RemoteScript = @"
set -euo pipefail
mkdir -p ${RemoteDir}
tar -xzf /tmp/trading_bot_repo.tar.gz -C ${RemoteDir}
rm -f /tmp/trading_bot_repo.tar.gz
cd ${RemoteDir}
sed -i 's/\r\$//' docker/start.sh scripts/*.sh
chmod +x docker/start.sh scripts/*.sh
./scripts/setup_vps.sh ${RemoteBackupArg} ${CookieFlag}
"@
    if ($BackupFile) {
        $BackupName = [System.IO.Path]::GetFileName($BackupFile)
        $RemoteScript += "`nrm -f /tmp/${BackupName}`n"
    }

    Write-Host "==> Running remote provisioning on ${User}@${TargetHost} (this may take 5-8 min on a fresh VPS) ..."
    $RemoteScript.Replace("`r`n", "`n") | ssh -o "ConnectTimeout=15" "${User}@${TargetHost}" "bash -s"
    if ($LASTEXITCODE -ne 0) { throw "Remote setup failed." }

    Write-Host ""
    Write-Host "==> Provisioning complete! Open an SSH tunnel to connect:"
    Write-Host "    ssh -L 6080:127.0.0.1:6080 -L 8085:127.0.0.1:8085 ${User}@${TargetHost}"
}
finally {
    if (Test-Path -LiteralPath $TempRepoTar) {
        Remove-Item -LiteralPath $TempRepoTar -Force -ErrorAction SilentlyContinue
    }
}
