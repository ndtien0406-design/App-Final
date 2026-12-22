// Procedural terrain, river banks, and quarry props.
import 'dart:math' as math;
import 'dart:typed_data';
import '../core/lattice.dart';
import '../core/models.dart';
import 'math3d.dart';
import 'mesh_data.dart';
import 'scene_style.dart';
import 'western_scene.dart';

class SceneGrid {
  SceneGrid(this.level) {
    start = level.anchors.firstWhere(
      (a) => a.id == level.startAnchorId,
      orElse: () => level.anchors.first,
    );
    end = level.anchors.firstWhere(
      (a) => a.id == level.endAnchorId,
      orElse: () => level.anchors.last,
    );
    _midX = (start.x + end.x) / 2;
    _midY = (start.y + end.y) / 2;
    _approach = level.dirtApproach;
    left = x(start.x);
    right = x(end.x);
    var maxAnchorY = level.anchors.first.y;
    for (final a in level.anchors) {
      if (a.y > maxAnchorY) maxAnchorY = a.y;
    }
    waterY = math.min(-3.35, y(maxAnchorY) - 0.77);

    final editablePoints = [
      ...Lattice.points(level),
      ...level.anchors.map((a) => GridPoint(a.x, a.y)),
    ];
    var minPx = editablePoints.first.x;
    var maxPx = editablePoints.first.x;
    var minPy = editablePoints.first.y;
    var maxPy = editablePoints.first.y;
    for (final p in editablePoints) {
      if (p.x < minPx) minPx = p.x;
      if (p.x > maxPx) maxPx = p.x;
      if (p.y < minPy) minPy = p.y;
      if (p.y > maxPy) maxPy = p.y;
    }
    editLeft = x(minPx);
    editRight = x(maxPx);
    editTop = y(minPy);
    editBottom = y(maxPy);
    spawn = start.x - level.vehicleStartDistance;
  }

  static const double tile = 1.75;

  final Level level;
  late final Anchor start;
  late final Anchor end;
  late final double _midX;
  late final double _midY;
  late final DirtApproach? _approach;

  late final double left;
  late final double right;
  late final double waterY;
  late final double editLeft;
  late final double editRight;
  late final double editTop;
  late final double editBottom;
  late final double spawn;

  double x(double gx) => (gx - _midX) * tile;
  double y(double gy) => (_midY - gy) * tile;
  double gridX(double wx) => wx / tile + _midX;

  double deckY(double wx) {
    final span = right - left;
    final t = span.abs() < 1e-6 ? 0.0 : ((wx - left) / span).clamp(0.0, 1.0);
    return y(start.y) + (y(end.y) - y(start.y)) * t;
  }

  double roadHeight(double wx) {
    if (wx >= right) return y(end.y);
    if (wx > left) return deckY(wx);
    final rise = _approach?.elevation(start.x - gridX(wx)) ?? 0.0;
    return y(start.y - rise);
  }

  double bankEdge(int side, double z) {
    final edge = side < 0 ? left : right;
    final t = ((z.abs() - 1.3) / 9.0).clamp(0.0, 1.0);
    final phase = level.id * 0.63;
    final bend =
        math.sin(z * 0.13 + phase) * 2.6 + math.sin(z * 0.31 + phase) * 0.65;
    final inlet = z > 0.0 ? math.min(z * 0.6, 11.0) : 0.0;
    return edge + t * (bend + side * (1.0 + inlet));
  }

  double bankHeight(int side, double wx, double z) {
    final edge = side < 0 ? left : right;
    final road = roadHeight(side < 0 ? math.min(wx, edge) : math.max(wx, edge));
    final t = ((z.abs() - 1.15) / 8.0).clamp(0.0, 1.0);
    final phase = level.id * 0.52;
    final hills =
        1.8 * math.sin(wx * 0.16 + z * 0.21 + phase) +
        0.85 * math.cos(z * 0.49 - wx * 0.3) +
        0.36 * math.sin(wx * 0.73 + z * 0.51);
    final natural = road + t * (z > 0.0 ? -1.6 + hills * 0.62 : 1.25 + hills);
    final bed = _bedWeight(z);
    if (bed <= 0.0) return natural;
    final target = road + (level.id == 11 ? kRailBedLift : kQuayLift);
    return natural + (target - natural) * bed;
  }

  /// Z of the flat strip the railway (level 11) or the quay (level 12) sits
  /// on, behind the bridge plane.
  static const double kRailZ = -7.2;
  static const double kQuayZ = -5.8;
  double get bedZ => level.id == 12 ? kQuayZ : kRailZ;

  /// Raised-bed heights above the road line.
  static const double kRailBedLift = 0.55;
  static const double kQuayLift = 0.3;

  /// Half width (z) of the rail / quay strip drawn by the scenery layer.
  double get bedHalf => level.id == 11 ? 0.8 : (level.id == 12 ? 3.1 : 0.0);

  /// True when a prop of radius [r] at (x, z) would stand on the rails or the
  /// quay deck (outside the bridge span).
  bool onBed(double x, double z, double r) {
    final half = bedHalf;
    if (half == 0.0 || (x > left && x < right)) return false;
    return (z - bedZ).abs() < half + r * 0.8;
  }

  /// 1 on the bed strip, easing to 0 about two units away. Zero for levels
  /// without a bed.
  double _bedWeight(double z) {
    if (level.id != 11 && level.id != 12) return 0.0;
    final d = (z - bedZ).abs();
    final t = ((d - 1.6) / 1.8).clamp(0.0, 1.0);
    return 1.0 - t * t * (3 - 2 * t);
  }
}

/// Half the beam of the sailing ship of the boat challenge (see `playShip`).
const double kShipHalfBeam = 0.9;

/// World x range the ship sweeps (with a little slack), or null without a
/// boat challenge.
(double, double)? boatLaneX(SceneGrid g) {
  final b = g.level.boatChallenge;
  if (b == null || !b.enabled) return null;
  final c = g.x(b.x);
  return (c - kShipHalfBeam - 0.15, c + kShipHalfBeam + 0.15);
}

/// Rock obstacles as they are drawn (world x range). A rock that would stand
/// in the ship's lane is trimmed to its larger side so the ship never sails
/// through stone; level data should not overlap them in the first place
/// (see docs/layout-audit.md).
List<({double x0, double x1, Obstacle obstacle})> rockBlocks(SceneGrid g) {
  final lane = boatLaneX(g);
  final out = <({double x0, double x1, Obstacle obstacle})>[];
  for (final o in g.level.obstacles.where((o) => o.type == 'rock')) {
    var x0 = g.x(o.x);
    var x1 = g.x(o.x + o.width);
    if (lane != null && x1 > lane.$1 && x0 < lane.$2) {
      final leftRoom = lane.$1 - x0;
      final rightRoom = x1 - lane.$2;
      if (rightRoom >= leftRoom) {
        x0 = lane.$2;
      } else {
        x1 = lane.$1;
      }
      if (x1 - x0 < 0.35) continue;
    }
    out.add((x0: x0, x1: x1, obstacle: o));
  }
  return out;
}

