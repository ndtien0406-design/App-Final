// Ngân sách dựng lại của HUD khi xe chạy thử (docs/performance-ui.md): trước tối ưu ~113 Element/khung, nay phải dưới 25.
//
// Chạy:  $env:UI_LABEL='before'; flutter test test/ui_perf_test.dart
// Kết quả: build/ui_perf/<UI_LABEL>/metrics.json + ảnh PNG 2712x1220 của từng
// màn (menu, bản đồ, cài đặt, sổ thành tích, màn chơi, đang chạy, bảng kết quả).
// So ảnh trước/sau bằng test/ui_perf_compare_test.dart.
//
// Hai nhóm số đo:
//  1. Cửa sổ ổn định (120 khung x 16 ms, không chạm): số lần Element dựng lại
//     (debugOnRebuildDirtyWidget) và số lần RenderObject được vẽ lại
//     (debugOnProfilePaint) — phản ánh việc UI làm mỗi khung khi đứng yên.
//  2. Vi đo painter: thời gian ghi lệnh vẽ (Picture) cho các painter chính.
//     Chạy JIT/debug nên số tuyệt đối cao hơn máy thật; dùng để so tương đối.
@Tags(['slow'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/main.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

final Map<String, Object?> _metrics = {};

String _progress(int stars, {int? low}) => jsonEncode({
  'done': true,
  'stars': stars,
  if (low != null) 'low': low,
  'beams': [],
});

Map<String, Object> _rich() {
  final now = DateTime(2026, 12, 20).millisecondsSinceEpoch;
  return {
    'p2_1': _progress(3, low: 940),
    'p2_2': _progress(3, low: 1310),
    'p2_3': _progress(2, low: 1750),
    'p2_4': _progress(3, low: 1490),
    'p2_5': _progress(1, low: 2210),
    'p2_6': _progress(2, low: 1980),
    'last_level': 7,
    'stat_bridges': 31,
    'stat_beams': 612,
    'stat_spent': 48250,
    'stat_play': 5400,
    'stat_runs': 44,
    'stat_fails': 13,
    'ach_unlocked': jsonEncode({
      'first_bridge': now,
      'thrifty': now + 1,
      'fragile': now + 2,
      'no_steel': now + 3,
      'stars_third': now + 4,
      'levels_half': now + 5,
    }),
    'ach_unseen': ['fragile'],
    'rank_seen': 2,
  };
}

Future<void> _loadFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final (family, file) in [
      ('RokkittSlab', 'rokkitt_900.ttf'),
      ('RokkittBody', 'rokkitt_750.ttf'),
    ]) {
      final loader = FontLoader(family);
      loader.addFont(
        File('assets/fonts/$file').readAsBytes().then(
          (b) => ByteData.view(Uint8List.fromList(b).buffer),
        ),
      );
      await loader.load();
    }
  });
}

void _mockAudio() {
  for (final name in ['xyz.luan/audioplayers', 'xyz.luan/audioplayers.global']) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
  }
}

Future<void> _pumpFor(WidgetTester tester, int ms, {int step = 50}) async {
  await tester.pump();
  for (var t = 0; t < ms; t += step) {
    await tester.pump(Duration(milliseconds: step));
  }
}

class _Rig {
  _Rig(this.game, this.key);
  final GameViewModel game;
  final GlobalKey key;
}

Future<_Rig> _boot(WidgetTester tester) async {
  _mockAudio();
  SharedPreferences.setMockInitialValues(_rich());
  tester.view.physicalSize = const Size(2712, 1220);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = await Store.open();
  final sfx = SfxService()..muted = true;
  final game = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
  addTearDown(game.dispose);
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: XuongCauApp(game: game),
    ),
  );
  await _pumpFor(tester, 900);
  while (tester.takeException() != null) {}
  return _Rig(game, key);
}

/// Đếm dựng lại + vẽ lại trong [frames] khung 16 ms.
Future<void> _window(
  WidgetTester tester,
  String name, {
  int frames = 120,
}) async {
  final rebuilds = <String, int>{};
  final paints = <String, int>{};
  var totalRebuild = 0;
  var totalPaint = 0;
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    totalRebuild++;
    final k = element.widget.runtimeType.toString();
    rebuilds[k] = (rebuilds[k] ?? 0) + 1;
  };
  debugOnProfilePaint = (RenderObject ro) {
    totalPaint++;
    if (ro is RenderCustomPaint) {
      final k = ro.painter?.runtimeType.toString() ?? '(foreground)';
      paints[k] = (paints[k] ?? 0) + 1;
    }
  };
  final sw = Stopwatch()..start();
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  sw.stop();
  debugOnRebuildDirtyWidget = null;
  debugOnProfilePaint = null;
  while (tester.takeException() != null) {}
  List<MapEntry<String, int>> top(Map<String, int> m) =>
      (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .take(8)
          .toList();
  _metrics[name] = {
    'frames': frames,
    'rebuilds': totalRebuild,
    'rebuildsPerFrame': double.parse((totalRebuild / frames).toStringAsFixed(2)),
    'paintedRenderObjects': totalPaint,
    'customPaintPaints': paints.values.fold<int>(0, (a, b) => a + b),
    'topRebuilt': {for (final e in top(rebuilds)) e.key: e.value},
    'topPainters': {for (final e in top(paints)) e.key: e.value},
    'pumpMs': sw.elapsedMilliseconds,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(_mockAudio);
  

  testWidgets('HUD chạy thử: dưới 25 Element dựng lại mỗi khung', (tester) async {
    await _loadFonts(tester);
    final rig = await _boot(tester);
    final g = rig.game;
    g.play(Levels.all.firstWhere((l) => l.id == 1), showIntro: false);
    await _pumpFor(tester, 1800);
    await tester.tapAt(const Offset(700, 330));
    await _pumpFor(tester, 600);
    g.tutorial.skip();
    g.loadPreset(g.level.presetEvidence!.successful, 'mẫu');
    await _pumpFor(tester, 500);
    g.runTest();
    await _pumpFor(tester, 2400, step: 100);
    expect(g.sim, isNotNull);
    await _window(tester, 'budget_running', frames: 90);
    final m = _metrics['budget_running']! as Map<String, Object?>;
    expect(m['rebuildsPerFrame'] as double, lessThan(25.0), reason: '${m['topRebuilt']}');
    expect(m['paintedRenderObjects'] as int, lessThan(90 * 120), reason: '${m['topPainters']}');
  });
}
