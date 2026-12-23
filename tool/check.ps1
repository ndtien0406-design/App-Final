<#
.SYNOPSIS
  Kiểm tra mã Xưởng Cầu theo tầng: analyze + test nhanh / widget / preview / tất cả.

.DESCRIPTION
  Không tham số: `flutter analyze` + -Fast (vài chục giây, dùng trước khi báo "xong").
  -Fast     test logic thuần (core, data, validation, spec_requirements phần không UI)
  -Widget   test dựng widget / UI (vẽ 3D phần mềm, vài phút)
  -Preview  test xuất ảnh minh chứng; ghi vào build\previews (docs\previews chỉ khi -UpdateDocs)
  -Slow     test đo hiệu năng / benchmark (nhạy với tải máy)
  -All      mọi tầng + analyze
  Test đỏ được chạy lại RIÊNG một lần để gắn nhãn: CHẬP CHỜN (lần 2 qua) hay ĐỎ THẬT.
  Mã thoát 0 khi không có ĐỎ THẬT và analyze không có lỗi/cảnh báo.

.PARAMETER Isolated
  Sao chép lib/test/assets sang thư mục tạm rồi chạy ở đó, để người khác đang sửa mã
  giữa chừng không làm test đỏ giả. Ảnh preview vẫn về build\previews của dự án.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tool\check.ps1
  powershell -ExecutionPolicy Bypass -File tool\check.ps1 -Widget -Name build_overlay   (lọc theo tên file)
  powershell -ExecutionPolicy Bypass -File tool\check.ps1 -Widget -Name build_overlay -Test 'chạm đúp'   (lọc theo tên test)
  powershell -ExecutionPolicy Bypass -File tool\check.ps1 -All -Isolated