List<Anchor> supportColumns(SceneGrid g) {
  final byX = <double, List<Anchor>>{};
  for (final a in g.level.anchors) {
    if (a.isGround &&
        a.x > g.start.x &&
        a.x < g.end.x &&
        g.y(a.y) <= g.deckY(g.x(a.x)) + 0.2) {
      byX.putIfAbsent(a.x, () => <Anchor>[]).add(a);
    }
  }
  return byX.values.map((list) {
    list.sort((a, b) => a.y.compareTo(b.y));
    return list.first;
  }).toList();
}

double _lipWeight(double z) => ((z.abs() - 1.4) / 2.0).clamp(0.0, 1.0);
const List<double> _kLipDrop = [0.17, 0.07, 0.02];
const List<double> _kRowF = [
  0.0,
  0.035,
  0.16,
  0.16,
  0.27,
  0.40,
  0.40,
  0.55,
  0.66,
  0.66,
  1.0,
];
const List<double> _kRowL = [
  0.0,
  0.07,
  0.12,
  0.26,
  0.30,
  0.36,
  0.50,
  0.56,
  0.62,
  0.74,
  0.98,
];

class TerrainData {
  TerrainData({
    required this.cliff,
    required this.band,
    required this.strata,
    required this.ground,
    required this.road,
    required this.gravel,
    required this.tracks,
    required this.basinFloor,
    required this.mesa,
    required this.mesaBand,
    required this.far,
    required this.farTop,
    required this.grass,
    required this.edgeGrass,
    required this.foliage,
    required this.trunk,
    required this.rock,
    required this.water,
    required this.foam,
    required this.sheen,
    this.shores = const {},
    this.depthZ = const [],
  });

  /// Waterline x of each bank (-1 left, 1 right) at every row of [depthZ].
  final Map<int, List<double>> shores;
  final List<double> depthZ;

  final MeshData cliff;
  final MeshData band;
  final MeshData strata;
  final MeshData ground;
  final MeshData road;
  final MeshData gravel;
  final MeshData tracks;
  final MeshData basinFloor;
  final MeshData mesa;
  final MeshData mesaBand;
  final MeshData far;
  final MeshData farTop;
  final MeshData grass;
  final MeshData edgeGrass;
  final MeshData foliage;
  final MeshData trunk;
  final MeshData rock;
  final MeshData water;
  final MeshData foam;
  final MeshData sheen;

  late final _cameraSurface = _TerrainCameraSurface([
    ground,
    grass,
    edgeGrass,
    cliff,
    band,
    strata,
    road,
    basinFloor,
    mesa,
    mesaBand,
    rock,
    water,
  ]);

  Vec3 clearOrbitEye(Vec3 eye) => _cameraSurface.clearEye(eye);

  void packAll() {
    for (final m in [
      cliff,
      band,
      strata,
      ground,
      road,
      gravel,
      tracks,
      basinFloor,
      mesa,
      mesaBand,
      far,
      farTop,
      grass,
      edgeGrass,
      foliage,
      trunk,
      rock,
      water,
      foam,
      sheen,
    ]) {
      m.pack();
    }
  }
}

/// Height queries against the rendered triangles, including the irregular cliff
/// lip and ledges. The index is built once per cached scene.
class _TerrainCameraSurface {
  _TerrainCameraSurface(List<MeshData> meshes) {
    for (final mesh in meshes) {
      final points = mesh.positions;
      for (var i = 0; i < points.length; i += 9) {
        final x = points[i], z = points[i + 2];
        final bx = points[i + 3] - x, bz = points[i + 5] - z;
        final cx = points[i + 6] - x, cz = points[i + 8] - z;
        final determinant = bx * cz - bz * cx;
        if (determinant.abs() < 1e-8) continue;
        final triangle = (points, i, 1 / determinant);
        final minX = _cell(x + math.min(0, math.min(bx, cx)));
        final maxX = _cell(x + math.max(0, math.max(bx, cx)));
        final minZ = _cell(z + math.min(0, math.min(bz, cz)));
        final maxZ = _cell(z + math.max(0, math.max(bz, cz)));
        for (var col = minX; col <= maxX; col++) {
          for (var row = minZ; row <= maxZ; row++) {
            (_cells[(col, row)] ??= []).add(triangle);
          }
        }
      }
    }
  }

  final _cells = <(int, int), List<(Float32List, int, double)>>{};
  static int _cell(double value) => (value / 2).floor();

  double _heightAt(double x, double z) {
    var height = double.negativeInfinity;
    final triangles = _cells[(_cell(x), _cell(z))];
    if (triangles == null) return height;
    for (final (p, i, invDet) in triangles) {
      final dx = x - p[i], dz = z - p[i + 2];
      final b = (dx * (p[i + 8] - p[i + 2]) - dz * (p[i + 6] - p[i])) * invDet;
      final c = (dz * (p[i + 3] - p[i]) - dx * (p[i + 5] - p[i + 2])) * invDet;
      if (b < -1e-7 || c < -1e-7 || b + c > 1 + 1e-7) continue;
      final y = p[i + 1];
      height = math.max(height, y + b * (p[i + 4] - y) + c * (p[i + 7] - y));
    }
    return height;
  }

  Vec3 clearEye(Vec3 eye) {
    // Sample around the eye too, so the corners of the perspective near
    // plane do not cut through a rising bank when the view is nearly level.
    const radius = 0.35;
    var floor = _heightAt(eye.x, eye.z);
    for (final x in [-radius, radius]) {
      for (final z in [-radius, radius]) {
        floor = math.max(floor, _heightAt(eye.x + x, eye.z + z));
      }
    }
    const clearance = 1.1;
    final y = math.max(eye.y, floor + clearance);
    return y == eye.y ? eye : Vec3(eye.x, y, eye.z);
  }
}

class PropsData {
  PropsData({
    required this.cactus,
    required this.bush,
    required this.rock,
    required this.wood,
    required this.post,
    required this.wire,
    required this.flower,
    required this.town,
    required this.townLit,
    required this.camp,
    required this.lit,
    this.campfires = const [],
    this.taken = const [],
  });

  /// Footprints (x, z, radius) already used by the Wild West props; the
  /// scenery layer keeps its animals and plants clear of them.
  final List<(double, double, double)> taken;

  /// World positions (ground, centre of the ring of stones) of the campfires
  /// in [camp]/[lit]. Empty when the biome has none.
  final List<Vec3> campfires;

  /// Far frontier town (saloon, store, hotel, jail, water tower...). Per-
  /// triangle colours: submit with `useMeshColors: true`. Skip on low quality.
  final MeshData town;

  /// Glowing parts of [town] (windows, door lanterns); see
  /// docs/props-emissive.md. Per-triangle colours + [MeshData.emissiveAt].
  final MeshData townLit;

