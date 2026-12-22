// Filmstrip chuyển cảnh: dựng từng khung ĐỀU THEO THỜI GIAN (mỗi bước 15% thời
// lượng, 8 khung, từ 0% tới 105%) rồi ghép ngang thành một ảnh PNG để xem bằng
// mắt: rèm menu <-> bản đồ, bảng cài đặt trượt vào/ra, thoát màn chơi, màn
// khởi động. Dùng thời lượng THẬT (Motion.slowdown = 1.0).
//
// Ảnh lưu ở docs/previews/transitions/screens_*.png (1 hàng ngang) và bản lưới
// 4x2 dễ xem ở build/transitions_grid/*.png.
@Tags(['preview'])
library;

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
import 'package:xuong_cau_flutter/ui/theme/motion.dart';
import 'package:xuong_cau_flutter/ui/theme/western_extras.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';
import 'support/test_env.dart';

const int _frames = 8;
const double _stepFraction = 0.15;

class _Rig {
  _Rig(this.game, this.key);
  final GameViewModel game;
  final GlobalKey key;
}

Future<_Rig> _boot(WidgetTester tester) async {
  tester.view.physicalSize = const Size(2712, 1220);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  WesternSplash.covering.value = true;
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
  return _Rig(game, key);
}

/// Chạy nhanh (hệ số nhỏ) để dựng trạng thái ban đầu, rồi trả về thời lượng thật.
Future<void> _settle(WidgetTester tester, {int ms = 4000}) async {
  final old = Motion.slowdown.value;
  Motion.slowdown.value = 0.01;
  for (var t = 0; t < ms; t += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  Motion.slowdown.value = old;
}

/// Giữ đúng thời gian: pump từng bước ngắn để ticker/khung hình chạy mượt.
Future<void> _advance(WidgetTester tester, int ms) async {
  var left = ms;
  while (left > 0) {
    final step = left < 33 ? left : 33;
    await tester.pump(Duration(milliseconds: step));
    left -= step;
  }
}

/// Bắt [_frames] khung cách nhau 15% của [totalMs] sau khi gọi [start].
Future<void> _filmstrip(
  WidgetTester tester,
  _Rig rig,
  String name,
  int totalMs,
  void Function() start,
) async {
  final images = <ui.Image>[];
  Future<void> grab() => tester.runAsync(() async {
    final boundary =
        rig.key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    images.add(await boundary.toImage(pixelRatio: 0.45));
  });

  start();
  await tester.pump(const Duration(milliseconds: 1));
  await grab();
  final stepMs = (totalMs * _stepFraction).round();
  for (var i = 1; i < _frames; i++) {
    await _advance(tester, stepMs);
    await grab();
  }

  await tester.runAsync(() async {
    final w = images.first.width;
    final h = images.first.height;
    const bar = 8;
    Future<void> save(String path, int cols) async {
      final rows = (_frames / cols).ceil();
      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      canvas.drawRect(
        ui.Rect.fromLTWH(
          0,
          0,
          (w * cols).toDouble(),
          ((h + bar) * rows).toDouble(),
        ),
        ui.Paint()..color = const Color(0xFF000000),
      );
      for (var i = 0; i < images.length; i++) {
        final x = (i % cols) * w.toDouble();
        final y = (i ~/ cols) * (h + bar).toDouble();
        canvas.drawImage(images[i], ui.Offset(x, y), ui.Paint());
        // Thanh thời gian dưới mỗi khung: phần đã chạy của tổng 105%.
        final frac = i * _stepFraction;
        canvas.drawRect(
          ui.Rect.fromLTWH(x, y + h, w * (frac / 1.05), bar.toDouble()),
          ui.Paint()..color = const Color(0xFFF0BD6E),
        );
        canvas.drawRect(
          ui.Rect.fromLTWH(x + w - 2, y, 2, h.toDouble()),
          ui.Paint()..color = const Color(0xFF000000),
        );
      }
      final sheet = await rec.endRecording().toImage(
        w * cols,
        (h + bar) * rows,
      );
      final data = await sheet.toByteData(format: ui.ImageByteFormat.png);
      File(path)
        ..createSync(recursive: true)
        ..writeAsBytesSync(data!.buffer.asUint8List());
      sheet.dispose();
    }

    await save(previewPath('screens_$name.png', 'transitions'), _frames);
    await save(previewPath('screens_grid_$name.png', 'transitions'), 4);
    for (final i in images) {
      i.dispose();
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const timeout = Timeout(Duration(minutes: 5));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    for (final name in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
    Motion.slowdown.value = 1.0; // thời lượng thật
  });
  tearDown(() => Motion.slowdown.value = 0.01);

  final curtainMs = (Motion.curtainIn + Motion.curtainHold + Motion.curtainOut)
      .inMilliseconds;

  testWidgets('menu -> bản đồ (rèm nhung)', (tester) async {
    final rig = await _boot(tester);
    await _settle(tester);
    await _filmstrip(
      tester,
      rig,
      'menu_to_map',
      curtainMs,
      () => rig.game.goTo(AppScreen.map),
    );
    await _settle(tester, ms: 2000);
    expect(rig.game.screen, AppScreen.map);
    await tester.pumpWidget(const SizedBox());
  }, timeout: timeout);

  testWidgets('bản đồ -> menu (rèm nhung)', (tester) async {
    final rig = await _boot(tester);
    await _settle(tester);
    rig.game.goTo(AppScreen.map);
    await _settle(tester, ms: 3000);
    await _filmstrip(
      tester,
      rig,
      'map_to_menu',
      curtainMs,
      () => rig.game.goTo(AppScreen.menu),
    );
    await _settle(tester, ms: 2000);
    expect(rig.game.screen, AppScreen.menu);
    await tester.pumpWidget(const SizedBox());
  }, timeout: timeout);

  testWidgets('menu -> cài đặt (bảng trượt vào)', (tester) async {
    final rig = await _boot(tester);
    await _settle(tester);
    await _filmstrip(
      tester,
      rig,
      'menu_to_settings',
      Motion.panel.inMilliseconds,
      () => rig.game.panel = AppPanel.settings,
    );
    await _settle(tester, ms: 1000);
    await tester.pumpWidget(const SizedBox());
  }, timeout: timeout);

  testWidgets('cài đặt -> đóng (bảng trượt ra)', (tester) async {
    final rig = await _boot(tester);
    await _settle(tester);
    rig.game.panel = AppPanel.settings;
    await _settle(tester, ms: 2000);
    await _filmstrip(
      tester,
      rig,
      'settings_close',
      Motion.panelOut.inMilliseconds,
      () => rig.game.panel = null,
    );
    await _settle(tester, ms: 1000);
    await tester.pumpWidget(const SizedBox());
  }, timeout: timeout);

  testWidgets('màn chơi -> menu (thoát màn bằng rèm)', (tester) async {
    final rig = await _boot(tester);
    await _settle(tester);
    rig.game.play(Levels.all.first);
    await _settle(tester, ms: 12000);
    expect(rig.game.screen, AppScreen.play);
    await _filmstrip(
      tester,
      rig,
      'play_to_menu',
      curtainMs,
      () => rig.game.goTo(AppScreen.menu),
    );
    await _settle(tester, ms: 2000);
    expect(rig.game.screen, AppScreen.menu);
    await tester.pumpWidget(const SizedBox());
  }, timeout: timeout);

  testWidgets('màn khởi động (hiện, mờ dần, menu hiện lần lượt)', (
    tester,
  ) async {
    final rig = await _boot(tester); // bắt từ lúc mở app, không _settle
    final splashMs =
        (Motion.splashMin + Motion.splashFade).inMilliseconds + 1000;
    await _filmstrip(tester, rig, 'splash', splashMs, () {});
    await tester.pumpWidget(const SizedBox());
  }, timeout: timeout);
}
