// Hand-built low-poly meshes for the scenery layer (animals, plants, the
// steam train of level 11, the sailing ships and lighthouse of level 12).
//
// Every mesh is modelled around the local origin standing on y = 0, facing
// +x, and carries per-triangle colours (`useMeshColors: true`). Meshes with
// glowing parts come with a separate `lit` twin (emissive, drawn unlit at
// night). Built once, lazily.
import 'dart:math' as math;

import 'math3d.dart';
import 'mesh_data.dart';
import 'western_props.dart';

PropBrush _brush(MeshData m, [double yaw = 0.0, double scale = 1.0]) =>
    PropBrush(m, Vec3.zero, yaw: yaw, scale: scale);

int _shade(int argb, double k) {
  int ch(int s) => (((argb >> s) & 0xFF) * k).round().clamp(0, 255);
  return 0xFF000000 | (ch(16) << 16) | (ch(8) << 8) | ch(0);
}

// ---------------------------------------------------------------- animals --

MeshData _buildCow() {
  final m = MeshData();
  final b = _brush(m);
  const hide = 0xFF7A4A30;
  const patch = 0xFFE6DAC4;
  b.box(-0.52, 0.5, 0.46, 0.98, -0.25, 0.25, hide);
  b.box(-0.22, 0.12, 0.5, 1.0, -0.255, 0.255, patch);
  b.box(0.18, 0.4, 0.55, 0.99, -0.256, 0.256, _shade(hide, 0.85));
  for (final x in [-0.4, 0.36]) {
    for (final z in [-0.15, 0.15]) {
      b.box(x - 0.055, x + 0.055, 0.0, 0.48, z - 0.055, z + 0.055, 0xFF4E3223);
      b.box(x - 0.06, x + 0.06, 0.0, 0.07, z - 0.06, z + 0.06, 0xFF2A1D14);
    }
  }
  b.box(0.48, 0.84, 0.6, 1.02, -0.16, 0.16, hide);
  b.box(0.82, 0.92, 0.6, 0.84, -0.12, 0.12, 0xFFD6A48C);
  for (final z in [-1.0, 1.0]) {
    b.stick(
      Vec3(0.6, 1.0, z * 0.14),
      Vec3(0.56, 1.16, z * 0.24),
      0.022,
      WestColors.bone,
      sides: 3,
    );
    b.box(0.62, 0.68, 0.98, 1.06, z * 0.17 - 0.03, z * 0.17 + 0.03, hide);
  }
  b.stick(
    const Vec3(-0.52, 0.92, 0),
    const Vec3(-0.62, 0.46, 0),
    0.02,
    0xFF4E3223,
    sides: 3,
  );
  m.pack();
  return m;
}

MeshData _buildDeer() {
  final m = MeshData();
  final b = _brush(m);
  const coat = 0xFF9A6B3F;
  b.blob(0.0, 0.86, 0.0, 0.46, 0.2, 0.17, 3.0, coat, rough: 0.05);
  b.blob(-0.38, 0.82, 0.0, 0.12, 0.12, 0.1, 5.0, 0xFFE6D8BE, rough: 0.0);
  for (final x in [-0.3, 0.3]) {
    for (final z in [-0.08, 0.08]) {
      b.stick(
        Vec3(x, 0.8, z),
        Vec3(x + (x < 0 ? -0.03 : 0.03), 0.0, z),
        0.025,
        0xFF6E4A2C,
        sides: 3,
        taper: 0.6,
      );
    }
  }
  b.stick(
    const Vec3(0.34, 0.9, 0),
    const Vec3(0.58, 1.38, 0),
    0.07,
    coat,
    sides: 4,
    taper: 0.7,
  );
  b.blob(0.66, 1.42, 0.0, 0.12, 0.08, 0.07, 7.0, coat, rough: 0.0);
  b.blob(0.76, 1.38, 0.0, 0.04, 0.03, 0.03, 8.0, 0xFF2A1D14, rough: 0.0);
  for (final z in [-1.0, 1.0]) {
    b.tri(
      Vec3(0.6, 1.46, z * 0.04),
      Vec3(0.55, 1.62, z * 0.16),
      Vec3(0.66, 1.5, z * 0.06),
      coat,
    );
    // antlers
    b.stick(
      Vec3(0.62, 1.48, z * 0.04),
      Vec3(0.52, 1.82, z * 0.1),
      0.012,
      WestColors.boneShade,
      sides: 3,
    );
    b.stick(
      Vec3(0.55, 1.68, z * 0.09),
      Vec3(0.66, 1.86, z * 0.16),
      0.01,
      WestColors.boneShade,
      sides: 3,
    );
  }
  m.pack();
  return m;
}

