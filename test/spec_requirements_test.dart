// Ánh xạ từng yêu cầu của đề (Topic 25: Bridge-Building Puzzle Game) -> mã thật.
//
// Mỗi nhóm test mang số yêu cầu trong tên ("REQ-3 ..."). Bảng đối chiếu đầy đủ,
// kèm số liệu ví dụ và thao tác kiểm tay: docs/spec-compliance.md.
//
//   REQ-1  >= 3 màn, điểm đầu/cuối, neo, vật cản, ngân sách khác nhau
//   REQ-2  chạm hai neo thêm thanh, chọn thanh để xóa, hoàn tác
//   REQ-3  luật xây: từ chối thanh trùng / độ dài / xuyên đất, nêu lý do
//   REQ-4  chi phí theo độ dài thanh, tổng và ngân sách còn lại luôn đúng
//   REQ-5  nút Test: tô sáng đường hợp lệ hoặc nêu điều kiện chưa đạt
//   REQ-6  lưu bản nháp, màn đã qua, lời giải chi phí thấp nhất (SQLite thật)
//   REQ-7  minh chứng: 3 thiết kế mẫu + kiểm tra chi phí từ danh sách thanh
//   REQ-8  (3D tùy chọn) xe chạy theo đường đã kiểm chứng, xoay cầu khi chạy
//   REQ-G1 đa nền tảng, G2 điều hướng, G3 kiểm tra dữ liệu nhập, G4 lưu cục bộ,
//   REQ-G5 dữ liệu mẫu trên một thiết bị
@Tags(['fast'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/db/schema.dart';
import 'package:xuong_cau_flutter/data/db/sqlite_backend.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/main.dart';
import 'package:xuong_cau_flutter/scene/quarry_scene.dart' show CameraMode;
import 'package:xuong_cau_flutter/ui/theme/western_theme.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';
import 'package:xuong_cau_flutter/ui/views/build_overlay.dart';
import 'package:xuong_cau_flutter/ui/views/report_panel.dart';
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

Future<GameViewModel> _newGame({Store? store}) async {
  SharedPreferences.setMockInitialValues({});
  _mockAudioChannels();
  final s = store ?? await Store.open();
  final sfx = SfxService();
  return GameViewModel(store: s, sfx: sfx, music: MusicService(sfx));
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

Finder _chipText(String text) =>
    find.byWidgetPredicate((w) => w is WesternChip && w.text == text);

Anchor _anchor(Level level, String id) =>
    level.anchors.firstWhere((a) => a.id == id);

/// Màn 1 (Khe Vực Hẹp): A=(0,2) -> B=(4,2), ngân sách $1180, đơn giá mặt đường $100.
Level get _l1 => Levels.all.first;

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

  Future<Uint8List> pixels(WidgetTester tester) async {
    late Uint8List out;
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      out = data!.buffer.asUint8List();
    });
    return out;
  }

  /// Ảnh PNG minh chứng của ca kiểm thử, lưu ở docs/previews/spec/.
  Future<void> shot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = previewDir('spec');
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
  final game = await _newGame();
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
  await tester.tapAt(const Offset(700, 330));
  await _pumpFor(tester, 600);
  game.tutorial.skip();
  await _pumpFor(tester, 300);
  expect(game.screen, AppScreen.play);
  return _Rig(game, key);
}

