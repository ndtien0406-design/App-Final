// Bộ nhận diện Viễn Tây bổ sung: vân gỗ, nếp giấy, vết cháy, tem đỏ, áp phích
// truy nã, điện tín, sa mạc hoàng hôn, la bàn/X đỏ cho bản đồ kho báu.
// Chỉ thêm API mới; không đổi API có sẵn của theme.
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'decor_cache.dart';
import 'motion.dart';
import 'western_icon.dart';
import 'western_painters.dart';

// ---- Màu bổ sung ----
const Color kStampRed = Color(0xFFA23A2A);
const Color kIron = Color(0xFF2B2622);
const Color kIronHi = Color(0xFF4A423A);
const Color kVelvet = Color(0xFF7A2A25);
const Color kVelvetDark = Color(0xFF4A1914);
const Color kTelegram = Color(0xFFEFE2B8);
const Color kDuskTop = Color(0xFF3A2A44);
const Color kDuskMid = Color(0xFFB4533A);
const Color kDuskLow = Color(0xFFF0A24E);

// ---- Hàm vẽ dùng chung ----

/// Vân gỗ ngang: các đường gợn nhẹ và vài mắt gỗ. Gọi trong vùng đã clip.
void drawWoodGrain(
  Canvas canvas,
  Rect rect, {
  int seed = 1,
  double alpha = 0.18,
  double gap = 6.0,
}) {
  final dark = Paint()
    ..color = Color.fromRGBO(0, 0, 0, alpha)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.9;
  final light = Paint()
    ..color = Color.fromRGBO(255, 240, 210, alpha * 0.30)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.8;
  var y = rect.top + 3.0;
  var i = 0;
  while (y < rect.bottom - 1.0 && i < 200) {
    final x0 = rect.left + westernNoise(i, seed) * rect.width * 0.25;
    final x1 = rect.right - westernNoise(i + 30, seed) * rect.width * 0.25;
    final wave = (westernNoise(i + 60, seed) - 0.5) * 3.0;
    final path = Path()
      ..moveTo(x0, y)
      ..cubicTo(
        x0 + (x1 - x0) * 0.3,
        y + wave,
        x0 + (x1 - x0) * 0.7,
        y - wave,
        x1,
        y + wave * 0.4,
      );
    canvas.drawPath(path, dark);
    canvas.drawPath(path.shift(const Offset(0, 1.3)), light);
    y += gap * (0.7 + westernNoise(i + 9, seed) * 0.9);
    i++;
  }
  if (rect.width > 90 && rect.height > 30) {
    final knot = Offset(
      rect.left + rect.width * (0.2 + westernNoise(3, seed) * 0.6),
      rect.top + rect.height * (0.3 + westernNoise(4, seed) * 0.4),
    );
    for (var k = 3; k >= 1; k--) {
      canvas.drawOval(
        Rect.fromCenter(center: knot, width: 6.0 * k + 4, height: 3.0 * k + 2),
        dark,
      );
    }
  }
}

/// Nếp gấp giấy: hai đường gấp dọc/ngang có bóng và vệt sáng. Gọi trong clip.
void drawPaperFolds(
  Canvas canvas,
  Size size, {
  int seed = 3,
  double a = 1.0,
  bool horizontal = true,
}) {
  final w = size.width;
  final h = size.height;
  if (w < 40 || h < 40) return;
  final shade = Paint()
    ..color = Color.fromRGBO(60, 35, 10, 0.16 * a)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.3;
  final lit = Paint()
    ..color = Color.fromRGBO(255, 250, 230, 0.35 * a)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6;
  final vx = w * (0.30 + westernNoise(11, seed) * 0.4);
  final hy = h * (0.40 + westernNoise(12, seed) * 0.25);
  Path jag(Offset a0, Offset b0) {
    final p = Path()..moveTo(a0.dx, a0.dy);
    const n = 9;
    for (var i = 1; i <= n; i++) {
      final t = i / n;
      final j = (westernNoise(i + (a0.dx * 7).toInt(), seed) - 0.5) * 2.2;
      final horizontal = (b0.dx - a0.dx).abs() > (b0.dy - a0.dy).abs();
      p.lineTo(
        a0.dx + (b0.dx - a0.dx) * t + (horizontal ? 0 : j),
        a0.dy + (b0.dy - a0.dy) * t + (horizontal ? j : 0),
      );
    }
    return p;
  }

  final v = jag(Offset(vx, 0), Offset(vx + 4, h));
  final hz = jag(Offset(0, hy), Offset(w, hy - 3));
  canvas.drawPath(v, shade);
  canvas.drawPath(v.shift(const Offset(1.6, 0)), lit);
  if (horizontal) {
    canvas.drawPath(hz, shade);
    canvas.drawPath(hz.shift(const Offset(0, 1.6)), lit);
  }
}

/// Vết cháy xém ở góc và một vết cháy lỗ chỗ gần mép. Gọi trong vùng clip.
void drawBurnMarks(
  Canvas canvas,
  Size size, {
  int seed = 3,
  double a = 1.0,
  bool scorchBlob = true,
}) {
  final w = size.width;
  final h = size.height;
  if (w < 40 || h < 30) return;
  final r = math.min(w, h) * 0.30;
  final corners = [Offset.zero, Offset(w, 0), Offset(0, h), Offset(w, h)];
  for (var i = 0; i < 4; i++) {
    final strength = 0.18 + westernNoise(i + 20, seed) * 0.30;
    final rr = r * (0.7 + westernNoise(i + 24, seed) * 0.6);
    canvas.drawCircle(
      corners[i],
      rr,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.fromRGBO(70, 38, 12, strength * a),
            const Color(0x00462610),
          ],
        ).createShader(Rect.fromCircle(center: corners[i], radius: rr)),
    );
  }
  if (!scorchBlob) return;
  // Vết cháy xém: blob không đều.
  final c = Offset(
    w * (westernNoise(30, seed) > 0.5 ? 0.86 : 0.12),
    h * (0.62 + westernNoise(31, seed) * 0.3),
  );
  final rad = math.min(w, h) * 0.07 + 4.0;
  final blob = Path();
  const n = 11;
  for (var i = 0; i < n; i++) {
    final ang = i * 2 * math.pi / n;
    final rr = rad * (0.65 + westernNoise(i + 40, seed) * 0.6);
    final p = Offset(c.dx + math.cos(ang) * rr, c.dy + math.sin(ang) * rr);
    if (i == 0) {
      blob.moveTo(p.dx, p.dy);
    } else {
      blob.lineTo(p.dx, p.dy);
    }
  }
  blob.close();
  canvas.drawPath(
    blob,
    Paint()
      ..color = Color.fromRGBO(60, 30, 10, 0.20 * a)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.0
      ..strokeJoin = StrokeJoin.round,
  );
  canvas.drawPath(blob, Paint()..color = Color.fromRGBO(34, 20, 10, 0.55 * a));
}

