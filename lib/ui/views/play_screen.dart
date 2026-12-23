// Construction controls, live simulation, results, and replay.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import '../../core/api.dart';
import '../theme/western_hud_widgets.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';
import 'build_controls.dart';
import 'build_overlay.dart';
import 'result_panel.dart';
import 'tutorial_overlay.dart';

bool _beamSpans(Beam a, Beam b) =>
    (a.fromId == b.fromId && a.toId == b.toId) ||
    (a.fromId == b.toId && a.toId == b.fromId);

List<Beam> missingBeams(GameViewModel game) {
  final plan = game.level.presetEvidence?.successful;
  if (plan == null) return const [];
  return plan
      .where(
        (wanted) => !game.beams.any(
          (placed) =>
              placed.material == wanted.material && _beamSpans(placed, wanted),
        ),
      )
      .toList();
}

Color materialPaint(BridgeMaterial material) => switch (material) {
  BridgeMaterial.road => const Color(0xFF4A4038),
  BridgeMaterial.wood => const Color(0xFFA9713F),
  BridgeMaterial.steel => const Color(0xFF75818A),
  BridgeMaterial.cable => const Color(0xFFC9B48A),
};

int warnLevel(int current, double stress) {
  if (stress >= 0.95) return 2;
  if (stress >= 0.80) return 1;
  if (current > 0 && stress >= 0.75) return 1;
  return 0;
}

/// Bề ngang chừa cho cụm hoàn tác ở góc phải trên.
const double _kTopRightReserve = 262;

class PlayHud extends StatefulWidget {
  const PlayHud({
    super.key,
    required this.game,
    required this.guide,
    required this.remaining,
    required this.showGuide,
    required this.toggleGuide,
  });

  final GameViewModel game;
  final Beam? guide;
  final int remaining;
  final bool showGuide;
  final VoidCallback toggleGuide;

  @override
  State<PlayHud> createState() => _PlayHudState();
}

class _PlayHudState extends State<PlayHud> {
  Outcome? _trackedOutcome;
  bool _outcomeShown = false;
  Timer? _outcomeTimer;
  final TutorialSpots _spots = TutorialSpots();
  int _storyStamp = -1;

  @override
  void initState() {
    super.initState();
    _syncOutcome();
  }

  @override
  void didUpdateWidget(covariant PlayHud oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncOutcome();
  }

  void _syncOutcome() {
    final outcome = widget.game.outcome;
    if (identical(outcome, _trackedOutcome)) return;
    _trackedOutcome = outcome;
    _outcomeTimer?.cancel();
    _outcomeShown = false;
    if (outcome != null) {
      _outcomeTimer = Timer(
        Duration(milliseconds: outcome.passed ? 720 : 1200),
        () {
          if (mounted && identical(widget.game.outcome, outcome)) {
            setState(() => _outcomeShown = true);
          }
        },
      );
    }
  }

