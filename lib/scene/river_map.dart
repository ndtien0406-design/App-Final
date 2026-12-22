// Tấm bản đồ kho báu duy nhất cho màn chọn màn: mọi màn nằm chung một tờ giấy
// da, nối bằng một đường đứt nét đỏ uốn chữ S, chia vùng bằng cảnh quan.
import 'dart:math' as math;
import 'dart:ui' show PointMode;
import 'package:flutter/widgets.dart';
import '../ui/theme/decor_cache.dart';
import '../ui/theme/western_painters.dart';
import '../ui/theme/western_extras.dart';

const _riverDaylight = 0xFF8AC2BE;
const _riverSnow = 0xFF9BBAC7;

/// Một vùng trên bản đồ: tên viết tay, màn đầu tiên của vùng, có tuyết không.
class MapRegion {
  const MapRegion(this.name, this.start, {this.snowy = false});
  final String name;
  final int start;
  final bool snowy;
}

/// Toạ độ mọi thứ trên bản đồ. Vừa dùng để vẽ nền, vừa để đặt các điểm màn
/// (widget) đúng chỗ, nên hai bên luôn khớp nhau.
class TreasureMapLayout {
  TreasureMapLayout._({
    required this.size,
    required this.count,
    required this.perRow,
    required this.nodes,
    required this.scale,
    required this.columnWidth,
    required this.bandTop,
    required this.bandBottom,
  });

  /// Kích thước tự nhiên của một điểm màn (trước khi co theo [scale]).
  static const double stationWidth = 112.0;
  static const double stationHeight = 104.0;

  /// Từ mép trên của điểm màn tới tâm huy hiệu.
  static const double badgeCenter = 26.0;

  final Size size;
  final int count;
  final int perRow;
  final List<Offset> nodes;
  final double scale;

  /// Bề ngang cột trái (thẻ truy nã, la bàn).
  final double columnWidth;

  /// Dải trống giữa hai hàng (sông, nhãn vùng, thông báo).
  final double bandTop;
  final double bandBottom;

  double get bandMid => (bandTop + bandBottom) / 2;

  /// Thẻ truy nã: cao tới 236dp để chứa sao, kỷ lục và 3 mục tiêu phụ.
  Rect get poster => Rect.fromLTWH(
    12,
    10,
    columnWidth - 16,
    (size.height - 20).clamp(180.0, 236.0),
  );

  factory TreasureMapLayout(Size size, int count) {
    final w = size.width;
    final h = size.height;
    final n = math.max(1, count);
    final perRow = (n + 1) ~/ 2;
    final colW = (w * 0.215).clamp(150.0, 200.0);

    // Co điểm màn khi màn hình thấp hoặc hẹp.
    const topM = 10.0;
    const botM = 8.0;
    const bandMin = 46.0;
    var s = ((h - topM - botM - 20 - bandMin) / (2 * stationHeight)).clamp(
      0.62,
      1.0,
    );
    final left = colW + 12;
    final right = w - 18;
    double x0() => left + stationWidth * s / 2;
    double x1() => right - stationWidth * s / 2 - 8;
    final step0 = perRow > 1 ? (x1() - x0()) / (perRow - 1) : 0.0;
    if (perRow > 1) s = math.min(s, step0 / 118);
    final step = perRow > 1 ? (x1() - x0()) / (perRow - 1) : 0.0;

    final wig = 5.0 * s;
    final lower = (stationHeight - badgeCenter) * s;
    final upper = badgeCenter * s;
    final need = topM + 4 * wig + 2 * (upper + lower) + bandMin + botM;
    final extra = math.max(0.0, h - need);
    final band = bandMin + math.min(extra * 0.6, 22.0);
    final top = topM + (extra - math.min(extra * 0.6, 22.0)) / 2;
    final y1 = top + wig + upper;
    final bT = y1 + lower + wig;
    final bB = bT + band;
    final y2 = bB + wig + upper;

    final nodes = <Offset>[];
    for (var i = 0; i < n; i++) {
      if (i < perRow) {
        nodes.add(Offset(x0() + step * i, y1 + (i.isEven ? -wig : wig)));
      } else {
        final j = i - perRow;
        nodes.add(Offset(x1() - step * j, y2 + (j.isEven ? wig : -wig)));
      }
    }
    return TreasureMapLayout._(
      size: size,
      count: n,
      perRow: perRow,
      nodes: nodes,
      scale: s,
      columnWidth: colW,
      bandTop: bT,
      bandBottom: bB,
    );
  }
}

