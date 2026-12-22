// Western-style surfaces, icons, and animated transitions.
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import 'decor_cache.dart';

// ---- Color palette ----
const Color kWood = Color(0xFF2F241C);
const Color kWoodHi = Color(0xFF4A372A);
const Color kWoodLo = Color(0xFF1F160F);
const Color kCream = Color(0xFFF2E7D0);
const Color kCard = Color(0xFFEDE0C4);
const Color kRaised = Color(0xFFF8F1E0);
const Color kRule = Color(0xFFCDB991);
const Color kPaperHi = Color(0xFFF3E6C8);
const Color kPaperLo = Color(0xFFD9C193);
const Color kBurn = Color(0xFF6B4724);
const Color kInk = Color(0xFF2A1D14);
const Color kMute = Color(0xFF6E5C48);
const Color kLeather = Color(0xFF6A4326);
const Color kLeatherHi = Color(0xFF8F6038);
const Color kCoral = Color(0xFF9A5034);
const Color kTeal = Color(0xFF4F5B3B);
const Color kAmber = Color(0xFF7E5517);
const Color kGold = Color(0xFFB8893B);
const Color kBrassHi = Color(0xFFF0CB85);
const Color kBrassLo = Color(0xFF8A5F1E);
const Color kGood = Color(0xFF7C8A5C);
const Color kGo = Color(0xFF56653F);
const Color kDanger = Color(0xFF9C4A32);
const Color kRopeLight = Color(0xFFCDB284);
const Color kRopeDark = Color(0xFF7D6238);
const Color kSkyLow = kCream;
const Color kCommand = Color(0xF22F241C);
const Color kCommandMute = Color(0xFFCDBC9E);
const Color kActionGold = Color(0xFFF0BD6E);
const Color kActionLip = Color(0xFF9A6A26);
const Color kCommandRule = Color(0xFF5E4A39);
const Color kLocked = Color(0xFF4A4038);

/// Deterministic noise with signed 32-bit arithmetic.
double westernNoise(int i, [int seed = 0]) {
  var x = (i * 374761393 + seed * 668265263 + 1274126177).toSigned(32);
  final u1 = ((x & 0xFFFFFFFF) >> 13);
  x = ((x ^ u1) * 1103515245).toSigned(32);
  final u2 = ((x & 0xFFFFFFFF) >> 16);
  x = (x ^ u2).toSigned(32);
  return (x & 0xFFFF) / 65535.0;
}

void drawSoftShadow(
  Canvas canvas,
  Size size, {
  double corner = 10.0,
  double depth = 7.0,
  double alpha = 0.36,
}) {
  // Chất lượng Thấp: một lớp bóng thay vì bốn (bỏ bóng nặng).
  final layers = DecorDetail.isSimple ? 1 : 4;
  final paint = Paint()
    ..color = Color.fromRGBO(0, 0, 0, alpha / (layers + 0.8));
  for (var i = layers; i >= 1; i--) {
    final f = i / layers;
    final grow = depth * f * 0.75;
    final dy = depth * (0.30 + 0.45 * f);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          -grow,
          dy - grow,
          size.width + grow * 2,
          size.height + grow * 2,
        ),
        Radius.circular(corner + grow),
      ),
      paint,
    );
  }
}

void drawNail(Canvas canvas, Offset center, double r) {
  canvas.drawCircle(
    center + Offset(0, r * 0.35),
    r + 1.2,
    Paint()..color = const Color(0x66000000),
  );
  canvas.drawCircle(center, r, Paint()..color = kBrassLo);
  canvas.drawCircle(center, r * 0.80, Paint()..color = kGold);
  canvas.drawCircle(
    center - Offset(r * 0.24, r * 0.28),
    r * 0.36,
    Paint()..color = kBrassHi,
  );
}

