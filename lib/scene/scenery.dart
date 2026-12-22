// Scenery layer: everything that makes a level's backdrop alive and different
// from the others, drawn behind the bridge plane. Built once per level
// ([SceneryData], cached with the rest of the level) and animated from the
// scene clock ([SceneryData.render]).
//
//  * every biome: swaying grass / pines, wandering animals, dust devils
//  * level 11 "Vực Tàu Hỏa": railway, old timber trestle bents in the gorge,
//    semaphore signals, a steam train that arrives, waits and leaves
//  * level 12 "Hẻm Bão Đêm": quay, dockyard crane, ships in cradles,
//    lighthouse with a sweeping beam, rocking masts
//
// Everything stays out of the middle of the view (the bridge span) and the
// quality preset decides how many plants / animals are drawn.
import 'dart:math' as math;
import 'dart:ui' as ui;

import '../core/models.dart';
import 'directional_shadows.dart';
import 'lighting.dart';
import 'math3d.dart';
import 'mesh_data.dart';
import 'quality.dart';
import 'scene_style.dart';
import 'scenery_meshes.dart';
import 'terrain_gen.dart';
import 'weather.dart';
import 'western_props.dart';

enum _Motion { none, sway, ship, crane }

class _Inst {
  _Inst(
    this.mesh,
    this.x,
    this.y,
    this.z, {
    this.lit,
    this.ry = 0.0,
    this.scale = 1.0,
    this.motion = _Motion.none,
    this.phase = 0.0,
    this.amp = 1.0,
    this.spanOk = false,
    this.supported = false,
  });
  final MeshData mesh;
  final MeshData? lit;
  final double x, y, z, ry, scale, phase, amp;
  final _Motion motion;

  /// Allowed inside the bridge span (the old trestle bents of level 11).
  final bool spanOk;

  /// Rests on another instance (a ship in its cradle), not on the ground.
  final bool supported;
}

/// A scenery object seen by the layout audit (`test/scene_layout_audit_test`).
class SceneryPlacement {
  const SceneryPlacement(
    this.kind,
    this.x,
    this.y,
    this.z,
    this.r, {
    this.rx = 0.0,
    this.rz = 0.0,
    this.spanOk = false,
    this.solid = true,
    this.supported = false,
  });
  final String kind;
  final double x, y, z, r;

  /// Half extents of the ground footprint (axis aligned), 0 when only [r] is known.
  final double rx, rz;
  final bool spanOk;

  /// False for tiny, soft things (grass tufts, wandering animals).
  final bool solid;
  final bool supported;
}

enum _Kind { cow, deer, rabbit, snake }

class _Animal {
  _Animal(this.kind, this.side, this.x, this.z, this.range, this.phase);
  final _Kind kind;
  final int side;
  final double x, z, range, phase;
}

/// Tinted halo of a dynamic light (signal lamps, beacon, ship lanterns).
class SceneryGlow {
  const SceneryGlow(
    this.x,
    this.y,
    this.z,
    this.radius,
    this.strength,
    this.tint,
  );
  final double x, y, z, radius, strength;

  /// 1 red, 2 green, 3 cold white, 4 amber.
  final int tint;
}

class SceneryData {
  SceneryData(this.grid, this.props) {
    _build();
    set.pack();
    lit.pack();
  }

  final SceneGrid grid;
  final PropsData props;

  /// Static pieces built straight into per-triangle coloured meshes.
  final MeshData set = MeshData();
  final MeshData lit = MeshData()..emissiveLevel = 0.9;

  final List<_Inst> _insts = [];
  final List<_Animal> _animals = [];

  /// Plant instances in drawing priority (prefix = what low quality draws).
  final List<_Inst> _plants = [];

  /// Dust-devil track (centre x range, z), or null.
  ({double x0, double x1, double z, int side})? _devil;

  // Level 11
  MeshData? _train;
  MeshData? _trainLit;
  double _railY0 = 0, _railY1 = 0;
  double _railZ = -7.2;
  final List<Vec3> _signals = [];

  // Level 12
  Vec3? _beacon;
  final List<Vec3> _shipLanterns = [];

  /// Positions of flags the ambient layer may flutter (pole tops).
  final List<Vec3> flagTops = [];

  /// Lights of the static lit meshes get their halo from the scene cache;
  /// this lists the extra tinted ones.
  List<SceneryGlow> get staticGlows => _glows;
  final List<SceneryGlow> _glows = [];

  /// Long flat strips (rails, quay deck): (x0, x1, z0, z1, name).
  final List<(double, double, double, double, String)> strips = [];

  /// Every object this layer places, for the layout audit.
  List<SceneryPlacement> get placements {
    (double, double) extent(_Inst i) {
      var ex = 0.0, ez = 0.0;
      final p = i.mesh.positions;
      for (var k = 0; k + 2 < p.length; k += 3) {
        if (p[k + 1] > 1.0) continue; // ground footprint only
        ex = math.max(ex, p[k].abs());
        ez = math.max(ez, p[k + 2].abs());
      }
      // Instances are only ever turned by 0 or 180 degrees.
      return (ex * i.scale, ez * i.scale);
    }

    return [
      for (final i in _insts)
        SceneryPlacement(
          'inst/${i.mesh.triCount}',
          i.x,
          i.y,
          i.z,
          math.max(extent(i).$1, extent(i).$2),
          rx: extent(i).$1,
          rz: extent(i).$2,
          spanOk: i.spanOk,
          supported: i.supported,
        ),
      for (final i in _plants)
        SceneryPlacement('plant', i.x, i.y, i.z, 0.2 * i.scale, solid: false),
      for (final a in _animals)
        SceneryPlacement(
          a.kind.name,
          a.x,
          grid.bankHeight(a.side, a.x, a.z),
          a.z,
          a.range,
          solid: false,
        ),
    ];
  }

