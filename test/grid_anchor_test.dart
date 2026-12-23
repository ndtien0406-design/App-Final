// Hành vi mặc định: đầu thanh chỉ rơi vào giao điểm lưới hoặc neo cố định, không
// còn neo tự do trên địa hình (Terrain.freeAnchoring = false). Kiểm cả 12 màn
// vẫn có lời giải, dữ liệu đã lưu có neo `t_*` nạp an toàn, tổng chi phí chỉ là
// giá từng thanh.
@Tags(['fast'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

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

bool _onNode(Level level, double x, double y) {
  final steppedX = ((x / Lattice.step).round() * Lattice.step - x).abs() < 1e-6;
  final steppedY = ((y / Lattice.step).round() * Lattice.step - y).abs() < 1e-6;
  if (steppedX && steppedY) return true;
  return level.anchors.any(
        (a) => (a.x - x).abs() < 1e-6 && (a.y - y).abs() < 1e-6,
      ) ||
      Lattice.points(level).any(
        (p) => (p.x - x).abs() < 1e-6 && (p.y - y).abs() < 1e-6,
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('mặc định: neo tự do trên địa hình tắt, chỉ-lưới bật', () {
    expect(Terrain.freeAnchoring, isFalse);
    expect(EditOps.gridOnly, isTrue);
    final l1 = Levels.all[0];
    expect(Terrain.nearest(l1, 0.0, 2.6), isNull);
    expect(Terrain.isAnchor(Terrain.anchorAt(0.0, 2.6)), isFalse);
    // Id t_* không được phân giải thành neo.
    final b = Beam(id: 'b', fromId: 'a_0_2', toId: 't_0_260', length: 1, cost: 1);
    final full = Lattice.resolve(l1, [b]);
    expect(full.anchors.any((a) => a.id == 't_0_260'), isFalse);
    expect(Lattice.resolvable(l1, [b]), isEmpty);
  });

  test('kiểm tra không xuyên đất vẫn bật khi neo tự do tắt', () {
    final l1 = Levels.all[0];
    // Khớp lưới nằm trong bờ trái: bị từ chối.
    final from = Lattice.joint(l1, 0.5, 2.0);
    final buried = Lattice.joint(l1, -0.5, 3.0);
    final c = Rules.validate(from, buried, const [], l1, BridgeMaterial.wood);
    expect(c.allowed, isFalse);
    expect(c.errorCode, anyOf('JOINT_IN_TERRAIN', 'OBSTACLE_INTERSECTION', 'OUT_OF_AREA'));
    // Thanh nối nút lưới xuyên qua bờ: bị từ chối với lý do "đâm vào đất".
    expect(
      Terrain.segmentBuried(l1, 0.0, 2.0, -0.5, 4.0),
      isTrue,
    );
  });

  for (final level in Levels.all) {
    test('màn ${level.id}: lời giải mẫu chỉ dùng neo cố định + nút lưới và vẫn thắng', () {
      final beams = level.presetEvidence!.successful;
      for (final b in beams) {
        expect(b.fromId.startsWith('t_'), isFalse);
        expect(b.toId.startsWith('t_'), isFalse);
      }
      final full = Lattice.resolve(level, beams);
      for (final b in beams) {
        for (final id in [b.fromId, b.toId]) {
          final a = full.anchors.firstWhere((x) => x.id == id);
          expect(_onNode(level, a.x, a.y), isTrue, reason: '$id ngoài lưới');
        }
      }
      // Tổng chi phí = tổng giá từng thanh (không phụ phí neo).
      for (final b in beams) {
        expect(
          b.cost,
          Geometry.beamCost(b.length, level.unitRate, b.material),
          reason: '${level.name}: ${b.id}',
        );
      }
      final r = Rules.evaluate(level, beams);
      expect(r.canRun, isTrue, reason: '${level.name}: ${r.unmetReason}');
      var i = 0;
      final sim = Simulation(level, beams);
      while (!sim.reachedEnd && !sim.failed && i++ < 100) {
        sim.step(0.25);
      }
      expect(sim.reachedEnd, isTrue, reason: '${level.name} ${sim.failureReason}');
    });

    test('màn ${level.id}: neo cố định không nằm trong đất/đá/nước', () {
      for (final a in level.anchors) {
        if (a.isStart || a.isEnd) continue;
        expect(
          Terrain.isInside(level, a.x, a.y, tol: 0.2),
          isFalse,
          reason: '${level.name}: ${a.id} nằm trong đất',
        );
      }
    });
  }

  group('dữ liệu đã lưu có neo t_*', () {
    test('nạp bản nháp: đổi sang neo cố định gần nhất, bỏ thanh không khớp, có lời nhắn', () async {
      final game = await _newGame();
      addTearDown(game.dispose);
      final lv = Levels.all[4]; // màn 5: không có hướng dẫn tự dọn cầu
      Beam mk(String id, String a, String b, double len) => Beam(
        id: id,
        fromId: a,
        toId: b,
        length: len,
        cost: 80,
        material: BridgeMaterial.wood,
      );
      final saved = [
        mk('s1', 'a_0_3', 'j_50_300', 0.5),
        // Neo đất tự do cũ ở (0, 3.6): gần neo cố định a_0_4 nhất.
        mk('s2', 'j_50_300', 't_0_360', 0.78),
        // Neo đất ở xa mọi neo cố định: bị bỏ, không làm hỏng cả bản nháp.
        mk('s3', 'j_50_300', 't_400_900', 9),
      ];
      game.store.saveDesign(lv.id, LevelProgress(savedBeams: saved), const []);
      game.play(lv, showIntro: false, resumeDraft: true);
      game.openLevel(game.levelEntry!);
      expect(game.beams.length, 2);
      expect(game.beams.any((b) => b.toId == 'a_0_4' || b.fromId == 'a_0_4'), isTrue);
      expect(game.beams.any((b) => b.fromId.startsWith('t_') || b.toId.startsWith('t_')), isFalse);
      expect(game.message, contains('neo cố định'));
      expect(() => Rules.evaluate(game.level, game.beams), returnsNormally);
    });

    test('lời giải kỷ lục có t_* không làm báo cáo hỏng', () {
      final l1 = Levels.all[0];
      final beams = [
        Beam(id: 'r1', fromId: 'a_0_2', toId: 'j_50_200', length: 0.5, cost: 50),
        Beam(id: 'r2', fromId: 'j_50_200', toId: 't_0_260', length: 0.78, cost: 92),
      ];
      final ok = Lattice.resolvable(l1, beams);
      expect(ok.map((b) => b.id), ['r1']);
      expect(() => Rules.evaluate(l1, ok), returnsNormally);
    });
  });

  test('cầu đang xây dùng neo cố định: tổng chi phí = tổng giá từng thanh', () async {
    final game = await _newGame();
    addTearDown(game.dispose);
    game.material = BridgeMaterial.wood;
    final a3 = game.level.anchors.firstWhere((a) => a.id == 'a_0_3');
    final snap = game.snapAt(0.55, 2.1, from: a3, radius: 0.3);
    expect(snap.anchor.id, Lattice.id(0.5, 2.0));
    expect(game.commitConnect(a3, snap), isTrue);
    final sum = game.beams.fold<int>(0, (s, b) => s + b.cost);
    expect(game.totalCost, sum);
    expect(
      game.beams.first.cost,
      Geometry.beamCost(game.beams.first.length, game.level.unitRate, BridgeMaterial.wood),
    );
  });
}