MeshData _buildRabbit() {
  final m = MeshData();
  final b = _brush(m);
  const fur = 0xFFB59A78;
  b.blob(0.0, 0.14, 0.0, 0.17, 0.12, 0.1, 2.0, fur, rough: 0.0);
  b.blob(0.16, 0.2, 0.0, 0.08, 0.07, 0.06, 4.0, fur, rough: 0.0);
  for (final z in [-1.0, 1.0]) {
    b.stick(
      Vec3(0.17, 0.25, z * 0.03),
      Vec3(0.12, 0.46, z * 0.04),
      0.018,
      fur,
      sides: 3,
      taper: 0.6,
    );
  }
  b.blob(-0.18, 0.14, 0.0, 0.05, 0.05, 0.05, 6.0, 0xFFF0E8D8, rough: 0.0);
  m.pack();
  return m;
}

/// A few frames of a slithering snake (index = phase step).
final List<MeshData> kSnakeFrames = List<MeshData>.generate(6, (f) {
  final m = MeshData();
  const n = 16;
  final path = List<Vec3>.generate(n, (k) {
    final t = k / (n - 1);
    final ph = t * 9.0 - f * math.pi / 3;
    return Vec3(t * 1.1 - 0.55, 0.045, math.sin(ph) * 0.1 * (0.4 + t));
  });
  final radii = List<double>.generate(n, (k) {
    final t = k / (n - 1);
    return 0.052 * (t < 0.15 ? 0.6 + t * 2.4 : (1.0 - (t - 0.15) * 0.8));
  });
  m.tube(path, radii, 5, caps: true, color: 0xFF8A7448);
  for (var k = 1; k < n - 1; k += 2) {
    final p = path[k];
    m.blob(
      Vec3(p.x, p.y + 0.035, p.z),
      0.03,
      0.014,
      0.04,
      k.toDouble(),
      rough: 0.0,
      color: 0xFF4A3A22,
    );
  }
  m.pack();
  return m;
});

// ----------------------------------------------------------------- plants --

MeshData _blades(int count, double h, int colorA, int colorB, double seed) {
  final m = MeshData();
  final b = _brush(m);
  for (var i = 0; i < count; i++) {
    final a = i * 2.399 + seed;
    final r = 0.02 + 0.07 * terrainNoise(seed, i + 1.0);
    final hh = h * (0.6 + 0.6 * terrainNoise(seed, i + 7.0));
    final lean = (terrainNoise(seed, i + 3.0) - 0.5) * 0.35 * h;
    final x = math.cos(a) * r;
    final z = math.sin(a) * r;
    final w = 0.028 * h + 0.012;
    b.tri(
      Vec3(x - w, 0, z),
      Vec3(x + w, 0, z),
      Vec3(x + lean, hh, z + lean * 0.3),
      i.isEven ? colorA : colorB,
    );
    b.tri(
      Vec3(x, 0, z - w),
      Vec3(x, 0, z + w),
      Vec3(x + lean * 0.8, hh * 0.92, z + lean * 0.5),
      i.isEven ? colorB : colorA,
    );
  }
  m.pack();
  return m;
}

final MeshData kTuftDry = _blades(9, 0.62, 0xFFC4A858, 0xFFA48A44, 1.0);
final MeshData kTuftGreen = _blades(9, 0.55, 0xFF7E9A58, 0xFF5E7A44, 2.0);
final MeshData kTuftTall = _blades(7, 1.1, 0xFFD2B565, 0xFFB09650, 3.0);
final MeshData kTuftFrost = _blades(8, 0.5, 0xFF9BA77C, 0xFF7C8A62, 4.0);
final MeshData kReeds = _blades(8, 0.95, 0xFF7E8A52, 0xFF9C9A5C, 5.0);

MeshData _buildSmallPine(int variant) {
  final m = MeshData();
  final b = _brush(m);
  final green = variant == 0
      ? 0xFF2F5A44
      : variant == 1
      ? 0xFF3A6A4C
      : 0xFF284C3C;
  b.column(0, 0, -0.05, 0.5, 0.07, 0.05, 5, WestColors.woodDark);
  for (var t = 0; t < 4; t++) {
    final y0 = 0.35 + t * 0.42;
    final r = 0.62 - t * 0.12;
    b.tube(
      [Vec3(0, y0, 0), Vec3(0, y0 + 0.68, 0)],
      [r, 0.0],
      7,
      _shade(green, 1.0 + t * 0.06),
      caps: true,
      phase: t * 0.4,
    );
  }
  m.pack();
  return m;
}

