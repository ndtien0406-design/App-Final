// Lớp hướng dẫn trên màn xây cầu: bàn tay ngón chỉ có hoạt ảnh chỉ vào chỗ cần
// kéo/chạm, điện tín giọng miền Tây từng bước, nút "Bỏ qua", và thẻ lời dẫn mở
// màn. Phần vẽ không nhận chạm nên không cản việc xây cầu của người chơi.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import '../theme/western_hud_widgets.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';
import '../view_models/tutorial_controller.dart';
import 'build_overlay.dart' show BuildProjector;

// ======================================================================
// Vùng HUD có thể được chỉ vào
// ======================================================================

/// Sổ đăng ký các vùng HUD (nút Chạy thử, ô vật liệu, công cụ...) để lớp
/// hướng dẫn biết chỗ cần chỉ.
class TutorialSpots {
  final Map<String, GlobalKey> _keys = {};

  void register(String id, GlobalKey key) => _keys[id] = key;

  void unregister(String id, GlobalKey key) {
    if (identical(_keys[id], key)) _keys.remove(id);
  }

  /// Hình chữ nhật của vùng [id] theo toạ độ của [ancestor], hoặc null.
  Rect? rectOf(String id, RenderObject? ancestor) {
    final context = _keys[id]?.currentContext;
    final box = context?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    if (ancestor is! RenderBox || !ancestor.attached) return null;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: ancestor);
    return topLeft & box.size;
  }
}

class TutorialSpotScope extends InheritedWidget {
  const TutorialSpotScope({
    super.key,
    required this.spots,
    required super.child,
  });

  final TutorialSpots spots;

  static TutorialSpots? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TutorialSpotScope>()?.spots;

  @override
  bool updateShouldNotify(TutorialSpotScope old) => old.spots != spots;
}

/// Đánh dấu một phần HUD là "vùng hướng dẫn" có tên [id].
class TutorialSpot extends StatefulWidget {
  const TutorialSpot({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  @override
  State<TutorialSpot> createState() => _TutorialSpotState();
}

class _TutorialSpotState extends State<TutorialSpot> {
  final GlobalKey _key = GlobalKey();
  TutorialSpots? _spots;
  String? _id;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _register();
  }

  @override
  void didUpdateWidget(covariant TutorialSpot old) {
    super.didUpdateWidget(old);
    _register();
  }

  void _register() {
    final spots = TutorialSpotScope.maybeOf(context);
    if (_spots != spots || _id != widget.id) {
      _spots?.unregister(_id ?? '', _key);
      _spots = spots;
      _id = widget.id;
    }
    spots?.register(widget.id, _key);
  }

  @override
  void dispose() {
    _spots?.unregister(_id ?? '', _key);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: _key, child: widget.child);
}

// ======================================================================
// Bàn tay + vòng sáng trên cảnh
// ======================================================================

class TutorialOverlay extends StatefulWidget {
  const TutorialOverlay({super.key, required this.game, required this.spots});
  final GameViewModel game;
  final TutorialSpots spots;

  @override
  State<TutorialOverlay> createState() => _TutorialOverlayState();
}

class _TutorialOverlayState extends State<TutorialOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();

  BuildProjector? _proj;

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  BuildProjector _projector(Size size) {
    final cached = _proj;
    final game = widget.game;
    if (cached != null &&
        cached.size == size &&
        identical(cached.level, game.base)) {
      return cached;
    }
    return _proj = BuildProjector(
      level: game.base,
      size: size,
      camera: game.pointer.camera,
    );
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            return CustomPaint(
              size: Size.infinite,
              painter: TutorialPainter(
                anim: _t,
                controller: game.tutorial,
                game: game,
                projector: () => _projector(size),
                spotRect: (id) =>
                    widget.spots.rectOf(id, context.findRenderObject()),
              ),
            );
          },
        ),
      ),
    );
  }
}

class TutorialPainter extends CustomPainter {
  TutorialPainter({
    required this.anim,
    required this.controller,
    required this.game,
    required this.projector,
    required this.spotRect,
  }) : super(repaint: Listenable.merge([anim, controller, game, game.pointer]));

  final Animation<double> anim;
  final TutorialController controller;
  final GameViewModel game;
  final BuildProjector Function() projector;
  final Rect? Function(String) spotRect;

  static const Color _glow = kActionGold;

