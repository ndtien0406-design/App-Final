// World-space clouds.
//
// Every cloud is a 3D object: a position (x, y, z) in the same world as the
// terrain and the bridge, a size in world units, and a wind speed. They are
// projected with a pinhole camera ([CloudCamera]) that follows whatever camera
// the scene is using (build view with the player's zoom / pan / orbit, the run
// camera, the menu camera), so panning, zooming and orbiting give the correct
// parallax: near clouds slide across the screen, far clouds barely move.
//
// The flat orthographic build camera has no perspective of its own, so the
// painter is given a *virtual* perspective camera built from it
// (`EditView.cloudCamera`): same target, same yaw, a gently attenuated pitch,
// and the player's pan folded in as camera translation. That is what makes the
// parallax appear in the otherwise flat 2D view.
//
// Rendering: each cloud is a soft billboard (stacked radial puffs with a dark
// underside and a bright rim on the sun side). A handful of unit-sized sprite
// pictures per depth band are recorded once per lighting state and replayed
// with a transform per cloud; the composed result is itself cached and only
// re-recorded when a cloud moved by more than ~1.5 px, so a still scene costs
// one `drawPicture`.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'lighting.dart';
import 'quality.dart';

// ---------------------------------------------------------------- camera ----

/// Pinhole camera for sky objects. Same conventions as `Camera3D.lookAt`:
/// no roll, `r` horizontal, `u = r x f`. Mutable and allocation free.
class CloudCamera {
  double ex = 0, ey = 0, ez = 0;
  double rx = 1, ry = 0, rz = 0;
  double ux = 0, uy = 1, uz = 0;
  double fx = 0, fy = 0, fz = -1;

  /// Focal length in pixels (`h / 2 / tan(fovY / 2)`).
  double focal = 1500;

  /// Principal point: the screen position of the camera axis.
  double cx = 0, cy = 0;

  /// Screen position written by [project].
  double sx = 0, sy = 0;

  /// Orients the camera along [fwd] (need not be normalised) from the eye.
  void setLook(
    double eyeX,
    double eyeY,
    double eyeZ,
    double fwdX,
    double fwdY,
    double fwdZ,
  ) {
    ex = eyeX;
    ey = eyeY;
    ez = eyeZ;
    final l = math.sqrt(fwdX * fwdX + fwdY * fwdY + fwdZ * fwdZ);
    if (l < 1e-9) {
      fx = 0;
      fy = 0;
      fz = -1;
    } else {
      fx = fwdX / l;
      fy = fwdY / l;
      fz = fwdZ / l;
    }
    final crx = -fz;
    final crz = fx;
    final rl = math.sqrt(crx * crx + crz * crz);
    if (rl < 1e-6) {
      rx = 1;
      ry = 0;
      rz = 0;
    } else {
      rx = crx / rl;
      ry = 0;
      rz = crz / rl;
    }
    ux = ry * fz - rz * fy;
    uy = rz * fx - rx * fz;
    uz = rx * fy - ry * fx;
  }

  /// This camera as the blend of [a] (t = 0) and [b] (t = 1).
  void lerp(CloudCamera a, CloudCamera b, double t) {
    double m(double p, double q) => p + (q - p) * t;
    setLook(
      m(a.ex, b.ex),
      m(a.ey, b.ey),
      m(a.ez, b.ez),
      m(a.fx, b.fx),
      m(a.fy, b.fy),
      m(a.fz, b.fz),
    );
    focal = m(a.focal, b.focal);
    cx = m(a.cx, b.cx);
    cy = m(a.cy, b.cy);
  }

  void copyFrom(CloudCamera o) {
    ex = o.ex;
    ey = o.ey;
    ez = o.ez;
    rx = o.rx;
    ry = o.ry;
    rz = o.rz;
    ux = o.ux;
    uy = o.uy;
    uz = o.uz;
    fx = o.fx;
    fy = o.fy;
    fz = o.fz;
    focal = o.focal;
    cx = o.cx;
    cy = o.cy;
  }

  /// Projects the world point; the result is in [sx] / [sy]. Returns the view
  /// depth (distance along the camera axis), which is <= 0 behind the camera.
  double project(double x, double y, double z) {
    final qx = x - ex, qy = y - ey, qz = z - ez;
    final depth = qx * fx + qy * fy + qz * fz;
    if (depth <= 1e-4) return depth;
    final k = focal / depth;
    sx = cx + (qx * rx + qy * ry + qz * rz) * k;
    sy = cy - (qx * ux + qy * uy + qz * uz) * k;
    return depth;
  }
}

// ----------------------------------------------------------------- field ----

/// Depth bands, far to near.
const int _kBands = 3;

/// Cloud sprite variants per band.
const int _kVariants = 4;

/// Half width of the wrapping box the clouds drift through (world units).
const double _kBox = 180.0;

