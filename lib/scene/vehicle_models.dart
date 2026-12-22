// Wild West vehicle fleet: procedural low-poly models (see docs/vehicles.md).
//
// Every model lives in its own local frame: +x forward, +y up, +z towards the
// near side of the camera, y = 0 is where the tyres touch the road and x = 0 is
// half-way between the two simulated axles. Wheel radii and wheelbases come
// straight from the simulation (lib/core/solver.dart `_buildVehicle`, times
// [kVehicleUnit]) so the tyres touch the deck and roll without slipping.
import 'dart:math' as math;

import '../core/models.dart';
import 'math3d.dart' show Vec3;
import 'mesh_data.dart';

/// World units per simulation unit (== SceneGrid.tile).
const double kVehicleUnit = 1.75;

/// Simulation (wheelbase, wheel radius, chassis height) per vehicle type, in
/// simulation units. Mirrors `_buildVehicle` in lib/core/solver.dart.
(double, double, double) vehicleSimDims(VehicleType type) => switch (type) {
  VehicleType.sports => (0.66, 0.13, 0.24),
  VehicleType.delivery => (0.76, 0.14, 0.30),
  VehicleType.truck => (0.80, 0.15, 0.31),
  VehicleType.firetruck => (0.84, 0.15, 0.32),
  VehicleType.suv => (0.72, 0.14, 0.28),
};

/// The visual models of the fleet.
enum VehicleModelKind {
  /// Open 1920s speedster (VehicleType.sports).
  roadster('Xe đua mui trần'),

  /// Old ranch pickup with a wooden bed (VehicleType.suv).
  pickup('Xe bán tải cũ'),

  /// Motorised covered wagon with a canvas bonnet (VehicleType.delivery).
  wagonTruck('Xe thồ mui bạt'),

  /// Heavy bulldog-nosed freight hauler (VehicleType.truck).
  hauler('Xe tải nặng'),

  /// Hauler loaded with TNT crates (VehicleType.truck, by name).
  tntTruck('Xe chở thuốc nổ'),

  /// Canvas-box night medicine truck (VehicleType.truck, by name).
  medicineTruck('Xe thuốc đêm'),

  /// Steam pumper fire engine (VehicleType.firetruck).
  fireEngine('Xe cứu hỏa hơi nước'),

  /// 4-6-0 steam locomotive with tender and cars (VehicleType.truck, heavy).
  locomotive('Đầu máy hơi nước');

  const VehicleModelKind(this.label);
  final String label;

  /// The simulated vehicle type this model stands in for.
  VehicleType get baseType => switch (this) {
    roadster => VehicleType.sports,
    pickup => VehicleType.suv,
    wagonTruck => VehicleType.delivery,
    hauler || tntTruck || medicineTruck || locomotive => VehicleType.truck,
    fireEngine => VehicleType.firetruck,
  };
}

/// Chooses which model draws a [VehicleSpec].
class VehicleLook {
  const VehicleLook(this.kind);
  final VehicleModelKind kind;

  /// The default model of a type.
  static VehicleLook ofType(VehicleType type) => VehicleLook(switch (type) {
    VehicleType.sports => VehicleModelKind.roadster,
    VehicleType.suv => VehicleModelKind.pickup,
    VehicleType.delivery => VehicleModelKind.wagonTruck,
    VehicleType.truck => VehicleModelKind.hauler,
    VehicleType.firetruck => VehicleModelKind.fireEngine,
  });

  static VehicleLook ofSpec(VehicleSpec spec) =>
      resolve(spec.type, name: spec.name, weight: spec.weight);

  /// [type] picks the base model; a truck is promoted to a locomotive (name
  /// "Đầu Máy…/Hơi Nước…" or mass >= 2.9), a TNT truck or a medicine truck.
  static VehicleLook resolve(
    VehicleType type, {
    String? name,
    double weight = 0.0,
  }) {
    if (type == VehicleType.truck) {
      final n = (name ?? '').toLowerCase();
      if (n.contains('đầu máy') ||
          n.contains('hơi nước') ||
          n.contains('tàu hỏa') ||
          n.contains('locomotive') ||
          weight >= 2.9) {
        return const VehicleLook(VehicleModelKind.locomotive);
      }
      if (n.contains('thuốc nổ') || n.contains('tnt')) {
        return const VehicleLook(VehicleModelKind.tntTruck);
      }
      if (n.contains('thuốc') || n.contains('y tế')) {
        return const VehicleLook(VehicleModelKind.medicineTruck);
      }
    }
    return ofType(type);
  }
}

// ---------------------------------------------------------------------------
// Palette
// ---------------------------------------------------------------------------

abstract final class VehiclePalette {
  static const int wood = 0xFF9A6A3A;
  static const int woodDark = 0xFF6A4528;
  static const int woodLight = 0xFFB98A52;
  static const int plank = 0xFFA77A47;
  static const int iron = 0xFF2B2825;
  static const int ironLight = 0xFF4A4642;
  static const int steel = 0xFF8A8D90;
  static const int brass = 0xFFC9A03C;
  static const int brassDark = 0xFF9A7428;
  static const int leather = 0xFF5E3822;
  static const int leatherDark = 0xFF3A2216;
  static const int canvas = 0xFFE2D2A8;
  static const int canvasDirty = 0xFFCDB98C;
  static const int rope = 0xFFB59A62;
  static const int glass = 0xB07FA5B4;
  static const int glassDark = 0xCC2B3A40;
  static const int rubber = 0xFF1F1D1B;
  static const int rust = 0xFF8A4B2D;
  static const int boxcarRed = 0xFF86402C;
  static const int coal = 0xFF1C1B1A;
  static const int ore = 0xFF6B625A;
  static const int tntRed = 0xFFB03A28;
  static const int white = 0xFFE8E2D2;
  static const int crossRed = 0xFFC23A2E;
  static const int hose = 0xFF4E5A3A;
  static const int gold = 0xFFD9B04A;

  // Lamps: lens colour by day and when lit.
  static const int headDay = 0xFFE6D9A8;
  static const int headLit = 0xFFFFF0B0;
  static const int tailDay = 0xFF7C2A20;
  static const int tailLit = 0xFFFF4326;
  static const int beaconDay = 0xFF9A5A22;
  static const int beaconLit = 0xFFFFB04A;
  static const int lanternDay = 0xFF6E8E96;
  static const int lanternLit = 0xFFBDF2FF;
}

// ---------------------------------------------------------------------------
// Data
// ---------------------------------------------------------------------------

enum VehicleEmitterKind {
  /// Dark smoke (locomotive stack).
  smoke,

  /// White steam (cylinders, pumper stack).
  steam,

  /// Thin exhaust puff.
  exhaust,

  /// Dust kicked up by a tyre.
  dust,

  /// Headlight cone origin (direction = forward).
  headlight,

  /// Red tail light.
  taillight,

  /// Beacon / warning lamp.
  beacon,
}

/// A point on a model that emits particles or light, in model-local space.
class VehicleEmitterDef {
  const VehicleEmitterDef(
    this.kind,
    this.x,
    this.y,
    this.z, {
    this.dirX = 0.0,
    this.dirY = 1.0,
    this.size = 0.12,
  });
  final VehicleEmitterKind kind;
  final double x, y, z;

  /// Unit direction of emission in the vehicle's x/y plane.
  final double dirX, dirY;
  final double size;
}

/// One spinning wheel (drawn on both sides: z = ±[z]).
class VehicleWheel {
  const VehicleWheel(
    this.x,
    this.r,
    this.z,
    this.mesh,
    this.spinRatio, {
    this.drive = false,
  });
  final double x;
  final double r;
  final double z;
  final MeshData mesh;

  /// Wheel angle = simulated rear wheel angle * [spinRatio] (sim radius / r).
  final double spinRatio;

  /// Driving wheel with a crank pin (steam locomotive).
  final bool drive;
}

/// A rigid piece of a vehicle: the car itself, or a tender / wagon behind it.
class VehicleSegment {
  VehicleSegment({
    required this.paint,
    required this.body,
    required this.chassis,
    required this.wheels,
    required this.decal,
    this.headLens,
    this.tailLens,
    this.beacon,
    this.minX = -1,
    this.maxX = 1,
  });

  /// Painted with the vehicle colour (sprung).
  final MeshData paint;

  /// Vertex-coloured sprung body parts (glass has alpha).
  final MeshData body;

  /// Vertex-coloured frame, axles, fenders (follows the road, not sprung).
  final MeshData chassis;

  /// Flat details pasted on the body (glass, door lines, signs); drawn with a
  /// small depth bias so they win the painter's sort against the wall.
  final MeshData decal;
  final List<VehicleWheel> wheels;

  /// Glowing lenses (emissive = 1).
  final MeshData? headLens;
  final MeshData? tailLens;
  final MeshData? beacon;
  final double minX, maxX;

  int get triangleCount =>
      paint.triCount +
      body.triCount +
      decal.triCount +
      chassis.triCount +
      (headLens?.triCount ?? 0) +
      (tailLens?.triCount ?? 0) +
      (beacon?.triCount ?? 0) +
      wheels.fold(0, (a, w) => a + w.mesh.triCount * 2);
}

/// Crank/rod linkage of a steam locomotive (animated every frame).
class VehicleLinkage {
  const VehicleLinkage({
    required this.driverX,
    required this.crankR,
    required this.axleY,
    required this.sideZ,
    required this.mainRodFrom,
    required this.rodLength,
    required this.cylinderX,
    required this.crossheadY,
  });
  final List<double> driverX;
  final double crankR;
  final double axleY;
  final double sideZ;

  /// Index into [driverX] whose crank pin drives the main rod.
  final int mainRodFrom;
  final double rodLength;
  final double cylinderX;
  final double crossheadY;
}

class VehicleModel {
  VehicleModel({
    required this.kind,
    required this.segments,
    required this.simWheelRadius,
    required this.wheelbase,
    required this.emitters,
    required this.headLamps,
    required this.beamLength,
    this.linkage,
    this.pivotX = 0.0,
    this.pivotY = 0.3,
    this.halfWidth = 0.46,
    this.cabTopY = 1.1,
    this.rearOverhang = 1.0,
    this.frontOverhang = 1.0,
  });

