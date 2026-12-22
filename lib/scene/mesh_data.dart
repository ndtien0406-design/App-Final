// Packed meshes and procedural geometry.
import 'dart:math' as math;
import 'dart:typed_data';
import 'math3d.dart';

const double kTau = 2 * math.pi;

final _float32 = Float32List(1);

double asFloat32(double value) {
  _float32[0] = value;
  return _float32[0];
}

final _noiseX = asFloat32(12.9898);
final _noiseY = asFloat32(78.233);

double terrainNoise(double a, double b) {
  // Keep this scenery hash in Float32 at each step. A double-precision
  // version decorrelates the hash and moves objects to different locations.
  final angle = asFloat32(
    asFloat32(asFloat32(a) * _noiseX) + asFloat32(asFloat32(b) * _noiseY),
  );
  final v = asFloat32(asFloat32(math.sin(angle)) * 43758.546875);
  return v - v.floorToDouble();
}

class Ico {
  Ico._();

  static final List<(List<Vec3>, List<List<int>>)> levels = _build();

  static Vec3 _unit(Vec3 p) {
    final l = math.sqrt(p.x * p.x + p.y * p.y + p.z * p.z);
    return Vec3(p.x / l, p.y / l, p.z / l);
  }

  static List<(List<Vec3>, List<List<int>>)> _build() {
    final t = (1 + math.sqrt(5.0)) / 2;
    final base = [
      Vec3(-1, t, 0),
      Vec3(1, t, 0),
      Vec3(-1, -t, 0),
      Vec3(1, -t, 0),
      Vec3(0, -1, t),
      Vec3(0, 1, t),
      Vec3(0, -1, -t),
      Vec3(0, 1, -t),
      Vec3(t, 0, -1),
      Vec3(t, 0, 1),
      Vec3(-t, 0, -1),
      Vec3(-t, 0, 1),
    ].map(_unit).toList();

    final faces = <List<int>>[
      [0, 11, 5],
      [0, 5, 1],
      [0, 1, 7],
      [0, 7, 10],
      [0, 10, 11],
      [1, 5, 9],
      [5, 11, 4],
      [11, 10, 2],
      [10, 7, 6],
      [7, 1, 8],
      [3, 9, 4],
      [3, 4, 2],
      [3, 2, 6],
      [3, 6, 8],
      [3, 8, 9],
      [4, 9, 5],
      [2, 4, 11],
      [6, 2, 10],
      [8, 6, 7],
      [9, 8, 1],
    ];

    final verts = [...base];
    final cache = <int, int>{};
    int mid(int a, int b) {
      final key = a < b ? a * 100000 + b : b * 100000 + a;
      return cache.putIfAbsent(key, () {
        final p = verts[a];
        final q = verts[b];
        verts.add(
          _unit(Vec3((p.x + q.x) / 2, (p.y + q.y) / 2, (p.z + q.z) / 2)),
        );
        return verts.length - 1;
      });
    }

    final fine = <List<int>>[];
    for (final f in faces) {
      final ab = mid(f[0], f[1]);
      final bc = mid(f[1], f[2]);
      final ca = mid(f[2], f[0]);
      fine.add([f[0], ab, ca]);
      fine.add([f[1], bc, ab]);
      fine.add([f[2], ca, bc]);
      fine.add([ab, bc, ca]);
    }
    return [(base, faces), (verts, fine)];
  }
}

/// Flat-shaded triangle mesh with packed Float32List buffers for fast CPU->Canvas rendering.
class MeshData {
  static final _shadowReceivers = Expando<MeshData>();
  static final _waterShadowReceivers = Expando<MeshData>();
  final List<double> _posList = <double>[];
  final List<double> _nrmList = <double>[];
  final List<int> _colList = <int>[];

  Float32List? _packedPos;
  Float32List? _packedNrm;
  Int32List? _packedCol;