  @override
  void dispose() {
    _outcomeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final pointer = game.pointer;
    final outcome = game.outcome;
    final tutorial = game.tutorial;
    final building = !game.inOrbit;

    final weak = game.weakBeam == null
        ? null
        : game.beams.where((b) => b.id == game.weakBeam).firstOrNull;

    final story = game.level.story;
    final showStory =
        building &&
        !game.intro &&
        game.panel == null &&
        outcome == null &&
        game.openStamp > 0 &&
        _storyStamp != game.openStamp &&
        story != null &&
        story.isNotEmpty &&
        game.firstVisit &&
        game.beams.isEmpty;
    final tutorialOn =
        building &&
        !game.intro &&
        !showStory &&
        game.panel == null &&
        outcome == null;

    return TutorialSpotScope(
      spots: _spots,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (building) BuildOverlay(game: game),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (outcome == null)
                    Align(
                      alignment: Alignment.topLeft,
                      child: RepaintBoundary(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            WesternChip(
                              onClick: () => game.panel = AppPanel.pause,
                              icon: WesternIconId.pause,
                              iconLabel: 'Tạm dừng',
                              height: 48,
                              fill: kCommand,
                              color: kCream,
                            ),
                            const SizedBox(width: 10),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => game.panel = AppPanel.pause,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minWidth: 56,
                                  minHeight: 48,
                                ),
                                child: const ExcludeSemantics(
                                  child: Align(
                                    alignment: Alignment.topCenter,
                                    child: Padding(
                                      padding: EdgeInsets.only(top: 3),
                                      child: ClosedSign(text: 'ĐÓNG'),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (building) ...[
                    Align(
                      alignment: Alignment.topCenter,
                      child: RepaintBoundary(child: _BudgetPill(game: game)),
                    ),
                    if (!game.intro && !showStory)
                      Positioned(
                        left: kBuildToolRailWidth + 8,
                        right: kBuildToolRailWidth + 8,
                        top: 62,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: RepaintBoundary(
                            key: const ValueKey<String>('top-notice'),
                            child: ListenableBuilder(
                              listenable: tutorial,
                              builder: (context, _) =>
                                  game.checkResult != null &&
                                      pointer.selected == null &&
                                      pointer.dragFrom == null
                                  ? CheckCard(game: game)
                                  : tutorialOn &&
                                      tutorial.active &&
                                      !game.showingRunBlock &&
                                      !game.showingRejection
                                  ? TutorialTelegram(game: game)
                                  : _HintBanner(
                                      key: ValueKey(game.openStamp),
                                      game: game,
                                      pointer: pointer,
                                      guide: widget.guide,
                                      remaining: widget.remaining,
                                      showGuide: widget.showGuide,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    Align(
                      alignment: Alignment.topRight,
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            RepaintBoundary(
                              child: ToolbeltStrap(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    WesternChip(
                                      onClick: game.undo,
                                      icon: WesternIconId.undo,
                                      iconLabel: 'Hoàn tác',
                                      enabled: game.canUndo,
                                      height: 48,
                                      fill: kCommand,
                                      color: kCream,
                                    ),
                                    const SizedBox(width: 8),
                                    WesternChip(
                                      onClick: game.redo,
                                      icon: WesternIconId.redo,
                                      iconLabel: 'Làm lại',
                                      enabled: game.canRedo,
                                      height: 48,
                                      fill: kCommand,
                                      color: kCream,
                                    ),
                                    const SizedBox(width: 8),
                                    WesternChip(
                                      onClick: game.clearAll,
                                      icon: WesternIconId.deleteSweep,
                                      iconLabel: 'Xóa hết dầm',
                                      enabled: game.beams.isNotEmpty,
                                      height: 48,
                                      fill: kCommand,
                                      color: kCream,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (game.analysis) ...[
                              const SizedBox(height: 6),
                              RepaintBoundary(child: StressLegend(game: game)),
                            ],
                            if (weak != null &&
                                !weak.material.isRoadSurface &&
                                weak.material != BridgeMaterial.steel &&
                                game.materials.contains(
                                  BridgeMaterial.steel,
                                )) ...[
                              const SizedBox(height: 6),
                              WesternChip(
                                text: 'Thay thanh đỏ bằng thép',
                                onClick: () => game.reinforce(weak.id),
                                color: const Color(0xFFFFFFFF),
                                fill: kCoral,
                                textSize: 12,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: 56,
                      child: RepaintBoundary(child: BuildToolRail(game: game)),
                    ),
                    if (pointer.hasSelection)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 74),
                          child: SelectionBar(game: game),
                        ),
                      ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: RepaintBoundary(
                        child: _BuildTray(
                          game: game,
                          pointer: pointer,
                          recommended: widget.guide?.material,
                          showGuide: widget.showGuide,
                          toggleGuide: widget.toggleGuide,
                        ),
                      ),
                    ),
                  ] else if (game.sim != null) ...[
                    _StressMeter(game: game),
                    Positioned(
                      left: 168,
                      right: _kTopRightReserve,
                      top: 4,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: _RunHint(key: ObjectKey(game.sim), game: game),
                      ),
                    ),
                    RunControls(game: game),
                  ],
                ],
              ),
            ),
          ),
          if (building)
            ListenableBuilder(
              listenable: tutorial,
              builder: (context, _) => tutorialOn && tutorial.active
                  ? TutorialOverlay(game: game, spots: _spots)
                  : const SizedBox.shrink(),
            ),
          if (showStory)
            LevelStoryCard(
              key: ValueKey<int>(game.openStamp),
              level: game.level,
              onDone: () {
                if (mounted) setState(() => _storyStamp = game.openStamp);
              },
            ),
          if (outcome != null && !_outcomeShown && outcome.passed)
            const IgnorePointer(child: _VictoryBeat()),
          if (_outcomeShown && outcome != null)
            if (game.inspectingReplay)
              Align(
                alignment: Alignment.bottomCenter,
                child: _ReplayPanel(game: game),
              )
            else
              ResultPanel(
                key: ObjectKey(outcome),
                game: game,
                outcome: outcome,
              ),
          if (game.countdown > 0)
            IgnorePointer(child: _CountdownBadge(value: game.countdown)),
        ],
      ),
    );
  }
}

// ---- Victory Confetti Burst ----
class _VictoryBeat extends StatefulWidget {
  const _VictoryBeat();

  @override
  State<_VictoryBeat> createState() => _VictoryBeatState();
}

class _VictoryBeatState extends State<_VictoryBeat>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return CustomPaint(
          painter: _VictoryBeatPainter(_ctrl.value),
          size: Size.infinite,
        );
      },
    );
  }
}

