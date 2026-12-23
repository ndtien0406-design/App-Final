// Bridge validation reports and materials tables.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/widgets.dart' hide Simulation;
import 'package:flutter/services.dart';
import '../../core/api.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';
import 'menu_screens.dart';
import 'play_screen.dart';

String shortAnchorId(String anchorId) =>
    anchorId.startsWith('a_') ? anchorId.substring(2) : anchorId;

/// Danh sách thanh: điểm nối, vật liệu, chiều dài, chi phí từng thanh và TỔNG.
///
/// Khi có [level], bảng tách chi phí mỗi thanh thành giá thanh theo độ dài
/// (`round(dài × đơn giá)`) cộng phụ phí vít neo đất (30 mỗi đầu bắt vào đất),
/// để cộng tay ra đúng tổng chi phí hiện trên HUD.
class BeamTable extends StatelessWidget {
  const BeamTable({
    super.key,
    required this.beams,
    this.scrollRows = false,
    this.pointLabel = shortAnchorId,
    this.level,
    this.showTotal = true,
  });
  final List<Beam> beams;
  final bool scrollRows;
  final String Function(String) pointLabel;

  /// Có thì hiện thêm hai cột "Giá thanh" và "Phụ phí neo" (chỉ khi neo tự do
  /// trên địa hình bật: `Terrain.freeAnchoring`; mặc định tắt thì chi phí chỉ
  /// là giá thanh theo độ dài, không có cột phụ phí).
  final Level? level;
  final bool showTotal;

  /// Giá thanh theo độ dài (chưa tính phụ phí neo).
  static int baseCost(Level level, Beam b) =>
      Geometry.beamCost(b.length, level.unitRate, b.material);

  /// Phụ phí vít neo đất của thanh = chi phí - giá theo độ dài.
  static int surcharge(Level level, Beam b) => b.cost - baseCost(level, b);

  static String money(int v) => '\$$v';

  bool get _anchorFee => level != null && Terrain.freeAnchoring;

  Widget _line(
    List<String> cells, {
    bool heading = false,
    bool shaded = false,
    bool total = false,
  }) {
    final flex = !_anchorFee
        ? const [14, 9, 8, 7]
        : const [13, 7, 6, 6, 6, 7];
    Widget cell(String text, int i) => WesternLabel(
      text,
      color: heading ? kBrassHi : kInk,
      size: 13,
      bold: heading || total,
      align: i < 2 ? TextAlign.start : TextAlign.end,
    );

    return Container(
      color: heading
          ? kLeather
          : (total ? kAmber.withValues(alpha: 0.28) : (shaded ? kRaised : null)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i == 1) const SizedBox(width: 8),
            Expanded(flex: flex[i], child: cell(cells[i], i)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lv = _anchorFee ? level : null;
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, b) in beams.indexed)
          _line([
            '${pointLabel(b.fromId)} – ${pointLabel(b.toId)}',
            b.material.shortName,
            '${b.length.toStringAsFixed(2).replaceAll('.', ',')} ô',
            if (lv != null) ...[
              money(baseCost(lv, b)),
              surcharge(lv, b) == 0 ? '–' : '+${money(surcharge(lv, b))}',
            ],
            money(b.cost),
          ], shaded: index.isEven),
      ],
    );
    final totalCost = beams.fold<int>(0, (sum, b) => sum + b.cost);
    final totalRow = !showTotal
        ? null
        : _line([
            'Tổng ${beams.length} thanh',
            '',
            '',
            if (lv != null) ...[
              money(beams.fold<int>(0, (sum, b) => sum + baseCost(lv, b))),
              money(beams.fold<int>(0, (sum, b) => sum + surcharge(lv, b))),
            ],
            money(totalCost),
          ], total: true);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
          child: _line([
            'Điểm nối',
            'Vật liệu',
            'Chiều dài',
            if (lv != null) ...['Giá thanh', 'Phụ phí neo'],
            'Chi phí',
          ], heading: true),
        ),
        if (scrollRows)
          Flexible(child: SingleChildScrollView(child: rows))
        else
          rows,
        ?totalRow,
      ],
    );
  }
}

class _Scenario {
  const _Scenario({
    required this.title,
    required this.info,
    required this.beams,
    required this.result,
  });

