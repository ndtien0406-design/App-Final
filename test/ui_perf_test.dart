// Đo chi phí dựng/vẽ của giao diện (docs/performance-ui.md).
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
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/main.dart';
import 'package:xuong_cau_flutter/scene/quality.dart';
import 'package:xuong_cau_flutter/ui/theme/western_theme.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

final String _label = Platform.environment['UI_LABEL'] ?? 'current';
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
  // UI_QUALITY=low|medium|high ép mức chất lượng (mặc định Vừa).
  final q = SceneQuality.parse(Platform.environment['UI_QUALITY']);
  SceneQualitySettings.set(q ?? SceneQuality.medium);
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

Future<void> _shot(WidgetTester tester, _Rig rig, String name) async {
  await tester.runAsync(() async {
    final boundary =
        rig.key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('build/ui_perf/$_label')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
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

void _save() {
  final dir = Directory('build/ui_perf/$_label')..createSync(recursive: true);
  final file = File('${dir.path}/metrics.json');
  final old = file.existsSync()
      ? jsonDecode(file.readAsStringSync()) as Map<String, Object?>
      : <String, Object?>{};
  old.addAll(_metrics);
  file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(old));
}

double _timePaint(CustomPainter p, Size size, {int iterations = 200}) {
  // khởi động JIT
  for (var i = 0; i < 20; i++) {
    final r = ui.PictureRecorder();
    p.paint(ui.Canvas(r), size);
    r.endRecording().dispose();
  }
  final sw = Stopwatch()..start();
  for (var i = 0; i < iterations; i++) {
    final r = ui.PictureRecorder();
    p.paint(ui.Canvas(r), size);
    r.endRecording().dispose();
  }
  sw.stop();
  return sw.elapsedMicroseconds / iterations;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(_mockAudio);
  tearDownAll(_save);

  test('vi đo painter: thời gian ghi lệnh vẽ (micro giây / lần)', () {
    final cases = <String, (CustomPainter, Size)>{
      'PlankPainter 220x64': (const PlankPainter(), const Size(220, 64)),
      'PlankPainter 360x120': (const PlankPainter(seed: 4), const Size(360, 120)),
      'ParchmentPainter 420x300': (const ParchmentPainter(), const Size(420, 300)),
      'ParchmentPainter 800x360': (
        const ParchmentPainter(seed: 7),
        const Size(800, 360),
      ),
      'DesertDuskPainter 904x407': (
        const DesertDuskPainter(),
        const Size(904, 407),
      ),
      'DesertBannerPainter 360x120': (
        const DesertBannerPainter(),
        const Size(360, 120),
      ),
      'SkinPainter(wood) 120x48': (
        SkinPainter(kind: SkinKind.values.first, glow: 0),
        const Size(120, 48),
      ),
      'SaloonDoorPainter 452x407': (
        const SaloonDoorPainter(left: true),
        const Size(452, 407),
      ),
      'CurtainPainter 904x407': (
        const CurtainPainter(extent: 0.5),
        const Size(904, 407),
      ),
    };
    final out = <String, double>{};
    cases.forEach((name, c) {
      out[name] = double.parse(_timePaint(c.$1, c.$2).toStringAsFixed(1));
    });
    _metrics['painterMicroseconds'] = out;
    // ignore: avoid_print
    out.forEach((k, v) => print('PAINT $k: $v us'));
  });

  testWidgets('menu chính: đứng yên', (tester) async {
    await _loadFonts(tester);
    final rig = await _boot(tester);
    await _window(tester, 'menu_idle');
    await _shot(tester, rig, 'menu');
  });

  testWidgets('bản đồ, cài đặt, sổ thành tích', (tester) async {
    await _loadFonts(tester);
    final rig = await _boot(tester);
    final g = rig.game;
    g.goTo(AppScreen.map);
    await _pumpFor(tester, 1500);
    await _window(tester, 'map_idle');
    await _shot(tester, rig, 'map');
    g.goTo(AppScreen.menu);
    await _pumpFor(tester, 1200);
    g.panel = AppPanel.settings;
    await _pumpFor(tester, 700);
    await _window(tester, 'settings_idle');
    await _shot(tester, rig, 'settings');
    g.panel = null;
    await _pumpFor(tester, 500);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is SquareButton && w.label == 'Hồ sơ',
      ),
    );
    await _pumpFor(tester, 800);
    await tester.tap(find.text('Thành tích'));
    await _pumpFor(tester, 600);
    await _window(tester, 'ledger_idle');
    await _shot(tester, rig, 'ledger');
  });

  testWidgets('màn chơi, đang chạy thử, bảng kết quả', (tester) async {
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
    await _window(tester, 'play_idle');
    await _shot(tester, rig, 'play');
    g.runTest();
    await _pumpFor(tester, 1600, step: 100);
    await _window(tester, 'play_running');
    await _shot(tester, rig, 'running');
    for (var i = 0; i < 500 && g.outcome == null; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    await _pumpFor(tester, 2600);
    await _window(tester, 'result_idle');
    await _shot(tester, rig, 'result');
  });
}
