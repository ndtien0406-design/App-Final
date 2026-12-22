// Procedural meshes for bridges, props, and vehicles.
import 'dart:math' as math;
import '../core/models.dart';
import 'directional_shadows.dart' show ShadowCaster;
import 'glb_loader.dart';
import 'math3d.dart';
import 'mesh_data.dart';
import 'scene_style.dart';
import 'quality.dart';
import 'terrain_gen.dart';
import 'vehicle_models.dart';
import 'vehicle_render.dart';

const double kDeckHalf = 0.66;
const double kTrussZ = 0.9;

double radToDeg(double rad) => rad * 180.0 / math.pi;

class BridgeMeshes {
  BridgeMeshes._();

  /// Purely visual extras (plank grain, iron straps, rope whipping, anchor
  /// bands). Never changes physics or the footprint of the members; switch
  /// off on low quality to save triangles.
  static bool detail = true;

  static final MeshData beamMesh = _buildUnitBeam();
  static final MeshData beamBands = _buildBeamBands();
  static final MeshData girderMesh = _buildUnitGirder();

  static final Map<int, MeshData> _ropes = {};
  static MeshData rope(int turns) =>
      _ropes.putIfAbsent(turns, () => _buildUnitRope(turns));

  static final Map<int, List<MeshData>> _decks = {};
  static List<MeshData> deck(int count) =>
      _decks.putIfAbsent(count, () => _buildUnitDeck(count));

  static final Map<int, List<List<MeshData?>>> _splitDecks = {};
  static List<List<MeshData?>> splitDeck(int count) =>
      _splitDecks.putIfAbsent(count, () => _buildSplitDeck(count));

  static MeshData _buildUnitBeam() {
    const c = 0.36;
    const poly = [
      (0.5, c),
      (c, 0.5),
      (-c, 0.5),
      (-0.5, c),
      (-0.5, -c),
      (-c, -0.5),
      (c, -0.5),
      (0.5, -c),
    ];
    final m = MeshData()
      ..extrude(poly, -0.5, 0.5, (u, v, w) => Vec3(w, u, v))
      ..pack();
    return m;
  }

  /// Iron straps hugging a unit wooden beam (iron colour), 3 per beam.
  static MeshData _buildBeamBands() {
    final m = MeshData();
    for (final x in [-0.4, 0.0, 0.4]) {
      m.box(x - 0.018, x + 0.018, -0.535, 0.535, -0.535, 0.535);
    }
    m.pack();
    return m;
  }

  static MeshData _buildUnitGirder() {
    final m = MeshData()
      ..box(-0.5, 0.5, 0.3, 0.5, -0.5, 0.5)
      ..box(-0.5, 0.5, -0.5, -0.3, -0.5, 0.5)
      ..box(-0.5, 0.5, -0.3, 0.3, -0.14, 0.14);
    for (var k = 1; k < 6; k++) {
      final x = -0.5 + k / 6.0;
      for (final z in [-0.32, 0.32]) {
        m.box(x - 0.012, x + 0.012, -0.3, 0.3, z - 0.18, z + 0.18);
      }
    }
    m.pack();
    return m;
  }

  static MeshData _buildUnitRope(int turns) {
    final rings = turns * 3 + 1;
    final path = List<Vec3>.generate(
      rings,
      (i) => Vec3(-0.5 + i / (rings - 1), 0, 0),
    );
    final m = MeshData()
      ..tube(
        path,
        List<double>.filled(rings, 0.55),
        6,
        rib: 0.3,
        twist: math.pi / 3 / 1.5,
        caps: true,
      );
    // Whipping: tight wraps lashed at both ends and in the middle.
    for (final x in [-0.46, 0.0, 0.46]) {
      m.tube(
        [Vec3(x - 0.025, 0, 0), Vec3(x + 0.025, 0, 0)],
        [0.66, 0.66],
        6,
        phase: 0.3,
      );
    }
    m.pack();
    return m;
  }