  final String title;
  final String info;
  final List<Beam> beams;
  final TestResult result;
}

class _PhysicsSummary {
  const _PhysicsSummary({
    required this.arrived,
    required this.peak,
    required this.broken,
  });
  final bool arrived;
  final double peak;
  final int broken;
}

Future<_PhysicsSummary> _runHeadless(
  Level level,
  List<Beam> beams,
  double multiplier,
) async {
  final sim = Simulation(level, beams, multiplier);
  var steps = 0;
  while (!sim.reachedEnd && !sim.failed && steps < 1200) {
    final chunkEnd = math.min(1200, steps + 120);
    while (!sim.reachedEnd && !sim.failed && steps < chunkEnd) {
      sim.step(1.0 / 60.0);
      steps++;
    }
    await Future<void>.delayed(Duration.zero);
  }
  return _PhysicsSummary(
    arrived: sim.reachedEnd && !sim.failed,
    peak: sim.maxStressEver,
    broken: sim.brokenCount,
  );
}

String _percent(double value) => '${(value * 100).round()}%';

String _verdict(_Scenario s) {
  final r = s.result;
  final connected = r.isContinuous
      ? 'Nối liền: ${r.pathAnchorIds.map(shortAnchorId).join(' → ')}'
      : 'Đứt đoạn';
  final money = r.isWithinBudget
      ? 'trong ngân sách, còn \$${r.remainingBudget}'
      : 'vượt ngân sách \$${-r.remainingBudget}';
  return '$connected · \$${r.totalCost} ($money) · ${r.passed ? 'ĐẠT' : 'KHÔNG ĐẠT'}';
}

String _buildMarkdown(
  Level level,
  List<_Scenario> scenarios,
  _PhysicsSummary? normal,
  _PhysicsSummary? overload,
) {
  final buf = StringBuffer()
    ..writeln('# TOPIC 25: BRIDGE BUILDER WITH BUDGET — BÁO CÁO MINH CHỨNG')
    ..writeln(
      '**Màn:** ${level.name} · **Ngân sách:** \$${level.budget} · **Hai đầu:** ${level.startAnchorId} → ${level.endAnchorId}',
    )
    ..writeln(
      '**Chi phí:** Cost(e) = round(chiều dài × đơn giá) + phí vít neo nếu có, tổng = Σ Cost(e)',
    );
  if (normal != null && overload != null) {
    buf
      ..writeln()
      ..writeln('## Kiểm chứng cơ học')
      ..writeln(
        '- Tải thường: ${normal.arrived ? 'xe qua được' : 'xe không qua được'}, ứng suất đỉnh ${_percent(normal.peak)}, gãy ${normal.broken}',
      )
      ..writeln(
        '- Quá tải: gãy ${overload.broken} thanh, ứng suất đỉnh ${_percent(overload.peak)}',
      );
  }
  for (final s in scenarios) {
    buf
      ..writeln()
      ..writeln('## ${s.title}')
      ..writeln(_verdict(s))
      ..writeln()
      ..writeln('| # | Từ → Đến | Vật liệu | Chiều dài | Đơn giá | Chi phí |')
      ..writeln('|---|---|---|---|---|---|');
    for (var i = 0; i < s.beams.length; i++) {
      final b = s.beams[i];
      buf.writeln(
        '| ${i + 1} | ${shortAnchorId(b.fromId)} → ${shortAnchorId(b.toId)} | ${b.material.shortName} | ${b.length.toStringAsFixed(2)} | \$${b.material == BridgeMaterial.road ? level.unitRate : b.material.unitRate} | \$${b.cost} |',
      );
    }
    final total = s.beams.fold<int>(0, (sum, b) => sum + b.cost);
    buf.writeln('| Σ | ${s.beams.length} thanh | | | | \$$total |');
  }
  return buf.toString();
}

class ReportSheet extends StatefulWidget {
  const ReportSheet({super.key, required this.game, required this.onClose});
  final GameViewModel game;
  final VoidCallback onClose;

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  _PhysicsSummary? _normal;
  _PhysicsSummary? _overload;
  bool _copied = false;
  int _runToken = 0;
  int? _expandedScenario;