void drawDashedLine(
  Canvas canvas,
  Offset from,
  Offset to,
  Paint paint,
  double dashOn,
  double dashOff,
) {
  final dx = to.dx - from.dx;
  final dy = to.dy - from.dy;
  final total = math.sqrt(dx * dx + dy * dy);
  if (total < 0.5) return;
  final ux = dx / total;
  final uy = dy / total;
  var pos = 0.0;
  while (pos < total) {
    final end = math.min(total, pos + dashOn);
    canvas.drawLine(
      Offset(from.dx + ux * pos, from.dy + uy * pos),
      Offset(from.dx + ux * end, from.dy + uy * end),
      paint,
    );
    pos += dashOn + dashOff;
  }
}

void drawDashedRRect(
  Canvas canvas,
  RRect rrect,
  Paint paint,
  double dashOn,
  double dashOff,
) {
  // Mọi đoạn đứt gộp thành một Path, tính một lần cho mỗi (khung, nhịp).
  canvas.drawPath(DashPathCache.rrect(rrect, dashOn, dashOff), paint);
}

void drawRopeSegment(Canvas canvas, Offset from, Offset to, double width) {
  canvas.drawLine(
    from,
    to,
    Paint()
      ..color = kRopeDark
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round,
  );
  canvas.drawLine(
    from,
    to,
    Paint()
      ..color = kRopeLight
      ..strokeWidth = width * 0.7
      ..strokeCap = StrokeCap.round,
  );
  drawDashedLine(
    canvas,
    from,
    to,
    Paint()
      ..color = kRopeDark.withValues(alpha: 0.7)
      ..strokeWidth = width * 0.7
      ..strokeCap = StrokeCap.butt,
    width * 0.32,
    width * 0.78,
  );
}

class PlankBox extends StatelessWidget {
  const PlankBox({
    super.key,
    required this.child,
    this.fill = kWood,
    this.rivets = true,
    this.corner = 10.0,
    this.shadow = true,
    this.seed = 1,
    this.padding,
  });

  final Widget child;
  final Color fill;
  final bool rivets;
  final double corner;
  final bool shadow;
  final int seed;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: PlankPainter(
        fill: fill,
        rivets: rivets,
        corner: corner,
        shadow: shadow,
        seed: seed,
      ),
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );
  }
}

class PlankPainter extends CustomPainter {
  const PlankPainter({
    this.fill = kWood,
    this.rivets = true,
    this.corner = 10.0,
    this.shadow = true,
    this.seed = 1,
    this.overlayColor,
  });

