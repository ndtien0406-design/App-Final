// Hand-built low-poly Wild West props (saloon, wagon, TNT, camp...).
//
// Everything is written into per-triangle-coloured [MeshData]s so a whole
// town costs one draw call (`useMeshColors: true`). Glowing parts (windows,
// lanterns, flames) go to a separate "lit" mesh with [MeshData.emissiveLevel].
import 'dart:math' as math;

import 'math3d.dart';
import 'mesh_data.dart';

/// Western palette (muted, matches docs/style-western.md).
class WestColors {
  const WestColors._();
  static const int woodDark = 0xFF4A3526;
  static const int wood = 0xFF6E4E33;
  static const int plank = 0xFF9A7A52;
  static const int plankPale = 0xFFB59566;
  static const int weathered = 0xFF8A7A66;
  static const int iron = 0xFF2E2A28;
  static const int rust = 0xFF7E4A30;
  static const int canvas = 0xFFD8C9A0;
  static const int rope = 0xFFC7B07A;
  static const int brick = 0xFF9C4A32;
  static const int rag = 0xFF8A3A2A;
  static const int hay = 0xFFCDAA55;
  static const int hayDark = 0xFFA98A42;
  static const int bone = 0xFFE2D8BC;
  static const int boneShade = 0xFFB9AD8C;
  static const int tnt = 0xFFB03A28;
  static const int tntLabel = 0xFFE6D3AE;
  static const int brass = 0xFFB8893B;
  static const int paper = 0xFFE6D3AE;
  static const int ink = 0xFF2A1D14;
  static const int hide = 0xFFC49A62;
  static const int hideBand = 0xFF8A3A2A;
  static const int stone = 0xFF8D6A55;
  static const int ash = 0xFF3A322C;
  static const int coal = 0xFF211C19;
  static const int sage = 0xFF7C8A5C;
  static const int shingle = 0xFF5E4636;
  static const int glass = 0xFFFFC266;
  static const int flame = 0xFFFF9A3C;
  static const int flameCore = 0xFFFFD26A;
}

/// Draws local-space shapes into [mesh], rotated by [yaw] about Y around
/// [origin] and uniformly scaled by [scale].
class PropBrush {
  PropBrush(this.mesh, this.origin, {this.yaw = 0.0, this.scale = 1.0})
    : _c = math.cos(yaw),
      _s = math.sin(yaw);

  final MeshData mesh;
  final Vec3 origin;
  final double yaw;
  final double scale;
  final double _c;
  final double _s;

  /// Local -> world.
  Vec3 p(double x, double y, double z) {
    final lx = x * scale, ly = y * scale, lz = z * scale;
    return Vec3(
      origin.x + lx * _c + lz * _s,
      origin.y + ly,
      origin.z - lx * _s + lz * _c,
    );
  }

