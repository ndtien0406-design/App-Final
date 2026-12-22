// Root navigation, scene layers, and modal panels.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';
import '../../core/api.dart';
import '../../data/store.dart';
import '../../scene/quarry_scene.dart';
import '../../scene/weather.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';
import 'level_editor.dart';
import 'menu_screens.dart';
import 'play_screen.dart';
import 'report_panel.dart';

/// Chữ ký các trường của [GameViewModel] mà khung ứng dụng (màn, bảng, HUD)
/// đọc khi dựng. Mỗi bước mô phỏng chỉ đổi khung hình (`frame`), nên khi xe
/// đang chạy mà chữ ký không đổi thì khỏi dựng lại cả cây giao diện; đồng hồ
/// áp lực, tiến độ chuyến xe và thanh thời gian tự lắng nghe riêng.
List<Object?> gameSignature(GameViewModel g) => [
  g.screen,
  g.panel,
  g.level,
  g.buildMode,
  g.intro,
  g.inOrbit,
  g.outcome,
  g.countdown,
  g.speed,
  g.paused,
  g.scrubbing,
  g.inspectingReplay,
  g.replayIndex,
  g.replay.length,
  g.levelEntry,
  g.message,
  g.beams,
  g.beams.length,
  g.editStamp,
  g.analysis,
  g.cameraMode,
  g.hintLevel,
  g.weakBeam,
  g.weakJoints,
  g.canUndo,
  g.canRedo,
  g.material,
  g.openStamp,
  g.muted,
  g.musicOn,
  g.musicVolume,
  g.sfxVolume,
  g.vibration,
  g.unlockAll,
  g.autoTruss,
  g.symmetry,
  g.snapAssist,
  g.showAnchorHints,
  g.customLevels,
  g.stressMap,
  g.braceHints,
  g.popJoints,
  g.popBeams,
  g.gridPoints,
  g.placed,
  g.moveCommits,
  g.braceUses,
  g.viewPanelOpens,
];

bool sameSignature(List<Object?>? a, List<Object?> b) {
  if (a == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i]) && a[i] != b[i]) return false;
  }
  return true;
}


