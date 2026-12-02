#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Makes this Windows laptop an NTP time server for the Dia-Smart outer unit.

.DESCRIPTION
    The outer unit needs the correct time for its timestamps and TLS checks.
    At the exhibition there may be no internet, so pool.ntp.org is unreachable.
    The local firmware build asks the laptop (192.168.137.1) first.

    This script:
      1. Enables the built-in Windows Time (w32time) NTP server.
      2. Tells it to serve its own clock even when it cannot sync online
         (AnnounceFlags = 5).
      3. Opens UDP port 123 in Windows Firewall (rule "DiaSmart-NTP").

    Run it once, in PowerShell opened with "Run as administrator":
        powershell -ExecutionPolicy Bypass -File local\scripts\enable-time-server.ps1

    Undo everything:
        powershell -ExecutionPolicy Bypass -File local\scripts\enable-time-server.ps1 -Undo

    Guide: docs/local-hosting/firmware.md (section "Time on the outer unit")
#>
param(
    [switch]$Undo
)

$ErrorActionPreference = 'Stop'
$base = 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time'
$ruleName = 'DiaSmart-NTP'

if ($Undo) {
    Write-Host 'Disabling the Windows NTP server and removing the firewall rule...'
    Set-ItemProperty -Path "$base\TimeProviders\NtpServer" -Name Enabled -Value 0 -Type DWord
    # 10 is the Windows default for a non-domain computer.
    Set-ItemProperty -Path "$base\Config" -Name AnnounceFlags -Value 10 -Type DWord
    try { Remove-NetFirewallRule -Name $ruleName -ErrorAction Stop } catch {}
    Restart-Service w32time
    w32tm /config /update | Out-Null
    Write-Host 'Done. The laptop no longer serves time.'
    exit 0
}

Write-Host 'Enabling the Windows NTP server...'
Set-ItemProperty -Path "$base\TimeProviders\NtpServer" -Name Enabled -Value 1 -Type DWord
# 5 = always a time server + always a reliable source (serve even when offline).
Set-ItemProperty -Path "$base\Config" -Name AnnounceFlags -Value 5 -Type DWord

Set-Service -Name w32time -StartupType Automatic
if ((Get-Service w32time).Status -eq 'Running') {
    Restart-Service w32time
} else {
    Start-Service w32time
}
w32tm /config /update | Out-Null

Write-Host 'Opening UDP port 123 in Windows Firewall for the Windows Time service...'
# The rule must name the w32time service. Windows service-hardening rules block
# network traffic to w32time unless an allow rule targets that service; a plain
# "UDP 123" port rule is not enough (devices on the hotspot get no reply).
try { Remove-NetFirewallRule -Name $ruleName -ErrorAction Stop } catch {}
New-NetFirewallRule -Name $ruleName -DisplayName 'Dia-Smart NTP time server (UDP 123, w32time)' `
    -Direction Inbound -Protocol UDP -LocalPort 123 `
    -Program '%SystemRoot%\System32\svchost.exe' -Service 'w32time' `
    -Action Allow -Profile Any | Out-Null

Write-Host ''
Write-Host 'Check (should list NtpServer with Enabled: 1):'
w32tm /query /configuration | Select-String -Pattern 'NtpServer', 'Enabled', 'AnnounceFlags'
Write-Host ''
Write-Host 'Local test (should print a time offset, not an error):'
w32tm /stripchart /computer:127.0.0.1 /samples:1 /dataonly
Write-Host ''
Write-Host 'Done. The outer unit (local build) will get its time from this laptop.'