class _VictoryBeatPainter extends CustomPainter {
  const _VictoryBeatPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = (1.0 - t * t).clamp(0.0, 1.0);
    if (alpha <= 0) return;
    const colors = [kGold, kCream, kGood, kCoral];
    final minDim = size.shortestSide;
    for (var i = 0; i < 24; i++) {
      final angle = i * 2.39996;
      final travel = (0.09 + (i % 5) * 0.021) * minDim * t;
      final x = size.width * 0.69 + math.cos(angle) * travel;
      final y =
          size.height * 0.39 -
          travel +
          t * t * size.height * 0.08 +
          math.sin(angle) * travel * 0.45;
      canvas.drawLine(
        Offset(x, y),
        Offset(x + 5.0 * math.sin(angle + 7.0 * t), y + 4.0),
        Paint()
          ..color = colors[i % colors.length].withValues(alpha: alpha)
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VictoryBeatPainter old) => old.t != t;
}

// ---- Countdown 3 - 2 - 1 ----
class _CountdownBadge extends StatelessWidget {
  const _CountdownBadge({required this.value});
  final int value;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TweenAnimationBuilder<double>(
        key: ValueKey<int>(value),
        tween: Tween<double>(begin: 1.6, end: 1.0),
        duration: const Duration(milliseconds: 300),
        curve: Curves.elasticOut,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: PlankBox(
          fill: kWood,
          rivets: true,
          padding: const EdgeInsets.symmetric(horizontal: 23, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Horseshoe(size: 18),
              const SizedBox(width: 16),
              Text(
                '$value',
                style: const TextStyle(
                  color: kActionGold,
                  fontSize: 56,
                  height: 68 / 56,
                  fontFamily: 'RokkittSlab',
                ),
              ),
              const SizedBox(width: 16),
              const Horseshoe(size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Đồng hồ áp lực + tiến độ chuyến xe (lúc chạy thử) ----
class _StressMeter extends StatefulWidget {
  const _StressMeter({required this.game});
  final GameViewModel game;

  @override
  State<_StressMeter> createState() => _StressMeterState();
}

class _StressMeterState extends State<_StressMeter> {
  int _warn = 0;
  Object? _key;

  @override
  void initState() {
    super.initState();
    widget.game.addListener(_onGame);
    _key = _keyOf();
  }

  @override
  void didUpdateWidget(covariant _StressMeter old) {
    super.didUpdateWidget(old);
    if (old.game != widget.game) {
      old.game.removeListener(_onGame);
      widget.game.addListener(_onGame);
    }
  }

  @override
  void dispose() {
    widget.game.removeListener(_onGame);
    super.dispose();
  }

  /// Mô phỏng cập nhật mỗi bước, nhưng đồng hồ chỉ hiện phần trăm nguyên, đèn
  /// nhấp nháy ~3 Hz và thanh tiến độ rộng ~160px: chỉ dựng lại khi một trong
  /// các giá trị nhìn thấy được đổi (thay vì ~60 lần mỗi giây).
  Object _keyOf() {
    final game = widget.game;
    final frame = game.frame;
    final ratio = frame?.maxStressRatio ?? 0.0;
    return (
      (ratio * 100).round(),
      warnLevel(_warn, ratio),
      frame?.slowMotion == true,
      frame?.brokenBeamCount ?? 0,
      ((frame?.time ?? 0.0) * 3.0).floor().isEven,
      (game.vehicleProgress * 20).round(),
    );
  }

  void _onGame() {
    if (!mounted) return;
    final k = _keyOf();
    if (k == _key) return;
    _key = k;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final frame = game.frame;
    final ratio = frame?.maxStressRatio ?? 0.0;
    final pct = (ratio * 100).round();
    _warn = warnLevel(_warn, ratio);
    final slow = frame?.slowMotion == true;
    final broken = frame?.brokenBeamCount ?? 0;
    final tintAlpha = switch (_warn) {
      1 => 0.22,
      2 => 0.42,
      _ => 0.0,
    };
    // Đèn cảnh báo nhấp nháy theo thời gian của khung hình (không cần animation).
    final blink = ((frame?.time ?? 0.0) * 3.0).floor().isEven;
    _key = _keyOf();
    final (statusText, statusColor) = switch (_warn) {
      2 => ('QUÁ TẢI!', blink ? kBrassHi : const Color(0xFFFFB4A8)),
      1 => ('Sắp quá tải', kBrassHi),
      _ => ('Cầu còn khỏe', kCommandMute),
    };

    return Stack(
      fit: StackFit.expand,
      children: [
        Align(
          alignment: Alignment.topRight,
          child: SizedBox(
            key: const ValueKey<String>('stress-meter'),
            width: 176,
            child: Semantics(
              container: true,
              label: 'Áp lực cầu $pct phần trăm',
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: PlankPainter(
                    fill: kWood,
                    rivets: false,
                    overlayColor: tintAlpha > 0
                        ? kDanger.withValues(alpha: tintAlpha)
                        : null,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            BrassGauge(value: ratio, size: 54),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'Áp lực cầu',
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: kCommandMute,
                                      fontFamily: 'RokkittBody',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '$pct%',
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: _warn >= 2 ? kBrassHi : kCream,
                                      fontFamily: 'RokkittSlab',
                                      fontSize: 21,
                                      height: 1.1,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: _warn == 0 ? kGood : statusColor,
                                shape: BoxShape.circle,
                                border: Border.all(color: kWoodLo, width: 1),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                broken > 0
                                    ? '$statusText · gãy $broken'
                                    : statusText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: statusColor,
                                  fontFamily: 'RokkittBody',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepaintBoundary(child: _TripProgress(game: game)),
              if (slow) ...[
                const SizedBox(height: 6),
                PlankBox(
                  fill: kDanger,
                  rivets: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 5,
                  ),
                  child: const Text(
                    'QUAY CHẬM',
                    style: TextStyle(
                      color: kCream,
                      fontFamily: 'RokkittSlab',
                      fontSize: 14,
                      height: 20 / 14,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Tiến độ chuyến xe: bờ trái -> bờ phải, xe chạy dọc thanh đồng.
///
/// Thanh + núm tự vẽ theo `game` (chỉ vẽ lại một lớp 20dp, không dựng widget);
/// số phần trăm chỉ dựng lại khi đổi nguyên 1%.
class _TripProgress extends StatelessWidget {
  const _TripProgress({required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    final pct = (game.vehicleProgress * 100).round();
    return Semantics(
      container: true,
      label: 'Chuyến xe đã qua $pct phần trăm cầu',
      child: SizedBox(
        key: const ValueKey<String>('trip-progress'),
        width: 262,
        child: PlankBox(
          fill: kWood,
          rivets: true,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            children: [
              const WesternIcon(
                icon: WesternIconId.localShipping,
                size: 20,
                tint: kBrassHi,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 20,
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _TripBarPainter(game)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(width: 38, child: _TripPercent(game: game)),
            ],
          ),
        ),
      ),
    );
  }
}

class _TripPercent extends StatefulWidget {
  const _TripPercent({required this.game});
  final GameViewModel game;

  @override
  State<_TripPercent> createState() => _TripPercentState();
}

class _TripPercentState extends State<_TripPercent> {
  int _pct = 0;

  @override
  void initState() {
    super.initState();
    _pct = (widget.game.vehicleProgress * 100).round();
    widget.game.addListener(_onGame);
  }

  @override
  void dispose() {
    widget.game.removeListener(_onGame);
    super.dispose();
  }

  void _onGame() {
    final pct = (widget.game.vehicleProgress * 100).round();
    if (pct != _pct && mounted) setState(() => _pct = pct);
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      '$_pct%',
      textAlign: TextAlign.right,
      maxLines: 1,
      style: const TextStyle(
        color: kCream,
        fontFamily: 'RokkittSlab',
        fontSize: 15,
        height: 1.2,
      ),
    );
  }
}

class _TripBarPainter extends CustomPainter {
  _TripBarPainter(this.game) : super(repaint: game);
  final GameViewModel game;

  static const double _knob = 14.0;

  @override
  void paint(Canvas canvas, Size size) {
    final p = game.vehicleProgress.clamp(0.0, 1.0);
    final track = size.width - _knob;
    // Thanh: cao 8dp, giữa, cách mép 7dp hai bên; phần vàng cắt theo bo góc.
    final bar = RRect.fromRectAndRadius(
      Rect.fromLTWH(_knob / 2, (size.height - 8) / 2, track, 8),
      const Radius.circular(4),
    );
    canvas.drawRRect(bar, Paint()..color = const Color(0x99000000));
    canvas.save();
    canvas.clipRRect(bar);
    canvas.drawRect(
      Rect.fromLTWH(bar.left, bar.top, track * p, 8),
      Paint()..color = kActionGold,
    );
    canvas.restore();
    // Núm: tròn kem, viền vàng 2.5dp vẽ vào trong.
    final centre = Offset(track * p + _knob / 2, size.height / 2);
    canvas.drawCircle(centre, _knob / 2, Paint()..color = kActionGold);
    canvas.drawCircle(centre, _knob / 2 - 2.5, Paint()..color = kCream);
  }

  @override
  bool shouldRepaint(covariant _TripBarPainter old) => old.game != game;
}

// ---- Bảng ngân sách ----
class _BudgetPill extends StatelessWidget {
  const _BudgetPill({required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    final level = game.level;
    final cost = game.totalCost;
    final remaining = level.budget - cost;
    final over = remaining < 0;
    final limits = level.budgetStarLimits;
    final canRun = game.runBlockReason == null;
    final budget = math.max(1, level.budget);
    final balanceLabel = over ? 'Vượt \$${-remaining}' : 'Còn \$$remaining';
    final balanceColor = over ? const Color(0xFFFFB7A4) : const Color(0xFFD8E8B6);
    final progressColor = over
        ? kCoral
        : (cost > level.starCostLimit ? kActionGold : kGood);

    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        width: (constraints.maxWidth - 324).clamp(184.0, 308.0),
        child: Semantics(
          button: true,
          hint: 'Mở bảng kê vật tư',
          child: GestureDetector(
            key: const ValueKey<String>('budget-pill'),
            behavior: HitTestBehavior.opaque,
            onTap: () => game.panel = AppPanel.materials,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF382D23), Color(0xFF221A15)],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF8D6C45)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x66000000),
                    offset: Offset(0, 3),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 5, 10, 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                WesternLabel(
                                  'MÀN ${level.id.toString().padLeft(2, '0')}',
                                  color: kActionGold,
                                  size: 11,
                                  bold: true,
                                ),
                                const SizedBox(width: 8),
                                const WesternLabel(
                                  'NGÂN SÁCH',
                                  color: kCommandMute,
                                  size: 11,
                                  bold: true,
                                ),
                              ],
                            ),
                          ),
                        ),
                        Semantics(
                          label: 'Mốc sao ngân sách',
                          child: Row(
                            children: [
                              for (final limit in limits)
                                Padding(
                                  padding: const EdgeInsets.only(left: 2),
                                  child: SheriffStar(
                                    size: 15,
                                    on: canRun && cost <= limit,
                                    off: const Color(0x66CDBC9E),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 7),
                        const WesternIcon(
                          icon: WesternIconId.listAlt,
                          size: 14,
                          tint: kCommandMute,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const CoinIcon(size: 15),
                        const SizedBox(width: 5),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  '\$$cost',
                                  style: TextStyle(
                                    color: over ? balanceColor : kCream,
                                    fontFamily: 'RokkittSlab',
                                    fontSize: 20,
                                    height: 1,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                WesternLabel(
                                  '/ \$${level.budget}',
                                  color: kCommandMute,
                                  size: 12,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: balanceColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: WesternLabel(
                              balanceLabel,
                              color: balanceColor,
                              size: 12,
                              bold: true,
                              maxLines: 1,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 5,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          WesternProgress(
                            fraction: (cost / budget).clamp(0.0, 1.0),
                            track: const Color(0xFF130E0B),
                            fill: progressColor,
                          ),
                          CustomPaint(
                            painter: _BudgetTicksPainter(
                              limits: limits.skip(1).toList(),
                              budget: budget,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BudgetTicksPainter extends CustomPainter {
  const _BudgetTicksPainter({required this.limits, required this.budget});
  final List<int> limits;
  final int budget;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = kCream.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    for (final limit in limits) {
      final x = size.width * (limit / budget).clamp(0.0, 1.0);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
  }

  @override
  bool shouldRepaint(covariant _BudgetTicksPainter old) =>
      old.budget != budget || !listEquals(old.limits, limits);
}

// ---- Thông báo ngắn trên màn xây ----
class _HintBanner extends StatefulWidget {
  const _HintBanner({
    super.key,
    required this.game,
    required this.pointer,
    required this.guide,
    required this.remaining,
    required this.showGuide,
  });

  final GameViewModel game;
  final PointerState pointer;
  final Beam? guide;
  final int remaining;
  final bool showGuide;

  @override
  State<_HintBanner> createState() => _HintBannerState();
}

class _HintBannerState extends State<_HintBanner> {
  bool _showIdleTip = true;
  Timer? _idleTimer;

  @override
  void initState() {
    super.initState();
    _idleTimer = Timer(const Duration(seconds: 4), () {
      setState(() => _showIdleTip = false);
    });
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final pointer = widget.pointer;
    final guide = widget.guide;
    final from = game.point(pointer.dragFrom ?? pointer.selected);
    final rawTarget = game.point(pointer.hovered);
    final target = (rawTarget != null && rawTarget.id != from?.id)
        ? rawTarget
        : null;
    final estimate =
        (pointer.tool == EditToolMode.build && from != null && target != null)
        ? game.check(from, target)
        : null;
    final fresh =
        target != null && !game.level.anchors.any((a) => a.id == target.id);
    final plan = game.level.presetEvidence?.successful;
    final over = (estimate?.allowed == true)
        ? game.totalCost + estimate!.cost - game.level.budget
        : 0;

    String text;
    if (estimate != null) {
      if (estimate.allowed) {
        final beam =
            '${estimate.length.toStringAsFixed(2)} ô · \$${estimate.cost}';
        if (over > 0) {
          text = '$beam · Lố túi tiền \$$over';
        } else if (fresh) {
          text = '$beam · Khớp mới';
        } else {
          text = beam;
        }
      } else {
        text = estimate.reason ?? 'Không thể nối';
      }
    } else if (game.message.isNotEmpty) {
      text = game.message;
    } else if (pointer.tool == EditToolMode.select) {
      text = pointer.hasSelection
          ? 'Kéo khớp đã chọn để dời cả nhóm'
          : 'Chạm để chọn, kéo khung để chọn nhiều thanh';
    } else if (pointer.tool == EditToolMode.move) {
      text = 'Kéo khớp qua chỗ khác nè, cậu thợ';
    } else if (pointer.tool == EditToolMode.split) {
      text = 'Chạm khớp để tách ra hay gộp lại';
    } else if (guide != null) {
      final total = plan?.length ?? widget.remaining;
      final step = 'Bước ${total - widget.remaining + 1}/$total';
      final occupied = game.beams.any(
        (b) => b.material != guide.material && _beamSpans(b, guide),
      );
      final instruction = occupied
          ? 'Tháo thanh đang sáng ra đã'
          : (game.material != guide.material
                ? 'Chọn ${guide.material.shortName.toLowerCase()}'
                : 'Nối hai điểm đang sáng');
      text = '$step · $instruction';
    } else if (widget.showGuide && plan != null && widget.remaining == 0) {
      text = 'Xong rồi đó, bấm Chạy thử đi cậu thợ';
    } else if (pointer.selected != null) {
      text =
          'Chạm điểm kia để nối ${game.material.shortName.toLowerCase()} nghen';
    } else if (_showIdleTip &&
        pointer.tool == EditToolMode.build &&
        game.beams.isEmpty) {
      text = 'Chạm hai điểm hoặc kéo từ một neo để nối thanh';
    } else {
      text = '';
    }

    final bad =
        (estimate != null && !estimate.allowed) ||
        over > 0 ||
        game.showingRejection ||
        game.showingRunBlock;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, -0.4),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.fastOutSlowIn)),
          child: child,
        ),
      ),
      child: text.isEmpty
          ? const SizedBox.shrink(key: ValueKey<String>('empty'))
          : IgnorePointer(
              key: const ValueKey<String>('hint'),
              child: _PlayNotice(text: text, alert: bad),
            ),
    );
  }
}

class _PlayNotice extends StatelessWidget {
  const _PlayNotice({required this.text, this.alert = false});

  final String text;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: kCommand.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: alert ? kCoral : kBrassLo),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: alert ? const Color(0xFFFFBDAC) : kCream,
              fontFamily: 'RokkittBody',
              fontSize: 14,
              height: 1.2,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// Gợi ý xoay camera trong lúc xe chạy (vài giây đầu mỗi lượt) và điện tín
/// ngắn khi đổi camera. Kéo một ngón xoay cầu, hai ngón thu phóng.
class _RunHint extends StatefulWidget {
  const _RunHint({super.key, required this.game});
  final GameViewModel game;

  @override
  State<_RunHint> createState() => _RunHintState();
}

class _RunHintState extends State<_RunHint> {
  Timer? _timer;
  bool _showTip = true;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _message = widget.game.message;
    widget.game.addListener(_onGame);
    _timer = Timer(const Duration(seconds: 7), () {
      if (mounted) setState(() => _showTip = false);
    });
  }

  void _onGame() {
    final m = widget.game.message;
    if (m != _message && mounted) setState(() => _message = m);
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.game.removeListener(_onGame);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _message.isNotEmpty
        ? _message
        : (_showTip && widget.game.countdown <= 0
              ? 'Kéo một ngón để xoay cầu, hai ngón để phóng to'
              : '');
    if (text.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      key: const ValueKey<String>('run-hint'),
      child: _PlayNotice(text: text),
    );
  }
}

/// Tóm tắt lý do và các điều kiện sau khi kiểm tra cầu.
class CheckCard extends StatelessWidget {
  const CheckCard({super.key, required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    final result = game.checkResult!;
    final passed = result.passed;
    final accent = passed ? const Color(0xFFD8E8B6) : kActionGold;
    final reason = passed
        ? 'Đường sáng xanh · ${result.pathBeamIds.length} thanh nối hai bờ.'
        : (result.unmetReason ?? 'Mặt đường chưa nối liền hai bờ.');

    return IgnorePointer(
      key: const ValueKey<String>('check-card'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: kCommand.withValues(alpha: 0.97),
            border: Border.all(color: kBrassLo),
            borderRadius: BorderRadius.circular(12),
            boxShadow: const [
              BoxShadow(
                color: Color(0x55000000),
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: WesternIcon(
                          icon: passed ? WesternIconId.check : WesternIconId.warning,
                          tint: accent,
                          size: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          WesternLabel(
                            passed ? 'Cầu đã thông' : 'Cần chỉnh cầu',
                            color: accent,
                            size: 16,
                            bold: true,
                          ),
                          Text(
                            reason,
                            key: const ValueKey<String>('check-card-text'),
                            style: const TextStyle(
                              color: kCream,
                              fontFamily: 'RokkittBody',
                              fontSize: 13,
                              height: 1.15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    _CheckStatus('Nối hai bờ', result.isContinuous),
                    _CheckStatus('Ngân sách', result.isWithinBudget),
                    if (game.beams.isNotEmpty)
                      _CheckStatus('Neo bờ', result.isAnchored),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckStatus extends StatelessWidget {
  const _CheckStatus(this.label, this.passed);
  final String label;
  final bool passed;

  @override
  Widget build(BuildContext context) {
    final ink = passed ? const Color(0xFFD8E8B6) : kActionGold;
    return Semantics(
      label: '$label, ${passed ? 'đạt' : 'cần chỉnh'}',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ink.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              WesternIcon(
                icon: passed ? WesternIconId.check : WesternIconId.warning,
                size: 11,
                tint: ink,
              ),
              const SizedBox(width: 4),
              WesternLabel(label, color: ink, size: 11, bold: true),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Build Tray: hòm dụng cụ thợ mộc ----
class _TrayItem extends StatelessWidget {
  const _TrayItem({
    required this.material,
    required this.selected,
    required this.suggested,
    required this.height,
    required this.itemWidth,
    required this.onClick,
  });

  final BridgeMaterial material;
  final bool selected;
  final bool suggested;
  final double height;
  final double itemWidth;
  final VoidCallback onClick;

  @override
  Widget build(BuildContext context) {
    final border = selected
        ? Border.all(color: kBrassHi, width: 2)
        : (suggested ? Border.all(color: kGo, width: 2) : null);
    final boxHeight = math.max(kTouch, height - 10.0);
    return TutorialSpot(
      id: 'tray-${material.name}',
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: selected ? 1.0 : 0.0),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        builder: (context, lift, child) =>
            Transform.translate(offset: Offset(0, -4.0 * lift), child: child),
        child: SizedBox(
          width: itemWidth,
          height: boxHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (selected)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0xAAF0BD6E),
                          blurRadius: 9,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned.fill(
                child: Semantics(
                  button: true,
                  selected: selected,
                  label: 'Chọn ${material.shortName}',
                  excludeSemantics: true,
                  child: SkinBox(
                    kind: selected ? SkinKind.paperOn : SkinKind.paper,
                    onTap: onClick,
                    corner: 8.0,
                    stitch: false,
                    minWidth: itemWidth,
                    minHeight: boxHeight,
                    padding: EdgeInsets.zero,
                    border: border,
                    playSound: false,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          MaterialGlyph(material: material),
                          Text(
                            material.shortName,
                            maxLines: 1,
                            style: const TextStyle(
                              color: kInk,
                              fontFamily: 'RokkittBody',
                              fontSize: 11,
                              height: 13 / 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '\$${material.unitRate}',
                            maxLines: 1,
                            style: const TextStyle(
                              color: kMute,
                              fontFamily: 'RokkittBody',
                              fontSize: 10,
                              height: 12 / 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (selected)
                Positioned(
                  right: -3,
                  top: -3,
                  child: IgnorePointer(
                    child: Container(
                      key: ValueKey<String>('tray-on-${material.name}'),
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: kActionGold,
                        shape: BoxShape.circle,
                        border: Border.all(color: kInk, width: 1.4),
                      ),
                      child: const Center(
                        child: SizedBox(
                          width: 5,
                          height: 5,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: kInk,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrayGroup extends StatelessWidget {
  const _TrayGroup({
    required this.items,
    required this.game,
    required this.pointer,
    required this.recommended,
    required this.height,
    required this.itemWidth,
  });

  final List<BridgeMaterial> items;
  final GameViewModel game;
  final PointerState pointer;
  final BridgeMaterial? recommended;
  final double height;
  final double itemWidth;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return PlankBox(
      fill: kWood,
      rivets: true,
      corner: 8,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 5),
            Builder(
              builder: (context) {
                final m = items[i];
                final selected =
                    game.material == m && pointer.tool == EditToolMode.build;
                return _TrayItem(
                  material: m,
                  selected: selected,
                  suggested: recommended == m && !selected,
                  height: height,
                  itemWidth: itemWidth,
                  onClick: () {
                    game.material = m;
                    game.setMessage('');
                    game.sfx.select();
                    pointer.tool = EditToolMode.build;
                  },
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _BuildTray extends StatelessWidget {
  const _BuildTray({
    required this.game,
    required this.pointer,
    required this.recommended,
    required this.showGuide,
    required this.toggleGuide,
  });

  final GameViewModel game;
  final PointerState pointer;
  final BridgeMaterial? recommended;
  final bool showGuide;
  final VoidCallback toggleGuide;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 770;
        final height = wide ? 64.0 : 58.0;
        final itemWidth = wide ? 64.0 : 50.0;
        final gap = wide ? 8.0 : 5.0;
        final deck = game.materials.where((m) => m.isRoadSurface).toList();
        final structure = game.materials
            .where((m) => !m.isRoadSurface)
            .toList();
        final hasGuide =
            game.level.presetEvidence?.successful.isNotEmpty == true;
        final checking = game.checkResult != null;
        final checkLabel = checking ? 'Ẩn kiểm tra' : 'Kiểm tra';
        final guideLabel = showGuide ? 'Ẩn gợi ý' : 'Gợi ý';

        return Row(
          children: [
            if (deck.isNotEmpty) ...[
              _TrayGroup(
                items: deck,
                game: game,
                pointer: pointer,
                recommended: recommended,
                height: height,
                itemWidth: itemWidth,
              ),
              SizedBox(width: gap),
            ],
            if (structure.isNotEmpty) ...[
              _TrayGroup(
                items: structure,
                game: game,
                pointer: pointer,
                recommended: recommended,
                height: height,
                itemWidth: itemWidth,
              ),
              SizedBox(width: gap),
            ],
            Expanded(
              child: Center(
                heightFactor: 1.0,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Kiểm tra tĩnh: có đường liên tục nối hai đầu trong ngân
                      // sách không (chưa chạy xe). Đạt thì tô sáng đường.
                      WesternChip(
                        key: const ValueKey<String>('check-bridge'),
                        text: wide ? checkLabel : null,
                        iconLabel: wide ? null : checkLabel,
                        onClick: game.toggleBridgeCheck,
                        icon: WesternIconId.checkCircle,
                        selected: checking,
                        height: 48,
                        fill: kCommand,
                        color: kCream,
                      ),
                      const SizedBox(width: 6),
                      WesternChip(
                        key: const ValueKey<String>('open-materials'),
                        text: wide ? 'Bảng kê' : null,
                        iconLabel: wide ? null : 'Bảng kê vật tư',
                        onClick: () => game.panel = AppPanel.materials,
                        icon: WesternIconId.listAlt,
                        height: 48,
                        fill: kCommand,
                        color: kCream,
                      ),
                      if (hasGuide) ...[
                        const SizedBox(width: 6),
                        WesternChip(
                          text: wide ? guideLabel : null,
                          iconLabel: wide ? null : guideLabel,
                          onClick: toggleGuide,
                          icon: WesternIconId.lightbulb,
                          selected: showGuide,
                          height: 48,
                          fill: kCommand,
                          color: kCream,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(width: gap),
            TutorialSpot(
              id: 'run',
              child: SteamLeverButton(
                text: 'Chạy thử',
                onTap: () {
                  pointer.reset();
                  pointer.tool = EditToolMode.build;
                  game.runTest();
                },
                enabled: game.runBlockReason == null,
                onDisabledTap: game.explainRunBlocked,
                height: height,
                textSize: wide ? 17 : 14,
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---- Replay Scrubber Panel ----
String _replayTimecode(double seconds) {
  final tenths = (seconds * 10).round();
  final minutes = tenths ~/ 600;
  final remainder = (tenths ~/ 10 % 60).toString().padLeft(2, '0');
  return '$minutes:$remainder,${tenths % 10}';
}

class _ReplayPanel extends StatefulWidget {
  const _ReplayPanel({required this.game});
  final GameViewModel game;

  @override
  State<_ReplayPanel> createState() => _ReplayPanelState();
}

class _ReplayPanelState extends State<_ReplayPanel>
    with SingleTickerProviderStateMixin {
  bool _playing = false;
  late final Ticker _ticker;
  Duration? _lastTick;
  double _clock = 0.0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  void _togglePlay() {
    setState(() {
      _playing = !_playing;
      if (_playing) {
        final game = widget.game;
        if (game.replayIndex >= game.replay.length - 1) {
          game.replayIndex = 0;
        }
        _clock = game.frame?.time ?? 0.0;
        _lastTick = null;
        _ticker.start();
      } else {
        _ticker.stop();
      }
    });
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    if (prev == null) return;
    final dt = (elapsed - prev).inMicroseconds / 1e6;
    _clock += dt;
    final game = widget.game;
    final lastIdx = game.replay.length - 1;
    var idx = game.replayIndex;
    while (idx < lastIdx && game.replay[idx + 1].time <= _clock) {
      idx++;
    }
    if (idx != game.replayIndex) {
      game.replayIndex = idx;
    }
    if (idx >= lastIdx) {
      _ticker.stop();
      if (mounted) {
        setState(() => _playing = false);
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _seek(double fraction) {
    final game = widget.game;
    final frames = game.replay;
    if (frames.isEmpty) return;
    if (_playing) {
      _ticker.stop();
      setState(() => _playing = false);
    }
    final start = frames.first.time;
    final target = start + (frames.last.time - start) * fraction;
    final next = frames.indexWhere((frame) => frame.time >= target);
    final nearest =
        next > 0 && target - frames[next - 1].time < frames[next].time - target
        ? next - 1
        : next;
    game.replayIndex = nearest < 0 ? frames.length - 1 : nearest;
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final frames = game.replay;
    if (frames.isEmpty) return const SizedBox.shrink();
    final start = frames.first.time;
    final elapsed = frames[game.replayIndex].time - start;
    final duration = frames.last.time - start;
    final value = duration > 0 ? (elapsed / duration).clamp(0.0, 1.0) : 0.0;

    final currentTime = _replayTimecode(elapsed);
    final totalTime = _replayTimecode(duration);
    const heading = WesternLabel(
      'Xem lại lượt chạy',
      size: 18,
      color: kCream,
      bold: true,
      maxLines: 1,
    );
    final play = WesternChip(
      onClick: _togglePlay,
      fill: kActionGold,
      icon: _playing ? WesternIconId.pause : WesternIconId.playArrow,
      iconLabel: _playing ? 'Dừng phát' : 'Phát lại',
    );
    final result = WesternChip(
      text: 'Kết quả',
      icon: WesternIconId.barChart,
      onClick: game.closeReplay,
      fill: kCommand,
      color: kCream,
    );
    final time = ExcludeSemantics(
      child: Text.rich(
        TextSpan(
          text: currentTime,
          children: [
            TextSpan(
              text: '  /  $totalTime',
              style: const TextStyle(color: kCommandMute),
            ),
          ],
        ),
        maxLines: 1,
        style: const TextStyle(
          color: kBrassHi,
          fontFamily: 'RokkittBody',
          fontSize: 15,
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
    final timeline = _ReplayTimeline(
      value: value,
      duration: duration,
      onSeek: _seek,
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 590),
          child: WorkshopSurface(
            key: const ValueKey('replay-controls'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 450;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (compact)
                      Row(
                        children: [
                          const Expanded(child: heading),
                          result,
                        ],
                      ),
                    Row(
                      children: [
                        play,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  if (!compact)
                                    const Expanded(child: heading)
                                  else
                                    const Spacer(),
                                  const SizedBox(width: 6),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 100,
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: time,
                                    ),
                                  ),
                                ],
                              ),
                              timeline,
                            ],
                          ),
                        ),
                        if (!compact) ...[
                          const SizedBox(width: 12),
                          const SizedBox(
                            height: 32,
                            child: ColoredBox(
                              color: kCommandRule,
                              child: SizedBox(width: 1),
                            ),
                          ),
                          const SizedBox(width: 12),
                          result,
                        ],
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _ReplayTimeline extends StatelessWidget {
  const _ReplayTimeline({
    required this.value,
    required this.duration,
    required this.onSeek,
  });

  final double value;
  final double duration;
  final ValueChanged<double> onSeek;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const thumbRadius = 6.0;
      final track = math.max(1.0, constraints.maxWidth - 2 * thumbRadius);
      void seekAt(double x) =>
          onSeek(((x - thumbRadius) / track).clamp(0.0, 1.0));
      final step = duration > 0 ? math.min(1.0, 0.5 / duration) : 1.0;
      final next = math.min(1.0, value + step);
      final previous = math.max(0.0, value - step);
      String timeAt(double fraction) =>
          '${_replayTimecode(fraction * duration)} / ${_replayTimecode(duration)}';
      return Semantics(
        label: 'Tua lượt chạy',
        value: timeAt(value),
        slider: true,
        increasedValue: value < 1 ? timeAt(next) : null,
        decreasedValue: value > 0 ? timeAt(previous) : null,
        onIncrease: value < 1 ? () => onSeek(next) : null,
        onDecrease: value > 0 ? () => onSeek(previous) : null,
        child: GestureDetector(
          key: const ValueKey('replay-timeline'),
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => seekAt(details.localPosition.dx),
          onHorizontalDragStart: (details) => seekAt(details.localPosition.dx),
          onHorizontalDragUpdate: (details) => seekAt(details.localPosition.dx),
          child: SizedBox(
            height: 36,
            child: Stack(
              children: [
                Positioned(
                  left: thumbRadius,
                  right: thumbRadius,
                  top: 15,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: ColoredBox(
                      color: kCommandRule,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: value,
                          child: const SizedBox(
                            height: 6,
                            child: ColoredBox(color: kActionGold),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: track * value,
                  top: 12,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: kCream,
                      shape: BoxShape.circle,
                      border: Border.all(color: kActionGold, width: 2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