class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.game});
  final GameViewModel game;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _simTicker;
  late final WeatherCycle _weather;
  Duration? _lastSimTick;
  List<Object?>? _gameSig;

  late bool _showGuide;
  int _lastGuideLevelId = -1;
  AppScreen _lastGuideScreen = AppScreen.menu;
  BuildMode _lastGuideMode = BuildMode.standard;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _weather = WeatherCycle()..addListener(_onWeatherChanged);
    _syncGuideDefaults();
    widget.game.addListener(_onGameChanged);
    widget.game.pointer.addListener(_onPointerChanged);
    _simTicker = createTicker(_onSimTick);
    _syncSimTicker();
  }

  void _syncGuideDefaults() {
    final g = widget.game;
    if (_lastGuideLevelId != g.level.id ||
        _lastGuideScreen != g.screen ||
        _lastGuideMode != g.buildMode) {
      _lastGuideLevelId = g.level.id;
      _lastGuideScreen = g.screen;
      _lastGuideMode = g.buildMode;
      _showGuide = g.buildMode == BuildMode.guided;
    }
  }

  void _onGameChanged() {
    if (!mounted) return;
    _syncGuideDefaults();
    _syncSimTicker();
    final g = widget.game;
    if (g.sim != null) {
      final sig = gameSignature(g);
      final same = sameSignature(_gameSig, sig);
      _gameSig = sig;
      if (same) return;
    } else {
      _gameSig = null;
    }
    setState(() {});
  }

  /// Con trỏ: con chạy (`cursor`) và toạ độ chiếu của neo (`anchors`) đổi gần
  /// như mỗi khung khi kéo hoặc xoay camera; chỉ lớp cảnh và lưới cần chúng.
  /// Phần còn lại của khung ứng dụng chỉ dựng lại khi công cụ / lựa chọn đổi.
  List<Object?>? _ptrSig;

  void _onPointerChanged() {
    if (!mounted) return;
    final p = widget.game.pointer;
    final sig = <Object?>[
      p.tool,
      p.selected,
      p.dragFrom,
      p.hovered,
      p.selectionCount,
      p.selectedBeams,
      p.selectedJoints,
    ];
    final same = sameSignature(_ptrSig, sig);
    _ptrSig = sig;
    if (same) return;
    setState(() {});
  }

  void _onWeatherChanged() => setState(() {});

  void _syncSimTicker() {
    final shouldTick = widget.game.sim != null;
    if (shouldTick && !_simTicker.isActive) {
      _lastSimTick = null;
      _simTicker.start();
    } else if (!shouldTick && _simTicker.isActive) {
      _simTicker.stop();
      _lastSimTick = null;
    }
  }

  void _onSimTick(Duration elapsed) {
    final prev = _lastSimTick;
    _lastSimTick = elapsed;
    if (prev == null) return;
    final dt = ((elapsed - prev).inMicroseconds / 1e6).clamp(0.0, 0.05);
    widget.game.tick(dt);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final g = widget.game;
    if (state == AppLifecycleState.resumed) {
      g.sfx.resume();
      g.music.resume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      g.sfx.pause();
      g.music.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _weather.dispose();
    widget.game.removeListener(_onGameChanged);
    widget.game.pointer.removeListener(_onPointerChanged);
    _simTicker.dispose();
    super.dispose();
  }

  void _handleBack() {
    final game = widget.game;
    if (game.levelEntry != null) return;
    if (game.panel != null) {
      game.panel = null;
    } else if (game.screen == AppScreen.map) {
      game.goTo(AppScreen.menu);
    } else if (game.inspectingReplay) {
      game.closeReplay();
    } else if (game.inOrbit) {
      game.stopTest();
    } else if (game.intro) {
      game.goTo(AppScreen.map);
    } else if (game.screen == AppScreen.play) {
      game.panel = AppPanel.pause;
    }
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final pointer = game.pointer;
    final playing = game.screen == AppScreen.play;
    final menu = game.screen == AppScreen.menu;
    final editingBridge = playing && !game.inOrbit;
    final remaining = missingBeams(game);
    final guide = (_showGuide && editingBridge && remaining.isNotEmpty)
        ? remaining.first
        : null;

    final targetGridAlpha = (!editingBridge || game.intro)
        ? 0.0
        : ((pointer.dragFrom != null || pointer.selected != null) ? 1.0 : 0.28);

    final canSystemPop = game.levelEntry == null && game.panel == null && menu;

    return PopScope(
      canPop: canSystemPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: ColoredBox(
        color: kSkyLow,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Lớp cảnh tự lắng nghe game + con trỏ (ghost, neo chiếu đổi mỗi
            // khung kéo), không kéo theo việc dựng lại HUD / màn hình.
            if (game.screen != AppScreen.map)
              _GameSceneLayer(
                game: game,
                showGuide: _showGuide,
                weather: _weather.value,
              ),
            if (playing)
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: targetGridAlpha),
                duration: const Duration(milliseconds: 180),
                builder: (context, alpha, _) {
                  if (alpha <= 0.001) return const SizedBox.shrink();
                  return IgnorePointer(
                    child: ListenableBuilder(
                      listenable: pointer,
                      builder: (context, _) => _BlueprintGrid(
                        level: game.base,
                        candidates: game.gridPoints,
                        projected: pointer.anchors,
                        alpha: alpha,
                      ),
                    ),
                  );
                },
              ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 360),
              switchInCurve: Curves.fastOutSlowIn,
              switchOutCurve: Curves.fastOutSlowIn,
              transitionBuilder: _curtainTransition,
              child: switch (game.screen) {
                AppScreen.menu => MainMenuScreen(
                  key: const ValueKey<AppScreen>(AppScreen.menu),
                  game: game,
                ),
                AppScreen.map => LevelMapScreen(
                  key: const ValueKey<AppScreen>(AppScreen.map),
                  game: game,
                ),
                AppScreen.play => Stack(
                  key: const ValueKey<AppScreen>(AppScreen.play),
                  fit: StackFit.expand,
                  children: [
                    PlayHud(
                      game: game,
                      guide: guide,
                      remaining: remaining.length,
                      showGuide: _showGuide,
                      toggleGuide: () {
                        setState(() => _showGuide = !_showGuide);
                        game.setAnchorHints(_showGuide);
                      },
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 240),
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position:
                              Tween<Offset>(
                                begin: const Offset(0, 0.09),
                                end: Offset.zero,
                              ).animate(
                                CurvedAnimation(
                                  parent: anim,
                                  curve: Curves.fastOutSlowIn,
                                ),
                              ),
                          child: child,
                        ),
                      ),
                      child: game.intro
                          ? IntroCard(
                              key: ValueKey<int>(game.level.id),
                              game: game,
                            )
                          : const SizedBox.shrink(
                              key: ValueKey<String>('no-intro'),
                            ),
                    ),
                  ],
                ),
              },
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position:
                      Tween<Offset>(
                        begin: const Offset(0, 0.08),
                        end: Offset.zero,
                      ).animate(
                        CurvedAnimation(
                          parent: anim,
                          curve: Curves.fastOutSlowIn,
                        ),
                      ),
                  child: child,
                ),
              ),
              child: _buildPanel(game, pointer),
            ),
            if (game.levelEntry != null)
              _LevelWipe(
                key: ObjectKey(game.levelEntry),
                game: game,
                entry: game.levelEntry!,
              ),
            const WesternSplash(),
          ],
        ),
      ),
    );
  }

  /// Menu <-> bản đồ: rèm nhung saloon kéo xuống rồi kéo lên. Màn chơi chỉ mờ.
  static Widget _curtainTransition(Widget child, Animation<double> anim) {
    if (child.key == const ValueKey<AppScreen>(AppScreen.play)) {
      return FadeTransition(opacity: anim, child: child);
    }
    return AnimatedBuilder(
      animation: anim,
      child: child,
      builder: (context, child) {
        // anim: 0 -> 1 khi màn mới vào; 1 -> 0 khi màn cũ ra.
        final v = anim.value;
        final cover = anim.status == AnimationStatus.reverse
            ? 1.0 - v
            : math.min(1.0 - v, v * 3.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            Opacity(opacity: Curves.easeIn.transform(anim.value), child: child),
            if (cover > 0.001)
              IgnorePointer(
                child: CustomPaint(painter: CurtainPainter(extent: cover)),
              ),
          ],
        );
      },
    );
  }

  Widget _buildPanel(GameViewModel game, PointerState pointer) {
    void close() => game.panel = null;
    switch (game.panel) {
      case null:
        return const SizedBox.shrink(key: ValueKey<String>('no-panel'));
      case AppPanel.settings:
        return SettingsSheet(
          key: const ValueKey<AppPanel>(AppPanel.settings),
          game: game,
          onClose: close,
        );
      case AppPanel.pause:
        return PauseMenu(
          key: const ValueKey<AppPanel>(AppPanel.pause),
          game: game,
          onSplit: () {
            pointer.reset();
            pointer.tool = EditToolMode.split;
          },
          onClose: close,
        );
      case AppPanel.materials:
        return WesternSheet(
          key: const ValueKey<AppPanel>(AppPanel.materials),
          title: 'Bảng kê vật tư',
          onClose: close,
          icon: WesternIconId.inventory2,
          scroll: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _MaterialAmount(
                      label: 'Chi phí',
                      value: '\$${game.totalCost}',
                      color: game.totalCost > game.level.budget
                          ? kDanger
                          : kInk,
                    ),
                  ),
                  Expanded(
                    child: _MaterialAmount(
                      label: 'Ngân sách',
                      value: '\$${game.level.budget}',
                    ),
                  ),
                  Expanded(
                    child: _MaterialAmount(
                      label: 'Số dầm',
                      value: '${game.beams.length}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (game.beams.isEmpty)
                const WesternLabel('Chưa có dầm trong thiết kế.', color: kMute)
              else
                Flexible(
                  child: BeamTable(
                    beams: game.beams,
                    scrollRows: true,
                    pointLabel: (id) {
                      final point = game.point(id);
                      return point == null
                          ? shortAnchorId(id)
                          : '(${point.x.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}; ${point.y.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')})';
                    },
                  ),
                ),
            ],
          ),
        );
      case AppPanel.scenarios:
        return _ScenariosSheet(
          key: const ValueKey<AppPanel>(AppPanel.scenarios),
          game: game,
          onClose: close,
        );
      case AppPanel.editor:
        return LevelEditorSheet(
          key: const ValueKey<AppPanel>(AppPanel.editor),
          game: game,
          onClose: close,
        );
      case AppPanel.report:
        return ReportSheet(
          key: const ValueKey<AppPanel>(AppPanel.report),
          game: game,
          onClose: close,
        );
    }
  }
}