  bool get isRailway => grid.level.id == 11;
  bool get isHarbour => grid.level.id == 12;

  // ---------------------------------------------------------------- build --

  bool _taken(double x, double z, double r) {
    for (final t in props.taken) {
      if (hypot2d(x - t.$1, z - t.$2) < t.$3 + r) return true;
    }
    for (final a in _used) {
      if (hypot2d(x - a.$1, z - a.$2) < a.$3 + r) return true;
    }
    for (final b in _rects) {
      final nx = x.clamp(b.$1, b.$2), nz = z.clamp(b.$3, b.$4);
      if (hypot2d(x - nx, z - nz) < r) return true;
    }
    return false;
  }

  final List<(double, double, double)> _used = [];
  final List<(double, double, double, double)> _rects = [];

  /// A free ground spot on [side] ([outLo]..[outHi] beyond the bank edge,
  /// z in [zLo]..[zHi]); null if none found.
  Vec3? _spot(
    int side,
    double outLo,
    double outHi,
    double zLo,
    double zHi,
    double r,
    double salt, {
    bool reserve = true,
  }) {
    final g = grid;
    final id = g.level.id.toDouble();
    for (var k = 0; k < 40; k++) {
      final seed = asFloat32(id * 23 + salt * 5.3 + k * 2.1);
      final out = outLo + (outHi - outLo) * terrainNoise(seed, 1.0);
      final z = zLo + (zHi - zLo) * terrainNoise(seed, 2.0);
      final x = g.bankEdge(side, z) + side * out;
      if (z.abs() < 1.9) continue;
      if (g.onBed(x, z, r)) continue;
      if ((x - g.right).abs() < 1.0 && z > -3.0) continue;
      if (_taken(x, z, r)) continue;
      if (reserve) _used.add((x, z, r));
      return Vec3(x, g.bankHeight(side, x, z), z);
    }
    return null;
  }

  void _build() {
    final g = grid;
    final biome = g.level.biome;
    final id = g.level.id;
    if (isRailway) _buildRailway();
    if (isHarbour) _buildHarbour();
    for (final p in placements) {
      if (p.solid && !p.spanOk && p.r > 0.4) {
        _rects.add((
          p.x - p.rx * 0.9,
          p.x + p.rx * 0.9,
          p.z - p.rz * 0.9,
          p.z + p.rz * 0.9,
        ));
      }
    }
    _buildPlants(biome);
    _buildAnimals(biome);
    if (biome != 'alpine' && !isHarbour) {
      final side = id.isEven ? 1 : -1;
      _devil = (
        x0: side < 0 ? g.left - 8.0 : g.right + 1.5,
        x1: side < 0 ? g.left - 1.5 : g.right + 8.0,
        z: -5.5 - (id % 3) * 1.2,
        side: side,
      );
    }
  }

  void _buildPlants(String biome) {
    final g = grid;
    final id = g.level.id;
    final rnd = math.Random(id * 31 + 7);
    for (var i = 0; i < 44; i++) {
      final side = i.isEven ? -1 : 1;
      final p = _spot(
        side,
        0.8,
        8.0,
        -17.0,
        -2.6,
        0.25,
        200.0 + i,
        reserve: false,
      );
      if (p == null) continue;
      final MeshData mesh;
      if (isHarbour) {
        mesh = i % 4 == 0 ? kReeds : kTuftFrost;
      } else if (biome == 'alpine') {
        mesh = i % 5 == 0 ? kTuftFrost : kTuftGreen;
      } else if (biome == 'sunset') {
        mesh = i % 3 == 0 ? kTuftTall : kTuftDry;
      } else {
        mesh = i % 3 == 0 ? kTuftTall : (i % 3 == 1 ? kTuftGreen : kTuftDry);
      }
      _plants.add(
        _Inst(
          mesh,
          p.x,
          p.y - 0.02,
          p.z,
          scale: 0.7 + rnd.nextDouble() * 0.9,
          motion: _Motion.sway,
          phase: rnd.nextDouble() * 6.28,
          amp: 1.0,
        ),
      );
    }
    // Pines that bend in the wind (alpine and the storm harbour).
    if (biome == 'alpine') {
      for (var i = 0; i < 9; i++) {
        final side = i.isEven ? -1 : 1;
        final scale = 1.0 + rnd.nextDouble() * 1.4;
        final p = _spot(side, 1.5, 8.0, -17.0, -3.6, 0.85 * scale, 300.0 + i);
        if (p == null) continue;
        final snow = !isHarbour && i % 2 == 0;
        _insts.add(
          _Inst(
            snow ? kSnowPine : kSmallPines[i % 3],
            p.x,
            p.y - 0.05,
            p.z,
            scale: scale,
            motion: _Motion.sway,
            phase: rnd.nextDouble() * 6.28,
            amp: 0.35,
          ),
        );
      }
    }
  }

