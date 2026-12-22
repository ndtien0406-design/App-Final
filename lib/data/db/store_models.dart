// Mô hình dữ liệu của lớp lưu trữ: mỗi lớp *Row ứng với một bảng của
// `xuong_cau.db` (xem docs/sqlite-database.md), [StoreSnapshot] là toàn bộ dữ
// liệu nạp một lần khi mở, [WriteBatch] là một mẻ ghi (một giao dịch), còn
// [StoreBackend] là giao diện mà SQLite thật và bản bộ nhớ (test/web) cùng làm.
import 'dart:convert';

import '../../core/models.dart';
import 'codec.dart';

/// Tên cột `result` của lịch sử lượt chơi.
const String kResultPass = 'pass';
const String kResultFail = 'fail';

/// Bản vẽ: `draft` = cầu đang xây dở, `solution` = lời giải đã qua màn.
const int kHistoryRetention = 1000;

const String kDesignDraft = 'draft';
const String kDesignSolution = 'solution';

/// Bảng `level_progress`: một dòng cho mỗi màn từng được chơi.
class ProgressRow {
  ProgressRow(
    this.levelId, {
    this.completed = false,
    this.stars = 0,
    this.bestCost,
    this.bestStress,
    this.attempts = 0,
    this.failures = 0,
    this.completedAt,
    this.updatedAt = 0,
  });

  final int levelId;
  bool completed;
  int stars;
  int? bestCost;
  double? bestStress;
  int attempts;
  int failures;
  int? completedAt;
  int updatedAt;

  ProgressRow copy() => ProgressRow(
    levelId,
    completed: completed,
    stars: stars,
    bestCost: bestCost,
    bestStress: bestStress,
    attempts: attempts,
    failures: failures,
    completedAt: completedAt,
    updatedAt: updatedAt,
  );

  Map<String, Object?> toMap() => {
    'level_id': levelId,
    'completed': completed ? 1 : 0,
    'stars': stars,
    'best_cost': bestCost,
    'best_stress': bestStress,
    'attempts': attempts,
    'failures': failures,
    'completed_at': completedAt,
    'updated_at': updatedAt,
  };

  factory ProgressRow.fromMap(Map<String, Object?> m) => ProgressRow(
    (m['level_id']! as num).toInt(),
    completed: ((m['completed'] as num?) ?? 0) != 0,
    stars: ((m['stars'] as num?)?.toInt() ?? 0).clamp(0, 3),
    bestCost: (m['best_cost'] as num?)?.toInt(),
    bestStress: (m['best_stress'] as num?)?.toDouble(),
    attempts: (m['attempts'] as num?)?.toInt() ?? 0,
    failures: (m['failures'] as num?)?.toInt() ?? 0,
    completedAt: (m['completed_at'] as num?)?.toInt(),
    updatedAt: (m['updated_at'] as num?)?.toInt() ?? 0,
  );
}

/// Bảng `saved_designs`: cầu đang xây dở hoặc lời giải đã lưu của một màn.
class DesignRow {
  DesignRow(
    this.levelId, {
    this.kind = kDesignDraft,
    required this.beamsJson,
    this.splitJson,
    this.beamCount = 0,
    this.updatedAt = 0,
  });

  /// Dựng từ danh sách thanh (đã mã hóa sẵn JSON, giữ bản đã giải mã để đọc
  /// lại không phải giải mã lần nữa).
  factory DesignRow.fromBeams(
    int levelId,
    List<Beam> beams, {
    String kind = kDesignDraft,
    String? splitJson,
    int updatedAt = 0,
  }) {
    final row = DesignRow(
      levelId,
      kind: kind,
      beamsJson: jsonEncode(beams.map(beamToJson).toList()),
      splitJson: splitJson,
      beamCount: beams.length,
      updatedAt: updatedAt,
    );
    row._beams = List.unmodifiable(beams);
    return row;
  }

  final int levelId;
  String kind;
  String beamsJson;
  String? splitJson;
  int beamCount;
  int updatedAt;
  List<Beam>? _beams;

