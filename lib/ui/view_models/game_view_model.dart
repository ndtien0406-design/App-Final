// Game state, design history, and simulation lifecycle.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../../core/api.dart';
import '../../data/audio_service.dart';
import '../../data/store.dart';
import '../../data/tutorial_store.dart';
import '../../scene/build_camera.dart';
import '../../scene/quarry_scene.dart';
import '../theme/motion.dart';
import 'analysis_job.dart';
import 'tutorial_controller.dart';

enum AppPanel { settings, pause, materials, scenarios, editor, report }

enum AppScreen { menu, map, play }

enum EditToolMode { build, move, delete, split, select }

enum HapticKind { place, remove, reject, breakBeam, snap, lift, over }

/// Số bước hoàn tác tối đa giữ lại (bước cũ nhất bị bỏ khi vượt).
const int kUndoDepth = 200;

class LevelEntry {
  LevelEntry(this.level, {required this.showIntro, required this.resumeDraft});
  final Level level;
  final bool showIntro;
  final bool resumeDraft;
}

class Outcome {
  const Outcome({
    required this.passed,
    required this.stars,
    required this.peakStress,
    required this.broken,
    required this.top,
    required this.cost,
    required this.record,
    required this.reason,
    required this.quests,
  });

  final bool passed;
  final int stars;
  final double peakStress;
  final int broken;
  final List<StressedBeam> top;
  final int cost;
  final bool record;
  final String? reason;
  final List<QuestResult> quests;
}

class PointerState extends ChangeNotifier {
  EditToolMode _tool = EditToolMode.build;
  String? _selected;
  String? _dragFrom;
  String? _hovered;
  Offset? _cursor;
  Map<String, Offset> _anchors = const {};
  Set<String> _selBeams = const {};
  Set<String> _selJoints = const {};

  /// Camera xây cầu (thu phóng / kéo). Sống cùng ván chơi nên không mất khi
  /// xoay máy hay mở/đóng bảng tạm dừng.
  final BuildCameraController camera = BuildCameraController();

  Set<String> get selectedBeams => _selBeams;
  Set<String> get selectedJoints => _selJoints;
  bool get hasSelection => _selBeams.isNotEmpty || _selJoints.isNotEmpty;
  int get selectionCount => _selBeams.length + _selJoints.length;

  void setSelection({Set<String>? beams, Set<String>? joints}) {
    final b = beams ?? _selBeams;
    final j = joints ?? _selJoints;
    if (setEquals(b, _selBeams) && setEquals(j, _selJoints)) return;
    _selBeams = Set.unmodifiable(b);
    _selJoints = Set.unmodifiable(j);
    notifyListeners();
  }

  void toggleBeam(String id) => setSelection(
    beams: _selBeams.contains(id)
        ? ({..._selBeams}..remove(id))
        : {..._selBeams, id},
  );

  void toggleJoint(String id) => setSelection(
    joints: _selJoints.contains(id)
        ? ({..._selJoints}..remove(id))
        : {..._selJoints, id},
  );

  void clearSelection() => setSelection(beams: const {}, joints: const {});

  EditToolMode get tool => _tool;
  set tool(EditToolMode v) {
    if (_tool == v) return;
    _tool = v;
    notifyListeners();
  }

  String? get selected => _selected;
  set selected(String? v) {
    if (_selected == v) return;
    _selected = v;
    if (v != null) camera.skipIntro(); // chạm vào cảnh: bỏ phân cảnh mở đầu
    notifyListeners();
  }

  String? get dragFrom => _dragFrom;
  set dragFrom(String? v) {
    if (_dragFrom == v) return;
    _dragFrom = v;
    if (v != null) camera.skipIntro();
    notifyListeners();
  }

  String? get hovered => _hovered;
  set hovered(String? v) {
    if (_hovered == v) return;
    _hovered = v;
    notifyListeners();
  }

  Offset? get cursor => _cursor;
  set cursor(Offset? v) {
    if (_cursor == v) return;
    _cursor = v;
    if (v != null) camera.skipIntro();
    notifyListeners();
  }

  Map<String, Offset> get anchors => _anchors;
  set anchors(Map<String, Offset> v) {
    _anchors = v;
    notifyListeners();
  }

  void reset() {
    _selected = null;
    _dragFrom = null;
    _hovered = null;
    _cursor = null;
    notifyListeners();
  }

  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }
}

class GameViewModel extends ChangeNotifier {
  GameViewModel({
    required this.store,
    required this.sfx,
    required this.music,
    TutorialStore? tutorialStore,
  }) : tutorialStore = tutorialStore ?? TutorialStore(store: store) {
    sfx.muted = store.muted;
    sfx.volume = store.sfxVolume;
    UiSound.sfx = sfx;

    _customLevels = store.customLevels();
    _buildMode = store.buildMode;
    _muted = store.muted;
    _musicOn = store.music;
    _musicVolume = store.musicVolume;
    _sfxVolume = store.sfxVolume;
    _unlockAll = store.unlockAll;
    _vibration = store.vibration;

    music.setEnabled(_musicOn);
    music.setVolume(_musicVolume);
    music.setScene(MusicScene.menu);

    final startLevel = levels.firstWhere(
      (l) => l.id == store.lastLevel,
      orElse: () => Levels.all.first,
    );
    _choose(startLevel);
    store.prepareSuspend = _flushSave;
    pointer.camera.onFinishFramed = _handleFinishFramed;
  }

  /// Camera đã đẩy xong khi xe tới đích / cầu sập: khung kết thúc ổn định, bảng
  /// kết quả có thể hiện. Chỉ là tín hiệu; không có ai nghe thì mọi thứ vẫn như cũ.
  VoidCallback? onFinishFramed;
  bool get finishFramed => pointer.camera.finishFramed;
  void _handleFinishFramed() {
    onFinishFramed?.call();
    // Camera gọi ngay trong lúc vẽ cảnh: báo cho giao diện ở cuối khung hình
    // (setState giữa khung gây "Build scheduled during frame").
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
  }

  final Store store;
  final SfxService sfx;
  final MusicService music;
  final PointerState pointer = PointerState();

  /// Trạng thái đã xem hướng dẫn / thẻ gợi ý (kho riêng, không đụng [Store]).
  final TutorialStore tutorialStore;

  /// Hướng dẫn tương tác Màn 1-4 và thẻ gợi ý công cụ lần đầu dùng.
  late final TutorialController tutorial = TutorialController(
    this,
    tutorialStore,
  );

  /// Tăng mỗi lần vào một màn (để thẻ lời dẫn mở màn hiện lại đúng lúc).
  int _openStamp = 0;
  int get openStamp => _openStamp;

  int _moveCommits = 0;

  /// Số lần dời khớp thành công (hướng dẫn "kéo khớp" dựa vào đây).
  int get moveCommits => _moveCommits;

  int _braceUses = 0;

  /// Số lần bấm "Chống chéo" (hướng dẫn dựa vào đây).
  int get braceUses => _braceUses;

  int _viewPanelOpens = 0;

  /// Số lần mở cụm "Góc nhìn" (hướng dẫn giới thiệu góc nhìn dựa vào đây).
  int get viewPanelOpens => _viewPanelOpens;
  void noteViewPanelOpened() {
    _viewPanelOpens++;
    notifyListeners();
  }

  List<Level> _customLevels = const [];
  List<Level> get customLevels => _customLevels;
  List<Level> get levels => [...Levels.all, ..._customLevels];

  Level _base = Levels.all.first;
  Level get base => _base;

  Level _level = Levels.all.first;
  Level get level => _level;

  List<Beam> _beams = const [];
  List<Beam> get beams => _beams;

  Set<String> _splitIds = const {};
  List<Anchor> _gridPoints = const [];
  List<Anchor> get gridPoints => _gridPoints;

  /// Khớp tự do và neo đất đang dùng (cảnh vẽ chúng như các khớp).
  /// Tính một lần cho mỗi [level] (trước đây dựng lại danh sách ở mỗi lần build).
  List<Anchor> get joints {
    if (!identical(_jointsLevel, _level)) {
      _jointsLevel = _level;
      _joints = List.unmodifiable(
        _level.anchors.where((a) => Lattice.isFree(a) || Terrain.isAnchor(a)),
      );
    }
    return _joints;
  }

  Level? _jointsLevel;
  List<Anchor> _joints = const [];

  // ---- Điểm neo gợi ý (các hình thoi vàng đặt sẵn ở hai bờ) ----
  bool _showAnchorHints = false;
  bool get showAnchorHints => !Terrain.freeAnchoring || _showAnchorHints;
  void toggleAnchorHints() {
    if (!Terrain.freeAnchoring) return;
    setAnchorHints(!_showAnchorHints);
    sfx.tick();
    setMessage(
      _showAnchorHints
          ? 'Hiện điểm gợi ý: các neo vàng đặt sẵn, nối vào miễn phí vít.'
          : 'Ẩn điểm gợi ý. Cứ neo vào mặt đất đá chỗ nào cậu thích.',
    );
  }