/// Mối khâu chỉ quanh một RRect (dạng đường đứt, có bóng chỉ).
void drawStitching(Canvas canvas, RRect rrect, Color thread, {double w = 1.2}) {
  drawDashedRRect(
    canvas,
    rrect.shift(const Offset(0, 0.8)),
    Paint()
      ..color = const Color(0x40000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w,
    3.4,
    2.6,
  );
  drawDashedRRect(
    canvas,
    rrect,
    Paint()
      ..color = thread
      ..style = PaintingStyle.stroke
      ..strokeWidth = w,
    3.4,
    2.6,
  );
}

/// Kẹp góc bằng sắt rèn có đinh tán.
void drawIronCorner(Canvas canvas, Offset corner, int sx, int sy, double len) {
  final p = Path()
    ..moveTo(corner.dx, corner.dy + sy * len)
    ..lineTo(corner.dx, corner.dy)
    ..lineTo(corner.dx + sx * len, corner.dy);
  canvas.drawPath(
    p.shift(const Offset(0, 1.2)),
    Paint()
      ..color = const Color(0x55000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.0
      ..strokeCap = StrokeCap.square,
  );
  canvas.drawPath(
    p,
    Paint()
      ..color = kIron
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.square,
  );
  canvas.drawPath(
    p,
    Paint()
      ..color = kIronHi
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.square,
  );
  drawNail(canvas, corner + Offset(sx * 5.0, sy * 5.0), 2.2);
}

/// Đinh ghim (pushpin) đỏ đồng.
void drawPushPin(Canvas canvas, Offset c, double r, {Color color = kStampRed}) {
  canvas.drawCircle(
    c + Offset(r * 0.35, r * 0.7),
    r * 1.05,
    Paint()..color = const Color(0x55000000),
  );
  canvas.drawCircle(c, r, Paint()..color = Color.lerp(color, kInk, 0.35)!);
  canvas.drawCircle(c, r * 0.78, Paint()..color = color);
  canvas.drawCircle(
    c - Offset(r * 0.25, r * 0.28),
    r * 0.3,
    Paint()..color = const Color(0xAAFFFFFF),
  );
}

// ---- Giấy cũ có nếp gấp, vết cháy ----

class AgedPaperBox extends StatelessWidget {
  const AgedPaperBox({
    super.key,
    required this.child,
    this.fill = kPaperHi,
    this.seed = 3,
    this.rivets = true,
    this.shadow = true,
    this.folds = true,
    this.scorch = true,
    this.padding,
  });

  final Widget child;
  final Color fill;
  final int seed;
  final bool rivets;
  final bool shadow;
  final bool folds;
  final bool scorch;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: ParchmentPainter(
        fill: fill,
        rivets: rivets,
        shadow: shadow,
        seed: seed,
      ),
      foregroundPainter: _AgedOverlayPainter(
        seed: seed,
        folds: folds,
        scorch: scorch,
      ),
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );
  }
}

class _AgedOverlayPainter extends CustomPainter {
  const _AgedOverlayPainter({
    required this.seed,
    required this.folds,
    required this.scorch,
  });
  final int seed;
  final bool folds;
  final bool scorch;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 8 || size.height <= 8) return;
    // Chất lượng Thấp: bỏ hẳn nếp gấp và vết cháy.
    if (DecorDetail.isSimple) return;
    DecorCache.paint(
      canvas,
      size,
      ('aged', seed, folds, scorch),
      (c) {
        c.clipPath(buildTornPath(size.width, size.height, 7.0, 1.6, seed));
        if (folds) drawPaperFolds(c, size, seed: seed);
        if (scorch) drawBurnMarks(c, size, seed: seed);
      },
    );
  }

  @override
  bool shouldRepaint(covariant _AgedOverlayPainter old) =>
      old.seed != seed || old.folds != folds || old.scorch != scorch;
}

// ---- Tem đỏ ----

/// Con dấu đỏ nghiêng, viền kép, loang mực. Dùng cho "ĐÃ BẮT", "NHIỆM VỤ".
class BountyStamp extends StatelessWidget {
  const BountyStamp({
    super.key,
    required this.text,
    this.color = kStampRed,
    this.fontSize = 18.0,
    this.angle = -0.12,
  });

  final String text;
  final Color color;
  final double fontSize;
  final double angle;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: angle,
      child: Opacity(
        opacity: 0.92,
        child: InkStamp(text: text, color: color, fontSize: fontSize),
      ),
    );
  }
}

// ---- Áp phích truy nã ----

class WantedPoster extends StatelessWidget {
  const WantedPoster({
    super.key,
    required this.child,
    this.title = 'TRUY NÃ',
    this.reward,
    this.tilt = 0.0,
    this.seed = 5,
    this.titleSize = 26.0,
    this.scorch = true,
    this.padding = const EdgeInsets.fromLTRB(18, 12, 18, 14),
    this.rules = true,
  });

  /// Có vẽ hai đường kẻ đôi dưới tiêu đề và trên dòng thưởng hay không.
  final bool rules;

  final Widget child;
  final String title;

  /// Dòng "Tiền thưởng" ở chân áp phích (null = không hiện).
  final String? reward;
  final double tilt;
  final int seed;
  final double titleSize;

  /// Vết cháy xém ở góc giấy (tắt khi nó đè lên chữ).
  final bool scorch;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final body = AgedPaperBox(
      seed: seed,
      scorch: scorch,
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            style: TextStyle(
              color: kInk,
              fontFamily: 'RokkittSlab',
              fontSize: titleSize,
              height: 1.15,
              letterSpacing: 6,
            ),
          ),
          if (rules) const _DoubleRule() else const SizedBox(height: 4),
          const SizedBox(height: 6),
          child,
          if (reward != null) ...[
            const SizedBox(height: 6),
            if (rules) const _DoubleRule(),
            const SizedBox(height: 4),
            Text(
              reward!,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kStampRed,
                fontFamily: 'RokkittSlab',
                fontSize: 16,
                height: 1.2,
                letterSpacing: 1.0,
              ),
            ),
          ],
        ],
      ),
    );
    if (tilt == 0.0) return body;
    return Transform.rotate(angle: tilt, child: body);
  }
}

class _DoubleRule extends StatelessWidget {
  const _DoubleRule();
  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 6,
    child: CustomPaint(painter: _DoubleRulePainter()),
  );
}

class _DoubleRulePainter extends CustomPainter {
  const _DoubleRulePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = kInk.withValues(alpha: 0.75)
      ..strokeWidth = 1.4;
    canvas.drawLine(Offset(0, 1.5), Offset(size.width, 1.5), p);
    p.strokeWidth = 0.8;
    canvas.drawLine(Offset(0, 4.5), Offset(size.width, 4.5), p);
  }

  @override
  bool shouldRepaint(covariant _DoubleRulePainter old) => false;
}

// ---- Ghi chú ghim đinh (bảng thông báo) ----

class PinnedNote extends StatelessWidget {
  const PinnedNote({
    super.key,
    required this.child,
    this.tilt = 0.0,
    this.seed = 7,
    this.padding = const EdgeInsets.fromLTRB(14, 18, 14, 12),
  });

  final Widget child;
  final double tilt;
  final int seed;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final note = CustomPaint(
      foregroundPainter: const _PinsPainter(),
      child: AgedPaperBox(
        seed: seed,
        rivets: false,
        padding: padding,
        child: child,
      ),
    );
    return tilt == 0.0 ? note : Transform.rotate(angle: tilt, child: note);
  }
}

class _PinsPainter extends CustomPainter {
  const _PinsPainter();
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 60) return;
    drawPushPin(canvas, Offset(size.width * 0.5, 8.0), 5.0);
  }

  @override
  bool shouldRepaint(covariant _PinsPainter old) => false;
}

