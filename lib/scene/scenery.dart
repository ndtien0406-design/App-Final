// Scenery layer: everything that makes a level's backdrop alive and different
// from the others, drawn behind the bridge plane. Built once per level
// ([SceneryData], cached with the rest of the level) and animated from the
// scene clock ([SceneryData.render]).
//
//  * every biome: swaying grass / pines, wandering animals, dust devils
// Everything stays out of the middle of the view (the bridge span) and the
// quality preset decides how many plants / animals are drawn.
import 'dart:math' as math;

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

enum _Motion { none, sway }

class _Inst {
  _Inst(
    this.mesh,
    this.x,
    this.y,
    this.z, {
    this.scale = 1.0,
    this.motion = _Motion.none,
    this.phase = 0.0,
    this.amp = 1.0,
  });
  final MeshData mesh;
  final double x, y, z, scale, phase, amp;
  final _Motion motion;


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
    this.solid = true,
  });
  final String kind;
  final double x, y, z, r;

  /// Half extents of the ground footprint (axis aligned), 0 when only [r] is known.
  final double rx, rz;

  /// False for tiny, soft things (grass tufts, wandering animals).
  final bool solid;
}

enum _Kind { cow, deer, rabbit, snake }

class _Animal {
  _Animal(this.kind, this.side, this.x, this.z, this.range, this.phase);
  final _Kind kind;
  final int side;
  final double x, z, range, phase;
}

class SceneryData {
  SceneryData(this.grid, this.props) {
    _build();
  }

  final SceneGrid grid;
  final PropsData props;

  final List<_Inst> _insts = [];
  final List<_Animal> _animals = [];

  /// Plant instances in drawing priority (prefix = what low quality draws).
  final List<_Inst> _plants = [];

  /// Dust-devil track (centre x range, z), or null.
  ({double x0, double x1, double z, int side})? _devil;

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


  // ---------------------------------------------------------------- build --

  bool _taken(double x, double z, double r) {
    for (final t in props.taken) {
      if (hypot2d(x - t.$1, z - t.$2) < t.$3 + r) return true;
    }
    for (final a in _used) {
      if (hypot2d(x - a.$1, z - a.$2) < a.$3 + r) return true;
    }
    return false;
  }

  final List<(double, double, double)> _used = [];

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
    _buildPlants(biome);
    _buildAnimals(biome);
    if (biome != 'alpine') {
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
      if (biome == 'alpine') {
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
        final snow = i % 2 == 0;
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

    r.shadowCaster = ShadowCaster.scenery;
    // Instances
    for (final i in _insts) {
      _submitInst(r, cam, i, clock, wind, gust);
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
      _submitInst(r, cam, _plants[k], clock, wind, gust);
    }

    // 4. animals
    if (!q.isLow || !flat) {
      for (final a in _animals) {
        _drawAnimal(r, cam, a, clock, weather);
      }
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
    double wind,
    double gust,
  ) {
    var rz = 0.0, rx = 0.0;
    switch (i.motion) {
      case _Motion.none:
        break;
      case _Motion.sway:
        final w = 1.0 + wind * 6.0 * gust;
        rz = math.sin(clock * (1.5 + wind) + i.phase) * w * i.amp * 1.4;
        rx = math.cos(clock * 1.1 + i.phase * 1.3) * w * i.amp * 0.6;
    }
    r.submitMesh(
      cam,
      i.mesh,
      0,
      px: i.x,
      py: i.y,
      pz: i.z,
      rxDeg: rx,
      rzDeg: rz,
      sx: i.scale,
      sy: i.scale,
      sz: i.scale,
      useMeshColors: true,
      twoSidedCullOff: i.motion == _Motion.sway,
    );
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

}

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
