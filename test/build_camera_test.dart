// Build-camera contract: zoom/pan controller + EditView project/unproject.
@Tags(['fast'])
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/build_camera.dart';
import 'package:xuong_cau_flutter/scene/math3d.dart';
import 'package:xuong_cau_flutter/scene/quarry_scene.dart';
import 'package:xuong_cau_flutter/ui/views/view_angle_control.dart';

void main() {
  const size = Size(1000, 500);

  test('controller: pinch clamps zoom, pan clamps to scene, reset returns', () {
    final c = BuildCameraController()..attach(size);
    expect(c.isDefault, isTrue);
    for (var i = 0; i < 80; i++) {
      c.pinch(1.05, const Offset(500, 250));
    }
    expect(c.zoom, closeTo(BuildCameraController.maxZoom, 1e-9));
    c.panBy(const Offset(5000, -5000));
    expect(c.pan.dx.abs(), lessThanOrEqualTo(size.width * 0.75 + 1e-6));
    expect(c.pan.dy.abs(), lessThanOrEqualTo(size.height * 0.75 + 1e-6));
    for (var i = 0; i < 80; i++) {
      c.pinch(0.9, const Offset(500, 250));
    }
    expect(c.zoom, closeTo(1.0, 1e-9));
    expect(c.pan, Offset.zero);
    c.pinch(2.0, const Offset(300, 100));
    expect(c.isDefault, isFalse);
    c.reset();
    for (var i = 0; i < 60; i++) {
      c.tick(0.016);
    }
    expect(c.isDefault, isTrue);
  });

  test('EditView: project/unproject round-trip with zoom and pan', () {
    final level = Levels.all.first;
    final g = SceneCache.get(level).grid;
    final cam = BuildCameraController()..attach(size);
    final v0 = EditView(g, size, camera: cam);
    final p0 = v0.project(const Vec3(0, 0, 0));
    cam.pinch(2.0, const Offset(400, 200));
    cam.panBy(const Offset(40, -25));
    final v1 = EditView(g, size, camera: cam);
    final p1 = v1.project(const Vec3(0, 0, 0));
    expect(p1, isNot(p0));
    for (final w in [const Vec3(0, 0, 0), const Vec3(3, -2, 0)]) {
      final s = v1.project(w);
      final back = v1.unproject(s);
      expect((back.$1 - w.x).abs(), lessThan(1e-3));
      expect((back.$2 - w.y).abs(), lessThan(1e-3));
    }
  });

  test('view angle: default is 2D and EditView is the plain flat view', () {
    final level = Levels.all.first;
    final g = SceneCache.get(level).grid;
    final cam = BuildCameraController()..attach(size);
    expect(cam.isOrtho2D, isTrue);
    expect(cam.isDefault, isTrue);
    final withCam = EditView(g, size, camera: cam);
    final plain = EditView(g, size);
    for (final w in [const Vec3(0, 0, 0), const Vec3(3, -2, 0.5)]) {
      expect((withCam.project(w) - plain.project(w)).distance, lessThan(1e-6));
    }
  });

  test('view angle: unproject hits the bridge plane at every angle', () {
    final level = Levels.all.first;
    final g = SceneCache.get(level).grid;
    final angles = <(double, double)>[
      (0, 0),
      (0.35, 0.49),
      (-0.73, 0.31),
      (0.73, 0.31),
      (BuildCameraController.maxYaw, BuildCameraController.maxPitch),
      (-BuildCameraController.maxYaw, 0.22),
    ];
    for (final (yaw, pitch) in angles) {
      final cam = BuildCameraController()..attach(size);
      cam.setView(yaw: yaw, pitch: pitch, animate: false);
      cam.pinch(1.7, const Offset(420, 180));
      cam.panBy(const Offset(35, -20));
      final v = EditView(g, size, camera: cam);
      // On the plane: exact round trip.
      for (final w in [const Vec3(-3, -1, 0), const Vec3(2.5, 1.2, 0)]) {
        final (x, y) = v.unproject(v.project(w));
        expect(
          (x - w.x).abs(),
          lessThan(1e-6),
          reason: 'yaw $yaw pitch $pitch',
        );
        expect(
          (y - w.y).abs(),
          lessThan(1e-6),
          reason: 'yaw $yaw pitch $pitch',
        );
      }
      // Off the plane: the result is where the camera ray crosses z = 0.
      const p = Vec3(1.5, 0.5, 0.9);
      final (x, y) = v.unproject(v.project(p));
      final a = cam.axes;
      final t = -p.z / a.ez; // p + t*e reaches z = 0
      expect((x - (p.x + t * a.ex)).abs(), lessThan(1e-6));
      expect((y - (p.y + t * a.ey)).abs(), lessThan(1e-6));
      // Screen position of a plane point equals that of the same point pushed
      // along the view direction (orthographic).
      const w = Vec3(0.7, -0.4, 0);
      final pushed = Vec3(w.x + a.ex * 75, w.y + a.ey * 75, w.z + a.ez * 75);
      expect((v.project(w) - v.project(pushed)).distance, lessThan(1e-6));
    }
  });

  test('view angle: limits, presets, snapTo2D, reset', () {
    final cam = BuildCameraController()..attach(size);
    cam.setView(yaw: 2.0, pitch: 2.0, animate: false);
    expect(cam.yaw, closeTo(BuildCameraController.maxYaw, 1e-9));
    expect(cam.pitch, closeTo(BuildCameraController.maxPitch, 1e-9));
    cam.setView(yaw: 0.5, pitch: 0.0, animate: false);
    expect(cam.pitch, closeTo(BuildCameraController.minPitchFor(0.5), 1e-9));
    cam.orbit(const Offset(-40, -900));
    expect(
      cam.pitch,
      greaterThanOrEqualTo(BuildCameraController.minPitchFor(cam.yaw)),
    );
    expect(cam.isOrtho2D, isFalse);
    expect(cam.isDefault, isFalse);
    cam.snapTo2D();
    expect(cam.isOrtho2D, isTrue);
    expect(cam.yaw, 0.0);
    expect(cam.pitch, 0.0);

    // Animated preset ends exactly on the preset.
    cam.applyPreset(ViewPreset.diagLeft);
    expect(cam.isAnimating, isTrue);
    for (var i = 0; i < 40; i++) {
      cam.tick(0.016);
    }
    expect(cam.currentPreset, ViewPreset.diagLeft);
    // Dragging right turns the eye towards the left.
    cam.snapTo2D();
    cam.setView(yaw: 0.4, pitch: 0.3, animate: false);
    final y0 = cam.yaw;
    cam.orbit(const Offset(30, 0));
    expect(cam.yaw, lessThan(y0));
    // reset() brings angle, zoom and pan back to the default.
    cam.pinch(2.0, const Offset(300, 100));
    cam.reset();
    for (var i = 0; i < 60; i++) {
      cam.tick(0.016);
    }
    expect(cam.isDefault, isTrue);
    expect(cam.isOrtho2D, isTrue);
    // snapToDefault keeps the angle the player chose.
    cam.setView(yaw: 0.3, pitch: 0.3, animate: false);
    cam.pinch(2.0, const Offset(300, 100));
    cam.snapToDefault();
    expect(cam.zoom, 1.0);
    expect(cam.yaw, closeTo(0.3, 1e-9));
    expect(math.min(cam.pitch, 1), closeTo(0.3, 1e-9));
  });

  testWidgets('ViewAngleControl: presets and orbit knob drive the controller', tags: 'widget', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final cam = BuildCameraController()..attach(size);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: ViewAngleControl(controller: cam),
        ),
      ),
    );
    // Touch targets are at least 48dp.
    for (final k in ['view-2d', 'view-3d', 'view-left', 'view-right']) {
      final r = tester.getRect(find.byKey(ValueKey(k)));
      expect(r.width, greaterThanOrEqualTo(48));
      expect(r.height, greaterThanOrEqualTo(48));
    }
    await tester.tap(find.byKey(const ValueKey('view-3d')));
    for (var i = 0; i < 40; i++) {
      cam.tick(0.016);
    }
    await tester.pump();
    expect(cam.currentPreset, ViewPreset.tilt3D);

    await tester.tap(find.byKey(const ValueKey('view-2d')));
    for (var i = 0; i < 40; i++) {
      cam.tick(0.016);
    }
    await tester.pump();
    expect(cam.isOrtho2D, isTrue);

    await tester.drag(
      find.byKey(const ValueKey('view-orbit')),
      const Offset(-60, 50),
    );
    await tester.pump();
    expect(cam.yaw, greaterThan(0.1));
    expect(cam.pitch, greaterThan(0.1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
