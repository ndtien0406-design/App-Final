// Fixed-step bridge and vehicle simulation.
import 'dart:math' as math;
import 'geometry.dart';
import 'models.dart';
import 'pathfinding.dart';
import 'structure.dart';

const double _kH = 1.0 / 480;
const double _kMaxFrame = 0.25;
const int _kReplayEvery = 20;
const int _kMaxReplay = 450;
const double kTimeLimit = 17.5;

/// Khoảng cách tối thiểu (giây) giữa hai xe liên tiếp của một đoàn xe.
const double kConvoyGap = 1.1;

const double _kSpring = 92.0;
const double _kDamper = 6.0;
const double _kSag = kGravity / (2 * _kSpring);
const double _kGrip = 1.3;
const double _kThrottleGain = 8.0;
const double _kMaxDrive = 10.0;
const double _kMaxBrake = 8.0;
const double _kMinJumpSpeed = 5.2;
const double _kJumpLevelGain = 30.0;
const double _kJumpPitchDamping = 9.0;
const double _kComAboveAxle = 0.07;

class _Wheel {
  _Wheel(this.offsetX, this.offsetY, this.radius);

  final double offsetX;
  final double offsetY;
  final double radius;
  double worldX = 0.0;
  double worldY = 0.0;
  bool grounded = true;
  bool onFarBank = false;
  double rotation = 0.0;
  double spinRate = 0.0;
}

class _Vehicle {
  _Vehicle({
    required this.spec,
    required this.mass,
    required this.wheelbase,
    required this.chassisHeight,
    required this.targetSpeed,
    required this.rear,
    required this.front,
    required this.delay,
    this.parkShift = 0.0,
  }) : inertia =
           mass *
               (1.96 * wheelbase * wheelbase +
                   4 * chassisHeight * chassisHeight) /
               12 +
           mass * 0.04,
       bodyLift = chassisHeight - _kComAboveAxle {
    active = delay <= 0;
    vx = delay <= 0 ? 0.55 : 0.0;
  }

  final VehicleSpec spec;
  final double mass;
  final double wheelbase;
  final double chassisHeight;
  final double targetSpeed;
  final _Wheel rear;
  final _Wheel front;
  final double delay;

  /// Dịch chỗ đỗ ở đích (đoàn xe: xe dẫn đầu đỗ xa nhất, không chồng lên nhau).
  final double parkShift;
  final double inertia;
  final double bodyLift;

  late bool active;
  double px = 0.0;
  double py = 0.0;
  late double vx;
  double vy = 0.0;
  double angle = 0.0;
  double angularVel = 0.0;
  bool reached = false;
  bool fell = false;
  bool entered = false;
  bool splashed = false;

  double get bodyX => px + math.sin(angle) * bodyLift;
  double get bodyY => py - math.cos(angle) * bodyLift;
}

/// Kết quả chạm bánh–mặt (tái dùng giữa các bước, không cấp phát mỗi tick).
class _Contact {
  bool valid = false;
  double pen = 0.0;
  double nx = 0.0;
  double ny = 0.0;
  StructureMember? member;
  double t = 0.0;
  bool farBank = false;

  void clear() {
    valid = false;
    pen = 0.0;
    member = null;
    t = 0.0;
    farBank = false;
  }

  /// Nhận ứng viên nếu xuyên sâu hơn ứng viên hiện có (đúng quy tắc cũ).
  void offer(
    double pen,
    double nx,
    double ny,
    StructureMember? member,
    double t,
    bool farBank,
  ) {
    if (pen > 0 && pen < 0.45 && pen > (valid ? this.pen : 0.0)) {
      valid = true;
      this.pen = pen;
      this.nx = nx;
      this.ny = ny;
      this.member = member;
      this.t = t;
      this.farBank = farBank;
    }
  }
}