final List<MeshData> kSmallPines = List<MeshData>.generate(3, _buildSmallPine);

MeshData _buildPineSnow() {
  final m = MeshData();
  final b = _brush(m);
  b.column(0, 0, -0.05, 0.5, 0.07, 0.05, 5, WestColors.woodDark);
  for (var t = 0; t < 4; t++) {
    final y0 = 0.35 + t * 0.42;
    final r = 0.62 - t * 0.12;
    b.tube(
      [Vec3(0, y0, 0), Vec3(0, y0 + 0.68, 0)],
      [r, 0.0],
      7,
      0xFF30563F,
      caps: true,
      phase: t * 0.4,
    );
    b.tube(
      [Vec3(0, y0 + 0.3, 0), Vec3(0, y0 + 0.68, 0)],
      [r * 0.48, 0.0],
      7,
      0xFFE0EBEA,
      caps: true,
      phase: t * 0.4,
    );
  }
  m.pack();
  return m;
}

final MeshData kSnowPine = _buildPineSnow();

final MeshData kAnimalCow = _buildCow();
final MeshData kAnimalDeer = _buildDeer();
final MeshData kAnimalRabbit = _buildRabbit();

/// Unit puff for smoke / dust devils (lit, alpha colour from the caller).
final MeshData kPuffMesh = () {
  final m = MeshData();
  m.blob(Vec3.zero, 0.5, 0.42, 0.5, 11.0, rough: 0.14);
  m.pack();
  return m;
}();

// ---------------------------------------------------------- steam train ---

const int _kEngineBlack = 0xFF2B2826;
const int _kEngineRed = 0xFF8A2F22;

void _wheelZ(PropBrush b, double x, double y, double z, double r, int color) {
  b.tube(
    [Vec3(x, y, z - 0.035), Vec3(x, y, z + 0.035)],
    [r, r],
    10,
    color,
    caps: true,
  );
  b.tube(
    [Vec3(x, y, z - 0.045), Vec3(x, y, z + 0.045)],
    [r * 0.55, r * 0.55],
    8,
    0xFFB7894B,
    caps: true,
  );
}

