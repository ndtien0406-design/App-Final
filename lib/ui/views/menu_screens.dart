// Main menu, level map, briefings, and settings.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import '../../data/achievements.dart';
import '../../data/audio_service.dart';
import '../../data/store.dart';
import '../../scene/quality.dart';
import '../../scene/river_map.dart';
import '../theme/motion.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';
import 'input_fields.dart';
import 'paper_roll.dart';
import 'progress_screens.dart';

class WorldInfo {
  const WorldInfo(this.number, this.name, this.levels);
  final int number;
  final String name;
  final List<Level> levels;
}

final List<WorldInfo> kWorlds = [
  WorldInfo(1, 'Hẻm Đá Đỏ', Levels.all.where((l) => l.id <= 6).toList()),
  WorldInfo(2, 'Đèo Tuyết', Levels.all.where((l) => l.id > 6).toList()),
].where((w) => w.levels.isNotEmpty).toList();

WorldInfo? worldOf(Level level) {
  for (final w in kWorlds) {
    if (w.levels.any((l) => l.id == level.id)) return w;
  }
  return null;
}

String levelTag(Level level) =>
    level.isCustom ? 'Màn tự tạo' : 'Màn ${level.id}';

WesternIconId questIcon(QuestType type) => switch (type) {
  QuestType.finishWithin => WesternIconId.timer,
  QuestType.peakStressAtMost => WesternIconId.speed,
  QuestType.onlyMaterials => WesternIconId.layers,
  QuestType.buildHeight => WesternIconId.height,
  QuestType.collapseAtLeast => WesternIconId.warning,
};

String compactQuest(SideQuest quest) => switch (quest.type) {
  QuestType.finishWithin =>
    'Qua trong ${_trimZero(quest.target).replaceAll('.', ',')} s',
  QuestType.peakStressAtMost =>
    'Ứng suất tối đa ${(quest.target * 100).round()}%',
  QuestType.onlyMaterials => quest.title,
  QuestType.buildHeight => 'Giàn cao từ ${quest.target.round()} ô',
  QuestType.collapseAtLeast =>
    'Làm sập ít nhất ${(quest.target * 100).round()}% cầu',
};

String _trimZero(double v) {
  final s = v.toString();
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// Thành phần [index] (trong [count]) hiện lần lượt: [progress] là tỉ lệ 0..1
/// của cả cụm (xem `Motion.itemProgress`: mỗi phần tử trễ `Motion.stagger`).
Widget _enterTransition({
  required double progress,
  required int index,
  int count = _kMenuItems,
  double distance = 18.0,
  required Widget child,
}) {
  final t = Curves.easeOutCubic.transform(
    Motion.itemProgress(progress, index, count),
  );
  return Opacity(
    opacity: t,
    child: Transform.translate(
      offset: Offset(0, (1.0 - t) * distance),
      child: child,
    ),
  );
}

/// Số thành phần hiện lần lượt ở menu chính (biển, Chơi tiếp, 5 nút hàng dưới).
const int _kMenuItems = 7;

/// Bản đồ: thanh trên cùng rồi tới tấm bản đồ kho báu.
const int _kMapItems = 3;

class QuestLine extends StatelessWidget {
  const QuestLine({super.key, required this.title, required this.done});
  final String title;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        WesternIcon(
          icon: done
              ? WesternIconId.checkBox
              : WesternIconId.checkBoxOutlineBlank,
          label: done ? 'Đã đạt' : 'Chưa đạt',
          size: 17,
          tint: done ? kGo : kMute,
        ),
        const SizedBox(width: 6),
        Expanded(child: WesternLabel(title, color: kInk, size: 11)),
      ],
    );
  }
}

// ---- Main Menu ----
class MainMenuScreen extends StatefulWidget {
  const MainMenuScreen({super.key, required this.game});
  final GameViewModel game;

  @override
  State<MainMenuScreen> createState() => _MainMenuScreenState();
}

