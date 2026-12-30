<#
.SYNOPSIS
Collect the VELORA desktop release build, Visual C++ runtime DLLs, launcher
scripts, and license notices into one distribution folder.

.DESCRIPTION
Copies apps/desktop/build/windows/x64/runner/Release to the output folder, then
copies msvcp140.dll, vcruntime140.dll and vcruntime140_1.dll from Visual Studio
VC\Redist, plus Launch-VELORA.cmd, Start-VELORA.ps1, README-WINDOWS.txt, and
license files.

NOTE: This produces the desktop client package. It does NOT freeze a standalone
Python/PyTorch backend sidecar or bundle model weights.

.PARAMETER OutDir
Output folder. Default: dist/VELORA-windows-x64

.PARAMETER VSRoot
Visual Studio / Build Tools install folder. If empty, the script tries vswhere and
common paths (for example D:\VS2022BuildTools).
#>
param(
    [string]$OutDir = "",
    [string]$VSRoot = ""
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
if (-not $OutDir) { $OutDir = Join-Path $repo "dist\VELORA-windows-x64" }
$release = Join-Path $repo "apps\desktop\build\windows\x64\runner\Release"
if (-not (Test-Path -LiteralPath $release)) { throw "Release build not found: $release. Run 'flutter build windows --release' first." }

function Find-VSRoot {
    param([string]$Hint)
    $candidates = @()
    if ($Hint) { $candidates += $Hint }
    $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path -LiteralPath $vswhere) {
        $found = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
        if ($found) { $candidates += $found.Trim() }
    }
    $candidates += @(
        "D:\VS2022BuildTools",
        (Join-Path $env:ProgramFiles "Microsoft Visual Studio\2022\BuildTools"),
        (Join-Path $env:ProgramFiles "Microsoft Visual Studio\2022\Community"),
        (Join-Path $env:ProgramFiles "Microsoft Visual Studio\2022\Professional"),
        (Join-Path $env:ProgramFiles "Microsoft Visual Studio\2022\Enterprise")
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath (Join-Path $c "VC\Redist\MSVC"))) { return $c }
    }
    return $null
}

$vs = Find-VSRoot -Hint $VSRoot
if (-not $vs) { throw "Visual Studio / Build Tools with VC\Redist not found. Pass -VSRoot." }

$crtDir = Get-ChildItem -LiteralPath (Join-Path $vs "VC\Redist\MSVC") -Directory |
    Sort-Object Name -Descending |
    ForEach-Object { Join-Path $_.FullName "x64\Microsoft.VC143.CRT" } |
    Where-Object { Test-Path -LiteralPath $_ } |
    Select-Object -First 1
if (-not $crtDir) { throw "Microsoft.VC143.CRT x64 folder not found under $vs\VC\Redist\MSVC." }

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Copy-Item -Path (Join-Path $release "*") -Destination $OutDir -Recurse -Force

$dlls = @("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll")
foreach ($dll in $dlls) {
    $src = Join-Path $crtDir $dll
    if (-not (Test-Path -LiteralPath $src)) { throw "Missing $dll in $crtDir" }
    Copy-Item -LiteralPath $src -Destination (Join-Path $OutDir $dll) -Force
}

foreach ($helper in @("Start-VELORA.ps1", "Launch-VELORA.cmd")) {
    $src = Join-Path $PSScriptRoot $helper
    if (Test-Path -LiteralPath $src) {
        Copy-Item -LiteralPath $src -Destination (Join-Path $OutDir $helper) -Force
    }
}

foreach ($doc in @("LICENSE", "NOTICE", "THIRD_PARTY_LICENSES.md", "MODEL_LICENSES.md")) {
    $src = Join-Path $repo $doc
    if (Test-Path -LiteralPath $src) {
        Copy-Item -LiteralPath $src -Destination (Join-Path $OutDir $doc) -Force
    }
}

$readmeText = @"
VELORA 0.1.0 - Windows Desktop Package
======================================

PACKAGING STATUS:
  This folder contains the Flutter Windows desktop client, Visual C++ 2022
  runtime DLLs, launcher scripts, and license notices.

  It is NOT yet a standalone frozen backend installer: it does NOT bundle
  Python, PyTorch, VoxCPM2, Piper, FFmpeg, or model weights.

HOW TO LAUNCH:
  1. From this repository: double-click Launch-VELORA.cmd.
     It locates the backend (bundled sidecar -> PATH -> repo .venv), checks
     FFmpeg, starts velora-api.exe, launches velora_desktop.exe, and shuts down
     the backend it started when the desktop window closes.
  2. On another Windows machine: install Python 3.11+ and VELORA
     (pip install -e .), ensure 'velora-api' is on PATH (or pass -BackendExe),
     then run Launch-VELORA.cmd.

FFMPEG (REQUIRED FOR DUBBING, EXPORT CONVERSION, RESAMPLING & LUFS):
  Install on PATH:  winget install Gyan.FFmpeg
  Or pass folder:   Launch-VELORA.cmd -FfmpegBin "C:\path\to\ffmpeg\bin"
  Or set env var:   VELORA_FFMPEG_BIN=C:\path\to\ffmpeg\bin

USER DATA & MODELS (STORED SEPARATELY FROM THIS FOLDER):
  Default: %LOCALAPPDATA%\VELORA
  Override: VELORA_HOME env var or Launch-VELORA.cmd -VeloraHome "D:\MyData"
"@
Set-Content -LiteralPath (Join-Path $OutDir "README-WINDOWS.txt") -Value $readmeText -Encoding UTF8

Write-Host "Collected to $OutDir"
Write-Host "Runtime DLLs from $crtDir"
Get-ChildItem -LiteralPath $OutDir -File | Select-Object Name, Length | Format-Table -AutoSize
