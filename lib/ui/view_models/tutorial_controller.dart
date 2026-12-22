// Hướng dẫn tương tác Màn 1-4 (và bản chung cho mọi màn khi xem lại): chuỗi các
// bước, mỗi bước có lời điện tín, chỗ cần chỉ trên cảnh/HUD và điều kiện tự
// chuyển bước khi người chơi làm đúng. Controller chỉ ĐỌC trạng thái ván chơi.
import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../core/api.dart';
import '../../data/tutorial_store.dart';
import 'game_view_model.dart';

/// Cách chỉ: kéo từ khớp này sang khớp kia, giữ rồi kéo, chạm một chỗ trên HUD.
enum TutorialAction { drag, hold, tap }

class TutorialFocus {
  const TutorialFocus.drag(String from, String to)
    : action = TutorialAction.drag,
      fromId = from,
      toId = to,
      spot = null;

  const TutorialFocus.hold(String joint)
    : action = TutorialAction.hold,
      fromId = joint,
      toId = null,
      spot = null;

  const TutorialFocus.spot(String this.spot)
    : action = TutorialAction.tap,
      fromId = null,
      toId = null;

  final TutorialAction action;
  final String? fromId;
  final String? toId;

  /// Mã vùng trên HUD (xem `TutorialSpot`): `tray-wood`, `run`, `tool-symmetry`...
  final String? spot;
}

/// Ảnh chụp bộ đếm lúc vào bước, để biết người chơi vừa làm gì mới.
class TutorialBaseline {
  const TutorialBaseline({this.moves = 0, this.braces = 0, this.views = 0});
  final int moves;
  final int braces;
  final int views;
}

class TutorialStep {
  const TutorialStep({
    required this.id,
    required this.text,
    required this.done,
    this.focus,
    this.optional = false,
  });

  final String id;

  /// Lời điện tín giọng miền Tây.
  final String text;
  final bool Function(GameViewModel game, TutorialBaseline base) done;
  final TutorialFocus? Function(GameViewModel game)? focus;

  /// Bước thử cho biết: có nút "Để sau" để qua bước.
  final bool optional;
}

// ---- Truy vấn thiết kế dùng chung cho các bước ----

Set<String> _deckReach(GameViewModel g) {
  final adj = <String, Set<String>>{};
  for (final b in g.beams) {
    if (!b.material.isRoadSurface) continue;
    (adj[b.fromId] ??= {}).add(b.toId);
    (adj[b.toId] ??= {}).add(b.fromId);
  }
  final seen = <String>{g.level.startAnchorId};
  final queue = <String>[g.level.startAnchorId];
  while (queue.isNotEmpty) {
    final id = queue.removeLast();
    for (final n in adj[id] ?? const <String>{}) {
      if (seen.add(n)) queue.add(n);
    }
  }
  return seen;
}

bool tutorialDeckConnected(GameViewModel g) =>
    _deckReach(g).contains(g.level.endAnchorId);

bool _hasRoad(GameViewModel g) => g.beams.any((b) => b.material.isRoadSurface);

List<Beam> _planSupports(GameViewModel g) => [
  for (final b in g.level.presetEvidence?.successful ?? const <Beam>[])
    if (!b.material.isRoadSurface) b,
];

bool _spans(Beam a, Beam b) =>
    (a.fromId == b.fromId && a.toId == b.toId) ||
    (a.fromId == b.toId && a.toId == b.fromId);

int _supportCount(GameViewModel g) =>
    g.beams.where((b) => !b.material.isRoadSurface).length;

bool tutorialSupportsDone(GameViewModel g) {
  final plan = _planSupports(g);
  if (plan.isEmpty) return _supportCount(g) >= 2;
  final covered = plan
      .where(
        (p) => g.beams.any((b) => !b.material.isRoadSurface && _spans(b, p)),
      )
      .length;
  return covered >= plan.length || _supportCount(g) >= plan.length;
}

TutorialFocus? _deckFocus(GameViewModel g) {
  final plan = g.level.presetEvidence?.successful;
  if (plan == null) return null;
  final reached = _deckReach(g);
  for (final b in plan) {
    if (!b.material.isRoadSurface) continue;
    final a = reached.contains(b.fromId);
    final c = reached.contains(b.toId);
    if (a != c) {
      return a
          ? TutorialFocus.drag(b.fromId, b.toId)
          : TutorialFocus.drag(b.toId, b.fromId);
    }
  }
  return null;
}

