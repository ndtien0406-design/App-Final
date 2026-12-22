// Structural nodes, beam constraints, and fracture handling.
import 'dart:math' as math;
import 'models.dart';

const double kGravity = 9.81;
const double kJointMass = 10.0;
const double _kBendK = 800.0;
const double _kBendC = 30.0;
const double _kDeckKink = 0.45;

class StructureNode {
  StructureNode(this.restX, this.restY, this.isFixed) : px = restX, py = restY;

  final double restX;
  final double restY;
  final bool isFixed;
  double px;
  double py;
  double vx = 0.0;
  double vy = 0.0;
  double fx = 0.0;
  double fy = 0.0;
  double mass = kJointMass;
  int degree = 0;
}

class StructureMember {
  StructureMember(this.src, this.a, this.b, this.maxStrain)
    : material = src.material,
      isRoad = src.material.isRoadSurface,
      stiffness = src.material.stiffnessK,
      damping = src.material.dampingC,
      tensionOnly = src.material.tensionOnly,
      baseRest = math.max(1e-4, hypot2d(b.restX - a.restX, b.restY - a.restY)) {
    rest = baseRest;
  }

  final Beam src;
  final StructureNode a;
  final StructureNode b;
  final double maxStrain;
  final BridgeMaterial material;
  final bool isRoad;

  /// Hằng số vật liệu chép sẵn (vòng lặp mỗi tick khỏi lần theo con trỏ enum).
  final double stiffness;
  final double damping;
  final bool tensionOnly;
  final double baseRest;
  late double rest;
  double force = 0.0;
  double bendStrain = 0.0;
  double stressRatio = 0.0;
  double peak = 0.0;
  bool broken = false;
  bool _strained = false;

  bool startsStraining() {
    if (stressRatio < 0.7) _strained = false;
    if (_strained || stressRatio <= 0.8) return false;
    _strained = true;
    return true;
  }
}

class _Bend {
  _Bend(this.first, this.second, this.a, this.joint, this.c) {
    restAngle = angle();
  }

  final StructureMember first;
  final StructureMember second;
  final StructureNode a;
  final StructureNode joint;
  final StructureNode c;
  late final double restAngle;

  double angle() {
    final ux = joint.px - a.px;
    final uy = joint.py - a.py;
    final wx = c.px - joint.px;
    final wy = c.py - joint.py;
    return math.atan2(ux * wy - uy * wx, ux * wx + uy * wy);
  }

  void apply() {
    if (first.broken || second.broken) return;
    final ux = joint.px - a.px;
    final uy = joint.py - a.py;
    final wx = c.px - joint.px;
    final wy = c.py - joint.py;
    final l1 = ux * ux + uy * uy;
    final l2 = wx * wx + wy * wy;
    if (l1 < 1e-8 || l2 < 1e-8) return;
    var delta = angle() - restAngle;
    if (delta > math.pi) delta -= 2 * math.pi;
    if (delta < -math.pi) delta += 2 * math.pi;
    final ax = -uy / l1;
    final ay = ux / l1;
    final cx = -wy / l2;
    final cy = wx / l2;
    final rate =
        ax * a.vx +
        ay * a.vy +
        cx * c.vx +
        cy * c.vy -
        (ax + cx) * joint.vx -
        (ay + cy) * joint.vy;
    final moment = _kBendK * delta + _kBendC * rate;
    a.fx -= moment * ax;
    a.fy -= moment * ay;
    c.fx -= moment * cx;
    c.fy -= moment * cy;
    joint.fx += moment * (ax + cx);
    joint.fy += moment * (ay + cy);
    first.bendStrain = math.max(
      first.bendStrain,
      delta.abs() *
          BridgeMaterial.road.maxStressThreshold /
          _kDeckKink /
          first.baseRest,
    );
    second.bendStrain = math.max(
      second.bendStrain,
      delta.abs() *
          BridgeMaterial.road.maxStressThreshold /
          _kDeckKink /
          second.baseRest,
    );
  }
}

class Structure {
  Structure(Level level, List<Beam> input, double collapseScale)
    : hasHydraulics = input.any((b) => b.material == BridgeMaterial.hydraulic) {
    final byId = {for (final a in level.anchors) a.id: a};
    bool fixed(Anchor a) => a.isGround || a.isStart || a.isEnd;
    final left = <String, StructureNode>{
      for (final a in level.anchors) a.id: StructureNode(a.x, a.y, fixed(a)),
    };
    nodes.addAll(left.values);

    final right = <String, StructureNode>{};
    if (hasHydraulics) {
      for (final a in level.anchors) {
        if (a.isSplitJoint && !fixed(a)) {
          final twin = StructureNode(a.x, a.y, false);
          right[a.id] = twin;
          nodes.add(twin);
          _splitPairs.add((left[a.id]!, twin));
        }
      }
    }

    for (final beam in input) {
      final from = byId[beam.fromId];
      final to = byId[beam.toId];
      if (from == null || to == null) continue;
      final a = (to.x > from.x ? right[from.id] : null) ?? left[from.id]!;
      final b = (from.x > to.x ? right[to.id] : null) ?? left[to.id]!;
      final member = StructureMember(
        beam,
        a,
        b,
        beam.material.maxStressThreshold * collapseScale,
      );
      final half = 0.5 * member.baseRest * beam.material.massPerMeter;
      a.mass += half;
      b.mass += half;
      a.degree++;
      b.degree++;
      members.add(member);
    }

    final road = members.where((m) => m.isRoad).toList();
    for (final node in nodes) {
      final here = road
          .where((m) => identical(m.a, node) || identical(m.b, node))
          .toList();
      if (here.length != 2) continue;
      final m1 = here[0];
      final m2 = here[1];
      _bends.add(
        _Bend(
          m1,
          m2,
          identical(m1.a, node) ? m1.b : m1.a,
          node,
          identical(m2.a, node) ? m2.b : m2.a,
        ),
      );
    }
  }

