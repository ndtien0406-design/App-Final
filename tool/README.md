# Bộ đo hiệu năng Xưởng Cầu

## 0. Build trên Windows
Nếu Gradle gặp lỗi với đường dẫn có dấu, dùng ổ ảo trỏ tới thư mục gốc của repo:

```powershell
subst X: "C:\duong-dan\App-Final"
cd X:\
```
Xong việc thì gỡ ổ ảo: `subst X: /d` (chạy từ thư mục khác X:). Cài app lên Xiaomi có thể hiện hộp thoại xác nhận trên điện thoại; nếu báo `INSTALL_FAILED_USER_RESTRICTED` thì bấm đồng ý trên máy rồi chạy lại.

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
