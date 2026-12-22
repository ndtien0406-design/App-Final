@Tags(['fast'])
library;

import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';

final List<Level> _levels = Levels.all;
final Level _level1 = _levels[0];
final Level _open1 = _level1.copyWith(allowedMaterials: BridgeMaterial.values);

Evidence _preset(Level level) {
  expect(level.presetEvidence, isNotNull);
  return level.presetEvidence!;
}

Anchor _anchor(Level level, String id) {
  for (final a in level.anchors) {
    if (a.id == id) return a;
  }
  final p = Lattice.parse(id);
  expect(p, isNotNull, reason: id);
  return Lattice.joint(level, p!.x, p.y);
}

String _j(double x, double y) => Lattice.id(x, y);

final Beam _sample = Beam(
  id: 'cmd_b1',
  fromId: 'a_0_2',
  toId: _j(1.0, 2.0),
  length: 1.0,
  cost: 100,
  material: BridgeMaterial.road,
);

Simulation _run(Simulation sim, double seconds) {
  var frames = (seconds * 60).toInt();
  while (frames-- > 0 && !sim.reachedEnd && !sim.failed) {
    sim.step(1.0 / 60);
  }
  return sim;
}

void main() {
  group('CoreTest', () {
    test('history', () {
      final anchors = _level1.anchors;
      final empty = Design(const [], anchors);
      final one = Design([_sample], anchors);
      final history = History();
      history.push(empty);
      history.push(one);
      expect(history.undo(empty), equals(one));
      expect(history.redo(one), equals(empty));
      expect(history.canUndo, isTrue);
      expect(history.canRedo, isFalse);
      history.clear();
      expect(history.undo(empty), isNull);

      final small = History(limit: 2);
      for (var i = 0; i < 3; i++) {
        small.push(empty);
      }
      small.undo(empty);
      small.undo(empty);
      expect(small.canUndo, isFalse);
    });

    test('placementRules', () {
      PlacementCheck check(
        String a,
        String b, {
        List<Beam> beams = const [],
        BridgeMaterial material = BridgeMaterial.road,
      }) => Rules.validate(
        _anchor(_level1, a),
        _anchor(_level1, b),
        beams,
        _open1,
        material,
      );

      expect(
        check('a_0_2', _j(1.0, 2.0), beams: [_sample]).errorCode,
        equals('DUPLICATE_BEAM'),
      );
      expect(check('a_0_2', _j(3.0, 2.0)).errorCode, equals('LENGTH_EXCEEDED'));
      expect(
        check('a_0_2', _j(3.0, 2.0), material: BridgeMaterial.cable).allowed,
        isTrue,
      );
      expect(
        check('a_0_2', _j(3.0, 2.0), material: BridgeMaterial.cable).cost,
        equals(180),
      );
      expect(check('a_0_2', 'a_0_2').errorCode, equals('SELF_CONNECTION'));
      expect(
        Rules.validate(
          _anchor(_level1, 'a_0_2'),
          _anchor(_level1, _j(1.0, 2.0)),
          const [],
          _level1,
          BridgeMaterial.cable,
        ).errorCode,
        equals('MATERIAL_LOCKED'),
      );
      expect(check('a_0_2', 'a_0_3').errorCode, equals('ROAD_TOO_STEEP'));
      expect(check(_j(1.0, 3.0), _j(2.0, 3.0)).allowed, isTrue);
      expect(check(_j(1.0, 2.0), _j(1.5, 1.5)).allowed, isTrue);
      expect(check(_j(1.0, 2.0), _j(1.5, 2.5)).allowed, isTrue);
      expect(check(_j(1.0, 2.0), _j(2.0, 2.0)).allowed, isTrue);
      expect(
        check('a_0_2', _j(0.5, 2.0), material: BridgeMaterial.wood).allowed,
        isTrue,
      );
      expect(check('a_0_2', _j(0.5, 2.0)).allowed, isTrue);
      expect(
        check(
          _j(1.0, 2.0),
          _j(1.0, 2.25),
          material: BridgeMaterial.wood,
        ).errorCode,
        equals('LENGTH_TOO_SHORT'),
      );
      expect(
        check('a_0_0', _j(0.0, 1.0), material: BridgeMaterial.wood).allowed,
        isTrue,
      );
      expect(
        check('a_4_0', _j(4.5, 1.0), material: BridgeMaterial.wood).allowed,
        isTrue,
      );
      expect(
        check(
          _j(1.0, 2.0),
          _j(2.0, 4.0),
          material: BridgeMaterial.wood,
        ).errorCode,
        equals('OUT_OF_AREA'),
      );
      expect(
        check('a_4_0', _j(6.0, 0.0), material: BridgeMaterial.wood).errorCode,
        equals('OUT_OF_AREA'),
      );

      final boat = _levels[4];
      final low = Rules.validate(
        _anchor(boat, _j(2.0, 3.5)),
        _anchor(boat, _j(3.0, 3.5)),
        const [],
        boat,
        BridgeMaterial.wood,
      );
      expect(low.errorCode, equals('BOAT_CLEARANCE'));
      expect(
        Rules.validate(
          _anchor(boat, _j(2.0, 3.0)),
          _anchor(boat, _j(3.0, 3.0)),
          const [],
          boat,
          BridgeMaterial.road,
        ).allowed,
        isTrue,
      );
      final rocky = _levels[4].copyWith(maxBeamLength: 6.0);
      final blocked = Rules.validate(
        _anchor(rocky, 'a_0_4'),
        _anchor(rocky, 'a_5_4'),
        const [],
        rocky,
        BridgeMaterial.wood,
      );
      expect(blocked.errorCode, equals('OBSTACLE_INTERSECTION'));
      expect(
        Geometry.beamCost(math.sqrt(2.0), 100, BridgeMaterial.hydraulic),
        equals(240),
      );
    });

    test('mirrorAndTriangulate', () {
      final mirrored = Rules.mirror(_open1, [_sample]);
      expect(mirrored.length, equals(1));
      expect({
        mirrored[0].fromId,
        mirrored[0].toId,
      }, equals({_j(3.0, 2.0), 'a_4_2'}));

      final extra = Rules.autoTriangulate(_open1, const [], _sample);
      expect(extra.length, equals(2));
      expect(extra.every((b) => b.material == BridgeMaterial.wood), isTrue);
      expect(extra.map((b) => b.toId).toSet().length, equals(1));
      expect(extra.map((b) => b.id).toSet().length, equals(extra.length));
    });

    test('mandatoryScenariosOnEveryLevel', () {
      for (final level in _levels) {
        final p = _preset(level);
        final disconnected = Rules.evaluate(level, p.disconnected);
        expect(disconnected.isContinuous, isFalse, reason: level.name);
        expect(disconnected.isWithinBudget, isTrue, reason: level.name);
        final over = Rules.evaluate(level, p.overBudget);
        expect(over.isContinuous, isTrue, reason: level.name);
        expect(over.isWithinBudget, isFalse, reason: level.name);
        final good = Rules.evaluate(level, p.successful);
        expect(good.passed, isTrue, reason: level.name);

        for (final beams in [p.successful, p.overBudget]) {
          final placed = <Beam>[];
          for (final beam in beams) {
            final a = _anchor(level, beam.fromId);
            expect(Lattice.isFixed(a) || Lattice.isFree(a), isTrue);
            final check = Rules.validate(
              a,
              _anchor(level, beam.toId),
              placed,
              level,
              beam.material,
            );
            expect(
              check.allowed,
              isTrue,
              reason: '${level.name} ${beam.id}: ${check.errorCode}',
            );
            expect(check.cost, equals(beam.cost));
            placed.add(beam);
          }
        }
      }
    });

    test('difficultyCurve', () {
      expect(
        _levels.map((l) => l.difficulty).toList(),
        equals([1, 2, 3, 4, 5, 5, 2, 3, 4, 5, 5, 5]),
      );
      expect(
        _levels.map((l) => l.allowedMaterials.length).toList(),
        equals([2, 2, 3, 3, 4, 5, 2, 3, 2, 4, 4, 5]),
      );
      for (final level in _levels) {
        final deckY = _anchor(level, level.startAnchorId).y;
        expect(
          level.anchors.any((a) => a.y < deckY && a.isGround),
          isTrue,
          reason: level.name,
        );
        expect(
          level.anchors.every(Lattice.isFixed),
          isTrue,
          reason: level.name,
        );
        expect(
          Lattice.points(level).any((p) => p.y < deckY),
          isTrue,
          reason: level.name,
        );
      }
    });

    test('bareDeckCollapsesOnEveryLevel', () {
      for (final level in _levels) {
        final deck = _preset(level).structuralCollapse!;
        expect(Rules.evaluate(level, deck).passed, isTrue, reason: level.name);
        final sim = _run(Simulation(level, deck), 20.0);
        expect(
          sim.failed,
          isTrue,
          reason: '${level.name}: max=${sim.maxStressEver}',
        );
      }
    });

    test('modelDesignsCrossWithoutBreaking', () {
      expect(_levels.length, equals(12));
      for (final level in _levels) {
        final beams = _preset(level).successful;
        final sim = _run(Simulation(level, beams), 20.0);
        expect(
          sim.reachedEnd,
          isTrue,
          reason: '${level.name}: t=${sim.elapsed} broken=${sim.brokenCount}',
        );
        expect(sim.brokenCount, equals(0), reason: level.name);
        expect(sim.boatCollided, isFalse, reason: level.name);
        expect(sim.failureReason, isNull);
        expect(sim.replayFrames().length, greaterThan(10));
      }
    });

    test('onlyRoadMakesThePathAndStructureMustReachTheBank', () {
      final deck = _preset(_level1).structuralCollapse!;
      expect(deck.every((b) => b.material == BridgeMaterial.road), isTrue);
      final timberDeck = deck
          .map((b) => b.copyWith(material: BridgeMaterial.wood))
          .toList();
      expect(Rules.evaluate(_level1, timberDeck).isContinuous, isFalse);
      final floating = Beam(
        id: 'f',
        fromId: _j(1.0, 3.0),
        toId: _j(2.0, 3.0),
        length: 1.0,
        cost: 80,
        material: BridgeMaterial.wood,
      );
      final result = Rules.evaluate(_level1, [...deck, floating]);
      expect(result.passed, isFalse);
      expect(result.unmetReason!.startsWith('Kết cấu chưa tới bờ'), isTrue);
    });

    test('launchRampCanLandOnTheFarBankWithoutAContinuousRoad', () {
      final ramp = [
        ..._level1.chain(BridgeMaterial.road, '0,2 1,2 2,2 2.5,1.5'),
        ..._level1.chain(
          BridgeMaterial.wood,
          '0,3 1,2; 0,3 2,2; 0,0 1.5,1; 1,2 1.5,1; 2,2 1.5,1; 1.5,1 2.5,1.5; 1,2 2.5,1.5',
        ),
      ];
      for (var i = 0; i < ramp.length; i++) {
        final beam = ramp[i];
        final placement = Rules.validate(
          _anchor(_level1, beam.fromId),
          _anchor(_level1, beam.toId),
          ramp.take(i).toList(),
          _level1,
          beam.material,
        );
        expect(
          placement.allowed,
          isTrue,
          reason: '${beam.id} ${placement.errorCode}',
        );
      }
      final check = Rules.evaluate(_level1, ramp);
      expect(check.canRun, isTrue, reason: check.unmetReason);
      expect(check.isContinuous, isFalse);
      expect(Rules.evaluate(_level1.copyWith(budget: 1), ramp).canRun, isFalse);
      expect(Rules.evaluate(_level1, const []).canRun, isFalse);
      final sim = _run(Simulation(_level1, ramp), 20.0);
      final inGap = sim
          .replayFrames()
          .where(
            (f) =>
                f.vehicles.single.airborne &&
                f.vehicles.single.x >= 2.9 &&
                f.vehicles.single.x <= 3.85,
          )
          .toList();
      expect(inGap.length, greaterThanOrEqualTo(4));
      expect(sim.reachedEnd, isTrue);
      expect(sim.brokenCount, equals(0));
      expect(
        sim.events.any(
          (e) => e.type == SimEventType.vehicleImpact && e.x >= 4.0,
        ),
        isTrue,
      );
      expect(sim.replayFrames().last.vehicles.single.x, greaterThan(4.0));
    });

    test('aShortFlatRoadCanBeTestedButDoesNotClearTheGap', () {
      final road = [
        ..._level1.chain(BridgeMaterial.road, '0,2 1,2'),
        ..._level1.chain(BridgeMaterial.wood, '0,3 1,2'),
      ];
      expect(Rules.evaluate(_level1, road).canRun, isTrue);
      final sim = _run(Simulation(_level1, road), 20.0);
      expect(sim.failed, isTrue);
      expect(sim.reachedEnd, isFalse);
    });

    test('staticPreview', () {
      final stress = Rules.staticStress(_level1, _preset(_level1).successful);
      expect(stress.length, equals(_preset(_level1).successful.length));
      expect(stress.values.every((v) => v >= 0.0 && v <= 1.2), isTrue);
    });

    test('progressiveCollapse', () {
      final sim = _run(
        Simulation(_level1, _preset(_level1).successful, 0.1),
        12.0,
      );
      expect(sim.reachedEnd, isFalse);
      expect(sim.failed, isTrue);
      expect(sim.failureReason, isNotNull);
      expect(sim.brokenCount, greaterThan(0));
      expect(sim.stars(400), equals(0));
      final top = sim.topStressed(3);
      expect(top.map((t) => t.rank).toList(), equals([1, 2, 3]));
      expect(top.first.didBreak, isTrue);

      final time = sim.elapsed;
      sim.step(0.016);
      expect(sim.elapsed, equals(time));
    });

    test('latticeJoints', () {
      expect(_j(1.5, 2.8), equals('j_150_280'));
      expect(Lattice.parse('j_150_280'), equals(const GridPoint(1.5, 2.8)));
      expect(Lattice.parse('a_1_2'), isNull);

      final points = Lattice.points(_level1);
      expect(points.contains(const GridPoint(2.5, 1.5)), isTrue);
      expect(points.contains(const GridPoint(0.5, 0.0)), isTrue);
      expect(
        Lattice.buildArea(_level1),
        equals(const BuildArea(-1.5, -1.0, 5.5, 4.0)),
      );
      expect(points.contains(const GridPoint(-0.5, 1.5)), isTrue);
      expect(points.contains(const GridPoint(4.5, 1.5)), isTrue);
      expect(points.contains(const GridPoint(2.0, -1.0)), isTrue);
      expect(
        points.any(
          (p) =>
              p.x < -1.5 ||
              p.x > 5.5 ||
              (p.y > 3.5 && p.x >= 0.6 && p.x <= 3.4),
        ),
        isFalse,
      );
      expect(Lattice.inArea(_level1, -0.5, 2.5), isFalse);
      final extensionJoint = Lattice.joint(_level1, -0.5, 1.5);
      expect(
        Rules.validate(
          extensionJoint,
          _anchor(_level1, 'a_0_2'),
          const [],
          _level1,
          BridgeMaterial.wood,
        ).allowed,
        isTrue,
      );
      expect(
        Rules.validate(
          extensionJoint,
          _anchor(_level1, 'a_0_3'),
          const [],
          _level1,
          BridgeMaterial.wood,
        ).errorCode,
        equals('OBSTACLE_INTERSECTION'),
      );
      expect(
        Lattice.points(_levels[1]).contains(const GridPoint(1.0, 2.8)),
        isTrue,
      );
      expect(
        Lattice.points(_levels[1]).contains(const GridPoint(2.5, 2.5)),
        isTrue,
      );

      final deck = [
        _sample,
        Beam(
          id: 'r2',
          fromId: _j(1.0, 2.0),
          toId: _j(2.0, 2.0),
          length: 1.0,
          cost: 100,
        ),
      ];
      final full = Lattice.sync(_level1, deck);
      expect(full.anchors.length, equals(_level1.anchors.length + 2));
      expect(
        Lattice.sync(full, deck.take(1).toList()).anchors.length,
        equals(_level1.anchors.length + 1),
      );
      expect(Lattice.sync(full, const []).anchors, equals(_level1.anchors));
      expect(Lattice.joint(_levels[5], 2.0, 3.0).isSplitJoint, isTrue);
      expect(
        Lattice.joint(_level1, 0.0, 2.0),
        equals(_anchor(_level1, 'a_0_2')),
      );
      expect(
        Lattice.nearest(_level1, 2.6, 1.4),
        equals(const GridPoint(2.5, 1.5)),
      );
    });

    test('noBridgeFails', () {
      final sim = _run(Simulation(_level1, const []), 30.0);
      expect(sim.failed, isTrue);
      expect(sim.reachedEnd, isFalse);
    });
  });
}