// ---- Biển gỗ đóng khung (tiêu đề) ----

class WoodSign extends StatelessWidget {
  const WoodSign({
    super.key,
    required this.text,
    this.size = 30.0,
    this.color = kCream,
    this.seed = 2,
    this.padding = const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
  });

  final String text;
  final double size;
  final Color color;
  final int seed;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: PlankPainter(fill: kWood, seed: seed, rivets: false),
      foregroundPainter: const _SignFramePainter(),
      child: Padding(
        padding: padding,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: color,
            fontSize: size,
            height: 1.25,
            fontFamily: 'RokkittSlab',
            letterSpacing: 2.0,
            shadows: const [
              Shadow(color: Color(0xAA000000), offset: Offset(1, 2)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SignFramePainter extends CustomPainter {
  const _SignFramePainter();
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 40 || size.height < 24) return;
    final inner = RRect.fromRectAndRadius(
      Rect.fromLTWH(5, 5, size.width - 10, size.height - 10),
      const Radius.circular(5),
    );
    canvas.drawRRect(
      inner,
      Paint()
        ..color = kBrassLo.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    final len = math.min(18.0, size.height * 0.4);
    drawIronCorner(canvas, const Offset(1.5, 1.5), 1, 1, len);
    drawIronCorner(canvas, Offset(size.width - 1.5, 1.5), -1, 1, len);
    drawIronCorner(canvas, Offset(1.5, size.height - 1.5), 1, -1, len);
    drawIronCorner(
      canvas,
      Offset(size.width - 1.5, size.height - 1.5),
      -1,
      -1,
      len,
    );
  }

  @override
  bool shouldRepaint(covariant _SignFramePainter old) => false;
}

/// Khung sắt rèn/đồng thau có đinh tán bao quanh một widget.
class RivetedFrame extends StatelessWidget {
  const RivetedFrame({
    super.key,
    required this.child,
    this.brass = false,
    this.corner = 10.0,
    this.thickness = 4.0,
  });

  final Widget child;
  final bool brass;
  final double corner;
  final double thickness;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _RivetedFramePainter(brass, corner, thickness),
    child: child,
  );
}

class _RivetedFramePainter extends CustomPainter {
  const _RivetedFramePainter(this.brass, this.corner, this.thickness);
  final bool brass;
  final double corner;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 30 || size.height < 30) return;
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(corner),
    ).deflate(thickness / 2);
    canvas.drawRRect(
      r.shift(const Offset(0, 1.5)),
      Paint()
        ..color = const Color(0x44000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness,
    );
    canvas.drawRRect(
      r,
      Paint()
        ..color = brass ? kBrassLo : kIron
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness,
    );
    canvas.drawRRect(
      r.deflate(thickness * 0.2),
      Paint()
        ..color = brass ? kBrassHi : kIronHi
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    for (final m in (Path()..addRRect(r)).computeMetrics()) {
      final n = math.max(4, (m.length / 34).round());
      for (var i = 0; i < n; i++) {
        final t = m.getTangentForOffset(m.length * i / n);
        if (t != null) drawNail(canvas, t.position, thickness * 0.42);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RivetedFramePainter old) =>
      old.brass != brass || old.corner != corner || old.thickness != thickness;
}

// ---- Điện tín ----

/// Dải giấy điện tín có răng cưa, chữ in hoa cách chữ, kết thúc bằng STOP.
class TelegramStrip extends StatelessWidget {
  const TelegramStrip({super.key, required this.text, this.fontSize = 13.0});
  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _TelegramPainter(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        child: Text(
          text.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: kInk,
            fontFamily: 'RokkittBody',
            fontWeight: FontWeight.w700,
            fontSize: fontSize,
            height: 1.2,
            letterSpacing: 2.2,
          ),
        ),
      ),
    );
  }
}

class _TelegramPainter extends CustomPainter {
  const _TelegramPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w < 20) return;
    final path = Path()..moveTo(0, 0);
    const tooth = 6.0;
    var x = 0.0;
    var up = true;
    while (x < w) {
      x = math.min(w, x + tooth);
      path.lineTo(x, up ? 3.0 : 0.0);
      up = !up;
    }
    path.lineTo(w, h);
    x = w;
    up = true;
    while (x > 0) {
      x = math.max(0, x - tooth);
      path.lineTo(x, up ? h - 3.0 : h);
      up = !up;
    }
    path.close();
    canvas.drawPath(
      path.shift(const Offset(0, 2)),
      Paint()..color = const Color(0x55000000),
    );
    canvas.drawPath(path, Paint()..color = kTelegram);
    canvas.drawPath(
      path,
      Paint()
        ..color = kBurn.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
    // Lỗ đục dọc hai mép như băng giấy.
    final hole = Paint()..color = kBurn.withValues(alpha: 0.35);
    for (var hx = 8.0; hx < w - 4; hx += 14) {
      canvas.drawCircle(Offset(hx, h - 5.0), 1.1, hole);
    }
  }

  @override
  bool shouldRepaint(covariant _TelegramPainter old) => false;
}

// ---- Rèm nhung saloon ----

/// Rèm nhung đỏ saloon: thân nhung có nếp gấp lay động, thanh đồng + tua vàng ở
/// mép dưới, bóng đổ xuống phần còn lại của màn, diềm vàng hình vỏ sò trên đỉnh.
/// [extent] 0..1 là phần chiều cao rèm phủ từ trên xuống; [sway] (giây) là pha
/// lay động của nếp và tua (0 = đứng yên).
///
/// Mỗi khung chỉ vài lệnh (3 shader, một Path tua) nên vẽ trực tiếp, không cần
/// cache ảnh (rèm cao bằng cả màn, vượt `DecorCache.maxPixels`).
class CurtainPainter extends CustomPainter {
  const CurtainPainter({required this.extent, this.sway = 0.0});
  final double extent;
  final double sway;

  static const double _hemH = 14.0;
  static const double _fringeH = 12.0;
  static const double _valanceH = 24.0;

