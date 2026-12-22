// Tùy chọn, tiến độ, thống kê, thành tích và màn tự tạo của người chơi, lưu
// trong SQLite (`xuong_cau.db`, xem docs/sqlite-database.md).
//
// API công khai là các getter/setter ĐỒNG BỘ như bản dùng SharedPreferences:
// toàn bộ dữ liệu được nạp vào bộ nhớ một lần khi [Store.open]; mỗi setter sửa
// bản trong RAM ngay rồi đưa thay đổi vào hàng đợi ghi (write-through). Hàng
// đợi gộp các ghi trùng khóa, ghi tuần tự trong MỘT giao dịch cho mỗi mẻ, và
// được xả (flush) khi: hoàn thành/ghi tiến độ màn, lưu bản vẽ, ghi lượt chơi,
// app vào nền (paused/inactive/hidden/detached) và khi đóng Store. Lỗi ghi
// không làm app sập: log rồi thử lại, tối đa [maxWriteRetries] lần.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api.dart' show InputIssue, InputRejected, InputRules, Levels;
import '../core/models.dart';
import '../scene/quality.dart';
import '../ui/theme/motion.dart' show MotionPace;
import 'db/codec.dart';
import 'db/legacy_migration.dart';
import 'db/memory_backend.dart';
import 'db/sample_profile.dart';
import 'db/schema.dart';
import 'db/sqlite_backend.dart';
import 'db/store_models.dart';
import 'startup_trace.dart';

export 'db/store_models.dart' show PlayRecord, StoreBackend;

enum BuildMode {
  guided('Có gợi ý', 'Chỉ từng bước xây và dầm yếu khi sửa.', 1.0),
  standard('Tiêu chuẩn', 'Sức chịu tải chuẩn. Bật gợi ý khi cần.', 1.0),
  expert('Khắt khe', 'Dầm gãy sớm hơn khi chịu tải.', 0.45);

  const BuildMode(this.label, this.explanation, this.collapseScale);
  final String label;
  final String explanation;
  final double collapseScale;

  String get serializedName => name.toUpperCase();

  static BuildMode fromSerializedName(String? raw) {
    if (raw == null) return BuildMode.standard;
    final upper = raw.toUpperCase();
    for (final m in BuildMode.values) {
      if (m.serializedName == upper) return m;
    }
    return BuildMode.standard;
  }
}

/// Thống kê cộng dồn của người chơi (đọc an toàn: thiếu khóa thì là 0).
class PlayerStats {
  const PlayerStats({
    this.bridgesBuilt = 0,
    this.beamsPlaced = 0,
    this.moneySpent = 0,
    this.playSeconds = 0,
    this.runs = 0,
    this.failures = 0,
    this.customLevelsMade = 0,
  });

  /// Số cầu đã xây xong (lượt thử mà xe qua được).
  final int bridgesBuilt;

  /// Số thanh dầm đã đặt trong lúc xây.
  final int beamsPlaced;

  /// Tổng chi phí của mọi cầu đã đem ra thử.
  final int moneySpent;

  /// Thời gian ở màn chơi, tính bằng giây.
  final int playSeconds;

  /// Tổng số lượt thử cầu và số lượt thất bại.
  final int runs;
  final int failures;

  /// Số màn tự tạo đã lưu.
  final int customLevelsMade;
}

/// Tên bộ đếm trong bảng `stats`.
class StatKey {
  StatKey._();
  static const bridges = 'bridges_built';
  static const beams = 'beams_placed';
  static const spent = 'money_spent';
  static const play = 'play_seconds';
  static const runs = 'runs';
  static const fails = 'failures';
  static const custom = 'custom_levels_made';
}

/// Tạo backend mặc định (SQLite thật; test đổi thành bộ nhớ).
typedef StoreBackendFactory = Future<StoreBackend> Function();

Future<StoreBackend> _openDefaultBackend() async {
  if (kIsWeb) {
    return PrefsSnapshotBackend(await SharedPreferences.getInstance());
  }
  return SqliteStoreBackend.openDefault();
}

class Store with WidgetsBindingObserver {
  Store._(this.backend, this._d, this._clock) {
    _rebuildQuestIndex();
    try {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    } catch (_) {
      // Chưa có binding (test thuần): không có sự kiện vòng đời để theo dõi.
    }
  }

