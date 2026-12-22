// Cửa saloon chuyển vào màn chơi + tấm "TRUY NÃ · NHIỆM VỤ" (tách khỏi
// app_shell.dart để các phiên làm việc song song không va chạm).
//
// Nhịp (thời lượng lấy từ [Motion], nhân hệ số [Motion.slowdown]):
//   1. Hai cánh cửa đẩy vào, khép lại có quán tính và nảy nhẹ  (doorsClose)
//   2. Tải màn ngay sau khung hình đã vẽ cửa đóng (không làm giật cửa)
//   3. Tấm truy nã hiện rõ (~350 ms) rồi giữ (posterHold; màn đã chơi giữ ngắn)
//   4. Cửa mở ra lộ màn chơi                                   (doorsOpen)
// Chạm bất kỳ sau [kPosterMinRead] kể từ lúc tấm truy nã hiện thì mở cửa ngay.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import '../theme/motion.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';
import 'menu_screens.dart';

/// Thời gian tối thiểu tấm truy nã phải hiện trước khi chạm để bỏ qua có hiệu lực.
const Duration kPosterMinRead = Duration(milliseconds: 600);

/// Thời gian tấm truy nã mờ hiện / phóng nhẹ khi cửa đã khép.
const Duration kPosterFadeIn = Duration(milliseconds: 350);

/// Thời gian giữ cửa đóng với màn đã chơi rồi (ngắn hơn [Motion.posterHold]).
const Duration kPosterHoldReplay = Duration(milliseconds: 900);

class LevelWipe extends StatefulWidget {
  const LevelWipe({super.key, required this.game, required this.entry});
  final GameViewModel game;
  final LevelEntry entry;

  /// Cho các lớp bên dưới (thẻ giới thiệu màn) biết lúc nào cửa đã hé mở đủ
  /// để bắt đầu hoạt cảnh vào. `true` khi không có cửa nào đang chạy.
  static final ValueNotifier<bool> revealed = ValueNotifier<bool>(true);

  /// Thời gian giữ tấm truy nã (sau khi đã hiện) của màn này.
  static Duration holdFor(GameViewModel game, Level level) {
    final firstVisit =
        !level.isCustom && !game.store.progress(level.id).isCompleted;
    return firstVisit ? Motion.posterHold : kPosterHoldReplay;
  }

  @override
  State<LevelWipe> createState() => LevelWipeState();
}

class LevelWipeState extends State<LevelWipe> with TickerProviderStateMixin {
  /// 0 = cửa mở hẳn, 1 = cửa khép hẳn (thô, chưa qua đường cong).
  late final AnimationController _door = AnimationController(vsync: this);

  /// Tấm truy nã hiện + con dấu rơi (0..1 trên [kPosterFadeIn] + 650 ms).
  late final AnimationController _poster = AnimationController(vsync: this);

  /// Đếm thời gian giữ cửa đóng (có thể dừng sớm khi người chơi chạm).
  late final AnimationController _hold = AnimationController(vsync: this);

