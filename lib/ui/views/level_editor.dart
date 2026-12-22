// Custom levels and the interactive terrain editor.
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';
import 'input_fields.dart';

// Giấy bản vẽ kỹ sư xanh (blueprint) phối da và đồng thau.
const Color _kBlueprint = Color(0xFF1E3A4C);
const Color _kBlueprintLine = Color(0xFFBFD6DC);

enum _EditTool {
  start('Điểm A'),
  end('Điểm B'),
  ground('Neo đất'),
  star('Sao'),
  rock('Đá ngầm');

  const _EditTool(this.label);
  final String label;
}

class _Draft {
  const _Draft({
    required this.anchors,
    this.stars = const [],
    this.rocks = const [],
  });

  final List<Anchor> anchors;
  final List<StarCheckpoint> stars;
  final List<Obstacle> rocks;

  _Draft copyWith({
    List<Anchor>? anchors,
    List<StarCheckpoint>? stars,
    List<Obstacle>? rocks,
  }) => _Draft(
    anchors: anchors ?? this.anchors,
    stars: stars ?? this.stars,
    rocks: rocks ?? this.rocks,
  );

  _Draft tap(_EditTool tool, int x, int y) {
    final id = 'a_${x}_$y';
    final px = x.toDouble();
    final py = y.toDouble();
    bool here(Anchor a) => a.x == px && a.y == py;
    final existing = anchors.where(here).firstOrNull;
    final others = anchors.where((a) => !here(a)).toList();

    switch (tool) {
      case _EditTool.start:
        return copyWith(
          anchors: [
            ...others.map((a) => a.copyWith(isStart: false)),
            Anchor(id: id, x: px, y: py, isGround: true, isStart: true),
          ],
        );
      case _EditTool.end:
        return copyWith(
          anchors: [
            ...others.map((a) => a.copyWith(isEnd: false)),
            Anchor(id: id, x: px, y: py, isGround: true, isEnd: true),
          ],
        );
      case _EditTool.ground:
        if (existing == null) {
          return copyWith(
            anchors: [
              ...anchors,
              Anchor(id: id, x: px, y: py, isGround: true),
            ],
          );
        }
        if (existing.isStart || existing.isEnd) return this;
        return copyWith(anchors: others);
      case _EditTool.star:
        final hit = stars
            .where((s) => (s.x - px).abs() < 0.2 && (s.y - py).abs() < 0.2)
            .toSet();
        if (hit.isNotEmpty) {
          return copyWith(stars: stars.where((s) => !hit.contains(s)).toList());
        }
        return copyWith(
          stars: [
            ...stars,
            StarCheckpoint(
              id: 'star_${x}_$y',
              x: px,
              y: py,
              label: 'Sao ($x, $y)',
            ),
          ],
        );
      case _EditTool.rock:
        final hit = rocks
            .where(
              (r) =>
                  (r.x + r.width / 2 - px).abs() < 0.45 &&
                  (r.y + r.height / 2 - py).abs() < 0.45,
            )
            .toSet();
        if (hit.isNotEmpty) {
          return copyWith(rocks: rocks.where((r) => !hit.contains(r)).toList());
        }
        return copyWith(
          rocks: [
            ...rocks,
            Obstacle(
              id: 'rock_${x}_$y',
              x: math.max(0.2, x - 0.55),
              y: math.max(0.2, y - 0.55),
              width: 1.1,
              height: 1.4,
              label: 'Đá ngầm cản đường',
              type: 'rock',
            ),
          ],
        );
    }
  }

