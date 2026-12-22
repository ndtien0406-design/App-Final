<#
.SYNOPSIS
  Chạy ma trận đo FPS/CPU trong app (bản profile build với --dart-define=XC_PERF=true).
.DESCRIPTION
  Mở app, đẩy file kịch bản tới harness trong app qua adb forward (cổng 8765),
  đợi kết quả rồi ghi vào CSV. Mỗi dòng kịch bản: "nhãn | khoá=giá_trị ..."
  (xem lib/dev/perf_harness.dart). Dòng kết quả có fps, cpu%, build/raster ms,
  p90/p99, gap99, số khung >16ms/>33ms, rss, nhiệt độ pin, CPU theo luồng.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tool\perf_matrix.ps1 -Scenarios tool\scenarios\core.txt -Tag truoc
#>
param(
  [Parameter(Mandatory)][string]$Scenarios,
  [string]$Tag = 'run',
  [string]$Adb = $(if ($env:ADB) { $env:ADB } else { 'adb' }),
  [string]$Device = $env:ANDROID_SERIAL,
  [string]$Package = 'com.topic25.xuong_cau_flutter',
  [int]$TimeoutSec = 1800,
  [switch]$NoLaunch,
  [string]$ParseOnly = ''
)
$ErrorActionPreference = 'Stop'
$toolDir = $PSScriptRoot
$csv = Join-Path $toolDir 'perf_matrix.csv'
function Invoke-Adb {
  $target = @()
  if ($Device) { $target = @('-s', $Device) }
  & $Adb @target @args
}

if ($ParseOnly) {
  $out = Get-Content -Raw -Encoding UTF8 $ParseOnly
} else {
  Invoke-Adb shell input keyevent KEYCODE_WAKEUP | Out-Null
  if (-not $NoLaunch) {
    Invoke-Adb shell am force-stop $Package | Out-Null
    Start-Sleep 1
    Invoke-Adb shell monkey -p $Package -c android.intent.category.LAUNCHER 1 | Out-Null
    Start-Sleep 12
  }
  Invoke-Adb forward tcp:8765 tcp:8765 | Out-Null
  $body = Get-Content -Raw -Encoding UTF8 $Scenarios
  $r = Invoke-WebRequest -UseBasicParsing -Method Post -Uri 'http://127.0.0.1:8765/run' -Body ([Text.Encoding]::UTF8.GetBytes($body))
  Write-Host "harness: $($r.Content)"
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $last = ''
  while ($sw.Elapsed.TotalSeconds -lt $TimeoutSec) {
    Start-Sleep 5
    $out = (Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:8765/out').Content
    if ($out -ne $last) {
      $new = $out.Substring($last.Length)
      Write-Host -NoNewline $new
      $last = $out
    }
    if ($out -match 'XCPERF done') { break }
  }

}
$temp = ((Invoke-Adb shell dumpsys battery) | Out-String)
$tempC = if ($temp -match 'temperature:\s*(\d+)') { [double]$Matches[1] / 10 } else { 0 }
$stamp = Get-Date -Format 'yyyy-MM-ddTHH:mm:ss'
if (-not (Test-Path $csv)) {
  [IO.File]::WriteAllText($csv, "tag,timestamp,label,fps,cpu_pct,build_ms,raster_ms,p90_ms,p99_ms,gap99_ms,gt16,gt33,outcome,frames,rss_mb,battery_c,top_threads,stages`r`n", (New-Object Text.UTF8Encoding($false)))
}
foreach ($line in ($out -split "`n")) {
  if ($line -notmatch '^XCPERF [^|]+\|fps=') { continue }
  $p = $line.Substring(7).Split('|')
  $h = @{}
  for ($i = 1; $i -lt $p.Length; $i++) { $kv = $p[$i].Split('=', 2); $h[$kv[0]] = $kv[1] }
  $row = @($Tag, $stamp, $p[0], $h.fps, $h.cpu, $h.build, $h.raster, $h.p90, $h.p99, $h.gap99, $h.gt16, $h.gt33, $h.out, $h.frames, $h.rss, $tempC, ('"' + $h.thr + '"'), ('"' + $h.stage + '"')) -join ','
  [IO.File]::AppendAllText($csv, $row + "`r`n", (New-Object Text.UTF8Encoding($false)))
}
Write-Host "`nbattery ${tempC}C -> $csv"
