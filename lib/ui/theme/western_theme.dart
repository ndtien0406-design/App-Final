// Shared typography, controls, sheets, and color treatments.
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../../data/audio_service.dart';
import 'decor_cache.dart';
import 'motion.dart';
import 'western_extras.dart';
import 'western_icon.dart';
import 'western_painters.dart';

export 'western_extras.dart';
export 'western_icon.dart';
export 'western_painters.dart';
export 'western_settings_widgets.dart';

class Space {
  const Space._();
  static const double xs = 4.0;
  static const double s = 8.0;
  static const double m = 12.0;
  static const double l = 16.0;
  static const double xl = 24.0;
}

const double kTouch = 48.0;
const BorderRadius kCorner = BorderRadius.all(Radius.circular(8.0));
const BorderRadius kSmallCorner = BorderRadius.all(Radius.circular(5.0));

class TypeScale {
  const TypeScale._();
  static const double display = 40.0;
  static const double headline = 24.0;
  static const double title = 18.0;
  static const double body = 14.0;
  static const double label = 12.0;
}

class WesternLabel extends StatelessWidget {
  const WesternLabel(
    this.text, {
    super.key,
    this.color = kInk,
    this.size = 13.0,
    this.bold = false,
    this.maxLines,
    this.align,
  });

  final String text;
  final Color color;
  final double size;
  final bool bold;
  final int? maxLines;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) {
    final slab = bold && size >= 17.0;
    return Text(
      text,
      maxLines: maxLines,
      overflow: maxLines != null ? TextOverflow.ellipsis : null,
      textAlign: align,
      style: TextStyle(
        color: color,
        fontSize: size,
        height: 1.35,
        fontFamily: slab ? 'RokkittSlab' : 'RokkittBody',
        fontWeight: slab
            ? FontWeight.w400
            : (bold ? FontWeight.w700 : FontWeight.w500),
      ),
    );
  }
}

class WesternHeading extends StatelessWidget {
  const WesternHeading(
    this.text, {
    super.key,
    this.color = kInk,
    this.size = TypeScale.headline,
    this.maxLines = 2,
    this.align,
  });

  final String text;
  final Color color;
  final double size;
  final int maxLines;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: TextStyle(
        color: color,
        fontSize: size,
        height: 1.3,
        fontFamily: 'RokkittSlab',
        fontWeight: FontWeight.w400,
      ),
    );
  }
}

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color = kMute});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        fontSize: TypeScale.label,
        height: 17.0 / 12.0,
        fontFamily: 'RokkittBody',
        fontWeight: FontWeight.w700,
        letterSpacing: 1.3,
      ),
    );
  }
}

class StarsRow extends StatelessWidget {
  const StarsRow({
    super.key,
    required this.count,
    required this.size,
    this.empty = const Color(0x553B2A1E),
  });

  final int count;
  final double size;
  final Color empty;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(
        3,
        (i) => SheriffStar(size: size, on: i < count, off: empty),
      ),
    );
  }
}

enum SkinKind {
  leather(kLeatherHi, kLeather, Color(0xFF3A2412), Color(0x8CF2E7D0), kCream),
  wood(kWoodHi, kWood, Color(0xFF130D09), Color(0x61F0CB85), kCream),
  lit(
    Color(0xFF6A4B33),
    Color(0xFF3F2C1F),
    kBrassHi,
    Color(0x80F0CB85),
    kBrassHi,
  ),
  brass(kBrassHi, Color(0xFFDDA84F), kBrassLo, Color(0x472A1D14), kInk),
  brick(
    Color(0xFFB45E42),
    Color(0xFF8C4330),
    Color(0xFF4A2216),
    Color(0x80F2E7D0),
    kCream,
  ),
  paper(
    Color(0xFFFAF2DE),
    Color(0xFFEBDDBB),
    Color(0xFFBFA676),
    Color(0x596B4724),
    kInk,
  ),
  paperOn(Color(0xFFF7E1A6), Color(0xFFEBC877), kGold, Color(0x666B4724), kInk);