class Solver {
  Solver(this._level, List<Beam> input, double collapseScale)
    : _structure = Structure(_level, input, collapseScale),
      _launchTipX = Pathfinding.launchTipX(_level, input) {
    _start = _level.anchors.firstWhere(
      (a) => a.id == _level.startAnchorId,
      orElse: () => _level.anchors.first,
    );
    _end = _level.anchors.firstWhere(
      (a) => a.id == _level.endAnchorId,
      orElse: () => _level.anchors.last,
    );
    double? minWater;
    for (final o in _level.obstacles) {
      if (o.type == 'water' || o.type == 'abyss') {
        minWater = minWater == null ? o.y : math.min(minWater, o.y);
      }
    }
    _waterY = minWater ?? (_level.gridHeight - 0.5);
    _boatZ = (_level.boatChallenge?.enabled == true) ? -1.0 : null;
    _vehicles = _buildConvoy();
    _roadMembers = [
      for (final m in _structure.members)
        if (m.isRoad) m,
    ];
    _pendingStars = [..._level.starCheckpoints];
    _record();
  }

  final Level _level;
  final Structure _structure;
  late final Anchor _start;
  late final Anchor _end;
  final double? _launchTipX;
  late final List<_Vehicle> _vehicles;
  late final double _waterY;

  /// Thanh mặt đường (theo thứ tự cũ) — xe chỉ chạm các thanh này.
  late final List<StructureMember> _roadMembers;

  /// Sao chưa nhặt (giữ thứ tự khai báo).
  late final List<StarCheckpoint> _pendingStars;
  final _Contact _hitRear = _Contact();
  final _Contact _hitFront = _Contact();
  double _wfx = 0.0;
  double _wfy = 0.0;
  double _wTorque = 0.0;

  int _ticks = 0;
  double _budget = 0.0;
  int _slowTicks = 0;
  double _peakStress = 0.0;
  double? _boatZ;

  double get elapsed => _ticks * _kH;
  double maxStressEver = 0.0;
  int brokenCount = 0;
  bool allReached = false;
  bool anyFell = false;
  bool boatCollided = false;
  final Set<String> collectedStars = <String>{};
  final List<SimEvent> events = <SimEvent>[];
  final List<SimFrame> replay = <SimFrame>[];
  int _replayedEvents = 0;
  final Set<StructureMember> _splashedMembers = <StructureMember>{};

  bool get finished => allReached || anyFell || elapsed > kTimeLimit;

  List<StressedBeam> topStressed(int k) {
    final sorted = [..._structure.members]
      ..sort((a, b) {
        if (a.broken != b.broken) return b.broken ? 1 : -1;
        return b.peak.compareTo(a.peak);
      });
    final out = <StressedBeam>[];
    for (var i = 0; i < sorted.length && i < k; i++) {
      final m = sorted[i];
      out.add(
        StressedBeam(
          rank: i + 1,
          beamId: m.src.id,
          fromId: m.src.fromId,
          toId: m.src.toId,
          material: m.material,
          peakStressRatio: m.peak,
          didBreak: m.broken,
        ),
      );
    }
    return out;
  }

  SimFrame advance(double dt) {
    final before = events.length;
    _budget += dt.clamp(0.0, _kMaxFrame);
    while (!finished) {
      final cost = _slowTicks > 0 ? _kH / 0.3 : _kH;
      if (_budget < cost - 1e-9) break;
      _budget -= cost;
      if (_slowTicks > 0) _slowTicks--;
      _tick();
    }
    return frame(
      events.length == before ? const <SimEvent>[] : events.sublist(before),
    );
  }

  SimFrame frame([List<SimEvent> recent = const []]) {
    final members = _structure.members;
    final beams = List<BeamFrame>.generate(members.length, (i) {
      final it = members[i];
      return BeamFrame(
        id: it.src.id,
        x1: it.a.px,
        y1: it.a.py,
        x2: it.b.px,
        y2: it.b.py,
        material: it.material,
        stressRatio: it.stressRatio,
        isBroken: it.broken,
        isRoad: it.isRoad,
      );
    }, growable: false);
    final vehicles = List<VehicleFrame>.generate(_vehicles.length, (i) {
      final it = _vehicles[i];
      return VehicleFrame(
        id: it.spec.id,
        type: it.spec.type,
        color: it.spec.color,
        x: it.bodyX,
        y: it.bodyY,
        angle: it.angle,
        wheelRotation: it.rear.rotation,
        active: it.active,
        airborne: it.active && !it.rear.grounded && !it.front.grounded,
      );
    }, growable: false);
    return SimFrame(
      time: elapsed,
      beams: beams,
      vehicles: vehicles,
      maxStressRatio: _peakStress,
      brokenBeamCount: brokenCount,
      boatZProgress: _boatZ,
      events: recent,
      slowMotion: _slowTicks > 0,
    );
  }