  /// Các thanh đã giải mã (rỗng nếu JSON hỏng: dữ liệu xấu không làm sập game).
  List<Beam> get beams {
    final cached = _beams;
    if (cached != null) return cached;
    try {
      final raw = (jsonDecode(beamsJson) as List?) ?? const [];
      return _beams = List.unmodifiable(
        raw.map((e) => beamFromJson(e as Map<String, dynamic>)),
      );
    } catch (_) {
      return _beams = const [];
    }
  }

  /// Tập khớp đã tách; null nếu chưa từng ghi hoặc JSON hỏng.
  Set<String>? get split {
    final text = splitJson;
    if (text == null) return null;
    try {
      return (jsonDecode(text) as List).map((e) => e.toString()).toSet();
    } catch (_) {
      return null;
    }
  }

  int get totalCost => beams.fold(0, (total, beam) => total + beam.cost);

  bool matchesRecord(ProgressRow? progress) =>
      progress != null &&
      progress.completed &&
      kind == kDesignSolution &&
      beams.isNotEmpty &&
      totalCost == progress.bestCost;

  Map<String, Object?> toSolutionMap() => toMap()..remove('kind');

  DesignRow copy() {
    final c = DesignRow(
      levelId,
      kind: kind,
      beamsJson: beamsJson,
      splitJson: splitJson,
      beamCount: beamCount,
      updatedAt: updatedAt,
    );
    c._beams = _beams;
    return c;
  }

  Map<String, Object?> toMap() => {
    'level_id': levelId,
    'kind': kind,
    'beams_json': beamsJson,
    'split_json': splitJson,
    'beam_count': beamCount,
    'updated_at': updatedAt,
  };

  factory DesignRow.fromMap(Map<String, Object?> m) => DesignRow(
    (m['level_id']! as num).toInt(),
    kind: (m['kind'] as String?) ?? kDesignDraft,
    beamsJson: (m['beams_json'] as String?) ?? '[]',
    splitJson: m['split_json'] as String?,
    beamCount: (m['beam_count'] as num?)?.toInt() ?? 0,
    updatedAt: (m['updated_at'] as num?)?.toInt() ?? 0,
  );
}

/// Bảng `achievements`.
class AchievementRow {
  AchievementRow(this.id, this.unlockedAt, {this.seen = false});
  final String id;
  final int unlockedAt;
  bool seen;

  AchievementRow copy() => AchievementRow(id, unlockedAt, seen: seen);

  Map<String, Object?> toMap() => {
    'id': id,
    'unlocked_at': unlockedAt,
    'seen': seen ? 1 : 0,
  };

  factory AchievementRow.fromMap(Map<String, Object?> m) => AchievementRow(
    m['id']! as String,
    (m['unlocked_at'] as num?)?.toInt() ?? 0,
    seen: ((m['seen'] as num?) ?? 0) != 0,
  );
}

/// Bảng `quests`: mỗi dòng là một mục tiêu phụ đã hoàn thành.
class QuestRow {
  const QuestRow(this.levelId, this.objectiveId, this.doneAt);
  final int levelId;
  final String objectiveId;
  final int doneAt;

  String get key => '$levelId|$objectiveId';

  Map<String, Object?> toMap() => {
    'level_id': levelId,
    'objective_id': objectiveId,
    'done_at': doneAt,
  };

  factory QuestRow.fromMap(Map<String, Object?> m) => QuestRow(
    (m['level_id']! as num).toInt(),
    m['objective_id']! as String,
    (m['done_at'] as num?)?.toInt() ?? 0,
  );
}

/// Bảng `custom_levels`: màn người chơi tự tạo (JSON của [Level]).
class CustomLevelRow {
  const CustomLevelRow(
    this.id,
    this.name,
    this.json, {
    this.createdAt = 0,
    this.updatedAt = 0,
  });
  final int id;
  final String name;
  final String json;
  final int createdAt;
  final int updatedAt;

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'json': json,
    'created_at': createdAt,
    'updated_at': updatedAt,
  };

  factory CustomLevelRow.fromMap(Map<String, Object?> m) => CustomLevelRow(
    (m['id']! as num).toInt(),
    (m['name'] as String?) ?? '',
    m['json']! as String,
    createdAt: (m['created_at'] as num?)?.toInt() ?? 0,
    updatedAt: (m['updated_at'] as num?)?.toInt() ?? 0,
  );
}