  // Optional glow ("emissive") data. Nothing renders it yet; see
  // docs/props-emissive.md. Per-triangle intensities are allocated lazily the
  // first time a triangle is added with [emissiveLevel] > 0, so ordinary
  // meshes pay no memory for it.
  List<double>? _emisList;
  Float32List? _packedEmis;

  /// Brush for per-triangle glow (0..1). Every triangle added while this is
  /// above zero glows with that intensity; set it back to 0 to stop.
  double emissiveLevel = 0.0;

  /// Mesh-wide glow intensity 0..1 added on top of the per-triangle values
  /// (for meshes that are entirely a light source, e.g. a flame).
  double meshEmissive = 0.0;

  /// Glow tint (ARGB) used for this mesh's emissive triangles. Warm lamp
  /// light by default. A triangle's own colour is used when this is 0.
  int emissiveColor = 0xFFFFC266;

  /// True when any triangle of this mesh glows.
  bool get hasEmissive => meshEmissive > 0.0 || _emisList != null;

  /// Final glow intensity (0..1) of one triangle.
  double emissiveAt(int triangle) {
    final per = _emisList == null ? 0.0 : _emisList![triangle];
    return math.min(1.0, per + meshEmissive);
  }

  /// Per-triangle glow intensities (length == [triCount]), or null if none.
  Float32List? get triEmissive {
    final list = _emisList;
    if (list == null) return null;
    return _packedEmis ??= Float32List.fromList(list);
  }

  void _pushEmissive() {
    final level = emissiveLevel.clamp(0.0, 1.0);
    var list = _emisList;
    if (list == null) {
      if (level <= 0.0) return;
      // Back-fill the triangles that were added before the first glowing one.
      list = _emisList = List<double>.filled(
        _colList.length - 1,
        0.0,
        growable: true,
      );
    }
    list.add(level);
    _packedEmis = null;
  }

  int get triCount =>
      _packedNrm != null ? _packedNrm!.length ~/ 3 : _nrmList.length ~/ 3;

  MeshChunks? _chunks;
  Float32List? _shadowPositions;
  Float32List? _shadowSource;

  /// Positions of the largest triangles (about 88% of the upward-facing surface), used for
  /// shadows of moving meshes. A shadow texel is ~14 cm, so small detail adds
  /// nothing but rasterisation time. Meshes under 240 triangles are unchanged.
  Float32List get shadowPositions {
    final pos = positions;
    final cached = _shadowPositions;
    if (cached != null && identical(_shadowSource, pos)) return cached;
    final n = pos.length ~/ 9;
    Float32List result = pos;
    if (n > 240) {
      final area = Float64List(n);
      final nrm = normals;
      final hasNrm = nrm.length >= n * 3;
      var total = 0.0;
      for (var i = 0; i < n; i++) {
        // Faces looking down are hidden below the top of a closed mesh, so
        // they never raise the height map: leave them out.
        if (hasNrm && nrm[i * 3 + 1] < -0.3) continue;
        final b = i * 9;
        final ux = pos[b + 3] - pos[b], uy = pos[b + 4] - pos[b + 1], uz = pos[b + 5] - pos[b + 2];
        final vx = pos[b + 6] - pos[b], vy = pos[b + 7] - pos[b + 1], vz = pos[b + 8] - pos[b + 2];
        final cx = uy * vz - uz * vy, cy = uz * vx - ux * vz, cz = ux * vy - uy * vx;
        final a = math.sqrt(cx * cx + cy * cy + cz * cz);
        area[i] = a;
        total += a;
      }
      final order = <int>[
        for (var i = 0; i < n; i++)
          if (area[i] > 0) i,
      ]..sort((a, b) => area[b].compareTo(area[a]));
      var acc = 0.0;
      var keep = 0;
      for (; keep < order.length; keep++) {
        if (acc >= total * 0.88 && keep >= 120) break;
        acc += area[order[keep]];
      }
      result = Float32List(keep * 9);
      for (var k = 0; k < keep; k++) {
        result.setRange(k * 9, k * 9 + 9, pos, order[k] * 9);
      }
    }
    _shadowSource = pos;
    return _shadowPositions = result;
  }