/// The most clouds of the field (the high quality count).
const int kCloudCount = 54;

/// One drifting layer of clouds in world space. Keep one per scene.
class CloudField {
  CloudField() {
    _build();
  }

  // Static per-cloud data (world space at drift 0).
  final _x0 = List<double>.filled(kCloudCount, 0);
  final _hRel = List<double>.filled(kCloudCount, 0);
  final _z0 = List<double>.filled(kCloudCount, 0);
  final _width = List<double>.filled(kCloudCount, 1);
  final _squash = List<double>.filled(kCloudCount, 1);
  final _band = List<int>.filled(kCloudCount, 0);
  final _variant = List<int>.filled(kCloudCount, 0);
  final _speed = List<double>.filled(kCloudCount, 1);

  // Scratch results of the latest [layout].
  final _sx = List<double>.filled(kCloudCount, 0);
  final _sy = List<double>.filled(kCloudCount, 0);
  final _scale = List<double>.filled(kCloudCount, 0);
  final _depth = List<double>.filled(kCloudCount, 0);
  final _live = List<bool>.filled(kCloudCount, false);
  final _order = List<int>.filled(kCloudCount, 0);

  /// Wind drift accumulated by [advance] (world units at speed 1).
  double _drift = 0;
  double? _lastTime;

  final _sprites = List<ui.Picture?>.filled(_kBands * _kVariants, null);
  String _spriteKey = '';
  ui.Picture? _composed;
  int _composedKey = 0;

  /// Number of clouds drawn by the latest [paint].
  int visibleCount = 0;

  /// How many times the composed picture was re-recorded (cache misses).
  int composeCount = 0;

  void _build() {
    const golden = 0.6180339887498949;
    for (var i = 0; i < kCloudCount; i++) {
      // Low-discrepancy azimuth: any prefix of the list is evenly spread, so
      // the lower qualities just draw fewer of them.
      final az = (i * golden % 1.0) * 2 * math.pi;
      final band = i % _kBands; // 0 far, 1 mid, 2 near
      final h1 = _hash(i * 7 + 1), h2 = _hash(i * 7 + 2);
      final h3 = _hash(i * 7 + 3), h4 = _hash(i * 7 + 4);
      final radius = switch (band) {
        0 => 100.0 + 55.0 * h1,
        1 => 60.0 + 34.0 * h1,
        _ => 34.0 + 22.0 * h1,
      };
      _x0[i] = radius * math.sin(az);
      _z0[i] = -radius * math.cos(az);
      // Elevation angle above the horizon, so the sky band stays filled at
      // every distance.
      final elevation = 0.045 + 0.24 * h2 * h2 + 0.03 * h2;
      _hRel[i] = 0.8 + radius * math.tan(elevation);
      _width[i] = switch (band) {
        0 => 21.0 + 11.0 * h3,
        1 => 15.0 + 8.0 * h3,
        _ => 11.0 + 6.0 * h3,
      };
      _squash[i] = 0.8 + 0.4 * h4;
      _band[i] = band;
      _variant[i] = (h4 * 977).floor() % _kVariants;
      _speed[i] = switch (band) {
        0 => 0.6,
        1 => 0.8,
        _ => 1.0,
      };
    }
  }

  /// Advances the wind. [wind] is 0..1; [time] is the scene's weather clock.
  void advance(double time, double wind) {
    final dt = (time - (_lastTime ?? time)).clamp(0.0, 0.25);
    _lastTime = time;
    _drift += dt * (0.12 + 0.5 * wind);
  }

  /// Wind drift of the field (world units at speed 1).
  double get drift => _drift;

  /// World position of cloud [i] at wind drift [drift] (y relative to
  /// [baseY]). For tests and tools.
  (double, double, double) positionOf(int i, double drift, double baseY) {
    return (_wrapX(_x0[i] + drift * _speed[i]), baseY + _hRel[i], _z0[i]);
  }

  /// World width of cloud [i].
  double widthOf(int i) => _width[i];

  /// Depth band of cloud [i] (0 far, 2 near).
  int bandOf(int i) => _band[i];

  static double _wrapX(double x) {
    final w = ((x + _kBox) % (2 * _kBox) + 2 * _kBox) % (2 * _kBox) - _kBox;
    return w;
  }

  int _count(SceneQuality q, LightRig rig) {
    final base = switch (q) {
      SceneQuality.veryLow => 0.18,
      SceneQuality.low => 0.33,
      SceneQuality.medium => 0.6,
      SceneQuality.high => 1.0,
    };
    // Overcast skies fill up.
    final dens = (base + 0.3 * rig.rain + 0.15 * rig.storm).clamp(0.0, 1.0);
    return math.max(4, (kCloudCount * dens).round());
  }