  @override
  void paint(Canvas canvas, Size size) {
    final e = extent.clamp(0.0, 1.0);
    if (e <= 0.001) return;
    final w = size.width;
    final h = size.height;
    final bottom = h * e;
    final body = Rect.fromLTWH(0, 0, w, bottom);

    // Thân nhung: gradient dọc neo theo mép dưới nên rèm TRƯỢT chứ không giãn.
    canvas.save();
    canvas.clipRect(body);
    final full = Rect.fromLTWH(0, bottom - h, w, h);
    canvas.drawRect(
      full,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kVelvetDark, kVelvet, Color(0xFF6A231F)],
          stops: [0.0, 0.62, 1.0],
        ).createShader(full),
    );
    // Nếp gấp: hai lớp dải lặp (chu kỳ khác nhau) trôi ngược chiều nhau.
    final folds = math.max(6.0, (w / 64.0).roundToDouble());
    final period = w / folds;
    _foldLayer(
      canvas,
      body,
      period,
      math.sin(sway * 2 * math.pi / 2.6) * period * 0.12,
      dark: 0x58,
      light: 0x30,
    );
    _foldLayer(
      canvas,
      body,
      period * 1.618,
      -math.sin(sway * 2 * math.pi / 3.4 + 1.3) * period * 0.18 + period * 0.4,
      dark: 0x30,
      light: 0x1C,
    );
    // Bóng đổ từ diềm xuống thân rèm.
    final shade = Rect.fromLTWH(0, 0, w, math.min(bottom, 90.0));
    canvas.drawRect(
      shade,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x66000000), Color(0x00000000)],
        ).createShader(shade),
    );
    canvas.restore();

    // Thanh đồng ở mép dưới.
    final hem = Rect.fromLTWH(0, bottom - _hemH, w, _hemH);
    canvas.drawRect(
      hem,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kBrassHi, kGold, kBrassLo],
          stops: [0.0, 0.35, 1.0],
        ).createShader(hem),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, bottom - _hemH, w, 1.5),
      Paint()..color = const Color(0xCCFFF0C0),
    );

    // Bóng rèm đổ xuống màn bên dưới.
    final shadowTop = bottom + _fringeH;
    if (shadowTop < h) {
      final shadow = Rect.fromLTWH(0, shadowTop - 4, w, 34);
      canvas.drawRect(
        shadow,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x6612080A), Color(0x00000000)],
          ).createShader(shadow),
      );
    }

    // Tua vàng: một Path cho mọi sợi, đầu tua lắc nhẹ theo [sway].
    final fringe = Path();
    final beads = <Offset>[];
    var i = 0;
    for (var x = 4.0; x < w; x += 9.0, i++) {
      final len = _fringeH * (0.7 + westernNoise(i, 4) * 0.3);
      final dx = math.sin(sway * 2 * math.pi / 1.7 + i * 0.55) * 1.8;
      fringe.moveTo(x, bottom);
      fringe.lineTo(x + dx, bottom + len);
      if (i % 3 == 0) beads.add(Offset(x + dx, bottom + len));
    }
    canvas.drawPath(
      fringe,
      Paint()
        ..color = kBrassHi
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    canvas.drawPoints(
      ui.PointMode.points,
      beads,
      Paint()
        ..color = kBrassLo
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round,
    );

    // Diềm vàng hình vỏ sò trên đỉnh: trượt vào theo rèm.
    final k = math.min(1.0, e * 8.0);
    final dy = -(1.0 - k) * (_valanceH + 8);
    canvas.save();
    canvas.translate(0, dy);
    _valance(canvas, w);
    canvas.restore();
  }

  void _foldLayer(
    Canvas canvas,
    Rect body,
    double period,
    double offset, {
    required int dark,
    required int light,
  }) {
    final d = Color.fromARGB(dark, 0, 0, 0);
    final l = Color.fromARGB(light, 255, 176, 144);
    const clear = Color(0x00000000);
    canvas.drawRect(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(offset, 0),
          Offset(offset + period, 0),
          [d, clear, l, clear, d],
          const [0.0, 0.3, 0.5, 0.7, 1.0],
          TileMode.repeated,
        ),
    );
  }

  void _valance(Canvas canvas, double w) {
    const barH = 8.0;
    final scallop = math.max(40.0, w / (w / 56.0).roundToDouble());
    final path = Path()..moveTo(0, 0)..lineTo(w, 0)..lineTo(w, barH);
    var x = w;
    while (x > 0.5) {
      final nx = math.max(0.0, x - scallop);
      path.arcToPoint(
        Offset(nx, barH),
        radius: Radius.circular((x - nx) * 0.62),
        clockwise: true,
      );
      x = nx;
    }
    path.close();
    canvas.drawShadow(path, const Color(0xFF000000), 3, true);
    canvas.drawPath(path, Paint()..color = kVelvetDark);
    canvas.drawPath(
      path,
      Paint()
        ..color = kBrassHi
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, barH),
      Paint()..color = kBrassLo,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, 2),
      Paint()..color = kBrassHi,
    );
  }

  @override
  bool shouldRepaint(covariant CurtainPainter old) =>
      old.extent != extent || old.sway != sway;
}

/// [CurtainPainter] chạy theo hoạt ảnh: tự vẽ lại mỗi khung bằng `repaint`,
/// không dựng lại widget. [extent] và [sway] được đọc mỗi lần vẽ.
class AnimatedCurtainPainter extends CustomPainter {
  AnimatedCurtainPainter({
    required Listenable repaint,
    required this.extent,
    required this.sway,
  }) : super(repaint: repaint);

  final double Function() extent;
  final double Function() sway;

  @override
  void paint(Canvas canvas, Size size) =>
      CurtainPainter(extent: extent(), sway: sway()).paint(canvas, size);

  @override
  bool shouldRepaint(covariant AnimatedCurtainPainter old) =>
      old.extent != extent || old.sway != sway;
}

// ---- Sa mạc hoàng hôn ----

// ---- Cột điện khối (low-poly, nắng từ bên trái) ----

const Color _kPoleLit = Color(0xFF9A6A44);
const Color _kPoleMid = Color(0xFF6B452B);
const Color _kPoleDark = Color(0xFF3F2818);
const Color _kPoleTop = Color(0xFFB98557);

/// Cột điện thân gỗ nhiều mặt: mặt trái sáng, mặt phải tối, xà ngang dày có
/// hai sứ cách điện. [base] là chân cột, [width] là bề ngang thân ở chân.
/// Trả về [đỉnh cột, điểm treo dây phải, điểm treo dây trái].
List<Offset> drawBlockPole(
  Canvas canvas,
  Offset base,
  double height, {
  double width = 5.0,
}) {
  final topW = width * 0.72;
  final top = Offset(base.dx, base.dy - height);
  Path quad(Offset a, Offset b, Offset c, Offset d) => Path()
    ..moveTo(a.dx, a.dy)
    ..lineTo(b.dx, b.dy)
    ..lineTo(c.dx, c.dy)
    ..lineTo(d.dx, d.dy)
    ..close();
  final hw = width / 2;
  final ht = topW / 2;
  // Bóng đổ ra phía phải (nắng từ trái).
  canvas.drawPath(
    quad(
      base + Offset(-hw, 0),
      base + Offset(hw, 0),
      base + Offset(height * 0.34 + hw, height * 0.05),
      base + Offset(height * 0.34 - hw, height * 0.05),
    ),
    Paint()..color = const Color(0x33000000),
  );
  // Thân: hai mặt chia ở tâm.
  canvas.drawPath(
    quad(base + Offset(-hw, 0), base, top, top + Offset(-ht, 0)),
    Paint()..color = _kPoleLit,
  );
  canvas.drawPath(
    quad(base, base + Offset(hw, 0), top + Offset(ht, 0), top),
    Paint()..color = _kPoleDark,
  );
  // Xà ngang: hộp dày, mặt trước, mặt trên sáng, đầu xà tối.
  final arm = width * 3.6 + 2.0;
  final armT = math.max(2.0, width * 0.9);
  final ay = top.dy + armT * 0.9;
  final front = Rect.fromLTRB(top.dx - arm, ay, top.dx + arm, ay + armT);
  final depth = math.max(1.0, armT * 0.45);
  canvas.drawPath(
    quad(
      front.topLeft,
      front.topRight,
      front.topRight + Offset(depth * 0.6, -depth),
      front.topLeft + Offset(depth * 0.6, -depth),
    ),
    Paint()..color = _kPoleTop,
  );
  canvas.drawRect(front, Paint()..color = _kPoleMid);
  canvas.drawRect(
    Rect.fromLTRB(front.left, front.top, front.center.dx, front.bottom),
    Paint()..color = _kPoleLit,
  );
  canvas.drawRect(
    Rect.fromLTRB(
      front.right - armT * 0.5,
      front.top,
      front.right,
      front.bottom,
    ),
    Paint()..color = _kPoleDark,
  );
  // Sứ cách điện: hai cái trên xà, màu kem có mặt tối.
  final ir = math.max(1.0, width * 0.38);
  final spots = <Offset>[];
  for (final sx in [-0.78, 0.78]) {
    final c = Offset(top.dx + arm * sx, ay - ir * 0.9);
    canvas.drawRect(
      Rect.fromLTWH(c.dx - ir * 0.55, c.dy, ir * 1.1, ir * 1.0),
      Paint()..color = _kPoleDark,
    );
    canvas.drawCircle(c, ir, Paint()..color = const Color(0xFF6FA29A));
    canvas.drawCircle(
      c + Offset(ir * 0.3, ir * 0.1),
      ir * 0.7,
      Paint()..color = const Color(0xFF3E6E6A),
    );
    canvas.drawCircle(
      c - Offset(ir * 0.3, ir * 0.3),
      ir * 0.35,
      Paint()..color = const Color(0xFFD6EDE2),
    );
    spots.add(c - Offset(0, ir * 0.6));
  }
  return [top, spots[1], spots[0]];
}