  void _record() {
    if (replay.length >= _kMaxReplay) return;
    replay.add(frame(events.sublist(_replayedEvents)));
    _replayedEvents = events.length;
  }

  void _emit(
    SimEventType type,
    double x,
    double y,
    String? id,
    double intensity,
  ) {
    events.add(
      SimEvent(
        type: type,
        time: elapsed,
        x: x,
        y: y,
        id: id,
        intensity: intensity,
      ),
    );
  }

  void _tick() {
    _ticks++;
    final t = elapsed;
    var phi = 0.0;
    if (_structure.hasHydraulics) {
      phi = (_level.boatChallenge?.enabled == true)
          ? (t < 2.0 ? math.sin(math.pi * t / 2.0) : 0.0)
          : 0.5 * (1 - math.cos(2 * math.pi * 0.4 * t));
      _structure.actuate(phi);
    }
    final ramp = math.min(1.0, t / 0.8);
    _structure.accumulate(kGravity * ramp * ramp * (3 - 2 * ramp), phi < 0.05);

    for (final v in _vehicles) {
      if (!v.active && t >= v.delay) {
        v.active = true;
        v.vx = 0.55;
      }
    }
    _stepVehicles();
    _structure.integrate(_kH, 1.5, _waterY, _level.gridHeight + 3.0);

    final over = _structure.stress();
    var peak = 0.0;
    for (final m in _structure.members) {
      if (m.broken) continue;
      peak = math.max(peak, m.stressRatio);
      if (m.startsStraining()) {
        _emit(
          SimEventType.beamStrain,
          (m.a.px + m.b.px) / 2,
          (m.a.py + m.b.py) / 2,
          m.src.id,
          m.stressRatio,
        );
      }
    }
    _peakStress = peak;
    maxStressEver = math.max(maxStressEver, peak);
    var broke = over.isNotEmpty;
    for (final m in over) {
      _fracture(m);
    }
    broke = _updateBoat() || broke;

    for (final m in _structure.members) {
      if (!m.broken) continue;
      final y = (m.a.py + m.b.py) / 2;
      if (y > _waterY && _splashedMembers.add(m)) {
        _emit(
          SimEventType.debrisSplash,
          (m.a.px + m.b.px) / 2,
          _waterY,
          m.src.id,
          (m.a.vy + m.b.vy).abs() / 2,
        );
      }
    }
    _updateStars();
    var fell = false;
    for (final v in _vehicles) {
      if (v.fell) {
        fell = true;
        break;
      }
    }
    anyFell = fell;
    var arrived = !fell;
    if (arrived) {
      for (final it in _vehicles) {
        if (!(it.reached &&
            it.rear.worldX >= _end.x + 0.22 &&
            it.rear.onFarBank &&
            it.front.onFarBank &&
            math.cos(it.angle) > 0.7)) {
          arrived = false;
          break;
        }
      }
    }
    allReached = arrived;
    if (broke || allReached || anyFell || _ticks % _kReplayEvery == 0) {
      _record();
    }
  }

  void _fracture(StructureMember m) {
    if (m.broken) return;
    final ratio = m.stressRatio;
    _structure.fracture(m);
    brokenCount++;
    _emit(
      SimEventType.beamBreak,
      (m.a.px + m.b.px) / 2,
      (m.a.py + m.b.py) / 2,
      m.src.id,
      ratio,
    );
    if (brokenCount == 1) {
      _slowTicks = (1.0 * 0.3 / _kH).toInt();
    }
  }

  bool _updateBoat() {
    final boat = _level.boatChallenge;
    if (boat == null || _boatZ == null) return false;
    final z = math.min(1.2, -1.0 + elapsed);
    _boatZ = z;
    if (z.abs() >= 0.18) return false;
    var hit = false;
    for (final m in _structure.members) {
      if (m.broken) continue;
      if (boat.x < math.min(m.a.px, m.b.px) - 0.08 ||
          boat.x > math.max(m.a.px, m.b.px) + 0.08) {
        continue;
      }
      final span = m.b.px - m.a.px;
      final y = span.abs() < 1e-5
          ? math.max(m.a.py, m.b.py)
          : m.a.py +
                (m.b.py - m.a.py) * ((boat.x - m.a.px) / span).clamp(0.0, 1.0);
      if (y > boat.minClearanceY) {
        boatCollided = true;
        hit = true;
        _fracture(m);
      }
    }
    return hit;
  }

