// Chiến dịch 12 màn: thứ tự/mở khóa tuần tự, tổng sao 36 và hai màn cuối
// (11 Vực Tàu Hỏa, 12 Hẻm Bão Đêm): lời giải mẫu thắng, cầu rỗng/rẻ thất bại,
// 3 sao khả thi nhưng không tầm thường.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

Simulation _run(Level level, List<Beam> beams) {
  final sim = Simulation(level, beams);
  var i = 0;
  while (!sim.reachedEnd && !sim.failed && i++ < 100) {
    sim.step(0.25);
  }
  return sim;
}

int _total(List<Beam> beams) => beams.fold<int>(0, (s, b) => s + b.cost);

Level _level(int id) => Levels.all.firstWhere((l) => l.id == id);

List<Beam> _chain(Level level, String spec) {
  final out = <Beam>[];
  for (final part in spec.split('/')) {
    final kv = part.trim().split(':');
    final mat = BridgeMaterial.values.firstWhere(
      (m) => m.serializedName.startsWith(kv[0]),
    );
    out.addAll(level.chain(mat, kv[1]));
  }
  return out;
}

List<Beam> _roadOf(Level level) => level.presetEvidence!.successful
    .where((b) => b.material.isRoadSurface)
    .toList();

/// Mức 3 sao đã biết của từng màn mới: chỉ đủ kết cấu, bỏ thêm sợi nào là hỏng.
const Map<int, String> _threeStar = {
  11: 'C:tower_3 2,2; tower_3 3,2; tower_3 4,2; tower_3 5,2; tower_7 5,2; tower_7 6,2; tower_7 7,2; tower_7 8,2; 0,0 1,2; 10,0 9,2',
  12: 'C:0,3 1,2 1,3; 1,2 2,3; 1,2 3,3; 6,3 5,2; 5,2 5,3; 5,2 4,3; 5,2 3,3/H:1,1 1,2; 5,1 5,2',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Campaign', () {
    test('twelveSequentialLevelsWithThirtySixStars', () {
      expect(
        Levels.all.map((l) => l.id),
        equals(List.generate(12, (i) => i + 1)),
      );
      expect(
        Levels.all.fold<int>(0, (s, l) => s + l.budgetStarLimits.length),
        36,
      );
      final names = Levels.all.map((l) => l.name).toSet();
      expect(names.length, 12);
      expect(Levels.all[10].name, startsWith('Màn 11:'));
      expect(Levels.all[11].name, startsWith('Màn 12:'));
    });

    test('everyLevelHasStoryWeatherAndTime', () {
      const kinds = {'day', 'night', 'rain', 'storm'};
      for (final l in Levels.all) {
        expect(l.story, isNotNull, reason: l.name);
        expect(l.story!.length, greaterThan(40), reason: l.name);
        expect(kinds.contains(l.weather), isTrue, reason: l.name);
        expect(l.timeOfDay, inInclusiveRange(0.0, 24.0), reason: l.name);
        expect(l.sideQuests.length, 3, reason: l.name);
      }
      // Các màn cũ giữ nguyên tên/mô tả cơ chế; hai màn cuối nhắm vào đêm và chiều tà.
      expect(_level(12).weather, 'storm');
      expect(_level(12).timeOfDay, greaterThan(20));
      expect(_level(11).timeOfDay, inInclusiveRange(16.5, 18.5));
    });

    testWidgets('levelsUnlockOneAfterAnother', (tester) async {
      SharedPreferences.setMockInitialValues({
        for (var i = 1; i <= 10; i++)
          ((i >= 1 && i <= 6) ? 'p2_$i' : 'progress_$i'):
              '{"done":true,"stars":3,"beams":[]}',
      });
      final store = await Store.open();
      final sfx = SfxService()..muted = true;
      final game = GameViewModel(
        store: store,
        sfx: sfx,
        music: MusicService(sfx),
      );
      addTearDown(game.dispose);
      await tester.pump();
      // Không có plugin âm thanh trong test: bỏ qua lỗi kênh nền tảng.
      while (tester.takeException() != null) {}
      expect(game.unlocked(_level(10)), isTrue);
      expect(game.unlocked(_level(11)), isTrue);
      expect(game.unlocked(_level(12)), isFalse);
      store.saveProgress(
        11,
        const LevelProgress(isCompleted: true, starsEarned: 2),
      );
      expect(game.unlocked(_level(12)), isTrue);
    });
  });

  for (final id in [11, 12]) {
    group('NewLevel$id', () {
      final level = _level(id);

      test('modelWinsAndCrossesWithoutBreaking', () {
        final beams = level.presetEvidence!.successful;
        expect(Rules.evaluate(level, beams).passed, isTrue);
        final sim = _run(level, beams);
        expect(sim.reachedEnd, isTrue, reason: '${sim.failureReason}');
        expect(sim.brokenCount, 0);
        expect(sim.boatCollided, isFalse);
        expect(sim.collectedStarIds.length, level.starCheckpoints.length);
        expect(_total(beams), lessThanOrEqualTo(level.budget));
        expect(sim.budgetStars(_total(beams)), 2);
      });

      test('emptyOrCheapBridgesFail', () {
        final evidence = level.presetEvidence!;
        // Chỉ mặt đường: sập.
        final deck = _run(level, evidence.structuralCollapse!);
        expect(deck.failed, isTrue);
        expect(deck.budgetStars(_total(evidence.structuralCollapse!)), 0);
        // Thiếu nửa mặt đường: không liên tục.
        expect(
          Rules.evaluate(level, evidence.disconnected).isContinuous,
          isFalse,
        );
        // Quá ngân sách: không được chạy.
        final over = Rules.evaluate(level, evidence.overBudget);
        expect(over.isWithinBudget, isFalse);
        expect(over.passed, isFalse);
        // Bỏ một nửa dây/thanh của lời giải mẫu: hỏng.
        final model = evidence.successful;
        final support = model.where((b) => !b.material.isRoadSurface).toList();
        final half = [..._roadOf(level), ...support.take(support.length ~/ 2)];
        final cheap = _run(level, half);
        expect(cheap.reachedEnd, isFalse);
        expect(cheap.budgetStars(_total(half)), 0);
      });

      test('threeStarsIsReachableButNotTrivial', () {
        final beams = [..._roadOf(level), ..._chain(level, _threeStar[id]!)];
        final sim = _run(level, beams);
        final cost = _total(beams);
        expect(sim.reachedEnd, isTrue, reason: '${sim.failureReason}');
        expect(sim.brokenCount, 0);
        expect(sim.budgetStars(cost), 3);
        expect(cost, lessThan(_total(level.presetEvidence!.successful)));
        // Sát giới hạn 3 sao: dư không quá 8% (không có chỗ để lãng phí).
        expect(level.thriftyCost! - cost, lessThan(level.thriftyCost! * 0.08));
        // Không tầm thường: bỏ bất kỳ thanh nào của thiết kế 3 sao đều hỏng.
        final support = beams.where((b) => !b.material.isRoadSurface).toList();
        for (final out in support) {
          final fewer = beams.where((b) => b != out).toList();
          final r = _run(level, fewer);
          expect(
            r.reachedEnd && r.brokenCount == 0,
            isFalse,
            reason: '${level.name}: bỏ ${out.id} vẫn qua được',
          );
        }
      });
    });
  }

  test('level12NeedsTheHydraulicLiftForTheBoat', () {
    final level = _level(12);
    final model = level.presetEvidence!.successful;
    final fixed = model
        .where((b) => b.material != BridgeMaterial.hydraulic)
        .toList();
    final sim = _run(level, fixed);
    expect(sim.reachedEnd, isFalse);
    expect(sim.boatCollided, isTrue);
    expect(level.boatChallenge!.enabled, isTrue);
    expect(level.splitJoints, isNotEmpty);
  });

  test('level11HasNoCheapWoodOrSteelShortcut', () {
    final level = _level(11);
    // Dùng gỗ/thép chống từ chân trụ (không có cáp từ đầu trụ) không thắng được.
    final strutOnly = [
      ..._roadOf(level),
      ..._chain(
        level,
        'S:0,3 1,2; 3,3 2,2; 3,3 3,2; 3,3 4,2; 7,3 6,2; 7,3 7,2; 7,3 8,2; 10,3 9,2/W:3,3 5,2; 7,3 5,2',
      ),
    ];
    final sim = _run(level, strutOnly);
    expect(sim.reachedEnd && sim.brokenCount == 0, isFalse);
  });
}
