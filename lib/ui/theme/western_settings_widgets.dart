// Bộ điều khiển phong cách Viễn Tây cho màn Cài đặt: bảng gỗ đóng đinh,
// tờ hợp đồng cũ, cần gạt đồng thau, thước gỗ đo âm lượng, biển gỗ treo dây.
// Không dùng bất kỳ đường kẻ ngang nào (không có vân giấy học sinh).
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../../data/audio_service.dart';
import 'western_theme.dart';

/// Bảng gỗ ghép từ các tấm ván dọc, kẹp sắt bốn góc, đinh ở các mối ghép.
class SettingsBoard extends StatelessWidget {
  const SettingsBoard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: const _BoardPainter(),
    child: Padding(padding: padding, child: child),
  );
}

class _BoardPainter extends CustomPainter {
  const _BoardPainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 80 || size.height < 60) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));
    drawSoftShadow(canvas, size, corner: 14.0, depth: 14.0, alpha: 0.5);
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF4A372A), Color(0xFF2B1F17)],
        ).createShader(rect),
    );
    canvas.save();
    canvas.clipRRect(rrect);
    // Các tấm ván dọc: sắc độ khác nhau, mối ghép tối kèm vệt sáng.
    final cuts = <double>[0.0, 0.24, 0.51, 0.77, 1.0];
    for (var i = 0; i + 1 < cuts.length; i++) {
      final x0 = size.width * cuts[i];
      final x1 = size.width * cuts[i + 1];
      final tone = westernNoise(i + 5, 21);
      canvas.drawRect(
        Rect.fromLTRB(x0, 0, x1, size.height),
        Paint()
          ..color =
              (tone > 0.5 ? const Color(0xFFFFE2B0) : const Color(0xFF000000))
                  .withValues(alpha: 0.025 + 0.04 * tone),
      );
      if (i > 0) {
        canvas.drawRect(
          Rect.fromLTWH(x0 - 1.2, 0, 2.4, size.height),
          Paint()..color = const Color(0xCC120C08),
        );
        canvas.drawRect(
          Rect.fromLTWH(x0 + 1.2, 0, 1.0, size.height),
          Paint()..color = const Color(0x22F0CB85),
        );
      }
    }
    drawBurnMarks(canvas, size, seed: 17, a: 0.55);
    canvas.restore();
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = const Color(0xFF120C08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    drawIronCorner(canvas, const Offset(3, 3), 1, 1, 26);
    drawIronCorner(canvas, Offset(size.width - 3, 3), -1, 1, 26);
    drawIronCorner(canvas, Offset(3, size.height - 3), 1, -1, 26);
    drawIronCorner(canvas, Offset(size.width - 3, size.height - 3), -1, -1, 26);
    for (var i = 1; i + 1 < cuts.length; i++) {
      final x = size.width * cuts[i];
      drawNail(canvas, Offset(x, 9), 2.6);
      drawNail(canvas, Offset(x, size.height - 9), 2.6);
    }
  }

  @override
  bool shouldRepaint(covariant _BoardPainter old) => false;
}

/// Tờ hợp đồng cũ ghim lên bảng: mép rách, ố nâu, cháy xém ở góc, hai đinh ghim.
class ContractPaper extends StatelessWidget {
  const ContractPaper({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.seed = 6,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final int seed;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ContractPainter(seed),
    child: Padding(padding: padding, child: child),
  );
}

class _ContractPainter extends CustomPainter {
  const _ContractPainter(this.seed);
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w < 60 || h < 40) return;
    final path = buildTornPath(w, h, 9.0, 1.8, seed);
    drawSoftShadow(canvas, size, corner: 6.0, depth: 8.0, alpha: 0.5);
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kPaperHi, Color.lerp(kPaperHi, kPaperLo, 0.5)!],
        ).createShader(Offset.zero & size),
    );
    canvas.save();
    canvas.clipPath(path);
    // Vệt ố nước.
    for (var i = 0; i < 3; i++) {
      final c = Offset(
        w * (0.15 + westernNoise(i + 1, seed) * 0.7),
        h * (0.2 + westernNoise(i + 4, seed) * 0.6),
      );
      canvas.drawCircle(
        c,
        math.min(w, h) * (0.25 + 0.12 * i),
        Paint()..color = kBurn.withValues(alpha: 0.055),
      );
    }
    // Một nếp gấp dọc duy nhất.
    drawPaperFolds(canvas, size, seed: seed, a: 0.7, horizontal: false);
    drawBurnMarks(canvas, size, seed: seed, a: 0.9, scorchBlob: false);
    // Viền cháy sém quanh mép.
    canvas.drawPath(
      path,
      Paint()
        ..color = kBurn.withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 18,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = kBurn.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );
    canvas.restore();
    drawPushPin(canvas, const Offset(16, 13), 5.0);
    drawPushPin(canvas, Offset(w - 16, 13), 5.0, color: kBrassLo);
  }

  @override
  bool shouldRepaint(covariant _ContractPainter old) => old.seed != seed;
}

