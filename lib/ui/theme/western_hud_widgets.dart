// Widget và painter dùng chung cho HUD Viễn Tây: đồng hồ áp suất đồng thau,
// biểu tượng vật liệu, tiền xu, điện tín, bảng "Đóng cửa", cần gạt, dấu đóng.
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import 'western_theme.dart';

// ---- Tiền xu ----
class CoinIcon extends StatelessWidget {
  const CoinIcon({super.key, this.size = 18});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: const CustomPaint(painter: _CoinPainter()),
  );
}

class _CoinPainter extends CustomPainter {
  const _CoinPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c.translate(0, r * 0.12), r, Paint()..color = kBrassLo);
    canvas.drawCircle(
      c,
      r * 0.94,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.4, -0.5),
          colors: [kBrassHi, kGold],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r * 0.68,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, r * 0.12)
        ..color = kBrassLo.withValues(alpha: 0.8),
    );
    final tp = TextPainter(
      text: TextSpan(
        text: '\$',
        style: TextStyle(
          color: kBrassLo,
          fontSize: r * 1.15,
          fontWeight: FontWeight.w800,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _CoinPainter old) => false;
}

// ---- Đồng hồ áp suất đồng thau ----
class BrassGauge extends StatelessWidget {
  const BrassGauge({super.key, required this.value, this.size = 56});

  /// 0..1 (có thể vượt 1 → kim chạm vạch đỏ).
  final double value;
  final double size;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value.clamp(0.0, 1.05)),
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      // Mặt đồng hồ (tĩnh, ~25 lệnh vẽ) nằm ở lớp riêng; chỉ kim + trục chạy
      // theo animation nên mỗi khung chỉ vẽ lại 3 nét thay vì cả mặt số.
      builder: (context, v, _) => SizedBox(
        width: size,
        height: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const RepaintBoundary(
              child: CustomPaint(painter: _GaugeFacePainter()),
            ),
            RepaintBoundary(child: CustomPaint(painter: _GaugeNeedlePainter(v))),
          ],
        ),
      ),
    );
  }
}

const double _kGaugeStart = 135 * math.pi / 180;
const double _kGaugeSweep = 270 * math.pi / 180;

class _GaugeFacePainter extends CustomPainter {
  const _GaugeFacePainter();

  static const double _start = _kGaugeStart;
  static const double _sweep = _kGaugeSweep;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    // Viền đồng thau.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kBrassHi, kBrassLo],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(c, r * 0.86, Paint()..color = kWoodLo);
    canvas.drawCircle(c, r * 0.82, Paint()..color = kCream);
    // Dải màu.
    final arcRect = Rect.fromCircle(center: c, radius: r * 0.64);
    void zone(double a, double b, Color color) => canvas.drawArc(
      arcRect,
      _start + _sweep * a,
      _sweep * (b - a),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.14
        ..color = color,
    );
    zone(0.0, 0.5, kGood);
    zone(0.5, 0.8, kGold);
    zone(0.8, 1.0, kDanger);
    // Vạch chia.
    final tick = Paint()
      ..color = kInk
      ..strokeWidth = math.max(1.0, r * 0.05);
    for (var i = 0; i <= 10; i++) {
      final a = _start + _sweep * i / 10;
      final inner = i % 5 == 0 ? 0.46 : 0.52;
      canvas.drawLine(
        c + Offset(math.cos(a), math.sin(a)) * (r * inner),
        c + Offset(math.cos(a), math.sin(a)) * (r * 0.56),
        tick,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GaugeFacePainter old) => false;
}

class _GaugeNeedlePainter extends CustomPainter {
  const _GaugeNeedlePainter(this.v);
  final double v;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    // Kim.
    final a = _kGaugeStart + _kGaugeSweep * v.clamp(0.0, 1.05);
    final tip = c + Offset(math.cos(a), math.sin(a)) * (r * 0.7);
    canvas.drawLine(
      c,
      tip,
      Paint()
        ..color = v >= 0.8 ? kDanger : kInk
        ..strokeWidth = math.max(1.5, r * 0.08)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(c, r * 0.12, Paint()..color = kBrassLo);
    canvas.drawCircle(c, r * 0.06, Paint()..color = kBrassHi);
  }

