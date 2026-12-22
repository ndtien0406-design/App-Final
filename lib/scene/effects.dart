// Quarry scenery animation and bridge simulation effects.
import 'dart:math' as math;
import '../core/models.dart';
import 'directional_shadows.dart';
import 'math3d.dart';
import 'mesh_data.dart';
import 'scene_style.dart';
import 'terrain_gen.dart';
import 'weather.dart';

enum DustKind { debris, splash, dust, mist }

class _Particle {
  double x = 0, y = 0, z = 0;
  double vx = 0, vy = 0, vz = 0;
  double age = 1, life = 0, size = 0.1;
  double spinX = 0, spinZ = 0;
  bool get alive => age < life;
}

class _Ripple {
  double x = 0, y = 0, age = 1;
  bool get visible => age < 0.6;
}

class SceneEffects {
  static const int perKind = 32;
  static const int rippleCount = 4;

  final List<List<_Particle>> _pools = List.generate(
    DustKind.values.length,
    (_) => List.generate(perKind, (_) => _Particle()),
  );
  final List<int> _next = List<int>.filled(DustKind.values.length, 0);
  final List<_Ripple> _ripples = List.generate(rippleCount, (_) => _Ripple());
  int _nextRipple = 0;
  final math.Random _random = math.Random(7);

  SimFrame? _lastFrame;
  double _lastTime = 0.0;
  double? _lastCloudTime;
  double _cloudDrift = 0;
  double _wheelDeg = 0;
  double _tumbleClock = 0;
  double _wind = 0;

  /// Set false when the 2D birds of AmbientLife replace the mesh birds.
  bool drawBirds = true;

  /// False when the sky painter already draws clouds.
  bool drawClouds = true;
  bool _pendingBreak = false;
  double breakX = 0.0;
  double breakY = 0.0;
  double _breakAt = -100.0;

  // Wheel dust bookkeeping (previous vehicle sample).
  double _lastVx = double.nan, _lastVy = 0, _lastVt = 0, _lastDust = -1;

  void puff(double x, double y) =>
      _burst(DustKind.dust, 8, x, y, 0.8, 0.5, 0.35, 0.09);

  void _addRipple(double x, double y) {
    final r = _ripples[_nextRipple++ % rippleCount];
    r.x = x;
    r.y = y;
    r.age = 0.0;
  }

  void consume(SimFrame? frame, SceneGrid grid) {
    if (identical(frame, _lastFrame)) return;
    final previous = _lastFrame;
    _lastFrame = frame;
    if (frame == null || (previous != null && frame.time < previous.time)) {
      _breakAt = -100.0;
      _pendingBreak = false;
      for (final r in _ripples) {
        r.age = 1.0;
      }
      for (final pool in _pools) {
        for (final p in pool) {
          p.life = 0.0;
        }
      }
    }
    if (frame == null) {
      _lastVx = double.nan;
      return;
    }
    for (final e in frame.events) {
      _spawn(e, grid);
    }
    _wheelDust(frame, grid);
  }

  /// Dust kicked up by the wheels while a vehicle drives on the deck.
  void _wheelDust(SimFrame frame, SceneGrid grid) {
    final v = frame.vehicles.isEmpty ? null : frame.vehicles.first;
    if (v == null || !v.active) {
      _lastVx = double.nan;
      return;
    }
    final x = grid.x(v.x), y = grid.y(v.y);
    final dt = frame.time - _lastVt;
    if (!_lastVx.isNaN && dt > 0.0 && dt < 0.5) {
      final vx = (x - _lastVx) / dt;
      final vy = (y - _lastVy) / dt;
      if (vx.abs() > 0.8 &&
          vy.abs() < 2.5 &&
          !v.airborne &&
          frame.time - _lastDust > 0.06) {
        _lastDust = frame.time;
        final dir = vx >= 0 ? 1.0 : -1.0;
        final k = (vx.abs() / 4.0).clamp(0.3, 1.5);
        _burst(
          DustKind.dust,
          2,
          x - dir * 0.75,
          y - 0.3,
          0.25 * k,
          0.35 * k,
          0.55,
          0.11,
        );
      }
    }
    _lastVx = x;
    _lastVy = y;
    _lastVt = frame.time;
  }