  Float32List? _shadowBoxes;
  Float32List? _shadowBoxSource;

  /// Coarse stand-in for shadows of moving meshes on slower devices: a tight
  /// box (top and four sides) around every ~80 triangles. About 10x fewer
  /// triangles to rasterise for vehicles; meshes under 240 tris are unchanged.
  Float32List get shadowBoxes {
    final pos = positions;
    final cached = _shadowBoxes;
    if (cached != null && identical(_shadowBoxSource, pos)) return cached;
    Float32List result = pos;
    if (pos.length ~/ 9 > 240) {
      final ch = MeshChunks.build(pos, minTris: 0, target: 80);
      final out = <double>[];
      void tri(double ax, double ay, double az, double bx, double by,
          double bz, double cx, double cy, double cz) {
        out.addAll([ax, ay, az, bx, by, bz, cx, cy, cz]);
      }

      for (var k = 0; k < ch.count; k++) {
        final b = ch.boxes;
        final x0 = b[k * 6], y0 = b[k * 6 + 1], z0 = b[k * 6 + 2];
        final x1 = b[k * 6 + 3], y1 = b[k * 6 + 4], z1 = b[k * 6 + 5];
        // top
        tri(x0, y1, z0, x1, y1, z0, x1, y1, z1);
        tri(x0, y1, z0, x1, y1, z1, x0, y1, z1);
        // sides (z0, z1, x0, x1)
        tri(x0, y0, z0, x1, y0, z0, x1, y1, z0);
        tri(x0, y0, z0, x1, y1, z0, x0, y1, z0);
        tri(x0, y0, z1, x1, y0, z1, x1, y1, z1);
        tri(x0, y0, z1, x1, y1, z1, x0, y1, z1);
        tri(x0, y0, z0, x0, y0, z1, x0, y1, z1);
        tri(x0, y0, z0, x0, y1, z1, x0, y1, z0);
        tri(x1, y0, z0, x1, y0, z1, x1, y1, z1);
        tri(x1, y0, z0, x1, y1, z1, x1, y1, z0);
      }
      result = Float32List.fromList(out);
    }
    _shadowBoxSource = pos;
    return _shadowBoxes = result;
  }

  /// Spatial chunks (tight local boxes) used to skip off-screen geometry
  /// before any per-triangle work. Rebuilt if the packed positions change.
  MeshChunks get chunks {
    final pos = positions;
    final c = _chunks;
    if (c != null && identical(c.source, pos)) return c;
    return _chunks = MeshChunks.build(pos);
  }

  Float32List get positions =>
      _packedPos ?? (_packedPos = Float32List.fromList(_posList));
  Float32List get normals =>
      _packedNrm ?? (_packedNrm = Float32List.fromList(_nrmList));
  Int32List get triColors =>
      _packedCol ?? (_packedCol = Int32List.fromList(_colList));

  void pack() {
    _packedPos ??= Float32List.fromList(_posList);
    _packedNrm ??= Float32List.fromList(_nrmList);
    _packedCol ??= Int32List.fromList(_colList);
    if (_emisList != null) _packedEmis ??= Float32List.fromList(_emisList!);
  }

  /// Split large nearby faces so they can show cast shadows within a face.
  /// The child triangles stay on the existing surface and keep its normal.
  MeshData get shadowReceiver => _shadowReceivers[this] ??= _subdivideReceiver(
    halfWidth: 16,
    nearZ: 6,
    farZ: -13,
    edgeSize: 0.68,
  );

  MeshData get waterShadowReceiver => _waterShadowReceivers[this] ??=
      _subdivideReceiver(halfWidth: 12, nearZ: 1, farZ: -7, edgeSize: 0.38);