  @override
  bool shouldRepaint(covariant _GaugeNeedlePainter old) => old.v != v;
}

// ---- Biểu tượng vật liệu: gỗ, thép, dây thừng, mặt đường, thủy lực ----
class MaterialGlyph extends StatelessWidget {
  const MaterialGlyph({
    super.key,
    required this.material,
    this.width = 42,
    this.height = 24,
  });
  final BridgeMaterial material;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: CustomPaint(painter: _GlyphPainter(material)),
  );
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.material);
  final BridgeMaterial material;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final fill = Paint();
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    switch (material) {
      case BridgeMaterial.wood:
        // Ba tấm ván có vân gỗ và đinh.
        for (var i = 0; i < 3; i++) {
          final y = h * (0.04 + i * 0.32);
          final r = RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.03, y, w * 0.94, h * 0.28),
            const Radius.circular(2),
          );
          canvas.drawRRect(
            r,
            fill..color = i.isEven ? const Color(0xFFB27A44) : kLeatherHi,
          );
          canvas.drawRRect(
            r,
            line
              ..strokeWidth = 0.8
              ..color = const Color(0xFF5A3A1E),
          );
          line
            ..strokeWidth = 0.7
            ..color = const Color(0xFF7A5230);
          canvas.drawLine(
            Offset(w * 0.2, y + h * 0.1),
            Offset(w * 0.5, y + h * 0.13),
            line,
          );
          canvas.drawLine(
            Offset(w * 0.58, y + h * 0.17),
            Offset(w * 0.86, y + h * 0.12),
            line,
          );
          fill.color = const Color(0xFF3B2614);
          canvas.drawCircle(Offset(w * 0.1, y + h * 0.14), 1.1, fill);
          canvas.drawCircle(Offset(w * 0.9, y + h * 0.14), 1.1, fill);
        }
      case BridgeMaterial.steel:
        // Dầm chữ I tán đinh.
        const steel = Color(0xFF8C9AA2);
        const steelDark = Color(0xFF4A5A63);
        canvas.drawRect(
          Rect.fromLTWH(w * 0.03, h * 0.04, w * 0.94, h * 0.22),
          fill..color = steel,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.03, h * 0.74, w * 0.94, h * 0.22),
          fill..color = steel,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.03, h * 0.26, w * 0.94, h * 0.48),
          fill..color = steelDark,
        );
        canvas.drawLine(
          Offset(w * 0.03, h * 0.04),
          Offset(w * 0.97, h * 0.04),
          line
            ..strokeWidth = 1.2
            ..color = const Color(0xFFD3DCDD),
        );
        fill.color = const Color(0xFFD3DCDD);
        for (final fx in [0.12, 0.3, 0.5, 0.7, 0.88]) {
          canvas.drawCircle(Offset(w * fx, h * 0.15), 1.1, fill);
          canvas.drawCircle(Offset(w * fx, h * 0.85), 1.1, fill);
        }
      case BridgeMaterial.cable:
        // Cuộn dây thừng.
        final c = Offset(w * 0.5, h * 0.52);
        for (var i = 0; i < 3; i++) {
          final rx = w * (0.44 - i * 0.12);
          final ry = h * (0.44 - i * 0.11);
          canvas.drawOval(
            Rect.fromCenter(center: c, width: rx * 2, height: ry * 2),
            line
              ..strokeWidth = 3.0
              ..color = i.isEven ? kRopeLight : kRopeDark,
          );
        }
        line
          ..strokeWidth = 0.9
          ..color = kRopeDark;
        for (var i = 0; i < 7; i++) {
          final a = i * math.pi * 2 / 7;
          canvas.drawLine(
            c + Offset(math.cos(a) * w * 0.38, math.sin(a) * h * 0.38),
            c + Offset(math.cos(a) * w * 0.44, math.sin(a) * h * 0.44),
            line,
          );
        }
      case BridgeMaterial.road:
        // Mặt đường lát ván, vạch đứt giữa.
        final slab = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.02, h * 0.2, w * 0.96, h * 0.6),
          const Radius.circular(3),
        );
        canvas.drawRRect(slab, fill..color = const Color(0xFF5B4B3B));
        canvas.drawRect(
          Rect.fromLTWH(w * 0.02, h * 0.2, w * 0.96, h * 0.08),
          fill..color = const Color(0xFF8B7459),
        );
        line
          ..strokeWidth = 1.6
          ..color = kBrassHi;
        for (var i = 0; i < 4; i++) {
          final x = w * (0.12 + i * 0.22);
          canvas.drawLine(
            Offset(x, h * 0.52),
            Offset(x + w * 0.12, h * 0.52),
            line,
          );
        }
        line
          ..strokeWidth = 0.8
          ..color = const Color(0xFF2E241A);
        for (var i = 1; i < 4; i++) {
          final x = w * (0.02 + i * 0.24);
          canvas.drawLine(Offset(x, h * 0.3), Offset(x, h * 0.78), line);
        }
      case BridgeMaterial.hydraulic:
        // Xi lanh và ty đẩy.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.04, h * 0.28, w * 0.5, h * 0.44),
            const Radius.circular(3),
          ),
          fill..color = const Color(0xFF7A5A34),
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.5, h * 0.42, w * 0.4, h * 0.16),
          fill..color = const Color(0xFFC9CFCF),
        );
        fill.color = kBrassHi;
        canvas.drawCircle(Offset(w * 0.1, h * 0.5), 2.2, fill);
        canvas.drawCircle(Offset(w * 0.93, h * 0.5), 2.2, fill);
    }
  }

  @override
  bool shouldRepaint(covariant _GlyphPainter old) => old.material != material;
}