class _MaterialAmount extends StatelessWidget {
  const _MaterialAmount({
    required this.label,
    required this.value,
    this.color = kInk,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        WesternLabel(label, color: kMute, size: 14),
        WesternLabel(value, color: color, size: 22, bold: true),
      ],
    ),
  );
}

class _GameSceneLayer extends StatefulWidget {
  const _GameSceneLayer({
    required this.game,
    required this.showGuide,
    required this.weather,
  });

  final GameViewModel game;
  final bool showGuide;
  final WeatherKind weather;

  @override
  State<_GameSceneLayer> createState() => _GameSceneLayerState();
}

/// Dựng lại cảnh khi game / con trỏ đổi, trừ các bước mô phỏng chỉ đổi khung
/// hình: cảnh tự đọc khung qua `readFrame` và có ticker riêng nên không cần.
class _GameSceneLayerState extends State<_GameSceneLayer> {
  List<Object?>? _sig;

  GameViewModel get game => widget.game;
  bool get showGuide => widget.showGuide;
  WeatherKind get weather => widget.weather;

  @override
  void initState() {
    super.initState();
    game.addListener(_onGame);
    game.pointer.addListener(_onPointer);
  }

  @override
  void didUpdateWidget(covariant _GameSceneLayer old) {
    super.didUpdateWidget(old);
    if (old.game != widget.game) {
      old.game.removeListener(_onGame);
      old.game.pointer.removeListener(_onPointer);
      widget.game.addListener(_onGame);
      widget.game.pointer.addListener(_onPointer);
    }
  }

