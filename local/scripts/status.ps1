<#
.SYNOPSIS
    Shows whether the Dia-Smart local stack is up and working, without changing anything.

    Usage:
        powershell -ExecutionPolicy Bypass -File local\scripts\status.ps1

    Guide: docs/local-hosting/README.md
#>

. "$PSScriptRoot\_common.ps1"

if (-not (Test-DsDockerRunning)) {
    Write-DsFail 'Docker is not running. Start the stack with local\scripts\start-all.ps1'
    exit 1
}

Write-DsStep 'Containers'
Invoke-DsCompose ps

Write-DsStep 'Checks'
if (Test-DsStack) { exit 0 } else { exit 1 }