  /// Nơi dữ liệu thật sự nằm.
  final StoreBackend backend;
  final StoreSnapshot _d;
  final int Function() _clock;
  bool _observing = false;

  /// Cách tạo backend khi [open] không được truyền sẵn. App dùng SQLite;
  /// `test/flutter_test_config.dart` đổi thành bộ nhớ.
  static StoreBackendFactory defaultBackend = _openDefaultBackend;

  /// Store vừa mở gần nhất (TutorialStore dùng khi không được truyền Store).
  static Store? current;

  /// Số lần thử lại trong một lần flush. Mẻ lỗi vẫn nằm trong hàng đợi.
  static const int maxWriteRetries = 3;

  /// Mở Store: nạp dữ liệu từ backend (MỘT lượt truy vấn), chuyển dữ liệu cũ
  /// từ SharedPreferences nếu có (một lần), rồi sẵn sàng.
  static Future<Store> open({
    StoreBackend? backend,
    bool migrateLegacy = true,
    int Function()? clock,
  }) async {
    final b = backend ?? await defaultBackend();
    StartupTrace.mark('db-open');
    final StoreSnapshot snap;
    try {
      snap = await b.load();
    } catch (_) {
      await b.close();
      rethrow;
    }
    StartupTrace.mark('db-load');
    final store = Store._(
      b,
      snap,
      clock ?? () => DateTime.now().millisecondsSinceEpoch,
    );
    try {
      if (snap.meta[kMetaLegacyMigrated] != '1') {
        await store._migrateLegacy(migrateLegacy);
        StartupTrace.mark('db-migrate');
      }
    } catch (_) {
      await store.close();
      rethrow;
    }
    current = store;
    if (StartupTrace.log) debugPrint('[store] open ${store.debugSummary()}');
    return store;
  }

  // ---- Hàng đợi ghi ----

  WriteBatch _pending = WriteBatch();
  Timer? _timer;
  bool _microQueued = false;
  bool _closed = false;
  Future<void>? _draining;

  /// Submits any draft still in the game editor before a lifecycle flush.
  VoidCallback? prepareSuspend;
  int _writes = 0;
  int _failedWrites = 0;

  /// Số mẻ ghi đã thành công / thất bại (dev, test).
  int get writeCount => _writes;
  int get failedWriteCount => _failedWrites;

  /// Còn thay đổi chưa ghi xuống backend?
  bool get hasPendingWrites => !_pending.isEmpty || _draining != null;

  /// Sửa bản trong RAM ngay, rồi xếp mẻ ghi. [urgent]: ghi ngay (microtask kế
  /// tiếp, gộp các thay đổi cùng nhịp); ngược lại gộp theo `backend.debounce`.
  void _commit(WriteBatch b, {bool urgent = false}) {
    applyBatch(_d, b, historyLimit: 200);
    if (b.customLevels.isNotEmpty) _customCache = null;
    if (b.wipe || b.quests.isNotEmpty) _rebuildQuestIndex();
    _pending.absorb(b);
    _schedule(urgent);
  }

  void _schedule(bool urgent) {
    if (_closed) return;
    final delay = backend.debounce;
    if (urgent || delay == Duration.zero) {
      _timer?.cancel();
      _timer = null;
      if (_microQueued) return;
      _microQueued = true;
      scheduleMicrotask(() {
        _microQueued = false;
        unawaited(flush());
      });
      return;
    }
    _timer ??= Timer(delay, () {
      _timer = null;
      unawaited(flush());
    });
  }

