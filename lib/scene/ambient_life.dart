// Ambient life of the Wild-West scene: sun-shaft dust, vultures and bats,
// camp-fire embers, smoke, heat shimmer, water glitter, flags, telegraph
// wires and storm lightning. Self-contained: it only needs a [Camera3D] to
// project world points onto the canvas.
//
// Every particle lives in fixed typed-data buffers allocated once; nothing is
// allocated per frame. Counts scale with [SceneQuality].
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'lighting.dart';
import 'math3d.dart';
import 'quality.dart';
import 'terrain_gen.dart';
import 'weather_effects.dart';

/// Lighting inputs of one frame. Plain numbers so this file does not depend
/// on the lighting module; build it from the rig with one line (see
/// [AmbientLight.new]).
class AmbientLight {
  const AmbientLight({
    this.sunX = -0.24,
    this.sunY = 0.66,
    this.sunZ = 0.72,
    this.sunColor = 0xFFFFE2A8,
    this.night = 0,
    this.warmth = 0,
    this.rain = 0,
    this.storm = 0,
    this.fog = 0,
  });

  /// Builds the inputs from the shared light rig.
  factory AmbientLight.fromRig(LightRig rig) {
    int ch(double v) => (v * 255).round().clamp(0, 255);
    final c = rig.sun.color;
    return AmbientLight(
      sunX: rig.sun.toSun.x,
      sunY: rig.sun.toSun.y,
      sunZ: rig.sun.toSun.z,
      sunColor: 0xFF000000 | (ch(c.$1) << 16) | (ch(c.$2) << 8) | ch(c.$3),
      night: rig.night,
      warmth: rig.warmth,
      rain: rig.rain,
      storm: rig.storm,
      fog: rig.fog,
    );
  }

  /// Unit vector from the scene towards the sun (y > 0 means above horizon).
  final double sunX, sunY, sunZ;

  /// Sun colour as ARGB.
  final int sunColor;

  /// 0 = day, 1 = full night.
  final double night;

  /// 0 = neutral noon light, 1 = deep orange sunrise/sunset.
  final double warmth;
  final double rain;
  final double storm;
  final double fog;
}

class AmbientLife {
  AmbientLife({int seed = 1}) : _seed = seed {
    _reseed();
  }

  // Capacities (== counts at SceneQuality.high).
  static const int _maxMotes = 96;
  static const int _maxGlitter = 56;
  static const int _maxEmbers = 36;
  static const int _maxSmoke = 20;
  static const int _maxFlies = 16;
  static const int _maxBirds = 4;
  static const int _maxBats = 10;
  static const int _shimmerLines = 6;
  static const int _shimmerSeg = 14;
  static const int _boltSeg = 16;

  final int _seed;

  // ----- public, read by the integrator -----------------------------------

  /// 0..1 whole-scene lightning flash. Feed it to the light rig / camera
  /// (`cam.lightning = ambient.flash`).
  double flash = 0;

  /// Seconds between lightning flashes while it storms (19 = default).
  double lightningPeriod = 19;

  /// False when the overlay is invisible (e.g. night with no fire), so the
  /// caller may skip repaints.
  bool get hasMotion => _motion;

  /// Whether the camp fire is drawn. Position can be changed freely.
  bool campfireOn = false;
  double fireX = 0, fireY = 0, fireZ = -5;

  /// Centre of the vulture circle and bat swarm.
  double skyX = 0, skyY = 10, skyZ = -22;

  /// Ground height under the sky centre (bird shadows).
  double groundY = -2.0;

  /// Wind-integrated phase, handy for windmills or other props.
  double windPhase = 0;

  /// Rotation speed (radians per second) a windmill should turn at.
  double windmillRadPerSec(double wind) => 0.35 + wind * 3.4;

  /// Overlay refresh the caller should aim for. Keeps the scene near its
  /// cheap static rate: low 10 fps, medium 15 fps, high 24 fps.
  static int overlayFps(SceneQuality q) => switch (q) {
    SceneQuality.veryLow => 4,
    SceneQuality.low => 10,
    SceneQuality.medium => 15,
    SceneQuality.high => 24,
  };

  // ----- state -----------------------------------------------------------

  bool _motion = true;
  double _t = 0;
  double _wind = 0;
  AmbientLight _l = const AmbientLight();
  SceneQuality _q = SceneQuality.medium;

  // Box in which dust and flies live.
  double _bx0 = -12, _bx1 = 12, _by0 = -3, _by1 = 3, _bz0 = -10, _bz1 = 3;
  double _waterY = -3.5;
  double _wLeft = -8, _wRight = 8;

  final _mx = Float32List(_maxMotes);
  final _my = Float32List(_maxMotes);
  final _mz = Float32List(_maxMotes);
  final _mp = Float32List(_maxMotes);
  final _moteOut = Float32List(_maxMotes * 2);

  final _gx = Float32List(_maxGlitter);
  final _gz = Float32List(_maxGlitter);
  final _gp = Float32List(_maxGlitter);
  final _glitBright = Float32List(_maxGlitter * 8);
  final _glitDim = Float32List(_maxGlitter * 8);