  @override
  void initState() {
    super.initState();
    _kickSimulation();
  }

  @override
  void didUpdateWidget(covariant ReportSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.game.level.id != widget.game.level.id) {
      _expandedScenario = null;
      _kickSimulation();
    }
  }

  Future<void> _kickSimulation() async {
    final token = ++_runToken;
    final level = widget.game.level;
    final sample = level.presetEvidence?.successful ?? widget.game.beams;
    if (sample.isEmpty) {
      setState(() {
        _normal = null;
        _overload = null;
      });
      return;
    }
    final norm = await _runHeadless(level, sample, 1.0);
    if (!mounted || token != _runToken) return;
    final over = await _runHeadless(level, sample, 0.04);
    if (!mounted || token != _runToken) return;
    setState(() {
      _normal = norm;
      _overload = over;
    });
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final level = game.level;
    final preset = level.presetEvidence;
    final recordBridge = Lattice.resolvable(
      level,
      game.store.bestSolution(level.id),
    );
    final rawScenarios = <(String, String, List<Beam>, bool)>[
      if (preset != null) ...[
        (
          '1. Thiết kế đứt đoạn',
          'Thuật toán BFS phát hiện không có đường liên tục nối hai bờ.',
          preset.disconnected,
          true,
        ),
        (
          '2. Nối liền nhưng vượt ngân sách',
          'Cầu đã thông nhưng tổng chi phí vượt giới hạn.',
          preset.overBudget,
          true,
        ),
        (
          '3. Thiết kế thành công',
          'Nối liền hai bờ với chi phí trong ngân sách.',
          preset.successful,
          true,
        ),
      ],
      if (recordBridge.isNotEmpty)
        (
          'Lời giải kỷ lục',
          'Bản cầu đã qua màn với chi phí thấp nhất đã lưu.',
          recordBridge,
          false,
        ),
      ('Thiết kế hiện tại', 'Cầu đang có trên bản vẽ.', game.beams, false),
    ];
    final scenarios = rawScenarios
        .map(
          (e) => _Scenario(
            title: e.$1,
            info: e.$2,
            beams: e.$3,
            result: Rules.evaluate(level, e.$3),
          ),
        )
        .toList();
    final sample = preset?.successful ?? game.beams;

    final String mechText;
    if (sample.isEmpty) {
      mechText = 'Chưa có dầm để mô phỏng.';
    } else if (_normal == null || _overload == null) {
      mechText = 'Đang mô phỏng…';
    } else {
      mechText =
          'Tải thường: ${_normal!.arrived ? 'xe qua được' : 'xe không qua được'}, đỉnh ${_percent(_normal!.peak)}, gãy ${_normal!.broken}\n'
          'Quá tải: gãy ${_overload!.broken}/${sample.length} thanh, đỉnh ${_percent(_overload!.peak)}';
    }

    return WesternSheet(
      title: 'Báo cáo và minh chứng',
      onClose: widget.onClose,
      maxWidth: 760,
      icon: WesternIconId.barChart,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Eyebrow(levelTag(level)),
                    WesternHeading(
                      level.title,
                      color: kInk,
                      size: TypeScale.title,
                      maxLines: 1,
                    ),
                    WesternLabel(
                      'Ngân sách \$${level.budget}',
                      color: kMute,
                      size: TypeScale.label,
                    ),
                  ],
                ),
              ),
              SecondaryButton(
                text: _copied ? 'Đã sao chép' : 'Sao chép Markdown',
                onClick: () {
                  Clipboard.setData(
                    ClipboardData(
                      text: _buildMarkdown(
                        level,
                        scenarios,
                        _normal,
                        _overload,
                      ),
                    ),
                  );
                  setState(() => _copied = true);
                },
                icon: _copied ? WesternIconId.check : WesternIconId.contentCopy,
              ),
            ],
          ),
          const SizedBox(height: Space.s),
          const Eyebrow('Kiểm chứng cơ học'),
          const SizedBox(height: 4),
          WesternLabel(mechText, color: kInk, size: TypeScale.body),
          const SizedBox(height: Space.s),
          const Eyebrow('Kịch bản'),
          const SizedBox(height: 6),
          for (var i = 0; i < scenarios.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Builder(
              builder: (context) {
                final s = scenarios[i];
                final result = s.result;
                final status = result.passed
                    ? 'Đạt'
                    : result.unmetReason ?? 'Mặt đường chưa nối liền hai bờ';
                final canLoad = rawScenarios[i].$4;
                final expanded = _expandedScenario == i;
                return Container(
                  decoration: BoxDecoration(
                    color: kRaised,
                    borderRadius: kCorner,
                    border: Border.all(color: kRule.withValues(alpha: 0.6)),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                WesternLabel(s.title, size: 16, bold: true),
                                WesternLabel(
                                  '$status · \$${result.totalCost}',
                                  color: s.result.passed ? kGo : kDanger,
                                  size: 13,
                                  bold: true,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Semantics(
                            expanded: expanded,
                            child: WesternChip(
                              text: expanded ? 'Thu gọn' : 'Chi tiết',
                              onClick: () => setState(() {
                                _expandedScenario = expanded ? null : i;
                              }),
                              color: kAmber,
                            ),
                          ),
                        ],
                      ),
                      if (expanded) ...[
                        const SizedBox(height: 4),
                        WesternLabel(s.info, color: kMute, size: 13),
                        if (result.isContinuous)
                          WesternLabel(
                            result.pathAnchorIds.map(shortAnchorId).join(' – '),
                            color: kInk,
                            size: 13,
                          ),
                        const SizedBox(height: 6),
                        _Diagram(level: level, beams: s.beams),
                        const SizedBox(height: 6),
                        if (s.beams.isEmpty)
                          const WesternLabel(
                            'Chưa có thanh nào trong sổ, cậu thợ.',
                            color: kMute,
                            size: 11,
                          )
                        else ...[
                          BeamTable(beams: s.beams, level: level),
                        ],
                        if (canLoad) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: SecondaryButton(
                              text: 'Nạp ra bản vẽ',
                              onClick: () => game.loadPreset(s.beams, s.title),
                              icon: WesternIconId.upload,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _Diagram extends StatelessWidget {
  const _Diagram({required this.level, required this.beams});
  final Level level;
  final List<Beam> beams;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: kCorner,
      child: ColoredBox(
        color: kRaised,
        child: SizedBox(
          height: 130,
          width: double.infinity,
          child: CustomPaint(
            painter: _DiagramPainter(level: level, beams: beams),
          ),
        ),
      ),
    );
  }
}

class _DiagramPainter extends CustomPainter {
  const _DiagramPainter({required this.level, required this.beams});
  final Level level;
  final List<Beam> beams;

  @override
  void paint(Canvas canvas, Size size) {
    final resolved = Lattice.resolve(level, beams);
    if (resolved.anchors.isEmpty) return;
    const pad = 12.0;
    var minX = resolved.anchors.first.x;
    var maxX = minX;
    var minY = resolved.anchors.first.y;
    var maxY = minY;
    for (final a in resolved.anchors) {
      if (a.x < minX) minX = a.x;
      if (a.x > maxX) maxX = a.x;
      if (a.y < minY) minY = a.y;
      if (a.y > maxY) maxY = a.y;
    }
    final spanX = math.max(1.0, maxX - minX);
    final spanY = math.max(1.0, maxY - minY);
    final scale = math.min(
      (size.width - 2 * pad) / spanX,
      (size.height - 2 * pad) / spanY,
    );
    final left = (size.width - spanX * scale) / 2.0;
    final top = (size.height - spanY * scale) / 2.0;
    Offset at(Anchor a) =>
        Offset(left + (a.x - minX) * scale, top + (a.y - minY) * scale);

    final byId = {for (final a in resolved.anchors) a.id: a};
    for (final b in beams) {
      final a = byId[b.fromId];
      final c = byId[b.toId];
      if (a == null || c == null) continue;
      canvas.drawLine(
        at(a),
        at(c),
        Paint()
          ..color = materialPaint(b.material)
          ..strokeWidth = 3.0,
      );
    }
    for (final a in resolved.anchors) {
      canvas.drawCircle(
        at(a),
        3.5,
        Paint()..color = a.isStart ? kGo : (a.isEnd ? kAmber : kWood),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DiagramPainter old) =>
      old.level != level || old.beams != beams;
}