  static List<MeshData> _buildUnitDeck(int count) {
    final even = MeshData();
    final odd = MeshData();
    final nails = MeshData();
    final step = 1.0 / count;
    final gap = 0.035 * step;
    for (var i = 0; i < count; i++) {
      final x0 = i * step + gap;
      final x1 = (i + 1) * step - gap;
      final cx = 0.12 * step;
      final top = 0.05 + 0.008 * (terrainNoise(i.toDouble(), 1.0) - 0.5);
      final poly = [
        (x0, -0.05),
        (x1, -0.05),
        (x1, top - 0.02),
        (x1 - cx, top),
        (x0 + cx, top),
        (x0, top - 0.02),
      ];
      final z0 = -kDeckHalf - 0.04 * terrainNoise(i.toDouble(), 2.0);
      final z1 = kDeckHalf + 0.04 * terrainNoise(i.toDouble(), 3.0);
      (i % 2 == 0 ? even : odd).extrude(
        poly,
        z0,
        z1,
        (u, v, w) => Vec3(u, v, w),
      );
      final mid = (x0 + x1) / 2;
      // Wood grain: two dark streaks along the plank and a knot.
      final gy = top + 0.0015;
      for (final f in [0.3, 0.68]) {
        final gx = x0 + (x1 - x0) * f;
        final gw = 0.012 * step;
        final gz0 = z0 + 0.12 + 0.2 * terrainNoise(i.toDouble(), f * 9);
        final gz1 = z1 - 0.12 - 0.2 * terrainNoise(i.toDouble(), f * 7);
        nails.quad(
          Vec3(gx - gw, gy, gz0),
          Vec3(gx + gw, gy, gz0),
          Vec3(gx + gw, gy, gz1),
          Vec3(gx - gw, gy, gz1),
          Vec3(gx, gy - 1, (gz0 + gz1) / 2),
        );
      }
      for (final z in [-kDeckHalf + 0.03, kDeckHalf - 0.03]) {
        for (final dx in [-0.22, 0.22]) {
          final nx = mid + dx * step;
          nails.box(
            nx - 0.05 * step,
            nx + 0.05 * step,
            top - 0.01,
            top + 0.008,
            z - 0.018,
            z + 0.018,
          );
        }
      }
    }
    even.pack();
    odd.pack();
    nails.pack();
    return [even, odd, nails];
  }

  static List<List<MeshData?>> _buildSplitDeck(int count) {
    final ranges = [
      List<int>.generate(count ~/ 2, (i) => i),
      List<int>.generate(count - count ~/ 2, (i) => count ~/ 2 + i),
    ];
    return List<List<MeshData?>>.generate(2, (side) {
      final range = ranges[side];
      final boards = [MeshData(), MeshData()];
      for (final i in range) {
        final center = (i + 0.5) / count - side;
        final half = 0.465 / count;
        boards[i % 2].box(
          center - half,
          center + half,
          -0.1,
          0.0,
          -kDeckHalf,
          kDeckHalf,
        );
      }
      return List<MeshData?>.generate(2, (shade) {
        if (!range.any((i) => i % 2 == shade)) return null;
        boards[shade].pack();
        return boards[shade];
      });
    });
  }
}

void renderBlock(
  SoftwareRenderer3D r,
  Camera3D cam,
  Vec3 at,
  Vec3 size,
  int color, {
  double rollDeg = 0.0,
  bool unlit = false,
  double metallic = 0.0,
  double depthBias = 0.0,
}) {
  r.submitMesh(
    cam,
    MeshData.unitCube,
    color,
    px: at.x,
    py: at.y,
    pz: at.z,
    rzDeg: rollDeg,
    sx: size.x,
    sy: size.y,
    sz: size.z,
    unlit: unlit,
    metallic: metallic,
    depthBias: depthBias,
  );
}

