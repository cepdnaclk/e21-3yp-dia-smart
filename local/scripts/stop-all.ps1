<#
.SYNOPSIS
    Stops the Dia-Smart local stack.

.DESCRIPTION
    Default: stops and removes the containers. All data (database, broker
    queues) is KEPT and comes back on the next start.

    -ResetData also deletes the database and broker data. The schema and demo
    data reload on the next start (use this on the exhibition morning so the
    demo history ends "today"). Asks for confirmation unless -Force is given.

    Usage:
        powershell -ExecutionPolicy Bypass -File local\scripts\stop-all.ps1
        powershell -ExecutionPolicy Bypass -File local\scripts\stop-all.ps1 -ResetData

    Guide: docs/local-hosting/README.md
#>
param(
    [switch]$ResetData,
    [switch]$Force
)

. "$PSScriptRoot\_common.ps1"

if (-not (Test-DsDockerRunning)) {
    Write-DsWarn 'Docker is not running - nothing to stop.'
    exit 0
}

if ($ResetData) {
    if (-not $Force) {
        Write-Host 'This deletes ALL local Dia-Smart data (readings, doses, alerts, new accounts).' -ForegroundColor Yellow
        Write-Host 'Demo data is reloaded on the next start.'
        $answer = Read-Host 'Type RESET to continue'
        if ($answer -ne 'RESET') { Write-Host 'Cancelled.'; exit 1 }
    }
    Write-DsStep 'Stopping the stack and deleting its data'
    Invoke-DsCompose down -v
} else {
    Write-DsStep 'Stopping the stack (data is kept)'
    Invoke-DsCompose down
}

if ($LASTEXITCODE -eq 0) { Write-DsOk 'Stopped' } else { Write-DsFail 'docker compose down failed'; exit 1 }
