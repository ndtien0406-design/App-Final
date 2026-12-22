// Vehicle drawing, suspension, lights and emitter points (docs/vehicles.md).
import 'dart:math' as math;
import 'dart:typed_data';

import '../core/models.dart';
import 'directional_shadows.dart';
import 'math3d.dart';
import 'mesh_data.dart';
import 'quality.dart';
import 'scene_style.dart';
import 'vehicle_models.dart';

/// Distance between the road and the wheel bottoms (matches the old GLB fit).
const double kVehicleLift = 0.016;

/// Default paint when no [VehicleSpec] colour is known.
int defaultVehiclePaint(VehicleModelKind kind) => switch (kind) {
  VehicleModelKind.roadster => 0xFFC8472E,
  VehicleModelKind.pickup => 0xFFB98A3A,
  VehicleModelKind.wagonTruck => 0xFF8B5A2B,
  VehicleModelKind.hauler => 0xFF3F7A5C,
  VehicleModelKind.tntTruck => 0xFF8A3A2C,
  VehicleModelKind.medicineTruck => 0xFF4A90B0,
  VehicleModelKind.fireEngine => 0xFFB83228,
  VehicleModelKind.locomotive => 0xFF2F3944,
};

/// Dulls a spec colour the way sun and dust age Western paint.
int agedVehiclePaint(int argb) =>
    SceneStyle.blendArgb(0xFF000000 | (argb & 0xFFFFFF), 0xFF85735E, 0.24);

/// Maps the highest member stress ratio under the vehicle (0 = unloaded,
/// 0.8 = warning, 1.0 = about to snap) to the 0..1 `strain` drawVehicle
/// expects: nothing below 75%, full tremor at 115%.
double vehicleStrain(double stressRatio) =>
    ((stressRatio - 0.75) / 0.4).clamp(0.0, 1.0);

// ---------------------------------------------------------------------------
// Emitter points
// ---------------------------------------------------------------------------

/// One world-space emission point of the vehicle for the particle system
/// ([kind]) or a light.
class VehicleEmitter {
  VehicleEmitterKind kind = VehicleEmitterKind.dust;

  /// World position.
  double x = 0, y = 0, z = 0;

  /// Unit emission direction in the world x/y plane.
  double dirX = 0, dirY = 1;

  /// Particle radius at birth (world units), or lamp radius.
  double size = 0.1;

  /// Particles per second (0 for lights).
  double rate = 0;

  /// 0..1: smoke/steam density, dust amount, or lamp brightness.
  double strength = 0;
}

/// A reusable, allocation-free list of [VehicleEmitter]s.
class VehicleEmitters {
  static final VehicleEmitters _shared = VehicleEmitters();
  static const int capacity = 20;
  final List<VehicleEmitter> items = List<VehicleEmitter>.generate(
    capacity,
    (_) => VehicleEmitter(),
  );
  int count = 0;

  /// Vehicle velocity in world units per second (x, y).
  double velX = 0, velY = 0;

  VehicleEmitter get next {
    final e = items[math.min(count, capacity - 1)];
    if (count < capacity) count++;
    return e;
  }
}

