#Requires -RunAsAdministrator
<#
.SYNOPSIS
    One-time laptop setup for Dia-Smart local hosting (run as administrator).

.DESCRIPTION
    1. Opens the firewall for devices on the hotspot network:
         TCP <WEB_PORT> (default 80)  dashboard + API      rule DiaSmart-Web
         TCP 8883                    MQTT over TLS        rule DiaSmart-MQTT
    2. Runs enable-time-server.ps1 (Windows NTP server, UDP 123, rule DiaSmart-NTP).

    Usage (PowerShell opened with "Run as administrator", from the repo root):
        powershell -ExecutionPolicy Bypass -File local\scripts\setup-laptop.ps1
    Undo:
        powershell -ExecutionPolicy Bypass -File local\scripts\setup-laptop.ps1 -Undo

    Guide: docs/local-hosting/network-setup.md
#>
param(
    [switch]$Undo
)

. "$PSScriptRoot\_common.ps1"

$envValues = Read-DsEnv
$webPort = [int](Get-DsSetting $envValues 'WEB_PORT' '80')

$rules = @(
    @{ Name = 'DiaSmart-Web';  Display = "Dia-Smart dashboard and API (TCP $webPort)"; Port = $webPort },
    @{ Name = 'DiaSmart-MQTT'; Display = 'Dia-Smart MQTT broker (TCP 8883)';          Port = 8883 }
)

if ($Undo) {
    Write-DsStep 'Removing Dia-Smart firewall rules'
    foreach ($rule in $rules) {
        try { Remove-NetFirewallRule -Name $rule.Name -ErrorAction Stop; Write-DsOk "Removed $($rule.Name)" }
        catch { Write-DsWarn "$($rule.Name) was not present" }
    }
    Write-DsStep 'Disabling the laptop time server'
    & "$PSScriptRoot\enable-time-server.ps1" -Undo
    exit 0
}

Write-DsStep 'Opening firewall ports for the hotspot network'
foreach ($rule in $rules) {
    # Re-create so a changed WEB_PORT is picked up.
    try { Remove-NetFirewallRule -Name $rule.Name -ErrorAction Stop } catch {}
    New-NetFirewallRule -Name $rule.Name -DisplayName $rule.Display -Direction Inbound `
        -Protocol TCP -LocalPort $rule.Port -Action Allow -Profile Any | Out-Null
    Write-DsOk "$($rule.Display)"
}

Write-DsStep 'Enabling the laptop time server (NTP)'
& "$PSScriptRoot\enable-time-server.ps1"

Write-DsStep 'Done'
Write-Host '  Next: set up the hotspot (local\scripts\hotspot.ps1 -Configure) and start the stack (local\scripts\start-all.ps1).'
