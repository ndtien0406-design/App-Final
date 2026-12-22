// Tự chơi lần lượt các màn bằng lời giải preset và ghi thời gian khung hình.
//
// Chạy trên máy thật (xem tool/README.md):
//   flutter test integration_test/play_through_test.dart -d <device id>
// Kết quả: dòng `PERF_JSON {...}` trong log, file play_through_perf.json
// trong thư mục tạm của app và binding.reportData.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/main.dart';
import 'package:xuong_cau_flutter/scene/glb_loader.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

/// Thu FrameTiming của engine (không cần VM service nên chạy được bằng
/// cả `flutter test` lẫn `flutter drive`).
class _FrameStats {
  final build = <double>[];
  final raster = <double>[];
  final total = <double>[];

  void add(List<FrameTiming> timings) {
    for (final t in timings) {
      build.add(t.buildDuration.inMicroseconds / 1000);
      raster.add(t.rasterDuration.inMicroseconds / 1000);
      total.add(t.totalSpan.inMicroseconds / 1000);
    }
  }

  static double _avg(List<double> v) =>
      v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
  static double _pct(List<double> v, double p) {
    if (v.isEmpty) return 0;
    final s = [...v]..sort();
    return s[((s.length - 1) * p).round()];
  }

  static double _r(double x) => (x * 100).round() / 100;

  Map<String, Object?> summary() => {
    'frames': total.length,
    'avg_build_ms': _r(_avg(build)),
    'avg_raster_ms': _r(_avg(raster)),
    'avg_total_ms': _r(_avg(total)),
    'p90_total_ms': _r(_pct(total, 0.9)),
    'p99_total_ms': _r(_pct(total, 0.99)),
    'worst_total_ms': _r(_pct(total, 1)),
    'over_16ms': total.where((x) => x > 16.7).length,
    'over_33ms': total.where((x) => x > 33.4).length,
  };
}

/// Bơm khung hình theo thời gian thực (chế độ fullyLive) trong [ms].
Future<void> _pumpFor(WidgetTester tester, int ms, {int stepMs = 16}) async {
  for (var t = 0; t < ms; t += stepMs) {
    await tester.pump(Duration(milliseconds: stepMs));
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('chơi hết các màn bằng preset, ghi thời gian khung hình', (
    tester,
  ) async {
    await GlbVehicleCache.preloadAll();
    final store = await Store.open();
    final sfx = SfxService();
    final music = MusicService(sfx);
    final game = GameViewModel(store: store, sfx: sfx, music: music);

    await tester.pumpWidget(XuongCauApp(game: game));
    await _pumpFor(tester, 700);

    final report = <String, Object?>{
      'timestamp': DateTime.now().toIso8601String(),
      'levels': <Map<String, Object?>>[],
    };
    final rows = report['levels']! as List<Map<String, Object?>>;

    for (final level in Levels.all) {
      game.goTo(AppScreen.menu);
      await _pumpFor(tester, 300);
      game.play(level, showIntro: false);
      await _pumpFor(tester, 1200); // cổng chuyển màn + dựng cảnh 3D
      expect(game.level.id, level.id, reason: 'không mở được ${level.name}');

      game.loadPreset(level.presetEvidence!.successful, 'Preset tự động');
      await _pumpFor(tester, 300);

      final wall = Stopwatch()..start();
      final stats = _FrameStats();
      void onTimings(List<FrameTiming> t) => stats.add(t);
      SchedulerBinding.instance.addTimingsCallback(onTimings);
      game.runTest();
      // Tối đa ~60 giây thời gian thực cho một lượt chạy.
      for (var i = 0; i < 3750 && game.outcome == null; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await _pumpFor(tester, 500);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      SchedulerBinding.instance.removeTimingsCallback(onTimings);
      wall.stop();

      final passed = game.outcome?.passed ?? false;
      final summary = stats.summary();
      rows.add({
        'level': level.id,
        'name': level.name,
        'passed': passed,
        'stars': game.outcome?.stars,
        'wallMs': wall.elapsedMilliseconds,
        'frames': summary,
      });
      expect(game.outcome, isNotNull, reason: '${level.name}: chưa có kết quả');
      expect(passed, isTrue, reason: '${level.name}: preset không thắng');
    }

    // Chiến dịch hiện có 12 màn (36 sao tối đa): preset phải thắng cả 12.
    expect(rows.length, Levels.all.length);
    expect(rows.every((r) => (r['stars'] as int? ?? 0) >= 1), isTrue);

    final json = const JsonEncoder.withIndent('  ').convert(report);
    // ignore: avoid_print
    print('PERF_JSON ${jsonEncode(report)}');
    try {
      File('${Directory.systemTemp.path}/play_through_perf.json')
          .writeAsStringSync(json);
    } on FileSystemException {
      // Bỏ qua: vẫn còn log và reportData.
    }
    binding.reportData ??= <String, dynamic>{};
    binding.reportData!['play_through'] = report;

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    game.dispose();
  });
}
