// Thanh công cụ xây cầu (cột công cụ, thanh thao tác khi đang chọn, điều khiển
// chạy thử: tốc độ, tạm dừng, tua, camera).
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import '../../scene/build_camera.dart';
import '../../data/tutorial_store.dart';
import '../../scene/quarry_scene.dart';
import '../theme/western_hud_widgets.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';
import 'build_overlay.dart' show stressColor;
import 'tutorial_overlay.dart';
import 'view_angle_control.dart';

const double _cell = 50.0; // ô công cụ: nút 48dp + 1dp đệm mỗi bên
const double _strapPad = 4.0;

/// Chiều cao ước lượng của cụm góc nhìn khi mở (để xếp vị trí).
const double kViewAngleControlHeight = 196;
const int _rows = 5; // số hàng của bảng công cụ (hai cột)

/// Chiều cao / rộng bảng công cụ khi mở (hai cột x năm hàng, ô cuối là nút thu bảng).
const double kRailExpandedWidth = 2 * _cell + 2 * _strapPad;
const double kRailExpandedHeight = 5 * _cell + 2 * _strapPad;
const double kRailCollapsedSize = _cell + 2 * _strapPad;

class _ToolDef {
  const _ToolDef({
    required this.id,
    required this.icon,
    required this.label,
    required this.hint,
    required this.onTap,
    this.selected = false,
    this.enabled = true,
    this.toggle = false,
    this.onDisabledTap,
  });

  final String id;
  final WesternIconId icon;
  final String label;

  /// Một câu ngắn hiện khi giữ lâu vào nút.
  final String hint;
  final VoidCallback onTap;
  final bool selected;
  final bool enabled;

  /// Công cụ bật/tắt (khác với chế độ chọn một trong nhiều).
  final bool toggle;
  final VoidCallback? onDisabledTap;
}

class _TipText {
  const _TipText(this.title, this.body, this.toolId);
  final String title;
  final String body;
  final String toolId;
}

const Map<ToolTipId, _TipText> _tipTexts = {
  ToolTipId.multiSelect: _TipText(
    'Chọn nhiều',
    'Chạm từng thanh hoặc kéo một khung quanh nhiều thanh, rồi đổi vật liệu, nhân đôi hay xóa cả nhóm.',
    'select',
  ),
  ToolTipId.symmetry: _TipText(
    'Đối xứng',
    'Cậu chỉ cần xây nửa cầu, nửa kia tự hiện qua bên trục giữa. Bấm lần nữa để tắt.',
    'symmetry',
  ),
  ToolTipId.autoBrace: _TipText(
    'Chống chéo',
    'Máy tìm ô vuông còn lỏng rồi thêm thanh chéo, dừng khi hết túi tiền. Hoàn tác được nghen.',
    'brace',
  ),
  ToolTipId.analysis: _TipText(
    'Phân tích điểm yếu',
    'Thanh xanh khỏe, vàng đang gắng sức, đỏ sắp gãy. Gia cố chỗ đỏ trước khi chạy thử.',
    'analysis',
  ),
  ToolTipId.snap: _TipText(
    'Hút điểm',
    'Thanh tự bắt vào lưới, góc đẹp và khớp gần. Tắt đi khi muốn đặt tự do.',
    'snap',
  ),
};

/// Bảng công cụ bên trái: hai cột chọn nhiều / dời / tháo / hút điểm và đối
/// xứng / phân tích / chống chéo / về khung. Nút đủ 48dp, nút đang bật có
/// viền đồng + chấm sáng, giữ lâu hiện nhãn, thu gọn được thành một nút.
class BuildToolRail extends StatefulWidget {
  const BuildToolRail({
    super.key,
    required this.game,
    this.autoCollapse = false,
    this.forceExpanded = false,
  });
  final GameViewModel game;

  /// Mặc định thu gọn (khi bảng mở sẽ che vùng xây), trừ khi người chơi đã chọn.
  final bool autoCollapse;

  /// Buộc mở (hướng dẫn đang chỉ vào một công cụ).
  final bool forceExpanded;

  @override
  State<BuildToolRail> createState() => _BuildToolRailState();
}

class _BuildToolRailState extends State<BuildToolRail> {
  String? _hintId;
  Timer? _hintTimer;
  bool _viewOpen = false;
  Timer? _viewTimer;

  GameViewModel get _game => widget.game;