/// Dây điện võng nhẹ nối các điểm treo; nét dày vừa, màu nâu sẫm đồng bộ.
void drawPoleWires(
  Canvas canvas,
  List<Offset> points, {
  double lineWidth = 1.2,
}) {
  final wire = Paint()
    ..color = const Color(0xCC2A1A10)
    ..style = PaintingStyle.stroke
    ..strokeWidth = lineWidth
    ..strokeCap = StrokeCap.round;
  for (var i = 0; i + 1 < points.length; i++) {
    final a = points[i];
    final b = points[i + 1];
    final sag = (b - a).distance * 0.10;
    canvas.drawPath(
      Path()
        ..moveTo(a.dx, a.dy)
        ..quadraticBezierTo(
          (a.dx + b.dx) / 2,
          (a.dy + b.dy) / 2 + sag,
          b.dx,
          b.dy,
        ),
      wire,
    );
  }
}

/// Sa mạc hoàng hôn: bầu trời tím cam, mặt trời lớn, mesa nhiều lớp, đường
/// đất với hàng cột điện theo phối cảnh. [t] (0..1) di chuyển nhẹ mặt trời/bụi.
/// Các tầng của [DesertDuskPainter]: tách để màn khởi động chỉ vẽ lại mặt trời
/// (tầng duy nhất chuyển động), còn trời và đất là hai lớp tĩnh được cache.
enum DuskPart { all, sky, sun, land }

class DesertDuskPainter extends CustomPainter {
  const DesertDuskPainter({this.t = 0.0, this.part = DuskPart.all});
  final double t;
  final DuskPart part;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 1 || h <= 1) return;
    final horizon = h * 0.60;
    final all = Offset.zero & size;
    final drawSky = part == DuskPart.all || part == DuskPart.sky;
    final drawSun = part == DuskPart.all || part == DuskPart.sun;
    final drawLand = part == DuskPart.all || part == DuskPart.land;

    if (drawSky) {
      canvas.drawRect(
        all,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [kDuskTop, kDuskMid, kDuskLow],
            stops: [0.0, 0.62, 1.0],
          ).createShader(Rect.fromLTWH(0, 0, w, horizon)),
      );
    }

    // Sao lác đác.
    for (var i = 0; drawSky && i < 24; i++) {
      final p = Offset(
        westernNoise(i, 71) * w,
        westernNoise(i + 100, 71) * horizon * 0.4,
      );
      canvas.drawCircle(
        p,
        0.7 + westernNoise(i + 200, 71) * 0.8,
        Paint()..color = const Color(0x66FFF3D0),
      );
    }

    // Mặt trời lớn có quầng sáng.
    final sunC = Offset(w * (0.66 + 0.02 * t), horizon - h * 0.12);
    final sunR = math.min(w, h) * 0.20;
    if (drawSun) {
      _paintSun(canvas, w, horizon, sunC, sunR);
    }
    if (!drawLand) return;
    _paintLand(canvas, size, horizon);
  }

  static void _paintSun(
    Canvas canvas,
    double w,
    double horizon,
    Offset sunC,
    double sunR,
  ) {
    canvas.drawCircle(
      sunC,
      sunR * 2.4,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x66FFD27A), Color(0x00FFD27A)],
        ).createShader(Rect.fromCircle(center: sunC, radius: sunR * 2.4)),
    );
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, w, horizon));
    canvas.drawCircle(sunC, sunR, Paint()..color = const Color(0xFFFFE2A0));
    canvas.drawCircle(
      sunC,
      sunR * 0.86,
      Paint()..color = const Color(0xFFFFC96B),
    );
    canvas.restore();
  }

  static void _paintLand(Canvas canvas, Size size, double horizon) {
    final w = size.width;
    final h = size.height;
    // Mesa xa → gần.
    void mesa(Color c, double baseY, double topY, int seed, double scale) {
      final p = Path()..moveTo(0, horizon + 2);
      var x = 0.0;
      p.lineTo(0, baseY);
      var i = 0;
      while (x < w) {
        final bw = (w * 0.10 + westernNoise(i, seed) * w * 0.16) * scale;
        final top = topY + westernNoise(i + 9, seed) * (baseY - topY) * 0.55;
        final slope = bw * 0.14;
        p.lineTo(x + slope, top);
        p.lineTo(x + bw - slope, top);
        p.lineTo(x + bw, baseY);
        x += bw + w * 0.04 * westernNoise(i + 3, seed);
        p.lineTo(math.min(x, w + 1), baseY);
        i++;
      }
      p.lineTo(w, horizon + 2);
      p.close();
      canvas.drawPath(p, Paint()..color = c);
      // Vệt tầng đá.
      canvas.save();
      canvas.clipPath(p);
      for (var k = 1; k <= 3; k++) {
        final y = baseY - (baseY - topY) * k * 0.25;
        canvas.drawLine(
          Offset(0, y),
          Offset(w, y),
          Paint()
            ..color = const Color(0x1A000000)
            ..strokeWidth = 1.2,
        );
      }
      canvas.restore();
    }

    mesa(const Color(0xFF7A3F45), horizon, horizon - h * 0.16, 1, 1.0);
    mesa(const Color(0xFF5B2F35), horizon + 1, horizon - h * 0.09, 5, 0.8);

    // Mặt đất.
    final groundRect = Rect.fromLTWH(0, horizon, w, h - horizon);
    canvas.drawRect(
      groundRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF6A3A2B), Color(0xFF2E1B14)],
        ).createShader(groundRect),
    );

    // Đường đất hội tụ về điểm biến mất.
    final vp = Offset(w * 0.40, horizon);
    final road = Path()
      ..moveTo(vp.dx - 3, vp.dy)
      ..lineTo(vp.dx + 3, vp.dy)
      ..lineTo(w * 0.72, h)
      ..lineTo(w * 0.02, h)
      ..close();
    canvas.drawPath(road, Paint()..color = const Color(0x66C98F55));

    // Cột điện khối theo phối cảnh bên phải đường (nắng từ bên trái).
    final poleTops = <Offset>[];
    const count = 7;
    for (var i = 0; i < count; i++) {
      final s = math.pow((i + 1) / count, 1.7).toDouble();
      final base = Offset(
        vp.dx + (w * 0.86 - vp.dx) * s,
        vp.dy + (h * 1.02 - vp.dy) * s,
      );
      final poleH = h * 0.62 * s + 6;
      poleTops.add(drawBlockPole(canvas, base, poleH, width: 1.6 + 4.4 * s)[1]);
    }
    drawPoleWires(canvas, poleTops, lineWidth: 1.2);

    // Xương rồng tiền cảnh bên trái.
    final cx = w * 0.10;
    final cb = h * 1.0;
    final cact = Paint()
      ..color = const Color(0xFF16100C)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = h * 0.045;
    canvas.drawLine(Offset(cx, cb), Offset(cx, cb - h * 0.34), cact);
    cact.strokeWidth = h * 0.028;
    canvas.drawLine(
      Offset(cx, cb - h * 0.12),
      Offset(cx - h * 0.09, cb - h * 0.12),
      cact,
    );
    canvas.drawLine(
      Offset(cx - h * 0.09, cb - h * 0.12),
      Offset(cx - h * 0.09, cb - h * 0.23),
      cact,
    );
    canvas.drawLine(
      Offset(cx, cb - h * 0.19),
      Offset(cx + h * 0.08, cb - h * 0.19),
      cact,
    );
    canvas.drawLine(
      Offset(cx + h * 0.08, cb - h * 0.19),
      Offset(cx + h * 0.08, cb - h * 0.28),
      cact,
    );

    // Dải bụi mờ ở chân trời.
    canvas.drawRect(
      Rect.fromLTWH(0, horizon - 10, w, 22),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00F0A24E), Color(0x55F0A24E), Color(0x00F0A24E)],
        ).createShader(Rect.fromLTWH(0, horizon - 10, w, 22)),
    );
  }

  @override
  bool shouldRepaint(covariant DesertDuskPainter old) =>
      old.t != t || old.part != part;
}