class RiverMapWidget extends StatelessWidget {
  const RiverMapWidget({
    super.key,
    required this.count,
    required this.regions,
    this.openCount = 1,
  });

  /// Số điểm màn trên bản đồ.
  final int count;
  final List<MapRegion> regions;

  /// Số màn đã mở (đường đứt nét đậm tới đây, nhạt phía sau).
  final int openCount;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _TreasureMapPainter(
        count: count,
        regions: regions,
        openCount: openCount,
      ),
      size: Size.infinite,
    ),
  );
}

class _TreasureMapPainter extends CustomPainter {
  _TreasureMapPainter({
    required this.count,
    required this.regions,
    required this.openCount,
  });

  final int count;
  final List<MapRegion> regions;
  final int openCount;

  static const _seed = 4;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 40 || size.height <= 40) return;
    // Bản đồ là nền tĩnh toàn màn: vẽ một lần thành ảnh rồi dùng lại (kể cả
    // khi lớp 3D / UI phía trên vẽ lại), thay vì phát lại hàng trăm nét vector.
    final simple = DecorDetail.isSimple;
    DecorCache.paint(
      canvas,
      size,
      (
        'treasure-map',
        count,
        openCount,
        simple,
        Object.hashAll([
          for (final r in regions) Object.hash(r.name, r.start, r.snowy),
        ]),
      ),
      (c) => _paintMap(c, size, simple),
      maxPixels: 4200000,
    );
  }

  void _paintMap(Canvas canvas, Size size, bool simple) {
    final lay = TreasureMapLayout(size, count);
    final all = Offset.zero & size;

    _paintPaper(canvas, size);

    // Ranh giới vùng tuyết: giữa màn cuối vùng trước và màn đầu vùng tuyết.
    MapRegion? snow;
    for (final r in regions) {
      if (r.snowy && r.start > 0 && r.start < count) snow = r;
    }
    final riverY = lay.bandMid + 3;
    double? snowX;
    if (snow != null) {
      final a = lay.nodes[snow.start - 1].dx;
      final b = lay.nodes[snow.start].dx;
      // Hai màn liền nhau cùng một cột (đường rẽ chữ S): ranh giới nằm sau cột.
      snowX = (a - b).abs() < 20
          ? math.min(
              size.width - 8,
              b + (TreasureMapLayout.stationWidth / 2 + 8) * lay.scale,
            )
          : (a + b) / 2;
      _paintSnowZone(canvas, size, lay, snowX, riverY);
    }
    _paintDesert(canvas, size, lay, snowX, riverY);
    _paintRiver(canvas, size, lay, snowX, riverY);
    if (snowX != null) _paintMountains(canvas, size, lay);

    if (!simple) {
      drawPaperFolds(canvas, size, seed: _seed, a: 0.8, horizontal: false);
    }

    _paintTrail(canvas, lay, riverY);

    // Viền cháy + tối góc.
    canvas.drawRect(
      all,
      Paint()
        ..shader = RadialGradient(
          radius: 0.95,
          colors: [
            const Color(0x00000000),
            const Color(0x00000000),
            kBurn.withValues(alpha: 0.5),
          ],
          stops: const [0.0, 0.6, 1.0],
        ).createShader(all),
    );
    canvas.drawRect(
      all.deflate(1.5),
      Paint()
        ..color = kBurn.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0,
    );

    _paintLabels(canvas, lay, riverY);
  }

  void _paintPaper(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kPaperHi, kCard, kPaperLo],
          stops: [0.0, 0.5, 1.0],
        ).createShader(all),
    );
    // Vết ố loang.
    for (var i = 0; i < 7; i++) {
      final c = Offset(
        westernNoise(i, 31) * size.width,
        westernNoise(i + 9, 31) * size.height,
      );
      final r = size.shortestSide * (0.28 + westernNoise(i + 18, 31) * 0.35);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              kBurn.withValues(alpha: 0.10 + 0.05 * (i % 2)),
              kBurn.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
  }

  /// Sa mạc: tông đỏ đất, chấm cát, mô đá và xương rồng ở chỗ trống.
  void _paintDesert(
    Canvas canvas,
    Size size,
    TreasureMapLayout lay,
    double? snowX,
    double riverY,
  ) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = kCoral.withValues(alpha: 0.10),
    );
    final dots = <Offset>[];
    for (var i = 0; i < 260; i++) {
      final x = westernNoise(i, 71) * size.width;
      final y = westernNoise(i + 400, 71) * size.height;
      if (snowX != null && x < snowX && y > riverY) continue;
      dots.add(Offset(x, y));
    }
    canvas.drawPoints(
      PointMode.points,
      dots,
      Paint()
        ..color = kBurn.withValues(alpha: 0.22)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );

    // Mô đá đỏ + xương rồng trong dải trống phía trên sông, né nhãn vùng.
    final base = riverY - 12;
    final from = lay.columnWidth + 24;
    final to = size.width - 90;
    if (to - from > 160) {
      double at(double t) => from + (to - from) * t;
      _mesa(canvas, Offset(at(0.1), base), 50, 18);
      _mesa(canvas, Offset(at(0.9), base), 38, 15);
      for (final t in [0.24, 0.74, 0.98]) {
        _cactus(canvas, Offset(at(t), base + 1), 15);
      }
    }
    // Xương rồng lẻ ở mép dưới phải (trống dưới màn cuối hàng dưới).
    if (snowX == null || snowX < size.width - 120) {
      _cactus(canvas, Offset(size.width - 34, size.height - 18), 17);
    }
  }

  void _mesa(Canvas c, Offset base, double w, double h) {
    final p = Path()
      ..moveTo(base.dx - w / 2, base.dy)
      ..lineTo(base.dx - w * 0.42, base.dy - h * 0.6)
      ..lineTo(base.dx - w * 0.34, base.dy - h)
      ..lineTo(base.dx + w * 0.28, base.dy - h)
      ..lineTo(base.dx + w * 0.4, base.dy - h * 0.5)
      ..lineTo(base.dx + w / 2, base.dy)
      ..close();
    c.drawPath(p, Paint()..color = kCoral.withValues(alpha: 0.6));
    c.drawPath(
      Path()
        ..moveTo(base.dx + w * 0.1, base.dy - h)
        ..lineTo(base.dx + w * 0.28, base.dy - h)
        ..lineTo(base.dx + w * 0.4, base.dy - h * 0.5)
        ..lineTo(base.dx + w / 2, base.dy)
        ..lineTo(base.dx + w * 0.12, base.dy)
        ..close(),
      Paint()..color = kLeather.withValues(alpha: 0.35),
    );
    c.drawPath(
      p,
      Paint()
        ..color = kBurn.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _cactus(Canvas c, Offset base, double h) {
    final p = Paint()
      ..color = kTeal.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 3.0;
    final top = base - Offset(0, h);
    c.drawLine(base, top, p);
    c.drawPath(
      Path()
        ..moveTo(base.dx, base.dy - h * 0.45)
        ..lineTo(base.dx - h * 0.32, base.dy - h * 0.45)
        ..lineTo(base.dx - h * 0.32, base.dy - h * 0.72),
      p..strokeWidth = 2.4,
    );
    c.drawPath(
      Path()
        ..moveTo(base.dx, base.dy - h * 0.62)
        ..lineTo(base.dx + h * 0.32, base.dy - h * 0.62)
        ..lineTo(base.dx + h * 0.32, base.dy - h * 0.85),
      p,
    );
  }

  /// Vùng tuyết: nền xanh băng nhạt, chấm tuyết, rìa lượn sóng.
  void _paintSnowZone(
    Canvas canvas,
    Size size,
    TreasureMapLayout lay,
    double snowX,
    double riverY,
  ) {
    final top = riverY + 6;
    final path = Path()..moveTo(0, top);
    for (var x = 0.0; x <= snowX; x += 8) {
      path.lineTo(x, top + 2.5 * math.sin(x / 17) + 1.5 * math.sin(x / 7));
    }
    for (var y = top; y <= size.height; y += 8) {
      path.lineTo(snowX + 5 * math.sin(y / 13) + 3 * math.sin(y / 5.3), y);
    }
    path
      ..lineTo(snowX, size.height)
      ..lineTo(0, size.height)
      ..close();
    final rect = Rect.fromLTRB(0, top, snowX + 10, size.height);
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(_riverSnow).withValues(alpha: 0.5),
            kCream.withValues(alpha: 0.8),
          ],
        ).createShader(rect),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = kMute.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    final flakes = <Offset>[];
    for (var i = 0; i < 90; i++) {
      final x = westernNoise(i, 55) * snowX;
      final y = top + 8 + westernNoise(i + 200, 55) * (size.height - top - 10);
      flakes.add(Offset(x, y));
    }
    canvas.drawPoints(
      PointMode.points,
      flakes,
      Paint()
        ..color = kPaperHi.withValues(alpha: 0.95)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    // Thông xanh rải rác ở góc phải vùng tuyết (gần màn 6/7).
    for (final dx in [-14.0, -26.0]) {
      _pine(canvas, Offset(snowX + dx, size.height - 14), 20);
    }
  }

  void _pine(Canvas c, Offset base, double h) {
    c.drawLine(
      base,
      base - Offset(0, h * 0.2),
      Paint()
        ..color = kLeather
        ..strokeWidth = 2.4,
    );
    for (var k = 0; k < 3; k++) {
      final y = base.dy - h * 0.18 - k * h * 0.26;
      final w = h * (0.36 - k * 0.08);
      c.drawPath(
        Path()
          ..moveTo(base.dx, y - h * 0.34)
          ..lineTo(base.dx + w, y)
          ..lineTo(base.dx - w, y)
          ..close(),
        Paint()..color = kTeal.withValues(alpha: 0.9),
      );
    }
  }

  /// Dãy núi tuyết ở góc dưới trái, dưới thẻ truy nã.
  void _paintMountains(Canvas canvas, Size size, TreasureMapLayout lay) {
    final baseY = size.height - 14;
    final x0 = 74.0;
    final x1 = lay.columnWidth - 8;
    if (x1 - x0 < 70) return;
    final peaks = [
      (x0 + (x1 - x0) * 0.30, 50.0, 40.0),
      (x0 + (x1 - x0) * 0.66, 62.0, 48.0),
      (x0 + (x1 - x0) * 0.98, 38.0, 32.0),
    ];
    for (final (x, h, w) in peaks) {
      _peak(canvas, Offset(x, baseY), w, h);
    }
    _pine(canvas, Offset(x0 - 2, baseY), 20);
    _pine(canvas, Offset(x0 - 12, baseY + 1), 16);
  }

  void _peak(Canvas c, Offset base, double w, double h) {
    final apex = Offset(base.dx, base.dy - h);
    final body = Path()
      ..moveTo(base.dx - w, base.dy)
      ..lineTo(apex.dx, apex.dy)
      ..lineTo(base.dx + w, base.dy)
      ..close();
    c.drawPath(body, Paint()..color = kMute.withValues(alpha: 0.55));
    c.drawPath(
      Path()
        ..moveTo(apex.dx, apex.dy)
        ..lineTo(base.dx + w, base.dy)
        ..lineTo(base.dx + w * 0.1, base.dy)
        ..lineTo(apex.dx + w * 0.05, apex.dy + h * 0.5)
        ..close(),
      Paint()..color = kInk.withValues(alpha: 0.18),
    );
    final capY = apex.dy + h * 0.38;
    final k = 0.38;
    c.drawPath(
      Path()
        ..moveTo(apex.dx, apex.dy)
        ..lineTo(apex.dx + w * k, capY)
        ..lineTo(apex.dx + w * k * 0.45, capY - h * 0.07)
        ..lineTo(apex.dx + w * k * 0.05, capY + h * 0.05)
        ..lineTo(apex.dx - w * k * 0.4, capY - h * 0.06)
        ..lineTo(apex.dx - w * k, capY)
        ..close(),
      Paint()..color = kRaised,
    );
    c.drawPath(
      body,
      Paint()
        ..color = kBurn.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..strokeJoin = StrokeJoin.round,
    );
  }

  Path _riverPath(Size size, double riverY, double fromX, double toX) {
    final p = Path();
    var first = true;
    for (var x = toX; x >= fromX; x -= 6) {
      final y = riverY + 4.5 * math.sin(x / 34) + 2.5 * math.sin(x / 13 + 1);
      if (first) {
        p.moveTo(x, y);
        first = false;
      } else {
        p.lineTo(x, y);
      }
    }
    return p;
  }

  void _paintRiver(
    Canvas canvas,
    Size size,
    TreasureMapLayout lay,
    double? snowX,
    double riverY,
  ) {
    final from = lay.columnWidth - 4;
    final split = snowX ?? from;
    void stroke(Path p, Color water) {
      canvas.drawPath(
        p,
        Paint()
          ..color = kBurn.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 13,
      );
      canvas.drawPath(
        p,
        Paint()
          ..color = water.withValues(alpha: 0.95)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 9.5,
      );
      canvas.drawPath(
        p.shift(const Offset(0, -1.8)),
        Paint()
          ..color = kRaised.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.6,
      );
    }

    stroke(
      _riverPath(size, riverY, split, size.width + 4),
      const Color(_riverDaylight),
    );
    if (snowX != null) {
      stroke(
        _riverPath(size, riverY, from, snowX + 6),
        const Color(_riverSnow),
      );
    }
  }

  /// Đường dẫn đứt nét nối 1 → n, đậm tới màn đã mở và nhạt phía sau.
  Path _trailSegment(TreasureMapLayout lay, int i) {
    final a = lay.nodes[i];
    final b = lay.nodes[i + 1];
    final path = Path()..moveTo(a.dx, a.dy);
    if ((i + 1 == lay.perRow) && lay.count > lay.perRow) {
      path.cubicTo(a.dx + 56, a.dy + 6, b.dx + 56, b.dy - 6, b.dx, b.dy);
    } else {
      final mx = (a.dx + b.dx) / 2;
      path.cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
    }
    return path;
  }

  void _paintTrail(Canvas canvas, TreasureMapLayout lay, double riverY) {
    if (count < 2) return;
    final solid = Paint()
      ..color = kStampRed.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    final faint = Paint()
      ..color = kStampRed.withValues(alpha: 0.38)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;

    // Cầu ván nhỏ ở chỗ đường rẽ cắt qua sông.
    if (count > lay.perRow) {
      final turn = _trailSegment(lay, lay.perRow - 1);
      for (final m in turn.computeMetrics()) {
        Offset? best;
        var bestD = double.infinity;
        for (var d = 0.0; d <= m.length; d += 1.5) {
          final pos = m.getTangentForOffset(d)!.position;
          final dy = (pos.dy - riverY).abs();
          if (dy < bestD) {
            bestD = dy;
            best = pos;
          }
        }
        if (best != null) _bridge(canvas, best);
      }
    }

    for (var i = 0; i + 1 < count; i++) {
      final paint = (i + 1 < openCount) ? solid : faint;
      for (final m in _trailSegment(lay, i).computeMetrics()) {
        var d = 0.0;
        while (d < m.length) {
          canvas.drawPath(m.extractPath(d, math.min(m.length, d + 9.0)), paint);
          d += 16.0;
        }
      }
    }
  }

  void _bridge(Canvas canvas, Offset c) {
    final r = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: 22, height: 21),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      r.shift(const Offset(1.5, 2)),
      Paint()..color = const Color(0x44000000),
    );
    canvas.drawRRect(r, Paint()..color = kLeatherHi);
    final line = Paint()
      ..color = kInk.withValues(alpha: 0.55)
      ..strokeWidth = 1.2;
    for (var k = -1; k <= 1; k++) {
      canvas.drawLine(
        Offset(c.dx + k * 6.0, c.dy - 10.5),
        Offset(c.dx + k * 6.0, c.dy + 10.5),
        line,
      );
    }
    canvas.drawRRect(
      r,
      Paint()
        ..color = kInk.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  void _paintLabels(Canvas canvas, TreasureMapLayout lay, double riverY) {
    for (var r = 0; r < regions.length; r++) {
      final region = regions[r];
      final end = r + 1 < regions.length ? regions[r + 1].start : count;
      final ids = [for (var i = region.start; i < end && i < count; i++) i];
      if (ids.isEmpty) continue;
      final inFirst = ids.where((i) => i < lay.perRow).length;
      final firstRow = inFirst * 2 >= ids.length;
      final cx =
          ids.map((i) => lay.nodes[i].dx).reduce((a, b) => a + b) / ids.length;
      final size = 17.0;
      final tp = TextPainter(
        text: TextSpan(
          text: region.name,
          style: TextStyle(
            fontFamily: 'RokkittSlab',
            fontStyle: FontStyle.italic,
            fontSize: size,
            letterSpacing: 1.2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final w = tp.width;
      tp.dispose();
      final y = firstRow ? riverY - 5.5 - size * 1.45 : riverY + 5.5;
      drawHandwrittenLabel(
        canvas,
        region.name,
        Offset(cx - w / 2, y),
        size,
        angle: firstRow ? -0.02 : 0.025,
        color: region.snowy ? kInk : kBurn,
      );
    }
    // La bàn ở góc dưới trái nếu đủ chỗ dưới thẻ truy nản.
    final r = 19.0;
    final c = Offset(40, lay.size.height - 62);
    if (c.dy - r * 1.7 > lay.poster.bottom - 4) {
      drawCompassRose(canvas, c, r);
    }
  }

  @override
  bool shouldRepaint(covariant _TreasureMapPainter old) =>
      old.count != count ||
      old.openCount != openCount ||
      old.regions.length != regions.length ||
      !_sameRegions(old.regions, regions);

  static bool _sameRegions(List<MapRegion> a, List<MapRegion> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i].name != b[i].name ||
          a[i].start != b[i].start ||
          a[i].snowy != b[i].snowy) {
        return false;
      }
    }
    return true;
  }
}