  const SkinKind(this.hi, this.lo, this.edge, this.thread, this.ink);
  final Color hi;
  final Color lo;
  final Color edge;
  final Color thread;
  final Color ink;
}

class SkinPainter extends CustomPainter {
  const SkinPainter({
    required this.kind,
    required this.glow,
    this.corner = 10.0,
    this.stitch = true,
  });

  final SkinKind kind;
  final double glow;
  final double corner;
  final bool stitch;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    // Nút đứng yên (không nhấn): vẽ một lần thành ảnh rồi dùng lại. Lúc nhấn
    // (glow > 0, ~330 ms) vẽ vector trực tiếp vì bóng + lớp phủ đổi từng khung.
    if (glow <= 0.0) {
      DecorCache.paint(
        canvas,
        size,
        ('skin', kind, corner, stitch),
        (c) => _paintSkin(c, size),
        bleed: 4.0,
      );
      return;
    }
    _paintSkin(canvas, size);
  }

  void _paintSkin(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(corner));
    final thick = kind == SkinKind.lit ? 2.0 : 1.0;

    final g = glow.clamp(0.0, 1.0);
    // Nút lún: bóng đổ co lại khi bị nhấn.
    canvas.drawRRect(
      rrect.shift(Offset(0, 0.6 + 1.6 * (1.0 - g))),
      Paint()..color = Color.fromRGBO(0, 0, 0, 0.26 + 0.16 * (1.0 - g)),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kind.hi, kind.lo],
        ).createShader(rect),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = kind.edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = thick,
    );

    const inset = 4.0;
    if (stitch &&
        size.width > 2 * inset + 24.0 &&
        size.height > 2 * inset + 16.0) {
      final inner = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          inset + thick,
          inset + thick,
          size.width - 2 * (inset + thick),
          size.height - 2 * (inset + thick),
        ),
        Radius.circular(math.max(2.0, corner - inset)),
      );
      drawDashedRRect(
        canvas,
        inner,
        Paint()
          ..color = kind.thread
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
        3.0,
        2.4,
      );
    }

    if (glow > 0.0) {
      canvas.drawRRect(
        rrect,
        Paint()..color = Color.fromRGBO(0, 0, 0, 0.20 * g),
      );
    }
  }

  @override
  bool shouldRepaint(covariant SkinPainter old) =>
      old.kind != kind ||
      old.glow != glow ||
      old.corner != corner ||
      old.stitch != stitch;
}

// Khử màu (độ bão hòa 0.15) cho nút vô hiệu.
// Khử màu + độ đậm 0.78 gộp một bộ lọc (trước đây Opacity + ColorFiltered =
// hai lớp saveLayer cho mỗi nút vô hiệu).
const ColorFilter _kMutedDim = ColorFilter.matrix(<double>[
  0.4, 0.5, 0.1, 0, 0, //
  0.4, 0.5, 0.1, 0, 0,
  0.4, 0.5, 0.1, 0, 0,
  0, 0, 0, 0.78, 0,
]);

class SkinBox extends StatefulWidget {
  const SkinBox({
    super.key,
    required this.kind,
    required this.onTap,
    required this.child,
    this.enabled = true,
    this.corner = 10.0,
    this.stitch = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 14.0),
    this.minWidth = kTouch,
    this.minHeight = kTouch,
    this.border,
    this.playSound = true,
    this.onToggleSound,
    this.onDisabledTap,
  });

  final SkinKind kind;
  final VoidCallback onTap;
  final Widget child;
  final bool enabled;

  /// Gọi khi chạm vào nút đang vô hiệu (ví dụ để hiện lý do).
  final VoidCallback? onDisabledTap;
  final double corner;
  final bool stitch;
  final EdgeInsetsGeometry padding;
  final double minWidth;
  final double minHeight;
  final BoxBorder? border;
  final bool playSound;
  final bool? onToggleSound;

  @override
  State<SkinBox> createState() => _SkinBoxState();
}

