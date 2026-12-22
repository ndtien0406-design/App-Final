// Bảng kết quả màn chơi, có hoạt cảnh chậm và rõ (chạm để bỏ qua):
//   0 – 380 ms   bảng trượt vào (Motion.panel, ease-out)
//   250 – 950    dấu THÀNH CÔNG / THẤT BẠI đóng xuống, nảy và rung nhẹ (resultStamp)
//   600 – …      ba ngôi sao huy hiệu lần lượt (starReveal, cách nhau 250 ms)
//   1100 – 2000  tiền thưởng đếm tăng dần
//   1400 – …     mục tiêu phụ tích lần lượt
//   sau cùng     các nút hiện ra (Màn tiếp theo ở cuối)
// Tổng ≲ 2,5 s (chưa tính hệ số Motion.slowdown). Chạm vào bảng: hiện ngay.
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import '../theme/motion.dart';
import '../theme/western_hud_widgets.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';
import 'menu_screens.dart';

/// Mốc thời gian (mili giây ảo, trước khi nhân [Motion.slowdown]).
class ResultTimeline {
  const ResultTimeline({required this.passed, required this.quests});
  final bool passed;
  final int quests;

  static const double stampAt = 250;
  static const double starAt = 600;
  static const double starGap = 250;
  static const double bonusAt = 1100;
  static const double bonusDur = 900;
  static const double questGap = 160;
  static const double actionsDur = 300;

  double get questAt => passed ? 1400 : 1000;
  double get actionsAt => math.max(1300.0, questAt + quests * questGap + 200.0);
  double get total => actionsAt + actionsDur;
}

class ResultPanel extends StatefulWidget {
  const ResultPanel({super.key, required this.game, required this.outcome});
  final GameViewModel game;
  final Outcome outcome;

  @override
  State<ResultPanel> createState() => ResultPanelState();
}