void renderDeckMember(
  SoftwareRenderer3D r,
  Camera3D cam,
  double x1,
  double y1,
  double x2,
  double y2,
  double? stress,
  bool broken,
  double thick,
  double drop,
  double restLength, {
  bool highlightRoute = false,
}) {
  final dx = x2 - x1;
  final dy = y2 - y1;
  final length = hypot2d(dx, dy);
  if (length < 1e-4) return;
  final angle = math.atan2(dy, dx);
  final count = math.max(3, (restLength / 0.34).toInt());

  if (broken) {
    final halves = BridgeMeshes.splitDeck(count);
    for (var side = 0; side < 2; side++) {
      final left = side == 0;
      final sag = angle + drop * (left ? -0.5 : 0.5);
      final px = left ? x1 : x2;
      final py = left ? y1 : y2;
      final deg = radToDeg(sag);
      if (halves[side][0] != null) {
        r.submitMesh(
          cam,
          halves[side][0]!,
          SceneStyle.plank,
          px: px,
          py: py,
          rzDeg: deg,
          sx: length,
          sy: thick,
        );
      }
      if (halves[side][1] != null) {
        r.submitMesh(
          cam,
          halves[side][1]!,
          SceneStyle.plankAlt,
          px: px,
          py: py,
          rzDeg: deg,
          sx: length,
          sy: thick,
        );
      }
    }
    return;
  }

  // Color the validated route on the existing deck geometry so it stays
  // aligned under camera rotation and as the bridge deforms.
  final showRoute = highlightRoute && (stress ?? 0) < 0.8;
  final parts = BridgeMeshes.deck(count);
  final px = x1 + math.sin(angle) * 0.05;
  final py = y1 - math.cos(angle) * 0.05;
  final deg = radToDeg(angle);
  r.submitMesh(
    cam,
    parts[0],
    showRoute ? 0xFF68BF8C : SceneStyle.plank,
    px: px,
    py: py,
    rzDeg: deg,
    sx: length,
    sy: thick,
  );
  r.submitMesh(
    cam,
    parts[1],
    showRoute ? 0xFF4EA876 : SceneStyle.plankAlt,
    px: px,
    py: py,
    rzDeg: deg,
    sx: length,
    sy: thick,
  );
  r.submitMesh(
    cam,
    parts[2],
    SceneStyle.iron,
    px: px,
    py: py,
    rzDeg: deg,
    sx: length,
    sy: thick,
  );

  final tint = SceneStyle.stressColor(stress) ?? SceneStyle.stringer;
  final ca = math.cos(angle);
  final sa = math.sin(angle);
  // Stringer local center (0.5 * length, -0.06 * thick, ±DECK_HALF)
  final sx = px + ca * (0.5 * length) - sa * (-0.06 * thick);
  final sy = py + sa * (0.5 * length) + ca * (-0.06 * thick);
  for (final z in [-kDeckHalf, kDeckHalf]) {
    renderBlock(
      r,
      cam,
      Vec3(sx, sy, z),
      Vec3(length, 0.22 * thick, 0.07),
      tint,
      rollDeg: deg,
    );
  }
}

