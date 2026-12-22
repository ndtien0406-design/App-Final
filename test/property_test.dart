// Kiểm tra theo tính chất (property test), hạt giống cố định nên lặp lại được.
//  1. Dựng cầu ngẫu nhiên (nối / xóa / hoàn tác / làm lại) qua GameViewModel:
//     chi phí luôn = tổng cột chi phí của các thanh, hoàn tác về đúng trạng thái.
//  2. Lưu rồi mở lại bằng SQLite THẬT cho kết quả y hệt (digest và từng màn),
//     và y hệt backend bộ nhớ khi áp cùng chuỗi thao tác.
// Khi đỏ, thông báo ghi rõ màn + hạt giống + bước để dựng lại.
@Tags(['fast'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/db/memory_backend.dart';
import 'package:xuong_cau_flutter/data/db/schema.dart';
import 'package:xuong_cau_flutter/data/db/sqlite_backend.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

import 'support/core_probe.dart' show Lcg;

void _mockAudioChannels() {
  for (final name in ['xyz.luan/audioplayers', 'xyz.luan/audioplayers.global']) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
  }
}

int _sum(Iterable<Beam> beams) => beams.fold<int>(0, (s, b) => s + b.cost);

String _sig(Iterable<Beam> beams) =>
    beams.map((b) => '${b.id}:${b.fromId}>${b.toId}:${b.cost}:${b.material.name}').join(',');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  _mockAudioChannels();

  group('dựng cầu ngẫu nhiên giữ nhất quán chi phí', () {
    for (final levelIndex in [0, 1, 4, 7]) {
      for (final seed in [11, 23, 37]) {
        test('màn ${levelIndex + 1}, hạt giống $seed', () async {
          final store = await Store.open();
          final sfx = SfxService()..muted = true;
          final g = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
          addTearDown(g.dispose);
          g.play(Levels.all[levelIndex], showIntro: false);
          g.openLevel(g.levelEntry!);
          final rnd = Lcg(seed * 7919 + levelIndex);
          final where = 'màn ${levelIndex + 1} seed $seed';

          void check(int step, String op) {
            final reason = '$where bước $step ($op)';
            expect(g.totalCost, _sum(g.beams), reason: 'tổng chi phí $reason');
            final ids = g.beams.map((b) => b.id).toList();
            expect(ids.toSet().length, ids.length, reason: 'id trùng $reason');
            final pairs = <String>{};
            for (final b in g.beams) {
              final k = b.fromId.compareTo(b.toId) < 0
                  ? '${b.fromId}|${b.toId}'
                  : '${b.toId}|${b.fromId}';
              expect(pairs.add(k), isTrue, reason: 'thanh trùng cặp khớp $reason');
              expect(b.cost, greaterThan(0), reason: 'thanh miễn phí $reason');
              expect(b.length, greaterThan(0), reason: 'thanh dài 0 $reason');
            }
            final r = Rules.evaluate(g.base, g.beams);
            expect(r.totalCost, g.totalCost, reason: 'evaluate.totalCost $reason');
            expect(
              r.remainingBudget,
              g.base.budget - g.totalCost,
              reason: 'ngân sách còn lại $reason',
            );
            if (r.passed) {
              expect(r.isContinuous, isTrue, reason: 'qua mà không liền mạch $reason');
              expect(r.canRun, isTrue, reason: 'qua mà không chạy được $reason');
              expect(r.isWithinBudget, isTrue, reason: 'qua mà vượt ngân sách $reason');
              expect(g.totalCost, lessThanOrEqualTo(g.base.budget), reason: 'qua mà chi phí > ngân sách $reason');
            }
            if (g.beams.isEmpty) expect(r.passed, isFalse, reason: 'cầu rỗng không thể qua');
          }

          var placed = 0;
          for (var step = 0; step < 70; step++) {
            final level = g.level;
            final roll = rnd.nextInt(10);
            String op;
            if (roll < 5) {
              op = 'nối';
              final anchors = level.anchors;
              final from = anchors[rnd.nextInt(anchors.length)];
              final to = Lattice.joint(
                level,
                (from.x + (rnd.nextInt(5) - 2) * 0.5),
                (from.y + (rnd.nextInt(5) - 2) * 0.5),
              );
              final before = g.beams.length;
              final cost0 = g.totalCost;
              final ok = g.commitConnect(
                from,
                SnapResult(x: to.x, y: to.y, anchor: to, kind: SnapKind.joint),
              );
              if (ok) {
                placed++;
                expect(g.beams.length, greaterThan(before), reason: '$where nối thành công mà không thêm');
              } else {
                expect(g.beams.length, before, reason: '$where từ chối mà vẫn đổi');
                expect(g.totalCost, cost0, reason: '$where từ chối mà đổi chi phí');
              }
            } else if (roll < 7 && g.beams.isNotEmpty) {
              op = 'xóa';
              final victim = g.beams[rnd.nextInt(g.beams.length)];
              final cost0 = g.totalCost;
              g.remove(victim.id);
              expect(g.beams.any((b) => b.id == victim.id), isFalse, reason: '$where xóa không mất');
              expect(g.totalCost, lessThan(cost0), reason: '$where xóa không giảm chi phí');
            } else if (roll < 9) {
              op = 'hoàn tác+làm lại';
              if (g.canUndo) {
                final now = _sig(g.beams);
                g.undo();
                g.redo();
                expect(_sig(g.beams), now, reason: '$where hoàn tác rồi làm lại phải y hệt');
              }
            } else {
              op = 'hoàn tác';
              g.undo();
            }
            check(step, op);
          }
          // Hoàn tác hết phải về cầu rỗng (không có bản dựng sẵn ở màn này).
          var guard = 0;
          while (g.canUndo && guard++ < 500) {
            g.undo();
          }
          expect(g.beams, isEmpty, reason: '$where hoàn tác hết phải về rỗng');
          expect(g.totalCost, 0);
          // Bảo đảm test thật sự thử đặt thanh (không "qua" vì từ chối hết).
          expect(placed, greaterThan(3), reason: '$where chỉ đặt được $placed thanh');
        });
      }
    }
  });

  group('sao theo chi phí', () {
    test('không bao giờ tăng khi chi phí tăng, và bằng số mốc còn đạt', () {
      for (final level in Levels.all) {
        final ev = level.presetEvidence;
        if (ev == null) continue;
        final sim = Simulation(level, ev.successful, 1.0);
        for (var i = 0; i < 400 && !sim.reachedEnd && !sim.failed; i++) {
          sim.step(0.25);
        }
        expect(sim.reachedEnd, isTrue, reason: 'màn ${level.id}: lời giải mẫu phải tới đích');
        var previous = 3;
        for (var cost = 0; cost <= level.budget * 2; cost += 5) {
          final stars = sim.budgetStars(cost);
          expect(stars, inInclusiveRange(0, 3), reason: 'màn ${level.id} chi phí $cost');
          expect(stars, lessThanOrEqualTo(previous),
              reason: 'màn ${level.id}: sao tăng khi chi phí tăng tới $cost');
          expect(stars, level.budgetStarLimits.where((l) => cost <= l).length,
              reason: 'màn ${level.id} chi phí $cost');
          previous = stars;
        }
        expect(sim.budgetStars(level.budgetStarLimits.first + 1), 0,
            reason: 'màn ${level.id}: vượt mốc đầu thì 0 sao');
      }
    });
  });

  group('lưu rồi mở lại SQLite thật cho kết quả y hệt', () {
    int stampClock() => 1766404800000;

    for (final seed in [3, 17, 101, 2024]) {
      test('chuỗi thao tác ngẫu nhiên, hạt giống $seed', () async {
        final temp = await Directory.systemTemp.createTemp('xc-prop-');
        addTearDown(() => temp.delete(recursive: true));
        final path = p.join(temp.path, kDatabaseFile);
        Future<Store> openSqlite() async => Store.open(
          backend: await SqliteStoreBackend.open(
            factory: databaseFactoryFfi,
            path: path,
            steps: kSchemaSteps,
          ),
          migrateLegacy: false,
          clock: stampClock,
        );
        final sqlite = await openSqlite();
        final memory = await Store.open(
          backend: MemoryStoreBackend(),
          migrateLegacy: false,
          clock: stampClock,
        );
        final rnd = Lcg(seed);
        final emptyDigest = memory.digest();
        final withPreset = [for (final l in Levels.all) if (l.presetEvidence != null) l];
        expect(withPreset, isNotEmpty);
        final bestSeen = <int, int>{};

        void both(void Function(Store s) f) {
          f(sqlite);
          f(memory);
        }

        for (var step = 0; step < 60; step++) {
          final level = withPreset[rnd.nextInt(withPreset.length)];
          final beams = level.presetEvidence!.successful;
          // Phần lớn là chi phí đúng của lời giải (để lời giải tốt nhất được lưu).
          final cost = _sum(beams) + (rnd.nextInt(4) == 0 ? rnd.nextInt(60) : 0);
          switch (rnd.nextInt(7)) {
            case 0:
              final stars = rnd.nextInt(4);
              final passed = rnd.nextInt(3) != 0;
              both((s) => s.saveProgress(
                level.id,
                LevelProgress(
                  isCompleted: passed,
                  lowestCost: passed ? cost : null,
                  starsEarned: stars,
                  savedBeams: passed ? beams : const [],
                ),
              ));
              if (passed) {
                final prev = bestSeen[level.id];
                bestSeen[level.id] = prev == null || cost < prev ? cost : prev;
              }
              // Chi phí thấp nhất đã lưu không bao giờ tăng.
              if (bestSeen[level.id] != null) {
                expect(sqlite.progress(level.id).lowestCost, lessThanOrEqualTo(bestSeen[level.id]!),
                    reason: 'seed $seed bước $step: chi phí thấp nhất bị tăng');
              }
            case 1:
              final keep = beams.take(1 + rnd.nextInt(beams.length)).toList();
              final split = {'j_${rnd.nextInt(9)}_${rnd.nextInt(9)}'};
              both((s) => s.saveDesign(
                level.id,
                LevelProgress(savedBeams: keep),
                split,
              ));
            case 2:
              final passed = rnd.nextInt(2) == 0;
              final stars = passed ? 1 + rnd.nextInt(3) : null;
              final stress = rnd.next();
              both((s) => s.recordRun(
                levelId: level.id,
                passed: passed,
                cost: cost.abs(),
                stars: stars,
                peakStress: stress,
                materials: beams.map((b) => b.material),
              ));
            case 3:
              final vol = (rnd.nextInt(101)) / 100.0;
              final mute = rnd.nextInt(2) == 0;
              both((s) {
                s.musicVolume = vol;
                s.muted = mute;
              });
            case 4:
              final quest = 'q${rnd.nextInt(4)}';
              both((s) => s.addQuests(level.id, [quest]));
            case 5:
              final ach = 'a${rnd.nextInt(6)}';
              both((s) => s.unlockAchievements({ach: 1000 + step}));
            case 6:
              final secs = 1 + rnd.nextInt(60);
              final n = 1 + rnd.nextInt(9);
              both((s) {
                s.addPlayTime(secs);
                s.addBeamsPlaced(n);
              });
          }
        }

        final expected = sqlite.digest();
        expect(expected, isNot(emptyDigest),
            reason: 'seed $seed: chuỗi thao tác phải thật sự thay đổi dữ liệu');
        expect(expected, memory.digest(),
            reason: 'seed $seed: SQLite và bộ nhớ cho cùng một dữ liệu');
        final lowest = {for (final l in withPreset) l.id: sqlite.progress(l.id).lowestCost};
        final stars = {for (final l in withPreset) l.id: sqlite.progress(l.id).starsEarned};
        final best = {for (final l in withPreset) l.id: _sig(sqlite.bestSolution(l.id))};
        await sqlite.close();

        final restored = await openSqlite();
        addTearDown(restored.close);
        expect(restored.digest(), expected, reason: 'seed $seed: mở lại phải y hệt');
        for (final l in withPreset) {
          expect(restored.progress(l.id).lowestCost, lowest[l.id], reason: 'màn ${l.id} chi phí');
          expect(restored.progress(l.id).starsEarned, stars[l.id], reason: 'màn ${l.id} sao');
          expect(_sig(restored.bestSolution(l.id)), best[l.id], reason: 'màn ${l.id} lời giải');
        }
      });
    }
  });
}