/// Lớp phủ nhẹ cho nền menu (đặt trên cảnh 3D): ánh hoàng hôn ấm, mặt trời
/// lớn mờ phía phải. Không che giao diện, không vẽ thêm cột điện 2D.
class DuskOverlayPainter extends CustomPainter {
  const DuskOverlayPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 1 || h <= 1) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x1F3A2A44), Color(0x14B4533A), Color(0x4DF0A24E)],
          stops: [0.0, 0.55, 1.0],
        ).createShader(Offset.zero & size),
    );
    final sunC = Offset(w * 0.78, h * 0.30);
    final sunR = math.min(w, h) * 0.26;
    canvas.drawCircle(
      sunC,
      sunR,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x55FFD27A), Color(0x00FFD27A)],
        ).createShader(Rect.fromCircle(center: sunC, radius: sunR)),
    );
    // Cột điện đã có thật trong cảnh 3D: không vẽ lớp 2D trùng lặp.
  }

  @override
  bool shouldRepaint(covariant DuskOverlayPainter old) => false;
}

// ---- Bản đồ kho báu: la bàn, X đỏ ----

/// La bàn hoa gió vẽ bằng nét mực.
void drawCompassRose(Canvas canvas, Offset c, double r, {Color ink = kInk}) {
  final line = Paint()
    ..color = ink.withValues(alpha: 0.8)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.4;
  canvas.drawCircle(c, r, line);
  canvas.drawCircle(c, r * 0.78, line..strokeWidth = 0.8);
  final fill = Paint()..color = ink.withValues(alpha: 0.85);
  final hollow = Paint()..color = kPaperHi.withValues(alpha: 0.9);
  for (var i = 0; i < 4; i++) {
    final a = i * math.pi / 2 - math.pi / 2;
    final tip = c + Offset(math.cos(a), math.sin(a)) * r * 1.18;
    final l = c + Offset(math.cos(a - 0.5), math.sin(a - 0.5)) * r * 0.22;
    final rr = c + Offset(math.cos(a + 0.5), math.sin(a + 0.5)) * r * 0.22;
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(l.dx, l.dy)
        ..lineTo(c.dx, c.dy)
        ..close(),
      i == 0 ? (Paint()..color = kStampRed) : fill,
    );
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(rr.dx, rr.dy)
        ..lineTo(c.dx, c.dy)
        ..close(),
      hollow,
    );
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(rr.dx, rr.dy)
        ..lineTo(c.dx, c.dy)
        ..lineTo(l.dx, l.dy)
        ..close(),
      line..strokeWidth = 0.8,
    );
  }
  final tp = TextPainter(
    text: TextSpan(
      text: 'B',
      style: TextStyle(
        color: ink,
        fontFamily: 'RokkittSlab',
        fontSize: r * 0.55,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, c + Offset(-tp.width / 2, -r * 1.18 - tp.height));
  tp.dispose();
}

/// Dấu X đỏ vẽ tay, hai nét hơi lệch.
void drawRedX(Canvas canvas, Offset c, double size, {Color color = kStampRed}) {
  final s = size / 2;
  final p = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = math.max(2.0, size * 0.16);
  canvas.drawLine(
    c + Offset(-s, -s * 0.9),
    c + Offset(s * 0.95, s),
    Paint()
      ..color = const Color(0x44000000)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = p.strokeWidth
      ..style = PaintingStyle.stroke,
  );
  canvas.drawLine(c + Offset(-s, -s * 0.9), c + Offset(s * 0.95, s), p);
  canvas.drawLine(c + Offset(s * 0.9, -s), c + Offset(-s * 0.95, s * 0.9), p);
}

class RedXMark extends StatelessWidget {
  const RedXMark({super.key, required this.size, this.color = kStampRed});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _RedXPainter(color)),
  );
}

class _RedXPainter extends CustomPainter {
  const _RedXPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) => drawRedX(
    canvas,
    size.center(Offset.zero),
    size.shortestSide * 0.8,
    color: color,
  );
  @override
  bool shouldRepaint(covariant _RedXPainter old) => old.color != color;
}