void renderTrussMember(
  SoftwareRenderer3D r,
  Camera3D cam,
  double x1,
  double y1,
  double x2,
  double y2,
  BridgeMaterial material,
  double? stress,
  bool broken,
  double thick,
  double drop,
  double restLength,
) {
  final dx = x2 - x1;
  final dy = y2 - y1;
  final length = hypot2d(dx, dy);
  if (length < 1e-4) return;
  final angle = math.atan2(dy, dx);
  final depth = (material == BridgeMaterial.cable ? 0.06 : 0.15) * thick;

  if (broken) {
    final half = length * 0.42;
    for (var i = 0; i < 2; i++) {
      final x = i == 0 ? x1 : x2;
      final y = i == 0 ? y1 : y2;
      final dir = i == 0 ? angle : angle + math.pi;
      final sag = dir + drop * (math.cos(dir) >= 0 ? -0.55 : 0.55);
      final cx = x + math.cos(sag) * half / 2;
      final cy = y + math.sin(sag) * half / 2;
      final deg = radToDeg(sag);
      for (final z in [-kTrussZ, kTrussZ]) {
        renderBlock(
          r,
          cam,
          Vec3(cx, cy, z),
          Vec3(half, depth, depth),
          SceneStyle.broken,
          rollDeg: deg,
        );
      }
    }
    return;
  }

  final color =
      SceneStyle.stressColor(stress) ?? SceneStyle.materialColor(material);
  final mesh = switch (material) {
    BridgeMaterial.cable => BridgeMeshes.rope(
      (restLength / 0.13).toInt().clamp(2, 90),
    ),
    BridgeMaterial.steel => BridgeMeshes.girderMesh,
    _ => BridgeMeshes.beamMesh,
  };
  final deg = radToDeg(angle);
  final metallic =
      (material == BridgeMaterial.steel || material == BridgeMaterial.hydraulic)
      ? 0.5
      : 0.0;
  for (final z in [-kTrussZ, kTrussZ]) {
    r.submitMesh(
      cam,
      mesh,
      color,
      px: (x1 + x2) / 2,
      py: (y1 + y2) / 2,
      pz: z,
      rzDeg: deg,
      sx: length,
      sy: depth,
      sz: depth,
      metallic: metallic,
    );
    if (BridgeMeshes.detail && material == BridgeMaterial.wood) {
      r.submitMesh(
        cam,
        BridgeMeshes.beamBands,
        SceneStyle.iron,
        px: (x1 + x2) / 2,
        py: (y1 + y2) / 2,
        pz: z,
        rzDeg: deg,
        sx: length,
        sy: depth,
        sz: depth,
      );
    }
    if (material == BridgeMaterial.hydraulic) {
      renderBlock(
        r,
        cam,
        Vec3(x1 + dx * 0.3, y1 + dy * 0.3, z),
        Vec3(length * 0.5, 0.24, 0.2),
        SceneStyle.steel,
        rollDeg: deg,
        metallic: 0.5,
      );
    }
  }
}

void renderBrace(
  SoftwareRenderer3D r,
  Camera3D cam,
  double x,
  double y,
  bool onDeck,
) {
  final level = onDeck ? y - 0.26 : y;
  renderBlock(
    r,
    cam,
    Vec3(x, level, 0),
    const Vec3(0.12, 0.12, kTrussZ * 2),
    SceneStyle.post,
  );
  final plateY = onDeck ? y - 0.11 : y;
  final plate = onDeck ? 0.12 : 0.17;
  final plateMesh = MeshData.cachedCylinder(plate, 0.04, 8);
  final boltMesh = MeshData.cachedCylinder(0.055, 0.06, 6);
  for (final z in [-kTrussZ, kTrussZ]) {
    final s = z > 0 ? 1.0 : -1.0;
    r.submitMesh(
      cam,
      plateMesh,
      SceneStyle.iron,
      px: x,
      py: plateY,
      pz: z + s * 0.09,
      rxDeg: 90,
    );
    r.submitMesh(
      cam,
      boltMesh,
      SceneStyle.brass,
      px: x,
      py: plateY,
      pz: z + s * 0.12,
      rxDeg: 90,
      metallic: 0.5,
    );
  }
}

void renderGoalFlag(SoftwareRenderer3D r, Camera3D cam, SceneGrid grid) {
  final x = grid.right + 1.6;
  final y = grid.y(grid.end.y);
  renderBlock(
    r,
    cam,
    Vec3(x, y + 0.65, -1.3),
    const Vec3(0.07, 1.3, 0.07),
    SceneStyle.post,
  );
  renderBlock(
    r,
    cam,
    Vec3(x + 0.17, y + 1.13, -1.27),
    const Vec3(0.3, 0.32, 0.03),
    SceneStyle.brick,
  );
  r.submitMesh(
    cam,
    MeshData.unitCube,
    SceneStyle.brick,
    px: x + 0.43,
    py: y + 1.11,
    pz: -1.31,
    ryDeg: 22,
    rzDeg: -6,
    sx: 0.27,
    sy: 0.29,
    sz: 0.03,
  );
  r.submitMesh(
    cam,
    MeshData.cachedCylinder(0.05, 0.05, 6),
    SceneStyle.brass,
    px: x,
    py: y + 1.33,
    pz: -1.3,
    metallic: 0.6,
  );
}

final _waterTank = _buildWaterTank();

