// Benchmark lõi trò chơi (thời gian thật, in ra bảng). Chạy riêng để lấy số:
//   flutter test test/perf_core_benchmark_test.dart
// Các ngưỡng assert rất rộng (chỉ bắt hồi quy lớn), số đo ghi ở docs/performance-core.md.

@Tags(['slow'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

import 'support/core_bench.dart';
import 'support/core_probe.dart';

final _rows = <String>[];

void _row(String name, String detail) {
  _rows.add('${name.padRight(44)} $detail');
}

double _us(Stopwatch sw) => sw.elapsedMicroseconds / 1000.0;

class _Stat {
  _Stat(this.name);
  final String name;
  final List<double> ms = [];
  void add(double v) => ms.add(v);
}

String _fmt(_Stat s) {
  final v = s.ms;
  if (v.isEmpty) return '-';
  final sorted = [...v]..sort();
  final mean = v.reduce((a, b) => a + b) / v.length;
  final p95 = sorted[((sorted.length - 1) * 0.95).floor()];
  return 'mean ${mean.toStringAsFixed(3)} ms   p95 ${p95.toStringAsFixed(3)}   max ${sorted.last.toStringAsFixed(3)}';
}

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

Future<GameViewModel> _newGame(int levelId) async {
  SharedPreferences.setMockInitialValues({'last_level': levelId});
  _mockAudioChannels();
  final store = await Store.open();
  final sfx = SfxService();
  final game = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
  return game;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDownAll(() {
    // ignore: avoid_print
    print('\n==== BENCHMARK LÕI ====\n${_rows.join('\n')}\n');
  });

  test('benchmark thuần lõi (mô phỏng, giải tĩnh, kiểm tra hợp lệ, phân tích)', () {
    runCoreBenchmarks(_row);
  });

  testWidgets('thêm/bớt thanh liên tục, undo/redo, phân tích (GameViewModel)', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final levelId in const [1, 12]) {
        final game = await _newGame(levelId);
        addTearDown(game.dispose);
        game.material = game.materials.contains(BridgeMaterial.wood)
            ? BridgeMaterial.wood
            : game.materials.first;
        final rnd = Lcg(99 + levelId);
        final addSt = _Stat('add');
        final rmSt = _Stat('rm');
        var placed = 0;
        var tries = 0;
        final sw = Stopwatch();
        while (placed < 130 && tries++ < 6000) {
          final anchors = [
            ...game.level.anchors,
            ...game.gridPoints,
          ];
          final a = anchors[rnd.nextInt(anchors.length)];
          final b = anchors[rnd.nextInt(anchors.length)];
          if (a.id == b.id) continue;
          if (!game.check(a, b).allowed) continue;
          sw.reset();
          sw.start();
          final ok = game.commitConnect(
            a,
            SnapResult(x: b.x, y: b.y, anchor: b, kind: SnapKind.joint),
          );
          sw.stop();
          if (ok) {
            placed++;
            addSt.add(_us(sw));
          }
        }
        // Gỡ lần lượt 60 thanh.
        for (var i = 0; i < 60 && game.beams.isNotEmpty; i++) {
          sw.reset();
          sw.start();
          game.removeBeams({game.beams[rnd.nextInt(game.beams.length)].id});
          sw.stop();
          rmSt.add(_us(sw));
        }
        final undoSt = _Stat('undo');
        var undone = 0;
        while (game.canUndo && undone < 250) {
          sw.reset();
          sw.start();
          game.undo();
          sw.stop();
          undoSt.add(_us(sw));
          undone++;
        }
        final redoSt = _Stat('redo');
        var redone = 0;
        while (game.canRedo && redone < 250) {
          sw.reset();
          sw.start();
          game.redo();
          sw.stop();
          redoSt.add(_us(sw));
          redone++;
        }
        _row('VM m$levelId commitConnect ×$placed', _fmt(addSt));
        _row('VM m$levelId removeBeams ×${rmSt.ms.length}', _fmt(rmSt));
        _row('VM m$levelId undo ×$undone', _fmt(undoSt));
        _row('VM m$levelId redo ×$redone', _fmt(redoSt));
        // Phân tích điểm yếu trên cầu lớn.
        final sw2 = Stopwatch()..start();
        game.toggleAnalysis();
        sw2.stop();
        _row(
          'VM m$levelId toggleAnalysis (${game.beams.length} thanh) blocking',
          '${sw2.elapsedMicroseconds / 1000} ms',
        );
        game.toggleAnalysis();
        // Đối xứng + chống chéo.
        sw2
          ..reset()
          ..start();
        game.autoBrace();
        sw2.stop();
        _row('VM m$levelId autoBrace', '${sw2.elapsedMicroseconds / 1000} ms');
      }
    });
  });
}
