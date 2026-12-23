// Rà soát lưu trữ và tiến trình (docs/logic-audit.md, mục 5): sao, mở khóa,
// kỷ lục, bản nháp, ngắt giữa chừng, dữ liệu hỏng. SQLite thật qua FFI.
@Tags(['fast'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/achievements.dart';
import 'package:xuong_cau_flutter/data/db/memory_backend.dart';
import 'package:xuong_cau_flutter/data/db/schema.dart';
import 'package:xuong_cau_flutter/data/db/sqlite_backend.dart';
import 'package:xuong_cau_flutter/data/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late String path;

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('xc-audit-');
    addTearDown(() => temp.delete(recursive: true));
    path = p.join(temp.path, kDatabaseFile);
  });

  Future<SqliteStoreBackend> sqlite() => SqliteStoreBackend.open(
    factory: databaseFactoryFfi,
    path: path,
    steps: kSchemaSteps,
  );

  Future<Store> open() async =>
      Store.open(backend: await sqlite(), migrateLegacy: false);

  int sum(List<Beam> b) => b.fold(0, (s, x) => s + x.cost);

  LevelProgress win(Level l, {int? cost, int stars = 3, List<Beam>? beams}) {
    final b = beams ?? l.presetEvidence!.successful;
    return LevelProgress(
      isCompleted: true,
      lowestCost: cost ?? sum(b),
      starsEarned: stars,
      savedBeams: b,
    );
  }

  group('Sao và cấp bậc', () {
    test('10 màn × 3 sao = 30; mỗi màn có đúng 3 mốc sao giảm dần', () {
      expect(Levels.all.length, 10);
      expect(Levels.all.length * 3, 30);
      for (final l in Levels.all) {
        final limits = l.budgetStarLimits;
        expect(limits.length, 3);
        expect(limits[0] > limits[1] && limits[1] > limits[2], isTrue,
            reason: l.name);
        expect(limits[0], l.budget);
        expect(limits[2] > 0, isTrue);
      }
    });

    test('cấp bậc không giảm theo số sao và đạt cấp cao nhất ở 36 sao', () {
      var last = rankForStars(0, 36).minStars(36);
      final seen = <String>{};
      for (var s = 0; s <= 36; s++) {
        final r = rankForStars(s, 36);
        expect(r.minStars(36) >= last, isTrue, reason: 'sao $s');
        expect(r.minStars(36) <= s, isTrue, reason: 'sao $s');
        last = r.minStars(36);
        seen.add(r.name);
      }
      expect(rankForStars(36, 36).index, kRanks.last.index);
      expect(rankForStars(0, 36).index, kRanks.first.index);
      expect(seen.length, kRanks.length, reason: 'mọi cấp đều đạt được');
      // Không chia cho 0 khi chưa có màn nào.
      expect(rankForStars(0, 0).index, kRanks.first.index);
    });
  });

  group('Tiến độ chỉ đi lên', () {
    for (final name in ['SQLite thật', 'bộ nhớ']) {
      test('$name: lượt chơi lại kém hơn không hạ sao, cờ qua màn hay kỷ lục', () async {
        final store = name == 'SQLite thật'
            ? await open()
            : await Store.open(
                backend: MemoryStoreBackend(),
                migrateLegacy: false,
              );
        final l = Levels.all.first;
        final cheap = l.presetEvidence!.successful;
        final dear = [
          for (final b in cheap) b.copyWith(cost: b.cost + 10),
        ];
        store.saveProgress(1, win(l, stars: 3, beams: cheap));
        // Lượt sau: đắt hơn, ít sao hơn.
        store.saveProgress(1, win(l, stars: 1, beams: dear));
        // Kể cả một lệnh "chưa qua, 0 sao" (nơi gọi sai) cũng không xóa tiến độ.
        store.saveProgress(1, const LevelProgress());
        final p1 = store.progress(1);
        expect(p1.isCompleted, isTrue);
        expect(p1.starsEarned, 3);
        expect(p1.lowestCost, sum(cheap));
        expect(store.bestSolution(1).map((b) => b.cost), cheap.map((b) => b.cost));
        // Sao ngoài khoảng 0..3 bị kẹp.
        store.saveProgress(2, LevelProgress(isCompleted: true, lowestCost: 900, starsEarned: 99));
        expect(store.progress(2).starsEarned, 3);
        store.saveProgress(3, LevelProgress(isCompleted: true, lowestCost: 900, starsEarned: -4));
        expect(store.progress(3).starsEarned, 0);
        await store.close();
      });
    }

    test('thắng với chi phí bằng kỷ lục không đổi lời giải kỷ lục; rẻ hơn thì đổi', () async {
      final store = await open();
      final l = Levels.all.first;
      final a = l.presetEvidence!.successful;
      final b = [for (final x in a) x.copyWith(id: 'other-${x.id}')];
      store.saveProgress(1, win(l, beams: a));
      store.saveProgress(1, win(l, beams: b));
      expect(store.bestSolution(1).first.id, a.first.id);
      final cheaper = [
        a.first.copyWith(id: 'cheaper', cost: a.first.cost - 5),
        ...a.skip(1),
      ];
      store.saveProgress(1, win(l, beams: cheaper));
      expect(store.bestSolution(1).first.id, 'cheaper');
      await store.close();
      final back = await open();
      addTearDown(back.close);
      expect(back.bestSolution(1).first.id, 'cheaper');
      expect(back.progress(1).lowestCost, sum(cheaper));
    });

    test('mở khóa tuần tự: màn N+1 chỉ mở khi màn N đã qua (theo Store)', () async {
      final store = await open();
      addTearDown(store.close);
      bool unlocked(int i) =>
          i == 0 || store.progress(Levels.all[i - 1].id).isCompleted;
      expect([for (var i = 0; i < Levels.all.length; i++) unlocked(i)].where((x) => x).length, 1);
      for (var i = 0; i < Levels.all.length; i++) {
        expect(unlocked(i), isTrue);
        store.saveProgress(Levels.all[i].id, win(Levels.all[i]));
        if (i + 1 < Levels.all.length) expect(unlocked(i + 1), isTrue);
        if (i + 2 < Levels.all.length) expect(unlocked(i + 2), isFalse);
      }
      final stars = Levels.all.fold<int>(
        0,
        (s, l) => s + store.progress(l.id).starsEarned,
      );
      expect(stars, 30);
      await store.clearProgress();
      expect(unlocked(1), isFalse);
    });
  });

  group('Bản nháp và ngắt giữa chừng', () {
    test('bản nháp sống sót qua thắng màn và lần mở lại; xóa tiến độ thì xóa nháp', () async {
      final store = await open();
      final l = Levels.all[2];
      final draft = l.presetEvidence!.disconnected;
      store.saveDesign(3, LevelProgress(savedBeams: draft), {'j_100_200'});
      store.saveProgress(3, win(l));
      await store.close();
      final back = await open();
      expect(back.progress(3).savedBeams.map((b) => b.id), draft.map((b) => b.id));
      expect(back.splitJoints(3), {'j_100_200'});
      await back.clearProgress();
      await back.close();
      final cleared = await open();
      addTearDown(cleared.close);
      expect(cleared.progress(3).savedBeams, isEmpty);
      expect(cleared.progress(3).isCompleted, isFalse);
    });

    test('app bị giết sau khi ghi xong: dữ liệu còn nguyên ở lần mở sau', () async {
      final store = await open();
      store.saveProgress(1, win(Levels.all.first));
      store.recordRun(levelId: 1, passed: true, cost: 984, stars: 3);
      await store.flush();
      // Không close(): mô phỏng bị hệ thống giết ngay sau lệnh ghi.
      final second = await open();
      addTearDown(second.close);
      expect(second.progress(1).isCompleted, isTrue);
      expect(second.progress(1).starsEarned, 3);
      expect(second.stats.runs, 1);
      expect(second.recentRuns, hasLength(1));
      // Trạng thái nhất quán: mọi nhóm dữ liệu cùng một mẻ (một giao dịch).
      expect(second.digest(), store.digest());
    });

    test('lưu nhiều lần, khôi phục nhiều lần: kết quả không trôi', () async {
      final l = Levels.all[3];
      var store = await open();
      store.saveProgress(4, win(l, stars: 2));
      final digest = store.digest();
      for (var i = 0; i < 5; i++) {
        await store.close();
        store = await open();
        expect(store.digest(), digest, reason: 'lần mở lại $i');
        store.saveProgress(4, win(l, stars: 2)); // ghi lại y hệt: không đổi
        expect(store.digest(), digest);
      }
      await store.close();
    });

    test('lịch sử giới hạn 200 dòng nhưng đếm đủ tổng lượt', () async {
      final store = await open();
      addTearDown(store.close);
      for (var i = 0; i < 230; i++) {
        store.recordRun(levelId: 1 + i % 12, passed: i % 3 == 0, cost: 500 + i, playedAt: i);
      }
      await store.flush();
      expect(store.recentRuns.length, 200);
      expect(store.totalRuns, 230);
      expect(store.stats.runs, 230);
      expect(store.stats.runs, store.stats.bridgesBuilt + store.stats.failures);
    });
  });

  group('Dữ liệu hỏng', () {
    test('JSON thanh hỏng không làm sập, chỉ coi là rỗng', () async {
      final backend = await sqlite();
      final db = backend.database;
      await db.insert('level_progress', {
        'level_id': 5,
        'completed': 1,
        'stars': 2,
        'best_cost': 1000,
        'attempts': 1,
        'failures': 0,
        'updated_at': 1,
      });
      await db.insert('saved_designs', {
        'level_id': 5,
        'kind': 'draft',
        'beams_json': '{{{ không phải json',
        'beam_count': 1,
        'updated_at': 1,
      });
      await db.insert('best_solutions', {
        'level_id': 5,
        'beams_json': '[{"id":1}]',
        'beam_count': 1,
        'updated_at': 1,
      });
      await backend.close();
      final store = await open();
      addTearDown(store.close);
      expect(store.progress(5).isCompleted, isTrue);
      expect(store.progress(5).savedBeams, isEmpty);
      expect(store.bestSolution(5), isEmpty);
      // Vẫn ghi được tiếp bình thường.
      store.saveProgress(5, win(Levels.all[4], stars: 3));
      expect(store.progress(5).starsEarned, 3);
    });

    test('cài đặt hỏng kiểu (âm lượng, chế độ) rơi về mặc định hợp lệ', () async {
      final backend = await sqlite();
      await backend.database.insert('settings', {
        'key': 'music_volume',
        'value': 'abc',
        'updated_at': 1,
      });
      await backend.database.insert('settings', {
        'key': 'build_mode',
        'value': 'KHONGCO',
        'updated_at': 1,
      });
      await backend.close();
      final store = await open();
      addTearDown(store.close);
      expect(store.musicVolume, inInclusiveRange(0.0, 1.0));
      expect(store.sfxVolume, inInclusiveRange(0.0, 1.0));
      expect(store.buildMode, BuildMode.standard);
    });
  });
}