/// Bảng hiệu nhỏ bằng đồng thau đóng đinh (nhãn "Bảng thông báo").
class BrassPlate extends StatelessWidget {
  const BrassPlate(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: const _BrassPlatePainter(),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      child: Text(
        text,
        maxLines: 1,
        style: const TextStyle(
          color: kInk,
          fontFamily: 'RokkittBody',
          fontSize: 12,
          height: 1.2,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    ),
  );
}

class _BrassPlatePainter extends CustomPainter {
  const _BrassPlatePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(4),
    );
    canvas.drawRRect(
      r.shift(const Offset(0, 1.2)),
      Paint()..color = const Color(0x66000000),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kBrassHi, kGold],
        ).createShader(Offset.zero & size),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..color = kBrassLo
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    drawNail(canvas, Offset(5, size.height / 2), 1.5);
    drawNail(canvas, Offset(size.width - 5, size.height / 2), 1.5);
  }

  @override
  bool shouldRepaint(covariant _BrassPlatePainter old) => false;
}

/// Tiêu đề chữ khắc chìm vào gỗ, kèm huy hiệu cảnh sát trưởng.
class CarvedTitle extends StatelessWidget {
  const CarvedTitle({super.key, required this.title, this.eyebrow});
  final String title;
  final String? eyebrow;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SheriffStar(size: 34),
      const SizedBox(width: 12),
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (eyebrow != null) BrassPlate(eyebrow!),
          Text(
            title,
            maxLines: 1,
            style: const TextStyle(
              color: Color(0xFFE9D3A6),
              fontFamily: 'RokkittSlab',
              fontSize: 28,
              height: 1.15,
              letterSpacing: 2.0,
              shadows: [
                Shadow(color: Color(0xFF0D0805), offset: Offset(-1, -1.2)),
                Shadow(color: Color(0x66F0CB85), offset: Offset(0, 1.4)),
              ],
            ),
          ),
        ],
      ),
    ],
  );
}

/// Cần gạt đồng thau trên tấm sắt: gạt sang phải là bật, sang trái là tắt.
class LeverSwitch extends StatelessWidget {
  const LeverSwitch({super.key, required this.checked});
  final bool checked;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(end: checked ? 1.0 : 0.0),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutBack,
    builder: (context, t, _) => SizedBox(
      width: 64,
      height: 40,
      child: CustomPaint(painter: _LeverPainter(t)),
    ),
  );
}

