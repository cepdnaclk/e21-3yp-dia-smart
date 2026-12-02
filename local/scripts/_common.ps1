# Shared helpers for the Dia-Smart local-hosting scripts. Dot-source it:
#   . "$PSScriptRoot\_common.ps1"
# Windows PowerShell 5.1 compatible.

$script:DsRepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script:DsComposeFile = Join-Path $script:DsRepoRoot 'local\docker-compose.yml'
$script:DsEnvFile = Join-Path $script:DsRepoRoot 'local\.env'

function Read-DsEnv {
    # Returns local/.env as a hashtable (empty if the file is missing).
    $values = @{}
    if (Test-Path $script:DsEnvFile) {
        foreach ($line in Get-Content $script:DsEnvFile) {
            if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)\s*$') {
                $values[$Matches[1]] = $Matches[2].Trim('"', "'")
            }
        }
    }
    return $values
}

function Get-DsSetting {
    param([hashtable]$EnvValues, [string]$Name, [string]$Default)
    if ($EnvValues.ContainsKey($Name) -and $EnvValues[$Name]) { return $EnvValues[$Name] }
    return $Default
}

function Invoke-DsCompose {
    # docker compose with the local stack's file and env file.
    & docker compose -f $script:DsComposeFile --env-file $script:DsEnvFile @args
}

function Write-DsStep { param([string]$Text) Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-DsOk   { param([string]$Text) Write-Host "  [OK]   $Text" -ForegroundColor Green }
function Write-DsWarn { param([string]$Text) Write-Host "  [WARN] $Text" -ForegroundColor Yellow }
function Write-DsFail { param([string]$Text) Write-Host "  [FAIL] $Text" -ForegroundColor Red }

function Test-DsDockerRunning {
    & docker info --format '{{.ServerVersion}}' *> $null
    return ($LASTEXITCODE -eq 0)
}

function Start-DsDockerDesktop {
    # Starts Docker Desktop if needed and waits up to 3 minutes for the engine.
    if (Test-DsDockerRunning) { return $true }
    $candidates = @(
        (Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop\Docker Desktop.exe')
    )
    $exe = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $exe) {
        Write-DsFail 'Docker Desktop is not running and could not be found. Start it manually.'
        return $false
    }
    Write-Host "  Starting Docker Desktop ($exe) ..."
    Start-Process -FilePath $exe | Out-Null
    $deadline = (Get-Date).AddMinutes(3)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 5
        if (Test-DsDockerRunning) { return $true }
    }
    Write-DsFail 'Docker Desktop did not start within 3 minutes.'
    return $false
}

function Get-DsContainerHealth {
    # Returns 'healthy', 'starting', 'unhealthy', 'running' (no health check), or 'missing'.
    param([string]$Service)
    $id = (Invoke-DsCompose ps -q $Service 2>$null | Select-Object -First 1)
    if (-not $id) { return 'missing' }
    $state = (& docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' $id 2>$null)
    if (-not $state) { return 'missing' }
    return $state.Trim()
}

function Test-DsTcpPort {
    param([string]$HostName, [int]$Port, [int]$TimeoutMs = 2000)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $async = $client.BeginConnect($HostName, $Port, $null, $null)
        if (-not $async.AsyncWaitHandle.WaitOne($TimeoutMs)) { return $false }
        $client.EndConnect($async)
        return $true
    } catch {
        return $false
    } finally {
        $client.Close()
    }
}

function Test-DsStack {
    # Prints checks for a running stack. Returns $true if all required checks pass.
    $envValues = Read-DsEnv
    $webPort = [int](Get-DsSetting $envValues 'WEB_PORT' '80')
    $lanIp = Get-DsSetting $envValues 'LAN_IP' '192.168.137.1'
    $allOk = $true

    foreach ($service in 'postgres', 'mosquitto', 'backend', 'web') {
        $health = Get-DsContainerHealth $service
        if ($health -eq 'healthy' -or ($service -eq 'web' -and $health -eq 'running')) {
            Write-DsOk "$service is $health"
        } else {
            Write-DsFail "$service is $health"
            $allOk = $false
        }
    }

    $webUrl = if ($webPort -eq 80) { 'http://localhost/' } else { "http://localhost:$webPort/" }
    try {
        $page = Invoke-WebRequest -Uri $webUrl -UseBasicParsing -TimeoutSec 10
        Write-DsOk "Dashboard responds at $webUrl (HTTP $($page.StatusCode))"
    } catch {
        Write-DsFail "Dashboard does not respond at $webUrl ($($_.Exception.Message))"
        $allOk = $false
    }

    try {
        $body = '{"email":"patient@diasmart.local","password":"DiaSmart@2026"}'
        $login = Invoke-WebRequest -Uri "${webUrl}api/v1/auth/login" -Method Post -Body $body `
            -ContentType 'application/json' -UseBasicParsing -TimeoutSec 15
        if ($login.Content -match 'accessToken') {
            Write-DsOk 'Demo login works (web -> backend -> database)'
        } else {
            Write-DsWarn 'Login answered but returned no token'
        }
    } catch {
        Write-DsFail "Demo login failed ($($_.Exception.Message)). Was the database seeded? See docs/local-hosting/database.md"
        $allOk = $false
    }

    $backendLog = (Invoke-DsCompose logs --no-color backend 2>$null) -join "`n"
    if ($backendLog -match 'connected to MQTT broker') {
        Write-DsOk 'Backend is connected to the MQTT broker'
    } else {
        Write-DsFail 'Backend has not connected to MQTT. Check certificates, then: local\scripts\start-all.ps1 -RestartBackend'
        $allOk = $false
    }

    # Network extras: warnings only (the stack works on the laptop without them).
    if (Get-NetIPAddress -IPAddress $lanIp -ErrorAction SilentlyContinue) {
        Write-DsOk "Laptop has $lanIp (hotspot is on)"
        if (Test-DsTcpPort $lanIp 8883) { Write-DsOk "MQTT port 8883 reachable on $lanIp" }
        else { Write-DsWarn "MQTT port 8883 not reachable on $lanIp" }
    } else {
        Write-DsWarn "Laptop does not have $lanIp - turn on the hotspot (local\scripts\hotspot.ps1 -Start)"
    }

    $rules = @(Get-NetFirewallRule -Name 'DiaSmart-*' -ErrorAction SilentlyContinue)
    if ($rules.Count -ge 3) { Write-DsOk 'Firewall rules present (web, MQTT, NTP)' }
    else { Write-DsWarn 'Firewall rules missing - run local\scripts\setup-laptop.ps1 as administrator' }

    $ntpEnabled = $null
    try {
        $ntpEnabled = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\TimeProviders\NtpServer' -Name Enabled -ErrorAction Stop).Enabled
    } catch {}
    if ($ntpEnabled -eq 1) { Write-DsOk 'Laptop time server (NTP) enabled' }
    else { Write-DsWarn 'Laptop time server not enabled - run local\scripts\setup-laptop.ps1 as administrator' }

    return $allOk
}