  final Color fill;
  final bool rivets;
  final double corner;
  final bool shadow;
  final int seed;
  final Color? overlayColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final simple = DecorDetail.isSimple;
    DecorCache.paint(
      canvas,
      size,
      ('plank', fill, rivets, corner, shadow, seed, overlayColor, simple),
      (c) => _paintPlank(c, size, simple),
      bleed: shadow ? 14.0 : 2.0,
    );
  }

  void _paintPlank(Canvas canvas, Size size, bool simple) {
    final w = size.width;
    final h = size.height;
    if (shadow) drawSoftShadow(canvas, size, corner: corner);

    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(corner));
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(fill, const Color(0xFFFFFFFF), 0.10)!,
            fill,
            Color.lerp(fill, const Color(0xFF000000), 0.24)!,
          ],
        ).createShader(rect),
    );

    final dark = Path();
    final light = Path();
    const gap = 6.5;
    var y = gap * 0.8;
    var i = 0;
    // Chất lượng Thấp: bỏ vân gỗ và mắt gỗ, giữ nền phẳng + viền + đinh.
    while (!simple && y < h - corner * 0.4) {
      final inset = corner * 0.5 + westernNoise(i, seed) * w * 0.12;
      final end = w - corner * 0.5 - westernNoise(i + 99, seed) * w * 0.12;
      final wave = (westernNoise(i + 7, seed) - 0.5) * 3.0;
      final p = (i % 3 == 1) ? light : dark;
      if (end > inset) {
        p.moveTo(inset, y);
        p.cubicTo(
          inset + (end - inset) * 0.3,
          y + wave,
          inset + (end - inset) * 0.7,
          y - wave,
          end,
          y,
        );
      }
      y += gap * (0.8 + westernNoise(i + 3, seed) * 0.9);
      i++;
    }

    if (!simple) {
      canvas.drawPath(
        dark,
        Paint()
          ..color = const Color(0x26000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
      canvas.drawPath(
        light,
        Paint()
          ..color = const Color(0x0BFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }

    if (!simple && w > 130.0 && h > 36.0) {
      final knot = Offset(
        w * (0.25 + westernNoise(5, seed) * 0.5),
        h * (0.35 + westernNoise(6, seed) * 0.3),
      );
      canvas.drawOval(
        Rect.fromCenter(center: knot, width: 18, height: 8),
        Paint()
          ..color = const Color(0x29000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      canvas.drawOval(
        Rect.fromCenter(center: knot, width: 9, height: 4),
        Paint()
          ..color = const Color(0x1F000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }

    canvas.drawLine(
      Offset(corner, 1.0),
      Offset(w - corner, 1.0),
      Paint()
        ..color = const Color(0x21FFFFFF)
        ..strokeWidth = 1.0,
    );
    canvas.drawLine(
      Offset(corner, h - 1.2),
      Offset(w - corner, h - 1.2),
      Paint()
        ..color = const Color(0x57000000)
        ..strokeWidth = 2.0,
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = const Color(0x80000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    if (overlayColor != null && overlayColor!.a > 0) {
      canvas.drawRRect(rrect, Paint()..color = overlayColor!);
    }

    if (rivets && w >= 60.0 && h >= 36.0) {
      const inset = 7.5;
      const nailR = 2.6;
      for (final pos in [
        const Offset(inset, inset),
        Offset(w - inset, inset),
        Offset(inset, h - inset),
        Offset(w - inset, h - inset),
      ]) {
        drawNail(canvas, pos, nailR);
      }
    }
  }

  @override
  bool shouldRepaint(covariant PlankPainter old) =>
      old.fill != fill ||
      old.rivets != rivets ||
      old.corner != corner ||
      old.shadow != shadow ||
      old.seed != seed ||
      old.overlayColor != overlayColor;
}

Path buildTornPath(double w, double h, double step, double amp, int seed) {
  final p = Path();
  final cut = amp * 2.6;
  var i = 0;
  double j() {
    final n = westernNoise(i++, seed);
    return amp * n * (n > 0.92 ? 2.3 : 1.0);
  }

  p.moveTo(cut, j());
  var x = cut + step;
  while (x < w - cut) {
    p.lineTo(x, j());
    x += step;
  }
  p.lineTo(w - cut, j());
  p.lineTo(w - j(), cut);
  var y = cut + step;
  while (y < h - cut) {
    p.lineTo(w - j(), y);
    y += step;
  }
  p.lineTo(w - j(), h - cut);
  p.lineTo(w - cut, h - j());
  x = w - cut - step;
  while (x > cut) {
    p.lineTo(x, h - j());
    x -= step;
  }
  p.lineTo(cut, h - j());
  p.lineTo(j(), h - cut);
  y = h - cut - step;
  while (y > cut) {
    p.lineTo(j(), y);
    y -= step;
  }
  p.lineTo(j(), cut);
  p.close();
  return p;
}

class ParchmentBox extends StatelessWidget {
  const ParchmentBox({
    super.key,
    required this.child,
    this.fill = kPaperHi,
    this.rivets = true,
    this.shadow = true,
    this.burn = true,
    this.seed = 3,
    this.step = 7.0,
    this.tear = 1.6,
    this.padding,
  });

  final Widget child;
  final Color fill;
  final bool rivets;
  final bool shadow;
  final bool burn;
  final int seed;
  final double step;
  final double tear;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: ParchmentPainter(
        fill: fill,
        rivets: rivets,
        shadow: shadow,
        burn: burn,
        seed: seed,
        step: step,
        tear: tear,
      ),
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );
  }
}

class ParchmentPainter extends CustomPainter {
  const ParchmentPainter({
    this.fill = kPaperHi,
    this.rivets = true,
    this.shadow = true,
    this.burn = true,
    this.seed = 3,
    this.step = 7.0,
    this.tear = 1.6,
  });

  final Color fill;
  final bool rivets;
  final bool shadow;
  final bool burn;
  final int seed;
  final double step;
  final double tear;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 4 || size.height <= 4) return;
    final simple = DecorDetail.isSimple;
    DecorCache.paint(
      canvas,
      size,
      ('parchment', fill, rivets, shadow, burn, seed, step, tear, simple),
      (c) => _paintParchment(c, size, simple),
      bleed: shadow ? 16.0 : 2.0,
    );
  }

  void _paintParchment(Canvas canvas, Size size, bool simple) {
    final w = size.width;
    final h = size.height;
    if (shadow) {
      drawSoftShadow(canvas, size, corner: 6.0, depth: 9.0, alpha: 0.42);
    }

    final path = buildTornPath(w, h, step, tear, seed);
    final rect = Offset.zero & size;
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [fill, Color.lerp(fill, kPaperLo, 0.45)!],
        ).createShader(rect),
    );

    canvas.save();
    canvas.clipPath(path);
    final stain1 = Offset(
      w * (0.2 + westernNoise(1, seed) * 0.2),
      h * (0.3 + westernNoise(2, seed) * 0.4),
    );
    final stain2 = Offset(
      w * (0.6 + westernNoise(3, seed) * 0.3),
      h * (0.5 + westernNoise(4, seed) * 0.4),
    );
    final stainR = math.min(w, h) * 0.45;
    if (!simple) {
      canvas.drawCircle(
        stain1,
        stainR,
        Paint()..color = kBurn.withValues(alpha: 0.07),
      );
      canvas.drawCircle(
        stain2,
        stainR * 0.8,
        Paint()..color = kBurn.withValues(alpha: 0.06),
      );
    }

    final fibres = Path();
    var yy = 10.0;
    var k = 0;
    // Chất lượng Thấp: bỏ vết ố và sợi giấy.
    while (!simple && yy < h - 8.0) {
      final x0 = westernNoise(k, seed + 5) * w * 0.8;
      fibres.moveTo(x0, yy);
      fibres.lineTo(
        x0 + 14.0 + westernNoise(k + 40, seed) * 30.0,
        yy + (westernNoise(k + 70, seed) - 0.5) * 3.0,
      );
      yy += 15.0 + westernNoise(k + 9, seed) * 18.0;
      k++;
    }
    if (!simple) {
      canvas.drawPath(
        fibres,
        Paint()
          ..color = kBurn.withValues(alpha: 0.07)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }

    if (burn) {
      if (!simple) {
        canvas.drawPath(
          path,
          Paint()
            ..color = kBurn.withValues(alpha: 0.09)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 22.0,
        );
        canvas.drawPath(
          path,
          Paint()
            ..color = kBurn.withValues(alpha: 0.13)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 11.0,
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = kBurn.withValues(alpha: 0.30)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5,
      );
    }
    canvas.restore();

    if (rivets) {
      drawNail(canvas, const Offset(15.0, 13.0), 3.0);
      drawNail(canvas, Offset(w - 15.0, 13.0), 3.0);
    }
  }

  @override
  bool shouldRepaint(covariant ParchmentPainter old) =>
      old.fill != fill ||
      old.rivets != rivets ||
      old.shadow != shadow ||
      old.burn != burn ||
      old.seed != seed ||
      old.step != step ||
      old.tear != tear;
}

class RopeFrame extends StatelessWidget {
  const RopeFrame({
    super.key,
    required this.child,
    this.corner = 10.0,
    this.width = 3.5,
  });

  final Widget child;
  final double corner;
  final double width;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _RopeFramePainter(corner: corner, width: width),
      child: child,
    );
  }
}

class _RopeFramePainter extends CustomPainter {
  const _RopeFramePainter({required this.corner, required this.width});
  final double corner;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = width * 0.6;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        inset,
        inset,
        size.width - inset * 2,
        size.height - inset * 2,
      ),
      Radius.circular(corner),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = kRopeDark
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = kRopeLight
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * 0.68,
    );
    drawDashedRRect(
      canvas,
      rrect,
      Paint()
        ..color = kRopeDark.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * 0.68,
      width * 0.3,
      width * 0.75,
    );
  }

  @override
  bool shouldRepaint(covariant _RopeFramePainter old) =>
      old.corner != corner || old.width != width;
}

