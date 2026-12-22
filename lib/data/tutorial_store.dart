// Trạng thái hướng dẫn chơi: màn nào đã xem xong, thẻ gợi ý công cụ nào đã hiện,
// bảng công cụ đang thu gọn hay mở. Lưu ở bảng `tutorial` (step_id, seen) và
// khóa `tutorial_rail_collapsed` của bảng `settings` qua [Store], cùng một
// CSDL SQLite với phần tiến trình (docs/sqlite-database.md).
import 'package:flutter/foundation.dart';

import 'store.dart';

/// Thẻ gợi ý công cụ nhỏ, hiện một lần ở lần đầu người chơi dùng công cụ.
enum ToolTipId {
  multiSelect('tip_multi_select'),
  symmetry('tip_symmetry'),
  autoBrace('tip_auto_brace'),
  analysis('tip_analysis'),
  snap('tip_snap');

  const ToolTipId(this.key);

  /// `step_id` trong bảng `tutorial`.
  final String key;
}

class TutorialStore extends ChangeNotifier {
  /// Dùng [store] (mặc định: Store vừa mở gần nhất). Chưa có Store thì [ready]
  /// = false và mọi truy vấn trả về "đã xem" để không nháy hướng dẫn rồi tắt.
  TutorialStore({Store? store}) : _store = store ?? Store.current;

  static const String _railKey = 'tutorial_rail_collapsed';

  final Store? _store;
  bool _disposed = false;

  bool get ready => _store != null;

  static String _levelStep(int levelId) => 'level_$levelId';

  /// Đã xem hết (hoặc bỏ qua) hướng dẫn của màn [levelId]? Khi chưa có kho
  /// trả true để không hiện nhầm.
  bool levelDone(int levelId) =>
      _store == null || _store.tutorialSeen(_levelStep(levelId));

  void setLevelDone(int levelId, bool done) {
    final store = _store;
    if (store == null || store.tutorialSeen(_levelStep(levelId)) == done) {
      return;
    }
    store.setTutorialSeen(_levelStep(levelId), done);
    notifyListeners();
  }

  bool tipSeen(ToolTipId tip) => _store == null || _store.tutorialSeen(tip.key);

  void markTipSeen(ToolTipId tip) {
    final store = _store;
    if (store == null || store.tutorialSeen(tip.key)) return;
    store.setTutorialSeen(tip.key, true);
    notifyListeners();
  }

  /// Lựa chọn thu gọn/mở bảng công cụ bên trái của người chơi; null = chưa
  /// chọn (bảng tự thu gọn khi che vùng xây).
  bool? get railCollapsed {
    final v = _store?.setting(_railKey);
    if (v == null) return null;
    return v == '1' || v == 'true';
  }

  set railCollapsed(bool? v) {
    final store = _store;
    if (store == null || railCollapsed == v) return;
    store.putSetting(_railKey, v == null ? null : (v ? '1' : '0'));
    notifyListeners();
  }

  /// Xoá mọi trạng thái đã xem (nút "Xem lại hướng dẫn" của toàn bộ trò chơi).
  void resetAll() {
    _store?.resetTutorial();
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