  void _updateStars() {
    final pending = _pendingStars;
    if (pending.isEmpty) return;
    var keep = 0;
    for (var i = 0; i < pending.length; i++) {
      final star = pending[i];
      var hit = false;
      for (final it in _vehicles) {
        if (it.active &&
            !it.fell &&
            (hypot2d(it.bodyX - star.x, it.bodyY - star.y) <= 0.68 ||
                hypot2d(it.front.worldX - star.x, it.front.worldY - star.y) <=
                    0.68 ||
                hypot2d(it.rear.worldX - star.x, it.rear.worldY - star.y) <=
                    0.68)) {
          hit = true;
          break;
        }
      }
      if (hit) {
        collectedStars.add(star.id);
      } else {
        pending[keep++] = star;
      }
    }
    if (keep != pending.length) pending.length = keep;
  }

  /// Đoàn xe của màn. Một xe: đúng như trước. Nhiều xe: xe nối đuôi nhau, mỗi xe
  /// chạy sau xe trước ít nhất [kConvoyGap] giây (theo `delaySeconds` nếu lớn hơn)
  /// và đoàn chỉ thắng khi cả đoàn tới đích.
  List<_Vehicle> _buildConvoy() {
    final specs = _level.convoy.length > 1
        ? _level.convoy
        : [_level.testVehicle];
    final out = <_Vehicle>[];
    var prevDelay = -kConvoyGap;
    for (var i = 0; i < specs.length; i++) {
      final base = math.max(0.0, specs[i].delaySeconds);
      final delay = specs.length > 1
          ? math.max(base, prevDelay + kConvoyGap)
          : base;
      prevDelay = delay;
      out.add(_buildVehicle(specs[i], delay, (specs.length - 1 - i) * 1.15));
    }
    return out;
  }

  _Vehicle _buildVehicle(VehicleSpec sp, double delay, double parkShift) {
    final approach = _level.dirtApproach;
    final (wheelbase, height, radius) = switch (sp.type) {
      VehicleType.sports => (0.66, 0.24, 0.13),
      VehicleType.delivery => (0.76, 0.30, 0.14),
      VehicleType.truck => (0.80, 0.31, 0.15),
      VehicleType.firetruck => (0.84, 0.32, 0.15),
      VehicleType.suv => (0.72, 0.28, 0.14),
    };
    final speed = sp.speed > 1.0 ? sp.speed : math.max(1.42, sp.speed * 3.75);
    final x = _start.x - _level.vehicleStartDistance;
    final rearY = Geometry.sampleApproach(
      x - wheelbase / 2,
      _start.x,
      _start.y,
      approach,
    ).$1;
    final frontY = Geometry.sampleApproach(
      x + wheelbase / 2,
      _start.x,
      _start.y,
      approach,
    ).$1;
    final rear = _Wheel(-wheelbase * 0.5, _kComAboveAxle + _kSag, radius)
      ..worldX = x - wheelbase * 0.5
      ..worldY = rearY - radius;
    final front = _Wheel(wheelbase * 0.5, _kComAboveAxle + _kSag, radius)
      ..worldX = x + wheelbase * 0.5
      ..worldY = frontY - radius;
    final v = _Vehicle(
      spec: sp,
      mass: vehicleMass(sp),
      wheelbase: wheelbase,
      chassisHeight: height,
      targetSpeed: speed,
      rear: rear,
      front: front,
      delay: delay,
      parkShift: parkShift,
    );
    v.angle = math.atan2(frontY - rearY, wheelbase);
    v.px = x;
    v.py = (frontY + rearY) / 2 - radius - _kComAboveAxle * math.cos(v.angle);
    return v;
  }

  void _placeWheel(_Wheel w, _Vehicle v, double cosA, double sinA) {
    w.worldX = v.px + (w.offsetX * cosA - w.offsetY * sinA);
    w.worldY = v.py + (w.offsetX * sinA + w.offsetY * cosA);
  }

