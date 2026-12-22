// Bộ nội suy camera: đầu / giữa / cuối, ngắt và đảo chiều, Motion.slowdown,
// người chơi chạm thì huỷ / rút ngắn hoạt cảnh, phân cảnh mở đầu, đẩy kết thúc.
@Tags(['fast'])
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/scene/build_camera.dart';
import 'package:xuong_cau_flutter/scene/camera_motion.dart';
import 'package:xuong_cau_flutter/ui/theme/motion.dart';

void main() {
  const size = Size(1000, 500);
  setUp(() => Motion.slowdown.value = 1.0);
  tearDown(() => Motion.slowdown.value = 1.0);

  double run(CameraBlend b, double secs, double total, {double dt = 1 / 60}) {
    var t = 0.0;
    while (t < total - 1e-9) {
      b.step(dt, secs);
      t += dt;
    }
    return b.eased;
  }

  group('CameraBlend', () {
    test('start / middle / end follow easeInOutCubic over the duration', () {
      final b = CameraBlend()..goTo(1);
      expect(b.eased, 0.0);
      final secs = motionSeconds(Motion.cameraToRun);
      expect(secs, closeTo(1.1, 1e-9));
      run(b, secs, secs / 2);
      expect(b.linear, closeTo(0.5, 0.02));
      expect(b.eased, closeTo(0.5, 0.03));
      run(b, secs, secs / 2 + 0.05);
      expect(b.eased, 1.0);
      expect(b.moving, isFalse);
    });

    test('starts slowly and ends slowly (ease in-out)', () {
      final b = CameraBlend()..goTo(1);
      const secs = 1.1;
      run(b, secs, 0.11);
      expect(b.eased, lessThan(0.02)); // 10% of the time, ~0.4% of the way
      run(b, secs, 0.88);
      expect(b.eased, greaterThan(0.98));
    });

    test('respects Motion.slowdown', () {
      Motion.slowdown.value = 2.0;
      expect(motionSeconds(Motion.cameraToRun), closeTo(2.2, 1e-9));
      final b = CameraBlend()..goTo(1);
      run(b, motionSeconds(Motion.cameraToRun), 1.1);
      expect(b.linear, closeTo(0.5, 0.02)); // twice as slow
      Motion.slowdown.value = 0.01;
      final fast = CameraBlend()..goTo(1);
      run(fast, motionSeconds(Motion.cameraToRun), 0.1);
      expect(fast.eased, 1.0);
    });

    test('can be interrupted and reversed smoothly (no jump, no overshoot)', () {
      final b = CameraBlend()..goTo(1);
      const secs = 1.1;
      run(b, secs, 0.6);
      final before = b.eased;
      expect(before, inExclusiveRange(0.2, 0.9));
      b.goTo(0);
      var prev = b.eased;
      var maxStep = 0.0;
      var peak = prev;
      for (var i = 0; i < 200 && b.moving; i++) {
        b.step(1 / 60, secs);
        maxStep = math.max(maxStep, (b.eased - prev).abs());
        peak = math.max(peak, b.eased);
        prev = b.eased;
        expect(b.eased, inInclusiveRange(0.0, 1.0));
      }
      expect(b.eased, 0.0);
      // Position is continuous: each frame moves only a little.
      expect(maxStep, lessThan(0.05));
      // It decelerates through zero velocity instead of flipping instantly,
      // so it may drift a little further before it turns, but never past 1.
      expect(peak, lessThanOrEqualTo(1.0));
      expect(peak - before, lessThan(0.16));
    });

    test('expedite finishes the remainder quickly without jumping', () {
      final b = CameraBlend()..goTo(1);
      run(b, 1.1, 0.3);
      final at = b.eased;
      b.expedite(5);
      b.step(1 / 60, 1.1);
      expect((b.eased - at).abs(), lessThan(0.1));
      run(b, 1.1, 0.3);
      expect(b.eased, 1.0);
    });
  });

  group('BuildCameraController', () {
    test('build -> run -> build is a 1.1 s eased glide both ways', () {
      final c = BuildCameraController()..attach(size);
      expect(c.runBlend, 0.0);
      c.setRunMode(true);
      expect(c.isAnimating, isTrue);
      expect(c.runMode, isTrue);
      final samples = <double>[];
      for (var i = 0; i < 66; i++) {
        c.advance(1 / 60);
        samples.add(c.runBlend);
      }
      for (var i = 1; i < samples.length; i++) {
        expect(samples[i], greaterThanOrEqualTo(samples[i - 1]));
        expect(samples[i] - samples[i - 1], lessThan(0.06));
      }
      expect(samples[32], closeTo(0.5, 0.06)); // ~0.55 s
      for (var i = 0; i < 10; i++) {
        c.advance(1 / 60);
      }
      expect(c.runBlend, 1.0);
      expect(c.isAnimating, isFalse);
      // Back to the build frame, same duration.
      c.setRunMode(false);
      for (var i = 0; i < 72; i++) {
        c.advance(1 / 60);
      }
      expect(c.runBlend, 0.0);
      expect(c.isAnimating, isFalse);
    });

    test('the player frame (zoom / pan / angle) survives the run', () {
      final c = BuildCameraController()..attach(size);
      c.setView(yaw: 0.3, pitch: 0.3, animate: false);
      c.pinch(1.8, const Offset(300, 200));
      final z = c.zoom, p = c.pan;
      c.setRunMode(true);
      for (var i = 0; i < 80; i++) {
        c.advance(1 / 60);
      }
      c.setRunMode(false);
      for (var i = 0; i < 80; i++) {
        c.advance(1 / 60);
      }
      expect(c.zoom, z);
      expect(c.pan, p);
      expect(c.yaw, closeTo(0.3, 1e-9));
    });

    test('a pinch while returning to build hands control back at once', () {
      final c = BuildCameraController()..attach(size);
      c.setRunMode(true, snap: true);
      c.setRunMode(false);
      for (var i = 0; i < 20; i++) {
        c.advance(1 / 60);
      }
      final mid = c.runBlend;
      expect(mid, inExclusiveRange(0.0, 1.0));
      c.pinch(1.2, const Offset(500, 250)); // player takes over
      expect(c.zoom, closeTo(1.2, 1e-9)); // applied immediately
      for (var i = 0; i < 22; i++) {
        c.advance(1 / 60);
      }
      expect(c.runBlend, 0.0); // the glide was cut short (< 0.4 s)
    });

    test('presets glide yaw, pitch, zoom and pan together in 550 ms', () {
      final c = BuildCameraController()..attach(size);
      c.setView(yaw: -0.4, pitch: 0.2, animate: false);
      c.pinch(2.0, const Offset(300, 100));
      final z0 = c.zoom;
      c.reset();
      expect(c.isAnimating, isTrue);
      for (var i = 0; i < 16; i++) {
        c.advance(1 / 60); // 0.27 s: all four are halfway, none finished
      }
      expect(c.yaw, inExclusiveRange(-0.4, 0.0));
      expect(c.pitch, inExclusiveRange(0.0, 0.2));
      expect(c.zoom, inExclusiveRange(1.0, z0));
      for (var i = 0; i < 20; i++) {
        c.advance(1 / 60); // 0.6 s total
      }
      expect(c.isDefault, isTrue);
      expect(c.isAnimating, isFalse);

      c.applyPreset(ViewPreset.tilt3D);
      for (var i = 0; i < 28; i++) {
        c.advance(1 / 60); // 0.47 s: not there yet
      }
      expect(c.currentPreset, isNull);
      for (var i = 0; i < 8; i++) {
        c.advance(1 / 60);
      }
      expect(c.currentPreset, ViewPreset.tilt3D);
    });

    test('preset animation follows Motion.slowdown', () {
      Motion.slowdown.value = 2.0;
      final c = BuildCameraController()..attach(size);
      c.applyPreset(ViewPreset.tilt3D);
      for (var i = 0; i < 40; i++) {
        c.advance(1 / 60); // 0.67 s > 0.55 s but < 1.1 s
      }
      expect(c.currentPreset, isNull);
      expect(c.yaw, inExclusiveRange(0.0, ViewPreset.tilt3D.yaw));
    });

    test('dragging cancels a running preset animation, keeping the pose', () {
      final c = BuildCameraController()..attach(size);
      c.applyPreset(ViewPreset.diagLeft);
      for (var i = 0; i < 12; i++) {
        c.advance(1 / 60);
      }
      final y = c.yaw;
      expect(y, isNot(0.0));
      c.orbit(const Offset(5, 0));
      expect(c.isAnimating, isFalse);
      for (var i = 0; i < 40; i++) {
        c.advance(1 / 60);
      }
      expect(c.yaw, closeTo(y - 5 * BuildCameraController.orbitRadPerPx, 1e-9));
    });

    test('level intro: waits, glides once, can be skipped, never replays', () {
      final c = BuildCameraController()..attach(size);
      expect(c.introActive, isFalse);
      c.armIntro(hold: const Duration(milliseconds: 500));
      expect(c.introBlend, 1.0);
      expect(c.introHolding, isTrue);
      for (var i = 0; i < 20; i++) {
        c.advance(1 / 60); // 0.33 s: still holding at the start pose
      }
      expect(c.introBlend, 1.0);
      for (var i = 0; i < 20; i++) {
        c.advance(1 / 60);
      }
      expect(c.introHolding, isFalse);
      for (var i = 0; i < 60; i++) {
        c.advance(1 / 60); // ~1 s of the 1.8 s sweep
      }
      expect(c.introBlend, inExclusiveRange(0.0, 1.0));
      for (var i = 0; i < 80; i++) {
        c.advance(1 / 60);
      }
      expect(c.introActive, isFalse);
      expect(c.introBlend, 0.0);
      // Switching modes / reopening panels does not replay it.
      c.setRunMode(true);
      c.setRunMode(false);
      for (var i = 0; i < 90; i++) {
        c.advance(1 / 60);
      }
      expect(c.introActive, isFalse);

      // A touch skips it (quickly, without a jump).
      c.armIntro();
      for (var i = 0; i < 30; i++) {
        c.advance(1 / 60);
      }
      final before = c.introBlend;
      c.panBy(const Offset(4, 0));
      c.advance(1 / 60);
      expect((before - c.introBlend).abs(), lessThan(0.15));
      for (var i = 0; i < 24; i++) {
        c.advance(1 / 60); // < 0.4 s
      }
      expect(c.introActive, isFalse);

      // releaseIntro starts a held intro immediately.
      c.armIntro(hold: const Duration(seconds: 5));
      c.releaseIntro();
      expect(c.introHolding, isFalse);
    });

    test('finish push dollies in over 1.2 s and signals once', () {
      final c = BuildCameraController()..attach(size);
      var framed = 0;
      c.onFinishFramed = () => framed++;
      expect(c.finishPush, 0.0);
      c.beginFinishPush();
      for (var i = 0; i < 36; i++) {
        c.advance(1 / 60); // 0.6 s
      }
      expect(c.finishPush, closeTo(0.5, 0.08));
      expect(framed, 0);
      for (var i = 0; i < 50; i++) {
        c.advance(1 / 60);
      }
      expect(c.finishPush, 1.0);
      expect(c.finishFramed, isTrue);
      expect(framed, 1);
      for (var i = 0; i < 30; i++) {
        c.advance(1 / 60);
      }
      expect(framed, 1);
      c.endFinishPush(snap: true);
      expect(c.finishPush, 0.0);
    });

    test('frozen: the scene tick does not advance anything', () {
      final c = BuildCameraController()
        ..attach(size)
        ..frozen = true;
      c.setRunMode(true);
      c.tick(0.5);
      expect(c.runBlend, 0.0);
      c.advance(0.5);
      expect(c.runBlend, greaterThan(0.0));
    });
  });
}
