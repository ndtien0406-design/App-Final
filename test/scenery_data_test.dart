@Tags(['fast'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/scenery.dart';
import 'package:xuong_cau_flutter/scene/terrain_gen.dart';

void main() {
  test('scenery builds finite meshes for every level, within budget', () {
    for (final level in Levels.all) {
      final grid = SceneGrid(level);
      final data = SceneryData(grid, buildPropsData(grid));
      for (final m in [data.set, data.lit]) {
        for (final v in m.positions) {
          expect(v.isFinite, isTrue, reason: 'level ${level.id}');
        }
        expect(m.triColors.length, m.triCount);
      }
      expect(
        data.set.triCount + data.lit.triCount,
        lessThan(14000),
        reason: 'level ${level.id}',
      );
      for (final g in data.staticGlows) {
        expect(g.x.isFinite && g.y.isFinite && g.z.isFinite, isTrue);
      }
    }
  });

  test('train whistle fires once before departure on level 11 only', () {
    final l11 = Levels.all.firstWhere((l) => l.id == 11);
    final g = SceneGrid(l11);
    final data = SceneryData(g, buildPropsData(g));
    var hits = 0;
    for (var t = 0.0; t < 84.0; t += 0.1) {
      if (data.whistleDue(t)) hits++;
    }
    expect(hits, inInclusiveRange(3, 5));
    final l1 = SceneGrid(Levels.all.first);
    expect(SceneryData(l1, buildPropsData(l1)).whistleDue(32.0), isFalse);
  });
}