  _Draft resize(int oldWidth, int width, int height) {
    final oldEdge = oldWidth - 1.0;
    final edge = width - 1.0;
    final moveBank =
        width != oldWidth &&
        anchors.any((a) => a.isEnd && a.x == oldEdge) &&
        !anchors.any((a) => a.isStart && a.x >= edge);
    final bank = moveBank
        ? anchors
              .where((a) => a.x == oldEdge && a.y < height)
              .map(
                (a) =>
                    a.copyWith(x: edge, id: 'a_${edge.toInt()}_${a.y.toInt()}'),
              )
              .toList()
        : const <Anchor>[];
    final kept = anchors
        .where(
          (anchor) =>
              anchor.x < width &&
              anchor.y < height &&
              (!moveBank || anchor.x != oldEdge) &&
              !bank.any((b) => b.x == anchor.x && b.y == anchor.y),
        )
        .toList();
    return _Draft(
      anchors: [...kept, ...bank],
      stars: stars.where((s) => s.x < width && s.y < height).toList(),
      rocks: rocks.where((r) => r.x < width && r.y < height).toList(),
    );
  }

  _Draft fill(int w, int h) {
    final start = anchors.where((a) => a.isStart).firstOrNull;
    final deck = start?.y.toInt() ?? 2;
    final next = [...anchors];
    void add(Anchor a) {
      if (!next.any((x) => x.x == a.x && x.y == a.y)) next.add(a);
    }

    if (start == null) {
      add(
        Anchor(
          id: 'a_0_$deck',
          x: 0.0,
          y: deck.toDouble(),
          isGround: true,
          isStart: true,
        ),
      );
    }
    if (!anchors.any((a) => a.isEnd)) {
      add(
        Anchor(
          id: 'a_${w - 1}_$deck',
          x: w - 1.0,
          y: deck.toDouble(),
          isGround: true,
          isEnd: true,
        ),
      );
    }
    if (deck + 1 < h) {
      add(Anchor(id: 'a_0_${deck + 1}', x: 0.0, y: deck + 1.0, isGround: true));
      add(
        Anchor(
          id: 'a_${w - 1}_${deck + 1}',
          x: w - 1.0,
          y: deck + 1.0,
          isGround: true,
        ),
      );
    }
    return copyWith(anchors: next);
  }
}

_Draft _templateDraft() => _Draft(
  anchors: const [
    Anchor(id: 'a_0_2', x: 0.0, y: 2.0, isGround: true, isStart: true),
    Anchor(id: 'a_0_3', x: 0.0, y: 3.0, isGround: true),
    Anchor(id: 'a_5_2', x: 5.0, y: 2.0, isGround: true, isEnd: true),
    Anchor(id: 'a_5_3', x: 5.0, y: 3.0, isGround: true),
  ],
  stars: const [
    StarCheckpoint(id: 'star_c_1', x: 2.0, y: 2.0, label: 'Sao Giữa Cầu'),
  ],
);

final List<VehicleSpec> _editorVehicles = [
  VehicleSpec(
    id: 'v1',
    name: VehicleType.suv.label,
    type: VehicleType.suv,
    weight: 0.75,
    speed: 0.44,
    delaySeconds: 0.0,
    color: 0xFF38BDF8,
  ),
  VehicleSpec(
    id: 'v1',
    name: VehicleType.sports.label,
    type: VehicleType.sports,
    weight: 0.75,
    speed: 0.46,
    delaySeconds: 0.0,
    color: 0xFF38BDF8,
  ),
  VehicleSpec(
    id: 'v1',
    name: VehicleType.delivery.label,
    type: VehicleType.delivery,
    weight: 0.95,
    speed: 0.44,
    delaySeconds: 0.0,
    color: 0xFFF59E0B,
  ),
  VehicleSpec(
    id: 'v1',
    name: VehicleType.truck.label,
    type: VehicleType.truck,
    weight: 1.25,
    speed: 0.43,
    delaySeconds: 0.0,
    color: 0xFF10B981,
  ),
  VehicleSpec(
    id: 'v1',
    name: VehicleType.firetruck.label,
    type: VehicleType.firetruck,
    weight: 1.45,
    speed: 0.41,
    delaySeconds: 0.0,
    color: 0xFFEF4444,
  ),
];

class LevelEditorSheet extends StatefulWidget {
  const LevelEditorSheet({
    super.key,
    required this.game,
    required this.onClose,
  });

  final GameViewModel game;
  final VoidCallback onClose;

  @override
  State<LevelEditorSheet> createState() => _LevelEditorSheetState();
}