/// Locomotive + tender + two freight cars, nose towards +x. Origin: centre of
/// the locomotive on the rail head. Returns (body, glowing parts).
(MeshData, MeshData) buildTrain() {
  final m = MeshData();
  final l = MeshData()..emissiveLevel = 0.9;
  final b = _brush(m);
  final bl = _brush(l);
  // --- locomotive (x -1.9 .. 2.1) ---
  b.box(-1.9, 2.0, 0.42, 0.74, -0.46, 0.46, 0xFF1E1B1A); // frame
  b.tube(
    [const Vec3(-0.9, 1.32, 0), const Vec3(1.7, 1.32, 0)],
    [0.56, 0.56],
    10,
    _kEngineBlack,
    caps: true,
  );
  for (final x in [-0.5, 0.2, 0.9, 1.5]) {
    b.tube(
      [Vec3(x, 1.32, 0), Vec3(x + 0.07, 1.32, 0)],
      [0.575, 0.575],
      10,
      0xFFB8893B,
      caps: false,
    );
  }
  b.tube(
    [const Vec3(1.7, 1.32, 0), const Vec3(1.95, 1.32, 0)],
    [0.5, 0.5],
    10,
    0xFF3A3532,
    caps: true,
  );
  // chimney with flared top
  b.tube(
    [
      const Vec3(1.55, 1.7, 0),
      const Vec3(1.55, 2.2, 0),
      const Vec3(1.55, 2.42, 0),
    ],
    [0.11, 0.13, 0.24],
    8,
    0xFF1C1A19,
    caps: true,
  );
  b.blob(0.35, 1.95, 0.0, 0.16, 0.13, 0.16, 4.0, 0xFFB8893B, rough: 0.02);
  b.blob(-0.2, 1.92, 0.0, 0.12, 0.1, 0.12, 5.0, 0xFF7A5A2C, rough: 0.02);
  // cab
  b.box(-1.9, -0.82, 0.74, 2.18, -0.54, 0.54, _kEngineRed);
  b.box(-2.0, -0.7, 2.18, 2.3, -0.62, 0.62, 0xFF2E2420);
  bl.box(-1.5, -1.2, 1.35, 1.75, 0.535, 0.56, WestColors.glass);
  bl.box(-1.5, -1.2, 1.35, 1.75, -0.56, -0.535, WestColors.glass);
  // wheels
  for (final z in [-0.5, 0.5]) {
    for (final x in [-0.9, 0.0, 0.9]) {
      _wheelZ(b, x, 0.4, z, 0.4, 0xFF2A2523);
    }
    _wheelZ(b, 1.55, 0.24, z, 0.24, 0xFF2A2523);
    b.box(-0.9, 0.9, 0.36, 0.44, z * 1.05 - 0.02, z * 1.05 + 0.02, 0xFF9AA0A4);
  }
  // cow-catcher
  b.tri(
    const Vec3(2.0, 0.42, -0.46),
    const Vec3(2.0, 0.42, 0.46),
    const Vec3(2.5, 0.2, 0),
    0xFF4A3A2E,
  );
  b.tri(
    const Vec3(2.0, 0.74, -0.46),
    const Vec3(2.0, 0.74, 0.46),
    const Vec3(2.5, 0.22, 0),
    0xFF6A3E2C,
  );
  // headlamp
  b.box(1.9, 2.05, 1.52, 1.78, -0.13, 0.13, 0xFF1E1B1A);
  bl.box(2.03, 2.09, 1.55, 1.74, -0.1, 0.1, 0xFFFFE9A8);
  // --- tender (x -4.4 .. -2.2) ---
  b.box(-4.4, -2.2, 0.42, 0.7, -0.44, 0.44, 0xFF1E1B1A);
  b.box(-4.4, -2.2, 0.7, 1.45, -0.5, 0.5, 0xFF4A3A34);
  b.blob(-3.3, 1.5, 0.0, 1.0, 0.28, 0.42, 6.0, WestColors.coal, rough: 0.3);
  for (final z in [-0.45, 0.45]) {
    for (final x in [-3.9, -2.7]) {
      _wheelZ(b, x, 0.3, z, 0.3, 0xFF2A2523);
    }
  }
  b.stick(
    const Vec3(-2.2, 0.55, 0),
    const Vec3(-1.9, 0.55, 0),
    0.04,
    0xFF2A2523,
  );
  // --- two freight cars ---
  for (var i = 0; i < 1; i++) {
    final x0 = -4.6 - i * 3.6;
    final tone = i == 0 ? 0xFF7A3E2C : 0xFF6A5A3C;
    b.box(x0 - 3.2, x0, 0.42, 0.62, -0.46, 0.46, 0xFF1E1B1A);
    b.box(x0 - 3.1, x0 - 0.1, 0.62, 1.78, -0.5, 0.5, tone);
    b.box(x0 - 3.2, x0, 1.78, 1.9, -0.56, 0.56, 0xFF3A2E26);
    for (var k = 0; k < 5; k++) {
      final x = x0 - 2.75 + k * 0.62;
      b.box(x - 0.025, x + 0.025, 0.66, 1.76, 0.5, 0.515, _shade(tone, 0.7));
      b.box(x - 0.025, x + 0.025, 0.66, 1.76, -0.515, -0.5, _shade(tone, 0.7));
    }
    b.box(x0 - 1.9, x0 - 1.2, 0.7, 1.55, 0.5, 0.53, 0xFF2A1D14); // door
    b.box(x0 - 1.9, x0 - 1.2, 0.7, 1.55, -0.53, -0.5, 0xFF2A1D14);
    for (final z in [-0.45, 0.45]) {
      for (final x in [x0 - 2.5, x0 - 0.7]) {
        _wheelZ(b, x, 0.26, z, 0.26, 0xFF2A2523);
      }
    }
    b.stick(Vec3(x0, 0.55, 0), Vec3(x0 + 0.35, 0.55, 0), 0.04, 0xFF2A2523);
  }
  m.pack();
  l.pack();
  return (m, l);
}

// ------------------------------------------------------------------ ships --

