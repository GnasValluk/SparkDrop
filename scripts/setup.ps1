#requires -Version 7.0
<#
.SYNOPSIS
    Prepare a Windows development environment for SparkDrop.
#>
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Test-Tool($name, $hint) {
    if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
        Write-Warning "$name not found. $hint"
        return $false
    }
    Write-Host "  ok  $name" -ForegroundColor Green
    return $true
}

Write-Host "`nSparkDrop setup`n" -ForegroundColor Cyan

$hasFlutter = Test-Tool flutter "Install Flutter 3.41+ and add it to PATH."
$hasCargo = Test-Tool cargo "Install Rust: https://rustup.rs"
$hasVs = Test-Path "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if ($hasVs) {
    $vsPath = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" `
        -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($vsPath) {
        Write-Host "  ok  MSVC Build Tools" -ForegroundColor Green
    } else {
        Write-Warning "Visual Studio Build Tools found, but the C++ workload is missing."
    }
} else {
    Write-Warning "Visual Studio Build Tools not found. Install 'Desktop development with C++'."
}

if ($hasFlutter) {
    Write-Host "`n[1/3] Flutter packages" -ForegroundColor Cyan
    Push-Location app
    flutter pub get
    flutter gen-l10n
    Pop-Location
}

if ($hasCargo) {
    Write-Host "`n[2/3] Rust workspace" -ForegroundColor Cyan
    Push-Location core
    cargo fetch
    cargo test --workspace --quiet
    Pop-Location
}

Write-Host "`n[3/3] Done. Next:" -ForegroundColor Cyan
Write-Host "  ./scripts/run.ps1      # run the Windows app"
Write-Host "  ./scripts/check.ps1    # full local CI"
Write-Host ""
