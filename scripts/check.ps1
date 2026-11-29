#requires -Version 7.0
<#
.SYNOPSIS
    Run the same checks as CI, locally.
#>
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

Write-Host "`nRust: format" -ForegroundColor Cyan
Push-Location core
cargo fmt --all -- --check

Write-Host "`nRust: clippy" -ForegroundColor Cyan
cargo clippy --workspace --all-targets -- -D warnings

Write-Host "`nRust: tests" -ForegroundColor Cyan
cargo test --workspace

Write-Host "`nRust: docs" -ForegroundColor Cyan
cargo doc --workspace --no-deps
Pop-Location

Write-Host "`nFlutter: format" -ForegroundColor Cyan
Push-Location app
dart format --output=none --set-exit-if-changed lib test

Write-Host "`nFlutter: analyze" -ForegroundColor Cyan
flutter analyze

Write-Host "`nFlutter: tests" -ForegroundColor Cyan
flutter test
Pop-Location

Write-Host "`nAll checks passed." -ForegroundColor Green
