// Sky dome and post-processing for the 3D scene.
//
// Both painters are driven by a [LightRig] (see lighting.dart) and obey
// [SceneQuality]. Heavy parts (gradient, mountains, cloud layers, film grain)
// are recorded once into [ui.Picture]s and replayed; per-frame work is a few
// gradients and a handful of primitives.
//
// Wiring (done by the integrator):
//   final sky = SkyPainter();  final fx = PostFx();      // keep in State
//   // before the 3D scene, inside paint():
//   sky.paint(canvas, size, rig, quality, time: t, cameraYaw: yaw);
//   // ... draw terrain/bridge ...
//   // after the 3D scene and weather particles:
//   fx.paint(canvas, size, rig, quality, sunScreen: sky.sunScreen, time: t);
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'cloud_field.dart';
import 'lighting.dart';
import 'quality.dart';

extension _SunArgb on SunState {
  /// Light colour (0..1 RGB triple) as opaque ARGB.
  int get argb {
    int ch(double v) => (v * 255).round().clamp(0, 255);
    return 0xFF000000 |
        (ch(color.$1) << 16) |
        (ch(color.$2) << 8) |
        ch(color.$3);
  }
}

// ---------------------------------------------------------------- helpers --

int _lerpArgb(int a, int b, double t) {
  final k = t.clamp(0.0, 1.0);
  int ch(int s) =>
      (((a >> s) & 255) + (((b >> s) & 255) - ((a >> s) & 255)) * k).round();
  return (ch(24) << 24) | (ch(16) << 16) | (ch(8) << 8) | ch(0);
}

ui.Color _c(int argb, [double alpha = 1]) {
  final a = (((argb >> 24) & 255) * alpha).round().clamp(0, 255);
  return ui.Color((a << 24) | (argb & 0xFFFFFF));
}