class RopeDivider extends StatelessWidget {
  const RopeDivider({super.key, this.margin});
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final bar = SizedBox(
      height: 7,
      width: double.infinity,
      child: CustomPaint(painter: const _RopeDividerPainter()),
    );
    return margin != null ? Padding(padding: margin!, child: bar) : bar;
  }
}

class _RopeDividerPainter extends CustomPainter {
  const _RopeDividerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    drawRopeSegment(canvas, Offset(4, y), Offset(size.width - 4, y), 3.2);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

void drawSheriffBadge(
  Canvas canvas,
  Size size, {
  required bool on,
  Color off = const Color(0x553B2A1E),
  int points = 5,
}) {
  final s = math.min(size.width, size.height);
  final c = Offset(size.width / 2, size.height / 2);
  final outer = s * 0.36;
  final inner = s * 0.15;
  final ball = s * 0.075;
  final path = Path();
  for (var i = 0; i < points * 2; i++) {
    final a = -math.pi / 2 + i * math.pi / points;
    final r = i % 2 == 0 ? outer : inner;
    final x = c.dx + math.cos(a) * r;
    final y = c.dy + math.sin(a) * r;
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  path.close();

  Offset tipAt(int k) {
    final a = -math.pi / 2 + 2 * k * math.pi / points;
    return Offset(c.dx + math.cos(a) * outer, c.dy + math.sin(a) * outer);
  }

  if (on) {
    canvas.drawPath(
      path,
      Paint()
        ..color = kBrassLo
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.07
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kBrassHi, kGold, kBrassLo.withValues(alpha: 0.95)],
        ).createShader(Rect.fromCircle(center: c, radius: outer)),
    );
    for (var k = 0; k < points; k++) {
      final t = tipAt(k);
      canvas.drawCircle(t, ball * 1.18, Paint()..color = kBrassLo);
      canvas.drawCircle(
        t - Offset(ball * 0.12, ball * 0.14),
        ball * 0.92,
        Paint()..color = kBrassHi,
      );
    }
    canvas.drawCircle(c, s * 0.075, Paint()..color = kBrassLo);
    canvas.drawCircle(
      c - Offset(s * 0.01, s * 0.012),
      s * 0.045,
      Paint()..color = kBrassHi,
    );
  } else {
    canvas.drawPath(path, Paint()..color = off);
    canvas.drawPath(
      path,
      Paint()
        ..color = off
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.04
        ..strokeJoin = StrokeJoin.round,
    );
    for (var k = 0; k < points; k++) {
      canvas.drawCircle(tipAt(k), ball, Paint()..color = off);
    }
  }
}

