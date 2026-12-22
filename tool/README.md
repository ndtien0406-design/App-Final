# Bộ đo hiệu năng Xưởng Cầu

## 0. Build trên Windows
Nếu Gradle gặp lỗi với đường dẫn có dấu, dùng ổ ảo trỏ tới thư mục gốc của repo:

```powershell
subst X: "C:\duong-dan\App-Final"
cd X:\
```
Xong việc thì gỡ ổ ảo: `subst X: /d` (chạy từ thư mục khác X:). Cài app lên Xiaomi có thể hiện hộp thoại xác nhận trên điện thoại; nếu báo `INSTALL_FAILED_USER_RESTRICTED` thì bấm đồng ý trên máy rồi chạy lại.

## 0b. Kiểm tra mã theo tầng: `tool/check.ps1`
Quy tắc cho các session AI và bảng chủ sở hữu: `docs/testing.md`. Mỗi file test gắn một tầng (`@Tags(['fast'])` + `library;`, khai báo trong `dart_test.yaml`).

```powershell
powershell -ExecutionPolicy Bypass -File tool\check.ps1            # analyze + -Fast (mặc định, dùng trước khi báo xong)
powershell -ExecutionPolicy Bypass -File tool\check.ps1 -Fast      # logic: core, data, validation, spec_requirements, property test (~40-50 s)
powershell -ExecutionPolicy Bypass -File tool\check.ps1 -Widget    # dựng widget / UI (vài phút)
powershell -ExecutionPolicy Bypass -File tool\check.ps1 -Preview   # xuất ảnh vào build\previews
powershell -ExecutionPolicy Bypass -File tool\check.ps1 -Preview -UpdateDocs   # ghi ảnh vào docs\previews
powershell -ExecutionPolicy Bypass -File tool\check.ps1 -Slow      # đo hiệu năng / benchmark (nhạy với tải máy)
powershell -ExecutionPolicy Bypass -File tool\check.ps1 -All       # mọi tầng + analyze
```
Tham số khác: `-Name <phần tên file test>` (lọc file), `-Test <phần tên test>` (lọc test), `-Isolated` (chép `lib/test/assets` sang
`%LOCALAPPDATA%\xuong_cau_check` và chạy ở đó, để người khác đang sửa mã không làm đỏ giả; biến `XC_CHECK_DIR` đổi thư mục),
`-Jobs <n>` (số tiến trình song song), `-NoAnalyze`, `-Analyze`, `-NoRetry`, `-Top <n>` (số test chậm in ra).
* Có thể kết hợp: `-Fast -Widget`. Mỗi chế độ in: số qua/đỏ, thời gian, danh sách đỏ (dòng lỗi đầu và `file:dòng`), test chậm nhất.
* Test đỏ được chạy lại riêng một lần: qua → **CHẬP CHỜN**, vẫn đỏ → **ĐỎ THẬT**. Mã thoát 1 chỉ khi có ĐỎ THẬT hoặc analyze có lỗi/cảnh báo
  (info chỉ đếm và liệt kê).
* Báo cáo thô (JSON từng test) nằm ở `build\check\*.jsonl`; tóm tắt cuối ở `build\check\last-summary.txt`.
* Ảnh preview: mặc định `build\previews`; `XC_UPDATE_DOCS=1` (do `-UpdateDocs` đặt) mới ghi vào `docs\previews`; `XC_PREVIEW_DIR` ghi đè.
* Chạy tay một file: `flutter test test\core_test.dart` vẫn dùng được (đã có `flutter_test_config.dart`); thêm `--tags "fast && !widget"` để lọc theo tầng.

## 1. Test tự chơi hết 10 màn
Chơi từng màn bằng `presetEvidence.successful`, kiểm tra thắng, và thu FrameTiming (build/raster/tổng, p90/p99, số khung >16ms và >33ms) cho mỗi màn.

Kiểm tra logic nhanh (debug, số khung KHÔNG đại diện cho thực tế):
```powershell
flutter test integration_test/play_through_test.dart -d <android-device-id>
```