  /// Near-field Wild West set dressing (wagon, crates, TNT, tipi, rails,
  /// signs...). Per-triangle colours: `useMeshColors: true`.
  final MeshData camp;

  /// Glowing parts of [camp] (lanterns, torches, campfire flames).
  final MeshData lit;

  final MeshData cactus;
  final MeshData bush;
  final MeshData rock;
  final MeshData wood;
  final MeshData post;
  final MeshData wire;
  final MeshData flower;

  void packAll() {
    for (final m in [
      cactus,
      bush,
      rock,
      wood,
      post,
      wire,
      flower,
      town,
      townLit,
      camp,
      lit,
    ]) {
      m.pack();
    }
  }
}

/// Slightly denser-near-bridge / lighter-far grid for crisp 60-120 FPS pure-Dart rendering with 1:1 visual silhouette.
TerrainData buildTerrainData(SceneGrid g) {
  final look = SceneStyle.look(g.level.sceneBiome);
  final cliff = MeshData();
  final band = MeshData();
  final strata = MeshData();
  final ground = MeshData();
  final grass = MeshData();
  final edgeGrass = MeshData();
  final foliage = MeshData();
  final trunk = MeshData();
  final rock = MeshData();
  final road = MeshData();
  final basinFloor = MeshData();
  final mesa = MeshData();
  final mesaBand = MeshData();
  final far = MeshData();
  final farTop = MeshData();
  final foam = MeshData();
  final sheen = MeshData();
  final water = MeshData();
  final gravel = MeshData();
  final tracks = MeshData();
  final shores = <int, List<double>>{};

  final bottom = g.waterY - 1.5;
  final phase = asFloat32(g.level.id * asFloat32(0.71));
  final depths = List<double>.generate(65, (idx) {
    final it = idx - 32;
    return it * it.abs() * 0.065;
  });
  const nx = 38;
  double away(int i) => 0.055 * i * i;
  const up = Vec3(0, 1, 0);

  void pine(double x, double y, double z, double h, double seed) {
    trunk.tube(
      [Vec3(x, y - 0.3, z), Vec3(x, y + h * 0.45, z)],
      [h * 0.07, h * 0.045],
      5,
    );
    for (var t = 0; t < 3; t++) {
      final base = y + h * (0.22 + 0.24 * t);
      final r =
          h *
          (0.38 - 0.08 * t) *
          (0.9 + 0.2 * terrainNoise(seed, t.toDouble()));
      foliage.tube(
        [
          Vec3(x, base - h * 0.06, z),
          Vec3(x, base, z),
          Vec3(x, base + h * 0.42, z),
        ],
        [r * 0.8, r, 0.0],
        6,
        phase: seed + t,
      );
    }
  }

  for (final side in [-1, 1]) {
    for (var i = 0; i < look.stands; i++) {
      final seed = (g.level.id * 97 + i * 3 + side).toDouble();
      final z = (terrainNoise(seed, 3.0) * 2.0 - 1.0) * 32.0;
      if (z.abs() < 2.7) continue;
      final x =
          g.bankEdge(side, z) + side * (1.2 + terrainNoise(seed, 5.0) * 24.0);
      final y = g.bankHeight(side, x, z);
      final h = 1.1 + terrainNoise(seed, 7.0) * 2.4;
      if (i % 5 < 2) {
        rock.blob(
          Vec3(x, y + h * 0.05, z),
          h * 0.5,
          h * 0.32,
          h * 0.42,
          seed,
          rough: 0.3,
          yaw: seed,
          flat: -0.35,
        );
        rock.blob(
          Vec3(x + h * 0.45, y, z + h * 0.2),
          h * 0.22,
          h * 0.15,
          h * 0.2,
          seed + 1,
          rough: 0.3,
          flat: -0.3,
        );
      } else if (look.pines == 0) {
        foliage.blob(
          Vec3(x, y + h * 0.06, z),
          h * 0.36,
          h * 0.24,
          h * 0.32,
          seed,
          rough: 0.28,
          yaw: seed,
          flat: -0.3,
        );
      } else {
        pine(x, y, z, h * 1.1, seed);
      }
    }

    for (var i = 0; i < look.pines * 2; i++) {
      final seed = (g.level.id * 53 + i * 7 + side * 3).toDouble();
      final z = -6.0 - terrainNoise(seed, 1.0) * 22.0;
      final x =
          g.bankEdge(side, z) + side * (3.0 + terrainNoise(seed, 2.0) * 18.0);
      pine(
        x,
        g.bankHeight(side, x, z),
        z,
        1.8 + terrainNoise(seed, 4.0) * 2.0,
        seed,
      );
    }

    Vec3 land(int i, int j) {
      final baseZ = depths[j];
      final lateralJitter =
          (i > _kLipDrop.length - 1 && i < nx && baseZ.abs() > 2.5)
          ? (terrainNoise(i + phase, j.toDouble()) - 0.5) *
                0.37 *
                (away(i + 1) - away(i))
          : 0.0;
      final depthJitter =
          (i > _kLipDrop.length - 1 &&
              j >= 1 &&
              j < depths.length - 1 &&
              baseZ.abs() > 2.5)
          ? (terrainNoise(j.toDouble(), i + phase) - 0.5) *
                0.28 *
                (depths[j + 1] - depths[j - 1])
          : 0.0;
      final z = baseZ + depthJitter;
      final x = g.bankEdge(side, z) + side * (away(i) + lateralJitter);
      final lip = i < _kLipDrop.length ? _kLipDrop[i] * _lipWeight(z) : 0.0;
      return Vec3(x, g.bankHeight(side, x, z) - lip, z);
    }

    double cover(Vec3 p) => math.min(
      p.z.abs() - 1.7,
      math.sin(p.x * 0.25 + p.z * 0.21 + phase) +
          0.6 * math.cos(p.z * 0.38 - p.x * 0.15) -
          look.grassThreshold,
    );

    void paint(Vec3 a, Vec3 b, Vec3 c) {
      final cAvg = (cover(a) + cover(b) + cover(c)) / 3.0;
      if (cAvg <= 0.0) {
        ground.tri(a, b, c, up);
      } else if (cAvg <= 0.42) {
        edgeGrass.tri(a, b, c, up);
      } else {
        grass.tri(a, b, c, up);
      }
    }

    for (var i = 0; i < nx; i++) {
      for (var j = 0; j < depths.length - 1; j++) {
        final a = land(i, j);
        final b = land(i + 1, j);
        final c = land(i + 1, j + 1);
        final d = land(i, j + 1);
        paint(a, b, c);
        paint(a, c, d);
      }
    }

    Vec3 top(double z) {
      final x = g.bankEdge(side, z);
      return Vec3(
        x,
        g.bankHeight(side, x, z) - _kLipDrop[0] * _lipWeight(z),
        z,
      );
    }

    Vec3 wall(double z, int key, int k) {
      final t = top(z);
      final near = 0.55 + 0.45 * ((z.abs() - 1.2) / 2.0).clamp(0.0, 1.0);
      final vary =
          0.75 +
          0.35 * math.sin(z * 0.45 + phase) +
          0.15 * math.sin(z * 1.7 + phase * 2.0);
      final rough = k == 0
          ? 0.0
          : (terrainNoise(key * 1.31 + side, k * 2.7 + phase) - 0.5) *
                0.18 *
                near;
      final dy = (k == 0 || k == _kRowF.length - 1)
          ? 0.0
          : (terrainNoise(k * 3.1 + side, key * 0.7) - 0.5) * 0.08 * near;
      final ledge = _kRowL[k] * vary * near + rough;
      return Vec3(t.x - side * ledge, t.y + (bottom - t.y) * _kRowF[k] + dy, z);
    }

    final segment = [
      cliff,
      cliff,
      strata,
      band,
      cliff,
      strata,
      strata,
      band,
      cliff,
      cliff,
    ];
    double waterline(double z, int key) {
      for (var k = 0; k < _kRowF.length - 1; k++) {
        final a = wall(z, key, k);
        final b = wall(z, key, k + 1);
        if (a.y >= g.waterY && b.y <= g.waterY && a.y > b.y) {
          return a.x + (b.x - a.x) * (a.y - g.waterY) / (a.y - b.y);
        }
      }
      return wall(z, key, _kRowF.length - 1).x;
    }

    final shore = List<double>.generate(
      depths.length,
      (j) => waterline(depths[j], j),
    );
    shores[side] = shore;
    for (var k = 0; k < _kRowF.length - 1; k++) {
      segment[k].grid(depths.length - 1, 1, Vec3(-side.toDouble(), 0.2, 0), (
        j,
        v,
      ) {
        final point = wall(depths[j], j, k + v);
        return point.y > g.waterY ? point : Vec3(shore[j], g.waterY, depths[j]);
      });
    }

    for (var i = 0; i < 10; i++) {
      final seed = (g.level.id * 17 + i * 13 + side * 5).toDouble();
      final z = -24.0 + terrainNoise(seed, 2.0) * 32.0;
      if (z.abs() < 2.4) continue;
      final x = waterline(z, i) - side * (0.15 + 0.5 * terrainNoise(seed, 3.0));
      final s = 0.18 + 0.38 * terrainNoise(seed, 4.0);
      rock.blob(
        Vec3(x, g.waterY - s * 0.2, z),
        s * 1.2,
        s * 0.8,
        s,
        seed,
        rough: 0.32,
        yaw: seed,
      );
    }

    final edge = g.bankEdge(side, 0.0);
    double shoulder(double wx, double lane) {
      final apron = (((wx - edge).abs() - 0.5) / 2.3).clamp(0.0, 1.0);
      return 0.91 +
          apron *
              (0.09 * math.sin(wx * 1.4 + phase * lane) +
                  0.04 * math.sin(wx * 3.1));
    }

    road.grid(nx, 1, up, (i, j) {
      final wx = edge + side * away(i);
      final lane = j == 0 ? -1.0 : 1.0;
      return Vec3(wx, g.roadHeight(wx) + 0.036, lane * shoulder(wx, lane));
    });

    for (final lane in [-1.0, 1.0]) {
      gravel.grid(nx, 1, up, (i, j) {
        final wx = edge + side * away(i);
        final apron = ((wx - edge).abs() / 2.3).clamp(0.0, 1.0);
        final shoulderWidth =
            (0.16 + 0.09 * math.sin(wx * 2.1 + phase * lane)) * apron;
        return Vec3(
          wx,
          g.roadHeight(wx) + 0.022,
          lane * (shoulder(wx, lane) + (j == 0 ? -0.025 : shoulderWidth)),
        );
      });
      tracks.grid(nx, 1, up, (i, j) {
        final wx = edge + side * away(i);
        final edgeFade = ((wx - edge).abs() / 1.8).clamp(0.0, 1.0);
        final center = lane * 0.45 + 0.055 * math.sin(wx * 0.63 + phase);
        final width = (0.046 + 0.029 * math.sin(wx * 2.35 + lane)) * edgeFade;
        return Vec3(
          wx,
          g.roadHeight(wx) + 0.04,
          center + (j == 0 ? -width : width),
        );
      });
    }
  }

  void butte(
    double x,
    double z,
    double base,
    double width,
    double height,
    bool peak,
  ) {
    const sides = 7;
    final rf = peak
        ? const [1.0, 0.66, 0.36, 0.05]
        : const [1.0, 0.8, 0.74, 0.68, 0.66, 0.62];
    final hf = peak
        ? const [0.0, 0.45, 0.78, 1.0]
        : const [0.0, 0.3, 0.3, 0.62, 0.7, 1.0];
    final seg = peak
        ? [mesa, mesaBand, farTop]
        : [mesa, mesa, mesa, mesaBand, mesa];

    Vec3 point(int i, int j) {
      final a = (i % sides) * kTau / sides;
      final r =
          width *
          rf[j] *
          (0.85 + 0.3 * terrainNoise(x, (i % sides).toDouble())) *
          (0.94 + 0.12 * terrainNoise(x + j, i.toDouble()));
      return Vec3(
        x + r * math.sin(a),
        base + height * hf[j],
        z + r * math.cos(a) * 0.6,
      );
    }

    for (var i = 0; i < sides; i++) {
      final a = (i + 0.5) * kTau / sides;
      for (var j = 0; j < rf.length - 1; j++) {
        seg[j].grid(
          1,
          1,
          Vec3(math.sin(a), 0.3, math.cos(a)),
          (u, v) => point(i + u, j + v),
        );
      }
      (peak ? farTop : mesa).tri(
        point(i, rf.length - 1),
        point(i + 1, rf.length - 1),
        Vec3(x, base + height, z),
        up,
      );
    }
  }

  butte(g.left - 8.0, -21.0, g.y(g.start.y) - 0.5, 3.2, 4.2, false);
  butte(g.left - 2.5, -23.0, g.y(g.start.y) - 0.5, 1.3, 2.6, false);
  butte(g.right + 6.0, -22.0, g.y(g.end.y) - 0.5, 2.6, 5.0, false);
  butte(g.right + 13.0, -18.0, g.y(g.end.y) - 0.5, 3.6, 3.0, false);

  for (var i = 0; i < 18; i++) {
    final a = i * 0.349066 + phase;
    final r = 49.0 + 8.0 * terrainNoise(i.toDouble(), phase);
    final high = look.peaks ? 13.0 : 7.0;
    butte(
      math.cos(a) * r,
      math.sin(a) * r,
      bottom,
      4.0 + 7.0 * terrainNoise(phase, i.toDouble()),
      6.0 + high * terrainNoise(i.toDouble(), 2.0 + phase),
      look.peaks && i % 3 != 0,
    );
  }

  final base = g.waterY - 2.0;
  mesa.grid(72, 1, up, (i, row) {
    final a = (i % 72) * kTau / 72;
    final ridge =
        2.5 +
        2 * math.sin(3 * a) +
        1.6 * math.cos(7 * a) +
        terrainNoise((i % 72).toDouble(), 4);
    final radius = row == 0 ? 65.0 : 77.0;
    return Vec3(
      math.cos(a) * radius,
      row == 0 ? base : base + ridge + 4,
      math.sin(a) * radius,
    );
  });
  const farN = 90;
  Vec3 farPoint(int i, int row) {
    final a = (i % farN) * kTau / farN;
    final n = terrainNoise((i % farN).toDouble(), 9.0 + phase);
    final double h;
    if (look.peaks) {
      h = (i % 2 == 0) ? 17.0 + 10.0 * n : 9.0 + 3.0 * n;
    } else {
      final s = math.sin(a * 4.0 + phase) + 0.5 * math.sin(a * 11.0 + phase);
      h = 7.0 + (s > 0.15 ? 6.0 : 0.0) + 2.5 * n;
    }
    final f = switch (row) {
      0 => 0.0,
      1 => look.peaks ? 0.64 : 0.8,
      _ => 1.0,
    };
    final radius = 100.0 + row * 1.5;
    return Vec3(math.cos(a) * radius, base + h * f, math.sin(a) * radius);
  }

  for (var i = 0; i < farN; i++) {
    final a = (i + 0.5) * kTau / farN;
    final inward = Vec3(-math.cos(a), 0.4, -math.sin(a));
    for (var row = 0; row <= 1; row++) {
      final mesh = row == 0 ? far : farTop;
      final p = farPoint(i, row);
      final q = farPoint(i + 1, row);
      final r = farPoint(i + 1, row + 1);
      final s = farPoint(i, row + 1);
      mesh.tri(p, q, r, inward);
      mesh.tri(p, r, s, inward);
    }
  }
  basinFloor.grid(
    1,
    1,
    up,
    (i, j) => Vec3((2 * i - 1) * 110.0, base - 0.1, (2 * j - 1) * 110.0),
  );

  void rockBlock(
    double x0,
    double x1,
    double y0,
    double y1,
    double z0,
    double z1,
  ) {
    final cx = (x0 + x1) / 2;
    final cz = (z0 + z1) / 2;
    final hx = (x1 - x0) / 2;
    final hz = (z1 - z0) / 2;
    final cut = math.min(hx, hz) * 0.32;
    final corners = [
      (hx, hz - cut),
      (hx - cut, hz),
      (-hx + cut, hz),
      (-hx, hz - cut),
      (-hx, -hz + cut),
      (-hx + cut, -hz),
      (hx - cut, -hz),
      (hx, -hz + cut),
    ];
    final h = y1 - y0;
    final heights = [
      y1,
      y1 - 0.1,
      y1 - h * 0.3,
      y1 - h * 0.45,
      y1 - h * 0.7,
      y0,
    ];
    const grow = [-0.12, 0.0, 0.05, 0.1, 0.06, 0.14];
    Vec3 point(int i, int r) {
      final (u, v) = corners[i % 8];
      final j = r == 0
          ? 0.0
          : (terrainNoise(cx + i * 0.7, r * 1.9 + cz) - 0.5) * 0.16;
      final gr = grow[r] + j;
      final l = math.max(1e-3, math.sqrt(u * u + v * v));
      return Vec3(cx + u + u / l * gr, heights[r], cz + v + v / l * gr);
    }

    final centre = Vec3(cx, (y0 + y1) / 2, cz);
    for (var r = 0; r < heights.length - 1; r++) {
      final mesh = (r == 3 || r == 0) ? strata : cliff;
      for (var i = 0; i < 8; i++) {
        mesh.quad(
          point(i, r),
          point(i + 1, r),
          point(i + 1, r + 1),
          point(i, r + 1),
          centre,
        );
      }
    }
    final topPt = Vec3(cx, y1, cz);
    for (var i = 0; i < 8; i++) {
      cliff.tri(point(i, 0), point(i + 1, 0), topPt, up);
    }
    if (y0 < g.waterY && y1 > g.waterY) {
      final y = g.waterY + 0.02;
      const o = 0.24;
      void ring(
        double ax,
        double az,
        double bx,
        double bz,
        double ox,
        double oz,
      ) {
        foam.tri(
          Vec3(ax, y, az),
          Vec3(bx, y, bz),
          Vec3(bx + ox, y, bz + oz),
          up,
        );
        foam.tri(
          Vec3(ax, y, az),
          Vec3(bx + ox, y, bz + oz),
          Vec3(ax + ox, y, az + oz),
          up,
        );
      }

      ring(x0 - o, z0 - 0.1, x1 + o, z0 - 0.1, 0, -o);
      ring(x0 - o, z1 + 0.1, x1 + o, z1 + 0.1, 0, o);
      ring(x0 - 0.1, z0 - o, x0 - 0.1, z1 + o, -o, 0);
      ring(x1 + 0.1, z0 - o, x1 + 0.1, z1 + o, o, 0);
    }
  }

  for (final column in supportColumns(g)) {
    final cx = g.x(column.x);
    rockBlock(
      cx - 0.56,
      cx + 0.56,
      g.waterY - 14.0,
      g.y(column.y) - 0.2,
      -1.05,
      1.05,
    );
  }
  for (final o in rockBlocks(g)) {
    rockBlock(
      o.x0,
      o.x1,
      g.y(o.obstacle.y + o.obstacle.height),
      g.y(o.obstacle.y),
      -1.4,
      1.4,
    );
  }

  double foamEdge(int side, int j) {
    final width = 0.14 + 0.2 * terrainNoise(j.toDouble(), side + 9.0);
    return shores[side]![j] - side * width;
  }

  // The cliff, foam and water share a single shoreline with no overlapping
  // surfaces. This also keeps the Canvas fallback continuous.
  for (final side in [-1, 1]) {
    water.grid(depths.length - 1, 1, up, (j, column) {
      final x = column == 0 ? shores[side]![j] : foamEdge(side, j);
      return Vec3(x, g.waterY, depths[j]);
    }, look.foam);
  }
  water.grid(depths.length - 1, 12, up, (j, i) {
    final left = foamEdge(-1, j);
    final right = foamEdge(1, j);
    return Vec3(left + (right - left) * i / 12, g.waterY, depths[j]);
  }, look.water);

  for (var i = 0; i < 80; i++) {
    final seed = (g.level.id * 7 + i).toDouble();
    final x = (terrainNoise(seed, 1.0) * 2.0 - 1.0) * 26.0;
    final z = -30.0 + terrainNoise(seed, 2.0) * 44.0;
    final l = 0.35 + 0.9 * terrainNoise(seed, 3.0);
    final w = 0.04 + 0.06 * terrainNoise(seed, 4.0);
    final y = g.waterY + 0.008;
    sheen.tri(Vec3(x - l, y, z), Vec3(x, y, z - w), Vec3(x + l, y, z), up);
    sheen.tri(Vec3(x - l, y, z), Vec3(x + l, y, z), Vec3(x, y, z + w), up);
  }

  final td = TerrainData(
    cliff: cliff,
    band: band,
    strata: strata,
    ground: ground,
    road: road,
    gravel: gravel,
    tracks: tracks,
    basinFloor: basinFloor,
    mesa: mesa,
    mesaBand: mesaBand,
    far: far,
    farTop: farTop,
    grass: grass,
    edgeGrass: edgeGrass,
    foliage: foliage,
    trunk: trunk,
    rock: rock,
    water: water,
    foam: foam,
    sheen: sheen,
    shores: shores,
    depthZ: depths,
  );
  td.packAll();
  return td;
}