TutorialFocus? _supportFocus(GameViewModel g) {
  final fixed = {
    for (final a in g.base.anchors)
      if (a.isGround || a.isStart || a.isEnd) a.id,
  };
  for (final p in _planSupports(g)) {
    if (g.beams.any((b) => !b.material.isRoadSurface && _spans(b, p))) {
      continue;
    }
    // Kéo từ neo cố định (mỏm đá / cột) lên khớp mặt đường.
    final fromFixed = fixed.contains(p.fromId) || !fixed.contains(p.toId);
    return fromFixed
        ? TutorialFocus.drag(p.fromId, p.toId)
        : TutorialFocus.drag(p.toId, p.fromId);
  }
  return null;
}

TutorialFocus? _holdFocus(GameViewModel g) {
  final byId = {for (final a in g.level.anchors) a.id: a};
  for (final b in g.beams) {
    if (!b.material.isRoadSurface) continue;
    for (final id in [b.fromId, b.toId]) {
      final a = byId[id];
      if (a != null && Lattice.isFree(a)) return TutorialFocus.hold(id);
    }
  }
  return null;
}

TutorialStep _deckStep(String text, {String id = 'deck'}) => TutorialStep(
  id: id,
  text: text,
  done: (g, _) => tutorialDeckConnected(g),
  focus: _deckFocus,
);

TutorialStep _pickStep(BridgeMaterial m, String text) => TutorialStep(
  id: 'pick-${m.name}',
  text: text,
  done: (g, _) => g.material == m,
  focus: (_) => TutorialFocus.spot('tray-${m.name}'),
);

TutorialStep _supportStep(String text) => TutorialStep(
  id: 'supports',
  text: text,
  done: (g, _) => tutorialSupportsDone(g),
  focus: _supportFocus,
);

TutorialStep _runStep([
  String text = 'Cầu xong rồi! Bấm Chạy thử cho xe qua nghen.',
]) => TutorialStep(
  id: 'run',
  text: text,
  done: (g, _) => g.inOrbit,
  focus: (_) => const TutorialFocus.spot('run'),
);