class _LevelEditorSheetState extends State<LevelEditorSheet> {
  late final Level? _initial = widget.game.editing;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  final ScrollController _configurationScroll = ScrollController();
  late String _biome;
  late int _budget;
  late int _width;
  late int _height;
  _EditTool _tool = _EditTool.ground;
  late _Draft _draft;
  late VehicleSpec _vehicle;
  late VehicleStart _vehicleStart;
  late bool _boat;
  String _error = '';
  int _section = 0;

  static const List<VehicleStart> _starts = [
    VehicleStart.near,
    VehicleStart.road,
    VehicleStart.outpost,
    VehicleStart.approach,
  ];

  @override
  void initState() {
    super.initState();
    final init = _initial;
    _nameCtrl = TextEditingController(text: init?.name ?? _defaultName());
    _descCtrl = TextEditingController(
      text:
          init?.description ??
          'Kết nối điểm A và điểm B sao cho xe vượt qua an toàn!',
    );
    _biome = init?.biome ?? 'sunset';
    _budget = init?.budget ?? 850;
    _width = (init?.gridWidth ?? 6).clamp(5, 12);
    _height = (init?.gridHeight ?? 6).clamp(5, 7);
    _draft = init != null
        ? _Draft(
            anchors: init.anchors.where(Lattice.isFixed).toList(),
            stars: init.starCheckpoints,
            rocks: init.obstacles.where((o) => o.type == 'rock').toList(),
          )
        : _templateDraft();
    _vehicle = init?.testVehicle ?? _editorVehicles.first;
    _vehicleStart = init != null
        ? (init.vehicleStart == VehicleStart.approach &&
                  init.dirtApproach == null
              ? VehicleStart.near
              : init.vehicleStart)
        : VehicleStart.near;
    _boat = init?.boatChallenge?.enabled == true;
    _nameCtrl.addListener(_refresh);
    _descCtrl.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Tên mặc định chưa trùng màn nào: "Nhịp Cầu Sáng Tạo", rồi "… 2", "… 3".
  String _defaultName() {
    final taken = {for (final l in widget.game.customLevels) l.name};
    const base = 'Màn Tự Tạo: Nhịp Cầu Sáng Tạo';
    if (!taken.contains(base)) return base;
    for (var n = 2; ; n++) {
      if (!taken.contains('$base $n')) return '$base $n';
    }
  }

  /// Tên đã có (màn tự tạo khác + màn có sẵn) để chặn trùng.
  Iterable<String> get _takenNames => [
    for (final l in widget.game.customLevels)
      if (l.id != _initial?.id) l.name,
    for (final l in Levels.all) l.name,
  ];

  String? get _nameError =>
      InputRules.levelName(_nameCtrl.text, taken: _takenNames);

  String? get _descError => InputRules.levelDescription(_descCtrl.text);

  Anchor? get _startPoint => _draft.anchors.where((a) => a.isStart).firstOrNull;
  Anchor? get _endPoint => _draft.anchors.where((a) => a.isEnd).firstOrNull;

  /// Mọi lỗi nhập hiện tại, theo thứ tự hiển thị (rỗng = lưu được).
  List<InputIssue> get _issues => [
    if (InputRules.customLevelCount(
          widget.game.customLevels.length,
          isNew: _initial == null,
        )
        case final e?)
      InputIssue('count', e),
    if (_nameError case final e?) InputIssue('name', e),
    if (_descError case final e?) InputIssue('description', e),
    if (InputRules.budget(_budget) case final e?) InputIssue('budget', e),
    if (InputRules.grid(_width, _height) case final e?) InputIssue('grid', e),
    if (InputRules.endpoints(
          _startPoint,
          _endPoint,
          width: _width,
          height: _height,
        )
        case final e?)
      InputIssue('endpoints', e),
    if (InputRules.groundAnchors(_draft.anchors) case final e?)
      InputIssue('anchors', e),
    if (InputRules.vehicle(_vehicle) case final e?) InputIssue('vehicle', e),
  ];

  @override
  void dispose() {
    _nameCtrl.removeListener(_refresh);
    _descCtrl.removeListener(_refresh);
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _configurationScroll.dispose();
    super.dispose();
  }

  void _resize(int w, int h) {
    setState(() {
      _draft = _draft.resize(_width, w, h);
      _width = w;
      _height = h;
    });
  }

  void _save() {
    final issues = _issues;
    if (issues.isNotEmpty) {
      setState(() {
        _error = issues.first.message;
        if (issues.first.field == 'name' || issues.first.field == 'description') {
          _section = 0;
        }
      });
      widget.game.sfx.error();
      return;
    }
    final start = _startPoint!;
    final end = _endPoint!;
    final water = Obstacle(
      id: 'custom_water',
      x: 0.5,
      y: _height - 1.5,
      width: math.max(2.0, _width - 2.0),
      height: 1.4,
      label: 'Lòng sông sâu',
      type: 'water',
    );
    final name = InputRules.normalize(_nameCtrl.text);
    final desc = InputRules.normalize(_descCtrl.text).isEmpty
        ? 'Màn chơi tự thiết kế.'
        : InputRules.normalize(_descCtrl.text);

    final rejected = widget.game.saveCustom(
      Level(
        id: _initial?.id ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000),
        name: name,
        subtitle: 'Custom Sandbox Engineering',
        description: desc,
        biome: _biome,
        budget: _budget,
        startAnchorId: start.id,
        endAnchorId: end.id,
        gridWidth: _width,
        gridHeight: _height,
        unitRate: 100,
        maxBeamLength: 2.3,
        vehicleWeight: _vehicle.weight,
        convoy: [_vehicle],
        vehicleStart: _vehicleStart,
        dirtApproach: _vehicleStart == VehicleStart.approach
            ? (_initial?.dirtApproach ??
                  const DirtApproach(
                    run: 3.0,
                    drop: 1.05,
                    apron: 0.6,
                    speedBoost: 0.65,
                  ))
            : null,
        starCheckpoints: _draft.stars,
        boatChallenge: _boat
            ? BoatChallenge(
                enabled: true,
                x: (_width - 1) / 2.0,
                minClearanceY: math.max(1.8, math.min(start.y, end.y) - 0.15),
                label: 'Tĩnh không luồng tàu buồm',
              )
            : null,
        anchors: _draft.anchors,
        obstacles: [..._draft.rocks, water],
        isCustom: true,
      ),
    );
    // Lớp lưu trữ kiểm lại; nếu từ chối thì hiện lý do ngay trong trình chỉnh.
    if (rejected.isNotEmpty && mounted) {
      setState(() => _error = rejected.first.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final configuration = ListView(
      key: ValueKey(_section),
      controller: _configurationScroll,
      padding: const EdgeInsets.fromLTRB(2, 10, 6, 0),
      children: _section == 1
          ? [
              const Eyebrow('Xe thử tải'),
              const SizedBox(height: 4),
              for (var r = 0; r < _editorVehicles.length; r += 2) ...[
                if (r > 0) const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: WesternChip(
                        text: _editorVehicles[r].type.label,
                        onClick: () =>
                            setState(() => _vehicle = _editorVehicles[r]),
                        selected: _vehicle.type == _editorVehicles[r].type,
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (r + 1 < _editorVehicles.length)
                      Expanded(
                        child: WesternChip(
                          text: _editorVehicles[r + 1].type.label,
                          onClick: () =>
                              setState(() => _vehicle = _editorVehicles[r + 1]),
                          selected:
                              _vehicle.type == _editorVehicles[r + 1].type,
                        ),
                      )
                    else
                      const Expanded(child: SizedBox()),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              const Eyebrow('Vị trí xuất phát'),
              const SizedBox(height: 4),
              for (final s in _starts) ...[
                WesternChip(
                  text: s.label,
                  onClick: () => setState(() => _vehicleStart = s),
                  selected: _vehicleStart == s,
                ),
                const SizedBox(height: 6),
              ],
              WesternToggle(
                text: 'Tàu thủy qua gầm cầu',
                checked: _boat,
                onChange: (v) => setState(() => _boat = v),
              ),
            ]
          : [
              PaperTextField(
                label: 'Tên màn',
                controller: _nameCtrl,
                error: _nameError,
                maxChars: InputRules.nameMax,
                hint: 'Chữ, số và dấu câu thường, ${InputRules.nameMin}-${InputRules.nameMax} ký tự.',
              ),
              const SizedBox(height: 8),
              PaperTextField(
                label: 'Mô tả',
                controller: _descCtrl,
                singleLine: false,
                error: _descError,
                maxChars: InputRules.descriptionMax,
              ),
              const SizedBox(height: 8),
              const Eyebrow('Khung cảnh'),
              const SizedBox(height: 4),
              Row(
                children: [
                  for (final (i, entry) in const [
                    ('daylight', 'Nắng'),
                    ('sunset', 'Hoàng hôn'),
                    ('alpine', 'Tuyết'),
                  ].indexed) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: WesternChip(
                        text: entry.$2,
                        onClick: () => setState(() => _biome = entry.$1),
                        selected: _biome == entry.$1,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Expanded(child: Eyebrow('Ngân sách')),
                  Text(
                    '\$$_budget',
                    style: const TextStyle(
                      color: kInk,
                      fontFamily: 'RokkittSlab',
                      fontSize: 16,
                      height: 20 / 16,
                    ),
                  ),
                ],
              ),
              WoodSlider(
                value: (_budget - InputRules.budgetMin) /
                    (InputRules.budgetMax - InputRules.budgetMin),
                onChange: (v) {
                  setState(() {
                    _budget =
                        ((InputRules.budgetMin +
                                    v *
                                        (InputRules.budgetMax -
                                            InputRules.budgetMin)) /
                                InputRules.budgetStep)
                            .round() *
                        InputRules.budgetStep;
                  });
                },
                label: 'Ngân sách',
              ),
              const SizedBox(height: 4),

              _StepperRow(
                label: 'Chiều rộng: $_width cột',
                onLess: () {
                  if (_width > InputRules.gridWidthMin) {
                    _resize(_width - 1, _height);
                  }
                },
                onMore: () {
                  if (_width < InputRules.gridWidthMax) {
                    _resize(_width + 1, _height);
                  }
                },
              ),
              const SizedBox(height: 6),
              _StepperRow(
                label: 'Chiều cao: $_height tầng',
                onLess: () {
                  if (_height > InputRules.gridHeightMin) {
                    _resize(_width, _height - 1);
                  }
                },
                onMore: () {
                  if (_height < InputRules.gridHeightMax) {
                    _resize(_width, _height + 1);
                  }
                },
              ),
              const SizedBox(height: 8),
            ],
    );
    final canvas = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: WesternLabel('Bố trí', size: 17, bold: true)),
            WesternLabel('$_width cột × $_height tầng', color: kMute, size: 13),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: _EditorGrid(
            draft: _draft,
            width: _width,
            height: _height,
            boat: _boat,
            onTap: (x, y) {
              setState(() {
                _error = '';
                _draft = _draft.tap(_tool, x, y);
              });
            },
          ),
        ),
        const SizedBox(height: 6),
        WorkshopTabs(
          labels: [for (final tool in _EditTool.values) tool.label],
          selected: _tool.index,
          onSelect: (index) => setState(() => _tool = _EditTool.values[index]),
        ),
      ],
    );
    return WesternSheet(
      title: _initial == null ? 'Thiết kế màn chơi' : 'Sửa màn chơi',
      onClose: widget.onClose,
      maxWidth: 840,
      scroll: false,
      icon: WesternIconId.edit,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 590;
          final active = wide && _section == 2 ? 0 : _section;
          final tabs = WorkshopTabs(
            labels: [if (!wide) 'Bố trí', 'Thông tin', 'Thử tải'],
            selected: wide ? active : (_section == 2 ? 0 : _section + 1),
            onSelect: (index) => setState(() {
              _section = wide ? index : const [2, 0, 1][index];
            }),
          );
          return Column(
            children: [
              Expanded(
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                tabs,
                                Expanded(
                                  child: RawScrollbar(
                                    controller: _configurationScroll,
                                    thumbVisibility: true,
                                    thumbColor: kRule,
                                    radius: const Radius.circular(4),
                                    child: configuration,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          const SizedBox(
                            width: 1,
                            child: ColoredBox(color: kRule),
                          ),
                          const SizedBox(width: 14),
                          Expanded(flex: 8, child: canvas),
                        ],
                      )
                    : Column(
                        children: [
                          tabs,
                          const SizedBox(height: 5),
                          Expanded(
                            child: _section == 2 ? canvas : configuration,
                          ),
                        ],
                      ),
              ),
              if (_issues.isNotEmpty || _error.isNotEmpty)
                Padding(
                  key: const ValueKey<String>('editor-error'),
                  padding: const EdgeInsets.only(top: 4),
                  child: WesternLabel(
                    _issues.isNotEmpty ? _issues.first.message : _error,
                    color: kDanger,
                    size: 13,
                    bold: true,
                  ),
                ),
              const SizedBox(height: 6),
              const SizedBox(
                height: 1,
                child: ColoredBox(color: kRule, child: SizedBox.expand()),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: WesternChip(
                            text: 'Tự điền neo',
                            onClick: () => setState(
                              () => _draft = _draft.fill(_width, _height),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: WesternChip(
                            text: 'Xóa trắng',
                            onClick: () => setState(
                              () => _draft = const _Draft(anchors: []),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  WesternChip(
                    text: 'Lưu & chơi',
                    enabled: _issues.isEmpty,
                    onClick: _save,
                    onDisabledTap: _save,
                    icon: WesternIconId.playArrow,
                    fill: kActionGold,
                    textSize: 14,
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.label,
    required this.onLess,
    required this.onMore,
  });

  final String label;
  final VoidCallback onLess;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: kInk,
              fontFamily: 'RokkittBody',
              fontSize: TypeScale.body,
              height: 19 / 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        WesternChip(text: '−', onClick: onLess, textSize: 18),
        const SizedBox(width: 8),
        WesternChip(text: '+', onClick: onMore, textSize: 18),
      ],
    );
  }
}

class _EditorGrid extends StatelessWidget {
  const _EditorGrid({
    required this.draft,
    required this.width,
    required this.height,
    required this.boat,
    required this.onTap,
  });

  final _Draft draft;
  final int width;
  final int height;
  final bool boat;
  final void Function(int x, int y) onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ColoredBox(
            color: _kBlueprint,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                const pad = 18.0;
                if (w <= 2 * pad || h <= 2 * pad) return;
                final x =
                    ((details.localPosition.dx - pad) /
                            (w - 2 * pad) *
                            (width - 1))
                        .round();
                final y =
                    ((details.localPosition.dy - pad) /
                            (h - 2 * pad) *
                            (height - 1))
                        .round();
                if (x >= 0 && x < width && y >= 0 && y < height) {
                  onTap(x, y);
                }
              },
              child: CustomPaint(
                size: Size(w, h),
                painter: _EditorGridPainter(
                  draft: draft,
                  width: width,
                  height: height,
                  boat: boat,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EditorGridPainter extends CustomPainter {
  const _EditorGridPainter({
    required this.draft,
    required this.width,
    required this.height,
    required this.boat,
  });

  final _Draft draft;
  final int width;
  final int height;
  final bool boat;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 18.0;
    final cellX = (size.width - 2 * pad) / math.max(1, width - 1);
    final cellY = (size.height - 2 * pad) / math.max(1, height - 1);
    Offset at(double x, double y) => Offset(pad + x * cellX, pad + y * cellY);

    // Lưới mịn nền giấy xanh.
    final fine = Paint()
      ..color = _kBlueprintLine.withValues(alpha: 0.07)
      ..strokeWidth = 0.6;
    for (var gx = 0.0; gx < size.width; gx += 10) {
      canvas.drawLine(Offset(gx, 0), Offset(gx, size.height), fine);
    }
    for (var gy = 0.0; gy < size.height; gy += 10) {
      canvas.drawLine(Offset(0, gy), Offset(size.width, gy), fine);
    }

    // Mặt nước: nét gạch chéo như bản vẽ.
    final waterTop = at(0.0, height - 1.5).dy;
    final hatch = Paint()
      ..color = _kBlueprintLine.withValues(alpha: 0.28)
      ..strokeWidth = 1.0;
    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(0, waterTop, size.width, size.height - waterTop),
    );
    for (var hx = -size.height; hx < size.width; hx += 9) {
      canvas.drawLine(
        Offset(hx, size.height),
        Offset(hx + size.height - waterTop, waterTop),
        hatch,
      );
    }
    canvas.restore();
    canvas.drawLine(
      Offset(0, waterTop),
      Offset(size.width, waterTop),
      Paint()
        ..color = _kBlueprintLine.withValues(alpha: 0.6)
        ..strokeWidth = 1.2,
    );

    final gridPaint = Paint()
      ..color = _kBlueprintLine.withValues(alpha: 0.32)
      ..strokeWidth = 1.0;
    for (var x = 0; x < width; x++) {
      canvas.drawLine(
        at(x.toDouble(), 0.0),
        at(x.toDouble(), height - 1.0),
        gridPaint,
      );
    }
    for (var y = 0; y < height; y++) {
      canvas.drawLine(
        at(0.0, y.toDouble()),
        at(width - 1.0, y.toDouble()),
        gridPaint,
      );
    }

    // Khung bản vẽ và nhãn góc.
    canvas.drawRect(
      Rect.fromLTWH(4, 4, size.width - 8, size.height - 8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = _kBlueprintLine.withValues(alpha: 0.7),
    );
    final label = TextPainter(
      text: TextSpan(
        text: 'BẢN VẼ KỸ SƯ · $width×$height',
        style: TextStyle(
          color: _kBlueprintLine.withValues(alpha: 0.75),
          fontFamily: 'RokkittSlab',
          fontSize: 9,
          letterSpacing: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(
      canvas,
      Offset(size.width - label.width - 10, size.height - label.height - 7),
    );

    if (boat) {
      canvas.drawLine(
        at((width - 1) / 2.0, 0.0),
        at((width - 1) / 2.0, height - 1.0),
        Paint()
          ..color = _kBlueprintLine.withValues(alpha: 0.5)
          ..strokeWidth = 6.0,
      );
    }

    for (final r in draft.rocks) {
      canvas.drawRect(
        at(r.x, r.y) & Size(r.width * cellX, r.height * cellY),
        Paint()..color = kLeatherHi.withValues(alpha: 0.85),
      );
      canvas.drawRect(
        at(r.x, r.y) & Size(r.width * cellX, r.height * cellY),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = kBrassHi,
      );
    }

    for (final a in draft.anchors) {
      final color = a.isStart
          ? const Color(0xFFB5D08A)
          : a.isEnd
          ? const Color(0xFFF0A36B)
          : a.isGround
          ? kBrassHi
          : kCream;
      final center = at(a.x, a.y);
      canvas.drawCircle(
        center,
        7.0,
        Paint()
          ..color = color
          ..style = a.isGround ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      if (a.isStart || a.isEnd) {
        final tp = TextPainter(
          text: TextSpan(
            text: a.isStart ? 'A' : 'B',
            style: TextStyle(
              color: color,
              fontFamily: 'RokkittBody',
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, center + const Offset(8.0, -18.0));
      }
    }

    for (final s in draft.stars) {
      final tp = TextPainter(
        text: const TextSpan(
          text: '★',
          style: TextStyle(color: Color(0xFFE0B458), fontSize: 18),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, at(s.x, s.y) - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _EditorGridPainter old) =>
      old.draft != draft ||
      old.width != width ||
      old.height != height ||
      old.boat != boat;
}
