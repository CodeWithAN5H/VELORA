<#
.SYNOPSIS
Launch VELORA on Windows with explicit backend resolution, FFmpeg checks,
independent user-data storage, space-safe paths, and clean process cleanup.

.DESCRIPTION
Backend resolution order (never fails silently):
  1. -BackendExe or VELORA_API_EXE environment variable
  2. Bundled backend inside the app folder: <app>\backend\velora-api.exe or <app>\velora-api.exe
  3. velora-api on PATH (e.g. from pip install)
  4. Repository dev venv (<repo>\.venv\Scripts\velora-api.exe), unless -NoDevFallback is set

User data defaults to %LOCALAPPDATA%\VELORA (independent of the install folder).
Override with -VeloraHome or VELORA_HOME.

When this launcher starts velora-api.exe itself, it shuts that backend down
when velora_desktop.exe closes (unless -KeepBackendRunning is passed). It never
stops a backend that was already running before launch.
#>
param(
    [string]$ApiUrl = "http://127.0.0.1:8765",
    [string]$VeloraHome = "",
    [string]$FfmpegBin = "",
    [string]$BackendExe = "",
    [switch]$NoDesktop,
    [switch]$NoDevFallback,
    [switch]$NoWait,
    [switch]$KeepBackendRunning,
    [switch]$StopBackendOnExit
)

$ErrorActionPreference = "Stop"

$scriptDir = $PSScriptRoot
$parent1 = Split-Path -Parent $scriptDir
$parent2 = if ($parent1) { Split-Path -Parent $parent1 } else { $null }

function Test-VeloraHealth {
    param([string]$BaseUrl)
    try {
        $resp = Invoke-RestMethod -Uri "$BaseUrl/v1/health" -TimeoutSec 2
        return ($resp.status -eq "ok")
    } catch {
        return $false
    }
}

function Find-BackendExe {
    # 1. Explicit override
    if ($BackendExe) {
        if (-not (Test-Path -LiteralPath $BackendExe)) {
            throw "Configured -BackendExe was not found: $BackendExe"
        }
        return @{ Path = (Resolve-Path -LiteralPath $BackendExe).Path; Source = "explicit (-BackendExe)"; WorkDir = (Split-Path -Parent (Resolve-Path -LiteralPath $BackendExe).Path) }
    }
    if ($env:VELORA_API_EXE) {
        if (-not (Test-Path -LiteralPath $env:VELORA_API_EXE)) {
            throw "Configured VELORA_API_EXE was not found: $($env:VELORA_API_EXE)"
        }
        return @{ Path = (Resolve-Path -LiteralPath $env:VELORA_API_EXE).Path; Source = "explicit (VELORA_API_EXE)"; WorkDir = (Split-Path -Parent (Resolve-Path -LiteralPath $env:VELORA_API_EXE).Path) }
    }

    # 2. Bundled sidecar inside the distribution folder
    foreach ($candidate in @(
        (Join-Path $scriptDir "backend\velora-api.exe"),
        (Join-Path $scriptDir "velora-api.exe")
    )) {
        if (Test-Path -LiteralPath $candidate) {
            return @{ Path = (Resolve-Path -LiteralPath $candidate).Path; Source = "bundled sidecar"; WorkDir = (Split-Path -Parent (Resolve-Path -LiteralPath $candidate).Path) }
        }
    }

    # 3. Installed velora-api on PATH
    $onPath = Get-Command "velora-api" -ErrorAction SilentlyContinue
    if ($onPath -and $onPath.Source) {
        return @{ Path = $onPath.Source; Source = "PATH"; WorkDir = $scriptDir }
    }

    # 4. Repository dev .venv (explicitly announced, not a standalone package)
    if (-not $NoDevFallback) {
        foreach ($repoCandidate in @($parent1, $parent2)) {
            if (-not $repoCandidate) { continue }
            $devExe = Join-Path $repoCandidate ".venv\Scripts\velora-api.exe"
            if (Test-Path -LiteralPath $devExe) {
                Write-Host "NOTE: Using development backend from repository .venv ($devExe)." -ForegroundColor Yellow
                Write-Host "      This folder does NOT bundle a standalone Python backend." -ForegroundColor Yellow
                return @{ Path = $devExe; Source = "dev-venv"; WorkDir = $repoCandidate }
            }
        }
    }

    return $null
}

function Find-FfmpegBin {
    if ($FfmpegBin) {
        $exe = if ((Test-Path -LiteralPath $FfmpegBin -PathType Leaf)) { $FfmpegBin } else { Join-Path $FfmpegBin "ffmpeg.exe" }
        if (Test-Path -LiteralPath $exe) {
            return (Split-Path -Parent (Resolve-Path -LiteralPath $exe).Path)
        }
        Write-Warning "Specified -FfmpegBin does not contain ffmpeg.exe: $FfmpegBin"
    }
    if ($env:VELORA_FFMPEG_BIN) {
        $cand = if (Test-Path -LiteralPath $env:VELORA_FFMPEG_BIN -PathType Leaf) { $env:VELORA_FFMPEG_BIN } else { Join-Path $env:VELORA_FFMPEG_BIN "ffmpeg.exe" }
        if (Test-Path -LiteralPath $cand) {
            return (Split-Path -Parent (Resolve-Path -LiteralPath $cand).Path)
        }
        Write-Warning "VELORA_FFMPEG_BIN does not contain ffmpeg.exe: $($env:VELORA_FFMPEG_BIN)"
    }
    foreach ($localDir in @((Join-Path $scriptDir "ffmpeg\bin"), (Join-Path $scriptDir "ffmpeg"))) {
        if (Test-Path -LiteralPath (Join-Path $localDir "ffmpeg.exe")) {
            return (Resolve-Path -LiteralPath $localDir).Path
        }
    }
    $onPath = Get-Command "ffmpeg" -ErrorAction SilentlyContinue
    if ($onPath -and $onPath.Source) {
        return (Split-Path -Parent $onPath.Source)
    }
    return $null
}