  void _buildAnimals(String biome) {
    final g = grid;
    final id = g.level.id;
    if (isHarbour) return;
    void add(
      _Kind kind,
      int side,
      double out,
      double zLo,
      double zHi,
      double range,
      double r,
      double salt,
    ) {
      final o = math.max(out, range + 0.6);
      final p = _spot(side, o, o + 3.0, zLo, zHi, r, salt, reserve: false);
      if (p == null) return;
      _animals.add(_Animal(kind, side, p.x, p.z, range, salt * 1.7));
    }

    switch (biome) {
      case 'daylight':
        add(_Kind.cow, -1, 2.0, -12.5, -8.0, 1.6, 0.9, 1);
        add(_Kind.cow, -1, 3.2, -12.5, -8.0, 1.2, 0.9, 2);
        add(_Kind.cow, 1, 3.0, -13.0, -9.0, 1.6, 0.9, 3);
        add(_Kind.rabbit, 1, 1.4, -6.0, -3.0, 1.8, 0.3, 4);
        add(_Kind.rabbit, -1, 1.6, -6.5, -3.0, 1.5, 0.3, 5);
      case 'sunset':
        add(_Kind.snake, id.isEven ? 1 : -1, 1.4, -5.8, -3.4, 2.0, 0.8, 6);
        add(_Kind.rabbit, id.isEven ? -1 : 1, 1.6, -6.0, -3.0, 1.6, 0.3, 7);
        add(_Kind.cow, id.isEven ? -1 : 1, 3.0, -13.0, -9.5, 1.2, 0.9, 8);
      default:
        add(_Kind.deer, -1, 2.0, -12.0, -7.0, 1.4, 0.8, 9);
        add(_Kind.deer, 1, 3.2, -13.0, -9.0, 1.0, 0.8, 10);
        add(_Kind.rabbit, id.isEven ? 1 : -1, 1.4, -6.0, -3.2, 1.4, 0.3, 11);
    }
  }

  // ------------------------------------------------------------ railway ---

  void _buildRailway() {
    final g = grid;
    final z = g.bedZ;
    _railZ = z;
    final b = PropBrush(set, Vec3.zero);
    final bl = PropBrush(lit, Vec3.zero);
    for (final side in [-1, 1]) {
      final edge = side < 0 ? g.left : g.right;
      final y = g.roadHeight(edge) + SceneGrid.kRailBedLift;
      if (side < 0) _railY0 = y;
      if (side > 0) _railY1 = y;
      final lip = g.bankEdge(side, z) - side * 0.3;
      final far = lip + side * 36.0;
      final lo = math.min(lip, far), hi = math.max(lip, far);
      strips.add((lo, hi, z - 0.78, z + 0.78, 'rail'));
      // ballast bank (reaches below the terrain) + sleepers + rails
      b.box(lo, hi, y - 3.0, y + 0.03, z - 0.78, z + 0.78, 0xFF7C6E62);
      b.box(lo, hi, y + 0.03, y + 0.06, z - 0.58, z + 0.58, 0xFF9A8C7C);
      for (var x = lo + 0.2; x < hi; x += 0.46) {
        b.box(
          x - 0.07,
          x + 0.07,
          y + 0.06,
          y + 0.15,
          z - 0.64,
          z + 0.64,
          0xFF4A3526,
        );
      }
      for (final dz in [-0.34, 0.34]) {
        b.box(
          lo,
          hi,
          y + 0.15,
          y + 0.24,
          z + dz - 0.03,
          z + dz + 0.03,
          0xFF8A8F92,
        );
        b.box(
          lo,
          hi,
          y + 0.24,
          y + 0.27,
          z + dz - 0.045,
          z + dz + 0.045,
          0xFFA9ADB0,
        );
      }
      // buffer stop at the broken end of the line, facing the gorge
      final bx = lip - side * 0.1;
      b.box(bx - 0.12, bx + 0.12, y, y + 0.7, z - 0.55, z + 0.55, 0xFF7A2E22);
      b.box(
        bx - 0.14,
        bx + 0.14,
        y + 0.5,
        y + 0.62,
        z - 0.62,
        z + 0.62,
        0xFF3A2A20,
      );
      for (final dz in [-0.5, 0.5]) {
        b.box(
          bx - 0.1,
          bx + 0.1,
          y - 0.2,
          y + 0.55,
          z + dz - 0.05,
          z + dz + 0.05,
          0xFF2A1D14,
        );
      }
      // signal + lamp post a few units back from the lip
      final sx = lip + side * 0.9;
      _insts.add(
        _Inst(
          buildSignalMesh,
          sx,
          y + 0.06,
          z + 0.95,
          scale: 1.0,
          ry: side < 0 ? 0 : 0,
        ),
      );
      _signals.add(Vec3(sx, y + 0.06 + 1.9, z + 1.0));
      final px = lip + side * 7.2;
      b.column(px, z + 0.95, y, y + 1.65, 0.05, 0.045, 5, 0xFF3A322C);
      westLanternHead(b, bl, px, y + 1.65, z + 0.95);
      // "old line" stack of spare sleepers & rail ends
      final stack = lip - side * 0.0 + side * 7.9;
      for (var i = 0; i < 4; i++) {
        b.box(
          stack - 0.6,
          stack + 0.6,
          y + 0.06 + i * 0.13,
          y + 0.17 + i * 0.13,
          z + 1.3 - i * 0.04,
          z + 1.9 - i * 0.04,
          0xFF4A3526,
        );
      }
    }
    // The road the train runs on is a track too: flat, low-profile sleepers and
    // rails (top below the wheel base line) from the lip back along the bank.
    for (final side in [-1, 1]) {
      final edge = side < 0 ? g.left : g.right;
      final y = g.roadHeight(edge) + 0.034;
      final e0 = edge + side * 0.2, e1 = edge + side * 30.0;
      final lo = math.min(e0, e1), hi = math.max(e0, e1);
      for (var x = lo + 0.2; x < hi; x += 0.46) {
        b.box(x - 0.07, x + 0.07, y, y + 0.008, -0.62, 0.62, 0xFF4A3526);
      }
      for (final dz in [-0.4, 0.4]) {
        b.box(lo, hi, y + 0.004, y + 0.018, dz - 0.04, dz + 0.04, 0xFF8A8F92);
      }
    }
    // Old timber trestle bents standing in the gorge under the anchors.
    for (final a in g.level.anchors) {
      if (!a.isGround) continue;
      final x = g.x(a.x);
      final y = g.y(a.y);
      if (y <= g.deckY(x) + 0.3) continue;
      if (x <= g.left + 0.3 || x >= g.right - 0.3) continue;
      final base = g.waterY - 1.0;
      _insts.add(
        _Inst(
          buildTrestleBentMesh(y - 0.2 - base),
          x,
          base,
          -0.55,
          ry: 0.0,
          spanOk: true,
        ),
      );
      _insts.add(
        _Inst(
          buildRailStubMesh,
          x + (x < 0 ? -0.5 : 0.5) * 0.0 - 0.5,
          y - 0.04,
          -0.55,
          ry: 0.0,
          scale: 1.0,
          spanOk: true,
        ),
      );
    }
    // Water station (the tower of the western props) feeds the railway.
    final tr = buildTrain();
    _train = tr.$1;
    _trainLit = tr.$2;
  }