  // Embers: x y z age life seed
  final _ex = Float32List(_maxEmbers);
  final _ey = Float32List(_maxEmbers);
  final _ez = Float32List(_maxEmbers);
  final _ea = Float32List(_maxEmbers);
  final _el = Float32List(_maxEmbers);
  final _es = Float32List(_maxEmbers);
  int _nextEmber = 0;
  double _emberAcc = 0;
  final _emberOut = Float32List(_maxEmbers * 2);

  final _sx = Float32List(_maxSmoke);
  final _sy = Float32List(_maxSmoke);
  final _sz = Float32List(_maxSmoke);
  final _sa = Float32List(_maxSmoke);
  final _sl = Float32List(_maxSmoke);
  int _nextSmoke = 0;
  double _smokeAcc = 0;

  final _fp = Float32List(_maxFlies * 3);
  final _flyOut = Float32List(_maxFlies * 2);

  final _shimmer = Float32List(_shimmerLines * _shimmerSeg * 4);

  // Lightning
  int _boltCycle = -1;
  final _bolt = Float32List(_boltSeg * 4); // unit coords (0..1)
  final _branch = Float32List(6 * 4);
  final _boltPx = Float32List(_boltSeg * 4);
  final _branchPx = Float32List(6 * 4);

  // Birds & bats (2D wing strokes: 6 floats*2 per bird => 3 points x 2 lines)
  final _wingOut = Float32List(_maxBirds * 8);
  final _batOut = Float32List(_maxBats * 8);

  // Flags and wires configured by the integrator.
  final _flagPos = <double>[];
  final _wirePos = <double>[];
  final _wireOut = Float32List(16 * 4);
  final _path = ui.Path();
  final _paint = ui.Paint()..isAntiAlias = true;

  // Projection scratch.
  double _px = 0, _py = 0, _ps = 1;

  void _reseed() {
    final r = math.Random(_seed);
    for (var i = 0; i < _maxMotes; i++) {
      _mx[i] = r.nextDouble();
      _my[i] = r.nextDouble();
      _mz[i] = r.nextDouble();
      _mp[i] = r.nextDouble() * 6.28;
    }
    for (var i = 0; i < _maxGlitter; i++) {
      _gx[i] = r.nextDouble();
      _gz[i] = r.nextDouble();
      _gp[i] = r.nextDouble() * 6.28;
    }
    for (var i = 0; i < _maxFlies; i++) {
      _fp[i * 3] = r.nextDouble() * 6.28;
      _fp[i * 3 + 1] = r.nextDouble() * 6.28;
      _fp[i * 3 + 2] = r.nextDouble();
    }
    for (var i = 0; i < _maxEmbers; i++) {
      _ea[i] = 1;
      _el[i] = 0;
    }
    for (var i = 0; i < _maxSmoke; i++) {
      _sa[i] = 1;
      _sl[i] = 0;
    }
  }

  /// Fits boxes, fire and sky to the level. Call once per level.
  void configure(SceneGrid grid) {
    _waterY = grid.waterY;
    _wLeft = grid.left;
    _wRight = grid.right;
    _bx0 = grid.left - 4;
    _bx1 = grid.right + 4;
    _by0 = grid.waterY + 0.6;
    _by1 = grid.waterY + 6.5;
    _bz0 = -11;
    _bz1 = 3;
    const fz = -5.0;
    fireZ = fz;
    fireX = grid.bankEdge(-1, fz) - 2.6;
    fireY = grid.bankHeight(-1, fireX, fz);
    skyX = (grid.left + grid.right) / 2;
    skyY = grid.waterY + 11;
    skyZ = -22;
    groundY = grid.bankHeight(1, skyX, skyZ);
  }

  /// Adds a flag whose pole top is at the given world position.
  void addFlag(double x, double y, double z) => _flagPos.addAll([x, y, z]);

