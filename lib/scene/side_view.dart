// Extra geometry and overlays for the flat side-on BUILD view.
//
// Seen exactly along -Z the river surface is edge-on, so the build view adds
// a vertical "section" in the bridge plane: bedrock under the banks and a
// column of water in the gap. Both are only drawn while the camera is in the
// flat view (the cinematic 3D camera never sees them).
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'lighting.dart';
import 'math3d.dart';
import 'mesh_data.dart';
import 'scene_style.dart';
import 'terrain_gen.dart';

/// Z of the section plane: a vertical cut through the banks and the water,
/// just behind the bridge (trusses at +-0.9) and the support pillars.
const double kSectionZ = -1.2;

/// Z of the translucent veil in front of the pillars (tints what is below
/// the surface).
const double kVeilZ = 1.25;

int _mixArgb(int a, int b, double t) =>
    SceneStyle.blendArgb(a, b, t.clamp(0.0, 1.0));

int _withAlpha(int argb, int a) => (a.clamp(0, 255) << 24) | (argb & 0xFFFFFF);

int _scaleAlpha(int argb, double f) =>
    _withAlpha(argb, (((argb >>> 24) & 0xFF) * f).round());

/// Lazily built, alpha-quantised variants of the side-view geometry so the
/// section can fade out while the camera leaves the flat view.
class SideDecorSet {
  SideDecorSet(this.g, this.t);
  final SceneGrid g;
  final TerrainData t;
  final _variants = <int, SideDecor>{};

  static const int steps = 6;

  SideDecor at(double alpha) {
    final k = (alpha.clamp(0.0, 1.0) * steps).round();
    return _variants.putIfAbsent(k, () => buildSideDecor(g, t, k / steps));
  }

  SideDecor get full => at(1.0);

  /// Terrain / prop meshes without the parts in front of the section. Seen
  /// side-on those would pile up in front of it; the cinematic camera uses
  /// the originals. [propCut] is used for scenery that stands on the bank.
  static const double terrainCut = -0.95;
  static const double propCut = 2.2;
  final _cut = Map<MeshData, MeshData>.identity();

  MeshData cut(MeshData m, {bool prop = false}) =>
      _cut.putIfAbsent(m, () => trimFront(m, prop ? propCut : terrainCut));
}

MeshData trimFront(MeshData m, double zCut) {
  final out = MeshData();
  final p = m.positions;
  final n = m.normals;
  final c = m.triColors;
  for (var t = 0; t < m.triCount; t++) {
    final b = t * 9;
    if (p[b + 2] > zCut || p[b + 5] > zCut || p[b + 8] > zCut) continue;
    out.triDirect(
      Vec3(p[b], p[b + 1], p[b + 2]),
      Vec3(p[b + 3], p[b + 4], p[b + 5]),
      Vec3(p[b + 6], p[b + 7], p[b + 8]),
      Vec3(n[t * 3], n[t * 3 + 1], n[t * 3 + 2]),
      c[t],
    );
  }
  return out..pack();
}

class SideDecor {
  SideDecor({
    required this.rock,
    required this.water,
    required this.veil,
    required this.lip,
  });

  /// Both banks cut open: soil cap and strata (per-triangle colours).
  final MeshData rock;

  /// Water column in the gap (per-triangle colours, nearly opaque).
  final MeshData water;

  /// Faint translucent sheet in front of the pillars.
  final MeshData veil;

  /// Thin foam line on top of the water column.
  final MeshData lip;

  /// Waterline x of the two banks at the section.
  late double shoreLeft;
  late double shoreRight;

  /// Outline of the water column (world x, y), left edge top->bottom then
  /// right edge bottom->top.
  late List<(double, double)> outline;
}

/// How far the canyon wall leans toward the gap at [d] units below the lip.
double _lean(double d, int levelId) =>
    0.5 * (1 - math.exp(-d / 2.0)) +
    0.1 * math.min(d, 10.0) +
    0.07 * math.sin(d * 2.1 + levelId);