double _sat(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

double _smooth(double a, double b, double v) {
  final t = _sat((v - a) / (b - a));
  return t * t * (3 - 2 * t);
}

/// Deterministic pseudo random in 0..1.
double _hash(int n) {
  var x = (n * 374761393 + 668265263) & 0x7FFFFFFF;
  x = ((x ^ (x >> 13)) * 1274126177) & 0x7FFFFFFF;
  return ((x ^ (x >> 16)) & 0xFFFF) / 65535.0;
}

// ------------------------------------------------------------- SkyPainter --

/// Paints the whole backdrop: sky gradient, horizon dust, stars, moon, sun
/// with glow and god rays, layered clouds with sun-facing rims, and distant
/// atmosphere-tinted mountains and mesas.
class SkyPainter {
  /// Horizontal field of view used to place the sun from [cameraYaw].
  static const _fov = 1.15;

  /// Screen position of the sun's centre after the latest [paint], or null if
  /// it is below the horizon or outside the view. Feed it to [PostFx.paint].
  ui.Offset? sunScreen;

  ui.Picture? _backdrop;
  String _backdropKey = '';

  /// World-space clouds (see cloud_field.dart). They are projected with
  /// [cloudCamera] when the caller supplies one, otherwise with a default
  /// camera that looks along `cameraYaw`.
  final clouds = CloudField();
  final _defaultCloudCamera = CloudCamera();

  /// [horizon] is the horizon line as a fraction of height (0 top, 1 bottom).
  /// [time] drives cloud drift and star twinkle (seconds). [cameraYaw] is the
  /// camera azimuth (radians) used to place sun, moon and clouds.
  void paint(
    ui.Canvas canvas,
    ui.Size size,
    LightRig rig,
    SceneQuality quality, {
    double time = 0,
    double cameraYaw = 0,
    double horizon = 0.62,
    String biome = 'daylight',
    CloudCamera? cloudCamera,
    double wind = 0.3,
    double cloudBaseY = 0,
  }) {
    if (size.isEmpty) return;
    final horizonY = size.height * horizon;
    _ensureBackdrop(size, rig, quality, horizonY, biome);
    canvas.drawPicture(_backdrop!);

    final stars = rig.starAlpha;
    if (stars > 0.02) {
      _paintStars(canvas, size, horizonY, stars, time, quality, cameraYaw);
    }
    // LightRig hands the moon over as `sun` at night (blue, toSun flipped).
    if (rig.night > 0.6) {
      sunScreen = null;
      _paintMoon(canvas, size, horizonY, rig, cameraYaw);
    } else {
      _paintSun(canvas, size, horizonY, rig, quality, cameraYaw);
    }
    clouds.advance(time, wind);
    var cam = cloudCamera;
    if (cam == null) {
      // No scene camera: look along `cameraYaw` from the origin.
      final f = size.height * 0.5 / math.tan(20 * math.pi / 180);
      cam = _defaultCloudCamera
        ..setLook(
          0,
          cloudBaseY,
          0,
          math.sin(cameraYaw),
          0,
          -math.cos(cameraYaw),
        )
        ..focal = f
        ..cx = size.width / 2
        ..cy = horizonY;
    }
    final toSun = rig.sun.toSun;
    clouds.paint(
      canvas,
      size,
      rig,
      quality,
      cam,
      baseY: cloudBaseY,
      sunScreen: sunScreen,
      sunSide: (toSun.x * cam.rx + toSun.y * cam.ry + toSun.z * cam.rz) >= 0
          ? 1.0
          : -1.0,
    );
  }

  // ---- cached backdrop: gradient + dust + mountains -----------------------

  void _ensureBackdrop(
    ui.Size size,
    LightRig rig,
    SceneQuality quality,
    double horizonY,
    String biome,
  ) {
    final key =
        '$biome|${size.width.round()}x${size.height.round()}|${rig.sky.join(',')}|'
        '${rig.fogColor}|${(rig.warmth * 20).round()}|'
        '${(rig.sun.intensity * 20).round()}|'
        '${(rig.sun.elevationDeg / 2).round()}|${quality.index}|'
        '${horizonY.round()}|${(rig.starAlpha * 10).round()}|${(rig.dust * 10).round()}';
    if (_backdrop != null && key == _backdropKey) return;
    _backdropKey = key;
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    final w = size.width, h = size.height;
    final sky = rig.sky;
    final top = sky[0], mid = sky[1], low = sky[2];

    // Sky gradient, stretched so the middle colour sits above the horizon.
    canvas.drawRect(
      ui.Rect.fromLTWH(0, 0, w, h),
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset.zero,
          ui.Offset(0, horizonY),
          [_c(top), _c(mid), _c(low)],
          const [0.0, 0.58, 1.0],
        ),
    );

    // Pink-orange dust band hugging the horizon, stronger at dusk/dawn.
    final dust = _sat(0.25 + rig.warmth * 0.6 + rig.dust * 0.5);
    final dustColor = _lerpArgb(low, 0xFFE9A28A, 0.55);
    canvas.drawRect(
      ui.Rect.fromLTWH(0, horizonY * 0.62, w, horizonY * 0.38),
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset(0, horizonY * 0.62),
          ui.Offset(0, horizonY),
          [_c(dustColor, 0), _c(dustColor, 0.55 * dust)],
        ),
    );

    // Mountains and mesas, tinted by atmosphere (farther = closer to fog).
    final far = _lerpArgb(rig.fogColor, low, 0.35);
    final near = _lerpArgb(
      rig.fogColor,
      0xFF6A4A44,
      0.35 + 0.1 * rig.sun.intensity,
    );
    final cold = biome == 'alpine' || biome == 'stormport';
    final hot = biome == 'sunset' || biome == 'railway';
    if (cold) {
      // Jagged range (snow-capped in the alpine biome) + a row of pines.
      final snow = biome == 'alpine';
      _peaks(canvas, w, horizonY, 0.52, 17, far, rig, snow: snow);
      if (quality != SceneQuality.low) {
        _peaks(
          canvas,
          w,
          horizonY,
          0.34,
          41,
          _lerpArgb(far, near, 0.45),
          rig,
          snow: snow,
        );
      }
      _pineRow(
        canvas,
        w,
        horizonY,
        0.12,
        5,
        _lerpArgb(near, 0xFF2C4A3C, 0.55),
        rig,
      );
    } else {
      _ridge(canvas, w, horizonY, 0.34, 11, far, 0.0, rig, mesa: false);
      if (quality != SceneQuality.low) {
        _ridge(
          canvas,
          w,
          horizonY,
          0.11,
          29,
          _lerpArgb(far, near, 0.5),
          0.0,
          rig,
          mesa: true,
        );
      }
      if (hot) {
        _buttes(canvas, w, horizonY, _lerpArgb(far, near, 0.4), rig);
      }
      _ridge(canvas, w, horizonY, 0.15, 53, near, 0.0, rig, mesa: true);
      if (!hot) {
        // Rolling green hills in front of the mesas (daylight biome).
        _rollingHills(
          canvas,
          w,
          horizonY,
          _lerpArgb(near, 0xFF6E8A5A, 0.4),
          rig,
        );
      }
    }
    // Haze strip softening the base of the ridges into the ground.
    canvas.drawRect(
      ui.Rect.fromLTWH(0, horizonY - h * 0.05, w, h * 0.06),
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset(0, horizonY - h * 0.05),
          ui.Offset(0, horizonY + h * 0.01),
          [_c(rig.fogColor, 0), _c(rig.fogColor, 0.7)],
        ),
    );
    _backdrop?.dispose();
    _backdrop = rec.endRecording();
  }

  /// Jagged mountain range; [snow] caps the summits.
  void _peaks(
    ui.Canvas canvas,
    double w,
    double horizonY,
    double heightFrac,
    int seed,
    int color,
    LightRig rig, {
    required bool snow,
  }) {
    final amp = horizonY * heightFrac;
    final path = ui.Path()..moveTo(0, horizonY + 2);
    final pts = <ui.Offset>[];
    final n = 16;
    for (var i = 0; i <= n; i++) {
      final x = w * i / n;
      final high = _hash(seed + i * 3);
      final peak = amp * (0.3 + 0.7 * high);
      pts.add(ui.Offset(x, horizonY - peak));
      if (i < n) {
        final vx = x + w / n * (0.5 + 0.2 * (_hash(seed * 5 + i) - 0.5));
        pts.add(ui.Offset(vx, horizonY - amp * (0.1 + 0.15 * _hash(seed + i))));
      }
    }
    for (final p in pts) {
      path.lineTo(p.dx, p.dy);
    }
    path
      ..lineTo(w, horizonY + 2)
      ..close();
    final lit = _lerpArgb(color, rig.sun.argb, 0.3 * rig.warmth);
    canvas.drawPath(
      path,
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset(0, horizonY - amp),
          ui.Offset(0, horizonY),
          [_c(lit), _c(color)],
        ),
    );
    if (!snow) return;
    final cap = _lerpArgb(0xFFEFF2F2, rig.fogColor, 0.35);
    final capPaint = ui.Paint()
      ..color = _c(_lerpArgb(cap, rig.sun.argb, 0.2 * rig.warmth));
    for (var i = 1; i < pts.length - 1; i += 2) {
      final p = pts[i];
      final depth = (horizonY - p.dy);
      if (depth < amp * 0.55) continue;
      final k = depth * 0.34;
      final cp = ui.Path()
        ..moveTo(p.dx, p.dy)
        ..lineTo(p.dx - k * 0.55, p.dy + k)
        ..lineTo(p.dx - k * 0.15, p.dy + k * 0.8)
        ..lineTo(p.dx + k * 0.1, p.dy + k * 1.05)
        ..lineTo(p.dx + k * 0.35, p.dy + k * 0.8)
        ..lineTo(p.dx + k * 0.6, p.dy + k)
        ..close();
      canvas.drawPath(cp, capPaint);
    }
  }

  /// A band of conifer silhouettes along the horizon.
  void _pineRow(
    ui.Canvas canvas,
    double w,
    double horizonY,
    double heightFrac,
    int seed,
    int color,
    LightRig rig,
  ) {
    final amp = horizonY * heightFrac;
    final lit = _lerpArgb(color, rig.fogColor, 0.25);
    final path = ui.Path()..moveTo(0, horizonY + 2);
    final trees = (w / (amp * 0.38)).ceil();
    for (var i = 0; i <= trees; i++) {
      final cx = w * i / trees;
      final h = amp * (0.55 + 0.45 * _hash(seed + i * 7));
      final half = h * 0.2;
      path
        ..lineTo(cx - half, horizonY)
        ..lineTo(cx - half * 0.55, horizonY - h * 0.45)
        ..lineTo(cx - half * 0.8, horizonY - h * 0.45)
        ..lineTo(cx - half * 0.3, horizonY - h * 0.8)
        ..lineTo(cx - half * 0.5, horizonY - h * 0.8)
        ..lineTo(cx, horizonY - h)
        ..lineTo(cx + half * 0.5, horizonY - h * 0.8)
        ..lineTo(cx + half * 0.3, horizonY - h * 0.8)
        ..lineTo(cx + half * 0.8, horizonY - h * 0.45)
        ..lineTo(cx + half * 0.55, horizonY - h * 0.45)
        ..lineTo(cx + half, horizonY);
    }
    path
      ..lineTo(w, horizonY + 2)
      ..close();
    canvas.drawPath(
      path,
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset(0, horizonY - amp),
          ui.Offset(0, horizonY),
          [_c(_lerpArgb(lit, rig.sun.argb, 0.2 * rig.warmth)), _c(color)],
        ),
    );
  }

  /// Tall flat-topped buttes (Monument Valley style) for the desert biomes.
  void _buttes(
    ui.Canvas canvas,
    double w,
    double horizonY,
    int color,
    LightRig rig,
  ) {
    final lit = _lerpArgb(color, rig.sun.argb, 0.4 * rig.warmth);
    final shade = _lerpArgb(color, 0xFF2A1A1A, 0.25);
    for (var i = 0; i < 5; i++) {
      final cx = w * (0.08 + 0.2 * i + 0.05 * (_hash(i * 11) - 0.5));
      final bw = w * (0.03 + 0.025 * _hash(i * 3 + 1));
      final bh = horizonY * (0.28 + 0.2 * _hash(i * 5 + 2));
      final top = horizonY - bh;
      final path = ui.Path()
        ..moveTo(cx - bw * 1.5, horizonY + 2)
        ..lineTo(cx - bw * 1.05, top + bh * 0.35)
        ..lineTo(cx - bw, top + bh * 0.12)
        ..lineTo(cx - bw * 0.85, top)
        ..lineTo(cx + bw * 0.85, top)
        ..lineTo(cx + bw, top + bh * 0.1)
        ..lineTo(cx + bw * 1.1, top + bh * 0.4)
        ..lineTo(cx + bw * 1.6, horizonY + 2)
        ..close();
      canvas.drawPath(
        path,
        ui.Paint()
          ..shader = ui.Gradient.linear(
            ui.Offset(cx - bw, top),
            ui.Offset(cx + bw * 1.4, top),
            [_c(lit), _c(shade)],
          ),
      );
    }
  }

  /// Soft rolling hills along the horizon.
  void _rollingHills(
    ui.Canvas canvas,
    double w,
    double horizonY,
    int color,
    LightRig rig,
  ) {
    final amp = horizonY * 0.1;
    final path = ui.Path()..moveTo(0, horizonY + 2);
    for (var i = 0; i <= 40; i++) {
      final x = w * i / 40;
      final y =
          horizonY -
          amp *
              (0.45 +
                  0.35 * math.sin(i * 0.31 + 1.0) +
                  0.2 * math.sin(i * 0.83));
      path.lineTo(x, y);
    }
    path
      ..lineTo(w, horizonY + 2)
      ..close();
    final lit = _lerpArgb(color, rig.sun.argb, 0.3 * rig.warmth);
    canvas.drawPath(
      path,
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset(0, horizonY - amp),
          ui.Offset(0, horizonY),
          [_c(lit), _c(color)],
        ),
    );
  }

  void _ridge(
    ui.Canvas canvas,
    double w,
    double horizonY,
    double heightFrac,
    int seed,
    int color,
    double yShift,
    LightRig rig, {
    required bool mesa,
  }) {
    final amp = horizonY * heightFrac;
    final path = ui.Path()..moveTo(0, horizonY + 2);
    final steps = 48;
    double prev = 0.3;
    for (var i = 0; i <= steps; i++) {
      final x = w * i / steps;
      var n = _hash(seed + i ~/ 3) * 0.6 + _hash(seed * 7 + i) * 0.4;
      if (mesa) {
        // Flat-topped steps with sharp shoulders.
        n = (n * 4).floorToDouble() / 4 + 0.08;
        n = prev + (n - prev) * 0.8;
        prev = n;
      }
      final y = horizonY - amp * (0.25 + 0.75 * n) + yShift;
      if (mesa && i > 0) path.lineTo(x, y + (i.isOdd ? 0 : -1));
      path.lineTo(x, y);
    }
    path
      ..lineTo(w, horizonY + 2)
      ..close();
    final lit = _lerpArgb(color, rig.sun.argb, 0.35 * rig.warmth);
    canvas.drawPath(
      path,
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset(0, horizonY - amp),
          ui.Offset(0, horizonY),
          [_c(lit), _c(color)],
        ),
    );
  }

  // ---- stars and moon -----------------------------------------------------

  Float32List? _starPts;
  Float32List? _starBig;
  String _starKey = '';

  void _paintStars(
    ui.Canvas canvas,
    ui.Size size,
    double horizonY,
    double alpha,
    double time,
    SceneQuality quality,
    double yaw,
  ) {
    final count = switch (quality) {
      SceneQuality.low => 40,
      SceneQuality.medium => 110,
      SceneQuality.high => 190,
    };
    final starKey = '$count|${size.width.round()}|${horizonY.round()}';
    if (starKey != _starKey) {
      _starKey = starKey;
      final pts = Float32List(count * 2);
      final big = <double>[];
      for (var i = 0; i < count; i++) {
        final x = _hash(i * 3 + 1) * size.width;
        final y = (math.pow(_hash(i * 3 + 2), 1.4) * horizonY * 0.92)
            .toDouble();
        pts[i * 2] = x;
        pts[i * 2 + 1] = y;
        if (_hash(i * 3 + 3) > 0.86) big.addAll([x, y]);
      }
      _starPts = pts;
      _starBig = Float32List.fromList(big);
    }
    final fade = _smooth(0.0, 1.0, alpha);
    final tw = 0.65 + 0.35 * math.sin(time * 2.4);
    final small = ui.Paint()
      ..strokeWidth = 1.3
      ..strokeCap = ui.StrokeCap.round
      ..color = _c(0xFFEAF0FF, 0.75 * fade);
    final bright = ui.Paint()
      ..strokeWidth = 2.4
      ..strokeCap = ui.StrokeCap.round
      ..color = _c(0xFFFFF4D6, fade * tw);
    final shift = (yaw * 38) % size.width;
    for (final dx in [-shift, size.width - shift]) {
      canvas.save();
      canvas.translate(dx, 0);
      canvas.drawRawPoints(ui.PointMode.points, _starPts!, small);
      canvas.drawRawPoints(ui.PointMode.points, _starBig!, bright);
      canvas.restore();
    }
  }

  void _paintMoon(
    ui.Canvas canvas,
    ui.Size size,
    double horizonY,
    LightRig rig,
    double yaw,
  ) {
    final elev = rig.sun.elevationDeg;
    final fade = _smooth(0.6, 0.95, rig.night) * _smooth(-2, 6, elev);
    if (fade <= 0.01) return;
    final az = math.atan2(rig.sun.toSun.x, rig.sun.toSun.z);
    final x = size.width * 0.5 + _wrap(az - yaw) / _fov * size.width;
    final y = horizonY - (elev / 60.0) * horizonY * 0.95;
    if (x < -80 || x > size.width + 80) return;
    final r = size.shortestSide * 0.04;
    final c = ui.Offset(x, y);
    canvas.drawCircle(
      c,
      r * 5,
      ui.Paint()
        ..blendMode = ui.BlendMode.plus
        ..shader = ui.Gradient.radial(c, r * 5, [
          _c(0xFF9FB8F0, 0.30 * fade),
          _c(0xFF9FB8F0, 0),
        ]),
    );
    final disc = ui.Path()..addOval(ui.Rect.fromCircle(center: c, radius: r));
    final bite = ui.Path()
      ..addOval(
        ui.Rect.fromCircle(
          center: c + ui.Offset(r * 0.55, -r * 0.2),
          radius: r * 0.9,
        ),
      );
    canvas.drawPath(
      ui.Path.combine(ui.PathOperation.difference, disc, bite),
      ui.Paint()..color = _c(0xFFF4F1E0, fade),
    );
  }

  // ---- sun ----------------------------------------------------------------

  double _wrap(double a) {
    var v = a % (2 * math.pi);
    if (v > math.pi) v -= 2 * math.pi;
    if (v < -math.pi) v += 2 * math.pi;
    return v;
  }

  void _paintSun(
    ui.Canvas canvas,
    ui.Size size,
    double horizonY,
    LightRig rig,
    SceneQuality quality,
    double yaw,
  ) {
    sunScreen = null;
    final sun = rig.sun;
    final elev = sun.elevationDeg;
    if (elev < -6 || sun.intensity <= 0.01) return;
    final az = math.atan2(sun.toSun.x, sun.toSun.z);
    final x = size.width * 0.5 + _wrap(az - yaw) / _fov * size.width;
    // 0 deg sits on the horizon, 60 deg is near the top of the sky.
    final y = horizonY - (elev / 60.0) * horizonY * 0.95;
    final c = ui.Offset(x, y);
    final inView = x > -size.width * 0.3 && x < size.width * 1.3;
    if (!inView) return;
    if (x >= 0 && x <= size.width && y >= 0 && y <= size.height) sunScreen = c;

    final low = 1 - _smooth(4, 40, elev); // 1 near the horizon.
    final vis = _smooth(-6, 1.5, elev); // fades as it sets.
    final base = size.shortestSide;
    final core = _lerpArgb(0xFFFFFFF2, sun.argb, 0.25 + 0.5 * low);
    // Wide glow, then tight halo, then disc.
    final glowR = base * (0.55 + 0.45 * low);
    canvas.drawCircle(
      c,
      glowR,
      ui.Paint()
        ..blendMode = ui.BlendMode.plus
        ..shader = ui.Gradient.radial(
          c,
          glowR,
          [
            _c(sun.argb, (0.38 + 0.2 * low) * vis * _sat(sun.intensity)),
            _c(sun.argb, 0.10 * vis),
            _c(sun.argb, 0),
          ],
          const [0.0, 0.35, 1.0],
        ),
    );
    final halo = base * 0.11;
    canvas.drawCircle(
      c,
      halo,
      ui.Paint()
        ..shader = ui.Gradient.radial(
          c,
          halo,
          [_c(core, 0.95 * vis), _c(core, 0)],
          const [0.35, 1.0],
        ),
    );
    canvas.drawCircle(
      c,
      base * (0.028 + 0.012 * low),
      ui.Paint()..color = _c(0xFFFFFFFF, vis),
    );

    // God rays: thin wedges fanning out of the sun, strongest when low.
    if (quality != SceneQuality.low && low > 0.15 && vis > 0.3) {
      final rays = quality == SceneQuality.high ? 14 : 8;
      final len = size.longestSide * 0.9;
      final rayPaint = ui.Paint()
        ..blendMode = ui.BlendMode.plus
        ..shader = ui.Gradient.radial(c, len, [
          _c(sun.argb, 0.20 * low * vis),
          _c(sun.argb, 0),
        ]);
      for (var i = 0; i < rays; i++) {
        final ang =
            -math.pi * 0.95 + (i + _hash(i + 7) * 0.8) / rays * math.pi * 0.9;
        final spread = 0.012 + 0.03 * _hash(i + 31);
        final p = ui.Path()
          ..moveTo(c.dx, c.dy)
          ..lineTo(
            c.dx + math.cos(ang - spread) * len,
            c.dy + math.sin(ang - spread) * len,
          )
          ..lineTo(
            c.dx + math.cos(ang + spread) * len,
            c.dy + math.sin(ang + spread) * len,
          )
          ..close();
        canvas.save();
        canvas.clipRect(ui.Rect.fromLTWH(0, 0, size.width, horizonY + 6));
        canvas.drawPath(p, rayPaint);
        canvas.restore();
      }
    }
  }

  void dispose() {
    _backdrop?.dispose();
    _backdrop = null;
    clouds.dispose();
    _backdropKey = '';
  }
}

