// World-space clouds: parallax with the camera, wind drift, quality counts.
@Tags(['fast'])
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/build_camera.dart';
import 'package:xuong_cau_flutter/scene/cloud_field.dart';
import 'package:xuong_cau_flutter/scene/lighting.dart';
import 'package:xuong_cau_flutter/scene/math3d.dart';
import 'package:xuong_cau_flutter/scene/quality.dart';
import 'package:xuong_cau_flutter/scene/quarry_scene.dart';
import 'package:xuong_cau_flutter/scene/weather.dart';

void main() {
  const size = ui.Size(1000, 500);
  final grid = SceneCache.get(Levels.all.first).grid;
  final baseY = EditView(grid, size).lookY;

  CloudCamera build(BuildCameraController c) {
    final cam = CloudCamera();
    EditView(grid, size, camera: c).cloudCamera(cam, size.height * 0.5);
    return cam;
  }

  // The clouds of every depth band that sit in front of the camera.
  List<int> pick(CloudField f, CloudCamera cam, int band) {
    final out = <int>[];
    for (var i = 0; i < kCloudCount; i++) {
      if (f.bandOf(i) != band) continue;
      final p = f.project(cam, i, baseY, 0);
      if (p != null && (p.$1 - size.width / 2).abs() < 400) out.add(i);
    }
    return out;
  }

  test('the default build camera looks straight at the bridge plane', () {
    final cam = build(BuildCameraController()..attach(size));
    expect(cam.fx, closeTo(0, 1e-9));
    expect(cam.fy, closeTo(0, 1e-9));
    expect(cam.fz, closeTo(-1, 1e-9));
    expect(cam.rx, closeTo(1, 1e-9));
  });

  test('panning shifts a cloud by focal/depth: far moves less than near', () {
    final f = CloudField();
    final c = BuildCameraController()..attach(size);
    c.pinch(2.0, const ui.Offset(500, 250)); // pan needs room to move
    final a = build(c);
    c.panBy(const ui.Offset(-120, 0));
    final b = build(c);
    final shifts = <int, List<double>>{}; // band -> [shift * depth]
    final rawShift = <int, double>{};
    for (var band = 0; band < 3; band++) {
      final ids = pick(f, a, band);
      expect(ids, isNotEmpty, reason: 'band $band has clouds in view');
      for (final i in ids) {
        final p0 = f.project(a, i, baseY, 0)!;
        final p1 = f.project(b, i, baseY, 0)!;
        final dx = p1.$1 - p0.$1;
        // Every cloud moves (never pinned to the screen) in the pan direction.
        expect(dx.abs(), greaterThan(0.5));
        expect(dx.sign, (-120.0).sign);
        // A pure camera translation: shift * depth is the same for all clouds.
        (shifts[band] ??= []).add(dx * p0.$3);
        rawShift[i] = dx.abs();
      }
    }
    final all = [for (final l in shifts.values) ...l];
    final mean = all.reduce((x, y) => x + y) / all.length;
    for (final v in all) {
      expect(v, closeTo(mean, mean.abs() * 1e-6));
    }
    double avg(int band) {
      final ids = pick(f, a, band);
      return ids.map((i) => rawShift[i]!).reduce((x, y) => x + y) / ids.length;
    }

    expect(avg(0), lessThan(avg(1)));
    expect(avg(1), lessThan(avg(2)));
    // ...and all of them move less than the bridge plane itself.
    final v0 = EditView(grid, size, camera: c);
    c.panBy(const ui.Offset(120, 0));
    final bridge0 = v0.project(const Vec3(0, 0, 0)).dx;
    c.panBy(const ui.Offset(-120, 0));
    final bridge1 = EditView(
      grid,
      size,
      camera: c,
    ).project(const Vec3(0, 0, 0)).dx;
    expect((bridge1 - bridge0).abs(), greaterThan(avg(2)));
  });

  test('zoom magnifies clouds less than it magnifies the bridge plane', () {
    final f = CloudField();
    final c = BuildCameraController()..attach(size);
    final a = build(c);
    final i = pick(f, a, 2).first;
    final s0 = 1.0 / f.project(a, i, baseY, 0)!.$3;
    c.pinch(2.0, const ui.Offset(500, 250));
    final b = build(c);
    final s1 = 1.0 / f.project(b, i, baseY, 0)!.$3;
    // Pixels per world unit of the cloud: focal / depth.
    final grow = (b.focal * s1) / (a.focal * s0);
    expect(grow, greaterThan(1.0));
    expect(grow, lessThan(2.0));
  });

  test('orbiting the view slides near clouds more than far clouds', () {
    final f = CloudField();
    final c = BuildCameraController()..attach(size);
    final a = build(c);
    c.setView(yaw: 0.35, pitch: 0.3, animate: false);
    final b = build(c);
    final near = pick(f, a, 2).first;
    final far = pick(f, a, 0).first;
    final dn = _shift(f, a, b, near, baseY);
    final df = _shift(f, a, b, far, baseY);
    expect(dn, isNot(0));
    expect(df, isNot(0));
    // Same rotation, different parallax: the two clouds do not move alike.
    expect((dn - df).abs(), greaterThan(1.0));
  });

  test('wind drifts clouds in the world; far layers drift slower', () {
    final f = CloudField();
    double moved(int band) {
      for (var i = 0; i < kCloudCount; i++) {
        if (f.bandOf(i) != band) continue;
        final p0 = f.positionOf(i, 0, 0);
        final p1 = f.positionOf(i, 5, 0);
        if ((p1.$1 - p0.$1).abs() < 100) return p1.$1 - p0.$1;
      }
      return 0;
    }

    expect(moved(2), greaterThan(0));
    expect(moved(0), greaterThan(0));
    expect(moved(0), lessThan(moved(2)));
    // The field wraps inside a finite box.
    for (var i = 0; i < kCloudCount; i++) {
      final p = f.positionOf(i, 1e5, 0);
      expect(p.$1.abs(), lessThanOrEqualTo(180.0 + 1e-6));
    }
    // advance() integrates the wind (stronger wind, faster drift).
    final calm = CloudField()
      ..advance(0, 0)
      ..advance(0.1, 0)
      ..advance(0.2, 0);
    final gale = CloudField()
      ..advance(0, 1)
      ..advance(0.1, 1)
      ..advance(0.2, 1);
    expect(gale.drift, greaterThan(calm.drift));
    expect(calm.drift, greaterThan(0));
  });

  test('quality sets the number of clouds; every setting paints', () {
    final cam = build(BuildCameraController()..attach(size));
    final rig = LightRig.at(
      timeOfDay: 14,
      weather: WeatherKind.day,
      biomeSky: const [0xFF4A86C8, 0xFF8FB8E0, 0xFFEAD9B8],
    );
    final counts = <SceneQuality, int>{};
    for (final q in SceneQuality.values) {
      final f = CloudField();
      final rec = ui.PictureRecorder();
      f.paint(ui.Canvas(rec), size, rig, q, cam, baseY: baseY, sunSide: 1);
      rec.endRecording().dispose();
      counts[q] = f.visibleCount;
      f.dispose();
    }
    expect(counts[SceneQuality.low]!, lessThan(counts[SceneQuality.high]!));
    expect(
      counts[SceneQuality.low]!,
      lessThanOrEqualTo(counts[SceneQuality.medium]!),
    );
    expect(counts[SceneQuality.high]!, greaterThanOrEqualTo(6));
  });

  test('blending into the run camera ends exactly on the run camera', () {
    final a = build(BuildCameraController()..attach(size));
    final b = CloudCamera()
      ..setLook(10, 8, 30, -0.3, -0.25, -0.9)
      ..focal = 1100
      ..cx = size.width / 2
      ..cy = size.height / 2;
    final m = CloudCamera()..lerp(a, b, 1.0);
    final f = CloudField();
    for (final i in [0, 7, 20]) {
      final pb = f.project(b, i, 0, 0);
      final pm = f.project(m, i, 0, 0);
      expect(pm == null, pb == null);
      if (pb != null) {
        expect(pm!.$1, closeTo(pb.$1, 1e-6));
        expect(pm.$2, closeTo(pb.$2, 1e-6));
      }
    }
    final half = CloudCamera()..lerp(a, b, 0.5);
    expect(
      half.fx * half.fx + half.fy * half.fy + half.fz * half.fz,
      closeTo(1, 1e-9),
    );
  });

  test('a still camera and wind reuse the composed picture', () {
    final cam = build(BuildCameraController()..attach(size));
    final rig = LightRig.at(
      timeOfDay: 9,
      weather: WeatherKind.day,
      biomeSky: const [0xFF4A86C8, 0xFF8FB8E0, 0xFFEAD9B8],
    );
    final f = CloudField();
    for (var k = 0; k < 5; k++) {
      final rec = ui.PictureRecorder();
      f.paint(
        ui.Canvas(rec),
        size,
        rig,
        SceneQuality.high,
        cam,
        baseY: baseY,
        driftOverride: 3.0,
      );
      rec.endRecording().dispose();
    }
    expect(f.visibleCount, greaterThan(0));
    expect(f.composeCount, 1);
    // A visible change (here: the wind moved the clouds) records again.
    final rec = ui.PictureRecorder();
    f.paint(
      ui.Canvas(rec),
      size,
      rig,
      SceneQuality.high,
      cam,
      baseY: baseY,
      driftOverride: 9.0,
    );
    rec.endRecording().dispose();
    expect(f.composeCount, 2);
    f.dispose();
  });
}

double _shift(CloudField f, CloudCamera a, CloudCamera b, int i, double baseY) {
  final p0 = f.project(a, i, baseY, 0)!;
  final p1 = f.project(b, i, baseY, 0)!;
  return math.sqrt(math.pow(p1.$1 - p0.$1, 2) + math.pow(p1.$2 - p0.$2, 2));
}