SideDecor buildSideDecor(SceneGrid g, TerrainData t, [double alpha = 1.0]) {
  final look = SceneStyle.look(g.level.biome);
  final rock = MeshData();
  final water = MeshData();
  final veil = MeshData();
  final lip = MeshData();
  const front = Vec3(0, 0, 1);
  final id = g.level.id;
  const depth = 60.0;
  final reach = math.max(g.left.abs(), g.right.abs()) + 36.0;
  final zs = kSectionZ;

  // Strata: cap, then bands, darker with depth.
  final palette = [
    look.strata,
    look.cliff,
    look.band,
    look.cliff,
    look.strata,
    look.strata,
    look.band,
    look.cliff,
  ];
  final thickness = [0.34, 0.5, 0.24, 0.62, 0.4, 0.78, 0.28, 1.1];
  const cap = 0.3;
  final edges = <double>[0, cap];
  var acc = cap;
  var bi = 0;
  while (acc < depth) {
    acc += thickness[bi % thickness.length] * (1.0 + acc * 0.06);
    edges.add(math.min(acc, depth));
    bi++;
  }
  double wobble(double x, int band) => band == 0
      ? 0
      : (terrainNoise(x * 0.31 + band * 1.7, band * 3.1 + id) - 0.5) *
                0.16 *
                (1.0 + band * 0.05) +
            0.06 * math.sin(x * 0.8 + band * 1.3);

  // Bank body. side -1: left bank (gap on its right), +1: right bank.
  void bank(int side) {
    final lipX = side < 0 ? g.left : g.right;
    final topRef = g.roadHeight(lipX);
    double top(double x) => g.roadHeight(x);
    final far = lipX + side * reach;
    // Row j: the polyline of boundary j across the bank.
    final rows = <List<Vec3>>[];
    for (var j = 0; j < edges.length; j++) {
      final e = edges[j];
      final xg = lipX - side * _lean(e, id);
      final n = math.max(2, ((xg - far).abs() / 1.3).ceil());
      final w = math.max(0.0, 1.0 - e / 3.2);
      final row = <Vec3>[];
      for (var c = 0; c <= n; c++) {
        final x = far + (xg - far) * c / n;
        final y = _mixY(topRef, top(x), w) - e + wobble(x, j);
        row.add(Vec3(x, y, zs));
      }
      rows.add(row);
    }
    for (var j = 0; j < rows.length - 1; j++) {
      final r0 = rows[j];
      final r1 = rows[j + 1];
      // Quads between the two polylines, matched by fraction along them.
      final n = math.max(r0.length, r1.length) - 1;
      Vec3 at(List<Vec3> r, double f) {
        final pos = f * (r.length - 1);
        final i0 = pos.floor().clamp(0, r.length - 2);
        final u = pos - i0;
        return Vec3(
          r[i0].x + (r[i0 + 1].x - r[i0].x) * u,
          r[i0].y + (r[i0 + 1].y - r[i0].y) * u,
          zs,
        );
      }

      final dep = edges[j] / depth;
      for (var c = 0; c < n; c++) {
        final f0 = c / n, f1 = (c + 1) / n;
        final a = at(r0, f0), b = at(r0, f1);
        final cc = at(r1, f1), d = at(r1, f0);
        var col = palette[j % palette.length];
        if (j == 0) {
          // Soil cap: sand with grass patches.
          final nz = terrainNoise(a.x * 0.45, id * 3.0);
          col = nz > 0.45 ? look.grass : look.sand;
          if ((a.x - lipX).abs() < 1.2) col = look.sand;
        } else {
          col = _mixArgb(
            col,
            0xFF1D1210,
            math.min(0.85, dep * 1.15 + (j == 1 ? 0.0 : 0.04)),
          );
        }
        final shade = (terrainNoise(a.x, j.toDouble() + id) - 0.5) * 0.05;
        final tilt = shade;
        final sc = _scaleAlpha(col, alpha);
        rock.tri(a, b, Vec3(cc.x, cc.y, zs + tilt), front, sc);
        rock.tri(a, Vec3(cc.x, cc.y, zs + tilt), d, front, sc);
      }
    }
  }

  bank(-1);
  bank(1);

  // ---- water column -------------------------------------------------------
  final topL = g.roadHeight(g.left);
  final topR = g.roadHeight(g.right);
  final surface = _mixArgb(look.water, 0xFFC4F4EA, 0.42);
  final mid = _mixArgb(look.water, 0xFFFFFFFF, 0.14);
  final deep = _mixArgb(look.waterDeep, look.water, 0.35);
  double edgeL(double y) => g.left + _lean(topL - y, id);
  double edgeR(double y) => g.right - _lean(topR - y, id);
  final top = g.waterY;
  final cols = math.max(1, ((g.right - g.left) / 1.6).ceil());
  var y = top;
  var k = 0;
  final zw = zs + 0.03;
  while (y > top - depth) {
    final h = 0.12 * math.pow(1.3, k).toDouble();
    final y1 = math.max(top - depth, y - h);
    final u = (((top - y) + (top - y1)) / 2 / 6.0).clamp(0.0, 1.0);
    var col = _mixArgb(surface, mid, math.min(1.0, u * 5));
    col = _mixArgb(col, deep, math.pow(u, 0.75).toDouble());
    final wc = _scaleAlpha(_withAlpha(col, 0xFF), alpha);
    final vc = _scaleAlpha(_withAlpha(col, 0x4A), alpha);
    for (var c = 0; c < cols; c++) {
      final fa = c / cols, fb = (c + 1) / cols;
      final xa0 = edgeL(y) + (edgeR(y) - edgeL(y)) * fa;
      final xb0 = edgeL(y) + (edgeR(y) - edgeL(y)) * fb;
      final xa1 = edgeL(y1) + (edgeR(y1) - edgeL(y1)) * fa;
      final xb1 = edgeL(y1) + (edgeR(y1) - edgeL(y1)) * fb;
      water.tri(
        Vec3(xa0, y, zw),
        Vec3(xb0, y, zw),
        Vec3(xb1, y1, zw),
        front,
        wc,
      );
      water.tri(
        Vec3(xa0, y, zw),
        Vec3(xb1, y1, zw),
        Vec3(xa1, y1, zw),
        front,
        wc,
      );
      veil.tri(
        Vec3(xa0, y, kVeilZ),
        Vec3(xb0, y, kVeilZ),
        Vec3(xb1, y1, kVeilZ),
        front,
        vc,
      );
      veil.tri(
        Vec3(xa0, y, kVeilZ),
        Vec3(xb1, y1, kVeilZ),
        Vec3(xa1, y1, kVeilZ),
        front,
        vc,
      );
    }
    y = y1;
    k++;
  }

  // ---- foam lip ------------------------------------------------------------
  final foam = look.foam;
  final wl = edgeL(top), wr = edgeR(top);
  final lc = math.max(1, ((wr - wl) / 0.5).ceil());
  for (var c = 0; c < lc; c++) {
    final xa = wl + (wr - wl) * c / lc;
    final xb = wl + (wr - wl) * (c + 1) / lc;
    final ha = 0.055 + 0.03 * terrainNoise(xa, 4.0);
    final hb = 0.055 + 0.03 * terrainNoise(xb, 4.0);
    final fc = _scaleAlpha(foam, alpha);
    lip.tri(
      Vec3(xa, top - 0.03, zw + 0.01),
      Vec3(xb, top - 0.03, zw + 0.01),
      Vec3(xb, top + hb, zw + 0.01),
      front,
      fc,
    );
    lip.tri(
      Vec3(xa, top - 0.03, zw + 0.01),
      Vec3(xb, top + hb, zw + 0.01),
      Vec3(xa, top + ha, zw + 0.01),
      front,
      fc,
    );
  }

  rock.pack();
  water.pack();
  veil.pack();
  lip.pack();
  final outline = <(double, double)>[];
  for (var i = 0; i <= 12; i++) {
    final yy = top - 14.0 * i / 12;
    outline.add((edgeL(yy), yy));
  }
  for (var i = 12; i >= 0; i--) {
    final yy = top - 14.0 * i / 12;
    outline.add((edgeR(yy), yy));
  }
  return SideDecor(rock: rock, water: water, veil: veil, lip: lip)
    ..shoreLeft = wl
    ..shoreRight = wr
    ..outline = outline;
}

