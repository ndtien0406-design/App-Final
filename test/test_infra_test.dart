// Bảo vệ hạ tầng test: resetGlobals thật sự đưa trạng thái tĩnh về mặc định, và
// ảnh preview mặc định KHÔNG ghi vào docs/previews.
@Tags(['fast'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/scene/glb_loader.dart';
import 'package:xuong_cau_flutter/scene/quality.dart';
import 'package:xuong_cau_flutter/ui/theme/decor_cache.dart';
import 'package:xuong_cau_flutter/ui/theme/motion.dart';
import 'package:xuong_cau_flutter/ui/view_models/analysis_job.dart';

import 'support/test_env.dart';

void main() {
  test('resetGlobals đưa mọi trạng thái tĩnh về mặc định của bộ test', () {
    Motion.slowdown.value = 2.5;
    BackgroundRunner.enabled = true;
    GlbVehicleCache.enabled = true;
    DecorCache.enabled = false;
    SceneQualitySettings.set(SceneQuality.veryLow);
    DayTimeSettings.current.value = DayTime.night;
    SceneQualitySettings.adaptive.value = true;

    resetGlobals();

    expect(Motion.slowdown.value, kTestSlowdown);
    expect(BackgroundRunner.enabled, isFalse);
    expect(GlbVehicleCache.enabled, isFalse);
    expect(DecorCache.enabled, isTrue);
    expect(SceneQualitySettings.current.value, kTestQuality);
    expect(SceneQualitySettings.isAuto, isTrue);
    expect(SceneQualitySettings.adaptive.value, isFalse);
    expect(DayTimeSettings.current.value, DayTime.afternoon);
    expect(Store.current, isNull);
  });

  test('mỗi test bắt đầu sạch (setUp toàn cục chạy trước test)', () {
    // Test trước đã đổi các giá trị trên rồi resetGlobals; flutter_test_config
    // phải đưa chúng về mặc định trước test này dù test trước có để bẩn.
    expect(Motion.slowdown.value, kTestSlowdown);
    expect(DayTimeSettings.current.value, DayTime.afternoon);
  });

  test('preview mặc định ghi vào build/previews, không phải docs/previews', () {
    final env = Platform.environment;
    if (env['XC_PREVIEW_DIR'] != null || env['XC_UPDATE_DOCS'] == '1') {
      return; // người chạy chủ động đổi nơi ghi
    }
    expect(previewDir().path.replaceAll('\\', '/'), 'build/previews');
    expect(
      previewDir('spec').path.replaceAll('\\', '/'),
      'build/previews/spec',
    );
  });
}
