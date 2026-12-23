// Offline CPU benchmark of the 3D projection/shading step (no phone needed).
//
//   flutter test tool/bench_scene_test.dart
//
// Runs in the JIT, so absolute numbers are NOT phone numbers: only compare the
// variants with each other (same machine, same run). Each row is the mean
// SoftwareRenderer3D submit+flush time per frame for a level scene with a
// moving camera and a moving "vehicle" (many triangles, moving shadow caster).
// ignore_for_file: avoid_print
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/math3d.dart';
import 'package:xuong_cau_flutter/scene/mesh_data.dart';
import 'package:xuong_cau_flutter/scene/directional_shadows.dart';
import 'package:xuong_cau_flutter/scene/quarry_scene.dart';
import 'package:xuong_cau_flutter/scene/scene_style.dart';

double _frame(
  SoftwareRenderer3D r,
  SceneCacheEntry e,
  int i, {
  required bool shadows,
  required bool vehicles,
}) {
  final t = e.terrain;
  final cam = Camera3D()
    ..setPerspective(42, 2.2, nearPlane: 0.5, farPlane: 300)
    ..lookAt(
      Vec3(-6 + i * 0.05, 5, 14),
      Vec3(-6 + i * 0.05 + 4, 1.5, 0),
    );
  final sw = Stopwatch()..start();
  r.beginFrame(1200, 540, shadows: shadows ? e.shadows : null);
  r.shadowCaster = ShadowCaster.scenery;
  for (final m in [t.cliff, t.band, t.strata, t.ground, t.grass, t.edgeGrass]) {
    r.submitMesh(cam, m, SceneStyle.mesa);
  }
  r.shadowCaster = ShadowCaster.none;
  for (final m in [t.gravel, t.road, t.tracks, t.foam]) {
    r.submitMesh(cam, m, SceneStyle.dirt);
  }
  r.shadowCaster = ShadowCaster.scenery;
  for (final m in [t.rock, t.trunk, t.foliage]) {
    r.submitMesh(cam, m, SceneStyle.cactus);
  }
  r.shadowCaster = ShadowCaster.moving;
  for (var k = 0; k < 60; k++) {
    r.submitMesh(
      cam,
      MeshData.unitCube,
      SceneStyle.plank,
      px: -8 + k * 0.4,
      py: 1,
      pz: 0,
      sx: 0.3,
      sy: 0.1,
      sz: 1.8,
    );
  }
  if (vehicles) {
    final body = MeshData.cachedCylinder(0.5, 1, 60);
    for (var k = 0; k < 6; k++) {
      r.submitMesh(
        cam,
        body,
        SceneStyle.brass,
        px: -6 + i * 0.12 + k * 1.6,
        py: 1.2,
        pz: 0.5,
        sx: 1.4,
        sy: 1.0,
        sz: 1.0,
      );
    }
  }
  r.flush(ui.Canvas(ui.PictureRecorder()));
  return sw.elapsedMicroseconds / 1000;
}

void main() {
  test('projection benchmark (relative, JIT)', () {
    final level = Levels.all.firstWhere((l) => l.id == 5);
    final e = SceneCache.get(level);
    e.shadows.setSun(0.5, 0.7, 0.5);
    final variants = <(String, void Function(SoftwareRenderer3D), bool, bool)>[
      ('no shadows', (r) {}, false, true),
      ('shadows, moving every frame', (r) {
        r.movingShadowStride = 1;
        r.nearShadowTtlMs = 20;
      }, true, true),
      ('shadows, moving stride 2 (Vừa)', (r) {
        r.movingShadowStride = 2;
        r.nearShadowTtlMs = 60;
      }, true, true),
      ('shadows, no moving shadows', (r) {
        r.movingShadows = false;
      }, true, true),
      ('shadows stride 2, no vehicle', (r) {
        r.movingShadowStride = 2;
        r.nearShadowTtlMs = 60;
      }, true, false),
    ];
    print('variant | mean ms/frame (60 frames after warm-up)');
    for (final (name, setup, sh, veh) in variants) {
      final r = SoftwareRenderer3D();
      setup(r);
      for (var i = 0; i < 20; i++) {
        _frame(r, e, i, shadows: sh, vehicles: veh);
      }
      var sum = 0.0;
      for (var i = 20; i < 80; i++) {
        sum += _frame(r, e, i, shadows: sh, vehicles: veh);
      }
      print('${name.padRight(34)} | ${(sum / 60).toStringAsFixed(2)}');
    }
  });
}
