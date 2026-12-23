// Backend bộ nhớ cho kiểm thử. SQLite phải cho cùng kết quả khi áp WriteBatch.
import 'store_models.dart';

class MemoryStoreBackend implements StoreBackend {
  MemoryStoreBackend({this.historyLimit = 200});

  /// Số lượt chơi giữ lại khi nạp (như SQLite: `LIMIT`).
  final int historyLimit;

  final StoreSnapshot _data = StoreSnapshot();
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