  /// Adds a telegraph wire between two world points.
  void addWire(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => _wirePos.addAll([ax, ay, az, bx, by, bz]);

  void clearProps() {
    _flagPos.clear();
    _wirePos.clear();
  }

  // ----- update ----------------------------------------------------------

  static double _fract(double n) => n - n.floorToDouble();
  static double _smooth(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static int _moteCount(SceneQuality q) => switch (q) {
    SceneQuality.veryLow => 8,
    SceneQuality.low => 28,
    SceneQuality.medium => 60,
    SceneQuality.high => _maxMotes,
  };
  static int _glitterCount(SceneQuality q) => switch (q) {
    SceneQuality.veryLow => 0,
    SceneQuality.low => 14,
    SceneQuality.medium => 32,
    SceneQuality.high => _maxGlitter,
  };
  static int _emberCount(SceneQuality q) => switch (q) {
    SceneQuality.veryLow => 4,
    SceneQuality.low => 10,
    SceneQuality.medium => 22,
    SceneQuality.high => _maxEmbers,
  };
  static int _smokeCount(SceneQuality q) => switch (q) {
    SceneQuality.veryLow => 2,
    SceneQuality.low => 6,
    SceneQuality.medium => 12,
    SceneQuality.high => _maxSmoke,
  };
  static int _flyCount(SceneQuality q) => switch (q) {
    SceneQuality.veryLow => 2,
    SceneQuality.low => 6,
    SceneQuality.medium => 10,
    SceneQuality.high => _maxFlies,
  };
  static int _birdCount(SceneQuality q) => switch (q) {
    SceneQuality.veryLow => 1,
    SceneQuality.low => 2,
    SceneQuality.medium => 3,
    SceneQuality.high => _maxBirds,
  };
  static int _batCount(SceneQuality q) => switch (q) {
    SceneQuality.veryLow => 0,
    SceneQuality.low => 0,
    SceneQuality.medium => 5,
    SceneQuality.high => _maxBats,
  };

  double get _sunUp => _smooth(0.02, 0.22, _l.sunY) * (1 - _l.night);
  double get _clear => (1 - _l.rain * 1.3).clamp(0.0, 1.0);

  /// Same as [update] but straight from the shared [LightRig].
  void updateRig(double dt, LightRig rig, double wind, SceneQuality q) =>
      update(dt, AmbientLight.fromRig(rig), wind, q);

  void update(double dt, AmbientLight light, double wind, SceneQuality q) {
    dt = dt.clamp(0.0, 0.1);
    _t += dt;
    _l = light;
    _q = q;
    _wind += (wind - _wind) * math.min(1.0, dt * 1.5);
    windPhase += dt * (0.6 + _wind * 3.0);
    flash = _l.storm > 0.05
        ? (WeatherEffects.lightning(_t, period: lightningPeriod) * _l.storm)
              .clamp(0.0, 1.0)
        : 0.0;

    final w = _bx1 - _bx0;
    final h = _by1 - _by0;
    final drift = dt * (0.12 + _wind * 2.4) / w;
    final motes = _moteCount(q);
    for (var i = 0; i < motes; i++) {
      final p = _mp[i] + _t * 0.5;
      _mx[i] = _fract(_mx[i] + drift + math.sin(p) * dt * 0.012);
      _my[i] = (_my[i] + math.cos(p * 0.7) * dt * 0.02 / h * 3.0 + 1.0) % 1.0;
      _mz[i] = (_mz[i] + math.sin(p * 0.4) * dt * 0.01 + 1.0) % 1.0;
    }
    final night = _l.night;
    // Fire: embers and smoke.
    if (campfireOn) {
      final emberCap = _emberCount(q);
      _emberAcc += dt * (6 + 10 * night);
      while (_emberAcc >= 1) {
        _emberAcc -= 1;
        final i = _nextEmber++ % emberCap;
        _ex[i] = fireX + (_hash(_nextEmber, 1) - 0.5) * 0.12;
        _ey[i] = fireY + 0.3;
        _ez[i] = fireZ + (_hash(_nextEmber, 2) - 0.5) * 0.12;
        _ea[i] = 0;
        _el[i] = 1.2 + _hash(_nextEmber, 3) * 1.4;
        _es[i] = _hash(_nextEmber, 4) * 6.28;
      }
      final smokeCap = _smokeCount(q);
      _smokeAcc += dt * 2.2;
      while (_smokeAcc >= 1) {
        _smokeAcc -= 1;
        final i = _nextSmoke++ % smokeCap;
        _sx[i] = fireX;
        _sy[i] = fireY + 0.5;
        _sz[i] = fireZ;
        _sa[i] = 0;
        _sl[i] = 4.5 + _hash(_nextSmoke, 5) * 2.0;
      }
    }
    for (var i = 0; i < _maxEmbers; i++) {
      if (_ea[i] >= _el[i]) continue;
      _ea[i] += dt;
      _ey[i] += dt * (0.5 + _hash(i, 6) * 0.4);
      _ex[i] += dt * (math.sin(_t * 2.0 + _es[i]) * 0.25 + _wind * 1.6);
      _ez[i] += dt * math.cos(_t * 1.6 + _es[i]) * 0.15;
    }
    for (var i = 0; i < _maxSmoke; i++) {
      if (_sa[i] >= _sl[i]) continue;
      _sa[i] += dt;
      _sy[i] += dt * (0.3 + _hash(i, 7) * 0.12);
      _sx[i] += dt * (0.2 + _wind * 2.2);
    }
    _motion = true;
  }

  static double _hash(int i, int k) =>
      _fract(math.sin(i * 12.9898 + k * 78.233) * 43758.5453);

  // ----- projection ------------------------------------------------------

  bool _project(Camera3D c, ui.Size s, double x, double y, double z) {
    final dx = x - c.ex, dy = y - c.ey, dz = z - c.ez;
    final depth = dx * c.fx + dy * c.fy + dz * c.fz;
    if (depth < c.near) return false;
    final rr = dx * c.rx + dy * c.ry + dz * c.rz;
    final uu = dx * c.ux + dy * c.uy + dz * c.uz;
    double u, v;
    if (c.isOrtho) {
      u = rr / c.halfW;
      v = uu / c.halfH;
      _ps = s.height * 0.5 / c.halfH;
    } else {
      final k = depth * c.tanHalfFovY;
      u = rr / (k * c.aspect);
      v = uu / k;
      _ps = s.height * 0.5 / k;
    }
    _px = (u + 1) * s.width * 0.5;
    _py = (1 - v) * s.height * 0.5;
    return true;
  }

  static const _sunDefault = 0xFFFFE2A8;
  int get _sc => _l.sunColor == 0 ? _sunDefault : _l.sunColor;
  ui.Color _col(int argb, double a) =>
      ui.Color(argb).withValues(alpha: a.clamp(0.0, 1.0));

  // ----- back layer: call after the sky/stars, BEFORE the 3D scene -------

  void paintBack(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    if (size.isEmpty) return;
    _paintLightningBolt(canvas, size);
    if (!_q.isLow || _l.sunY > 0) {
      _paintShimmer(canvas, size, cam);
    }
    _paintBirds(canvas, size, cam);
    _paintBats(canvas, size, cam);
  }

  void _paintLightningBolt(ui.Canvas canvas, ui.Size size) {
    if (flash < 0.04) return;
    final cycle = (_t / 19).floor();
    if (cycle != _boltCycle) {
      _boltCycle = cycle;
      var x = 0.18 + _hash(cycle, 11) * 0.64;
      var y = -0.02;
      for (var i = 0; i < _boltSeg; i++) {
        final nx = x + (_hash(cycle * 31 + i, 12) - 0.5) * 0.07;
        final ny = y + 0.62 / _boltSeg;
        _bolt[i * 4] = x;
        _bolt[i * 4 + 1] = y;
        _bolt[i * 4 + 2] = nx;
        _bolt[i * 4 + 3] = ny;
        x = nx;
        y = ny;
      }
      // Two short branches off the middle of the trunk.
      for (var b = 0; b < 3; b++) {
        final src = 4 + b * 3;
        var bx = _bolt[src * 4];
        var by = _bolt[src * 4 + 1];
        final dir = _hash(cycle, 13 + b) > 0.5 ? 1.0 : -1.0;
        for (var k = 0; k < 2; k++) {
          final nx = bx + dir * (0.03 + _hash(cycle + k, 20 + b) * 0.03);
          final ny = by + 0.05;
          final o = (b * 2 + k) * 4;
          _branch[o] = bx;
          _branch[o + 1] = by;
          _branch[o + 2] = nx;
          _branch[o + 3] = ny;
          bx = nx;
          by = ny;
        }
      }
    }
    final w = size.width, h = size.height;
    for (var i = 0; i < _boltSeg * 4; i += 2) {
      _boltPx[i] = _bolt[i] * w;
      _boltPx[i + 1] = _bolt[i + 1] * h;
    }
    for (var i = 0; i < 24; i += 2) {
      _branchPx[i] = _branch[i] * w;
      _branchPx[i + 1] = _branch[i + 1] * h;
    }
    _paint
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round;
    _paint
      ..strokeWidth = 9
      ..color = _col(0xFF9DB8FF, flash * 0.32);
    canvas.drawRawPoints(ui.PointMode.lines, _boltPx, _paint);
    _paint
      ..strokeWidth = 2.2
      ..color = _col(0xFFFFFFFF, math.min(1.0, flash * 1.5));
    canvas.drawRawPoints(ui.PointMode.lines, _boltPx, _paint);
    _paint.strokeWidth = 1.2;
    canvas.drawRawPoints(ui.PointMode.lines, _branchPx, _paint);
  }

  void _paintShimmer(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    final strength =
        _smooth(0.55, 0.9, _l.sunY) *
        (1 - _l.night) *
        _clear *
        (1 - _l.warmth * 0.6);
    if (strength < 0.03) return;
    if (!_project(cam, size, skyX, _waterY + 3.0, -40)) return;
    final y0 = _py;
    final w = size.width;
    final lines = _q.isLow ? 3 : _shimmerLines;
    var n = 0;
    for (var l = 0; l < lines; l++) {
      final y = y0 - l * 5.0 - 3;
      for (var s = 0; s < _shimmerSeg; s++) {
        final xa = w * s / _shimmerSeg;
        final xb = w * (s + 1) / _shimmerSeg;
        _shimmer[n++] = xa;
        _shimmer[n++] = y + math.sin(xa * 0.035 + _t * 2.6 + l * 1.7) * 1.8;
        _shimmer[n++] = xb;
        _shimmer[n++] = y + math.sin(xb * 0.035 + _t * 2.6 + l * 1.7) * 1.8;
      }
    }
    _paint
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.butt
      ..strokeWidth = 2.4
      ..color = _col(0xFFFFF4D6, strength * 0.10);
    canvas.drawRawPoints(
      ui.PointMode.lines,
      Float32List.sublistView(_shimmer, 0, n),
      _paint,
    );
  }

  void _paintBirds(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    if (_l.night > 0.7 || _l.rain > 0.5) return;
    final n = _birdCount(_q);
    final shadowA = _sunUp * _clear * 0.22;
    var out = 0;
    for (var i = 0; i < n; i++) {
      final rad = 5.5 + i * 2.6;
      final a = i * 1.9 + _t * (0.22 + 0.05 * i);
      final bx = skyX + math.cos(a) * rad * 1.5;
      final by = skyY + math.sin(a * 1.7 + i) * 0.9 - i * 0.6;
      final bz = skyZ + math.sin(a) * rad * 0.5;
      if (!_project(cam, size, bx, by, bz)) continue;
      final span = math.max(4.0, 0.9 * _ps * 0.6);
      final flap =
          math.sin(_t * (3.2 + i * 0.3) + i) * 0.45 +
          (math.sin(_t * 0.5 + i * 2) > 0.3 ? 0.0 : -0.35);
      // Heading from the orbit tangent: mirror the wings by direction.
      final dirx = -math.sin(a);
      final sgn = dirx >= 0 ? 1.0 : -1.0;
      final px = _px, py = _py;
      _wingOut[out++] = px - span;
      _wingOut[out++] = py - span * flap * 0.7;
      _wingOut[out++] = px;
      _wingOut[out++] = py + span * 0.12;
      _wingOut[out++] = px;
      _wingOut[out++] = py + span * 0.12;
      _wingOut[out++] = px + span * sgn;
      _wingOut[out++] = py - span * flap * 0.7;
      if (shadowA > 0.02 && !_q.isLow) {
        final k = by - groundY;
        final sxw = bx - _l.sunX / math.max(0.15, _l.sunY) * k;
        final szw = bz - _l.sunZ / math.max(0.15, _l.sunY) * k;
        if (_project(cam, size, sxw, groundY, szw)) {
          _paint
            ..style = ui.PaintingStyle.fill
            ..color = _col(0xFF1B140D, shadowA);
          canvas.drawOval(
            ui.Rect.fromCenter(
              center: ui.Offset(_px, _py),
              width: span * 1.7,
              height: span * 0.5,
            ),
            _paint,
          );
        }
      }
    }
    if (out == 0) return;
    final tone = _l.night > 0.3 ? 0xFF0B0F18 : 0xFF2A2018;
    _paint
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round
      ..strokeWidth = 1.7
      ..color = _col(tone, 0.85 * (1 - _l.night * 0.6));
    canvas.drawRawPoints(
      ui.PointMode.lines,
      Float32List.sublistView(_wingOut, 0, out),
      _paint,
    );
  }

  void _paintBats(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    final n = _batCount(_q);
    if (n == 0) return;
    // Bats fly at dusk: warm light or early night.
    final dusk =
        (_smooth(0.3, 0.8, _l.warmth) * (1 - _l.night * 0.4) + _l.night * 0.5) *
        _clear;
    if (dusk < 0.15 || _l.storm > 0.3) return;
    final shown = (n * dusk).ceil().clamp(0, n);
    var out = 0;
    for (var i = 0; i < shown; i++) {
      final t = _t * (0.9 + 0.15 * i) + i * 3.1;
      final bx = skyX + math.sin(t * 0.37 + i) * 9 + math.sin(t * 1.9) * 0.8;
      final by =
          skyY -
          2.5 +
          math.sin(t * 0.53 + i * 2) * 2.2 +
          math.sin(t * 3.1) * 0.35;
      final bz = skyZ + 4 + math.cos(t * 0.31 + i) * 5;
      if (!_project(cam, size, bx, by, bz)) continue;
      final span = math.max(3.0, 0.45 * _ps * 0.5);
      final flap = math.sin(_t * 17 + i * 2.3);
      final px = _px, py = _py;
      _batOut[out++] = px - span;
      _batOut[out++] = py - span * (0.2 + flap * 0.5);
      _batOut[out++] = px;
      _batOut[out++] = py;
      _batOut[out++] = px;
      _batOut[out++] = py;
      _batOut[out++] = px + span;
      _batOut[out++] = py - span * (0.2 + flap * 0.5);
    }
    if (out == 0) return;
    _paint
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round
      ..strokeWidth = 1.5
      ..color = _col(0xFF0E0B12, 0.8 * dusk);
    canvas.drawRawPoints(
      ui.PointMode.lines,
      Float32List.sublistView(_batOut, 0, out),
      _paint,
    );
  }

  // ----- front layer: call after the 3D scene, before rain ---------------

  void paintFront(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    if (size.isEmpty) return;
    _paintGlitter(canvas, size, cam);
    _paintMist(canvas, size, cam);
    _paintWires(canvas, size, cam);
    _paintFlags(canvas, size, cam);
    _paintSmoke(canvas, size, cam);
    _paintFire(canvas, size, cam);
    _paintFlies(canvas, size, cam);
    _paintMotes(canvas, size, cam);
    if (flash > 0.02) {
      _paint
        ..style = ui.PaintingStyle.fill
        ..color = _col(0xFFCFE0FF, flash * 0.20);
      canvas.drawRect(ui.Offset.zero & size, _paint);
    }
  }

  void _paintMotes(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    // Only visible in low, strong sun: dusty shafts at golden hour.
    final low = 1 - _smooth(0.3, 0.75, _l.sunY);
    final glow = _sunUp * _clear * (0.25 + 0.75 * low) * (1 - _l.fog * 0.3);
    if (glow < 0.04) return;
    final n = _moteCount(_q);
    final w = _bx1 - _bx0, h = _by1 - _by0, d = _bz1 - _bz0;
    for (var g = 0; g < 3; g++) {
      var o = 0;
      for (var i = g; i < n; i += 3) {
        if (!_project(
          cam,
          size,
          _bx0 + _mx[i] * w,
          _by0 + _my[i] * h,
          _bz0 + _mz[i] * d,
        )) {
          continue;
        }
        if (_px < -4 || _px > size.width + 4) continue;
        if (_py < -4 || _py > size.height + 4) continue;
        _moteOut[o++] = _px;
        _moteOut[o++] = _py;
      }
      if (o == 0) continue;
      final tw = 0.55 + 0.45 * math.sin(_t * (0.7 + g * 0.45) + g * 2.0);
      _paint
        ..style = ui.PaintingStyle.stroke
        ..strokeCap = ui.StrokeCap.round
        ..strokeWidth = 1.3 + g * 0.8
        ..color = _col(_sc, glow * tw * 0.75);
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(_moteOut, 0, o),
        _paint,
      );
    }
  }

  void _paintGlitter(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    final vis = _sunUp * _clear * (1 - _l.fog * 0.4);
    final moon = _l.night * 0.3 * _clear;
    final strength = math.max(vis, moon);
    if (strength < 0.04) return;
    final n = _glitterCount(_q);
    // Screen position of the sun's column: glitter gathers beneath it.
    var sunScreenX = size.width * 0.5;
    if (_project(
      cam,
      size,
      cam.ex + _l.sunX * 200,
      cam.ey + _l.sunY * 200,
      cam.ez + _l.sunZ * 200,
    )) {
      sunScreenX = _px;
    }
    final colW = size.width * 0.38;
    var nb = 0, nd = 0;
    final x0 = _wLeft, x1 = _wRight;
    for (var i = 0; i < n; i++) {
      final wx = x0 + _gx[i] * (x1 - x0);
      final wz = -13.5 + _gz[i] * 14.5;
      if (!_project(cam, size, wx, _waterY + 0.02, wz)) continue;
      final dxs = (_px - sunScreenX) / colW;
      final pull = math.exp(-dxs * dxs) * 0.8 + 0.2;
      final s = math.sin(_t * (2.1 + (i % 5) * 0.55) + _gp[i]);
      final a = (s > 0 ? math.pow(s, 5).toDouble() : 0.0) * pull * strength;
      if (a < 0.08) continue;
      // The flat edit view paints the water plane over the banks too, so keep
      // the sparkles tiny there: the build area must stay readable.
      final flat = cam.isOrtho;
      final r =
          (1.5 + 2.4 * a * math.min(2.0, 0.5 + _ps * 0.05)) * (flat ? 0.45 : 1);
      final bright = a > 0.45 && !flat;
      final buf = bright ? _glitBright : _glitDim;
      var o = bright ? nb : nd;
      buf[o++] = _px - r;
      buf[o++] = _py;
      buf[o++] = _px + r;
      buf[o++] = _py;
      buf[o++] = _px;
      buf[o++] = _py - r * 0.55;
      buf[o++] = _px;
      buf[o++] = _py + r * 0.55;
      if (bright) {
        nb = o;
      } else {
        nd = o;
      }
    }
    final c = _l.night > 0.5 ? 0xFFCFE0FF : _sc;
    _paint
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round;
    if (nd > 0) {
      _paint
        ..strokeWidth = 1.0
        ..color = _col(c, 0.55);
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(_glitDim, 0, nd),
        _paint,
      );
    }
    if (nb > 0) {
      _paint
        ..strokeWidth = 1.6
        ..color = _col(0xFFFFFFFF, 0.9);
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(_glitBright, 0, nb),
        _paint,
      );
    }
    // Soft sun patch on the river: a few stacked horizontal ovals.
    if (!_q.isLow && vis > 0.1 && _l.sunY < 0.7) {
      final cx = sunScreenX.clamp(size.width * 0.15, size.width * 0.85);
      if (_project(cam, size, _wLeft + (_wRight - _wLeft) * 0.5, _waterY, -6)) {
        final cy = _py;
        _paint.style = ui.PaintingStyle.fill;
        for (var k = 0; k < 4; k++) {
          _paint.color = _col(
            _sc,
            vis * (0.07 - k * 0.012) * (0.6 + _l.warmth),
          );
          canvas.drawOval(
            ui.Rect.fromCenter(
              center: ui.Offset(
                cx + math.sin(_t * 0.8 + k) * 3,
                cy + k * size.height * 0.018,
              ),
              width: size.width * (0.10 + 0.035 * k),
              height: size.height * 0.012,
            ),
            _paint,
          );
        }
      }
    }
  }

  void _paintMist(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    if (_q.isLow) return;
    final amount = math.max(_l.fog, _l.rain * 0.6);
    if (amount < 0.08) return;
    if (!_project(cam, size, skyX, _waterY + 0.3, -8)) return;
    final n = _q == SceneQuality.high ? 4 : 2;
    final lit = 0xFFD9E3E8;
    _paint.style = ui.PaintingStyle.fill;
    for (var i = 0; i < n; i++) {
      final x =
          ((i * 0.31 + _t * (0.004 + _wind * 0.02) + 1.0) % 1.2 - 0.1) *
          size.width;
      _paint.color = _col(lit, amount * 0.07);
      canvas.drawOval(
        ui.Rect.fromCenter(
          center: ui.Offset(x, _py + i * 6.0),
          width: size.width * 0.55,
          height: size.height * 0.07,
        ),
        _paint,
      );
    }
  }

  void _paintWires(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    final count = _wirePos.length ~/ 6;
    if (count == 0) return;
    final amp = 0.4 + _wind * 3.0 + _l.storm * 1.5;
    _paint
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round
      ..strokeWidth = 1.1
      ..color = _col(0xFF1E1A16, 0.55);
    const seg = 8;
    for (var w = 0; w < count; w++) {
      final b = w * 6;
      final ax = _wirePos[b], ay = _wirePos[b + 1], az = _wirePos[b + 2];
      final bx = _wirePos[b + 3], by = _wirePos[b + 4], bz = _wirePos[b + 5];
      var o = 0;
      var ok = true;
      for (var i = 0; i <= seg && ok; i++) {
        final t = i / seg;
        final sag = math.sin(t * math.pi) * 0.22;
        final vib =
            math.sin(t * math.pi) *
            math.sin(_t * 9.0 + w * 1.3 + t * 5) *
            0.012 *
            amp;
        ok = _project(
          cam,
          size,
          ax + (bx - ax) * t,
          ay + (by - ay) * t - sag + vib,
          az + (bz - az) * t,
        );
        if (!ok) break;
        if (i > 0 && i < seg) {
          _wireOut[o] = _px;
          _wireOut[o + 1] = _py;
          _wireOut[o + 2] = _px;
          _wireOut[o + 3] = _py;
          o += 4;
        } else {
          _wireOut[o] = _px;
          _wireOut[o + 1] = _py;
          o += 2;
        }
      }
      if (ok && o > 2) {
        canvas.drawRawPoints(
          ui.PointMode.lines,
          Float32List.sublistView(_wireOut, 0, o),
          _paint,
        );
      }
    }
  }

  void _paintFlags(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    final count = _flagPos.length ~/ 3;
    if (count == 0) return;
    final strength = 0.35 + _wind * 1.2;
    for (var f = 0; f < count; f++) {
      final x = _flagPos[f * 3],
          y = _flagPos[f * 3 + 1],
          z = _flagPos[f * 3 + 2];
      const seg = 6;
      const len = 1.1, hgt = 0.62;
      _path.reset();
      var started = false;
      for (var i = 0; i <= seg; i++) {
        final t = i / seg;
        final wave = math.sin(windPhase * 3.0 - t * 5.5 + f) * 0.16 * t;
        final fx = x + t * len * (0.55 + 0.45 * math.min(1.0, strength));
        final fy = y - t * 0.12 + wave * strength;
        if (!_project(cam, size, fx, fy, z)) continue;
        if (!started) {
          _path.moveTo(_px, _py);
          started = true;
        } else {
          _path.lineTo(_px, _py);
        }
      }
      for (var i = seg; i >= 0; i--) {
        final t = i / seg;
        final wave = math.sin(windPhase * 3.0 - t * 5.5 + f) * 0.16 * t;
        final fx = x + t * len * (0.55 + 0.45 * math.min(1.0, strength));
        final fy = y - hgt * (1 - t * 0.2) - t * 0.12 + wave * strength;
        if (!_project(cam, size, fx, fy, z)) continue;
        _path.lineTo(_px, _py);
      }
      if (!started) continue;
      _path.close();
      _paint
        ..style = ui.PaintingStyle.fill
        ..color = _col(f.isEven ? 0xFFB5352B : 0xFFD9A441, 0.95);
      canvas.drawPath(_path, _paint);
    }
  }

  void _paintSmoke(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    if (!campfireOn) return;
    final n = _smokeCount(_q);
    final tone = _l.night > 0.5 ? 0xFF59616F : 0xFF8B8378;
    _paint.style = ui.PaintingStyle.fill;
    for (var i = 0; i < n; i++) {
      if (_sa[i] >= _sl[i]) continue;
      final t = _sa[i] / _sl[i];
      if (!_project(cam, size, _sx[i], _sy[i], _sz[i])) continue;
      final r = (0.05 + t * 0.2) * _ps;
      _paint.color = _col(tone, (1 - t) * math.min(1.0, t * 6) * 0.13);
      canvas.drawCircle(ui.Offset(_px, _py), math.max(1.0, r), _paint);
    }
  }

  /// Camp fire flames, drawn in the world: anchored to the 3D campfire mesh
  /// (fireX/Y/Z is the mesh base) and sized from it (flame mesh ~0.4 high).
  /// No logs/icon here, the mesh already has them: only translucent, additive
  /// tongues, a glow around the base, a light pool on the ground and embers.
  void _paintFire(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    if (!campfireOn) return;
    if (!_project(cam, size, fireX, fireY + 0.1, fireZ)) return;
    final cx = _px, cy = _py, s = _ps;
    if (cx < -s * 4 || cx > size.width + s * 4) return;
    if (cy < -s * 4 || cy > size.height + s * 4) return;
    final dark = math.max(_l.night, _l.warmth * 0.55) * _clear;
    final amount = 0.3 + 0.7 * dark; // faint by day, strong at dusk / night
    final flick =
        0.88 +
        0.12 * math.sin(_t * 17.0) * math.sin(_t * 5.3 + 1.0) +
        0.05 * math.sin(_t * 31.0);
    _paint.style = ui.PaintingStyle.fill;
    // Warm light pool on the ground / grass / tents.
    final poolR = s * (1.5 + 0.6 * dark) * flick;
    _paint
      ..blendMode = ui.BlendMode.plus
      ..shader = ui.Gradient.radial(
        ui.Offset(cx, cy + s * 0.05),
        poolR,
        [
          _col(0xFFFF8A2A, 0.30 * amount),
          _col(0xFFFF6A1A, 0.10 * amount),
          _col(0xFFFF6A1A, 0.0),
        ],
        const [0.0, 0.45, 1.0],
      );
    canvas.save();
    canvas.translate(cx, cy + s * 0.05);
    canvas.scale(1.0, 0.55);
    canvas.translate(-cx, -(cy + s * 0.05));
    canvas.drawCircle(ui.Offset(cx, cy + s * 0.05), poolR, _paint);
    canvas.restore();
    // Bright bubble of light around the flame itself.
    final haloR = s * 0.7 * flick;
    _paint.shader = ui.Gradient.radial(ui.Offset(cx, cy - s * 0.18), haloR, [
      _col(0xFFFFB04A, 0.34 * (0.5 + 0.5 * amount)),
      _col(0xFFFF7A22, 0.0),
    ]);
    canvas.drawCircle(ui.Offset(cx, cy - s * 0.18), haloR, _paint);
    _paint.shader = null;
    // Flame tongues: three layers red -> orange -> yellow, wobbling smoothly.
    const cols = [0xFFE8481F, 0xFFFF9A2E, 0xFFFFE27A];
    final tongues = _q.isLow ? 3 : 5;
    for (var layer = 0; layer < 3; layer++) {
      final k = 1.0 - layer * 0.3;
      for (var i = 0; i < tongues; i++) {
        final ph = i * 1.7 + layer * 0.9;
        final lead =
            0.35 + 0.65 * (1 - (i - (tongues - 1) / 2).abs() / tongues * 1.6);
        final hgt =
            s *
            0.52 *
            k *
            lead.clamp(0.3, 1.0) *
            (0.78 +
                0.22 * math.sin(_t * (8 + i * 2.1) + ph) +
                0.1 * math.sin(_t * 19 + ph * 2)) *
            flick;
        final off = (i - (tongues - 1) / 2) * s * 0.05 * k;
        final sway =
            math.sin(_t * (5 + i) + ph) * s * 0.035 +
            (_wind * 0.1 + 0.02) * hgt;
        final w = s * 0.075 * k;
        _path
          ..reset()
          ..moveTo(cx + off - w, cy)
          ..quadraticBezierTo(
            cx + off - w * 1.1 + sway * 0.4,
            cy - hgt * 0.55,
            cx + off + sway,
            cy - hgt,
          )
          ..quadraticBezierTo(
            cx + off + w * 1.1 + sway * 0.4,
            cy - hgt * 0.5,
            cx + off + w,
            cy,
          )
          ..close();
        _paint.color = _col(
          cols[layer],
          (0.5 - layer * 0.08) * (0.7 + 0.3 * amount),
        );
        canvas.drawPath(_path, _paint);
      }
    }
    _paint.blendMode = ui.BlendMode.srcOver;
    // Embers rising.
    final n = _emberCount(_q);
    var o = 0;
    for (var i = 0; i < n; i++) {
      if (_ea[i] >= _el[i]) continue;
      if (!_project(cam, size, _ex[i], _ey[i], _ez[i])) continue;
      _emberOut[o++] = _px;
      _emberOut[o++] = _py;
    }
    if (o > 0) {
      _paint
        ..style = ui.PaintingStyle.stroke
        ..strokeCap = ui.StrokeCap.round
        ..blendMode = ui.BlendMode.plus
        ..strokeWidth = 1.8
        ..color = _col(0xFFFFA23A, 0.5 + dark * 0.4);
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(_emberOut, 0, o),
        _paint,
      );
      _paint.blendMode = ui.BlendMode.srcOver;
    }
  }

  void _paintFlies(ui.Canvas canvas, ui.Size size, Camera3D cam) {
    final dark = _smooth(0.35, 0.9, _l.night) * _clear;
    if (dark < 0.05) return;
    final n = _flyCount(_q);
    final span = math.max(2.0, (_wRight - _wLeft) * 0.2);
    var o = 0;
    var alphaSum = 0.0;
    for (var i = 0; i < n; i++) {
      final p = _fp[i * 3], q = _fp[i * 3 + 1], r = _fp[i * 3 + 2];
      final x = fireX - 3 + math.sin(_t * 0.3 + p) * span + r * 2.5;
      final y = fireY + 0.6 + math.sin(_t * 0.5 + q) * 0.5 + r * 0.9;
      final z = fireZ + math.cos(_t * 0.25 + q) * 4.0;
      if (!_project(cam, size, x, y, z)) continue;
      _flyOut[o++] = _px;
      _flyOut[o++] = _py;
      alphaSum += 1;
    }
    if (o == 0) return;
    final blink = 0.5 + 0.5 * math.sin(_t * 2.4 + alphaSum);
    _paint
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round
      ..strokeWidth = 3.4
      ..color = _col(0xFFD5F27A, dark * 0.18);
    canvas.drawRawPoints(
      ui.PointMode.points,
      Float32List.sublistView(_flyOut, 0, o),
      _paint,
    );
    _paint
      ..strokeWidth = 1.6
      ..color = _col(0xFFEFFF9A, dark * (0.45 + 0.5 * blink));
    canvas.drawRawPoints(
      ui.PointMode.points,
      Float32List.sublistView(_flyOut, 0, o),
      _paint,
    );
  }
}
