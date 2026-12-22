@Tags(['preview'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/scene/directional_shadows.dart';
import 'package:xuong_cau_flutter/scene/lighting.dart';
import 'package:xuong_cau_flutter/scene/quality.dart';
import 'package:xuong_cau_flutter/scene/sky_postfx.dart';
import 'package:xuong_cau_flutter/scene/weather.dart';
import 'support/test_env.dart';

const _biomeSky = [0xFF5E93C7, 0xFF8FB7D6, 0xFFE3D2A8];

LightRig _rig(double t, [WeatherKind w = WeatherKind.day]) =>
    LightRig.at(timeOfDay: t, weather: w, biomeSky: _biomeSky);

void _scene(
  ui.Canvas canvas,
  ui.Size size,
  LightRig rig,
  SceneQuality q,
  SkyPainter sky,
  PostFx fx, {
  double yawOffset = 0.15,
}) {
  sky.paint(
    canvas,
    size,
    rig,
    q,
    time: 3,
    cameraYaw: math.atan2(rig.sun.toSun.x, rig.sun.toSun.z) + yawOffset,
  );
  // Plain ground so the horizon reads.
  final h = size.height * 0.62;
  canvas.drawRect(
    ui.Rect.fromLTWH(0, h, size.width, size.height - h),
    ui.Paint()..color = const ui.Color(0xFF8A6A48),
  );
  fx.paint(canvas, size, rig, q, sunScreen: sky.sunScreen, time: 3);
}

Future<ui.Image> _render(ui.Size size, void Function(ui.Canvas) draw) async {
  final rec = ui.PictureRecorder();
  draw(ui.Canvas(rec));
  final pic = rec.endRecording();
  return pic.toImage(size.width.round(), size.height.round());
}

void main() {
  test('sky and postfx paint for every hour, weather and quality', () {
    const size = ui.Size(480, 270);
    for (final q in SceneQuality.values) {
      final sky = SkyPainter();
      final fx = PostFx();
      for (final w in WeatherKind.values) {
        for (var t = 0.0; t < 24; t += 2.5) {
          final rec = ui.PictureRecorder();
          _scene(ui.Canvas(rec), size, _rig(t, w), q, sky, fx);
          rec.endRecording().dispose();
        }
      }
      sky.dispose();
      fx.dispose();
    }
  });

  test('sun screen position only when the sun is up', () {
    const size = ui.Size(480, 270);
    final sky = SkyPainter();
    final rec = ui.PictureRecorder();
    sky.paint(ui.Canvas(rec), size, _rig(12), SceneQuality.high);
    expect(sky.sunScreen == null || sky.sunScreen!.dy < size.height, isTrue);
    sky.paint(
      ui.Canvas(ui.PictureRecorder()),
      size,
      _rig(23),
      SceneQuality.high,
    );
    expect(sky.sunScreen, isNull);
  });

  testWidgets('render preview PNGs', (tester) async {
    await tester.runAsync(() async {
      const size = ui.Size(640, 360);
      final out = previewDir();
      Future<void> save(String name, ui.Image img) async {
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File(
          '${out.path}/$name.png',
        ).writeAsBytesSync(bytes!.buffer.asUint8List());
      }

      final sky = SkyPainter();
      final fx = PostFx();
      final times = {
        'dawn': 6.2,
        'noon': 12.0,
        'golden': 16.8,
        'sunset': 18.0,
        'dusk': 18.8,
        'night': 23.0,
      };
      for (final e in times.entries) {
        final img = await _render(
          size,
          (c) => _scene(c, size, _rig(e.value), SceneQuality.high, sky, fx),
        );
        await save('sky_${e.key}', img);
      }
      final storm = await _render(
        size,
        (c) => _scene(
          c,
          size,
          _rig(15, WeatherKind.storm),
          SceneQuality.high,
          sky,
          fx,
        ),
      );
      await save('sky_storm', storm);
      final lowQ = await _render(
        size,
        (c) => _scene(c, size, _rig(18), SceneQuality.low, sky, fx),
      );
      await save('sky_sunset_low', lowQ);

      // Shadow study: a deck on two piers, seen from above, at three suns.
      Float32List box(
        double x0,
        double x1,
        double y0,
        double y1,
        double z0,
        double z1,
      ) {
        Float32List q(List<double> v) => Float32List.fromList(v);
        // 12 triangles of an axis aligned box (winding irrelevant for depth).
        final p = [
          [x0, y0, z0],
          [x1, y0, z0],
          [x1, y0, z1],
          [x0, y0, z1],
          [x0, y1, z0],
          [x1, y1, z0],
          [x1, y1, z1],
          [x0, y1, z1],
        ];
        const f = [
          [0, 1, 2],
          [0, 2, 3],
          [4, 5, 6],
          [4, 6, 7],
          [0, 1, 5],
          [0, 5, 4],
          [1, 2, 6],
          [1, 6, 5],
          [2, 3, 7],
          [2, 7, 6],
          [3, 0, 4],
          [3, 4, 7],
        ];
        return q([
          for (final t in f)
            for (final i in t) ...p[i],
        ]);
      }

      final casters = [
        box(-5, 5, 2.4, 2.9, -1, 1), // deck
        box(-4.2, -3.4, 0, 2.4, -0.8, 0.8), // pier
        box(3.4, 4.2, 0, 2.4, -0.8, 0.8), // pier
        box(-1, 1, 0.3, 1.0, 5, 7), // car
      ];
      for (final e in {'noon': 12.0, 'sunset': 17.9}.entries) {
        final rig = _rig(e.value);
        final map = DirectionalShadows()
          ..setSun(rig.sun.toSun.x, rig.sun.toSun.y, rig.sun.toSun.z);
        map.beginFrame();
        for (final b in casters) {
          map.rasterize(
            b,
            ShadowCaster.scenery,
            1,
            0,
            0,
            0,
            0,
            1,
            0,
            0,
            0,
            0,
            1,
            0,
          );
        }
        map.finishCasters();
        const w = 560, h = 300;
        final pix = Uint8List(w * h * 4);
        for (var py = 0; py < h; py++) {
          for (var px = 0; px < w; px++) {
            final x = (px - w / 2) / 28, z = (py - h / 2) / 28;
            final o = map.occlusion(x, 0, z, 1);
            // sand lit -> cool shadow
            final r = (210 - o * 120).round();
            final g = (170 - o * 85).round();
            final b = (110 + o * 20).round();
            final i = (py * w + px) * 4;
            pix[i] = r;
            pix[i + 1] = g;
            pix[i + 2] = b;
            pix[i + 3] = 255;
          }
        }
        final comp = await ImmutableBufferHelper.decode(pix, w, h);
        await save('shadow_${e.key}', comp);
      }
    });
  });
}

class ImmutableBufferHelper {
  static Future<ui.Image> decode(Uint8List rgba, int w, int h) async {
    final buf = await ui.ImmutableBuffer.fromUint8List(rgba);
    final desc = ui.ImageDescriptor.raw(
      buf,
      width: w,
      height: h,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await desc.instantiateCodec();
    return (await codec.getNextFrame()).image;
  }
}