  @override
  void initState() {
    super.initState();
    _game.tutorial.addListener(_changed);
    _game.tutorialStore.addListener(_changed);
    _game.pointer.camera.addListener(_viewTouched);
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _viewTimer?.cancel();
    _game.pointer.camera.removeListener(_viewTouched);
    _game.tutorial.removeListener(_changed);
    _game.tutorialStore.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool get _collapsed =>
      !widget.forceExpanded &&
      _game.tutorial.tip == null &&
      (_game.tutorialStore.railCollapsed ?? widget.autoCollapse);

  void _setCollapsed(bool v) {
    _game.sfx.tick();
    _hintId = null;
    _game.tutorialStore.railCollapsed = v;
    if (_game.tutorialStore.railCollapsed != v) {
      // Kho chưa nạp xong: chỉ đổi tạm thời trên màn hình.
      setState(() {});
    }
  }

  void _setViewOpen(bool v) {
    _viewTimer?.cancel();
    if (v) {
      _viewTimer = Timer(const Duration(seconds: 9), () {
        if (mounted && _viewOpen) setState(() => _viewOpen = false);
      });
      _game.noteViewPanelOpened();
    }
    setState(() => _viewOpen = v);
    _game.sfx.tick();
  }

  // Người chơi đang chỉnh góc nhìn: giữ cụm mở thêm một lúc.
  void _viewTouched() {
    if (!_viewOpen || !mounted) return;
    _viewTimer?.cancel();
    _viewTimer = Timer(const Duration(seconds: 9), () {
      if (mounted && _viewOpen) setState(() => _viewOpen = false);
    });
  }

  void _showHint(String id) {
    _hintTimer?.cancel();
    setState(() => _hintId = id);
    _hintTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _hintId = null);
    });
  }

  List<_ToolDef> _defs() {
    final game = _game;
    final pointer = game.pointer;
    final tool = pointer.tool;

    void pick(EditToolMode mode, String hint) {
      final next = tool == mode ? EditToolMode.build : mode;
      pointer.reset();
      pointer.tool = next;
      if (next == EditToolMode.build) {
        game.setMessage('');
      } else {
        game.setMessage(hint);
        if (next == EditToolMode.select) {
          game.tutorial.offerTip(ToolTipId.multiSelect);
        }
      }
      game.sfx.tick();
    }

    final cam = pointer.camera;
    return [
      _ToolDef(
        id: 'select',
        icon: WesternIconId.checkBox,
        label: 'Chọn nhiều',
        hint: 'Chạm hoặc kéo khung để chọn nhiều thanh rồi đổi, chép, xóa.',
        onTap: () => pick(
          EditToolMode.select,
          'Chạm để chọn, kéo khung để chọn nhiều thanh.',
        ),
        selected: tool == EditToolMode.select,
      ),
      _ToolDef(
        id: 'move',
        icon: WesternIconId.openWith,
        label: 'Dời khớp',
        hint: 'Kéo khớp sang chỗ khác, thanh nối co giãn theo.',
        onTap: () => pick(
          EditToolMode.move,
          'Kéo khớp qua chỗ khác, thanh nối sẽ co giãn theo.',
        ),
        selected: tool == EditToolMode.move,
      ),
      _ToolDef(
        id: 'delete',
        icon: tool == EditToolMode.delete
            ? WesternIconId.check
            : WesternIconId.delete,
        label: tool == EditToolMode.delete ? 'Xong tháo dầm' : 'Tháo dầm',
        hint: 'Chạm hoặc vuốt ngang qua các thanh để tháo.',
        onTap: () => pick(
          EditToolMode.delete,
          'Chạm hoặc vuốt ngang qua các thanh để tháo.',
        ),
        selected: tool == EditToolMode.delete,
      ),
      _ToolDef(
        id: 'snap',
        icon: WesternIconId.straighten,
        label: 'Hút điểm',
        hint: 'Bắt dính vào lưới, góc tròn và khớp gần.',
        onTap: game.toggleSnapAssist,
        selected: game.snapAssist,
        toggle: true,
      ),
      _ToolDef(
        id: 'symmetry',
        icon: WesternIconId.flip,
        label: 'Đối xứng',
        hint: 'Xây một nửa cầu, nửa kia tự phản chiếu qua trục giữa.',
        onTap: game.toggleSymmetry,
        selected: game.symmetry,
        toggle: true,
      ),
      _ToolDef(
        id: 'analysis',
        icon: WesternIconId.science,
        label: 'Phân tích điểm yếu',
        hint: 'Tô màu từng thanh: càng đỏ càng dễ gãy.',
        onTap: game.toggleAnalysis,
        selected: game.analysis,
        toggle: true,
      ),
      _ToolDef(
        id: 'brace',
        icon: WesternIconId.accountTree,
        label: 'Chống chéo',
        hint: 'Tự thêm thanh chéo cho các ô vuông còn lỏng.',
        onTap: game.autoBrace,
        enabled: game.beams.isNotEmpty,
        onDisabledTap: () => game.setMessage(
          'Xây vài thanh trước rồi mới chống chéo được nghen.',
        ),
      ),
      _ToolDef(
        id: 'view',
        icon: WesternIconId.videocam,
        label: 'Góc nhìn',
        hint: 'Đổi góc nhìn: 2D vuông góc, 3D nghiêng, xéo hoặc kéo để xoay.',
        onTap: () => _setViewOpen(!_viewOpen),
        selected: _viewOpen,
        toggle: true,
      ),
      _ToolDef(
        id: 'camera',
        icon: WesternIconId.scale,
        label: 'Về khung mặc định',
        hint: 'Đặt lại góc nhìn sau khi phóng to hoặc kéo cảnh.',
        onTap: cam.reset,
        enabled: !cam.isDefault,
      ),
    ];
  }

  Widget _cellFor(_ToolDef d) {
    return TutorialSpot(
      id: 'tool-${d.id}',
      child: _ToolCell(def: d, onHold: () => _showHint(d.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final defs = _defs();
    final collapsed = _collapsed;
    final tip = _game.tutorial.tip;
    final tipText = tip == null ? null : _tipTexts[tip];

    final tool = _game.pointer.tool;
    final anyOn =
        _game.symmetry || _game.analysis || tool != EditToolMode.build;
    _ToolDef? activeMode;
    for (final d in defs) {
      if (d.selected && !d.toggle) activeMode = d;
    }

    Widget strap;
    if (collapsed) {
      final shown = activeMode;
      strap = ToolbeltStrap(
        child: SizedBox(
          width: _cell,
          height: _cell,
          child: TutorialSpot(
            id: 'rail-handle',
            child: _ToolCell(
              def: _ToolDef(
                id: 'handle',
                icon: shown?.icon ?? WesternIconId.build,
                label: 'Mở bảng công cụ',
                hint: 'Mở bảng công cụ xây cầu.',
                onTap: () => _setCollapsed(false),
                selected: anyOn,
              ),
              onHold: () => _showHint('handle'),
            ),
          ),
        ),
      );
    } else {
      strap = ToolbeltStrap(
        child: _CameraDefaultBuilder(
          camera: _game.pointer.camera,
          builder: (context) => Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [for (final d in defs.take(_rows)) _cellFor(d)],
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final d in defs.skip(_rows)) _cellFor(d),
                  // Ô cuối: thu gọn bảng về một nút.
                  _cellFor(
                    _ToolDef(
                      id: 'collapse',
                      icon: WesternIconId.arrowBack,
                      label: 'Thu bảng công cụ',
                      hint: 'Thu bảng về một nút nhỏ cho rộng chỗ xây.',
                      onTap: () => _setCollapsed(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    // Bong bóng: thẻ gợi ý lần đầu (có nút "Hiểu rồi") hoặc nhãn giữ lâu.
    Widget? bubble;
    String? anchorTool;
    var estimate = 80.0;
    if (tipText != null && !collapsed) {
      anchorTool = tipText.toolId;
      estimate = 170.0;
      bubble = _ToolBubble(
        title: tipText.title,
        body: tipText.body,
        isTip: true,
        onDismiss: _game.tutorial.dismissTip,
      );
    } else if (_hintId != null) {
      final id = _hintId!;
      final d = defs.where((x) => x.id == id).firstOrNull;
      anchorTool = collapsed ? 'handle' : id;
      final label = d?.label ?? 'Công cụ';
      final state = d == null
          ? ''
          : (d.toggle ? (d.selected ? ' · đang bật' : ' · đang tắt') : '');
      bubble = _ToolBubble(
        title: '$label$state',
        body: d?.hint ?? '',
        isTip: false,
      );
    }

    if (bubble == null && _viewOpen && !collapsed) {
      // Cụm góc nhìn mở bên phải bảng, ngang hàng nút "Góc nhìn".
      final vIndex = defs.indexWhere((d) => d.id == 'view');
      final vRow = vIndex < _rows ? vIndex : vIndex - _rows;
      final vTop = math.min(
        vRow * _cell + _strapPad,
        math.max(0.0, kRailExpandedHeight - kViewAngleControlHeight),
      );
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          strap,
          const SizedBox(width: 6),
          SizedBox(
            width: kViewAngleControlWidth,
            height: kRailExpandedHeight,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: vTop,
                  child: ViewAngleControl(controller: _game.pointer.camera),
                ),
              ],
            ),
          ),
        ],
      );
    }
    if (bubble == null) return strap;

    final index = defs.indexWhere((d) => d.id == anchorTool);
    final row = index < 0 ? 0 : (index < _rows ? index : index - _rows);
    final strapHeight = collapsed ? kRailCollapsedSize : kRailExpandedHeight;
    final top = math.min(
      row * _cell + _strapPad,
      math.max(0.0, strapHeight - estimate),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        strap,
        const SizedBox(width: 6),
        SizedBox(
          width: 232,
          height: strapHeight,
          child: Stack(
            children: [Positioned(left: 0, right: 0, top: top, child: bubble)],
          ),
        ),
      ],
    );
  }
}

/// Một ô công cụ: nút 48dp, đang bật thì sáng viền đồng + chấm "bật".
class _ToolCell extends StatelessWidget {
  const _ToolCell({required this.def, required this.onHold});
  final _ToolDef def;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final on = def.selected && def.enabled;
    return SizedBox(
      width: _cell,
      height: _cell,
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: on
                      ? const [
                          BoxShadow(
                            color: Color(0xAAF0BD6E),
                            blurRadius: 8,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPress: onHold,
              child: WesternChip(
                onClick: def.onTap,
                icon: def.icon,
                iconLabel: def.label,
                selected: def.selected,
                enabled: def.enabled,
                onDisabledTap: def.onDisabledTap,
                height: 48,
                fill: kCommand,
                color: kCream,
              ),
            ),
            if (on)
              Positioned(
                right: -2,
                top: -2,
                child: IgnorePointer(
                  child: Container(
                    key: ValueKey<String>('tool-on-${def.id}'),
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
    );
  }
}

class _ToolBubble extends StatelessWidget {
  const _ToolBubble({
    required this.title,
    required this.body,
    required this.isTip,
    this.onDismiss,
  });
  final String title;
  final String body;
  final bool isTip;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final hasButton = isTip && onDismiss != null;
    return PassThroughCard(
      actions: hasButton
          ? Align(
              alignment: Alignment.bottomRight,
              child: GestureDetector(
                key: const ValueKey<String>('tool-tip-ok'),
                behavior: HitTestBehavior.opaque,
                onTap: onDismiss,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: kTouch,
                    minWidth: 80,
                  ),
                  child: const Center(
                    child: Text(
                      'Hiểu rồi',
                      style: TextStyle(
                        color: kGo,
                        fontFamily: 'RokkittBody',
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        decoration: TextDecoration.underline,
                        decorationColor: kGo,
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
      child: TelegramPaper(
        key: ValueKey<String>(isTip ? 'tool-tip-card' : 'tool-hint'),
        tag: isTip ? 'MẸO' : null,
        maxWidth: 232,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kInk,
                fontFamily: 'RokkittSlab',
                fontSize: 14,
                height: 1.25,
              ),
            ),
            if (body.isNotEmpty)
              Text(
                body,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kMute,
                  fontFamily: 'RokkittBody',
                  fontSize: 12,
                  height: 16 / 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (hasButton) const SizedBox(height: kTouch - 6),
          ],
        ),
      ),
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
              '$loose ô lỏng · nút Chống chéo',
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

/// Dựng lại khi camera chuyển giữa mặc định / đã chỉnh. Scene gọi `tick` ngay
/// trong lúc vẽ, nên không được `setState` tại chỗ: hoãn sang sau khung hình.
class _CameraDefaultBuilder extends StatefulWidget {
  const _CameraDefaultBuilder({required this.camera, required this.builder});

  final BuildCameraController camera;
  final WidgetBuilder builder;

  @override
  State<_CameraDefaultBuilder> createState() => _CameraDefaultBuilderState();
}

class _CameraDefaultBuilderState extends State<_CameraDefaultBuilder> {
  late bool _isDefault = widget.camera.isDefault;

  @override
  void initState() {
    super.initState();
    widget.camera.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant _CameraDefaultBuilder old) {
    super.didUpdateWidget(old);
    if (old.camera != widget.camera) {
      old.camera.removeListener(_changed);
      widget.camera.addListener(_changed);
      _isDefault = widget.camera.isDefault;
    }
  }

  @override
  void dispose() {
    widget.camera.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final now = widget.camera.isDefault;
    if (now == _isDefault) return;
    _isDefault = now;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
