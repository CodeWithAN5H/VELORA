<#
.SYNOPSIS
Collect the VELORA desktop release build and the Visual C++ runtime DLLs into one folder.

.DESCRIPTION
Copies apps/desktop/build/windows/x64/runner/Release to the output folder, then copies
msvcp140.dll, vcruntime140.dll and vcruntime140_1.dll from the Visual Studio
VC\Redist folder. The Microsoft Visual Studio license terms let a licensed Visual
Studio or Build Tools user redistribute these files unmodified with their program.

.PARAMETER OutDir
Output folder. Default: dist/VELORA-windows-x64

.PARAMETER VSRoot
Visual Studio / Build Tools install folder. If empty, the script tries vswhere and
some common paths (for example D:\VS2022BuildTools).
#>
param(
    [string]$OutDir = "",
    [string]$VSRoot = ""
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
if (-not $OutDir) { $OutDir = Join-Path $repo "dist\VELORA-windows-x64" }
$release = Join-Path $repo "apps\desktop\build\windows\x64\runner\Release"
if (-not (Test-Path $release)) { throw "Release build not found: $release. Run 'flutter build windows --release' first." }

function Find-VSRoot {
    param([string]$Hint)
    $candidates = @()
    if ($Hint) { $candidates += $Hint }
    $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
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
        if ($c -and (Test-Path (Join-Path $c "VC\Redist\MSVC"))) { return $c }
    }
    return $null
}

$vs = Find-VSRoot -Hint $VSRoot
if (-not $vs) { throw "Visual Studio / Build Tools with VC\Redist not found. Pass -VSRoot." }

$crtDir = Get-ChildItem (Join-Path $vs "VC\Redist\MSVC") -Directory |
    Sort-Object Name -Descending |
    ForEach-Object { Join-Path $_.FullName "x64\Microsoft.VC143.CRT" } |
    Where-Object { Test-Path $_ } |
    Select-Object -First 1
if (-not $crtDir) { throw "Microsoft.VC143.CRT x64 folder not found under $vs\VC\Redist\MSVC." }

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Copy-Item -Path (Join-Path $release "*") -Destination $OutDir -Recurse -Force

$dlls = @("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll")
foreach ($dll in $dlls) {
    $src = Join-Path $crtDir $dll
    if (-not (Test-Path $src)) { throw "Missing $dll in $crtDir" }
    Copy-Item $src (Join-Path $OutDir $dll) -Force
}

Write-Host "Collected to $OutDir"
Write-Host "Runtime DLLs from $crtDir"
Get-ChildItem $OutDir -File | Where-Object { $_.Name -in $dlls -or $_.Name -eq "velora_desktop.exe" } |
    Format-Table Name, Length -AutoSize
