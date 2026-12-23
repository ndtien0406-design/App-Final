// Thanh công cụ xây cầu (cột công cụ, thanh thao tác khi đang chọn, điều khiển
// chạy thử: tốc độ, tạm dừng, tua, camera).
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import '../../scene/quarry_scene.dart';
import '../theme/western_hud_widgets.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';
import 'build_overlay.dart' show stressColor;
import 'tutorial_overlay.dart';
import 'view_angle_control.dart';

/// Chiều rộng cột công cụ gồm nút 48dp và đệm 4dp mỗi bên.
const double kBuildToolRailWidth = kTouch + 8;

class BuildToolRail extends StatefulWidget {
  const BuildToolRail({super.key, required this.game});

  final GameViewModel game;

  @override
  State<BuildToolRail> createState() => _BuildToolRailState();
}

class _BuildToolRailState extends State<BuildToolRail> {
  bool _viewOpen = false;
  Timer? _viewTimer;

  void _restartViewTimer() {
    _viewTimer?.cancel();
    if (!_viewOpen) return;
    _viewTimer = Timer(const Duration(seconds: 9), () {
      setState(() => _viewOpen = false);
    });
  }

  @override
  void initState() {
    super.initState();
    widget.game.pointer.camera.addListener(_restartViewTimer);
  }

  @override
  void didUpdateWidget(covariant BuildToolRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldCamera = oldWidget.game.pointer.camera;
    final camera = widget.game.pointer.camera;
    if (oldCamera != camera) {
      oldCamera.removeListener(_restartViewTimer);
      camera.addListener(_restartViewTimer);
    }
  }

  @override
  void dispose() {
    _viewTimer?.cancel();
    widget.game.pointer.camera.removeListener(_restartViewTimer);
    super.dispose();
  }

  void _toggleView() {
    setState(() => _viewOpen = !_viewOpen);
    _restartViewTimer();
    if (_viewOpen) widget.game.noteViewPanelOpened();
    widget.game.sfx.tick();
  }

  void _toggleDelete() {
    final game = widget.game;
    final pointer = game.pointer;
    final deleting = pointer.tool == EditToolMode.delete;
      pointer.reset();
    pointer.tool = deleting ? EditToolMode.build : EditToolMode.delete;
    game.setMessage(deleting ? '' : 'Chạm vào thanh muốn tháo.');
      game.sfx.tick();
  }

  @override
  Widget build(BuildContext context) {
    final pointer = widget.game.pointer;
    final deleting = pointer.tool == EditToolMode.delete;
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
        ToolbeltStrap(
          child: Column(
            mainAxisSize: MainAxisSize.min,
              children: [
              WesternChip(
                onClick: _toggleDelete,
                icon: deleting ? WesternIconId.check : WesternIconId.delete,
                iconLabel: deleting ? 'Xong tháo dầm' : 'Tháo dầm',
                selected: deleting,
                fill: kCommand,
                ),
              const SizedBox(height: 2),
              TutorialSpot(
                id: 'tool-view',
              child: WesternChip(
                  onClick: _toggleView,
                  icon: WesternIconId.videocam,
                  iconLabel: 'Góc nhìn',
                  selected: _viewOpen,
                fill: kCommand,
                ),
              ),
          ],
        ),
      ),
        if (_viewOpen) ...[
          const SizedBox(width: 6),
          Padding(
            padding: const EdgeInsets.only(top: kTouch + 10),
            child: ViewAngleControl(controller: pointer.camera),
                  ),
          ],
      ],
    );
  }
}