double _mixY(double a, double b, double t) => a + (b - a) * t;

/// 2D details painted over the water column after the 3D pass: moving
/// ripples, glints, light shafts, bubbles and foam at the pillars.
class SideWaterPainter {
  final _paint = ui.Paint();

  /// Light the (unlit) water column like the rest of the scene: multiplies
  /// what is under [outline] by a time-of-day / weather tint.
  void tint(
    ui.Canvas canvas,
    ui.Offset Function(double x, double y) toScreen,
    List<(double, double)> outline,
    LightRig rig,
    double pxPerUnit,
  ) {
    final amb = rig.skyAmbient;
    final sun = rig.sun.color;
    final k = rig.sun.intensity.clamp(0.0, 1.0) * 0.55;
    double ch(double a, double s) => (a * 0.95 + s * k + 0.10).clamp(0.0, 1.0);
    final c = ui.Color.fromARGB(
      255,
      (ch(amb.$1, sun.$1) * 255).round(),
      (ch(amb.$2, sun.$2) * 255).round(),
      (ch(amb.$3, sun.$3) * 255).round(),
    );
    final path = ui.Path();
    for (var i = 0; i < outline.length; i++) {
      final o = toScreen(outline[i].$1, outline[i].$2);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    path.close();
    canvas.drawPath(
      path,
      ui.Paint()
        ..blendMode = ui.BlendMode.modulate
        ..color = c,
    );
    // Sky reflected on the upper part of the water (warm at dusk).
    final top = toScreen(outline.first.$1, outline.first.$2).dy;
    final sky = ui.Color(rig.sky[2]);
    final day = (1.0 - rig.night * 0.7).clamp(0.0, 1.0);
    canvas.save();
    canvas.clipPath(path);
    canvas.drawRect(
      ui.Rect.fromLTWH(0, top, 4000, 4.2 * pxPerUnit),
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset(0, top),
          ui.Offset(0, top + 4.2 * pxPerUnit),
          [sky.withValues(alpha: 0.62 * day), sky.withValues(alpha: 0.0)],
        ),
    );
    canvas.restore();
  }