  /// Axis-aligned (in local space) box.
  void box(
    double x0,
    double x1,
    double y0,
    double y1,
    double z0,
    double z1,
    int color,
  ) {
    final c = p((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2);
    Vec3 q(int i, int j, int k) =>
        p(i == 0 ? x0 : x1, j == 0 ? y0 : y1, k == 0 ? z0 : z1);
    mesh
      ..quad(q(0, 0, 0), q(0, 1, 0), q(0, 1, 1), q(0, 0, 1), c, color)
      ..quad(q(1, 0, 0), q(1, 1, 0), q(1, 1, 1), q(1, 0, 1), c, color)
      ..quad(q(0, 0, 0), q(1, 0, 0), q(1, 0, 1), q(0, 0, 1), c, color)
      ..quad(q(0, 1, 0), q(1, 1, 0), q(1, 1, 1), q(0, 1, 1), c, color)
      ..quad(q(0, 0, 0), q(1, 0, 0), q(1, 1, 0), q(0, 1, 0), c, color)
      ..quad(q(0, 0, 1), q(1, 0, 1), q(1, 1, 1), q(0, 1, 1), c, color);
  }

  /// Box without the bottom face (for things sitting on the ground).
  void boxOpenBottom(
    double x0,
    double x1,
    double y0,
    double y1,
    double z0,
    double z1,
    int color,
  ) {
    final c = p((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2);
    Vec3 q(int i, int j, int k) =>
        p(i == 0 ? x0 : x1, j == 0 ? y0 : y1, k == 0 ? z0 : z1);
    mesh
      ..quad(q(0, 0, 0), q(0, 1, 0), q(0, 1, 1), q(0, 0, 1), c, color)
      ..quad(q(1, 0, 0), q(1, 1, 0), q(1, 1, 1), q(1, 0, 1), c, color)
      ..quad(q(0, 1, 0), q(1, 1, 0), q(1, 1, 1), q(0, 1, 1), c, color)
      ..quad(q(0, 0, 0), q(1, 0, 0), q(1, 1, 0), q(0, 1, 0), c, color)
      ..quad(q(0, 0, 1), q(1, 0, 1), q(1, 1, 1), q(0, 1, 1), c, color);
  }

  /// Flat quad in local space; faces away from [facing] (a local point).
  void quad(
    Vec3 a,
    Vec3 b,
    Vec3 c,
    Vec3 d,
    int color, {
    Vec3 facing = const Vec3(0, 0, -100),
  }) {
    mesh.quad(
      p(a.x, a.y, a.z),
      p(b.x, b.y, b.z),
      p(c.x, c.y, c.z),
      p(d.x, d.y, d.z),
      p(facing.x, facing.y, facing.z),
      color,
    );
  }

  /// Vertical rectangle on a local z plane, visible from +z.
  void front(double x0, double x1, double y0, double y1, double z, int color) {
    mesh.quad(
      p(x0, y0, z),
      p(x1, y0, z),
      p(x1, y1, z),
      p(x0, y1, z),
      p((x0 + x1) / 2, (y0 + y1) / 2, z + 100),
      color,
    );
  }

  void tri(Vec3 a, Vec3 b, Vec3 c, int color) {
    final pa = p(a.x, a.y, a.z);
    final pb = p(b.x, b.y, b.z);
    final pc = p(c.x, c.y, c.z);
    mesh.tri(pa, pb, pc, const Vec3(0, 1, 0), color);
    mesh.tri(pa, pb, pc, const Vec3(0, -1, 0), color);
  }

  void stick(
    Vec3 a,
    Vec3 b,
    double half,
    int color, {
    int sides = 4,
    double taper = 1.0,
  }) {
    mesh.stick(
      p(a.x, a.y, a.z),
      p(b.x, b.y, b.z),
      half * scale,
      sides: sides,
      taper: taper,
      color: color,
    );
  }

  void tube(
    List<Vec3> path,
    List<double> radii,
    int sides,
    int color, {
    bool caps = false,
    double phase = 0.0,
  }) {
    mesh.tube(
      path.map((v) => p(v.x, v.y, v.z)).toList(),
      radii.map((r) => r * scale).toList(),
      sides,
      caps: caps,
      phase: phase,
      color: color,
    );
  }

  /// Upright cylinder / cone-frustum.
  void column(
    double x,
    double z,
    double y0,
    double y1,
    double r0,
    double r1,
    int sides,
    int color, {
    bool caps = true,
  }) => tube(
    [Vec3(x, y0, z), Vec3(x, y1, z)],
    [r0, r1],
    sides,
    color,
    caps: caps,
  );

  void blob(
    double x,
    double y,
    double z,
    double sx,
    double sy,
    double sz,
    double seed,
    int color, {
    double rough = 0.2,
    double flat = -1.0,
    double yawExtra = 0.0,
  }) {
    mesh.blob(
      p(x, y, z),
      sx * scale,
      sy * scale,
      sz * scale,
      seed,
      rough: rough,
      flat: flat,
      yaw: yaw + yawExtra,
      color: color,
    );
  }
}

/// A rough wooden crate with lid slats and an iron corner strap.
void westCrate(PropBrush b, double x, double z, double y, double s, int tone) {
  b.box(x - s, x + s, y, y + s * 1.8, z - s, z + s, tone);
  b.box(
    x - s * 1.04,
    x + s * 1.04,
    y + s * 0.15,
    y + s * 0.3,
    z - s * 1.04,
    z + s * 1.04,
    WestColors.woodDark,
  );
  b.box(
    x - s * 1.04,
    x + s * 1.04,
    y + s * 1.45,
    y + s * 1.6,
    z - s * 1.04,
    z + s * 1.04,
    WestColors.woodDark,
  );
}

/// Barrel with two iron hoops.
void westBarrel(PropBrush b, double x, double z, double y, double r, int tone) {
  b.tube(
    [Vec3(x, y, z), Vec3(x, y + r * 1.05, z), Vec3(x, y + r * 2.1, z)],
    [r * 0.88, r, r * 0.88],
    8,
    tone,
    caps: true,
  );
  for (final h in [0.42, 1.68]) {
    final rr = r * (h < 1 ? 0.95 : 0.95);
    b.tube(
      [Vec3(x, y + r * h, z), Vec3(x, y + r * (h + 0.14), z)],
      [rr * 1.04, rr * 1.04],
      8,
      WestColors.iron,
    );
  }
}

/// Hay stack: tapered mound with a rope tie and a little fringe.
void westHaystack(PropBrush b, double x, double z, double y, double r) {
  b.tube(
    [Vec3(x, y - 0.05, z), Vec3(x, y + r * 0.55, z), Vec3(x, y + r * 1.25, z)],
    [r, r * 0.82, 0.0],
    8,
    WestColors.hay,
  );
  b.tube(
    [Vec3(x, y + r * 0.45, z), Vec3(x, y + r * 0.52, z)],
    [r * 0.86, r * 0.86],
    8,
    WestColors.rope,
  );
}

/// Hay bale with two twine straps.
void westBale(PropBrush b, double x, double z, double y, double s) {
  b.box(
    x - s * 1.3,
    x + s * 1.3,
    y,
    y + s,
    z - s * 0.7,
    z + s * 0.7,
    WestColors.hayDark,
  );
  for (final dx in [-0.5, 0.5]) {
    b.box(
      x + s * dx * 1.3 - 0.02,
      x + s * dx * 1.3 + 0.02,
      y - 0.005,
      y + s + 0.01,
      z - s * 0.72,
      z + s * 0.72,
      WestColors.rope,
    );
  }
}

/// TNT crate with label and a few loose dynamite sticks on top.
void westTnt(PropBrush b, double x, double z, double y, double s) {
  b.box(x - s, x + s, y, y + s * 1.2, z - s * 0.7, z + s * 0.7, WestColors.tnt);
  b.box(
    x - s * 1.02,
    x + s * 1.02,
    y + s * 0.15,
    y + s * 0.25,
    z - s * 0.72,
    z + s * 0.72,
    WestColors.woodDark,
  );
  // "TNT" label + bar
  b.front(
    x - s * 0.55,
    x + s * 0.55,
    y + s * 0.4,
    y + s * 0.95,
    z + s * 0.705,
    WestColors.tntLabel,
  );
  b.front(
    x - s * 0.4,
    x + s * 0.4,
    y + s * 0.62,
    y + s * 0.74,
    z + s * 0.71,
    WestColors.ink,
  );
  for (var k = 0; k < 3; k++) {
    final px = x - s * 0.4 + k * s * 0.4;
    b.stick(
      Vec3(px, y + s * 1.28, z - s * 0.5),
      Vec3(px + 0.02, y + s * 1.28, z + s * 0.5),
      0.04 * s,
      WestColors.brick,
      sides: 4,
    );
  }
}

/// Wooden signpost with two arrow boards.
void westSignpost(PropBrush b, double h, double seed) {
  b.stick(
    const Vec3(0, -0.15, 0),
    Vec3(0, h, 0),
    0.045,
    WestColors.woodDark,
    taper: 0.85,
  );
  void arrow(double y, double dir, double len) {
    final x1 = dir * len;
    final tip = dir * (len + 0.16);
    b.box(
      math.min(0.0, x1) - (dir < 0 ? 0 : 0.0),
      math.max(0.0, x1),
      y - 0.085,
      y + 0.085,
      0.05,
      0.085,
      WestColors.plankPale,
    );
    b.tri(
      Vec3(x1, y - 0.085, 0.07),
      Vec3(x1, y + 0.085, 0.07),
      Vec3(tip, y, 0.07),
      WestColors.plankPale,
    );
    // painted stripe
    b.front(
      math.min(0.0, x1) + 0.05,
      math.max(0.0, x1) - 0.05,
      y - 0.012,
      y + 0.012,
      0.087,
      WestColors.ink,
    );
  }

  arrow(h * 0.88, 1.0, 0.62);
  arrow(h * 0.62, -1.0, 0.5);
}

/// Wanted poster nailed to a board / wall (local x,y on a z plane).
void westWanted(PropBrush b, double x, double y, double z, double w) {
  b.front(
    x - w / 2,
    x + w / 2,
    y - w * 0.7,
    y + w * 0.7,
    z + 0.012,
    WestColors.paper,
  );
  // portrait + text bars
  b.front(
    x - w * 0.3,
    x + w * 0.3,
    y - w * 0.05,
    y + w * 0.45,
    z + 0.016,
    WestColors.rust,
  );
  b.front(
    x - w * 0.36,
    x + w * 0.36,
    y + w * 0.5,
    y + w * 0.6,
    z + 0.016,
    WestColors.ink,
  );
  b.front(
    x - w * 0.3,
    x + w * 0.3,
    y - w * 0.4,
    y - w * 0.3,
    z + 0.016,
    WestColors.ink,
  );
  // nails
  for (final dx in [-0.42, 0.42]) {
    b.box(
      x + w * dx - 0.012,
      x + w * dx + 0.012,
      y + w * 0.62,
      y + w * 0.66,
      z + 0.012,
      z + 0.03,
      WestColors.iron,
    );
  }
}

/// Torn flag on a pole.
void westFlag(PropBrush b, double h, int color, double seed) {
  b.stick(
    const Vec3(0, -0.1, 0),
    Vec3(0, h, 0),
    0.025,
    WestColors.woodDark,
    taper: 0.8,
  );
  final top = h - 0.08;
  final w = 0.62;
  final hh = 0.34;
  final ragLow = hh * (0.55 + 0.25 * terrainNoise(seed, 1));
  b.tri(
    Vec3(0.02, top, 0),
    Vec3(w * 0.55, top - 0.02, 0.05),
    Vec3(0.02, top - hh, 0),
    color,
  );
  b.tri(
    Vec3(w * 0.55, top - 0.02, 0.05),
    Vec3(w, top - 0.1, 0.02),
    Vec3(w * 0.52, top - ragLow, 0.04),
    color,
  );
  b.tri(
    Vec3(0.02, top - hh, 0),
    Vec3(w * 0.55, top - 0.02, 0.05),
    Vec3(w * 0.52, top - ragLow, 0.04),
    color,
  );
  // torn tails
  b.tri(
    Vec3(w * 0.52, top - ragLow, 0.04),
    Vec3(w * 0.8, top - ragLow - 0.1, 0.0),
    Vec3(w * 0.35, top - hh * 1.05, 0.02),
    color,
  );
  b.box(-0.05, 0.05, h - 0.02, h + 0.06, -0.05, 0.05, WestColors.brass);
}

/// Hanging oil lantern on a hook post. Glow goes into [lit].
void westLanternPost(PropBrush b, PropBrush lit, double h) {
  b.stick(
    const Vec3(0, -0.15, 0),
    Vec3(0, h, 0),
    0.04,
    WestColors.woodDark,
    taper: 0.85,
  );
  b.stick(
    Vec3(0, h - 0.02, 0),
    Vec3(0.34, h + 0.04, 0),
    0.025,
    WestColors.woodDark,
  );
  b.stick(
    Vec3(0.12, h - 0.02, 0),
    Vec3(0.3, h - 0.17, 0),
    0.015,
    WestColors.woodDark,
  );
  westLantern(b, lit, 0.34, h - 0.12, 0, 1.0);
}

/// Oil lantern: iron cap and base, glass body lit from inside.
void westLantern(
  PropBrush b,
  PropBrush lit,
  double x,
  double y,
  double z,
  double s,
) {
  b.box(
    x - 0.055 * s,
    x + 0.055 * s,
    y - 0.18 * s,
    y - 0.14 * s,
    z - 0.055 * s,
    z + 0.055 * s,
    WestColors.iron,
  );
  b.tube(
    [Vec3(x, y - 0.01 * s, z), Vec3(x, y + 0.07 * s, z)],
    [0.065 * s, 0.0],
    4,
    WestColors.iron,
  );
  b.stick(
    Vec3(x, y + 0.07 * s, z),
    Vec3(x, y + 0.11 * s, z),
    0.008 * s,
    WestColors.iron,
  );
  final old = lit.mesh.emissiveLevel;
  lit.mesh.emissiveLevel = 0.9;
  lit.box(
    x - 0.042 * s,
    x + 0.042 * s,
    y - 0.14 * s,
    y - 0.01 * s,
    z - 0.042 * s,
    z + 0.042 * s,
    WestColors.glass,
  );
  lit.mesh.emissiveLevel = old;
}

/// Wooden torch with a lit flame.
void westTorch(PropBrush b, PropBrush lit, double h) {
  b.stick(
    const Vec3(0, -0.1, 0),
    Vec3(0, h, 0),
    0.03,
    WestColors.woodDark,
    taper: 0.8,
  );
  b.tube(
    [Vec3(0, h - 0.04, 0), Vec3(0, h + 0.1, 0)],
    [0.05, 0.065],
    5,
    WestColors.coal,
    caps: true,
  );
  westFlame(lit, 0, h + 0.1, 0, 0.14, 0.95);
}

/// Small flame (two nested cones).
void westFlame(
  PropBrush lit,
  double x,
  double y,
  double z,
  double r,
  double level,
) {
  final m = lit.mesh;
  final old = m.emissiveLevel;
  m.emissiveLevel = level;
  lit.tube(
    [Vec3(x, y, z), Vec3(x + r * 0.1, y + r * 1.1, z), Vec3(x, y + r * 2.4, z)],
    [r, r * 0.7, 0.0],
    5,
    WestColors.flame,
  );
  m.emissiveLevel = math.min(1.0, level + 0.05);
  lit.tube(
    [Vec3(x, y, z), Vec3(x, y + r * 1.9, z)],
    [r * 0.5, 0.0],
    4,
    WestColors.flameCore,
  );
  m.emissiveLevel = old;
}

/// Camp fire: ring of stones, crossed logs, flame (to [lit]), tripod and pot.
void westCampfire(PropBrush b, PropBrush lit, {bool pot = true}) {
  for (var k = 0; k < 7; k++) {
    final a = k * kTau / 7;
    b.blob(
      math.cos(a) * 0.3,
      0.03,
      math.sin(a) * 0.3,
      0.07,
      0.05,
      0.065,
      k * 1.7,
      WestColors.stone,
      rough: 0.25,
      flat: -0.3,
    );
  }
  b.column(0, 0, -0.02, 0.025, 0.25, 0.25, 8, WestColors.ash);
  for (var k = 0; k < 3; k++) {
    final a = k * kTau / 3 + 0.4;
    b.stick(
      Vec3(math.cos(a) * 0.26, 0.05, math.sin(a) * 0.26),
      Vec3(-math.cos(a) * 0.1, 0.12, -math.sin(a) * 0.1),
      0.04,
      WestColors.woodDark,
      sides: 5,
    );
  }
  westFlame(lit, 0, 0.09, 0, 0.16, 1.0);
  if (pot) {
    for (var k = 0; k < 3; k++) {
      final a = k * kTau / 3 + 0.9;
      b.stick(
        Vec3(math.cos(a) * 0.42, 0.0, math.sin(a) * 0.42),
        const Vec3(0, 0.78, 0),
        0.015,
        WestColors.woodDark,
        sides: 4,
      );
    }
    b.stick(
      const Vec3(0, 0.78, 0),
      const Vec3(0, 0.6, 0),
      0.008,
      WestColors.iron,
    );
    b.blob(
      0,
      0.47,
      0,
      0.11,
      0.1,
      0.11,
      3.0,
      WestColors.iron,
      rough: 0.04,
      flat: -0.2,
    );
  }
}

/// Native-style tipi: tapered hide cone, painted bands, crossed pole tips.
void westTipi(PropBrush b, double r, double h) {
  b.tube(
    [Vec3(0, 0, 0), Vec3(0, h * 0.42, 0), Vec3(0, h, 0)],
    [r, r * 0.62, r * 0.12],
    9,
    WestColors.hide,
  );
  b.tube(
    [Vec3(0, h * 0.2, 0), Vec3(0, h * 0.27, 0)],
    [r * 0.82, r * 0.78],
    9,
    WestColors.hideBand,
  );
  b.tube(
    [Vec3(0, h * 0.6, 0), Vec3(0, h * 0.66, 0)],
    [r * 0.46, r * 0.43],
    9,
    WestColors.hideBand,
  );
  // door flap (dark opening) on +z
  b.tri(
    Vec3(-r * 0.2, 0.0, r * 0.97),
    Vec3(r * 0.2, 0.0, r * 0.97),
    Vec3(0, h * 0.34, r * 0.72),
    WestColors.coal,
  );
  for (var k = 0; k < 4; k++) {
    final a = k * kTau / 4 + 0.5;
    b.stick(
      Vec3(math.cos(a) * 0.04, h * 0.93, math.sin(a) * 0.04),
      Vec3(math.cos(a) * 0.12, h * 1.22, math.sin(a) * 0.12),
      0.014,
      WestColors.woodDark,
      sides: 3,
    );
  }
}

/// Prospector A-frame tent (daylight camps).
void westAFrameTent(PropBrush b, double w, double d, double h) {
  final ridge0 = Vec3(0, h, -d / 2), ridge1 = Vec3(0, h, d / 2);
  b.quad(
    Vec3(-w / 2, 0, -d / 2),
    Vec3(-w / 2, 0, d / 2),
    ridge1,
    ridge0,
    WestColors.canvas,
    facing: const Vec3(-100, 50, 0),
  );
  b.quad(
    Vec3(w / 2, 0, -d / 2),
    Vec3(w / 2, 0, d / 2),
    ridge1,
    ridge0,
    WestColors.canvas,
    facing: const Vec3(100, 50, 0),
  );
  // back & dark front opening
  b.tri(
    Vec3(-w / 2, 0, -d / 2),
    Vec3(w / 2, 0, -d / 2),
    ridge0,
    WestColors.weathered,
  );
  b.tri(
    Vec3(-w / 2 * 0.92, 0.01, d / 2),
    Vec3(w / 2 * 0.92, 0.01, d / 2),
    Vec3(0, h * 0.96, d / 2),
    WestColors.coal,
  );
  b.stick(
    Vec3(0, h, -d / 2 - 0.02),
    Vec3(0, h, d / 2 + 0.02),
    0.02,
    WestColors.woodDark,
  );
  for (final s in [-1.0, 1.0]) {
    b.stick(
      Vec3(s * w * 0.62, 0, d / 2 + 0.3),
      Vec3(s * w * 0.5, 0.01, d / 2),
      0.008,
      WestColors.rope,
      sides: 3,
    );
  }
}

/// Wagon wheel: iron-shod rim, hub and spokes in the local XY plane.
void _wagonWheel(PropBrush b, double cx, double cy, double cz, double r) {
  const n = 10;
  final ring = List<Vec3>.generate(n + 1, (i) {
    final a = i * kTau / n;
    return Vec3(cx + math.cos(a) * r, cy + math.sin(a) * r, cz);
  });
  b.tube(ring, List<double>.filled(ring.length, 0.035), 4, WestColors.woodDark);
  for (var k = 0; k < 4; k++) {
    final a = k * math.pi / 4 + 0.2;
    b.stick(
      Vec3(cx + math.cos(a) * r, cy + math.sin(a) * r, cz),
      Vec3(cx - math.cos(a) * r, cy - math.sin(a) * r, cz),
      0.018,
      WestColors.wood,
      sides: 4,
    );
  }
  b.tube(
    [Vec3(cx, cy, cz - 0.05), Vec3(cx, cy, cz + 0.05)],
    [0.06, 0.06],
    6,
    WestColors.iron,
    caps: true,
  );
}

/// Covered wagon (xe ngựa): bed, four wheels, canvas bonnet, shafts.
void westWagon(PropBrush b, {bool covered = true, bool hayLoad = false}) {
  const L = 1.15, W = 0.55;
  b.box(-L, L, 0.42, 0.52, -W, W, WestColors.plank);
  b.box(-L, L, 0.52, 0.78, -W - 0.04, -W + 0.02, WestColors.wood);
  b.box(-L, L, 0.52, 0.78, W - 0.02, W + 0.04, WestColors.wood);
  b.box(-L - 0.04, -L + 0.02, 0.52, 0.78, -W, W, WestColors.wood);
  b.box(L - 0.02, L + 0.04, 0.52, 0.78, -W, W, WestColors.wood);
  b.box(-0.9, -0.82, 0.3, 0.42, -W - 0.02, W + 0.02, WestColors.woodDark);
  b.box(0.82, 0.9, 0.3, 0.42, -W - 0.02, W + 0.02, WestColors.woodDark);
  for (final x in [-0.86, 0.86]) {
    _wagonWheel(b, x, 0.36, W + 0.12, 0.36);
    _wagonWheel(b, x, 0.36, -W - 0.12, 0.36);
    b.stick(
      Vec3(x, 0.36, -W - 0.12),
      Vec3(x, 0.36, W + 0.12),
      0.025,
      WestColors.iron,
    );
  }
  // tongue/shaft
  b.stick(
    const Vec3(L, 0.4, 0),
    const Vec3(L + 1.0, 0.3, 0),
    0.035,
    WestColors.woodDark,
    taper: 0.8,
  );
  if (covered) {
    for (final x in [-0.9, -0.3, 0.3, 0.9]) {
      final arc = List<Vec3>.generate(5, (i) {
        final a = i * math.pi / 4;
        return Vec3(x, 0.78 + math.sin(a) * 0.58, -math.cos(a) * W * 0.98);
      });
      b.tube(arc, List<double>.filled(arc.length, 0.016), 3, WestColors.wood);
    }
    // canvas as three strips over the arcs
    for (var i = 0; i < 4; i++) {
      final a0 = i * math.pi / 4, a1 = (i + 1) * math.pi / 4;
      Vec3 pt(double x, double a) =>
          Vec3(x, 0.78 + math.sin(a) * 0.6, -math.cos(a) * W);
      b.mesh.quad(
        b.p(-1.0, pt(0, a0).y, pt(0, a0).z),
        b.p(1.0, pt(0, a0).y, pt(0, a0).z),
        b.p(1.0, pt(0, a1).y, pt(0, a1).z),
        b.p(-1.0, pt(0, a1).y, pt(0, a1).z),
        b.p(0, 0.5, 0),
        i.isEven ? WestColors.canvas : 0xFFCDBD90,
      );
    }
    b.tri(
      Vec3(-1.0, 0.78, -W),
      Vec3(-1.0, 0.78, W),
      Vec3(-1.0, 1.38, 0),
      WestColors.weathered,
    );
  } else if (hayLoad) {
    b.blob(
      0,
      0.84,
      0,
      0.95,
      0.34,
      0.5,
      4.0,
      WestColors.hay,
      rough: 0.12,
      flat: -0.1,
    );
  } else {
    westBarrel(b, -0.5, 0.0, 0.52, 0.16, WestColors.wood);
    westCrate(b, 0.3, -0.15, 0.52, 0.2, WestColors.plank);
    westCrate(b, 0.65, 0.2, 0.52, 0.15, WestColors.plankPale);
  }
}

/// Mine cart (xe goòng) with ore load.
void westMineCart(PropBrush b) {
  const w = 0.32, l = 0.5;
  b.box(-l, l, 0.2, 0.26, -w, w, WestColors.iron);
  // sloped sides
  void side(double sgn) {
    b.quad(
      Vec3(-l, 0.26, sgn * w),
      Vec3(l, 0.26, sgn * w),
      Vec3(l * 1.08, 0.62, sgn * w * 1.2),
      Vec3(-l * 1.08, 0.62, sgn * w * 1.2),
      WestColors.rust,
      facing: Vec3(0, 0.3, sgn * 100),
    );
    b.quad(
      Vec3(-l, 0.26, sgn * w),
      Vec3(l, 0.26, sgn * w),
      Vec3(l * 1.08, 0.62, sgn * w * 1.2),
      Vec3(-l * 1.08, 0.62, sgn * w * 1.2),
      WestColors.rust,
      facing: Vec3(0, 0.3, -sgn * 100),
    );
  }

  side(1);
  side(-1);
  for (final sgn in [-1.0, 1.0]) {
    b.quad(
      Vec3(sgn * l, 0.26, -w),
      Vec3(sgn * l, 0.26, w),
      Vec3(sgn * l * 1.08, 0.62, w * 1.2),
      Vec3(sgn * l * 1.08, 0.62, -w * 1.2),
      WestColors.rust,
      facing: Vec3(sgn * 100, 0.3, 0),
    );
    b.quad(
      Vec3(sgn * l, 0.26, -w),
      Vec3(sgn * l, 0.26, w),
      Vec3(sgn * l * 1.08, 0.62, w * 1.2),
      Vec3(sgn * l * 1.08, 0.62, -w * 1.2),
      WestColors.rust,
      facing: Vec3(-sgn * 100, 0.3, 0),
    );
  }
  b.box(-l * 1.1, l * 1.1, 0.6, 0.64, -w * 1.22, -w * 1.1, WestColors.iron);
  b.box(-l * 1.1, l * 1.1, 0.6, 0.64, w * 1.1, w * 1.22, WestColors.iron);
  // ore pile
  b.blob(
    0,
    0.62,
    0,
    0.42,
    0.16,
    0.26,
    7.0,
    WestColors.coal,
    rough: 0.3,
    flat: -0.2,
  );
  b.blob(0.12, 0.7, 0.05, 0.14, 0.1, 0.12, 9.0, WestColors.brass, rough: 0.3);
  for (final x in [-0.3, 0.3]) {
    for (final z in [-w - 0.02, w + 0.02]) {
      b.tube(
        [Vec3(x, 0.13, z - 0.02), Vec3(x, 0.13, z + 0.02)],
        [0.13, 0.13],
        8,
        WestColors.iron,
        caps: true,
      );
    }
  }
}

/// Rails + sleepers along local +x, with ground following [lift] per t.
void westRail(PropBrush b, double length, double Function(double t) lift) {
  const gauge = 0.3;
  final n = (length / 0.5).floor();
  for (var i = 0; i <= n; i++) {
    final x = -length / 2 + i * (length / n);
    final y = lift(i / n);
    b.box(
      x - 0.06,
      x + 0.06,
      y - 0.05,
      y + 0.02,
      -gauge - 0.14,
      gauge + 0.14,
      WestColors.woodDark,
    );
  }
  for (final z in [-gauge, gauge]) {
    for (var i = 0; i < n; i++) {
      final x0 = -length / 2 + i * (length / n);
      final x1 = -length / 2 + (i + 1) * (length / n);
      b.box(
        x0,
        x1,
        math.min(lift(i / n), lift((i + 1) / n)) + 0.02,
        math.max(lift(i / n), lift((i + 1) / n)) + 0.07,
        z - 0.02,
        z + 0.02,
        WestColors.iron,
      );
    }
  }
}

/// Timber mine-shaft entrance (frame + dark opening + lantern).
void westMineEntrance(PropBrush b, PropBrush lit) {
  b.box(-0.7, 0.7, 0.0, 1.35, -0.25, 0.0, WestColors.coal);
  b.box(-0.78, -0.62, -0.1, 1.45, -0.04, 0.16, WestColors.wood);
  b.box(0.62, 0.78, -0.1, 1.45, -0.04, 0.16, WestColors.wood);
  b.box(-0.9, 0.9, 1.35, 1.52, -0.06, 0.2, WestColors.woodDark);
  b.stick(
    const Vec3(-0.7, 0.2, 0.17),
    const Vec3(-0.45, 1.35, 0.17),
    0.03,
    WestColors.woodDark,
  );
  b.stick(
    const Vec3(0.7, 0.2, 0.17),
    const Vec3(0.45, 1.35, 0.17),
    0.03,
    WestColors.woodDark,
  );
  westLantern(b, lit, 0.0, 1.32, 0.2, 1.1);
  b.stick(
    const Vec3(0, 1.35, 0.2),
    const Vec3(0, 1.24, 0.2),
    0.008,
    WestColors.iron,
  );
}

/// Bull skull, with horns, on the ground (or on a post when [raised]).
void westBullSkull(PropBrush b, double seed) {
  b.blob(
    0,
    0.09,
    0,
    0.1,
    0.08,
    0.13,
    seed,
    WestColors.bone,
    rough: 0.1,
    flat: -0.3,
  );
  b.tube(
    [
      const Vec3(0, 0.07, 0.1),
      const Vec3(0, 0.05, 0.22),
      const Vec3(0, 0.04, 0.27),
    ],
    [0.065, 0.05, 0.03],
    5,
    WestColors.boneShade,
    caps: true,
  );
  for (final s in [-1.0, 1.0]) {
    b.tube(
      [
        Vec3(s * 0.08, 0.13, 0.0),
        Vec3(s * 0.2, 0.14, -0.02),
        Vec3(s * 0.3, 0.2, 0.0),
        Vec3(s * 0.34, 0.3, 0.04),
      ],
      [0.034, 0.028, 0.02, 0.0],
      4,
      WestColors.bone,
    );
  }
  for (final s in [-1.0, 1.0]) {
    b.box(
      s * 0.06 - 0.018,
      s * 0.06 + 0.018,
      0.11,
      0.14,
      0.1,
      0.115,
      WestColors.coal,
    );
  }
}

/// Half-buried cattle ribcage and spine.
void westRibcage(PropBrush b, double seed) {
  b.stick(
    const Vec3(-0.5, 0.06, 0),
    const Vec3(0.5, 0.05, 0.02),
    0.03,
    WestColors.bone,
    sides: 4,
  );
  for (var i = 0; i < 5; i++) {
    final x = -0.35 + i * 0.17;
    for (final s in [-1.0, 1.0]) {
      b.tube(
        [
          Vec3(x, 0.07, s * 0.02),
          Vec3(x + 0.01, 0.2, s * 0.14),
          Vec3(x + 0.02, 0.22, s * 0.26),
          Vec3(x + 0.03, 0.12, s * 0.33),
        ],
        [0.022, 0.02, 0.016, 0.0],
        3,
        WestColors.bone,
      );
    }
  }
}

/// Distant frontier building. [kind] 0 saloon, 1 general store, 2 hotel, 3 jail.
/// Local +z is the front. Windows/doors glow in [lit] when [lamps] is true.
void westBuilding(
  PropBrush b,
  PropBrush lit,
  int kind,
  double seed, {
  bool lamps = true,
}) {
  final w = switch (kind) {
    0 => 3.0,
    1 => 2.3,
    2 => 2.8,
    _ => 1.9,
  };
  final h = kind == 2 ? 2.4 : 1.7;
  final d = 2.0;
  final hw = w / 2;
  final wall = switch (kind) {
    0 => WestColors.plank,
    1 => 0xFF8E6B48,
    2 => 0xFFA48560,
    _ => WestColors.weathered,
  };
  // foundation below ground, walls
  b.box(-hw, hw, -0.4, 0.12, -d / 2, d / 2, WestColors.stone);
  b.box(-hw, hw, 0.12, h, -d / 2, d / 2, wall);
  // vertical board lines on the front
  for (var i = 1; i < 8; i++) {
    final x = -hw + i * w / 8;
    b.front(
      x - 0.008,
      x + 0.008,
      0.15,
      h - 0.02,
      d / 2 + 0.004,
      WestColors.woodDark,
    );
  }
  // false front (saloon style) or gable roof
  if (kind == 0 || kind == 1) {
    final fh = h + (kind == 0 ? 0.75 : 0.5);
    b.box(-hw - 0.05, hw + 0.05, h, fh, d / 2 - 0.02, d / 2 + 0.06, wall);
    b.box(
      -hw - 0.09,
      hw + 0.09,
      fh,
      fh + 0.07,
      d / 2 - 0.04,
      d / 2 + 0.1,
      WestColors.woodDark,
    );
    // flat shingle roof behind
    b.box(-hw, hw, h, h + 0.06, -d / 2, d / 2 - 0.02, WestColors.shingle);
    // sign board
    final sy = (h + fh) / 2 - 0.02;
    b.front(
      -hw * 0.72,
      hw * 0.72,
      sy - 0.2,
      sy + 0.2,
      d / 2 + 0.07,
      WestColors.woodDark,
    );
    // sign lettering: brass bars
    for (var i = 0; i < 5; i++) {
      final x = -hw * 0.55 + i * hw * 0.275;
      b.front(
        x,
        x + hw * 0.16,
        sy - 0.07,
        sy + 0.07,
        d / 2 + 0.075,
        WestColors.brass,
      );
    }
  } else {
    final peak = h + 0.7;
    b.quad(
      Vec3(-hw - 0.1, h, d / 2 + 0.12),
      Vec3(hw + 0.1, h, d / 2 + 0.12),
      Vec3(hw + 0.1, peak, 0),
      Vec3(-hw - 0.1, peak, 0),
      WestColors.shingle,
      facing: const Vec3(0, 50, 100),
    );
    b.quad(
      Vec3(-hw - 0.1, h, -d / 2 - 0.12),
      Vec3(hw + 0.1, h, -d / 2 - 0.12),
      Vec3(hw + 0.1, peak, 0),
      Vec3(-hw - 0.1, peak, 0),
      WestColors.shingle,
      facing: const Vec3(0, 50, -100),
    );
    b.tri(Vec3(-hw, h, d / 2), Vec3(hw, h, d / 2), Vec3(0, peak, d / 2), wall);
    b.tri(
      Vec3(-hw - 0.001, h, d / 2 + 0.01),
      Vec3(hw + 0.001, h, d / 2 + 0.01),
      Vec3(0, peak, d / 2 + 0.01),
      wall,
    );
  }
  // porch: roof slab + posts + deck
  final porch = d / 2 + 0.55;
  b.box(-hw - 0.15, hw + 0.15, 0.0, 0.1, d / 2, porch, WestColors.plankPale);
  b.quad(
    Vec3(-hw - 0.2, 1.38, d / 2 + 0.02),
    Vec3(hw + 0.2, 1.38, d / 2 + 0.02),
    Vec3(hw + 0.2, 1.22, porch + 0.1),
    Vec3(-hw - 0.2, 1.22, porch + 0.1),
    WestColors.shingle,
    facing: const Vec3(0, 100, 20),
  );
  b.quad(
    Vec3(-hw - 0.2, 1.38, d / 2 + 0.02),
    Vec3(hw + 0.2, 1.38, d / 2 + 0.02),
    Vec3(hw + 0.2, 1.22, porch + 0.1),
    Vec3(-hw - 0.2, 1.22, porch + 0.1),
    WestColors.woodDark,
    facing: const Vec3(0, -100, 0),
  );
  for (final x in [-hw - 0.1, -hw / 3, hw / 3, hw + 0.1]) {
    b.stick(
      Vec3(x, 0.1, porch),
      Vec3(x, 1.25, porch),
      0.035,
      WestColors.woodDark,
    );
  }
  // door and windows
  final doorX = kind == 3 ? -0.45 : 0.0;
  b.front(
    doorX - 0.28,
    doorX + 0.28,
    0.12,
    1.15,
    d / 2 + 0.012,
    WestColors.woodDark,
  );
  if (kind == 0) {
    // swinging saloon doors
    b.front(
      doorX - 0.27,
      doorX - 0.01,
      0.45,
      0.95,
      d / 2 + 0.03,
      WestColors.plankPale,
    );
    b.front(
      doorX + 0.01,
      doorX + 0.27,
      0.45,
      0.95,
      d / 2 + 0.03,
      WestColors.plankPale,
    );
  }
  final winXs = switch (kind) {
    0 => [-hw * 0.62, hw * 0.62],
    1 => [-hw * 0.6, hw * 0.6],
    2 => [-hw * 0.65, hw * 0.65],
    _ => [hw * 0.45],
  };
  void window(double x, double y) {
    // frame
    b.front(
      x - 0.3,
      x + 0.3,
      y - 0.3,
      y + 0.3,
      d / 2 + 0.012,
      WestColors.woodDark,
    );
    if (lamps) {
      final old = lit.mesh.emissiveLevel;
      lit.mesh.emissiveLevel = 0.85;
      lit.front(
        x - 0.25,
        x + 0.25,
        y - 0.25,
        y + 0.25,
        d / 2 + 0.02,
        WestColors.glass,
      );
      lit.mesh.emissiveLevel = old;
      // cross bars (non-glowing, on top)
      b.front(
        x - 0.01,
        x + 0.01,
        y - 0.25,
        y + 0.25,
        d / 2 + 0.03,
        WestColors.woodDark,
      );
      b.front(
        x - 0.25,
        x + 0.25,
        y - 0.01,
        y + 0.01,
        d / 2 + 0.03,
        WestColors.woodDark,
      );
    } else {
      b.front(
        x - 0.25,
        x + 0.25,
        y - 0.25,
        y + 0.25,
        d / 2 + 0.02,
        WestColors.coal,
      );
    }
  }

  for (final x in winXs) {
    window(x, 0.82);
  }
  if (kind == 2) {
    for (final x in [-hw * 0.65, 0.0, hw * 0.65]) {
      window(x, 1.9);
    }
  }
  if (kind == 0) {
    // balcony rail on the porch roof
    for (var i = 0; i <= 8; i++) {
      final x = -hw + i * w / 8;
      b.stick(
        Vec3(x, 1.4, porch),
        Vec3(x, 1.7, porch),
        0.015,
        WestColors.woodDark,
        sides: 3,
      );
    }
    b.box(-hw, hw, 1.68, 1.73, porch - 0.02, porch + 0.02, WestColors.woodDark);
  }
  if (kind == 3) {
    // iron bars in the window
    for (final x in winXs) {
      for (var i = -1; i <= 1; i++) {
        b.box(
          x + i * 0.12 - 0.01,
          x + i * 0.12 + 0.01,
          0.58,
          1.06,
          d / 2 + 0.04,
          d / 2 + 0.06,
          WestColors.iron,
        );
      }
    }
  }
  // wanted posters by the door and a lantern
  westWanted(b, doorX + 0.62, 0.85, d / 2 + 0.01, 0.2);
  if (lamps) {
    b.stick(
      Vec3(doorX - 0.7, 1.22, porch),
      Vec3(doorX - 0.7, 1.12, porch),
      0.008,
      WestColors.iron,
      sides: 3,
    );
    westLantern(b, lit, doorX - 0.7, 1.12, porch, 1.2);
  }
  // hitching rail
  b.stick(
    Vec3(-hw * 0.7, 0.42, porch + 0.75),
    Vec3(hw * 0.7, 0.42, porch + 0.75),
    0.03,
    WestColors.woodDark,
  );
  for (final x in [-hw * 0.7, hw * 0.7]) {
    b.stick(
      Vec3(x, 0, porch + 0.75),
      Vec3(x, 0.45, porch + 0.75),
      0.03,
      WestColors.woodDark,
    );
  }
}

/// Distant water tower on legs.
void westWaterTower(PropBrush b) {
  for (final sx in [-1.0, 1.0]) {
    for (final sz in [-1.0, 1.0]) {
      b.stick(
        Vec3(sx * 0.62, -0.4, sz * 0.62),
        Vec3(sx * 0.5, 1.9, sz * 0.5),
        0.06,
        WestColors.woodDark,
        taper: 0.9,
      );
    }
  }
  for (final y in [0.6, 1.3]) {
    b.box(-0.58, 0.58, y, y + 0.05, -0.58, -0.5, WestColors.wood);
    b.box(-0.58, 0.58, y, y + 0.05, 0.5, 0.58, WestColors.wood);
  }
  b.tube(
    [Vec3(0, 1.9, 0), Vec3(0, 2.4, 0), Vec3(0, 3.0, 0)],
    [0.7, 0.72, 0.7],
    10,
    WestColors.wood,
    caps: true,
  );
  for (final y in [2.05, 2.5, 2.88]) {
    b.tube(
      [Vec3(0, y, 0), Vec3(0, y + 0.05, 0)],
      [0.735, 0.735],
      10,
      WestColors.iron,
    );
  }
  b.tube(
    [Vec3(0, 3.0, 0), Vec3(0, 3.35, 0)],
    [0.8, 0.0],
    10,
    WestColors.shingle,
  );
  b.stick(
    const Vec3(0.55, 2.2, 0.0),
    const Vec3(0.9, 1.0, 0.0),
    0.05,
    WestColors.iron,
    sides: 4,
  );
}

/// Windmill extras around the hub: tail vane, platform, gearbox, pump rod.
void westWindmillExtras(PropBrush b, double groundDrop) {
  // gearbox behind the wheel + tail boom
  b.box(-0.1, 0.1, -0.1, 0.1, -0.35, -0.02, WestColors.iron);
  b.stick(
    const Vec3(0, 0.0, -0.3),
    const Vec3(0, 0.05, -1.5),
    0.025,
    WestColors.woodDark,
  );
  b.tri(
    const Vec3(0, 0.05, -1.5),
    const Vec3(0, 0.55, -1.35),
    const Vec3(0, 0.1, -0.9),
    WestColors.rust,
  );
  b.tri(
    const Vec3(0, 0.05, -1.5),
    const Vec3(0, -0.4, -1.5),
    const Vec3(0, 0.1, -0.9),
    WestColors.rust,
  );
  // platform
  b.box(-0.65, 0.65, -0.78, -0.72, -0.9, 0.2, WestColors.plank);
  for (final x in [-0.65, 0.65]) {
    b.stick(
      Vec3(x, -0.75, 0.15),
      Vec3(x, -0.3, 0.15),
      0.012,
      WestColors.woodDark,
      sides: 3,
    );
  }
  // pump rod
  b.stick(
    const Vec3(0.0, -0.3, -0.37),
    Vec3(0.0, -groundDrop, -0.37),
    0.014,
    WestColors.iron,
    sides: 3,
  );
}
