# Chụp ảnh minh chứng cho báo cáo ngay trên điện thoại thật (Topic 25).
#
#   powershell -ExecutionPolicy Bypass -File tool\run_spec_walkthrough.ps1 -Serial <id máy>
#
# Hai lượt `flutter drive --profile`:
#   1) SPEC_PHASE=build   : chơi theo từng yêu cầu, chụp ảnh, để lại bản nháp +
#                           màn đã qua trong DB thử (spec_walkthrough.db).
#   2) force-stop app, rồi SPEC_PHASE=restore: app mở lại từ đầu, nạp lại cùng
#                           DB thử, chụp ảnh khôi phục; xong xóa DB thử.
# Ảnh ra: tool\screenshots\spec\*.png + manifest-build.md / manifest-restore.md (ghi bởi test_driver\
# spec_screenshots_driver.dart trên máy tính, KHÔNG cần adb pull).
#
# AN TOÀN: chỉ dùng tệp SQLite riêng spec_walkthrough.db; không đụng
# xuong_cau.db (tiến trình thật), không gọi nạp mẫu / xóa dữ liệu chơi.
# LƯU Ý: flutter drive cài đè bản test lên app đang cài (cùng package, dữ liệu
# giữ nguyên). Xong việc hãy cài lại bản thường: tool\build_perf.ps1 -Clean.
#
# -UseScreencap : dự phòng nếu takeScreenshot không chạy trên máy (một số ROM):
#                 test chỉ in dòng SPEC_SHOT và giữ khung hình, script chụp bằng
#                 `adb exec-out screencap -p`.
[CmdletBinding()]
param(
    [string]$Serial = $env:ANDROID_SERIAL,
    [string]$Package = 'com.topic25.xuong_cau_flutter',
    [string]$Adb = $(if ($env:ADB) { $env:ADB } else { 'adb' }),
    [string]$Out = 'tool\screenshots\spec',
    [switch]$UseScreencap,
    [switch]$SkipBuild,
    [switch]$SkipRestore,
    [switch]$KeepOld
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$adbTarget = @()
if ($Serial) { $adbTarget = @('-s', $Serial) }

$null = Get-Command $Adb
$null = Get-Command flutter
& $Adb @adbTarget get-state | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Không thấy điện thoại qua adb (bật USB debugging, chạy adb devices).' }
if (-not $Serial) {
    Write-Warning 'Chưa đặt -Serial/ANDROID_SERIAL: flutter drive sẽ hỏi chọn máy nếu có nhiều thiết bị.'
}

Push-Location $root
try {
    $outDir = Join-Path $root $Out
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    if (-not $KeepOld) {
        Get-ChildItem -LiteralPath $outDir -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^(build|restore)-\d\d-.*\.png$' -or $_.Name -like 'manifest*' } |
            Remove-Item -Force
    }

    function Invoke-Phase([string]$Phase) {
        Write-Host "=== Lượt $Phase ===" -ForegroundColor Cyan
        $driveArgs = @(
            'drive',
            '--driver=test_driver/spec_screenshots_driver.dart',
            '--target=integration_test/spec_walkthrough_test.dart',
            '--profile',
            "--dart-define=SPEC_PHASE=$Phase"
        )
        if ($UseScreencap) { $driveArgs += '--dart-define=SPEC_HOLD_MS=1500' }
        if ($Serial) { $driveArgs += @('-d', $Serial) }
        $prev = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            & flutter @driveArgs 2>&1 | ForEach-Object {
                $line = "$_"
                Write-Host $line
                if ($UseScreencap -and $line -match 'SPEC_SHOT (\S+) \|') {
                    $file = Join-Path $outDir ($Matches[1] + '.png')
                    # Dùng cmd để lấy byte thô từ adb (PowerShell 5.1 làm hỏng pipe nhị phân).
                    $serialArg = if ($Serial) { "-s $Serial" } else { '' }
                    cmd /c "`"$Adb`" $serialArg exec-out screencap -p > `"$file`""
                }
            }
            $code = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $prev
        }
        if ($code -ne 0) { throw "flutter drive lượt $Phase lỗi (mã $code). Xem log phía trên (dòng SPEC_PROBLEM)." }
    }

    if (-not $SkipBuild) { Invoke-Phase 'build' }

    if (-not $SkipRestore) {
        # Tắt hẳn app rồi mở lại: lượt restore là một tiến trình mới.
        & $Adb @adbTarget shell am force-stop $Package | Out-Null
        Start-Sleep -Seconds 2
        Invoke-Phase 'restore'
    }

    Write-Host ''
    Write-Host "Xong. Ảnh nằm ở: $outDir" -ForegroundColor Green
    Get-ChildItem -LiteralPath $outDir -Filter '*.png' | Sort-Object Name |
        ForEach-Object { '{0,-60} {1,8:N0} KB' -f $_.Name, ($_.Length / 1KB) }
    Write-Host "Danh sách mô tả: $(Join-Path $outDir 'manifest-build.md') và manifest-restore.md"
    Write-Host 'Nhớ cài lại bản thường: powershell -File tool\build_perf.ps1 -Clean'
} finally {
    Pop-Location
}