/// Bảng `play_history`: một dòng cho mỗi lượt chạy thử cầu.
class PlayRecord {
  const PlayRecord({
    required this.levelId,
    required this.passed,
    required this.cost,
    this.stars,
    this.peakStress,
    required this.playedAt,
  });
  final int levelId;
  final bool passed;
  final int cost;
  final int? stars;
  final double? peakStress;
  final int playedAt;

  Map<String, Object?> toMap() => {
    'level_id': levelId,
    'result': passed ? kResultPass : kResultFail,
    'cost': cost,
    'stars': stars,
    'peak_stress': peakStress,
    'played_at': playedAt,
  };

  factory PlayRecord.fromMap(Map<String, Object?> m) => PlayRecord(
    levelId: (m['level_id']! as num).toInt(),
    passed: m['result'] == kResultPass,
    cost: (m['cost'] as num?)?.toInt() ?? 0,
    stars: (m['stars'] as num?)?.toInt(),
    peakStress: (m['peak_stress'] as num?)?.toDouble(),
    playedAt: (m['played_at'] as num?)?.toInt() ?? 0,
  );
}

/// Toàn bộ dữ liệu, nạp một lần khi mở (SQLite -> bộ nhớ).
class StoreSnapshot {
  final Map<String, String> meta = {};
  final Map<String, String> settings = {};
  final Map<int, ProgressRow> progress = {};
  final Map<int, DesignRow> designs = {};
  final Map<int, DesignRow> bestSolutions = {};
  final Map<String, int> stats = {};
  final Map<String, AchievementRow> achievements = {};
  final Map<String, QuestRow> quests = {};
  final Map<String, int> materials = {};
  final Map<int, CustomLevelRow> customLevels = {};

  /// Các lượt chơi gần nhất, cũ -> mới (bảng đầy đủ nằm trong CSDL).
  final List<PlayRecord> history = [];
  final Map<String, bool> tutorial = {};

  /// Số lượt chơi trong CSDL (có thể lớn hơn [history].length).
  int historyTotal = 0;

  bool get hasPlayerData =>
      progress.isNotEmpty ||
      stats.isNotEmpty ||
      achievements.isNotEmpty ||
      customLevels.isNotEmpty ||
      settings.isNotEmpty ||
      tutorial.isNotEmpty ||
      materials.isNotEmpty;

  /// Chuỗi chuẩn hóa dùng để so sánh hai trạng thái (test khôi phục, log dev).
  String canonical() {
    String sorted<T>(Map<String, T> m, String Function(T) f) =>
        (m.keys.toList()..sort()).map((k) => '$k=${f(m[k] as T)}').join(';');
    final p = progress.keys.toList()..sort();
    final d = designs.keys.toList()..sort();
    final best = bestSolutions.keys.toList()..sort();
    final c = customLevels.keys.toList()..sort();
    final h = history.map((r) => jsonEncode(r.toMap())).join(',');
    return [
      'settings{${sorted<String>(settings, (v) => v)}}',
      'progress{${p.map((k) => jsonEncode(progress[k]!.toMap())).join(';')}}',
      'designs{${d.map((k) => jsonEncode(designs[k]!.toMap())).join(';')}}',
      'best{${best.map((k) => jsonEncode(bestSolutions[k]!.toMap())).join(';')}}',
      'stats{${sorted<int>(stats, (v) => '$v')}}',
      'ach{${sorted<AchievementRow>(achievements, (v) => '${v.unlockedAt}/${v.seen}')}}',
      'quests{${sorted<QuestRow>(quests, (v) => '${v.doneAt}')}}',
      'mats{${sorted<int>(materials, (v) => '$v')}}',
      'custom{${c.map((k) => jsonEncode(customLevels[k]!.toMap())).join(';')}}',
      'tutorial{${sorted<bool>(tutorial, (v) => '$v')}}',
      'history{$historyTotal:$h}',
      'sample{${meta['sample_profile'] ?? ''}}',
    ].join('|');
  }

