// Biome-specific placement of the Wild West props from western_props.dart.
import 'dart:math' as math;
import 'dart:ui' show Size;

import '../core/models.dart' show hypot2d;
import 'math3d.dart';
import 'mesh_data.dart';
import 'scene_style.dart';
import 'quarry_scene.dart' show EditView;
import 'terrain_gen.dart';
import 'western_props.dart';

typedef PropAt = Vec3 Function(int side, double out, double z);
typedef PropBlocked = bool Function(Vec3 p, double radius);

/// Fills the Wild West meshes of [PropsData]. Everything is deterministic in
/// the level id (same layout every run) and is clear of the road, the tower,
/// the windmill and the goal flag via [blocked].
List<Vec3> buildWesternProps(
  SceneGrid g,
  BiomeLook look, {
  required MeshData town,
  required MeshData townLit,
  required MeshData camp,
  required MeshData lit,
  required MeshData cactus,
  required MeshData bush,
  required MeshData post,
  required PropAt at,
  required PropBlocked blocked,
  required Vec3 mill,
  List<(double, double, double)>? takenOut,
}) {
  final biome = g.level.biome;
  final id = g.level.id.toDouble();
  final taken = takenOut ?? <(double, double, double)>[];
  final campfires = <Vec3>[];

  bool free(Vec3 p, double r) {
    if (blocked(p, r)) return false;
    if (g.onBed(p.x, p.z, r)) return false;
    for (final t in taken) {
      if (hypot2d(p.x - t.$1, p.z - t.$2) < t.$3 + r) return false;
    }
    return true;
  }

  // Finds a free spot on [side] within the given band; null if none.
  Vec3? spot(
    int side,
    double outLo,
    double outHi,
    double zLo,
    double zHi,
    double r,
    num salt, [
    bool Function(Vec3 p)? accept,
  ]) {
    for (var k = 0; k < (accept == null ? 40 : 160); k++) {
      final seed = asFloat32(id * 17 + salt * 3.1 + k * 1.9);
      final out = outLo + (outHi - outLo) * terrainNoise(seed, 1.0);
      final z = zLo + (zHi - zLo) * terrainNoise(seed, 2.0);
      final p = at(side, out, z);
      if (!free(p, r)) continue;
      if (accept != null && !accept(p)) continue;
      taken.add((p.x, p.z, r));
      return p;
    }
    return null;
  }

  // Campfires must be seen clearly in the flat side-on build view: beside the
  // bridge area, between the top HUD / telegraph and the bottom tray, ABOVE
  // the bank section (a fire below the road line would be hidden by the
  // cut rock) and away from the car that waits at the start of the road.
  final editView = EditView(g, const Size(1220, 550));
  final carX = g.x(g.spawn);
  bool fireVisible(Vec3 p) {
    final s = editView.project(Vec3(p.x, p.y + 0.3, p.z));
    final nx = s.dx / 1220, ny = s.dy / 550;
    return ny >= 0.30 &&
        ny <= 0.70 &&
        (nx <= 0.27 || nx >= 0.73) &&
        nx >= 0.10 &&
        nx <= 0.90 &&
        p.y >= g.roadHeight(p.x) + 0.12 &&
        (p.x - carX).abs() > 3.0;
  }

  bool fireVisibleLoose(Vec3 p) {
    final s = editView.project(Vec3(p.x, p.y + 0.3, p.z));
    final nx = s.dx / 1220, ny = s.dy / 550;
    return ny >= 0.26 &&
        ny <= 0.76 &&
        (nx <= 0.32 || nx >= 0.68) &&
        nx >= 0.03 &&
        nx <= 0.97 &&
        p.y >= g.roadHeight(p.x) + 0.05 &&
        (p.x - carX).abs() > 2.0;
  }

  PropBrush brush(MeshData m, Vec3 o, double yaw, [double scale = 1.0]) =>
      PropBrush(m, o, yaw: yaw, scale: scale);

  double yawFor(double salt, [double spread = 0.5]) =>
      (terrainNoise(id + salt, 4.0) - 0.5) * spread * 2;

  final sideA = g.level.id.isEven ? -1 : 1; // town / camp side
  final sideB = -sideA;

  // --- Far frontier town -------------------------------------------------
  final kinds = switch (biome) {
    'sunset' => const [0, 3],
    'alpine' => const [1, 3],
    _ => const [0, 1, 2, 3],
  };
  var townCount = 0;
  for (var i = 0; i < kinds.length; i++) {
    final z = -14.2 - 1.2 * (i % 2);
    final out = 4.6 + i * 3.7;
    final p = at(sideA, out, z);
    if (!free(p, 1.9)) continue;
    taken.add((p.x, p.z, 1.9));
    var y = p.y;
    for (final dx in [-1.4, 1.4]) {
      y = math.max(y, g.bankHeight(sideA, p.x + dx, z));
    }
    final o = Vec3(p.x, y - 0.1, p.z);
    final lamps = !(biome == 'sunset' && i == 1);
    westBuilding(
      brush(town, o, yawFor(i + 1.0, 0.12)),
      brush(townLit, o, yawFor(i + 1.0, 0.12)),
      kinds[i],
      id + i,
      lamps: lamps,
    );
    townCount++;
  }
  if (townCount > 0 && biome != 'alpine') {
    final p = spot(
      sideA,
      3.2 + townCount * 3.7,
      6 + townCount * 3.7,
      -17.5,
      -15.0,
      1.3,
      70,
    );
    if (p != null) {
      westWaterTower(brush(town, Vec3(p.x, p.y, p.z), 0.0, 0.85));
    }
  }
  // Flag + lamp posts + signpost on the town street
  if (townCount > 0) {
    final p = at(sideA, 3.2, -12.6);
    if (free(p, 0.4)) {
      taken.add((p.x, p.z, 0.4));
      westFlag(brush(town, p, 0.0), 2.6, WestColors.rag, id);
    }
    final q = at(sideA, 3.6 + townCount * 3.4, -12.2);
    if (free(q, 0.4)) {
      taken.add((q.x, q.z, 0.4));
      westLanternPost(brush(town, q, 0.0), brush(townLit, q, 0.0), 1.5);
    }
  }

  // --- Windmill extras (tail vane, platform, pump rod) --------------------
  final millBase = g.bankHeight(1, mill.x, mill.z - 0.37);
  westWindmillExtras(brush(camp, mill, 0.0), mill.y - millBase);

  // --- Telegraph insulators (same pole positions as the poles) ------------
  const lineZ = -2.45;
  for (final side in [-1, 1]) {
    for (var k = 0; k < 4; k++) {
      final px = side < 0 ? g.left - 4.6 - k * 4.6 : g.right + 6.4 + k * 4.6;
      final py = g.bankHeight(side, px, lineZ);
      final b = brush(camp, Vec3(px, py, lineZ), 0.0);
      for (final dz in [-0.36, 0.36]) {
        b.box(-0.035, 0.035, 2.4, 2.5, dz - 0.035, dz + 0.035, WestColors.sage);
      }
      b.stick(
        const Vec3(0.0, 1.6, 0.0),
        const Vec3(0.0, 2.35, 0.3),
        0.02,
        WestColors.woodDark,
        sides: 3,
      );
      b.stick(
        const Vec3(0.0, 1.6, 0.0),
        const Vec3(0.0, 2.35, -0.3),
        0.02,
        WestColors.woodDark,
        sides: 3,
      );
    }
  }

  // --- Cactus / bush variety ----------------------------------------------
  if (look.cacti > 0) {
    for (var i = 0; i < 3; i++) {
      final p = spot(i.isEven ? -1 : 1, 2.5, 12, -18, -3.5, 0.5, 100 + i);
      if (p == null) continue;
      final seed = id * 7 + i;
      if (i == 0) {
        // ocotillo: whip-like stems fanning from the ground
        for (var k = 0; k < 6; k++) {
          final a = seed + k * 1.1;
          final lean = 0.18 + 0.12 * terrainNoise(seed, k.toDouble());
          final h = 1.2 + 0.7 * terrainNoise(seed, k + 4.0);
          cactus.tube(
            [
              Vec3(p.x, p.y - 0.05, p.z),
              Vec3(
                p.x + math.cos(a) * lean * h * 0.5,
                p.y + h * 0.5,
                p.z + math.sin(a) * lean * h * 0.5,
              ),
              Vec3(
                p.x + math.cos(a) * lean * h,
                p.y + h,
                p.z + math.sin(a) * lean * h,
              ),
            ],
            [0.03, 0.022, 0.0],
            3,
          );
        }
      } else if (i == 1) {
        // organ-pipe cactus: three ribbed columns
        for (var k = 0; k < 3; k++) {
          final h = 1.1 + 0.5 * k;
          final dx = (k - 1) * 0.16;
          cactus.tube(
            [
              Vec3(p.x + dx, p.y - 0.05, p.z),
              Vec3(p.x + dx, p.y + h, p.z),
              Vec3(p.x + dx, p.y + h + 0.1, p.z),
            ],
            [0.075, 0.07, 0.0],
            6,
            rib: 0.2,
          );
        }
      } else {
        // dry thorn bush ("bụi gai"): spiky ball of stems
        for (var k = 0; k < 40; k++) {
          final a = seed + k * 2.4;
          final up = 0.25 + 0.75 * terrainNoise(seed, k.toDouble());
          final len = 0.34 + 0.2 * terrainNoise(seed, k + 9.0);
          bush.tube(
            [
              Vec3(p.x, p.y + 0.05, p.z),
              Vec3(
                p.x + math.cos(a) * len * (1 - up * 0.5),
                p.y + 0.05 + len * up,
                p.z + math.sin(a) * len * (1 - up * 0.5),
              ),
            ],
            [0.02, 0.0],
            3,
          );
        }
      }
    }
  }

  // --- Biome set dressing ---------------------------------------------------
  void crateStack(Vec3 p, double salt) {
    final b = brush(camp, p, yawFor(salt, 0.8));
    westCrate(b, 0, 0, -0.05, 0.22, WestColors.plank);
    westCrate(b, 0.5, 0.1, -0.05, 0.17, WestColors.plankPale);
    westCrate(b, 0.05, 0.02, 0.35, 0.16, WestColors.wood);
    westBarrel(b, -0.55, 0.15, -0.05, 0.17, WestColors.wood);
  }

  void barrels(Vec3 p, double salt) {
    final b = brush(camp, p, yawFor(salt, 1.0));
    westBarrel(b, 0, 0, -0.05, 0.19, WestColors.wood);
    westBarrel(b, 0.42, 0.08, -0.05, 0.17, WestColors.weathered);
    westBarrel(b, 0.2, -0.38, -0.05, 0.17, WestColors.rust);
  }

  void tnt(Vec3 p, double salt) {
    final b = brush(camp, p, yawFor(salt, 0.8));
    westTnt(b, 0, 0, -0.05, 0.2);
    westTnt(b, 0.5, 0.05, -0.05, 0.2);
    westTnt(b, 0.25, 0.0, 0.3, 0.18);
  }

  void hay(Vec3 p, double salt) {
    final b = brush(camp, p, yawFor(salt, 1.2));
    westHaystack(b, 0, 0, 0.0, 0.5);
    westBale(b, 0.95, 0.1, -0.05, 0.25);
    westBale(b, 0.95, 0.1, 0.2, 0.25);
    westBale(b, 0.7, -0.5, -0.05, 0.25);
  }

  void sign(Vec3 p, double salt) {
    final b = brush(camp, p, yawFor(salt, 0.5));
    westSignpost(b, 1.35, id + salt);
    westWanted(b, 0.0, 0.62, 0.0, 0.22);
  }

  void wantedBoard(Vec3 p, double salt) {
    final b = brush(camp, p, yawFor(salt, 0.4));
    for (final x in [-0.3, 0.3]) {
      b.stick(Vec3(x, -0.1, 0), Vec3(x, 1.1, 0), 0.04, WestColors.woodDark);
    }
    b.box(-0.38, 0.38, 0.45, 1.0, 0.0, 0.04, WestColors.plankPale);
    westWanted(b, -0.17, 0.74, 0.04, 0.22);
    westWanted(b, 0.17, 0.72, 0.04, 0.2);
  }

  void fenceRun(Vec3 p, double salt) {
    final b = brush(camp, p, yawFor(salt, 0.5));
    const n = 5;
    for (var i = 0; i <= n; i++) {
      final lean = (terrainNoise(id + salt, i.toDouble()) - 0.5) * 0.1;
      b.stick(
        Vec3(i * 0.8, -0.2, 0),
        Vec3(i * 0.8 + lean, 0.72, 0),
        0.04,
        WestColors.woodDark,
      );
    }
    for (var i = 0; i < n; i++) {
      if (i == 3) {
        b.stick(
          Vec3(i * 0.8, 0.55, 0.02),
          Vec3((i + 1) * 0.8, 0.28, 0.1),
          0.03,
          WestColors.wood,
        );
        continue;
      }
      for (final h in [0.3, 0.55]) {
        b.stick(
          Vec3(i * 0.8, h, 0.04),
          Vec3((i + 1) * 0.8, h + 0.02, 0.04),
          0.03,
          WestColors.wood,
        );
      }
    }
    // bull skull nailed on the end post
    westBullSkull(brush(camp, b.p(0.0, 0.62, 0.06), b.yaw, 0.7), id + salt);
  }

  void campfire(Vec3 p, double salt, {bool tipi = false}) {
    final b = brush(camp, p, yawFor(salt, 0.6));
    final l = brush(lit, p, yawFor(salt, 0.6));
    westCampfire(b, l);
    campfires.add(p);
    // log seats
    for (final s in [-1.0, 1.0]) {
      b.stick(
        Vec3(s * 0.75, 0.1, 0.35),
        Vec3(s * 0.75, 0.1, -0.3),
        0.08,
        WestColors.wood,
        sides: 5,
      );
    }
    if (tipi) {
      for (final o in [(1.1, 1.0), (-0.2, -1.5)]) {
        final t = b.p(o.$1, 0.0, o.$2);
        westTorch(brush(camp, t, 0.0), brush(lit, t, 0.0), 1.1);
      }
      westTipi(brush(camp, b.p(-1.7, 0.0, -0.9), b.yaw + 0.3), 0.62, 1.7);
      westTipi(brush(camp, b.p(1.8, 0.0, -1.1), b.yaw - 0.4), 0.5, 1.4);
    } else {
      westAFrameTent(
        brush(camp, b.p(-1.6, 0.0, -0.8), b.yaw + 0.35),
        1.2,
        1.4,
        0.9,
      );
    }
  }

  void torches(Vec3 p, double salt) {
    westTorch(brush(camp, p, 0.0), brush(lit, p, 0.0), 1.25);
    final side = p.x > g.right ? 1 : -1;
    final x = p.x + 0.9;
    final q = Vec3(x, g.bankHeight(side, x, p.z + 0.25), p.z + 0.25);
    westTorch(brush(camp, q, 0.0), brush(lit, q, 0.0), 1.15);
  }

  void deadTree(Vec3 p, double seed) {
    final h = 1.5 + 0.7 * terrainNoise(seed, 1.0);
    final lean = (terrainNoise(seed, 2.0) - 0.5) * 0.4;
    post.tube(
      [
        Vec3(p.x, p.y - 0.1, p.z),
        Vec3(p.x + lean * 0.5, p.y + h * 0.5, p.z),
        Vec3(p.x + lean, p.y + h, p.z),
      ],
      [0.1, 0.07, 0.025],
      5,
    );
    for (var k = 0; k < 3; k++) {
      final a = seed + k * 2.2;
      final y0 = p.y + h * (0.45 + 0.17 * k);
      final len = 0.5 - k * 0.09;
      post.tube(
        [
          Vec3(p.x + lean * (0.5 + 0.17 * k), y0, p.z),
          Vec3(
            p.x + lean * 0.9 + math.cos(a) * len * 0.6,
            y0 + len * 0.45,
            p.z + math.sin(a) * len * 0.6,
          ),
          Vec3(
            p.x + lean * 0.9 + math.cos(a) * len,
            y0 + len * 0.9,
            p.z + math.sin(a) * len,
          ),
        ],
        [0.035, 0.025, 0.0],
        3,
      );
    }
  }

  void flagPole(Vec3 p, double salt, int color) =>
      westFlag(brush(camp, p, yawFor(salt, 0.6)), 2.1, color, id + salt);

  Vec3? s0;
  switch (biome) {
    case 'sunset':
      // desert / ghost town: tipi camp, bones, TNT, rag flags, dead trees
      s0 =
          spot(sideB, 2.0, 12, -10, -2.8, 1.9, 1, fireVisible) ??
          spot(sideA, 2.0, 12, -10, -2.8, 1.9, 1, fireVisible) ??
          spot(sideB, 1.5, 14, -13, -1.6, 1.9, 1, fireVisibleLoose) ??
          spot(sideA, 1.5, 14, -13, -1.6, 1.9, 1, fireVisibleLoose);
      if (s0 != null) campfire(s0, 1, tipi: true);
      for (var i = 0; i < 2; i++) {
        s0 = spot(i.isEven ? -1 : 1, 3, 13, -16, -4, 0.5, 10 + i);
        if (s0 != null) {
          westBullSkull(brush(camp, s0, yawFor(10.0 + i, 3.0)), id + i);
        }
      }
      s0 = spot(sideA, 4, 11, -12.5, -8.5, 1.0, 12);
      if (s0 != null) westRibcage(brush(camp, s0, yawFor(12, 3.0)), id);
      s0 = spot(sideB, 3, 9, -14, -11, 1.0, 13);
      if (s0 != null) tnt(s0, 13);
      s0 = spot(sideA, 2.2, 5, -3.6, -2.9, 0.8, 14);
      if (s0 != null) barrels(s0, 14);
      s0 = spot(sideB, 1.8, 3.2, -3.4, -2.9, 0.6, 15);
      if (s0 != null) sign(s0, 15);
      s0 = spot(sideA, 5, 10, -11, -6, 0.9, 16);
      if (s0 != null) wantedBoard(s0, 16);
      s0 = spot(sideA, 9, 13, -9, -6, 1.6, 17);
      if (s0 != null) {
        westWagon(brush(camp, s0, yawFor(17, 0.8)), covered: false);
      }
      for (var i = 0; i < 2; i++) {
        s0 = spot(i.isEven ? sideA : sideB, 5, 13, -17, -7, 0.7, 20 + i);
        if (s0 != null) flagPole(s0, 20 + i.toDouble(), WestColors.rag);
      }
      for (var i = 0; i < 2; i++) {
        s0 = spot(i.isEven ? 1 : -1, 6, 14, -18, -4, 0.7, 30 + i);
        if (s0 != null) deadTree(s0, id * 3 + i);
      }
    case 'alpine':
      // mining camp: shaft entrance, rails + cart, TNT, lanterns, torches
      s0 = spot(sideB, 5.5, 8.5, -12.5, -9.0, 2.2, 41);
      if (s0 != null) {
        const yaw = 0.0;
        westMineEntrance(brush(camp, s0, yaw), brush(lit, s0, yaw));
        final ra = g.bankHeight(sideB, s0.x - 1.7, s0.z + 1.2);
        final rb = g.bankHeight(sideB, s0.x + 1.7, s0.z + 1.2);
        final rb0 = Vec3(s0.x, math.min(ra, rb), s0.z + 1.2);
        westRail(brush(camp, rb0, 0.0), 3.4, (t) => ra + (rb - ra) * t - rb0.y);
        final cartT = 0.62;
        westMineCart(
          brush(
            camp,
            Vec3(
              s0.x - 1.7 + 3.4 * cartT,
              ra + (rb - ra) * cartT + 0.04,
              s0.z + 1.2,
            ),
            0.0,
          ),
        );
      }
      s0 = spot(sideA, 3.4, 8, -9.5, -6.0, 1.6, 42);
      if (s0 != null) tnt(s0, 42);
      s0 = spot(sideA, 3.4, 8, -13, -10, 1.0, 43);
      if (s0 != null) crateStack(s0, 43);
      s0 = spot(sideB, 2.2, 6, -9, -3.6, 0.6, 44);
      if (s0 != null) {
        westLanternPost(brush(camp, s0, 0.0), brush(lit, s0, 0.0), 1.6);
      }
      s0 = spot(sideA, 2.2, 6, -9, -3.6, 0.6, 45);
      if (s0 != null) torches(s0, 45);
      s0 = spot(sideB, 1.8, 3.2, -9.6, -7.0, 0.6, 46);
      if (s0 != null) sign(s0, 46);
      s0 = spot(sideA, 2.5, 6, -6.5, -5.0, 0.9, 47);
      if (s0 != null) barrels(s0, 47);
      s0 = spot(sideA, 6, 12, -16, -12, 0.6, 48);
      if (s0 != null) flagPole(s0, 48, WestColors.brick);
      s0 = spot(sideB, 9, 14, -8, -5, 1.0, 49);
      if (s0 != null) deadTree(s0, id * 5);
    default:
      // sunny frontier: wagon, hay, crates, fence, camp, signs, lantern
      s0 = spot(sideB, 3.4, 7, -10.5, -6.5, 1.8, 61);
      if (s0 != null) {
        westWagon(brush(camp, s0, yawFor(61, 0.7)), covered: true);
      }
      s0 = spot(sideA, 3.2, 7, -10.5, -6.5, 1.2, 62);
      if (s0 != null) hay(s0, 62);
      s0 = spot(sideA, 2.2, 5, -4.0, -3.0, 1.0, 63);
      if (s0 != null) crateStack(s0, 63);
      s0 = spot(sideB, 2.0, 4.5, -3.6, -2.9, 0.8, 64);
      if (s0 != null) barrels(s0, 64);
      s0 = spot(sideB, 1.8, 3.2, -9.6, -7.0, 0.6, 65);
      if (s0 != null) sign(s0, 65);
      s0 = spot(sideA, 8, 12, -9.5, -5.5, 1.5, 66);
      if (s0 != null) fenceRun(s0, 66);
      s0 =
          spot(sideB, 2.0, 12, -10, -2.8, 1.7, 67, fireVisible) ??
          spot(sideA, 2.0, 12, -10, -2.8, 1.7, 67, fireVisible) ??
          spot(sideB, 1.5, 14, -13, -1.6, 1.7, 67, fireVisibleLoose) ??
          spot(sideA, 1.5, 14, -13, -1.6, 1.7, 67, fireVisibleLoose);
      if (s0 != null) campfire(s0, 67);
      s0 = spot(sideB, 2.6, 6, -9, -3.6, 0.6, 68);
      if (s0 != null) {
        westLanternPost(brush(camp, s0, 0.0), brush(lit, s0, 0.0), 1.6);
      }
      s0 = spot(sideA, 4, 8, -14, -11, 0.9, 69);
      if (s0 != null) wantedBoard(s0, 69);
      s0 = spot(sideB, 8, 13, -17, -14, 0.9, 70);
      if (s0 != null) {
        westRibcage(brush(camp, s0, yawFor(70, 3.0)), id);
      }
      s0 = spot(sideA, 5, 12, -18, -12, 0.6, 71);
      if (s0 != null) flagPole(s0, 71, WestColors.rag);
  }

  // --- Per-level set dressing: every level gets its own cluster so the
  // backdrops stop repeating (corrals, boneyards, wagon trains, camps...).
  void put(
    int side,
    double outLo,
    double outHi,
    double zLo,
    double zHi,
    double r,
    int salt,
    void Function(Vec3 p, double salt) build,
  ) {
    final p = spot(side, outLo, outHi, zLo, zHi, r, 300 + salt);
    if (p != null) build(p, 300.0 + salt);
  }

  void tent(Vec3 p, double salt) =>
      westAFrameTent(brush(camp, p, yawFor(salt, 0.6)), 1.2, 1.4, 0.9);
  void tipiOne(Vec3 p, double salt) =>
      westTipi(brush(camp, p, yawFor(salt, 0.6)), 0.62, 1.7);
  void skull(Vec3 p, double salt) =>
      westBullSkull(brush(camp, p, yawFor(salt, 3.0)), id + salt);
  void ribs(Vec3 p, double salt) =>
      westRibcage(brush(camp, p, yawFor(salt, 3.0)), id + salt);
  void wagon(
    Vec3 p,
    double salt, {
    bool covered = true,
    bool hayLoad = false,
  }) => westWagon(
    brush(camp, p, yawFor(salt, 0.8)),
    covered: covered,
    hayLoad: hayLoad,
  );
  void cart(Vec3 p, double salt) =>
      westMineCart(brush(camp, p, yawFor(salt, 0.8)));
  void lantern(Vec3 p, double salt) =>
      westLanternPost(brush(camp, p, 0.0), brush(lit, p, 0.0), 1.6);
  void dead(Vec3 p, double salt) => deadTree(p, id * 3 + salt);

  switch (g.level.id) {
    case 1: // sunny ranch: corral, hay, cattle brand
      put(sideB, 6, 14, -12, -6, 1.6, 1, fenceRun);
      put(sideB, 6, 14, -9, -4.5, 1.6, 2, (p, s) => fenceRun(p, s + 1));
      put(sideA, 12, 18, -9, -5, 1.2, 3, hay);
      put(sideB, 12, 17, -8, -4, 0.8, 4, barrels);
      put(sideA, 9, 14, -5.5, -3.6, 0.7, 5, sign);
    case 2: // ghost town: wreck, bones, dead trees
      put(
        sideB,
        6,
        12,
        -8.5,
        -5,
        1.8,
        1,
        (p, s) => wagon(p, s, covered: false),
      );
      put(sideB, 12, 17, -9, -4, 1.0, 2, ribs);
      put(sideA, 9, 15, -6, -3.4, 0.6, 3, skull);
      put(sideB, 13, 18, -12, -6, 0.6, 4, dead);
      put(sideA, 14, 19, -12, -8, 0.6, 5, dead);
      put(sideB, 8, 12, -13, -10, 1.2, 6, tnt);
    case 3: // ranch camp near the suspension towers
      put(sideB, 7, 13, -10, -6, 1.2, 1, hay);
      put(sideA, 10, 15, -9, -5, 1.0, 2, tent);
      put(sideB, 13, 18, -9, -5, 1.0, 3, crateStack);
      put(sideA, 15, 19, -6, -3.5, 0.6, 4, lantern);
    case 4: // tipi village around the island pier
      put(sideA, 7, 12, -10, -6, 1.3, 1, tipiOne);
      put(sideA, 11, 16, -11, -7, 1.3, 2, tipiOne);
      put(sideB, 10, 15, -8, -4, 0.8, 3, skull);
      put(sideB, 14, 19, -11, -6, 0.6, 4, dead);
      put(sideA, 15, 19, -7, -4, 0.8, 5, barrels);
    case 5: // mining camp in the rain
      put(sideA, 9, 15, -10, -6, 1.2, 1, tent);
      put(sideB, 12, 17, -10, -6, 0.9, 2, crateStack);
      put(sideA, 14, 19, -6, -3.5, 0.7, 3, torches);
      put(sideB, 15, 19, -12, -8, 1.0, 4, tnt);
    case 6: // alpine tents + camp
      put(sideB, 6, 12, -9, -5.5, 1.2, 1, tent);
      put(sideA, 8, 14, -10, -6, 1.2, 2, tent);
      put(sideA, 13, 18, -8, -4.5, 0.9, 3, barrels);
      put(sideB, 12, 17, -6, -3.6, 0.7, 4, lantern);
    case 7: // wagon train
      put(sideA, 6, 12, -8, -5, 1.8, 1, (p, s) => wagon(p, s, hayLoad: true));
      put(sideA, 12, 18, -10, -6, 1.8, 2, wagon);
      put(sideB, 9, 15, -8, -5, 1.2, 3, hay);
      put(sideB, 13, 18, -7, -4, 0.8, 4, crateStack);
    case 8: // river landing
      put(sideA, 6, 12, -7, -4.5, 0.9, 1, barrels);
      put(sideB, 6, 12, -8, -5, 1.0, 2, crateStack);
      put(sideA, 11, 16, -10, -6, 1.0, 3, tent);
      put(sideB, 12, 17, -5.5, -3.6, 0.6, 4, lantern);
    case 9: // boneyard town
      put(sideB, 6, 12, -9, -5, 1.0, 1, ribs);
      put(sideB, 11, 16, -8, -4, 0.7, 2, skull);
      put(sideA, 7, 13, -7, -4, 0.7, 3, skull);
      put(sideA, 13, 18, -12, -7, 0.6, 4, dead);
      put(sideB, 14, 19, -12, -7, 0.6, 5, dead);
      put(sideB, 17, 20, -8, -4, 0.9, 6, wantedBoard);
    case 10: // snow-pass mine depot
      put(sideA, 8, 14, -9, -6, 0.9, 1, cart);
      put(sideB, 8, 14, -10, -6, 1.2, 2, tent);
      put(sideB, 13, 18, -7, -4, 0.9, 3, tnt);
      put(sideA, 13, 18, -6.5, -3.6, 0.7, 4, torches);
    case 11: // railway siding
      put(sideB, 8, 14, -4.8, -3.4, 0.9, 1, crateStack);
      put(sideB, 14, 19, -5.5, -3.6, 0.9, 2, barrels);
      put(sideA, 15, 20, -5.0, -3.4, 0.9, 3, hay);
  }
  return campfires;
}