  @override
  void dispose() {
    game.removeListener(_onGame);
    game.pointer.removeListener(_onPointer);
    super.dispose();
  }

  void _onGame() {
    if (!mounted) return;
    if (game.sim != null) {
      final sig = gameSignature(game);
      final same = sameSignature(_sig, sig);
      _sig = sig;
      if (same) return;
    } else {
      _sig = null;
    }
    setState(() {});
  }

  void _onPointer() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => _buildScene();

  Widget _buildScene() {
    final pointer = game.pointer;
    final playing = game.screen == AppScreen.play;
    final menu = game.screen == AppScreen.menu;
    final editingBridge = playing && !game.inOrbit;
    final Beam? guide;
    if (showGuide && editingBridge) {
      final remaining = missingBeams(game);
      guide = remaining.isEmpty ? null : remaining.first;
    } else {
      guide = null;
    }
    final from = game.point(pointer.dragFrom ?? pointer.selected);
    final rawTarget = game.point(pointer.hovered);
    final target = (rawTarget != null && rawTarget.id != from?.id)
        ? rawTarget
        : null;
    final ghost =
        (playing &&
            !game.inOrbit &&
            pointer.tool == EditToolMode.build &&
            from != null &&
            (target != null || pointer.cursor != null))
        ? Ghost(
            from: from,
            to: target,
            cursor: pointer.cursor,
            valid: target == null || game.check(from, target).allowed,
          )
        : null;

    return QuarrySceneWidget(
      level: game.sceneLevel,
      beams: playing ? game.beams : const [],
      freeJoints: playing ? game.sceneJoints : const [],
      gridPoints: editingBridge ? game.gridPoints : const [],
      frame: null,
      readFrame: () => playing ? game.frame : null,
      liveRun: playing && game.inOrbit,
      routeBeamIds: playing ? game.validatedRoute : const {},
      orbit: !editingBridge,
      ghost: ghost,
      cameraMode: game.outcome == null ? game.cameraMode : CameraMode.overview,
      showcase: menu,
      weather: weather,
      onAnchorsProjected: (anchors) => pointer.anchors = anchors,
      buildCamera: pointer.camera,
      buildMarks: editingBridge
          ? BuildMarks(
              guide: guide,
              selected: from?.id,
              hovered: target?.id,
              warningJoints: game.weakJoints,
              warningBeams: pointer.tool == EditToolMode.delete
                  ? game.beams.map((b) => b.id).toSet()
                  : {if (game.weakBeam != null) game.weakBeam!},
              moving: pointer.tool == EditToolMode.move
                  ? pointer.dragFrom
                  : null,
              cursor: pointer.cursor,
              revealAnchors: game.revealedAnchorIds,
            )
          : null,
    );
  }
}