Số liệu khung hình sát thực tế (profile):
```powershell
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/play_through_test.dart -d <android-device-id> --profile
```
Kết quả nằm ở dòng `PERF_JSON {...}` trong log. Lưu ý: cả hai lệnh ghi đè bản app đã cài bằng bản test; muốn dùng app bình thường lại thì `flutter build apk --profile` rồi `adb install -r build\app\outputs\flutter-apk\app-profile.apk`. Khung hình đo trong test gồm cả chi phí của test harness (`tester.pump` mỗi 16ms), nên chỉ dùng để so sánh trước/sau, không phải FPS tuyệt đối.

## 2. Đo CPU/RAM/nhiệt độ trên app đã cài
Chỉ đọc qua adb. Mở app, vào màn xây cầu, rồi:

```powershell
powershell -ExecutionPolicy Bypass -File tool\device_perf.ps1 -Label "truoc-toi-uu" -SkipLaunch -WaitSec 3
```
Tham số: `-Label`, `-WaitSec` (mặc định 15), `-Samples`/`-IntervalSec` (5 mẫu cách 2 giây), `-SkipLaunch`, `-Adb` (hoặc biến môi trường `ADB`), `-Device` (hoặc `ANDROID_SERIAL`). Mỗi lần chạy thêm một dòng vào `tool/perf_log.csv` (CPU % theo một nhân, RSS MB, nhiệt độ pin °C) và lưu ảnh vào `tool/screenshots/`. So sánh trước/sau trong cùng điều kiện (cùng màn, máy nguội).

## 2b. Đo FPS thật (harness trong app)
Bản đo bật bằng `--dart-define=XC_PERF=true` (code nằm trong `lib/dev/perf_harness.dart`, `perf_stage.dart`, biên dịch bỏ hẳn nếu không có define). Harness mở máy chủ HTTP trên `127.0.0.1:8765` trong app; máy tính nối qua `adb forward`.

```powershell
$env:ADB = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"; $env:ANDROID_SERIAL = "<serial>"
subst X: "D:\App Cuối kì"; cd X:\flutter
.\tool\build_perf.ps1 -Build 3100 -Extra XC_NOGOV=true     # build profile + cài; -Clean = bản sạch không harness
.\tool\perf_matrix.ps1 -Scenarios tool\scenarios\matrix.txt -Tag sau   # chạy kịch bản, ghi tool\perf_matrix.csv
```
* Mỗi dòng kịch bản: `nhãn | screen=menu|map|settings|build|run level=1..12 q=veryLow|low|medium|high|auto hour=auto|morning|afternoon|sunset|night wx=day|night|rain|storm view=flat|tilt pan=1 warm=<giây> meas=<giây>`.
* CPU lấy từ `/proc/self/task/*/stat` (100% = một nhân, cùng đơn vị với `top`); FPS/p90/p99/số khung >16/>33 ms từ `FrameTiming`
  (`build`, `raster` là ngân sách thật; tổng thời gian khung gồm cả chờ vsync nên phồng lên ở khung vẽ bằng Timer nhịp thấp).
  Cột `stages` là thời gian từng công đoạn (`f-project` = chiếu/tô màu CPU), mesh nặng nhất, số lần trúng cache màu.
* `XC_NOGOV=true` tắt bộ điều tiết để đo mức cố định; `q=auto` để đo bộ điều tiết (log `XCGOV` trong logcat).
* Kịch bản có sẵn: `matrix.txt` (57 cảnh), `levels.txt` (7 cảnh × 4 mức), `gov.txt` (bộ điều tiết), `s*.txt` (nhỏ, để thử nhanh).
* Bỏ kịch bản đầu tiên sau khi mở app (khởi động nguội); đo khi pin 35–38 °C. Kết quả và đánh giá: `docs/performance.md`.
* Chụp ảnh: `adb shell screencap -p /sdcard/x.png` rồi `adb pull` (không dùng `>` của PowerShell: hỏng nhị phân).

## Kiểm chứng lưu dữ liệu Flutter trên Xiaomi

Bản test đóng rồi mở lại một DB riêng. Không gọi hàm nạp mẫu hoặc xóa dữ liệu trên DB thật của bản cài.

```powershell
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/persistence_test.dart -d <android-device-id>
```

