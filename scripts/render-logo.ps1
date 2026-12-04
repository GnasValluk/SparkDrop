# Renders the SparkLogo phases with the real Flutter widget and composes the
# animated WebP files used by README and docs/brand.md.
#
# Requirements:
#   - Flutter on PATH
#   - ImageMagick 7 (`magick`) or ffmpeg with libwebp
#
# Usage (from the repo root):
#   powershell -ExecutionPolicy Bypass -File scripts/render-logo.ps1

param(
    [string]$AppDir = (Join-Path $PSScriptRoot '..\app'),
    [string]$OutDir = (Join-Path $PSScriptRoot '..\docs\screenshots')
)

$ErrorActionPreference = 'Stop'

Push-Location $AppDir
try {
    flutter test tool/logo/export_logo_test.dart
} finally {
    Pop-Location
}

$framesRoot = Join-Path $AppDir 'build\logo-frames'
if (-not (Test-Path $framesRoot)) {
    throw "Frame export did not run: $framesRoot is missing."
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$magick = Get-Command magick -ErrorAction SilentlyContinue
$ffmpeg = Get-Command ffmpeg -ErrorAction SilentlyContinue

function Compose-WebP {
    param([string]$Phase, [string]$Output, [int]$DelayCs = 4)

    $frameDir = Join-Path $framesRoot $Phase
    $frames = Get-ChildItem $frameDir -Filter '*.png' | Sort-Object Name
    if ($frames.Count -eq 0) {
        throw "No frames for phase '$Phase' in $frameDir."
    }

    if ($magick) {
        $paths = $frames | ForEach-Object { $_.FullName }
        & $magick.Source -delay $DelayCs -loop 0 @paths `
            -resize 512x512 -quality 78 $Output
        return
    }

    if ($ffmpeg) {
        $pattern = Join-Path $frameDir 'frame_%04d.png'
        & $ffmpeg.Source -y -framerate (100 / $DelayCs) -i $pattern `
            -vf 'scale=512:-1' -loop 0 -c:v libwebp_anim -lossless 0 -q:v 78 $Output
        return
    }

    throw 'Neither ImageMagick (magick) nor ffmpeg is available.'
}

Compose-WebP -Phase 'start' -Output (Join-Path $OutDir 'logo-start.webp')
Compose-WebP -Phase 'loop' -Output (Join-Path $OutDir 'logo-loop.webp')
Compose-WebP -Phase 'end' -Output (Join-Path $OutDir 'logo-end.webp')

Write-Host "Wrote logo-start.webp, logo-loop.webp and logo-end.webp to $OutDir"