  void _spawn(SimEvent e, SceneGrid grid) {
    final x = grid.x(e.x);
    final y = grid.y(e.y);
    final speed = e.intensity.clamp(0.0, 4.0);
    switch (e.type) {
      case SimEventType.beamBreak:
        breakX = x;
        breakY = y;
        _pendingBreak = true;
        // Planks burst into splinters and chips, with a puff of sawdust.
        _burst(DustKind.debris, 18, x, y, 2.2, 2.6, 1.3, 0.22);
        _burst(DustKind.dust, 14, x, y, 1.2, 0.7, 0.4, 0.17);
      case SimEventType.vehicleSplash:
        // Tall crown of droplets, a column of mist and two rings.
        _burst(
          DustKind.splash,
          32,
          x,
          grid.waterY,
          1.9,
          4.4 + speed * 0.5,
          1.3,
          0.2,
        );
        _burst(DustKind.mist, 12, x, grid.waterY + 0.2, 0.8, 1.9, 1.5, 0.34);
        _addRipple(x, grid.waterY + 0.03);
        _addRipple(x + 0.45, grid.waterY + 0.03);
      case SimEventType.debrisSplash:
        _burst(
          DustKind.splash,
          14,
          x,
          grid.waterY,
          1.1,
          2.6 + speed * 0.3,
          0.9,
          0.15,
        );
        _burst(DustKind.mist, 4, x, grid.waterY + 0.1, 0.5, 1.0, 1.0, 0.24);
        _addRipple(x, grid.waterY + 0.03);
      case SimEventType.vehicleImpact:
        _burst(DustKind.dust, 5, x, y, 0.8, 0.5 + speed * 0.2, 0.7, 0.18);
      case SimEventType.vehicleEnterBridge:
        _burst(DustKind.dust, 4, x, y, 0.5, 0.4, 0.6, 0.14);
      case SimEventType.beamStrain:
        _burst(DustKind.dust, 3, x, y, 0.4, 0.2, 0.35, 0.08);
    }
  }

  void _burst(
    DustKind kind,
    int count,
    double x,
    double y,
    double spread,
    double up,
    double life,
    double size,
  ) {
    double r() => _random.nextDouble() * 2.0 - 1.0;
    final pool = _pools[kind.index];
    for (var i = 0; i < count; i++) {
      final p = pool[_next[kind.index]++ % perKind];
      p.x = x + r() * 0.3;
      p.y = y;
      p.z = r() * 0.8;
      p.vx = r() * spread;
      p.vy = up * (0.4 + 0.6 * _random.nextDouble());
      p.vz = r() * spread;
      p.age = 0.0;
      p.life = life * (0.7 + 0.3 * _random.nextDouble());
      p.size = size * (0.5 + _random.nextDouble() * 0.7);
      p.spinX = 260.0 * math.sin(p.size * 90.0);
      p.spinZ = 320.0 * math.cos(p.size * 70.0);
    }
  }

  /// [wind] (0..1) bends dust clouds downwind.
  void update(double time, {double wind = 0}) {
    final dt = (time - _lastTime).clamp(0.0, 0.05);
    _lastTime = time;
    _wind = wind;
    if (_pendingBreak) {
      _breakAt = time;
      _pendingBreak = false;
    }
    for (final r in _ripples) {
      if (r.age < 0.6) r.age += dt;
    }
    for (var kind = 0; kind < _pools.length; kind++) {
      final soft = kind == DustKind.dust.index || kind == DustKind.mist.index;
      final gravity = soft ? 0.3 : 7.0;
      for (final p in _pools[kind]) {
        if (!p.alive) continue;
        p.age += dt;
        if (!p.alive) continue;
        if (soft) {
          // Dust billows up and is carried by the wind.
          p.vx += (_wind * 1.6 - p.vx) * math.min(1.0, dt * 1.4);
          p.vz *= 1.0 - math.min(1.0, dt * 1.2);
        }
        p.vy -= gravity * dt;
        p.x += p.vx * dt;
        p.y += p.vy * dt;
        p.z += p.vz * dt;
      }
    }
  }