MeshData _buildWaterTank() {
  const sides = 14;
  const bodyRadius = 0.82;
  const bandRadius = 0.84;
  // Profile of the exposed surface. The bands share edges with the wooden
  // shell, so neither the cap nor the wood can cover a band during depth sort.
  final rings = <(double, double, int)>[
    (0, 0, SceneStyle.wood),
    (0, bodyRadius, SceneStyle.wood),
  ];
  for (final center in [0.16, 0.53, 0.91]) {
    final lower = center - 0.0325;
    final upper = center + 0.0325;
    rings.addAll([
      (lower, bodyRadius, SceneStyle.wood),
      (lower, bandRadius, SceneStyle.iron),
      (upper, bandRadius, SceneStyle.iron),
      (upper, bodyRadius, SceneStyle.iron),
    ]);
  }
  rings.addAll([
    (1.10, bodyRadius, SceneStyle.wood),
    (1.10, 0.92, SceneStyle.steel),
    (1.20, 0.92, SceneStyle.steel),
    (1.20, 0.55, SceneStyle.steel),
    (1.37, 0.55, SceneStyle.steel),
    (1.37, 0, SceneStyle.steel),
  ]);
  final mesh = MeshData();
  for (var i = 0; i < sides; i++) {
    final a = i * 2 * math.pi / sides;
    final b = (i + 1) % sides * 2 * math.pi / sides;
    final center = (i + 0.5) * 2 * math.pi / sides;
    for (var row = 1; row < rings.length; row++) {
      final (lowY, lowRadius, _) = rings[row - 1];
      final (highY, highRadius, color) = rings[row];
      final normal = Vec3(
        (highY - lowY) * math.cos(center),
        lowRadius - highRadius,
        (highY - lowY) * math.sin(center),
      );
      final p = Vec3(lowRadius * math.cos(a), lowY, lowRadius * math.sin(a));
      final q = Vec3(lowRadius * math.cos(b), lowY, lowRadius * math.sin(b));
      final s = Vec3(highRadius * math.cos(a), highY, highRadius * math.sin(a));
      final t = Vec3(highRadius * math.cos(b), highY, highRadius * math.sin(b));
      mesh.tri(p, q, t, normal, color);
      mesh.tri(p, t, s, normal, color);
    }
  }
  return mesh..pack();
}

void renderWaterTower(SoftwareRenderer3D r, Camera3D cam, SceneGrid grid) {
  const z = -4.6;
  final x = grid.bankEdge(1, z) + 3.4;
  final deck = grid.bankHeight(1, x, z) + 1.8;
  for (final dx in [-0.49, 0.49]) {
    for (final dz in [-0.49, 0.49]) {
      final foot = grid.bankHeight(1, x + dx, z + dz) - 0.25;
      renderBlock(
        r,
        cam,
        Vec3(x + dx, (foot + deck) / 2, z + dz),
        Vec3(0.12, deck - foot, 0.12),
        SceneStyle.post,
      );
    }
  }
  for (final angle in [-37.0, 37.0]) {
    renderBlock(
      r,
      cam,
      Vec3(x, deck - 0.65, z + 0.49),
      const Vec3(0.085, 1.64, 0.085),
      SceneStyle.post,
      rollDeg: angle,
    );
  }
  renderBlock(
    r,
    cam,
    Vec3(x, deck - 0.02, z),
    const Vec3(1.35, 0.07, 1.35),
    SceneStyle.plankAlt,
  );
  r.submitMesh(
    cam,
    _waterTank,
    SceneStyle.wood,
    px: x,
    py: deck,
    pz: z,
    useMeshColors: true,
  );
  renderBlock(
    r,
    cam,
    Vec3(x - 0.95, deck + 0.15, z + 0.2),
    const Vec3(0.6, 0.07, 0.07),
    SceneStyle.iron,
    rollDeg: -28,
  );
}