class SheriffStar extends StatelessWidget {
  const SheriffStar({
    super.key,
    required this.size,
    this.on = true,
    this.off = const Color(0x553B2A1E),
  });

  final double size;
  final bool on;
  final Color off;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SheriffStarPainter(on: on, off: off),
      ),
    );
  }
}

class _SheriffStarPainter extends CustomPainter {
  const _SheriffStarPainter({required this.on, required this.off});
  final bool on;
  final Color off;

  @override
  void paint(Canvas canvas, Size size) =>
      drawSheriffBadge(canvas, size, on: on, off: off);

  @override
  bool shouldRepaint(covariant _SheriffStarPainter old) =>
      old.on != on || old.off != off;
}

class Horseshoe extends StatelessWidget {
  const Horseshoe({super.key, required this.size, this.color = kBrassHi});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _HorseshoePainter(color)),
    );
  }
}

class _HorseshoePainter extends CustomPainter {
  const _HorseshoePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = s * 0.2;
    final pad = stroke / 2 + s * 0.04;
    final rect = Rect.fromLTWH(pad, pad, s - pad * 2, s - pad * 2);
    const startRad = -25.0 * math.pi / 180.0;
    const sweepRad = 230.0 * math.pi / 180.0;

    canvas.drawArc(
      rect.shift(Offset(0, s * 0.03)),
      startRad,
      sweepRad,
      false,
      Paint()
        ..color = const Color(0x59000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt,
    );
    canvas.drawArc(
      rect,
      startRad,
      sweepRad,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt,
    );

    final cx = s / 2;
    final cy = s / 2;
    final rr = (s - pad * 2) / 2;
    for (final a in [-5, 25, 60, 90, 120, 155, 185]) {
      final ang = a * math.pi / 180.0;
      canvas.drawCircle(
        Offset(cx + math.cos(ang) * rr, cy + math.sin(ang) * rr),
        stroke * 0.14,
        Paint()..color = kWood.withValues(alpha: 0.75),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HorseshoePainter old) => old.color != color;
}

class InkStamp extends StatelessWidget {
  const InkStamp({
    super.key,
    required this.text,
    required this.color,
    this.fontSize = 20.0,
  });

  final String text;
  final Color color;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _InkStampPainter(color),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        child: Text(
          text,
          maxLines: 1,
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            height: 1.25,
            fontFamily: 'RokkittSlab',
            fontWeight: FontWeight.w400,
            letterSpacing: 1.0,
          ),
        ),
      ),
    );
  }
}