Vec3 windmillHub(SceneGrid grid) {
  // Levels 11 and 12 run a rail line / quay along z = -7.2 / -5.8: stand the
  // mill well behind it.
  final z = grid.bedHalf > 0.0 ? -11.4 : -7.9;
  final x = grid.bankEdge(1, z) + 5.2;
  return Vec3(x, grid.bankHeight(1, x, z) + 3.35, z);
}

PropsData buildPropsData(SceneGrid g) {
  final look = SceneStyle.look(g.level.sceneBiome);
  final cactus = MeshData();
  final bush = MeshData();
  final rock = MeshData();
  final wood = MeshData();
  final post = MeshData();
  final wire = MeshData();
  final flower = MeshData();
  final town = MeshData();
  final townLit = MeshData();
  final camp = MeshData();
  final lit = MeshData();
  final id = g.level.id.toDouble();

  Vec3 at(int side, double out, double z) {
    final x = g.bankEdge(side, z) + side * out;
    return Vec3(x, g.bankHeight(side, x, z), z);
  }

  const towerZ = -4.6;
  final towerX = g.bankEdge(1, towerZ) + 3.4;
  final mill = windmillHub(g);

  bool blocked(Vec3 p, double radius) {
    if (p.z.abs() < 1.6 + radius) return true;
    if (hypot2d(p.x - towerX, p.z - towerZ) < 1.7 + radius) return true;
    if (hypot2d(p.x - mill.x, p.z - mill.z) < 1.1 + radius) return true;
    if (hypot2d(p.x - (g.right + 1.6), p.z + 1.3) < 0.9 + radius) return true;
    if (p.x < g.left - 1.0 &&
        p.x > g.left - 6.0 &&
        (p.z + 1.75).abs() < 0.5 + radius) {
      return true;
    }
    if ((p.z + 2.45).abs() < 0.5 + radius) return true;
    return false;
  }

  void saguaro(double x, double y, double z, double h, double seed) {
    final w = h * 0.1;
    cactus.tube(
      [
        y - 0.15,
        y + h * 0.5,
        y + h * 0.86,
        y + h * 0.96,
        y + h,
      ].map((yy) => Vec3(x, yy, z)).toList(),
      [w, w * 1.03, w * 0.96, w * 0.72, 0.0],
      8,
      rib: 0.16,
      phase: seed,
    );
    final yaw = seed * 1.3;
    for (var k = 0; k < 2; k++) {
      final s = k == 0 ? -1.0 : 1.0;
      if (k == 1 && terrainNoise(seed, 8.0) < 0.3) continue;
      final a = 0.32 + 0.2 * terrainNoise(seed, k.toDouble());
      final dx = math.cos(yaw) * s;
      final dz = math.sin(yaw) * s * 0.6;
      final by = y + h * a;
      Vec3 p(double r, double dy) =>
          Vec3(x + dx * w * r, by + dy, z + dz * w * r);
      cactus.tube(
        [
          p(0.4, 0.0),
          p(1.9, -w * 0.15),
          p(2.6, w * 0.5),
          p(2.75, h * 0.18),
          p(2.75, h * 0.31),
        ],
        [w * 0.62, w * 0.62, w * 0.6, w * 0.56, 0.0],
        6,
        rib: 0.16,
        phase: seed,
      );
    }
    if (terrainNoise(seed, 11.0) > 0.5) {
      flower.blob(Vec3(x, y + h * 0.99, z), w * 0.35, w * 0.2, w * 0.35, seed);
    }
  }

  void barrel(double x, double y, double z, double r, double seed) {
    cactus.tube(
      [
        y - 0.05,
        y + r * 0.55,
        y + r * 1.1,
        y + r * 1.32,
      ].map((yy) => Vec3(x, yy, z)).toList(),
      [r, r * 1.08, r * 0.72, 0.0],
      10,
      rib: 0.17,
      phase: seed,
    );
    flower.blob(
      Vec3(x, y + r * 1.3, z),
      r * 0.3,
      r * 0.14,
      r * 0.3,
      seed,
      rough: 0.4,
    );
  }

  void twigs(double x, double y, double z, double size, double seed) {
    for (var k = 0; k < 9; k++) {
      final a = seed + k * 2.4;
      final tilt = 0.25 + 0.85 * terrainNoise(seed, k.toDouble());
      final len = size * (0.7 + 0.4 * terrainNoise(seed, k + 3.0));
      final mx = x + math.cos(a) * math.sin(tilt) * len * 0.5;
      final mz = z + math.sin(a) * math.sin(tilt) * len * 0.5;
      final my = y + math.cos(tilt) * len * 0.5;
      final tip = Vec3(
        x + math.cos(a + 0.3) * math.sin(tilt * 1.2) * len,
        y + math.cos(tilt * 1.2) * len,
        z + math.sin(a + 0.3) * math.sin(tilt * 1.2) * len,
      );
      bush.tube(
        [Vec3(x, y - 0.03, z), Vec3(mx, my, mz), tip],
        [0.028, 0.018, 0.0],
        3,
        phase: a,
      );
      if (k % 3 == 0) {
        bush.tube(
          [
            Vec3(mx, my, mz),
            Vec3(
              mx + math.cos(a - 0.9) * len * 0.3,
              my + len * 0.25,
              mz + math.sin(a - 0.9) * len * 0.3,
            ),
          ],
          [0.016, 0],
          3,
        );
      }
    }
  }

  void pear(Vec3 p, double size, double seed) {
    final pads = 3 + (terrainNoise(seed, 3) * 3).toInt();
    for (var k = 0; k < pads; k++) {
      final a = seed + k * 2.1;
      final lift = k == 0 ? 0.0 : 0.3 + 0.18 * (k % 2);
      cactus.blob(
        Vec3(
          p.x + math.cos(a) * size * 0.16 * math.min(k, 1),
          p.y + size * (0.22 + lift),
          p.z + math.sin(a) * size * 0.1,
        ),
        size * 0.2,
        size * 0.24,
        size * 0.06,
        seed + k,
        rough: 0.12,
        yaw: a,
        roll: (terrainNoise(seed, k.toDouble()) - 0.5) * 1.2,
      );
    }
  }

  var placed = 0;
  for (var i = 0; i < 60 && placed < look.cacti; i++) {
    final seed = asFloat32(id * 13 + asFloat32(i * asFloat32(7.1)));
    final side = i % 2 == 0 ? -1 : 1;
    final z = -(2.6 + terrainNoise(seed, 1.0) * 18.0);
    final out = 1.8 + terrainNoise(seed, 2.0) * 12.0;
    final p = at(side, out, z);
    final kind = i % 3;
    final near = out < 4.0 && z > -7.0;
    final h = near
        ? 0.8 + 0.4 * terrainNoise(seed, 3.0)
        : 1.3 + 1.4 * terrainNoise(seed, 3.0);
    if (blocked(p, kind == 0 ? 0.6 : 0.4)) continue;
    switch (kind) {
      case 0:
        saguaro(p.x, p.y, p.z, h, seed);
      case 1:
        barrel(p.x, p.y, p.z, 0.16 + 0.1 * terrainNoise(seed, 5.0), seed);
      default:
        pear(p, 0.7 + 0.4 * terrainNoise(seed, 6), seed);
    }
    placed++;
  }

  placed = 0;
  for (var i = 0; i < 50 && placed < look.bushes; i++) {
    final seed = asFloat32(id * 29 + asFloat32(i * asFloat32(3.7)));
    final side = i % 2 == 0 ? 1 : -1;
    final z = -14.0 + terrainNoise(seed, 1.0) * 19.0;
    final p = at(side, 0.9 + terrainNoise(seed, 2.0) * 9.0, z);
    if (blocked(p, 0.4)) continue;
    twigs(p.x, p.y, p.z, 0.32 + 0.3 * terrainNoise(seed, 3.0), seed);
    placed++;
  }

  for (var i = 0; i < 10; i++) {
    final seed = asFloat32(id * 41 + asFloat32(i * asFloat32(5.3)));
    final side = i % 2 == 0 ? -1 : 1;
    final z = -3 - terrainNoise(seed, 1) * 12;
    final p = at(side, 1.5 + terrainNoise(seed, 2) * 8, z);
    if (blocked(p, 0.6)) continue;
    final s = 0.25 + 0.25 * terrainNoise(seed, 3);
    rock.blob(
      Vec3(p.x, p.y + s * 0.15, p.z),
      s * 1.3,
      s * 0.8,
      s,
      seed,
      rough: 0.3,
      yaw: seed,
      flat: -0.4,
    );
    rock.blob(
      Vec3(p.x + s * 1.1, p.y, p.z + s * 0.5),
      s * 0.6,
      s * 0.45,
      s * 0.55,
      seed + 2,
      rough: 0.3,
      yaw: -seed,
      flat: -0.3,
    );
    rock.blob(
      Vec3(p.x - s * 0.8, p.y, p.z - s * 0.6),
      s * 0.35,
      s * 0.25,
      s * 0.3,
      seed + 4,
      rough: 0.3,
    );
  }

  // Left-bank wooden fence
  const fenceZ = -1.75;
  final fence = List<Vec3>.generate(5, (i) {
    final px = g.left - 1.6 - i * 0.9;
    final y = g.bankHeight(-1, px, fenceZ);
    final lean = (terrainNoise(id, i.toDouble()) - 0.5) * 0.12;
    post.stick(
      Vec3(px, y - 0.15, fenceZ),
      Vec3(px + lean, y + 0.6, fenceZ),
      0.045,
    );
    return Vec3(px + lean * 0.7, y, fenceZ);
  });
  for (var i = 0; i < fence.length - 1; i++) {
    final a = fence[i];
    final b = fence[i + 1];
    if (i == 2) {
      wood.stick(
        Vec3(a.x, a.y + 0.45, a.z),
        Vec3((a.x + b.x) / 2, b.y + 0.05, a.z + 0.08),
        0.035,
      );
      wood.stick(Vec3(a.x, a.y + 0.25, a.z), Vec3(b.x, b.y + 0.25, b.z), 0.035);
    } else {
      for (final h in [0.25, 0.45]) {
        wood.stick(
          Vec3(a.x, a.y + h, a.z + 0.05),
          Vec3(b.x, b.y + h, b.z + 0.05),
          0.035,
        );
      }
    }
  }

  // Telegraph poles & sagging wires along road
  const lineZ = -2.45;
  for (final side in [-1, 1]) {
    final xs = List<double>.generate(
      4,
      (k) => side < 0 ? g.left - 4.6 - k * 4.6 : g.right + 6.4 + k * 4.6,
    );
    final tops = xs.map((px) {
      final y = g.bankHeight(side, px, lineZ);
      post.tube(
        [Vec3(px, y - 0.3, lineZ), Vec3(px, y + 2.6, lineZ)],
        [0.07, 0.055],
        6,
        caps: true,
      );
      post.stick(
        Vec3(px, y + 2.3, lineZ - 0.45),
        Vec3(px, y + 2.3, lineZ + 0.45),
        0.04,
      );
      return Vec3(px, y + 2.44, lineZ);
    }).toList();
    for (var k = 0; k < tops.length - 1; k++) {
      for (final dz in [-0.36, 0.36]) {
        final a = tops[k];
        final b = tops[k + 1];
        final pts = List<Vec3>.generate(7, (s) {
          final t = s / 6.0;
          return Vec3(
            a.x + (b.x - a.x) * t,
            a.y + (b.y - a.y) * t - 0.3 * 4 * t * (1 - t),
            lineZ + dz,
          );
        });
        wire.tube(pts, List<double>.filled(pts.length, 0.015), 3);
      }
    }
  }

  // Barrels near water tower
  for (final (k, off) in [(0, (-1.5, 0.9)), (1, (-1.1, 1.45))]) {
    final px = towerX + off.$1;
    final pz = towerZ + off.$2;
    final y = g.bankHeight(1, px, pz);
    wood.tube(
      [y - 0.05, y + 0.3, y + 0.6].map((yy) => Vec3(px, yy, pz)).toList(),
      [0.2, 0.24, 0.2],
      8,
      caps: true,
      phase: k.toDouble(),
    );
  }

  // Far-bank repair shelter
  final shed = at(1, look.peaks ? 6.5 : 7.2, -5.8);
  final pitch = look.peaks ? 0.75 : 0.35;
  const halfWidth = 1.15;
  const front = 0.55;
  const back = -0.64;
  final base = shed.y + 0.08;
  Vec3 shelterPoint(double x, double y, double z) =>
      Vec3(shed.x + x, base + y, shed.z + z);
  final roofHigh = 1.34 + pitch;
  const roofLow = 1.34;
  for (final x in [-halfWidth, 0.0, halfWidth]) {
    for (final z in [front, back]) {
      final p = shelterPoint(x, 0, z);
      final foot = g.bankHeight(1, p.x, p.z) - 0.15;
      final eave = z == front ? roofLow : roofHigh;
      post.stick(
        Vec3(p.x, foot, p.z),
        shelterPoint(x + 0.045, eave, z),
        0.055,
        taper: 0.8,
      );
    }
  }
  for (var i = 0; i <= 7; i++) {
    final x = -1.36 + i * 0.388;
    final uneven = terrainNoise(id, i.toDouble()) * 0.047;
    wood.stick(
      shelterPoint(x, roofHigh + uneven, back - 0.16),
      shelterPoint(x, roofLow + uneven, front + 0.19),
      0.14,
    );
  }

  // Windmill tower legs
  final towerCenterZ = mill.z - 0.37;
  for (final sx in [-1.0, 1.0]) {
    for (final sz in [-1.0, 1.0]) {
      final x = mill.x + sx * 0.56;
      final z = towerCenterZ + sz * 0.48;
      final gnd = g.bankHeight(1, x, z) - 0.13;
      post.stick(
        Vec3(x, gnd, z),
        Vec3(mill.x + sx * 0.13, mill.y, towerCenterZ + sz * 0.12),
        0.045,
      );
    }
  }
  for (var i = 0; i <= 3; i++) {
    final y = mill.y - 0.45 - i * 0.62;
    final upper = 0.19 + i * 0.085;
    final frontZ = towerCenterZ + upper * 0.88;
    post.stick(
      Vec3(mill.x - upper, y, frontZ),
      Vec3(mill.x + upper, y, frontZ),
      0.032,
    );
  }

  final taken = <(double, double, double)>[];
  final campfires = buildWesternProps(
    g,
    look,
    takenOut: taken,
    town: town,
    townLit: townLit,
    camp: camp,
    lit: lit,
    cactus: cactus,
    bush: bush,
    post: post,
    at: at,
    blocked: blocked,
    mill: mill,
  );

  final pd = PropsData(
    town: town,
    townLit: townLit,
    camp: camp,
    lit: lit,
    campfires: campfires,
    taken: taken,
    cactus: cactus,
    bush: bush,
    rock: rock,
    wood: wood,
    post: post,
    wire: wire,
    flower: flower,
  );
  pd.packAll();
  return pd;
}