Sau lượt test, cài và mở APK Flutter dùng để kiểm tra. Bản release cần build với `--dart-define=XC_STARTUP=true` để có chữ ký Store và các mốc startup. Dùng hồ sơ có sẵn hoặc nạp hồ sơ mẫu trên bản cài thử riêng, đổi một tùy chọn, đợi lưu rồi để app mở ở màn muốn kiểm tra.

```powershell
pwsh -File tool/persistence_check.ps1 -Serial <android-device-id>
```

Script lấy chữ ký mới nhất từ PID hiện tại, force-stop rồi mở lại launcher, kiểm tra chữ ký tại thời điểm SQLite tải xong, lưu log và chụp màn hình. Khác chữ ký trả về mã lỗi. Dùng `-Serial` hoặc biến `ANDROID_SERIAL` khi có nhiều máy. Dùng `-ExpectedSignature` khi đã ghi lại chữ ký trước đó, `-Adb` khi ADB chưa nằm trong PATH và `-Package` nếu dùng app thử với application ID riêng. Kết quả mặc định nằm trong `tool/persistence-results`. Có thể chụp thêm màn Cài đặt và Bản đồ sau restart để đối chiếu trực quan.

## Ảnh minh chứng cho báo cáo (Topic 25) chụp tự động trên máy thật
Script chơi theo từng yêu cầu của đề (thêm thanh, từ chối thanh trùng/quá dài/xuyên đất, xóa, hoàn tác, Kiểm tra ba thiết kế đứt/vượt ngân sách/thành công, bảng kê vật tư, xe chạy 3D, xoay camera, màn 2-3, lỗi nhập, Cài đặt, Hồ sơ, Sổ thành tích, khôi phục sau khi tắt hẳn app) và lưu ảnh đánh số vào `tool\screenshots\spec\`.

```powershell
powershell -ExecutionPolicy Bypass -File tool\run_spec_walkthrough.ps1 -Serial <id máy>
```

Hai lượt `flutter drive --profile` (target `integration_test\spec_walkthrough_test.dart`, driver `test_driver\spec_screenshots_driver.dart`):

1. `SPEC_PHASE=build` — chơi và chụp ảnh `build-NN-*.png`; để lại bản nháp 2 thanh, màn 1 đã qua và lời giải rẻ nhất ($984) trong DB thử.
2. Script `force-stop` app, rồi `SPEC_PHASE=restore` — tiến trình mới nạp lại cùng DB thử, kiểm tra và chụp `restore-NN-*.png`, xong xóa DB thử.

Ảnh do `binding.takeScreenshot` chụp rồi driver ghi ngay trên máy tính (không cần `adb pull`); kèm `manifest-build.md` / `manifest-restore.md` (số thứ tự, yêu cầu, mô tả). Một ca không đạt in dòng `SPEC_PROBLEM ...` và làm lượt đó thất bại, nhưng các ảnh đã chụp vẫn được ghi.

An toàn dữ liệu: chỉ dùng tệp SQLite riêng `spec_walkthrough.db` trong thư mục databases của app, không mở `xuong_cau.db` (tiến trình thật), không gọi "Nạp dữ liệu mẫu"/"Xóa dữ liệu chơi". Lưu ý như mục 1: `flutter drive` cài đè bản test lên app đang cài (cùng package nên dữ liệu thật giữ nguyên); xong việc cài lại bản thường bằng `powershell -File tool\build_perf.ps1 -Clean`. Nếu đường dẫn có dấu làm Gradle lỗi thì dùng ổ ảo `subst` như mục 0.

Tùy chọn: `-UseScreencap` (dự phòng nếu `takeScreenshot` không chạy trên ROM của máy: test chỉ in `SPEC_SHOT` và giữ khung hình 1.5 giây, script chụp bằng `adb exec-out screencap -p`), `-SkipBuild`, `-SkipRestore`, `-KeepOld`, `-Out`, `-Package`, `-Adb` (hoặc biến `ADB`).

Ảnh dựng offline bằng `flutter test test\spec_requirements_test.dart` nằm ở `docs\previews\spec\`; bảng đối chiếu từng yêu cầu: `docs\spec-compliance.md`.