/// Hull of a sailing ship, bow towards +x, deck at y = 0 (keel below).
void shipHull(
  PropBrush b,
  double length,
  double beam,
  double depth, {
  int hull = 0xFF5A3A2A,
  int tar = 0xFF2A2420,
  int deck = 0xFF9A7A52,
  int trim = 0xFFB8893B,
}) {
  const n = 14;
  double halfW(double t) =>
      beam / 2 * (0.82 + 0.18 * math.sin(math.pi * t)) * (1 - math.pow(t, 3.2));
  double sheer(double t) =>
      0.1 + 0.22 * math.pow(t, 3.0) + 0.14 * math.pow(1 - t, 3.0);
  double keel(double t) =>
      -depth * (1 - 0.62 * math.pow(t, 3.0) - 0.45 * math.pow(1 - t, 3.0));
  Vec3 at(int i, double wy, double wz, int row) {
    final t = i / n;
    final x = -length / 2 + length * t;
    final w = halfW(t);
    final yd = sheer(t);
    final yb = keel(t);
    return switch (row) {
      0 => Vec3(x, yd, wz * w),
      1 => Vec3(x, yd * 0.4 + yb * 0.6 + 0.0, wz * w * 0.93),
      2 => Vec3(x, yb, wz * w * 0.38),
      _ => Vec3(x, yb, 0),
    };
  }

  for (final side in [-1.0, 1.0]) {
    for (var i = 0; i < n; i++) {
      for (var row = 0; row < 3; row++) {
        final a = at(i, 0, side, row);
        final c = at(i + 1, 0, side, row);
        final d = at(i + 1, 0, side, row + 1);
        final e = at(i, 0, side, row + 1);
        final mid = Vec3(
          (a.x + c.x + d.x + e.x) / 4,
          (a.y + c.y + d.y + e.y) / 4,
          0,
        );
        b.mesh.quad(
          b.p(a.x, a.y, a.z),
          b.p(c.x, c.y, c.z),
          b.p(d.x, d.y, d.z),
          b.p(e.x, e.y, e.z),
          b.p(mid.x, mid.y - 0.5, 0),
          row == 0 ? hull : (row == 1 ? _shade(hull, 0.8) : tar),
        );
      }
    }
  }
  // deck
  for (var i = 0; i < n; i++) {
    final t0 = i / n, t1 = (i + 1) / n;
    final x0 = -length / 2 + length * t0;
    final x1 = -length / 2 + length * t1;
    final w0 = halfW(t0) * 0.94, w1 = halfW(t1) * 0.94;
    final y0 = sheer(t0) - 0.02, y1 = sheer(t1) - 0.02;
    b.mesh.quad(
      b.p(x0, y0, -w0),
      b.p(x1, y1, -w1),
      b.p(x1, y1, w1),
      b.p(x0, y0, w0),
      b.p((x0 + x1) / 2, y0 - 1.0, 0),
      i.isEven ? deck : _shade(deck, 0.9),
    );
  }
  // gunwale trim
  for (final side in [-1.0, 1.0]) {
    for (var i = 0; i < n; i++) {
      final t0 = i / n, t1 = (i + 1) / n;
      final p0 = Vec3(
        -length / 2 + length * t0,
        sheer(t0) + 0.03,
        side * halfW(t0),
      );
      final p1 = Vec3(
        -length / 2 + length * t1,
        sheer(t1) + 0.03,
        side * halfW(t1),
      );
      b.stick(p0, p1, 0.035, trim, sides: 3);
    }
  }
  // stern castle
  final sw = halfW(0.08) * 0.9;
  b.box(
    -length / 2 + 0.05,
    -length / 2 + length * 0.2,
    0.1,
    0.62,
    -sw,
    sw,
    _shade(hull, 1.05),
  );
  b.box(
    -length / 2 + 0.0,
    -length / 2 + length * 0.2 + 0.05,
    0.62,
    0.7,
    -sw - 0.03,
    sw + 0.03,
    deck,
  );
}