// ---- Điện tín / giấy ghim đinh ----
class TelegramPaper extends StatelessWidget {
  const TelegramPaper({
    super.key,
    required this.child,
    this.tag = 'ĐIỆN TÍN',
    this.alert = false,
    this.maxWidth = 440,
  });
  final Widget child;
  final String? tag;
  final bool alert;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: CustomPaint(
        painter: _TelegramPainter(alert),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 7, 20, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (tag != null) ...[
                Text(
                  tag!,
                  style: TextStyle(
                    color: alert ? kDanger : kBrassLo,
                    fontFamily: 'RokkittSlab',
                    fontSize: 10,
                    letterSpacing: 1.2,
                    height: 1.2,
                  ),
                ),
                const SizedBox(width: 8),
                const SizedBox(
                  height: 18,
                  width: 1,
                  child: ColoredBox(color: kRule),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class _TelegramPainter extends CustomPainter {
  const _TelegramPainter(this.alert);
  final bool alert;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shadow = RRect.fromRectAndRadius(
      rect.shift(const Offset(0, 2)),
      const Radius.circular(3),
    );
    canvas.drawRRect(shadow, Paint()..color = const Color(0x55000000));
    final body = RRect.fromRectAndRadius(rect, const Radius.circular(3));
    canvas.drawRRect(
      body,
      Paint()..color = alert ? const Color(0xFFF3D9C4) : kPaperHi,
    );
    canvas.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = kRule,
    );
    // Hai đinh ghim hai đầu.
    for (final x in [7.0, size.width - 7.0]) {
      final p = Offset(x, size.height / 2);
      canvas.drawCircle(
        p.translate(0.8, 1.2),
        3.2,
        Paint()..color = const Color(0x66000000),
      );
      canvas.drawCircle(p, 3.2, Paint()..color = kBrassLo);
      canvas.drawCircle(
        p.translate(-0.8, -0.8),
        1.2,
        Paint()..color = kBrassHi,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TelegramPainter old) => old.alert != alert;
}

// ---- Bảng "Đóng cửa" treo dây (nút tạm dừng) ----
class ClosedSign extends StatelessWidget {
  const ClosedSign({super.key, this.text = 'ĐÓNG CỬA'});
  final String text;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _SignPainter(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(9, 8, 9, 4),
        child: Text(
          text,
          maxLines: 1,
          style: const TextStyle(
            color: kCream,
            fontFamily: 'RokkittSlab',
            fontSize: 10,
            letterSpacing: 1.0,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

class _SignPainter extends CustomPainter {
  const _SignPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final cord = Paint()
      ..color = kRopeLight
      ..strokeWidth = 1.2;
    canvas.drawLine(
      Offset(size.width * 0.2, 0),
      Offset(size.width * 0.2, 6),
      cord,
    );
    canvas.drawLine(
      Offset(size.width * 0.8, 0),
      Offset(size.width * 0.8, 6),
      cord,
    );
    final board = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 5, size.width, size.height - 5),
      const Radius.circular(3),
    );
    canvas.drawRRect(board, Paint()..color = kDanger);
    canvas.drawRRect(
      board,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = kBrassHi.withValues(alpha: 0.7),
    );
  }

  @override
  bool shouldRepaint(covariant _SignPainter old) => false;
}

// ---- Thắt lưng da đựng dụng cụ (hoàn tác / làm lại / xóa) ----
class ToolbeltStrap extends StatelessWidget {
  const ToolbeltStrap({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: const _StrapPainter(),
    child: Padding(padding: const EdgeInsets.all(4), child: child),
  );
}

class _StrapPainter extends CustomPainter {
  const _StrapPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(10),
    );
    canvas.drawRRect(
      r.shift(const Offset(0, 2)),
      Paint()..color = const Color(0x55000000),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kLeatherHi, kLeather],
        ).createShader(Offset.zero & size),
    );
    final inner = r.deflate(3);
    final path = Path()..addRRect(inner);
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      final paint = Paint()
        ..strokeWidth = 1.2
        ..color = kBrassHi.withValues(alpha: 0.55);
      while (d < m.length) {
        final a = m.getTangentForOffset(d)!.position;
        final b = m.getTangentForOffset(math.min(m.length, d + 3.5))!.position;
        canvas.drawLine(a, b, paint);
        d += 7.0;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StrapPainter old) => false;
}

// ---- Cần gạt / còi tàu hơi nước (nút Chạy thử) ----
class SteamLeverButton extends StatelessWidget {
  const SteamLeverButton({
    super.key,
    required this.text,
    required this.onTap,
    this.onDisabledTap,
    this.enabled = true,
    this.height = 54,
    this.textSize = 14,
  });

  final String text;
  final VoidCallback onTap;
  final VoidCallback? onDisabledTap;
  final bool enabled;
  final double height;
  final double textSize;

  @override
  Widget build(BuildContext context) {
    return SkinBox(
      kind: SkinKind.brass,
      onTap: onTap,
      onDisabledTap: onDisabledTap,
      enabled: enabled,
      minHeight: height,
      minWidth: 96,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 22,
            height: 30,
            child: CustomPaint(painter: _LeverPainter(enabled)),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: kInk,
                fontFamily: 'RokkittSlab',
                fontSize: textSize,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LeverPainter extends CustomPainter {
  const _LeverPainter(this.armed);
  final bool armed;

  @override
  void paint(Canvas canvas, Size size) {
    final base = Offset(size.width * 0.5, size.height * 0.88);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: base, width: size.width * 0.9, height: 6),
        const Radius.circular(3),
      ),
      Paint()..color = kWoodLo,
    );
    // Thanh gạt nghiêng: hạ xuống khi sẵn sàng.
    final tip = armed
        ? Offset(size.width * 0.82, size.height * 0.2)
        : Offset(size.width * 0.18, size.height * 0.2);
    canvas.drawLine(
      base,
      tip,
      Paint()
        ..color = kWoodLo
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(tip, 4.2, Paint()..color = kDanger);
    canvas.drawCircle(tip.translate(-1, -1), 1.3, Paint()..color = kCream);
    canvas.drawCircle(base, 2.4, Paint()..color = kBrassLo);
  }

  @override
  bool shouldRepaint(covariant _LeverPainter old) => old.armed != armed;
}

// ---- Dấu đóng (rơi xuống, nảy nhẹ) ----
class StampDrop extends StatefulWidget {
  const StampDrop({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.fromScale = 2.2,
    this.tilt = -8,
    this.onLand,
  });
  final Widget child;
  final Duration delay;
  final double fromScale;
  final double tilt; // độ
  final VoidCallback? onLand;

  @override
  State<StampDrop> createState() => _StampDropState();
}

class _StampDropState extends State<StampDrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    _ctrl.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onLand?.call();
    });
    if (widget.delay == Duration.zero) {
      _ctrl.forward();
    } else {
      Future<void>.delayed(widget.delay, () {
        if (mounted) _ctrl.forward();
      });
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final t = _ctrl.value;
        final drop = Curves.easeInCubic.transform((t / 0.6).clamp(0.0, 1.0));
        final bounce = t < 0.6
            ? 0.0
            : math.sin((t - 0.6) / 0.4 * math.pi) * 0.08;
        final scale =
            widget.fromScale + (1.0 - widget.fromScale) * drop - bounce;
        final angle = (widget.tilt * (0.4 + 0.6 * drop)) * math.pi / 180.0;
        return Opacity(
          opacity: (t * 4).clamp(0.0, 1.0),
          child: Transform.rotate(
            angle: angle,
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
      child: widget.child,
    );
  }
}