function Stop-ProcessTree {
    param([System.Diagnostics.Process]$Process)
    if (-not $Process) { return }
    try {
        $Process.Refresh()
        if ($Process.HasExited) { return }
        & taskkill /PID $Process.Id /T /F 2>$null | Out-Null
    } catch {
        try {
            if (-not $Process.HasExited) { Stop-Process -Id $Process.Id -Force -ErrorAction SilentlyContinue }
        } catch {}
    }
}

# Resolve independent user-data directory (never inside installation folder).
if ($VeloraHome) {
    $env:VELORA_HOME = $VeloraHome
} elseif (-not $env:VELORA_HOME) {
    $env:VELORA_HOME = Join-Path $env:LOCALAPPDATA "VELORA"
}
$env:VELORA_API_URL = $ApiUrl

# Check FFmpeg early and warn gracefully without blocking launch.
$resolvedFfmpeg = Find-FfmpegBin
if ($resolvedFfmpeg) {
    $env:VELORA_FFMPEG_BIN = $resolvedFfmpeg
    Write-Host "FFmpeg detected: $resolvedFfmpeg"
} else {
    Write-Host "WARNING: FFmpeg was not found." -ForegroundColor Yellow
    Write-Host "         Basic UI launch works, but voice import resampling, LUFS mastering," -ForegroundColor Yellow
    Write-Host "         MP3/FLAC/OGG export, Audio Workshop conversion, and video dubbing require FFmpeg." -ForegroundColor Yellow
    Write-Host "         Install with:  winget install Gyan.FFmpeg" -ForegroundColor Yellow
    Write-Host "         Or pass:       -FfmpegBin `"C:\path\to\ffmpeg\bin`"" -ForegroundColor Yellow
}

$desktopExe = Join-Path $scriptDir "velora_desktop.exe"
if (-not (Test-Path -LiteralPath $desktopExe)) {
    foreach ($candidate in @(
        (Join-Path $parent1 "dist\VELORA-windows-x64\velora_desktop.exe"),
        (Join-Path $parent1 "apps\desktop\build\windows\x64\runner\Release\velora_desktop.exe")
    )) {
        if (Test-Path -LiteralPath $candidate) { $desktopExe = $candidate; break }
    }
}

$apiProc = $null
$startedBackend = $false

try {
    if (-not (Test-VeloraHealth -BaseUrl $ApiUrl)) {
        $backend = Find-BackendExe
        if (-not $backend) {
            throw @"
VELORA backend (velora-api.exe) was not found.
This distribution folder contains the Flutter desktop client and Visual C++ runtime DLLs,
but does not include a frozen Python backend sidecar.

To launch VELORA:
  1. Run Launch-VELORA.cmd inside the VELORA repository (with .venv installed), OR
  2. Install the backend into Python and ensure 'velora-api' is on PATH (pip install -e .), OR
  3. Pass -BackendExe "C:\path\to\velora-api.exe" (or set VELORA_API_EXE).
"@
        }

        Write-Host "User data directory: $($env:VELORA_HOME)"
        Write-Host "Starting VELORA backend [$($backend.Source)]: $($backend.Path)"

        $uri = [Uri]$ApiUrl
        $apiArgs = @()
        if ($uri.Host) { $env:VELORA_HOST = $uri.Host }
        if ($uri.Port -gt 0) { $env:VELORA_PORT = "$($uri.Port)" }

        $apiProc = Start-Process -FilePath $backend.Path -WorkingDirectory $backend.WorkDir -WindowStyle Minimized -PassThru
        $startedBackend = $true

        $deadline = (Get-Date).AddSeconds(30)
        $ready = $false
        while ((Get-Date) -lt $deadline) {
            $apiProc.Refresh()
            if ($apiProc.HasExited) {
                throw "VELORA backend exited unexpectedly with code $($apiProc.ExitCode). Check logs under $($env:VELORA_HOME)\logs\velora-api.log"
            }
            if (Test-VeloraHealth -BaseUrl $ApiUrl) {
                $ready = $true
                break
            }
            Start-Sleep -Milliseconds 400
        }
        if (-not $ready) {
            throw "VELORA backend did not become healthy at $ApiUrl/v1/health within 30 seconds. Check logs under $($env:VELORA_HOME)\logs\velora-api.log"
        }
        Write-Host "VELORA backend is online at $ApiUrl."
    } else {
        Write-Host "VELORA backend is already running at $ApiUrl."
    }

    if (-not $NoDesktop) {
        if (-not (Test-Path -LiteralPath $desktopExe)) {
            throw "Desktop executable not found: $desktopExe"
        }
        Write-Host "Launching VELORA desktop: $desktopExe"
        $desktopProc = Start-Process -FilePath $desktopExe -WorkingDirectory (Split-Path -Parent $desktopExe) -PassThru
        if (-not $NoWait) {
            $desktopProc.WaitForExit()
        }
    }
} finally {
    $shouldStop = $startedBackend -and (
        $StopBackendOnExit -or (-not $NoDesktop -and -not $NoWait -and -not $KeepBackendRunning)
    )
    if ($shouldStop -and $apiProc) {
        Write-Host "Stopping VELORA backend started by this launcher (PID $($apiProc.Id))..."
        Stop-ProcessTree -Process $apiProc
    }
}