/// A tall ship. Origin: waterline/deck centre; bow +x. Masts reach
/// [mastTop] above the deck. Returns (body, glowing parts).
(MeshData, MeshData) buildShip({
  double length = 6.2,
  double beam = 1.7,
  double depth = 0.7,
  double mastTop = 3.4,
  int masts = 2,
  int canvas = 0xFFE2D6B6,
  int hull = 0xFF5A3A2A,
  bool furled = false,
}) {
  final m = MeshData();
  final l = MeshData()..emissiveLevel = 0.9;
  final b = _brush(m);
  final bl = _brush(l);
  shipHull(b, length, beam, depth, hull: hull);
  // bowsprit
  b.stick(
    Vec3(length / 2 - 0.1, 0.3, 0),
    Vec3(length / 2 + 0.85, 0.75, 0),
    0.045,
    WestColors.woodDark,
    sides: 4,
    taper: 0.6,
  );
  final xs = masts == 1
      ? [0.2]
      : masts == 2
      ? [-0.28 * length / 2, 0.42 * length / 2]
      : [-0.45 * length / 2, 0.0, 0.5 * length / 2];
  for (var k = 0; k < xs.length; k++) {
    final x = xs[k];
    final top = mastTop * (k == xs.length - 1 && xs.length > 1 ? 0.82 : 1.0);
    b.stick(
      Vec3(x, 0.0, 0),
      Vec3(x, top, 0),
      0.055,
      WestColors.woodDark,
      sides: 4,
      taper: 0.55,
    );
    // yards + sails
    final levels = top > 2.6 ? 3 : 2;
    for (var s = 0; s < levels; s++) {
      final yy = top * (0.34 + s * 0.27);
      final w = (0.95 - s * 0.16) * (beam / 1.7 + 0.35);
      b.stick(
        Vec3(x, yy, -w),
        Vec3(x, yy, w),
        0.03,
        WestColors.woodDark,
        sides: 3,
      );
      final h = top * (furled ? 0.06 : 0.2);
      // square sail billowing slightly towards +x
      b.mesh.quad(
        b.p(x, yy - 0.04, -w * 0.94),
        b.p(x, yy - 0.04, w * 0.94),
        b.p(x + 0.16, yy - h * 0.55, w * 0.8),
        b.p(x + 0.16, yy - h * 0.55, -w * 0.8),
        b.p(x - 5, yy, 0),
        s.isEven ? canvas : _shade(canvas, 0.93),
      );
      b.mesh.quad(
        b.p(x, yy - 0.04, -w * 0.94),
        b.p(x + 0.16, yy - h * 0.55, -w * 0.8),
        b.p(x + 0.16, yy - h * 0.55, w * 0.8),
        b.p(x, yy - 0.04, w * 0.94),
        b.p(x + 5, yy, 0),
        _shade(canvas, 0.8),
      );
    }
    // shrouds
    for (final z in [-1.0, 1.0]) {
      b.stick(
        Vec3(x, top * 0.92, 0),
        Vec3(x - 0.35, 0.1, z * beam * 0.42),
        0.008,
        WestColors.iron,
        sides: 3,
      );
      b.stick(
        Vec3(x, top * 0.92, 0),
        Vec3(x + 0.4, 0.1, z * beam * 0.42),
        0.008,
        WestColors.iron,
        sides: 3,
      );
    }
    // crow's nest lantern
    bl.blob(
      x,
      top + 0.07,
      0.0,
      0.05,
      0.06,
      0.05,
      k.toDouble(),
      0xFFFFD9A0,
      rough: 0.0,
    );
  }
  // stays between masts and to bow
  for (var k = 0; k + 1 < xs.length; k++) {
    b.stick(
      Vec3(xs[k], mastTop * 0.9, 0),
      Vec3(xs[k + 1], mastTop * 0.7, 0),
      0.008,
      WestColors.iron,
      sides: 3,
    );
  }
  b.stick(
    Vec3(xs.last, mastTop * 0.8, 0),
    Vec3(length / 2 + 0.8, 0.74, 0),
    0.008,
    WestColors.iron,
    sides: 3,
  );
  // stern lantern + cabin window glow
  bl.blob(
    -length / 2 + 0.05,
    0.95,
    0.0,
    0.07,
    0.09,
    0.07,
    3.0,
    0xFFFFD9A0,
    rough: 0.0,
  );
  b.stick(
    Vec3(-length / 2 + 0.05, 0.66, 0),
    Vec3(-length / 2 + 0.05, 0.9, 0),
    0.02,
    WestColors.iron,
    sides: 3,
  );
  for (final z in [-1.0, 1.0]) {
    bl.box(
      -length / 2 + 0.5,
      -length / 2 + 0.68,
      0.28,
      0.46,
      z * beam * 0.37,
      z * beam * 0.37 + z * 0.02,
      WestColors.glass,
    );
  }
  m.pack();
  l.pack();
  return (m, l);
}

/// Timber cradle a ship stands in (dry dock), centred on the origin.
MeshData buildCradle(double length) {
  final m = MeshData();
  final b = _brush(m);
  const wood = 0xFF6A4A32;
  final n = (length / 1.5).floor();
  for (var i = 0; i <= n; i++) {
    final x = -length / 2 + length * i / n;
    for (final z in [-0.75, 0.75]) {
      b.stick(
        Vec3(x, -0.9, z * 1.1),
        Vec3(x, 0.0, z * 0.55),
        0.07,
        wood,
        sides: 4,
      );
    }
    b.box(x - 0.09, x + 0.09, -0.95, -0.8, -0.95, 0.95, 0xFF4A3526);
  }
  b.box(-length / 2, length / 2, -0.88, -0.78, -0.12, 0.12, 0xFF4A3526);
  m.pack();
  return m;
}

// ------------------------------------------------------------ lighthouse ---