  /// Projects every cloud with [cam]; returns how many are on screen.
  int layout(
    CloudCamera cam,
    ui.Size size,
    double baseY,
    int count, [
    double? driftOverride,
  ]) {
    final drift = driftOverride ?? _drift;
    var n = 0;
    for (var i = 0; i < kCloudCount; i++) {
      _live[i] = false;
      if (i >= count) continue;
      final x = _wrapX(_x0[i] + drift * _speed[i]);
      final y = baseY + _hRel[i];
      final depth = cam.project(x, y, _z0[i]);
      if (depth < 6.0) continue;
      var scale = cam.focal / depth;
      // Dissolve at the edge of the wrapping box and when a cloud comes close
      // to the camera, instead of popping.
      final edge = ((_kBox - x.abs()) / 28.0).clamp(0.0, 1.0);
      final near = ((depth - 6.0) / 14.0).clamp(0.0, 1.0);
      final fade = edge * edge * (3 - 2 * edge) * near * near * (3 - 2 * near);
      if (fade <= 0.02) continue;
      scale *= fade;
      final halfW = _width[i] * 0.55 * scale;
      if (halfW < 3) continue;
      final sx = cam.sx, sy = cam.sy;
      final halfH = halfW * 0.5 * _squash[i];
      if (sx + halfW < 0 ||
          sx - halfW > size.width ||
          sy + halfH < 0 ||
          sy - halfH > size.height) {
        continue;
      }
      _sx[i] = sx;
      _sy[i] = sy;
      _scale[i] = scale;
      _depth[i] = depth;
      _live[i] = true;
      _order[n++] = i;
    }
    // Far to near (insertion sort: n is small and the order barely changes).
    for (var a = 1; a < n; a++) {
      final v = _order[a];
      final d = _depth[v];
      var b = a - 1;
      while (b >= 0 && _depth[_order[b]] < d) {
        _order[b + 1] = _order[b];
        b--;
      }
      _order[b + 1] = v;
    }
    return n;
  }

  /// Screen position, size scale and depth of cloud [i] from the latest
  /// [layout], or null when it is not on screen. For tests and tools.
  (double, double, double, double)? projected(int i) =>
      _live[i] ? (_sx[i], _sy[i], _scale[i], _depth[i]) : null;

  /// Projects cloud [i] (at [drift]) without drawing, ignoring culling.
  (double, double, double)? project(
    CloudCamera cam,
    int i,
    double baseY,
    double drift,
  ) {
    final p = positionOf(i, drift, baseY);
    final d = cam.project(p.$1, p.$2, p.$3);
    if (d <= 1e-4) return null;
    return (cam.sx, cam.sy, d);
  }