  final VehicleModelKind kind;
  final List<VehicleSegment> segments;

  /// Radius of the simulated wheel in world units (drives the spin ratios).
  final double simWheelRadius;
  final double wheelbase;
  final List<VehicleEmitterDef> emitters;

  /// Headlamp centres (local), used for the beam and the light emitters.
  final List<Vec3> headLamps;
  final double beamLength;
  final VehicleLinkage? linkage;
  final double pivotX, pivotY;
  final double halfWidth;
  final double cabTopY;
  final double rearOverhang, frontOverhang;

  VehicleType get baseType => kind.baseType;

  /// Triangles of the first [count] segments (spinning wheels counted twice,
  /// once per side).
  int triangles({int segmentCount = 1 << 20}) {
    var t = 0;
    for (var i = 0; i < segments.length && i < segmentCount; i++) {
      t += segments[i].triangleCount;
    }
    return t;
  }
}

// ---------------------------------------------------------------------------
// Mesh helpers
// ---------------------------------------------------------------------------

void _box(
  MeshData m,
  double x0,
  double x1,
  double y0,
  double y1,
  double z0,
  double z1,
  int c,
) => m.box(x0, x1, y0, y1, z0, z1, c);

/// Box mirrored on both sides of the vehicle (z in [z0, z1] and [-z1, -z0]).
void _boxZ2(
  MeshData m,
  double x0,
  double x1,
  double y0,
  double y1,
  double z0,
  double z1,
  int c,
) {
  m.box(x0, x1, y0, y1, z0, z1, c);
  m.box(x0, x1, y0, y1, -z1, -z0, c);
}

/// Side profile (x, y) extruded along z. The polygon must be convex.
void _side(
  MeshData m,
  List<(double, double)> poly,
  double z0,
  double z1,
  int c,
) => m.extrude(poly, z0, z1, (u, v, w) => Vec3(u, v, w), c);

void _cylX(
  MeshData m,
  double x0,
  double x1,
  double y,
  double z,
  double r,
  int sides,
  int c, {
  double? r1,
}) => m.tube(
  [Vec3(x0, y, z), Vec3(x1, y, z)],
  [r, r1 ?? r],
  sides,
  caps: true,
  color: c,
);

void _cylY(
  MeshData m,
  double x,
  double y0,
  double y1,
  double z,
  double r,
  int sides,
  int c, {
  double? r1,
}) => m.tube(
  [Vec3(x, y0, z), Vec3(x, y1, z)],
  [r, r1 ?? r],
  sides,
  caps: true,
  color: c,
);

void _cylZ(
  MeshData m,
  double x,
  double y,
  double z0,
  double z1,
  double r,
  int sides,
  int c,
) => m.tube(
  [Vec3(x, y, z0), Vec3(x, y, z1)],
  [r, r],
  sides,
  caps: true,
  color: c,
);

void _stick(MeshData m, Vec3 a, Vec3 b, double half, int c) =>
    m.stick(a, b, half, color: c);

/// A flat quad visible from both sides.
void _quad2(MeshData m, Vec3 a, Vec3 b, Vec3 c, Vec3 d, int color) {
  final ux = b.x - a.x, uy = b.y - a.y, uz = b.z - a.z;
  final vx = d.x - a.x, vy = d.y - a.y, vz = d.z - a.z;
  final n = Vec3(uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx);
  final k = Vec3(-n.x, -n.y, -n.z);
  m.tri(a, b, c, n, color);
  m.tri(a, c, d, n, color);
  m.tri(a, b, c, k, color);
  m.tri(a, c, d, k, color);
}

/// Window / panel quad pasted onto a side wall (z = const), both sides.
void _panelZ(
  MeshData m,
  double x0,
  double x1,
  double y0,
  double y1,
  double z,
  int c,
) {
  m.quad(
    Vec3(x0, y0, z),
    Vec3(x1, y0, z),
    Vec3(x1, y1, z),
    Vec3(x0, y1, z),
    Vec3(0, 0, z - (z >= 0 ? 5.0 : -5.0)),
    c,
  );
}

/// Panel pasted onto a rear (dir -1) or front (dir +1) wall at x.
void _panelX(
  MeshData m,
  double x,
  double y0,
  double y1,
  double z0,
  double z1,
  double dir,
  int c,
) {
  m.quad(
    Vec3(x, y0, z0),
    Vec3(x, y0, z1),
    Vec3(x, y1, z1),
    Vec3(x, y1, z0),
    Vec3(x - dir * 5.0, (y0 + y1) / 2, (z0 + z1) / 2),
    c,
  );
}

/// Arch (mud guard / splasher) over a wheel centred at (cx, cy).
void _arch(
  MeshData m,
  double cx,
  double cy,
  double rIn,
  double rOut,
  double a0,
  double a1,
  double z0,
  double z1,
  int c, {
  int steps = 6,
}) {
  final centre = Vec3(cx, cy, (z0 + z1) / 2);
  for (var i = 0; i < steps; i++) {
    final t0 = a0 + (a1 - a0) * i / steps;
    final t1 = a0 + (a1 - a0) * (i + 1) / steps;
    final c0 = math.cos(t0), s0 = math.sin(t0);
    final c1 = math.cos(t1), s1 = math.sin(t1);
    // Outer surface (normal away from the wheel).
    m.quad(
      Vec3(cx + rOut * c0, cy + rOut * s0, z0),
      Vec3(cx + rOut * c1, cy + rOut * s1, z0),
      Vec3(cx + rOut * c1, cy + rOut * s1, z1),
      Vec3(cx + rOut * c0, cy + rOut * s0, z1),
      centre,
      c,
    );
    // Inner surface (normal towards the wheel).
    final inner = Vec3(
      cx + rIn * math.cos((t0 + t1) / 2) * 3 - cx * 2,
      cy + rIn * math.sin((t0 + t1) / 2) * 3 - cy * 2,
      (z0 + z1) / 2,
    );
    m.quad(
      Vec3(cx + rIn * c0, cy + rIn * s0, z0),
      Vec3(cx + rIn * c1, cy + rIn * s1, z0),
      Vec3(cx + rIn * c1, cy + rIn * s1, z1),
      Vec3(cx + rIn * c0, cy + rIn * s0, z1),
      inner,
      c,
    );
  }
}

/// Fender pair (both sides) over the wheel at x = [cx].
void _fenders(
  MeshData m,
  double cx,
  double r,
  double zIn,
  double zOut,
  int c, {
  double from = 0.38,
  double to = 2.76,
  int steps = 6,
}) {
  for (final sign in [-1.0, 1.0]) {
    final za = sign * zIn, zb = sign * zOut;
    _arch(
      m,
      cx,
      r,
      r + 0.035,
      r + 0.06,
      from,
      to,
      math.min(za, zb),
      math.max(za, zb),
      c,
      steps: steps,
    );
  }
}

void _halfDisc(
  MeshData m,
  double x,
  double cy,
  double rz,
  double ry,
  int steps,
  int c,
  double outX,
) {
  final centre = Vec3(x, cy, 0);
  for (var i = 0; i < steps; i++) {
    final a0 = math.pi * i / steps;
    final a1 = math.pi * (i + 1) / steps;
    m.tri(
      centre,
      Vec3(x, cy + ry * math.sin(a0), rz * math.cos(a0)),
      Vec3(x, cy + ry * math.sin(a1), rz * math.cos(a1)),
      Vec3(outX, 0, 0),
      c,
    );
  }
}

/// Half-cylinder canvas cover along x with elliptical section.
void _canvasCover(
  MeshData m,
  double x0,
  double x1,
  double cy,
  double rz,
  double ry,
  int steps,
  int c,
) {
  for (var i = 0; i < steps; i++) {
    final a0 = math.pi * i / steps;
    final a1 = math.pi * (i + 1) / steps;
    final mid = Vec3((x0 + x1) / 2, cy, 0);
    m.quad(
      Vec3(x0, cy + ry * math.sin(a0), rz * math.cos(a0)),
      Vec3(x1, cy + ry * math.sin(a0), rz * math.cos(a0)),
      Vec3(x1, cy + ry * math.sin(a1), rz * math.cos(a1)),
      Vec3(x0, cy + ry * math.sin(a1), rz * math.cos(a1)),
      mid,
      c,
    );
  }
}

void _bow(
  MeshData m,
  double x,
  double cy,
  double rz,
  double ry,
  int steps,
  int c, {
  double w = 0.035,
}) {
  for (var i = 0; i < steps; i++) {
    final a0 = math.pi * i / steps;
    final a1 = math.pi * (i + 1) / steps;
    final p0 = Vec3(
      x,
      cy + (ry + 0.012) * math.sin(a0),
      (rz + 0.012) * math.cos(a0),
    );
    final p1 = Vec3(
      x,
      cy + (ry + 0.012) * math.sin(a1),
      (rz + 0.012) * math.cos(a1),
    );
    m.quad(
      Vec3(x - w, p0.y, p0.z),
      Vec3(x + w, p0.y, p0.z),
      Vec3(x + w, p1.y, p1.z),
      Vec3(x - w, p1.y, p1.z),
      Vec3(x, cy, 0),
      c,
    );
  }
}

// ---------------------------------------------------------------------------
// Wheels
// ---------------------------------------------------------------------------

class _WheelSpec {
  const _WheelSpec({
    required this.r,
    required this.width,
    this.segs = 10,
    this.spokes = 8,
    this.tire = VehiclePalette.iron,
    this.rim = VehiclePalette.wood,
    this.spoke = VehiclePalette.woodLight,
    this.hub = VehiclePalette.brass,
    this.counterweight = false,
    this.crankPin = false,
  });
  final double r;
  final double width;
  final int segs;
  final int spokes;
  final int tire;
  final int rim;
  final int spoke;
  final int hub;
  final bool counterweight;
  final bool crankPin;

  @override
  bool operator ==(Object o) =>
      o is _WheelSpec &&
      (o.r * 1000).round() == (r * 1000).round() &&
      (o.width * 1000).round() == (width * 1000).round() &&
      o.segs == segs &&
      o.spokes == spokes &&
      o.tire == tire &&
      o.rim == rim &&
      o.spoke == spoke &&
      o.hub == hub &&
      o.counterweight == counterweight &&
      o.crankPin == crankPin;