/// Fills [into] (or a shared set) with the emission points of [look] at the
/// pose `(wx, wy)` rotated by [slopeRad], going [speed] world units per
/// second (>= 0, along +x). [spin] is the simulated rear-wheel angle in
/// radians (used to time locomotive chuffs). [night] 0..1 brightens lights,
/// [strain] 0..1 thickens smoke and adds creak dust.
///
/// Pure: it does not advance any state, so scenery code can call it before or
/// after drawing without double counting. The positions follow the chassis
/// (not the sprung body), within a couple of centimetres of the drawn parts.
VehicleEmitters vehicleEmitters(
  VehicleLook look,
  double wx,
  double wy,
  double slopeRad, {
  double speed = 0.0,
  double night = 0.0,
  double strain = 0.0,
  VehicleEmitters? into,
  bool detail = true,
}) {
  final out = into ?? VehicleEmitters._shared;
  out.count = 0;
  final model = vehicleModel(look.kind, detail: detail);
  final cs = math.cos(slopeRad), ss = math.sin(slopeRad);
  final ox = wx - ss * kVehicleLift;
  final oy = wy + cs * kVehicleLift;
  out.velX = cs * speed;
  out.velY = ss * speed;
  final revPerSec = speed / (kTau * model.simWheelRadius);
  for (final def in model.emitters) {
    final e = out.next;
    e.kind = def.kind;
    e.x = ox + cs * def.x - ss * def.y;
    e.y = oy + ss * def.x + cs * def.y;
    e.z = def.z;
    e.dirX = cs * def.dirX - ss * def.dirY;
    e.dirY = ss * def.dirX + cs * def.dirY;
    e.size = def.size;
    switch (def.kind) {
      case VehicleEmitterKind.smoke:
        // Four chuffs per driver revolution plus a lazy idle drift.
        e.rate = 1.2 + 4.0 * revPerSec;
        e.strength = (0.35 + speed / 3.0 + strain * 0.5).clamp(0.0, 1.0);
      case VehicleEmitterKind.steam:
        final launch = (1.0 - speed / 1.6).clamp(0.0, 1.0);
        e.rate = look.kind == VehicleModelKind.locomotive
            ? 2.0 + 6.0 * launch + 6.0 * strain
            : 1.5 + 3.0 * strain;
        e.strength = (0.25 + 0.6 * launch + 0.4 * strain).clamp(0.0, 1.0);
      case VehicleEmitterKind.exhaust:
        e.rate = 2.5 + speed * 1.5 + strain * 3.0;
        e.strength = (0.2 + speed * 0.15 + strain * 0.4).clamp(0.0, 1.0);
      case VehicleEmitterKind.dust:
        e.rate = speed > 0.3 ? speed * 3.0 + strain * 4.0 : 0.0;
        e.strength = (speed / 3.0 + strain * 0.5).clamp(0.0, 1.0);
      case VehicleEmitterKind.headlight:
      case VehicleEmitterKind.taillight:
      case VehicleEmitterKind.beacon:
        e.rate = 0;
        e.strength = night.clamp(0.0, 1.0);
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Rig: suspension + particles
// ---------------------------------------------------------------------------

/// Per-vehicle animation state: body suspension, speed estimate and a small
/// pool of smoke / steam / dust puffs. One shared instance serves the single
/// vehicle of a level; pass your own for several.
class VehicleRig {
  VehicleRig();
  static final VehicleRig shared = VehicleRig();
  static final Stopwatch _clockWatch = Stopwatch()..start();

  /// Draw the built-in puffs. Turn off if the scene's own particle system
  /// consumes [emitters] instead.
  bool ownParticles = true;

  /// The emission points of the last [drawVehicle] call.
  final VehicleEmitters emitters = VehicleEmitters();

  double _clock = double.nan;
  double _spin = 0.0;
  double _slope = 0.0;

  /// Smoothed ground speed in world units per second.
  double speed = 0.0;
  double _lastSpeed = 0.0;
  double accel = 0.0;

  /// Distance travelled, for the road-roughness noise.
  double distance = 0.0;

  /// Body pitch relative to the chassis (rad) and its velocity.
  double pitch = 0.0, _pitchVel = 0.0;

  /// Body bounce (world units) and its velocity.
  double bounce = 0.0, _bounceVel = 0.0;
  double _shakeY = 0.0, _shakeRot = 0.0;

  /// Current overload tremor of the body (world units / radians).
  double get shakeY => _shakeY;
  double get shakeRot => _shakeRot;
  double _creak = 0.0;
  int _chuff = 0;
  double _idleAcc = 0.0;
  double _steamAcc = 0.0;
  double _dustAcc = 0.0;
  double _exhaustAcc = 0.0;
  double _creakAcc = 0.0;

  static const int _maxPuffs = 28;
  final Float64List _px = Float64List(_maxPuffs);
  final Float64List _py = Float64List(_maxPuffs);
  final Float64List _pz = Float64List(_maxPuffs);
  final Float64List _pvx = Float64List(_maxPuffs);
  final Float64List _pvy = Float64List(_maxPuffs);
  final Float64List _page = Float64List(_maxPuffs);
  final Float64List _plife = Float64List(_maxPuffs);
  final Float64List _psize = Float64List(_maxPuffs);
  final Float64List _pgrow = Float64List(_maxPuffs);
  final Float64List _palpha = Float64List(_maxPuffs);
  final Float64List _pphase = Float64List(_maxPuffs);
  int _spawnCount = 0;
  final Int8List _pkind = Int8List(_maxPuffs);
  int _puffCap = 14;

  /// Number of puffs currently alive (for tests).
  int get livePuffs {
    var n = 0;
    for (var i = 0; i < _puffCap; i++) {
      if (_page[i] < _plife[i]) n++;
    }
    return n;
  }

  /// Forget the motion history (call after a level restart or a long pause).
  void reset() {
    _clock = double.nan;
    speed = 0;
    _lastSpeed = 0;
    accel = 0;
    pitch = 0;
    _pitchVel = 0;
    bounce = 0;
    _bounceVel = 0;
    _shakeY = 0;
    _shakeRot = 0;
    for (var i = 0; i < _maxPuffs; i++) {
      _page[i] = 1;
      _plife[i] = 0;
    }
  }

  void _spawn(
    int kind,
    double x,
    double y,
    double z,
    double vx,
    double vy,
    double life,
    double size,
    double grow,
    double alpha,
  ) {
    var slot = -1;
    var oldest = 0.0;
    for (var i = 0; i < _puffCap; i++) {
      if (_page[i] >= _plife[i]) {
        slot = i;
        break;
      }
      final f = _page[i] / _plife[i];
      if (f > oldest) {
        oldest = f;
        slot = i;
      }
    }
    if (slot < 0) return;
    final n = terrainNoise(slot * 1.7 + 0.3, (_spawnCount++) * 0.377);
    _pphase[slot] = n * 360.0;
    final jitter = (n - 0.5) * 0.06;
    final vary = 0.85 + 0.3 * terrainNoise(n * 9.1, slot * 0.7);
    size *= vary;
    _px[slot] = x + jitter;
    _py[slot] = y;
    _pz[slot] = z + jitter * 0.6;
    _pvx[slot] = vx;
    _pvy[slot] = vy;
    _page[slot] = 0;
    _plife[slot] = life;
    _psize[slot] = size;
    _pgrow[slot] = grow;
    _palpha[slot] = alpha;
    _pkind[slot] = kind;
  }

  /// Advances suspension and puffs by [dt] seconds. Called by [drawVehicle].
  void update({
    required double clock,
    required double spin,
    required double slope,
    required VehicleModel model,
    required VehicleLook look,
    required double wx,
    required double wy,
    required double strain,
    required bool airborne,
    required double wind,
    required SceneQuality quality,
    required bool detail,
    required double night,
  }) {
    var dt = clock - _clock;
    final first = _clock.isNaN;
    _clock = clock;
    if (first || dt <= 0 || dt > 0.6) {
      // First frame, paused clock or a jump: keep what we have.
      _spin = spin;
      _slope = slope;
      if (first) {
        for (var i = 0; i < _maxPuffs; i++) {
          _plife[i] = 0;
        }
      }
      _fillEmitters(look, wx, wy, slope, detail, night, strain);
      return;
    }
    dt = math.min(dt, 0.25);

    var dSpin = spin - _spin;
    // Replay jumps or restarts: ignore absurd rotation.
    if (dSpin.abs() > 40 * dt + 1.0) dSpin = 0;
    _spin = spin;
    final rawSpeed = dSpin / dt * model.simWheelRadius;
    final k = 1.0 - math.exp(-dt * 8.0);
    speed += (rawSpeed.clamp(-1.0, 8.0) - speed) * k;
    if (speed < 0.02 && rawSpeed.abs() < 0.02) speed = 0;
    accel += ((speed - _lastSpeed) / dt - accel) * (1.0 - math.exp(-dt * 6.0));
    _lastSpeed = speed;
    distance += speed * dt;

    final slopeRate = ((slope - _slope) / dt).clamp(-3.0, 3.0);
    _slope = slope;

    // --- suspension: damped springs driven by pitch changes, accelerations,
    // road roughness and overload.
    final s = strain.clamp(0.0, 1.0);
    final rough = speed > 0.05
        ? (math.sin(distance * 9.7) + 0.6 * math.sin(distance * 23.1 + 1.3)) *
              math.min(speed, 3.0) *
              0.0021
        : 0.0;
    final steps = math.max(1, (dt / 0.016).ceil());
    final h = dt / steps;
    final lift = airborne ? 0.0 : 1.0;
    final pitchTarget =
        (-slopeRate * 0.045 - accel * 0.012 + s * 0.012).clamp(-0.12, 0.12) *
        lift;
    final bounceTarget = (-0.012 - s * 0.03 + rough) * lift;
    for (var i = 0; i < steps; i++) {
      _pitchVel +=
          (170.0 * (pitchTarget - pitch) - 2 * 0.32 * 13.0 * _pitchVel) * h;
      pitch += _pitchVel * h;
      _bounceVel +=
          (320.0 * (bounceTarget - bounce) - 2 * 0.28 * 18.0 * _bounceVel) * h;
      bounce += _bounceVel * h;
    }
    pitch = pitch.clamp(-0.14, 0.14);
    bounce = bounce.clamp(-0.09, 0.09);

    // Overload tremor: a fast shiver and a slow creaking sway.
    final s2 = s * s;
    _shakeY = math.sin(clock * 58.0) * 0.0045 * s2;
    _shakeRot =
        (math.sin(clock * 47.0) * 0.010 + math.sin(clock * 6.3) * 0.012) * s2;
    _creak = s2;

    _fillEmitters(look, wx, wy, slope, detail, night, strain);
    _puffs(dt, look, model, wind, quality, s, airborne);
  }

  void _fillEmitters(
    VehicleLook look,
    double wx,
    double wy,
    double slope,
    bool detail,
    double night,
    double strain,
  ) {
    vehicleEmitters(
      look,
      wx,
      wy,
      slope,
      speed: speed,
      night: night,
      strain: strain,
      into: emitters,
      detail: detail,
    );
  }

  void _puffs(
    double dt,
    VehicleLook look,
    VehicleModel model,
    double wind,
    SceneQuality quality,
    double strain,
    bool airborne,
  ) {
    _puffCap = switch (quality) {
      SceneQuality.veryLow => 3,
      SceneQuality.low => 8,
      SceneQuality.medium => 16,
      SceneQuality.high => _maxPuffs,
    };
    // Age and move.
    for (var i = 0; i < _maxPuffs; i++) {
      if (_page[i] >= _plife[i]) continue;
      _page[i] += dt;
      final f = _page[i] / _plife[i];
      final kind = _pkind[i];
      // Smoke and steam rise, dust settles; all drift with the wind.
      _pvx[i] += (wind - _pvx[i]) * math.min(1.0, dt * 1.6);
      if (kind == 3) {
        _pvy[i] += (0.0 - _pvy[i]) * math.min(1.0, dt * 3.0);
      } else {
        _pvy[i] += (0.5 - _pvy[i]) * math.min(1.0, dt * 0.6);
      }
      _px[i] += _pvx[i] * dt;
      _py[i] += _pvy[i] * dt;
      if (f >= 1.0) _plife[i] = 0;
    }
    if (!ownParticles || _puffCap == 0) return;
    final loco = look.kind == VehicleModelKind.locomotive;
    final moving = speed > 0.25;
    final vx = emitters.velX;
    final revs = _spin / (math.pi / 2);
    final chuff = revs.floor();
    final e = emitters;
    if (loco) {
      var fired = 0;
      if (moving && chuff > _chuff && chuff - _chuff <= 3) {
        fired = chuff - _chuff;
      }
      _chuff = chuff;
      for (var i = 0; i < e.count; i++) {
        final em = e.items[i];
        if (em.kind == VehicleEmitterKind.smoke) {
          var n = fired;
          if (!moving) {
            _idleAcc += dt * em.rate * 0.6;
            while (_idleAcc >= 1.0) {
              _idleAcc -= 1.0;
              n++;
            }
          }
          for (var j = 0; j < n; j++) {
            final burst = 0.7 + 0.6 * em.strength;
            _spawn(
              0,
              em.x,
              em.y,
              em.z,
              vx * 0.25 + em.dirX * 0.2 + wind * 0.3,
              0.85 + 0.5 * burst + em.dirY * 0.2,
              1.5 + 0.7 * em.strength + 0.5 * strain,
              em.size * (0.8 + 0.3 * burst),
              2.1 + 0.5 * strain,
              0.8,
            );
          }
        } else if (em.kind == VehicleEmitterKind.steam &&
            em.z.abs() > 0.2 &&
            (speed < 1.6 || strain > 0.4)) {
          // Cylinder cocks blow on every chuff during starts and overload.
          if (fired > 0 || (!moving && em.rate > 0)) {
            _steamAcc += dt * em.rate * 0.5;
            if (fired > 0) _steamAcc += fired * 0.5;
            while (_steamAcc >= 1.0) {
              _steamAcc -= 1.0;
              _spawn(
                1,
                em.x,
                em.y,
                em.z,
                vx * 0.2 + em.dirX * 0.3,
                0.15,
                0.7,
                em.size,
                1.8,
                0.65,
              );
            }
          }
        }
      }
    }
    // Pumper stack (fire engine) puffs steam.
    if (look.kind == VehicleModelKind.fireEngine) {
      for (var i = 0; i < e.count; i++) {
        final em = e.items[i];
        if (em.kind != VehicleEmitterKind.steam) continue;
        _steamAcc += dt * (em.rate * 2.5 + 2.0);
        while (_steamAcc >= 1.0) {
          _steamAcc -= 1.0;
          _spawn(
            1,
            em.x,
            em.y,
            em.z,
            vx * 0.2,
            0.9,
            0.9,
            em.size * 0.7,
            2.4,
            0.5,
          );
        }
      }
    }
    // Dust from the driving wheels and creak puffs when overloaded.
    if (!airborne && !quality.isLow && moving) {
      for (var i = 0; i < e.count; i++) {
        final em = e.items[i];
        if (em.kind != VehicleEmitterKind.dust || em.rate <= 0) continue;
        _dustAcc += dt * em.rate * 0.5;
        while (_dustAcc >= 1.0) {
          _dustAcc -= 1.0;
          _spawn(
            3,
            em.x,
            em.y,
            em.z,
            vx * 0.15 - 0.2,
            0.25,
            0.55 + 0.3 * em.strength,
            0.05 + 0.07 * em.strength,
            3.0,
            0.38,
          );
        }
      }
    }
    if (_creak > 0.35 && !airborne && !quality.isLow) {
      _creakAcc += dt * 5.0 * _creak;
      if (_creakAcc >= 1.0) {
        _creakAcc = 0;
        for (var i = 0; i < e.count; i++) {
          final em = e.items[i];
          if (em.kind == VehicleEmitterKind.dust) {
            _spawn(3, em.x, em.y + 0.05, em.z, 0.0, 0.2, 0.7, 0.06, 2.4, 0.4);
            break;
          }
        }
      }
    }
    // Thin exhaust of the motor vehicles (best quality only).
    if (!loco && quality == SceneQuality.high) {
      for (var i = 0; i < e.count; i++) {
        final em = e.items[i];
        if (em.kind != VehicleEmitterKind.exhaust) continue;
        _exhaustAcc += dt * em.rate * 0.4;
        while (_exhaustAcc >= 1.0) {
          _exhaustAcc -= 1.0;
          _spawn(
            2,
            em.x,
            em.y,
            em.z,
            vx * 0.2 + em.dirX * 0.3,
            em.dirY * 0.3 + 0.1,
            0.8,
            em.size,
            2.4,
            0.3,
          );
        }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Drawing
// ---------------------------------------------------------------------------

final MeshData _puffMesh = MeshData()
  ..blob(Vec3.zero, 1, 1, 1, 0.0, detail: 0, rough: 0.0)
  ..pack();

final MeshData _shadowQuad = MeshData()
  ..box(-0.5, 0.5, -0.004, 0.004, -0.5, 0.5, 0xFF000000)
  ..pack();

final Map<VehicleModel, MeshData> _beams = {};

/// Translucent light cones (vertical sheet + pool on the road) of a model.
MeshData _beamOf(VehicleModel m) => _beams.putIfAbsent(m, () {
  final mesh = MeshData();
  for (final lamp in m.headLamps) {
    final x0 = lamp.x + 0.02;
    final len = m.beamLength;
    final z = lamp.z;
    // Side sheet.
    final a = Vec3(x0, lamp.y, z);
    final b = Vec3(x0 + len, lamp.y - 0.04, z);
    final c = Vec3(x0 + len * 0.9, 0.02, z);
    mesh.tri(a, b, c, const Vec3(0, 0, 1), 0xFFFFFFFF);
    mesh.tri(a, b, c, const Vec3(0, 0, -1), 0xFFFFFFFF);
    // Light pool on the road.
    const w0 = 0.1, w1 = 0.36;
    final p0 = Vec3(x0 + 0.15, 0.012, z * 0.6 - w0);
    final p1 = Vec3(x0 + 0.15, 0.012, z * 0.6 + w0);
    final p2 = Vec3(x0 + len * 0.9, 0.012, z * 0.6 + w1);
    final p3 = Vec3(x0 + len * 0.9, 0.012, z * 0.6 - w1);
    mesh.tri(p0, p1, p2, const Vec3(0, 1, 0), 0xFFFFFFFF);
    mesh.tri(p0, p2, p3, const Vec3(0, 1, 0), 0xFFFFFFFF);
  }
  mesh.pack();
  return mesh;
});

double _deg(double rad) => rad * 180.0 / math.pi;

int _argb(int alpha, int rgb) => (alpha.clamp(0, 255) << 24) | (rgb & 0xFFFFFF);

/// Draws [look] at the road pose (wx, wy) (the old `renderMotorVehicle`
/// contract) with wheel angle [spinRad] (simulated rear wheel), tilted by
/// [slopeRad].
///
/// Optional inputs: [night] (0..1) lights lamps and beams; [clock] (seconds,
/// monotonic) drives suspension, smoke and blinking (a wall clock is used
/// when null); [strain] (0..1) shakes, sags and creaks the body (visual
/// only); [paint] overrides the body colour; [beams] adds translucent 3D light
/// cones (off by default: the scene's screen-space headlight is nicer).
void drawVehicle(
  SoftwareRenderer3D r,
  Camera3D cam,
  VehicleLook look,
  double wx,
  double wy,
  double slopeRad,
  double spinRad, {
  int? paint,
  double night = 0.0,
  double? clock,
  double strain = 0.0,
  double wind = 0.3,
  bool airborne = false,
  bool beams = false,
  SceneQuality? quality,
  VehicleRig? rig,
}) {
  final q = quality ?? SceneQualitySettings.current.value;
  final detail = !q.isLow;
  final model = vehicleModel(look.kind, detail: detail);
  final vr = rig ?? VehicleRig.shared;
  final t = clock ?? VehicleRig._clockWatch.elapsedMicroseconds / 1e6;
  vr.update(
    clock: t,
    spin: spinRad,
    slope: slopeRad,
    model: model,
    look: look,
    wx: wx,
    wy: wy,
    strain: strain,
    airborne: airborne,
    wind: wind,
    quality: q,
    detail: detail,
    night: night,
  );

  final cs = math.cos(slopeRad), ss = math.sin(slopeRad);
  final ox = wx - ss * kVehicleLift;
  final oy = wy + cs * kVehicleLift;
  final paintColor = agedVehiclePaint(paint ?? defaultVehiclePaint(look.kind));
  final segCount = look.kind == VehicleModelKind.locomotive
      ? switch (q) {
          SceneQuality.veryLow => 1,
          SceneQuality.low => 2,
          SceneQuality.medium => 3,
          SceneQuality.high => 4,
        }
      : 1;
  final nightK = night.clamp(0.0, 1.0);
  final lampsOn = nightK > 0.25;

  final savedCaster = r.shadowCaster;
  r.shadowCaster = ShadowCaster.moving;

  // Sprung body transform.
  final phi = vr.pitch + vr._shakeRot;
  final cp = math.cos(phi), sp = math.sin(phi);
  final tx = model.pivotX - (cp * model.pivotX - sp * model.pivotY);
  final ty =
      model.pivotY +
      vr.bounce +
      vr._shakeY -
      (sp * model.pivotX + cp * model.pivotY);
  final bx = ox + cs * tx - ss * ty;
  final by = oy + ss * tx + cs * ty;
  final bodyRot = _deg(slopeRad + phi);
  final chassisRot = _deg(slopeRad);

  final lampDay = SceneStyle.blendArgb(
    VehiclePalette.headDay,
    VehiclePalette.headLit,
    nightK,
  );
  final tailCol = SceneStyle.blendArgb(
    VehiclePalette.tailDay,
    VehiclePalette.tailLit,
    nightK,
  );
  final blink = ((t * 2.2) % 1.0) < 0.5;

  for (var si = 0; si < segCount && si < model.segments.length; si++) {
    final seg = model.segments[si];
    // Painted shell.
    if (seg.paint.triCount > 0) {
      r.submitMesh(
        cam,
        seg.paint,
        paintColor,
        px: bx,
        py: by,
        rzDeg: bodyRot,
        metallic: 0.18,
      );
    }
    if (seg.body.triCount > 0) {
      r.submitMesh(
        cam,
        seg.body,
        0xFFFFFFFF,
        px: bx,
        py: by,
        rzDeg: bodyRot,
        useMeshColors: true,
        metallic: 0.12,
      );
    }
    if (seg.decal.triCount > 0) {
      r.submitMesh(
        cam,
        seg.decal,
        0xFFFFFFFF,
        px: bx,
        py: by,
        rzDeg: bodyRot,
        useMeshColors: true,
        depthBias: -0.12,
      );
    }
    if (seg.chassis.triCount > 0) {
      r.submitMesh(
        cam,
        seg.chassis,
        0xFFFFFFFF,
        px: ox,
        py: oy,
        rzDeg: chassisRot,
        useMeshColors: true,
        metallic: 0.2,
      );
    }
    // Wheels.
    for (final w in seg.wheels) {
      final cx = ox + cs * w.x - ss * w.r;
      final cy = oy + ss * w.x + cs * w.r;
      final rot = _deg(slopeRad - spinRad * w.spinRatio);
      r.submitMesh(
        cam,
        w.mesh,
        0xFFFFFFFF,
        px: cx,
        py: cy,
        pz: w.z,
        rzDeg: rot,
        useMeshColors: true,
        metallic: 0.15,
      );
      r.submitMesh(
        cam,
        w.mesh,
        0xFFFFFFFF,
        px: cx,
        py: cy,
        pz: -w.z,
        rzDeg: rot,
        useMeshColors: true,
        metallic: 0.15,
      );
    }
    // Lenses glow (drawn unlit) after dark.
    final head = seg.headLens;
    if (head != null) {
      r.submitMesh(
        cam,
        head,
        lampDay,
        px: bx,
        py: by,
        rzDeg: bodyRot,
        unlit: lampsOn,
        metallic: 0.4,
      );
    }
    final tail = seg.tailLens;
    if (tail != null) {
      r.submitMesh(
        cam,
        tail,
        tailCol,
        px: bx,
        py: by,
        rzDeg: bodyRot,
        unlit: lampsOn,
      );
    }
    final beacon = seg.beacon;
    if (beacon != null) {
      final fire = look.kind == VehicleModelKind.fireEngine;
      final lit = fire ? blink : nightK > 0.1;
      final onColor = fire
          ? VehiclePalette.beaconLit
          : VehiclePalette.lanternLit;
      final offColor = fire
          ? VehiclePalette.beaconDay
          : VehiclePalette.lanternDay;
      r.submitMesh(
        cam,
        beacon,
        lit ? onColor : offColor,
        px: bx,
        py: by,
        rzDeg: bodyRot,
        unlit: lit,
      );
    }
  }

  // Steam locomotive: crank, coupling and main rods follow the wheel angle.
  final link = model.linkage;
  if (link != null) {
    _drawRods(r, cam, link, ox, oy, cs, ss, slopeRad, spinRad, detail);
  }

  // Light beams, contact shadow and puffs: translucent, never cast shadows.
  r.shadowCaster = ShadowCaster.none;
  if (beams && lampsOn && nightK > 0.25) {
    final a = (nightK * 0x1E).round();
    r.submitMesh(
      cam,
      _beamOf(model),
      _argb(a, 0xFFE9A8),
      px: ox,
      py: oy,
      rzDeg: chassisRot,
      unlit: true,
      depthBias: -0.3,
    );
  }
  if (!q.shadows) {
    final len = model.rearOverhang + model.frontOverhang;
    final segLen = look.kind == VehicleModelKind.locomotive
        ? model.rearOverhang * 0.0 + (model.frontOverhang + 3.7)
        : len;
    final cxl = look.kind == VehicleModelKind.locomotive
        ? (model.frontOverhang - 3.7) / 2
        : (model.frontOverhang - model.rearOverhang) / 2;
    for (var i = 0; i < 2; i++) {
      final shrink = i == 0 ? 1.0 : 0.82;
      r.submitMesh(
        cam,
        _shadowQuad,
        i == 0 ? 0x26000000 : 0x30000000,
        px: ox + cs * cxl,
        py: oy + ss * cxl + 0.012 + i * 0.002,
        rzDeg: chassisRot,
        sx: segLen * 0.96 * shrink,
        sz: model.halfWidth * 2.1 * shrink,
        unlit: true,
        depthBias: -0.4,
      );
    }
  }
  if (vr.ownParticles) {
    _drawPuffs(r, cam, vr, night);
  }
  r.shadowCaster = savedCaster;
}

void _rod(
  SoftwareRenderer3D r,
  Camera3D cam,
  double ox,
  double oy,
  double cs,
  double ss,
  double slope,
  double ax,
  double ay,
  double bx,
  double by,
  double z,
  double thick,
  int color,
) {
  final dx = bx - ax, dy = by - ay;
  final len = math.sqrt(dx * dx + dy * dy);
  if (len < 1e-4) return;
  final lx = (ax + bx) * 0.5, ly = (ay + by) * 0.5;
  r.submitMesh(
    cam,
    MeshData.unitCube,
    color,
    px: ox + cs * lx - ss * ly,
    py: oy + ss * lx + cs * ly,
    pz: z,
    rzDeg: _deg(slope + math.atan2(dy, dx)),
    sx: len,
    sy: thick,
    sz: thick * 0.7,
    metallic: 0.5,
  );
}

void _drawRods(
  SoftwareRenderer3D r,
  Camera3D cam,
  VehicleLinkage l,
  double ox,
  double oy,
  double cs,
  double ss,
  double slope,
  double spin,
  bool detail,
) {
  final c = math.cos(spin), s = math.sin(spin);
  final first = l.driverX.first, last = l.driverX.last;
  final pyp = l.axleY - l.crankR * s;
  final main = l.driverX[l.mainRodFrom];
  final mpx = main + l.crankR * c;
  final dyy = l.crossheadY - pyp;
  final cross =
      mpx + math.sqrt(math.max(0.01, l.rodLength * l.rodLength - dyy * dyy));
  for (final side in detail ? const [-1.0, 1.0] : const [1.0]) {
    final z = side * l.sideZ;
    // Coupling rod through all crank pins.
    _rod(
      r,
      cam,
      ox,
      oy,
      cs,
      ss,
      slope,
      first + l.crankR * c,
      pyp,
      last + l.crankR * c,
      pyp,
      z + side * 0.012,
      0.04,
      0xFFA0A4A8,
    );
    // Main rod to the crosshead and piston rod into the cylinder.
    _rod(
      r,
      cam,
      ox,
      oy,
      cs,
      ss,
      slope,
      mpx,
      pyp,
      cross,
      l.crossheadY,
      z + side * 0.03,
      0.045,
      0xFFB4B8BC,
    );
    _rod(
      r,
      cam,
      ox,
      oy,
      cs,
      ss,
      slope,
      cross,
      l.crossheadY,
      l.cylinderX,
      l.crossheadY,
      z,
      0.03,
      0xFFB4B8BC,
    );
    r.submitMesh(
      cam,
      MeshData.unitCube,
      VehiclePalette.ironLight,
      px: ox + cs * cross - ss * l.crossheadY,
      py: oy + ss * cross + cs * l.crossheadY,
      pz: z,
      rzDeg: _deg(slope),
      sx: 0.06,
      sy: 0.07,
      sz: 0.05,
    );
  }
}

void _drawPuffs(
  SoftwareRenderer3D r,
  Camera3D cam,
  VehicleRig vr,
  double night,
) {
  for (var i = 0; i < vr._puffCap; i++) {
    final life = vr._plife[i];
    if (vr._page[i] >= life) continue;
    final f = vr._page[i] / life;
    final kind = vr._pkind[i];
    final size = vr._psize[i] * (1.0 + (vr._pgrow[i] - 1.0) * math.sqrt(f));
    // Fade in quickly, then out.
    final a =
        vr._palpha[i] * math.min(1.0, f * 8.0) * (1.0 - f) * (1.0 - f * 0.3);
    if (a < 0.02) continue;
    final base = switch (kind) {
      0 => SceneStyle.blendArgb(0xFF332E2B, 0xFF857D76, f * 0.85),
      1 => 0xFFEDEAE2,
      2 => 0xFFA29D96,
      _ => 0xFFCDAA78,
    };
    final dim = 1.0 - night * 0.45;
    final col = night > 0
        ? SceneStyle.blendArgb(base, 0xFF1C1F2A, 1.0 - dim)
        : base;
    r.submitMesh(
      cam,
      _puffMesh,
      _argb((a * 255).round(), col),
      px: vr._px[i],
      py: vr._py[i],
      pz: vr._pz[i],
      rzDeg: vr._pphase[i] + f * 40.0,
      sx: size,
      sy: size * 0.9,
      sz: size,
    );
  }
}