final MeshData kWindmillWheelMesh = _buildWindmillWheel();
MeshData _buildWindmillWheel() {
  final m = MeshData();
  final rim = List<Vec3>.generate(17, (i) {
    final a = i * kTau / 16;
    return Vec3(math.cos(a) * 0.80, math.sin(a) * 0.80, 0);
  });
  m.tube(rim, List<double>.filled(rim.length, 0.024), 4);
  for (var i = 0; i < 10; i++) {
    final a = i * kTau / 10;
    Vec3 blade(double radius, double sweep, double depth) =>
        Vec3(radius * math.cos(a + sweep), radius * math.sin(a + sweep), depth);
    m.stick(Vec3.zero, blade(0.79, 0, 0), 0.016);
    final inside = blade(0.21, 0, 0);
    final tip = blade(0.79, -0.04, -0.025);
    final sweptTip = blade(0.75, 0.35, 0.045);
    final sweptInside = blade(0.31, 0.39, 0.027);
    m.twoSided(inside, tip, sweptTip);
    m.twoSided(inside, sweptTip, sweptInside);
  }
  m.blob(const Vec3(0, 0, 0.03), 0.11, 0.11, 0.069, 17.0, rough: 0.12);
  // Inner hoop that braces the blades, and a hub cap.
  final hoop = List<Vec3>.generate(9, (i) {
    final a = i * kTau / 8;
    return Vec3(math.cos(a) * 0.46, math.sin(a) * 0.46, 0.012);
  });
  m.tube(hoop, List<double>.filled(hoop.length, 0.014), 3);
  m.tube(
    const [Vec3(0, 0, 0.0), Vec3(0, 0, 0.1)],
    const [0.07, 0.04],
    6,
    caps: true,
  );
  m.pack();
  return m;
}