class _SkinBoxState extends State<SkinBox> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 70),
    reverseDuration: const Duration(milliseconds: 260),
  );
  // Nhấn lún nhanh, nhả thì nảy nhẹ như cò súng/nút gỗ.
  late final Animation<double> _press = CurvedAnimation(
    parent: _ctrl,
    curve: Curves.easeOut,
    reverseCurve: Curves.easeOutBack.flipped,
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _down(TapDownDetails _) {
    if (!widget.enabled) return;
    _ctrl.forward();
  }

  void _up() {
    if (!mounted) return;
    _ctrl.reverse();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _down,
      onTapUp: (_) => _up(),
      onTapCancel: _up,
      onTap: widget.enabled
          ? () {
              if (widget.playSound) {
                if (widget.onToggleSound != null) {
                  UiSound.toggle(widget.onToggleSound!);
                } else if (widget.kind == SkinKind.brass) {
                  UiSound.confirm();
                } else {
                  UiSound.tap();
                }
              }
              widget.onTap();
            }
          : widget.onDisabledTap,
      child: AnimatedBuilder(
        animation: _press,
        builder: (context, child) {
          final v = _press.value;
          final scale = 1.0 - 0.04 * v;
          // Vô hiệu: giữ độ đậm cao (0.78) để không chìm vào nền, nhưng
          // khử màu để vẫn khác hẳn trạng thái bật.
          final body = Transform.translate(
            offset: Offset(0, 1.5 * v),
            child: Transform.scale(
              scale: scale,
              child: CustomPaint(
                painter: SkinPainter(
                  kind: widget.kind,
                  glow: v,
                  corner: widget.corner,
                  stitch: widget.stitch,
                ),
                child: Container(
                  constraints: BoxConstraints(
                    minWidth: widget.minWidth,
                    minHeight: widget.minHeight,
                  ),
                  decoration: widget.border != null
                      ? BoxDecoration(
                          border: widget.border,
                          borderRadius: BorderRadius.circular(widget.corner),
                        )
                      : null,
                  padding: widget.padding,
                  child: child,
                ),
              ),
            ),
          );
          if (widget.enabled) return body;
          return ColorFiltered(colorFilter: _kMutedDim, child: body);
        },
        child: widget.child,
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.text,
    required this.onClick,
    this.icon,
    this.detail,
    this.height = 56.0,
    this.enabled = true,
  });

  final String text;
  final VoidCallback onClick;
  final WesternIconId? icon;
  final String? detail;
  final double height;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return SkinBox(
      kind: SkinKind.brass,
      onTap: onClick,
      enabled: enabled,
      corner: 12.0,
      minHeight: math.max(height, kTouch),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.l,
        vertical: Space.s,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            WesternIcon(icon: icon!, size: 24, tint: kInk),
            const SizedBox(width: Space.m),
          ],
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kInk,
                    fontFamily: 'RokkittSlab',
                    fontSize: height >= 56.0 ? 18.0 : 16.0,
                    height: 24.0 / 18.0,
                  ),
                ),
                if (detail != null)
                  Text(
                    detail!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kInk.withValues(alpha: 0.76),
                      fontFamily: 'RokkittBody',
                      fontSize: TypeScale.label,
                      height: 16.0 / 12.0,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.text,
    required this.onClick,
    this.icon,
    this.dark = false,
    this.enabled = true,
    this.tint,
    this.trailing,
    this.height = kTouch,
  });

  final String text;
  final VoidCallback onClick;
  final WesternIconId? icon;
  final bool dark;
  final bool enabled;
  final Color? tint;
  final String? trailing;
  final double height;

  @override
  Widget build(BuildContext context) {
    final kind = dark ? SkinKind.leather : SkinKind.paper;
    final ink = tint ?? kind.ink;
    return SkinBox(
      kind: kind,
      onTap: onClick,
      enabled: enabled,
      minHeight: math.max(height, kTouch),
      padding: const EdgeInsets.symmetric(horizontal: 14.0),
      child: Row(
        mainAxisSize: trailing != null ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            WesternIcon(icon: icon!, size: 20, tint: ink),
            const SizedBox(width: Space.s),
          ],
          Flexible(
            fit: trailing != null ? FlexFit.tight : FlexFit.loose,
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: trailing != null ? TextAlign.start : TextAlign.center,
              style: TextStyle(
                color: ink,
                fontFamily: 'RokkittBody',
                fontSize: 15.0,
                height: 20.0 / 15.0,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: TextStyle(
                color: dark ? kActionGold : kAmber,
                fontFamily: 'RokkittBody',
                fontSize: TypeScale.label,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }
}

class SquareButton extends StatelessWidget {
  const SquareButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onClick,
    this.dark = true,
    this.tint,
    this.enabled = true,
    this.skin,
  });

  final WesternIconId icon;
  final String label;
  final VoidCallback onClick;
  final bool dark;
  final Color? tint;
  final bool enabled;
  final SkinKind? skin;

  @override
  Widget build(BuildContext context) {
    final kind = skin ?? (dark ? SkinKind.wood : SkinKind.paper);
    return SizedBox(
      width: kTouch,
      height: kTouch,
      child: SkinBox(
        kind: kind,
        onTap: onClick,
        enabled: enabled,
        corner: 10.0,
        padding: EdgeInsets.zero,
        child: Center(
          child: WesternIcon(
            icon: icon,
            label: label,
            size: 22,
            tint: tint ?? kind.ink,
          ),
        ),
      ),
    );
  }
}

class WesternTile extends StatelessWidget {
  const WesternTile({
    super.key,
    required this.text,
    required this.icon,
    required this.onClick,
    this.enabled = true,
    this.tint = kInk,
    this.on,
  });

  final String text;
  final WesternIconId icon;
  final VoidCallback onClick;
  final bool enabled;
  final Color tint;
  final bool? on;

  @override
  Widget build(BuildContext context) {
    final active = on != false;
    final label = switch (on) {
      null => text,
      true => '$text · Bật',
      false => '$text · Tắt',
    };
    return SkinBox(
      kind: on == true ? SkinKind.paperOn : SkinKind.paper,
      onTap: onClick,
      enabled: enabled,
      corner: 10.0,
      stitch: false,
      minHeight: 60.0,
      onToggleSound: on != null ? !on! : null,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.xs,
        vertical: Space.s,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          WesternIcon(
            icon: icon,
            size: 22,
            tint: active ? tint : kMute.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: active ? tint : kMute,
              fontFamily: 'RokkittBody',
              fontSize: TypeScale.label,
              height: 15.0 / 12.0,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class WesternProgress extends StatelessWidget {
  const WesternProgress({
    super.key,
    required this.fraction,
    this.track = const Color(0x66000000),
    this.fill = kGold,
  });

  final double fraction;
  final Color track;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: fraction.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 260),
      curve: Curves.fastOutSlowIn,
      builder: (context, value, _) {
        return SizedBox(
          height: 7.0,
          width: double.infinity,
          child: CustomPaint(
            painter: _ProgressPainter(
              fraction: value,
              track: track,
              fill: fill,
            ),
          ),
        );
      },
    );
  }
}

class _ProgressPainter extends CustomPainter {
  const _ProgressPainter({
    required this.fraction,
    required this.track,
    required this.fill,
  });

  final double fraction;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    final full = RRect.fromRectAndRadius(Offset.zero & size, r);
    canvas.drawRRect(full, Paint()..color = track);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width, 1.5), r),
      Paint()..color = const Color(0x59000000),
    );
    final w = size.width * fraction;
    if (w > 0.5) {
      final barRect = Rect.fromLTWH(
        0,
        0,
        math.max(w, size.height),
        size.height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(barRect, r),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(fill, const Color(0xFFFFFFFF), 0.25)!,
              fill,
              Color.lerp(fill, const Color(0xFF000000), 0.30)!,
            ],
          ).createShader(barRect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressPainter old) =>
      old.fraction != fraction || old.track != track || old.fill != fill;
}

