@Tags(['fast'])
library;

import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/scene/ambient_life.dart';
import 'package:xuong_cau_flutter/scene/math3d.dart';
import 'package:xuong_cau_flutter/scene/quality.dart';

void main() {
  Camera3D camera() {
    final c = Camera3D()
      ..setPerspective(40, 1.6)
      ..lookAt(const Vec3(0, 2, 18), const Vec3(0, 0, 0));
    return c;
  }

  void drawAll(AmbientLife a, SceneQuality q, AmbientLight l, double wind) {
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    const size = ui.Size(800, 500);
    final cam = camera();
    for (var i = 0; i < 120; i++) {
      a.update(0.05, l, wind, q);
      a.paintBack(canvas, size, cam);
      a.paintFront(canvas, size, cam);
    }
    rec.endRecording().dispose();
  }

  test('renders every quality in every light without throwing', () {
    final lights = [
      const AmbientLight(sunY: 0.9),
      const AmbientLight(sunY: 0.2, warmth: 1),
      const AmbientLight(sunY: -0.3, night: 1),
      const AmbientLight(rain: 1, storm: 1, fog: 0.7),
    ];
    for (final q in SceneQuality.values) {
      for (final l in lights) {
        final a = AmbientLife()
          ..addFlag(2, 3, 0)
          ..addWire(-4, 3, -1, 4, 3, -1);
        drawAll(a, q, l, 0.8);
      }
    }
  });

  test('lightning flash stays within 0..1 and storms flash at some point', () {
    final a = AmbientLife();
    var peak = 0.0;
    for (var i = 0; i < 2000; i++) {
      a.update(0.05, const AmbientLight(storm: 1), 0.8, SceneQuality.high);
      expect(a.flash, inInclusiveRange(0.0, 1.0));
      if (a.flash > peak) peak = a.flash;
    }
    expect(peak, greaterThan(0.2));
    final calm = AmbientLife();
    calm.update(0.05, const AmbientLight(), 0, SceneQuality.high);
    expect(calm.flash, 0);
  });

  test('overlay rate rises with quality and windmill follows wind', () {
    expect(
      AmbientLife.overlayFps(SceneQuality.low),
      lessThan(AmbientLife.overlayFps(SceneQuality.high)),
    );
    final a = AmbientLife();
    expect(a.windmillRadPerSec(1), greaterThan(a.windmillRadPerSec(0)));
  });
}