void renderAnchorFootings(
  SoftwareRenderer3D r,
  Camera3D cam,
  SceneGrid grid,
  List<Beam> beams,
  int rockColor,
) {
  for (final column in supportColumns(grid)) {
    final top = grid.y(column.y) - 0.15;
    renderBlock(
      r,
      cam,
      Vec3(grid.x(column.x), top, 0),
      const Vec3(1.0, 0.18, 2.1),
      rockColor,
    );
  }
  final used = <String>{};
  for (final b in beams) {
    used.add(b.fromId);
    used.add(b.toId);
  }
  for (final a in grid.level.anchors) {
    if (!a.isGround || !used.contains(a.id)) continue;
    final x = grid.x(a.x);
    final y = grid.y(a.y);
    if (y <= grid.deckY(x) + 0.3) continue;
    final outside = x <= grid.left + 0.1 || x >= grid.right - 0.1;
    final base = outside ? grid.deckY(x) - 0.1 : grid.waterY - 14.0;
    final height = y - base;
    for (final side in [-1.0, 1.0]) {
      final trussZ = side * kTrussZ;
      // The part of a pier below the water line shades nothing visible, but a
      // 14-unit shadow at a low sun is very costly to rasterise: only the part
      // above the surface casts.
      final caster = r.shadowCaster;
      final shadowBase = math.max(base, grid.waterY - 0.3);
      final castHeight = y - shadowBase;
      if (castHeight > 0 && castHeight < height - 0.5) {
        r.shadowCaster = ShadowCaster.none;
        renderBlock(
          r,
          cam,
          Vec3(x, base + height / 2, trussZ + side * 0.18),
          Vec3(0.36, height, 0.42),
          rockColor,
        );
        r.shadowCaster = caster;
        r.castBlockShadow(
          caster,
          x,
          shadowBase + castHeight / 2,
          trussZ + side * 0.18,
          0.36,
          castHeight,
          0.42,
        );
      } else {
        renderBlock(
          r,
          cam,
          Vec3(x, base + height / 2, trussZ + side * 0.18),
          Vec3(0.36, height, 0.42),
          rockColor,
        );
      }
      renderBlock(
        r,
        cam,
        Vec3(x, y, trussZ + side * 0.06),
        const Vec3(0.44, 0.21, 0.72),
        SceneStyle.steel,
        metallic: 0.4,
      );
      if (BridgeMeshes.detail) {
        // Iron-shod timber stake: wooden post in front of the pier, wrapped
        // in iron straps with brass bolts (visual only).
        final sz = trussZ + side * 0.42;
        final top = y + 0.02;
        final low = math.max(base + 0.1, y - 1.1);
        renderBlock(
          r,
          cam,
          Vec3(x, (top + low) / 2, sz),
          Vec3(0.2, top - low, 0.2),
          SceneStyle.post,
        );
        for (final f in [0.15, 0.55, 0.9]) {
          final by = low + (top - low) * f;
          renderBlock(
            r,
            cam,
            Vec3(x, by, sz),
            const Vec3(0.235, 0.05, 0.235),
            SceneStyle.iron,
          );
          renderBlock(
            r,
            cam,
            Vec3(x, by, sz + side * 0.115),
            const Vec3(0.045, 0.045, 0.02),
            SceneStyle.brass,
            metallic: 0.5,
          );
        }
        renderBlock(
          r,
          cam,
          Vec3(x, top + 0.03, sz),
          const Vec3(0.24, 0.06, 0.24),
          SceneStyle.iron,
        );
      }
    }
  }
}

class _VehicleFit {
  const _VehicleFit(
    this.scale,
    this.frontAxle,
    this.rearAxle,
    this.halfTrack,
    this.radius,
  );
  final double scale;
  final double frontAxle;
  final double rearAxle;
  final double halfTrack;
  final double radius;
}

_VehicleFit _fit(VehicleType type) => switch (type) {
  VehicleType.suv => const _VehicleFit(0.47, 0.81, -0.69, 0.425, 0.222),
  VehicleType.sports => const _VehicleFit(0.72, 0.55, -0.46, 0.445, 0.215),
  VehicleType.delivery => const _VehicleFit(0.72, 0.73, -0.44, 0.445, 0.226),
  VehicleType.truck => const _VehicleFit(0.72, 0.62, -0.55, 0.445, 0.23),
  VehicleType.firetruck => const _VehicleFit(0.72, 0.69, -0.48, 0.47, 0.235),
};

