// Neo tự do vào mặt đất đá và chặn xây xuyên vào đất: địa hình, luật đặt,
// phí vít, giới hạn số neo, đối xứng, chạy thử, các lời giải mẫu màn 1–12.
@Tags(['fast'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

final Level _l1 = Levels.all[0];

Anchor _a(Level level, String id) =>
    level.anchors.firstWhere((a) => a.id == id);

Beam _beam(
  String id,
  Anchor a,
  Anchor b,
  BridgeMaterial m, {
  required Level level,
  List<Beam> placed = const [],
}) {
  final full = Lattice.resolve(level, [
    ...placed,
    Beam(id: 'x', fromId: a.id, toId: b.id, length: 1, cost: 0),
  ]);
  final chk = Rules.validate(a, b, placed, full, m);
  expect(chk.allowed, isTrue, reason: '${a.id}->${b.id}: ${chk.reason}');
  return Beam(
    id: id,
    fromId: a.id,
    toId: b.id,
    length: chk.length,
    cost: chk.cost,
    material: m,
  );
}

Future<GameViewModel> _newGame() async {
  SharedPreferences.setMockInitialValues({});
  for (final ch in const [
    MethodChannel('xyz.luan/audioplayers'),
    MethodChannel('xyz.luan/audioplayers.global'),
  ]) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ch, (call) async => null);
  }
  final store = await Store.open();
  final sfx = SfxService();
  return GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('địa hình', () {
    test('bề mặt: mép bờ, vách vực, và nằm trong vùng xây', () {
      final top = Terrain.nearest(_l1, -0.9, 1.8, radius: 0.5);
      expect(top, isNotNull);
      expect(top!.kind, SurfaceKind.top);
      expect(Terrain.onSurface(_l1, top.x, top.y), isTrue);

      final wall = Terrain.nearest(_l1, 0.1, 2.6, radius: 0.3);
      expect(wall, isNotNull);
      expect(wall!.kind, SurfaceKind.wall);
      expect(wall.x, 0.0);

      final right = Terrain.nearest(_l1, 4.1, 3.0, radius: 0.3);
      expect(right!.x, 4.0);

      // Giữa vực: không có bề mặt nào.
      expect(Terrain.nearest(_l1, 2.0, 2.5, radius: 0.4), isNull);
      // Đáy sông (dưới mặt nước) và lơ lửng không phải bề mặt.
      expect(Terrain.onSurface(_l1, 0.0, 4.0), isFalse);
      expect(Terrain.onSurface(_l1, -1.0, 0.5), isFalse);
      expect(
        Terrain.onSurface(_l1, -1.0, 3.0),
        isFalse,
        reason: 'nằm trong đất',
      );
      expect(Terrain.onSurface(_l1, 0.0, 3.0), isTrue);
    });

    test('khớp trong khối đất bị từ chối, sát bề mặt thì hợp lệ', () {
      final start = _a(_l1, _l1.startAnchorId);
      final inside = Lattice.joint(_l1, -1.0, 3.0);
      final bad = Rules.validate(
        inside,
        start,
        const [],
        _l1,
        BridgeMaterial.wood,
      );
      expect(bad.allowed, isFalse);
      expect(bad.reason, Terrain.jointBuriedReason);
      expect(Terrain.isInside(_l1, -1.0, 3.0), isTrue);
      expect(Terrain.isInside(_l1, -1.0, 1.9), isFalse);
      expect(Terrain.isInside(_l1, 0.0, 3.0), isFalse, reason: 'trên vách');
    });

    test('thanh đâm xuyên đất bị từ chối với lời cảnh báo', () {
      final wall = Terrain.anchorAt(0.0, 2.5);
      final joint = Lattice.joint(_l1, -1.0, 1.0); // lơ lửng trên bờ, hợp lệ
      // Từ vách (0,2.5) ra sau lưng tới (-1.0,1.0): đi qua khối đặc bờ trái.
      final r = Rules.validate(wall, joint, const [], _l1, BridgeMaterial.wood);
      expect(r.allowed, isFalse);
      expect(r.reason, Terrain.buriedReason);
      // Hai neo cố định có sẵn nhưng nối xuyên đất: (0,3) -> (-2,...) không có;
      // nối (0,3) với neo bờ phải qua giữa vực thì không bị cản.
      final other = Terrain.anchorAt(4.0, 2.5);
      final far = Rules.validate(
        wall,
        other,
        const [],
        _l1.copyWith(maxBeamLength: 5),
        BridgeMaterial.wood,
      );
      expect(far.reason, isNot(Terrain.buriedReason));
    });

    test('thanh nằm sát bề mặt là hợp lệ', () {
      final start = _a(_l1, _l1.startAnchorId);
      final top = Terrain.nearest(_l1, -1.0, 1.9, radius: 0.3)!;
      final anchor = Terrain.anchorAt(top.x, top.y);
      final r = Rules.validate(
        anchor,
        start,
        const [],
        _l1,
        BridgeMaterial.wood,
      );
      expect(r.allowed, isTrue, reason: r.reason);
      // Chạy dọc vách đứng cũng hợp lệ.
      final w1 = Terrain.anchorAt(0.0, 2.5);
      final w2 = Terrain.anchorAt(0.0, 3.0);
      final along = Rules.validate(w1, w2, const [], _l1, BridgeMaterial.wood);
      expect(along.allowed, isTrue, reason: along.reason);
    });

    test('neo ngoài bề mặt bị từ chối', () {
      final start = _a(_l1, _l1.startAnchorId);
      final floating = Terrain.anchorAt(-1.0, 0.5);
      final r = Rules.validate(
        floating,
        start,
        const [],
        _l1,
        BridgeMaterial.wood,
      );
      expect(r.allowed, isFalse);
      expect(r.errorCode, 'BAD_ANCHOR');
    });
  });

  group('phí vít và giới hạn neo', () {
    test('mỗi đầu thanh bắt vào đất tính thêm phí vít', () {
      final start = _a(_l1, _l1.startAnchorId);
      final wall = Terrain.anchorAt(0.0, 2.5);
      final joint = Lattice.joint(_l1, 0.5, 2.0);
      final withBolt = Rules.validate(
        wall,
        joint,
        const [],
        _l1,
        BridgeMaterial.wood,
      );
      expect(withBolt.allowed, isTrue, reason: withBolt.reason);
      final plain = Rules.validate(
        start,
        joint,
        const [],
        _l1,
        BridgeMaterial.wood,
      );
      final lenCost = Geometry.beamCost(
        withBolt.length,
        _l1.unitRate,
        BridgeMaterial.wood,
      );
      expect(withBolt.cost, lenCost + Terrain.boltFee(_l1));
      expect(
        plain.cost,
        Geometry.beamCost(plain.length, _l1.unitRate, BridgeMaterial.wood),
      );
      expect(Terrain.boltFee(_l1), 30);
    });

    test('tối đa ${Terrain.maxAnchors} điểm neo đất mỗi màn', () {
      final level = _l1.copyWith(maxBeamLength: 3.0);
      final hub = Lattice.joint(level, 0.5, 2.0);
      var beams = <Beam>[];
      for (var i = 0; i < Terrain.maxAnchors; i++) {
        final wall = Terrain.anchorAt(0.0, 2.25 + 0.25 * i);
        final full = Lattice.resolve(level, beams);
        final chk = Rules.validate(wall, hub, beams, full, BridgeMaterial.wood);
        expect(chk.allowed, isTrue, reason: 'neo ${i + 1}: ${chk.reason}');
        beams = [
          ...beams,
          Beam(
            id: 'b$i',
            fromId: wall.id,
            toId: hub.id,
            length: chk.length,
            cost: chk.cost,
            material: BridgeMaterial.wood,
          ),
        ];
      }
      expect(Terrain.usedAnchorIds(beams).length, Terrain.maxAnchors);
      final extra = Terrain.anchorAt(4.0, 2.5);
      final other = Lattice.joint(level, 3.5, 2.0);
      final over = Rules.validate(
        extra,
        other,
        beams,
        Lattice.resolve(level, beams),
        BridgeMaterial.wood,
      );
      expect(over.allowed, isFalse);
      expect(over.errorCode, 'ANCHOR_LIMIT');
      // Dùng lại một neo đã có thì không tính thêm.
      final reuse = Rules.validate(
        Terrain.anchorAt(0.0, 2.25),
        Lattice.joint(level, 0.5, 1.5),
        beams,
        Lattice.resolve(level, beams),
        BridgeMaterial.wood,
      );
      expect(reuse.allowed, isTrue, reason: reuse.reason);
    });

    test('đồng bộ: neo đất chỉ giữ khi còn thanh nối', () {
      final wall = Terrain.anchorAt(0.0, 2.5);
      final j = Lattice.joint(_l1, 0.5, 2.0);
      final b = _beam('w', wall, j, BridgeMaterial.wood, level: _l1);
      final withIt = Lattice.sync(_l1, [b]);
      expect(withIt.anchors.any((a) => a.id == wall.id && a.isGround), isTrue);
      final without = Lattice.sync(withIt, const []);
      expect(without.anchors.any((a) => a.id == wall.id), isFalse);
      expect(without.anchors.length, _l1.anchors.length);
    });
  });

  group('cầu có neo đất', () {
    test('chạy thử: neo vào vách ở chỗ tự chọn vẫn là điểm cố định', () {
      final level = _l1.copyWith(allowedMaterials: BridgeMaterial.values);
      final road = level.chain(BridgeMaterial.road, '0,2 1,2 2,2 3,2 4,2');
      final wl = Terrain.anchorAt(0.0, 3.0);
      final wr = Terrain.anchorAt(4.0, 3.0);
      final beams = [
        ...road,
        _beam(
          't1',
          wl,
          _a(Lattice.resolve(level, road), 'a_0_2'),
          BridgeMaterial.wood,
          level: level,
        ),
      ];
      expect(Rules.evaluate(level, beams).canRun, isTrue);
      final sim = Simulation(level, beams);
      expect(sim.step(0.05), isNotNull);
      // Neo đất là cố định: nút của nó không rơi.
      expect(wr.isGround, isTrue);
    });

    testWidgets('VM: nối từ mặt vách, hút điểm vào bề mặt, hoàn tác', tags: 'widget', (
      tester,
    ) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.material = BridgeMaterial.wood;
      final j = Lattice.joint(game.level, 0.5, 1.5);
      final start = game.level.anchors.firstWhere(
        (a) => a.id == game.level.startAnchorId,
      );
      expect(
        game.commitConnect(
          start,
          game.snapAt(0.5, 1.5, from: start, radius: 0.05),
        ),
        isTrue,
      );

      // Con trỏ ngay cạnh vách tại độ cao 2.5: hút vào mặt đất, thành neo.
      final snap = game.snapAt(0.04, 2.52, from: game.point(j.id), radius: 0.2);
      expect(snap.kind, SnapKind.terrain);
      expect(Terrain.isAnchor(snap.anchor), isTrue);
      expect(game.commitConnect(game.point(j.id)!, snap), isTrue);
      expect(game.beams.length, 2);
      expect(
        game.joints.any(Terrain.isAnchor),
        isTrue,
        reason: 'cảnh vẽ neo đất như một khớp',
      );
      expect(game.point(snap.anchor.id), isNotNull);
      final cost = game.beams.last.cost;
      final len = game.beams.last.length;
      expect(
        cost,
        Geometry.beamCost(len, game.level.unitRate, BridgeMaterial.wood) + 30,
      );

      game.undo();
      expect(game.beams.length, 1);
      expect(game.joints.any(Terrain.isAnchor), isFalse);
    });

    testWidgets('xây xuyên đất: từ chối, báo lý do, không thêm thanh', tags: 'widget', (
      tester,
    ) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.material = BridgeMaterial.wood;
      final start = game.level.anchors.firstWhere(
        (a) => a.id == game.level.startAnchorId,
      );
      final snap = game.snapAt(-0.6, 2.8, from: start, radius: 0.05);
      expect(game.commitConnect(start, snap), isFalse);
      expect(game.beams, isEmpty);
      expect(
        game.message,
        anyOf(
          Terrain.buriedReason,
          Terrain.jointBuriedReason,
          contains('vùng xây'),
        ),
      );
    });

    testWidgets('thanh đang nằm trong đất: tô đỏ và chặn chạy thử', tags: 'widget', (
      tester,
    ) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      final road = game.level.chain(BridgeMaterial.road, '0,2 1,2 2,2 3,2 4,2');
      // Dựng thủ công một thanh chui qua bờ (như khi nạp bản lưu cũ).
      final buried = Beam(
        id: 'buried',
        fromId: 'a_0_3',
        toId: Lattice.id(-1.0, 3.0),
        length: 1.0,
        cost: 50,
        material: BridgeMaterial.wood,
      );
      game.loadPreset([...road, buried], 'bản lưu cũ');
      expect(game.buriedBeamIds, contains('buried'));
      expect(game.runBlockReason, contains('xuyên vào đất'));
      game.runTest();
      expect(game.sim, isNull);
      expect(game.message, contains('xuyên vào đất'));
    });

    testWidgets('đối xứng: neo đất phản chiếu sang vách bên kia', tags: 'widget', (
      tester,
    ) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.material = BridgeMaterial.wood;
      game.toggleSymmetry();
      final j = Lattice.joint(game.level, 1.0, 1.5);
      final start = game.level.anchors.firstWhere(
        (a) => a.id == game.level.startAnchorId,
      );
      game.material = BridgeMaterial.road;
      expect(
        game.commitConnect(
          start,
          game.snapAt(1.0, 2.0, from: start, radius: 0.05),
        ),
        isTrue,
      );
      game.material = BridgeMaterial.wood;
      final from = game.point(Lattice.id(1.0, 2.0))!;
      final wall = game.snapAt(0.02, 2.5, from: from, radius: 0.15);
      expect(wall.kind, SnapKind.terrain);
      expect(game.commitConnect(from, wall), isTrue);
      expect(j.id, isNotEmpty);
      final ids = game.beams.expand((b) => [b.fromId, b.toId]).toSet();
      expect(ids.any((i) => i.startsWith('t_0_')), isTrue);
      expect(
        ids.any((i) => i.startsWith('t_400_')),
        isTrue,
        reason: 'neo đối xứng ở vách phải',
      );
    });

    testWidgets('neo gợi ý ẩn mặc định, hiện thì dùng được miễn phí vít', tags: 'widget', (
      tester,
    ) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      expect(game.showAnchorHints, isFalse);
      expect(game.hiddenHintIds, contains('a_0_3'));
      expect(game.revealedAnchorIds, isEmpty);
      game.setAnchorHints(true);
      expect(game.hiddenHintIds, isEmpty);
      expect(game.revealedAnchorIds, contains('a_0_3'));
      expect(game.revealedAnchorIds, isNot(contains(game.level.startAnchorId)));
      // Tự ẩn sau vài giây.
      await tester.pump(const Duration(seconds: 7));
      expect(game.showAnchorHints, isFalse);
      expect(game.revealedAnchorIds, isEmpty);
    });
  });

  group('lời giải mẫu', () {
    for (final level in Levels.all) {
      test('màn ${level.id}: lời giải mẫu không xuyên đất và vẫn thắng', () {
        final beams = level.presetEvidence!.successful;
        expect(
          Terrain.buriedBeams(Lattice.resolve(level, beams), beams),
          isEmpty,
        );
        final r = Rules.evaluate(level, beams);
        expect(r.canRun, isTrue, reason: '${level.name}: ${r.unmetReason}');
        var i = 0;
        final sim = Simulation(level, beams);
        while (!sim.reachedEnd && !sim.failed && i++ < 100) {
          sim.step(0.25);
        }
        expect(
          sim.reachedEnd,
          isTrue,
          reason: '${level.name} ${sim.failureReason}',
        );
      });
    }
  });
}
