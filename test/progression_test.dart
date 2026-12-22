// Cấp bậc, thành tích và thống kê: logic thuần (không cần giao diện).
@Tags(['fast'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/achievements.dart';
import 'package:xuong_cau_flutter/data/store.dart';

Beam _beam(String a, String b, [BridgeMaterial m = BridgeMaterial.wood]) =>
    Beam(id: '$a-$b', fromId: a, toId: b, length: 1, cost: 100, material: m);

/// Cầu đối xứng hai bên cho màn 1 (nhịp x từ 0 tới 4).
List<Beam> _symmetric([BridgeMaterial truss = BridgeMaterial.wood]) => [
  _beam('a_0_2', 'j_100_200', BridgeMaterial.road),
  _beam('j_100_200', 'j_200_200', BridgeMaterial.road),
  _beam('j_200_200', 'j_300_200', BridgeMaterial.road),
  _beam('j_300_200', 'a_4_2', BridgeMaterial.road),
  _beam('a_0_2', 'j_100_300', truss),
  _beam('j_100_300', 'j_200_200', truss),
  _beam('a_4_2', 'j_300_300', truss),
  _beam('j_300_300', 'j_200_200', truss),
  _beam('j_100_300', 'j_300_300', truss),
];

List<Beam> _lopsided() => [
  _beam('a_0_2', 'j_100_200', BridgeMaterial.road),
  _beam('j_100_200', 'j_200_200', BridgeMaterial.road),
  _beam('j_200_200', 'j_300_200', BridgeMaterial.road),
  _beam('j_300_200', 'a_4_2', BridgeMaterial.road),
  _beam('a_0_2', 'j_100_300'),
  _beam('j_100_300', 'j_200_200'),
  _beam('j_100_300', 'j_300_200'),
  _beam('a_0_3', 'j_100_300'),
];

Future<(Store, AchievementService)> _open([
  Map<String, Object> initial = const {},
]) async {
  SharedPreferences.setMockInitialValues(initial);
  final store = await Store.open();
  var tick = 1700000000000;
  final svc = AchievementService.forStore(
    store,
    now: () => DateTime.fromMillisecondsSinceEpoch(tick += 1000),
  );
  return (store, svc);
}

RunRecord _run(
  Level level, {
  bool passed = true,
  int cost = 900,
  int stars = 1,
  double peak = 0.7,
  List<Beam>? beams,
  bool firstClear = false,
  bool newRecord = false,
}) => RunRecord(
  level: level,
  passed: passed,
  cost: cost,
  stars: stars,
  peakStress: peak,
  beams: beams ?? _symmetric(),
  firstClear: firstClear,
  newRecord: newRecord,
);

void _finishLevel(Store s, int id, int stars) => s.saveProgress(
  id,
  LevelProgress(isCompleted: true, starsEarned: stars, lowestCost: 500),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final l1 = Levels.all.first;

  group('cấp bậc', () {
    test('mốc sao theo tổng số sao tối đa', () {
      expect([for (final r in kRanks) r.minStars(36)], [0, 3, 9, 18, 30, 36]);
      expect(rankForStars(0, 36).name, 'Thợ học việc');
      expect(rankForStars(2, 36).name, 'Thợ học việc');
      expect(rankForStars(3, 36).name, 'Thợ cầu');
      expect(rankForStars(9, 36).name, 'Quản đốc');
      expect(rankForStars(18, 36).name, 'Cảnh sát trưởng');
      expect(rankForStars(30, 36).name, 'Huyền thoại');
      expect(rankForStars(36, 36).name, 'Thần cầu Viễn Tây');
    });

    test('tiến độ tới cấp kế', () async {
      final (store, svc) = await _open();
      _finishLevel(store, 1, 3);
      _finishLevel(store, 2, 2); // 5 sao: Thợ cầu, kế là Quản đốc (9 sao)
      final p = svc.rankProgress;
      expect(p.rank.name, 'Thợ cầu');
      expect(p.next!.name, 'Quản đốc');
      expect(p.starsToNext, 4);
      expect(p.fraction, closeTo((5 - 3) / (9 - 3), 1e-9));
    });

    test('lên cấp thì có giấy thăng cấp cho tới khi xác nhận', () async {
      final (store, svc) = await _open();
      expect(svc.pendingPromotion, isNull);
      for (var i = 1; i <= 3; i++) {
        _finishLevel(store, i, 3);
      }
      svc.evaluate();
      expect(svc.pendingPromotion!.name, 'Quản đốc');
      svc.acknowledgePromotion();
      expect(svc.pendingPromotion, isNull);
      expect(store.rankSeen, 2);
    });

    test('tiến độ cũ không bị tung giấy thăng cấp khi cập nhật', () async {
      final (_, svc) = await _open({
        'p2_1': '{"done":true,"stars":3,"beams":[]}',
        'p2_2': '{"done":true,"stars":3,"beams":[]}',
        'p2_3': '{"done":true,"stars":3,"beams":[]}',
      });
      expect(svc.rank.name, 'Quản đốc');
      expect(svc.pendingPromotion, isNull);
    });
  });

  group('thống kê', () {
    test('ghi nhận lượt thắng và thua, kỷ lục ứng suất thấp nhất', () async {
      final (store, svc) = await _open();
      svc.recordRun(_run(l1, passed: false, cost: 700, peak: 1.2));
      svc.recordRun(_run(l1, cost: 900, peak: 0.8));
      svc.recordRun(_run(l1, cost: 600, peak: 0.55));
      svc.recordRun(_run(l1, cost: 650, peak: 0.9));
      final s = store.stats;
      expect(s.runs, 4);
      expect(s.failures, 1);
      expect(s.bridgesBuilt, 3);
      expect(s.moneySpent, 700 + 900 + 600 + 650);
      expect(store.runCount(1), 4);
      expect(store.failCount(1), 1);
      expect(store.lowestStress(1), 0.55);
      expect(store.lowestStress(2), isNull);
      expect(store.usedMaterials, {BridgeMaterial.road, BridgeMaterial.wood});
    });

    test(
      'thanh đã đặt và thời gian chơi cộng dồn, bỏ qua giá trị âm',
      () async {
        final (store, svc) = await _open();
        svc.addBeamsPlaced(5);
        svc.addBeamsPlaced(-3);
        svc.addPlayTime(90);
        svc.addPlayTime(30);
        expect(store.stats.beamsPlaced, 5);
        expect(store.stats.playSeconds, 120);
      },
    );

    test('lưu màn tự tạo được đếm một lần cho mỗi màn mới', () async {
      final (store, _) = await _open();
      final custom = l1.copyWith(
        id: 101,
        isCustom: true,
        name: 'Cầu của tôi',
      );
      store.saveCustomLevel(custom);
      store.saveCustomLevel(custom);
      expect(store.stats.customLevelsMade, 1);
    });
  });

  group('tương thích dữ liệu cũ', () {
    test('thiếu mọi khóa mới thì ra giá trị mặc định', () async {
      final (store, svc) = await _open({'build_mode': 'GUIDED'});
      final s = store.stats;
      expect([
        s.bridgesBuilt,
        s.beamsPlaced,
        s.moneySpent,
        s.playSeconds,
        s.runs,
      ], everyElement(0));
      expect(store.lowestStress(1), isNull);
      expect(store.achievementUnlocks, isEmpty);
      expect(svc.unlockedCount, 0);
      expect(svc.rank.name, 'Thợ học việc');
    });

    test('khóa hỏng kiểu hoặc JSON hỏng không làm sập', () async {
      final (store, svc) = await _open({
        'stat_bridges': 'abc',
        'stat_spent': -5,
        'low_stress_1': 'x',
        'ach_unlocked': '{not json',
        'rank_seen': 'z',
        'mats_used': <String>['STEEL', 'KHONG_CO'],
      });
      expect(store.stats.bridgesBuilt, 0);
      expect(store.stats.moneySpent, 0);
      expect(store.lowestStress(1), isNull);
      expect(store.achievementUnlocks, isEmpty);
      expect(store.usedMaterials, contains(BridgeMaterial.steel));
      expect(svc.statuses().length, svc.total);
    });

    test('huy hiệu suy ra từ tiến độ cũ được mở lặng lẽ', () async {
      final (store, svc) = await _open({
        'p2_1': jsonEncode({'done': true, 'stars': 3, 'low': 940, 'beams': []}),
      });
      expect(store.achievementUnlocks.keys, contains('first_bridge'));
      expect(store.unseenAchievements, isEmpty);
      final emitted = <AchievementDef>[];
      svc.unlocks.listen(emitted.add);
      await Future<void>.delayed(Duration.zero);
      expect(emitted, isEmpty);
    });
  });

  group('thành tích', () {
    test('danh sách đủ 20+ huy hiệu, id khác nhau, có đủ thông tin', () async {
      final (_, svc) = await _open();
      expect(svc.total, greaterThanOrEqualTo(20));
      expect({for (final d in svc.defs) d.id}.length, svc.total);
      for (final d in svc.defs) {
        expect(d.name, isNotEmpty);
        expect(d.description, isNotEmpty);
        expect(d.condition, isNotEmpty);
        expect(d.target, greaterThanOrEqualTo(1));
      }
      expect(
        svc.defs.map((d) => d.icon).toSet().difference({
          for (final i in _iconNames) i,
        }),
        isEmpty,
        reason: 'mọi icon phải có trong WesternIconId',
      );
    });

    test('Cây cầu mong manh: qua với ứng suất trên 95%', () async {
      final (_, svc) = await _open();
      expect(
        svc.recordRun(_run(l1, peak: 0.95)).map((d) => d.id),
        isNot(contains('fragile')),
      );
      expect(
        svc.recordRun(_run(l1, peak: 0.96)).map((d) => d.id),
        contains('fragile'),
      );
      // thua với ứng suất cao thì không tính
      final (_, svc2) = await _open();
      expect(
        svc2.recordRun(_run(l1, passed: false, peak: 1.4)).map((d) => d.id),
        isNot(contains('fragile')),
      );
    });

    test('Không dùng thép, Cầu tiết kiệm, Cáp', () async {
      final steelLevel = Levels.all.firstWhere(
        (l) => l.allowedMaterials.contains(BridgeMaterial.steel),
      );
      final (_, svc) = await _open();
      final fresh = svc
          .recordRun(_run(steelLevel, stars: 3))
          .map((d) => d.id)
          .toSet();
      expect(fresh, contains('no_steel'));
      expect(fresh, contains('thrifty'));
      expect(fresh, isNot(contains('cable')));
      final more = svc
          .recordRun(_run(steelLevel, beams: _symmetric(BridgeMaterial.cable)))
          .map((d) => d.id);
      expect(more, contains('cable'));

      final (_, steelSvc) = await _open();
      expect(
        steelSvc
            .recordRun(
              _run(steelLevel, beams: _symmetric(BridgeMaterial.steel)),
            )
            .map((d) => d.id),
        isNot(contains('no_steel')),
      );
    });

    test('Thợ đối xứng nhận cầu đối xứng, không nhận cầu lệch', () async {
      expect(isSymmetricDesign(l1, _symmetric()), isTrue);
      expect(isSymmetricDesign(l1, _lopsided()), isFalse);
      expect(isSymmetricDesign(l1, _symmetric().take(4).toList()), isFalse);
      final (_, svc) = await _open();
      expect(
        svc.recordRun(_run(l1, beams: _lopsided())).map((d) => d.id),
        isNot(contains('symmetric')),
      );
      expect(svc.recordRun(_run(l1)).map((d) => d.id), contains('symmetric'));
    });

    test('Bão tố chỉ mở ở màn có bão', () async {
      final storm = Levels.all.firstWhere((l) => l.weather == 'storm');
      final (_, svc) = await _open();
      expect(
        svc.recordRun(_run(l1)).map((d) => d.id),
        isNot(contains('storm')),
      );
      expect(svc.recordRun(_run(storm)).map((d) => d.id), contains('storm'));
    });

    test('Phát đầu trúng đích và Không bỏ cuộc', () async {
      final (store, svc) = await _open();
      expect(
        svc.recordRun(_run(l1, firstClear: true)).map((d) => d.id),
        contains('one_shot'),
      );
      final (_, svc2) = await _open();
      svc2.recordRun(_run(l1, passed: false));
      expect(
        svc2.recordRun(_run(l1, firstClear: true)).map((d) => d.id),
        isNot(contains('one_shot')),
      );
      final (_, svc3) = await _open();
      for (var i = 0; i < 5; i++) {
        svc3.recordRun(_run(l1, passed: false));
      }
      expect(store.failCount(1), 0, reason: 'mỗi store có số liệu riêng');
      expect(svc3.recordRun(_run(l1)).map((d) => d.id), contains('persevere'));
    });

    test(
      'Qua hết mà không chạy lại: cần mọi màn có lượt thử, không lượt thua',
      () async {
        final (store, svc) = await _open();
        for (final l in Levels.all) {
          svc.recordRun(_run(l, firstClear: true));
          _finishLevel(store, l.id, 1);
        }
        expect(svc.evaluate().map((d) => d.id), contains('no_retry'));
        expect(store.achievementUnlocks, contains('levels_all'));

        final (store2, svc2) = await _open();
        svc2.recordRun(_run(l1, passed: false));
        for (final l in Levels.all) {
          svc2.recordRun(_run(l));
          _finishLevel(store2, l.id, 1);
        }
        expect(svc2.evaluate().map((d) => d.id), isNot(contains('no_retry')));
      },
    );

    test(
      'huy hiệu chỉ mở một lần, phát sự kiện, đánh dấu MỚI cho tới khi xem',
      () async {
        final (store, svc) = await _open();
        final emitted = <String>[];
        final sub = svc.unlocks.listen((d) => emitted.add(d.id));
        svc.recordRun(_run(l1, peak: 0.97));
        svc.recordRun(_run(l1, peak: 0.98));
        await Future<void>.delayed(Duration.zero);
        expect(emitted.where((e) => e == 'fragile'), hasLength(1));
        expect(svc.unseenCount, greaterThan(0));
        expect(
          svc.statuses().firstWhere((s) => s.def.id == 'fragile').isNew,
          isTrue,
        );
        svc.markAllSeen();
        expect(svc.unseenCount, 0);
        expect(store.achievementUnlocks['fragile'], isNotNull);
        await sub.cancel();
      },
    );

    test('huy hiệu đếm có tiến độ: thời gian chơi, mục tiêu phụ', () async {
      final (store, svc) = await _open();
      svc.addPlayTime(1800);
      var st = svc.statuses().firstWhere((s) => s.def.id == 'hour');
      expect(st.progress, 1800);
      expect(st.fraction, closeTo(0.5, 1e-9));
      expect(st.unlocked, isFalse);
      svc.addPlayTime(1800);
      expect(svc.evaluate().map((d) => d.id), contains('hour'));
      st = svc.statuses().firstWhere((s) => s.def.id == 'hour');
      expect(st.unlocked, isTrue);
      expect(st.fraction, 1.0);

      for (final q in l1.sideQuests) {
        store.addQuests(1, [q.id]);
      }
      final fresh = svc.evaluate().map((d) => d.id);
      expect(fresh, contains('bounty_one'));
    });
  });
}

const _iconNames = [
  'build',
  'map',
  'terrain',
  'emojiEvents',
  'scale',
  'inventory2',
  'lightbulb',
  'warning',
  'speed',
  'vibration',
  'directionsBoat',
  'flip',
  'playArrow',
  'replay',
  'lockOpen',
  'timer',
  'checkCircle',
  'listAlt',
  'deleteSweep',
  'height',
  'accountTree',
  'science',
  'layers',
  'straighten',
  'edit',
];