  /// Bật/tắt hiện các neo vàng đặt sẵn (gắn với nút "Gợi ý": gợi ý lời giải
  /// dùng chính các neo này nên phải hiện cùng lúc).
  void setAnchorHints(bool v) {
    if (!Terrain.freeAnchoring) return;
    _hintTimer?.cancel();
    if (v) {
      _hintTimer = Timer(const Duration(seconds: 6), () {
        if (_showAnchorHints) {
          _showAnchorHints = false;
          notifyListeners();
        }
      });
    }
    if (_showAnchorHints == v) return;
    _showAnchorHints = v;
    notifyListeners();
  }

  Timer? _hintTimer;

  /// Neo đặt sẵn ở hai bờ (mép bờ hoặc ngoài bờ) — chỉ còn là gợi ý.
  bool isHintAnchor(Anchor a) {
    if (!a.isGround || a.isStart || a.isEnd || Terrain.isAnchor(a)) {
      return false;
    }
    final d = Lattice.deck(_base);
    if (d == null) return false;
    return a.x <= d.$1.x + 1e-6 || a.x >= d.$2.x - 1e-6;
  }

  Set<String> _usedAnchorIds() {
    final used = <String>{};
    for (final b in _beams) {
      used.add(b.fromId);
      used.add(b.toId);
    }
    return used;
  }

  /// Neo gợi ý đang bị ẩn (chưa nối thanh nào vào).
  Set<String> get hiddenHintIds {
    if (showAnchorHints) return const {};
    if (!identical(_hintsBeams, _beams) || !identical(_hintsLevel, _level)) {
      _refreshHintSets();
    }
    return _hiddenHints;
  }

  List<Beam>? _hintsBeams;
  Level? _hintsLevel;
  Set<String> _hiddenHints = const {};
  Set<String> _allHints = const {};

  void _refreshHintSets() {
    _hintsBeams = _beams;
    _hintsLevel = _level;
    final used = _usedAnchorIds();
    final hidden = <String>{};
    final all = <String>{};
    for (final a in _level.anchors) {
      if (!isHintAnchor(a)) continue;
      all.add(a.id);
      if (!used.contains(a.id)) hidden.add(a.id);
    }
    _hiddenHints = hidden;
    _allHints = all;
  }

  /// Màn đưa cho cảnh vẽ. Neo gợi ý chưa dùng do cảnh tự ẩn (xem
  /// `BuildMarks.revealAnchors`), nên dùng nguyên màn gốc.
  Level get sceneLevel => _base;

  /// Khớp phụ đưa cho cảnh: khớp tự do và neo đất đang dùng.
  List<Anchor> get sceneJoints => joints;

  /// Neo gợi ý cần hiện (chỉ khi người chơi bấm "Gợi ý", vài giây rồi tự ẩn).
  Set<String> get revealedAnchorIds {
    if (!Terrain.freeAnchoring || !_showAnchorHints) return const {};
    if (!identical(_hintsBeams, _beams) || !identical(_hintsLevel, _level)) {
      _refreshHintSets();
    }
    return _allHints;
  }

  /// Các thanh đang đâm vào đất (tô đỏ, chặn chạy thử).
  Set<String> get buriedBeamIds {
    if (!identical(_buriedFor, _beams) || _buriedLevel != _level) {
      _buriedFor = _beams;
      _buriedLevel = _level;
      _buried = _beams.isEmpty ? const {} : Terrain.buriedBeams(_level, _beams);
    }
    return _buried;
  }

  List<Beam>? _buriedFor;
  Level? _buriedLevel;
  Set<String> _buried = const {};

  BridgeMaterial _material = BridgeMaterial.road;
  BridgeMaterial get material => _material;
  set material(BridgeMaterial v) {
    if (_material == v) return;
    _material = v;
    notifyListeners();
  }

  bool _autoTruss = false;
  bool get autoTruss => _autoTruss;
  set autoTruss(bool v) {
    if (_autoTruss == v) return;
    _autoTruss = v;
    notifyListeners();
  }

  // ---- Công cụ thông minh ----
  bool _symmetry = false;
  bool get symmetry => _symmetry;
  void toggleSymmetry() {
    _symmetry = !_symmetry;
    sfx.tick();
    setMessage(
      _symmetry
          ? 'Bật đối xứng: xây một nửa, nửa kia tự phản chiếu.'
          : 'Tắt đối xứng.',
    );
    if (_symmetry) tutorial.offerTip(ToolTipId.symmetry);
  }

  bool _snapAssist = true;
  bool get snapAssist => _snapAssist;
  void toggleSnapAssist() {
    _snapAssist = !_snapAssist;
    sfx.tick();
    setMessage(
      _snapAssist ? 'Bật hút điểm thông minh.' : 'Tắt hút điểm: đặt tự do.',
    );
    tutorial.offerTip(ToolTipId.snap);
  }

  bool _analysis = false;
  bool get analysis => _analysis;
  Map<String, double> _stress = const {};
  Map<String, double> get stressMap => _stress;
  int _analysisMs = 0;
  int get analysisMs => _analysisMs;
  Timer? _analysisTimer;

  /// Tăng mỗi khi cần bỏ kết quả đang tính dở (đổi màn, tắt phân tích, dispose).
  int _analysisGen = 0;
  bool _analysisRunning = false;
  bool _analysisQueued = false;
  bool _disposed = false; // ignore: prefer_final_fields

  /// Phân tích đang chạy nền (kết quả cũ vẫn hiển thị tạm trong lúc chờ).
  bool get analysisBusy => _analysisRunning;

  void toggleAnalysis() {
    _analysis = !_analysis;
    sfx.tick();
    if (_analysis) {
      _runAnalysis();
      setMessage('Phân tích điểm yếu: thanh càng đỏ càng dễ gãy.');
      tutorial.offerTip(ToolTipId.analysis);
    } else {
      _analysisTimer?.cancel();
      _analysisGen++;
      _analysisQueued = false;
      notifyListeners();
    }
  }

  void _scheduleAnalysis() {
    if (!_analysis) return;
    _analysisTimer?.cancel();
    // Giãn nhịp theo thời gian tính lần trước để không làm giật khi cầu lớn.
    final wait = math.max(180, _analysisMs * 8);
    _analysisTimer = Timer(Duration(milliseconds: wait), _runAnalysis);
  }

  void _runAnalysis() {
    _analysisTimer?.cancel();
    if (!_analysis || inOrbit || _disposed) return;
    if (_beams.isEmpty) {
      _analysisGen++;
      _stress = const {};
      _braceHints = const [];
      _analysisMs = 0;
      notifyListeners();
      return;
    }
    final request = AnalysisRequest(
      _level.compact(),
      _beams,
      _braceMaterial ?? BridgeMaterial.wood,
    );
    if (!BackgroundRunner.enabled) {
      // Đồng bộ (web / test): tính ngay trên luồng chính.
      _applyAnalysis(computeAnalysis(request));
      return;
    }
    // Chạy nền: một việc một lúc; nếu cầu đổi khi đang tính thì tính lại sau
    // (debounce), kết quả cũ vẫn dùng tạm trong lúc chờ.
    if (_analysisRunning) {
      _analysisQueued = true;
      return;
    }
    _analysisRunning = true;
    final gen = ++_analysisGen;
    final design = _beams;
    BackgroundRunner.run<AnalysisRequest, AnalysisResult>(
          computeAnalysis,
          request,
        )
        .then((result) {
          _analysisRunning = false;
          if (_disposed) return;
          if (gen == _analysisGen && _analysis) {
            _applyAnalysis(result);
          }
          if (_analysisQueued || !identical(design, _beams)) {
            _analysisQueued = false;
            _scheduleAnalysis();
          }
        })
        .catchError((Object _) {
          _analysisRunning = false;
        });
  }

  void _applyAnalysis(AnalysisResult result) {
    _stress = result.stress;
    _braceHints = result.braces;
    _analysisMs = (result.micros / 1000).ceil();
    notifyListeners();
  }

  List<BraceSuggestion> _braceHints = const [];

  /// Thanh chéo gợi ý (chỉ tính khi bật phân tích).
  List<BraceSuggestion> get braceHints => _braceHints;

  List<Beam>? _unbracedBeams;
  int _unbracedCache = 0;
  int get unbracedCount {
    if (!identical(_unbracedBeams, _beams)) {
      _unbracedBeams = _beams;
      _unbracedCache = EditOps.unbracedCount(_level, _beams);
    }
    return _unbracedCache;
  }

  // Dấu hiệu "vừa đặt" để lớp phủ chạy hoạt ảnh bật nảy.
  int _editStamp = 0;
  int get editStamp => _editStamp;
  Set<String> _popJoints = const {};
  Set<String> _popBeams = const {};
  Set<String> get popJoints => _popJoints;
  Set<String> get popBeams => _popBeams;
  void _pop({
    Iterable<String> joints = const [],
    Iterable<String> beams = const [],
  }) {
    _popJoints = joints.toSet();
    _popBeams = beams.toSet();
    _editStamp++;
  }

  late BuildMode _buildMode;
  BuildMode get buildMode => _buildMode;
  void selectBuildMode(BuildMode value) {
    _buildMode = value;
    store.buildMode = value;
    notifyListeners();
  }

