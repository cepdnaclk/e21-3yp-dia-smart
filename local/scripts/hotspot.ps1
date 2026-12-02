<#
.SYNOPSIS
    Controls the Windows Mobile Hotspot used at the exhibition (DiaSmart-Expo, 2.4 GHz).

.DESCRIPTION
    The laptop shares its connection (phone USB tethering, or the phone's Wi-Fi
    hotspot) as a new Wi-Fi network. Windows always gives the laptop
    192.168.137.1 on that network - the address the firmware, certificates and
    dashboard use.

    Usage (normal PowerShell):
        powershell -ExecutionPolicy Bypass -File local\scripts\hotspot.ps1 -Status
        powershell -ExecutionPolicy Bypass -File local\scripts\hotspot.ps1 -Configure   # name, password, 2.4 GHz
        powershell -ExecutionPolicy Bypass -File local\scripts\hotspot.ps1 -Start
        powershell -ExecutionPolicy Bypass -File local\scripts\hotspot.ps1 -Stop

    The laptop must first be connected to the internet source (phone), because
    Windows only shares an existing connection.
    Settings app equivalent: Settings > Network & internet > Mobile hotspot.
    Guide: docs/local-hosting/network-setup.md
#>
param(
    [switch]$Status,
    [switch]$Configure,
    [switch]$Start,
    [switch]$Stop,
    [string]$Ssid = 'DiaSmart-Expo',
    [string]$Passphrase = 'DiaSmart2026'
)

. "$PSScriptRoot\_common.ps1"

if (-not ($Status -or $Configure -or $Start -or $Stop)) { $Status = $true }

# ---- WinRT helpers (Windows PowerShell 5.1) ---------------------------------------------------
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTaskGeneric = [System.WindowsRuntimeSystemExtensions].GetMethods() |
    Where-Object { $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and
                   $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } |
    Select-Object -First 1
$asTaskAction = [System.WindowsRuntimeSystemExtensions].GetMethods() |
    Where-Object { $_.Name -eq 'AsTask' -and -not $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and
                   $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' } |
    Select-Object -First 1

function Wait-DsWinRtOperation {
    param($Operation, [Type]$ResultType)
    $task = $asTaskGeneric.MakeGenericMethod($ResultType).Invoke($null, @($Operation))
    $task.Wait(-1) | Out-Null
    return $task.Result
}

function Wait-DsWinRtAction {
    param($Action)
    $task = $asTaskAction.Invoke($null, @($Action))
    $task.Wait(-1) | Out-Null
}

$null = [Windows.Networking.Connectivity.NetworkInformation, Windows.Networking.Connectivity, ContentType = WindowsRuntime]
$null = [Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager, Windows.Networking.NetworkOperators, ContentType = WindowsRuntime]
$null = [Windows.Networking.NetworkOperators.NetworkOperatorTetheringOperationResult, Windows.Networking.NetworkOperators, ContentType = WindowsRuntime]

$connectionProfile = [Windows.Networking.Connectivity.NetworkInformation]::GetInternetConnectionProfile()
if ($null -eq $connectionProfile) {
    Write-DsFail 'No internet connection to share. Connect the laptop to the phone first (USB tethering or the phone''s Wi-Fi hotspot), then retry.'
    exit 1
}

try {
    $manager = [Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager]::CreateFromConnectionProfile($connectionProfile)
} catch {
    Write-DsFail "This connection cannot be shared as a hotspot ($($_.Exception.Message)). Try a different source connection."
    exit 1
}

function Show-DsHotspotStatus {
    $config = $manager.GetCurrentAccessPointConfiguration()
    $band = 'unknown'
    try { $band = $config.Band } catch {}
    Write-Host "  Sharing from : $($connectionProfile.ProfileName)"
    Write-Host "  State        : $($manager.TetheringOperationalState)"
    Write-Host "  Name (SSID)  : $($config.Ssid)"
    Write-Host "  Band         : $band   (must be TwoPointFourGigahertz for the ESP32 units)"
    Write-Host "  Clients      : $($manager.ClientCount) / $($manager.MaxClientCount)"
    if (Get-NetIPAddress -IPAddress '192.168.137.1' -ErrorAction SilentlyContinue) {
        Write-DsOk 'Laptop has 192.168.137.1'
    } elseif ("$($manager.TetheringOperationalState)" -eq 'On') {
        Write-DsWarn 'Hotspot is on but the laptop does not have 192.168.137.1 - see network-setup.md (fallback setup)'
    }
}

if ($Configure) {
    Write-DsStep "Configuring hotspot: $Ssid, 2.4 GHz"
    if ($Passphrase.Length -lt 8) { Write-DsFail 'The password must be at least 8 characters.'; exit 1 }
    $config = $manager.GetCurrentAccessPointConfiguration()
    $config.Ssid = $Ssid
    $config.Passphrase = $Passphrase
    try {
        $config.Band = [Windows.Networking.NetworkOperators.TetheringWiFiBand]::TwoPointFourGigahertz
    } catch {
        Write-DsWarn 'Could not set the band from a script on this Windows version. Set "Band: 2.4 GHz" in Settings > Mobile hotspot.'
    }
    Wait-DsWinRtAction ($manager.ConfigureAccessPointAsync($config))
    Write-DsOk 'Saved'
}

if ($Start) {
    Write-DsStep 'Starting the hotspot'
    $result = Wait-DsWinRtOperation ($manager.StartTetheringAsync()) ([Windows.Networking.NetworkOperators.NetworkOperatorTetheringOperationResult])
    if ("$($result.Status)" -eq 'Success') { Write-DsOk 'Hotspot started' }
    else { Write-DsFail "Could not start the hotspot: $($result.Status) $($result.AdditionalErrorMessage)"; exit 1 }
    Start-Sleep -Seconds 3
}

if ($Stop) {
    Write-DsStep 'Stopping the hotspot'
    $result = Wait-DsWinRtOperation ($manager.StopTetheringAsync()) ([Windows.Networking.NetworkOperators.NetworkOperatorTetheringOperationResult])
    if ("$($result.Status)" -eq 'Success') { Write-DsOk 'Hotspot stopped' }
    else { Write-DsFail "Could not stop the hotspot: $($result.Status) $($result.AdditionalErrorMessage)"; exit 1 }
}

Write-DsStep 'Hotspot status'
Show-DsHotspotStatus