class _InkStampPainter extends CustomPainter {
  const _InkStampPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(5)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(5, 5, w - 10, h - 10),
        const Radius.circular(3),
      ),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    final speckPaint = Paint()..color = kPaperHi.withValues(alpha: 0.85);
    for (var it = 0; it < 26; it++) {
      final p = Offset(westernNoise(it, 11) * w, westernNoise(it + 50, 11) * h);
      final rad = 0.6 + westernNoise(it + 90, 11) * 1.6;
      canvas.drawCircle(p, rad, speckPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _InkStampPainter old) => old.color != color;
}

class DesertBannerPainter extends CustomPainter {
  const DesertBannerPainter({this.dusk = false});
  final bool dusk;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final sky = dusk ? const Color(0xFF8A5A40) : const Color(0xFFC9A26A);
    final sun = dusk ? const Color(0xFFE0A15C) : const Color(0xFFEAD08F);
    final far = dusk ? const Color(0xFF6D4332) : const Color(0xFFA9754F);
    final near = dusk ? const Color(0xFF4B2E24) : const Color(0xFF7C4B33);
    const ground = Color(0xFF3E2A1F);

    canvas.drawRect(Offset.zero & size, Paint()..color = sky);
    canvas.drawCircle(
      Offset(w * 0.78, h * 0.30),
      h * 0.20,
      Paint()..color = sun,
    );

    final mesa1 = Path()
      ..moveTo(0, h * 0.78)
      ..lineTo(0, h * 0.55)
      ..lineTo(w * 0.10, h * 0.55)
      ..lineTo(w * 0.13, h * 0.38)
      ..lineTo(w * 0.30, h * 0.38)
      ..lineTo(w * 0.33, h * 0.55)
      ..lineTo(w * 0.52, h * 0.55)
      ..lineTo(w * 0.55, h * 0.45)
      ..lineTo(w * 0.70, h * 0.45)
      ..lineTo(w * 0.74, h * 0.60)
      ..lineTo(w, h * 0.60)
      ..lineTo(w, h * 0.80)
      ..close();
    canvas.drawPath(mesa1, Paint()..color = far);