  /// The river receding to the horizon, seen through the gap.
  void farRiver(
    ui.Canvas canvas,
    ui.Size size,
    double horizonY,
    double waterY,
    LightRig rig,
    int waterColor,
    double clock,
    double alpha,
  ) {
    if (waterY <= horizonY + 2 || alpha <= 0.02) return;
    final hz = ui.Color(rig.sky[2]);
    final fog = ui.Color(rig.fogColor);
    final water = ui.Color(waterColor);
    final clear = 1 - math.max(rig.night, rig.rain);
    final distanceColor = ui.Color.lerp(hz, fog, 0.25)!;
    final haze = ui.Color.lerp(distanceColor, water, 0.2 * clear)!;
    final near = ui.Color.lerp(water, hz, 0.45 - 0.22 * clear)!;
    final rect = ui.Rect.fromLTRB(0, horizonY - 1, size.width, waterY + 2);
    _paint
      ..style = ui.PaintingStyle.fill
      ..shader = ui.Gradient.linear(
        ui.Offset(0, horizonY),
        ui.Offset(0, waterY),
        [
          haze.withValues(alpha: alpha),
          ui.Color.lerp(haze, near, 0.55)!.withValues(alpha: alpha),
          near.withValues(alpha: alpha),
        ],
        const [0.0, 0.55, 1.0],
      );
    canvas.drawRect(rect, _paint);
    _paint.shader = null;
    // Long shimmering streaks, denser toward the viewer.
    final h = waterY - horizonY;
    final day = (1.0 - rig.night).clamp(0.0, 1.0);
    for (var i = 0; i < 26; i++) {
      final f = math.pow((i * 0.6180339) % 1.0, 1.6).toDouble();
      final y = horizonY + h * (0.08 + 0.9 * f);
      final wob = math.sin(clock * (0.5 + (i % 4) * 0.12) + i * 1.7);
      final w = size.width * (0.03 + 0.05 * f) * (1 + 0.2 * wob);
      final x = size.width * ((i * 0.37 + 0.11 * wob) % 1.0);
      _paint.color = ui.Color(
        0xFFFFFFFF,
      ).withValues(alpha: (0.06 + 0.12 * f) * alpha * (0.3 + 0.7 * day));
      canvas.drawRect(ui.Rect.fromLTWH(x, y, w, 1.0 + 1.6 * f), _paint);
    }
  }

