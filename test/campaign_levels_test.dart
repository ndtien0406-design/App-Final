// Chiến dịch 10 màn, mở khóa tuần tự và tương thích bản lưu cũ.
@Tags(['fast'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/db/codec.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Campaign', () {
    test('tenSequentialLevelsWithThirtyStars', () {
      expect(
        Levels.all.map((l) => l.id),
        equals(List.generate(10, (i) => i + 1)),
      );
      expect(
        Levels.all.fold<int>(0, (s, l) => s + l.budgetStarLimits.length),
        30,
      );
      final names = Levels.all.map((l) => l.name).toSet();
      expect(names.length, 10);
    });

    test('everyLevelHasStoryWeatherAndTime', () {
      for (final l in Levels.all) {
        expect(l.story, isNotNull, reason: l.name);
        expect(l.story!.length, greaterThan(40), reason: l.name);
        expect(l.weather, 'day', reason: l.name);
        expect(l.timeOfDay, inInclusiveRange(7.0, 16.0), reason: l.name);
        expect(l.sideQuests.length, 3, reason: l.name);
      }
    });

    testWidgets('levelsUnlockOneAfterAnother', tags: 'widget', (tester) async {
      SharedPreferences.setMockInitialValues({
        for (var i = 1; i <= 8; i++)
          ((i >= 1 && i <= 6) ? 'p2_$i' : 'progress_$i'):
              '{"done":true,"stars":3,"beams":[]}',
      });
      final store = await Store.open();
      store.lastLevel = 12;
      final sfx = SfxService()..muted = true;
      final game = GameViewModel(
        store: store,
        sfx: sfx,
        music: MusicService(sfx),
      );
      addTearDown(game.dispose);
      await tester.pump();
      // Không có plugin âm thanh trong test: bỏ qua lỗi kênh nền tảng.
      expect(tester.takeException(), isNull);
      expect(game.level.id, 9);
      expect(game.unlocked(_level(9)), isTrue);
      expect(game.unlocked(_level(10)), isFalse);
      store.saveProgress(9, const LevelProgress(isCompleted: true));
      expect(game.unlocked(_level(10)), isTrue);
      game.play(_level(10), showIntro: false);
      game.openLevel(game.levelEntry!);
      expect(game.nextLevel, isNull);
    });
  });

  test('màn 6: cầu cố định cho tàu và xe đi qua', () {
    final level = _level(6);
    final evidence = level.presetEvidence!;
    final model = evidence.successful;
    final sim = _run(level, model);
    expect(level.splitJoints, isEmpty);
    expect(level.boatChallenge!.enabled, isTrue);
    expect(sim.reachedEnd, isTrue, reason: sim.failureReason);
    expect(sim.brokenCount, 0);
    expect(sim.boatCollided, isFalse);
    expect(sim.budgetStars(_total(model)), 3);
    expect(Rules.evaluate(level, evidence.disconnected).isContinuous, isFalse);
    expect(Rules.evaluate(level, evidence.overBudget).isWithinBudget, isFalse);
  });

  testWidgets('bản nháp màn 6 cũ giữ mặt đường và bỏ thanh thủy lực', (
    tester,
  ) async {
    final level = _level(6);
    final deck = level.chain(BridgeMaterial.road, '0,3 1,3 2,3 3,3 4,3');
    SharedPreferences.setMockInitialValues({
      'split_6': jsonEncode([Lattice.id(2.0, 3.0)]),
      'p2_6': jsonEncode({
        'beams': [
          ...deck.map(beamToJson),
          {...beamToJson(deck.first), 'id': 'retired', 'material': 'HYDRAULIC'},
        ],
      }),
    });
    final store = await Store.open();
    expect(store.progress(level.id).savedBeams.map((b) => b.id),
        deck.map((b) => b.id));
    final sfx = SfxService()..muted = true;
    final game = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
    addTearDown(game.dispose);
    game.play(level, showIntro: false, resumeDraft: true);
    game.openLevel(game.levelEntry!);
    expect(game.beams.map((beam) => beam.id), deck.map((beam) => beam.id));
    expect(game.point(Lattice.id(2.0, 3.0))!.isSplitJoint, isFalse);
  });
}
