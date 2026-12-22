@Tags(['fast'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/scene/device_profile.dart';
import 'package:xuong_cau_flutter/scene/frame_governor.dart';
import 'package:xuong_cau_flutter/scene/quality.dart';

void main() {
  group('DeviceProfile.recommend', () {
    test('weak 2-core 2 GB phone -> Rất thấp', () {
      const p = DeviceProfile(cores: 2, ramMb: 1900, sdk: 27, lowRamFlag: true);
      expect(p.recommend(), SceneQuality.veryLow);
    });
    test('4-core 3 GB -> Rất thấp', () {
      const p = DeviceProfile(cores: 4, ramMb: 3000, sdk: 28);
      expect(p.recommend(), SceneQuality.veryLow);
    });
    test('old 8-core 4 GB -> Thấp', () {
      const p = DeviceProfile(cores: 8, ramMb: 3900, sdk: 28);
      expect(p.recommend(), SceneQuality.low);
    });
    test('mid-range 6 GB Android 11 -> Thấp', () {
      const p = DeviceProfile(cores: 8, ramMb: 5500, sdk: 30);
      expect(p.recommend(), SceneQuality.low);
    });
    test('8 GB 8-core Android 14 -> Vừa', () {
      const p = DeviceProfile(cores: 8, ramMb: 7400, sdk: 34);
      expect(p.recommend(), SceneQuality.medium);
    });
    test('the test phone: 12 GB Snapdragon 7s Gen 2 (SM7435) -> Vừa', () {
      const p = DeviceProfile(cores: 8, ramMb: 11280, sdk: 34, soc: 'SM7435');
      expect(p.recommend(), SceneQuality.medium);
    });
    test('12 GB flagship (SM8650) at 120 Hz -> Cao', () {
      const p = DeviceProfile(
        cores: 8,
        ramMb: 11800,
        sdk: 34,
        refreshHz: 120,
        maxRefreshHz: 120,
        soc: 'SM8650',
      );
      expect(p.recommend(), SceneQuality.high);
    });
    test('fast-chip detection', () {
      for (final s in ['SM8250', 'SM8450', 'SM8650', 'SM8750', 'MT6985', 'Tensor G3']) {
        expect(DeviceProfile.isFastSoc(s), isTrue, reason: s);
      }
      for (final s in ['SM7435', 'SM6375', 'MT6769', 'MT6893', 'MT6877', 'SM6115', '', 'exynos850']) {
        expect(DeviceProfile.isFastSoc(s), isFalse, reason: s);
      }
    });
    test('flagship chip but 4 GB RAM -> not Cao', () {
      const p = DeviceProfile(cores: 8, ramMb: 3900, sdk: 33, soc: 'SM8550');
      expect(p.recommend(), isNot(SceneQuality.high));
    });
    test('refresh rate and resolution do not change the level', () {
      const a = DeviceProfile(cores: 8, ramMb: 7400, sdk: 34);
      const b = DeviceProfile(
        cores: 8,
        ramMb: 7400,
        sdk: 34,
        refreshHz: 144,
        longEdgePx: 3200,
        shortEdgePx: 1440,
      );
      expect(b.recommend(), a.recommend());
    });
  });

  group('SceneQualitySettings', () {
    test('automatic until the player picks; manual stays', () {
      SceneQualitySettings.init(
        null,
        profile: const DeviceProfile(cores: 8, ramMb: 7400, sdk: 34),
      );
      expect(SceneQualitySettings.isAuto, isTrue);
      expect(SceneQualitySettings.current.value, SceneQuality.medium);
      SceneQualitySettings.adapt(SceneQuality.low);
      expect(SceneQualitySettings.isAuto, isTrue);
      SceneQualitySettings.set(SceneQuality.high);
      expect(SceneQualitySettings.isAuto, isFalse);
      SceneQualitySettings.resetToAuto();
      expect(SceneQualitySettings.current.value, SceneQuality.medium);
    });
    test('at rest the picture is at least as sharp as while busy', () {
      for (final q in SceneQuality.values) {
        expect(q.idleRenderScale >= q.renderScale, isTrue, reason: q.name);
      }
      expect(SceneQuality.medium.idleRenderScale, greaterThanOrEqualTo(1.0));
      expect(SceneQuality.medium.idleMsaa, isTrue);
    });
    test('the governor is off by default (it softens the picture)', () {
      SceneQualitySettings.init(null);
      expect(SceneQualitySettings.adaptive.value, isFalse);
    });
    test('levels get lighter from Cao to Rất thấp', () {
      final q = SceneQuality.values;
      for (var i = 1; i < q.length; i++) {
        expect(q[i].renderScale >= q[i - 1].renderScale, isTrue);
        expect(q[i].sceneFps >= q[i - 1].sceneFps, isTrue);
        expect(q[i].runFps >= q[i - 1].runFps, isTrue);
      }
    });
  });

  group('GovernorCore', () {
    GovernorMove feed(
      GovernorCore g,
      int seconds,
      double workMs, {
      required int startMs,
      int level = 2,
      int ceil = 3,
      bool auto = true,
      double fps = 48,
    }) {
      var last = GovernorMove.none;
      for (var t = startMs; t < startMs + seconds * 1000; t += 33) {
        final m = g.onFrame(
          workMs: workMs,
          targetFps: fps,
          nowMs: t,
          level: level,
          ceilLevel: ceil,
          automatic: auto,
        );
        if (m != GovernorMove.none) last = m;
      }
      return last;
    }

    test('sustained jank steps down', () {
      final g = GovernorCore();
      expect(feed(g, 4, 70, startMs: 0), GovernorMove.down);
    });
    test('a short hiccup does not', () {
      final g = GovernorCore();
      feed(g, 2, 16, startMs: 0);
      expect(feed(g, 1, 90, startMs: 2000), GovernorMove.none);
      expect(feed(g, 4, 16, startMs: 3000), GovernorMove.none);
    });
    test('calm for 10 s steps up when below the ceiling', () {
      final g = GovernorCore();
      expect(feed(g, 14, 8, startMs: 100000, level: 1, ceil: 2), GovernorMove.up);
    });
    test('never steps up past the ceiling', () {
      final g = GovernorCore();
      expect(feed(g, 20, 8, startMs: 100000, level: 2, ceil: 2), GovernorMove.none);
    });
    test('failed step up backs off (no flapping)', () {
      final g = GovernorCore();
      var now = 100000;
      expect(feed(g, 14, 8, startMs: now, level: 1, ceil: 2), GovernorMove.up);
      now += 14000;
      expect(feed(g, 4, 80, startMs: now, level: 2, ceil: 2), GovernorMove.down);
      now += 4000;
      // Calm again, but the wait is now doubled: nothing within 40 s.
      expect(feed(g, 40, 8, startMs: now, level: 1, ceil: 2), GovernorMove.none);
    });
    test('manual level is only ever suggested', () {
      final g = GovernorCore();
      expect(
        feed(g, 12, 80, startMs: 0, auto: false),
        GovernorMove.suggest,
      );
    });
    test('never below Rất thấp', () {
      final g = GovernorCore();
      expect(feed(g, 6, 90, startMs: 0, level: 0), GovernorMove.none);
    });
  });
}