  MeshData _subdivideReceiver({
    required double halfWidth,
    required double nearZ,
    required double farZ,
    required double edgeSize,
  }) {
    final result = MeshData();
    final source = positions;
    final normalData = normals;
    final colorData = triColors;
    final maxEdgeSquared = edgeSize * edgeSize;

    var emissiveOfCurrent = 0.0;
    result
      ..meshEmissive = meshEmissive
      ..emissiveColor = emissiveColor;
    double lengthSquared(Vec3 p) => p.x * p.x + p.y * p.y + p.z * p.z;

    void split(Vec3 a, Vec3 b, Vec3 c, Vec3 normal, int color, int remaining) {
      final nearTrack =
          !(a.x < -halfWidth && b.x < -halfWidth && c.x < -halfWidth) &&
          !(a.x > halfWidth && b.x > halfWidth && c.x > halfWidth) &&
          !(a.z < farZ && b.z < farZ && c.z < farZ) &&
          !(a.z > nearZ && b.z > nearZ && c.z > nearZ);
      if (nearTrack && remaining > 0) {
        final ab = lengthSquared(a - b);
        final bc = lengthSquared(b - c);
        final ca = lengthSquared(c - a);
        if (ab >= bc && ab >= ca && ab > maxEdgeSquared) {
          final mid = Vec3.mix(a, b, 0.5);
          split(a, mid, c, normal, color, remaining - 1);
          split(mid, b, c, normal, color, remaining - 1);
          return;
        }
        if (bc >= ca && bc > maxEdgeSquared) {
          final mid = Vec3.mix(b, c, 0.5);
          split(b, mid, a, normal, color, remaining - 1);
          split(mid, c, a, normal, color, remaining - 1);
          return;
        }
        if (ca > maxEdgeSquared) {
          final mid = Vec3.mix(c, a, 0.5);
          split(c, mid, b, normal, color, remaining - 1);
          split(mid, a, b, normal, color, remaining - 1);
          return;
        }
      }
      result.emissiveLevel = emissiveOfCurrent;
      result.triDirect(a, b, c, normal, color);
    }

    for (var triangle = 0; triangle < triCount; triangle++) {
      final offset = triangle * 9;
      final n = triangle * 3;
      emissiveOfCurrent = _emisList == null ? 0.0 : _emisList![triangle];
      split(
        Vec3(source[offset], source[offset + 1], source[offset + 2]),
        Vec3(source[offset + 3], source[offset + 4], source[offset + 5]),
        Vec3(source[offset + 6], source[offset + 7], source[offset + 8]),
        Vec3(normalData[n], normalData[n + 1], normalData[n + 2]),
        colorData[triangle],
        4,
      );
    }
    result.emissiveLevel = 0.0;
    result.pack();
    return result;
  }

  void tri(Vec3 a, Vec3 b, Vec3 c, Vec3 out, [int color = 0xFFFFFFFF]) {
    final ux = b.x - a.x, uy = b.y - a.y, uz = b.z - a.z;
    final vx = c.x - a.x, vy = c.y - a.y, vz = c.z - a.z;
    final nx = uy * vz - uz * vy;
    final ny = uz * vx - ux * vz;
    final nz = ux * vy - uy * vx;
    final len = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (len < 1e-7) return;
    final flip = nx * out.x + ny * out.y + nz * out.z < 0;
    final k = (flip ? -1.0 : 1.0) / len;
    if (flip) {
      _posList
        ..add(a.x)
        ..add(a.y)
        ..add(a.z)
        ..add(c.x)
        ..add(c.y)
        ..add(c.z)
        ..add(b.x)
        ..add(b.y)
        ..add(b.z);
    } else {
      _posList
        ..add(a.x)
        ..add(a.y)
        ..add(a.z)
        ..add(b.x)
        ..add(b.y)
        ..add(b.z)
        ..add(c.x)
        ..add(c.y)
        ..add(c.z);
    }
    _nrmList
      ..add(nx * k)
      ..add(ny * k)
      ..add(nz * k);
    _colList.add(color);
    _pushEmissive();
    _packedPos = null;
    _packedNrm = null;
    _packedCol = null;
  }