  @override
  int get hashCode => Object.hash(
    (r * 1000).round(),
    (width * 1000).round(),
    segs,
    spokes,
    tire,
    rim,
    spoke,
    hub,
    counterweight,
    crankPin,
  );
}

final Map<_WheelSpec, MeshData> _wheelCache = {};

/// Spoked wheel in the XY plane (axis z), crank pin at angle 0 when requested.
MeshData _wheel(_WheelSpec s) => _wheelCache.putIfAbsent(s, () {
  final m = MeshData();
  final r = s.r;
  final hw = s.width / 2;
  Vec3 p(double rr, double a, double z) =>
      Vec3(rr * math.cos(a), rr * math.sin(a), z);
  final inner = r * 0.70;
  for (var i = 0; i < s.segs; i++) {
    final a0 = i * kTau / s.segs;
    final a1 = (i + 1) * kTau / s.segs;
    // Tyre tread (iron band).
    m.quad(
      p(r, a0, -hw),
      p(r, a1, -hw),
      p(r, a1, hw),
      p(r, a0, hw),
      Vec3.zero,
      s.tire,
    );
    // Wooden felloe on each face, set slightly inside the tread.
    for (final sign in [-1.0, 1.0]) {
      final z = sign * hw * 0.82;
      m.quad(
        p(inner, a0, z),
        p(r * 0.97, a0, z),
        p(r * 0.97, a1, z),
        p(inner, a1, z),
        Vec3(0, 0, -sign * 10),
        s.rim,
      );
    }
  }
  // Spokes: one flat board per face, facing outwards.
  final sw = math.max(0.012, r * 0.085);
  for (var k = 0; k < s.spokes; k++) {
    final a = k * kTau / s.spokes + 0.2;
    final d = Vec3(math.cos(a), math.sin(a), 0);
    final n = Vec3(-math.sin(a), math.cos(a), 0);
    for (final sign in [-1.0, 1.0]) {
      final z = sign * hw * 0.55;
      final r0 = r * 0.14, r1 = r * 0.74;
      m.quad(
        Vec3(d.x * r0 - n.x * sw, d.y * r0 - n.y * sw, z),
        Vec3(d.x * r1 - n.x * sw * 0.8, d.y * r1 - n.y * sw * 0.8, z),
        Vec3(d.x * r1 + n.x * sw * 0.8, d.y * r1 + n.y * sw * 0.8, z),
        Vec3(d.x * r0 + n.x * sw, d.y * r0 + n.y * sw, z),
        Vec3(d.x * r0, d.y * r0, z - sign * 5.0),
        s.spoke,
      );
    }
  }
  // Hub.
  m.tube(
    [Vec3(0, 0, -hw * 1.1), Vec3(0, 0, hw * 1.1)],
    [r * 0.17, r * 0.17],
    6,
    caps: true,
    color: s.hub,
  );
  if (s.counterweight) {
    // Balance weight opposite the crank pin: a thick sector.
    for (final sign in [-1.0, 1.0]) {
      final z = sign * hw * 0.62;
      final from = Vec3(0, 0, -sign * 10);
      for (var i = 0; i < 3; i++) {
        final a0 = math.pi - 0.62 + i * 0.41;
        final a1 = a0 + 0.41;
        m.quad(
          p(r * 0.18, a0, z),
          p(r * 0.68, a0, z),
          p(r * 0.68, a1, z),
          p(r * 0.18, a1, z),
          from,
          VehiclePalette.ironLight,
        );
      }
    }
  }
  if (s.crankPin) {
    for (final sign in [-1.0, 1.0]) {
      m.tube(
        [
          Vec3(r * 0.36, 0, sign * hw * 0.9),
          Vec3(r * 0.36, 0, sign * hw * 1.9),
        ],
        [r * 0.075, r * 0.075],
        5,
        caps: true,
        color: VehiclePalette.brassDark,
      );
    }
  }
  m.pack();
  return m;
});

// ---------------------------------------------------------------------------
// Model assembly
// ---------------------------------------------------------------------------

class _Parts {
  final MeshData paint = MeshData();
  final MeshData body = MeshData();
  final MeshData chassis = MeshData();
  final MeshData decal = MeshData();
  // Lenses glow (MeshData.emissive, docs/props-emissive.md); the renderer
  // draws them unlit with a night-blended colour.
  final MeshData head = MeshData()
    ..meshEmissive = 1.0
    ..emissiveColor = VehiclePalette.headLit;
  final MeshData tail = MeshData()
    ..meshEmissive = 1.0
    ..emissiveColor = VehiclePalette.tailLit;
  final MeshData beacon = MeshData()
    ..meshEmissive = 1.0
    ..emissiveColor = VehiclePalette.beaconLit;
  final List<VehicleWheel> wheels = [];

  /// A lamp lens: short cylinder along x, facing `dir` (+1 forward, -1 back).
  void headLens(double x, double y, double z, double r, double dir) {
    _cylX(head, x, x + 0.012 * dir, y, z, r, 6, VehiclePalette.headDay);
  }

  void tailLens(double x, double y, double z, double r, double dir) {
    _cylX(tail, x, x + 0.012 * dir, y, z, r, 5, VehiclePalette.tailDay);
  }

  VehicleSegment build({double minX = -1, double maxX = 1}) {
    for (final m in [paint, body, chassis, decal, head, tail, beacon]) {
      m.pack();
    }
    return VehicleSegment(
      paint: paint,
      body: body,
      chassis: chassis,
      decal: decal,
      wheels: wheels,
      headLens: head.triCount > 0 ? head : null,
      tailLens: tail.triCount > 0 ? tail : null,
      beacon: beacon.triCount > 0 ? beacon : null,
      minX: minX,
      maxX: maxX,
    );
  }
}

/// Spoked wheel specs by vehicle (low detail halves segments and spokes).
_WheelSpec _carWheel(double r, bool detail, {int spokes = 8, int? rim}) =>
    _WheelSpec(
      r: r,
      width: 0.075,
      segs: detail ? 10 : 8,
      spokes: detail ? spokes : math.max(4, spokes ~/ 2),
      rim: rim ?? VehiclePalette.wood,
    );

final Map<(VehicleModelKind, bool), VehicleModel> _models = {};

/// Builds (once) the model of [kind]. [detail] false gives the low-quality
/// variant (fewer wheel facets, no small trim).
VehicleModel vehicleModel(VehicleModelKind kind, {bool detail = true}) =>
    _models.putIfAbsent((kind, detail), () => _build(kind, detail));

VehicleModel _build(VehicleModelKind kind, bool d) => switch (kind) {
  VehicleModelKind.roadster => _buildRoadster(d),
  VehicleModelKind.pickup => _buildPickup(d),
  VehicleModelKind.wagonTruck => _buildWagonTruck(d),
  VehicleModelKind.hauler => _buildHauler(d, _Cargo.barrels),
  VehicleModelKind.tntTruck => _buildHauler(d, _Cargo.tnt),
  VehicleModelKind.medicineTruck => _buildMedicine(d),
  VehicleModelKind.fireEngine => _buildFireEngine(d),
  VehicleModelKind.locomotive => _buildLocomotive(d),
};

// Frame, axles and leaf springs shared by the road vehicles.
void _runningGear(
  _Parts p, {
  required double a,
  required double r,
  required double x0,
  required double x1,
  required double railTop,
  required double hz,
  bool detail = true,
}) {
  // Two frame rails.
  _boxZ2(
    p.chassis,
    x0,
    x1,
    railTop - 0.085,
    railTop,
    0.17,
    0.25,
    VehiclePalette.ironLight,
  );
  _box(
    p.chassis,
    x0 + 0.05,
    x1 - 0.05,
    railTop - 0.07,
    railTop - 0.02,
    -0.17,
    0.17,
    VehiclePalette.iron,
  );
  for (final ax in [-a, a]) {
    _cylZ(p.chassis, ax, r, -hz, hz, 0.026, 6, VehiclePalette.iron);
    if (detail) {
      _box(
        p.chassis,
        ax - 0.2,
        ax + 0.2,
        r + 0.03,
        r + 0.05,
        -0.31,
        -0.25,
        VehiclePalette.iron,
      );
      _box(
        p.chassis,
        ax - 0.2,
        ax + 0.2,
        r + 0.03,
        r + 0.05,
        0.25,
        0.31,
        VehiclePalette.iron,
      );
    }
  }
}

void _carWheels(
  _Parts p,
  double a,
  double r,
  double hz,
  bool d, {
  int spokes = 8,
}) {
  final mesh = _wheel(_carWheel(r, d, spokes: spokes));
  p.wheels
    ..add(VehicleWheel(-a, r, hz, mesh, 1.0))
    ..add(VehicleWheel(a, r, hz, mesh, 1.0));
}

List<VehicleEmitterDef> _roadEmitters({
  required double a,
  required double hz,
  required double r,
  required List<VehicleEmitterDef> extra,
}) => [
  VehicleEmitterDef(
    VehicleEmitterKind.dust,
    -a,
    0.03,
    hz,
    dirX: -0.8,
    dirY: 0.5,
  ),
  VehicleEmitterDef(
    VehicleEmitterKind.dust,
    -a,
    0.03,
    -hz,
    dirX: -0.8,
    dirY: 0.5,
  ),
  ...extra,
];

// ---------------------------------------------------------------------------
// Roadster
// ---------------------------------------------------------------------------

