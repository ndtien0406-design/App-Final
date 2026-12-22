// Hiệu ứng "tờ giấy cuộn": thẻ mở ra như cuộn giấy khi vào, cuộn lại hai đầu
// vào giữa khi ra. Tiến độ lấy từ [PanelPhase] (do PanelHost cung cấp); không
// có PanelPhase thì hiện nguyên (không hiệu ứng).
import 'package:flutter/widgets.dart';
import '../theme/motion.dart';

class PaperRoll extends StatelessWidget {
  const PaperRoll({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final phase = PanelPhase.maybeOf(context);
    if (phase == null) return child;
    return AnimatedBuilder(
      animation: phase,
      child: child,
      builder: (context, child) {
        final t = phase.value;
        if (t >= 0.999) return child!;
        // Mở: 0 -> 0.85 của tiến độ; hai trục cuộn nằm ở mép trên/dưới.
        final h =
            (0.04 +
                    0.96 *
                        Curves.easeInOut.transform((t / 0.9).clamp(0.0, 1.0)))
                .clamp(0.04, 1.0);
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            ClipRect(
              child: Align(
                alignment: Alignment.center,
                heightFactor: h,
                child: child,
              ),
            ),
            const Positioned(
              left: -4,
              right: -4,
              top: -5,
              height: 11,
              child: _RollBar(),
            ),
            const Positioned(
              left: -4,
              right: -4,
              bottom: -5,
              height: 11,
              child: _RollBar(),
            ),
          ],
        );
      },
    );
  }
}

/// Trục giấy cuộn: hình trụ be bé màu giấy cũ.
class _RollBar extends StatelessWidget {
  const _RollBar();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(5.5)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF1DFB5), Color(0xFFC9A96A), Color(0xFF7B5C33)],
          stops: [0.0, 0.5, 1.0],
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
    );
  }
}

/// Giữ thẻ trong cây khi đang cuộn lại; cung cấp [PanelPhase] cho [PaperRoll]
/// và `WesternScrim`. Vào: [Motion.panel] ease-out; ra: [Motion.panelOut]
/// ease-in-out đối xứng (nhìn thấy rõ cuộn lại, không biến mất đột ngột).
class PaperHost extends StatefulWidget {
  const PaperHost({super.key, required this.show, required this.child});
  final bool show;
  final Widget child;

  @override
  State<PaperHost> createState() => _PaperHostState();
}

class _PaperHostState extends State<PaperHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this)
    ..addStatusListener(_onStatus);
  late final CurvedAnimation _phase = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInOutCubic,
  );
  Widget? _child;

  @override
  void initState() {
    super.initState();
    if (widget.show) {
      _child = widget.child;
      _c.value = 1.0; // đã có sẵn lúc dựng: hiện ngay
    }
  }

  @override
  void didUpdateWidget(covariant PaperHost old) {
    super.didUpdateWidget(old);
    if (widget.show) {
      _child = widget.child;
      if (!old.show || _c.status == AnimationStatus.reverse) {
        _c.duration = Motion.scaled(Motion.panel);
        _c.forward();
      }
    } else if (old.show) {
      _c.reverseDuration = Motion.scaled(Motion.panelOut);
      _c.reverse();
    }
  }

  void _onStatus(AnimationStatus s) {
    if (s == AnimationStatus.dismissed && !widget.show && mounted) {
      setState(() => _child = null);
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = _child;
    if (child == null) return const SizedBox.shrink();
    return AbsorbPointer(
      absorbing: !widget.show,
      child: PanelPhase(animation: _phase, child: child),
    );
  }
}