// ------------------------------------------------------------------ PostFx --

/// Full-screen finishing: colour grading, bloom, lens flare, vignette, grain.
/// Call after everything else is drawn. Every effect scales with
/// [SceneQuality]; on Low only a faint vignette remains.
class PostFx {
  ui.Picture? _grain;
  int _grainSeed = 0;
  ui.Shader? _vignette;
  String _vignetteKey = '';

  /// Per-effect master switches, handy for debugging or settings.
  bool vignette = true;
  bool grading = true;
  bool bloom = true;
  bool flare = true;
  bool grain = true;

  void paint(
    ui.Canvas canvas,
    ui.Size size,
    LightRig rig,
    SceneQuality quality, {
    ui.Offset? sunScreen,
    double time = 0,
  }) {
    if (size.isEmpty) return;
    final rect = ui.Rect.fromLTWH(0, 0, size.width, size.height);
    final low = quality == SceneQuality.low;
    final high = quality == SceneQuality.high;
    final night = rig.starAlpha;

    // 1. Colour grading: warm light for sunsets, cool for night/overcast.
    if (grading && !low) {
      final warm = _sat(rig.warmth);
      final coolAmt = _sat(night * 0.7 + (1 - _sat(rig.sun.intensity)) * 0.3);
      if (warm > 0.02) {
        canvas.drawRect(
          rect,
          ui.Paint()
            ..blendMode = ui.BlendMode.softLight
            ..color = _c(
              _lerpArgb(0xFFFFB066, rig.sun.argb, 0.4),
              0.28 * warm * (high ? 1 : 0.8),
            ),
        );
      }
      if (coolAmt > 0.02) {
        canvas.drawRect(
          rect,
          ui.Paint()
            ..blendMode = ui.BlendMode.softLight
            ..color = _c(0xFF5A78C8, 0.34 * coolAmt),
        );
      }
    }

    // 2. Bloom: soft additive light around the sun and a gentle top wash.
    if (bloom && !low) {
      final sun = sunScreen;
      if (sun != null && rig.sun.intensity > 0.05) {
        final r = size.shortestSide * (high ? 0.7 : 0.5);
        canvas.drawCircle(
          sun,
          r,
          ui.Paint()
            ..blendMode = ui.BlendMode.screen
            ..shader = ui.Gradient.radial(sun, r, [
              _c(rig.sun.argb, 0.26 * _sat(rig.sun.intensity)),
              _c(rig.sun.argb, 0),
            ]),
        );
      }
      // A faint haze lift: lights bleed slightly into the shadows.
      canvas.drawRect(
        rect,
        ui.Paint()
          ..blendMode = ui.BlendMode.screen
          ..shader = ui.Gradient.linear(
            ui.Offset.zero,
            ui.Offset(0, size.height),
            [_c(rig.fogColor, 0.05 + 0.05 * rig.warmth), _c(rig.fogColor, 0.0)],
          ),
      );
    }

    // 3. Lens flare when looking near the sun.
    final sun = sunScreen;
    if (flare && !low && sun != null && rig.sun.elevationDeg > 2) {
      final centre = size.center(ui.Offset.zero);
      final toCentre = centre - sun;
      final dist = toCentre.distance / (size.longestSide * 0.5);
      final strength = _smooth(1.1, 0.15, dist) * _sat(rig.sun.intensity);
      if (strength > 0.02) {
        final ghosts = high ? 5 : 3;
        for (var i = 0; i < ghosts; i++) {
          final t = 0.35 + i * 0.45;
          final p = sun + toCentre * t;
          final r = size.shortestSide * (0.025 + 0.03 * _hash(i + 5));
          final tint = _lerpArgb(
            rig.sun.argb,
            i.isEven ? 0xFFFFC4A0 : 0xFFA0C8FF,
            0.45,
          );
          canvas.drawCircle(
            p,
            r,
            ui.Paint()
              ..blendMode = ui.BlendMode.plus
              ..shader = ui.Gradient.radial(
                p,
                r,
                [_c(tint, 0), _c(tint, 0.16 * strength), _c(tint, 0)],
                const [0.4, 0.8, 1.0],
              ),
          );
        }
        // Veiling glare washes contrast out of the whole frame.
        canvas.drawRect(
          rect,
          ui.Paint()
            ..blendMode = ui.BlendMode.screen
            ..color = _c(rig.sun.argb, 0.12 * strength),
        );
      }
    }

    // 4. Vignette (kept faintly on every quality).
    if (vignette) {
      final amount = _sat(
        (low ? 0.16 : 0.34) + night * 0.14 + rig.warmth * 0.06,
      );
      final key =
          '${size.width.round()}x${size.height.round()}|${(amount * 50).round()}';
      if (_vignette == null || key != _vignetteKey) {
        _vignetteKey = key;
        _vignette = ui.Gradient.radial(
          size.center(ui.Offset.zero),
          size.longestSide * 0.78,
          [
            const ui.Color(0x00000000),
            const ui.Color(0x00000000),
            ui.Color.fromRGBO(8, 6, 14, amount),
          ],
          const [0.0, 0.52, 1.0],
        );
      }
      canvas.drawRect(rect, ui.Paint()..shader = _vignette);
    }

    // 5. Film grain from a cached noise tile, nudged every few frames.
    if (grain && !low) {
      _grain ??= _recordGrain();
      final step = (time * 8).floor();
      if (step != _grainSeed) _grainSeed = step;
      final ox = _hash(_grainSeed) * 256, oy = _hash(_grainSeed + 91) * 256;
      canvas.save();
      canvas.clipRect(rect);
      for (var y = -oy; y < size.height; y += 256) {
        for (var x = -ox; x < size.width; x += 256) {
          canvas.save();
          canvas.translate(x, y);
          canvas.drawPicture(_grain!);
          canvas.restore();
        }
      }
      canvas.restore();
    }
  }

  ui.Picture _recordGrain() {
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    final n = 900;
    final dark = Float32List(n * 2);
    final light = Float32List(n * 2);
    for (var i = 0; i < n; i++) {
      dark[i * 2] = _hash(i * 4 + 1) * 256;
      dark[i * 2 + 1] = _hash(i * 4 + 2) * 256;
      light[i * 2] = _hash(i * 4 + 3) * 256;
      light[i * 2 + 1] = _hash(i * 4 + 4) * 256;
    }
    canvas.drawRawPoints(
      ui.PointMode.points,
      dark,
      ui.Paint()
        ..strokeWidth = 1.2
        ..color = const ui.Color(0x16000000),
    );
    canvas.drawRawPoints(
      ui.PointMode.points,
      light,
      ui.Paint()
        ..strokeWidth = 1.2
        ..color = const ui.Color(0x12FFFFFF),
    );
    return rec.endRecording();
  }

  void dispose() {
    _grain?.dispose();
    _grain = null;
  }
}