#>
[CmdletBinding()]
param(
  [switch]$Fast,
  [switch]$Widget,
  [switch]$Preview,
  [switch]$Slow,
  [switch]$All,
  [switch]$UpdateDocs,
  [switch]$Isolated,
  [switch]$Analyze,
  [switch]$NoAnalyze,
  [switch]$NoRetry,
  [string]$Name = '',
  [string]$Test = '',
  [int]$Jobs = 0,
  [int]$Top = 5
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$OutDir = Join-Path $Root 'build\check'
New-Item -ItemType Directory -Force $OutDir | Out-Null

$anyMode = $Fast -or $Widget -or $Preview -or $Slow -or $All
if (-not $anyMode) { $Fast = $true; if (-not $NoAnalyze) { $Analyze = $true } }
if ($All -and -not $NoAnalyze) { $Analyze = $true }

# Logic thuần nhẹ và độc lập: dùng hết số nhân. Widget/ảnh nặng CPU: để flutter tự chọn.
if ($Jobs -le 0 -and $Fast -and -not ($Widget -or $Preview -or $Slow -or $All)) { $Jobs = [Environment]::ProcessorCount }

# ---- Chọn thư mục chạy -----------------------------------------------------
$Work = $Root
if ($Isolated) {
  $snapRoot = if ($env:XC_CHECK_DIR) { $env:XC_CHECK_DIR } else { Join-Path $env:LOCALAPPDATA 'xuong_cau_check' }
  $Work = Join-Path $snapRoot 'flutter'
  Write-Host "== Sao chép bản cô lập -> $Work"
  New-Item -ItemType Directory -Force $Work | Out-Null
  $parentDocs = Join-Path (Split-Path $Root -Parent) 'docs'
  if (Test-Path $parentDocs) {
    robocopy $parentDocs (Join-Path $snapRoot 'docs') /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
  }
  foreach ($d in 'lib', 'test', 'assets', 'hook', 'shaders', 'integration_test', 'test_driver') {
    if (Test-Path (Join-Path $Root $d)) {
      robocopy (Join-Path $Root $d) (Join-Path $Work $d) /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
    }
  }
  foreach ($d in 'android', 'ios') {
    if (Test-Path (Join-Path $Root $d)) {
      robocopy (Join-Path $Root $d) (Join-Path $Work $d) /MIR /XD build .gradle .cxx Pods /NFL /NDL /NJH /NJS /NP | Out-Null
    }
  }
  robocopy (Join-Path $Root '.dart_tool') (Join-Path $Work '.dart_tool') /MIR /XD flutter_build /NFL /NDL /NJH /NJS /NP | Out-Null
  foreach ($f in 'pubspec.yaml', 'pubspec.lock', 'analysis_options.yaml', 'dart_test.yaml',
                 'depth_scene.shaderbundle.json', '.flutter-plugins-dependencies', '.metadata') {
    if (Test-Path (Join-Path $Root $f)) { Copy-Item (Join-Path $Root $f) (Join-Path $Work $f) -Force }
  }
  if (-not $env:XC_PREVIEW_DIR) { $env:XC_PREVIEW_DIR = Join-Path $Root 'build\previews' }
}
if ($UpdateDocs) { $env:XC_UPDATE_DOCS = '1' } else { Remove-Item Env:\XC_UPDATE_DOCS -ErrorAction SilentlyContinue }

$script:Failed = $false
$script:Report = New-Object System.Collections.Generic.List[string]
function Say([string]$s) { Write-Host $s; $script:Report.Add($s) }

# ---- Kiểm tra mọi file test đã gắn tầng ------------------------------------
$tagRx = '@Tags\(\[\s*''(fast|widget|preview|slow)''\s*\]\)'
$untagged = Get-ChildItem (Join-Path $Root 'test') -Recurse -Filter '*_test.dart' |
  Where-Object { -not (Select-String -Path $_.FullName -Pattern $tagRx -Quiet) }
if ($untagged) {
  Say "CẢNH BÁO: file test chưa gắn tầng (@Tags(['fast'|'widget'|'preview'|'slow']) + library;):"
  $untagged | ForEach-Object { Say "  - test\$($_.FullName.Substring((Join-Path $Root 'test').Length + 1))" }
  Say "  (chúng chỉ chạy với -All)"
}

# ---- flutter analyze --------------------------------------------------------
function Invoke-Analyze {
  Say "== flutter analyze"
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $outFile = Join-Path $OutDir 'analyze.txt'
  $p = Start-Process -FilePath 'flutter.bat' -ArgumentList 'analyze', '--no-fatal-infos', '--no-pub' `
    -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput $outFile `
    -RedirectStandardError (Join-Path $OutDir 'analyze.err')
  $lines = Get-Content $outFile -Encoding UTF8 | Where-Object { $_ -match '^\s+(error|warning|info) - ' }
  $err = @($lines | Where-Object { $_ -match '^\s+(error|warning) - ' })
  $info = @($lines | Where-Object { $_ -match '^\s+info - ' })
  Say ("   {0:N1}s: {1} lỗi/cảnh báo, {2} info" -f $sw.Elapsed.TotalSeconds, $err.Count, $info.Count)
  foreach ($l in ($err + $info | Select-Object -First 25)) { Say ("   " + $l.Trim()) }
  if ($err.Count -gt 0) { $script:Failed = $true }
}

# ---- Chạy một lượt flutter test và đọc báo cáo JSON ------------------------
function Invoke-TestRun([string]$Label, [string[]]$TestArgs) {
  $json = Join-Path $OutDir "$Label.jsonl"
  $errf = Join-Path $OutDir "$Label.err"
  $argStr = (@('test', '--reporter', 'json', '--no-pub') + $TestArgs | ForEach-Object {
      if ($_ -match '[\s&|()]') { '"' + $_ + '"' } else { $_ }
    }) -join ' '
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $p = Start-Process -FilePath 'flutter.bat' -ArgumentList $argStr -WorkingDirectory $Work -NoNewWindow `
    -PassThru -RedirectStandardOutput $json -RedirectStandardError $errf
  $last = 0
  while (-not $p.WaitForExit(2000)) {
    if ($sw.Elapsed.TotalSeconds - $last -ge 30) {
      $last = $sw.Elapsed.TotalSeconds
      $n = 0
      try { $n = (Select-String -Path $json -Pattern '"type":"testDone"' -SimpleMatch -ErrorAction SilentlyContinue | Measure-Object).Count } catch {}
      Write-Host ("   ... {0:N0}s, xong {1} test" -f $sw.Elapsed.TotalSeconds, $n)
    }
  }
  $secs = $sw.Elapsed.TotalSeconds

  $suites = @{}; $tests = @{}; $errors = @{}; $prints = @{}
  $pass = 0; $skip = 0
  $failList = New-Object System.Collections.Generic.List[object]
  $all = New-Object System.Collections.Generic.List[object]
  foreach ($line in [IO.File]::ReadLines($json, [Text.Encoding]::UTF8)) {
    $line = $line.TrimStart([char]0xFEFF)
    if (-not $line.StartsWith('{')) { continue }
    try { $e = $line | ConvertFrom-Json } catch { continue }
    switch ($e.type) {
      'suite' { $suites[[string]$e.suite.id] = $e.suite.path }
      'testStart' { $tests[[string]$e.test.id] = @{ name = $e.test.name; suite = [string]$e.test.suiteID; url = $e.test.url; line = $e.test.line; start = $e.time } }
      'print' {
        # Lỗi widget test thường in khối "EXCEPTION CAUGHT" trước khi báo "Test failed".
        $k = [string]$e.testID
        if (-not $prints.ContainsKey($k) -and $e.message -like '*EXCEPTION CAUGHT*') { $prints[$k] = $e.message }
      }
      'error' {
        $k = [string]$e.testID
        if (-not $errors.ContainsKey($k)) { $errors[$k] = @{ msg = $e.error; stack = $e.stackTrace } }
      }
      'testDone' {
        $t = $tests[[string]$e.testID]
        if ($null -eq $t) { continue }
        $t.result = $e.result; $t.skipped = $e.skipped; $t.hidden = $e.hidden; $t.ms = $e.time - $t.start; $t.id = [string]$e.testID
        $isLoad = $t.name -like 'loading *'
        if ($e.result -ne 'success') { $failList.Add($t) }
        elseif ($e.skipped) { $skip++ }
        elseif (-not $isLoad) { $pass++; $all.Add($t) }
      }
    }
  }
  # Không có testDone nào mà tiến trình lỗi: biên dịch hỏng
  $stderr = ''
  if (Test-Path $errf) { $stderr = (Get-Content $errf -Raw -Encoding UTF8) }
  $failed = @()
  foreach ($t in $failList) {
    $er = $errors[$t.id]
    $msgLines = @()
    $where = ''
    if ($er) {
      $text = $er.msg
      if ($text -like '*See exception logs above*' -and $prints.ContainsKey($t.id)) { $text = $prints[$t.id] }
      $msgLines = @(($text -split "`n") | ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and $_ -notmatch '^═' -and $_ -notmatch '^The following .* was thrown' -and $_ -notmatch '^Test failed' -and $_ -notmatch '^[\[\]\(\)\{\}],?$' })
      if ($prints.ContainsKey($t.id) -and $prints[$t.id] -match '(?<![\w])(test[\\/][^\s:()]*\.dart):(\d+)') { $where = "$($Matches[1]):$($Matches[2])" }
      if (-not $where -and $er.stack -match '(?<![\w])(test[\\/][^\s:]*\.dart)[ :](\d+)') { $where = "$($Matches[1]):$($Matches[2])" }
    }
    $file = ''
    $sp = $suites[$t.suite]
    if ($sp) { $file = $sp }
    $failed += [pscustomobject]@{
      Name = $t.name; File = $file; Where = $where
      First = (($msgLines | Select-Object -First 4) -join ' | ')
      Loading = ($t.name -like 'loading *')
    }
  }
  [pscustomobject]@{
    Label = $Label; Seconds = $secs; Pass = $pass; Skip = $skip; Failed = $failed
    Slowest = @($all | Sort-Object { -$_.ms } | Select-Object -First $Top)
    Suites = $suites; Stderr = $stderr; ExitCode = $p.ExitCode
  }
}