  /// Ghi mọi thay đổi đang chờ xuống backend và đợi xong. An toàn khi gọi
  /// nhiều lần/đồng thời: các mẻ ghi nối đuôi nhau.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    if (_closed || (_pending.isEmpty && _draining == null)) {
      return Future<void>.value();
    }
    final active = _draining;
    if (active != null) return active;
    final done = Completer<void>();
    _draining = done.future;
    unawaited(_drain(done));
    return done.future;
  }

  Future<void> _drain(Completer<void> done) async {
    var retries = 0;
    try {
      while (!_pending.isEmpty) {
        final batch = _pending;
        _pending = WriteBatch();
        try {
          await backend.apply(batch);
          _writes++;
          retries = 0;
        } catch (e, s) {
          _failedWrites++;
          debugPrint('[store] ghi thất bại: $e\n$s');
          // Reinsert before newer edits, so the newest value for each key wins.
          batch.absorb(_pending);
          _pending = batch;
          if (++retries > maxWriteRetries) return;
        }
      }
      if (StartupTrace.log) debugPrint('[store] flushed sig=${digest()}');
    } finally {
      _draining = null;
      done.complete();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    // paused / inactive / hidden / detached: có thể bị hệ thống tắt bất kỳ lúc nào.
    prepareSuspend?.call();
    unawaited(flush());
  }

  /// Xả hàng đợi, đóng backend. Dùng khi tắt app hoặc test mô phỏng restart.
  Future<void> close() async {
    if (_closed) return;
    await _flushConfirmed();
    if (_closed) return;
    _closed = true;
    prepareSuspend = null;
    _timer?.cancel();
    if (_observing) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _observing = false;
    }
    if (identical(current, this)) current = null;
    await backend.close();
  }

  // ---- Chuyển dữ liệu cũ ----

  Future<void> _migrateLegacy(bool enabled) async {
    final now = _clock();
    final batch = WriteBatch()
      ..meta[kMetaLegacyMigrated] = '1'
      ..meta[kMetaCreatedAt] = '$now';
    LegacyImport? legacy;
    if (enabled) {
      final prefs = await SharedPreferences.getInstance();
      legacy = readLegacyPrefs(prefs, now);
      if (!legacy.isEmpty) batch.absorb(legacy.batch);
    }
    applyBatch(_d, batch, historyLimit: 200);
    _rebuildQuestIndex();
    _customCache = null;
    try {
      // Một giao dịch: dữ liệu cũ + cờ "đã chuyển" cùng vào hoặc cùng không.
      await backend.apply(batch);
      if (legacy != null && !legacy.isEmpty) {
        debugPrint('[store] đã chuyển ${legacy.consumedKeys.length} khóa cũ');
      }
    } catch (e, s) {
      debugPrint('[store] chuyển dữ liệu cũ chưa ghi được: $e\n$s');
      _pending.absorb(batch);
      _schedule(false);
    }
  }

  // ---- Tùy chọn (bảng settings) ----

  /// Đọc một tùy chọn thô (null nếu chưa đặt). Dành cho TutorialStore và dev.
  String? setting(String key) => _d.settings[key];

  /// Ghi một tùy chọn thô; null = xóa.
  void putSetting(String key, String? value, {bool urgent = false}) {
    if (_d.settings[key] == value) return;
    _commit(WriteBatch()..settings[key] = value, urgent: urgent);
  }

  bool _bool(String key, bool def) {
    final v = _d.settings[key];
    if (v == null) return def;
    return v == '1' || v == 'true';
  }

  double _double(String key, double def) =>
      double.tryParse(_d.settings[key] ?? '') ?? def;

  bool get muted => _bool('muted', false);
  set muted(bool v) => putSetting('muted', v ? '1' : '0');

  bool get unlockAll => _bool('unlock_all', false);
  set unlockAll(bool v) => putSetting('unlock_all', v ? '1' : '0');

  bool get music => _bool('music', true);
  set music(bool v) => putSetting('music', v ? '1' : '0');

  BuildMode get buildMode =>
      BuildMode.fromSerializedName(_d.settings['build_mode']);
  set buildMode(BuildMode v) => putSetting('build_mode', v.serializedName);

  double get musicVolume => _double('music_volume', 0.7).clamp(0.0, 1.0);
  set musicVolume(double v) =>
      putSetting('music_volume', v.clamp(0.0, 1.0).toString());

  double get sfxVolume => _double('sfx_volume', 0.85).clamp(0.0, 1.0);
  set sfxVolume(double v) =>
      putSetting('sfx_volume', v.clamp(0.0, 1.0).toString());

  bool get vibration => _bool('vibration', true);
  set vibration(bool v) => putSetting('vibration', v ? '1' : '0');

  /// Null means the player never chose, so the quality is picked per device.
  SceneQuality? get sceneQuality =>
      SceneQuality.parse(_d.settings['scene_quality']);
  set sceneQuality(SceneQuality? v) =>
      putSetting('scene_quality', v?.serializedName);

  DayTime get dayTime => DayTime.parse(_d.settings['day_time']) ?? DayTime.auto;
  set dayTime(DayTime v) => putSetting('day_time', v.name);

  /// Nhịp chuyển cảnh (Chậm / Vừa / Nhanh); khóa `motion_speed` trong bảng
  /// settings. Mặc định Vừa, dữ liệu lạ cũng về Vừa.
  MotionPace get motionSpeed => MotionPace.parse(_d.settings['motion_speed']);
  set motionSpeed(MotionPace v) => putSetting('motion_speed', v.name);

  int get lastLevel {
    const forced = int.fromEnvironment('XC_LEVEL', defaultValue: -1);
    return forced >= 0
        ? forced
        : (int.tryParse(_d.settings['last_level'] ?? '') ?? 0);
  }

  set lastLevel(int v) => putSetting('last_level', '$v');

  // ---- Thống kê, kỷ lục, thành tích, cấp bậc ----

  int _stat(String key) {
    final v = _d.stats[key] ?? 0;
    return v < 0 ? 0 : v;
  }

  PlayerStats get stats => PlayerStats(
    bridgesBuilt: _stat(StatKey.bridges),
    beamsPlaced: _stat(StatKey.beams),
    moneySpent: _stat(StatKey.spent),
    playSeconds: _stat(StatKey.play),
    runs: _stat(StatKey.runs),
    failures: _stat(StatKey.fails),
    customLevelsMade: _stat(StatKey.custom),
  );

  void addPlayTime(int seconds) {
    if (seconds <= 0) return;
    _commit(WriteBatch()..stats[StatKey.play] = _stat(StatKey.play) + seconds);
  }

  void addBeamsPlaced(int count) {
    if (count <= 0) return;
    _commit(WriteBatch()..stats[StatKey.beams] = _stat(StatKey.beams) + count);
  }

  ProgressRow? _row(int id) => _d.progress[id];

  /// Bản sao dòng tiến độ để sửa (tạo mới nếu chưa có).
  ProgressRow _editRow(int id) =>
      _row(id)?.copy() ?? ProgressRow(id, updatedAt: _clock());

  /// Ứng suất đỉnh thấp nhất (0-1+) trong các lượt qua màn; null nếu chưa có.
  double? lowestStress(int id) => _row(id)?.bestStress;

  /// Số lượt thử và số lượt thất bại của một màn (từ khi có thống kê).
  int runCount(int id) => _row(id)?.attempts ?? 0;
  int failCount(int id) => _row(id)?.failures ?? 0;

  /// Ghi nhận một lượt thử cầu. KHÔNG đụng tới tiến độ/sao (việc đó do
  /// `saveProgress` lo); chỉ cập nhật thống kê, kỷ lục ứng suất và lịch sử.
  void recordRun({
    required int levelId,
    required bool passed,
    required int cost,
    double? peakStress,
    Iterable<BridgeMaterial> materials = const [],
    int? stars,
    int? playedAt,
  }) {
    final now = _clock();
    final b = WriteBatch();
    b.stats[StatKey.runs] = _stat(StatKey.runs) + 1;
    if (cost > 0) b.stats[StatKey.spent] = _stat(StatKey.spent) + cost;
    final row = _editRow(levelId)
      ..attempts += 1
      ..updatedAt = now;
    if (passed) {
      b.stats[StatKey.bridges] = _stat(StatKey.bridges) + 1;
      if (peakStress != null && peakStress.isFinite && peakStress >= 0) {
        final best = row.bestStress;
        if (best == null || peakStress < best) row.bestStress = peakStress;
      }
      for (final m in materials) {
        final name = m.serializedName;
        if (!_d.materials.containsKey(name)) b.materials[name] = now;
      }
    } else {
      b.stats[StatKey.fails] = _stat(StatKey.fails) + 1;
      row.failures += 1;
    }
    b.progress[levelId] = row;
    b.history.add(
      PlayRecord(
        levelId: levelId,
        passed: passed,
        cost: cost < 0 ? 0 : cost,
        stars: passed ? stars?.clamp(0, 3).toInt() : null,
        peakStress: peakStress != null && peakStress.isFinite && peakStress >= 0
            ? peakStress
            : null,
        playedAt: playedAt ?? now,
      ),
    );
    _commit(b, urgent: true);
  }

  /// Các lượt chơi gần nhất (cũ -> mới), tối đa 200; bảng `play_history` giữ nhiều hơn.
  List<PlayRecord> get recentRuns => List.unmodifiable(_d.history);

  /// Tổng số lượt chơi đã ghi trong `play_history`.
  int get totalRuns => _d.historyTotal;

  /// Vật liệu đã từng dùng trong một cầu qua được.
  Set<BridgeMaterial> get usedMaterials => {
    for (final m in _d.materials.keys) BridgeMaterial.fromSerializedName(m),
  };

  /// Huy hiệu đã mở: id -> thời điểm mở (ms từ epoch).
  Map<String, int> get achievementUnlocks => {
    for (final a in _d.achievements.values) a.id: a.unlockedAt,
  };

  /// Mở huy hiệu mới; những huy hiệu có `unseen` sẽ hiện chấm "MỚI" trong sổ.
  void unlockAchievements(Map<String, int> ids, {bool unseen = true}) {
    if (ids.isEmpty) return;
    final b = WriteBatch();
    ids.forEach((id, at) {
      final old = _d.achievements[id];
      b.achievements[id] = AchievementRow(
        id,
        at,
        seen: unseen ? false : (old?.seen ?? true),
      );
    });
    _commit(b, urgent: true);
  }

  /// Huy hiệu vừa mở mà người chơi chưa mở sổ để xem.
  Set<String> get unseenAchievements => {
    for (final a in _d.achievements.values)
      if (!a.seen) a.id,
  };

  void markAchievementsSeen() {
    final b = WriteBatch();
    for (final a in _d.achievements.values) {
      if (!a.seen) b.achievements[a.id] = a.copy()..seen = true;
    }
    if (b.achievements.isNotEmpty) _commit(b);
  }

  /// Chỉ số cấp bậc đã được "đóng dấu" cho người chơi xem (null = chưa từng).
  int? get rankSeen {
    final v = int.tryParse(_d.settings['rank_seen'] ?? '');
    return v != null && v >= 0 ? v : null;
  }

  set rankSeen(int? v) => putSetting('rank_seen', v?.toString());

  // ---- Nhiệm vụ phụ ----

  final Map<int, Set<String>> _questIndex = {};

  void _rebuildQuestIndex() {
    _questIndex.clear();
    for (final q in _d.quests.values) {
      (_questIndex[q.levelId] ??= {}).add(q.objectiveId);
    }
  }

  Set<String> quests(int id) => {...?_questIndex[id]};

  void addQuests(int id, Iterable<String> done) {
    final known = _questIndex[id] ?? const <String>{};
    final fresh = done.where((q) => !known.contains(q)).toSet();
    if (fresh.isEmpty) return;
    final now = _clock();
    final b = WriteBatch();
    for (final q in fresh) {
      b.quests['$id|$q'] = QuestRow(id, q, now);
    }
    _commit(b, urgent: true);
  }

  // ---- Tiến độ và bản vẽ ----

  LevelProgress progress(int id) {
    final row = _row(id);
    if (row == null) {
      final d = _d.designs[id];
      if (d == null) return const LevelProgress();
      return LevelProgress(savedBeams: d.beams);
    }
    return LevelProgress(
      isCompleted: row.completed,
      lowestCost: row.bestCost,
      starsEarned: row.stars.clamp(0, 3),
      savedBeams: (_d.designs[id] ?? _d.bestSolutions[id])?.beams ?? const [],
    );
  }

  /// Cập nhật dòng tiến độ từ [value] (chỉ khi có thay đổi), trả null nếu y hệt.
  ProgressRow? _progressChange(int id, LevelProgress value) {
    final old = _row(id);
    final stars = value.starsEarned.clamp(0, 3);
    if (old != null &&
        old.completed == value.isCompleted &&
        old.stars == stars &&
        old.bestCost == value.lowestCost) {
      return null;
    }
    final row = _editRow(id);
    final now = _clock();
    if (value.isCompleted && !row.completed) row.completedAt = now;
    if (!value.isCompleted) row.completedAt = null;
    row
      ..completed = value.isCompleted
      ..stars = stars
      ..bestCost = value.lowestCost
      ..updatedAt = now;
    return row;
  }

  /// Lưu tiến độ màn (gọi khi qua màn): sao, chi phí thấp nhất và cầu lời giải.
  void saveProgress(int id, LevelProgress value) {
    final b = WriteBatch();
    final previousCost = _row(id)?.bestCost;
    final submittedCost = value.lowestCost;
    final bestCost =
        previousCost != null &&
            (submittedCost == null || previousCost < submittedCost)
        ? previousCost
        : submittedCost;
    final row = _progressChange(id, value.copyWith(lowestCost: bestCost));
    if (row != null) b.progress[id] = row;
    if (value.isCompleted && value.savedBeams.isNotEmpty) {
      final design = DesignRow.fromBeams(
        id,
        value.savedBeams,
        kind: kDesignSolution,
        splitJson: _d.designs[id]?.splitJson,
        updatedAt: _clock(),
      );
      final previous = _d.bestSolutions[id];
      if (design.matchesRecord(row ?? _row(id)) &&
          (previous == null || design.totalCost < previous.totalCost)) {
        b.bestSolutions[id] = design;
      }
    }
    if (b.isEmpty) return;
    _commit(b, urgent: true);
  }

  /// Lưu bản nháp đang xây (và các khớp đã tách) của màn.
  void saveDesign(int id, LevelProgress value, Iterable<String> split) {
    final b = WriteBatch();
    b.designs[id] = DesignRow.fromBeams(
      id,
      value.savedBeams,
      kind: kDesignDraft,
      splitJson: jsonEncode(split.toList()),
      updatedAt: _clock(),
    );
    _commit(b, urgent: true);
  }

  /// The cheapest confirmed winning bridge, independent of the current draft.
  List<Beam> bestSolution(int id) => _d.bestSolutions[id]?.beams ?? const [];

  Set<String>? splitJoints(int id) =>
      (_d.designs[id] ?? _d.bestSolutions[id])?.split;

  // ---- Màn tự tạo ----

  List<Level>? _customCache;

  List<Level> customLevels() {
    final cached = _customCache;
    if (cached != null) return List.of(cached);
    final rows = _d.customLevels.values.toList()
      ..sort((a, b) {
        final c = a.createdAt.compareTo(b.createdAt);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    final out = <Level>[];
    for (final r in rows) {
      try {
        out.add(levelFromJson(jsonDecode(r.json) as Map<String, dynamic>));
      } catch (e) {
        debugPrint('[store] bỏ qua màn tự tạo ${r.id} hỏng: $e');
      }
    }
    _customCache = out;
    return List.of(out);
  }

  /// Các lỗi nhập của màn tự tạo [value] (rỗng nếu hợp lệ). Lớp lưu trữ tự
  /// kiểm, không tin UI: tên, mô tả, ngân sách, lưới, điểm A/B, số màn tối đa,
  /// chặn trùng tên với màn tự tạo khác và màn có sẵn.
  List<InputIssue> customLevelIssues(Level value) => InputRules.customLevel(
    value,
    others: customLevels(),
    reserved: [for (final l in Levels.all) l.name],
  );

  /// Lưu màn tự tạo. Ném [InputRejected] nếu dữ liệu không hợp lệ; tên và mô tả
  /// được chuẩn hóa (cắt đầu đuôi, gộp khoảng trắng) trước khi ghi.
  void saveCustomLevel(Level raw) {
    final issues = customLevelIssues(raw);
    if (issues.isNotEmpty) throw InputRejected(issues);
    final value = raw.copyWith(
      name: InputRules.normalize(raw.name),
      description: InputRules.normalize(raw.description),
    );
    final now = _clock();
    final old = _d.customLevels[value.id];
    final b = WriteBatch();
    b.customLevels[value.id] = CustomLevelRow(
      value.id,
      value.name,
      jsonEncode(levelToJson(value)),
      createdAt: old?.createdAt ?? now,
      updatedAt: now,
    );
    if (old == null) b.stats[StatKey.custom] = _stat(StatKey.custom) + 1;
    final design = _d.designs[value.id];
    if (design != null && design.splitJson != null) {
      b.designs[value.id] = design.copy()..splitJson = null;
    }
    _commit(b, urgent: true);
  }

  // ---- Tên cậu thợ (hồ sơ) ----

  /// Tên hồ sơ người chơi, null khi chưa đặt.
  String? get profileName {
    final raw = _d.settings[InputRules.profileNameKey];
    return raw == null || InputRules.profileName(raw) != null ? null : raw;
  }

  /// Đặt tên cậu thợ; ném [InputRejected] nếu không hợp lệ. Trả về tên đã
  /// chuẩn hóa đã lưu.
  String setProfileName(String raw) {
    final error = InputRules.profileName(raw);
    if (error != null) {
      throw InputRejected([InputIssue('profile', error)]);
    }
    final name = InputRules.normalize(raw);
    putSetting(InputRules.profileNameKey, name, urgent: true);
    return name;
  }

  // ---- Hướng dẫn chơi (bảng tutorial) ----

  bool tutorialSeen(String stepId) => _d.tutorial[stepId] ?? false;

  void setTutorialSeen(String stepId, bool seen) {
    if (tutorialSeen(stepId) == seen) return;
    _commit(WriteBatch()..tutorial[stepId] = seen ? true : null);
  }

  /// Quên mọi mục hướng dẫn (nút "Xem lại hướng dẫn").
  void resetTutorial() {
    if (_d.tutorial.isEmpty) return;
    _commit(
      WriteBatch()
        ..tutorial.addAll({for (final k in _d.tutorial.keys) k: null}),
    );
  }

  // ---- Dữ liệu mẫu / xóa dữ liệu ----

  /// Xóa tiến trình chơi (tiến độ, bản vẽ, nhiệm vụ, lịch sử, thống kê, thành
  /// tích, vật liệu, màn cuối, cấp đã xem). GIỮ tùy chọn, màn tự tạo và hướng
  /// dẫn. Ghi xong mới trả về.
  Future<void> clearProgress() {
    _commit(
      WriteBatch()
        ..wipe = true
        ..settings['last_level'] = null
        ..settings['rank_seen'] = null
        ..meta[kMetaSampleLoaded] = null,
      urgent: true,
    );
    return _flushConfirmed();
  }

  Future<void> _flushConfirmed() async {
    await flush();
    if (hasPendingWrites) throw StateError('Chưa ghi được dữ liệu xuống kho.');
  }

  bool get canLoadSampleProfile =>
      !isSampleProfile &&
      _d.progress.isEmpty &&
      _d.historyTotal == 0 &&
      _d.achievements.isEmpty &&
      _d.stats.values.every((count) => count == 0);

  Future<void> loadSampleProfile() {
    if (!canLoadSampleProfile) {
      throw StateError('Hồ sơ đã có dữ liệu chơi.');
    }
    _commit(buildSampleProfile(_clock()), urgent: true);
    return _flushConfirmed();
  }

  bool get isSampleProfile => sampleProfileName != null;
  String? get sampleProfileName => _d.meta[kMetaSampleLoaded];

  // ---- Chẩn đoán (dev, test) ----

  /// Dấu vân tay ngắn của toàn bộ dữ liệu: so trước/sau khi khởi động lại.
  String digest() {
    var h = 0x811c9dc5;
    for (final c in _d.canonical().codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  /// Một dòng tóm tắt (log `[store]`, script tool/persistence_check.ps1).
  String debugSummary() {
    final done = _d.progress.values.where((r) => r.completed).length;
    final stars = _d.progress.values.fold<int>(0, (s, r) => s + r.stars);
    return 'backend=${backend.name} levels=${_d.progress.length} '
        'completed=$done stars=$stars history=${_d.historyTotal} '
        'ach=${_d.achievements.length} designs=${_d.designs.length} '
        'best=${_d.bestSolutions.length} custom=${_d.customLevels.length} settings=${_d.settings.length} '
        'sig=${digest()}';
  }

  /// Bản chụp hiện tại (chỉ đọc, dùng cho test).
  @visibleForTesting
  StoreSnapshot get snapshotForTest => _d;
}
