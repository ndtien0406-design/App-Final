# Build the profile APK with the dev harness and install to the selected device.
param(
  [switch]$Clean,
  [int]$Build = 3000,
  [string]$Extra = '',
  [string]$Adb = $(if ($env:ADB) { $env:ADB } else { 'adb' }),
  [string]$Device = $env:ANDROID_SERIAL
)
$ErrorActionPreference = 'Stop'
$adbTarget = @()
if ($Device) { $adbTarget = @('-s', $Device) }
$defines = @()
if (-not $Clean) {
  $defines += '--dart-define=XC_PERF=true'
  if ($Extra) { $defines += "--dart-define=$Extra" }
}
$null = Get-Command $Adb
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
  flutter build apk --profile --build-number $Build @defines
  if ($LASTEXITCODE -ne 0) { throw "Flutter build failed ($LASTEXITCODE)." }
  & $Adb @adbTarget install -r 'build/app/outputs/flutter-apk/app-profile.apk'
  if ($LASTEXITCODE -ne 0) { throw "ADB install failed ($LASTEXITCODE)." }
} finally {
  Pop-Location
}