  /// True while particles, ripples or a break-camera move are still animating.
  bool busy(double time) {
    if (_pendingBreak || time - _breakAt < 1.0) return true;
    for (final r in _ripples) {
      if (r.visible) return true;
    }
    for (final pool in _pools) {
      for (final p in pool) {
        if (p.alive) return true;
      }
    }
    return false;
  }

  double focus(double time) => (time - _breakAt < 0.8) ? 1.0 : 0.0;

  double shake(double time) {
    final age = time - _breakAt;
    final attack = (age / 0.035).clamp(0.0, 1.0);
    final decay = (1.0 - age / 0.28).clamp(0.0, 1.0);
    return attack * decay * decay * 0.065 * SceneGrid.tile;
  }

  void render(
    SoftwareRenderer3D r,
    Camera3D cam,
    SceneGrid grid,
    double time, {
    required WeatherLight weather,
  }) {
    // Clouds
    final delta = (time - (_lastCloudTime ?? time)).clamp(0.0, 0.1);
    _lastCloudTime = time;
    _cloudDrift += delta * weather.wind * 0.75;
    _wheelDeg = (_wheelDeg + delta * (22.0 + weather.wind * 190.0)) % 360.0;
    _tumbleClock += delta * (0.55 + weather.wind * 2.6);
    var top = grid.y(grid.level.anchors.first.y);
    for (final a in grid.level.anchors) {
      final wy = grid.y(a.y);
      if (wy > top) top = wy;
    }
    final clouds = [
      (-7.5, top + 2.8, 4.2),
      (1.5, top + 4.3, 3.2),
      (9.0, top + 2.4, 5.0),
      (-21.0, top + 5.2, 6.0),
      (23.0, top + 3.8, 4.6),
      (-38.0, top + 6.5, 7.5),
    ];
    for (var i = 0; i < (drawClouds ? clouds.length : 0); i++) {
      final (cx0, cy, width) = clouds[i];
      final speed = 0.16 + 0.05 * (i % 2);
      final x = (cx0 + 70.0 + time * speed + _cloudDrift) % 140.0 - 70.0;
      r.submitMesh(
        cam,
        kCloudMeshes[i % 3],
        SceneStyle.blendArgb(SceneStyle.cloud, 0xFF84939D, weather.rain),
        px: x,
        py: cy,
        pz: -24.0 - (i % 3) * 5.0,
        sx: width * (1 + weather.rain * 0.85),
        sy: width * 0.75,
        sz: width * 0.8,
      );
    }

    // Windmill wheel
    final hub = windmillHub(grid);
    final wheelRotZ =
        (grid.level.id * 11.0 + _wheelDeg + math.sin(time * 0.8) * 4.0) % 360.0;
    r.shadowCaster = ShadowCaster.scenery;
    r.submitMesh(
      cam,
      kWindmillWheelMesh,
      SceneStyle.steel,
      px: hub.x,
      py: hub.y,
      pz: hub.z,
      ryDeg: -14.0,
      rzDeg: wheelRotZ,
      twoSidedCullOff: true,
      metallic: 0.4,
    );
    r.shadowCaster = ShadowCaster.none;

    // Circling birds
    for (var i = 0; i < (drawBirds ? 3 : 0); i++) {
      final bx = -5.0 + i * 5.5;
      final by = top + 3.6 + i * 0.9;
      final bz = -17.0 - i * 3.0;
      final rad = 2.4 + i;
      final spd = 0.32 + 0.07 * i;
      final ph = i * 2.1;
      final a = ph + time * spd;
      final flapping = math.sin(time * 0.6 + ph) > 0.0;
      final wingY = flapping
          ? 0.2 + 1.4 * (math.sin(time * 9.0 + ph)).abs()
          : 0.7;
      r.submitMesh(
        cam,
        kBirdMesh,
        SceneStyle.bird,
        px: bx + math.cos(a) * rad,
        py: by + 0.5 * math.sin(a * 2.3),
        pz: bz + math.sin(a) * rad * 0.45,
        ryDeg: -a * 57.29578,
        rzDeg: math.sin(a) * 12.0,
        sy: wingY,
        twoSidedCullOff: true,
      );
    }

    // Tumbleweed (non-alpine)
    if (grid.level.biome != 'alpine') {
      final ph = grid.level.id * 3.7;
      final run = (_tumbleClock + ph) % 26.0;
      if (run < 15.0) {
        final dist = run * 0.95;
        final x = grid.left - 2.4 - dist;
        final z = -3.8 + 0.6 * math.sin(dist * 0.4);
        final hop =
            (math.sin(dist * 2.1)).abs() *
            0.22 *
            (0.6 + 0.4 * math.sin(dist * 0.7));
        final y = grid.bankHeight(-1, x, z) + 0.27 + hop;
        r.submitMesh(
          cam,
          kTumbleweedMesh,
          SceneStyle.tumble,
          px: x,
          py: y,
          pz: z,
          rxDeg: dist * 40.0,
          rzDeg: dist * 215.0,
        );
      }
    }

    // Water ripples
    for (final rip in _ripples) {
      if (!rip.visible) continue;
      final rem = 1.0 - rip.age / 0.6;
      final radius = (0.2 + 1.4 * (1.0 - rem * rem)) * SceneGrid.tile;
      r.submitMesh(
        cam,
        kRingMesh,
        SceneStyle.foam,
        px: rip.x,
        py: rip.y,
        sx: radius,
        sz: radius,
        unlit: true,
      );
    }

    // Active particles
    final sun = weather.sun;
    final sunTint =
        (((sun.$1 * 255).round().clamp(0, 255)) << 16) |
        (((sun.$2 * 255).round().clamp(0, 255)) << 8) |
        ((sun.$3 * 255).round().clamp(0, 255));
    final wet = weather.rain.clamp(0.0, 1.0);
    // Dust takes the colour of the sand, a touch darker and damp in rain.
    final dustRgb = SceneStyle.blendArgb(
      SceneStyle.blendArgb(SceneStyle.sand, 0xFF6E5136, 0.3 + wet * 0.35),
      0xFF000000 | sunTint,
      0.12,
    );
    // Splash drops catch the sun: warmer and brighter, unlit.
    final splashRgb = SceneStyle.blendArgb(
      0xFFF4F1E2,
      0xFF000000 | sunTint,
      0.35,
    );
    for (var kind = 0; kind < _pools.length; kind++) {
      for (final p in _pools[kind]) {
        if (!p.alive) continue;
        final fade = 1.0 - p.age / p.life;
        final isMist = kind == DustKind.mist.index;
        final isDust = kind == DustKind.dust.index || isMist;
        final isSplash = kind == DustKind.splash.index;
        final s =
            p.size *
            (isDust
                ? (0.6 + p.age * 1.1) * math.min(1.0, fade * 2.0)
                : math.min(1.0, fade * 3.0));
        if (s < 0.005) continue;
        final int col;
        if (isMist) {
          col =
              (((fade * 0.55).clamp(0.0, 1.0) * 255).round() << 24) |
              (SceneStyle.blendArgb(0xFFEAF2F2, 0xFF000000 | sunTint, 0.3) &
                  0xFFFFFF);
        } else if (isDust) {
          col =
              (((fade * 0.9).clamp(0.0, 1.0) * 255).round() << 24) |
              (dustRgb & 0xFFFFFF);
        } else if (isSplash) {
          // Brightest at the top of the arc where drops glint.
          final glint = (1.0 - (p.vy.abs() / 3.0)).clamp(0.0, 1.0);
          final base = SceneStyle.blendArgb(
            SceneStyle.foam,
            splashRgb,
            0.55 + glint * 0.45,
          );
          col = (((0.5 + fade * 0.5) * 255).round() << 24) | (base & 0xFFFFFF);
        } else {
          col = SceneStyle.wood;
        }
        r.submitMesh(
          cam,
          MeshData.unitCube,
          col,
          px: p.x,
          py: p.y,
          pz: p.z,
          rxDeg: p.age * p.spinX,
          rzDeg: p.age * p.spinZ,
          sx: kind == DustKind.debris.index ? s * 1.8 : s,
          sy: kind == DustKind.debris.index ? s * 0.5 : s,
          sz: kind == DustKind.debris.index ? s * 0.6 : s,
          unlit: isSplash,
        );
      }
    }
  }
}