  Map<String, Object?> toJson() => {
    'meta': meta,
    'settings': settings,
    'progress': [for (final r in progress.values) r.toMap()],
    'designs': [for (final r in designs.values) r.toMap()],
    'bestSolutions': [for (final r in bestSolutions.values) r.toMap()],
    'stats': stats,
    'achievements': [for (final r in achievements.values) r.toMap()],
    'quests': [for (final r in quests.values) r.toMap()],
    'materials': materials,
    'customLevels': [for (final r in customLevels.values) r.toMap()],
    'history': [for (final r in history) r.toMap()],
    'tutorial': tutorial,
    'historyTotal': historyTotal,
  };

  static StoreSnapshot fromJson(Map<String, dynamic> j) {
    List<Map<String, Object?>> rows(String k) => [
      for (final e in (j[k] as List? ?? const []))
        Map<String, Object?>.from(e as Map),
    ];
    final s = StoreSnapshot();
    s.meta.addAll(Map<String, String>.from(j['meta'] as Map? ?? const {}));
    s.settings.addAll(
      Map<String, String>.from(j['settings'] as Map? ?? const {}),
    );
    for (final m in rows('progress')) {
      final r = ProgressRow.fromMap(m);
      s.progress[r.levelId] = r;
    }
    for (final m in rows('designs')) {
      final r = DesignRow.fromMap(m);
      s.designs[r.levelId] = r;
    }
    for (final m in rows('bestSolutions')) {
      final r = DesignRow.fromMap(m);
      s.bestSolutions[r.levelId] = r;
    }
    if (!j.containsKey('bestSolutions')) {
      for (final r in s.designs.values) {
        if (r.matchesRecord(s.progress[r.levelId])) {
          s.bestSolutions[r.levelId] = r.copy();
        }
      }
    }
    s.stats.addAll(Map<String, int>.from(j['stats'] as Map? ?? const {}));
    for (final m in rows('achievements')) {
      final r = AchievementRow.fromMap(m);
      s.achievements[r.id] = r;
    }
    for (final m in rows('quests')) {
      final r = QuestRow.fromMap(m);
      s.quests[r.key] = r;
    }
    s.materials.addAll(
      Map<String, int>.from(j['materials'] as Map? ?? const {}),
    );
    for (final m in rows('customLevels')) {
      final r = CustomLevelRow.fromMap(m);
      s.customLevels[r.id] = r;
    }
    s.history.addAll(rows('history').map(PlayRecord.fromMap));
    s.tutorial.addAll(
      Map<String, bool>.from(j['tutorial'] as Map? ?? const {}),
    );
    s.historyTotal = (j['historyTotal'] as num?)?.toInt() ?? s.history.length;
    return s;
  }
}

/// Một mẻ ghi = một giao dịch. Khóa trùng thì giá trị sau thắng (gộp ghi).
class WriteBatch {
  /// Xóa sạch dữ liệu chơi (tiến độ, bản vẽ, nhiệm vụ, lịch sử, thống kê,
  /// thành tích, vật liệu) TRƯỚC khi áp các thay đổi còn lại. Không đụng tới
  /// tùy chọn, `meta`, màn tự tạo và trạng thái hướng dẫn.
  bool wipe = false;

  /// Giá trị null nghĩa là xóa khóa.
  final Map<String, String?> meta = {};
  final Map<String, String?> settings = {};
  final Map<int, ProgressRow> progress = {};
  final Map<int, DesignRow> designs = {};
  final Map<int, DesignRow> bestSolutions = {};
  final Map<String, int> stats = {};
  final Map<String, AchievementRow> achievements = {};
  final Map<String, QuestRow> quests = {};
  final Map<String, int> materials = {};
  final Map<int, CustomLevelRow> customLevels = {};
  final List<PlayRecord> history = [];

  /// Giá trị null nghĩa là xóa dòng.
  final Map<String, bool?> tutorial = {};

  bool get isEmpty =>
      !wipe &&
      meta.isEmpty &&
      settings.isEmpty &&
      progress.isEmpty &&
      designs.isEmpty &&
      bestSolutions.isEmpty &&
      stats.isEmpty &&
      achievements.isEmpty &&
      quests.isEmpty &&
      materials.isEmpty &&
      customLevels.isEmpty &&
      history.isEmpty &&
      tutorial.isEmpty;

