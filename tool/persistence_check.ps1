[CmdletBinding()]
param(
    [string]$Serial = $env:ANDROID_SERIAL,
    [string]$Package = 'com.topic25.xuong_cau_flutter',
    [string]$Adb = 'adb',
    [ValidatePattern('^[0-9a-fA-F]{8}$')]
    [string]$ExpectedSignature,
    [string]$OutputDir = (Join-Path $PSScriptRoot 'persistence-results'),
    [ValidateRange(5, 120)]
    [int]$TimeoutSeconds = 30
)

$ErrorActionPreference = 'Stop'
$adbTarget = @()
if ($Serial) { $adbTarget = @('-s', $Serial) }
function Invoke-Adb {
    param([string[]]$AdbArgs)
    $result = & $Adb @adbTarget @AdbArgs
    if ($LASTEXITCODE -ne 0) {
        throw "ADB failed ($LASTEXITCODE): $($AdbArgs -join ' ')"
    }
    return $result
}

function Get-AppProcess {
    $processResult = & $Adb @adbTarget shell pidof -s $Package
    $value = "$processResult".Trim()
    if ($LASTEXITCODE -ne 0 -or $value -notmatch '^\d+$') { return $null }
    return $value
}

$null = Get-Command $Adb
$null = Invoke-Adb @('get-state')
$beforeProcess = Get-AppProcess
if (-not $ExpectedSignature) {
    if (-not $beforeProcess) {
        throw 'Open the installed app and configure it before running this check.'
    }
    $beforeLog = Invoke-Adb @('logcat', '-d', "--pid=$beforeProcess", '-v', 'brief')
    $signatures = [regex]::Matches(
        ($beforeLog -join "`n"), '\[store\] (?:open|flushed) .*?sig=([0-9a-f]{8})'
    )
    if ($signatures.Count -eq 0) {
        throw 'No Store signature found. Use XC_STARTUP=true or supply -ExpectedSignature.'
    }
    $ExpectedSignature = $signatures[$signatures.Count - 1].Groups[1].Value
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$results = New-Item -ItemType Directory -Force -Path (Join-Path $OutputDir $stamp)
$null = Invoke-Adb @('shell', 'am', 'force-stop', $Package)
if (Get-AppProcess) { throw 'Package is still running after force-stop.' }

$activity = (Invoke-Adb @('shell', 'cmd', 'package', 'resolve-activity', '--brief', $Package) |
    Select-Object -Last 1).Trim()
if ($activity -notmatch '^[\w.]+/[\w.$]+$') {
    throw "Launcher activity could not be resolved: $activity"
}
$launch = Invoke-Adb @('shell', 'am', 'start', '-W', '-n', $activity)
$launch | Set-Content -LiteralPath (Join-Path $results.FullName 'launch.txt')

$until = (Get-Date).AddSeconds($TimeoutSeconds)
$afterLog = @()
$opened = $null
$shown = $null
do {
    Start-Sleep -Milliseconds 400
    $afterProcess = Get-AppProcess
    if ($afterProcess) {
        $afterLog = Invoke-Adb @('logcat', '-d', "--pid=$afterProcess", '-v', 'brief')
        $opened = $afterLog | Select-String '\[store\] open backend=sqlite .*sig=([0-9a-f]{8})' |
            Select-Object -Last 1
        $shown = $afterLog | Select-String '\[startup\].*(interactive|ready|first-frame)' |
            Select-Object -Last 1
    }
} until (($opened -and $shown) -or (Get-Date) -ge $until)

$afterLog | Select-String '\[startup\]|\[store\]' |
    Set-Content -LiteralPath (Join-Path $results.FullName 'startup.log')
if (-not $opened) {
    throw "No SQLite open signature after restart. Logs: $($results.FullName)"
}
if (-not $shown) {
    throw "App did not reach the interactive startup milestone. Logs: $($results.FullName)"
}
$actual = $opened.Matches[0].Groups[1].Value
$remote = "/sdcard/Download/xc-persistence-$stamp.png"
try {
    $null = Invoke-Adb @('shell', 'screencap', '-p', $remote)
    $null = Invoke-Adb @('pull', $remote, (Join-Path $results.FullName 'restored.png'))
} finally {
    $null = Invoke-Adb @('shell', 'rm', '-f', $remote)
}
"before=$ExpectedSignature after=$actual" |
    Set-Content -LiteralPath (Join-Path $results.FullName 'signatures.txt')
if ($actual -ne $ExpectedSignature) {
    throw "SQLite signature changed ($ExpectedSignature -> $actual). Results: $($results.FullName)"
}
Write-Output "PERSISTENCE_OK $actual. Results: $($results.FullName)"
