<#
.SYNOPSIS
Starts the VELORA local backend (velora-api) if not already running, waits for
it to report healthy, and launches the Windows desktop app (velora_desktop.exe).
#>
param(
    [string]$ApiUrl = "http://127.0.0.1:8765",
    [string]$VeloraHome = "",
    [string]$FfmpegBin = "",
    [switch]$NoDesktop
)

$ErrorActionPreference = "Stop"

$scriptDir = $PSScriptRoot
$repoRoot = Split-Path -Parent $scriptDir
if (-not (Test-Path (Join-Path $repoRoot ".venv\Scripts\velora-api.exe"))) {
    # Allow running directly from inside dist\VELORA-windows-x64
    $parent2 = Split-Path -Parent $repoRoot
    if (Test-Path (Join-Path $parent2 ".venv\Scripts\velora-api.exe")) {
        $repoRoot = $parent2
    }
}

$apiExe = Join-Path $repoRoot ".venv\Scripts\velora-api.exe"
$desktopExe = Join-Path $scriptDir "velora_desktop.exe"
if (-not (Test-Path $desktopExe)) {
    $desktopExe = Join-Path $repoRoot "dist\VELORA-windows-x64\velora_desktop.exe"
}
if (-not (Test-Path $desktopExe)) {
    $desktopExe = Join-Path $repoRoot "apps\desktop\build\windows\x64\runner\Release\velora_desktop.exe"
}

function Test-VeloraHealth {
    param([string]$BaseUrl)
    try {
        $resp = Invoke-RestMethod -Uri "$BaseUrl/v1/health" -TimeoutSec 2
        return ($resp.status -eq "ok")
    } catch {
        return $false
    }
}

if (-not (Test-VeloraHealth -BaseUrl $ApiUrl)) {
    if (-not (Test-Path $apiExe)) {
        throw "VELORA backend not found at $apiExe. Run from the VELORA repository with .venv installed."
    }
    if ($VeloraHome) { $env:VELORA_HOME = $VeloraHome }
    if ($FfmpegBin) { $env:VELORA_FFMPEG_BIN = $FfmpegBin }
    Write-Host "Starting VELORA backend ($apiExe)..."
    Start-Process -FilePath $apiExe -WorkingDirectory $repoRoot -WindowStyle Minimized | Out-Null

    $deadline = (Get-Date).AddSeconds(30)
    $ready = $false
    while ((Get-Date) -lt $deadline) {
        if (Test-VeloraHealth -BaseUrl $ApiUrl) {
            $ready = $true
            break
        }
        Start-Sleep -Milliseconds 500
    }
    if (-not $ready) {
        throw "VELORA backend did not become healthy at $ApiUrl/v1/health within 30 seconds."
    }
    Write-Host "VELORA backend is online at $ApiUrl."
} else {
    Write-Host "VELORA backend is already running at $ApiUrl."
}

if (-not $NoDesktop) {
    if (-not (Test-Path $desktopExe)) {
        throw "Desktop executable not found at $desktopExe."
    }
    Write-Host "Launching VELORA desktop ($desktopExe)..."
    Start-Process -FilePath $desktopExe -WorkingDirectory (Split-Path -Parent $desktopExe) | Out-Null
}