/// Round tower with red/white bands and a glass lantern room. Origin: base
/// centre. Returns (body, glowing lantern).
(MeshData, MeshData) buildLighthouse({double height = 5.0}) {
  final m = MeshData();
  final l = MeshData()..emissiveLevel = 0.9;
  final b = _brush(m);
  final bl = _brush(l);
  final bands = 5;
  for (var i = 0; i < bands; i++) {
    final y0 = -0.4 + (height + 0.4) * i / bands;
    final y1 = -0.4 + (height + 0.4) * (i + 1) / bands + 0.01;
    double rr(double y) => 0.78 - (y / height) * 0.3;
    b.tube(
      [Vec3(0, y0, 0), Vec3(0, y1, 0)],
      [rr(y0), rr(y1)],
      10,
      i.isEven ? 0xFFB9422F : 0xFFE6DCC4,
      caps: false,
      phase: 0.3,
    );
  }
  b.tube(
    [Vec3(0, -0.5, 0), Vec3(0, -0.4, 0)],
    [1.05, 1.0],
    10,
    0xFF4A4642,
    caps: true,
  );
  // gallery
  b.tube(
    [Vec3(0, height, 0), Vec3(0, height + 0.1, 0)],
    [0.72, 0.72],
    10,
    0xFF2A2523,
    caps: true,
  );
  for (var i = 0; i < 10; i++) {
    final a = i * kTau / 10;
    b.stick(
      Vec3(math.cos(a) * 0.7, height + 0.1, math.sin(a) * 0.7),
      Vec3(math.cos(a) * 0.7, height + 0.36, math.sin(a) * 0.7),
      0.014,
      0xFF2A2523,
      sides: 3,
    );
  }
  // lantern room
  bl.tube(
    [Vec3(0, height + 0.1, 0), Vec3(0, height + 0.62, 0)],
    [0.33, 0.33],
    8,
    0xFFFFEBB0,
    caps: false,
  );
  for (var i = 0; i < 4; i++) {
    final a = i * kTau / 4 + 0.4;
    b.stick(
      Vec3(math.cos(a) * 0.34, height + 0.1, math.sin(a) * 0.34),
      Vec3(math.cos(a) * 0.34, height + 0.62, math.sin(a) * 0.34),
      0.025,
      0xFF2A2523,
      sides: 3,
    );
  }
  b.tube(
    [Vec3(0, height + 0.62, 0), Vec3(0, height + 1.0, 0)],
    [0.46, 0.0],
    10,
    0xFF2E2825,
    caps: true,
  );
  b.stick(
    Vec3(0, height + 1.0, 0),
    Vec3(0, height + 1.28, 0),
    0.02,
    0xFF2A2523,
    sides: 3,
  );
  m.pack();
  l.pack();
  return (m, l);
}

// ------------------------------------------------------------------- crane --

/// Wooden harbour crane: A-frame tower with a leaning jib (towards +x) and a
/// hanging rope. Origin: base centre.
MeshData buildCrane({double height = 3.6}) {
  final m = MeshData();
  final b = _brush(m);
  const wood = 0xFF5E4430;
  for (final sx in [-1.0, 1.0]) {
    for (final sz in [-1.0, 1.0]) {
      b.stick(
        Vec3(sx * 0.62, -0.2, sz * 0.5),
        Vec3(sx * 0.14, height, sz * 0.12),
        0.07,
        wood,
        sides: 4,
        taper: 0.8,
      );
    }
  }
  for (var i = 0; i < 4; i++) {
    final y = 0.4 + i * (height - 0.7) / 3;
    final w = 0.56 - i * 0.12;
    for (final sz in [-1.0, 1.0]) {
      b.stick(
        Vec3(-w, y, sz * (w * 0.8)),
        Vec3(w, y, sz * (w * 0.8)),
        0.035,
        wood,
        sides: 3,
      );
    }
    b.stick(Vec3(-w, y, -w * 0.8), Vec3(-w, y, w * 0.8), 0.035, wood, sides: 3);
    b.stick(Vec3(w, y, -w * 0.8), Vec3(w, y, w * 0.8), 0.035, wood, sides: 3);
  }
  // jib
  b.stick(
    Vec3(-0.6, height - 0.5, 0),
    Vec3(3.4, height + 0.9, 0),
    0.07,
    0xFF4A3526,
    sides: 4,
    taper: 0.6,
  );
  b.stick(
    Vec3(0.6, height + 0.05, 0),
    Vec3(3.3, height + 0.9, 0),
    0.03,
    WestColors.iron,
    sides: 3,
  );
  b.stick(
    Vec3(-0.6, height - 0.5, 0),
    Vec3(-1.4, height - 0.9, 0),
    0.05,
    0xFF4A3526,
    sides: 4,
  );
  b.box(
    -1.7,
    -1.1,
    height - 1.3,
    height - 0.8,
    -0.25,
    0.25,
    0xFF3A322C,
  ); // counterweight
  // hanging rope + hook
  b.stick(
    Vec3(3.3, height + 0.9, 0),
    Vec3(3.3, height - 1.0, 0),
    0.012,
    WestColors.rope,
    sides: 3,
  );
  b.box(3.2, 3.4, height - 1.12, height - 1.0, -0.05, 0.05, WestColors.iron);
  b.box(3.0, 3.6, height - 1.7, height - 1.12, -0.3, 0.3, WestColors.plank);
  m.pack();
  return m;
}