  late bool _muted;
  bool get muted => _muted;

  late bool _musicOn;
  bool get musicOn => _musicOn;

  late double _musicVolume;
  double get musicVolume => _musicVolume;

  late double _sfxVolume;
  double get sfxVolume => _sfxVolume;

  static const List<double> speedSteps = [0.25, 0.5, 1.0, 2.0];

  double _speed = 1.0;
  double get speed => _speed;
  set speed(double v) {
    if (_speed == v) return;
    _speed = v;
    notifyListeners();
  }

  // ---- Điều khiển chạy thử: tạm dừng / tua ----
  bool _paused = false;
  bool get paused => _paused;
  SimFrame? _scrubFrame;
  bool get scrubbing => _scrubFrame != null;

  /// 0..1: vị trí đang xem trên đường thời gian của lượt chạy hiện tại.
  double get runProgress {
    final run = _sim;
    if (run == null) return 1.0;
    final scrub = _scrubFrame;
    if (scrub == null) return 1.0;
    final frames = run.replayFrames();
    if (frames.length < 2) return 1.0;
    final span = frames.last.time - frames.first.time;
    return span <= 0
        ? 1.0
        : ((scrub.time - frames.first.time) / span).clamp(0.0, 1.0);
  }

  /// Độ dài lượt chạy đã ghi (giây).
  double get runElapsed => _sim?.elapsed ?? 0.0;

  void togglePause() {
    if (_sim == null) return;
    _paused = !_paused;
    if (_paused) {
      sfx.stopLoops();
    } else {
      // Tiếp tục từ điểm mới nhất (nếu đang xem lại thì quay về hiện tại).
      _scrubFrame = null;
    }
    sfx.tick();
    notifyListeners();
  }

  /// Tua tới [fraction] (0..1) của lượt chạy đã ghi: tự tạm dừng và xem khung cũ.
  void scrubRun(double fraction) {
    final run = _sim;
    if (run == null || _countdown > 0) return;
    final frames = run.replayFrames();
    if (frames.isEmpty) return;
    if (!_paused) {
      _paused = true;
      sfx.stopLoops();
    }
    final t =
        frames.first.time +
        (frames.last.time - frames.first.time) * fraction.clamp(0.0, 1.0);
    var idx = frames.indexWhere((f) => f.time >= t);
    if (idx < 0) idx = frames.length - 1;
    _scrubFrame = frames[idx];
    notifyListeners();
  }

  /// Nhích từng khung khi đang tạm dừng (dir = -1 lùi, +1 tiến).
  void stepRun(int dir) {
    final run = _sim;
    if (run == null || _countdown > 0) return;
    final frames = run.replayFrames();
    if (frames.isEmpty) return;
    _paused = true;
    final cur = _scrubFrame;
    var idx = cur == null
        ? frames.length - 1
        : frames.indexWhere((f) => identical(f, cur));
    if (idx < 0) idx = frames.length - 1;
    idx = (idx + dir * 4).clamp(0, frames.length - 1);
    _scrubFrame = idx >= frames.length - 1 ? null : frames[idx];
    notifyListeners();
  }

  CameraMode _cameraMode = CameraMode.overview;
  CameraMode get cameraMode => _cameraMode;
  set cameraMode(CameraMode v) {
    if (_cameraMode == v) return;
    _cameraMode = v;
    notifyListeners();
  }

  String _message = '';
  String get message => _message;
  Timer? _messageTimer;

  void setMessage(String value) {
    _message = value;
    _messageTimer?.cancel();
    if (value.isNotEmpty) {
      _messageTimer = Timer(const Duration(milliseconds: 3500), () {
        _message = '';
        notifyListeners();
      });
    }
    notifyListeners();
  }

  AppPanel? _panel;
  AppPanel? get panel => _panel;
  set panel(AppPanel? value) {
    final old = _panel;
    if (old == value) return;
    _panel = value;
    if (old == null) {
      sfx.popup(true);
    } else if (value == null) {
      sfx.popup(false);
    }
    if (value != null) sfx.stopLoops();
    notifyListeners();
  }

  Level? editing;

  Simulation? _sim;
  Simulation? get sim => _sim;
  SimFrame? _simFrame;
  List<SimFrame> _replay = const [];
  List<SimFrame> get replay => _replay;

  int _replayIndex = 0;
  int get replayIndex => _replayIndex;
  set replayIndex(int v) {
    final clamped = _replay.isEmpty ? 0 : v.clamp(0, _replay.length - 1);
    if (_replayIndex == clamped) return;
    _replayIndex = clamped;
    notifyListeners();
  }

  Outcome? _outcome;
  Outcome? get outcome => _outcome;

  AppScreen _screen = AppScreen.menu;
  AppScreen get screen => _screen;
  set screen(AppScreen value) {
    if (_screen == value) return;
    _screen = value;
    pointer.reset();
    pointer.tool = EditToolMode.build;
    sfx.page();
    music.setScene(value == AppScreen.play ? MusicScene.play : MusicScene.menu);
    music.clearDuck();
    notifyListeners();
  }

  LevelEntry? _levelEntry;
  LevelEntry? get levelEntry => _levelEntry;

  bool _inspectingReplay = false;
  bool get inspectingReplay => _inspectingReplay;
  set inspectingReplay(bool v) {
    if (_inspectingReplay == v) return;
    _inspectingReplay = v;
    notifyListeners();
  }

  void closeReplay() {
    if (!_inspectingReplay) return;
    _replayIndex = math.max(0, _replay.length - 1);
    inspectingReplay = false;
  }

  bool _intro = false;
  bool get intro => _intro;
  set intro(bool v) {
    if (_intro == v) return;
    _intro = v;
    if (!v) pointer.camera.skipIntro(); // đóng thẻ giới thiệu: bỏ lia ngay
    notifyListeners();
  }

  late bool _unlockAll;
  bool get unlockAll => _unlockAll;

  late bool _vibration;
  bool get vibration => _vibration;

  int _countdown = 0;
  int get countdown => _countdown;
  void _setCountdown(int value) {
    final old = _countdown;
    if (old == value) return;
    _countdown = value;
    if (value > 0) {
      sfx.countdown(value);
    } else if (old == 1) {
      sfx.countdown(0);
    }
    notifyListeners();
  }

  int _lastBuzz = 0;
  List<Beam> _placed = const [];
  List<Beam> get placed => _placed;

  String? _weakBeam;
  String? get weakBeam => _weakBeam;

  Set<String> _weakJoints = const {};
  Set<String> get weakJoints => _weakJoints;

  final Map<int, int> _defeats = {};
  int _hintLevel = 0;
  int get hintLevel => _hintLevel;

  final History _history = History(limit: kUndoDepth);
  bool get canUndo => _history.canUndo;
  bool get canRedo => _history.canRedo;

  int get totalCost {
    if (!identical(_costBeams, _beams)) {
      _costBeams = _beams;
      var sum = 0;
      for (final b in _beams) {
        sum += b.cost;
      }
      _costCache = sum;
    }
    return _costCache;
  }

  List<Beam>? _costBeams;
  int _costCache = 0;
  bool get inOrbit => _sim != null || _replay.isNotEmpty;
  SimFrame? get frame => _sim != null
      ? (_scrubFrame ?? _simFrame)
      : (_replayIndex >= 0 && _replayIndex < _replay.length
            ? _replay[_replayIndex]
            : null);

  Level? get nextLevel {
    final all = levels;
    final idx = all.indexWhere((l) => l.id == _level.id);
    if (idx < 0 || idx + 1 >= all.length) return null;
    return all[idx + 1];
  }

  List<BridgeMaterial> get materials => _level.allowedMaterials;

  int _beamSeq = 0;

  bool unlocked(Level target) {
    if (_unlockAll || target.isCustom) return true;
    final all = levels;
    final i = all.indexWhere((l) => l.id == target.id);
    return i <= 0 || store.progress(all[i - 1].id).isCompleted;
  }

  void unlockAllLevels(bool value) {
    _unlockAll = value;
    store.unlockAll = value;
    notifyListeners();
  }

  void toggleVibration() {
    _vibration = !_vibration;
    store.vibration = _vibration;
    notifyListeners();
  }

  void play(Level target, {bool showIntro = true, bool resumeDraft = false}) {
    if (_levelEntry != null) return;
    SceneCache.get(target);
    _levelEntry = LevelEntry(
      target,
      showIntro: showIntro,
      resumeDraft: resumeDraft,
    );
    notifyListeners();
  }

  void openLevel(LevelEntry entry) {
    if (!identical(_levelEntry, entry)) return;
    _choose(entry.level, resumeDraft: entry.resumeDraft);
    _openStamp++;
    store.lastLevel = entry.level.id;
    screen = AppScreen.play;
    _intro = entry.showIntro;
    // Phân cảnh mở đầu: chờ cửa saloon mở rồi lia về khung xây (chỉ khi vào
    // màn). Thời gian chờ chỉ là dự phòng; cửa mở thì gọi [releaseCameraIntro].
    final firstVisit =
        !entry.level.isCustom && !store.progress(entry.level.id).isCompleted;
    pointer.camera.armIntro(
      hold:
          (firstVisit ? Motion.posterHold : const Duration(milliseconds: 900)) +
          const Duration(milliseconds: 750),
    );
    notifyListeners();
  }