function Show-Run($run, [string]$Title) {
  Say ("== {0}: {1} qua, {2} đỏ, {3} bỏ qua, {4:N1}s" -f $Title, $run.Pass, $run.Failed.Count, $run.Skip, $run.Seconds)
  if ($run.Failed.Count -eq 0 -and $run.Pass -eq 0) {
    Say "   KHÔNG có test nào chạy (kiểm tra bộ lọc -Name / tag, hoặc lỗi biên dịch):"
    ($run.Stderr -split "`n" | Select-Object -First 8) | ForEach-Object { Say "   $_" }
    $script:Failed = $true
  }
  foreach ($f in $run.Failed) {
    $rel = $f.File
    if ($rel -and $rel.StartsWith($Work)) { $rel = $rel.Substring($Work.Length).TrimStart('\', '/') }
    Say ("   ĐỎ  {0}  [{1}]" -f $f.Name, $rel)
    if ($f.Where) { Say ("       tại {0}" -f $f.Where) }
    if ($f.First) { Say ("       {0}" -f ($f.First.Substring(0, [Math]::Min(300, $f.First.Length)))) }
  }
  if ($run.Slowest.Count -gt 0) {
    Say "   chậm nhất:"
    foreach ($s in $run.Slowest) { Say ("     {0,6:N1}s  {1}" -f ($s.ms / 1000), $s.name) }
  }
}

function Invoke-Mode([string]$Label, [string]$Selector, [string[]]$Extra) {
  $a = @()
  if ($Selector) { $a += @('--tags', $Selector) }
  if ($Jobs -gt 0) { $a += @('--concurrency', "$Jobs") }
  if ($Test) { $a += @('--plain-name', $Test) }
  if ($Name) {
    $m = @(Get-ChildItem (Join-Path $Work 'test') -Recurse -Filter "*$Name*_test.dart" |
      ForEach-Object { 'test/' + $_.FullName.Substring((Join-Path $Work 'test').Length + 1).Replace('\', '/') })
    if ($m.Count -eq 0) { Say "Không có file test nào khớp -Name $Name"; $script:Failed = $true; return }
    $a += $m
  }
  $a += $Extra
  Say "== chạy test: $Label"
  $run = Invoke-TestRun $Label $a
  Show-Run $run $Label
  if ($run.Failed.Count -gt 0 -and -not $NoRetry) {
    Say "== chạy lại riêng từng test đỏ"
    $i = 0
    foreach ($f in $run.Failed) {
      if ($f.Loading -or -not $f.File) { Say ("   ĐỎ THẬT  {0} (lỗi nạp/biên dịch file)" -f $f.Name); $script:Failed = $true; continue }
      $i++
      $r = Invoke-TestRun "retry_$Label$i" @($f.File, '--plain-name', $f.Name)
      if ($r.Pass -ge 1 -and $r.Failed.Count -eq 0) {
        Say ("   CHẬP CHỜN  {0}  (lần chạy riêng: qua)" -f $f.Name)
      } else {
        Say ("   ĐỎ THẬT    {0}  (chạy riêng vẫn đỏ)" -f $f.Name)
        $script:Failed = $true
      }
    }
  } elseif ($run.Failed.Count -gt 0) {
    $script:Failed = $true
  }
}

# ---- Điều phối --------------------------------------------------------------
$sw = [Diagnostics.Stopwatch]::StartNew()
if ($Analyze) { Invoke-Analyze }

if ($All) {
  # Loại tầng `device` (cần điện thoại); integration_test/ cũng không nằm trong test/.
  Invoke-Mode 'all' '!device' @()
} else {
  $sel = @()
  if ($Fast) { $sel += '(fast && !widget && !preview && !slow)' }
  if ($Widget) { $sel += '(widget && !preview && !slow)' }
  if ($Preview) { $sel += 'preview' }
  if ($Slow) { $sel += 'slow' }
  $names = @(); if ($Fast) { $names += 'fast' }; if ($Widget) { $names += 'widget' }; if ($Preview) { $names += 'preview' }; if ($Slow) { $names += 'slow' }
  Invoke-Mode ($names -join '+') ($sel -join ' || ') @()
}

Say ("== Tổng {0:N1}s -> {1}" -f $sw.Elapsed.TotalSeconds, $(if ($script:Failed) { 'ĐỎ' } else { 'XANH' }))
$script:Report | Set-Content -Encoding UTF8 (Join-Path $OutDir 'last-summary.txt')
if ($script:Failed) { exit 1 } else { exit 0 }
