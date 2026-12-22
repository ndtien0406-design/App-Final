@Tags(['fast'])
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/directional_shadows.dart';
import 'package:xuong_cau_flutter/scene/math3d.dart';
import 'package:xuong_cau_flutter/scene/mesh_data.dart';
import 'package:xuong_cau_flutter/scene/scene_style.dart';
import 'package:xuong_cau_flutter/scene/terrain_gen.dart';

void main() {
  test('Canvas renders a wide basin backdrop behind the river', () async {
    final camera = Camera3D()
      ..setOrtho(2, 2)
      ..lookAt(const Vec3(0, 0, 0), const Vec3(0, 0, -1));
    const forward = Vec3(0, 0, 1);
    final floor = MeshData()
      ..tri(
        const Vec3(-12, -10, -2),
        const Vec3(12, -10, -2),
        const Vec3(0, 12, -12),
        forward,
      );
    final water = MeshData()
      ..tri(
        const Vec3(-1, -1, -6),
        const Vec3(1, -1, -6),
        const Vec3(0, 1, -6),
        forward,
      );
    // The floor's centroid is closer than the water. At the screen center
    // the actual floor is farther away, so sorting by centroid is incorrect.
    final recorder = ui.PictureRecorder();
    final renderer = SoftwareRenderer3D()
      ..beginFrame(100, 100, shadows: DirectionalShadows())
      ..submitBackdrop(camera, floor, 0xFFB8977F)
      ..submitMesh(camera, water, 0xFF008080, unlit: true);
    renderer.flush(ui.Canvas(recorder));
    final picture = recorder.endRecording();
    final image = await picture.toImage(100, 100);
    final rgba = (await image.toByteData())!;
    int pixel(int x, int y) => rgba.getUint32((y * 100 + x) * 4);
    expect(pixel(50, 50), 0x008080FF);
    expect(pixel(5, 80) & 0xFF, 0xFF);
    image.dispose();
    picture.dispose();
  });

  test('an orbit entering a canyon bank lifts the camera above the mesh', () {
    final grid = SceneGrid(Levels.all.first);
    final terrain = buildTerrainData(grid);
    for (final mesh in [terrain.ground, terrain.grass, terrain.edgeGrass]) {
      final points = mesh.positions;
      for (var i = 0; i < points.length; i += 81) {
        final x = points[i], y = points[i + 1], z = points[i + 2];
        if (x.abs() > 36 || z.abs() > 36) continue;
        final eye = terrain.clearOrbitEye(Vec3(x, y - 0.3, z));
        expect(eye.x, x);
        expect(eye.z, z);
        expect(eye.y, greaterThanOrEqualTo(y + 1.1 - 1e-6));
      }
    }
    const overhead = Vec3(0, 40, 0);
    expect(terrain.clearOrbitEye(overhead), same(overhead));
  });

  test(
    'Canvas cuts a near-plane straddler at the edge intersections',
    () async {
      final cam = Camera3D()
        ..setPerspective(90, 1, nearPlane: 1)
        ..lookAt(const Vec3(0, 0, 0), const Vec3(0, 0, -1));
      final mesh = MeshData()
        ..tri(
          const Vec3(0, 1, -0.5),
          const Vec3(-1, -1, -2),
          const Vec3(1, -1, -2),
          const Vec3(0, 0, 1),
        );
      final recorder = ui.PictureRecorder();
      final renderer = SoftwareRenderer3D()..beginFrame(100, 100);
      renderer.submitMesh(cam, mesh, 0xFFFFFFFF, unlit: true);
      renderer.flush(ui.Canvas(recorder));
      final picture = recorder.endRecording();
      final image = await picture.toImage(100, 100);
      final rgba = (await image.toByteData())!;
      expect(rgba.getUint8((20 * 100 + 50) * 4 + 3), 0);
      expect(rgba.getUint8((46 * 100 + 50) * 4 + 3), 255);
      expect(rgba.getUint8((72 * 100 + 50) * 4 + 3), 255);
      image.dispose();
      picture.dispose();
    },
  );

  test('packed vertex colors retain their alpha', () {
    final colors = Int32List.fromList([0xFFF1D386, 0x8CA8402A]);
    expect(SceneStyle.alpha8(colors[0]), 255);
    expect(SceneStyle.alpha8(colors[1]), 140);
    for (var i = 0; i <= 100; i++) {
      final shaded = SceneStyle.blendArgb(colors[0], 0xFF966843, i / 100);
      expect(SceneStyle.alpha8(shaded), 255);
    }
  });

  test('both banks meet the foam strip in every campaign level', () {
    for (final level in Levels.all) {
      final grid = SceneGrid(level);
      final terrain = buildTerrainData(grid);
      final waterHeight = Float32List.fromList([grid.waterY]).single;
      final cliffEdge = <(double, double)>{};
      for (final mesh in [terrain.cliff, terrain.band, terrain.strata]) {
        final points = mesh.positions;
        for (var i = 0; i < points.length; i += 3) {
          if (points[i + 1] == waterHeight) {
            cliffEdge.add((points[i], points[i + 2]));
          }
        }
      }
      final foam = SceneStyle.look(level.sceneBiome).foam;
      final foamPoints = <(double, double)>{};
      final water = terrain.water.positions;
      for (var i = 0; i < terrain.water.triCount; i++) {
        if (terrain.water.triColors[i] != foam.toSigned(32)) continue;
        for (var j = 0; j < 3; j++) {
          final offset = i * 9 + j * 3;
          expect(water[offset + 1], waterHeight);
          foamPoints.add((water[offset], water[offset + 2]));
        }
      }
      final shared = foamPoints.intersection(cliffEdge);
      expect(
        shared.where((point) => point.$1 < 0).length,
        greaterThan(60),
        reason: 'Left bank in level ${level.id}',
      );
      expect(
        shared.where((point) => point.$1 > 0).length,
        greaterThan(60),
        reason: 'Right bank in level ${level.id}',
      );
    }
  });
}
