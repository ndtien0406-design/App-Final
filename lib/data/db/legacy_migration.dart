// Chuyển dữ liệu cũ (shared_preferences, các khóa của bản trước) sang các bảng
// SQLite. Chỉ ĐỌC và dựng [WriteBatch]; Store ghi mẻ này trong MỘT giao dịch
// cùng cờ `legacy_prefs_migrated`. Giữ các khóa cũ làm bản sao lưu.
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'codec.dart';
import 'store_models.dart';

/// Tên bộ đếm trong bảng `stats` <- khóa cũ.
const Map<String, String> kLegacyStatKeys = {
  'stat_bridges': 'bridges_built',
  'stat_beams': 'beams_placed',
  'stat_spent': 'money_spent',
  'stat_play': 'play_seconds',
  'stat_runs': 'runs',
  'stat_fails': 'failures',
  'stat_custom': 'custom_levels_made',
};

const List<String> _boolSettings = [
  'muted',
  'unlock_all',
  'music',
  'vibration',
];
const List<String> _doubleSettings = ['music_volume', 'sfx_volume'];
const List<String> _stringSettings = [
  'build_mode',
  'scene_quality',
  'day_time',
];
const List<String> _intSettings = ['last_level', 'rank_seen'];
const List<String> _tipKeys = [
  'tip_multi_select',
  'tip_symmetry',
  'tip_auto_brace',
  'tip_analysis',
  'tip_snap',
];

/// Kết quả đọc: mẻ ghi + các khóa cũ đã được dùng.
class LegacyImport {
  LegacyImport(this.batch, this.consumedKeys);
  final WriteBatch batch;
  final List<String> consumedKeys;
  bool get isEmpty => consumedKeys.isEmpty;
}