    final mesa2 = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.76)
      ..lineTo(w * 0.18, h * 0.76)
      ..lineTo(w * 0.22, h * 0.66)
      ..lineTo(w * 0.40, h * 0.66)
      ..lineTo(w * 0.45, h * 0.82)
      ..lineTo(w * 0.80, h * 0.82)
      ..lineTo(w * 0.84, h * 0.72)
      ..lineTo(w, h * 0.72)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(mesa2, Paint()..color = near);

    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.9, w, h * 0.1),
      Paint()..color = ground,
    );

    final cx = w * 0.62;
    final cb = h * 0.84;
    const cw = 2.4;
    final cactusPaint = Paint()
      ..color = const Color(0xFF55633F)
      ..strokeWidth = cw
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(cx, cb),
      Offset(cx, cb - h * 0.34),
      cactusPaint..strokeWidth = cw * 1.5,
    );
    cactusPaint.strokeWidth = cw;
    canvas.drawLine(
      Offset(cx, cb - h * 0.10),
      Offset(cx - h * 0.10, cb - h * 0.10),
      cactusPaint,
    );
    canvas.drawLine(
      Offset(cx - h * 0.10, cb - h * 0.10),
      Offset(cx - h * 0.10, cb - h * 0.22),
      cactusPaint,
    );
    canvas.drawLine(
      Offset(cx, cb - h * 0.18),
      Offset(cx + h * 0.09, cb - h * 0.18),
      cactusPaint,
    );
    canvas.drawLine(
      Offset(cx + h * 0.09, cb - h * 0.18),
      Offset(cx + h * 0.09, cb - h * 0.27),
      cactusPaint,
    );

    final y0 = h * 0.90;
    final y1 = h * 0.66;
    final x0 = w * 0.82;
    final seg = (w * 0.18) / 4;
    final trussPaint = Paint()
      ..color = const Color(0xFF241911)
      ..strokeWidth = cw
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x0 - seg * 0.3, y0), Offset(w, y0), trussPaint);
    trussPaint.strokeWidth = cw * 0.7;
    for (var i = 0; i < 4; i++) {
      final a = Offset(x0 + seg * i, y0);
      final b = Offset(x0 + seg * (i + 0.5), y1);
      final c = Offset(x0 + seg * (i + 1), y0);
      canvas.drawLine(a, b, trussPaint);
      canvas.drawLine(b, c, trussPaint);
    }
    canvas.drawLine(
      Offset(x0 + seg * 0.5, y1),
      Offset(x0 + seg * 3.5, y1),
      trussPaint,
    );
  }

  @override
  bool shouldRepaint(covariant DesertBannerPainter old) => old.dusk != dusk;
}

class SaloonDoorPainter extends CustomPainter {
  const SaloonDoorPainter({required this.left});
  final bool left;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const board = 46.0;
    final count = (w / board).toInt() + 1;
    const woods = [
      Color(0xFF4A3626),
      Color(0xFF3F2E21),
      Color(0xFF52392A),
      Color(0xFF433022),
    ];
    const braceH = 26.0;
    final braceY = h * 0.5 - braceH / 2;

    for (var i = 0; i < count; i++) {
      final x = i * board;
      final bw = math.min(board, w - x);
      if (bw <= 0) break;
      canvas.drawRect(
        Rect.fromLTWH(x, 0, bw, h),
        Paint()..color = woods[i % woods.length],
      );
      for (var g = 0; g < 9; g++) {
        final gx = x + 5.0 + westernNoise(i * 9 + g, 21) * (bw - 10.0);
        canvas.drawLine(
          Offset(gx, 0),
          Offset(gx + (westernNoise(g, i) - 0.5) * 6.0, h),
          Paint()
            ..color = const Color(0x21000000)
            ..strokeWidth = 1.0,
        );
      }
      canvas.drawRect(
        Rect.fromLTWH(x + bw - 2.0, 0, 2.0, h),
        Paint()..color = const Color(0x8C000000),
      );
      canvas.drawRect(
        Rect.fromLTWH(x, 0, 2.0, h),
        Paint()..color = const Color(0x0FFFFFFF),
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(0, braceY, w, braceH),
      Paint()..color = const Color(0xFF2A1D14),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, braceY + braceH - 2.0, w, 2.0),
      Paint()..color = const Color(0x66000000),
    );
    for (var i = 0; i < count; i++) {
      final cx = i * board + board / 2;
      if (cx < w) drawNail(canvas, Offset(cx, braceY + braceH / 2), 3.0);
    }
    final edgeX = left ? w - 6.0 : 0.0;
    canvas.drawRect(
      Rect.fromLTWH(edgeX, 0, 6.0, h),
      Paint()..color = const Color(0xFF1B130D),
    );
  }

  @override
  bool shouldRepaint(covariant SaloonDoorPainter old) => old.left != left;
}
