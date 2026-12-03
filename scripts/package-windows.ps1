# Builds the Windows release bundle and wraps it in one downloadable .exe.
#
# The wrapper extracts the Flutter bundle to %LOCALAPPDATA%\SparkDrop\app on the
# first run, then launches sparkdrop.exe. The first-run welcome screen offers a
# different install folder, language, theme and a Desktop shortcut. On later
# runs the wrapper reads %APPDATA%\SparkDrop\install.txt and starts the chosen
# copy directly.
#
# Usage:
#   ./scripts/package-windows.ps1
#   ./scripts/package-windows.ps1 -SkipBuild
#   ./scripts/package-windows.ps1 -KeepWork
param(
  [switch]$SkipBuild,
  [switch]$KeepWork,
  [string]$OutFile = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'app'
$core = Join-Path $root 'core'
$dist = Join-Path $root 'dist'
$staging = Join-Path $dist 'staging'
$zip = Join-Path $dist 'sparkdrop-payload.zip'
$bootstrapSource = Join-Path $PSScriptRoot 'windows\SparkDropBootstrap.cs'
$versionFile = Join-Path $dist '.version'

function Invoke-Step($name, [scriptblock]$action) {
  Write-Host "==> $name"
  & $action
  if ($LASTEXITCODE -ne 0) {
    throw "$name failed with exit code $LASTEXITCODE"
  }
}

if (-not $SkipBuild) {
  Push-Location $core
  try {
    Invoke-Step 'cargo build -p sparkdrop-bridge --release' {
      cargo build -p sparkdrop-bridge --release
    }
  } finally {
    Pop-Location
  }

  Push-Location $app
  try {
    Invoke-Step 'flutter build windows --release' {
      flutter build windows --release
    }
  } finally {
    Pop-Location
  }
}

$bundle = Join-Path $app 'build\windows\x64\runner\Release'
if (-not (Test-Path (Join-Path $bundle 'sparkdrop.exe'))) {
  throw "Windows release bundle not found at $bundle. Run without -SkipBuild."
}

$version = '0.0.0'
$pubspec = Get-Content (Join-Path $app 'pubspec.yaml') -Raw
$match = [regex]::Match($pubspec, '(?m)^version:\s*([^\s+]+)')
if ($match.Success) { $version = $match.Groups[1].Value } else {
  throw "Could not read version from $(Join-Path $app 'pubspec.yaml')."
}

if (Test-Path $staging) { Remove-Item -Recurse -Force $staging }
if (Test-Path $zip) { Remove-Item -Force $zip }
New-Item -ItemType Directory -Force -Path $staging | Out-Null
Set-Content -Path (Join-Path $staging 'version.txt') -Value $version -Encoding ASCII

Copy-Item (Join-Path $bundle '*') $staging -Recurse -Force
$bridge = Join-Path $core 'target\release\sparkdrop_bridge.dll'
if (Test-Path $bridge) {
  Copy-Item $bridge $staging -Force
}
if (-not (Test-Path (Join-Path $staging 'sparkdrop_bridge.dll'))) {
  throw 'sparkdrop_bridge.dll is missing from the release bundle.'
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory(
  $staging,
  $zip,
  [System.IO.Compression.CompressionLevel]::Optimal,
  $false)

$runtime = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$csc = Join-Path $runtime 'csc.exe'
if (-not (Test-Path $csc)) {
  throw "csc.exe not found at $csc. Install .NET Framework 4.x."
}
$refs = @(
  (Join-Path $runtime 'System.dll'),
  (Join-Path $runtime 'System.Core.dll'),
  (Join-Path $runtime 'System.Windows.Forms.dll'),
  (Join-Path $runtime 'System.Drawing.dll'),
  (Join-Path $runtime 'System.IO.Compression.dll'),
  (Join-Path $runtime 'System.IO.Compression.FileSystem.dll')
)
foreach ($ref in $refs) {
  if (-not (Test-Path $ref)) { throw "Required .NET reference missing: $ref" }
}

if ([string]::IsNullOrWhiteSpace($OutFile)) {
  $OutFile = Join-Path $dist "SparkDrop-$version.exe"
}
$refArgs = @()
foreach ($ref in $refs) { $refArgs += "/r:$ref" }

Set-Content -Path $versionFile -Value $version -Encoding ASCII -NoNewline
try {
  Write-Host "==> compiling single-file launcher"
  & $csc /nologo /target:winexe /platform:anycpu /optimize+ `
    /codepage:65001 `
    "/out:$OutFile" `
    "/resource:$zip,SparkDrop.Payload" `
    "/resource:$versionFile,SparkDrop.Version" `
    $refArgs `
    $bootstrapSource
  if ($LASTEXITCODE -ne 0) {
    throw "csc failed with exit code $LASTEXITCODE"
  }
} finally {
  Remove-Item -Force $versionFile -ErrorAction SilentlyContinue
}

if (-not $KeepWork) {
  Remove-Item -Recurse -Force $staging
  Remove-Item -Force $zip
}

Write-Host ''
Write-Host "Single-file launcher: $OutFile"
Write-Host "Size: $([math]::Round((Get-Item $OutFile).Length / 1MB, 1)) MB"
