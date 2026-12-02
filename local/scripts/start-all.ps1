<#
.SYNOPSIS
    Starts the whole Dia-Smart local stack and checks that it works.

.DESCRIPTION
    1. Checks local/.env, certificates, backend jar and dashboard build.
    2. Starts Docker Desktop if it is not running.
    3. docker compose up -d --build
    4. Waits for postgres, mosquitto and backend to become healthy.
    5. Runs checks: dashboard, demo login, MQTT, hotspot, firewall, time server.

    Usage (normal PowerShell, from anywhere):
        powershell -ExecutionPolicy Bypass -File local\scripts\start-all.ps1
        ... start-all.ps1 -Build            # also rebuild the backend jar and dashboard first
        ... start-all.ps1 -RestartBackend   # restart only the backend (e.g. after fixing MQTT)

    Guide: docs/local-hosting/README.md
#>
param(
    [switch]$Build,
    [switch]$RestartBackend
)

. "$PSScriptRoot\_common.ps1"

$envValues = Read-DsEnv
$backendBuild = Get-DsSetting $envValues 'BACKEND_BUILD' 'runtime-prebuilt'
$webBuild = Get-DsSetting $envValues 'WEB_BUILD' 'runtime-prebuilt'
$backendDir = Join-Path $DsRepoRoot 'backend\spring-api'
$webDir = Join-Path $DsRepoRoot 'frontend\web-dashboard'
$jar = Join-Path $backendDir 'target\springapi-0.0.1-SNAPSHOT.jar'
$distIndex = Join-Path $webDir 'dist\index.html'

if ($RestartBackend) {
    Write-DsStep 'Restarting the backend'
    Invoke-DsCompose restart backend
    Start-Sleep -Seconds 20
    Write-DsStep 'Checks'
    if (Test-DsStack) { exit 0 } else { exit 1 }
}

# ---- 1. Prerequisites --------------------------------------------------------------------
Write-DsStep 'Checking prerequisites'
$problems = 0

if (Test-Path $DsEnvFile) { Write-DsOk 'local\.env found' }
else { Write-DsFail 'local\.env missing - create it (docs/local-hosting/README.md, Quick start step 1)'; $problems++ }

$certDir = Join-Path $DsRepoRoot 'local\certs\generated'
$missingCerts = @('ca.crt', 'broker.crt', 'broker.key', 'backend.crt', 'backend.key') |
    Where-Object { -not (Test-Path (Join-Path $certDir $_)) }
if ($missingCerts.Count -eq 0) { Write-DsOk 'Certificates found' }
else { Write-DsFail "Certificates missing ($($missingCerts -join ', ')) - run: bash local/certs/generate-certs.sh"; $problems++ }

if ($Build -and $backendBuild -eq 'runtime-prebuilt') {
    Write-DsStep 'Building the backend jar (mvnw package -DskipTests)'
    Push-Location $backendDir
    & .\mvnw.cmd -q -B package -DskipTests
    $mvnExit = $LASTEXITCODE
    Pop-Location
    if ($mvnExit -ne 0) { Write-DsFail 'Backend build failed'; exit 1 }
}
if ($backendBuild -eq 'runtime-prebuilt') {
    if (Test-Path $jar) { Write-DsOk "Backend jar found (built $((Get-Item $jar).LastWriteTime))" }
    else { Write-DsFail 'Backend jar missing - run with -Build, or: cd backend\spring-api; .\mvnw.cmd package -DskipTests'; $problems++ }
}

if ($Build -and $webBuild -eq 'runtime-prebuilt') {
    Write-DsStep 'Building the dashboard (mode: exhibition)'
    Push-Location $webDir
    & npm.cmd run build -- --mode exhibition
    $npmExit = $LASTEXITCODE
    Pop-Location
    if ($npmExit -ne 0) { Write-DsFail 'Dashboard build failed'; exit 1 }
}
if ($webBuild -eq 'runtime-prebuilt') {
    if (Test-Path $distIndex) { Write-DsOk "Dashboard build found (built $((Get-Item $distIndex).LastWriteTime))" }
    else { Write-DsFail 'Dashboard build missing - run with -Build, or: bash local/scripts/build-frontend.sh web'; $problems++ }
}

if ($problems -gt 0) {
    Write-Host ''
    Write-DsFail "$problems problem(s) above - fix them and run again."
    exit 1
}

# ---- 2. Docker ---------------------------------------------------------------------------
Write-DsStep 'Checking Docker'
if (-not (Start-DsDockerDesktop)) { exit 1 }
Write-DsOk 'Docker is running'

# ---- 3. Start ------------------------------------------------------------------------------
Write-DsStep 'Starting the stack (docker compose up -d --build)'
Invoke-DsCompose up -d --build
if ($LASTEXITCODE -ne 0) { Write-DsFail 'docker compose up failed - see the output above'; exit 1 }

# ---- 4. Wait for health ------------------------------------------------------------------------
Write-DsStep 'Waiting for services to become healthy (up to 3 minutes)'
$deadline = (Get-Date).AddMinutes(3)
$pending = @('postgres', 'mosquitto', 'backend')
while ($pending.Count -gt 0 -and (Get-Date) -lt $deadline) {
    $still = @()
    foreach ($service in $pending) {
        $health = Get-DsContainerHealth $service
        if ($health -eq 'healthy') { Write-DsOk "$service is healthy" }
        elseif ($health -eq 'unhealthy' -or $health -eq 'exited') {
            Write-DsFail "$service is $health - see: docker compose -f local/docker-compose.yml --env-file local/.env logs $service"
            exit 1
        } else { $still += $service }
    }
    $pending = $still
    if ($pending.Count -gt 0) { Start-Sleep -Seconds 5 }
}
if ($pending.Count -gt 0) {
    Write-DsFail "Still not healthy after 3 minutes: $($pending -join ', ')"
    exit 1
}
# The backend opens its port a little before MQTT and the database are fully ready.
Start-Sleep -Seconds 5

# ---- 5. Checks ------------------------------------------------------------------------------------
Write-DsStep 'Checks'
$ok = Test-DsStack

$lanIp = Get-DsSetting $envValues 'LAN_IP' '192.168.137.1'
$webPort = [int](Get-DsSetting $envValues 'WEB_PORT' '80')
$suffix = if ($webPort -eq 80) { '/' } else { ":$webPort/" }

Write-DsStep 'Dia-Smart local stack'
Write-Host "  Dashboard on this laptop : http://localhost$suffix"
Write-Host "  Dashboard on the hotspot : http://$lanIp$suffix"
Write-Host "  MQTT broker (outer unit) : ${lanIp}:8883 (TLS)"
Write-Host '  Demo login               : patient@diasmart.local / DiaSmart@2026 (more in docs/local-hosting/database.md)'
Write-Host '  Stop                     : local\scripts\stop-all.ps1'

if ($ok) { exit 0 } else { exit 1 }