class WesternChip extends StatelessWidget {
  const WesternChip({
    super.key,
    this.text,
    required this.onClick,
    this.icon,
    this.enabled = true,
    this.selected = false,
    this.color = kInk,
    this.fill = kRaised,
    this.height = kTouch,
    this.textSize = 13.0,
    this.iconLabel,
    this.onDisabledTap,
  });

  final String? text;
  final VoidCallback onClick;
  final VoidCallback? onDisabledTap;
  final WesternIconId? icon;
  final bool enabled;
  final bool selected;
  final Color color;
  final Color fill;
  final double height;
  final double textSize;
  final String? iconLabel;

  @override
  Widget build(BuildContext context) {
    final SkinKind kind;
    if (fill == kCommand || fill == kWood) {
      kind = selected ? SkinKind.lit : SkinKind.wood;
    } else if (fill == kActionGold) {
      kind = SkinKind.brass;
    } else if (fill == kCoral || fill == kDanger) {
      kind = SkinKind.brick;
    } else if (selected) {
      kind = SkinKind.leather;
    } else {
      kind = SkinKind.paper;
    }

    final tint =
        (kind == SkinKind.paper &&
            color != kInk &&
            color != kCream &&
            color != const Color(0xFFFFFFFF))
        ? color
        : kind.ink;

    return SkinBox(
      kind: kind,
      onTap: onClick,
      onDisabledTap: onDisabledTap,
      enabled: enabled,
      minHeight: height,
      minWidth: height,
      padding: EdgeInsets.symmetric(
        horizontal: text == null ? 8.0 : 14.0,
        vertical: 4.0,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null)
            WesternIcon(
              icon: icon!,
              label: iconLabel,
              size: textSize + 9.0,
              tint: tint,
            ),
          if (icon != null && text != null) const SizedBox(width: 7),
          if (text != null)
            Flexible(
              child: Text(
                text!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tint,
                  fontSize: textSize,
                  height: 1.35,
                  fontFamily: (kind == SkinKind.brass && textSize >= 14)
                      ? 'RokkittSlab'
                      : 'RokkittBody',
                  fontWeight: (kind == SkinKind.brass && textSize >= 14)
                      ? FontWeight.w400
                      : FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class WesternToggle extends StatelessWidget {
  const WesternToggle({
    super.key,
    required this.text,
    required this.checked,
    required this.onChange,
    this.enabled = true,
    this.icon,
    this.detail,
  });

  final String text;
  final bool checked;
  final ValueChanged<bool> onChange;
  final bool enabled;
  final WesternIconId? icon;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return SkinBox(
      kind: checked ? SkinKind.paperOn : SkinKind.paper,
      onTap: () => onChange(!checked),
      enabled: enabled,
      corner: 10.0,
      stitch: false,
      minHeight: 50.0,
      onToggleSound: !checked,
      padding: const EdgeInsets.symmetric(horizontal: Space.m),
      child: Row(
        children: [
          if (icon != null) ...[
            WesternIcon(
              icon: icon!,
              size: 20,
              tint: checked ? kLeather : kMute,
            ),
            const SizedBox(width: Space.m),
          ],
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    text,
                    style: const TextStyle(
                      color: kInk,
                      fontFamily: 'RokkittBody',
                      fontSize: TypeScale.body,
                      height: 19.0 / 14.0,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (detail != null)
                    Text(
                      detail!,
                      style: const TextStyle(
                        color: kMute,
                        fontFamily: 'RokkittBody',
                        fontSize: TypeScale.label,
                        height: 16.0 / 12.0,
                      ),
                    ),
                ],
              ),
            ),
          ),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: checked ? 1.0 : 0.0),
            duration: const Duration(milliseconds: 190),
            curve: Curves.easeOutBack,
            builder: (context, slide, _) {
              return SizedBox(
                width: 52,
                height: 28,
                child: CustomPaint(
                  painter: _ToggleSwitchPainter(checked: checked, slide: slide),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ToggleSwitchPainter extends CustomPainter {
  const _ToggleSwitchPainter({required this.checked, required this.slide});
  final bool checked;
  final double slide;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    final track = RRect.fromRectAndRadius(Offset.zero & size, r);
    canvas.drawRRect(
      track,
      Paint()
        ..color = checked ? const Color(0xFF3B2A1E) : const Color(0xFF8E7C62),
    );
    canvas.drawRRect(
      track,
      Paint()
        ..color = const Color(0x80000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    final cx = 14.0 + slide.clamp(0.0, 1.0) * 24.0;
    final cy = size.height / 2;
    const kr = 11.0;
    canvas.drawCircle(
      Offset(cx, cy + 1.2),
      kr + 1.0,
      Paint()..color = const Color(0x59000000),
    );
    canvas.drawCircle(Offset(cx, cy), kr, Paint()..color = kBrassLo);
    canvas.drawCircle(
      Offset(cx, cy),
      kr - 1.4,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kBrassHi, kGold],
        ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: kr)),
    );
    canvas.drawCircle(Offset(cx, cy), 2.2, Paint()..color = kBrassLo);
  }

  @override
  bool shouldRepaint(covariant _ToggleSwitchPainter old) =>
      old.checked != checked || old.slide != slide;
}

class WoodSlider extends StatelessWidget {
  const WoodSlider({
    super.key,
    required this.value,
    required this.onChange,
    required this.label,
    this.enabled = true,
    this.ticks = true,
  });

  final double value;
  final ValueChanged<double> onChange;
  final String label;
  final bool enabled;
  final bool ticks;

  @override
  Widget build(BuildContext context) {
    const knob = 15.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        void updateAt(double localX) {
          if (!enabled || w <= 2 * knob) return;
          final v = ((localX - knob) / (w - 2 * knob)).clamp(0.0, 1.0);
          onChange(v);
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
                  painter: _WoodSliderPainter(
                    value: value.clamp(0.0, 1.0),
                    ticks: ticks,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WoodSliderPainter extends CustomPainter {
  const _WoodSliderPainter({required this.value, required this.ticks});
  final double value;
  final bool ticks;

  @override
  void paint(Canvas canvas, Size size) {
    const k = 15.0;
    const trackH = 12.0;
    final cy = size.height / 2;
    final left = k;
    final right = math.max(k + 1.0, size.width - k);
    final x = left + (right - left) * value;
    final r = const Radius.circular(trackH / 2);

    final grooveRect = Rect.fromLTWH(
      k - 6.0,
      cy - trackH / 2,
      right - left + 12.0,
      trackH,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(grooveRect, r),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1B120B), Color(0xFF3B2A1E)],
        ).createShader(grooveRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(grooveRect, r),
      Paint()
        ..color = const Color(0x80000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    if (x > left) {
      const bh = trackH - 3.0;
      final bw = x - left + 4.0;
      final barRect = Rect.fromLTWH(k - 4.0, cy - bh / 2, bw, bh);
      final barRRect = RRect.fromRectAndRadius(
        barRect,
        const Radius.circular(bh / 2),
      );
      canvas.drawRRect(
        barRRect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [kLeatherHi, kLeather, Color(0xFF4A2D18)],
          ).createShader(barRect),
      );
      drawDashedRRect(
        canvas,
        barRRect,
        Paint()
          ..color = const Color(0x55F2E7D0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
        3.0,
        2.5,
      );
    }

    if (ticks) {
      final tickPaint = Paint()
        ..color = const Color(0x66F2E7D0)
        ..strokeWidth = 1.0;
      for (var i = 0; i <= 4; i++) {
        final tx = left + (right - left) * i / 4.0;
        canvas.drawLine(
          Offset(tx, cy + trackH / 2 + 2.0),
          Offset(tx, cy + trackH / 2 + 5.0),
          tickPaint,
        );
      }
    }

    final center = Offset(x, cy);
    canvas.drawCircle(
      Offset(x, cy + 2.0),
      k + 1.5,
      Paint()..color = const Color(0x61000000),
    );
    canvas.drawCircle(center, k, Paint()..color = kBrassLo);
    canvas.drawCircle(
      center,
      k - 2.0,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kBrassHi, kGold],
        ).createShader(Rect.fromCircle(center: center, radius: k)),
    );
    canvas.drawCircle(
      center,
      k - 5.5,
      Paint()
        ..color = kBrassLo.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    canvas.drawCircle(center, 3.0, Paint()..color = kBrassLo);
    canvas.drawCircle(
      Offset(x - 0.6, cy - 0.8),
      1.4,
      Paint()..color = kBrassHi,
    );
  }

  @override
  bool shouldRepaint(covariant _WoodSliderPainter old) =>
      old.value != value || old.ticks != ticks;
}

class WesternScrim extends StatelessWidget {
  const WesternScrim({
    super.key,
    required this.child,
    this.onDismiss,
    this.opacity = 1.0,
  });

  final Widget child;
  final VoidCallback? onDismiss;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    // Trong `PanelHost` có tiến độ vào/ra: nền tối dần, tấm bảng trượt lên và
    // hiện ra cùng nhịp (ease-out khi vào, ease-in khi ra). Ngoài đó: như cũ.
    final phase = PanelPhase.maybeOf(context);
    Widget content = child;
    if (phase != null) {
      content = RepaintBoundary(
        child: AnimatedBuilder(
          animation: phase,
          child: child,
          builder: (context, child) {
            final t = phase.value;
            final fade = Curves.easeOut.transform((t / 0.7).clamp(0.0, 1.0));
            return Opacity(
              opacity: fade,
              child: Transform.translate(
                offset: Offset(0, (1.0 - t) * 64.0),
                child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
              ),
            );
          },
        ),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onDismiss,
      child: CustomPaint(
        painter: _ScrimPainter(opacity, phase),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Space.s),
            child: Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScrimPainter extends CustomPainter {
  _ScrimPainter(this.opacity, this.phase) : super(repaint: phase);
  final double opacity;
  final Animation<double>? phase;

  @override
  void paint(Canvas canvas, Size size) {
    final o = opacity * (phase?.value ?? 1.0);
    if (o <= 0) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0x9022170F).withValues(alpha: 0.56 * o),
            const Color(0xDC120D09).withValues(alpha: 0.86 * o),
          ],
          radius: 0.85,
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _ScrimPainter old) =>
      old.opacity != opacity || old.phase != phase;
}

/// Tấm ván gỗ có vân, đinh ở bốn góc: nền chung cho bảng và bảng điều khiển.
class WorkshopSurface extends StatelessWidget {
  const WorkshopSurface({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: const _BoardNailsPainter(),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kRopeDark),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xF2352A21), Color(0xFA211912)],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x660F0905),
            blurRadius: 22,
            offset: Offset(0, 7),
          ),
        ],
      ),
      // Vân gỗ nằm DƯỚI nội dung để không kẻ ngang lên tờ giấy bên trong.
      child: CustomPaint(
        painter: const _BoardGrainPainter(),
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class _BoardGrainPainter extends CustomPainter {
  const _BoardGrainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 60 || size.height < 40) return;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(16),
    );
    canvas.save();
    canvas.clipRRect(rrect);
    drawWoodGrain(
      canvas,
      Offset.zero & size,
      seed: (size.width + size.height).toInt(),
      alpha: 0.10,
      gap: 9.0,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BoardGrainPainter old) => false;
}

class _BoardNailsPainter extends CustomPainter {
  const _BoardNailsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 60 || size.height < 40) return;
    for (final o in [
      const Offset(8, 8),
      Offset(size.width - 8, 8),
      Offset(8, size.height - 8),
      Offset(size.width - 8, size.height - 8),
    ]) {
      drawNail(canvas, o, 2.6);
    }
  }

  @override
  bool shouldRepaint(covariant _BoardNailsPainter old) => false;
}

/// Tờ giấy cũ ố vàng, có nếp gấp mờ; giữ nền kem để chữ vẫn rõ.
class WorkshopPaper extends StatelessWidget {
  const WorkshopPaper({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.pinned = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Ghim hai đinh đỏ ở hai mép trên như tờ thông báo trên bảng gỗ.
  final bool pinned;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: const _SheetPaperPainter(),
    foregroundPainter: pinned ? const _PaperPinsPainter() : null,
    child: Padding(padding: padding, child: child),
  );
}

class _SheetPaperPainter extends CustomPainter {
  const _SheetPaperPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(11),
    );
    canvas.drawRRect(rrect, Paint()..color = kCream);
    canvas.save();
    canvas.clipRRect(rrect);
    drawPaperFolds(canvas, size, seed: 9, a: 0.55, horizontal: false);
    drawBurnMarks(canvas, size, seed: 9, a: 0.35);
    canvas.restore();
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = kBurn.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _SheetPaperPainter old) => false;
}

class _PaperPinsPainter extends CustomPainter {
  const _PaperPinsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 80) return;
    drawPushPin(canvas, const Offset(14, 11), 5.0);
    drawPushPin(canvas, Offset(size.width - 14, 11), 5.0, color: kBrassLo);
  }