/// Đọc mọi khóa cũ còn lại. [now] là mốc thời gian gán cho dữ liệu không có
/// dấu thời gian riêng.
LegacyImport readLegacyPrefs(SharedPreferences prefs, int now) {
  final batch = WriteBatch();
  final used = <String>[];
  List<String>? stringList(String key) {
    final value = prefs.get(key);
    return value is List ? value.whereType<String>().toList() : null;
  }

  final keys = prefs.getKeys();

  int? intOf(String key) {
    final v = prefs.get(key);
    if (v is int) return v;
    if (v is double && v.isFinite) return v.round();
    return null;
  }

  ProgressRow rowFor(int id) =>
      batch.progress.putIfAbsent(id, () => ProgressRow(id, updatedAt: now));

  // ---- Tùy chọn ----
  for (final k in _boolSettings) {
    final v = prefs.get(k);
    if (v is bool) {
      batch.settings[k] = v ? '1' : '0';
      used.add(k);
    }
  }
  for (final k in _doubleSettings) {
    final v = prefs.get(k);
    if (v is num && v.isFinite) {
      batch.settings[k] = v.toDouble().toString();
      used.add(k);
    }
  }
  for (final k in _stringSettings) {
    final v = prefs.get(k);
    if (v is String) {
      batch.settings[k] = v;
      used.add(k);
    }
  }
  for (final k in _intSettings) {
    final v = intOf(k);
    if (v != null) {
      batch.settings[k] = '$v';
      used.add(k);
    }
  }
  final rail = prefs.get('tutorial_rail_collapsed');
  if (rail is bool) {
    batch.settings['tutorial_rail_collapsed'] = rail ? '1' : '0';
    used.add('tutorial_rail_collapsed');
  }

  // ---- Thống kê ----
  kLegacyStatKeys.forEach((old, counter) {
    final v = intOf(old);
    if (v != null) {
      batch.stats[counter] = v < 0 ? 0 : v;
      used.add(old);
    }
  });

  // ---- Tiến độ từng màn, bản vẽ, nhiệm vụ ----
  final p2 = RegExp(r'^p2_(\d+)$');
  final prog = RegExp(r'^progress_(\d+)$');
  final runs = RegExp(r'^runs_(\d+)$');
  final fails = RegExp(r'^fails_(\d+)$');
  final low = RegExp(r'^low_stress_(\d+)$');
  final split = RegExp(r'^split_(\d+)$');
  final quest = RegExp(r'^quests_(\d+)$');

  final progressIds = <int>{
    for (final key in keys)
      if (p2.firstMatch(key) ?? prog.firstMatch(key) case final match?)
        if (int.tryParse(match.group(1)!) case final id?) id,
  };
  for (final id in progressIds) {
    final prefixes = id >= 1 && id <= 6
        ? ['p2_', 'progress_']
        : ['progress_', 'p2_'];
    for (final prefix in prefixes) {
      final key = '$prefix$id';
      if (_importProgress(prefs, key, id, batch, now)) {
        used.add(key);
        break;
      }
    }
  }
  for (final key in keys) {
    RegExpMatch? m;
    if ((m = runs.firstMatch(key)) != null) {
      final v = intOf(key);
      if (v != null) {
        rowFor(int.parse(m!.group(1)!)).attempts = v < 0 ? 0 : v;
        used.add(key);
      }
    } else if ((m = fails.firstMatch(key)) != null) {
      final v = intOf(key);
      if (v != null) {
        rowFor(int.parse(m!.group(1)!)).failures = v < 0 ? 0 : v;
        used.add(key);
      }
    } else if ((m = low.firstMatch(key)) != null) {
      final v = prefs.get(key);
      if (v is num && v.isFinite && v >= 0) {
        rowFor(int.parse(m!.group(1)!)).bestStress = v.toDouble();
        used.add(key);
      }
    } else if ((m = quest.firstMatch(key)) != null) {
      final id = int.parse(m!.group(1)!);
      final list = stringList(key);
      if (list != null) {
        rowFor(id);
        for (final q in list) {
          batch.quests['$id|$q'] = QuestRow(id, q, now);
        }
        used.add(key);
      }
    }
  }
  // Điểm tách khớp: sau khi mọi dòng bản vẽ đã dựng xong.
  for (final key in keys) {
    final m = split.firstMatch(key);
    if (m == null) continue;
    final text = prefs.get(key);
    if (text is! String) continue;
    final id = int.parse(m.group(1)!);
    rowFor(id);
    final existing = batch.designs[id];
    if (existing != null) {
      existing.splitJson = text;
    } else {
      batch.designs[id] = DesignRow(
        id,
        beamsJson: '[]',
        splitJson: text,
        updatedAt: now,
      );
    }
    used.add(key);
  }

  // ---- Vật liệu, huy hiệu ----
  final mats = stringList('mats_used');
  if (mats != null) {
    for (final m in mats) {
      batch.materials[m] = now;
    }
    used.add('mats_used');
  }
  final unlocked = prefs.get('ach_unlocked');
  final unseen = (stringList('ach_unseen') ?? const <String>[]).toSet();
  if (unlocked is String) {
    try {
      final o = jsonDecode(unlocked) as Map<String, dynamic>;
      o.forEach((id, ms) {
        if (ms is num) {
          batch.achievements[id] = AchievementRow(
            id,
            ms.toInt(),
            seen: !unseen.contains(id),
          );
        }
      });
    } catch (_) {
      // JSON hỏng: bỏ qua, huy hiệu sẽ được suy lại từ tiến độ.
    }
    used.add('ach_unlocked');
  }
  if (prefs.containsKey('ach_unseen')) used.add('ach_unseen');

  // ---- Màn tự tạo ----
  final custom = prefs.get('custom_levels');
  if (custom is String && custom.isNotEmpty) {
    try {
      final arr = jsonDecode(custom) as List;
      for (var i = 0; i < arr.length; i++) {
        final o = arr[i] as Map<String, dynamic>;
        final id = (o['id'] as num).toInt();
        // Giữ thứ tự cũ: dòng đầu có created_at nhỏ nhất.
        final at = now - (arr.length - i);
        batch.customLevels[id] = CustomLevelRow(
          id,
          (o['name'] as String?) ?? 'Màn $id',
          jsonEncode(o),
          createdAt: at,
          updatedAt: at,
        );
      }
      used.add('custom_levels');
    } catch (_) {
      // JSON hỏng: để nguyên khóa cũ làm bản sao lưu.
    }
  }

  // ---- Hướng dẫn ----
  final done = stringList('tutorial_done_levels');
  if (done != null) {
    for (final id in done) {
      if (int.tryParse(id) != null) batch.tutorial['level_$id'] = true;
    }
    used.add('tutorial_done_levels');
  }
  for (final tip in _tipKeys) {
    final v = prefs.get(tip);
    if (v is bool) {
      if (v) batch.tutorial[tip] = true;
      used.add(tip);
    }
  }

  for (final design in batch.designs.values) {
    if (design.matchesRecord(batch.progress[design.levelId])) {
      batch.bestSolutions[design.levelId] = design.copy();
    }
  }
  return LegacyImport(batch, used);
}

bool _importProgress(
  SharedPreferences prefs,
  String key,
  int id,
  WriteBatch batch,
  int now,
) {
  final text = prefs.get(key);
  if (text is! String || text.isEmpty) return false;
  try {
    final o = jsonDecode(text) as Map<String, dynamic>;
    final done = (o['done'] as bool?) ?? false;
    final stars = ((o['stars'] as num?)?.toInt() ?? 0).clamp(0, 3);
    final cost = (o['low'] as num?)?.toInt();
    final beams = (o['beams'] as List?) ?? const [];
    for (final b in beams) {
      beamFromJson(b as Map<String, dynamic>);
    }
    final row = batch.progress.putIfAbsent(
      id,
      () => ProgressRow(id, updatedAt: now),
    );
    row
      ..completed = done
      ..stars = stars
      ..bestCost = cost != null && cost >= 0 ? cost : null
      ..updatedAt = now;
    if (beams.isNotEmpty) {
      batch.designs[id] = DesignRow(
        id,
        kind: done ? kDesignSolution : kDesignDraft,
        beamsJson: jsonEncode(beams),
        beamCount: beams.length,
        updatedAt: now,
      );
    }
    return true;
  } catch (_) {
    return false;
  }
}