  /// Đồng hồ chạy nền cho bụi, lay giấy, nháy sáng (không lặp).
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 90),
  )..forward();

  bool _closing = true;
  bool _holding = false;
  bool _opening = false;
  bool _impactDone = false;
  late final Duration _holdDuration;
  late final bool _firstVisit;
  late final int _stars;

  /// Mili giây (đã nhân hệ số chậm) từ lúc tấm truy nã bắt đầu hiện.
  Duration _sincePoster = Duration.zero;

  @override
  void initState() {
    super.initState();
    final game = widget.game;
    final level = widget.entry.level;
    final record = game.store.progress(level.id);
    _firstVisit = !level.isCustom && !record.isCompleted;
    _stars = record.starsEarned;
    _holdDuration = LevelWipe.holdFor(game, level);
    _door.addListener(_onDoor);
    _run();
  }

  void _onDoor() {
    final v = _door.value;
    // Cửa đã hé quá nửa lúc đang mở: cho thẻ giới thiệu bắt đầu vào.
    if (_opening && v < 0.55 && !LevelWipe.revealed.value) {
      LevelWipe.revealed.value = true;
      // Cửa đã hé: cho camera lia mở đầu màn bắt đầu.
      widget.game.releaseCameraIntro();
    }
    if (!_impactDone && !_opening && v >= 0.8) {
      _impactDone = true;
      widget.game.sfx.woodKnock();
    }
  }

  Future<void> _run() async {
    // 1. Đóng cửa.
    await _door.animateTo(
      1.0,
      duration: Motion.scaled(Motion.doorsClose),
      curve: Curves.linear,
    );
    if (!mounted) return;
    _closing = false;

    // 2. Cửa đã đóng: chờ một khung hình vẽ xong rồi mới nạp màn (nặng).
    await SchedulerBinding.instance.endOfFrame;
    if (!mounted) return;
    LevelWipe.revealed.value = false;
    widget.game.openLevel(widget.entry);
    await SchedulerBinding.instance.endOfFrame;
    if (!mounted) return;

    // 3. Tấm truy nã hiện rồi giữ.
    _holding = true;
    unawaited(
      _poster.animateTo(
        1.0,
        duration: Motion.scaled(const Duration(milliseconds: 1000)),
        curve: Curves.linear,
      ),
    );
    _hold.duration = Motion.scaled(kPosterFadeIn + _holdDuration);
    await _hold.forward(from: 0);
    if (!mounted) return;
    _holding = false;

    // 4. Mở cửa.
    setState(() => _opening = true);
    await _door.animateBack(
      0.0,
      duration: Motion.scaled(Motion.doorsOpen),
      curve: Curves.linear,
    );
    if (!mounted) return;
    LevelWipe.revealed.value = true;
    widget.game.endLevelEntry(widget.entry);
  }

  /// Người chơi đã đọc xong: mở cửa ngay (chỉ sau [kPosterMinRead]).
  void _skip() {
    if (!_holding) return;
    final elapsed =
        _hold.value * (_hold.duration ?? Duration.zero).inMicroseconds;
    final min = Motion.scaled(kPosterMinRead + kPosterFadeIn).inMicroseconds;
    if (elapsed < min) return;
    _hold.stop(canceled: false);
  }

  @override
  void dispose() {
    // Bảo đảm thẻ giới thiệu không kẹt ở trạng thái chờ.
    LevelWipe.revealed.value = true;
    _door.removeListener(_onDoor);
    _door.dispose();
    _poster.dispose();
    _hold.dispose();
    _clock.dispose();
    super.dispose();
  }

  /// Vị trí cánh cửa (0 mở, 1 khép) sau đường cong quán tính.
  double _doorPos() {
    final c = _door.value;
    if (_opening || !_closing) {
      // Mở: đẩy chậm lúc đầu rồi lướt ra, êm ở cuối.
      return _opening ? Curves.easeInOutCubic.transform(c) : 1.0;
    }
    if (c < 0.8) {
      return Curves.easeInOutCubic.transform(c / 0.8);
    }
    // Hai cánh va vào nhau rồi nảy lại hai nhịp nhỏ.
    final r = (c - 0.8) / 0.2;
    return 1.0 - 0.05 * math.sin(r * math.pi * 2).abs() * (1.0 - r);
  }

  @override
  Widget build(BuildContext context) {
    final level = widget.entry.level;
    final poster = _PosterCard(
      level: level,
      stars: _stars,
      firstVisit: _firstVisit,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _skip,
      child: AbsorbPointer(
        child: AnimatedBuilder(
          animation: Listenable.merge([_door, _poster, _clock]),
          builder: (context, _) {
            final v = _doorPos();
            final t = _clock.value * 90.0;
            // _poster chạy 0..1 trên 1000 "ms ảo": 0-350 giấy hiện, 450-970 dấu đóng.
            final e = _poster.value * 1000.0;
            final fadeIn = Curves.easeOutCubic.transform(
              (e / kPosterFadeIn.inMilliseconds).clamp(0.0, 1.0),
            );
            // Tấm truy nã mờ đi khi cửa hé mở.
            final fadeOut = ((v - 0.78) / 0.22).clamp(0.0, 1.0);
            final posterAlpha = fadeIn * fadeOut;
            final stampT = ((e - 450.0) / 520.0).clamp(0.0, 1.0);
            final sway = math.sin(t * 1.9) * 0.012 + math.sin(t * 3.1) * 0.005;
            final settle = (1.0 - fadeIn) * -0.06;
            final minRead = Motion.scaled(kPosterMinRead + kPosterFadeIn);
            final holdMs =
                _hold.value * (_hold.duration ?? Duration.zero).inMicroseconds;
            final canSkip = _holding && holdMs >= minRead.inMicroseconds;
            _sincePoster = Duration(microseconds: holdMs.round());
            return LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final h = constraints.maxHeight;
                final halfW = math.max(1.0, w / 2.0);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: const Color(
                        0xFF120D09,
                      ).withValues(alpha: (v * 0.6).clamp(0.0, 1.0)),
                    ),
                    // Bóng cửa đổ xuống cảnh + ánh sáng lọt khe giữa hai cánh.
                    CustomPaint(
                      painter: _SeamPainter(v: v, t: t),
                      size: Size(w, h),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Transform.translate(
                            offset: Offset(-(1.0 - v) * halfW, 0),
                            child: const RepaintBoundary(
                              child: CustomPaint(
                                painter: SaloonDoorPainter(left: true),
                                child: SizedBox.expand(),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Transform.translate(
                            offset: Offset((1.0 - v) * halfW, 0),
                            child: const RepaintBoundary(
                              child: CustomPaint(
                                painter: SaloonDoorPainter(left: false),
                                child: SizedBox.expand(),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    // Bóng đổ dưới chân cửa, dưới xà ngang, và bụi rơi.
                    IgnorePointer(
                      child: CustomPaint(
                        painter: _DoorShadePainter(v: v, t: t),
                        size: Size(w, h),
                      ),
                    ),
                    if (posterAlpha > 0.003)
                      Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Opacity(
                            opacity: posterAlpha.clamp(0.0, 1.0),
                            child: Transform.translate(
                              offset: Offset(0, (1.0 - fadeIn) * 12.0),
                              child: Transform.scale(
                                scale: 0.94 + 0.06 * fadeIn,
                                child: Transform.rotate(
                                  angle: sway + settle,
                                  alignment: const Alignment(0, -0.9),
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      poster,
                                      Positioned(
                                        right: -26,
                                        top: -14,
                                        child: _NewStamp(
                                          t: stampT,
                                          label: _firstVisit
                                              ? 'NHIỆM VỤ MỚI'
                                              : 'LÀM LẠI',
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
                    if (canSkip && fadeOut > 0.9)
                      Align(
                        alignment: const Alignment(0, 0.9),
                        child: _TapHint(t: t),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  @visibleForTesting
  Duration get sincePoster => _sincePoster;
}

/// Tấm giấy truy nã: tên màn, mô tả, sao hiện có và tiền thưởng.
class _PosterCard extends StatelessWidget {
  const _PosterCard({
    required this.level,
    required this.stars,
    required this.firstVisit,
  });
  final Level level;
  final int stars;
  final bool firstVisit;

  @override
  Widget build(BuildContext context) {
    final world = worldOf(level)?.name;
    final tag = [levelTag(level), if (world != null) world].join(' · ');
    final brief = level.isCustom ? 'Đưa xe sang bờ kia.' : level.subtitle;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 320, maxWidth: 440),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AgedPaperBox(
            seed: level.id,
            padding: const EdgeInsets.fromLTRB(34, 30, 34, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'TRUY NÃ · NHIỆM VỤ',
                  style: TextStyle(
                    color: kStampRed,
                    fontFamily: 'RokkittSlab',
                    fontSize: 15,
                    letterSpacing: 5,
                  ),
                ),
                const SizedBox(height: 4),
                Eyebrow(tag, color: kMute),
                const SizedBox(height: 2),
                WesternHeading(
                  level.title,
                  color: kInk,
                  size: 30,
                  maxLines: 1,
                  align: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Container(
                  height: 1.5,
                  width: 220,
                  color: const Color(0x663B2A1E),
                ),
                const SizedBox(height: 6),
                Text(
                  brief,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kInk,
                    fontFamily: 'RokkittBody',
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 3; i++)
                      Padding(
                        padding: EdgeInsets.only(right: i < 2 ? 4 : 0),
                        child: SheriffStar(
                          size: 24,
                          on: i < stars,
                          off: const Color(0x443B2A1E),
                        ),
                      ),
                    const SizedBox(width: 12),
                    Text(
                      'Thưởng \$${level.budget}',
                      style: const TextStyle(
                        color: kInk,
                        fontFamily: 'RokkittSlab',
                        fontSize: 18,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: 340,
                  child: TelegramStrip(
                    text: 'Điện tín: dựng cầu gấp · stop',
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          // Đinh ghim ở giữa mép trên.
          const Positioned(
            left: 0,
            right: 0,
            top: 6,
            child: Center(child: _Pin()),
          ),
        ],
      ),
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin();
  @override
  Widget build(BuildContext context) =>
      const CustomPaint(size: Size(24, 24), painter: _PinPainter());
}

class _PinPainter extends CustomPainter {
  const _PinPainter();
  @override
  void paint(Canvas canvas, Size size) =>
      drawPushPin(canvas, Offset(size.width / 2, size.height / 2), 7.0);
  @override
  bool shouldRepaint(covariant _PinPainter old) => false;
}

/// Dấu "NHIỆM VỤ MỚI" đóng xuống tấm giấy (rơi từ to xuống, nảy nhẹ).
class _NewStamp extends StatelessWidget {
  const _NewStamp({required this.t, required this.label});
  final double t;
  final String label;

  @override
  Widget build(BuildContext context) {
    if (t <= 0.0) return const SizedBox.shrink();
    final drop = Curves.easeInCubic.transform((t / 0.55).clamp(0.0, 1.0));
    final bounce = t < 0.55
        ? 0.0
        : math.sin((t - 0.55) / 0.45 * math.pi) * 0.07;
    final scale = 2.3 + (1.0 - 2.3) * drop - bounce;
    return Opacity(
      opacity: (t * 5).clamp(0.0, 1.0),
      child: Transform.scale(
        scale: scale,
        child: BountyStamp(
          text: label,
          fontSize: 14,
          angle: -0.2 + (1 - drop) * 0.25,
        ),
      ),
    );
  }
}

class _TapHint extends StatelessWidget {
  const _TapHint({required this.t});
  final double t;

  @override
  Widget build(BuildContext context) {
    final pulse = 0.55 + 0.45 * (0.5 + 0.5 * math.sin(t * 4.2));
    return Opacity(
      opacity: pulse,
      child: const Text(
        'Chạm để vào',
        style: TextStyle(
          color: Color(0xFFF1DFB5),
          fontFamily: 'RokkittBody',
          fontWeight: FontWeight.w700,
          fontSize: 13,
          letterSpacing: 2.4,
          shadows: [Shadow(color: Color(0xCC000000), blurRadius: 4)],
        ),
      ),
    );
  }
}

/// Bóng của hai cánh cửa đổ lên cảnh phía sau và ánh sáng lọt qua khe giữa.
class _SeamPainter extends CustomPainter {
  const _SeamPainter({required this.v, required this.t});
  final double v;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final half = w / 2.0;
    final leftEdge = v * half; // mép trong của cánh trái
    final rightEdge = w - v * half; // mép trong của cánh phải
    final gap = rightEdge - leftEdge;
    // Bóng cánh cửa đổ lên cảnh.
    const shadowW = 46.0;
    if (gap > 1.0) {
      final sw = math.min(shadowW, gap / 2);
      canvas.drawRect(
        Rect.fromLTWH(leftEdge, 0, sw, h),
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0x99000000), Color(0x00000000)],
          ).createShader(Rect.fromLTWH(leftEdge, 0, sw, h)),
      );
      canvas.drawRect(
        Rect.fromLTWH(rightEdge - sw, 0, sw, h),
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0x00000000), Color(0x99000000)],
          ).createShader(Rect.fromLTWH(rightEdge - sw, 0, sw, h)),
      );
    }
    // Ánh sáng lọt khe: mạnh dần khi khe hẹp lại, còn một vệt khi đã khép.
    final closeness = ((v - 0.55) / 0.45).clamp(0.0, 1.0);
    if (closeness <= 0.0) return;
    final flicker = 0.85 + 0.15 * math.sin(t * 9.0) * math.sin(t * 2.3);
    final glowW = math.max(gap, 0.0) + 30.0 + 40.0 * closeness;
    final rect = Rect.fromCenter(
      center: Offset(half, h / 2),
      width: glowW,
      height: h,
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            const Color(0x00FFC96A),
            Color.fromRGBO(255, 206, 120, 0.55 * closeness * flicker),
            Color.fromRGBO(255, 232, 170, 0.80 * closeness * flicker),
            Color.fromRGBO(255, 206, 120, 0.55 * closeness * flicker),
            const Color(0x00FFC96A),
          ],
          stops: const [0.0, 0.32, 0.5, 0.68, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _SeamPainter old) => old.v != v || old.t != t;
}

/// Bóng chân cửa, bóng xà ngang phía trên và bụi rơi trong vệt sáng.
class _DoorShadePainter extends CustomPainter {
  const _DoorShadePainter({required this.v, required this.t});
  final double v;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cover = ((v - 0.1) / 0.9).clamp(0.0, 1.0);
    // Bóng sàn dưới chân cửa.
    final floorH = math.min(90.0, h * 0.22);
    final floor = Rect.fromLTWH(0, h - floorH, w, floorH);
    canvas.drawRect(
      floor,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0x00000000),
            Color.fromRGBO(0, 0, 0, 0.62 * cover),
          ],
        ).createShader(floor),
    );
    // Bóng xà trên đầu cửa.
    final lintelH = math.min(56.0, h * 0.14);
    final lintel = Rect.fromLTWH(0, 0, w, lintelH);
    canvas.drawRect(
      lintel,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.fromRGBO(0, 0, 0, 0.5 * cover),
            const Color(0x00000000),
          ],
        ).createShader(lintel),
    );
    // Bụi rơi trong ánh sáng lọt khe: hiện khi cửa gần khép và lúc đang khép.
    final dustA = ((v - 0.45) / 0.4).clamp(0.0, 1.0);
    if (dustA <= 0.0) return;
    final paint = Paint();
    for (var i = 0; i < 30; i++) {
      final sx = westernSeed(i, 1);
      final sy = westernSeed(i, 2);
      final sp = 0.05 + 0.10 * westernSeed(i, 3);
      final yy = ((sy + t * sp) % 1.0) * h;
      final spread = w * (0.04 + 0.26 * westernSeed(i, 4));
      final xx =
          w / 2 +
          (sx - 0.5) * 2 * spread +
          math.sin(t * (0.6 + sp * 4) + i) * 6.0;
      final r = 0.8 + 1.8 * westernSeed(i, 5);
      final a = (0.25 + 0.5 * westernSeed(i, 6)) * dustA;
      paint.color = Color.fromRGBO(255, 226, 160, a);
      canvas.drawCircle(Offset(xx, yy), r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DoorShadePainter old) =>
      old.v != v || old.t != t;
}

/// Số giả ngẫu nhiên ổn định trong [0,1).
double westernSeed(int i, int k) {
  final x = math.sin(i * 12.9898 + k * 78.233) * 43758.5453;
  return x - x.floorToDouble();
}