/// Cộng tay các dòng của danh sách thanh: giá theo độ dài + phụ phí neo.
({int base, int surcharge, int total}) _sumRows(Level level, List<Beam> beams) {
  var base = 0;
  var sur = 0;
  var total = 0;
  for (final b in beams) {
    base += BeamTable.baseCost(level, b);
    sur += BeamTable.surcharge(level, b);
    total += b.cost;
  }
  return (base: base, surcharge: sur, total: total);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  // ---------------------------------------------------------------- REQ-1
  group('REQ-1 màn chơi', () {
    String signature(Level l) {
      final a = l.anchors.firstWhere((x) => x.id == l.startAnchorId);
      final b = l.anchors.firstWhere((x) => x.id == l.endAnchorId);
      return 'A(${a.x},${a.y})B(${b.x},${b.y})';
    }

    test('REQ-1 có ít nhất 3 màn với điểm đầu/cuối, neo, vật cản, ngân sách khác nhau', () {
      final three = Levels.all.take(3).toList();
      expect(Levels.all.length, 12);
      // Điểm đầu/cuối khác nhau từng đôi một.
      expect({for (final l in three) signature(l)}.length, 3);
      // Ngân sách khác nhau.
      expect({for (final l in three) l.budget}.length, 3);
      expect(three.map((l) => l.budget), [1180, 1270, 1240]);
      // Tập neo khác nhau (số neo và vị trí).
      expect({
        for (final l in three)
          l.anchors.map((a) => '${a.id}:${a.isGround}').join(','),
      }.length, 3);
      // Vật cản khác nhau (loại, vị trí, kích thước).
      expect({
        for (final l in three)
          l.obstacles
              .map((o) => '${o.type}@${o.x},${o.y} ${o.width}x${o.height}')
              .join('|'),
      }.length, 3);
      // Kích thước lưới khác nhau ở ít nhất hai trong ba màn.
      expect({for (final l in three) '${l.gridWidth}x${l.gridHeight}'}.length,
          greaterThanOrEqualTo(2));
    });

    test('REQ-1 mỗi màn đều có hai đầu hợp lệ, vật cản và ngân sách dương', () {
      for (final l in Levels.all) {
        final ids = l.anchors.map((a) => a.id).toSet();
        expect(ids, contains(l.startAnchorId), reason: l.name);
        expect(ids, contains(l.endAnchorId), reason: l.name);
        final a = _anchor(l, l.startAnchorId);
        final b = _anchor(l, l.endAnchorId);
        expect(b.x, greaterThan(a.x), reason: '${l.name}: B bên phải A');
        expect(l.budget, greaterThan(0));
        expect(l.obstacles, isNotEmpty, reason: '${l.name}: có vật cản');
      }
      expect({for (final l in Levels.all) l.budget}.length, greaterThan(8));
    });
  });

  // ---------------------------------------------------------------- REQ-2
  group('REQ-2 thêm / chọn xóa / hoàn tác', () {
    test('REQ-2 nối hai neo thêm thanh, xóa thanh đã chọn, hoàn tác thao tác gần nhất', () async {
      final g = await _newGame();
      addTearDown(g.dispose);
      final a = _anchor(g.level, g.level.startAnchorId);
      final j1 = Lattice.joint(g.level, 1.0, 2.0);
      g.connect(a, j1);
      expect(g.beams.length, 1);
      final id = g.beams.single.id;

      g.pointer.setSelection(beams: {id}, joints: const {});
      g.deleteSelection();
      expect(g.beams, isEmpty, reason: 'chọn thanh rồi xóa');
      g.undo();
      expect(g.beams.map((b) => b.id), [id], reason: 'hoàn tác bước xóa');
      g.undo();
      expect(g.beams, isEmpty, reason: 'hoàn tác bước thêm');
      expect(g.canUndo, isFalse);
      g.redo();
      expect(g.beams.length, 1);
    });

    testWidgets('REQ-2 chạm hai neo trên cảnh thật thêm một thanh, chọn thanh rồi xóa, hoàn tác', tags: 'widget', (
      tester,
    ) async {
      final rig = await _enter(tester);
      final g = rig.game;
      expect(g.material, BridgeMaterial.road);

      await tester.tapAt(rig.at(0, 2));
      await _pumpFor(tester, 100);
      expect(g.pointer.selected, 'a_0_2', reason: 'chạm neo thứ nhất');
      await tester.tapAt(rig.at(1.0, 2.0));
      await _pumpFor(tester, 150);
      expect(g.beams.length, 1, reason: 'chạm neo thứ hai thêm thanh');
      expect(g.beams.single.cost, 100);
      await rig.shot(tester, 'req2_them_thanh_cham_hai_neo');

      // Chạm giữa thanh để chọn, rồi bấm "Xóa phần chọn".
      await tester.tapAt(rig.at(0.5, 2.0));
      await _pumpFor(tester, 150);
      expect(g.pointer.selectedBeams, {g.beams.single.id});
      await tester.tap(_chip('Xóa phần chọn'));
      await _pumpFor(tester, 150);
      expect(g.beams, isEmpty);

      await tester.tap(_chip('Hoàn tác'));
      await _pumpFor(tester, 150);
      expect(g.beams.length, 1, reason: 'Hoàn tác trả lại thanh vừa xóa');
    });
  });

  // ---------------------------------------------------------------- REQ-3
  group('REQ-3 luật xây và lý do từ chối', () {
    Level l1() => _l1;
    PlacementCheck check(
      Anchor a,
      Anchor b,
      BridgeMaterial m, {
      Level? level,
      List<Beam> beams = const [],
    }) => Rules.validate(a, b, beams, level ?? l1(), m);

    test('REQ-3 từ chối thanh trùng và hiện lý do', () async {
      final g = await _newGame();
      addTearDown(g.dispose);
      final a = _anchor(g.level, 'a_0_2');
      final j1 = Lattice.joint(g.level, 1.0, 2.0);
      g.connect(a, j1);
      expect(g.beams.length, 1);
      final cost = g.totalCost;
      g.connect(j1, a); // ngược chiều vẫn là thanh trùng
      expect(g.beams.length, 1, reason: 'thanh trùng không được thêm');
      expect(g.totalCost, cost);
      expect(g.message, 'Đã có thanh ở đây.');
      expect(g.showingRejection, isTrue);
      expect(check(a, j1, BridgeMaterial.road, beams: g.beams).errorCode,
          'DUPLICATE_BEAM');
    });

    test('REQ-3 từ chối độ dài không hỗ trợ (quá dài / quá ngắn / quá dốc)', () {
      final a = _anchor(_l1, 'a_0_2');
      final far = Lattice.joint(_l1, 3.0, 2.0);
      final c1 = check(a, far, BridgeMaterial.road);
      expect([c1.allowed, c1.errorCode, c1.reason], [
        false,
        'LENGTH_EXCEEDED',
        'Tối đa 1.2 ô.',
      ]);
      final c2 = check(
        _anchor(_l1, 'a_0_3'),
        Lattice.joint(_l1, 3.0, 2.0),
        BridgeMaterial.wood,
      );
      expect([c2.errorCode, c2.reason], ['LENGTH_EXCEEDED', 'Tối đa 2.3 ô.']);
      final c3 = check(a, Lattice.joint(_l1, 0.2, 2.0), BridgeMaterial.road);
      expect([c3.errorCode, c3.reason], [
        'LENGTH_TOO_SHORT',
        'Tối thiểu 0.5 ô.',
      ]);
      final c4 = check(a, Lattice.joint(_l1, 0.0, 1.0), BridgeMaterial.road);
      expect([c4.errorCode, c4.reason], ['ROAD_TOO_STEEP', 'Dốc quá đứng.']);
    });

    test('REQ-3 từ chối thanh cắt ô bị chặn (vật cản, đất đá, luồng tàu)', () {
      final c1 = check(
        Lattice.joint(_l1, 1.0, 2.0),
        Lattice.joint(_l1, 0.5, 4.0),
        BridgeMaterial.wood,
      );
      expect([c1.errorCode, c1.reason], ['OBSTACLE_INTERSECTION', 'Vướng địa hình.']);
      final c2 = check(
        _anchor(_l1, 'a_0_3'),
        Lattice.joint(_l1, -1.0, 1.0),
        BridgeMaterial.wood,
      );
      expect([c2.errorCode, c2.reason], [
        'OBSTACLE_INTERSECTION',
        'Thanh này đâm vào đất, cậu thợ!',
      ]);
      final l5 = Levels.all[4];
      final c3 = check(
        Lattice.joint(l5, 1.0, 2.0),
        Lattice.joint(l5, 2.5, 3.5),
        BridgeMaterial.wood,
        level: l5,
      );
      expect([c3.errorCode, c3.reason], ['BOAT_CLEARANCE', 'Chắn luồng tàu.']);
    });

    test('REQ-3 từ chối vật liệu chưa mở, trùng điểm, hết vít neo', () {
      final a = _anchor(_l1, 'a_0_3');
      final c1 = check(a, Lattice.joint(_l1, 1.0, 2.0), BridgeMaterial.steel);
      expect([c1.errorCode, c1.reason], ['MATERIAL_LOCKED', 'Vật liệu chưa mở.']);
      final c2 = check(a, a, BridgeMaterial.wood);
      expect([c2.errorCode, c2.reason], [
        'SELF_CONNECTION',
        'Chọn hai điểm khác nhau.',
      ]);
      // Tối đa 6 neo đất mỗi màn: thanh thứ 7 bị từ chối.
      final beams = <Beam>[];
      final from = Lattice.joint(_l1, 0.5, 2.0);
      for (var i = 0; i < Terrain.maxAnchors; i++) {
        final t = Terrain.anchorAt(0.0, 2.2 + i * 0.1);
        final c = check(from, t, BridgeMaterial.wood, beams: beams);
        expect(c.allowed, isTrue, reason: 'neo ${i + 1}: ${c.reason}');
        beams.add(
          Beam(
            id: 'n$i',
            fromId: from.id,
            toId: t.id,
            length: c.length,
            cost: c.cost,
            material: BridgeMaterial.wood,
          ),
        );
      }
      final c7 = check(
        from,
        Terrain.anchorAt(0.0, 2.9),
        BridgeMaterial.wood,
        beams: beams,
      );
      expect(c7.errorCode, 'ANCHOR_LIMIT');
      expect(c7.reason, contains('tối đa ${Terrain.maxAnchors}'));
    });

    test('REQ-3 mọi lần từ chối đều có lý do tiếng Việt và không đổi thiết kế', () async {
      final g = await _newGame();
      addTearDown(g.dispose);
      final a = _anchor(g.level, 'a_0_2');
      g.connect(a, Lattice.joint(g.level, 1.0, 2.0));
      final before = [...g.beams];
      final cost = g.totalCost;
      final bad = <(Anchor, Anchor, BridgeMaterial)>[
        (a, Lattice.joint(g.level, 3.0, 2.0), BridgeMaterial.road), // dài
        (a, Lattice.joint(g.level, 1.0, 2.0), BridgeMaterial.road), // trùng
        (a, Lattice.joint(g.level, 0.2, 2.0), BridgeMaterial.road), // ngắn
        (
          Lattice.joint(g.level, 1.0, 2.0),
          Lattice.joint(g.level, 0.5, 4.0),
          BridgeMaterial.wood,
        ), // vật cản
      ];
      for (final (from, to, m) in bad) {
        g.setMessage('');
        g.material = m;
        g.connect(from, to);
        expect(g.message, isNotEmpty, reason: '$from -> $to');
        expect(g.showingRejection, isTrue);
        expect(g.beams, before);
        expect(g.totalCost, cost);
      }
    });

    testWidgets('REQ-3 lý do hiện trên điện tín cả khi CHẠM HAI NEO lẫn khi KÉO từ neo', tags: 'widget', (
      tester,
    ) async {
      final rig = await _enter(tester);
      final g = rig.game;
      // Chạm hai neo: tạo thanh rồi chạm lại đúng hai điểm đó -> thanh trùng.
      await tester.tapAt(rig.at(0, 2));
      await _pumpFor(tester, 100);
      await tester.tapAt(rig.at(1.0, 2.0));
      await _pumpFor(tester, 150);
      expect(g.beams.length, 1);
      await tester.tapAt(rig.at(0, 2));
      await _pumpFor(tester, 100);
      await tester.tapAt(rig.at(1.0, 2.0));
      await _pumpFor(tester, 300);
      expect(g.beams.length, 1);
      expect(find.text('Đã có thanh ở đây.'), findsOneWidget);
      await rig.shot(tester, 'req3_tu_choi_thanh_trung');

      // Kéo từ neo ra quá xa: thanh quá dài.
      g.setMessage('');
      await _pumpFor(tester, 300);
      final start = rig.at(0, 2);
      await tester.dragFrom(start, rig.at(2.6, 2.0) - start);
      await _pumpFor(tester, 300);
      expect(g.beams.length, 1);
      expect(g.message, startsWith('Tối đa'));
      expect(find.textContaining('Tối đa'), findsWidgets);
      await rig.shot(tester, 'req3_tu_choi_thanh_qua_dai');

      // Chạm hai điểm làm thanh xuyên đất (neo thấp -> khớp trong đất).
      g.setMessage('');
      g.material = BridgeMaterial.wood;
      await tester.tapAt(rig.at(0, 3));
      await _pumpFor(tester, 100);
      await tester.tapAt(rig.at(-1.0, 1.0));
      await _pumpFor(tester, 300);
      expect(g.beams.length, 1);
      expect(g.message, isNotEmpty);
    });
  });

  // ---------------------------------------------------------------- REQ-4
  group('REQ-4 chi phí và ngân sách', () {
    test('REQ-4 chi phí = làm tròn(độ dài × đơn giá) + phí vít neo đất', () {
      // Mặt đường dài 1.0 ô, đơn giá màn 100 -> $100.
      expect(Geometry.beamCost(1.0, 100, BridgeMaterial.road), 100);
      // Gỗ chéo 1 x 1: dài 1.4142 ô, đơn giá gỗ 80 -> 113.14 -> $113.
      expect(Geometry.beamCost(1.4142135623730951, 100, BridgeMaterial.wood), 113);
      // Làm tròn nửa lên: 0.5 ô gỗ = 40.0; mặt đường 1.205 ô = 120.5 -> 121.
      expect(Geometry.beamCost(1.205, 100, BridgeMaterial.road), 121);
      expect(BridgeMaterial.wood.unitRate, 80);
      expect(BridgeMaterial.steel.unitRate, 150);
      expect(BridgeMaterial.cable.unitRate, 60);
      expect(BridgeMaterial.hydraulic.unitRate, 170);
      // Phí vít neo đất: 30% đơn giá màn = $30 mỗi đầu bắt vào đất.
      expect(Terrain.boltFee(_l1), 30);
      final from = Lattice.joint(_l1, 0.5, 2.0);
      final bolt = Terrain.anchorAt(0.0, 2.6);
      final c = Rules.validate(from, bolt, const [], _l1, BridgeMaterial.wood);
      expect(c.allowed, isTrue);
      expect(c.length, closeTo(0.781, 0.001));
      expect(Geometry.beamCost(c.length, 100, BridgeMaterial.wood), 62);
      expect(c.cost, 92, reason: '62 giá thanh + 30 phí vít');
    });

    test('REQ-4 cập nhật tổng chi phí và ngân sách còn lại sau thêm / xóa / hoàn tác / làm lại', () async {
      final g = await _newGame();
      addTearDown(g.dispose);
      int left() => g.level.budget - g.totalCost;
      expect([g.totalCost, left()], [0, 1180]);
      final a = _anchor(g.level, 'a_0_2');
      final j1 = Lattice.joint(g.level, 1.0, 2.0);
      g.connect(a, j1);
      expect([g.totalCost, left()], [100, 1080]);
      g.material = BridgeMaterial.wood;
      g.connect(_anchor(g.level, 'a_0_3'), j1);
      expect([g.totalCost, left()], [213, 967], reason: '100 + 113');
      g.remove(g.beams.last.id);
      expect([g.totalCost, left()], [100, 1080]);
      g.undo();
      expect([g.totalCost, left()], [213, 967]);
      g.undo();
      expect([g.totalCost, left()], [100, 1080]);
      g.redo();
      expect([g.totalCost, left()], [213, 967]);
      g.clearAll();
      expect([g.totalCost, left()], [0, 1180]);
      g.undo();
      expect(g.totalCost, 213);
    });

    testWidgets('REQ-4 HUD Còn và Vượt đổi ngay sau mỗi thao tác', tags: 'widget', (tester) async {
      final rig = await _enter(tester);
      final g = rig.game;
      expect(find.text('Còn \$1180'), findsOneWidget);
      await tester.tapAt(rig.at(0, 2));
      await _pumpFor(tester, 100);
      await tester.tapAt(rig.at(1.0, 2.0));
      await _pumpFor(tester, 200);
      expect(find.text('Còn \$1080'), findsOneWidget);
      await tester.tap(_chip('Hoàn tác'));
      await _pumpFor(tester, 200);
      expect(find.text('Còn \$1180'), findsOneWidget);
      await tester.tap(_chip('Làm lại'));
      await _pumpFor(tester, 200);
      expect(find.text('Còn \$1080'), findsOneWidget);
      g.loadPreset(_l1.presetEvidence!.overBudget, 'vượt');
      await _pumpFor(tester, 200);
      expect(find.text('Vượt \$124'), findsOneWidget);
      await rig.shot(tester, 'req4_hud_vuot_ngan_sach');
    });
  });

  // ---------------------------------------------------------------- REQ-5
  group('REQ-5 nút Test: tô sáng hoặc nêu điều kiện chưa đạt', () {
    test('REQ-5 (i) KHÔNG nối liền: nêu rõ, không tô sáng, đánh dấu đầu mút cụt', () async {
      final g = await _newGame();
      addTearDown(g.dispose);
      g.loadPreset(_l1.presetEvidence!.disconnected, 'đứt');
      final r = g.checkBridge();
      expect(r.passed, isFalse);
      expect(r.isContinuous, isFalse);
      expect(r.isWithinBudget, isTrue);
      expect(r.unmetReason, 'Mặt đường chưa nối liền hai bờ.');
      expect(g.message, r.unmetReason);
      expect(g.validatedRoute, isEmpty);
      expect(r.deadEndAnchorIds, ['j_200_200'], reason: 'đầu mút cụt = chỗ đứt');
      expect(r.partialBeamIds.length, 2);
      expect(g.sim, isNull, reason: 'Kiểm tra không chạy xe');
    });

    test('REQ-5 (ii) NỐI LIỀN nhưng VƯỢT ngân sách: nêu rõ số tiền vượt', () async {
      final g = await _newGame();
      addTearDown(g.dispose);
      g.loadPreset(_l1.presetEvidence!.overBudget, 'vượt');
      final r = g.checkBridge();
      expect(r.isContinuous, isTrue);
      expect(r.isWithinBudget, isFalse);
      expect(r.passed, isFalse);
      expect(r.totalCost, 1304);
      expect(r.remainingBudget, -124);
      expect(r.unmetReason, 'Vượt ngân sách \$124.');
      expect(g.message, 'Vượt ngân sách \$124.');
      expect(g.validatedRoute, isEmpty, reason: 'chỉ đường HỢP LỆ mới tô sáng');
    });

    test('REQ-5 vừa đứt vừa vượt ngân sách: nêu đủ cả hai điều kiện', () {
      final l = _l1.copyWith(budget: 150);
      final r = Rules.evaluate(l, _l1.presetEvidence!.disconnected);
      expect(r.isContinuous, isFalse);
      expect(r.isWithinBudget, isFalse);
      expect(r.unmetReason, contains('Vượt ngân sách'));
      expect(r.unmetReason, contains('chưa nối liền'));
    });

    test('REQ-5 (iii) THÀNH CÔNG: đường hợp lệ được tô sáng và giữ tới khi sửa cầu', () async {
      final g = await _newGame();
      addTearDown(g.dispose);
      final ok = _l1.presetEvidence!.successful;
      g.loadPreset(ok, 'đạt');
      final r = g.checkBridge();
      expect(r.passed, isTrue);
      expect(r.pathAnchorIds, ['a_0_2', 'j_100_200', 'j_200_200', 'j_300_200', 'a_4_2']);
      expect(r.pathBeamIds.length, 4);
      expect(g.validatedRoute, r.pathBeamIds.toSet());
      // Đường tô sáng chỉ gồm thanh MẶT ĐƯỜNG nằm trong thiết kế.
      for (final id in g.validatedRoute) {
        final b = g.beams.firstWhere((b) => b.id == id);
        expect(b.material.isRoadSurface, isTrue);
      }
      expect(g.checkResult, isNotNull);
      // Vẫn sáng sau khi đổi lựa chọn/camera; mất khi sửa cầu.
      g.setMessage('');
      expect(g.validatedRoute, isNotEmpty);
      g.remove(g.beams.last.id);
      expect(g.validatedRoute, isEmpty, reason: 'sửa cầu là mất dấu');
      expect(g.checkResult, isNull);
    });

    test('REQ-5 chạy thử cầu hợp lệ giữ đường tô sáng cho cảnh 3D', () async {
      final g = await _newGame();
      addTearDown(g.dispose);
      g.loadPreset(_l1.presetEvidence!.successful, 'đạt');
      g.runTest();
      expect(g.sim, isNotNull);
      expect(
        g.validatedRoute,
        Rules.evaluate(g.level, g.beams).pathBeamIds.toSet(),
      );
      g.stopTest();
      expect(g.validatedRoute, isEmpty);
    });

    testWidgets('REQ-5 thẻ kết quả và đường tô sáng trên màn xây (3 kịch bản)', tags: 'widget', (
      tester,
    ) async {
      final rig = await _enter(tester);
      final g = rig.game;
      final ev = _l1.presetEvidence!;

      g.loadPreset(ev.disconnected, 'đứt');
      await _pumpFor(tester, 250);
      await tester.tap(find.byKey(const ValueKey('check-bridge')));
      await _pumpFor(tester, 300);
      expect(find.byKey(const ValueKey('check-card')), findsOneWidget);
      expect(
        find.text('Mặt đường chưa nối liền hai bờ.'),
        findsWidgets,
        reason: 'điện tín và thẻ kết quả đều nêu điều kiện',
      );
      await rig.shot(tester, 'req5_i_khong_noi_lien');

      g.loadPreset(ev.overBudget, 'vượt');
      await _pumpFor(tester, 250);
      await tester.tap(find.byKey(const ValueKey('check-bridge')));
      await _pumpFor(tester, 300);
      expect(find.textContaining('Vượt ngân sách'), findsWidgets);
      await rig.shot(tester, 'req5_ii_noi_lien_vuot_ngan_sach');

      g.loadPreset(ev.successful, 'đạt');
      await _pumpFor(tester, 250);
      await tester.tap(find.byKey(const ValueKey('check-bridge')));
      await _pumpFor(tester, 300);
      expect(find.textContaining('Đường sáng xanh'), findsOneWidget);
      expect(g.validatedRoute.length, 4);
      await rig.shot(tester, 'req5_iii_thanh_cong_duong_to_sang');

      await tester.tap(_chip('Hoàn tác'));
      await _pumpFor(tester, 250);
      expect(find.byKey(const ValueKey('check-card')), findsNothing);
      expect(g.validatedRoute, isEmpty);
    });

    testWidgets('REQ-5 nút Chạy thử khi chưa đạt cũng nêu điều kiện (nút mờ chạm vào)', tags: 'widget', (
      tester,
    ) async {
      final rig = await _enter(tester);
      final g = rig.game;
      g.loadPreset(_l1.presetEvidence!.disconnected, 'đứt');
      await _pumpFor(tester, 250);
      await tester.tap(find.text('Chạy thử'));
      await _pumpFor(tester, 250);
      expect(g.sim, isNull);
      expect(find.text('Mặt đường chưa nối liền hai bờ.'), findsWidgets);
    });
  });

  // ---------------------------------------------------------------- REQ-6
  group('REQ-6 lưu bản nháp, màn đã qua, lời giải chi phí thấp nhất', () {
    late Directory temp;
    late String dbPath;
    setUp(() async {
      temp = await Directory.systemTemp.createTemp('xc-spec-');
      dbPath = p.join(temp.path, kDatabaseFile);
    });
    tearDown(() async {
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    });

    Future<Store> open() async => Store.open(
      backend: await SqliteStoreBackend.open(
        factory: databaseFactoryFfi,
        path: dbPath,
      ),
      migrateLegacy: false,
    );

    test('REQ-6 khôi phục sau khởi động lại từ CÙNG file SQLite', () async {
      final ev = _l1.presetEvidence!;
      final best = ev.successful;
      final bestCost = best.fold<int>(0, (s, b) => s + b.cost);
      final pricier = [
        ...best,
        Beam(
          id: 'extra',
          fromId: 'a_0_0',
          toId: 'a_0_2',
          length: 2.0,
          cost: 160,
          material: BridgeMaterial.wood,
        ),
      ];
      var store = await open();
      // Lần qua màn đầu: chi phí cao.
      store.saveProgress(
        1,
        LevelProgress(
          isCompleted: true,
          lowestCost: bestCost + 160,
          starsEarned: 1,
          savedBeams: pricier,
        ),
      );
      // Lần sau rẻ hơn: thay lời giải kỷ lục.
      store.saveProgress(
        1,
        LevelProgress(
          isCompleted: true,
          lowestCost: bestCost,
          starsEarned: 2,
          savedBeams: best,
        ),
      );
      // Lần sau đắt hơn: KHÔNG được ghi đè kỷ lục.
      store.saveProgress(
        1,
        LevelProgress(
          isCompleted: true,
          lowestCost: bestCost + 160,
          starsEarned: 1,
          savedBeams: pricier,
        ),
      );
      // Màn 2 chỉ có thiết kế dở (bản nháp), chưa qua.
      final draft = Levels.all[1].presetEvidence!.disconnected;
      store.saveDesign(
        2,
        LevelProgress(savedBeams: draft),
        const {'j_100_300'},
      );
      store
        ..lastLevel = 2
        ..saveCustomLevel(
          _l1.copyWith(id: 9001, isCustom: true, name: 'Cầu của nhóm'),
        )
        ..setProfileName('Cậu Ba Thợ Mộc');
      await store.flush();
      final digest = store.digest();
      await store.close();

      store = await open(); // khởi động lại: mở lại cùng file
      addTearDown(store.close);
      expect(store.backend.name, 'sqlite');
      expect(store.digest(), digest);
      expect(store.progress(1).isCompleted, isTrue, reason: 'màn đã qua');
      expect(store.progress(1).lowestCost, bestCost, reason: 'chi phí thấp nhất');
      expect(store.bestSolution(1).map((b) => b.id), best.map((b) => b.id));
      expect(
        store.bestSolution(1).fold<int>(0, (s, b) => s + b.cost),
        bestCost,
      );
      expect(store.progress(2).isCompleted, isFalse);
      expect(store.progress(2).savedBeams.map((b) => b.id), draft.map((b) => b.id));
      expect(store.splitJoints(2), {'j_100_300'});
      expect(store.lastLevel, 2);
      expect(store.customLevels().map((l) => l.name), ['Cầu của nhóm']);
      expect(store.profileName, 'Cậu Ba Thợ Mộc');
    });

    test('REQ-6 bản nháp đang xây khôi phục đủ thanh khi mở lại màn', () async {
      var store = await open();
      var g = await _newGame(store: store);
      g.play(_l1, showIntro: false);
      g.openLevel(g.levelEntry!);
      g.loadPreset(_l1.presetEvidence!.overBudget, 'nháp');
      final ids = g.beams.map((b) => b.id).toList();
      final cost = g.totalCost;
      g.dispose(); // xả bản nháp xuống kho
      await store.flush();
      await store.close();

      store = await open();
      addTearDown(store.close);
      g = await _newGame(store: store);
      addTearDown(g.dispose);
      g.play(_l1, showIntro: false, resumeDraft: true);
      g.openLevel(g.levelEntry!);
      expect(g.beams.map((b) => b.id), ids);
      expect(g.totalCost, cost);
    });

    test('REQ-6 qua màn bằng GameViewModel: lời giải rẻ nhất giữ lại', () async {
      final store = await Store.open();
      final g = await _newGame(store: store);
      addTearDown(g.dispose);
      g.loadPreset(_l1.presetEvidence!.successful, 'đạt');
      g.runTest();
      for (var i = 0; i < 2400 && g.outcome == null; i++) {
        g.tick(1 / 30);
        if (g.countdown > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
      expect(g.outcome?.passed, isTrue, reason: g.outcome?.reason);
      expect(store.progress(1).isCompleted, isTrue);
      expect(store.progress(1).lowestCost, 984);
      expect(store.bestSolution(1), isNotEmpty);
    });
  });

  // ---------------------------------------------------------------- REQ-7
  group('REQ-7 minh chứng và kiểm tra chi phí từ danh sách thanh', () {
    test('REQ-7 ba thiết kế mẫu: đứt / nối liền vượt ngân sách / thành công', () {
      final ev = _l1.presetEvidence!;
      final dis = Rules.evaluate(_l1, ev.disconnected);
      final over = Rules.evaluate(_l1, ev.overBudget);
      final ok = Rules.evaluate(_l1, ev.successful);
      expect([dis.isContinuous, dis.isWithinBudget, dis.passed], [false, true, false]);
      expect([over.isContinuous, over.isWithinBudget, over.passed], [true, false, false]);
      expect([ok.isContinuous, ok.isWithinBudget, ok.passed], [true, true, true]);
      expect([dis.totalCost, over.totalCost, ok.totalCost], [200, 1304, 984]);
      expect(ok.remainingBudget, 196);
      expect(over.remainingBudget, -124);
    });

    test('REQ-7 tổng chi phí cuối = tổng cột chi phí của danh sách thanh (mọi màn)', () {
      for (final l in Levels.all) {
        final ev = l.presetEvidence!;
        for (final beams in [ev.disconnected, ev.overBudget, ev.successful]) {
          final sums = _sumRows(l, beams);
          expect(Rules.evaluate(l, beams).totalCost, sums.total, reason: l.name);
          expect(sums.base + sums.surcharge, sums.total, reason: l.name);
        }
      }
    });

    testWidgets('REQ-7 Bảng kê vật tư: từng thanh, phụ phí neo và TỔNG khớp HUD', tags: 'widget', (
      tester,
    ) async {
      final rig = await _enter(tester);
      final g = rig.game;
      g.loadPreset(_l1.presetEvidence!.successful, 'đạt');
      await _pumpFor(tester, 250);
      expect(find.text('Còn \$196'), findsOneWidget);
      g.panel = AppPanel.materials;
      await _pumpFor(tester, 450);
      expect(find.text('Bảng kê vật tư'), findsOneWidget);
      final table = find.byType(BeamTable);
      expect(table, findsOneWidget);
      for (final head in ['Điểm nối', 'Vật liệu', 'Chiều dài', 'Giá thanh', 'Phụ phí neo', 'Chi phí']) {
        expect(find.descendant(of: table, matching: find.text(head)), findsOneWidget);
      }
      expect(find.descendant(of: table, matching: find.text('Tổng 8 thanh')), findsOneWidget);
      expect(find.descendant(of: table, matching: find.text('\$984')), findsWidgets,
          reason: 'dòng tổng = 984 = HUD (1180 - 196)');
      await rig.shot(tester, 'req7_bang_ke_vat_tu_thanh_cong');

      // Thiết kế có neo đất: cột phụ phí neo cộng ra đúng tổng.
      g.panel = null;
      await _pumpFor(tester, 400);
      g.clearAll();
      g.connect(_anchor(g.level, 'a_0_2'), Lattice.joint(g.level, 0.5, 2.0));
      g.material = BridgeMaterial.wood;
      g.connect(Lattice.joint(g.level, 0.5, 2.0), Terrain.anchorAt(0.0, 2.6));
      expect(g.totalCost, 142, reason: '50 + (62 + 30 vít)');
      final sums = _sumRows(g.level, g.beams);
      expect([sums.base, sums.surcharge, sums.total], [112, 30, 142]);
      g.panel = AppPanel.materials;
      await _pumpFor(tester, 450);
      expect(find.descendant(of: table, matching: find.text('+\$30')), findsWidgets);
      expect(find.descendant(of: table, matching: find.text('\$142')), findsOneWidget);
      await rig.shot(tester, 'req7_bang_ke_phu_phi_neo');
    });

    testWidgets('REQ-7 bảng kê mở được ngay trên màn xây (chip "Bảng kê" và bảng ngân sách)', tags: 'widget', (
      tester,
    ) async {
      final rig = await _enter(tester);
      final g = rig.game;
      await tester.tap(find.byKey(const ValueKey('open-materials')));
      await _pumpFor(tester, 450);
      expect(g.panel, AppPanel.materials);
      expect(find.text('Chưa có dầm trong thiết kế.'), findsOneWidget);
      g.panel = null;
      await _pumpFor(tester, 400);
      await tester.tap(find.byKey(const ValueKey('budget-pill')));
      await _pumpFor(tester, 450);
      expect(g.panel, AppPanel.materials);
    });
  });

  // ---------------------------------------------------------------- REQ-8
  group('REQ-8 (3D tùy chọn) xe chạy theo đường đã kiểm chứng, xoay cầu khi phát', () {
    testWidgets('REQ-8 xe chạy qua cầu hợp lệ và camera xoay được bằng cử chỉ kéo khi đang phát', tags: 'widget', (
      tester,
    ) async {
      final rig = await _enter(tester);
      final g = rig.game;
      g.loadPreset(_l1.presetEvidence!.successful, 'đạt');
      await _pumpFor(tester, 250);
      await tester.tap(find.text('Chạy thử'));
      await _pumpFor(tester, 150);
      expect(g.sim, isNotNull);
      expect(g.validatedRoute.length, 4, reason: 'xe chạy theo đường đã kiểm chứng');
      await _pumpFor(tester, 1500, stepMs: 100);
      expect(g.countdown, 0);
      final x0 = g.frame!.vehicles.first.x;
      final before = await rig.pixels(tester);
      await rig.shot(tester, 'req8_xe_chay_truoc_khi_xoay');

      await tester.dragFrom(const Offset(450, 200), const Offset(160, -60));
      await _pumpFor(tester, 250);
      expect(g.frame!.vehicles.first.x, greaterThan(x0), reason: 'xe vẫn chạy');
      final after = await rig.pixels(tester);
      var changed = 0;
      for (var i = 0; i < before.length; i += 4) {
        if (before[i] != after[i] || before[i + 1] != after[i + 1]) changed++;
      }
      expect(changed, greaterThan(20000), reason: 'cảnh 3D đã xoay khác hẳn');
      await rig.shot(tester, 'req8_xoay_cau_khi_xe_dang_chay');
      expect(g.sim, isNotNull);
    });

    testWidgets('REQ-8 "Ghế lái" cố định theo xe: kéo ngón tự về Toàn cảnh để xoay cầu', tags: 'widget', (
      tester,
    ) async {
      final rig = await _enter(tester);
      final g = rig.game;
      g.loadPreset(_l1.presetEvidence!.successful, 'đạt');
      await _pumpFor(tester, 250);
      await tester.tap(find.text('Chạy thử'));
      await _pumpFor(tester, 1700, stepMs: 100);
      g.cameraMode = CameraMode.driver;
      await _pumpFor(tester, 200);
      await tester.dragFrom(const Offset(450, 200), const Offset(120, 10));
      await _pumpFor(tester, 200);
      expect(g.cameraMode, CameraMode.overview);
      // Nút camera vẫn đổi được: Toàn cảnh -> Bám xe -> Ghế lái.
      await tester.tap(find.text('Toàn cảnh'));
      await _pumpFor(tester, 150);
      expect(g.cameraMode, CameraMode.follow);
    });
  });

  // -------------------------------------------------------------- REQ-G1..G5
  group('REQ-G1 đa nền tảng', () {
    test('REQ-G1 dự án Flutter có thư mục android và ios, pubspec khai SDK', () {
      expect(Directory('android').existsSync(), isTrue);
      expect(Directory('ios').existsSync(), isTrue);
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('flutter:'));
      expect(pubspec, contains('sqflite'));
    });
  });

  group('REQ-G2 điều hướng giữa các màn', () {
    test('REQ-G2 menu -> bản đồ -> màn chơi -> menu', () async {
      final g = await _newGame();
      addTearDown(g.dispose);
      expect(g.screen, AppScreen.menu);
      g.goTo(AppScreen.map);
      expect(g.screen, AppScreen.map);
      g.play(Levels.all[1], showIntro: false);
      g.openLevel(g.levelEntry!);
      g.goTo(AppScreen.play);
      expect(g.screen, AppScreen.play);
      expect(g.level.id, 2);
      g.panel = AppPanel.pause;
      expect(g.panel, AppPanel.pause);
      g.goTo(AppScreen.menu);
      expect(g.screen, AppScreen.menu);
      expect(g.panel, isNull);
    });
  });

  group('REQ-G3 kiểm tra dữ liệu người dùng nhập', () {
    test('REQ-G3 tên màn: hợp lệ, rỗng, quá ngắn, quá dài, ký tự lạ, biên, trùng', () {
      expect(InputRules.levelName('Cầu Đá Đỏ'), isNull);
      expect(InputRules.levelName('  Cầu   Đá  Đỏ  '), isNull,
          reason: 'khoảng trắng thừa được chuẩn hóa');
      expect(InputRules.normalize('  Cầu   Đá \n Đỏ  '), 'Cầu Đá Đỏ');
      expect(InputRules.levelName(''), contains('trống'));
      expect(InputRules.levelName('    '), contains('trống'));
      expect(InputRules.levelName('ab'), contains('ngắn'));
      expect(InputRules.levelName('abc'), isNull, reason: 'biên dưới: 3');
      expect(InputRules.levelName('a' * 40), isNull, reason: 'biên trên: 40');
      expect(InputRules.levelName('a' * 41), contains('dài quá 1 ký tự'));
      expect(InputRules.levelName('Cầu 😀 vui'), contains('ký tự lạ'));
      expect(InputRules.levelName('Cầu\u0007lạ'), contains('ký tự lạ'));
      expect(InputRules.levelName('Cầu\u200bẩn'), contains('ký tự lạ'));
      expect(InputRules.levelName('<script>x</script>'), contains('ký tự lạ'));
      // Dấu nháy/chấm phẩy là dấu câu thường; SQL luôn chạy bằng tham số nên vô hại.
      expect(InputRules.levelName("x'; DROP TABLE levels;--"), isNull);
      expect(InputRules.levelName('...'), contains('chữ hoặc số'));
      expect(InputRules.levelName('Cầu Đá Đỏ', taken: ['cầu đá đỏ']),
          contains('Đã có màn tên'));
      expect(InputRules.levelName('Cầu Đá Đỏ', taken: ['Màn 1: Khe Vực Hẹp']), isNull);
      // 40 ký tự có dấu và emoji ghép: đếm theo ký tự người đọc, không theo UTF-16.
      expect(InputRules.length('Đ' * 40), 40);
    });

    test('REQ-G3 mô tả, tên cậu thợ, ngân sách, lưới, điểm A/B, xe, số màn', () {
      expect(InputRules.levelDescription(''), isNull, reason: 'mô tả có thể trống');
      expect(InputRules.levelDescription('a' * 160), isNull);
      expect(InputRules.levelDescription('a' * 161), contains('dài quá'));
      expect(InputRules.levelDescription('xin chào 😀'), contains('ký tự lạ'));

      expect(InputRules.profileName('Cậu Ba'), isNull);
      expect(InputRules.profileName(''), contains('trống'));
      expect(InputRules.profileName('A'), contains('ngắn'));
      expect(InputRules.profileName('a' * 24), isNull);
      expect(InputRules.profileName('a' * 25), contains('dài quá'));
      expect(InputRules.profileName('Ba\u{1F600}'), contains('ký tự lạ'));

      expect(InputRules.budget(299), contains('ít nhất'));
      expect(InputRules.budget(300), isNull);
      expect(InputRules.budget(4500), isNull);
      expect(InputRules.budget(4501), contains('tối đa'));

      expect(InputRules.grid(4, 6), contains('rộng'));
      expect(InputRules.grid(5, 5), isNull);
      expect(InputRules.grid(12, 7), isNull);
      expect(InputRules.grid(13, 7), contains('rộng'));
      expect(InputRules.grid(6, 8), contains('cao'));

      final a = _anchor(_l1, 'a_0_2');
      final b = _anchor(_l1, 'a_4_2');
      expect(InputRules.endpoints(a, b, width: 5, height: 5), isNull);
      expect(InputRules.endpoints(null, null, width: 5, height: 5), contains('Chưa đặt'));
      expect(InputRules.endpoints(null, b, width: 5, height: 5), contains('Thiếu điểm A'));
      expect(InputRules.endpoints(a, null, width: 5, height: 5), contains('Thiếu điểm B'));
      expect(InputRules.endpoints(b, a, width: 5, height: 5), contains('bên phải'));
      expect(InputRules.endpoints(a, b, width: 3, height: 5), contains('ngoài bản vẽ'));
      final near = a.copyWith(x: 1.0, id: 'a_1_2');
      expect(InputRules.endpoints(a, near, width: 5, height: 5), contains('gần quá'));

      expect(InputRules.customLevelCount(11, isNew: true), isNull);
      expect(InputRules.customLevelCount(12, isNew: true), contains('đầy'));
      expect(InputRules.customLevelCount(12, isNew: false), isNull);
    });

    test('REQ-G3 lớp lưu trữ kiểm lại, không tin giao diện', () async {
      final store = await Store.open();
      Level custom({
        String name = 'Cầu của nhóm',
        int id = 7001,
        int budget = 1000,
        String? description,
      }) => _l1.copyWith(
        id: id,
        isCustom: true,
        name: name,
        budget: budget,
        description: description ?? 'Mô tả ngắn',
      );

      store.saveCustomLevel(custom());
      expect(store.customLevels().single.name, 'Cầu của nhóm');

      void rejects(Level l, String field) {
        expect(
          () => store.saveCustomLevel(l),
          throwsA(
            isA<InputRejected>().having(
              (e) => e.issues.map((i) => i.field),
              'field',
              contains(field),
            ),
          ),
        );
      }

      rejects(custom(name: '   ', id: 7002), 'name');
      rejects(custom(name: 'x' * 41, id: 7003), 'name');
      rejects(custom(name: 'Cầu 😀', id: 7004), 'name');
      rejects(custom(name: 'cầu CỦA nhóm', id: 7005), 'name'); // trùng tên
      rejects(custom(name: 'Màn 1: Khe Vực Hẹp', id: 7006), 'name'); // trùng màn có sẵn
      rejects(custom(name: 'Cầu hai', id: 7007, budget: 100), 'budget');
      rejects(custom(name: 'Cầu hai', id: 7008, budget: 9999), 'budget');
      rejects(
        custom(name: 'Cầu hai', id: 7009, description: 'a' * 200),
        'description',
      );
      rejects(
        _l1.copyWith(
          id: 7010,
          isCustom: true,
          name: 'Cầu hai',
          anchors: [for (final a in _l1.anchors) if (!a.isEnd) a],
        ),
        'endpoints',
      );
      // Sửa lại chính màn đã có (cùng id) thì tên của nó không bị coi là trùng.
      store.saveCustomLevel(custom(budget: 1100));
      expect(store.customLevels().single.budget, 1100);
      // Chuẩn hóa tên khi lưu.
      store.saveCustomLevel(custom(name: '  Cầu   hai  ', id: 7011));
      expect(store.customLevels().map((l) => l.name), contains('Cầu hai'));
      // Giới hạn số màn tự tạo.
      for (var i = 0; store.customLevels().length < InputRules.maxCustomLevels; i++) {
        store.saveCustomLevel(custom(name: 'Cầu số ${100 + i}', id: 7100 + i));
      }
      rejects(custom(name: 'Cầu thừa', id: 7999), 'count');
      // Tên cậu thợ.
      expect(() => store.setProfileName('  '), throwsA(isA<InputRejected>()));
      expect(() => store.setProfileName('x' * 30), throwsA(isA<InputRejected>()));
      expect(store.setProfileName('  Cậu   Tư '), 'Cậu Tư');
      expect(store.profileName, 'Cậu Tư');
    });

    testWidgets('REQ-G3 trình chỉnh màn: lỗi hiện ngay tại ô nhập, nút Lưu bị vô hiệu', tags: 'widget', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(2712, 1220);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final game = await _newGame();
      addTearDown(game.dispose);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: XuongCauApp(game: game),
        ),
      );
      await _pumpFor(tester, 700);
      game.editing = null;
      game.panel = AppPanel.editor;
      await _pumpFor(tester, 600);
      expect(find.text('Thiết kế màn chơi'), findsOneWidget);

      final nameField = find.byType(EditableText).first;
      bool saveEnabled() =>
          tester.widget<WesternChip>(_chipText('Lưu & chơi')).enabled;
      expect(saveEnabled(), isTrue, reason: 'tên mặc định hợp lệ');

      await tester.enterText(nameField, '');
      await _pumpFor(tester, 100);
      expect(find.byKey(const ValueKey('error-Tên màn')), findsOneWidget);
      expect(find.textContaining('còn trống trơn'), findsWidgets);
      expect(saveEnabled(), isFalse);

      await tester.enterText(nameField, 'a' * 55);
      await _pumpFor(tester, 100);
      expect(find.textContaining('dài quá 15 ký tự'), findsWidgets);
      expect(find.text('55/40'), findsOneWidget);
      expect(saveEnabled(), isFalse);

      await tester.enterText(nameField, 'Cầu 😀');
      await _pumpFor(tester, 100);
      expect(find.textContaining('ký tự lạ'), findsWidgets);
      expect(saveEnabled(), isFalse);

      await tester.enterText(nameField, 'Cầu Hợp Lệ');
      await _pumpFor(tester, 100);
      expect(find.byKey(const ValueKey('error-Tên màn')), findsNothing);
      expect(saveEnabled(), isTrue);

      // Tên trùng màn có sẵn.
      await tester.enterText(nameField, 'Màn 1: Khe Vực Hẹp');
      await _pumpFor(tester, 100);
      expect(find.textContaining('Đã có màn tên'), findsWidgets);
      expect(saveEnabled(), isFalse);
      await tester.enterText(nameField, '');
      await _pumpFor(tester, 100);
      await tester.tap(_chipText('Lưu & chơi'), warnIfMissed: false);
      await _pumpFor(tester, 200);
      expect(game.customLevels, isEmpty, reason: 'không lưu khi còn lỗi');

      final img = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await img.toImage(pixelRatio: 1.5);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final dir = previewDir('spec');
        File('${dir.path}/reqg3_trinh_chinh_man_loi_nhap.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    });

    testWidgets('REQ-G3 Cài đặt: "Tên cậu thợ" kiểm tra tại chỗ rồi lưu vào Hồ sơ', tags: 'widget', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(2712, 1220);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final game = await _newGame();
      addTearDown(game.dispose);
      await tester.pumpWidget(XuongCauApp(game: game));
      await _pumpFor(tester, 700);
      game.panel = AppPanel.settings;
      await _pumpFor(tester, 600);
      final field = find.byType(EditableText);
      expect(field, findsOneWidget);
      await tester.ensureVisible(field);
      await _pumpFor(tester, 100);
      await tester.enterText(field, 'x');
      await _pumpFor(tester, 100);
      expect(find.textContaining('ngắn quá'), findsOneWidget);
      expect(tester.widget<WesternChip>(_chipText('Lưu tên')).enabled, isFalse);
      await tester.enterText(field, 'Cậu Ba Mộc');
      await _pumpFor(tester, 100);
      expect(tester.widget<WesternChip>(_chipText('Lưu tên')).enabled, isTrue);
      await tester.tap(_chipText('Lưu tên'));
      await _pumpFor(tester, 200);
      expect(game.store.profileName, 'Cậu Ba Mộc');
      expect(find.text('Đã lưu tên: Cậu Ba Mộc'), findsOneWidget);
    });
  });

  group('REQ-G4 lưu cục bộ bằng SQLite', () {
    test('REQ-G4 schema có đủ bảng, tùy chọn khôi phục sau khi mở lại file', () async {
      final temp = await Directory.systemTemp.createTemp('xc-spec-g4-');
      addTearDown(() => temp.delete(recursive: true));
      final path = p.join(temp.path, kDatabaseFile);
      Future<Store> open() async => Store.open(
        backend: await SqliteStoreBackend.open(
          factory: databaseFactoryFfi,
          path: path,
        ),
        migrateLegacy: false,
      );
      var store = await open();
      store
        ..music = false
        ..musicVolume = 0.31
        ..vibration = false
        ..buildMode = BuildMode.expert;
      await store.close();
      store = await open();
      addTearDown(store.close);
      expect(store.music, isFalse);
      expect(store.musicVolume, 0.31);
      expect(store.vibration, isFalse);
      expect(store.buildMode, BuildMode.expert);
      expect(kTables, containsAll(['settings', 'level_progress', 'saved_designs', 'best_solutions', 'custom_levels']));
      expect(kTables.length, 12);
    });
  });

  group('REQ-G5 dữ liệu mẫu trên một thiết bị', () {
    test('REQ-G5 nạp hồ sơ mẫu rồi xóa dữ liệu chơi', () async {
      final store = await Store.open();
      expect(store.canLoadSampleProfile, isTrue);
      await store.loadSampleProfile();
      expect(store.sampleProfileName, 'Cậu thợ Mẫu');
      expect(store.canLoadSampleProfile, isFalse);
      expect(store.progress(1).isCompleted, isTrue);
      expect(store.bestSolution(1), isNotEmpty);
      expect(store.totalRuns, greaterThan(0));
      await store.clearProgress();
      expect(store.progress(1).isCompleted, isFalse);
      expect(store.canLoadSampleProfile, isTrue);
    });
  });
}
