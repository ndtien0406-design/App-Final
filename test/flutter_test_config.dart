// Cấu hình chung cho mọi test: việc nặng chạy nền (isolate) được tắt để kết
// quả đồng bộ, xác định và không bị lệ thuộc đồng hồ giả của widget test.
// Test nào cần kiểm đường chạy nền thì tự bật lại (xem analysis_background_test).
//
// Lưu trữ: test đơn vị dùng backend BỘ NHỚ (không cần SQLite). Dữ liệu đặt qua
// `SharedPreferences.setMockInitialValues` vẫn vào được Store nhờ đường
// migration từ dữ liệu cũ. Test cần SQLite thật: test/sqlite_store_test.dart.
import 'dart:async';

import 'package:xuong_cau_flutter/data/db/memory_backend.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/ui/view_models/analysis_job.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  BackgroundRunner.enabled = false;
  Store.defaultBackend = () async => MemoryStoreBackend();
  await testMain();
}