  final List<StructureNode> nodes = <StructureNode>[];
  final List<StructureMember> members = <StructureMember>[];
  final bool hasHydraulics;
  final List<_Bend> _bends = <_Bend>[];
  final List<(StructureNode, StructureNode)> _splitPairs =
      <(StructureNode, StructureNode)>[];

  void actuate(double phi) {
    for (final m in members) {
      if (m.material == BridgeMaterial.hydraulic) {
        final strain =
            m.src.hydraulicTargetStrain ?? m.material.hydraulicStrokeRatio;
        m.rest = m.baseRest * (1 + strain * phi);
      }
    }
  }

  void accumulate(double gravity, bool latch) {
    for (final n in nodes) {
      n.fx = 0.0;
      n.fy = n.mass * gravity;
    }
    for (final m in members) {
      if (m.broken) continue;
      m.bendStrain = 0.0;
      final dx = m.b.px - m.a.px;
      final dy = m.b.py - m.a.py;
      final dist = hypot2d(dx, dy);
      if (dist < 1e-6) continue;
      final ux = dx / dist;
      final uy = dy / dist;
      final dL = dist - m.rest;
      var f =
          m.stiffness * dL +
          m.damping * ((m.b.vx - m.a.vx) * ux + (m.b.vy - m.a.vy) * uy);
      if (m.tensionOnly) {
        f = dL > 0 ? math.max(0.0, f) : 0.0;
      }
      m.force = f;
      m.a.fx += f * ux;
      m.a.fy += f * uy;
      m.b.fx -= f * ux;
      m.b.fy -= f * uy;
    }
    for (final b in _bends) {
      b.apply();
    }
    if (latch) {
      for (final (l, r) in _splitPairs) {
        if (l.degree == 0 ||
            r.degree == 0 ||
            hypot2d(r.px - l.px, r.py - l.py) > 0.5) {
          continue;
        }
        final fx = 95000 * (r.px - l.px) + 650 * (r.vx - l.vx);
        final fy = 95000 * (r.py - l.py) + 650 * (r.vy - l.vy);
        l.fx += fx;
        l.fy += fy;
        r.fx -= fx;
        r.fy -= fy;
      }
    }
  }

  List<StructureMember> stress() {
    List<StructureMember>? over;
    for (final m in members) {
      if (m.broken) continue;
      final dL = hypot2d(m.b.px - m.a.px, m.b.py - m.a.py) - m.rest;
      final axial = (m.tensionOnly && dL < 0)
          ? 0.0
          : dL.abs() / m.rest;
      m.stressRatio = (axial + m.bendStrain) / m.maxStrain;
      m.peak = math.max(m.peak, m.stressRatio);
      if (m.stressRatio > 1) {
        (over ??= <StructureMember>[]).add(m);
      }
    }
    return over ?? const <StructureMember>[];
  }

  void fracture(StructureMember m) {
    if (m.broken) return;
    m.broken = true;
    m.force = 0.0;
    m.peak = math.max(m.peak, 1.0);
    final half = 0.5 * m.baseRest * m.material.massPerMeter;
    for (final n in [m.a, m.b]) {
      n.mass = math.max(kJointMass, n.mass - half);
    }
  }

  void integrate(double h, double drag, double waterY, double floorY) {
    for (final n in nodes) {
      if (n.isFixed || n.degree == 0) continue;
      final keep = 1 / (1 + h * (n.py > waterY ? 6.0 : drag));
      n.vx = (n.vx + n.fx / n.mass * h) * keep;
      n.vy = (n.vy + n.fy / n.mass * h) * keep;
      n.px += n.vx * h;
      n.py += n.vy * h;
      if (n.py > floorY) {
        n.py = floorY;
        n.vx = 0.0;
        n.vy = 0.0;
      }
    }
  }
}

class StaticStress {
  const StaticStress._();

  static Map<String, double> estimate(Level level, List<Beam> beams) {
    final result = <String, double>{for (final b in beams) b.id: 0.0};
    final s = Structure(level, beams, 1.0);
    if (s.members.isEmpty) return result;
    final deckSet = <StructureNode>{};
    for (final m in s.members) {
      if (m.isRoad) {
        if (!m.a.isFixed) deckSet.add(m.a);
        if (!m.b.isFixed) deckSet.add(m.b);
      }
    }
    final deck = deckSet.toList();
    // Cả đoàn xe: tĩnh tải ước lượng theo xe nặng nhất.
    final heaviest = level.convoy.length > 1
        ? level.convoy.map(vehicleMass).reduce(math.max)
        : vehicleMass(level.testVehicle);
    final load = deck.isEmpty
        ? 0.0
        : heaviest * kGravity / math.max(1.0, deck.length * 0.6);
    const h = 1.0 / 480;
    for (var i = 0; i < 720; i++) {
      s.accumulate(kGravity, true);
      for (final n in deck) {
        n.fy += load;
      }
      s.integrate(h, 12.0, double.maxFinite, level.gridHeight + 4.0);
    }
    s.accumulate(kGravity, true);
    s.stress();
    for (final m in s.members) {
      result[m.src.id] = m.stressRatio.clamp(0.0, 1.2);
    }
    return result;
  }
}

double vehicleMass(VehicleSpec spec) =>
    spec.weight > 10 ? spec.weight : math.max(95.0, spec.weight * 220);