  /// Paints the clouds. [sunScreen] (when the sun is in view) decides which
  /// side of each cloud catches the light; [sunSide] is used otherwise.
  void paint(
    ui.Canvas canvas,
    ui.Size size,
    LightRig rig,
    SceneQuality quality,
    CloudCamera cam, {
    required double baseY,
    ui.Offset? sunScreen,
    double sunSide = 1.0,
    double? driftOverride,
  }) {
    _ensureSprites(rig);
    final n = layout(cam, size, baseY, _count(quality, rig), driftOverride);
    visibleCount = n;
    if (n == 0) return;

    // Cheap change detector: positions to 1.5 px, scale to 1 %.
    var key = n;
    for (var k = 0; k < n; k++) {
      final i = _order[k];
      final mirrored = _mirror(i, sunScreen, sunSide) ? 1 : 0;
      key = (key * 31 + (_sx[i] / 1.5).round()) & 0x3FFFFFFF;
      key = (key * 31 + (_sy[i] / 1.5).round()) & 0x3FFFFFFF;
      key =
          (key * 31 + (_scale[i] * 100).round() + mirrored + i * 3) &
          0x3FFFFFFF;
    }
    final cached = _composed;
    if (cached != null && key == _composedKey) {
      canvas.drawPicture(cached);
      return;
    }
    composeCount++;
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec);
    for (var k = 0; k < n; k++) {
      final i = _order[k];
      final sprite = _sprites[_band[i] * _kVariants + _variant[i]];
      if (sprite == null) continue;
      final s = _width[i] * _scale[i];
      c.save();
      c.translate(_sx[i], _sy[i]);
      c.scale(_mirror(i, sunScreen, sunSide) ? -s : s, s * _squash[i]);
      c.drawPicture(sprite);
      c.restore();
    }
    final pic = rec.endRecording();
    cached?.dispose();
    _composed = pic;
    _composedKey = key;
    canvas.drawPicture(pic);
  }

  /// True when the cloud's lit side is on its left on screen (the sprites are
  /// recorded lit on the right).
  bool _mirror(int i, ui.Offset? sun, double side) {
    if (sun != null) return sun.dx < _sx[i];
    return side < 0;
  }

  // ---- sprites ------------------------------------------------------------

  void _ensureSprites(LightRig rig) {
    final key =
        '${rig.sky[1]}|${rig.sun.argb}|${(rig.sun.intensity * 12).round()}|'
        '${(rig.sun.elevationDeg / 3).round()}|${rig.fogColor}|'
        '${(rig.warmth * 12).round()}|${(rig.rain * 4).round()}|'
        '${(rig.storm * 4).round()}';
    if (key == _spriteKey) return;
    _spriteKey = key;
    _composed?.dispose();
    _composed = null;
    for (var band = 0; band < _kBands; band++) {
      for (var v = 0; v < _kVariants; v++) {
        _sprites[band * _kVariants + v]?.dispose();
        _sprites[band * _kVariants + v] = _recordSprite(band, v, rig);
      }
    }
  }

  /// A unit-width cloud centred on the origin, lit from the right.
  ui.Picture _recordSprite(int band, int variant, LightRig rig) {
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    final nearness = band / (_kBands - 1); // 0 far .. 1 near
    final dayLight = _sat(rig.sun.intensity) * (1 - 0.5 * rig.storm);
    final body = _lerpArgb(
      _lerpArgb(0xFF5A6078, 0xFFF4EEE4, dayLight),
      rig.sky[2],
      0.4 - 0.22 * nearness,
    );
    final shade = _lerpArgb(body, rig.sky[0], 0.5);
    final rim = _lerpArgb(0xFFFFF2D6, rig.sun.argb, 0.35 + 0.45 * rig.warmth);
    final rimAlpha = _sat(0.25 + dayLight * 0.7);
    final alpha = 0.7 + 0.3 * nearness;
    final seed = band * 100 + variant * 13;
    final ch = 0.17 + 0.1 * _hash(seed + 3);
    final puffs = 7 + (_hash(seed + 4) * 4).floor();
    final list = <(double, double, double)>[];
    for (var p = 0; p < puffs; p++) {
      final t = (p + 0.5) / puffs;
      final px = (t - 0.5) * 0.96;
      final bulge = math.sin(t * math.pi);
      final r = ch * (0.55 + 0.9 * bulge * (0.6 + 0.4 * _hash(seed + 10 + p)));
      final py = -bulge * ch * 0.5 * _hash(seed + 20 + p);
      list.add((px, py, r));
    }
    for (final (_, py, r) in list) {
      _puff(
        canvas,
        ui.Offset(-0.1 * r, py + r * 0.32),
        r * 1.05,
        shade,
        0.55 * alpha,
      );
    }
    for (final (px, py, r) in list) {
      _puff(canvas, ui.Offset(px, py), r, body, 0.8 * alpha);
    }
    for (final (px, py, r) in list) {
      _puff(
        canvas,
        ui.Offset(px + r * 0.34, py - r * 0.3),
        r * 0.68,
        rim,
        0.65 * rimAlpha * alpha,
      );
    }
    return rec.endRecording();
  }

  void dispose() {
    for (var i = 0; i < _sprites.length; i++) {
      _sprites[i]?.dispose();
      _sprites[i] = null;
    }
    _composed?.dispose();
    _composed = null;
    _spriteKey = '';
  }
}

// --------------------------------------------------------------- helpers ----

void _puff(ui.Canvas canvas, ui.Offset c, double r, int color, double a) {
  canvas.drawCircle(
    c,
    r,
    ui.Paint()
      ..shader = ui.Gradient.radial(
        c,
        r,
        [_col(color, a), _col(color, a * 0.55), _col(color, 0)],
        const [0.0, 0.55, 1.0],
      ),
  );
}

ui.Color _col(int argb, double alpha) {
  final a = (((argb >> 24) & 255) * alpha).round().clamp(0, 255);
  return ui.Color((a << 24) | (argb & 0xFFFFFF));
}

int _lerpArgb(int a, int b, double t) {
  final k = t.clamp(0.0, 1.0);
  int ch(int s) =>
      (((a >> s) & 255) + (((b >> s) & 255) - ((a >> s) & 255)) * k).round();
  return (ch(24) << 24) | (ch(16) << 16) | (ch(8) << 8) | ch(0);
}

double _sat(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

double _hash(int n) {
  var x = (n * 374761393 + 668265263) & 0x7FFFFFFF;
  x = ((x ^ (x >> 13)) * 1274126177) & 0x7FFFFFFF;
  return ((x ^ (x >> 16)) & 0xFFFF) / 65535.0;
}

extension _RigSun on SunState {
  int get argb {
    int ch(double v) => (v * 255).round().clamp(0, 255);
    return 0xFF000000 |
        (ch(color.$1) << 16) |
        (ch(color.$2) << 8) |
        ch(color.$3);
  }
}