  // ------------------------------------------------------------ harbour ---

  void _buildHarbour() {
    final g = grid;
    final z = g.bedZ;
    final b = PropBrush(set, Vec3.zero);
    final bl = PropBrush(lit, Vec3.zero);
    for (final side in [-1, 1]) {
      final edge = side < 0 ? g.left : g.right;
      final y = g.roadHeight(edge) + SceneGrid.kQuayLift;
      final lip = g.bankEdge(side, z) - side * 0.2;
      final far = lip + side * 34.0;
      final lo = math.min(lip, far), hi = math.max(lip, far);
      strips.add((lo, hi, z - 2.0, z + 2.0, 'quay'));
      // quay deck + front beam, planks changing tone
      b.box(lo, hi, y - 2.6, y + 0.02, z - 2.0, z + 2.0, 0xFF5E5A52);
      var k = 0;
      for (var x = lo; x < hi; x += 1.1, k++) {
        b.box(
          x,
          math.min(hi, x + 1.08),
          y + 0.02,
          y + 0.11,
          z - 1.95,
          z + 1.95,
          k.isEven ? 0xFF7A6446 : 0xFF6E5A40,
        );
      }
      b.box(
        math.min(lip, lip + side * 0.3),
        math.max(lip, lip + side * 0.3),
        y - 0.2,
        y + 0.2,
        z - 2.0,
        z + 2.0,
        0xFF3E2E22,
      );
      // bollards + rope coils + lantern posts
      for (var i = 0; i < 3; i++) {
        final bx = lip + side * (0.9 + i * 2.7);
        for (final dz in [-1.4, 1.4]) {
          b.column(bx, z + dz, y + 0.11, y + 0.42, 0.09, 0.07, 6, 0xFF2A2523);
        }
      }
      final lx = lip + side * 1.2;
      b.column(lx, z + 1.5, y + 0.11, y + 1.9, 0.045, 0.04, 5, 0xFF2A2523);
      westLanternHead(b, bl, lx, y + 1.9, z + 1.5);
      _glows.add(SceneryGlow(lx, y + 1.78, z + 1.5, 1.6, 0.9, 4));
    }
    // crates, barrels stacked on both quays
    final lc = g.bankEdge(-1, z);
    final rc = g.bankEdge(1, z);
    final yl = g.roadHeight(g.left) + SceneGrid.kQuayLift + 0.11;
    final yr = g.roadHeight(g.right) + SceneGrid.kQuayLift + 0.11;
    final bb = PropBrush(set, Vec3(lc - 1.6, yl, z + 0.8));
    westCrate(bb, 0, 0, 0, 0.55, 0);
    westCrate(bb, 0.62, 0.05, 0, 0.5, 1);
    westCrate(bb, 0.3, 0.0, 0.55, 0.46, 2);
    final br = PropBrush(set, Vec3(rc + 1.9, yr, z + 0.9));
    westBarrel(br, 0, 0, 0, 0.26, 0);
    westBarrel(br, 0.55, 0.1, 0, 0.26, 1);
    westBarrel(br, 0.28, 0.05, 0.5, 0.24, 0);

    // Left: dockyard crane (jib outward) and a ship in a cradle.
    const k = 1.4;
    _insts.add(
      _Inst(
        buildCraneMesh,
        lc - 4.2,
        yl,
        z - 0.2,
        ry: 180.0,
        scale: 1.25,
        motion: _Motion.crane,
        phase: 0.6,
      ),
    );
    final ship1 = buildShip(
      length: 5.0,
      beam: 1.5,
      mastTop: 3.3,
      masts: 2,
      hull: 0xFF4E3A30,
      furled: true,
    );
    final sx1 = lc - 9.6;
    _insts.add(_Inst(buildCradleMesh(5.0), sx1, yl + 0.02, z - 1.2, scale: k));
    _insts.add(
      _Inst(
        ship1.$1,
        sx1,
        yl + 0.95 * k,
        z - 1.2,
        lit: ship1.$2,
        scale: k,
        motion: _Motion.ship,
        phase: 1.0,
        amp: 0.35,
        supported: true,
      ),
    );
    _shipLanterns
      ..add(Vec3(sx1 - 2.45 * k, yl + 0.95 * k + 0.95 * k, z - 1.2))
      ..add(Vec3(sx1 - 0.7 * k, yl + 0.95 * k + 3.4 * k, z - 1.2));
    flagTops.add(Vec3(sx1 + 1.0, yl + 0.95 * k + 3.3 * k, z - 1.2));

    // Right: lighthouse and a sloop moored in a cradle.
    final lh = buildLighthouse(height: 4.6);
    final lhx = rc + 9.0;
    const lk = 1.3;
    _insts.add(_Inst(lh.$1, lhx, yr - 0.15, z - 1.6, lit: lh.$2, scale: lk));
    _beacon = Vec3(lhx, yr - 0.15 + (4.6 + 0.35) * lk, z - 1.6);
    flagTops.add(Vec3(lhx, yr - 0.15 + (4.6 + 1.28) * lk, z - 1.6));
    final sloop = buildShip(
      length: 3.6,
      beam: 1.1,
      mastTop: 2.7,
      masts: 1,
      hull: 0xFF3E3A44,
      furled: true,
      canvas: 0xFFC9BEA0,
    );
    final sx = rc + 16.0;
    _insts.add(_Inst(buildCradleMesh(3.6), sx, yr + 0.02, z - 0.6, scale: k));
    _insts.add(
      _Inst(
        sloop.$1,
        sx,
        yr + 0.8 * k,
        z - 0.6,
        lit: sloop.$2,
        scale: k,
        ry: 180.0,
        motion: _Motion.ship,
        phase: 2.4,
        amp: 0.5,
        supported: true,
      ),
    );
    _shipLanterns.add(Vec3(sx + 1.75 * k, yr + 0.8 * k + 0.95 * k, z - 0.6));
    flagTops.add(Vec3(sx, yr + 0.8 * k + 2.7 * k, z - 0.6));
  }