  /// [toScreen] maps world (x, y) to pixels. [shoreLeft]/[shoreRight] bound
  /// the water in x; the surface is at [waterY].
  void paint(
    ui.Canvas canvas,
    ui.Size size,
    ui.Offset Function(double x, double y) toScreen,
    double pxPerUnit,
    double waterY,
    double shoreLeft,
    double shoreRight,
    List<double> pillars,
    LightRig rig,
    double clock,
    int surfaceColor,
    int foamColor,
  ) {
    final a = toScreen(shoreLeft - 0.3, waterY);
    final b = toScreen(shoreRight + 0.3, waterY);
    final top = a.dy;
    if (top > size.height + 4) return;
    final left = a.dx, right = b.dx;
    final dayLight = (1.0 - rig.night).clamp(0.0, 1.0);
    final sun = rig.sun.color;
    final sunArgb = ui.Color.fromARGB(
      255,
      (sun.$1 * 255).round().clamp(0, 255),
      (sun.$2 * 255).round().clamp(0, 255),
      (sun.$3 * 255).round().clamp(0, 255),
    );
    final u = pxPerUnit;
    // Rough water: storms heave a wavy, white-capped surface above the
    // waterline; rain only ruffles it.
    final chop = (rig.storm + rig.rain * 0.3).clamp(0.0, 1.0);
    canvas.save();
    canvas.clipRect(
      ui.Rect.fromLTRB(left, top - 8 - chop * 0.5 * u, right, size.height),
    );
    if (chop > 0.05) {
      final amp = (0.04 + 0.2 * chop) * u;
      final step = math.max(3.0, u * 0.22);
      final wave = ui.Path()..moveTo(left, top + 3);
      final crests = <ui.Offset>[];
      double prev = 0;
      double prev2 = 0;
      var x = left;
      while (x <= right + step) {
        final xu = x / u;
        final h =
            (0.5 + 0.5 * math.sin(xu * 2.4 + clock * (1.5 + chop * 2.2))) *
            (0.65 + 0.35 * math.sin(xu * 0.7 - clock * 0.8));
        final ex = ((x - left) / (1.6 * u)).clamp(0.0, 1.0);
        final ey = ((right - x) / (1.6 * u)).clamp(0.0, 1.0);
        final env = math.min(ex, ey);
        final y = top + 1 - amp * h * env * env * (3 - 2 * env);
        wave.lineTo(x, y);
        if (prev > prev2 && prev > h && prev > 0.72 && env > 0.7) {
          crests.add(ui.Offset(x - step, top + 1 - amp * prev));
        }
        prev2 = prev;
        prev = h;
        x += step;
      }
      wave
        ..lineTo(right, top + 3)
        ..close();
      final night = rig.night;
      _paint
        ..style = ui.PaintingStyle.fill
        ..color = ui.Color(surfaceColor).withValues(alpha: 0.95)
        ..shader = null;
      canvas.drawPath(wave, _paint);
      _paint
        ..color = ui.Color(
          foamColor,
        ).withValues(alpha: (0.35 + 0.4 * chop) * (1 - 0.5 * night))
        ..strokeWidth = math.max(1.2, 0.05 * u)
        ..strokeCap = ui.StrokeCap.round
        ..style = ui.PaintingStyle.stroke;
      for (final c in crests) {
        canvas.drawLine(
          ui.Offset(c.dx - 0.22 * u, c.dy + 0.02 * u),
          ui.Offset(c.dx + 0.18 * u, c.dy),
          _paint,
        );
      }
      _paint.style = ui.PaintingStyle.fill;
    }

    // Soft light band right under the surface.
    final bandH = 0.55 * u;
    _paint
      ..shader =
          ui.Gradient.linear(ui.Offset(0, top), ui.Offset(0, top + bandH), [
            ui.Color(
              surfaceColor,
            ).withValues(alpha: 0.42 * (0.4 + 0.6 * dayLight)),
            ui.Color(surfaceColor).withValues(alpha: 0.0),
          ])
      ..style = ui.PaintingStyle.fill;
    canvas.drawRect(ui.Rect.fromLTRB(left, top, right, top + bandH), _paint);
    _paint.shader = null;

    // Light shafts: long thin skewed wedges fading with depth.
    if (dayLight > 0.12 && rig.rain < 0.6) {
      final shafts = ((right - left) / (1.3 * u)).ceil().clamp(3, 14);
      for (var i = 0; i < shafts; i++) {
        final seed = i * 7.31;
        final x0 =
            left +
            (right - left) * ((i + 0.5 + 0.35 * math.sin(seed)) / shafts);
        final w =
            (0.18 + 0.16 * (0.5 + 0.5 * math.sin(seed * 1.7 + clock * 0.35))) *
            u;
        final len = (3.4 + 2.2 * (0.5 + 0.5 * math.sin(seed * 2.3))) * u;
        final skew = -(0.55 + 0.25 * math.sin(clock * 0.2 + seed)) * len * 0.45;
        final p = ui.Path()
          ..moveTo(x0 - w, top)
          ..lineTo(x0 + w, top)
          ..lineTo(x0 + w * 2.2 + skew, top + len)
          ..lineTo(x0 - w * 2.2 + skew, top + len)
          ..close();
        _paint.shader = ui.Gradient.linear(
          ui.Offset(x0, top),
          ui.Offset(x0 + skew, top + len),
          [
            sunArgb.withValues(alpha: 0.10 * dayLight),
            sunArgb.withValues(alpha: 0.0),
          ],
        );
        canvas.drawPath(p, _paint);
      }
      _paint.shader = null;
    }

    // Sun (or moon) path on the water: dashes narrowing away from the light.
    if (rig.rain < 0.6 && rig.sun.intensity > 0.08) {
      final toSun = rig.sun.toSun;
      final cx = ((left + right) / 2 + toSun.x * (right - left) * 0.45).clamp(
        left + 0.8 * u,
        right - 0.8 * u,
      );
      final reflect =
          (rig.night > 0.6 ? 0.55 : 1.0) *
          (0.35 + 0.65 * rig.warmth.clamp(0.0, 1.0)) *
          (1.0 - chop * 0.5);
      _paint
        ..style = ui.PaintingStyle.stroke
        ..strokeCap = ui.StrokeCap.round;
      for (var k = 0; k < 11; k++) {
        final sh = 0.55 + 0.45 * math.sin(clock * 2.1 + k * 1.9);
        final w = (0.55 - k * 0.03) * u * (0.5 + 0.5 * sh);
        final y = top + (0.1 + k * 0.3) * u;
        _paint
          ..strokeWidth = math.max(1.0, (0.05 - k * 0.002) * u)
          ..color = sunArgb.withValues(
            alpha: (0.6 * (1 - k / 12.0) * reflect * (0.4 + 0.6 * sh)).clamp(
              0.0,
              0.7,
            ),
          );
        final jx = math.sin(clock * 0.9 + k * 2.3) * 0.18 * u;
        canvas.drawLine(
          ui.Offset(cx - w + jx, y),
          ui.Offset(cx + w + jx, y),
          _paint,
        );
      }
      _paint.style = ui.PaintingStyle.fill;
    }

    // Surface ripples: a few moving wavy lines at different depths.
    _paint
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round;
    final rows = 6;
    for (var r = 0; r < rows; r++) {
      final depth = (0.1 + 0.17 * r * r * 0.4 + 0.12 * r) * u;
      final y0 = top + depth;
      final amp = (0.035 + 0.01 * r) * u;
      final speed = (0.35 + 0.08 * r) * (r.isEven ? 1 : -1);
      final phase = clock * speed + r * 1.9;
      final alpha = (0.30 - r * 0.04) * (0.35 + 0.65 * dayLight);
      _paint
        ..strokeWidth = math.max(1.0, (0.035 - r * 0.003) * u)
        ..color = ui.Color(foamColor).withValues(alpha: alpha.clamp(0.04, 0.4));
      final path = ui.Path();
      var started = false;
      final segLen = 1.6 * u;
      final gap = (1.2 + r * 0.25) * u;
      var x = left - segLen * ((phase * 0.7) % 1.0);
      while (x < right) {
        final xs = math.max(left, x);
        final xe = math.min(right, x + segLen);
        if (xe > xs) {
          started = true;
          path.moveTo(xs, y0 + amp * math.sin(xs / u * 2.2 + phase));
          for (var s = 1; s <= 4; s++) {
            final xx = xs + (xe - xs) * s / 4;
            path.lineTo(xx, y0 + amp * math.sin(xx / u * 2.2 + phase));
          }
        }
        x += segLen + gap;
      }
      if (started) canvas.drawPath(path, _paint);
    }

    // Surface glints (sun / moon sparkle) right at the waterline.
    final glints = ((right - left) / (0.55 * u)).floor().clamp(6, 60);
    for (var i = 0; i < glints; i++) {
      final t = (i * 0.6180339 + clock * 0.015 * (1 + (i % 3))) % 1.0;
      final gx = left + (right - left) * t;
      final tw = 0.5 + 0.5 * math.sin(clock * (2.0 + (i % 5)) + i * 2.1);
      final gy = top + (0.04 + 0.2 * ((i * 0.37) % 1.0)) * u;
      _paint
        ..strokeWidth = math.max(1.0, 0.03 * u)
        ..color = ui.Color(0xFFFFFFFF).withValues(
          alpha:
              (0.22 + 0.55 * tw) *
              (0.25 + 0.75 * dayLight) *
              (0.55 + 0.45 * rig.sun.intensity.clamp(0.0, 1.0)),
        );
      canvas.drawLine(
        ui.Offset(gx - (0.12 + 0.12 * tw) * u, gy),
        ui.Offset(gx + (0.12 + 0.12 * tw) * u, gy),
        _paint,
      );
    }

    // Bubbles drifting up.
    _paint.style = ui.PaintingStyle.fill;
    final bubbles = 14;
    for (var i = 0; i < bubbles; i++) {
      final seed = i * 12.9898;
      final speed = 0.18 + 0.12 * ((i * 0.37) % 1.0);
      final life = (clock * speed + i * 0.173) % 1.0;
      final bx =
          left +
          (right - left) *
              ((i * 0.41 + 0.07 * math.sin(clock * 0.5 + seed)) % 1.0);
      final by = top + (3.2 - life * 3.0) * u;
      final br = (0.03 + 0.03 * ((i * 0.53) % 1.0)) * u;
      _paint.color = ui.Color(0xFFFFFFFF).withValues(
        alpha: 0.28 * math.sin(life * math.pi) * (0.3 + 0.7 * dayLight),
      );
      canvas.drawCircle(ui.Offset(bx, by), br, _paint);
    }

    // Foam where pillars enter the water.
    for (final px in pillars) {
      final c = toScreen(px, waterY);
      for (var i = 0; i < 2; i++) {
        final w = (0.75 + 0.22 * i + 0.07 * math.sin(clock * 1.6 + i * 2)) * u;
        _paint.color = ui.Color(foamColor).withValues(alpha: 0.30 - 0.1 * i);
        canvas.drawOval(
          ui.Rect.fromCenter(
            center: ui.Offset(c.dx, c.dy + 0.03 * u),
            width: w * 1.7,
            height: 0.13 * u,
          ),
          _paint,
        );
      }
    }
    canvas.restore();
  }
}