/// Chữ viết tay (nghiêng) cho nhãn bản đồ.
void drawHandwrittenLabel(
  Canvas canvas,
  String text,
  Offset at,
  double fontSize, {
  double angle = -0.05,
  Color color = kBurn,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color.withValues(alpha: 0.85),
        fontFamily: 'RokkittSlab',
        fontStyle: FontStyle.italic,
        fontSize: fontSize,
        letterSpacing: 1.2,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(angle);
  tp.paint(canvas, Offset.zero);
  canvas.restore();
  tp.dispose();
}

// ---- Màn hình khởi động / tải ----

/// Màn khởi động: sa mạc hoàng hôn, biển gỗ tiêu đề và dải điện tín.
/// Hiện tối thiểu [hold] (mặc định `Motion.splashMin`), rồi mờ dần trong [fade]
/// (`Motion.splashFade`); vô hình với thao tác chạm. Biển gỗ hạ xuống, dải điện
/// tín và dây tiến độ hiện lần lượt trong lúc chờ.
class WesternSplash extends StatefulWidget {
  const WesternSplash({
    super.key,
    this.title = 'XƯỞNG CẦU MIỀN TÂY',
    this.message = 'Đang gửi điện tín tới công trường',
    this.hold,
    this.fade,
  });

  final String title;
  final String message;

  /// Null = `Motion.scaled(Motion.splashMin)`.
  final Duration? hold;

  /// Null = `Motion.scaled(Motion.splashFade)`.
  final Duration? fade;

  /// True khi màn khởi động còn che kín màn hình (chưa bắt đầu mờ). Menu chính
  /// đợi cờ này tắt mới cho các nút hiện lần lượt, để người chơi thấy được.
  /// Bắt đầu bằng true cho tới khi màn khởi động đầu tiên mờ đi.
  static final ValueNotifier<bool> covering = ValueNotifier<bool>(true);

  @override
  State<WesternSplash> createState() => _WesternSplashState();
}

class _WesternSplashState extends State<WesternSplash>
    with SingleTickerProviderStateMixin {
  late final Duration _hold = widget.hold ?? Motion.scaled(Motion.splashMin);
  late final Duration _fade = widget.fade ?? Motion.scaled(Motion.splashFade);
  late final double _holdFrac = (_hold + _fade).inMicroseconds == 0
      ? 1.0
      : _hold.inMicroseconds / (_hold + _fade).inMicroseconds;
  late final AnimationController _c =
      AnimationController(vsync: this, duration: _hold + _fade)
        ..addListener(_onTick);

  @override
  void initState() {
    super.initState();
    WesternSplash.covering.value = true;
    _c.forward();
  }

  void _onTick() {
    if (_c.value >= _holdFrac && WesternSplash.covering.value) {
      WesternSplash.covering.value = false;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    WesternSplash.covering.value = false;
    super.dispose();
  }

  /// Tiến độ 0..1 của một phần tử bắt đầu ở [startMs] và chạy [durMs] (mili
  /// giây gốc, đã nhân hệ số chậm) tính từ lúc màn khởi động hiện.
  double _itemT(int startMs, int durMs) {
    final totalMs = (_hold + _fade).inMicroseconds / 1000.0;
    final ms = _c.value * totalMs;
    final k = Motion.slowdown.value;
    return ((ms - startMs * k) / (durMs * k)).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final holdFrac = _holdFrac;
    // Cảnh tĩnh (trời, đất, biển gỗ, điện tín) dựng và vẽ MỘT lần, mỗi tầng
    // một lớp riêng; mỗi khung chỉ đổi độ mờ chung, mặt trời trôi chậm và dây
    // tiến độ (3 lớp nhỏ), thay vì dựng lại và vẽ lại cả màn hình khởi động.
    final scene = Stack(
      fit: StackFit.expand,
      children: [
        const RepaintBoundary(
          child: CustomPaint(
            painter: DesertDuskPainter(part: DuskPart.sky),
            size: Size.infinite,
          ),
        ),
        RepaintBoundary(
          child: CustomPaint(
            painter: _SplashSunPainter(_c),
            size: Size.infinite,
          ),
        ),
        const RepaintBoundary(
          child: CustomPaint(
            painter: DesertDuskPainter(part: DuskPart.land),
            size: Size.infinite,
          ),
        ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Biển gỗ hạ từ trên xuống, nảy nhẹ khi chạm vị trí.
              AnimatedBuilder(
                animation: _c,
                child: RepaintBoundary(
                  child: WoodSign(text: widget.title, size: 40),
                ),
                builder: (context, child) {
                  final t = _itemT(0, 800);
                  final y = (1.0 - Curves.easeOutBack.transform(t)) * -90.0;
                  return Opacity(
                    opacity: Curves.easeOut.transform((t * 2).clamp(0.0, 1.0)),
                    child: Transform.translate(
                      offset: Offset(0, y),
                      child: child,
                    ),
                  );
                },
              ),
              const SizedBox(height: 18),
              AnimatedBuilder(
                animation: _c,
                child: SizedBox(
                  width: 360,
                  child: RepaintBoundary(
                    child: TelegramStrip(
                      text: '${widget.message} · stop',
                      fontSize: 12,
                    ),
                  ),
                ),
                builder: (context, child) {
                  final t = Curves.easeOutCubic.transform(_itemT(450, 600));
                  return Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset((1.0 - t) * -60.0, 0),
                      child: child,
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              AnimatedBuilder(
                animation: _c,
                child: SizedBox(
                  width: 200,
                  height: 8,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _RopeProgress(_c, holdFrac),
                    ),
                  ),
                ),
                builder: (context, child) =>
                    Opacity(opacity: _itemT(800, 400), child: child),
              ),
            ],
          ),
        ),
      ],
    );
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        child: scene,
        builder: (context, child) {
          if (_c.isCompleted) return const SizedBox.shrink();
          final fade = ((_c.value - holdFrac) / (1.0 - holdFrac)).clamp(
            0.0,
            1.0,
          );
          return Opacity(
            opacity: 1.0 - Curves.easeIn.transform(fade),
            child: child,
          );
        },
      ),
    );
  }
}

/// Mặt trời của màn khởi động: trôi sang phải 2% bề rộng theo thời gian.
class _SplashSunPainter extends CustomPainter {
  _SplashSunPainter(this.c) : super(repaint: c);
  final Animation<double> c;

  @override
  void paint(Canvas canvas, Size size) =>
      DesertDuskPainter(t: c.value, part: DuskPart.sun).paint(canvas, size);

  @override
  bool shouldRepaint(covariant _SplashSunPainter old) => old.c != c;
}

class _RopeProgress extends CustomPainter {
  _RopeProgress(this.c, this.holdFrac) : super(repaint: c);
  final Animation<double> c;
  final double holdFrac;
  @override
  void paint(Canvas canvas, Size size) {
    final v = (c.value / holdFrac).clamp(0.0, 1.0);
    final y = size.height / 2;
    drawRopeSegment(canvas, Offset(0, y), Offset(size.width, y), 5);
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width * v, y),
      Paint()
        ..color = kActionGold
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RopeProgress old) =>
      old.c != c || old.holdFrac != holdFrac;
}

// ---------------------------------------------------------------------------
// Cấp bậc và huy hiệu thành tích
// ---------------------------------------------------------------------------

/// Huy hiệu cấp bậc: càng lên cấp càng nhiều cánh, thêm vòng, ngọc và nhành
/// nguyệt quế. [rank] 0-5 (Thợ học việc ... Thần cầu Viễn Tây).
class RankBadge extends StatelessWidget {
  const RankBadge({super.key, required this.rank, this.size = 48.0});

  final int rank;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _RankBadgePainter(rank.clamp(0, 5))),
  );
}

class _RankBadgePainter extends CustomPainter {
  const _RankBadgePainter(this.rank);
  final int rank;

