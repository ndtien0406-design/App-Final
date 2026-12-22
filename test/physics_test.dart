@Tags(['fast'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';

Simulation _drive(Simulation sim, int fps, [double seconds = 30.0]) {
  var frames = (seconds * fps).toInt();
  while (frames-- > 0 && !sim.reachedEnd && !sim.failed) {
    sim.step(1.0 / fps);
  }
  return sim;
}

bool _finite(SimFrame f) =>
    f.beams.every(
      (b) => [
        b.x1,
        b.y1,
        b.x2,
        b.y2,
        b.stressRatio,
      ].every((v) => v.isFinite && v.abs() < 100),
    ) &&
    f.vehicles.every(
      (v) =>
          v.x.isFinite &&
          v.y.isFinite &&
          v.angle.isFinite &&
          v.x.abs() < 100 &&
          v.y.abs() < 100,
    );

void main() {
  group('PhysicsTest', () {
    test('sameResultAtAnyFrameRate', () {
      final cases = [...Levels.all.map((l) => (l, 1.0)), (Levels.all[0], 0.1)];
      for (final (level, scale) in cases) {
        final beams = level.presetEvidence!.successful;
        final runs = [
          30,
          60,
          120,
        ].map((fps) => _drive(Simulation(level, beams, scale), fps)).toList();
        final f0 = runs[0].frame();
        for (final other in runs.skip(1)) {
          final fo = other.frame();
          expect(fo.time, equals(f0.time), reason: level.name);
          expect(fo.beams, equals(f0.beams), reason: level.name);
          expect(fo.vehicles, equals(f0.vehicles), reason: level.name);
          expect(other.events, equals(runs[0].events), reason: level.name);
          expect(other.maxStressEver, equals(runs[0].maxStressEver));
        }
      }

      final level = Levels.all[2];
      final partial = [30, 60, 120].map((fps) {
        final sim = Simulation(level, level.presetEvidence!.successful);
        for (var i = 0; i < 3 * fps; i++) {
          sim.step(1.0 / fps);
        }
        return sim.frame();
      }).toList();
      expect(partial[1].beams, equals(partial[0].beams));
      expect(partial[2].beams, equals(partial[0].beams));
    });

    test('neverExplodes', () {
      for (final base in Levels.all) {
        final level = base.copyWith(allowedMaterials: BridgeMaterial.values);
        for (final material in BridgeMaterial.values) {
          final beams = <Beam>[];
          final deckY = level.anchors
              .firstWhere((a) => a.id == level.startAnchorId)
              .y;
          final joints = [
            ...level.anchors,
            ...Lattice.points(level)
                .where(
                  (p) =>
                      p.x % 1.0 == 0.0 &&
                      p.y % 1.0 == 0.0 &&
                      (p.y - deckY).abs() <= 1.0,
                )
                .map((p) => Lattice.joint(level, p.x, p.y)),
          ];
          for (final a in joints) {
            for (final b in joints) {
              if (a.id.compareTo(b.id) < 0) {
                final check = Rules.validate(a, b, beams, level, material);
                if (check.allowed) {
                  beams.add(
                    Beam(
                      id: '${a.id}-${b.id}',
                      fromId: a.id,
                      toId: b.id,
                      length: check.length,
                      cost: check.cost,
                      material: material,
                    ),
                  );
                }
              }
            }
          }
          for (final scale in [1.0, 0.45, 0.05]) {
            final sim = Simulation(level, beams, scale);
            var i = 0;
            while (!sim.reachedEnd && !sim.failed && i++ < 2000) {
              final f = sim.step(i % 7 == 0 ? 1.0 : 1.0 / 45);
              expect(
                _finite(f),
                isTrue,
                reason: '${level.name} $material $scale t=${sim.elapsed}',
              );
            }
          }
        }
      }
    });

    test('cableNeverPushes', () {
      final level = Levels.all[0];
      final beams = [
        Beam(
          id: 'c',
          fromId: 'a_0_2',
          toId: Lattice.id(1.0, 2.0),
          length: 1.0,
          cost: 60,
          material: BridgeMaterial.cable,
        ),
      ];
      final s = Structure(Lattice.resolve(level, beams), beams, 1.0);
      final free = !s.members[0].b.isFixed ? s.members[0].b : s.members[0].a;
      free.px = 0.5;
      s.accumulate(0.0, false);
      expect(free.fx, equals(0.0));
      expect(free.fy, equals(0.0));
      s.stress();
      expect(s.members[0].stressRatio, equals(0.0));
      free.px = 1.1;
      s.accumulate(0.0, false);
      expect(free.fx, lessThan(0));
    });

    test('fractureContinuesInSlowMotionAt120Hz', () {
      final level = Levels.all.firstWhere((l) => l.id == 8);
      final sim = Simulation(level, level.presetEvidence!.structuralCollapse!);
      const dt = 1.0 / 120;
      SimFrame? fractured;
      for (var i = 0; i < 3600; i++) {
        final f = sim.step(dt);
        if (f.events.any((e) => e.type == SimEventType.beamBreak)) {
          fractured = f;
          break;
        }
      }
      expect(fractured, isNotNull);
      final next = sim.step(dt);
      expect(fractured!.slowMotion, isTrue);
      expect(next.time, greaterThan(fractured.time));
      expect(next.time - fractured.time, lessThan(dt));
    });

    test('hangingLoadMatchesHooke', () {
      final level = Levels.all[0].copyWith(
        anchors: const [
          Anchor(id: 'top', x: 0.0, y: 0.0, isGround: true, isStart: true),
          Anchor(id: 'low', x: 0.0, y: 1.0),
          Anchor(id: 'e', x: 4.0, y: 0.0, isEnd: true),
        ],
      );
      final s = Structure(level, const [
        Beam(
          id: 'h',
          fromId: 'top',
          toId: 'low',
          length: 1.0,
          cost: 150,
          material: BridgeMaterial.steel,
        ),
      ], 1.0);
      for (var i = 0; i < 4800; i++) {
        s.accumulate(kGravity, false);
        s.integrate(1.0 / 480, 1.5, 100.0, 100.0);
      }
      final node = s.members[0].b;
      final stretch = hypot2d(node.px, node.py) - 1.0;
      expect(
        stretch,
        closeTo(node.mass * kGravity / BridgeMaterial.steel.stiffnessK, 1e-5),
      );
    });

    test('eventsDescribeCrossingAndCollapse', () {
      final level = Levels.all[0];
      final beams = level.presetEvidence!.successful;
      final ok = _drive(Simulation(level, beams), 60);
      expect(
        ok.events
            .where((e) => e.type == SimEventType.vehicleEnterBridge)
            .length,
        equals(1),
      );
      expect(
        ok.events.any(
          (e) =>
              e.type == SimEventType.beamBreak ||
              e.type == SimEventType.vehicleSplash,
        ),
        isFalse,
      );
      expect(
        ok.replayFrames().expand((f) => f.events).toList(),
        equals(ok.events),
      );

      final bad = _drive(Simulation(level, beams, 0.1), 60);
      expect(bad.failed, isTrue);
      expect(
        bad.events.where((e) => e.type == SimEventType.beamBreak).length,
        equals(bad.brokenCount),
      );
      expect(
        bad.events.any((e) => e.type == SimEventType.vehicleSplash),
        isTrue,
      );
    });

    test('vehicleSlowsUphill', () {
      final level = Levels.all[1];
      final sim = Simulation(level, level.presetEvidence!.successful);
      var enter = (0.0, 0.0);
      var leave = (0.0, 0.0);
      for (var i = 0; i < 600; i++) {
        final f = sim.step(1.0 / 60);
        final x = f.vehicles[0].x;
        if (x < 1.0) enter = (x, f.time);
        if (x < 4.0) leave = (x, f.time);
      }
      final speed = (leave.$1 - enter.$1) / (leave.$2 - enter.$2);
      expect(speed, lessThan(1.6));
    });
  });
}