class _LeverPainter extends CustomPainter {
  const _LeverPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final plate = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    );
    canvas.drawRRect(
      plate.shift(const Offset(0, 1.5)),
      Paint()..color = const Color(0x66000000),
    );
    canvas.drawRRect(
      plate,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kIronHi, kIron],
        ).createShader(Offset.zero & size),
    );
    canvas.drawRRect(
      plate,
      Paint()
        ..color = const Color(0xFF14100D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    for (final o in [
      const Offset(6, 6),
      Offset(size.width - 6, 6),
      Offset(6, size.height - 6),
      Offset(size.width - 6, size.height - 6),
    ]) {
      drawNail(canvas, o, 1.9);
    }
    // Đèn báo: đỏ khi tắt, xanh lục khi bật.
    final on = t > 0.5;
    canvas.drawCircle(
      Offset(size.width - 12, size.height / 2 + 9),
      3.0,
      Paint()..color = on ? const Color(0xFF9BC46A) : const Color(0xFF55231B),
    );
    canvas.drawCircle(
      Offset(12, size.height / 2 + 9),
      3.0,
      Paint()..color = on ? const Color(0xFF2A3A1D) : const Color(0xFFD9573F),
    );
    // Cần gạt xoay quanh trục ở giữa đáy.
    final pivot = Offset(size.width / 2, size.height - 10);
    final angle = (-0.95 + 1.9 * t.clamp(-0.1, 1.1)) * 0.62 - 0.0;
    final tip = pivot + Offset(math.sin(angle), -math.cos(angle)) * 24;
    canvas.drawLine(
      pivot + const Offset(0, 1.5),
      tip + const Offset(0, 1.5),
      Paint()
        ..color = const Color(0x77000000)
        ..strokeWidth = 5.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      pivot,
      tip,
      Paint()
        ..color = kBrassLo
        ..strokeWidth = 5.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      pivot,
      tip,
      Paint()
        ..color = kBrassHi
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(tip, 5.2, Paint()..color = kBrassLo);
    canvas.drawCircle(tip, 4.2, Paint()..color = on ? kBrassHi : kGold);
    canvas.drawCircle(
      tip - const Offset(1.3, 1.5),
      1.4,
      Paint()..color = const Color(0xAAFFFFFF),
    );
    canvas.drawCircle(pivot, 4.0, Paint()..color = kIron);
    canvas.drawCircle(pivot, 2.0, Paint()..color = kBrassHi);
  }

  @override
  bool shouldRepaint(covariant _LeverPainter old) => old.t != t;
}

/// Hàng bật/tắt: nhãn gỗ viền chỉ khâu với cần gạt đồng thau bên phải.
class LeverToggle extends StatelessWidget {
  const LeverToggle({
    super.key,
    required this.text,
    required this.checked,
    required this.onChange,
    this.icon,
    this.enabled = true,
  });

  final String text;
  final bool checked;
  final ValueChanged<bool> onChange;
  final WesternIconId? icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: checked,
    label: text,
    child: SkinBox(
      kind: checked ? SkinKind.paperOn : SkinKind.paper,
      onTap: () => onChange(!checked),
      enabled: enabled,
      corner: 10,
      stitch: false,
      minHeight: 52,
      onToggleSound: !checked,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Row(
        children: [
          if (icon != null) ...[
            WesternIcon(
              icon: icon!,
              size: 20,
              tint: checked ? kLeather : kMute,
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: kInk,
                fontFamily: 'RokkittBody',
                fontSize: TypeScale.body,
                height: 19.0 / 14.0,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 6),
          LeverSwitch(checked: checked),
        ],
      ),
    ),
  );
}

/// Thước gỗ đo âm lượng: vạch chia dọc, dải đồng thau chạy theo giá trị,
/// kim đồng thau đóng đinh. Vùng chạm cao 48dp.
class RulerSlider extends StatelessWidget {
  const RulerSlider({
    super.key,
    required this.value,
    required this.onChange,
    required this.label,
    this.enabled = true,
  });

  final double value;
  final ValueChanged<double> onChange;
  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    const pad = 14.0;
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        void updateAt(double x) {
          if (!enabled || w <= 2 * pad) return;
          onChange(((x - pad) / (w - 2 * pad)).clamp(0.0, 1.0));
        }

        return Semantics(
          label: label,
          slider: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => updateAt(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => updateAt(d.localPosition.dx),
            child: Opacity(
              opacity: enabled ? 1.0 : 0.5,
              child: SizedBox(
                height: kTouch,
                width: double.infinity,
                child: CustomPaint(
                  painter: _RulerPainter(value.clamp(0.0, 1.0)),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RulerPainter extends CustomPainter {
  const _RulerPainter(this.value);
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 14.0;
    final cy = size.height / 2 + 3;
    final bar = RRect.fromRectAndRadius(
      Rect.fromLTRB(2, cy - 9, size.width - 2, cy + 9),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      bar.shift(const Offset(0, 1.6)),
      Paint()..color = const Color(0x55000000),
    );
    canvas.drawRRect(
      bar,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFC9A66B), Color(0xFF9C7A45)],
        ).createShader(bar.outerRect),
    );
    canvas.drawRRect(
      bar,
      Paint()
        ..color = const Color(0xFF4A3220)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    final left = pad;
    final right = math.max(pad + 1, size.width - pad);
    final x = left + (right - left) * value;
    // Dải đồng thau đã "đo" được.
    if (x > left) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(4, cy - 5, x, cy + 5),
          const Radius.circular(2),
        ),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [kBrassHi, kGold, kBrassLo],
          ).createShader(Rect.fromLTRB(4, cy - 5, x, cy + 5)),
      );
    }
    // Vạch chia dọc: dài ở 0/25/50/75/100, ngắn xen giữa.
    final tick = Paint()
      ..color = const Color(0xFF2A1D14)
      ..strokeWidth = 1.2;
    for (var i = 0; i <= 20; i++) {
      final tx = left + (right - left) * i / 20.0;
      final long = i % 5 == 0;
      canvas.drawLine(
        Offset(tx, cy + 9),
        Offset(tx, cy + (long ? 17 : 13)),
        tick,
      );
    }
    drawNail(canvas, Offset(7, cy), 2.0);
    drawNail(canvas, Offset(size.width - 7, cy), 2.0);
    // Kim chỉ: đầu đinh đồng thau + mũi tam giác chỉ xuống thước.
    canvas.drawCircle(
      Offset(x + 1.2, cy - 15),
      9.5,
      Paint()..color = const Color(0x55000000),
    );
    final tri = Path()
      ..moveTo(x - 6, cy - 14)
      ..lineTo(x + 6, cy - 14)
      ..lineTo(x, cy + 4)
      ..close();
    canvas.drawPath(tri, Paint()..color = kBrassLo);
    canvas.drawCircle(Offset(x, cy - 16), 9.0, Paint()..color = kBrassLo);
    canvas.drawCircle(
      Offset(x, cy - 16),
      7.4,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kBrassHi, kGold],
        ).createShader(Rect.fromCircle(center: Offset(x, cy - 16), radius: 8)),
    );
    canvas.drawCircle(Offset(x, cy - 16), 2.4, Paint()..color = kBrassLo);
  }

  @override
  bool shouldRepaint(covariant _RulerPainter old) => old.value != value;
}