  // --------------------------------------------------------------- render --

  /// Draws the whole layer. [lampsOn] switches the glowing meshes to unlit.
  void render(
    SoftwareRenderer3D r,
    Camera3D cam,
    double clock,
    WeatherLight weather,
    LightRig rig,
    SceneQuality q, {
    required bool lampsOn,
    required bool flat,
    required double wind,
  }) {
    final gust = 0.6 + 0.4 * math.sin(clock * 0.37);

    // 1. static meshes
    r.shadowCaster = ShadowCaster.scenery;
    if (set.triCount > 0) r.submitMesh(cam, set, 0, useMeshColors: true);
    if (lit.triCount > 0) {
      r.submitMesh(cam, lit, 0, useMeshColors: true, unlit: lampsOn);
    }

    // 2. instances (trestles, signals, ships, cranes, pines)
    for (final i in _insts) {
      _submitInst(r, cam, i, clock, weather, lampsOn, wind, gust);
    }
    // 3. plants
    final budget = switch (q) {
      SceneQuality.veryLow => 3,
      SceneQuality.low => 8,
      SceneQuality.medium => 20,
      SceneQuality.high => _plants.length,
    };
    r.shadowCaster = ShadowCaster.none;
    final n = math.min(budget, _plants.length);
    for (var k = 0; k < n; k++) {
      _submitInst(r, cam, _plants[k], clock, weather, lampsOn, wind, gust);
    }

    // 4. animals
    if (!q.isLow || !flat) {
      for (final a in _animals) {
        _drawAnimal(r, cam, a, clock, weather);
      }
    }

    // 5. railway: train + smoke
    if (isRailway && _train != null) {
      _drawTrain(r, cam, clock, weather, lampsOn, q);
    }

    // 6. dust devil
    final d = _devil;
    if (d != null && !q.isLow) {
      _drawDevil(r, cam, d, clock, weather, wind);
    }
    r.shadowCaster = ShadowCaster.none;
  }