  void triDirect(
    Vec3 a,
    Vec3 b,
    Vec3 c,
    Vec3 normal, [
    int color = 0xFFFFFFFF,
  ]) {
    _posList
      ..add(a.x)
      ..add(a.y)
      ..add(a.z)
      ..add(b.x)
      ..add(b.y)
      ..add(b.z)
      ..add(c.x)
      ..add(c.y)
      ..add(c.z);
    _nrmList
      ..add(normal.x)
      ..add(normal.y)
      ..add(normal.z);
    _colList.add(color);
    _pushEmissive();
    _packedPos = null;
    _packedNrm = null;
    _packedCol = null;
  }

  void twoSided(Vec3 a, Vec3 b, Vec3 c, [int color = 0xFFFFFFFF]) {
    tri(a, b, c, const Vec3(0, 1, 0), color);
    tri(a, b, c, const Vec3(0, -1, 0), color);
  }

  void grid(
    int nu,
    int nv,
    Vec3 out,
    Vec3 Function(int i, int j) f, [
    int color = 0xFFFFFFFF,
  ]) {
    for (var i = 0; i < nu; i++) {
      for (var j = 0; j < nv; j++) {
        final a = f(i, j);
        final b = f(i + 1, j);
        final c = f(i + 1, j + 1);
        final d = f(i, j + 1);
        tri(a, b, c, out, color);
        tri(a, c, d, out, color);
      }
    }
  }

  void quad(
    Vec3 a,
    Vec3 b,
    Vec3 c,
    Vec3 d,
    Vec3 from, [
    int color = 0xFFFFFFFF,
  ]) {
    final out = Vec3(
      (a.x + b.x + c.x + d.x) / 4 - from.x,
      (a.y + b.y + c.y + d.y) / 4 - from.y,
      (a.z + b.z + c.z + d.z) / 4 - from.z,
    );
    tri(a, b, c, out, color);
    tri(a, c, d, out, color);
  }