/// Kịch bản của từng màn. Màn 1-4 có lời riêng; màn khác dùng bản chung.
List<TutorialStep> tutorialStepsFor(Level level, {bool hasPlan = true}) {
  switch (level.id) {
    case 1:
      return [
        TutorialStep(
          id: 'deck-start',
          text: 'Chạm bờ đất để neo, kéo sang phải nối mặt đường.',
          done: (g, _) => _hasRoad(g),
          focus: _deckFocus,
        ),
        _deckStep(
          'Kéo nối tiếp từng ô tới bờ bên kia nghen.',
          id: 'deck-finish',
        ),
        _pickStep(
          BridgeMaterial.wood,
          'Mặt đường hổng tự đứng. Chọn Gỗ ở hòm dưới.',
        ),
        _supportStep('Neo gỗ vào đất dưới vực, chống thành tam giác.'),
        _runStep(),
      ];
    case 2:
      return [
        _deckStep('Bờ kia cao hơn: kéo nối đường dốc lên nghen.'),
        _pickStep(BridgeMaterial.wood, 'Giờ chọn Gỗ để chống mặt đường nè.'),
        _supportStep('Neo gỗ vào đất bên dưới, chống thành tam giác.'),
        TutorialStep(
          id: 'view-angle',
          text: 'Bấm Góc nhìn để xem cầu 2D hay 3D nghiêng nè.',
          optional: true,
          done: (g, base) => g.viewPanelOpens > base.views,
          focus: (_) => const TutorialFocus.spot('tool-view'),
        ),
        TutorialStep(
          id: 'move-joint',
          text: 'Giữ ngón vào khớp sáng rồi kéo để nhích nó.',
          optional: true,
          done: (g, base) => g.moveCommits > base.moves,
          focus: _holdFocus,
        ),
        _runStep(),
      ];
    case 3:
      return [
        _deckStep('Sông xiết quá: trải mặt đường qua hai bờ trước.'),
        TutorialStep(
          id: 'symmetry',
          text: 'Bật Đối xứng: xây nửa cầu, nửa kia tự theo.',
          done: (g, _) => g.symmetry,
          focus: (_) => const TutorialFocus.spot('tool-symmetry'),
        ),
        _pickStep(
          BridgeMaterial.cable,
          'Chọn Cáp: nhẹ, rẻ, kéo căng gánh được xe tải.',
        ),
        _supportStep('Kéo cáp từ cột neo xuống khớp để treo cầu.'),
        _runStep(),
      ];
    case 4:
      return [
        _deckStep('Hai nhịp qua trụ giữa: nối ba mỏm đá trước.'),
        _pickStep(
          BridgeMaterial.steel,
          'Xe cứu hỏa nặng lắm. Chọn Thép ở hòm dưới.',
        ),
        _supportStep('Neo thép vào chân trụ và bờ, chống từng nhịp.'),
        TutorialStep(
          id: 'analysis',
          text: 'Bật Phân tích: thanh càng đỏ càng dễ gãy.',
          optional: true,
          done: (g, _) => g.analysis,
          focus: (_) => const TutorialFocus.spot('tool-analysis'),
        ),
        TutorialStep(
          id: 'brace',
          text: 'Ô vuông lỏng? Bấm Chống chéo cho máy thêm chéo.',
          optional: true,
          done: (g, base) => g.braceUses > base.braces,
          focus: (_) => const TutorialFocus.spot('tool-brace'),
        ),
        _runStep(),
      ];
  }
  if (!hasPlan) {
    return [
      TutorialStep(
        id: 'free',
        text: 'Chạm bờ đất để neo, kéo ra để nối thanh.',
        done: (g, _) => g.beams.isNotEmpty,
      ),
      _runStep('Nối liền hai bờ rồi bấm Chạy thử nghen.'),
    ];
  }
  final support = level.presetEvidence!.successful
      .where((b) => !b.material.isRoadSurface)
      .map((b) => b.material)
      .firstOrNull;
  return [
    _deckStep('Chạm bờ đất để neo, kéo nối mặt đường qua bờ kia.'),
    if (support != null)
      _pickStep(support, 'Chọn ${support.shortName} ở hòm dụng cụ nè.'),
    _supportStep('Neo vào đất, kéo thanh chống mặt đường.'),
    _runStep(),
  ];
}

class TutorialController extends ChangeNotifier {
  TutorialController(this.game, this.store) {
    game.addListener(_onGame);
    store.addListener(_onGame);
  }

  final GameViewModel game;
  final TutorialStore store;

  static const List<String> _praise = [
    'Đúng rồi đó, cậu thợ!',
    'Giỏi quá chừng!',
    'Được lắm nghen!',
    'Chuẩn luôn!',
  ];

  List<TutorialStep> _steps = const [];
  int _index = 0;
  bool _active = false;
  bool _handled = false;
  bool _celebrating = false;
  int _praiseIdx = 0;
  int _levelId = 0;
  TutorialBaseline _base = const TutorialBaseline();
  Timer? _celebrateTimer;
  Timer? _tipTimer;
  ToolTipId? _tip;

  /// Hướng dẫn đang chạy (chưa bỏ qua / chưa xong).
  bool get active => _active;

  int get index => _index;
  int get count => _steps.length;
  bool get celebrating => _celebrating;
  String get praise => _praise[_praiseIdx % _praise.length];
  TutorialStep? get step =>
      _active && _index < _steps.length ? _steps[_index] : null;
  TutorialFocus? get focus => _celebrating ? null : step?.focus?.call(game);

  /// Bước hiện tại đang chỉ vào một công cụ ở bảng trái (cần mở bảng ra).
  bool get wantsRail => focus?.spot?.startsWith('tool-') ?? false;

  ToolTipId? get tip => _tip;

  /// Gọi khi người chơi chọn màn mới (hoặc vào màn).
  void onLevelChosen() {
    _celebrateTimer?.cancel();
    _celebrating = false;
    _handled = false;
    _active = false;
    _steps = const [];
    _index = 0;
    _levelId = game.level.id;
    _tip = null;
    _tipTimer?.cancel();
    notifyListeners();
  }