  void _submitInst(
    SoftwareRenderer3D r,
    Camera3D cam,
    _Inst i,
    double clock,
    WeatherLight weather,
    bool lampsOn,
    double wind,
    double gust,
  ) {
    var rz = 0.0, rx = 0.0, py = i.y, ry = i.ry;
    switch (i.motion) {
      case _Motion.none:
        break;
      case _Motion.sway:
        final w = 1.0 + wind * 6.0 * gust;
        rz = math.sin(clock * (1.5 + wind) + i.phase) * w * i.amp * 1.4;
        rx = math.cos(clock * 1.1 + i.phase * 1.3) * w * i.amp * 0.6;
      case _Motion.ship:
        final k = 0.5 + weather.storm * 1.6 + weather.rain * 0.3;
        rz = math.sin(clock * 0.9 + i.phase) * i.amp * 2.4 * k;
        rx = math.sin(clock * 0.65 + i.phase * 1.7) * i.amp * 1.4 * k;
        py += math.sin(clock * 1.1 + i.phase) * 0.03 * k;
      case _Motion.crane:
        ry += math.sin(clock * 0.3 + i.phase) * (1.5 + wind * 3.0);
    }
    r.submitMesh(
      cam,
      i.mesh,
      0,
      px: i.x,
      py: py,
      pz: i.z,
      rxDeg: rx,
      ryDeg: ry,
      rzDeg: rz,
      sx: i.scale,
      sy: i.scale,
      sz: i.scale,
      useMeshColors: true,
      twoSidedCullOff: i.motion == _Motion.sway,
    );
    final l = i.lit;
    if (l != null) {
      r.submitMesh(
        cam,
        l,
        0,
        px: i.x,
        py: py,
        pz: i.z,
        rxDeg: rx,
        ryDeg: ry,
        rzDeg: rz,
        sx: i.scale,
        sy: i.scale,
        sz: i.scale,
        useMeshColors: true,
        unlit: lampsOn,
      );
    }
  }

