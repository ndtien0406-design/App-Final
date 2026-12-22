// Cấu hình chung cho mọi test: việc nặng chạy nền (isolate) được tắt để kết
// quả đồng bộ, xác định và không bị lệ thuộc đồng hồ giả của widget test.
// Test nào cần kiểm đường chạy nền thì tự bật lại (xem analysis_background_test).
//
// Lưu trữ: test đơn vị dùng backend BỘ NHỚ (không cần SQLite). Dữ liệu đặt qua
// `SharedPreferences.setMockInitialValues` vẫn vào được Store nhờ đường
// migration từ dữ liệu cũ. Test cần SQLite thật: test/sqlite_store_test.dart.
//
// Trạng thái tĩnh: `resetGlobals()` (test/support/test_env.dart) chạy trước và
// sau MỖI test nên test này không làm bẩn test sau. Mọi giá trị mặc định nằm ở
// đó (Motion.slowdown = 0.01: hiệu ứng chuyển cảnh nhanh 100 lần; test cần
// thời lượng thật tự đặt `Motion.slowdown.value = 1.0` trong setUp của nó).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'support/test_env.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  resetGlobals();
  setUp(resetGlobals);
  tearDown(resetGlobals);
  await testMain();
}