  /// Cửa saloon đã hé mở lộ màn chơi: phân cảnh camera mở đầu bắt đầu lia.
  void releaseCameraIntro() => pointer.camera.releaseIntro();

  void endLevelEntry(LevelEntry entry) {
    if (identical(_levelEntry, entry)) {
      _levelEntry = null;
      notifyListeners();
    }
  }

  /// Updates the menu preview after importing or clearing a local profile.
  void refreshLocalProfile() {
    _choose(levels.firstWhere(
      (l) => l.id == store.lastLevel,
      orElse: () => Levels.all.first,
    ));
  }

  void goTo(AppScreen target) {
    leaveTest();
    _flushSave();
    if (target != AppScreen.play) {
      unawaited(store.flush());
      _releaseLevelMemory();
    }
    setMessage('');
    panel = null;
    _intro = false;
    screen = target;
  }

  /// Rời màn chơi: trả lại bộ nhớ của lịch sử hoàn tác, kết quả phân tích và
  /// các bộ nhớ đệm (vào lại màn luôn đi qua [openLevel] nên dựng lại từ bản nháp).
  void _releaseLevelMemory() {
    _history.clear();
    _anchorPool.clear();
    _analysisTimer?.cancel();
    _analysisGen++;
    _analysisQueued = false;
    _stress = const {};
    _braceHints = const [];
    _placed = const [];
    _popJoints = const {};
    _popBeams = const {};
    _unbracedBeams = null;
    _buriedFor = null;
    _buriedLevel = null;
    _buried = const {};
    _runBlockBeams = null;
    _runBlockLevel = null;
    _hintsBeams = null;
    _hintsLevel = null;
    _jointsLevel = null;
    _joints = const [];
  }

