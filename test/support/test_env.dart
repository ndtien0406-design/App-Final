// Hạ tầng test dùng chung: đặt lại MỌI trạng thái tĩnh của app và chỉ ra nơi
// ghi ảnh preview. Xem docs/testing.md.
//
// Mỗi file test chạy trong một isolate riêng nên trạng thái tĩnh không rò sang
// file khác, nhưng vẫn rò giữa các test TRONG CÙNG một file (ví dụ test trước
// đặt `Motion.slowdown = 1.0` rồi quên trả lại). `test/flutter_test_config.dart`
// gọi [resetGlobals] trước VÀ sau mỗi test nên test chỉ cần đặt cái nó cần.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/data/db/memory_backend.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/scene/glb_loader.dart';
import 'package:xuong_cau_flutter/scene/quality.dart';
import 'package:xuong_cau_flutter/ui/theme/decor_cache.dart';
import 'package:xuong_cau_flutter/ui/theme/motion.dart';
import 'package:xuong_cau_flutter/ui/theme/western_extras.dart';
import 'package:xuong_cau_flutter/ui/view_models/analysis_job.dart';
import 'package:xuong_cau_flutter/ui/views/build_overlay.dart';
import 'package:xuong_cau_flutter/ui/views/level_wipe.dart';

/// Hệ số `Motion.slowdown` mặc định của mọi test (nhanh 100 lần). Test cần
/// thời lượng thật gọi `Motion.slowdown.value = 1.0` trong `setUp` của nó.
const double kTestSlowdown = 0.01;

/// Mức đồ hoạ mặc định của test.
final SceneQuality kTestQuality =
    SceneQuality.parse(Platform.environment['XC_TEST_QUALITY']) ??
    SceneQuality.medium;

/// Đưa mọi trạng thái tĩnh (singleton, ValueNotifier, bộ nhớ đệm, cờ bật/tắt)
/// về giá trị khởi đầu cố định của bộ test. Gọi lại bao nhiêu lần cũng được.
void resetGlobals() {
  BackgroundRunner.enabled = false;
  Motion.slowdown.value = kTestSlowdown;
  Store.defaultBackend = () async => MemoryStoreBackend();
  Store.current = null;
  SharedPreferences.setMockInitialValues(<String, Object>{});

  SceneQualitySettings.current.value = kTestQuality;
  SceneQualitySettings.isAuto = true;
  SceneQualitySettings.ceiling = SceneQuality.high;
  SceneQualitySettings.adaptive.value = false;
  SceneQualitySettings.suggestion.value = null;
  // Giờ trong ngày CỐ ĐỊNH. Chế độ tự động đổi ánh sáng theo đồng hồ thật của
  // cảnh 3D, nên ảnh chụp cùng một cảnh khác nhau tuỳ máy chạy nhanh hay chậm.
  DayTimeSettings.current.value = DayTime.afternoon;

  // Thời tiết của app đứng yên (chu kỳ ngẫu nhiên không hạt giống đổi mưa/bão giữa chừng).

  GlbVehicleCache.enabled = false;
  DecorCache.enabled = true;
  DecorCache.clear();
  DecorDetail.debugOverride = null;
  DecorCache.debugDpr = null;

  WesternSplash.covering.value = true;
  LevelWipe.revealed.value = true;

  // Chạm đúp trên màn xây tính theo đồng hồ GIẢ của widget test (thời gian chỉ
  // trôi khi test `pump`), không theo đồng hồ thật: vẽ phần mềm chậm hay máy
  // bận không làm hai cú chạm cách 90 ms "giả" thành cách 400 ms.
  BuildOverlay.debugClock = () =>
      TestWidgetsFlutterBinding.instance.clock.now().difference(
        DateTime.utc(2015),
      );
}

/// Thư mục ghi ảnh preview của test.
///
/// Mặc định `build/previews` (không bị theo dõi, không gây nhiễu). Muốn cập nhật
/// ảnh minh chứng trong `docs/previews` thì đặt biến môi trường
/// `XC_UPDATE_DOCS=1` (script `tool/check.ps1 -Preview -UpdateDocs` làm việc
/// này). `XC_PREVIEW_DIR` ghi đè cả hai.
Directory previewDir([String sub = '']) {
  final env = Platform.environment;
  final base =
      env['XC_PREVIEW_DIR'] ??
      (env['XC_UPDATE_DOCS'] == '1' ? 'docs/previews' : 'build/previews');
  final dir = Directory(sub.isEmpty ? base : '$base/$sub');
  dir.createSync(recursive: true);
  return dir;
}

/// Đường dẫn tệp ảnh trong [previewDir] (tạo sẵn thư mục cha).
String previewPath(String name, [String sub = '']) =>
    '${previewDir(sub).path}/$name';

/// Bơm [frames] khung, mỗi khung [step] — thay cho `pumpAndSettle` (có thể
/// treo vô hạn khi có hoạt cảnh lặp, và số khung phụ thuộc máy).
Future<void> pumpFrames(
  WidgetTester tester, {
  int frames = 10,
  Duration step = const Duration(milliseconds: 16),
}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(step);
  }
}

/// Bơm tới khi [finder] có widget, tối đa [maxFrames] khung. Số khung tối đa
/// là hằng nên không treo; hết hạn thì ném lỗi rõ ràng.
Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxFrames = 120,
  Duration step = const Duration(milliseconds: 16),
}) async {
  for (var i = 0; i < maxFrames; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(step);
  }
  fail('Không thấy $finder sau $maxFrames khung');
}
