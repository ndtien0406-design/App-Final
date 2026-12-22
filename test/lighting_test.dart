@Tags(['fast'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/scene/lighting.dart';
import 'package:xuong_cau_flutter/scene/math3d.dart';
import 'package:xuong_cau_flutter/scene/mesh_data.dart';
import 'package:xuong_cau_flutter/scene/quality.dart';
import 'package:xuong_cau_flutter/scene/scene_style.dart';
import 'package:xuong_cau_flutter/scene/weather.dart';
import 'support/test_env.dart';

LightRig rigAt(double t, [WeatherKind w = WeatherKind.day]) =>
    LightRig.at(timeOfDay: t, weather: w, biomeSky: SceneStyle.sky('daylight'));

double _lum((double, double, double) c) =>
    0.3 * c.$1 + 0.59 * c.$2 + 0.11 * c.$3;

void main() {
  test('sun rises in the east, peaks at noon and sets at 18h', () {
    expect(LightRig.sunElevationDeg(6), closeTo(0, 1e-6));
    expect(LightRig.sunElevationDeg(18), closeTo(0, 1e-6));
    expect(LightRig.sunElevationDeg(12), greaterThan(55));
    expect(LightRig.sunElevationDeg(0), lessThan(-55));
    var prev = -90.0;
    for (var t = 6.0; t <= 12; t += 0.25) {
      final e = LightRig.sunElevationDeg(t);
      expect(e, greaterThanOrEqualTo(prev));
      prev = e;
    }
    // The sun moves across the sky: dawn and dusk are on opposite sides.
    expect(rigAt(6.5).sun.toSun.x * rigAt(17.5).sun.toSun.x, lessThan(0));
  });

  test('every rig has unit sun direction and valid colours', () {
    for (final w in WeatherKind.values) {
      for (var t = 0.0; t < 24; t += 0.2) {
        final r = rigAt(t, w);
        expect(r.sun.toSun.length, closeTo(1, 1e-6), reason: '$w $t');
        expect(r.sky.length, 3);
        for (final c in r.sky) {
          expect(c >>> 24, 0xFF);
        }
        expect(r.sun.intensity, inInclusiveRange(0, 1.4));
        expect(r.starAlpha, inInclusiveRange(0, 1));
        expect(r.warmth, inInclusiveRange(0, 1));
        expect(r.fog, inInclusiveRange(0, 1));
      }
    }
  });

  test('sunset is the warmest, reddest moment; noon is neutral', () {
    final noon = rigAt(LightRig.noon);
    final peak = rigAt(LightRig.sunsetPeak);
    final golden = rigAt(LightRig.goldenHour);
    expect(peak.warmth, greaterThan(0.9));
    expect(noon.warmth, lessThan(0.1));
    expect(golden.warmth, inExclusiveRange(0.4, 0.8));
    // Sun colour: red dominates blue strongly at sunset.
    expect(peak.sun.color.$1 / peak.sun.color.$3, greaterThan(5));
    expect(noon.sun.color.$1 / noon.sun.color.$3, lessThan(1.5));
    // Warm sun, cool shadow fill (blue sky light) at sunset.
    expect(peak.skyAmbient.$3, greaterThan(peak.skyAmbient.$1));
    expect(peak.groundBounce.$1, greaterThan(peak.groundBounce.$3));
    expect(peak.rim, greaterThan(noon.rim));
    // Horizon glows orange, zenith stays dark blue-violet.
    final hor = peak.sky[2];
    expect((hor >> 16) & 0xFF, greaterThan(0xE0));
    expect(hor & 0xFF, lessThan(0x60));
  });

  test('dawn is cold pink, night has moonlight and stars', () {
    final dawn = rigAt(LightRig.dawn);
    expect(dawn.sun.color.$1, greaterThan(dawn.sun.color.$3));
    expect(dawn.skyAmbient.$3, greaterThan(dawn.skyAmbient.$1));
    final night = rigAt(1);
    expect(night.starAlpha, greaterThan(0.9));
    expect(night.sun.elevationDeg, greaterThan(18), reason: 'moon is up');
    expect(night.sun.color.$3, greaterThan(night.sun.color.$1));
    expect(_lum(night.skyAmbient), lessThan(_lum(rigAt(12).skyAmbient) * 0.8));
    expect(_lum(night.skyAmbient), greaterThanOrEqualTo(0.44));
    expect(rigAt(12).starAlpha, 0);
  });

  test('light level never jumps when the key light hands over to the moon', () {
    var prev = rigAt(17.0);
    for (var t = 17.0; t <= 20.0; t += 0.02) {
      final r = rigAt(t);
      expect(
        (r.sun.intensity - prev.sun.intensity).abs(),
        lessThan(0.1),
        reason: 'intensity jump at $t',
      );
      prev = r;
    }
  });

  test('rain and storm dim the sun and add fog; night weather is night', () {
    final clear = rigAt(12);
    final rain = rigAt(12, WeatherKind.rain);
    final storm = rigAt(12, WeatherKind.storm);
    expect(rain.sun.intensity, lessThan(clear.sun.intensity * 0.6));
    expect(storm.sun.intensity, lessThan(rain.sun.intensity));
    expect(storm.fog, greaterThan(rain.fog));
    expect(rain.fog, greaterThan(clear.fog));
    expect(rain.rain, greaterThan(0));
    expect(storm.storm, 1);
    expect(rain.warmth, lessThan(0.05));
    final forcedNight = rigAt(12, WeatherKind.night);
    expect(forcedNight.night, 1);
    expect(forcedNight.starAlpha, greaterThan(0.9));
    expect(forcedNight.sun.intensity, lessThan(1.0));
  });

  test('lerp endpoints, midpoints and the 24h wrap', () {
    final a = rigAt(6);
    final b = rigAt(18);
    expect(identical(LightRig.lerp(a, b, 0), a), isTrue);
    expect(identical(LightRig.lerp(a, b, 1), b), isTrue);
    final m = LightRig.lerp(a, b, 0.5);
    expect(m.sun.toSun.length, closeTo(1, 1e-6));
    expect(m.fog, closeTo((a.fog + b.fog) / 2, 1e-9));
    final wrap = LightRig.lerp(rigAt(23), rigAt(1), 0.5);
    expect(wrap.timeOfDay, closeTo(0, 1e-6));
    expect(
      LightRig.advance(23.9, 3600, dayLengthSeconds: 86400),
      closeTo(0.9, 1e-6),
    );
  });

  test('toWeatherLight keeps the legacy API usable', () {
    final r = rigAt(12);
    final w = r.toWeatherLight();
    expect(w.direct, r.sun.intensity);
    expect(w.sun, r.sun.color);
    expect(w.sky, r.sky);
    expect(w.fog, r.fog);
    expect(w.ambient.$1, inInclusiveRange(0.6, 1.4));
    final rain = rigAt(12, WeatherKind.rain).toWeatherLight();
    expect(rain.rain, WeatherLight.of(WeatherKind.rain).rain);
    // Legacy blend still works on rig-derived lights.
    expect(
      WeatherLight.blend(WeatherKind.day, WeatherKind.rain, 0.5, r.sky).fog,
      inExclusiveRange(0.0, 0.6),
    );
  });

  test('sun colour palette follows the clock', () {
    int red(int c) => (c >> 16) & 0xFF;
    int blue(int c) => c & 0xFF;
    expect(
      red(SceneStyle.sunColorAt(18)) - blue(SceneStyle.sunColorAt(18)),
      greaterThan(150),
    );
    expect(SceneStyle.sunColorAt(12), SceneStyle.sunNoon);
    expect(
      blue(SceneStyle.sunColorAt(2)),
      greaterThan(red(SceneStyle.sunColorAt(2))),
    );
  });

  test(
    'Sáng (6.9h) is a distinct early morning, unlike Chiều and Hoàng hôn',
    () {
      final morning = rigAt(6.9);
      final afternoon = rigAt(15.6);
      final sunset = rigAt(17.9);
      // Low sun on the opposite side of the sky from the afternoon sun.
      expect(morning.sun.elevationDeg, inInclusiveRange(5, 20));
      expect(morning.sun.toSun.x * afternoon.sun.toSun.x, lessThan(0));
      expect(morning.sun.toSun.x * sunset.sun.toSun.x, lessThan(0));
      // Pale pink-gold sun, softer than the afternoon's deep yellow.
      expect(morning.sun.color.$1, greaterThan(morning.sun.color.$3));
      expect(morning.sun.color.$3, greaterThan(afternoon.sun.color.$3));
      expect(morning.warmth, inExclusiveRange(0.3, 0.6));
      expect(afternoon.warmth, lessThan(morning.warmth));
      expect(sunset.warmth, greaterThan(0.9));
      // Cool blue shadows, pink horizon, azure zenith, mist.
      expect(morning.skyAmbient.$3, greaterThan(morning.skyAmbient.$1 + 0.15));
      final hor = morning.sky[2];
      expect((hor >> 16) & 0xFF, greaterThan(hor & 0xFF));
      expect(morning.sky[0] & 0xFF, greaterThan((morning.sky[0] >> 16) & 0xFF));
      expect(morning.fog, greaterThan(rigAt(12).fog));
      expect(morning.dust, greaterThan(0.3));
      // Afternoon is stronger and more golden.
      expect(afternoon.sun.intensity, greaterThan(morning.sun.intensity));
      expect(DayTime.morning.hour, 6.9);
    },
  );

  group('AutoDayClock', () {
    double run(AutoDayClock c, WeatherKind k, double from, double seconds) {
      var clock = from;
      final end = from + seconds;
      while (clock < end) {
        clock += 1 / 12;
        c.update(clock, k);
      }
      return clock;
    }

    test('day -> night passes sunset (slowed) then reaches night', () {
      final c = AutoDayClock(startHour: 6.9)..update(0, WeatherKind.day);
      var clock = run(c, WeatherKind.day, 0, 60);
      expect(c.hour, inInclusiveRange(6.9, 9.5), reason: 'slow morning drift');
      final seen = <double>[];
      var sunsetSeconds = 0.0;
      final start = clock;
      while (clock - start < 120) {
        clock += 1 / 12;
        c.update(clock, WeatherKind.night);
        seen.add(c.hour);
        if (c.hour >= 17.2 && c.hour <= 18.8) sunsetSeconds += 1 / 12;
      }
      expect(seen.any((h) => (h - 18.0).abs() < 0.2), isTrue);
      expect(sunsetSeconds, greaterThan(8), reason: 'sunset is lingered on');
      expect(c.hour, closeTo(22, 0.05));
      for (var i = 1; i < seen.length; i++) {
        expect(
          seen[i] >= seen[i - 1] - 1e-9,
          isTrue,
          reason: 'never backwards',
        );
      }
      // Total trip stays short.
      expect(seen.indexWhere((h) => h > 21.9) / 12, lessThan(60));
    });

    test('night -> day passes dawn', () {
      final c = AutoDayClock(startHour: 22)..update(0, WeatherKind.night);
      var clock = 0.0;
      final seen = <double>[];
      for (var i = 0; i < 12 * 60; i++) {
        clock += 1 / 12;
        c.update(clock, WeatherKind.day);
        seen.add(c.hour);
      }
      expect(seen.any((h) => (h - 5.8).abs() < 0.2), isTrue);
      expect(c.hour, inInclusiveRange(6.7, 9.0));
    });

    test('rain keeps daylight and a sunset level stays put', () {
      final c = AutoDayClock(startHour: 17.6)..update(0, WeatherKind.day);
      run(c, WeatherKind.day, 0, 30);
      expect(c.hour, closeTo(17.6, 1e-6));
      final night = AutoDayClock(startHour: 22.5)..update(0, WeatherKind.storm);
      run(night, WeatherKind.storm, 0, 30);
      expect(night.hour, closeTo(22.5, 1e-6));
    });
  });

  group('night and storm stay readable', () {
    Future<List<int>> shadeUp(int argb, LightRig rig) async {
      final cam = Camera3D()
        ..setOrtho(3, 3)
        ..lookAt(const Vec3(0, 10, 0), const Vec3(0, 0, 0))
        ..applyRig(rig);
      final mesh = MeshData()
        ..tri(
          const Vec3(-2, 0, 2),
          const Vec3(2, 0, 2),
          const Vec3(0, 0, -2),
          const Vec3(0, 1, 0),
        );
      final rec = ui.PictureRecorder();
      SoftwareRenderer3D()
        ..beginFrame(60, 60)
        ..submitMesh(cam, mesh, argb)
        ..flush(ui.Canvas(rec));
      final img = await rec.endRecording().toImage(60, 60);
      final px = (await img.toByteData())!.getUint32((35 * 60 + 30) * 4);
      img.dispose();
      return [(px >> 24) & 255, (px >> 16) & 255, (px >> 8) & 255];
    }

    double luma(List<int> c) => 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];

    for (final biome in ['daylight', 'sunset', 'alpine']) {
      test(
        'plank deck reads against water and sand at night/rain/storm ($biome)',
        () async {
          final look = SceneStyle.look(biome);
          final cases = {
            'night': LightRig.at(
              timeOfDay: 22,
              weather: WeatherKind.day,
              biomeSky: SceneStyle.sky(biome),
              clockDriven: true,
            ),
            'rain': LightRig.at(
              timeOfDay: 14,
              weather: WeatherKind.rain,
              biomeSky: SceneStyle.sky(biome),
              clockDriven: true,
            ),
            'storm': LightRig.at(
              timeOfDay: 14,
              weather: WeatherKind.storm,
              biomeSky: SceneStyle.sky(biome),
              clockDriven: true,
            ),
            'night storm': LightRig.at(
              timeOfDay: 22.5,
              weather: WeatherKind.storm,
              biomeSky: SceneStyle.sky(biome),
              clockDriven: true,
            ),
          };
          for (final e in cases.entries) {
            final deck = luma(await shadeUp(SceneStyle.plank, e.value));
            final sand = luma(await shadeUp(look.sand, e.value));
            final water = luma(await shadeUp(look.water, e.value));
            final rock = luma(await shadeUp(look.rock, e.value));
            // Ground itself must not be near-black.
            expect(sand, greaterThan(70), reason: '${e.key} sand $biome');
            expect(rock, greaterThan(50), reason: '${e.key} rock $biome');
            // Deck stands out from the river it crosses.
            expect(
              deck - water,
              greaterThan(18),
              reason: '${e.key} deck/water $biome',
            );
          }
        },
      );
    }
  });

  group('renderer', () {
    Future<List<int>> shadeRoof(LightRig? rig, {double metallic = 0}) async {
      // One upward face and one wall seen head-on; returns the two pixels.
      final cam = Camera3D()
        ..setOrtho(3, 3)
        ..lookAt(const Vec3(0, 10, 0), const Vec3(0, 0, 0));
      if (rig != null) cam.applyRig(rig);
      final mesh = MeshData()
        ..tri(
          const Vec3(-2, 0, 2),
          const Vec3(2, 0, 2),
          const Vec3(0, 0, -2),
          const Vec3(0, 1, 0),
        );
      final rec = ui.PictureRecorder();
      final r = SoftwareRenderer3D()
        ..beginFrame(60, 60)
        ..submitMesh(cam, mesh, 0xFFC9A06A, metallic: metallic);
      r.flush(ui.Canvas(rec));
      final img = await rec.endRecording().toImage(60, 60);
      final data = (await img.toByteData())!;
      final px = data.getUint32((35 * 60 + 30) * 4);
      img.dispose();
      return [(px >> 24) & 0xFF, (px >> 16) & 0xFF, (px >> 8) & 0xFF];
    }

    test('sunset tints surfaces warmer than noon', () async {
      final noon = await shadeRoof(rigAt(12));
      final sunset = await shadeRoof(rigAt(17.8));
      // [r,g,b]; compare red/blue balance.
      expect(sunset[0] / (sunset[2] + 1), greaterThan(noon[0] / (noon[2] + 1)));
    });

    test('night is darker than day', () async {
      final day = await shadeRoof(rigAt(12));
      final night = await shadeRoof(rigAt(1));
      expect(
        night[0] + night[1] + night[2],
        lessThan((day[0] + day[1] + day[2]) * 0.85),
      );
    });

    test('legacy camera fields still render', () async {
      final px = await shadeRoof(null);
      expect(px[0] + px[1] + px[2], greaterThan(100));
    });
  });

  test('preview contact sheet', tags: 'preview', () async {
    final times = [
      (LightRig.dawn, 'dawn'),
      (LightRig.earlyMorning, 'morning'),
      (LightRig.noon, 'noon'),
      (LightRig.goldenHour, 'golden'),
      (LightRig.sunsetGlow, 'glow'),
      (LightRig.sunsetPeak, 'sunset'),
      (LightRig.dusk, 'dusk'),
      (22.0, 'night'),
    ];
    const cw = 360, ch = 220, cols = 4;
    final rows = (times.length / cols).ceil();
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    final renderer = SoftwareRenderer3D();
    final ground = MeshData()
      ..tri(
        const Vec3(-60, 0, 30),
        const Vec3(60, 0, 30),
        const Vec3(60, 0, -80),
        const Vec3(0, 1, 0),
      )
      ..tri(
        const Vec3(-60, 0, 30),
        const Vec3(60, 0, -80),
        const Vec3(-60, 0, -80),
        const Vec3(0, 1, 0),
      );
    final cube = MeshData.unitCube;
    final cyl = MeshData.cachedCylinder(0.5, 1, 14);
    for (var i = 0; i < times.length; i++) {
      final (t, _) = times[i];
      // Alternate sun azimuth so both front-lit and back-lit looks show up.
      final rig = LightRig.at(
        timeOfDay: t,
        weather: WeatherKind.day,
        biomeSky: SceneStyle.sky('daylight'),
        sunAzimuthOffsetDeg: t > 16 && t < 20 ? 160 : 0,
      );
      final cam = Camera3D()
        ..setPerspective(42, cw / ch, nearPlane: 0.5, farPlane: 300)
        ..lookAt(const Vec3(0, 3.2, 11), const Vec3(0, 1.2, 0));
      cam.applyRig(rig);
      final ox = (i % cols) * cw.toDouble();
      final oy = (i ~/ cols) * ch.toDouble();
      canvas.save();
      canvas.translate(ox, oy);
      canvas.clipRect(ui.Rect.fromLTWH(0, 0, cw.toDouble(), ch.toDouble()));
      final horizonY = ch * 0.42;
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, cw.toDouble(), horizonY + 2),
        ui.Paint()
          ..shader = ui.Gradient.linear(
            ui.Offset.zero,
            ui.Offset(0, horizonY),
            [for (final c in rig.sky) ui.Color(c)],
            const [0, 0.55, 1],
          ),
      );
      renderer.beginFrame(cw.toDouble(), ch.toDouble());
      renderer.submitBackdrop(cam, ground, 0xFFC9A06A);
      void box(double x, double z, double sx, double sy, double sz, int c) =>
          renderer.submitMesh(
            cam,
            cube,
            c,
            px: x,
            py: sy / 2,
            pz: z,
            sx: sx,
            sy: sy,
            sz: sz,
          );
      box(-3.5, 0, 2, 3.5, 2, SceneStyle.cliffLight);
      box(3.5, -2, 2.4, 5, 2.4, SceneStyle.mesa);
      box(0, 1, 5, 0.3, 1.6, SceneStyle.plank);
      for (var k = 0; k < 6; k++) {
        box(
          -2.4 + k * 1.0,
          -6 - k * 7.0,
          3,
          2 + k.toDouble(),
          3,
          SceneStyle.mesa,
        );
      }
      renderer.submitMesh(
        cam,
        cyl,
        SceneStyle.brass,
        px: 0,
        py: 1.2,
        pz: 1,
        sx: 0.8,
        sy: 1.0,
        sz: 0.8,
        metallic: 0.6,
      );
      renderer.submitMesh(
        cam,
        cyl,
        SceneStyle.cactus,
        px: -1.3,
        py: 0.9,
        pz: 2.5,
        sx: 0.35,
        sy: 1.8,
        sz: 0.35,
      );
      renderer.flush(canvas);
      canvas.restore();
    }
    final img = await rec.endRecording().toImage(cw * cols, ch * rows);
    final png = (await img.toByteData(format: ui.ImageByteFormat.png))!;
    final dir = previewDir();
    File(
      '${dir.path}/lighting-times.png',
    ).writeAsBytesSync(png.buffer.asUint8List());
    img.dispose();
    expect(math.max(1, times.length), greaterThan(0));
  });
}