/// Thanh thao tác nổi lên khi có khớp/thanh được chọn.
class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    final pointer = game.pointer;
    if (!pointer.hasSelection) return const SizedBox.shrink();
    final ids = game.selectionBeamIds;
    final beams = game.beams.where((b) => ids.contains(b.id)).toList();
    final mats = {for (final b in beams) b.material};
    final single = beams.length == 1 ? beams.first : null;

    Widget chip({
      String? text,
      WesternIconId? icon,
      required String label,
      required VoidCallback onTap,
      bool selected = false,
      Color? fill,
      Color color = kCream,
      bool enabled = true,
    }) => WesternChip(
      text: text,
      icon: icon,
      iconLabel: text == null ? label : null,
      onClick: onTap,
      selected: selected,
      enabled: enabled,
      height: 48,
      textSize: 12,
      fill: fill ?? kCommand,
      color: color,
    );

    return WorkshopSurface(
      key: const ValueKey('selection-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: WesternLabel(
              beams.isEmpty
                  ? 'Đã chọn ${pointer.selectedJoints.length} khớp'
                  : 'Đã chọn ${beams.length} thanh',
              color: kBrassHi,
              size: 12,
              bold: true,
            ),
          ),
          if (beams.isNotEmpty)
            for (final m in game.materials)
              chip(
                text: m.shortName,
                label: 'Đổi sang ${m.shortName}',
                onTap: () => game.setSelectionMaterial(m),
                selected: mats.length == 1 && mats.first == m,
              ),
          if (beams.isNotEmpty)
            chip(
              icon: WesternIconId.contentCopy,
              label: 'Nhân đôi',
              onTap: game.duplicateSelection,
            ),
          if (single != null)
            chip(
              icon: WesternIconId.contentCut,
              label: 'Chia đôi',
              onTap: () {
                final a = game.point(single.fromId);
                final b = game.point(single.toId);
                if (a == null || b == null) return;
                game.splitBeamAt(single.id, (a.x + b.x) / 2, (a.y + b.y) / 2);
              },
            ),
          chip(
            icon: WesternIconId.delete,
            label: 'Xóa phần chọn',
            onTap: game.deleteSelection,
            fill: kCoral,
            color: const Color(0xFFFFFFFF),
          ),
          chip(
            icon: WesternIconId.close,
            label: 'Bỏ chọn',
            onTap: () {
              pointer.clearSelection();
              pointer.selected = null;
            },
          ),
        ],
      ),
    );
  }
}

/// Chú giải màu ứng suất khi bật "Phân tích điểm yếu".
class StressLegend extends StatelessWidget {
  const StressLegend({super.key, required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    final stress = game.stressMap;
    final peak = stress.values.fold<double>(0.0, math.max);
    final weak = EditOps.weakest(stress, over: 0.8).length;
    final loose = game.unbracedCount;
    return PlankBox(
      key: const ValueKey('stress-legend'),
      fill: kWood,
      rivets: false,
      corner: 8,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WesternLabel(
            game.beams.isEmpty
                ? 'Chưa có thanh để phân tích'
                : 'Đỉnh ${(peak * 100).round()}% · $weak thanh yếu',
            color: peak >= 0.95 ? kBrassHi : kCream,
            size: 11,
            bold: true,
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: 120,
            height: 7,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                gradient: LinearGradient(
                  colors: [for (var i = 0; i <= 4; i++) stressColor(i / 4)],
                ),
              ),
            ),
          ),
          if (loose > 0) ...[
            const SizedBox(height: 3),
            WesternLabel(
              '$loose ô lỏng',
              color: const Color(0xFF7FD6E8),
              size: 10,
            ),
          ],
        ],
      ),
    );
  }
}

String _fmtSpeed(double v) => v == v.roundToDouble()
    ? '${v.toInt()}×'
    : '${v.toString().replaceAll('.', ',')}×';

String _clock(double seconds) {
  final tenths = (seconds * 10).round();
  return '${tenths ~/ 600}:${(tenths ~/ 10 % 60).toString().padLeft(2, '0')},${tenths % 10}';
}

/// Điều khiển khi chạy thử, gọn một hàng kiểu Viễn Tây: về xây dựng, chạy lại,
/// tạm dừng/tiếp, lùi/tiến từng nhịp, đổi camera và bộ chọn tốc độ.
class RunControls extends StatelessWidget {
  const RunControls({super.key, required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    final (name, next) = switch (game.cameraMode) {
      CameraMode.overview => ('Toàn cảnh', CameraMode.follow),
      CameraMode.follow => ('Bám xe', CameraMode.driver),
      CameraMode.driver => ('Ghế lái', CameraMode.overview),
    };
    final paused = game.paused;
    Widget icon(
      WesternIconId id,
      String label,
      VoidCallback onTap, {
      bool selected = false,
      bool enabled = true,
    }) => WesternChip(
      onClick: onTap,
      icon: id,
      iconLabel: label,
      selected: selected,
      enabled: enabled,
      height: 48,
      fill: kCommand,
      color: kCream,
    );
    return Align(
      alignment: Alignment.bottomCenter,
      child: RepaintBoundary(child: WorkshopSurface(
        key: const ValueKey('run-controls'),
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RepaintBoundary(child: _RunTimeline(game: game)),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                WesternChip(
                  text: 'Về xây dựng',
                  onClick: game.stopTest,
                  icon: WesternIconId.build,
                  color: const Color(0xFFFFFFFF),
                  fill: kCoral,
                  height: 48,
                  textSize: 12,
                ),
                icon(WesternIconId.replay, 'Chạy lại', game.runTest),
                icon(
                  paused ? WesternIconId.playArrow : WesternIconId.pause,
                  paused ? 'Chạy tiếp' : 'Dừng xe',
                  game.togglePause,
                  selected: paused,
                ),
                icon(
                  WesternIconId.arrowBack,
                  'Lùi lại',
                  () => game.stepRun(-1),
                ),
                icon(
                  WesternIconId.skipNext,
                  'Tiến tới',
                  () => game.stepRun(1),
                  enabled: paused && game.scrubbing,
                ),
                WesternChip(
                  text: name,
                  onClick: () => game.cameraMode = next,
                  icon: WesternIconId.videocam,
                  height: 48,
                  fill: kCommand,
                  color: kCream,
                  textSize: 12,
                ),
                _SpeedSegments(game: game),
              ],
            ),
          ],
        ),
      )),
    );
  }
}