  // Màu mặt/viền theo cấp: sắt mộc, đồng, bạc, vàng, vàng, vàng sáng.
  static const _faceHi = [
    Color(0xFFB59470),
    Color(0xFFE2A863),
    Color(0xFFF1EEE6),
    Color(0xFFFBE2A0),
    Color(0xFFFBE2A0),
    Color(0xFFFFF0B8),
  ];
  static const _faceLo = [
    Color(0xFF7B5D40),
    Color(0xFF9A6428),
    Color(0xFF9E978B),
    Color(0xFFD9A441),
    Color(0xFFD9A441),
    Color(0xFFE6B04A),
  ];
  static const _rim = [
    Color(0xFF3A2A1C),
    Color(0xFF5E3A14),
    Color(0xFF4C4742),
    Color(0xFF7A5416),
    Color(0xFF7A5416),
    Color(0xFF6A4410),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final c = Offset(size.width / 2, size.height / 2);
    final hasRing = rank >= 1;
    final points = const [5, 5, 5, 6, 6, 7][rank];
    final outer = s * (hasRing ? 0.33 : 0.43);
    final inner = outer * 0.46;
    final ball = s * 0.055;

    if (hasRing) {
      final rr = s * 0.47;
      canvas.drawCircle(
        c + Offset(0, s * 0.03),
        rr,
        Paint()..color = const Color(0x55000000),
      );
      canvas.drawCircle(c, rr, Paint()..color = _rim[rank]);
      final disc = Rect.fromCircle(center: c, radius: rr - s * 0.035);
      canvas.drawCircle(
        c,
        rr - s * 0.035,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: rank >= 4
                ? const [Color(0xFF4A1914), Color(0xFF7A2A25)]
                : const [Color(0xFF3A2A1C), Color(0xFF5A4230)],
          ).createShader(disc),
      );
      if (rank >= 5) {
        canvas.drawCircle(
          c,
          rr - s * 0.075,
          Paint()
            ..color = _faceHi[5].withValues(alpha: 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = s * 0.018,
        );
      }
    }

    if (rank >= 4) {
      // Nhành nguyệt quế hai bên.
      final leaf = Paint()..color = const Color(0xFFC9B46A);
      for (final side in [-1.0, 1.0]) {
        for (var i = 0; i < 5; i++) {
          final a = math.pi * (0.62 + i * 0.12);
          final p = Offset(
            c.dx + side * math.cos(a) * s * 0.40,
            c.dy + math.sin(a) * s * 0.40 - s * 0.06,
          );
          canvas.save();
          canvas.translate(p.dx, p.dy);
          canvas.rotate(side * (0.9 - i * 0.35));
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: s * 0.06,
              height: s * 0.13,
            ),
            leaf,
          );
          canvas.restore();
        }
      }
    }

    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final a = -math.pi / 2 + i * math.pi / points;
      final r = i.isEven ? outer : inner;
      final p = Offset(c.dx + math.cos(a) * r, c.dy + math.sin(a) * r);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(
      path.shift(Offset(0, s * 0.02)),
      Paint()..color = const Color(0x66000000),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = _rim[rank]
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.06
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_faceHi[rank], _faceLo[rank]],
        ).createShader(Rect.fromCircle(center: c, radius: outer)),
    );
    for (var k = 0; k < points; k++) {
      final a = -math.pi / 2 + 2 * k * math.pi / points;
      final tip = Offset(
        c.dx + math.cos(a) * outer,
        c.dy + math.sin(a) * outer,
      );
      canvas.drawCircle(tip, ball, Paint()..color = _rim[rank]);
      canvas.drawCircle(tip, ball * 0.62, Paint()..color = _faceHi[rank]);
    }
    // Tâm: ngọc đỏ từ cấp Cảnh sát trưởng, đinh đồng ở các cấp thấp.
    if (rank >= 3) {
      canvas.drawCircle(c, s * 0.075, Paint()..color = _rim[rank]);
      canvas.drawCircle(c, s * 0.058, Paint()..color = const Color(0xFFB8402E));
      canvas.drawCircle(
        c - Offset(s * 0.018, s * 0.02),
        s * 0.02,
        Paint()..color = const Color(0xAAFFFFFF),
      );
    } else {
      canvas.drawCircle(c, s * 0.05, Paint()..color = _rim[rank]);
      canvas.drawCircle(c, s * 0.032, Paint()..color = _faceHi[rank]);
    }
  }

  @override
  bool shouldRepaint(covariant _RankBadgePainter old) => old.rank != rank;
}

/// Phân hạng huy hiệu thành tích (khớp AchievementTier ở lớp dữ liệu).
enum MedalTier { bronze, silver, gold }

/// Huy chương tròn bằng đồng/bạc/vàng chứa một biểu tượng. Chưa mở thì là
/// khuôn sắt tối với ổ khóa.
class AchievementMedallion extends StatelessWidget {
  const AchievementMedallion({
    super.key,
    required this.icon,
    required this.tier,
    required this.unlocked,
    this.size = 56.0,
  });

  final WesternIconId icon;
  final MedalTier tier;
  final bool unlocked;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: CustomPaint(painter: _MedallionPainter(tier, unlocked)),
        ),
        WesternIcon(
          icon: unlocked ? icon : WesternIconId.lock,
          size: size * (unlocked ? 0.46 : 0.38),
          tint: unlocked ? kInk : const Color(0xFF8A7B68),
        ),
      ],
    ),
  );
}

class _MedallionPainter extends CustomPainter {
  const _MedallionPainter(this.tier, this.unlocked);
  final MedalTier tier;
  final bool unlocked;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide / 2 - 1;
    final (rim, hi, lo) = !unlocked
        ? (
            const Color(0xFF1B1511),
            const Color(0xFF4A4038),
            const Color(0xFF2E2620),
          )
        : switch (tier) {
            MedalTier.bronze => (
              const Color(0xFF5E3A14),
              const Color(0xFFE2A863),
              const Color(0xFFA9692C),
            ),
            MedalTier.silver => (
              const Color(0xFF4C4742),
              const Color(0xFFF1EEE6),
              const Color(0xFFA9A296),
            ),
            MedalTier.gold => (
              const Color(0xFF7A5416),
              const Color(0xFFFBE2A0),
              const Color(0xFFD9A441),
            ),
          };
    canvas.drawCircle(
      c + Offset(0, r * 0.08),
      r,
      Paint()..color = const Color(0x66000000),
    );
    canvas.drawCircle(c, r, Paint()..color = rim);
    final disc = Rect.fromCircle(center: c, radius: r - r * 0.09);
    canvas.drawCircle(
      c,
      r - r * 0.09,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [hi, lo],
        ).createShader(disc),
    );
    // Vòng chấm nổi quanh mép (đồng xu dập).
    final dot = Paint()
      ..color = (unlocked ? rim : const Color(0xFF5E5146)).withValues(
        alpha: 0.55,
      );
    for (var i = 0; i < 20; i++) {
      final a = i * math.pi * 2 / 20;
      canvas.drawCircle(
        Offset(c.dx + math.cos(a) * r * 0.76, c.dy + math.sin(a) * r * 0.76),
        r * 0.035,
        dot,
      );
    }
    canvas.drawCircle(
      c,
      r * 0.62,
      Paint()
        ..color = (unlocked ? rim : const Color(0xFF5E5146)).withValues(
          alpha: 0.4,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    if (unlocked) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r * 0.86),
        math.pi * 1.1,
        math.pi * 0.5,
        false,
        Paint()
          ..color = const Color(0x66FFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.07
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MedallionPainter old) =>
      old.tier != tier || old.unlocked != unlocked;
}
