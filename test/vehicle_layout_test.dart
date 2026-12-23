// Vehicle layout: before the test run the whole vehicle (a steam locomotive
// drags a tender and two cars, ~9 units) must stand on the start bank: not
// over the gorge, not inside earth, not on top of a prop or a piece of
// scenery, wheels on the road. Checked on numbers for all campaign levels.
@Tags(['fast'])
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/scenery.dart';
import 'package:xuong_cau_flutter/scene/terrain_gen.dart';
import 'package:xuong_cau_flutter/scene/vehicle_models.dart';
import 'package:xuong_cau_flutter/scene/vehicle_park.dart';

/// Vehicle footprint at the parked pose: x range and half width in z.
({double x0, double x1, double hw, double roadY, VehicleModel m, double shift})
parkedBox(Level level) {
  final g = SceneGrid(level);
  final look = VehicleLook.ofSpec(level.testVehicle);
  final m = vehicleModel(look.kind);
  final shift = vehicleParkShift(g, look);
  final vx = g.x(g.spawn) - shift;
  return (
    x0: vx - m.rearOverhang,
    x1: vx + m.frontOverhang,
    hw: m.halfWidth,
    roadY: g.roadHeight(vx),
    m: m,
    shift: shift,
  );
}

void main() {
  test(
    'the unshifted locomotive does overhang the gorge (guards the premise)',
    () {
      final l = Levels.all.first.copyWith(vehicleStart: VehicleStart.near);
      const loco = VehicleLook(VehicleModelKind.locomotive);
      final g = SceneGrid(l);
      final m = vehicleModel(loco.kind);
      expect(g.x(g.spawn) + m.frontOverhang, greaterThan(g.left));
      expect(
        vehicleParkShift(g, loco),
        greaterThan(1.5),
      );
    },
  );

  test('park blend eases from 1 to 0', () {
    expect(vehicleParkBlend(0), 1.0);
    expect(vehicleParkBlend(10), 0.0);
    var prev = 1.0;
    for (var t = 0.0; t <= 2.0; t += 0.1) {
      final b = vehicleParkBlend(t);
      expect(b, lessThanOrEqualTo(prev + 1e-9));
      prev = b;
    }
  });

  for (final level in Levels.all) {
    test('parked vehicle of level ${level.id} stands on the bank', () {
      final g = SceneGrid(level);
      final b = parkedBox(level);
      final bad = <String>[];

      // 1. entirely behind the lip.
      if (b.x1 > g.left - 0.05) {
        bad.add(
          'nose ${b.x1.toStringAsFixed(2)} past the lip ${g.left.toStringAsFixed(2)}',
        );
      }
      // 2. the bank (road) exists under the whole length and matches the
      //    terrain surface across the vehicle width: no earth above the road,
      //    no hole below it.
      for (var x = b.x0; x <= b.x1; x += 0.25) {
        final road = g.roadHeight(x);
        for (final z in [-b.hw, 0.0, b.hw]) {
          final ground = g.bankHeight(-1, x, z);
          if ((ground - road).abs() > 0.05) {
            bad.add(
              'ground at x=${x.toStringAsFixed(2)} z=${z.toStringAsFixed(2)} '
              'is ${ground.toStringAsFixed(2)} but the road is ${road.toStringAsFixed(2)}',
            );
            break;
          }
        }
      }
      // 3. rigid long vehicle needs a flat road under all of it.
      if (b.m.kind == VehicleModelKind.locomotive) {
        final dy = (g.roadHeight(b.x1) - g.roadHeight(b.x0)).abs();
        if (dy > 0.05) {
          bad.add('rigid train on a slope, drop ${dy.toStringAsFixed(2)}');
        }
      }
      // 4. the road is steep nowhere under the vehicle.
      for (var x = b.x0; x < b.x1 - 1.0; x += 0.5) {
        final s = (g.roadHeight(x + 1.0) - g.roadHeight(x)).abs();
        if (s > 0.5) {
          bad.add(
            'road slope ${s.toStringAsFixed(2)} at x=${x.toStringAsFixed(2)}',
          );
        }
      }

      // 5. nothing stands on the vehicle footprint (plus a margin).
      final props = buildPropsData(g);
      final sc = SceneryData(g, props);
      final zHalf = b.hw + 0.25;
      for (final t in props.taken) {
        final cx = t.$1.clamp(b.x0, b.x1), cz = t.$2.clamp(-zHalf, zHalf);
        if (math.sqrt(math.pow(t.$1 - cx, 2) + math.pow(t.$2 - cz, 2)) < t.$3) {
          bad.add(
            'prop at x=${t.$1.toStringAsFixed(1)} z=${t.$2.toStringAsFixed(1)} r=${t.$3.toStringAsFixed(1)} on the vehicle',
          );
        }
      }
      for (final p in sc.placements.where((p) => p.solid)) {
        final px0 = p.x - math.max(p.rx, p.r * 0.5),
            px1 = p.x + math.max(p.rx, p.r * 0.5);
        final pz = math.max(p.rz, 0.1);
        if (px1 > b.x0 && px0 < b.x1 && p.z + pz > -zHalf && p.z - pz < zHalf) {
          bad.add(
            '${p.kind} at x=${p.x.toStringAsFixed(1)} z=${p.z.toStringAsFixed(1)} on the vehicle',
          );
        }
      }
      // 6. animals / plants must not wander through it either.
      for (final p in sc.placements.where(
        (p) => !p.solid && p.kind != 'plant',
      )) {
        if (p.x + p.r > b.x0 && p.x - p.r < b.x1 && p.z.abs() - p.r < zHalf) {
          bad.add(
            '${p.kind} range overlaps the vehicle at x=${p.x.toStringAsFixed(1)}',
          );
        }
      }

      expect(
        bad,
        isEmpty,
        reason: 'L${level.id} ${b.m.kind.name}: ${bad.join('\n')}',
      );
    });
  }
}