// -------------------------------------------------------- timber trestle ---

/// One old trestle bent (two splayed legs, braces, cap beam) with broken rail
/// stubs on top. Origin: centre of the foot, [height] up to the cap.
MeshData buildTrestleBent(double height, {double foot = 1.5}) {
  final m = MeshData();
  final b = _brush(m);
  const wood = 0xFF6A4E36;
  const worn = 0xFF846A4C;
  for (final sz in [-1.0, 1.0]) {
    for (final sx in [-1.0, 1.0]) {
      b.stick(
        Vec3(sx * foot / 2, 0.0, sz * 0.12),
        Vec3(sx * 0.28, height, sz * 0.12),
        0.09,
        sx > 0 ? wood : worn,
        sides: 4,
        taper: 0.85,
      );
    }
  }
  final rows = math.max(2, (height / 1.1).floor());
  for (var i = 1; i <= rows; i++) {
    final t = i / (rows + 1);
    final y = height * t;
    final w = foot / 2 + (0.28 - foot / 2) * t;
    for (final sz in [-1.0, 1.0]) {
      b.stick(
        Vec3(-w, y, sz * 0.12),
        Vec3(w, y, sz * 0.12),
        0.05,
        worn,
        sides: 3,
      );
    }
    // diagonal braces
    final t0 = (i - 1) / (rows + 1);
    final w0 = foot / 2 + (0.28 - foot / 2) * t0;
    final y0 = height * t0;
    for (final sz in [-1.0, 1.0]) {
      final dir = (i + (sz > 0 ? 1 : 0)).isEven ? 1.0 : -1.0;
      b.stick(
        Vec3(-w0 * dir, y0, sz * 0.15),
        Vec3(w * dir, y, sz * 0.15),
        0.03,
        wood,
        sides: 3,
      );
    }
  }
  // cap
  b.box(-0.55, 0.55, height, height + 0.16, -0.38, 0.38, 0xFF4A3526);
  for (var i = 0; i < 3; i++) {
    final z = -0.3 + i * 0.3;
    b.box(
      -0.5,
      0.5,
      height + 0.16,
      height + 0.22,
      z - 0.04,
      z + 0.04,
      0xFF2A2420,
    );
  }
  m.pack();
  return m;
}

/// Rusted rail stub sticking out of a trestle cap towards the gap.
MeshData buildRailStub(double length) {
  final m = MeshData();
  final b = _brush(m);
  for (final z in [-0.2, 0.2]) {
    b.box(0, length, 0.0, 0.09, z - 0.025, z + 0.025, 0xFF6A3E2A);
  }
  for (var i = 0; i < 3; i++) {
    final x = 0.1 + i * 0.4;
    if (x < length) b.box(x, x + 0.14, -0.08, 0.0, -0.32, 0.32, 0xFF3A2A20);
  }
  m.pack();
  return m;
}

// ----------------------------------------------------------- signal / etc ---

/// Railway semaphore signal; lamp is drawn separately. Origin: pole foot.
MeshData buildSignal() {
  final m = MeshData();
  final b = _brush(m);
  b.column(0, 0, -0.1, 2.5, 0.06, 0.05, 6, 0xFF3A322C);
  b.box(-0.2, 0.24, 2.2, 2.38, -0.04, 0.04, 0xFFB03A28);
  b.box(-0.12, 0.12, 2.38, 2.44, -0.045, 0.045, 0xFFE6D3AE);
  b.box(-0.1, 0.1, 1.78, 2.05, -0.11, 0.11, 0xFF2A2523);
  b.box(-0.16, 0.16, 0.9, 1.0, -0.03, 0.03, 0xFFE6D3AE);
  b.box(-0.18, 0.18, 0.5, 0.58, -0.03, 0.03, 0xFFE6D3AE);
  m.pack();
  return m;
}

/// Simple unit cube mesh with a colour override (for lamp discs etc.).
final MeshData kLampMesh = () {
  final m = MeshData();
  m.blob(Vec3.zero, 0.5, 0.5, 0.5, 1.0, rough: 0.0);
  m.pack();
  return m;
}();