final MeshData kBirdMesh = _buildBird();
MeshData _buildBird() {
  final m = MeshData();
  for (final s in [-1.0, 1.0]) {
    m.twoSided(
      const Vec3(0, 0, -0.07),
      const Vec3(0, 0, 0.05),
      Vec3(s * 0.22, 0.07, -0.02),
    );
    m.twoSided(
      Vec3(s * 0.22, 0.07, -0.02),
      Vec3(s * 0.2, 0.07, 0.03),
      Vec3(s * 0.42, 0.02, -0.06),
    );
  }
  m.blob(Vec3.zero, 0.04, 0.035, 0.11, 3.0, rough: 0.0);
  m.pack();
  return m;
}

final MeshData kTumbleweedMesh = _buildTumbleweed();
MeshData _buildTumbleweed() {
  final m = MeshData();
  for (var k = 0; k < 7; k++) {
    final tilt = k * 0.9;
    final yaw = k * 1.37;
    final r = 0.26 + 0.04 * terrainNoise(k.toDouble(), 2.0);
    final pts = List<Vec3>.generate(13, (s) {
      final t = s * kTau / 12;
      final x = r * math.cos(t);
      final y0 = r * math.sin(t);
      final y = y0 * math.cos(tilt);
      final z = y0 * math.sin(tilt);
      final wobble =
          1.0 + 0.12 * (terrainNoise(k.toDouble(), s.toDouble()) - 0.5);
      return Vec3(
        (x * math.cos(yaw) + z * math.sin(yaw)) * wobble,
        y * wobble,
        (-x * math.sin(yaw) + z * math.cos(yaw)) * wobble,
      );
    });
    m.tube(pts, List<double>.filled(pts.length, 0.016), 3);
  }
  m.pack();
  return m;
}

final List<MeshData> kCloudMeshes = List<MeshData>.generate(3, (variant) {
  final m = MeshData();
  final n = 4 + variant % 3;
  for (var b = 0; b < n; b++) {
    final t = b / (n - 1);
    final bump = 1.0 - (t - 0.5).abs() * 1.4;
    final r =
        0.13 +
        0.13 * bump +
        0.04 * terrainNoise(variant.toDouble(), b.toDouble());
    m.blob(
      Vec3(
        -0.5 + t,
        r * 0.2 + 0.03 * terrainNoise(b.toDouble(), variant + 1.0),
        0.04 * (b % 2),
      ),
      r * 1.15,
      r * 0.85,
      r * 0.7,
      variant * 10.0 + b,
      detail: 1,
      rough: 0.08,
      flat: -0.25,
    );
  }
  m.pack();
  return m;
});

final MeshData kRingMesh = _buildRing();
MeshData _buildRing() {
  final m = MeshData()
    ..grid(24, 1, const Vec3(0, 1, 0), (i, j) {
      final a = i * kTau / 24;
      final r = j == 0 ? 0.86 : 1.0;
      return Vec3(r * math.sin(a), 0, r * math.cos(a));
    })
    ..pack();
  return m;
}