  void box(
    double x0,
    double x1,
    double y0,
    double y1,
    double z0,
    double z1, [
    int color = 0xFFFFFFFF,
  ]) {
    final c = Vec3((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2);
    Vec3 p(int i, int j, int k) =>
        Vec3(i == 0 ? x0 : x1, j == 0 ? y0 : y1, k == 0 ? z0 : z1);
    quad(p(0, 0, 0), p(0, 1, 0), p(0, 1, 1), p(0, 0, 1), c, color);
    quad(p(1, 0, 0), p(1, 1, 0), p(1, 1, 1), p(1, 0, 1), c, color);
    quad(p(0, 0, 0), p(1, 0, 0), p(1, 0, 1), p(0, 0, 1), c, color);
    quad(p(0, 1, 0), p(1, 1, 0), p(1, 1, 1), p(0, 1, 1), c, color);
    quad(p(0, 0, 0), p(1, 0, 0), p(1, 1, 0), p(0, 1, 0), c, color);
    quad(p(0, 0, 1), p(1, 0, 1), p(1, 1, 1), p(0, 1, 1), c, color);
  }

  void extrude(
    List<(double, double)> poly,
    double w0,
    double w1,
    Vec3 Function(double u, double v, double w) map, [
    int color = 0xFFFFFFFF,
  ]) {
    var cu = 0.0;
    var cv = 0.0;
    for (final p in poly) {
      cu += p.$1;
      cv += p.$2;
    }
    cu /= poly.length;
    cv /= poly.length;

    for (var i = 0; i < poly.length; i++) {
      final (u0, v0) = poly[i];
      final (u1, v1) = poly[(i + 1) % poly.length];
      final out = map((u0 + u1) / 2 - cu, (v0 + v1) / 2 - cv, 0);
      final a = map(u0, v0, w0);
      final b = map(u1, v1, w0);
      final c = map(u1, v1, w1);
      final d = map(u0, v0, w1);
      tri(a, b, c, out, color);
      tri(a, c, d, out, color);
    }
    for (final (w, sign) in [(w0, -1.0), (w1, 1.0)]) {
      final centre = map(cu, cv, w);
      final out = map(0, 0, sign);
      for (var i = 0; i < poly.length; i++) {
        final (u0, v0) = poly[i];
        final (u1, v1) = poly[(i + 1) % poly.length];
        tri(centre, map(u0, v0, w), map(u1, v1, w), out, color);
      }
    }
  }

  void tube(
    List<Vec3> path,
    List<double> radii,
    int sides, {
    double rib = 0.0,
    double phase = 0.0,
    double twist = 0.0,
    bool caps = false,
    int color = 0xFFFFFFFF,
  }) {
    final rings = <List<Vec3>>[];
    final dirs = <Vec3>[];
    for (var k = 0; k < path.length; k++) {
      final p = path[math.max(0, k - 1)];
      final n = path[math.min(path.length - 1, k + 1)];
      var dx = n.x - p.x, dy = n.y - p.y, dz = n.z - p.z;
      final dl = math.max(1e-6, math.sqrt(dx * dx + dy * dy + dz * dz));
      dx /= dl;
      dy /= dl;
      dz /= dl;
      final side = dz.abs() > 0.9;
      final rx = side ? 1.0 : 0.0;
      final rz = side ? 0.0 : 1.0;
      var ux = dy * rz;
      var uy = dz * rx - dx * rz;
      var uz = -dy * rx;
      final ul = math.max(1e-6, math.sqrt(ux * ux + uy * uy + uz * uz));
      ux /= ul;
      uy /= ul;
      uz /= ul;
      final vx = dy * uz - dz * uy;
      final vy = dz * ux - dx * uz;
      final vz = dx * uy - dy * ux;
      final c = path[k];
      dirs.add(Vec3(dx, dy, dz));
      rings.add(
        List<Vec3>.generate(sides, (s) {
          final a = phase + twist * k + s * kTau / sides;
          final r = radii[k] * (rib > 0.0 && s % 2 == 1 ? 1.0 - rib : 1.0);
          final ca = math.cos(a) * r;
          final sa = math.sin(a) * r;
          return Vec3(
            c.x + ux * ca + vx * sa,
            c.y + uy * ca + vy * sa,
            c.z + uz * ca + vz * sa,
          );
        }),
      );
    }
    for (var k = 0; k < path.length - 1; k++) {
      final m = path[k];
      final m2 = path[k + 1];
      final mid = Vec3((m.x + m2.x) / 2, (m.y + m2.y) / 2, (m.z + m2.z) / 2);
      for (var s = 0; s < sides; s++) {
        quad(
          rings[k][s],
          rings[k][(s + 1) % sides],
          rings[k + 1][(s + 1) % sides],
          rings[k + 1][s],
          mid,
          color,
        );
      }
    }
    if (!caps) return;
    for (final (k, sign) in [(0, -1.0), (path.length - 1, 1.0)]) {
      final d = dirs[k];
      final out = Vec3(d.x * sign, d.y * sign, d.z * sign);
      for (var s = 0; s < sides; s++) {
        tri(path[k], rings[k][s], rings[k][(s + 1) % sides], out, color);
      }
    }
  }

  void stick(
    Vec3 a,
    Vec3 b,
    double half, {
    int sides = 4,
    double taper = 1.0,
    int color = 0xFFFFFFFF,
  }) => tube(
    [a, b],
    [half * 1.414, half * 1.414 * taper],
    sides,
    phase: kTau / 8,
    caps: true,
    color: color,
  );

  void cylinder({
    required double radius,
    required double height,
    required int sideCount,
    int color = 0xFFFFFFFF,
  }) {
    tube(
      [Vec3(0, -height * 0.5, 0), Vec3(0, height * 0.5, 0)],
      [radius, radius],
      sideCount,
      caps: true,
      color: color,
    );
  }

  void blob(
    Vec3 c,
    double sx,
    double sy,
    double sz,
    double seed, {
    int detail = 0,
    double rough = 0.22,
    double yaw = 0.0,
    double roll = 0.0,
    double flat = -1.0,
    int color = 0xFFFFFFFF,
  }) {
    final (verts, faces) = Ico.levels[detail];
    final cy = math.cos(yaw), sy0 = math.sin(yaw);
    final cr = math.cos(roll), sr = math.sin(roll);
    final pts = List<Vec3>.generate(verts.length, (k) {
      final v = verts[k];
      final j =
          1.0 +
          rough *
              (terrainNoise(seed + k * 0.37, k * 1.7 + seed * 0.13) - 0.5) *
              2.0;
      final x = v.x * j * sx;
      final y = math.max(v.y * j, flat) * sy;
      final z = v.z * j * sz;
      final x1 = x * cr - y * sr;
      final y1 = x * sr + y * cr;
      return Vec3(c.x + x1 * cy + z * sy0, c.y + y1, c.z - x1 * sy0 + z * cy);
    });
    for (final f in faces) {
      final a = pts[f[0]];
      final b = pts[f[1]];
      final d = pts[f[2]];
      tri(
        a,
        b,
        d,
        Vec3(
          (a.x + b.x + d.x) / 3 - c.x,
          (a.y + b.y + d.y) / 3 - c.y,
          (a.z + b.z + d.z) / 3 - c.z,
        ),
        color,
      );
    }
  }

  static final MeshData unitCube = MeshData()
    ..box(-0.5, 0.5, -0.5, 0.5, -0.5, 0.5)
    ..pack();

  static final Map<(int, int, int), MeshData> _cylCache = {};
  static MeshData cachedCylinder(double radius, double height, int sideCount) {
    final key = ((radius * 1000).round(), (height * 1000).round(), sideCount);
    return _cylCache.putIfAbsent(key, () {
      final m = MeshData()
        ..cylinder(radius: radius, height: height, sideCount: sideCount)
        ..pack();
      return m;
    });
  }
}


/// Triangle ranges grouped by location with a tight local-space box each.
/// Meshes under [minTriangles] get one chunk and no reordering.
class MeshChunks {
  MeshChunks._(this.source, this.order, this.starts, this.boxes);

