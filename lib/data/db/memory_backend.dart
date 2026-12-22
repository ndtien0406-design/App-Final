// Backend bộ nhớ: dùng cho test đơn vị (không cần SQLite) và là NGỮ NGHĨA
// THAM CHIẾU của [WriteBatch] — bản SQLite phải cho cùng kết quả (test hợp
// đồng chạy cả hai). [PrefsSnapshotBackend] thêm bước lưu cả bản chụp thành
// một chuỗi JSON trong shared_preferences, chỉ dùng làm phương án dự phòng
// trên web.
import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'store_models.dart';

class MemoryStoreBackend implements StoreBackend {
  MemoryStoreBackend({this.historyLimit = 200});

  /// Số lượt chơi giữ lại khi nạp (như SQLite: `LIMIT`).
  final int historyLimit;

  StoreSnapshot _data = StoreSnapshot();
  bool closed = false;

  /// Số mẻ ghi đã áp (test dùng để kiểm gộp ghi).
  int applyCount = 0;

  /// Đặt để mô phỏng ghi thất bại (test xử lý lỗi).
  Object? failNextApply;

  @override
  String get name => 'memory';

  @override
  Duration get debounce => Duration.zero;

  @override
  Future<StoreSnapshot> load() async {
    final s = StoreSnapshot();
    final b = WriteBatch()
      ..meta.addAll(_data.meta)
      ..settings.addAll(_data.settings)
      ..progress.addAll(_data.progress)
      ..designs.addAll(_data.designs)
      ..bestSolutions.addAll(_data.bestSolutions)
      ..stats.addAll(_data.stats)
      ..achievements.addAll(_data.achievements)
      ..quests.addAll(_data.quests)
      ..materials.addAll(_data.materials)
      ..customLevels.addAll(_data.customLevels)
      ..history.addAll(_data.history)
      ..tutorial.addAll(_data.tutorial);
    applyBatch(s, b, historyLimit: historyLimit);
    return s;
  }

  @override
  Future<void> apply(WriteBatch b) async {
    final err = failNextApply;
    if (err != null) {
      failNextApply = null;
      throw err;
    }
    if (closed) throw StateError('backend đã đóng');
    applyCount++;
    applyBatch(_data, b);
  }

  @override
  Future<void> close() async => closed = true;
}

/// Bộ nhớ + lưu cả bản chụp vào shared_preferences (dự phòng, chỉ cho web).
class PrefsSnapshotBackend extends MemoryStoreBackend {
  PrefsSnapshotBackend(this._prefs);

  static const String key = 'xc_db_snapshot_v1';
  final SharedPreferences _prefs;
  bool _loaded = false;

  @override
  String get name => 'prefs';

  @override
  Duration get debounce => const Duration(milliseconds: 300);

  @override
  Future<StoreSnapshot> load() async {
    if (!_loaded) {
      final text = _prefs.getString(key);
      if (text != null && text.isNotEmpty) {
        _data = StoreSnapshot.fromJson(
          jsonDecode(text) as Map<String, dynamic>,
        );
      }
      _loaded = true;
    }
    return super.load();
  }

  @override
  Future<void> apply(WriteBatch b) async {
    if (closed) throw StateError('backend đã đóng');
    final next = StoreSnapshot.fromJson(_data.toJson());
    applyBatch(next, b);
    if (!await _prefs.setString(key, jsonEncode(next.toJson()))) {
      throw StateError('Chưa ghi được bản chụp web.');
    }
    _data = next;
    applyCount++;
  }
}