  @override
  bool shouldRepaint(covariant _PaperPinsPainter old) => false;
}

class WorkshopTabs extends StatelessWidget {
  const WorkshopTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: kCard,
      borderRadius: BorderRadius.circular(9),
    ),
    child: Row(
      children: [
        for (final (index, label) in labels.indexed)
          Expanded(
            child: Semantics(
              button: true,
              selected: index == selected,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(index),
                child: Container(
                  alignment: Alignment.center,
                  constraints: const BoxConstraints(minHeight: kTouch),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 4,
                  ),
                  decoration: index == selected
                      ? BoxDecoration(
                          color: kWood,
                          borderRadius: BorderRadius.circular(8),
                        )
                      : null,
                  child: WesternLabel(
                    label,
                    color: index == selected ? kBrassHi : kInk,
                    size: 15,
                    bold: true,
                    align: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class SheetHeader extends StatelessWidget {
  const SheetHeader({
    super.key,
    required this.title,
    this.icon,
    this.eyebrow,
    this.onClose,
  });

  final String title;
  final WesternIconId? icon;
  final String? eyebrow;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 8, bottom: 6),
    child: Row(
      children: [
        if (icon != null) ...[
          WesternIcon(icon: icon!, size: 23, tint: kActionGold),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (eyebrow != null)
                WesternLabel(eyebrow!, size: 12, color: kCommandMute),
              WesternHeading(title, color: kCream, size: 22, maxLines: 2),
            ],
          ),
        ),
        if (onClose != null)
          SquareButton(
            icon: WesternIconId.close,
            label: 'Đóng',
            onClick: onClose!,
            tint: kCream,
          ),
      ],
    ),
  );
}

class WesternSheet extends StatelessWidget {
  const WesternSheet({
    super.key,
    required this.title,
    required this.onClose,
    required this.child,
    this.maxWidth = 670.0,
    this.scroll = true,
    this.icon,
    this.eyebrow,
    this.footer,
    this.pinned = false,
  });

  final String title;
  final VoidCallback onClose;
  final Widget child;
  final double maxWidth;
  final bool scroll;

  /// Tờ giấy bên trong được ghim đinh lên bảng gỗ.
  final bool pinned;
  final WesternIconId? icon;
  final String? eyebrow;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return WesternScrim(
      onDismiss: onClose,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: WorkshopSurface(
          padding: const EdgeInsets.fromLTRB(8, 5, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SheetHeader(
                title: title,
                icon: icon,
                eyebrow: eyebrow,
                onClose: onClose,
              ),
              Flexible(
                child: WorkshopPaper(
                  padding: EdgeInsets.zero,
                  pinned: pinned,
                  child: scroll
                      ? SingleChildScrollView(
                          padding: const EdgeInsets.all(12),
                          child: child,
                        )
                      : Padding(
                          padding: const EdgeInsets.all(10),
                          child: child,
                        ),
                ),
              ),
              if (footer != null)
                Padding(padding: const EdgeInsets.only(top: 8), child: footer!),
            ],
          ),
        ),
      ),
    );
  }
}