  /// Lực/ mô-men của một bánh lên xe (cộng vào [_wfx], [_wfy], [_wTorque]) và
  /// phản lực lên thanh cầu. [c] là null khi bánh không chạm.
  void _wheelForces(
    _Vehicle v,
    _Wheel wheel,
    _Contact? c,
    int grounded,
    double target,
  ) {
    final wasGrounded = wheel.grounded;
    wheel.grounded = c != null;
    wheel.onFarBank = c?.farBank == true;
    if (c == null) {
      wheel.rotation += wheel.spinRate * _kH;
      return;
    }
    final m = c.member;
    final surfaceVx = m != null ? (1 - c.t) * m.a.vx + c.t * m.b.vx : 0.0;
    final surfaceVy = m != null ? (1 - c.t) * m.a.vy + c.t * m.b.vy : 0.0;
    final rx = wheel.worldX - v.px;
    final ry = wheel.worldY - v.py;
    final relX = v.vx - v.angularVel * ry - surfaceVx;
    final relY = v.vy + v.angularVel * rx - surfaceVy;
    final vn = relX * c.nx + relY * c.ny;
    final vt = relX * -c.ny + relY * c.nx;
    final normal = math.max(0.0, v.mass * (_kSpring * c.pen - _kDamper * vn));
    final wanted =
        v.mass *
        ((target - vt) * _kThrottleGain).clamp(-_kMaxBrake, _kMaxDrive) /
        grounded;
    final drive = wanted.clamp(-_kGrip * normal, _kGrip * normal);
    final forceX = normal * c.nx - drive * c.ny;
    final forceY = normal * c.ny + drive * c.nx;
    _wfx += forceX;
    _wfy += forceY;
    _wTorque += rx * forceY - ry * forceX;
    if (m != null) {
      m.a.fx -= (1 - c.t) * forceX;
      m.a.fy -= (1 - c.t) * forceY;
      m.b.fx -= c.t * forceX;
      m.b.fy -= c.t * forceY;
      if (!v.entered) {
        v.entered = true;
        _emit(
          SimEventType.vehicleEnterBridge,
          wheel.worldX,
          wheel.worldY,
          v.spec.id,
          vt.abs(),
        );
      }
    }
    if (!wasGrounded && vn < -0.8) {
      _emit(
        SimEventType.vehicleImpact,
        wheel.worldX,
        wheel.worldY,
        v.spec.id,
        -vn,
      );
    }
    wheel.spinRate = vt / wheel.radius;
    wheel.rotation += wheel.spinRate * _kH;
  }

  void _stepVehicles() {
    final vehicles = _vehicles;
    for (var vi = 0; vi < vehicles.length; vi++) {
      final v = vehicles[vi];
      if (!v.active) continue;
      final cosA = math.cos(v.angle);
      final sinA = math.sin(v.angle);
      _placeWheel(v.rear, v, cosA, sinA);
      _placeWheel(v.front, v, cosA, sinA);

      var target = v.targetSpeed;
      final approach = _level.dirtApproach;
      if (approach != null && v.px < _start.x) {
        target += approach.speedBoost * math.min(1.0, (_start.x - v.px) / 0.78);
      }
      final tip = _launchTipX;
      if (!v.reached && tip != null && v.px <= tip + v.wheelbase / 2) {
        target = math.max(
          target,
          math.max(_kMinJumpSpeed, v.targetSpeed * 1.5),
        );
      }
      if (v.reached) {
        final park = _end.x + v.wheelbase * 0.5 + 0.5 + v.parkShift;
        target = math.min(target, math.max(0.0, (park - v.px) * 2.0));
      }

      _wfx = -0.05 * v.mass * v.vx;
      _wfy = v.mass * kGravity - 0.05 * v.mass * v.vy;
      _wTorque = 0.0;
      final rearHit = !v.fell && _contact(v.rear, _hitRear) ? _hitRear : null;
      final frontHit = !v.fell && _contact(v.front, _hitFront)
          ? _hitFront
          : null;
      final grounded = (rearHit != null ? 1 : 0) + (frontHit != null ? 1 : 0);
      _wheelForces(v, v.rear, rearHit, grounded, target);
      _wheelForces(v, v.front, frontHit, grounded, target);
      final fx = _wfx;
      final fy = _wfy;
      var torque = _wTorque;

      if (tip != null &&
          v.entered &&
          !v.reached &&
          v.px >= tip - v.wheelbase &&
          !v.front.grounded) {
        final pitch = math.atan2(sinA, cosA);
        torque -=
            v.inertia *
            (_kJumpLevelGain * pitch + _kJumpPitchDamping * v.angularVel);
      }
      v.vx += fx / v.mass * _kH;
      v.vy += fy / v.mass * _kH;
      v.px += v.vx * _kH;
      v.py += v.vy * _kH;
      v.angularVel =
          (v.angularVel + torque / v.inertia * _kH) / (1 + 0.3 * _kH);
      v.angle += v.angularVel * _kH;

      if (!v.splashed && v.py > _waterY) {
        v.splashed = true;
        _emit(
          SimEventType.vehicleSplash,
          v.px,
          _waterY,
          v.spec.id,
          hypot2d(v.vx, v.vy),
        );
      }
      if (v.splashed) {
        v.vx /= 1 + 6 * _kH;
        v.vy /= 1 + 6 * _kH;
        v.angularVel /= 1 + 6 * _kH;
      }
      if (v.py > _level.gridHeight + 0.5) v.fell = true;
      if (!v.reached &&
          v.px >= _end.x - 0.12 &&
          cosA > 0.7 &&
          (v.rear.onFarBank || v.front.onFarBank)) {
        v.reached = true;
      }
    }
  }