  static const int minTriangles = 768;
  static const int targetPerChunk = 192;

  final Float32List source;

  /// Triangle index per slot, or null when chunk k is simply the slot range.
  final Int32List? order;

  /// Slot ranges: chunk k covers `starts[k] ..< starts[k + 1]`.
  final Int32List starts;

  /// Per chunk: minX, minY, minZ, maxX, maxY, maxZ.
  final Float32List boxes;

  int get count => starts.length - 1;

  static MeshChunks build(
    Float32List pos, {
    int minTris = minTriangles,
    int target = targetPerChunk,
  }) {
    final n = pos.length ~/ 9;
    double lo(int c, int i) {
      var m = double.infinity;
      for (var v = 0; v < 3; v++) {
        final x = pos[i * 9 + v * 3 + c];
        if (x < m) m = x;
      }
      return m;
    }

    double hi(int c, int i) {
      var m = double.negativeInfinity;
      for (var v = 0; v < 3; v++) {
        final x = pos[i * 9 + v * 3 + c];
        if (x > m) m = x;
      }
      return m;
    }

    if (n < minTris) {
      final box = Float32List(6)
        ..setAll(0, const [
          double.infinity,
          double.infinity,
          double.infinity,
          double.negativeInfinity,
          double.negativeInfinity,
          double.negativeInfinity,
        ]);
      for (var i = 0; i < n; i++) {
        for (var c = 0; c < 3; c++) {
          final a = lo(c, i), b = hi(c, i);
          if (a < box[c]) box[c] = a;
          if (b > box[c + 3]) box[c + 3] = b;
        }
      }
      return MeshChunks._(pos, null, Int32List.fromList([0, n]), box);
    }
    var minX = double.infinity, maxX = double.negativeInfinity;
    var minZ = double.infinity, maxZ = double.negativeInfinity;
    final cx = Float64List(n), cz = Float64List(n);
    for (var i = 0; i < n; i++) {
      final x = (pos[i * 9] + pos[i * 9 + 3] + pos[i * 9 + 6]) / 3;
      final z = (pos[i * 9 + 2] + pos[i * 9 + 5] + pos[i * 9 + 8]) / 3;
      cx[i] = x;
      cz[i] = z;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (z < minZ) minZ = z;
      if (z > maxZ) maxZ = z;
    }
    final cells = (n / target).ceil().clamp(1, 4096);
    final spanX = math.max(1e-3, maxX - minX), spanZ = math.max(1e-3, maxZ - minZ);
    // Square-ish cells over the XZ footprint.
    final side = math.sqrt(spanX * spanZ / cells);
    final gx = (spanX / side).ceil().clamp(1, 256);
    final gz = (spanZ / side).ceil().clamp(1, 256);
    final cellOf = Int32List(n);
    final counts = Int32List(gx * gz + 1);
    for (var i = 0; i < n; i++) {
      final ix = (((cx[i] - minX) / spanX) * gx).floor().clamp(0, gx - 1);
      final iz = (((cz[i] - minZ) / spanZ) * gz).floor().clamp(0, gz - 1);
      final c = iz * gx + ix;
      cellOf[i] = c;
      counts[c + 1]++;
    }
    final nonEmpty = <int>[];
    for (var c = 0; c < gx * gz; c++) {
      if (counts[c + 1] > 0) nonEmpty.add(c);
    }
    final offset = Int32List(gx * gz + 1);
    for (var c = 0; c < gx * gz; c++) {
      offset[c + 1] = offset[c] + counts[c + 1];
    }
    final fill = Int32List(gx * gz);
    final order = Int32List(n);
    for (var i = 0; i < n; i++) {
      final c = cellOf[i];
      order[offset[c] + fill[c]++] = i;
    }
    final starts = Int32List(nonEmpty.length + 1);
    final boxes = Float32List(nonEmpty.length * 6);
    for (var k = 0; k < nonEmpty.length; k++) {
      final c = nonEmpty[k];
      starts[k] = offset[c];
      starts[k + 1] = offset[c + 1];
      var x0 = double.infinity, y0 = double.infinity, z0 = double.infinity;
      var x1 = double.negativeInfinity,
          y1 = double.negativeInfinity,
          z1 = double.negativeInfinity;
      for (var s = offset[c]; s < offset[c + 1]; s++) {
        final i = order[s];
        final a = lo(0, i), b = hi(0, i);
        if (a < x0) x0 = a;
        if (b > x1) x1 = b;
        final a1 = lo(1, i), b1 = hi(1, i);
        if (a1 < y0) y0 = a1;
        if (b1 > y1) y1 = b1;
        final a2 = lo(2, i), b2 = hi(2, i);
        if (a2 < z0) z0 = a2;
        if (b2 > z1) z1 = b2;
      }
      boxes[k * 6] = x0;
      boxes[k * 6 + 1] = y0;
      boxes[k * 6 + 2] = z0;
      boxes[k * 6 + 3] = x1;
      boxes[k * 6 + 4] = y1;
      boxes[k * 6 + 5] = z1;
    }
    starts[nonEmpty.length] = n;
    return MeshChunks._(pos, order, starts, boxes);
  }
}
