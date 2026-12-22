// Cử chỉ thật trên màn xây cầu (Xiaomi ngang 904x406dp): kéo đặt khớp tự do,
// chia đôi, dời, chọn khung, vuốt xoá, hai ngón thu phóng, chạm đúp.
// Đồng thời xuất ảnh bố cục ra docs/previews/ để xem bằng mắt.
@Tags(['widget'])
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
import 'package:xuong_cau_flutter/ui/theme/western_theme.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';
import 'package:xuong_cau_flutter/ui/views/build_overlay.dart';
import 'support/test_env.dart';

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

Finder _chip(String label) =>
    find.byWidgetPredicate((w) => w is WesternChip && w.iconLabel == label);

class _Rig {
  _Rig(this.game, this.key);
  final GameViewModel game;
  final GlobalKey key;

  BuildProjector get proj => BuildProjector(
    level: game.base,
    size: const Size(2712 / 3, 1220 / 3),
    camera: game.pointer.camera,
  );

  Offset at(double x, double y) => proj.toScreen(x, y);

  /// Điểm ảnh RGBA của toàn màn hình (pixelRatio 1).
  Future<(int, Uint8List)> pixels(WidgetTester tester) async {
    late (int, Uint8List) out;
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      out = (image.width, data!.buffer.asUint8List());
    });
    return out;
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = previewDir();
      File(
        '${dir.path}/$name.png',
      ).writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }
}

