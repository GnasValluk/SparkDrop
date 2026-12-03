#requires -Version 7.0
<#
.SYNOPSIS
    Run SparkDrop on Windows desktop.
#>
param(
    [string]$Device = "windows"
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location "$root\app"
flutter run -d $Device