  bool _eligible(Level level) =>
      !level.isCustom &&
      level.id >= 1 &&
      level.id <= 4 &&
      !store.levelDone(level.id) &&
      !game.store.progress(level.id).isCompleted;

  void _begin() {
    final level = game.level;
    _levelId = level.id;
    _steps = tutorialStepsFor(
      level,
      hasPlan: level.presetEvidence?.successful.isNotEmpty ?? false,
    );
    _index = 0;
    _celebrating = false;
    _active = true;
    _base = _snapshot();
    _skipFinished();
    notifyListeners();
  }

  TutorialBaseline _snapshot() => TutorialBaseline(
    moves: game.moveCommits,
    braces: game.braceUses,
    views: game.viewPanelOpens,
  );

  void _onGame() {
    if (!_handled) {
      if (!store.ready || game.screen != AppScreen.play) return;
      _handled = true;
      if (_eligible(game.level)) _begin();
      return;
    }
    if (!_active || _celebrating) return;
    if (game.level.id != _levelId) {
      _active = false;
      notifyListeners();
      return;
    }
    final s = step;
    if (s != null && s.done(game, _base)) _completeStep();
  }

  /// Bỏ qua mọi bước đã làm xong từ trước (không ăn mừng).
  void _skipFinished() {
    while (_active && _index < _steps.length) {
      final s = _steps[_index];
      // Bước "chạy thử" chỉ xong khi thật sự chạy.
      if (!s.done(game, _base)) break;
      if (_index >= _steps.length - 1) {
        _finish();
        return;
      }
      _index++;
      _base = _snapshot();
    }
  }

  void _completeStep() {
    if (_index >= _steps.length - 1) {
      _finish();
      return;
    }
    _celebrating = true;
    _praiseIdx++;
    game.sfx.select();
    notifyListeners();
    _celebrateTimer?.cancel();
    _celebrateTimer = Timer(const Duration(milliseconds: 750), () {
      _celebrating = false;
      _index++;
      _base = _snapshot();
      _skipFinished();
      notifyListeners();
    });
  }

  void _finish() {
    _active = false;
    _celebrating = false;
    store.setLevelDone(_levelId, true);
    notifyListeners();
  }

  /// Nút "Bỏ qua": tắt hướng dẫn của màn này và không hiện lại.
  void skip() {
    _celebrateTimer?.cancel();
    _celebrating = false;
    if (!_active) return;
    _active = false;
    store.setLevelDone(_levelId, true);
    notifyListeners();
  }

  /// Nút "Để sau" ở bước thử cho biết.
  void skipStep() {
    if (!_active) return;
    _celebrateTimer?.cancel();
    _celebrating = false;
    if (_index >= _steps.length - 1) {
      _finish();
      return;
    }
    _index++;
    _base = _snapshot();
    _skipFinished();
    notifyListeners();
  }

  /// "Xem lại hướng dẫn" trong menu tạm dừng: dọn cầu (hoàn tác được) rồi
  /// chạy lại từ bước đầu.
  void replay() {
    _celebrateTimer?.cancel();
    if (game.beams.isNotEmpty) {
      game.clearAll();
      game.setMessage('Đã dọn cầu để học lại. Bấm Hoàn tác nếu muốn lấy lại.');
    }
    game.material = BridgeMaterial.road;
    game.pointer.reset();
    game.pointer.tool = EditToolMode.build;
    _handled = true;
    store.setLevelDone(game.level.id, false);
    _begin();
  }

  // ---- Thẻ gợi ý công cụ (lần đầu dùng) ----
  void offerTip(ToolTipId id) {
    if (!store.ready || store.tipSeen(id)) return;
    store.markTipSeen(id);
    _tip = id;
    _tipTimer?.cancel();
    _tipTimer = Timer(const Duration(seconds: 9), dismissTip);
    notifyListeners();
  }

  void dismissTip() {
    _tipTimer?.cancel();
    if (_tip == null) return;
    _tip = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _celebrateTimer?.cancel();
    _tipTimer?.cancel();
    game.removeListener(_onGame);
    store.removeListener(_onGame);
    super.dispose();
  }
}
