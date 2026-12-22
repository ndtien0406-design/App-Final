# Xưởng Cầu · Flutter

Game xây cầu 3D bằng Flutter và Dart. Người chơi dựng cầu trong ngân sách, chạy thử với xe và xem lại kết quả. Tiến độ, bản nháp, lời giải kỷ lục và tùy chọn được lưu bằng SQLite trên thiết bị di động.

## Chạy và kiểm thử

Dự án dùng Flutter 3.50.3. Chạy các lệnh sau tại thư mục gốc của repo.

```sh
flutter pub get
flutter analyze
flutter test
```

- **Android** cần Android SDK và JDK 17 trở lên. Dùng `flutter run -d <android-device-id>` để chạy trên thiết bị hoặc `flutter build apk --release` để tạo APK.
- **iOS** đã có dự án Xcode trong `ios/`. Trên Mac, mở `ios/Runner.xcworkspace` để chọn đội ký ứng dụng, sau đó dùng `flutter run -d <iphone-device-id>`. Chưa xác nhận chạy trên iPhone thật.
- **Web** dùng `flutter run -d chrome` hoặc `flutter build web`.

Xem [lược đồ SQLite](docs/sqlite-database.md), [hướng dẫn kiểm thử trên thiết bị](tool/README.md) và [ghi công tài nguyên](docs/CREDITS.md).