class _MainMenuScreenState extends State<MainMenuScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _appear = AnimationController(
    vsync: this,
    duration: Motion.staggerSpan(_kMenuItems),
  );
  ProgressSection? _section;

  @override
  void initState() {
    super.initState();
    // Lần mở app đầu: màn khởi động còn che kín thì đợi nó mờ đi mới cho biển
    // và các nút hiện lần lượt, để người chơi nhìn thấy.
    if (WesternSplash.covering.value) {
      WesternSplash.covering.addListener(_startAppear);
    } else {
      _appear.forward();
    }
  }

  void _startAppear() {
    if (WesternSplash.covering.value) return;
    WesternSplash.covering.removeListener(_startAppear);
    if (mounted) _appear.forward();
  }

  @override
  void dispose() {
    WesternSplash.covering.removeListener(_startAppear);
    _appear.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final earned = Levels.all.fold<int>(
      0,
      (sum, l) => sum + game.store.progress(l.id).starsEarned,
    );
    final hasDraft = game.store.progress(game.level.id).savedBeams.isNotEmpty;
    final achievements = AchievementService.forStore(game.store);

    return AnimatedBuilder(
      animation: _appear,
      builder: (context, _) {
        final p = _appear.value;
        final signT = Curves.easeOutCubic.transform(
          Motion.itemProgress(p, 0, _kMenuItems),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            const IgnorePointer(
              child: CustomPaint(painter: DuskOverlayPainter()),
            ),
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Color(0xA6140F0B),
                      Color(0x4D140F0B),
                      Color(0x00000000),
                    ],
                    stops: [0.0, 0.45, 0.70],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: Space.m,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: Space.s),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 352),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Biển hiệu treo
                            Opacity(
                              opacity: signT,
                              child: Transform.translate(
                                offset: Offset(0, (1.0 - signT) * -40.0),
                                child: Transform.rotate(
                                  // Biển treo đung đưa tắt dần khi hạ xuống.
                                  angle:
                                      (1.0 - signT) *
                                      -6.0 *
                                      math.cos(signT * 3.0 * math.pi) *
                                      math.pi /
                                      180.0,
                                  alignment: Alignment.topCenter,
                                  child: RepaintBoundary(child: WantedPoster(
                                    title: 'TRUY NÃ',
                                    seed: 2,
                                    tilt: -0.018,
                                    titleSize: 22,
                                    reward:
                                        'Tiền thưởng \$${game.level.budget}',
                                    padding: const EdgeInsets.fromLTRB(
                                      18,
                                      10,
                                      18,
                                      12,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: ListenableBuilder(
                                                listenable: achievements,
                                                builder: (context, _) =>
                                                    RankChip(
                                                      service: achievements,
                                                      badgeSize: 30,
                                                      dark: false,
                                                      showProgress: false,
                                                    ),
                                              ),
                                            ),
                                            const SheriffStar(size: 20),
                                            const SizedBox(width: 2),
                                            WesternLabel(
                                              '$earned/${Levels.all.length * 3}',
                                              color: kInk,
                                              size: 12,
                                              bold: true,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        const WesternHeading(
                                          'XƯỞNG CẦU',
                                          color: kInk,
                                          size: 38,
                                          maxLines: 1,
                                          align: TextAlign.center,
                                        ),
                                        const SizedBox(height: 2),
                                        Row(
                                          children: [
                                            const WesternIcon(
                                              icon: WesternIconId.place,
                                              size: 16,
                                              tint: kBurn,
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                'Nhiệm vụ: ${game.level.title}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: kInk,
                                                  fontFamily: 'RokkittBody',
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14,
                                                  height: 19 / 14,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  )),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            _enterTransition(
                              progress: p,
                              index: 1,
                              child: PrimaryButton(
                                text: 'Chơi tiếp',
                                onClick: () => game.play(game.level),
                                icon: WesternIconId.playArrow,
                                height: 60,
                                detail:
                                    '${levelTag(game.level)} · ${game.level.title}',
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                                children: [
                                  Expanded(
                                    child: _enterTransition(
                                      progress: p,
                                      index: 2,
                                      child: SecondaryButton(
                                        text: 'Chọn màn',
                                        onClick: () => game.goTo(AppScreen.map),
                                        icon: WesternIconId.map,
                                        dark: true,
                                      ),
                                    ),
                                  ),
                                  if (hasDraft) ...[
                                    const SizedBox(width: Space.s),
                                    _enterTransition(
                                      progress: p,
                                      index: 3,
                                      child: SquareButton(
                                        icon: WesternIconId.edit,
                                        label: 'Tiếp tục bản nháp',
                                        onClick: () => game.play(
                                          game.level,
                                          showIntro: false,
                                          resumeDraft: true,
                                        ),
                                        skin: SkinKind.leather,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: Space.s),
                                  _enterTransition(
                                    progress: p,
                                    index: 4,
                                    child: ListenableBuilder(
                                    listenable: achievements,
                                    builder: (context, _) => Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        SquareButton(
                                          icon: WesternIconId.emojiEvents,
                                          label: 'Sổ thành tích',
                                          onClick: () => setState(
                                            () => _section =
                                                ProgressSection.ledger,
                                          ),
                                          skin: SkinKind.leather,
                                        ),
                                        if (achievements.unseenCount > 0)
                                          Positioned(
                                            right: -5,
                                            top: -7,
                                            child: _NewDot(
                                              achievements.unseenCount,
                                            ),
                                          ),
                                      ],
                                    ),
                                    ),
                                  ),
                                  const SizedBox(width: Space.s),
                                  _enterTransition(
                                    progress: p,
                                    index: 5,
                                    child: SquareButton(
                                      icon: WesternIconId.barChart,
                                      label: 'Hồ sơ',
                                      onClick: () => setState(
                                        () => _section = ProgressSection.profile,
                                      ),
                                      skin: SkinKind.leather,
                                    ),
                                  ),
                                  const SizedBox(width: Space.s),
                                  _enterTransition(
                                    progress: p,
                                    index: 6,
                                    child: SquareButton(
                                      icon: WesternIconId.settings,
                                      label: 'Cài đặt',
                                      onClick: () =>
                                          game.panel = AppPanel.settings,
                                      skin: SkinKind.leather,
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
            if (_section != null)
              Positioned.fill(
                child: ProgressOverlay(
                  game: game,
                  section: _section!,
                  onSection: (s) => setState(() => _section = s),
                  onClose: () => setState(() => _section = null),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Chấm đỏ báo số huy hiệu mới chưa xem.
class _NewDot extends StatelessWidget {
  const _NewDot(this.count);
  final int count;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: kStampRed,
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: kCream, width: 1.6),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Text(
        count > 9 ? '9+' : '$count',
        style: const TextStyle(
          color: kCream,
          fontFamily: 'RokkittSlab',
          fontSize: 12,
          height: 1.2,
        ),
      ),
    ),
  );
}

// ---- Level Map ----
/// Một tấm bản đồ kho báu chứa cả 10 màn; "Màn tự tạo" là lối vào riêng.
class LevelMapScreen extends StatefulWidget {
  const LevelMapScreen({super.key, required this.game});
  final GameViewModel game;

  @override
  State<LevelMapScreen> createState() => _LevelMapScreenState();
}

class _LevelMapScreenState extends State<LevelMapScreen>
    with SingleTickerProviderStateMixin {
  String? _notice;
  String _lastNotice = '';
  Timer? _noticeTimer;
  bool _showCustom = false;
  ProgressSection? _section;

  late final AnimationController _appear = AnimationController(
    vsync: this,
    duration: Motion.staggerSpan(_kMapItems),
  )..forward();

  void _showLockedNotice(String text) {
    _noticeTimer?.cancel();
    setState(() {
      _notice = text;
      _lastNotice = text;
    });
    _noticeTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) {
        setState(() {
          _notice = null;
        });
      }
    });
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _appear.dispose();
    super.dispose();
  }

  List<MapRegion> get _regions {
    final regions = <MapRegion>[];
    var start = 0;
    for (final w in kWorlds) {
      regions.add(MapRegion(w.name, start, snowy: w.number == 2));
      start += w.levels.length;
    }
    return regions;
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final levels = kWorlds.expand((w) => w.levels).toList();
    final done = levels.where((l) => game.store.progress(l.id).isCompleted);
    final earned = levels.fold<int>(
      0,
      (s, l) => s + game.store.progress(l.id).starsEarned,
    );
    final openCount = levels.where(game.unlocked).length;

    return ColoredBox(
      color: kWoodLo,
      child: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.xl,
                vertical: Space.l,
              ),
              child: AnimatedBuilder(
                animation: _appear,
                builder: (context, _) {
                  final p = _appear.value;
                  return Column(
                    children: [
                      _enterTransition(
                        progress: p,
                        index: 0,
                        count: _kMapItems,
                        distance: -24,
                        child: _MapHeader(
                          game: game,
                          done: done.length,
                          total: levels.length,
                          stars: earned,
                          onCustom: () => setState(() => _showCustom = true),
                          onProfile: () => setState(
                            () => _section = ProgressSection.profile,
                          ),
                        ),
                      ),
                      const SizedBox(height: Space.s),
                      Expanded(
                        child: _enterTransition(
                          progress: p,
                          index: 1,
                          count: _kMapItems,
                          distance: 28,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: DecoratedBox(
                              position: DecorationPosition.foreground,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: kRopeDark, width: 3),
                              ),
                              child: LayoutBuilder(
                                builder: (context, constraints) => _buildMap(
                                  constraints.biggest,
                                  levels,
                                  openCount,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          if (_showCustom)
            _CustomLevelsSheet(
              game: game,
              onClose: () => setState(() => _showCustom = false),
            ),
          if (_section != null)
            Positioned.fill(
              child: ProgressOverlay(
                game: game,
                section: _section!,
                onSection: (s) => setState(() => _section = s),
                onClose: () => setState(() => _section = null),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMap(Size size, List<Level> levels, int openCount) {
    final game = widget.game;
    final lay = TreasureMapLayout(size, levels.length);
    const w = TreasureMapLayout.stationWidth;
    const h = TreasureMapLayout.stationHeight;
    const cy = TreasureMapLayout.badgeCenter;
    return Stack(
      fit: StackFit.expand,
      children: [
        RiverMapWidget(
          count: levels.length,
          regions: _regions,
          openCount: openCount,
        ),
        Positioned.fromRect(
          rect: lay.poster,
          child: Align(
            alignment: Alignment.topCenter,
            child: _MapPoster(game: game, level: game.level),
          ),
        ),
        for (var i = 0; i < levels.length; i++)
          Positioned(
            left: lay.nodes[i].dx - w / 2,
            top: lay.nodes[i].dy - cy,
            width: w,
            height: h,
            child: Transform.scale(
              scale: lay.scale,
              alignment: Alignment(0, -1 + 2 * cy / h),
              child: _StationWidget(
                game: game,
                level: levels[i],
                current: levels[i].id == game.level.id,
                onLocked: _showLockedNotice,
              ),
            ),
          ),
        Positioned(
          left: lay.columnWidth,
          right: 0,
          top: lay.bandTop,
          height: lay.bandBottom - lay.bandTop,
          child: IgnorePointer(
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: _notice != null ? 1.0 : 0.0),
                duration: const Duration(milliseconds: 220),
                curve: Curves.fastOutSlowIn,
                builder: (context, t, child) {
                  if (t <= 0.001) return const SizedBox.shrink();
                  return Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, (1.0 - t) * 10.0),
                      child: child,
                    ),
                  );
                },
                child: PlankBox(
                  fill: kWood,
                  rivets: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.l,
                    vertical: Space.s,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const WesternIcon(
                        icon: WesternIconId.lock,
                        size: 18,
                        tint: kActionGold,
                      ),
                      const SizedBox(width: Space.s),
                      WesternLabel(
                        _lastNotice,
                        color: kCream,
                        size: TypeScale.body,
                        bold: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Thanh trên cùng: quay lại, biển "Chọn màn", tiến độ tổng, lối vào màn tự tạo.
class _MapHeader extends StatelessWidget {
  const _MapHeader({
    required this.game,
    required this.done,
    required this.total,
    required this.stars,
    required this.onCustom,
    required this.onProfile,
  });

  final GameViewModel game;
  final int done;
  final int total;
  final int stars;
  final VoidCallback onCustom;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    return WorkshopSurface(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.s,
        vertical: Space.s,
      ),
      child: Row(
        children: [
          SquareButton(
            icon: WesternIconId.arrowBack,
            label: 'Menu chính',
            onClick: () => game.goTo(AppScreen.menu),
            skin: SkinKind.wood,
          ),
          const SizedBox(width: Space.m),
          const WoodSign(
            text: 'Chọn màn',
            size: 20,
            seed: 4,
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 3),
          ),
          const SizedBox(width: Space.m),
          ListenableBuilder(
            listenable: AchievementService.forStore(game.store),
            builder: (context, _) => RankChip(
              service: AchievementService.forStore(game.store),
              onTap: onProfile,
              badgeSize: 36,
            ),
          ),
          const Spacer(),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  WesternLabel(
                    '$done/$total màn đã qua',
                    color: kCommandMute,
                    size: 14,
                    bold: true,
                  ),
                  const SizedBox(width: Space.l),
                  const SheriffStar(size: 22),
                  const SizedBox(width: 6),
                  Text(
                    '$stars/${total * 3}',
                    style: const TextStyle(
                      color: kActionGold,
                      fontFamily: 'RokkittBody',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: Space.l),
          SecondaryButton(
            text: 'Màn tự tạo',
            icon: WesternIconId.build,
            dark: true,
            onClick: onCustom,
          ),
        ],
      ),
    );
  }
}

/// Thẻ truy nã chi tiết của màn đang chọn, ghim ở cột trái của bản đồ:
/// sao, kỷ lục chi phí/ứng suất và các mục tiêu phụ đã đạt.
class _MapPoster extends StatelessWidget {
  const _MapPoster({required this.game, required this.level});
  final GameViewModel game;
  final Level level;

  @override
  Widget build(BuildContext context) {
    final open = game.unlocked(level);
    final store = game.store;
    final record = store.progress(level.id);
    final status = !open
        ? 'ĐANG KHÓA'
        : record.isCompleted
        ? 'ĐÃ BẮT'
        : 'CHƯA BẮT';
    final stress = store.lowestStress(level.id);
    final doneQuests = store.quests(level.id);
    final showRecords = open && record.isCompleted;
    const small = TextStyle(
      color: kInk,
      fontFamily: 'RokkittBody',
      fontWeight: FontWeight.w700,
      fontSize: 11.5,
      height: 1.25,
    );
    return Semantics(
      button: true,
      label:
          '${levelTag(level)}: ${level.title}, thưởng ${level.budget}, '
          '${record.starsEarned} sao, $status',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (open) {
            UiSound.confirm();
            game.play(level);
          } else {
            game.sfx.error();
          }
        },
        child: WantedPoster(
          tilt: -0.02,
          seed: level.id,
          titleSize: 15,
          scorch: false,
          rules: false,
          padding: const EdgeInsets.fromLTRB(11, 7, 11, 8),
          reward: 'Thưởng \$${level.budget}',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                levelTag(level).toUpperCase(),
                maxLines: 1,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: kMute,
                  fontFamily: 'RokkittSlab',
                  fontSize: 10.5,
                  height: 1.15,
                  letterSpacing: 2,
                ),
              ),
              Text(
                level.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kInk,
                  fontFamily: 'RokkittBody',
                  fontSize: 14.5,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    StarsRow(
                      count: record.starsEarned,
                      size: 15,
                      empty: const Color(0x403B2A1E),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      status,
                      maxLines: 1,
                      style: TextStyle(
                        color: record.isCompleted ? kStampRed : kMute,
                        fontFamily: 'RokkittSlab',
                        fontSize: 10.5,
                        height: 1.2,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              if (showRecords) ...[
                _PosterStat(
                  label: 'Chi phí thấp nhất',
                  value: record.lowestCost != null
                      ? formatMoney(record.lowestCost!)
                      : '-',
                  style: small,
                ),
                _PosterStat(
                  label: 'Ứng suất thấp nhất',
                  value: stress != null ? formatStress(stress) : '-',
                  style: small,
                ),
              ] else
                Text(
                  open
                      ? 'Chưa có kỷ lục. Hãy bắt đầu!'
                      : 'Qua màn trước để mở khóa.',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: small.copyWith(
                    color: kMute,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (open && level.sideQuests.isNotEmpty) ...[
                const SizedBox(height: 4),
                for (final q in level.sideQuests)
                  _PosterQuest(
                    text: compactQuest(q),
                    done: doneQuests.contains(q.id),
                    style: small,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PosterStat extends StatelessWidget {
  const _PosterStat({
    required this.label,
    required this.value,
    required this.style,
  });
  final String label;
  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(color: kMute, fontWeight: FontWeight.w600),
        ),
      ),
      Text(value, maxLines: 1, style: style),
    ],
  );
}

class _PosterQuest extends StatelessWidget {
  const _PosterQuest({
    required this.text,
    required this.done,
    required this.style,
  });
  final String text;
  final bool done;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 1),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1.5),
          child: WesternIcon(
            icon: done
                ? WesternIconId.checkBox
                : WesternIconId.checkBoxOutlineBlank,
            size: 12,
            tint: done ? kGo : kMute,
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              text,
              maxLines: 1,
              style: style.copyWith(
                color: done ? kInk : kMute,
                fontWeight: done ? FontWeight.w700 : FontWeight.w600,
                fontSize: 11,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Danh sách màn tự tạo: mở từ nút "Màn tự tạo" trên thanh trên cùng.
class _CustomLevelsSheet extends StatelessWidget {
  const _CustomLevelsSheet({required this.game, required this.onClose});
  final GameViewModel game;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return WesternScrim(
      onDismiss: onClose,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 660,
          maxHeight: math.max(160.0, height - 2 * Space.xl - 16),
        ),
        child: WorkshopSurface(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 6),
                child: Row(
                  children: [
                    const WesternIcon(
                      icon: WesternIconId.build,
                      size: 23,
                      tint: kActionGold,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          WesternLabel(
                            '${game.customLevels.length} màn đã tạo',
                            size: 12,
                            color: kCommandMute,
                          ),
                          const WesternHeading(
                            'Màn của bạn',
                            color: kCream,
                            size: 22,
                          ),
                        ],
                      ),
                    ),
                    SquareButton(
                      icon: WesternIconId.close,
                      label: 'Đóng danh sách',
                      onClick: onClose,
                      tint: kCream,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: WorkshopPaper(
                  padding: EdgeInsets.zero,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      spacing: Space.m,
                      runSpacing: Space.m,
                      children: [
                        for (final level in game.customLevels)
                          SizedBox(
                            width: 150,
                            child: _CustomTile(game: game, level: level),
                          ),
                        SizedBox(
                          width: 150,
                          child: _AddStationWidget(
                            onClick: () {
                              game.editing = null;
                              game.panel = AppPanel.editor;
                            },
                          ),
                        ),
                      ],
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

class _CustomTile extends StatelessWidget {
  const _CustomTile({required this.game, required this.level});
  final GameViewModel game;
  final Level level;

  @override
  Widget build(BuildContext context) {
    final record = game.store.progress(level.id);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            UiSound.confirm();
            game.play(level);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StationBadge(
                level: level,
                open: true,
                current: level.id == game.level.id,
                done: record.isCompleted,
              ),
              const SizedBox(height: 2),
              StarsRow(count: record.starsEarned, size: 14),
              const SizedBox(height: 4),
              AgedPaperBox(
                rivets: false,
                seed: level.id,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: SizedBox(
                  width: double.infinity,
                  child: Text(
                    level.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kInk,
                      fontFamily: 'RokkittBody',
                      fontSize: TypeScale.label,
                      height: 15 / 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.s),
        SizedBox(
          width: double.infinity,
          child: SecondaryButton(
            text: 'Sửa',
            onClick: () {
              game.editing = level;
              game.panel = AppPanel.editor;
            },
            icon: WesternIconId.edit,
            dark: true,
          ),
        ),
      ],
    );
  }
}

/// Huy hiệu số màn: khóa (ổ khóa), mở (dấu X đỏ), đã qua (tem "ĐÃ BẮT").
class _StationBadge extends StatelessWidget {
  const _StationBadge({
    required this.level,
    required this.open,
    required this.current,
    required this.done,
  });

  final Level level;
  final bool open;
  final bool current;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final badgeSize = current ? 50.0 : 44.0;
    final ink = !open ? kCommandMute : (done ? kCream : kInk);
    return SizedBox(
      width: 52,
      height: 52,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          SizedBox(
            width: badgeSize,
            height: badgeSize,
            child: CustomPaint(
              painter: _BadgeCirclePainter(
                open: open,
                done: done,
                current: current,
              ),
              child: Center(
                child: level.isCustom
                    ? WesternIcon(icon: WesternIconId.edit, size: 22, tint: ink)
                    : WesternHeading(
                        '${level.id}',
                        color: ink,
                        size: current ? 24 : 22,
                        maxLines: 1,
                      ),
              ),
            ),
          ),
          if (!open)
            const Positioned(
              right: 0,
              bottom: 0,
              child: WesternIcon(
                icon: WesternIconId.lock,
                size: 18,
                tint: kActionGold,
              ),
            ),
          if (open && !done)
            const Positioned(right: -4, bottom: -4, child: RedXMark(size: 22)),
          if (done) const Positioned(left: 34, top: -2, child: _CaughtStamp()),
        ],
      ),
    );
  }
}

/// Tem "ĐÃ BẮT" nhỏ đóng nghiêng lên huy hiệu màn đã qua.
class _CaughtStamp extends StatelessWidget {
  const _CaughtStamp();

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -0.28,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: kPaperHi.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: kStampRed, width: 1.6),
        ),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          child: Text(
            'ĐÃ BẮT',
            maxLines: 1,
            style: TextStyle(
              color: kStampRed,
              fontFamily: 'RokkittSlab',
              fontSize: 10,
              height: 1.15,
              letterSpacing: 0.8,
            ),
          ),
        ),
      ),
    );
  }
}

class _BadgeCirclePainter extends CustomPainter {
  const _BadgeCirclePainter({
    required this.open,
    required this.done,
    this.current = false,
  });
  final bool open;
  final bool done;
  final bool current;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide / 2;
    if (current) {
      // Màn đang chọn: quầng vàng + vòng sao cảnh sát trưởng.
      canvas.drawCircle(
        c,
        r + 7,
        Paint()
          ..color = kActionGold.withValues(alpha: 0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
      canvas.drawCircle(
        c,
        r + 3.5,
        Paint()
          ..color = kActionGold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6,
      );
    }
    drawSoftShadow(canvas, size, corner: 26.0, depth: 4.0, alpha: 0.45);
    final ring = !open ? const Color(0xFF2A221C) : kBrassLo;
    final top = !open
        ? const Color(0xFF5B5047)
        : (done ? kLeatherHi : kBrassHi);
    final bottom = !open
        ? kLocked
        : (done ? kLeather : const Color(0xFFDDA84F));
    canvas.drawCircle(c, r, Paint()..color = ring);
    final innerRect = Rect.fromCircle(center: c, radius: r - 2.5);
    canvas.drawCircle(
      c,
      r - 2.5,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ).createShader(innerRect),
    );
    canvas.drawCircle(
      c,
      r - 4.5,
      Paint()
        ..color = done
            ? kBrassHi.withValues(alpha: 0.8)
            : const Color(0x33FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _BadgeCirclePainter old) =>
      old.open != open || old.done != done || old.current != current;
}

class _StationWidget extends StatefulWidget {
  const _StationWidget({
    required this.game,
    required this.level,
    required this.current,
    required this.onLocked,
  });

  final GameViewModel game;
  final Level level;
  final bool current;
  final ValueChanged<String> onLocked;

  @override
  State<_StationWidget> createState() => _StationWidgetState();
}

class _StationWidgetState extends State<_StationWidget> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final level = widget.level;
    final open = game.unlocked(level);
    final record = game.store.progress(level.id);
    final lockedText = 'Qua màn ${level.id - 1} để mở';
    final describe = open
        ? '${levelTag(level)}: ${level.title}, ${record.starsEarned} sao'
        : '${levelTag(level)} đang khóa. $lockedText';
    const nameStyle = TextStyle(
      fontFamily: 'RokkittBody',
      fontSize: TypeScale.label,
      height: 14 / 12,
      fontWeight: FontWeight.w700,
    );

    return Semantics(
      label: describe,
      selected: widget.current,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: () {
          if (open) {
            UiSound.confirm();
            game.play(level);
          } else {
            game.sfx.error();
            widget.onLocked(lockedText);
          }
        },
        child: AnimatedScale(
          scale: _pressed ? 0.96 : 1.0,
          duration: const Duration(milliseconds: 110),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StationBadge(
                level: level,
                open: open,
                current: widget.current,
                done: record.isCompleted,
              ),
              const SizedBox(height: 2),
              SizedBox(
                height: 13,
                child: open
                    ? StarsRow(
                        count: record.starsEarned,
                        size: 13,
                        empty: const Color(0x553B2A1E),
                      )
                    : null,
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: 34,
                width: double.infinity,
                child: open
                    ? AgedPaperBox(
                        rivets: false,
                        folds: false,
                        scorch: false,
                        seed: level.id,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        child: Center(
                          child: Text(
                            level.title,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: nameStyle.copyWith(color: kInk),
                          ),
                        ),
                      )
                    : PlankBox(
                        fill: kLocked,
                        rivets: false,
                        corner: 8.0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        child: Center(
                          child: Text(
                            level.title,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: nameStyle.copyWith(color: kCommandMute),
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

class _AddStationWidget extends StatefulWidget {
  const _AddStationWidget({required this.onClick});
  final VoidCallback onClick;

  @override
  State<_AddStationWidget> createState() => _AddStationWidgetState();
}

class _AddStationWidgetState extends State<_AddStationWidget> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        UiSound.tap();
        widget.onClick();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 60,
              height: 60,
              child: Center(
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: CustomPaint(
                    painter: const _BadgeCirclePainter(open: true, done: false),
                    child: const Center(
                      child: WesternIcon(
                        icon: WesternIconId.add,
                        label: 'Tạo màn mới',
                        size: 26,
                        tint: kInk,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: SizedBox(
                width: double.infinity,
                child: ParchmentBox(
                  rivets: false,
                  step: 5.0,
                  tear: 1.2,
                  seed: 9,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 10,
                  ),
                  child: const Text(
                    'Tạo màn mới',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: kInk,
                      fontFamily: 'RokkittBody',
                      fontSize: TypeScale.label,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- WANTED Intro Card ----
List<BridgeMaterial> _unlockedHere(Level level) {
  final i = Levels.all.indexWhere((l) => l.id == level.id);
  if (i <= 0) return const [];
  final prev = Levels.all[i - 1].allowedMaterials.toSet();
  return level.allowedMaterials.where((m) => !prev.contains(m)).toList();
}

class IntroCard extends StatelessWidget {
  const IntroCard({super.key, required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    final level = game.level;
    final record = game.store.progress(level.id);
    final (left, right) = Lattice.span(level);
    final span = _trimZero(right - left).replaceAll('.', ',');
    final wName = worldOf(level)?.name;
    final eyebrow = [levelTag(level), if (wName != null) wName].join(' · ');

    final mission = _BriefingSection(
      child: _IntroMission(game: game, span: span),
    );
    final goals = _BriefingSection(
      child: _IntroGoals(
        game: game,
        cleared: record.isCompleted,
        record: record.lowestCost,
      ),
    );
    final modeTitle = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const WesternLabel('Chế độ chơi', size: 16, bold: true),
        WesternLabel(game.buildMode.explanation, color: kMute, size: 13),
      ],
    );
    return WesternScrim(
      child: PaperRoll(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660),
          child: WorkshopSurface(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetHeader(
                  title: level.title,
                  eyebrow: eyebrow,
                  icon: WesternIconId.listAlt,
                ),
                Flexible(
                  child: WorkshopPaper(
                    padding: EdgeInsets.zero,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(10),
                      child: LayoutBuilder(
                        builder: (context, constraints) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (constraints.maxWidth >= 460)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: mission),
                                  const SizedBox(width: 8),
                                  Expanded(child: goals),
                                ],
                              )
                            else ...[
                              mission,
                              const SizedBox(height: 8),
                              goals,
                            ],
                            const SizedBox(height: 8),
                            _BriefingSection(
                              child: constraints.maxWidth >= 460
                                  ? Row(
                                      children: [
                                        Expanded(flex: 2, child: modeTitle),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          flex: 3,
                                          child: BuildModeButtons(game: game),
                                        ),
                                      ],
                                    )
                                  : Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        modeTitle,
                                        const SizedBox(height: 4),
                                        BuildModeButtons(game: game),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    WesternChip(
                      text: 'Bản đồ',
                      onClick: () => game.goTo(AppScreen.map),
                      icon: WesternIconId.map,
                      fill: kCommand,
                    ),
                    const Spacer(),
                    WesternChip(
                      text: 'Bắt đầu xây',
                      onClick: () => game.intro = false,
                      icon: WesternIconId.build,
                      fill: kActionGold,
                      textSize: 15,
                    ),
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

class _BriefingSection extends StatelessWidget {
  const _BriefingSection({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: kRaised,
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: kRule),
    ),
    padding: const EdgeInsets.all(9),
    child: child,
  );
}

class _IntroMission extends StatelessWidget {
  const _IntroMission({required this.game, required this.span});
  final GameViewModel game;
  final String span;

  @override
  Widget build(BuildContext context) {
    final level = game.level;
    final rise = level.vehicleStartElevation;
    final startDetail = rise > 0.05
        ? 'Đầu dốc · cao ${rise.toStringAsFixed(1).replaceAll('.', ',')} ô'
        : level.vehicleStartLabel;
    final fresh = _unlockedHere(level);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const WesternHeading('Nhiệm vụ', color: kInk, size: 19),
        const SizedBox(height: 6),
        WesternLabel(
          level.isCustom ? 'Đưa xe sang bờ kia.' : level.subtitle,
          color: kInk,
          size: 15,
          bold: true,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: [
            _IntroFact(
              icon: WesternIconId.localShipping,
              text: level.testVehicle.type.label,
            ),
            _IntroFact(icon: WesternIconId.straighten, text: 'Nhịp $span ô'),
            if (level.boatChallenge?.enabled == true)
              const _IntroFact(
                icon: WesternIconId.directionsBoat,
                text: 'Có tàu',
              ),
          ],
        ),
        const SizedBox(height: 6),
        WesternLabel('Xuất phát: $startDetail', color: kMute, size: 12),
        if (fresh.isNotEmpty) ...[
          const SizedBox(height: 6),
          _IntroFact(
            icon: WesternIconId.lockOpen,
            text: 'Mới: ${fresh.map((m) => m.shortName).join(', ')}',
          ),
        ],
        if (!level.isCustom) ...[
          const SizedBox(height: 6),
          WesternLabel(
            'Độ khó của màn: ${level.difficultyName}',
            color: kMute,
            size: 12,
            bold: true,
          ),
        ],
      ],
    );
  }
}

class _IntroFact extends StatelessWidget {
  const _IntroFact({required this.icon, required this.text});
  final WesternIconId icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        WesternIcon(icon: icon, size: 16, tint: kGo),
        const SizedBox(width: 4),
        WesternLabel(text, color: kInk, size: 12, bold: true),
      ],
    );
  }
}

class _IntroGoals extends StatefulWidget {
  const _IntroGoals({
    required this.game,
    required this.cleared,
    required this.record,
  });

  final GameViewModel game;
  final bool cleared;
  final int? record;

  @override
  State<_IntroGoals> createState() => _IntroGoalsState();
}

class _IntroGoalsState extends State<_IntroGoals> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant _IntroGoals oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.game.level.id != widget.game.level.id) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final level = game.level;
    final limits = level.budgetStarLimits;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const WesternHeading('Mốc sao', color: kInk, size: 19),
        const SizedBox(height: 6),
        const WesternLabel(
          'Chi phí tối đa',
          color: kMute,
          size: 12,
          bold: true,
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: kCream,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: kRule),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            children: [
              for (var i = 0; i < limits.length; i++)
                Expanded(
                  child: Column(
                    children: [
                      StarsRow(count: i + 1, size: 14, empty: kRule),
                      WesternLabel(
                        '\$${limits[i]}',
                        color: kInk,
                        size: 15,
                        bold: true,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (widget.record != null) ...[
          const SizedBox(height: 6),
          _IntroFact(
            icon: WesternIconId.emojiEvents,
            text: 'Kỷ lục \$${widget.record}',
          ),
        ],
        if (level.sideQuests.isNotEmpty) ...[
          const SizedBox(height: 6),
          if (!widget.cleared)
            const WesternLabel(
              'Nhiệm vụ phụ mở sau khi qua màn',
              color: kMute,
              size: 12,
            )
          else ...[
            WesternChip(
              text: _expanded
                  ? 'Ẩn nhiệm vụ phụ'
                  : 'Nhiệm vụ phụ (${level.sideQuests.length})',
              onClick: () => setState(() => _expanded = !_expanded),
              selected: _expanded,
              icon: WesternIconId.listAlt,
            ),
            if (_expanded) ...[
              const SizedBox(height: 6),
              for (final q in level.sideQuests)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: QuestLine(
                    title: compactQuest(q),
                    done: game.store.quests(level.id).contains(q.id),
                  ),
                ),
            ],
          ],
        ],
      ],
    );
  }
}

class BuildModeButtons extends StatelessWidget {
  const BuildModeButtons({super.key, required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < BuildMode.values.length; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(
            child: Builder(
              builder: (context) {
                final mode = BuildMode.values[i];
                final active = mode == game.buildMode;
                return Semantics(
                  selected: active,
                  button: true,
                  child: SkinBox(
                    kind: active ? SkinKind.leather : SkinKind.paper,
                    onTap: () => game.selectBuildMode(mode),
                    minHeight: kTouch,
                    stitch: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 5,
                    ),
                    child: Center(
                      child: Text(
                        mode.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: active ? kCream : kInk,
                          fontFamily: 'RokkittBody',
                          fontSize: 13,
                          height: 16 / 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

// ---- Pause Menu ----
class PauseMenu extends StatefulWidget {
  const PauseMenu({
    super.key,
    required this.game,
    required this.onSplit,
    required this.onClose,
  });
  final GameViewModel game;
  final VoidCallback onSplit;
  final VoidCallback onClose;

  @override
  State<PauseMenu> createState() => _PauseMenuState();
}

enum _PauseSection { files, design, audio }

class _PauseMenuState extends State<PauseMenu> {
  _PauseSection _section = _PauseSection.files;

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final sections = [
      _PauseSection.files,
      if (!game.inOrbit) _PauseSection.design,
      _PauseSection.audio,
    ];
    final active = sections.contains(_section) ? _section : sections.first;
    return WesternSheet(
      title: 'Tạm dừng',
      onClose: widget.onClose,
      maxWidth: 640,
      eyebrow: levelTag(game.level),
      icon: WesternIconId.pause,
      footer: Row(
        children: [
          Expanded(
            child: WesternChip(
              text: 'Bản đồ',
              onClick: () => game.goTo(AppScreen.map),
              fill: kCommand,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: WesternChip(
              text: 'Menu chính',
              onClick: () => game.goTo(AppScreen.menu),
              fill: kCommand,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: WesternChip(
              text: 'Tiếp tục',
              onClick: widget.onClose,
              fill: kActionGold,
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WorkshopTabs(
            labels: [
              for (final section in sections)
                switch (section) {
                  _PauseSection.files => 'Hồ sơ màn',
                  _PauseSection.design => 'Bản vẽ',
                  _PauseSection.audio => 'Âm thanh',
                },
            ],
            selected: sections.indexOf(active),
            onSelect: (index) => setState(() => _section = sections[index]),
          ),
          const SizedBox(height: 10),
          switch (active) {
            _PauseSection.files => _files(game),
            _PauseSection.design => _design(game),
            _PauseSection.audio => Column(
              children: [
                WesternToggle(
                  text: 'Nhạc nền',
                  icon: WesternIconId.musicNote,
                  checked: game.musicOn,
                  onChange: (_) => game.toggleMusic(),
                ),
                const SizedBox(height: 6),
                WesternToggle(
                  text: 'Hiệu ứng',
                  icon: WesternIconId.volumeUp,
                  checked: !game.muted,
                  onChange: (_) => game.toggleMute(),
                ),
                const SizedBox(height: 6),
                WesternToggle(
                  text: 'Rung',
                  icon: WesternIconId.vibration,
                  checked: game.vibration,
                  onChange: (_) => game.toggleVibration(),
                ),
              ],
            ),
          },
        ],
      ),
    );
  }

  Widget _files(GameViewModel game) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 8.0;
      final width = constraints.maxWidth < 360
          ? constraints.maxWidth
          : (constraints.maxWidth - gap) / 2;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final (label, icon, panel) in const [
            ('Vật tư', WesternIconId.listAlt, AppPanel.materials),
            ('Minh chứng', WesternIconId.science, AppPanel.scenarios),
            ('Báo cáo', WesternIconId.barChart, AppPanel.report),
            ('Tạo màn', WesternIconId.add, AppPanel.editor),
          ])
            SizedBox(
              width: width,
              child: SecondaryButton(
                text: label,
                icon: icon,
                trailing: '›',
                onClick: () {
                  if (panel == AppPanel.editor) game.editing = null;
                  game.panel = panel;
                },
              ),
            ),
          if (!game.inOrbit)
            SizedBox(
              width: constraints.maxWidth,
              child: SecondaryButton(
                text: 'Xem lại hướng dẫn',
                icon: WesternIconId.lightbulb,
                trailing: '›',
                onClick: () {
                  game.panel = null;
                  game.tutorial.replay();
                },
              ),
            ),
        ],
      );
    },
  );

  Widget _design(GameViewModel game) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      WesternToggle(
        text: 'Tự đan giàn gỗ',
        checked: game.autoTruss,
        icon: WesternIconId.accountTree,
        onChange: (value) => game.autoTruss = value,
      ),
      const SizedBox(height: 8),
      const WesternLabel('Chế độ chơi', size: 14, bold: true),
      const SizedBox(height: 4),
      BuildModeButtons(game: game),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          WesternChip(
            text: 'Tách khớp',
            icon: WesternIconId.contentCut,
            onClick: () {
              widget.onClose();
              widget.onSplit();
            },
          ),
          WesternChip(
            text: 'Lật đối xứng',
            icon: WesternIconId.flip,
            enabled: game.beams.isNotEmpty,
            onClick: () {
              game.mirror();
              widget.onClose();
            },
          ),
          WesternChip(
            text: 'Xóa hết',
            icon: WesternIconId.deleteSweep,
            enabled: game.beams.isNotEmpty,
            color: kDanger,
            onClick: () {
              game.clearAll();
              widget.onClose();
            },
          ),
        ],
      ),
    ],
  );
}

class _DayTimeButtons extends StatelessWidget {
  const _DayTimeButtons({required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DayTime>(
      valueListenable: DayTimeSettings.current,
      builder: (context, current, _) => HangingSignRow(
        labels: [for (final d in DayTime.values) d.label],
        selected: DayTime.values.indexOf(current),
        fontSize: 12,
        onSelect: (i) {
          store.dayTime = DayTime.values[i];
          DayTimeSettings.current.value = DayTime.values[i];
        },
      ),
    );
  }
}

/// Nhịp chuyển cảnh: Chậm / Vừa / Nhanh (hệ số 1.3 / 1.0 / 0.6 lên mọi thời
/// lượng ở `Motion`). Lưu vào `Store.motionSpeed`, áp dụng ngay.
class _MotionPaceButtons extends StatelessWidget {
  const _MotionPaceButtons({required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: Motion.slowdown,
      builder: (context, factor, _) => HangingSignRow(
        labels: [for (final p in MotionPace.values) p.label],
        selected: MotionPace.values.indexOf(MotionPace.nearest(factor)),
        onSelect: (i) {
          final pace = MotionPace.values[i];
          store.motionSpeed = pace;
          pace.apply();
        },
      ),
    );
  }
}

class _QualityButtons extends StatelessWidget {
  const _QualityButtons({required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SceneQuality>(
      valueListenable: SceneQualitySettings.current,
      builder: (context, current, _) => HangingSignRow(
        labels: [for (final q in SceneQuality.values) q.label],
        selected: SceneQuality.values.indexOf(current),
        onSelect: (i) {
          final q = SceneQuality.values[i];
          store.sceneQuality = q;
          SceneQualitySettings.set(q);
        },
      ),
    );
  }
}

// ---- Settings Sheet ----
/// Bảng thông báo Viễn Tây: bảng gỗ đóng đinh, tờ hợp đồng cũ ghim lên, cần
/// gạt đồng thau, thước gỗ đo âm lượng, biển gỗ treo dây thừng. Không có
/// đường kẻ ngang nào.
class SettingsSheet extends StatelessWidget {
  const SettingsSheet({super.key, required this.game, required this.onClose});

  final GameViewModel game;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return WesternScrim(
      onDismiss: onClose,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: SettingsBoard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 10),
                child: Row(
                  children: [
                    const Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: CarvedTitle(
                          title: 'Cài đặt',
                          eyebrow: 'Bảng thông báo',
                        ),
                      ),
                    ),
                    SquareButton(
                      icon: WesternIconId.close,
                      label: 'Đóng',
                      onClick: onClose,
                      tint: kCream,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ContractPaper(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 22, 18, 16),
                    child: _SettingsBody(game: game),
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

class _SettingsBody extends StatelessWidget {
  const _SettingsBody({required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 11,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Eyebrow('Âm thanh'),
                  const SizedBox(height: 4),
                  _VolumeRow(
                    label: 'Nhạc nền',
                    icon: WesternIconId.musicNote,
                    iconOff: WesternIconId.musicOff,
                    on: game.musicOn,
                    volume: game.musicVolume,
                    onToggle: game.toggleMusic,
                    onVolume: game.setMusicVolume,
                  ),
                  const SizedBox(height: 4),
                  _VolumeRow(
                    label: 'Hiệu ứng',
                    icon: WesternIconId.volumeUp,
                    iconOff: WesternIconId.volumeOff,
                    on: !game.muted,
                    volume: game.sfxVolume,
                    onToggle: game.toggleMute,
                    onVolume: game.setSfxVolume,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.xl),
            Expanded(
              flex: 9,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Eyebrow('Cảm ứng'),
                  const SizedBox(height: 4),
                  LeverToggle(
                    text: 'Rung',
                    checked: game.vibration,
                    icon: WesternIconId.vibration,
                    onChange: (_) => game.toggleVibration(),
                  ),
                  const SizedBox(height: 8),
                  const Eyebrow('Tiến độ'),
                  const SizedBox(height: 4),
                  LeverToggle(
                    text: 'Mở khóa để thử màn',
                    checked: game.unlockAll,
                    icon: WesternIconId.lockOpen,
                    onChange: game.unlockAllLevels,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 9,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Eyebrow('Đồ họa'),
                  const SizedBox(height: 4),
                  _QualityButtons(store: game.store),
                ],
              ),
            ),
            const SizedBox(width: Space.xl),
            Expanded(
              flex: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Eyebrow('Giờ trong ngày'),
                  const SizedBox(height: 4),
                  _DayTimeButtons(store: game.store),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 9,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Eyebrow('Nhịp chuyển cảnh'),
                  const SizedBox(height: 4),
                  _MotionPaceButtons(store: game.store),
                ],
              ),
            ),
            const SizedBox(width: Space.xl),
            const Expanded(
              flex: 14,
              child: Padding(
                padding: EdgeInsets.only(top: 22),
                child: WesternLabel(
                  'Rèm kéo, bảng trượt chậm hay nhanh tùy cậu.',
                  color: kMute,
                  size: 13,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _ProfileNameField(game: game),
        const SizedBox(height: 12),
        _LocalProfileSettings(game: game),
      ],
    );
  }
}

/// Ô "Tên cậu thợ": lưu vào bảng `settings` (khóa `profile_name`). Kiểm tra
/// ngay khi gõ (rỗng, ngắn/dài, ký tự lạ); nút Lưu tắt khi còn lỗi.
class _ProfileNameField extends StatefulWidget {
  const _ProfileNameField({required this.game});
  final GameViewModel game;

  @override
  State<_ProfileNameField> createState() => _ProfileNameFieldState();
}

class _ProfileNameFieldState extends State<_ProfileNameField> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.game.store.profileName ?? '',
  );
  bool _dirty = false;
  String? _saved;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onText);
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onText);
    _ctrl.dispose();
    super.dispose();
  }

  void _onText() {
    if (!mounted) return;
    setState(() {
      _dirty = true;
      _saved = null;
    });
  }

  String? get _error => _dirty ? InputRules.profileName(_ctrl.text) : null;

  bool get _canSave =>
      _dirty &&
      InputRules.profileName(_ctrl.text) == null &&
      InputRules.normalize(_ctrl.text) != widget.game.store.profileName;

  void _save() {
    if (!_canSave) {
      widget.game.sfx.error();
      return;
    }
    try {
      final name = widget.game.store.setProfileName(_ctrl.text);
      widget.game.sfx.tick();
      _ctrl.removeListener(_onText);
      _ctrl.text = name;
      _ctrl.addListener(_onText);
      setState(() {
        _dirty = false;
        _saved = 'Đã lưu tên: $name';
      });
    } on InputRejected catch (e) {
      widget.game.sfx.error();
      setState(() => _saved = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: PaperTextField(
            label: 'Tên cậu thợ',
            controller: _ctrl,
            error: _error,
            maxChars: InputRules.profileNameMax,
            hint:
                _saved ??
                'Tên hiện trong Hồ sơ (${InputRules.profileNameMin}-${InputRules.profileNameMax} ký tự).',
            onSubmitted: _save,
          ),
        ),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(top: 22),
          child: WesternChip(
            text: 'Lưu tên',
            enabled: _canSave,
            onClick: _save,
            onDisabledTap: _save,
            fill: kActionGold,
          ),
        ),
      ],
    );
  }
}

class _LocalProfileSettings extends StatefulWidget {
  const _LocalProfileSettings({required this.game});

  final GameViewModel game;

  @override
  State<_LocalProfileSettings> createState() => _LocalProfileSettingsState();
}

class _LocalProfileSettingsState extends State<_LocalProfileSettings> {
  bool _busy = false;
  String? _message;

  Future<void> _changeProfile({required bool load}) async {
    if (_busy) return;
    final confirmed = await showGeneralDialog<bool>(
      context: context,
      barrierColor: const Color(0x00000000),
      pageBuilder: (dialog, _, _) => WesternSheet(
        title: load ? 'Nạp dữ liệu mẫu?' : 'Xóa dữ liệu chơi?',
        maxWidth: 460,
        onClose: () => Navigator.of(dialog).pop(false),
        footer: Row(
          children: [
            Expanded(
              child: WesternChip(
                text: 'Hủy',
                onClick: () => Navigator.of(dialog).pop(false),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: WesternChip(
                text: load ? 'Nạp hồ sơ' : 'Xóa tiến trình',
                fill: load ? kActionGold : kDanger,
                onClick: () => Navigator.of(dialog).pop(true),
              ),
            ),
          ],
        ),
        child: Text(
          load
              ? 'Hồ sơ Cậu thợ Mẫu có 6 màn đã qua, 12 lượt thử và 3 bản cầu lưu sẵn.'
              : 'Tiến trình, cầu đã lưu, lịch sử và thành tích sẽ bị xóa. '
                  'Tùy chọn, màn tự tạo và trạng thái hướng dẫn được giữ lại.',
          style: _profileTextStyle,
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final game = widget.game;
      if (load) {
        await game.store.loadSampleProfile();
      } else {
        await game.store.clearProgress();
      }
      if (mounted) game.refreshLocalProfile();
    } catch (_) {
      _message = 'Chưa lưu được thay đổi. Hãy thử lại.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static const _profileTextStyle = TextStyle(
    color: kInk,
    fontFamily: 'RokkittBody',
    fontSize: TypeScale.body,
  );

  @override
  Widget build(BuildContext context) {
    final store = widget.game.store;
    final name = store.sampleProfileName;
    final canLoad = store.canLoadSampleProfile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Eyebrow('Hồ sơ mẫu'),
        const SizedBox(height: 4),
        Text(
          _message ??
              (name != null
                  ? 'Đang dùng hồ sơ $name.'
                  : canLoad
                  ? 'Thử hồ sơ Cậu thợ Mẫu với tiến trình và bản cầu có sẵn.'
                  : 'Hồ sơ hiện tại đã có dữ liệu chơi.'),
          style: _profileTextStyle,
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: WesternChip(
                text: 'Nạp dữ liệu mẫu',
                enabled: !_busy && canLoad,
                onClick: () => _changeProfile(load: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: WesternChip(
                text: 'Xóa dữ liệu chơi',
                enabled: !_busy && !canLoad,
                onClick: () => _changeProfile(load: false),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _VolumeRow extends StatelessWidget {
  const _VolumeRow({
    required this.label,
    required this.icon,
    required this.iconOff,
    required this.on,
    required this.volume,
    required this.onToggle,
    required this.onVolume,
  });

  final String label;
  final WesternIconId icon;
  final WesternIconId iconOff;
  final bool on;
  final double volume;
  final VoidCallback onToggle;
  final ValueChanged<double> onVolume;

  @override
  Widget build(BuildContext context) {
    final ink = on ? kInk : kMute;
    return Row(
      children: [
        SquareButton(
          icon: on ? icon : iconOff,
          label: on ? 'Tắt $label' : 'Bật $label',
          onClick: onToggle,
          skin: on ? SkinKind.leather : SkinKind.paper,
          tint: on ? kCream : kMute,
        ),
        const SizedBox(width: Space.s),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        color: ink,
                        fontFamily: 'RokkittBody',
                        fontSize: TypeScale.body,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    on ? '${(volume * 100).round()}%' : 'Tắt',
                    style: TextStyle(
                      color: ink,
                      fontFamily: 'RokkittBody',
                      fontSize: TypeScale.body,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              RulerSlider(
                value: volume,
                onChange: onVolume,
                label: label,
                enabled: on,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
