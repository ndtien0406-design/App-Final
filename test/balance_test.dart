@Tags(['fast'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';

Simulation _run(Level level, List<Beam> beams, [double collapse = 1.0]) {
  final sim = Simulation(level, beams, collapse);
  var i = 0;
  while (!sim.reachedEnd && !sim.failed && i++ < 100) {
    sim.step(0.25);
  }
  return sim;
}

List<Beam> _model(Level level) => level.presetEvidence!.successful;
List<Beam> _road(Level level) =>
    _model(level).where((b) => b.material == BridgeMaterial.road).toList();
int _total(List<Beam> beams) => beams.fold<int>(0, (s, b) => s + b.cost);

Anchor _anchor(Level level, String id) {
  for (final a in level.anchors) {
    if (a.id == id) return a;
  }
  final p = Lattice.parse(id)!;
  return Lattice.joint(level, p.x, p.y);
}

Beam? _beam(
  Level level,
  List<Beam> placed,
  String from,
  String to,
  BridgeMaterial material,
) {
  final check = Rules.validate(
    _anchor(level, from),
    _anchor(level, to),
    placed,
    level,
    material,
  );
  return check.allowed
      ? Beam(
          id: '${material.serializedName[0]}:$from-$to',
          fromId: from,
          toId: to,
          length: check.length,
          cost: check.cost,
          material: material,
        )
      : null;
}

List<Beam> _design(Level level, String spec) {
  final custom = <Beam>[];
  for (final part in spec.split('/')) {
    final kv = part.trim().split(':');
    final mat = BridgeMaterial.values.firstWhere(
      (m) => m.serializedName.startsWith(kv[0]),
    );
    custom.addAll(level.chain(mat, kv[1]));
  }
  return custom.any((b) => b.material.isRoadSurface)
      ? custom
      : [..._road(level), ...custom];
}

bool _validateAll(Level level, List<Beam> beams) {
  for (var i = 0; i < beams.length; i++) {
    final b = beams[i];
    final check = Rules.validate(
      _anchor(level, b.fromId),
      _anchor(level, b.toId),
      beams.take(i).toList(),
      level,
      b.material,
    );
    if (!check.allowed) return false;
  }
  return true;
}

const Map<int, String> _optimized = {
  1: 'W:0,3 1,2; 4,3 3,2; 1,2 2,1 3,2; 2,1 2,2',
  4: 'S:0,3 1,2; 3,3 2,2/W:3,3 4,2; 6,3 5,2',
  6: 'C:0,3 0.5,2 1,3; 4,3 3.5,2 3,3; 0.5,2 2,3/H:0,1 0.5,2; 4,1 3.5,2',
  8:
      'R:0,2 1,2 2,1.5 3,1.5 4,1.5 5,1.5 6,1.5 7,1.5 8,2 9,2/'
      'C:0,0 1,2; 0,0 2,1.5; tower_450_0 3,1.5; tower_450_0 4,1.5; tower_450_0 5,1.5; tower_450_0 6,1.5; 9,0 7,1.5; 9,0 8,2',
  // Màn 11: bỏ sợi tower_7 -> 9,2 của lời giải mẫu: 10 sợi cáp là mức 3 sao.
  11: 'C:tower_3 2,2; tower_3 3,2; tower_3 4,2; tower_3 5,2; tower_7 5,2; tower_7 6,2; tower_7 7,2; tower_7 8,2; 0,0 1,2; 10,0 9,2',
  // Màn 12: chỉ 7 dây + 2 pít-tông, rẻ hơn mẫu nhưng sát giới hạn bền.
  12: 'C:0,3 1,2 1,3; 1,2 2,3; 1,2 3,3; 6,3 5,2; 5,2 5,3; 5,2 4,3; 5,2 3,3/H:1,1 1,2; 5,1 5,2',
};

void main() {
  group('BalanceTest', () {
    test('threeStarsIsAttainableOnEveryLevel', () {
      for (final level in Levels.all) {
        final beams = _optimized.containsKey(level.id)
            ? _design(level, _optimized[level.id]!)
            : _model(level);
        expect(_validateAll(level, beams), isTrue, reason: level.name);
        expect(Rules.evaluate(level, beams).passed, isTrue, reason: level.name);
        final sim = _run(level, beams);
        expect(sim.brokenCount, equals(0), reason: level.name);
        expect(
          sim.budgetStars(_total(beams)),
          equals(3),
          reason:
              '${level.name} cost=${_total(beams)} peak=${sim.maxStressEver}',
        );
      }
    });

    test('modelsPassWithinTightBudgetsAndSomeStillNeedOptimising', () {
      const margins = [
        1.2, 1.2, 1.12, 1.12, 1.08, 1.08, 1.12, 1.08, 1.1, 1.06, //
        1.06, 1.11,
      ];
      for (var i = 0; i < Levels.all.length; i++) {
        final level = Levels.all[i];
        final margin = margins[i];
        final cost = _total(_model(level));
        final sim = _run(level, _model(level));
        expect(
          cost <= level.budget && sim.reachedEnd,
          isTrue,
          reason: level.name,
        );
        expect(sim.brokenCount, equals(0), reason: level.name);
        expect(level.budget / cost, closeTo(margin, 0.01), reason: level.name);
        expect(
          sim.budgetStars(cost),
          equals(_optimized.containsKey(level.id) ? 2 : 3),
          reason: level.name,
        );
      }
    });

    test('levelFourNeedsSteelAtItsStarLimit', () {
      final level = Levels.all[3];
      final wood = _model(level)
          .map(
            (it) => it.material != BridgeMaterial.steel
                ? it
                : _beam(
                    level,
                    const [],
                    it.fromId,
                    it.toId,
                    BridgeMaterial.wood,
                  )!,
          )
          .toList();
      expect(_run(level, wood).reachedEnd, isFalse);
      expect(level.allowedMaterials.contains(BridgeMaterial.cable), isFalse);
    });

    test('budgetStarsFollowTheThreeLimits', () {
      for (final level in Levels.all) {
        final limits = level.budgetStarLimits;
        final one = limits[0];
        final two = limits[1];
        final three = limits[2];
        expect(one > two && two > three, isTrue);
        final sim = _run(level, _model(level));
        expect(
          [
            three,
            three + 1,
            two,
            two + 1,
            one,
            one + 1,
          ].map(sim.budgetStars).toList(),
          equals([3, 2, 2, 1, 1, 0]),
        );
      }
      expect(
        _run(
          Levels.all[0],
          Levels.all[0].presetEvidence!.structuralCollapse!,
        ).budgetStars(0),
        equals(0),
      );
    });

    test('everySideQuestIsAttainable', () {
      const designs = {
        '1 stress': 'W:0,3 1,2; 0,3 2,2; 4,3 3,2; 4,3 2,2; 0,0 1,2',
        '1 height': 'W:0,3 1,2; 4,3 3,2; 1,2 2,1 3,2; 2,1 2,2',
        '2 stress': 'W:0,1 1,2.8; g2 2,2.6; g2 3,2.4; g5 4,2.2; g0 1,2.8',
        '2 height': 'W:0,1 1,2.8; g2 2,2.6; g2 3,2.4; g5 4,2.2; 2,2.6 2,1.5',
        '3 stress': 'C:0,0 1,2; 0,0 2,2; 5,0 3,2; 5,0 4,2; 2,2 4,2',
        '4 height': 'S:0,3 1,2; 3,3 2,2; 3,3 4,2; 6,3 5,2/W:5,2 5,1',
        '7 height': 'W:0,3 2,2; 4,3 2,2; 0,0 1,2; 4,0 3,2; 1,2 1,1',
        '11 height':
            'C:tower_3 2,2; tower_3 3,2; tower_3 4,2; tower_3 5,2; tower_7 5,2; tower_7 6,2; tower_7 7,2; tower_7 8,2; tower_7 9,2; 0,0 1,2; 10,0 9,2/W:5,2 5,1',
        '12 stress':
            'C:0,3 1,2 1,3; 1,2 2,3; 1,2 3,3; 6,3 5,2; 5,2 5,3; 5,2 4,3; 5,2 3,3; 1,1 2,3; 5,1 4,3; 1,1 3,3/H:1,1 1,2; 5,1 5,2',
        '9 height': 'W:g5 1,2.2; g2 2,2.4; g2 3,2.6; 5,1 4,2.8; 3,2.6 3,1.5',
      };
      final missed = <String>[];
      for (final level in Levels.all) {
        expect(level.sideQuests.length, equals(3), reason: level.name);
        for (final quest in level.sideQuests) {
          final key = '${level.id} ${quest.id}';
          final beams = quest.type == QuestType.collapseAtLeast
              ? level.presetEvidence!.structuralCollapse!
              : designs.containsKey(key)
              ? _design(level, designs[key]!)
              : _model(level);
          expect(_total(beams) <= level.budget, isTrue, reason: key);
          expect(_validateAll(level, beams), isTrue, reason: key);
          final sim = _run(level, beams);
          final res = sim.questResults().firstWhere(
            (r) => r.quest.id == quest.id,
          );
          if (!res.done) {
            missed.add('$key t=${sim.elapsed} peak=${sim.maxStressEver}');
          }
        }
      }
      expect(missed, isEmpty, reason: missed.join('; '));
    });

    test('unattachedBraceDoesNotEarnTheHeightQuest', () {
      final level = Levels.all[0];
      final beams = [
        ..._model(level),
        ...level.chain(BridgeMaterial.wood, '0,0 1,1'),
      ];
      expect(_validateAll(level, beams), isTrue);
      final sim = _run(level, beams);
      expect(sim.reachedEnd, isTrue);
      final height = sim.questResults().firstWhere(
        (q) => q.quest.type == QuestType.buildHeight,
      );
      expect(height.measured, equals(0.0));
      expect(height.done, isFalse);
    });

    test('starFlagsMatchStarsAtTheBoundaries', () {
      final level = Levels.all[0].copyWith(thriftyCost: null);
      final limit = level.budget * 7 ~/ 10;
      for (final (collapse, safe) in [(0.78, true), (0.70, false)]) {
        final sim = _run(level, _model(level), collapse);
        expect(sim.maxStressEver <= 0.85, equals(safe));
        for (final (cost, thrifty) in [(limit, true), (limit + 1, false)]) {
          final b = sim.starBreakdown(cost);
          expect(b.costLimit, equals(limit));
          expect([
            b.completed,
            b.thrifty,
            b.safe,
          ], equals([true, thrifty, safe]));
          expect(sim.stars(cost), equals(b.count));
        }
      }
    });
  });
}