class _BlueprintGrid extends StatelessWidget {
  const _BlueprintGrid({
    required this.level,
    required this.candidates,
    required this.projected,
    required this.alpha,
  });

  final Level level;
  final List<Anchor> candidates;
  final Map<String, Offset> projected;
  final double alpha;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: _BlueprintGridPainter(
        level: level,
        candidates: candidates,
        projected: projected,
        alpha: alpha,
      ),
    );
  }
}

class _BlueprintGridPainter extends CustomPainter {
  const _BlueprintGridPainter({
    required this.level,
    required this.candidates,
    required this.projected,
    required this.alpha,
  });

  final Level level;
  final List<Anchor> candidates;
  final Map<String, Offset> projected;
  final double alpha;

  @override
  void paint(Canvas canvas, Size size) {
    if (projected.isEmpty || alpha <= 0) return;
    final points = <(int, int), Offset>{};
    for (final anchor in [...candidates, ...level.anchors]) {
      final x = (anchor.x / Lattice.step).round();
      final y = (anchor.y / Lattice.step).round();
      if ((x * Lattice.step - anchor.x).abs() > 0.01 ||
          (y * Lattice.step - anchor.y).abs() > 0.01) {
        continue;
      }
      final pos = projected[anchor.id];
      if (pos != null) points[(x, y)] = pos;
    }

    final major = Paint()
      ..color = kCream.withValues(alpha: 0.31 * alpha)
      ..strokeWidth = 1.0;
    final minor = Paint()
      ..color = kCream.withValues(alpha: 0.16 * alpha)
      ..strokeWidth = 1.0;

    for (final entry in points.entries) {
      final (x, y) = entry.key;
      final start = entry.value;
      final right = points[(x + 1, y)];
      if (right != null) {
        canvas.drawLine(start, right, y % 2 == 0 ? major : minor);
      }
      final down = points[(x, y + 1)];
      if (down != null) {
        canvas.drawLine(start, down, x % 2 == 0 ? major : minor);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BlueprintGridPainter old) =>
      old.level != level ||
      old.candidates != candidates ||
      old.projected != projected ||
      old.alpha != alpha;
}

class _ScenariosSheet extends StatelessWidget {
  const _ScenariosSheet({super.key, required this.game, required this.onClose});

  final GameViewModel game;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final evidence = game.level.presetEvidence;
    final items = <(String, String, List<Beam>?)>[
      (
        'Cầu đứt đoạn',
        'Kiểm tra đường đi giữa hai bờ.',
        evidence?.disconnected,
      ),
      (
        'Vượt ngân sách',
        'Kiểm tra điều kiện chi phí khi cầu đã nối liền.',
        evidence?.overBudget,
      ),
      (
        'Thiết kế đạt chuẩn',
        'Nạp thiết kế để chạy thử tải.',
        evidence?.successful,
      ),
      (
        'Sập dây chuyền',
        'Quan sát kết cấu hỏng dưới tải.',
        evidence?.structuralCollapse,
      ),
    ];

    return WesternSheet(
      title: 'Kịch bản minh chứng',
      onClose: onClose,
      icon: WesternIconId.science,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (evidence == null)
            const WesternLabel(
              'Màn này chưa có kịch bản minh chứng.',
              color: kMute,
            ),
          for (final (title, info, layout) in items)
            if (layout != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  decoration: BoxDecoration(
                    color: kRaised,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kRule),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            WesternLabel(title, size: 16, bold: true),
                            WesternLabel(info, color: kMute, size: 13),
                            WesternLabel(
                              '${layout.length} dầm · \$${layout.fold<int>(0, (s, b) => s + b.cost)}',
                              color: kAmber,
                              size: 12,
                              bold: true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      WesternChip(
                        text: 'Nạp',
                        icon: WesternIconId.upload,
                        onClick: () => game.loadPreset(layout, title),
                        fill: kCommand,
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

// ---- Saloon Door Level Transition Wipe ----
class _LevelWipe extends StatefulWidget {
  const _LevelWipe({super.key, required this.game, required this.entry});
  final GameViewModel game;
  final LevelEntry entry;

  @override
  State<_LevelWipe> createState() => _LevelWipeState();
}

class _LevelWipeState extends State<_LevelWipe>
    with SingleTickerProviderStateMixin {
  late final AnimationController _cover = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    reverseDuration: const Duration(milliseconds: 340),
  );

  @override
  void initState() {
    super.initState();
    _runWipe();
  }

  Future<void> _runWipe() async {
    await _cover.forward();
    if (!mounted) return;
    widget.game.openLevel(widget.entry);
    await Future<void>.delayed(const Duration(milliseconds: 240));
    if (!mounted) return;
    await _cover.reverse();
    if (!mounted) return;
    widget.game.endLevelEntry(widget.entry);
  }

  @override
  void dispose() {
    _cover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final level = widget.entry.level;
    return AbsorbPointer(
      child: AnimatedBuilder(
        animation: _cover,
        builder: (context, _) {
          final v = Curves.fastOutSlowIn.transform(_cover.value);
          final posterT = ((v - 0.55) / 0.45).clamp(0.0, 1.0);
          return LayoutBuilder(
            builder: (context, constraints) {
              final halfW = math.max(1.0, constraints.maxWidth / 2.0);
              return Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: const Color(
                      0xFF120D09,
                    ).withValues(alpha: (v * 0.6).clamp(0.0, 1.0)),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Transform.translate(
                          offset: Offset(-(1.0 - v) * halfW, 0),
                          child: const CustomPaint(
                            painter: SaloonDoorPainter(left: true),
                            child: SizedBox.expand(),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Transform.translate(
                          offset: Offset((1.0 - v) * halfW, 0),
                          child: const CustomPaint(
                            painter: SaloonDoorPainter(left: false),
                            child: SizedBox.expand(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Center(
                    child: Opacity(
                      opacity: posterT,
                      child: Transform.translate(
                        offset: Offset(0, (1.0 - posterT) * 14.0),
                        child: Transform.scale(
                          scale: 0.95 + 0.05 * posterT,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 260),
                            child: AgedPaperBox(
                              seed: level.id,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 36,
                                vertical: 22,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'TRUY NÃ · NHIỆM VỤ',
                                    style: TextStyle(
                                      color: kStampRed,
                                      fontFamily: 'RokkittSlab',
                                      fontSize: 14,
                                      letterSpacing: 5,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Eyebrow(levelTag(level), color: kMute),
                                  const SizedBox(height: 4),
                                  WesternHeading(
                                    level.title,
                                    color: kInk,
                                    size: 30,
                                    maxLines: 1,
                                  ),
                                  const SizedBox(height: 10),
                                  SizedBox(
                                    width: 300,
                                    child: TelegramStrip(
                                      text:
                                          'Điện tín: tiền thưởng \$${level.budget} · stop',
                                      fontSize: 11,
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
                ],
              );
            },
          );
        },
      ),
    );
  }
}
