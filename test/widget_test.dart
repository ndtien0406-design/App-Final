@Tags(['widget'])
library;

import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/main.dart';
import 'package:xuong_cau_flutter/scene/glb_loader.dart';
import 'package:xuong_cau_flutter/scene/quarry_scene.dart';
import 'package:xuong_cau_flutter/scene/quality.dart';
import 'package:xuong_cau_flutter/scene/weather.dart';
import 'package:xuong_cau_flutter/ui/theme/western_theme.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

void _mockAudioChannels() {
  const channels = [
    MethodChannel('xyz.luan/audioplayers'),
    MethodChannel('xyz.luan/audioplayers.global'),
  ];
  for (final ch in channels) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ch, (call) async => null);
  }
}

Finder _squareBtn(String label) =>
    find.byWidgetPredicate((w) => w is SquareButton && w.label == label);

Finder _chipIcon(String label) =>
    find.byWidgetPredicate((w) => w is WesternChip && w.iconLabel == label);

Future<void> _pumpFor(
  WidgetTester tester,
  int totalMs, {
  int stepMs = 50,
}) async {
  await tester.pump();
  for (var elapsed = 0; elapsed < totalMs; elapsed += stepMs) {
    await tester.pump(Duration(milliseconds: stepMs));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _mockAudioChannels();
  });

  testWidgets('Chơi tiếp mở bản nháp ngay từ menu chính', (tester) async {
    tester.view.physicalSize = const Size(2712, 1220);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await Store.open();
    final level = Levels.all.first;
    final draft = level.presetEvidence!.successful;
    store.saveDesign(level.id, LevelProgress(savedBeams: draft), {});
    final sfx = SfxService();
    final game = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
    addTearDown(game.dispose);

    await tester.pumpWidget(XuongCauApp(game: game));
    await _pumpFor(tester, 700);
    expect(_squareBtn('Tiếp tục bản nháp'), findsNothing);
    expect(_squareBtn('Hồ sơ').hitTestable(), findsOneWidget);
    expect(_squareBtn('Cài đặt').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Chơi tiếp'));
    await _pumpFor(tester, 3500);
    expect(game.screen, AppScreen.play);
    expect(game.beams.map((beam) => beam.id), draft.map((beam) => beam.id));
  });

  test('all button skins shade continuously through the center', () async {
    const width = 120;
    const height = 48;
    for (final kind in SkinKind.values) {
      final recorder = ui.PictureRecorder();
      SkinPainter(
        kind: kind,
        glow: 0,
      ).paint(ui.Canvas(recorder), const Size(120, 48));
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height);
      final rgba = (await image.toByteData())!;
      for (var y = 12; y < 36; y++) {
        final pixel = (y * width + width ~/ 2) * 4;
        for (var channel = 0; channel < 3; channel++) {
          expect(
            rgba.getUint8(pixel + channel),
            lessThanOrEqualTo(rgba.getUint8(pixel + channel - width * 4) + 1),
            reason: '${kind.name} has a brighter stripe at row $y',
          );
        }
      }
      image.dispose();
      picture.dispose();
    }
  });

  testWidgets('Hồ sơ mẫu yêu cầu xác nhận trước khi nạp và xóa', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(904, 407);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await Store.open();
    final sfx = SfxService();
    final game = GameViewModel(
      store: store,
      sfx: sfx,
      music: MusicService(sfx),
    );
    addTearDown(store.close);
    addTearDown(game.dispose);
    await tester.pumpWidget(XuongCauApp(game: game));
    await _pumpFor(tester, 500);

    Future<void> openSettings() async {
      await tester.tap(_squareBtn('Cài đặt'));
      await _pumpFor(tester, 350);
    }

    Future<void> tapText(String text) async {
      final button = find.text(text);
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await _pumpFor(tester, 350);
    }

    await openSettings();
    await tapText('Nạp dữ liệu mẫu');
    expect(find.text('Nạp dữ liệu mẫu?'), findsOneWidget);
    expect(store.totalRuns, 0);
    await tapText('Hủy');
    expect(store.totalRuns, 0);
    await tapText('Nạp dữ liệu mẫu');
    await tapText('Nạp hồ sơ');
    expect(store.totalRuns, 12);
    expect(game.level.id, 6);

    await openSettings();
    expect(find.text('Đang dùng hồ sơ Cậu thợ Mẫu.'), findsOneWidget);
    await tapText('Xóa dữ liệu chơi');
    expect(find.text('Xóa dữ liệu chơi?'), findsOneWidget);
    await tapText('Hủy');
    expect(store.totalRuns, 12);
    await tapText('Xóa dữ liệu chơi');
    await tapText('Xóa tiến trình');
    expect(store.totalRuns, 0);
    expect(game.level.id, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('E2E UI + 3D scene + simulation walkthrough (Xiaomi landscape)', (
    tester,
  ) async {
    // Xiaomi 2312DRA50G landscape: 2712x1220 physical, dpr 3.0 -> 904x406.67 dp
    tester.view.physicalSize = const Size(2712, 1220);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Verify all 5 .glb 3D vehicle models parse cleanly with > 100 triangles each
    // (They are no longer loaded by default; the fleet is procedural.)
    GlbVehicleCache.enabled = true;
    await GlbVehicleCache.preloadAll();
    GlbVehicleCache.enabled = false;
    for (final vType in VehicleType.values) {
      final mesh = GlbVehicleCache.get(vType);
      expect(mesh, isNotNull, reason: 'GLB missing for $vType');
      expect(mesh!.triCount, greaterThan(100), reason: 'GLB empty for $vType');
    }

    final store = await Store.open();
    final sfx = SfxService();
    final music = MusicService(sfx);
    final game = GameViewModel(store: store, sfx: sfx, music: music);

    await tester.pumpWidget(XuongCauApp(game: game));
    await _pumpFor(tester, 700);

    // 1. MainMenuScreen
    expect(find.text('XƯỞNG CẦU'), findsOneWidget);
    expect(find.text('Chơi tiếp'), findsOneWidget);
    expect(find.text('Chọn màn'), findsOneWidget);

    final scenePaint = find.descendant(
      of: find.byType(QuarrySceneWidget),
      matching: find.byType(CustomPaint),
    );
    final beforeDrag = tester.widget<CustomPaint>(scenePaint).painter;
    await tester.dragFrom(const Offset(740, 200), const Offset(90, 32));
    await _pumpFor(tester, 100);
    expect(
      tester.widget<CustomPaint>(scenePaint).painter,
      isNot(same(beforeDrag)),
    );

    // Open & close SettingsSheet
    await tester.tap(_squareBtn('Cài đặt'));
    await _pumpFor(tester, 400);
    expect(find.text('Cài đặt'), findsOneWidget);
    expect(find.text('Nhạc nền'), findsOneWidget);
    await tester.tap(_squareBtn('Đóng'));
    await _pumpFor(tester, 400);

    // 2. LevelMapScreen: bản đồ chỉ chứa các màn chiến dịch
    await tester.tap(find.text('Chọn màn'));
    await _pumpFor(tester, 600);
    expect(find.text('Màn tự tạo'), findsNothing);
    for (var i = 1; i <= Levels.all.length; i++) {
      expect(find.text('$i'), findsOneWidget, reason: 'thiếu màn $i');
    }
    expect(find.text('0/${Levels.all.length} màn đã qua'), findsOneWidget);

    await tester.tap(find.text('1'));
    // Wait through SaloonDoor LevelWipe (800ms close + 1500ms poster + 900ms open, x Motion.slowdown)
    await _pumpFor(tester, 1200);

    // 3. IntroCard WANTED briefing -> Start building
    expect(find.text('Bắt đầu xây'), findsOneWidget);
    await tester.tap(find.text('Bắt đầu xây'));
    await _pumpFor(tester, 400);

    // Verify _BuildTray sits at the bottom of the 406.67dp tall screen
    final runBtnCenter = tester.getCenter(find.text('Chạy thử'));
    expect(runBtnCenter.dy, greaterThan(330.0));

    final evidence = game.level.presetEvidence!;
    int remaining() => game.level.budget - game.totalCost;
    expect(find.text('Còn \$${remaining()}'), findsOneWidget);

    game.loadPreset(evidence.disconnected, 'Cầu đứt đoạn');
    await _pumpFor(tester, 250);
    expect(find.text('Còn \$${remaining()}'), findsOneWidget);
    await tester.tap(find.text('Chạy thử'));
    await _pumpFor(tester, 250);
    expect(game.sim, isNull);
    expect(game.validatedRoute, isEmpty);
    expect(find.text('Mặt đường chưa nối liền hai bờ.'), findsOneWidget);

    game.loadPreset(evidence.overBudget, 'Cầu vượt ngân sách');
    await _pumpFor(tester, 250);
    expect(find.text('Vượt \$${-remaining()}'), findsOneWidget);
    await tester.tap(find.text('Chạy thử'));
    await _pumpFor(tester, 250);
    expect(game.sim, isNull);
    expect(game.validatedRoute, isEmpty);
    expect(find.text('Vượt ngân sách \$${-remaining()}.'), findsOneWidget);
    game.undo();
    await _pumpFor(tester, 250);
    expect(find.text('Còn \$${remaining()}'), findsOneWidget);

    // Open Pause -> Report with a valid bridge ready to cross.
    final preset = evidence.successful;
    game.loadPreset(preset, 'Thiết kế đạt chuẩn');
    await _pumpFor(tester, 250);
    expect(find.text('Còn \$${remaining()}'), findsOneWidget);

    await tester.tap(_chipIcon('Tạm dừng'));
    await _pumpFor(tester, 400);
    expect(find.text('Tạm dừng'), findsOneWidget);
    await tester.tap(find.text('Chế độ xây'));
    await _pumpFor(tester, 150);
    expect(find.text('Tự đan giàn gỗ'), findsNothing);
    expect(find.text('Tách khớp'), findsNothing);
    expect(find.text('Lật đối xứng'), findsNothing);
    await tester.tap(find.text('Âm thanh'));
    await _pumpFor(tester, 150);
    expect(find.text('Nhạc nền'), findsOneWidget);
    await tester.tap(find.text('Hồ sơ màn'));
    await _pumpFor(tester, 150);
    expect(find.text('Tạo màn'), findsNothing);
    expect(find.text('Xem lại hướng dẫn').hitTestable(), findsOneWidget);
    expect(find.text('Vật tư'), findsNothing);
    game.panel = null;
    await _pumpFor(tester, 350);
    await tester.tap(find.text('Bảng kê'));
    await _pumpFor(tester, 350);
    expect(find.text('Bảng kê vật tư'), findsOneWidget);
    expect(find.text('Ngân sách'), findsOneWidget);
    expect(find.text('Điểm nối'), findsOneWidget);
    game.panel = AppPanel.pause;
    await _pumpFor(tester, 350);

    await tester.tap(find.text('Báo cáo'));
    await _pumpFor(tester, 600);
    expect(find.text('Báo cáo và minh chứng'), findsOneWidget);
    final details = find.text('Chi tiết').first;
    expect(details.hitTestable(), findsOneWidget);
    await tester.tap(details);
    await _pumpFor(tester, 150);
    expect(find.text('Thu gọn'), findsOneWidget);
    expect(find.text('Nạp ra bản vẽ'), findsOneWidget);
    await tester.tap(find.text('Thu gọn'));
    await _pumpFor(tester, 150);
    expect(find.text('Nạp ra bản vẽ'), findsNothing);
    await tester.tap(_squareBtn('Đóng'));
    await _pumpFor(tester, 400);

    // Run test simulation: countdown (3 x 350ms) + physics crossing
    await tester.tap(find.text('Chạy thử'));
    await _pumpFor(tester, 150);
    expect(game.sim, isNotNull);
    final route = Rules.evaluate(game.level, preset).pathBeamIds.toSet();
    expect(route, isNotEmpty);
    expect(
      tester
          .widget<QuarrySceneWidget>(find.byType(QuarrySceneWidget))
          .routeBeamIds,
      route,
    );

    // Advance past 3-2-1 countdown (1.1s)
    await _pumpFor(tester, 1500, stepMs: 100);
    expect(game.countdown, 0);
    final initialVehicleX = game.frame!.vehicles.first.x;

    // Drag across the 3D scene while the vehicle is moving to rotate the 3D bridge
    await tester.dragFrom(const Offset(450, 200), const Offset(140, -50));
    await _pumpFor(tester, 200);
    expect(game.frame!.vehicles.first.x, greaterThan(initialVehicleX));

    // Exercise every camera while the scene is still reading live frames.
    for (final (from, to) in [
      ('Toàn cảnh', 'Bám xe'),
      ('Bám xe', 'Ghế lái'),
      ('Ghế lái', 'Toàn cảnh'),
    ]) {
      await tester.tap(find.text(from));
      await _pumpFor(tester, 150);
      expect(find.text(to), findsOneWidget);
    }

    // Advance physics ticks until vehicle reaches goal
    for (var i = 0; i < 400 && game.outcome == null; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    expect(game.outcome, isNotNull);
    expect(game.outcome!.passed, isTrue);
    expect(game.store.bestSolution(game.level.id), isNotEmpty);
    expect(game.outcome!.stars, greaterThanOrEqualTo(2));

    // Wait past 720ms victory delay + result reveal + star/stamp animation
    await _pumpFor(tester, 2200);

    expect(find.text('Qua cầu rồi!'), findsOneWidget);
    expect(find.text('THÀNH CÔNG'), findsOneWidget);
    // Bảng kết quả mới: tiền thưởng + nút Màn tiếp theo rõ ràng.
    expect(find.byKey(const ValueKey('result-bonus')), findsOneWidget);
    expect(find.text('Màn tiếp theo'), findsOneWidget);

    await tester.tap(_chipIcon('Xem lại'));
    await _pumpFor(tester, 300);
    expect(find.text('Xem lại lượt chạy'), findsOneWidget);
    final scene = tester.getRect(find.byType(QuarrySceneWidget));
    final controls = tester.getRect(
      find.byKey(const ValueKey('replay-controls')),
    );
    expect(scene.width, 904);
    expect(scene.bottom - controls.bottom, closeTo(14, 1));
    expect(controls.center.dx, closeTo(scene.center.dx, 1));
    game.replayIndex = 0;
    await _pumpFor(tester, 150);
    expect(game.frame, same(game.replay.first));
    await tester.tap(_chipIcon('Phát lại'));
    await _pumpFor(tester, 600);
    expect(game.replayIndex, greaterThan(0));
    final timeline = tester.getRect(
      find.byKey(const ValueKey('replay-timeline')),
    );
    await tester.tapAt(
      Offset(timeline.left + timeline.width * 0.5, timeline.center.dy),
    );
    await tester.pump();
    final seekIndex = game.replayIndex;
    final time = game.frame!.time - game.replay.first.time;
    final duration = game.replay.last.time - game.replay.first.time;
    expect(time, closeTo(duration / 2, 0.1));
    await _pumpFor(tester, 300);
    expect(game.replayIndex, seekIndex);

    await tester.tap(find.text('Kết quả'));
    await _pumpFor(tester, 350);
    await tester.tap(find.text('Sửa cầu'));
    await _pumpFor(tester, 350);
    final collapse = game.level.presetEvidence!.structuralCollapse!;
    expect(game.validatedRoute, isEmpty);
    game.loadPreset(collapse, 'Sập dây chuyền');
    await _pumpFor(tester, 300);
    await tester.tap(find.text('Chạy thử'));
    await _pumpFor(tester, 1200);

    // Observe the actual fracture frames and then cross the same boundary
    // backwards to exercise clearing and rebuilding moving shadow casters.
    for (var i = 0; i < 450 && game.outcome == null; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    expect(game.outcome?.passed, isFalse);
    final firstBreak = game.replay.indexWhere(
      (frame) => frame.beams.any((beam) => beam.isBroken),
    );
    expect(firstBreak, greaterThan(0));
    await _pumpFor(tester, 1800);
    await tester.tap(_chipIcon('Xem lại'));
    await _pumpFor(tester, 350);
    game.replayIndex = firstBreak;
    await _pumpFor(tester, 250);
    expect(game.frame!.beams.any((beam) => beam.isBroken), isTrue);
    game.replayIndex = firstBreak - 1;
    await _pumpFor(tester, 100);
    expect(game.frame!.beams.any((beam) => beam.isBroken), isFalse);

    tester.view.physicalSize = const Size(1080, 720);
    await _pumpFor(tester, 150);
    final compact = tester.getRect(
      find.byKey(const ValueKey('replay-controls')),
    );
    expect(compact.width, lessThan(360));
    expect(find.text('Kết quả').hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(2712, 1220);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await _pumpFor(tester, 350);
    expect(game.inspectingReplay, isFalse);
    expect(game.replayIndex, game.replay.length - 1);
    expect(find.text('Chưa qua cầu'), findsOneWidget);

    game.goTo(AppScreen.menu);
    await _pumpFor(tester, 350);
    void expectDaylight() {
      final scene = tester.widget<QuarrySceneWidget>(find.byType(QuarrySceneWidget));
      expect(scene.weather, WeatherKind.day);
      expect(scene.daylightOnly, isTrue);
    }

    // Một tùy chọn đêm đã lưu từ phiên bản trước không đổi cảnh chơi.
    final oldTime = DayTimeSettings.current.value;
    addTearDown(() => DayTimeSettings.current.value = oldTime);
    DayTimeSettings.current.value = DayTime.night;
    await tester.pump(const Duration(minutes: 6));
    expectDaylight();
    game.play(Levels.all[5], showIntro: false);
    await _pumpFor(tester, 3800);
    expect(game.level.id, 6);
    await tester.pump(const Duration(minutes: 6));
    expectDaylight();

    // Ensure zero FlutterError / overflow exceptions and clean unmount/dispose
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    game.dispose();
  });
}
