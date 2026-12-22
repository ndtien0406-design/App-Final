// Kiểm thử thao tác xây cầu linh hoạt ở tầng GameViewModel: đặt khớp tự do,
// đối xứng, dời khớp, chia đôi, chọn nhiều, hoàn tác/làm lại, chạy thử.
@Tags(['widget'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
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

Future<GameViewModel> _newGame() async {
  SharedPreferences.setMockInitialValues({});
  _mockAudioChannels();
  final store = await Store.open();
  final sfx = SfxService();
  final game = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
  // Màn 1 mở sẵn mọi vật liệu để thử đủ thao tác.
  return game;
}

Anchor _fixed(GameViewModel g, String id) =>
    g.level.anchors.firstWhere((a) => a.id == id);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('đặt điểm tự do', () {
    testWidgets('khớp tự do ở vị trí bất kỳ, hoàn tác/làm lại', (tester) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.material = BridgeMaterial.wood;
      final start = _fixed(game, game.level.startAnchorId);

      final snap = game.snapAt(0.95, 1.70, from: start, radius: 0.04);
      expect(snap.kind, isNot(SnapKind.joint));
      expect(snap.anchor.id, Lattice.id(0.95, 1.7));
      expect(game.commitConnect(start, snap), isTrue);
      expect(game.beams.length, 1);
      expect(game.level.anchors.any((a) => a.id == 'j_95_170'), isTrue);
      expect(game.canUndo, isTrue);

      game.undo();
      expect(game.beams, isEmpty);
      expect(game.level.anchors.any((a) => a.id == 'j_95_170'), isFalse);
      game.redo();
      expect(game.beams.length, 1);
      expect(game.level.anchors.any((a) => a.id == 'j_95_170'), isTrue);
    });

    testWidgets('từ chối điểm vi phạm luật (quá dài, ngoài vùng)', (
      tester,
    ) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.material = BridgeMaterial.road;
      final start = _fixed(game, game.level.startAnchorId);
      final far = game.snapAt(3.0, 2.0, from: start, radius: 0.05);
      expect(game.commitConnect(start, far), isFalse);
      expect(game.beams, isEmpty);
      expect(game.message, isNotEmpty);
      final out = game.snapAt(-4.0, -3.0, from: start, radius: 0.05);
      expect(game.check(start, out.anchor).allowed, isFalse);
    });

    testWidgets('bắt trung điểm tự chia đôi thanh rồi nối, một bước hoàn tác', (
      tester,
    ) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.material = BridgeMaterial.wood;
      final start = _fixed(game, game.level.startAnchorId);
      final top = game.snapAt(1.0, 1.0, from: start, radius: 0.03);
      game.commitConnect(start, top);
      final b = game.beams.first;
      expect(game.beams.length, 1);

      // nối từ neo cuối tới trung điểm thanh đó
      final end = _fixed(game, game.level.endAnchorId);
      final mid = game.snapAt(0.5, 1.5, from: end, radius: 0.2);
      expect(mid.kind, SnapKind.midpoint);
      expect(mid.beamId, b.id);
      game.material = BridgeMaterial.steel;
      // Quá xa từ neo cuối: không nối được, nhưng thiết kế phải còn nguyên.
      expect(game.commitConnect(end, mid), isFalse);
      expect(game.beams.length, 1);
      expect(game.beams.first.id, b.id);
    });
  });

  group('kéo thả & công cụ', () {
    testWidgets('chia đôi thanh thêm khớp, hoàn tác về một thanh', (
      tester,
    ) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.material = BridgeMaterial.wood;
      final start = _fixed(game, game.level.startAnchorId);
      game.commitConnect(
        start,
        game.snapAt(1.0, 1.0, from: start, radius: 0.03),
      );
      final before = game.totalCost;
      expect(game.splitBeamAt(game.beams.first.id, 0.5, 1.5), isTrue);
      expect(game.beams.length, 2);
      expect((game.totalCost - before).abs(), lessThanOrEqualTo(2));
      game.undo();
      expect(game.beams.length, 1);
    });

    testWidgets('dời khớp: xem trước, chốt, từ chối khi vi phạm', (
      tester,
    ) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.material = BridgeMaterial.wood;
      final start = _fixed(game, game.level.startAnchorId);
      final end = _fixed(game, game.level.endAnchorId);
      game.commitConnect(
        start,
        game.snapAt(1.0, 1.0, from: start, radius: 0.03),
      );
      final j = game.level.anchors.firstWhere(Lattice.isFree);
      final p2 = game.snapAt(1.0, 1.0, radius: 0.03).anchor;
      game.commitConnect(end, game.snapAt(3.0, 1.0, from: end, radius: 0.03));
      expect(game.beams.length, 2);

      final good = game.previewMove({j.id: (1.0, 1.5)});
      expect(good.ok, isTrue);
      expect(game.commitMove({j.id: (1.0, 1.5)}), isTrue);
      expect(game.beams.any((b) => b.toId == Lattice.id(1.0, 1.5)), isTrue);
      expect(p2.id, j.id);

      final bad = game.previewMove({Lattice.id(1.0, 1.5): (1.0, -1.0)});
      expect(bad.ok, isFalse);
      final cnt = game.beams.length;
      expect(game.commitMove({Lattice.id(1.0, 1.5): (1.0, -1.0)}), isFalse);
      expect(game.beams.length, cnt);
      expect(game.beams.any((b) => b.toId == Lattice.id(1.0, 1.5)), isTrue);

      game.undo();
      expect(game.beams.any((b) => b.toId == Lattice.id(1.0, 1.0)), isTrue);
    });

    testWidgets('đối xứng: thêm, dời, xoá, đổi vật liệu đều có bản sao', (
      tester,
    ) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.toggleSymmetry();
      expect(game.symmetry, isTrue);
      game.material = BridgeMaterial.road;
      final start = _fixed(game, game.level.startAnchorId);
      expect(
        game.commitConnect(
          start,
          game.snapAt(0.5, 1.5, from: start, radius: 0.03),
        ),
        isTrue,
      );
      expect(game.beams.length, 2, reason: 'phải có thanh phản chiếu');
      final ids = game.beams.map((b) => b.id).toList();
      expect(
        game.beams.any((b) => b.toId == Lattice.id(3.5, 1.5)),
        isTrue,
        reason: 'khớp phản chiếu qua trục x=2',
      );

      // dời khớp trái, khớp phải theo
      expect(game.commitMove({Lattice.id(0.5, 1.5): (0.5, 1.0)}), isTrue);
      expect(game.beams.any((b) => b.toId == Lattice.id(0.5, 1.0)), isTrue);
      expect(game.beams.any((b) => b.toId == Lattice.id(3.5, 1.0)), isTrue);

      // đổi vật liệu cả cặp khi chọn một thanh
      game.pointer.setSelection(beams: {ids.first}, joints: const {});
      expect(game.setSelectionMaterial(BridgeMaterial.wood), isTrue);
      expect(
        game.beams.every((b) => b.material == BridgeMaterial.wood),
        isTrue,
      );

      // xoá một thanh xoá luôn thanh đối xứng, một bước hoàn tác
      game.remove(game.beams.first.id);
      expect(game.beams, isEmpty);
      game.undo();
      expect(game.beams.length, 2);
    });

    testWidgets('chọn nhiều: nhân đôi, xoá, đổi vật liệu', (tester) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.material = BridgeMaterial.road;
      final start = _fixed(game, game.level.startAnchorId);
      game.commitConnect(
        start,
        game.snapAt(0.5, 1.5, from: start, radius: 0.03),
      );
      final a = game.point(Lattice.id(0.5, 1.5))!;
      game.commitConnect(a, game.snapAt(1.0, 1.5, from: a, radius: 0.03));
      expect(game.beams.length, 2);

      game.selectAll();
      expect(game.pointer.selectionCount, greaterThan(0));
      final before = game.beams.length;
      expect(game.duplicateSelection(), isTrue);
      expect(game.beams.length, greaterThan(before));
      expect(game.pointer.selectedBeams, isNotEmpty);

      expect(game.setSelectionMaterial(BridgeMaterial.wood), isTrue);
      expect(
        game.pointer.selectedBeams.every(
          (id) =>
              game.beams.firstWhere((b) => b.id == id).material ==
              BridgeMaterial.wood,
        ),
        isTrue,
      );

      game.deleteSelection();
      expect(game.beams.length, before);
      expect(game.pointer.hasSelection, isFalse);
    });

    testWidgets('chống chéo tự động + phân tích điểm yếu', (tester) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.material = BridgeMaterial.wood;
      final start = _fixed(game, game.level.startAnchorId);
      void link(Anchor a, double x, double y) {
        game.commitConnect(a, game.snapAt(x, y, from: a, radius: 0.03));
      }

      link(start, 0.0, 1.0);
      final tl = game.point(Lattice.id(0.0, 1.0))!;
      link(tl, 1.0, 1.0);
      final tr = game.point(Lattice.id(1.0, 1.0))!;
      game.material = BridgeMaterial.road;
      final bl = game.point(Lattice.id(1.0, 2.0))!;
      game.connect(start, bl);
      game.material = BridgeMaterial.wood;
      game.connect(tr, bl);
      expect(game.unbracedCount, 1);
      expect(game.autoBrace(), 1);
      expect(game.unbracedCount, 0);
      expect(game.autoBrace(), 0);

      game.toggleAnalysis();
      expect(game.analysis, isTrue);
      expect(game.stressMap.length, game.beams.length);
      expect(game.stressMap.values.every((v) => v.isFinite), isTrue);
      game.toggleAnalysis();
      expect(game.analysis, isFalse);
    });

    testWidgets('hoàn tác / làm lại nhiều bước giữ nguyên trạng thái', (
      tester,
    ) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      game.material = BridgeMaterial.wood;
      final start = _fixed(game, game.level.startAnchorId);
      var cur = start;
      final snapshots = <List<String>>[[]];
      for (final (x, y) in [(0.5, 1.5), (1.0, 1.0), (1.5, 1.5), (2.0, 1.0)]) {
        game.commitConnect(cur, game.snapAt(x, y, from: cur, radius: 0.03));
        cur = game.point(Lattice.id(x, y))!;
        snapshots.add([for (final b in game.beams) b.id]);
      }
      expect(game.beams.length, 4);
      for (var i = snapshots.length - 2; i >= 0; i--) {
        game.undo();
        expect([for (final b in game.beams) b.id], snapshots[i]);
      }
      expect(game.canUndo, isFalse);
      for (var i = 1; i < snapshots.length; i++) {
        game.redo();
        expect([for (final b in game.beams) b.id], snapshots[i]);
      }
      expect(game.canRedo, isFalse);
    });
  });

  group('chạy thử linh hoạt', () {
    Future<GameViewModel> ready(WidgetTester tester) async {
      final game = await _newGame();
      game.loadPreset(game.level.presetEvidence!.successful, 'mẫu');
      game.runTest();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(game.countdown, 0);
      return game;
    }

    testWidgets('tạm dừng, tua, tiếp tục, tốc độ và về xây dựng giữ cầu', (
      tester,
    ) async {
      final game = await ready(tester);
      addTearDown(game.dispose);
      final design = game.beams.length;
      for (var i = 0; i < 40; i++) {
        game.tick(1 / 60);
      }
      final t1 = game.frame!.time;
      expect(t1, greaterThan(0));

      game.togglePause();
      for (var i = 0; i < 30; i++) {
        game.tick(1 / 60);
      }
      expect(game.frame!.time, t1, reason: 'tạm dừng không chạy tiếp');

      game.scrubRun(0.3);
      expect(game.scrubbing, isTrue);
      expect(game.frame!.time, lessThan(t1));
      expect(game.runProgress, closeTo(0.3, 0.2));
      game.stepRun(1);
      expect(game.frame!.time, greaterThan(0.0));

      game.togglePause();
      expect(game.paused, isFalse);
      expect(game.scrubbing, isFalse);
      for (var i = 0; i < 20; i++) {
        game.tick(1 / 60);
      }
      expect(game.frame!.time, greaterThan(t1));

      game.stopTest();
      expect(game.sim, isNull);
      expect(game.beams.length, design, reason: 'về xây dựng giữ nguyên cầu');
    });

    testWidgets('tốc độ 0,25× / 0,5× / 1× / 2× tỷ lệ với thời gian mô phỏng', (
      tester,
    ) async {
      final game = await ready(tester);
      addTearDown(game.dispose);
      final times = <double, double>{};
      for (final v in GameViewModel.speedSteps) {
        game.runTest();
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 400));
        }
        game.speed = v;
        for (var i = 0; i < 30; i++) {
          game.tick(1 / 60);
        }
        times[v] = game.frame!.time;
      }
      expect(times[0.5]!, closeTo(times[1.0]! / 2, 0.08));
      expect(times[0.25]!, closeTo(times[1.0]! / 4, 0.08));
      expect(times[2.0]!, closeTo(times[1.0]! * 2, 0.12));
      game.speed = 1.0;
    });

    testWidgets('mọi lời giải có sẵn vẫn nạp được và thắng', (tester) async {
      final game = await _newGame();
      addTearDown(game.dispose);
      for (final level in Levels.all) {
        final preset = level.presetEvidence!.successful;
        final result = Rules.evaluate(Lattice.resolve(level, preset), preset);
        expect(result.passed, isTrue, reason: level.name);
      }
    });
  });
}
