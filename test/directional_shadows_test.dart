@Tags(['fast'])
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/scene/directional_shadows.dart';
import 'package:xuong_cau_flutter/scene/scene_style.dart';

void main() {
  test('shadow follows the sun and moving casters leave no stale shadow', () {
    final map = DirectionalShadows()
      ..softTaps = 1
      ..contactShadows = false;
    final rectangle = Float32List.fromList([
      -0.5,
      0,
      -0.5,
      0.5,
      0,
      -0.5,
      0.5,
      0,
      0.5,
      -0.5,
      0,
      -0.5,
      0.5,
      0,
      0.5,
      -0.5,
      0,
      0.5,
    ]);
    void cast(ShadowCaster caster, double x) {
      map.rasterize(rectangle, caster, 1, 0, 0, x, 0, 1, 0, 2, 0, 0, 1, 0);
    }

    const shadowX = -2 * SceneStyle.sunX / SceneStyle.sunY;
    const shadowZ = -2 * SceneStyle.sunZ / SceneStyle.sunY;
    map.beginFrame();
    cast(ShadowCaster.scenery, 0);
    cast(ShadowCaster.moving, 3);
    map.finishCasters();

    expect(map.occlusion(shadowX, 0, shadowZ, 1), closeTo(1, 1e-6));
    expect(map.occlusion(shadowX + 3, 0, shadowZ, 1), closeTo(1, 1e-6));
    expect(map.occlusion(0, 0, 0, 1), 0);
    expect(map.occlusion(0, 2, 0, 1), 0);

    map.beginFrame();
    cast(ShadowCaster.moving, 5);
    map.finishCasters();
    expect(map.needs(ShadowCaster.scenery), isFalse);
    expect(map.occlusion(shadowX, 0, shadowZ, 1), closeTo(1, 1e-6));
    expect(map.occlusion(shadowX + 3, 0, shadowZ, 1), 0);
    expect(map.occlusion(shadowX + 5, 0, shadowZ, 1), closeTo(1, 1e-6));
  });

  Float32List quad(double half, double y) => Float32List.fromList([
    -half,
    y,
    -half,
    half,
    y,
    -half,
    half,
    y,
    half,
    -half,
    y,
    -half,
    half,
    y,
    half,
    -half,
    y,
    half,
  ]);

  void cast(DirectionalShadows m, Float32List q, double x, double z) {
    m.beginFrame();
    m.rasterize(q, ShadowCaster.scenery, 1, 0, 0, x, 0, 1, 0, 0, 0, 0, 1, z);
    m.finishCasters();
  }

  test('lower sun lengthens the shadow and invalidates the cache', () {
    final map = DirectionalShadows();
    map.setSun(0, 1, 0);
    final high = map.shadowLengthPerUnit;
    final rev = map.sunRevision;
    map.setSun(0.8, 0.25, 0);
    expect(map.shadowLengthPerUnit, greaterThan(high + 2.5));
    expect(map.sunRevision, rev + 1);
    expect(map.needs(ShadowCaster.scenery), isTrue);
    map.setSun(0.8, 0.25, 0); // unchanged: keeps the cache.
    expect(map.sunRevision, rev + 1);
    // Shadow of a 2-high slab lands 2 * 3.2 units from the slab.
    cast(map, quad(1, 2), 0, 0);
    expect(map.occlusion(-6.4, 0, 0, 1), greaterThan(0.9));
    expect(map.occlusion(6.4, 0, 0, 1), 0);
  });

  test('soft shadow has a penumbra and contact shadow darkens under decks', () {
    final map = DirectionalShadows()..setSun(0, 1, 0);
    cast(map, quad(2, 1.2), 0, 0);
    // Straight below a 1.2-high deck: contact shadow plus full shadow.
    expect(map.occlusion(0, 0, 0, 1), closeTo(1, 0.02));
    // Across the edge the coverage falls off gradually, not 0/1.
    final edge = [
      for (var i = 0; i < 12; i++) map.occlusion(1.6 + i * 0.07, 0, 0, 1),
    ];
    expect(edge.first, greaterThan(0.9));
    expect(edge.last, lessThan(0.2));
    final mids = edge.where((v) => v > 0.1 && v < 0.9).length;
    expect(mids, greaterThanOrEqualTo(2));
    for (var i = 1; i < edge.length; i++) {
      expect(edge[i], lessThanOrEqualTo(edge[i - 1] + 1e-9));
    }
    // Contact term only: sun overhead of nothing but ao near a pier foot.
    final ao = DirectionalShadows()..setSun(0, 1, 0);
    cast(ao, quad(0.5, 1.0), 0, 0);
    expect(ao.contact(0, 0, 0), greaterThan(0.2));
    expect(ao.contact(5, 0, 5), 0);
  });

  test('coolShadow shifts towards blue', () {
    final out = DirectionalShadows.coolShadow(0xFF604020);
    expect(out & 255, greaterThan(0x20));
    expect((out >> 16) & 255, lessThanOrEqualTo(0x70));
  });
}