/// Hàng biển gỗ treo dưới một thanh xà bằng hai sợi dây thừng. Biển đang chọn
/// là tấm đồng thau sáng; các biển khác là ván gỗ cũ. Mỗi biển cao ≥48dp.
class HangingSignRow extends StatelessWidget {
  const HangingSignRow({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
    this.fontSize = 13,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    const rope = 10.0;
    return CustomPaint(
      painter: const _BeamPainter(),
      child: Padding(
        padding: const EdgeInsets.only(top: 7),
        child: Row(
          children: [
            for (var i = 0; i < labels.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == selected,
                  label: labels[i],
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      UiSound.tap();
                      onSelect(i);
                    },
                    child: Padding(
                      padding: const EdgeInsets.only(top: 0),
                      child: Transform.rotate(
                        angle: i == selected
                            ? 0.0
                            : (i.isEven ? 0.012 : -0.012),
                        alignment: Alignment.topCenter,
                        child: CustomPaint(
                          painter: _SignPainter(
                            active: i == selected,
                            ropeLen: rope,
                          ),
                          child: Container(
                            constraints: const BoxConstraints(
                              minHeight: kTouch + rope,
                            ),
                            padding: const EdgeInsets.fromLTRB(
                              2,
                              rope + 4,
                              2,
                              4,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              labels[i],
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: i == selected ? kInk : kCream,
                                fontFamily: 'RokkittBody',
                                fontSize: fontSize,
                                height: 16 / 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BeamPainter extends CustomPainter {
  const _BeamPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, 8),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      r.shift(const Offset(0, 1.4)),
      Paint()..color = const Color(0x55000000),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF6A4B33), Color(0xFF3A2819)],
        ).createShader(r.outerRect),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..color = const Color(0xFF1B120B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    drawNail(canvas, const Offset(6, 4), 1.6);
    drawNail(canvas, Offset(size.width - 6, 4), 1.6);
  }

  @override
  bool shouldRepaint(covariant _BeamPainter old) => false;
}

class _SignPainter extends CustomPainter {
  const _SignPainter({required this.active, required this.ropeLen});
  final bool active;
  final double ropeLen;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 20 || size.height < 24) return;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTRB(0, ropeLen, size.width, size.height),
      const Radius.circular(5),
    );
    // Hai dây thừng buộc lên xà (phần ropeLen + 7 px phía trên biển).
    final rp = Paint()
      ..color = kRopeLight
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    final rs = Paint()
      ..color = kRopeDark
      ..strokeWidth = 0.9;
    for (final x in [size.width * 0.22, size.width * 0.78]) {
      canvas.drawLine(Offset(x, -1), Offset(x, ropeLen + 3), rp);
      canvas.drawLine(Offset(x + 0.6, -1), Offset(x + 0.6, ropeLen + 3), rs);
    }
    canvas.drawRRect(
      body.shift(const Offset(0, 1.8)),
      Paint()..color = const Color(0x66000000),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: active
              ? const [kBrassHi, kGold]
              : const [Color(0xFF5A4331), Color(0xFF3B2B1E)],
        ).createShader(body.outerRect),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..color = active ? kBrassLo : const Color(0xFF17100B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = active ? 1.8 : 1.2,
    );
    for (final x in [size.width * 0.22, size.width * 0.78]) {
      drawNail(canvas, Offset(x, ropeLen + 5), 1.7);
    }
    if (active) {
      // Dấu đóng đỏ nhỏ ở góc biển đang chọn.
      canvas.drawCircle(
        Offset(size.width - 9, size.height - 9),
        3.4,
        Paint()..color = kStampRed.withValues(alpha: 0.85),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SignPainter old) =>
      old.active != active || old.ropeLen != ropeLen;
}

// ---------------------------------------------------------------------------
// Sổ da (Sổ thành tích / Hồ sơ)
// ---------------------------------------------------------------------------

/// Bìa sổ da khâu chỉ, góc sắt, gáy ở giữa; bên trong là hai trang giấy da.
/// Không có đường kẻ ngang nào: vân da là các chấm li ti.
class LeatherLedger extends StatelessWidget {
  const LeatherLedger({
    super.key,
    required this.left,
    required this.right,
    this.leftWidth = 232.0,
    this.padding = const EdgeInsets.fromLTRB(14, 12, 14, 12),
    this.gap = 14.0,
  });

  final Widget left;
  final Widget right;
  final double leftWidth;
  final EdgeInsets padding;

  /// Bề ngang gáy sổ giữa hai trang.
  final double gap;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _LedgerPainter(
      spineX: padding.left + leftWidth + gap / 2,
      gap: gap,
    ),
    child: Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: leftWidth, child: left),
          SizedBox(width: gap),
          Expanded(child: right),
        ],
      ),
    ),
  );
}

class _LedgerPainter extends CustomPainter {
  const _LedgerPainter({required this.spineX, required this.gap});
  final double spineX;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 120 || size.height < 80) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));
    drawSoftShadow(canvas, size, corner: 14.0, depth: 12.0, alpha: 0.5);
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF8F6038), Color(0xFF5B3920)],
        ).createShader(rect),
    );
    canvas.save();
    canvas.clipRRect(rrect);
    final speck = Paint();
    for (var i = 0; i < 260; i++) {
      final x = westernNoise(i, 31) * size.width;
      final y = westernNoise(i, 47) * size.height;
      speck.color =
          (i.isEven ? const Color(0xFF000000) : const Color(0xFFF0CB85))
              .withValues(alpha: 0.05 + 0.07 * westernNoise(i, 59));
      canvas.drawCircle(Offset(x, y), 0.8 + 1.4 * westernNoise(i, 71), speck);
    }
    // Gáy sổ: dải da sẫm có hai gân nổi.
    final spine = Rect.fromCenter(
      center: Offset(spineX, size.height / 2),
      width: gap + 4,
      height: size.height,
    );
    canvas.drawRect(spine, Paint()..color = const Color(0xFF3A2412));
    for (final dx in [-gap / 2 - 1, gap / 2 + 1]) {
      canvas.drawRect(
        Rect.fromLTWH(spineX + dx - 1, 0, 2, size.height),
        Paint()..color = const Color(0x33F0CB85),
      );
    }
    canvas.restore();
    drawStitching(
      canvas,
      RRect.fromRectAndRadius(rect.deflate(5), const Radius.circular(10)),
      const Color(0xCCF0CB85),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = const Color(0xFF2A190C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    drawIronCorner(canvas, const Offset(2, 2), 1, 1, 22);
    drawIronCorner(canvas, Offset(size.width - 2, 2), -1, 1, 22);
    drawIronCorner(canvas, Offset(2, size.height - 2), 1, -1, 22);
    drawIronCorner(canvas, Offset(size.width - 2, size.height - 2), -1, -1, 22);
  }

  @override
  bool shouldRepaint(covariant _LedgerPainter old) =>
      old.spineX != spineX || old.gap != gap;
}

/// Một trang giấy da của sổ (mép rách nhẹ, ố giấy, nếp gấp dọc; không đinh và
/// không có nếp/đường kẻ ngang).
class LedgerPage extends StatelessWidget {
  const LedgerPage({
    super.key,
    required this.child,
    this.seed = 4,
    this.padding = const EdgeInsets.fromLTRB(12, 10, 12, 10),
  });

  final Widget child;
  final int seed;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: ParchmentPainter(
      rivets: false,
      shadow: false,
      burn: false,
      seed: seed,
    ),
    foregroundPainter: _LedgerPageOverlay(seed),
    child: Padding(padding: padding, child: child),
  );
}

class _LedgerPageOverlay extends CustomPainter {
  const _LedgerPageOverlay(this.seed);
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 8 || size.height <= 8) return;
    canvas.save();
    canvas.clipPath(buildTornPath(size.width, size.height, 7.0, 1.6, seed));
    drawPaperFolds(canvas, size, seed: seed, a: 0.7, horizontal: false);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LedgerPageOverlay old) => old.seed != seed;
}