/// Draws the vehicle at world (wx, wy, 0), tilted by `slopeRad` around Z, with
/// the simulated rear-wheel angle `spinRad`.
///
/// Draws the Wild West fleet of `vehicle_models.dart`: pass `spec` (or `look`)
/// so Màn 11's steam locomotive and the TNT / medicine trucks are told apart
/// from the plain heavy truck. Everything else is optional; see
/// docs/vehicles.md: `night` (0..1) lights lamps/beams, `clock` (s) animates
/// suspension and smoke, `strain` (0..1) shakes an overloaded body, `paint`
/// overrides the colour, `quality` defaults to the global setting.
void renderMotorVehicle(
  SoftwareRenderer3D r,
  Camera3D cam,
  VehicleType type,
  double wx,
  double wy,
  double slopeRad,
  double spinRad, {
  VehicleSpec? spec,
  VehicleLook? look,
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
  if (GlbVehicleCache.enabled && GlbVehicleCache.get(type) != null) {
    _renderGlbVehicle(r, cam, type, wx, wy, slopeRad, spinRad);
    return;
  }
  final resolved =
      look ??
      (spec != null ? VehicleLook.ofSpec(spec) : VehicleLook.ofType(type));
  drawVehicle(
    r,
    cam,
    resolved,
    wx,
    wy,
    slopeRad,
    spinRad,
    paint: paint ?? spec?.color,
    night: night,
    clock: clock,
    strain: strain,
    wind: wind,
    airborne: airborne,
    beams: beams,
    quality: quality,
    rig: rig,
  );
}

/// Legacy path: the CC0 Kenney car-kit meshes (assets/vehicles/*.glb) with
/// procedural wheels. Only used when [GlbVehicleCache.enabled] is true.
void _renderGlbVehicle(
  SoftwareRenderer3D r,
  Camera3D cam,
  VehicleType type,
  double wx,
  double wy,
  double slopeRad,
  double spinRad,
) {
  final glb = GlbVehicleCache.get(type)!;
  final cs = math.cos(slopeRad);
  final ss = math.sin(slopeRad);
  final fit = _fit(type);
  final s = fit.scale;
  final tx = wx - ss * 0.047;
  final ty = wy + cs * 0.047;
  r.submitMeshMatrix(
    cam,
    glb,
    0xFFFFFFFF,
    0,
    -ss * s,
    cs * s,
    tx,
    0,
    cs * s,
    ss * s,
    ty,
    -s,
    0,
    0,
    0.0,
    0,
    -ss,
    cs,
    0,
    cs,
    ss,
    -1,
    0,
    0,
    useMeshColors: true,
    metallic: 0.22,
  );
  final radius = fit.radius;
  final tireMesh = MeshData.cachedCylinder(radius, 0.17, 20);
  final rimMesh = MeshData.cachedCylinder(radius * 0.74, 0.014, 16);
  final hubMesh = MeshData.cachedCylinder(radius * 0.23, 0.02, 8);
  for (final axle in [fit.rearAxle, fit.frontAxle]) {
    final ly = radius + 0.016;
    final cx = wx + axle * cs - ly * ss;
    final cy = wy + axle * ss + ly * cs;
    final wheelRollDeg = radToDeg(slopeRad - spinRad % (2 * math.pi));
    for (final side in [-1.0, 1.0]) {
      final wz = side * fit.halfTrack;
      r.submitMesh(
        cam,
        tireMesh,
        SceneStyle.tire,
        px: cx,
        py: cy,
        pz: wz,
        rxDeg: 90,
        rzDeg: wheelRollDeg,
      );
      r.submitMesh(
        cam,
        rimMesh,
        SceneStyle.rim,
        px: cx,
        py: cy,
        pz: wz + side * 0.089,
        rxDeg: 90,
        rzDeg: wheelRollDeg,
        metallic: 0.35,
      );
      r.submitMesh(
        cam,
        hubMesh,
        SceneStyle.steel,
        px: cx,
        py: cy,
        pz: wz + side * 0.11,
        rxDeg: 90,
        rzDeg: wheelRollDeg,
        metallic: 0.5,
      );
    }
  }
}