  /// Tìm điểm chạm sâu nhất của [wheel] vào [out]; trả về false nếu bánh lơ lửng.
  bool _contact(_Wheel wheel, _Contact out) {
    out.clear();
    final wx = wheel.worldX;
    final wy = wheel.worldY;
    final r = wheel.radius;

    final approach = _level.dirtApproach;
    final extent = approach != null
        ? math.max(4.5, approach.run + approach.apron + 0.45)
        : 4.5;
    if (wx >= _start.x - extent && wx <= _start.x + 0.05) {
      final (y, grade) = Geometry.sampleApproach(
        wx,
        _start.x,
        _start.y,
        approach,
      );
      final norm = 1 / hypot2d(1.0, grade);
      out.offer((wy - y) * norm + r, grade * norm, -norm, null, 0.0, false);
    }
    if (wx >= _end.x - 0.05 && wx <= _end.x + 6.0) {
      out.offer(wy + r - _end.y, 0.0, -1.0, null, 0.0, true);
    }

    final road = _roadMembers;
    for (var i = 0; i < road.length; i++) {
      final m = road[i];
      if (m.broken) continue;
      final a = m.a;
      final b = m.b;
      final apx = a.px;
      final bpx = b.px;
      // Bánh chỉ có thể chạm khi nằm trong 0,24 ô quanh thanh: loại nhanh
      // theo hoành độ (biên 0,3 ô, rộng hơn mọi ngưỡng trong phép thử bên dưới).
      if (apx <= bpx) {
        if (wx < apx - 0.3 || wx > bpx + 0.3) continue;
      } else {
        if (wx < bpx - 0.3 || wx > apx + 0.3) continue;
      }
      final leftIsA = apx <= bpx;
      final left = leftIsA ? a : b;
      final right = leftIsA ? b : a;
      final abX = right.px - left.px;
      final abY = right.py - left.py;
      final len = hypot2d(abX, abY);
      if (!Geometry.canDriveOn(abX, len)) continue;
      final raw = ((wx - left.px) * abX + (wy - left.py) * abY) / (len * len);
      final s = raw.clamp(0.0, 1.0);
      var nx = abY / len;
      var ny = -abX / len;
      final dx = wx - (left.px + s * abX);
      final dy = wy - (left.py + s * abY);
      final signed = dx * nx + dy * ny;
      if (signed < -0.24) continue;
      var pen = r - signed;
      if (raw != s) {
        final radial = hypot2d(dx, dy);
        if (dy >= 0 || radial < 1e-4) continue;
        pen = r - radial;
        nx = dx / radial;
        ny = dy / radial;
      }
      final t = leftIsA ? s : 1 - s;
      out.offer(pen, nx, ny, m, t, false);
    }
    return out.valid;
  }
}