  Offset? _joint(String? id) {
    if (id == null) return null;
    final a = game.point(id);
    if (a == null) return null;
    return projector().toScreen(a.x, a.y);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || !controller.active) return;
    final f = controller.focus;
    if (f == null) return;
    final t = anim.value;
    switch (f.action) {
      case TutorialAction.drag:
        final a = _joint(f.fromId);
        final b = _joint(f.toId);
        if (a == null || b == null) return;
        _paintDrag(canvas, a, b, t);
      case TutorialAction.hold:
        final a = _joint(f.fromId);
        if (a == null) return;
        _paintHold(canvas, a, t);
      case TutorialAction.tap:
        final r = spotRect(f.spot!);
        if (r == null || r.isEmpty) return;
        _paintSpot(canvas, size, r, t);
    }
  }

  // ---- Kéo: neo -> điểm đến ----
  void _paintDrag(Canvas canvas, Offset a, Offset b, double t) {
    final dir = b - a;
    final len = dir.distance;
    if (len < 1) return;
    final unit = dir / len;

    _dashed(canvas, a, b, kBrassHi.withValues(alpha: 0.85), 3.0);
    // Mũi tên ở đích.
    final head = b - unit * 4;
    final n = Offset(-unit.dy, unit.dx);
    final arrow = Path()
      ..moveTo(b.dx, b.dy)
      ..lineTo((head - unit * 12 + n * 8).dx, (head - unit * 12 + n * 8).dy)
      ..lineTo((head - unit * 12 - n * 8).dx, (head - unit * 12 - n * 8).dy)
      ..close();
    canvas.drawPath(arrow, Paint()..color = kBrassHi.withValues(alpha: 0.95));
    canvas.drawPath(
      arrow,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = kInk.withValues(alpha: 0.6),
    );

    // Nhịp: 0-.18 chạm xuống, .18-.72 kéo, .72-.92 thả ở đích, còn lại mờ.
    final pulse = 0.5 + 0.5 * math.sin(t * math.pi * 2 * 2);
    _ring(canvas, a, 18 + 4 * pulse, strong: true);
    _ring(canvas, b, 15, strong: false);

    double move;
    double press;
    double fade = 1.0;
    if (t < 0.18) {
      move = 0.0;
      press = Curves.easeOut.transform(t / 0.18);
    } else if (t < 0.72) {
      move = Curves.easeInOut.transform((t - 0.18) / 0.54);
      press = 1.0;
    } else if (t < 0.92) {
      move = 1.0;
      press = 1.0 - (t - 0.72) / 0.2;
      final r = (t - 0.72) / 0.2;
      canvas.drawCircle(
        b,
        14 + 26 * r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 * (1 - r) + 0.4
          ..color = _glow.withValues(alpha: 0.85 * (1 - r)),
      );
    } else {
      move = 1.0;
      press = 0.0;
      fade = 1.0 - (t - 0.92) / 0.08;
    }
    final tip = Offset.lerp(a, b, move)!;
    // Vệt sáng theo ngón tay.
    if (move > 0 && move < 1) {
      canvas.drawLine(
        a,
        tip,
        Paint()
          ..color = _glow.withValues(alpha: 0.55)
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      );
    }
    _hand(canvas, tip, press: press, opacity: fade);
  }

  // ---- Giữ rồi kéo nhẹ ----
  void _paintHold(Canvas canvas, Offset a, double t) {
    final pulse = 0.5 + 0.5 * math.sin(t * math.pi * 2 * 2);
    _ring(canvas, a, 18 + 3 * pulse, strong: true);
    double press;
    var tip = a;
    if (t < 0.5) {
      press = Curves.easeOut.transform((t / 0.12).clamp(0.0, 1.0));
      // Vòng cung đếm giờ giữ.
      final sweep = (t / 0.5) * math.pi * 2;
      canvas.drawArc(
        Rect.fromCircle(center: a, radius: 26),
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round
          ..color = kBrassHi,
      );
    } else if (t < 0.85) {
      press = 1.0;
      final m = Curves.easeInOut.transform((t - 0.5) / 0.35);
      tip = a + Offset(0, 34 * m);
      _dashed(canvas, a, tip, kBrassHi.withValues(alpha: 0.85), 3.0);
    } else {
      press = 1.0 - (t - 0.85) / 0.15;
      tip = a + const Offset(0, 34);
    }
    _hand(canvas, tip, press: press, opacity: 1.0);
  }

  // ---- Chạm vào một chỗ trên HUD ----
  void _paintSpot(Canvas canvas, Size size, Rect r, double t) {
    final pulse = 0.5 + 0.5 * math.sin(t * math.pi * 2 * 2);
    final box = RRect.fromRectAndRadius(
      r.inflate(5 + 2.5 * pulse),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      box,
      Paint()..color = _glow.withValues(alpha: 0.12 + 0.1 * pulse),
    );
    canvas.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..color = _glow.withValues(alpha: 0.95),
    );
    // Bàn tay chấm từ phía có chỗ trống: nút ở nửa dưới -> tay từ trên xuống.
    final fromAbove = r.center.dy > size.height * 0.5;
    final bounce = 6 * (0.5 + 0.5 * math.sin(t * math.pi * 2 * 2));
    final tip = fromAbove
        ? Offset(r.center.dx, r.top - 2 - bounce * 0.6)
        : Offset(r.center.dx, r.bottom + 2 + bounce * 0.6);
    _hand(
      canvas,
      tip,
      press: 0.0,
      opacity: 1.0,
      angle: fromAbove ? math.pi : 0.0,
    );
  }

  // ---- Vẽ ----
  void _ring(Canvas canvas, Offset c, double r, {required bool strong}) {
    canvas.drawCircle(
      c,
      r,
      Paint()..color = _glow.withValues(alpha: strong ? 0.22 : 0.12),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strong ? 3.0 : 2.0
        ..color = _glow.withValues(alpha: strong ? 0.95 : 0.7),
    );
  }

  void _dashed(Canvas canvas, Offset a, Offset b, Color color, double width) {
    final d = b - a;
    final len = d.distance;
    if (len < 1) return;
    final dir = d / len;
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    var s = 0.0;
    while (s < len) {
      final e = math.min(len, s + 9);
      canvas.drawLine(a + dir * s, a + dir * e, paint);
      s += 16;
    }
  }

  /// Bàn tay ngón trỏ: đầu ngón tay đúng ở [tip]; [angle] = π thì chỉ xuống.
  void _hand(
    Canvas canvas,
    Offset tip, {
    required double press,
    required double opacity,
    double angle = 0.0,
  }) {
    if (opacity <= 0) return;
    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    canvas.rotate(angle + 0.28);
    final s = 1.0 - 0.1 * press;
    canvas.scale(s, s);

    final finger = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-5.5, 0, 11, 30),
      const Radius.circular(5.5),
    );
    final palm = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-15, 22, 30, 32),
      const Radius.circular(11),
    );
    final thumb = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-21, 30, 12, 20),
      const Radius.circular(6),
    );
    final body = Path()
      ..addRRect(palm)
      ..addRRect(finger)
      ..addRRect(thumb);
    canvas.drawPath(
      body.shift(const Offset(2.5, 3.5)),
      Paint()..color = Color.fromRGBO(0, 0, 0, 0.32 * opacity),
    );
    final fill = Paint()
      ..color = const Color(0xFFF7E9CC).withValues(alpha: opacity);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeJoin = StrokeJoin.round
      ..color = kInk.withValues(alpha: opacity);
    for (final part in [thumb, palm, finger]) {
      canvas.drawRRect(part, fill);
    }
    // Khe giữa các ngón khép.
    final crease = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..color = kBurn.withValues(alpha: 0.7 * opacity);
    canvas.drawLine(const Offset(-5, 36), const Offset(5, 36), crease);
    canvas.drawLine(const Offset(-5, 43), const Offset(5, 43), crease);
    canvas.drawPath(
      Path.combine(
        PathOperation.union,
        Path()..addRRect(palm),
        Path()..addRRect(finger),
      ),
      line,
    );
    canvas.drawRRect(thumb, line);
    // Ống tay áo.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-16, 52, 32, 8),
        const Radius.circular(3),
      ),
      Paint()..color = kLeather.withValues(alpha: opacity),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant TutorialPainter old) =>
      old.controller != controller || old.game != game;
}