  /// Gộp [later] (ghi sau) lên mẻ này.
  void absorb(WriteBatch later) {
    if (later.wipe) {
      wipe = true;
      progress.clear();
      designs.clear();
      bestSolutions.clear();
      stats.clear();
      achievements.clear();
      quests.clear();
      materials.clear();
      history.clear();
    }
    meta.addAll(later.meta);
    settings.addAll(later.settings);
    progress.addAll(later.progress);
    designs.addAll(later.designs);
    bestSolutions.addAll(later.bestSolutions);
    stats.addAll(later.stats);
    achievements.addAll(later.achievements);
    quests.addAll(later.quests);
    materials.addAll(later.materials);
    customLevels.addAll(later.customLevels);
    history.addAll(later.history);
    tutorial.addAll(later.tutorial);
  }
}

/// Nơi dữ liệu thật sự nằm. SQLite cho app; bộ nhớ cho test; bản dự phòng
/// (JSON trong shared_preferences) cho web.
abstract class StoreBackend {
  /// Tên ngắn để ghi log ("sqlite", "memory", "prefs").
  String get name;

  /// Thời gian gộp ghi đề nghị cho các thay đổi không gấp (âm lượng, bộ đếm).
  /// `Duration.zero` = ghi ngay ở microtask kế tiếp (không dùng Timer).
  Duration get debounce => const Duration(milliseconds: 300);

  /// Nạp toàn bộ dữ liệu bằng MỘT lượt truy vấn.
  Future<StoreSnapshot> load();

  /// Áp một mẻ ghi trong một giao dịch: hoặc tất cả, hoặc không gì cả.
  Future<void> apply(WriteBatch batch);

  Future<void> close();
}

/// Áp một [WriteBatch] lên bản chụp trong bộ nhớ theo ĐÚNG ngữ nghĩa mà SQLite
/// thực hiện (xóa sạch, khóa ngoại, thay thế theo khóa). Store dùng nó để giữ
/// bản trong RAM luôn khớp với thứ sẽ được ghi, [MemoryStoreBackend] dùng nó
/// làm "CSDL". Nếu [historyLimit] khác null, danh sách lịch sử chỉ giữ chừng đó
/// lượt mới nhất (`historyTotal` vẫn đếm đủ).
void applyBatch(StoreSnapshot d, WriteBatch b, {int? historyLimit}) {
  if (b.wipe) {
    d.progress.clear();
    d.designs.clear();
    d.bestSolutions.clear();
    d.stats.clear();
    d.achievements.clear();
    d.quests.clear();
    d.materials.clear();
    d.history.clear();
    d.historyTotal = 0;
  }
  void putNullable(Map<String, String> to, Map<String, String?> from) {
    from.forEach((k, v) {
      if (v == null) {
        to.remove(k);
      } else {
        to[k] = v;
      }
    });
  }

  putNullable(d.meta, b.meta);
  putNullable(d.settings, b.settings);
  b.progress.forEach((k, v) => d.progress[k] = v.copy());
  // Khóa ngoại: bản vẽ/nhiệm vụ/lịch sử luôn có dòng tiến độ của màn.
  void ensure(int id) => d.progress.putIfAbsent(id, () => ProgressRow(id));
  b.designs.forEach((k, v) {
    ensure(k);
    d.designs[k] = v.copy();
  });
  b.bestSolutions.forEach((k, v) {
    ensure(k);
    d.bestSolutions[k] = v.copy();
  });
  d.stats.addAll(b.stats);
  b.achievements.forEach((k, v) => d.achievements[k] = v.copy());
  b.quests.forEach((k, v) {
    ensure(v.levelId);
    d.quests[k] = v;
  });
  d.materials.addAll(b.materials);
  d.customLevels.addAll(b.customLevels);
  for (final h in b.history) {
    ensure(h.levelId);
    d.history.add(h);
    if (d.historyTotal < kHistoryRetention) d.historyTotal++;
  }
  final keep = historyLimit ?? kHistoryRetention;
  if (d.history.length > keep) {
    d.history.removeRange(0, d.history.length - keep);
  }
  b.tutorial.forEach((k, v) {
    if (v == null) {
      d.tutorial.remove(k);
    } else {
      d.tutorial[k] = v;
    }
  });
}