Future<_Rig> _enter(WidgetTester tester, {int level = 1}) async {
  tester.view.physicalSize = const Size(2712, 1220);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  _mockAudioChannels();
  final store = await Store.open();
  final sfx = SfxService();
  final game = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
  addTearDown(game.dispose);
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: XuongCauApp(game: game),
    ),
  );
  await _pumpFor(tester, 700);
  game.play(Levels.all[level - 1], showIntro: false);
  await _pumpFor(tester, 1800);
  // Thẻ lời dẫn của màn: chạm để đóng; rồi bỏ qua hướng dẫn.
  await tester.tapAt(const Offset(700, 330));
  await _pumpFor(tester, 600);
  game.tutorial.skip();
  await _pumpFor(tester, 300);
  expect(game.screen, AppScreen.play);
  expect(game.intro, isFalse);
  return _Rig(game, key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('kéo từ neo ra chỗ trống đặt khớp tự do có bắt dính', (
    tester,
  ) async {
    final rig = await _enter(tester);
    final g = rig.game;
    final start = rig.at(0, 2);
    final gg = await tester.startGesture(start);
    await gg.moveBy(const Offset(10, -10));
    await gg.moveBy(const Offset(10, -10));
    await gg.moveBy(const Offset(6, -6));
    await gg.up();
    await _pumpFor(tester, 100);
    expect(g.beams.length, 1);
    expect(g.beams.first.toId, Lattice.id(0.5, 1.5));

    // Kéo ngang qua điểm giữa hai ô lưới: bắt dính góc 0° (cùng độ cao).
    final from = rig.at(0.5, 1.5);
    await tester.dragFrom(from, rig.at(1.0, 1.56) - from);
    await _pumpFor(tester, 100);
    expect(g.beams.length, 2);
    final p = Lattice.parse(g.beams.last.toId)!;
    expect(p.y, 1.5, reason: 'bắt dính nằm ngang');
    expect(g.beams.last.length, lessThanOrEqualTo(1.2));
    expect(g.canUndo, isTrue);
  });

  testWidgets('bỏ giữa chừng khi vi phạm luật: không đặt thanh', (
    tester,
  ) async {
    final rig = await _enter(tester);
    final g = rig.game;
    final start = rig.at(0, 2);
    await tester.dragFrom(start, rig.at(2.6, 2.0) - start);
    await _pumpFor(tester, 100);
    expect(g.beams, isEmpty, reason: 'thanh dài quá bị từ chối');
    expect(g.message, isNotEmpty);
  });

  testWidgets(
    'hai ngón thu phóng, một ngón không xây, chạm đúp đặt lại camera',
    (tester) async {
      final rig = await _enter(tester);
      final g = rig.game;
      final cam = g.pointer.camera;
      expect(cam.isDefault, isTrue);
      final c = const Offset(452, 200);
      final a = await tester.startGesture(
        c + const Offset(-40, 0),
        pointer: 11,
      );
      final b = await tester.startGesture(c + const Offset(40, 0), pointer: 12);
      await a.moveBy(const Offset(-50, 0));
      await b.moveBy(const Offset(50, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await a.up();
      await b.up();
      await tester.pump(const Duration(milliseconds: 16));
      expect(cam.zoom, greaterThan(1.3));
      expect(g.beams, isEmpty, reason: 'hai ngón chỉ điều khiển camera');

      // Sau khi thu phóng, phép chọn điểm vẫn khớp hình: nối đúng 2 khớp thấy.
      final s = rig.at(0, 2);
      final e = rig.at(0.5, 1.5);
      if (Rect.fromLTWH(0, 0, 904, 406).contains(s) &&
          Rect.fromLTWH(0, 0, 904, 406).contains(e)) {
        await tester.dragFrom(s, e - s);
        await _pumpFor(tester, 60);
        expect(g.beams.length, 1);
        expect(g.beams.first.toId, Lattice.id(0.5, 1.5));
      }

      // Chạm đúp ở chỗ trống. Đồng hồ hoạt cảnh camera (550 ms) đóng băng để
      // test không phụ thuộc tốc độ vẽ phần mềm của máy chạy test.
      cam.frozen = true;
      final spot = rig.at(2.0, 1.0);
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 90));
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 16));
      expect(cam.isAnimating, isTrue);
      cam.advance(0.7);
      expect(cam.isDefault, isTrue);
    },
  );

  testWidgets('chọn khung rồi xoá, vuốt qua thanh để xoá, hoàn tác', (
    tester,
  ) async {
    final rig = await _enter(tester);
    final g = rig.game;
    g.material = BridgeMaterial.wood;
    final start = g.level.anchors.firstWhere(
      (a) => a.id == g.level.startAnchorId,
    );
    for (final (x, y) in [(0.5, 1.5), (1.0, 1.0), (1.5, 1.5), (2.0, 1.0)]) {
      final from = g.beams.isEmpty ? start : g.point(g.beams.last.toId)!;
      g.commitConnect(from, g.snapAt(x, y, from: from, radius: 0.03));
    }
    await _pumpFor(tester, 100);
    expect(g.beams.length, 4);

    // Chọn khung quanh nửa đầu
    await tester.tap(_chip('Chọn nhiều'));
    await _pumpFor(tester, 100);
    expect(g.pointer.tool, EditToolMode.select);
    final tl = rig.at(0.2, 0.65);
    final br = rig.at(1.2, 1.7);
    await tester.dragFrom(tl, br - tl);
    await _pumpFor(tester, 100);
    expect(g.pointer.hasSelection, isTrue);
    expect(find.byKey(const ValueKey('selection-bar')), findsOneWidget);
    await tester.tap(_chip('Xóa phần chọn'));
    await _pumpFor(tester, 100);
    expect(g.beams.length, lessThan(4));
    g.undo();
    expect(g.beams.length, 4);

    // Vuốt xoá nhiều thanh một lượt
    await tester.tap(_chip('Tháo dầm'));
    await _pumpFor(tester, 100);
    expect(g.pointer.tool, EditToolMode.delete);
    final y = rig.at(0, 1.25).dy;
    await tester.dragFrom(
      Offset(rig.at(0.2, 1.25).dx, y - 40),
      Offset(rig.at(2.3, 1.25).dx - rig.at(0.2, 1.25).dx, 80),
    );
    await _pumpFor(tester, 100);
    expect(g.beams.length, lessThan(4));
    g.undo();
    expect(g.beams.length, 4, reason: 'vuốt xoá là một bước hoàn tác');
  });

  testWidgets('giữ rồi kéo để dời khớp; kéo giữa thanh để chia đôi', (
    tester,
  ) async {
    final rig = await _enter(tester);
    final g = rig.game;
    g.material = BridgeMaterial.wood;
    final start = g.level.anchors.firstWhere(
      (a) => a.id == g.level.startAnchorId,
    );
    g.commitConnect(start, g.snapAt(1.0, 1.0, from: start, radius: 0.03));
    await _pumpFor(tester, 100);

    // Giữ khớp tự do rồi kéo sang (1.0, 1.5)
    final joint = rig.at(1.0, 1.0);
    final hold = await tester.startGesture(joint);
    await tester.pump(const Duration(milliseconds: 600));
    await hold.moveTo(rig.at(1.0, 1.5));
    await tester.pump(const Duration(milliseconds: 50));
    await hold.moveTo(rig.at(1.0, 1.5) + const Offset(0, 1));
    await hold.up();
    await _pumpFor(tester, 100);
    expect(g.beams.length, 1);
    expect(g.beams.first.toId, Lattice.id(1.0, 1.5));

    // Kéo từ giữa thanh ra ngoài: tách khớp mới
    final a = rig.at(0, 2);
    final b = rig.at(1.0, 1.5);
    final mid = Offset.lerp(a, b, 0.5)!;
    final to = rig.at(0.5, 1.0);
    await tester.dragFrom(mid, to - mid);
    await _pumpFor(tester, 100);
    expect(g.beams.length, 2, reason: g.message);
    expect(
      g.beams
          .map((e) => e.fromId)
          .followedBy(g.beams.map((e) => e.toId))
          .toSet()
          .length,
      3,
    );
  });

  testWidgets(
    'ảnh bố cục: công cụ, chọn nhiều, phân tích, đối xứng, kéo bắt dính',
    (tester) async {
      final rig = await _enter(tester);
      final g = rig.game;
      g.loadPreset(g.level.presetEvidence!.successful, 'mẫu');
      await _pumpFor(tester, 400);
      await rig.shot(tester, 'build_tools_default');

      g.toggleAnalysis();
      g.toggleSymmetry();
      await _pumpFor(tester, 300);
      await rig.shot(tester, 'build_analysis_symmetry');

      g.toggleAnalysis();
      g.toggleSymmetry();
      g.selectAll();
      await _pumpFor(tester, 300);
      await rig.shot(tester, 'build_selection_bar');
      g.pointer.clearSelection();

      // Đang kéo từ một neo: đường dẫn bắt dính + nhãn góc/độ dài
      g.undo();
      await _pumpFor(tester, 200);
      final start = rig.at(0, 2);
      final hold = await tester.startGesture(start);
      await hold.moveTo(start + const Offset(30, -40));
      await hold.moveTo(rig.at(0.72, 1.3));
      await tester.pump(const Duration(milliseconds: 120));
      await rig.shot(tester, 'build_snap_drag');
      await hold.up();
      await _pumpFor(tester, 200);

      // Chạy thử + bảng điều khiển tốc độ
      g.loadPreset(g.level.presetEvidence!.successful, 'mẫu');
      await _pumpFor(tester, 200);
      g.runTest();
      await _pumpFor(tester, 1500, stepMs: 100);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }
      g.togglePause();
      await _pumpFor(tester, 200);
      await rig.shot(tester, 'build_run_controls');
      expect(find.byKey(const ValueKey('run-controls')), findsOneWidget);
    },
  );

  testWidgets(
    'neo tự do vào vách bằng cử chỉ kéo, vòng sáng chỉ hiện khi chạm',
    (tester) async {
      final rig = await _enter(tester);
      final g = rig.game;
      g.material = BridgeMaterial.wood;
      // Chưa chạm: không có vòng sáng và neo vàng đặt sẵn đang ẩn.
      await rig.shot(tester, 'terrain_idle_no_halos');
      expect(g.showAnchorHints, isFalse);

      // Kéo từ khớp (0.5,1.5) sang sát vách tại độ cao ~2.5: thành neo đất.
      final start = g.level.anchors.firstWhere(
        (a) => a.id == g.level.startAnchorId,
      );
      g.material = BridgeMaterial.road;
      g.commitConnect(start, g.snapAt(0.5, 1.5, from: start, radius: 0.04));
      g.material = BridgeMaterial.wood;
      await _pumpFor(tester, 200);
      final from = rig.at(0.5, 1.5);
      final to = rig.at(0.03, 2.55);
      final gesture = await tester.startGesture(from);
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await gesture.moveTo(to);
      await tester.pump(const Duration(milliseconds: 100));
      await rig.shot(tester, 'terrain_anchor_drag');
      await gesture.up();
      await _pumpFor(tester, 200);
      expect(g.beams.length, 2, reason: g.message);
      final last = g.beams.last;
      expect([last.fromId, last.toId].any((i) => i.startsWith('t_0_')), isTrue);
      await rig.shot(tester, 'terrain_anchor_placed');

      // Kéo đâm vào đất: bị từ chối, nhãn đỏ.
      final bad = await tester.startGesture(rig.at(0.5, 1.5));
      await bad.moveTo(rig.at(0.2, 2.0));
      await bad.moveTo(rig.at(-0.8, 2.6));
      await tester.pump(const Duration(milliseconds: 100));
      await rig.shot(tester, 'terrain_buried_drag');
      await bad.up();
      await _pumpFor(tester, 200);
      expect(g.beams.length, 2);
      expect(g.message, isNotEmpty);

      // Cầu đang có thanh trong đất: tô đỏ + chặn chạy thử.
      g.loadPreset([
        ...g.level.chain(BridgeMaterial.road, '0,2 1,2 2,2 3,2 4,2'),
        Beam(
          id: 'buried',
          fromId: 'a_0_3',
          toId: Lattice.id(-1.0, 3.0),
          length: 1.0,
          cost: 60,
          material: BridgeMaterial.wood,
        ),
      ], 'thử');
      await _pumpFor(tester, 300);
      await rig.shot(tester, 'terrain_buried_beam_red');
      expect(g.runBlockReason, contains('xuyên vào đất'));
    },
  );

  // Trạng thái nghỉ sạch: không hình thoi/vòng/chấm nào trên cảnh; chỉ khi bấm
  // "Gợi ý" mới hiện neo gợi ý; khi kéo chỉ sáng dải đất đá gần ngón tay.
  for (final levelId in [1, 5]) {
    testWidgets('màn $levelId: nghỉ sạch, kéo chỉ sáng mép đất đá', (
      tester,
    ) async {
      final rig = await _enter(tester, level: levelId);
      final g = rig.game;
      expect(g.showAnchorHints, isFalse);
      expect(g.revealedAnchorIds, isEmpty);
      await rig.shot(tester, 'clean_level${levelId}_rest');
      final rest = await rig.pixels(tester);

      // Neo gợi ý chỉ hiện khi bấm "Gợi ý": ảnh khác hẳn quanh từng neo đó.
      final hints = g.level.anchors.where(g.isHintAnchor).toList();
      expect(hints, isNotEmpty);
      g.setAnchorHints(true);
      await _pumpFor(tester, 250);
      await rig.shot(tester, 'clean_level${levelId}_hints');
      final shown = await rig.pixels(tester);
      var differing = 0;
      for (final a in hints) {
        final c = rig.at(a.x, a.y);
        if (c.dx < 10 || c.dx > 894 || c.dy < 10 || c.dy > 396) continue;
        var diff = 0;
        for (var dy = -9; dy <= 9; dy++) {
          for (var dx = -9; dx <= 9; dx++) {
            final i = ((c.dy.round() + dy) * rest.$1 + c.dx.round() + dx) * 4;
            diff += (rest.$2[i] - shown.$2[i]).abs();
            diff += (rest.$2[i + 1] - shown.$2[i + 1]).abs();
          }
        }
        if (diff > 600) differing++;
      }
      expect(
        differing,
        greaterThan(0),
        reason: 'neo gợi ý phải hiện khi bấm Gợi ý',
      );
      // Tự ẩn sau vài giây.
      await tester.pump(const Duration(seconds: 7));
      await _pumpFor(tester, 250);
      expect(g.revealedAnchorIds, isEmpty);
      final again = await rig.pixels(tester);
      var drift = 0; // khác biệt so với ảnh nghỉ ban đầu
      var stillShown = 0; // khác biệt so với ảnh đang hiện neo gợi ý
      for (final a in hints) {
        final c = rig.at(a.x, a.y);
        if (c.dx < 10 || c.dx > 894 || c.dy < 10 || c.dy > 396) continue;
        for (var dy = -9; dy <= 9; dy++) {
          for (var dx = -9; dx <= 9; dx++) {
            final i = ((c.dy.round() + dy) * rest.$1 + c.dx.round() + dx) * 4;
            drift += (rest.$2[i] - again.$2[i]).abs();
            stillShown += (shown.$2[i] - again.$2[i]).abs();
          }
        }
      }
      // Mây/nước có thể làm ảnh nhích chút (giờ trong ngày đã cố định ở
      // resetGlobals), nhưng sau khi ẩn, ảnh phải gần ảnh nghỉ hơn là gần ảnh
      // còn hiện hình thoi. Không dùng ngưỡng tuyệt đối: nó phụ thuộc pha hoạt cảnh.
      expect(
        drift,
        lessThan(stillShown),
        reason: 'neo gợi ý chưa ẩn hẳn (drift=$drift, còn-giống-ảnh-hiện=$stillShown)',
      );

      // Kéo một đầu thanh từ mép đường: chỉ có vòng bắt dính + nhãn + dải mép đất.
      g.material = BridgeMaterial.wood;
      final start = g.level.anchors.firstWhere(
        (a) => a.id == g.level.startAnchorId,
      );
      final s = rig.at(start.x, start.y);
      final gesture = await tester.startGesture(s);
      await gesture.moveTo(s + const Offset(30, -20));
      await gesture.moveTo(s + const Offset(60, 10));
      await _pumpFor(tester, 450);
      await rig.shot(tester, 'clean_level${levelId}_drag');
      await gesture.up();
      await _pumpFor(tester, 500);
      await rig.shot(tester, 'clean_level${levelId}_after');
    });
  }
}