VehicleModel _buildRoadster(bool d) {
  const wb = 0.66 * kVehicleUnit, r = 0.13 * kVehicleUnit;
  const a = wb / 2;
  final p = _Parts();
  _runningGear(
    p,
    a: a,
    r: r,
    x0: -1.0,
    x1: 1.0,
    railTop: 0.30,
    hz: 0.44,
    detail: d,
  );
  _carWheels(p, a, r, 0.44, d, spokes: 10);
  for (final ax in [-a, a]) {
    _fenders(
      p.chassis,
      ax,
      r,
      0.36,
      0.53,
      VehiclePalette.iron,
      from: ax > 0 ? 0.25 : 0.4,
      to: ax > 0 ? 2.75 : 2.9,
    );
  }
  // Running boards.
  _boxZ2(
    p.chassis,
    -0.42,
    0.42,
    0.33,
    0.36,
    0.34,
    0.52,
    VehiclePalette.woodDark,
  );

  // Body shell (painted).
  _side(
    p.paint,
    const [
      (-1.02, 0.31),
      (-1.07, 0.5),
      (-0.82, 0.65),
      (0.30, 0.65),
      (0.34, 0.31),
    ],
    -0.34,
    0.34,
    0,
  );
  _side(
    p.paint,
    const [(0.30, 0.46), (1.04, 0.46), (1.04, 0.76), (0.30, 0.79)],
    -0.28,
    0.28,
    0,
  );
  _box(p.paint, 0.2, 0.36, 0.62, 0.74, -0.31, 0.31, 0);
  // Cockpit.
  _box(
    p.body,
    -0.58,
    0.2,
    0.645,
    0.655,
    -0.27,
    0.27,
    VehiclePalette.leatherDark,
  );
  _box(p.body, -0.52, -0.12, 0.655, 0.72, -0.25, 0.25, VehiclePalette.leather);
  _box(p.body, -0.6, -0.5, 0.655, 0.96, -0.25, 0.25, VehiclePalette.leather);
  // Steering column & wheel.
  _stick(
    p.body,
    const Vec3(0.2, 0.70, 0),
    const Vec3(0.07, 0.86, 0),
    0.012,
    VehiclePalette.iron,
  );
  _cylY(p.body, 0.06, 0.855, 0.865, 0, 0.07, 8, VehiclePalette.woodDark);
  // Windscreen.
  _quad2(
    p.decal,
    const Vec3(0.30, 0.74, -0.27),
    const Vec3(0.30, 0.74, 0.27),
    const Vec3(0.25, 0.97, 0.27),
    const Vec3(0.25, 0.97, -0.27),
    VehiclePalette.glass,
  );
  _boxZ2(p.body, 0.235, 0.265, 0.72, 0.98, 0.265, 0.29, VehiclePalette.brass);
  _box(p.body, 0.235, 0.265, 0.95, 0.98, -0.29, 0.29, VehiclePalette.brass);
  // Radiator and lamps.
  _box(p.body, 1.04, 1.075, 0.46, 0.78, -0.2, 0.2, VehiclePalette.brass);
  _box(p.body, 1.075, 1.085, 0.5, 0.74, -0.15, 0.15, VehiclePalette.iron);
  _box(p.body, 1.0, 1.1, 0.78, 0.82, -0.04, 0.04, VehiclePalette.brass);
  for (final z in [-0.3, 0.3]) {
    _cylX(p.body, 0.92, 1.0, 0.78, z, 0.075, 8, VehiclePalette.brass);
    _stick(
      p.body,
      Vec3(0.9, 0.55, z),
      Vec3(0.94, 0.73, z),
      0.012,
      VehiclePalette.iron,
    );
    p.headLens(1.0, 0.78, z, 0.062, 1);
    p.tailLens(-1.075, 0.52, z * 0.7, 0.035, -1);
  }
  if (d) {
    // Exhaust pipes and hood louvres.
    for (final z in [-0.4, 0.4]) {
      _cylX(p.body, -0.15, 0.62, 0.38, z, 0.022, 5, VehiclePalette.steel);
    }
    for (final z in [-0.285, 0.285]) {
      for (var i = 0; i < 4; i++) {
        _box(
          p.body,
          0.48 + i * 0.12,
          0.5 + i * 0.12,
          0.54,
          0.7,
          z - 0.004,
          z + 0.004,
          VehiclePalette.iron,
        );
      }
    }
    // Spare tyre at the tail.
    _cylX(p.body, -1.14, -1.07, 0.6, 0, 0.14, 8, VehiclePalette.rubber);
  }
  return VehicleModel(
    kind: VehicleModelKind.roadster,
    segments: [p.build(minX: -1.1, maxX: 1.1)],
    simWheelRadius: r,
    wheelbase: wb,
    headLamps: const [Vec3(1.0, 0.78, -0.3), Vec3(1.0, 0.78, 0.3)],
    beamLength: 2.2,
    halfWidth: 0.5,
    cabTopY: 0.98,
    pivotY: 0.3,
    rearOverhang: 1.1,
    frontOverhang: 1.1,
    emitters: _roadEmitters(
      a: a,
      hz: 0.44,
      r: r,
      extra: const [
        VehicleEmitterDef(
          VehicleEmitterKind.exhaust,
          -1.08,
          0.36,
          0.32,
          dirX: -1,
          dirY: 0.1,
          size: 0.05,
        ),
        VehicleEmitterDef(
          VehicleEmitterKind.headlight,
          1.02,
          0.78,
          0,
          dirX: 1,
          dirY: -0.12,
        ),
        VehicleEmitterDef(
          VehicleEmitterKind.taillight,
          -1.08,
          0.52,
          0,
          dirX: -1,
          dirY: 0,
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Pickup
// ---------------------------------------------------------------------------

VehicleModel _buildPickup(bool d) {
  const wb = 0.72 * kVehicleUnit, r = 0.14 * kVehicleUnit;
  const a = wb / 2;
  final p = _Parts();
  _runningGear(
    p,
    a: a,
    r: r,
    x0: -1.2,
    x1: 1.1,
    railTop: 0.35,
    hz: 0.45,
    detail: d,
  );
  _carWheels(p, a, r, 0.45, d);
  _fenders(
    p.chassis,
    a,
    r,
    0.34,
    0.52,
    VehiclePalette.iron,
    from: 0.3,
    to: 2.84,
  );
  _fenders(
    p.chassis,
    -a,
    r,
    0.38,
    0.52,
    VehiclePalette.iron,
    from: 0.2,
    to: 2.94,
  );
  _boxZ2(
    p.chassis,
    -0.5,
    0.3,
    0.355,
    0.385,
    0.37,
    0.5,
    VehiclePalette.woodDark,
  );

  // Cab (convex profile) and hood.
  _side(
    p.paint,
    const [
      (-0.52, 0.38),
      (0.28, 0.38),
      (0.28, 0.9),
      (0.12, 1.12),
      (-0.45, 1.12),
      (-0.52, 1.0),
    ],
    -0.37,
    0.37,
    0,
  );
  _side(
    p.paint,
    const [(0.28, 0.47), (1.08, 0.47), (1.08, 0.82), (0.28, 0.9)],
    -0.29,
    0.29,
    0,
  );
  _box(
    p.body,
    -0.6,
    0.34,
    1.12,
    1.15,
    -0.41,
    0.41,
    VehiclePalette.woodDark,
  ); // roof visor
  // Windows and doors.
  for (final z in [-0.372, 0.372]) {
    _panelZ(p.decal, -0.4, 0.14, 0.72, 1.07, z, VehiclePalette.glass);
    _panelZ(p.decal, 0.145, 0.15, 0.4, 1.0, z, VehiclePalette.iron);
    _panelZ(p.decal, -0.41, -0.4, 0.4, 1.0, z, VehiclePalette.iron);
  }
  _quad2(
    p.decal,
    const Vec3(0.285, 0.92, -0.3),
    const Vec3(0.285, 0.92, 0.3),
    const Vec3(0.135, 1.09, 0.3),
    const Vec3(0.135, 1.09, -0.3),
    VehiclePalette.glass,
  );
  _quad2(
    p.decal,
    const Vec3(-0.521, 0.75, -0.24),
    const Vec3(-0.521, 0.75, 0.24),
    const Vec3(-0.521, 1.04, 0.24),
    const Vec3(-0.521, 1.04, -0.24),
    VehiclePalette.glassDark,
  );
  // Grille and lamps.
  _box(p.body, 1.08, 1.115, 0.49, 0.81, -0.23, 0.23, VehiclePalette.brass);
  _box(p.body, 1.115, 1.125, 0.53, 0.77, -0.18, 0.18, VehiclePalette.iron);
  if (d) {
    for (var i = -2; i <= 2; i++) {
      _box(
        p.body,
        1.125,
        1.135,
        0.53,
        0.77,
        i * 0.07 - 0.006,
        i * 0.07 + 0.006,
        VehiclePalette.brass,
      );
    }
  }
  for (final z in [-0.36, 0.36]) {
    _cylX(p.body, 0.96, 1.04, 0.69, z, 0.07, 8, VehiclePalette.brass);
    p.headLens(1.04, 0.69, z, 0.058, 1);
  }
  // Wooden bed.
  _box(p.body, -1.18, -0.54, 0.35, 0.4, -0.4, 0.4, VehiclePalette.wood);
  _boxZ2(p.body, -1.18, -0.54, 0.4, 0.68, 0.37, 0.41, VehiclePalette.plank);
  _box(p.body, -0.58, -0.54, 0.4, 0.8, -0.4, 0.4, VehiclePalette.plank);
  _box(p.body, -1.2, -1.17, 0.4, 0.64, -0.4, 0.4, VehiclePalette.woodDark);
  if (d) {
    for (final z in [-0.412, 0.412]) {
      for (final y in [0.47, 0.57]) {
        _panelZ(
          p.decal,
          -1.18,
          -0.54,
          y,
          y + 0.012,
          z,
          VehiclePalette.woodDark,
        );
      }
    }
  }
  // Cargo: two barrels and a crate.
  for (final z in [-0.17, 0.17]) {
    _cylY(p.body, -0.88, 0.4, 0.74, z, 0.13, 8, VehiclePalette.woodLight);
    _cylY(p.body, -0.88, 0.5, 0.53, z, 0.138, 8, VehiclePalette.iron);
  }
  _box(p.body, -1.12, -0.95, 0.4, 0.58, -0.17, 0.17, VehiclePalette.woodDark);
  p.tailLens(-1.2, 0.48, -0.32, 0.035, -1);
  p.tailLens(-1.2, 0.48, 0.32, 0.035, -1);
  return VehicleModel(
    kind: VehicleModelKind.pickup,
    segments: [p.build(minX: -1.2, maxX: 1.15)],
    simWheelRadius: r,
    wheelbase: wb,
    headLamps: const [Vec3(1.04, 0.69, -0.36), Vec3(1.04, 0.69, 0.36)],
    beamLength: 2.4,
    halfWidth: 0.5,
    cabTopY: 1.15,
    pivotY: 0.35,
    rearOverhang: 1.2,
    frontOverhang: 1.15,
    emitters: _roadEmitters(
      a: a,
      hz: 0.45,
      r: r,
      extra: const [
        VehicleEmitterDef(
          VehicleEmitterKind.exhaust,
          -1.2,
          0.3,
          0.2,
          dirX: -1,
          dirY: 0.1,
          size: 0.05,
        ),
        VehicleEmitterDef(
          VehicleEmitterKind.headlight,
          1.05,
          0.69,
          0,
          dirX: 1,
          dirY: -0.12,
        ),
        VehicleEmitterDef(
          VehicleEmitterKind.taillight,
          -1.2,
          0.48,
          0,
          dirX: -1,
          dirY: 0,
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Motorised covered wagon (delivery)
// ---------------------------------------------------------------------------

VehicleModel _buildWagonTruck(bool d) {
  const wb = 0.76 * kVehicleUnit, r = 0.14 * kVehicleUnit;
  const a = wb / 2;
  final p = _Parts();
  _runningGear(
    p,
    a: a,
    r: r,
    x0: -1.42,
    x1: 1.12,
    railTop: 0.36,
    hz: 0.46,
    detail: d,
  );
  _carWheels(p, a, r, 0.46, d, spokes: 12);
  _fenders(
    p.chassis,
    a,
    r,
    0.36,
    0.53,
    VehiclePalette.iron,
    from: 0.2,
    to: 2.9,
  );
  _boxZ2(
    p.chassis,
    0.0,
    0.5,
    0.365,
    0.395,
    0.38,
    0.52,
    VehiclePalette.woodDark,
  );
  // Hood and cowl.
  _side(
    p.paint,
    const [(0.42, 0.47), (1.1, 0.47), (1.1, 0.8), (0.42, 0.86)],
    -0.27,
    0.27,
    0,
  );
  _box(p.paint, 0.3, 0.46, 0.4, 0.9, -0.36, 0.36, 0);
  // Radiator and lamps.
  _box(p.body, 1.1, 1.135, 0.5, 0.8, -0.21, 0.21, VehiclePalette.brass);
  _box(p.body, 1.135, 1.145, 0.54, 0.76, -0.16, 0.16, VehiclePalette.iron);
  for (final z in [-0.34, 0.34]) {
    _cylX(p.body, 0.98, 1.06, 0.8, z, 0.075, 8, VehiclePalette.brass);
    _stick(
      p.body,
      Vec3(0.94, 0.56, z),
      Vec3(0.98, 0.78, z),
      0.012,
      VehiclePalette.iron,
    );
    p.headLens(1.06, 0.8, z, 0.06, 1);
  }
  // Driver's platform: bench, windscreen frame and canvas roof.
  _box(p.body, -0.12, 0.34, 0.36, 0.42, -0.4, 0.4, VehiclePalette.wood);
  _box(p.body, -0.08, 0.1, 0.42, 0.56, -0.3, 0.3, VehiclePalette.leather);
  _box(p.body, -0.1, -0.04, 0.56, 0.88, -0.3, 0.3, VehiclePalette.leather);
  _stick(
    p.body,
    const Vec3(0.3, 0.66, 0),
    const Vec3(0.2, 0.84, 0),
    0.012,
    VehiclePalette.iron,
  );
  _cylY(p.body, 0.19, 0.84, 0.855, 0, 0.065, 8, VehiclePalette.woodDark);
  for (final z in [-0.38, 0.38]) {
    _stick(
      p.body,
      Vec3(0.36, 0.46, z),
      Vec3(0.36, 1.2, z),
      0.014,
      VehiclePalette.woodDark,
    );
    _stick(
      p.body,
      Vec3(-0.12, 0.44, z),
      Vec3(-0.12, 1.2, z),
      0.014,
      VehiclePalette.woodDark,
    );
  }
  _box(p.body, -0.18, 0.44, 1.2, 1.24, -0.44, 0.44, VehiclePalette.canvas);
  _quad2(
    p.decal,
    const Vec3(0.34, 0.9, -0.36),
    const Vec3(0.34, 0.9, 0.36),
    const Vec3(0.34, 1.17, 0.36),
    const Vec3(0.34, 1.17, -0.36),
    VehiclePalette.glass,
  );
  // Wagon box.
  _box(p.body, -1.42, -0.14, 0.4, 0.45, -0.47, 0.47, VehiclePalette.wood);
  _boxZ2(p.body, -1.42, -0.14, 0.45, 0.72, 0.44, 0.48, VehiclePalette.plank);
  _boxZ2(p.body, -1.42, -0.14, 0.7, 0.74, 0.43, 0.49, VehiclePalette.woodDark);
  _box(p.body, -0.17, -0.14, 0.45, 0.72, -0.47, 0.47, VehiclePalette.plank);
  if (d) {
    for (var i = 0; i < 4; i++) {
      final x = -1.36 + i * 0.36;
      _boxZ2(p.body, x, x + 0.03, 0.4, 0.74, 0.475, 0.49, VehiclePalette.iron);
    }
  }
  // Canvas bonnet over bows.
  const cy = 0.72;
  _canvasCover(p.body, -1.4, -0.16, cy, 0.455, 0.5, 7, VehiclePalette.canvas);
  for (final x in [-1.38, -1.0, -0.62, -0.2]) {
    _bow(p.body, x, cy, 0.455, 0.5, 7, VehiclePalette.woodDark);
  }
  _halfDisc(p.body, -1.4, cy, 0.455, 0.5, 8, VehiclePalette.leatherDark, -1);
  _halfDisc(p.body, -0.159, cy, 0.455, 0.5, 8, VehiclePalette.canvasDirty, 1);
  // Water keg and lantern.
  _cylX(p.body, -1.3, -1.0, 0.5, 0.55, 0.1, 8, VehiclePalette.woodLight);
  _cylX(p.body, -1.26, -1.22, 0.5, 0.55, 0.106, 8, VehiclePalette.iron);
  _cylX(p.body, -1.08, -1.04, 0.5, 0.55, 0.106, 8, VehiclePalette.iron);
  _stick(
    p.body,
    const Vec3(-1.45, 0.78, 0.36),
    const Vec3(-1.45, 0.62, 0.36),
    0.01,
    VehiclePalette.iron,
  );
  p.tailLens(-1.46, 0.56, 0.36, 0.05, -1);
  return VehicleModel(
    kind: VehicleModelKind.wagonTruck,
    segments: [p.build(minX: -1.46, maxX: 1.15)],
    simWheelRadius: r,
    wheelbase: wb,
    headLamps: const [Vec3(1.06, 0.8, -0.34), Vec3(1.06, 0.8, 0.34)],
    beamLength: 2.4,
    halfWidth: 0.52,
    cabTopY: 1.24,
    pivotY: 0.36,
    rearOverhang: 1.46,
    frontOverhang: 1.15,
    emitters: _roadEmitters(
      a: a,
      hz: 0.46,
      r: r,
      extra: const [
        VehicleEmitterDef(
          VehicleEmitterKind.exhaust,
          0.4,
          0.3,
          0.3,
          dirX: 0,
          dirY: -0.4,
          size: 0.05,
        ),
        VehicleEmitterDef(
          VehicleEmitterKind.headlight,
          1.07,
          0.8,
          0,
          dirX: 1,
          dirY: -0.12,
        ),
        VehicleEmitterDef(
          VehicleEmitterKind.taillight,
          -1.46,
          0.56,
          0.36,
          dirX: -1,
          dirY: 0,
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Heavy hauler (+TNT variant) and medicine truck
// ---------------------------------------------------------------------------

enum _Cargo { barrels, tnt }

void _heavyChassis(_Parts p, double a, double r, bool d) {
  _runningGear(
    p,
    a: a,
    r: r,
    x0: -1.55,
    x1: 1.25,
    railTop: 0.4,
    hz: 0.47,
    detail: d,
  );
  _carWheels(p, a, r, 0.47, d, spokes: 10);
  _fenders(
    p.chassis,
    a,
    r,
    0.37,
    0.55,
    VehiclePalette.iron,
    from: 0.2,
    to: 2.9,
  );
  _boxZ2(p.chassis, -0.5, 0.25, 0.4, 0.43, 0.4, 0.53, VehiclePalette.woodDark);
  // Rear dual-wheel hint: a second tyre band inside.
  _boxZ2(
    p.chassis,
    -a - 0.16,
    -a + 0.16,
    r * 2 + 0.01,
    r * 2 + 0.05,
    0.3,
    0.5,
    VehiclePalette.iron,
  );
}

/// Bulldog-nosed hood and cab shared by the haulers.
void _haulerFront(_Parts p, bool d, {required int lampSides}) {
  _side(
    p.paint,
    const [(0.2, 0.47), (1.2, 0.47), (1.2, 0.92), (0.2, 1.0)],
    -0.28,
    0.28,
    0,
  );
  _side(
    p.paint,
    const [(-0.58, 0.42), (0.2, 0.42), (0.2, 1.18), (-0.58, 1.18)],
    -0.39,
    0.39,
    0,
  );
  _box(p.body, -0.68, 0.32, 1.18, 1.22, -0.45, 0.45, VehiclePalette.woodDark);
  for (final z in [-0.392, 0.392]) {
    _panelZ(p.decal, -0.46, 0.12, 0.74, 1.12, z, VehiclePalette.glassDark);
    _panelZ(p.decal, 0.12, 0.125, 0.42, 1.14, z, VehiclePalette.iron);
  }
  _quad2(
    p.decal,
    const Vec3(0.201, 0.74, -0.33),
    const Vec3(0.201, 0.74, 0.33),
    const Vec3(0.201, 1.12, 0.33),
    const Vec3(0.201, 1.12, -0.33),
    VehiclePalette.glass,
  );
  // Nose and radiator.
  _box(p.body, 1.2, 1.245, 0.5, 0.9, -0.21, 0.21, VehiclePalette.brassDark);
  _box(p.body, 1.245, 1.255, 0.55, 0.85, -0.16, 0.16, VehiclePalette.iron);
  _box(
    p.body,
    1.1,
    1.24,
    0.92,
    0.96,
    -0.03,
    0.03,
    VehiclePalette.brass,
  ); // hood ornament
  for (final z in [-0.38, 0.38]) {
    _cylX(p.body, 1.05, 1.13, 0.66, z, 0.08, 8, VehiclePalette.brass);
    p.headLens(1.13, 0.66, z, 0.066, 1);
  }
  // Exhaust stack beside the cab.
  _cylY(p.body, 0.1, 0.55, 1.38, 0.42, 0.028, 6, VehiclePalette.steel);
  _cylY(p.body, 0.1, 1.36, 1.4, 0.42, 0.045, 6, VehiclePalette.iron);
  // Steps.
}

VehicleModel _heavyModel(
  VehicleModelKind kind,
  _Parts p,
  double a,
  double r, {
  double rear = -1.58,
  double cabTop = 1.22,
  List<VehicleEmitterDef> extra = const [],
}) {
  return VehicleModel(
    kind: kind,
    segments: [p.build(minX: rear, maxX: 1.3)],
    simWheelRadius: r,
    wheelbase: a * 2,
    headLamps: const [Vec3(1.13, 0.66, -0.38), Vec3(1.13, 0.66, 0.38)],
    beamLength: 2.6,
    halfWidth: 0.55,
    cabTopY: cabTop,
    pivotY: 0.4,
    rearOverhang: -rear,
    frontOverhang: 1.3,
    emitters: _roadEmitters(
      a: a,
      hz: 0.47,
      r: r,
      extra: [
        const VehicleEmitterDef(
          VehicleEmitterKind.exhaust,
          0.1,
          1.42,
          0.42,
          dirX: 0.1,
          dirY: 1,
          size: 0.07,
        ),
        const VehicleEmitterDef(
          VehicleEmitterKind.headlight,
          1.14,
          0.66,
          0,
          dirX: 1,
          dirY: -0.12,
        ),
        VehicleEmitterDef(
          VehicleEmitterKind.taillight,
          rear,
          0.52,
          0,
          dirX: -1,
          dirY: 0,
        ),
        ...extra,
      ],
    ),
  );
}

VehicleModel _buildHauler(bool d, _Cargo cargo) {
  const wb = 0.80 * kVehicleUnit, r = 0.15 * kVehicleUnit;
  const a = wb / 2;
  final p = _Parts();
  _heavyChassis(p, a, r, d);
  _haulerFront(p, d, lampSides: 2);
  // Flat bed with stake sides.
  _box(p.body, -1.55, -0.64, 0.46, 0.52, -0.46, 0.46, VehiclePalette.wood);
  _box(p.body, -0.66, -0.62, 0.52, 1.0, -0.46, 0.46, VehiclePalette.plank);
  for (final z in [-0.46, 0.46]) {
    for (var i = 0; i < 4; i++) {
      final x = -1.5 + i * 0.28;
      _box(
        p.body,
        x,
        x + 0.04,
        0.52,
        0.98,
        z - 0.02,
        z + 0.02,
        VehiclePalette.woodDark,
      );
    }
    _box(
      p.body,
      -1.55,
      -0.64,
      0.74,
      0.77,
      z - 0.015,
      z + 0.015,
      VehiclePalette.plank,
    );
    _box(
      p.body,
      -1.55,
      -0.64,
      0.95,
      0.98,
      z - 0.015,
      z + 0.015,
      VehiclePalette.plank,
    );
  }
  _box(p.body, -1.57, -1.53, 0.52, 0.9, -0.46, 0.46, VehiclePalette.plank);
  if (cargo == _Cargo.barrels) {
    for (final x in [-0.88, -1.28]) {
      for (final z in [-0.2, 0.2]) {
        _cylY(p.body, x, 0.52, 0.92, z, 0.16, 8, VehiclePalette.woodLight);
        _cylY(p.body, x, 0.66, 0.69, z, 0.168, 8, VehiclePalette.iron);
      }
    }
    _stick(
      p.body,
      const Vec3(-0.7, 0.93, -0.3),
      const Vec3(-1.5, 0.93, 0.3),
      0.012,
      VehiclePalette.rope,
    );
  } else {
    _tntLoad(p, d);
  }
  p.tailLens(-1.57, 0.62, -0.36, 0.04, -1);
  p.tailLens(-1.57, 0.62, 0.36, 0.04, -1);
  return _heavyModel(
    cargo == _Cargo.tnt ? VehicleModelKind.tntTruck : VehicleModelKind.hauler,
    p,
    a,
    r,
    extra: const [],
  );
}

void _tntLoad(_Parts p, bool d) {
  var i = 0;
  for (final x in [-0.84, -1.2, -1.45]) {
    for (final z in [-0.22, 0.22]) {
      final top = i.isEven ? 0.86 : 0.8;
      _box(
        p.body,
        x - 0.15,
        x + 0.15,
        0.52,
        top,
        z - 0.17,
        z + 0.17,
        VehiclePalette.tntRed,
      );
      _box(
        p.body,
        x - 0.155,
        x + 0.155,
        top - 0.14,
        top - 0.1,
        z - 0.175,
        z + 0.175,
        VehiclePalette.woodDark,
      );
      if (d) {
        _panelZ(
          p.decal,
          x - 0.1,
          x + 0.1,
          0.63,
          0.7,
          z + 0.1751 * (z > 0 ? 1 : -1),
          VehiclePalette.white,
        );
      }
      i++;
    }
  }
  // Warning flag.
  _stick(
    p.body,
    const Vec3(-1.5, 0.9, 0.4),
    const Vec3(-1.5, 1.42, 0.4),
    0.012,
    VehiclePalette.iron,
  );
  _box(p.body, -1.7, -1.5, 1.2, 1.4, 0.395, 0.405, VehiclePalette.crossRed);
}

VehicleModel _buildMedicine(bool d) {
  const wb = 0.80 * kVehicleUnit, r = 0.15 * kVehicleUnit;
  const a = wb / 2;
  final p = _Parts();
  _heavyChassis(p, a, r, d);
  _haulerFront(p, d, lampSides: 2);
  // Covered box body.
  _box(p.body, -1.56, -0.62, 0.46, 0.52, -0.46, 0.46, VehiclePalette.wood);
  _box(
    p.body,
    -1.56,
    -0.64,
    0.52,
    1.3,
    -0.45,
    0.45,
    VehiclePalette.canvasDirty,
  );
  _box(p.body, -1.6, -0.6, 1.3, 1.36, -0.49, 0.49, VehiclePalette.canvas);
  for (final z in [-0.452, 0.452]) {
    // Red cross and lettering band.
    _panelZ(p.decal, -1.2, -0.98, 0.78, 0.84, z, VehiclePalette.crossRed);
    _panelZ(p.decal, -1.12, -1.06, 0.7, 0.92, z, VehiclePalette.crossRed);
    _panelZ(p.decal, -1.5, -0.7, 0.58, 0.6, z, VehiclePalette.woodDark);
    _panelZ(p.decal, -1.5, -0.7, 1.22, 1.24, z, VehiclePalette.woodDark);
  }
  _panelX(p.decal, -1.585, 0.55, 1.25, -0.2, 0.2, -1, VehiclePalette.woodDark);
  _box(p.body, -1.5, -1.45, 1.36, 1.38, -0.2, 0.2, VehiclePalette.iron);
  // Roof lantern (night beacon).
  _cylY(p.body, -0.9, 1.36, 1.5, 0, 0.05, 6, VehiclePalette.iron);
  _cylY(p.beacon, -0.9, 1.4, 1.5, 0, 0.065, 6, VehiclePalette.lanternDay);
  p.tailLens(-1.575, 0.62, -0.32, 0.04, -1);
  p.tailLens(-1.575, 0.62, 0.32, 0.04, -1);
  return _heavyModel(
    VehicleModelKind.medicineTruck,
    p,
    a,
    r,
    rear: -1.62,
    cabTop: 1.5,
    extra: const [
      VehicleEmitterDef(VehicleEmitterKind.beacon, -0.9, 1.52, 0, size: 0.1),
    ],
  );
}

// ---------------------------------------------------------------------------
// Fire engine
// ---------------------------------------------------------------------------

VehicleModel _buildFireEngine(bool d) {
  const wb = 0.84 * kVehicleUnit, r = 0.15 * kVehicleUnit;
  const a = wb / 2;
  final p = _Parts();
  _runningGear(
    p,
    a: a,
    r: r,
    x0: -1.55,
    x1: 1.2,
    railTop: 0.38,
    hz: 0.47,
    detail: d,
  );
  _carWheels(p, a, r, 0.47, d, spokes: 10);
  _fenders(
    p.chassis,
    a,
    r,
    0.37,
    0.55,
    VehiclePalette.iron,
    from: 0.2,
    to: 2.9,
  );
  _fenders(
    p.chassis,
    -a,
    r,
    0.37,
    0.55,
    VehiclePalette.iron,
    from: 0.2,
    to: 2.94,
  );
  _boxZ2(p.chassis, -1.4, 0.05, 0.4, 0.43, 0.44, 0.56, VehiclePalette.woodDark);
  // Hood and cowl.
  _side(
    p.paint,
    const [(0.3, 0.48), (1.12, 0.48), (1.12, 0.84), (0.3, 0.92)],
    -0.3,
    0.3,
    0,
  );
  _side(
    p.paint,
    const [(-0.1, 0.42), (0.3, 0.42), (0.3, 0.95), (-0.1, 0.95)],
    -0.4,
    0.4,
    0,
  );
  // Pump body.
  _side(
    p.paint,
    const [(-1.5, 0.42), (-0.1, 0.42), (-0.1, 0.72), (-1.5, 0.72)],
    -0.44,
    0.44,
    0,
  );
  _boxZ2(p.body, -1.5, -0.1, 0.6, 0.625, 0.44, 0.452, VehiclePalette.gold);
  _box(p.body, -1.5, -0.1, 0.72, 0.76, -0.45, 0.45, VehiclePalette.wood);
  // Steam boiler with bands and stack.
  _cylX(p.body, -1.25, -0.4, 0.97, 0, 0.23, 10, VehiclePalette.brass);
  for (final x in [-1.2, -0.44]) {
    p.body.tube(
      [Vec3(x, 0.97, 0), Vec3(x + 0.04, 0.97, 0)],
      const [0.238, 0.238],
      10,
      color: VehiclePalette.crossRed,
    );
  }
  _cylY(p.body, -0.55, 1.16, 1.5, 0, 0.055, 7, VehiclePalette.iron, r1: 0.07);
  _cylY(p.body, -0.55, 1.5, 1.53, 0, 0.1, 7, VehiclePalette.ironLight);
  _cylY(p.body, -0.98, 1.17, 1.26, 0, 0.05, 6, VehiclePalette.brass);
  // Driver seat.
  _box(p.body, 0.0, 0.3, 0.72, 0.78, -0.38, 0.38, VehiclePalette.leather);
  _box(p.body, -0.08, 0.0, 0.78, 1.0, -0.38, 0.38, VehiclePalette.leather);
  _quad2(
    p.decal,
    const Vec3(0.3, 0.95, -0.34),
    const Vec3(0.3, 0.95, 0.34),
    const Vec3(0.28, 1.17, 0.34),
    const Vec3(0.28, 1.17, -0.34),
    VehiclePalette.glass,
  );
  // Ladder on the roof racks.
  if (d) {
    for (final z in [-0.14, 0.14]) {
      _box(
        p.body,
        -1.5,
        0.22,
        1.26,
        1.3,
        z - 0.02,
        z + 0.02,
        VehiclePalette.woodLight,
      );
    }
    for (var i = 0; i < 5; i++) {
      final x = -1.4 + i * 0.36;
      _box(p.body, x, x + 0.02, 1.27, 1.29, -0.14, 0.14, VehiclePalette.wood);
    }
    for (final x in [-1.2]) {
      _box(p.body, x, x + 0.03, 1.0, 1.26, -0.17, -0.11, VehiclePalette.iron);
      _box(p.body, x, x + 0.03, 1.0, 1.26, 0.11, 0.17, VehiclePalette.iron);
    }
  }
  // Hose reel at the tail and rear step.
  _cylZ(p.body, -1.36, 0.88, -0.3, 0.3, 0.13, 8, VehiclePalette.hose);
  _cylZ(p.body, -1.36, 0.88, -0.33, -0.3, 0.17, 8, VehiclePalette.woodDark);
  _cylZ(p.body, -1.36, 0.88, 0.3, 0.33, 0.17, 8, VehiclePalette.woodDark);
  _box(p.chassis, -1.72, -1.5, 0.36, 0.4, -0.4, 0.4, VehiclePalette.woodDark);
  // Radiator, bell and lamps.
  _box(p.body, 1.12, 1.15, 0.5, 0.84, -0.22, 0.22, VehiclePalette.brass);
  _box(p.body, 1.15, 1.16, 0.55, 0.8, -0.17, 0.17, VehiclePalette.iron);
  _cylY(p.body, 0.42, 0.95, 1.0, 0, 0.012, 5, VehiclePalette.iron);
  _cylY(p.body, 0.42, 1.0, 1.1, 0, 0.07, 8, VehiclePalette.brass, r1: 0.02);
  for (final z in [-0.36, 0.36]) {
    _cylX(p.body, 1.0, 1.08, 0.86, z, 0.075, 8, VehiclePalette.brass);
    p.headLens(1.08, 0.86, z, 0.062, 1);
    p.tailLens(-1.78, 0.5, z * 0.8, 0.04, -1);
  }
  // Beacon on the cowl.
  _cylY(p.body, 0.2, 0.95, 1.1, 0, 0.03, 5, VehiclePalette.iron);
  _cylY(p.beacon, 0.2, 1.1, 1.22, 0, 0.07, 6, VehiclePalette.beaconDay);
  return VehicleModel(
    kind: VehicleModelKind.fireEngine,
    segments: [p.build(minX: -1.8, maxX: 1.2)],
    simWheelRadius: r,
    wheelbase: wb,
    headLamps: const [Vec3(1.08, 0.86, -0.36), Vec3(1.08, 0.86, 0.36)],
    beamLength: 2.6,
    halfWidth: 0.56,
    cabTopY: 1.5,
    pivotY: 0.38,
    rearOverhang: 1.8,
    frontOverhang: 1.2,
    emitters: _roadEmitters(
      a: a,
      hz: 0.47,
      r: r,
      extra: const [
        VehicleEmitterDef(
          VehicleEmitterKind.steam,
          -0.55,
          1.55,
          0,
          dirX: 0.1,
          dirY: 1,
          size: 0.08,
        ),
        VehicleEmitterDef(
          VehicleEmitterKind.headlight,
          1.09,
          0.86,
          0,
          dirX: 1,
          dirY: -0.12,
        ),
        VehicleEmitterDef(
          VehicleEmitterKind.taillight,
          -1.78,
          0.5,
          0,
          dirX: -1,
          dirY: 0,
        ),
        VehicleEmitterDef(VehicleEmitterKind.beacon, 0.2, 1.24, 0, size: 0.1),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Steam locomotive with tender and cars
// ---------------------------------------------------------------------------

VehicleModel _buildLocomotive(bool d) {
  const wb = 0.80 * kVehicleUnit, r = 0.15 * kVehicleUnit;
  const a = wb / 2;
  const cw = 0.4; // wheel z (centre) for drivers; rods run at z = 0.47
  final p = _Parts();
  final driverSpec = _WheelSpec(
    r: r,
    width: 0.07,
    segs: d ? 10 : 8,
    spokes: d ? 8 : 6,
    tire: VehiclePalette.iron,
    rim: VehiclePalette.rust,
    spoke: VehiclePalette.rust,
    hub: VehiclePalette.brass,
    counterweight: d,
    crankPin: true,
  );
  final driver = _wheel(driverSpec);
  final bogieR = 0.135;
  final bogie = _wheel(
    _WheelSpec(
      r: bogieR,
      width: 0.06,
      segs: d ? 6 : 5,
      spokes: d ? 4 : 3,
      tire: VehiclePalette.iron,
      rim: VehiclePalette.iron,
      spoke: VehiclePalette.ironLight,
      hub: VehiclePalette.brassDark,
    ),
  );
  for (final x in [-a, 0.0, a]) {
    p.wheels.add(VehicleWheel(x, r, cw, driver, 1.0, drive: true));
  }
  for (final x in [1.95, 2.28]) {
    p.wheels.add(VehicleWheel(x, bogieR, 0.37, bogie, r / bogieR));
  }
  // Frame, bogie frame and pilot (cowcatcher).
  _boxZ2(p.chassis, -1.55, 2.45, 0.3, 0.42, 0.22, 0.3, VehiclePalette.iron);
  _box(p.chassis, -1.55, 2.2, 0.34, 0.4, -0.22, 0.22, VehiclePalette.iron);
  for (final x in [1.95, 2.28]) {
    _cylZ(p.chassis, x, bogieR, -0.37, 0.37, 0.02, 5, VehiclePalette.iron);
  }
  _boxZ2(
    p.chassis,
    1.88,
    2.36,
    bogieR * 2 + 0.01,
    bogieR * 2 + 0.05,
    0.3,
    0.4,
    VehiclePalette.iron,
  );
  // Pilot wedge.
  p.chassis.tri(
    const Vec3(2.78, 0.18, 0),
    const Vec3(2.15, 0.44, -0.38),
    const Vec3(2.15, 0.44, 0.38),
    const Vec3(0.6, 0.6, 0),
    VehiclePalette.iron,
  );
  p.chassis.tri(
    const Vec3(2.78, 0.18, 0),
    const Vec3(2.15, 0.2, 0.38),
    const Vec3(2.15, 0.44, 0.38),
    const Vec3(0.5, 0, 1),
    VehiclePalette.ironLight,
  );
  p.chassis.tri(
    const Vec3(2.78, 0.18, 0),
    const Vec3(2.15, 0.44, -0.38),
    const Vec3(2.15, 0.2, -0.38),
    const Vec3(0.5, 0, -1),
    VehiclePalette.ironLight,
  );
  p.chassis.tri(
    const Vec3(2.78, 0.18, 0),
    const Vec3(2.15, 0.2, -0.38),
    const Vec3(2.15, 0.2, 0.38),
    const Vec3(0.2, -1, 0),
    VehiclePalette.iron,
  );
  for (var i = -2; i <= 2 && d; i++) {
    final z = i * 0.16;
    _stick(
      p.chassis,
      Vec3(2.76, 0.2, z * 0.2),
      Vec3(2.17, 0.42, z),
      0.01,
      VehiclePalette.steel,
    );
  }
  // Cylinders and valve chests.
  for (final z in [-0.47, 0.47]) {
    _cylX(p.chassis, 1.4, 1.82, 0.34, z, 0.095, 8, VehiclePalette.ironLight);
    _cylX(p.chassis, 1.82, 1.85, 0.34, z, 0.105, 8, VehiclePalette.brass);
    _box(
      p.chassis,
      1.45,
      1.78,
      0.42,
      0.52,
      z - 0.06,
      z + 0.06,
      VehiclePalette.iron,
    );
  }
  // Running boards.
  _boxZ2(p.chassis, -1.0, 1.5, 0.62, 0.65, 0.31, 0.5, VehiclePalette.woodDark);
  // Boiler and smokebox (paint = boiler jacket).
  _cylX(p.paint, -0.52, 1.2, 0.8, 0, 0.31, d ? 12 : 10, 0);
  _cylX(p.body, 1.2, 1.72, 0.8, 0, 0.33, d ? 12 : 10, VehiclePalette.iron);
  _box(
    p.body,
    1.72,
    1.735,
    0.52,
    1.08,
    -0.3,
    0.3,
    VehiclePalette.ironLight,
  ); // door
  // Firebox + cab.
  _box(p.paint, -0.95, -0.5, 0.46, 1.16, -0.34, 0.34, 0);
  _side(
    p.paint,
    const [(-1.55, 0.43), (-0.95, 0.43), (-0.95, 1.4), (-1.55, 1.4)],
    -0.38,
    0.38,
    0,
  );
  _box(p.body, -1.66, -0.84, 1.4, 1.46, -0.46, 0.46, VehiclePalette.woodDark);
  _box(p.body, -1.6, -0.9, 1.46, 1.5, -0.34, 0.34, VehiclePalette.iron);
  for (final z in [-0.382, 0.382]) {
    _panelZ(p.decal, -1.4, -1.06, 0.82, 1.24, z, VehiclePalette.glassDark);
    _panelZ(p.decal, -1.5, -1.45, 0.45, 1.4, z, VehiclePalette.woodDark);
    _panelZ(p.decal, -0.99, -0.95, 0.45, 1.4, z, VehiclePalette.woodDark);
  }
  _panelZ(p.decal, -1.4, -1.06, 0.8, 0.84, 0.384, VehiclePalette.brass);
  // Domes, stack, bell.
  _cylY(p.body, 0.2, 1.08, 1.3, 0, 0.13, 8, VehiclePalette.brass, r1: 0.1);
  _cylY(p.body, 0.2, 1.3, 1.36, 0, 0.07, 8, VehiclePalette.brassDark, r1: 0.01);
  _cylY(p.body, -0.25, 1.08, 1.24, 0, 0.1, 8, VehiclePalette.iron, r1: 0.085);
  p.body.tube(
    [
      const Vec3(1.45, 1.1, 0),
      const Vec3(1.45, 1.36, 0),
      const Vec3(1.45, 1.62, 0),
    ],
    const [0.085, 0.1, 0.23],
    8,
    caps: true,
    color: VehiclePalette.iron,
  );
  _cylY(p.body, 1.45, 1.62, 1.65, 0, 0.245, 8, VehiclePalette.ironLight);
  // Headlamp.
  _box(p.body, 1.55, 1.8, 1.14, 1.4, -0.11, 0.11, VehiclePalette.brassDark);
  _box(p.body, 1.6, 1.68, 1.4, 1.46, -0.07, 0.07, VehiclePalette.brass);
  p.headLens(1.8, 1.27, 0, 0.085, 1);
  // Bell on a frame.
  _boxZ2(p.body, 0.64, 0.7, 1.1, 1.24, 0.07, 0.09, VehiclePalette.iron);
  _cylY(p.body, 0.67, 1.12, 1.26, 0, 0.1, 8, VehiclePalette.brass, r1: 0.025);
  // Bands.
  if (d) {
    for (final x in [-0.3, 0.2, 0.7, 1.15]) {
      p.body.tube(
        [Vec3(x, 0.8, 0), Vec3(x + 0.035, 0.8, 0)],
        const [0.318, 0.318],
        12,
        color: VehiclePalette.brass,
      );
    }
    for (final z in [-0.3, 0.3]) {
      _stick(
        p.body,
        Vec3(-0.5, 0.97, z),
        Vec3(1.2, 0.97, z),
        0.008,
        VehiclePalette.steel,
      );
    }
  }

  final lead = p.build(minX: -1.7, maxX: 2.8);

  // Tender.
  final t = _Parts();
  final tWheel = _wheel(
    _WheelSpec(
      r: 0.16,
      width: 0.065,
      segs: d ? 8 : 6,
      spokes: d ? 8 : 4,
      tire: VehiclePalette.iron,
      rim: VehiclePalette.iron,
      spoke: VehiclePalette.ironLight,
      hub: VehiclePalette.brassDark,
    ),
  );
  for (final x in [-2.15, -2.5, -3.0, -3.35]) {
    t.wheels.add(VehicleWheel(x, 0.16, 0.38, tWheel, r / 0.16));
  }
  _box(t.chassis, -3.6, -1.65, 0.3, 0.38, -0.3, 0.3, VehiclePalette.iron);
  _box(
    t.chassis,
    -1.7,
    -1.5,
    0.3,
    0.36,
    -0.05,
    0.05,
    VehiclePalette.iron,
  ); // coupling
  _side(
    t.paint,
    const [(-3.55, 0.38), (-1.7, 0.38), (-1.7, 0.85), (-3.55, 0.85)],
    -0.42,
    0.42,
    0,
  );
  _box(t.body, -3.57, -1.68, 0.85, 0.89, -0.44, 0.44, VehiclePalette.woodDark);
  _box(t.body, -3.55, -3.0, 0.89, 1.0, -0.4, 0.4, VehiclePalette.iron);
  t.body.blob(
    const Vec3(-2.3, 0.9, 0),
    0.62,
    0.3,
    0.38,
    3.0,
    flat: 0.0,
    color: VehiclePalette.coal,
  );
  _cylY(t.body, -3.25, 1.0, 1.06, 0.1, 0.12, 8, VehiclePalette.ironLight);
  _boxZ2(t.body, -3.58, -1.7, 0.5, 0.53, 0.421, 0.431, VehiclePalette.gold);
  for (final z in [-0.2, 0.2]) {
    t.tailLens(-3.57, 0.55, z, 0.04, -1);
  }
  _box(t.chassis, -3.7, -3.6, 0.32, 0.36, -0.1, 0.1, VehiclePalette.iron);
  final tender = t.build(minX: -3.7, maxX: -1.5);

  // Boxcar.
  final bx = _Parts();
  final cWheel = tWheel;
  for (final x in [-4.8, -4.5, -4.3, -4.0]) {
    bx.wheels.add(VehicleWheel(x, 0.16, 0.38, cWheel, r / 0.16));
  }
  _box(bx.chassis, -5.0, -3.75, 0.3, 0.38, -0.3, 0.3, VehiclePalette.iron);
  _box(bx.chassis, -3.8, -3.6, 0.3, 0.36, -0.05, 0.05, VehiclePalette.iron);
  _box(bx.body, -5.0, -3.8, 0.38, 1.12, -0.4, 0.4, VehiclePalette.boxcarRed);
  _box(bx.body, -5.05, -3.75, 1.12, 1.18, -0.44, 0.44, VehiclePalette.woodDark);
  for (final z in [-0.402, 0.402]) {
    _panelZ(bx.decal, -4.55, -4.25, 0.46, 1.08, z, VehiclePalette.woodLight);
    _panelZ(bx.decal, -4.57, -4.55, 0.46, 1.08, z, VehiclePalette.iron);
    _panelZ(bx.decal, -4.25, -4.23, 0.46, 1.08, z, VehiclePalette.iron);
    _panelZ(bx.decal, -4.9, -3.9, 0.76, 0.78, z, VehiclePalette.woodDark);
  }
  bx.tailLens(-5.06, 0.5, 0.2, 0.04, -1);
  bx.tailLens(-5.06, 0.5, -0.2, 0.04, -1);
  final boxcar = bx.build(minX: -5.1, maxX: -3.6);

  // Flat car with stacked TNT/barrels.
  final fl = _Parts();
  for (final x in [-6.3, -6.0, -5.7, -5.4]) {
    fl.wheels.add(VehicleWheel(x, 0.16, 0.38, cWheel, r / 0.16));
  }
  _box(fl.chassis, -6.5, -5.2, 0.3, 0.38, -0.3, 0.3, VehiclePalette.iron);
  _box(fl.chassis, -5.35, -5.1, 0.3, 0.36, -0.05, 0.05, VehiclePalette.iron);
  _box(fl.body, -6.5, -5.2, 0.38, 0.45, -0.42, 0.42, VehiclePalette.wood);
  for (final x in [-6.3, -5.9, -5.5]) {
    _box(
      fl.body,
      x - 0.16,
      x + 0.16,
      0.45,
      0.73,
      -0.36,
      -0.04,
      VehiclePalette.tntRed,
    );
    _cylY(fl.body, x, 0.45, 0.8, 0.22, 0.15, 8, VehiclePalette.woodLight);
    _cylY(fl.body, x, 0.55, 0.58, 0.22, 0.158, 8, VehiclePalette.iron);
  }
  for (final z in [-0.4, 0.4]) {
    for (final x in [-6.45, -5.25]) {
      _box(
        fl.body,
        x,
        x + 0.03,
        0.45,
        0.8,
        z - 0.02,
        z + 0.02,
        VehiclePalette.woodDark,
      );
    }
  }
  fl.tailLens(-6.52, 0.5, 0.0, 0.04, -1);
  final flat = fl.build(minX: -6.55, maxX: -5.1);

  return VehicleModel(
    kind: VehicleModelKind.locomotive,
    segments: [lead, tender, boxcar, flat],
    simWheelRadius: r,
    wheelbase: wb,
    headLamps: const [Vec3(1.8, 1.27, 0)],
    beamLength: 3.4,

    halfWidth: 0.5,
    cabTopY: 1.65,
    pivotY: 0.45,
    rearOverhang: 6.55,
    frontOverhang: 2.8,
    linkage: const VehicleLinkage(
      driverX: [-a, 0.0, a],
      crankR: 0.36 * r,
      axleY: r,
      sideZ: 0.47,
      mainRodFrom: 2,
      rodLength: 0.55,
      cylinderX: 1.4,
      crossheadY: 0.34,
    ),
    emitters: [
      const VehicleEmitterDef(
        VehicleEmitterKind.smoke,
        1.45,
        1.68,
        0,
        dirX: 0.1,
        dirY: 1,
        size: 0.16,
      ),
      const VehicleEmitterDef(
        VehicleEmitterKind.steam,
        1.6,
        0.24,
        0.56,
        dirX: 0.2,
        dirY: -0.5,
        size: 0.12,
      ),
      const VehicleEmitterDef(
        VehicleEmitterKind.steam,
        1.6,
        0.24,
        -0.56,
        dirX: 0.2,
        dirY: -0.5,
        size: 0.12,
      ),
      const VehicleEmitterDef(
        VehicleEmitterKind.steam,
        0.2,
        1.36,
        0,
        dirX: 0,
        dirY: 1,
        size: 0.08,
      ),
      const VehicleEmitterDef(
        VehicleEmitterKind.dust,
        -a,
        0.03,
        0.46,
        dirX: -0.8,
        dirY: 0.5,
      ),
      const VehicleEmitterDef(
        VehicleEmitterKind.dust,
        a,
        0.03,
        -0.46,
        dirX: -0.8,
        dirY: 0.5,
      ),
      const VehicleEmitterDef(
        VehicleEmitterKind.headlight,
        1.82,
        1.27,
        0,
        dirX: 1,
        dirY: -0.1,
      ),
      const VehicleEmitterDef(
        VehicleEmitterKind.taillight,
        -6.52,
        0.5,
        0,
        dirX: -1,
        dirY: 0,
      ),
    ],
  );
}