  void buzz(HapticKind kind) {
    if (!_vibration) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastBuzz < 80 && kind != HapticKind.breakBeam) return;
    _lastBuzz = now;
    switch (kind) {
      case HapticKind.place:
      case HapticKind.snap:
        HapticFeedback.selectionClick();
      case HapticKind.remove:
        HapticFeedback.lightImpact();
      case HapticKind.lift:
        HapticFeedback.mediumImpact();
      case HapticKind.reject:
      case HapticKind.breakBeam:
      case HapticKind.over:
        HapticFeedback.heavyImpact();
    }
  }

  /// Lý do từ chối gần nhất (đang hiện trên điện tín khi `message` còn bằng nó).
  String? _lastReject;

  /// Điện tín đang hiện là LÝ DO TỪ CHỐI thanh/thao tác (thanh trùng, quá dài,
  /// xuyên đất...). Giao diện ưu tiên nó hơn hướng dẫn để người chơi luôn thấy.
  bool get showingRejection =>
      _message.isNotEmpty && _lastReject != null && _message == _lastReject;

  void _reject(String reason) {
    _lastReject = reason;
    setMessage(reason);
    sfx.error();
    buzz(HapticKind.reject);
  }

  void toggleMusic() {
    _musicOn = !_musicOn;
    store.music = _musicOn;
    music.setEnabled(_musicOn);
    notifyListeners();
  }

  void setMusicVolume(double v) {
    final value = v.clamp(0.0, 1.0);
    _musicVolume = value;
    music.setVolume(value);
    store.musicVolume = value;
    notifyListeners();
  }

  void setSfxVolume(double v) {
    final value = v.clamp(0.0, 1.0);
    _sfxVolume = value;
    sfx.volume = value;
    store.sfxVolume = value;
    sfx.preview();
    notifyListeners();
  }

  void toggleMute() {
    _muted = !_muted;
    store.muted = _muted;
    sfx.muted = _muted;
    notifyListeners();
  }

  void _choose(Level next, {bool resumeDraft = false}) {
    _flushSave();
    leaveTest();
    SceneCache.get(next);
    _base = next;
    final defaultSplits = {
      ...next.splitJoints,
      ...next.anchors.where((a) => a.isSplitJoint).map((a) => a.id),
    };
    if (resumeDraft) {
      final savedSplits = store.splitJoints(next.id);
      _splitIds = savedSplits != null
          ? savedSplits.map(_canonicalJointId).whereType<String>().toSet()
          : defaultSplits;
    } else {
      _splitIds = defaultSplits;
    }
    _gridPoints = Lattice.points(
      next,
    ).map((p) => Lattice.joint(next, p.x, p.y)).toList();
    _remappedTerrain = 0;
    _droppedOnRestore = 0;
    _beams = resumeDraft
        ? _restore(store.progress(next.id).savedBeams)
        : const [];
    final restoreNote = (_remappedTerrain > 0 || _droppedOnRestore > 0)
        ? 'Cầu cũ có neo đất tự do, tớ đã đổi sang neo cố định gần nhất'
              '${_droppedOnRestore > 0 ? ' và gỡ $_droppedOnRestore thanh không khớp' : ''}.'
        : null;
    _level = _working(_beams);
    _history.clear();
    _anchorPool.clear();
    _placed = const [];
    _weakBeam = null;
    _weakJoints = const {};
    _material = BridgeMaterial.road;
    _hintLevel = 0;
    _message = restoreNote ?? '';
    _panel = null;
    _stress = const {};
    _braceHints = const [];
    _analysisTimer?.cancel();
    _analysisGen++;
    _analysisQueued = false;
    pointer.reset();
    pointer.clearSelection();
    pointer.camera.snapToDefault();
    pointer.tool = EditToolMode.build;
    notifyListeners();
    _scheduleAnalysis();
    tutorial.onLevelChosen();
  }

  Anchor? point(String? id) {
    if (id == null) return null;
    for (final a in _level.anchors) {
      if (a.id == id) return a;
    }
    for (final a in _gridPoints) {
      if (a.id == id) return a;
    }
    // Khớp tự do ở vị trí bất kỳ: id mã hoá luôn toạ độ.
    final p = Lattice.parse(id);
    if (p != null) return Lattice.joint(_level, p.x, p.y);
    final t = Terrain.freeAnchoring ? Terrain.parse(id) : null;
    if (t != null) return Terrain.anchorAt(t.x, t.y);
    return null;
  }

  Level _working(List<Beam> design) {
    final anchors = _base.anchors
        .map(
          (a) => Lattice.isFixed(a)
              ? a
              : a.copyWith(isSplitJoint: _splitIds.contains(a.id)),
        )
        .toList();
    return Lattice.sync(
      _base.copyWith(anchors: anchors, splitJoints: _splitIds),
      design,
    );
  }

  /// Neo cố định gần (x,y) nhất trong 1 ô (null nếu không có).
  Anchor? _nearestFixed(double x, double y) {
    Anchor? best;
    var bd = 1.0;
    for (final a in _base.anchors) {
      if (!Lattice.isFixed(a)) continue;
      final d = hypot2d(a.x - x, a.y - y);
      if (d <= bd) {
        bd = d;
        best = a;
      }
    }
    return best;
  }

  /// Số neo đất tự do (`t_*`) đã chuyển về neo cố định lúc nạp thiết kế cũ.
  int _remappedTerrain = 0;

  String? _canonicalJointId(String id) {
    final t = Terrain.parse(id);
    if (t != null && !Terrain.freeAnchoring) {
      // Thiết kế cũ dùng neo đất tự do: chuyển về neo cố định gần nhất.
      final near = _nearestFixed(t.x, t.y);
      if (near == null) return null;
      _remappedTerrain++;
      return near.id;
    }
    if (_base.anchors.any((a) => a.id == id) ||
        Lattice.parse(id) != null ||
        t != null) {
      return id;
    }
    if (_base.id == 8 && id == 'tower') {
      return Lattice.joint(_base, 3.5, 0.0).id;
    }
    final coords = id.split('_');
    if (coords.length != 3 || coords[0] != 'a') return null;
    final x = int.tryParse(coords[1])?.toDouble();
    final y = int.tryParse(coords[2])?.toDouble();
    if (x == null || y == null) return null;
    return Lattice.joint(_base, x, y).id;
  }

  int _droppedOnRestore = 0;

  List<Beam> _restore(List<Beam> saved) {
    final kept = <Beam>[];
    for (final b in saved) {
      final from = _canonicalJointId(b.fromId);
      final to = _canonicalJointId(b.toId);
      if (from == null || to == null) {
        _droppedOnRestore++;
        continue;
      }
      final full = Lattice.resolve(_base, [
        ...kept,
        b.copyWith(fromId: from, toId: to),
      ]);
      Anchor? a;
      Anchor? c;
      for (final x in full.anchors) {
        if (x.id == from) a = x;
        if (x.id == to) c = x;
      }
      if (a == null || c == null) {
        _droppedOnRestore++;
        continue;
      }
      final check = Rules.validate(a, c, kept, full, b.material);
      if (!check.allowed) _droppedOnRestore++;
      if (check.allowed) {
        kept.add(
          b.copyWith(
            fromId: from,
            toId: to,
            length: check.length,
            cost: check.cost,
          ),
        );
      }
    }
    return kept;
  }

  void _show(Design d) {
    leaveTest();
    _beams = d.beams;
    final present = d.anchors.where((a) => !Lattice.isFixed(a)).toList();
    final presentIds = present.map((a) => a.id).toSet();
    final split = {
      ...present.where((a) => a.isSplitJoint).map((a) => a.id),
      ..._splitIds.difference(presentIds),
    };
    _splitIds = split;
    _level = _working(d.beams);
    _queueSave(_level.id, d.beams, _splitIds);
    _message = '';
    final beamIds = {for (final b in _beams) b.id};
    final jointIds = {for (final a in _level.anchors) a.id};
    pointer.setSelection(
      beams: pointer.selectedBeams.where(beamIds.contains).toSet(),
      joints: pointer.selectedJoints.where(jointIds.contains).toSet(),
    );
    if (pointer.selected != null &&
        !jointIds.contains(pointer.selected) &&
        _gridPoints.every((g) => g.id != pointer.selected)) {
      pointer.selected = null;
    }
    notifyListeners();
    _scheduleAnalysis();
  }

  // ---- Lưu nháp gộp nhịp ----
  // Mỗi lần sửa cầu trước đây ghi ngay JSON toàn bộ thanh vào kho (~1 ms/cầu
  // 90 thanh trên máy mạnh). Giờ gộp: chỉ ghi sau 450 ms yên ắng, và ghi ngay
  // khi rời màn / đổi màn / hết ván / dispose nên không mất dữ liệu.
  static const Duration _saveDelay = Duration(milliseconds: 450);
  Timer? _saveTimer;
  int? _saveLevelId;
  List<Beam> _saveBeams = const [];
  Set<String> _saveSplits = const {};

  void _queueSave(int levelId, List<Beam> beams, Set<String> splits) {
    if (_saveLevelId != null && _saveLevelId != levelId) _flushSave();
    _saveLevelId = levelId;
    _saveBeams = beams;
    _saveSplits = {...splits};
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDelay, _flushSave);
  }

  /// Ghi bản nháp đang chờ (nếu có) vào kho ngay.
  void _flushSave() {
    _saveTimer?.cancel();
    _saveTimer = null;
    final id = _saveLevelId;
    if (id == null) return;
    _saveLevelId = null;
    store.saveDesign(
      id,
      store.progress(id).copyWith(savedBeams: _saveBeams),
      _saveSplits,
    );
    _saveBeams = const [];
    _saveSplits = const {};
  }

  /// Chụp trạng thái hiện tại cho lịch sử hoàn tác: chỉ giữ khớp tự do (neo cố
  /// định lấy lại từ màn gốc) nên mỗi bước nhẹ.
  Design _snapshotNow() => Design(_beams, [
    for (final a in _level.anchors)
      if (!Lattice.isFixed(a)) _internAnchor(a),
  ]);

  /// Mỗi lần dựng lại màn, khớp tự do được tạo mới; dùng chung một bản cho các
  /// bước hoàn tác để 200 bước không giữ 200 bản sao của cùng một khớp.
  final Map<String, Anchor> _anchorPool = {};

  Anchor _internAnchor(Anchor a) {
    final p = _anchorPool[a.id];
    if (p != null &&
        p.isSplitJoint == a.isSplitJoint &&
        p.x == a.x &&
        p.y == a.y) {
      return p;
    }
    if (_anchorPool.length > 4000) _anchorPool.clear();
    _anchorPool[a.id] = a;
    return a;
  }

  void _apply(Design d) {
    _history.push(_snapshotNow());
    _show(d);
  }

  PlacementCheck check(Anchor from, Anchor to) =>
      Rules.validate(from, to, _beams, _level, _material);

  Design _design(List<Beam> next) => Design(next, _working(next).anchors);

  String _newBeamId() =>
      'quarry-${DateTime.now().microsecondsSinceEpoch}-${_beamSeq++}';

  /// Bắt dính tại (x,y) theo ô; [radius] tính bằng ô (pixel ngón tay / pixel mỗi ô).
  SnapResult snapAt(
    double x,
    double y, {
    Anchor? from,
    double radius = 0.45,
    Set<String> ignore = const {},
  }) => EditOps.snap(
    _level,
    _beams,
    x,
    y,
    from: from,
    radius: radius,
    grid: _snapAssist,
    angles: _snapAssist,
    ignoreJoints: {...ignore, ...hiddenHintIds},
    axisX: _symmetry ? EditOps.axis(_level) : null,
  );

  /// Nối [from] với [to] (neo/khớp có sẵn hoặc điểm lưới).
  void connect(Anchor from, Anchor to, {SnapResult? via}) {
    commitConnect(
      from,
      via ?? SnapResult(x: to.x, y: to.y, anchor: to, kind: SnapKind.joint),
    );
  }

  /// Nối [from] tới điểm đã bắt dính [snap]. Nếu bắt trung điểm một thanh thì
  /// chia đôi thanh đó ngay trong cùng một bước hoàn tác. Trả về true nếu đặt được.
  bool commitConnect(Anchor from, SnapResult snap) {
    var cur = _beams;
    var to = snap.anchor;
    if (snap.kind == SnapKind.midpoint && snap.beamId != null) {
      final split = _splitWithMirror(cur, snap.beamId!, snap.x, snap.y);
      if (split == null) return false;
      cur = split;
      to = Lattice.joint(_working(cur), snap.x, snap.y);
    }
    final level = _working(cur);
    final chk = Rules.validate(from, to, cur, level, _material);
    if (!chk.allowed) {
      _reject(chk.reason ?? 'Chỗ này nối hổng được đâu, cậu thợ.');
      return false;
    }
    final beam = Beam(
      id: _newBeamId(),
      fromId: from.id,
      toId: to.id,
      length: chk.length,
      cost: chk.cost,
      material: _material,
    );
    final placed = <Beam>[beam];
    var next = [...cur, beam];
    if (_symmetry) {
      String? note;
      final twin = EditOps.mirrorBeam(
        _working(next),
        next,
        beam,
        _newBeamId,
        reason: (r) => note = r,
      );
      if (twin != null) {
        next = [...next, twin];
        placed.add(twin);
      } else if (note != null) {
        setMessage(note!);
      }
    }
    if (_autoTruss) {
      final extra = Rules.autoTriangulate(_working(next), next, beam);
      next = [...next, ...extra];
      placed.addAll(extra);
    }
    _apply(_design(next));
    _placed = placed;
    _weakBeam = null;
    if (!_material.isRoadSurface) {
      _weakJoints = {..._weakJoints}
        ..remove(from.id)
        ..remove(to.id);
    }
    _pop(
      joints: [
        for (final b in placed) ...[b.fromId, b.toId],
      ],
      beams: [for (final b in placed) b.id],
    );
    final over = totalCost - _level.budget;
    if (over > 0) {
      setMessage(
        'Lố túi tiền \$$over rồi, bớt thanh hay đổi vật liệu rẻ hơn nghen.',
      );
      buzz(HapticKind.over);
      sfx.place(_material);
    } else {
      buzz(HapticKind.place);
      sfx.place(_material);
    }
    notifyListeners();
    return true;
  }

  List<Beam>? _splitWithMirror(
    List<Beam> cur,
    String beamId,
    double x,
    double y,
  ) {
    final level = _working(cur);
    final r = EditOps.splitBeam(level, cur, beamId, x, y, _newBeamId);
    if (!r.ok) {
      _reject(r.reason ?? 'Chia thanh chỗ này không được.');
      return null;
    }
    var out = r.beams;
    if (_symmetry) {
      final src = cur.where((b) => b.id == beamId).firstOrNull;
      final twin = src == null ? null : EditOps.findMirror(level, cur, src);
      if (twin != null) {
        final (lo, hi) = Lattice.span(_level);
        final r2 = EditOps.splitBeam(
          _working(out),
          out,
          twin.id,
          lo + hi - x,
          y,
          _newBeamId,
        );
        if (r2.ok) out = r2.beams;
      }
    }
    return out;
  }

  /// Chia đôi thanh [beamId] tại (x,y) (kéo từ giữa thanh, hoặc nút "Chia đôi").
  bool splitBeamAt(String beamId, double x, double y) {
    final next = _splitWithMirror(_beams, beamId, x, y);
    if (next == null) return false;
    final fresh = next.where((b) => !_beams.any((o) => o.id == b.id)).toList();
    _apply(_design(next));
    _placed = fresh;
    _pop(
      joints: [
        for (final b in fresh) ...[b.fromId, b.toId],
      ],
      beams: [for (final b in fresh) b.id],
    );
    buzz(HapticKind.place);
    sfx.place(fresh.firstOrNull?.material ?? _material);
    setMessage('Đã chia đôi thanh, thêm một khớp mới.');
    return true;
  }

  /// Kết quả xem trước khi dời các khớp (không đổi thiết kế).
  MoveOutcome previewMove(Map<String, (double, double)> targets) =>
      EditOps.moveJoints(_level, _beams, _withTwinTargets(targets));

  Map<String, (double, double)> _withTwinTargets(
    Map<String, (double, double)> targets,
  ) {
    if (!_symmetry) return targets;
    final axis = EditOps.axis(_level);
    final byId = {for (final a in _level.anchors) a.id: a};
    final out = <String, (double, double)>{};
    for (final e in targets.entries) {
      final src = byId[e.key];
      if (src == null) continue;
      final twin = EditOps.mirrorAnchor(_level, src);
      if (twin != null && twin.id == src.id) {
        out[e.key] = (axis, e.value.$2);
      } else {
        out.putIfAbsent(e.key, () => e.value);
      }
    }
    for (final e in targets.entries) {
      final src = byId[e.key];
      if (src == null) continue;
      final twin = EditOps.mirrorAnchor(_level, src);
      if (twin == null || twin.id == src.id) continue;
      if (!byId.containsKey(twin.id) || out.containsKey(twin.id)) continue;
      out[twin.id] = (2 * axis - e.value.$1, e.value.$2);
    }
    return out;
  }

  /// Dời các khớp tự do tới vị trí mới; các thanh theo khớp co giãn.
  bool commitMove(Map<String, (double, double)> targets) {
    final moved = EditOps.moveJoints(_level, _beams, _withTwinTargets(targets));
    if (moved.idMap.isEmpty) return false;
    final changed = moved.idMap.entries.any((e) => e.key != e.value);
    if (!changed) return false;
    if (!moved.ok) {
      _reject(moved.firstReason ?? 'Dời khớp qua đó không được đâu.');
      return false;
    }
    _moveCommits++;
    _splitIds = {for (final id in _splitIds) moved.idMap[id] ?? id};
    final sel = pointer.selectedJoints;
    pointer.setSelection(joints: {for (final id in sel) moved.idMap[id] ?? id});
    _apply(_design(moved.beams));
    _weakBeam = null;
    _weakJoints = const {};
    _pop(joints: moved.idMap.values, beams: moved.violations.keys);
    final over = totalCost - _level.budget;
    if (over > 0) {
      setMessage('Dời xong nhưng lố túi tiền \$$over rồi nghen.');
      buzz(HapticKind.over);
    } else {
      buzz(HapticKind.place);
    }
    sfx.place(_beams.isEmpty ? _material : _beams.first.material);
    notifyListeners();
    return true;
  }

  // ---- Chọn nhiều / xoá / nhân đôi / đổi vật liệu ----
  Set<String> get selectionBeamIds {
    final out = {...pointer.selectedBeams};
    final joints = pointer.selectedJoints;
    if (joints.isNotEmpty) {
      for (final b in _beams) {
        if (joints.contains(b.fromId) && joints.contains(b.toId)) out.add(b.id);
      }
      if (out.isEmpty) {
        // Chỉ chọn khớp lẻ: áp dụng cho các thanh đang đổ vào khớp đó.
        for (final b in _beams) {
          if (joints.contains(b.fromId) || joints.contains(b.toId)) {
            out.add(b.id);
          }
        }
      }
    }
    return out;
  }

  Set<String> get selectionJointIds {
    final out = {...pointer.selectedJoints};
    final byId = {for (final a in _level.anchors) a.id: a};
    for (final b in _beams) {
      if (!pointer.selectedBeams.contains(b.id)) continue;
      for (final id in [b.fromId, b.toId]) {
        final a = byId[id];
        if (a != null && Lattice.isFree(a)) out.add(id);
      }
    }
    return out;
  }

  void selectAll() {
    pointer.setSelection(
      beams: {for (final b in _beams) b.id},
      joints: {
        for (final a in _level.anchors)
          if (Lattice.isFree(a)) a.id,
      },
    );
    sfx.tick();
  }

  Set<String> _withTwins(Set<String> ids) {
    if (!_symmetry) return ids;
    return EditOps.withMirrorTwins(_level, _beams, ids);
  }

  /// Xoá nhiều thanh trong một bước hoàn tác (có xoá luôn thanh đối xứng nếu bật).
  int removeBeams(Set<String> ids) {
    final all = _withTwins(ids);
    final keep = _beams.where((b) => !all.contains(b.id)).toList();
    final n = _beams.length - keep.length;
    if (n == 0) return 0;
    _apply(_design(keep));
    _weakBeam = null;
    buzz(HapticKind.remove);
    sfx.remove();
    return n;
  }

  void deleteSelection() {
    final ids = {...selectionBeamIds};
    final joints = pointer.selectedJoints;
    for (final b in _beams) {
      if (joints.contains(b.fromId) || joints.contains(b.toId)) ids.add(b.id);
    }
    final n = removeBeams(ids);
    if (n > 0) {
      pointer.clearSelection();
      setMessage('Đã tháo $n thanh.');
    }
  }

  /// Nhân đôi phần đang chọn, đặt lệch sang một bên; phần chép được chọn sẵn để kéo đi.
  bool duplicateSelection() {
    final ids = selectionBeamIds;
    if (ids.isEmpty) {
      _reject('Chọn vài thanh trước đã cậu thợ.');
      return false;
    }
    final byId = {for (final a in _level.anchors) a.id: a};
    var minX = double.infinity, maxX = -double.infinity;
    for (final b in _beams) {
      if (!ids.contains(b.id)) continue;
      for (final id in [b.fromId, b.toId]) {
        final a = byId[id];
        if (a == null) continue;
        minX = math.min(minX, a.x);
        maxX = math.max(maxX, a.x);
      }
    }
    final width = math.max(1.0, ((maxX - minX) * 2).ceil() / 2.0);
    EditResult? best;
    for (final (dx, dy) in [
      (width, 0.0),
      (-width, 0.0),
      (1.0, 0.0),
      (-1.0, 0.0),
      (0.0, -1.0),
      (0.0, 1.0),
    ]) {
      final r = EditOps.duplicate(_level, _beams, ids, dx, dy, _newBeamId);
      if (r.ok && (best == null || r.added.length > best.added.length)) {
        best = r;
        if (r.skipped == 0) break;
      }
    }
    if (best == null) {
      _reject('Chỗ trống không đủ để chép, thử dời bớt rồi chép nghen.');
      return false;
    }
    final byNew = {for (final b in best.added) b.id};
    _apply(_design(best.beams));
    _placed = best.added;
    pointer.setSelection(beams: byNew, joints: const {});
    _pop(
      joints: [
        for (final b in best.added) ...[b.fromId, b.toId],
      ],
      beams: byNew,
    );
    buzz(HapticKind.place);
    sfx.place(best.added.first.material);
    final over = totalCost - _level.budget;
    setMessage(
      over > 0
          ? 'Chép ${best.added.length} thanh nhưng lố túi tiền \$$over.'
          : 'Chép ${best.added.length} thanh, kéo khớp để dời qua chỗ khác.',
    );
    return true;
  }

  /// Đổi vật liệu cả nhóm đang chọn (kiểm lại luật từng thanh).
  bool setSelectionMaterial(BridgeMaterial m) {
    final ids = _withTwins(selectionBeamIds);
    if (ids.isEmpty) {
      _reject('Chọn vài thanh trước đã cậu thợ.');
      return false;
    }
    final r = EditOps.changeMaterial(_level, _beams, ids, m);
    if (!r.ok) {
      _reject(r.reason ?? 'Đổi vật liệu không được.');
      return false;
    }
    _apply(_design(r.beams));
    _placed = r.changed;
    _pop(beams: [for (final b in r.changed) b.id]);
    buzz(HapticKind.place);
    sfx.place(m);
    final over = totalCost - _level.budget;
    setMessage(
      r.skipped > 0
          ? 'Đổi ${r.changed.length} thanh sang ${m.shortName.toLowerCase()}, ${r.skipped} thanh không đổi được.'
          : (over > 0
                ? 'Đổi xong nhưng lố túi tiền \$$over.'
                : 'Đổi ${r.changed.length} thanh sang ${m.shortName.toLowerCase()}.'),
    );
    return true;
  }

  // ---- Chống chéo tự động ----
  BridgeMaterial? get _braceMaterial {
    bool ok(BridgeMaterial m) => _level.allowedMaterials.contains(m);
    if (!_material.isRoadSurface && !_material.tensionOnly && ok(_material)) {
      return _material;
    }
    for (final m in [BridgeMaterial.wood, BridgeMaterial.steel]) {
      if (ok(m)) return m;
    }
    return null;
  }

  /// Thêm thanh chéo cho các ô vuông còn lỏng (dừng khi hết ngân sách).
  int autoBrace() {
    _braceUses++;
    tutorial.offerTip(ToolTipId.autoBrace);
    final mat = _braceMaterial;
    if (mat == null) {
      _reject('Màn này chưa mở vật liệu để chống chéo.');
      return 0;
    }
    final found = EditOps.suggestBraces(_level, _beams, mat, _newBeamId);
    if (found.isEmpty) {
      setMessage('Không còn ô vuông nào cần chống chéo.');
      sfx.tick();
      return 0;
    }
    var next = _beams;
    var spent = totalCost;
    final added = <Beam>[];
    var cut = 0;
    for (final s in found) {
      if (spent + s.beam.cost > _level.budget) {
        cut++;
        continue;
      }
      spent += s.beam.cost;
      next = [...next, s.beam];
      added.add(s.beam);
    }
    if (added.isEmpty) {
      _reject('Hết túi tiền rồi, chưa chống chéo thêm được.');
      return 0;
    }
    _apply(_design(next));
    _placed = added;
    _pop(
      joints: [
        for (final b in added) ...[b.fromId, b.toId],
      ],
      beams: [for (final b in added) b.id],
    );
    buzz(HapticKind.place);
    sfx.place(mat);
    setMessage(
      cut > 0
          ? 'Chống chéo ${added.length} ô, còn $cut ô chưa đủ tiền.'
          : 'Đã chống chéo ${added.length} ô bằng ${mat.shortName.toLowerCase()}.',
    );
    return added.length;
  }

  void moveJoint(Anchor from, Anchor to) {
    if (from.id == to.id) return;
    if (from.isGround ||
        from.isStart ||
        from.isEnd ||
        from.isSplitJoint ||
        to.isSplitJoint) {
      _reject('Cậu thợ chọn khớp với điểm đến cho đúng nghen.');
      return;
    }
    final moving = <Beam>[];
    final unchanged = <Beam>[];
    for (final b in _beams) {
      if (b.fromId == from.id || b.toId == from.id) {
        moving.add(b);
      } else {
        unchanged.add(b);
      }
    }
    if (moving.isEmpty) {
      _reject('Khớp này chưa có thanh nào hết trơn.');
      return;
    }
    final anchors = {for (final a in _level.anchors) a.id: a};
    final updated = [...unchanged];
    for (final beam in moving) {
      final a = beam.fromId == from.id ? to : anchors[beam.fromId]!;
      final b = beam.toId == from.id ? to : anchors[beam.toId]!;
      final chk = Rules.validate(a, b, updated, _level, beam.material);
      if (!chk.allowed) {
        _reject(chk.reason ?? 'Dời khớp qua đó không được đâu.');
        return;
      }
      updated.add(
        beam.copyWith(
          fromId: a.id,
          toId: b.id,
          length: chk.length,
          cost: chk.cost,
        ),
      );
    }
    _apply(_design(updated));
    _weakBeam = null;
    _weakJoints = const {};
    setMessage('Dời khớp xong rồi nè.');
    buzz(HapticKind.place);
    sfx.place(moving.first.material);
  }

  void remove(String id) {
    if (!_beams.any((b) => b.id == id)) return;
    removeBeams({id});
  }

  void clearAll() {
    if (_beams.isEmpty) return;
    _apply(_design(const []));
    sfx.remove();
  }

  void toggleSplit(Anchor anchor) {
    if (anchor.isGround || anchor.isStart || anchor.isEnd) {
      _reject('Chỉ tách được khớp tự do thôi nghen.');
      return;
    }
    _apply(
      Design(
        _beams,
        _level.anchors
            .map(
              (a) => a.id == anchor.id
                  ? a.copyWith(isSplitJoint: !a.isSplitJoint)
                  : a,
            )
            .toList(),
      ),
    );
    sfx.tick();
  }

  void mirror() {
    final extra = Rules.mirror(_level, _beams);
    if (extra.isEmpty) {
      _reject('Chưa có thanh nào để lật hết.');
      return;
    }
    _apply(_design([..._beams, ...extra]));
    sfx.place(extra.first.material);
  }

  void undo() {
    final previous = _history.undo(_snapshotNow());
    if (previous == null) return;
    _show(previous);
    sfx.remove();
  }

  void redo() {
    final next = _history.redo(_snapshotNow());
    if (next == null) return;
    _show(next);
    sfx.tick();
  }

  void loadPreset(List<Beam> layout, String label) {
    _apply(_design(layout));
    final result = Rules.evaluate(_level, layout);
    setMessage(
      result.passed
          ? 'Nạp xong $label rồi nè.'
          : _invalidRouteReason(result),
    );
    panel = null;
  }

  void reinforce(String id) {
    final idx = _beams.indexWhere((b) => b.id == id);
    if (idx < 0) return;
    final old = _beams[idx];
    final others = _beams.where((b) => b.id != id).toList();
    final a = point(old.fromId);
    final b = point(old.toId);
    if (a == null || b == null) return;
    final chk = Rules.validate(a, b, others, _level, BridgeMaterial.steel);
    if (!chk.allowed) {
      _reject(chk.reason ?? 'Thanh này thay không được đâu.');
      return;
    }
    final beam = old.copyWith(material: BridgeMaterial.steel, cost: chk.cost);
    _apply(_design([...others, beam]));
    _placed = [beam];
    _weakBeam = null;
    buzz(HapticKind.place);
    sfx.place(BridgeMaterial.steel);
    notifyListeners();
  }

  void fixWeakBeam() {
    final broken = (_outcome?.broken ?? 0) > 0;
    final id = broken ? _outcome?.top.firstOrNull?.beamId : null;
    final unsupported = broken ? _unsupportedJoints() : const <String>{};
    leaveTest();
    _hintLevel = _defeats[_level.id] ?? 0;
    _weakBeam = (_buildMode == BuildMode.guided || _hintLevel >= 2) ? id : null;
    _weakJoints = unsupported;
    if (_hintLevel >= 3 && _level.presetEvidence != null) {
      setMessage('Bí quá thì bấm Gợi ý xem mẫu nghen cậu thợ.');
    } else if (unsupported.isNotEmpty) {
      setMessage('Chống mấy khớp đỏ lại đi cậu thợ.');
    } else if (_weakBeam != null) {
      setMessage('Thanh đỏ yếu quá, gia cố lại nghen.');
    } else {
      setMessage('Chỉnh lại cầu rồi thử nữa nghen.');
    }
    notifyListeners();
  }

  Set<String> _unsupportedJoints() {
    final deck = _beams.where((b) => b.material.isRoadSurface).toList();
    final frame = _beams.where((b) => !b.material.isRoadSurface).toList();
    final byId = {for (final a in _level.anchors) a.id: a};
    final held = <String>{};
    for (final b in frame) {
      held.add(b.fromId);
      held.add(b.toId);
    }
    final out = <String>{};
    for (final b in deck) {
      for (final j in [b.fromId, b.toId]) {
        final a = byId[j];
        if (!held.contains(j) && a != null && Lattice.isFree(a)) {
          out.add(j);
        }
      }
    }
    return out;
  }

  String _defeatReason(Simulation run) {
    if (run.boatCollided) return 'Cầu cản đường tàu rồi, cậu thợ.';
    if (run.brokenCount > 0) {
      return 'Cầu này chưa chịu nổi chuyến xe đâu, gãy ${run.brokenCount} thanh.';
    }
    return 'Xe chưa qua tới bờ bên kia.';
  }

  // ---- Simulation Loop ----
  double _deckStart = 0.0;
  double _deckEnd = 0.0;
  bool _hydraulicRun = false;
  bool _boatHorned = false;
  Timer? _countdownTimer;

  /// Lý do ngắn (tiếng Việt) vì sao nút "Chạy thử" đang bị vô hiệu,
  /// hoặc null nếu có thể chạy thử.
  String? get runBlockReason {
    // Nút "Chạy thử" hỏi lý do ở mỗi lần build; kết quả chỉ đổi khi cầu đổi.
    if (!identical(_runBlockBeams, _beams) ||
        !identical(_runBlockLevel, _level)) {
      _runBlockBeams = _beams;
      _runBlockLevel = _level;
      _runBlockValue = _computeRunBlock();
    }
    return _runBlockValue;
  }

  bool get showingRunBlock =>
      _message.isNotEmpty && _message == runBlockReason;

  List<Beam>? _runBlockBeams;
  Level? _runBlockLevel;
  String? _runBlockValue;

  Set<String> _validatedRoute = const {};
  Set<String> get validatedRoute => _validatedRoute;

  String _invalidRouteReason(TestResult result) =>
      result.unmetReason ?? 'Mặt đường chưa nối liền hai bờ.';

  String? _computeRunBlock() {
    if (_beams.isEmpty) return 'Cậu thợ nối hai bờ lại trước đã';
    if (buriedBeamIds.isNotEmpty) return Terrain.runBlockReason;
    final result = Rules.evaluate(_level, _beams);
    return result.passed ? null : _invalidRouteReason(result);
  }

  /// Người chơi chạm vào nút "Chạy thử" đang mờ: nói rõ lý do.
  void explainRunBlocked() {
    final reason = runBlockReason;
    if (reason == null) return;
    pointer.reset();
    if (_beams.isNotEmpty) _checkResult = Rules.evaluate(_level, _beams);
    _reject(reason);
  }

  TestResult? _checkResult;

  /// Kết quả nút "Kiểm tra" (chưa chạy xe) cho tới khi người chơi sửa cầu.
  TestResult? get checkResult => _checkResult;

  /// Kiểm tra tĩnh: có đường liên tục nối hai đầu trong ngân sách không? Nếu
  /// đạt, đường hợp lệ được tô sáng (cả trên bản vẽ lẫn cảnh) và giữ cho tới
  /// khi sửa cầu; nếu không, điện tín nêu rõ điều kiện chưa đạt và đầu mút cụt
  /// của mặt đường được đánh dấu đỏ.
  TestResult checkBridge() {
    leaveTest();
    pointer.reset();
    final result = _beams.isEmpty
        ? Rules.evaluate(_level, const [])
        : Rules.evaluate(_level, _beams);
    _checkResult = result;
    if (result.passed) {
      _validatedRoute = Set.unmodifiable(result.pathBeamIds);
      _weakBeam = null;
      setMessage(
        'Đường thông suốt: ${result.pathBeamIds.length} thanh nối hai bờ, '
        '\$${result.totalCost}/\$${_level.budget}, còn \$${result.remainingBudget}.',
      );
      buzz(HapticKind.place);
      sfx.place(BridgeMaterial.road);
    } else {
      _reject(_invalidRouteReason(result));
    }
    notifyListeners();
    return result;
  }

  void runTest() {
    leaveTest();
    final result = Rules.evaluate(_level, _beams);
    if (!result.passed) {
      _checkResult = result;
      _reject(_invalidRouteReason(result));
      return;
    }
    _validatedRoute = Set.unmodifiable(result.pathBeamIds);
    _message = '';
    _weakBeam = null;
    _weakJoints = const {};
    _deckStart = _level.anchors
        .firstWhere((a) => a.id == _level.startAnchorId)
        .x;
    _deckEnd = _level.anchors.firstWhere((a) => a.id == _level.endAnchorId).x;
    _hydraulicRun = _beams.any((b) => b.material == BridgeMaterial.hydraulic);
    _boatHorned = false;
    _paused = false;
    _scrubFrame = null;
    // Không còn snapToDefault(): camera trượt khỏi khung xây của người chơi
    // (zoom/pan/góc) sang camera chạy thử, và quay về đúng khung đó.
    pointer.camera.endFinishPush(snap: true);
    final next = Simulation(_level, _beams, _buildMode.collapseScale);
    _simFrame = next.frame();
    _sim = next;
    _setCountdown(3);

    _countdownTimer = Timer.periodic(const Duration(milliseconds: 350), (t) {
      if (!identical(_sim, next)) {
        t.cancel();
        return;
      }
      if (_panel != null) return;
      if (_countdown > 0) {
        _setCountdown(_countdown - 1);
      }
      if (_countdown <= 0) {
        t.cancel();
      }
    });
    notifyListeners();
  }

  double _pistonSpeed(SimFrame? prev, SimFrame next) {
    if (!_hydraulicRun || prev == null) return 0.0;
    final dt = next.time - prev.time;
    final a = prev.beams;
    final b = next.beams;
    if (dt <= 1e-6 || a.length != b.length) return 0.0;
    var sum = 0.0;
    for (var i = 0; i < b.length; i++) {
      final nb = b[i];
      if (nb.material != BridgeMaterial.hydraulic || nb.isBroken) continue;
      final pb = a[i];
      if (pb.id != nb.id) continue;
      sum +=
          (hypot2d(nb.x2 - nb.x1, nb.y2 - nb.y1) -
                  hypot2d(pb.x2 - pb.x1, pb.y2 - pb.y1))
              .abs();
    }
    return sum / dt;
  }

  /// Hoành độ đầu / cuối mặt cầu của lượt chạy hiện tại (đơn vị ô).
  double get deckStart => _deckStart;
  double get deckEnd => _deckEnd;

  /// Tiến độ chuyến xe qua cầu 0..1 (xe dẫn đầu); 0 khi chưa lên cầu.
  double get vehicleProgress {
    final f = frame;
    if (f == null || f.vehicles.isEmpty) return 0.0;
    final span = _deckEnd - _deckStart;
    if (span <= 0) return 0.0;
    final lead = f.vehicles.firstWhere(
      (v) => v.active,
      orElse: () => f.vehicles.first,
    );
    return ((lead.x - _deckStart) / span).clamp(0.0, 1.0);
  }

  void tick(double dt) {
    final run = _sim;
    if (run == null || _countdown > 0 || _panel != null || _paused) return;
    final previous = _simFrame;
    final next = run.step(dt * _speed);
    _simFrame = next;

    for (final event in next.events) {
      switch (event.type) {
        case SimEventType.beamBreak:
          final mat =
              _beams
                  .where((b) => b.id == event.id)
                  .map((b) => b.material)
                  .firstOrNull ??
              BridgeMaterial.wood;
          sfx.breakBeam(mat);
          music.duck(true);
          buzz(HapticKind.breakBeam);
        case SimEventType.vehicleEnterBridge:
          sfx.enterBridge();
          buzz(HapticKind.place);
        case SimEventType.vehicleImpact:
          sfx.impact(event.intensity);
          buzz(HapticKind.remove);
        case SimEventType.vehicleSplash:
          sfx.splash(true);
          buzz(HapticKind.breakBeam);
        case SimEventType.debrisSplash:
          sfx.splash(false);
        case SimEventType.beamStrain:
          sfx.strainWarning();
          buzz(HapticKind.place);
      }
    }

    final v0 = next.vehicles.firstOrNull;
    final vehicle = (v0 != null && v0.active) ? v0 : null;
    final pv0 = previous?.vehicles.firstOrNull;
    final priorX = (pv0 != null && pv0.active && pv0.id == vehicle?.id)
        ? pv0.x
        : null;

    if (!_boatHorned) {
      final z = next.boatZProgress;
      if (z != null && z > -0.6) {
        _boatHorned = true;
        sfx.horn();
      }
    }
    sfx.wheels(
      vehicle,
      priorX,
      next.time - (previous?.time ?? next.time),
      _deckStart,
      _deckEnd,
      next.maxStressRatio,
      _pistonSpeed(previous, next),
    );
    if (run.reachedEnd || run.failed) {
      _finish(run);
    } else {
      notifyListeners();
    }
  }

  void _finish(Simulation run) {
    _flushSave();
    sfx.stopLoops();
    final passed = run.reachedEnd && !run.failed;
    final cost = totalCost;
    final stars = passed ? run.budgetStars(cost) : 0;
    sfx.result(passed, stars);
    music.result(passed);

    final best = store.progress(_level.id).lowestCost;
    final record = passed && best != null && cost < best;
    final quests = run.questResults();
    store.addQuests(
      _level.id,
      quests.where((q) => q.done).map((q) => q.quest.id),
    );

    _outcome = Outcome(
      passed: passed,
      stars: stars,
      peakStress: run.maxStressEver,
      broken: run.brokenCount,
      top: run.topStressed(3),
      cost: cost,
      record: record,
      reason: passed ? null : _defeatReason(run),
      quests: quests,
    );
    final frames = run.replayFrames();
    _replay = frames.isNotEmpty ? frames : [run.frame()];
    _replayIndex = _replay.length - 1;
    _sim = null;
    pointer.camera.beginFinishPush();

    if (passed) {
      _defeats.remove(_level.id);
      _hintLevel = 0;
      final old = store.progress(_level.id);
      store.saveProgress(
        _level.id,
        LevelProgress(
          isCompleted: true,
          lowestCost: cost,
          starsEarned: math.max(old.starsEarned, stars),
          savedBeams: _beams,
        ),
      );
    } else {
      _defeats[_level.id] = (_defeats[_level.id] ?? 0) + 1;
      _message = '';
    }
    notifyListeners();
  }

  void leaveTest() {
    _validatedRoute = const {};
    _checkResult = null;
    _countdownTimer?.cancel();
    sfx.stopLoops();
    music.clearDuck();
    _sim = null;
    _simFrame = null;
    _paused = false;
    _scrubFrame = null;
    _countdown = 0;
    _replay = const [];
    _outcome = null;
    pointer.camera.endFinishPush();
    _inspectingReplay = false;
    notifyListeners();
  }

  void stopTest() {
    leaveTest();
    _message = '';
    notifyListeners();
  }

  /// Lưu màn tự tạo rồi vào chơi. Lớp lưu trữ kiểm lại dữ liệu; nếu bị từ chối
  /// thì giữ nguyên trình chỉnh, hiện lý do và trả về các lỗi.
  List<InputIssue> saveCustom(Level value) {
    try {
      store.saveCustomLevel(value);
    } on InputRejected catch (e) {
      sfx.error();
      return e.issues;
    }
    _customLevels = store.customLevels();
    panel = null;
    play(value, showIntro: false);
    return const [];
  }

  @override
  void dispose() {
    _disposed = true;
    store.prepareSuspend = null;
    _analysisGen++;
    _flushSave();
    _countdownTimer?.cancel();
    _messageTimer?.cancel();
    _analysisTimer?.cancel();
    _hintTimer?.cancel();
    _history.clear();
    tutorial.dispose();
    tutorialStore.dispose();
    if (identical(UiSound.sfx, sfx)) UiSound.sfx = null;
    music.release();
    sfx.release();
    pointer.dispose();
    super.dispose();
  }
}
