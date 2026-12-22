@Tags(['fast'])
library;

import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/math3d.dart';
import 'package:xuong_cau_flutter/scene/quarry_scene.dart';
import 'package:xuong_cau_flutter/scene/terrain_gen.dart';

void main() {
  test('campfires sit in the clear part of the flat side-on build view', () {
    const size = Size(2712 / 2.6, 1220 / 2.6); // Xiaomi landscape ratio
    final bad = <String>[];
    for (final level in Levels.all) {
      final g = SceneGrid(level);
      final v = EditView(g, size);
      final props = buildPropsData(g);
      for (final f in props.campfires) {
        final s = v.project(Vec3(f.x, f.y + 0.3, f.z));
        final nx = s.dx / size.width, ny = s.dy / size.height;
        // ignore: avoid_print
        print(
          'L${level.id} ${level.biome} fire at ${nx.toStringAsFixed(2)},${ny.toStringAsFixed(2)}',
        );
        // Clear of the HUD bands, beside (not over) the bridge area, above
        // the cut bank (road line) and away from the car's start.
        if (ny < 0.26 ||
            ny > 0.76 ||
            nx < 0.03 ||
            nx > 0.97 ||
            (nx > 0.32 && nx < 0.68) ||
            f.y < g.roadHeight(f.x) + 0.05 ||
            (f.x - g.x(g.spawn)).abs() < 2.0) {
          bad.add('L${level.id}');
        }
      }
    }
    expect(bad, isEmpty);
    for (final id in [1, 2, 3, 4, 7, 8, 9]) {
      final l = Levels.all.firstWhere((l) => l.id == id);
      expect(
        buildPropsData(SceneGrid(l)).campfires,
        isNotEmpty,
        reason: 'L$id',
      );
    }
  });
}
