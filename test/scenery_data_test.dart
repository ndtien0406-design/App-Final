@Tags(['fast'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/scenery.dart';
import 'package:xuong_cau_flutter/scene/terrain_gen.dart';

void main() {
  test('every campaign level has finite scenery placements', () {
    for (final level in Levels.all) {
      final grid = SceneGrid(level);
      final data = SceneryData(grid, buildPropsData(grid));
      expect(data.placements, isNotEmpty, reason: level.name);
      for (final p in data.placements) {
        expect(p.x.isFinite && p.y.isFinite && p.z.isFinite, isTrue);
      }
    }
  });
}