class ResultPanelState extends State<ResultPanel>
    with TickerProviderStateMixin {
  late final ResultTimeline _tl = ResultTimeline(
    passed: widget.outcome.passed,
    quests: widget.outcome.quests.length,
  );
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: Motion.scaled(Motion.panel),
  )..forward();
  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: Motion.scaled(Motion.panelOut),
  );
  late final AnimationController _seq = AnimationController(
    vsync: this,
    duration: Motion.scaled(Duration(milliseconds: _tl.total.round())),
  );

  bool _skipped = false;
  bool _leaving = false;
  int _cueStars = 0;
  bool _cueStamp = false;

  /// Mili giây ảo đã chạy của chuỗi hoạt cảnh.
  double get _ms => _seq.value * _tl.total;

  double _seg(double start, double dur) =>
      ((_ms - start) / dur).clamp(0.0, 1.0).toDouble();

  bool get done => _seq.value >= 1.0;

  @override
  void initState() {
    super.initState();
    _seq.addListener(_cues);
    _seq.forward();
  }

  /// Âm thanh sẵn có, đúng nhịp hoạt cảnh (im lặng khi bỏ qua).
  void _cues() {
    if (_skipped) return;
    final sfx = widget.game.sfx;
    if (!_cueStamp &&
        _ms >=
            ResultTimeline.stampAt + Motion.resultStamp.inMilliseconds * 0.55) {
      _cueStamp = true;
      if (widget.outcome.passed) sfx.hammer();
    }
    while (_cueStars < widget.outcome.stars &&
        _ms >=
            ResultTimeline.starAt +
                ResultTimeline.starGap * _cueStars +
                Motion.starReveal.inMilliseconds * 0.55) {
      sfx.star(_cueStars);
      _cueStars++;
    }
  }

  void _skip() {
    if (_skipped || done) return;
    setState(() => _skipped = true);
    _seq.value = 1.0;
  }

  /// Cuộn bảng đi rồi mới thực hiện [action] (không nhảy cảnh đột ngột).
  void _leave(VoidCallback action) {
    if (_leaving) return;
    _leaving = true;
    _skip();
    _exit.forward().whenComplete(() {
      if (mounted) action();
    });
  }

  @override
  void dispose() {
    _seq.removeListener(_cues);
    _enter.dispose();
    _exit.dispose();
    _seq.dispose();
    super.dispose();
  }

  // ---- Các phần tử hoạt cảnh ----

  Widget _stamp(Outcome outcome) {
    final p = _seg(
      ResultTimeline.stampAt,
      Motion.resultStamp.inMilliseconds.toDouble(),
    );
    if (p <= 0.0) return const SizedBox.shrink();
    final drop = Curves.easeInCubic.transform((p / 0.55).clamp(0.0, 1.0));
    final u = ((p - 0.55) / 0.45).clamp(0.0, 1.0);
    final squash = p < 0.55
        ? 0.0
        : 0.10 * math.sin(u * math.pi) * (1.0 - u * 0.5);
    final scale = 1.0 + (2.8 - 1.0) * (1.0 - drop) - squash;
    final wobble = p < 0.55 ? 0.0 : 3.0 * math.sin(u * 16.0) * (1.0 - u);
    final rot = (-9.0 - (1.0 - drop) * 14.0 + wobble) * math.pi / 180.0;
    return Opacity(
      opacity: (p * 4.0).clamp(0.0, 0.94),
      child: Transform.rotate(
        angle: rot,
        child: Transform.scale(
          scale: scale,
          child: InkStamp(
            text: outcome.passed ? 'THÀNH CÔNG' : 'THẤT BẠI',
            color: outcome.passed
                ? const Color(0xFFB3261E)
                : const Color(0xFF3B2A1E),
            fontSize: 18,
          ),
        ),
      ),
    );
  }

  /// Rung nhẹ cả bảng lúc dấu đóng xuống.
  Offset _shake() {
    final p = _seg(
      ResultTimeline.stampAt,
      Motion.resultStamp.inMilliseconds.toDouble(),
    );
    if (p < 0.55 || p >= 1.0) return Offset.zero;
    final u = (p - 0.55) / 0.45;
    final a = 4.0 * (1.0 - u);
    return Offset(math.sin(u * 34.0) * a, math.cos(u * 27.0) * a * 0.5);
  }

  Widget _star(int i) {
    final p = _seg(
      ResultTimeline.starAt + ResultTimeline.starGap * i,
      Motion.starReveal.inMilliseconds.toDouble(),
    );
    final awarded = i < widget.outcome.stars;
    final off = Transform.scale(
      scale: 0.78,
      child: const SheriffStar(size: 36, on: false, off: Color(0x33000000)),
    );
    if (!awarded || p <= 0.0) return off;
    final drop = Curves.easeInCubic.transform((p / 0.6).clamp(0.0, 1.0));
    final bounce = p < 0.6 ? 0.0 : math.sin((p - 0.6) / 0.4 * math.pi) * 0.12;
    final scale = 2.4 + (1.0 - 2.4) * drop - bounce;
    final tilt =
        (i.isEven ? -10.0 : 8.0) * (0.4 + 0.6 * drop) * math.pi / 180.0;
    final glint = p > 0.6 ? ((p - 0.6) / 0.4) : 0.0;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        off,
        if (glint > 0.0 && glint < 1.0)
          IgnorePointer(
            child: Opacity(
              opacity: (1.0 - glint) * 0.8,
              child: Container(
                width: 20 + 34 * glint,
                height: 20 + 34 * glint,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: kGold, width: 2.0),
                ),
              ),
            ),
          ),
        Opacity(
          opacity: (p * 4.0).clamp(0.0, 1.0),
          child: Transform.rotate(
            angle: tilt,
            child: Transform.scale(
              scale: scale,
              child: const SheriffStar(size: 36),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final outcome = widget.outcome;
    final next = game.nextLevel;
    final revealed =
        outcome.passed || game.store.progress(game.level.id).isCompleted;
    final highlight = outcome.passed ? kGo : kDanger;

    Widget panelBody() => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _skip,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: ParchmentBox(
          rivets: true,
          step: 6.0,
          tear: 1.2,
          seed: 21,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Eyebrow(
                            outcome.record
                                ? 'HỢP ĐỒNG ${levelTag(game.level)} · Kỷ lục mới'
                                : 'HỢP ĐỒNG ${levelTag(game.level)}',
                            color: outcome.record ? kDanger : kMute,
                          ),
                          WesternHeading(
                            outcome.passed ? 'Qua cầu rồi!' : 'Chưa qua cầu',
                            color: kInk,
                            size: 25,
                            maxLines: 1,
                          ),
                        ],
                      ),
                    ),
                    _stamp(outcome),
                  ],
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.all(2),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 91,
                          child: _scoreCard(outcome, highlight),
                        ),
                        if (outcome.quests.isNotEmpty) ...[
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 134,
                            child: _questCard(outcome, revealed),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _actions(outcome, next),
              ],
            ),
          ),
        ),
      ),
    );

    return AnimatedBuilder(
      animation: Listenable.merge([_enter, _exit, _seq]),
      builder: (context, _) {
        final inT = Curves.easeOutCubic.transform(_enter.value);
        final outT = Curves.easeInCubic.transform(_exit.value);
        final reveal = inT * (1.0 - outT);
        final shake = _shake();
        return WesternScrim(
          opacity: reveal,
          child: Opacity(
            opacity: reveal.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: shake + Offset(0, (1.0 - inT) * 28.0 + outT * 26.0),
              child: panelBody(),
            ),
          ),
        );
      },
    );
  }

  Widget _scoreCard(Outcome outcome, Color highlight) {
    final game = widget.game;
    final costP = Curves.easeOutCubic.transform(_seg(300, 700));
    final shownCost = (outcome.cost * costP).round();
    final bonus = math.max(0, game.level.budget - outcome.cost);
    final bonusP = _seg(ResultTimeline.bonusAt, ResultTimeline.bonusDur);
    final shownBonus = (bonus * Curves.easeOutCubic.transform(bonusP)).round();
    final bonusFade = _seg(ResultTimeline.bonusAt - 150, 250);
    return Container(
      decoration: BoxDecoration(
        color: kRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kRule),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: EdgeInsets.only(right: i < 2 ? 4 : 0),
                  child: _star(i),
                ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '\$$shownCost',
                style: const TextStyle(
                  color: kInk,
                  fontFamily: 'RokkittSlab',
                  fontSize: 20,
                  height: 26 / 20,
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: WesternLabel(
                  '/ \$${game.level.budget}',
                  color: kMute,
                  size: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          WesternProgress(
            fraction: ((outcome.cost / math.max(1, game.level.budget)) * costP)
                .clamp(0.0, 1.0),
            track: const Color(0x33000000),
            fill: highlight,
          ),
          if (outcome.passed) ...[
            const SizedBox(height: 6),
            Opacity(
              opacity: bonusFade,
              child: Container(
                key: const ValueKey<String>('result-bonus'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0x33F0BD6E),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: kGold.withValues(alpha: 0.7)),
                ),
                child: Row(
                  children: [
                    Transform.scale(
                      scale:
                          1.0 +
                          0.18 *
                              math.sin(bonusP * math.pi * 6.0).abs() *
                              (bonusP > 0.0 && bonusP < 1.0 ? 1.0 : 0.0),
                      child: const CoinIcon(size: 20),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: WesternLabel(
                          'Tiền thưởng \$$shownBonus',
                          color: kAmber,
                          size: 14,
                          bold: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 7),
          Row(
            children: [
              const WesternIcon(
                icon: WesternIconId.speed,
                label: 'Ứng suất đỉnh',
                size: 16,
                tint: kMute,
              ),
              const SizedBox(width: 5),
              WesternLabel(
                '${(outcome.peakStress * 100).round()}%',
                color: kMute,
                size: 12,
              ),
              if (outcome.passed && outcome.broken > 0) ...[
                const SizedBox(width: 5),
                WesternLabel(
                  '· Gãy ${outcome.broken}',
                  color: kDanger,
                  size: 12,
                ),
              ],
            ],
          ),
          if (!outcome.passed && outcome.reason != null) ...[
            const SizedBox(height: 6),
            WesternLabel(outcome.reason!, color: kDanger, size: 12),
          ],
        ],
      ),
    );
  }

  Widget _questCard(Outcome outcome, bool revealed) {
    final tl = _tl;
    return Container(
      decoration: BoxDecoration(
        color: kRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kRule),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Eyebrow(
            'Mục tiêu phụ · ${outcome.quests.where((q) => q.done).length}/${outcome.quests.length}',
          ),
          const SizedBox(height: 2),
          for (var qi = 0; qi < outcome.quests.length; qi++)
            Builder(
              builder: (context) {
                final res = outcome.quests[qi];
                final p = _seg(tl.questAt + qi * ResultTimeline.questGap, 260);
                final ticked = res.done && p >= 0.5;
                final visible = revealed || res.done;
                final detail = switch (res.measured) {
                  null => null,
                  final amount => switch (res.quest.type) {
                    QuestType.finishWithin => '${amount.toStringAsFixed(1)} s',
                    QuestType.buildHeight => '${amount.toStringAsFixed(1)} ô',
                    QuestType.peakStressAtMost ||
                    QuestType.collapseAtLeast => '${(amount * 100).round()}%',
                    QuestType.onlyMaterials => null,
                  },
                };
                return Opacity(
                  opacity: 0.35 + 0.65 * p,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 28),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Transform.scale(
                            scale: ticked && p < 1.0
                                ? 1.0 + 0.4 * math.sin(p * math.pi)
                                : 1.0,
                            child: WesternIcon(
                              icon: ticked
                                  ? WesternIconId.checkBox
                                  : WesternIconId.checkBoxOutlineBlank,
                              label: res.done ? 'Đã đạt' : 'Chưa đạt',
                              size: 18,
                              tint: ticked ? kGo : kMute,
                            ),
                          ),
                          const SizedBox(width: 5),
                          WesternIcon(
                            icon: visible
                                ? questIcon(res.quest.type)
                                : WesternIconId.lock,
                            size: 15,
                            tint: res.done ? kGo : kMute,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: WesternLabel(
                              visible
                                  ? compactQuest(res.quest)
                                  : 'Mở khi qua màn',
                              color: kInk,
                              size: 12,
                            ),
                          ),
                          if (visible && detail != null) ...[
                            const SizedBox(width: 6),
                            WesternLabel(
                              detail,
                              color: kMute,
                              size: 12,
                              bold: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _actions(Outcome outcome, Level? next) {
    final game = widget.game;
    final p = _seg(_tl.actionsAt, ResultTimeline.actionsDur);
    return Opacity(
      opacity: Curves.easeOut.transform(p),
      child: Transform.translate(
        offset: Offset(0, (1.0 - p) * 10.0),
        child: IgnorePointer(
          ignoring: p < 0.5 || _leaving,
          child: Wrap(
            key: const ValueKey<String>('result-actions'),
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              WesternChip(
                text: 'Bản đồ',
                // Rèm saloon (menu <-> bản đồ) lo phần chuyển cảnh.
                onClick: () => game.goTo(AppScreen.map),
                icon: WesternIconId.map,
                fill: kCommand,
                textSize: 13,
              ),
              if (game.replay.length > 1)
                WesternChip(
                  text: 'Xem lại',
                  fill: kCommand,
                  onClick: () => _leave(() => game.inspectingReplay = true),
                  icon: WesternIconId.movie,
                  iconLabel: 'Xem lại',
                  textSize: 13,
                ),
              if (outcome.passed)
                WesternChip(
                  fill: kCommand,
                  text: 'Sửa cầu',
                  onClick: () => _leave(game.stopTest),
                  icon: WesternIconId.build,
                  textSize: 13,
                )
              else
                WesternChip(
                  fill: kCommand,
                  text: 'Chạy lại',
                  onClick: () => _leave(game.runTest),
                  icon: WesternIconId.replay,
                  textSize: 13,
                ),
              if (outcome.passed && next != null)
                WesternChip(
                  text: 'Màn tiếp theo',
                  // Cửa saloon đóng lên trên bảng, nên không cần cuộn bảng.
                  onClick: () => game.play(next),
                  icon: WesternIconId.skipNext,
                  color: kInk,
                  fill: kActionGold,
                  textSize: 14,
                )
              else if (outcome.passed)
                WesternChip(
                  text: 'Chạy lại',
                  fill: kActionGold,
                  onClick: () => _leave(game.runTest),
                  icon: WesternIconId.replay,
                  textSize: 14,
                )
              else
                WesternChip(
                  text: 'Thử lại',
                  fill: kActionGold,
                  onClick: () => _leave(game.fixWeakBeam),
                  icon: WesternIconId.build,
                  textSize: 14,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
