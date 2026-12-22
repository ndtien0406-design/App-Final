@Tags(['fast'])
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/mesh_data.dart';
import 'package:xuong_cau_flutter/scene/parts_gen.dart';
import 'package:xuong_cau_flutter/scene/terrain_gen.dart';

void main() {
  test('campfire positions are exposed only where a campfire mesh exists', () {
    for (final level in Levels.all) {
      final props = buildPropsData(SceneGrid(level));
      for (final f in props.campfires) {
        expect(f.x.isFinite && f.y.isFinite && f.z.isFinite, isTrue);
      }
      if (level.biome == 'alpine') {
        expect(props.campfires, isEmpty, reason: 'level ${level.id}');
      }
    }
    final l1 = buildPropsData(SceneGrid(Levels.all.first));
    expect(l1.campfires, isNotEmpty);
  });

  test('Western props build for every level, finite, with glow', () {
    final perBiome = <String, int>{};
    for (final level in Levels.all) {
      final props = buildPropsData(SceneGrid(level));
      final meshes = {
        'town': props.town,
        'townLit': props.townLit,
        'camp': props.camp,
        'lit': props.lit,
        'cactus': props.cactus,
        'post': props.post,
      };
      for (final e in meshes.entries) {
        for (final v in e.value.positions) {
          expect(v.isFinite, isTrue, reason: '${level.id} ${e.key}');
        }
        expect(e.value.triColors.length, e.value.triCount);
      }
      expect(
        props.camp.triCount,
        greaterThan(100),
        reason: 'level ${level.id}',
      );
      expect(props.lit.hasEmissive, isTrue);
      final em = props.lit.triEmissive!;
      expect(em.length, props.lit.triCount);
      expect(em.any((v) => v > 0.5), isTrue);
      if (props.town.triCount > 0) {
        expect(props.townLit.hasEmissive, isTrue);
      }
      final extra =
          props.town.triCount +
          props.townLit.triCount +
          props.camp.triCount +
          props.lit.triCount;
      perBiome[level.biome] = extra;
      expect(extra, lessThan(9000));
    }
    expect(perBiome.keys, containsAll(['daylight', 'sunset', 'alpine']));
  });

  test('Emissive data is lazy, aligned and survives subdivision', () {
    final plain = MeshData()..box(0, 1, 0, 1, 0, 1);
    expect(plain.hasEmissive, isFalse);
    expect(plain.triEmissive, isNull);

    final m = MeshData()..box(0, 1, 0, 1, 0, 1); // 12 dark tris first
    m.emissiveLevel = 0.8;
    m.box(2, 3, 0, 1, 0, 1);
    m.emissiveLevel = 0;
    m.box(4, 5, 0, 1, 0, 1);
    m.pack();
    final Float32List e = m.triEmissive!;
    expect(e.length, m.triCount);
    expect(e.sublist(0, 12).every((v) => v == 0), isTrue);
    expect(e.sublist(12, 24).every((v) => (v - 0.8).abs() < 1e-6), isTrue);
    expect(e.sublist(24).every((v) => v == 0), isTrue);
    expect(m.emissiveAt(13), closeTo(0.8, 1e-6));

    final r = m.shadowReceiver;
    expect(r.triEmissive!.length, r.triCount);
    expect(
      r.triEmissive!.where((v) => v > 0.5).length,
      greaterThanOrEqualTo(12),
    );
  });

  test('Bridge decoration keeps unit deck footprint', () {
    for (final count in [3, 6, 12]) {
      for (final part in BridgeMeshes.deck(count)) {
        final p = part.positions;
        for (var i = 0; i < p.length; i += 3) {
          expect(p[i], inInclusiveRange(-0.001, 1.001));
        }
      }
    }
  });
}
