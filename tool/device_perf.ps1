<#
.SYNOPSIS
  Đo CPU/RAM/nhiệt độ pin của app trên máy thật qua adb, ghi 1 dòng vào tool/perf_log.csv.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tool\device_perf.ps1 -Label "truoc-toi-uu"
.NOTES
  Chỉ đọc qua adb (monkey mở app, top, dumpsys, screencap); không build/cài đặt.
  Hãy tự đưa app tới màn xây cầu rồi đặt -WaitSec đủ dài, hoặc dùng -SkipLaunch
  khi app đã ở đúng màn.
#>
param(
  [string]$Label = 'khong-nhan',
  [string]$Adb = $(if ($env:ADB) { $env:ADB } else { 'adb' }),
  [string]$Device = $env:ANDROID_SERIAL,
  [string]$Package = 'com.topic25.xuong_cau_flutter',
  [int]$WaitSec = 15,
  [int]$Samples = 5,
  [int]$IntervalSec = 2,
  [switch]$SkipLaunch
)
$ErrorActionPreference = 'Stop'
$toolDir = $PSScriptRoot
$csv = Join-Path $toolDir 'perf_log.csv'
$shotDir = Join-Path $toolDir 'screenshots'
New-Item -ItemType Directory -Force $shotDir | Out-Null

function Invoke-Adb {
  $target = @()
  if ($Device) { $target = @('-s', $Device) }
  & $Adb @target @args
}

function ConvertTo-Mb([string]$v) {
  if ($v -match '^([\d.,]+)([KMGT]?)$') {
    $n = [double]($Matches[1] -replace ',', '.')
    switch ($Matches[2]) { 'K' { return $n / 1024 } 'G' { return $n * 1024 } 'T' { return $n * 1048576 } default { return $n } }
  }
  return [double]::NaN
}

if (-not (Get-Command $Adb -ErrorAction SilentlyContinue)) { throw "Không thấy adb: $Adb (đặt biến môi trường ADB)" }
if (-not ((Invoke-Adb get-state) -match 'device')) { throw "Máy $Device chưa kết nối" }

if (-not $SkipLaunch) {
  Invoke-Adb shell monkey -p $Package -c android.intent.category.LAUNCHER 1 | Out-Null
}
Write-Host "Đợi $WaitSec giây để app vào màn xây cầu..."
Start-Sleep -Seconds $WaitSec

$procId = ((Invoke-Adb shell pidof $Package) | Out-String).Trim().Split(' ')[0]
if (-not $procId) { throw "App $Package không chạy" }

$cpu = @(); $rss = @()
for ($i = 0; $i -lt $Samples; $i++) {
  $out = Invoke-Adb shell top -b -n 1 -p $procId
  $header = $out | Where-Object { $_ -match '\bPID\b.*RES' } | Select-Object -First 1
  $line = $out | Where-Object { $_.Trim() -match "^$procId\s" } | Select-Object -First 1
  if ($header -and $line) {
    $cols = $header.Trim() -split '\s+'
    $vals = $line.Trim() -split '\s+'
    # Tiêu đề "S[%CPU]" là 1 token nhưng giá trị là 2 (trạng thái, %CPU): CPU = RES + 3.
    $rIdx = [array]::IndexOf($cols, 'RES')
    $rss += (ConvertTo-Mb $vals[$rIdx])
    $cpu += [double]($vals[$rIdx + 3] -replace ',', '.')
  }
  if ($i -lt $Samples - 1) { Start-Sleep -Seconds $IntervalSec }
}
if ($cpu.Count -eq 0) { throw 'Không đọc được top' }

$battery = (Invoke-Adb shell dumpsys battery) | Out-String
$tempC = if ($battery -match 'temperature:\s*(\d+)') { [double]$Matches[1] / 10 } else { [double]::NaN }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$safe = ($Label -replace '[^\w\-]', '_')
$remote = "/sdcard/perf_$stamp.png"
Invoke-Adb shell screencap -p $remote | Out-Null
$shot = Join-Path $shotDir "$stamp-$safe.png"
Invoke-Adb pull $remote $shot | Out-Null
Invoke-Adb shell rm $remote | Out-Null

$inv = [Globalization.CultureInfo]::InvariantCulture
$cpuAvg = ($cpu | Measure-Object -Average).Average
$cpuMax = ($cpu | Measure-Object -Maximum).Maximum
$rssAvg = ($rss | Measure-Object -Average).Average
$rssMax = ($rss | Measure-Object -Maximum).Maximum
$row = [pscustomobject][ordered]@{
  timestamp   = Get-Date -Format 'yyyy-MM-ddTHH:mm:ss'
  label       = $Label
  samples     = $cpu.Count
  cpu_avg_pct = $cpuAvg.ToString('F1', $inv)
  cpu_max_pct = $cpuMax.ToString('F1', $inv)
  rss_avg_mb  = $rssAvg.ToString('F1', $inv)
  rss_max_mb  = $rssMax.ToString('F1', $inv)
  battery_c   = $tempC.ToString('F1', $inv)
  screenshot  = "screenshots/$stamp-$safe.png"
}
$line = ($row.PSObject.Properties | ForEach-Object { '"' + ($_.Value -replace '"', '""') + '"' }) -join ','
if (-not (Test-Path $csv)) {
  $head = ($row.PSObject.Properties.Name | ForEach-Object { '"' + $_ + '"' }) -join ','
  [IO.File]::WriteAllText($csv, $head + "`r`n", (New-Object Text.UTF8Encoding($false)))
}
[IO.File]::AppendAllText($csv, $line + "`r`n", (New-Object Text.UTF8Encoding($false)))
Write-Host $line