  static double _step(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  void _drawAnimal(
    SoftwareRenderer3D r,
    Camera3D cam,
    _Animal a,
    double t,
    WeatherLight weather,
  ) {
    final g = grid;
    final tt = t + a.phase * 13;
    double x = a.x, y;
    var face = 0.0;
    var hop = 0.0;
    MeshData mesh;
    var scale = 1.0;
    switch (a.kind) {
      case _Kind.cow:
        final s = math.sin(tt * 0.045);
        x += a.range * s;
        face = math.cos(tt * 0.045) >= 0 ? 0.0 : 180.0;
        mesh = kAnimalCow;
        scale = 0.78;
        hop = math.sin(tt * 1.3) * 0.006;
      case _Kind.deer:
        final s = math.sin(tt * 0.035);
        x += a.range * s;
        face = math.cos(tt * 0.035) >= 0 ? 0.0 : 180.0;
        mesh = kAnimalDeer;
        scale = 0.95;
      case _Kind.rabbit:
        final cyc = (tt % 7.0) / 7.0;
        final moving = cyc < 0.28;
        final dir = ((tt / 7.0).floor().isEven) ? 1.0 : -1.0;
        final prog = moving ? cyc / 0.28 : 1.0;
        x += a.range * 0.5 * dir * (prog - 0.5);
        if (moving) hop = (math.sin(prog * math.pi * 4)).abs() * 0.22;
        face = dir > 0 ? 0.0 : 180.0;
        mesh = kAnimalRabbit;
        scale = 1.0;
      case _Kind.snake:
        final p = (tt * 0.09) % 2.0;
        final u = p < 1.0 ? p : 2.0 - p;
        x += a.range * (u - 0.5);
        face = p < 1.0 ? 0.0 : 180.0;
        mesh = kSnakeFrames[(tt * 5).floor() % kSnakeFrames.length];
        scale = 1.0;
    }
    y = g.bankHeight(a.side, x, a.z) + hop;
    r.submitMesh(
      cam,
      mesh,
      0,
      px: x,
      py: y,
      pz: a.z,
      ryDeg: face,
      sx: scale,
      sy: scale,
      sz: scale,
      useMeshColors: true,
    );
  }

  void _drawDevil(
    SoftwareRenderer3D r,
    Camera3D cam,
    ({double x0, double x1, double z, int side}) d,
    double t,
    WeatherLight weather,
    double wind,
  ) {
    final g = grid;
    final cycle = 46.0;
    final u = ((t + grid.level.id * 7.0) % cycle) / cycle;
    final life = _step(0.0, 0.12, u) * (1.0 - _step(0.55, 0.68, u));
    if (life <= 0.01 || weather.rain > 0.4) return;
    final cx = d.x0 + (d.x1 - d.x0) * (u / 0.68).clamp(0.0, 1.0);
    final gy = g.bankHeight(d.side, cx, d.z);
    final dust = SceneStyle.blendArgb(SceneStyle.sand, 0xFF6E5136, 0.25);
    const n = 9;
    for (var i = 0; i < n; i++) {
      final k = i / (n - 1);
      final ang = t * 5.5 + k * 7.0;
      final rad = (0.08 + 0.4 * k) * life;
      final s = (0.2 + 0.5 * k) * life;
      final a = ((1.0 - k * 0.65) * 0.55 * life * 255).round().clamp(0, 255);
      r.submitMesh(
        cam,
        kPuffMesh,
        (a << 24) | (dust & 0xFFFFFF),
        px: cx + math.cos(ang) * rad,
        py: gy + 0.1 + k * 2.1 * life,
        pz: d.z + math.sin(ang) * rad * 0.6,
        sx: s,
        sy: s * 0.8,
        sz: s,
        rzDeg: ang * 20,
      );
    }
  }

  // -------------------------------------------------------------- train ---

  static const double _cycle = 84.0;
  static const double _trainScale = 0.85;

  /// (x position of the locomotive nose reference, direction sign, speed 0..1,
  /// visible) of the train at time [t].
  ({double x, int side, double speed, bool visible}) _trainState(double t) {
    final g = grid;
    // Starts parked so the first screen already shows the train.
    final tt = t + 20.0;
    final n = (tt / _cycle).floor();
    final u = (tt % _cycle);
    final side = n.isEven ? 1 : -1;
    final lip = g.bankEdge(side, _railZ);
    // Parking spot: loco centre ~7.5u behind the lip so the whole train sits
    // on screen; the train enters/leaves from the far end of the line.
    final park = lip + side * 5.2;
    final away = lip + side * 40.0;
    double pos;
    var speed = 0.0;
    if (u < 18.0) {
      // arriving: ease out of the far end
      final k = 1.0 - u / 18.0;
      pos = park + (away - park) * k * k;
      speed = k;
    } else if (u < 54.0) {
      pos = park;
    } else if (u < 72.0) {
      final k = (u - 54.0) / 18.0;
      pos = park + (away - park) * k * k;
      speed = k;
    } else {
      pos = away;
      return (x: pos, side: side, speed: 0.0, visible: false);
    }
    return (x: pos, side: side, speed: speed, visible: true);
  }

  /// True shortly before the train departs (for the whistle).
  bool whistleDue(double t) {
    final u = (t + 20.0) % _cycle;
    return isRailway && u > 52.0 && u < 52.4;
  }

  void _drawTrain(
    SoftwareRenderer3D r,
    Camera3D cam,
    double t,
    WeatherLight weather,
    bool lampsOn,
    SceneQuality q,
  ) {
    final s = _trainState(t);
    if (!s.visible) return;
    final y = (s.side < 0 ? _railY0 : _railY1) + 0.27;
    // The train is modelled nose-first towards +x; it faces the gorge.
    final ry = s.side < 0 ? 0.0 : 180.0;
    const scale = _trainScale;
    r.shadowCaster = ShadowCaster.none;
    final sway = math.sin(t * 23.0) * 0.004 * s.speed;
    r.submitMesh(
      cam,
      _train!,
      0,
      px: s.x,
      py: y + sway,
      pz: _railZ,
      ryDeg: ry,
      sx: scale,
      sy: scale,
      sz: scale,
      useMeshColors: true,
    );
    r.submitMesh(
      cam,
      _trainLit!,
      0,
      px: s.x,
      py: y + sway,
      pz: _railZ,
      ryDeg: ry,
      sx: scale,
      sy: scale,
      sz: scale,
      useMeshColors: true,
      unlit: true,
    );
    // Chimney smoke: stateless puffs rising and drifting downwind.
    final dir = s.side < 0 ? 1.0 : -1.0;
    final chimX = s.x + dir * 1.55 * scale;
    final chimY = y + 2.42 * scale;
    final puffs = q.isLow ? 6 : 11;
    final rate = 0.2 + s.speed * 0.25;
    final wind = weather.wind;
    final tint = SceneStyle.blendArgb(
      0xFFE8E2D6,
      0xFF6E6A68,
      0.25 + weather.rain * 0.3,
    );
    for (var i = 0; i < puffs; i++) {
      final u = ((t * rate + i / puffs) % 1.0);
      final rise = u * (3.4 + s.speed * 0.8);
      final drift =
          (0.25 + wind * 3.0 + s.speed * 1.4) *
          u *
          2.2 *
          -dir *
          (1.0 + 0.2 * math.sin(i * 1.9));
      final size = (0.16 + 0.75 * u) * (0.8 + 0.3 * math.sin(i * 2.3));
      final a = ((1.0 - u) * (0.2 + 0.7 * _step(0.0, 0.12, u)) * 0.85 * 255)
          .round()
          .clamp(0, 255);
      r.submitMesh(
        cam,
        kPuffMesh,
        (a << 24) | (tint & 0xFFFFFF),
        px: chimX + drift,
        py: chimY + rise,
        pz: _railZ + math.sin(i * 1.7) * 0.15,
        sx: size,
        sy: size * 0.85,
        sz: size,
        rzDeg: i * 40.0 + t * 6,
      );
    }
    // wheel steam while it moves
    if (s.speed > 0.05 && !q.isLow) {
      for (var i = 0; i < 4; i++) {
        final u = ((t * 1.6 + i / 4) % 1.0);
        final a = ((1.0 - u) * 0.5 * s.speed * 255).round().clamp(0, 255);
        r.submitMesh(
          cam,
          kPuffMesh,
          (a << 24) | 0xF0EDE6,
          px: s.x + dir * (0.9 - i * 0.2) * scale - dir * u * 0.8,
          py: y + 0.25 + u * 0.35,
          pz: _railZ + 0.5,
          sx: 0.1 + u * 0.3,
          sy: 0.08 + u * 0.2,
          sz: 0.1 + u * 0.3,
        );
      }
    }
  }

  /// Tinted halos that change with time (signal lamps, beacon, lanterns).
  List<SceneryGlow> dynamicGlows(double t, WeatherLight weather) {
    final out = <SceneryGlow>[];
    if (isRailway) {
      final st = _trainState(t);
      for (var i = 0; i < _signals.length; i++) {
        final p = _signals[i];
        // The signal facing the arriving / leaving train shows red while the
        // train is standing, green while it moves.
        final green = st.speed > 0.05;
        final blink = 0.85 + 0.15 * math.sin(t * 3.0 + i * 2.0);
        out.add(SceneryGlow(p.x, p.y - 0.06, p.z, 0.9, blink, green ? 2 : 1));
      }
      if (st.visible) {
        final dir = st.side < 0 ? 1.0 : -1.0;
        final y = (st.side < 0 ? _railY0 : _railY1) + 0.27 + 1.2 * _trainScale;
        out.add(
          SceneryGlow(st.x + dir * 2.05 * _trainScale, y, _railZ, 2.2, 1.0, 4),
        );
      }
    }
    if (isHarbour) {
      for (var i = 0; i < _shipLanterns.length; i++) {
        final p = _shipLanterns[i];
        final sway = 0.8 + 0.2 * math.sin(t * 2.3 + i * 1.7);
        out.add(SceneryGlow(p.x, p.y, p.z, 1.3, sway, 4));
      }
      final b = _beacon;
      if (b != null) out.add(SceneryGlow(b.x, b.y, b.z, 2.2, 1.0, 3));
    }
    return out;
  }

  /// Lighthouse beam sweeping across the sky (2D overlay, after the 3D
  /// flush). [project] maps a world point to the screen.
  void paintBeam(
    ui.Canvas canvas,
    ui.Size size,
    ui.Offset? Function(Vec3 p) project,
    double t,
    double lamp,
    double pxPerUnit,
    WeatherLight weather,
  ) {
    final b = _beacon;
    if (b == null || lamp < 0.15) return;
    final o = project(b);
    if (o == null) return;
    final ang = t * 0.8;
    final c = math.cos(ang);
    final s = math.sin(ang);
    // c: along the screen x axis; s: towards (+) / away from (-) the viewer.
    final len = (9.0 * c.abs() + 1.0) * pxPerUnit;
    final facing = math.max(0.0, s);
    final fog = (0.35 + weather.rain * 0.4 + weather.fog * 0.25).clamp(
      0.0,
      1.0,
    );
    final alpha = (0.1 + 0.34 * c.abs()) * lamp * (0.5 + fog);
    final dir = c >= 0 ? 1.0 : -1.0;
    final half = (0.5 + 1.2 * (1.0 - c.abs())) * pxPerUnit * 0.55;
    final path = ui.Path()
      ..moveTo(o.dx, o.dy - half * 0.06)
      ..lineTo(o.dx + dir * len, o.dy - half - 0.9 * pxPerUnit * c.abs() * 0.18)
      ..lineTo(o.dx + dir * len, o.dy + half + 0.9 * pxPerUnit * c.abs() * 0.18)
      ..lineTo(o.dx, o.dy + half * 0.06)
      ..close();
    final paint = ui.Paint()
      ..blendMode = ui.BlendMode.plus
      ..shader = ui.Gradient.linear(o, ui.Offset(o.dx + dir * len, o.dy), [
        ui.Color.fromRGBO(255, 244, 200, alpha.clamp(0.0, 0.7)),
        const ui.Color.fromRGBO(255, 244, 200, 0.0),
      ]);
    canvas.drawPath(path, paint);
    if (facing > 0.05) {
      final glare = ui.Paint()
        ..blendMode = ui.BlendMode.plus
        ..shader = ui.Gradient.radial(o, pxPerUnit * (1.2 + 2.6 * facing), [
          ui.Color.fromRGBO(255, 246, 214, 0.55 * facing * lamp),
          const ui.Color.fromRGBO(255, 240, 200, 0.0),
        ]);
      canvas.drawCircle(o, pxPerUnit * (1.2 + 2.6 * facing), glare);
    }
  }
}

/// Small lantern on top of a post (iron cap + glowing glass).
void westLanternHead(PropBrush b, PropBrush lit, double x, double y, double z) {
  b.box(x - 0.08, x + 0.08, y, y + 0.03, z - 0.08, z + 0.08, 0xFF2A2523);
  b.tube(
    [Vec3(x, y + 0.2, z), Vec3(x, y + 0.3, z)],
    [0.1, 0.0],
    4,
    0xFF2A2523,
    caps: true,
  );
  final old = lit.mesh.emissiveLevel;
  lit.mesh.emissiveLevel = 0.9;
  lit.box(
    x - 0.06,
    x + 0.06,
    y + 0.03,
    y + 0.2,
    z - 0.06,
    z + 0.06,
    WestColors.glass,
  );
  lit.mesh.emissiveLevel = old;
}

// Lazily shared instance meshes (see scenery_meshes.dart).
final MeshData buildSignalMesh = buildSignal();
final MeshData buildRailStubMesh = buildRailStub(0.9);
final Map<int, MeshData> _bents = {};
MeshData buildTrestleBentMesh(double height) =>
    _bents.putIfAbsent((height * 4).round(), () => buildTrestleBent(height));
final MeshData buildCraneMesh = buildCrane();
final Map<int, MeshData> _cradles = {};
MeshData buildCradleMesh(double length) =>
    _cradles.putIfAbsent((length * 4).round(), () => buildCradle(length));

final Map<int, (MeshData, MeshData)> _playShips = {};

/// The sailing ship that crosses the channel in the levels with a boat
/// challenge; masts reach [mastTop] above the deck.
(MeshData, MeshData) playShip(double mastTop) => _playShips.putIfAbsent(
  (mastTop * 8).round(),
  () => buildShip(
    length: 6.4,
    beam: 1.8,
    depth: 0.7,
    mastTop: mastTop,
    masts: mastTop > 2.6 ? 3 : 2,
    hull: 0xFF5C3B2A,
  ),
);