// ======================================================================
// Điện tín hướng dẫn
// ======================================================================

/// Vẽ [child] nhưng KHÔNG nhận chạm (để ngón tay xuyên xuống vùng xây cầu bên
/// dưới); chỉ [actions] đặt ở góc phải là nhận chạm.
class PassThroughCard extends StatelessWidget {
  const PassThroughCard({super.key, required this.child, this.actions});
  final Widget child;
  final Widget? actions;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      IgnorePointer(child: child),
      if (actions != null)
        Positioned(right: 8, top: 0, bottom: 0, child: actions!),
    ],
  );
}

class TutorialTelegram extends StatelessWidget {
  const TutorialTelegram({super.key, required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    final c = game.tutorial;
    final step = c.step;
    if (step == null) return const SizedBox.shrink();
    final done = c.celebrating;
    final showLater = step.optional && !done;
    return ConstrainedBox(
      key: const ValueKey<String>('tutorial-telegram'),
      constraints: const BoxConstraints(maxWidth: 560),
      child: PassThroughCard(
        actions: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showLater)
              _TextAction(label: 'Để sau', color: kMute, onTap: c.skipStep),
            _TextAction(label: 'Bỏ qua', color: kDanger, onTap: c.skip),
          ],
        ),
        child: TelegramPaper(
          tag: 'THỢ CẢ ${c.index + 1}/${c.count}',
          maxWidth: 560,
          child: Row(
            children: [
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: done
                      ? Row(
                          key: const ValueKey<String>('praise'),
                          children: [
                            const WesternIcon(
                              icon: WesternIconId.checkCircle,
                              label: 'Làm đúng rồi',
                              size: 20,
                              tint: kGo,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: _OneLine(
                                text: c.praise,
                                style: const TextStyle(
                                  color: kGo,
                                  fontFamily: 'RokkittSlab',
                                  fontSize: 15,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        )
                      : _OneLine(
                          key: ValueKey<String>(step.id),
                          text: step.text,
                          style: const TextStyle(
                            color: kInk,
                            fontFamily: 'RokkittBody',
                            fontSize: 13.5,
                            height: 1.3,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
              SizedBox(width: showLater ? 150 : 80, height: kTouch - 14),
            ],
          ),
        ),
      ),
    );
  }
}

/// Đúng một dòng: chữ dài quá thì tự thu nhỏ cho vừa chứ không xuống dòng.
class _OneLine extends StatelessWidget {
  const _OneLine({super.key, required this.text, required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => FittedBox(
    key: const ValueKey<String>('tutorial-line'),
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Text(text, maxLines: 1, softWrap: false, style: style),
  );
}

class _TextAction extends StatelessWidget {
  const _TextAction({
    required this.label,
    required this.color,
    required this.onTap,
  });
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 56, minHeight: kTouch),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                color: color,
                fontFamily: 'RokkittBody',
                fontSize: 13,
                fontWeight: FontWeight.w800,
                decoration: TextDecoration.underline,
                decorationColor: color,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

// ======================================================================
// Thẻ lời dẫn mở màn
// ======================================================================

/// Điện tín mở màn: tên màn + lời dẫn `Level.story`. Không chặn chạm: bất kỳ
/// cú chạm nào (hoặc sau vài giây) là thẻ tự ẩn.
class LevelStoryCard extends StatefulWidget {
  const LevelStoryCard({
    super.key,
    required this.level,
    required this.onDone,
    this.autoHide = const Duration(seconds: 10),
  });

  final Level level;
  final VoidCallback onDone;
  final Duration autoHide;

  @override
  State<LevelStoryCard> createState() => _LevelStoryCardState();
}

class _LevelStoryCardState extends State<LevelStoryCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  )..forward();
  Timer? _timer;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.autoHide, _dismiss);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _in.dispose();
    super.dispose();
  }

  void _dismiss() {
    if (_leaving) return;
    _leaving = true;
    _timer?.cancel();
    if (!mounted) return;
    _in.reverse().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  Widget build(BuildContext context) {
    final level = widget.level;
    final story = level.story ?? '';
    return Listener(
      key: const ValueKey<String>('level-story'),
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _dismiss(),
      child: SizedBox.expand(
        child: Align(
          alignment: const Alignment(0, -0.55),
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _in,
              builder: (context, child) {
                final v = Curves.fastOutSlowIn.transform(_in.value);
                return Opacity(
                  opacity: v,
                  child: Transform.translate(
                    offset: Offset(0, (1 - v) * -14),
                    child: Transform.rotate(angle: -0.012 * v, child: child),
                  ),
                );
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: ParchmentBox(
                  rivets: true,
                  step: 6.0,
                  tear: 1.2,
                  seed: 7,
                  padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Horseshoe(size: 16, color: kBrassLo),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Eyebrow(
                              'Điện tín khẩn · ${level.tag}',
                              color: kStampRed,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      WesternHeading(
                        level.title,
                        color: kInk,
                        size: 22,
                        maxLines: 1,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        story,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kInk,
                          fontFamily: 'RokkittBody',
                          fontSize: 13.5,
                          height: 19 / 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Align(
                        alignment: Alignment.centerRight,
                        child: WesternLabel(
                          'Chạm vào đâu đó để bắt tay vô làm',
                          color: kMute,
                          size: 11,
                          bold: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