/// Bốn nấc tốc độ trong một dải da: nấc đang chọn sáng đồng, chạm 48dp.
class _SpeedSegments extends StatelessWidget {
  const _SpeedSegments({required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    return ToolbeltStrap(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final v in GameViewModel.speedSteps)
            Semantics(
              button: true,
              selected: game.speed == v,
              label: 'Tốc độ ${_fmtSpeed(v)}',
              excludeSemantics: true,
              child: GestureDetector(
                key: ValueKey<String>('speed-$v'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  game.sfx.tick();
                  game.speed = v;
                },
                child: SizedBox(
                  width: 50,
                  height: 48,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: game.speed == v
                            ? kActionGold
                            : const Color(0x66000000),
                        border: Border.all(
                          color: game.speed == v ? kBrassLo : kCommandRule,
                          width: game.speed == v ? 2 : 1,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          _fmtSpeed(v),
                          maxLines: 1,
                          style: TextStyle(
                            color: game.speed == v ? kInk : kCream,
                            fontFamily: 'RokkittBody',
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RunTimeline extends StatefulWidget {
  const _RunTimeline({required this.game});
  final GameViewModel game;

  @override
  State<_RunTimeline> createState() => _RunTimelineState();
}

class _RunTimelineState extends State<_RunTimeline> {
  Object? _key;

  GameViewModel get game => widget.game;

  /// Đồng hồ hiện một chữ số thập phân và thanh dài ~300px: chỉ dựng lại khi
  /// một trong hai đổi, không phải mỗi bước mô phỏng.
  Object _keyOf() =>
      ((game.runElapsed * 10).round(), (game.runProgress * 300).round());

  @override
  void initState() {
    super.initState();
    game.addListener(_onGame);
    _key = _keyOf();
  }

  @override
  void didUpdateWidget(covariant _RunTimeline old) {
    super.didUpdateWidget(old);
    if (old.game != widget.game) {
      old.game.removeListener(_onGame);
      widget.game.addListener(_onGame);
    }
  }

  @override
  void dispose() {
    game.removeListener(_onGame);
    super.dispose();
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
    final value = game.runProgress;
    final elapsed = game.runElapsed;
    _key = _keyOf();
    return SizedBox(
      height: 30,
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(
              '${_clock(elapsed * value)} / ${_clock(elapsed)}',
              maxLines: 1,
              style: const TextStyle(
                color: kBrassHi,
                fontFamily: 'RokkittBody',
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                const r = 7.0;
                final track = math.max(1.0, constraints.maxWidth - 2 * r);
                void seek(double x) =>
                    game.scrubRun(((x - r) / track).clamp(0.0, 1.0));
                return GestureDetector(
                  key: const ValueKey('run-timeline'),
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => seek(d.localPosition.dx),
                  onHorizontalDragStart: (d) => seek(d.localPosition.dx),
                  onHorizontalDragUpdate: (d) => seek(d.localPosition.dx),
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Positioned(
                        left: r,
                        right: r,
                        top: 12,
                        height: 6,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: ColoredBox(
                            color: kCommandRule,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: value,
                                heightFactor: 1.0,
                                child: const ColoredBox(color: kActionGold),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: track * value,
                        top: 8,
                        child: Container(
                          width: 2 * r,
                          height: 2 * r,
                          decoration: BoxDecoration(
                            color: kCream,
                            shape: BoxShape.circle,
                            border: Border.all(color: kActionGold, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
