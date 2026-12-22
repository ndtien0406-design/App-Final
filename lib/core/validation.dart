// Luật kiểm tra dữ liệu người dùng nhập (đề: "validate user input").
//
// Mọi nơi nhận chữ hay số từ người chơi đều đi qua đây: ô nhập hiện lỗi ngay
// (UI), và lớp lưu trữ kiểm lại lần nữa (Store) vì không được tin UI.
// Thông báo viết giọng Viễn Tây, ngắn, nói rõ cậu thợ cần sửa gì.
import 'models.dart';

/// Một lỗi nhập gắn với một ô.
class InputIssue {
  const InputIssue(this.field, this.message);

  /// Tên ô: 'name', 'description', 'budget', 'grid', 'endpoints', 'anchors',
  /// 'vehicle', 'count', 'profile'.
  final String field;
  final String message;

  @override
  String toString() => '$field: $message';
}

/// Ném ra khi lớp lưu trữ từ chối dữ liệu không hợp lệ.
class InputRejected implements Exception {
  const InputRejected(this.issues);
  final List<InputIssue> issues;

  String get message => issues.map((i) => i.message).join(' ');

  @override
  String toString() => 'InputRejected(${issues.join('; ')})';
}

class InputRules {
  const InputRules._();

  // ---- Giới hạn (một nguồn sự thật, UI và Store cùng dùng) ----
  static const int nameMin = 3;
  static const int nameMax = 40;
  static const int descriptionMax = 160;
  static const int profileNameMin = 2;
  static const int profileNameMax = 24;
  static const int budgetMin = 300;
  static const int budgetMax = 4500;
  static const int budgetStep = 50;
  static const int gridWidthMin = 5;
  static const int gridWidthMax = 12;
  static const int gridHeightMin = 5;
  static const int gridHeightMax = 7;
  static const int minSpan = 2;
  static const int maxGroundAnchors = 24;
  static const int maxCustomLevels = 12;
  static const double vehicleWeightMin = 0.3;
  static const double vehicleWeightMax = 3.0;

  /// Khóa trong bảng `settings` lưu tên hồ sơ.
  static const String profileNameKey = 'profile_name';

  // Chữ cái (kể cả tiếng Việt có dấu), dấu kết hợp, chữ số, khoảng trắng và vài
  // dấu câu thường gặp. Mọi thứ khác (emoji, ký tự điều khiển, ký tự vô hình,
  // HTML/SQL bậy bạ) bị chặn.
  static final RegExp _allowed = RegExp(
    r"^[\p{L}\p{M}\p{N} .,:;!?'’()\-–_/&+]+$",
    unicode: true,
  );
  static final RegExp _hasLetterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final RegExp _spaces = RegExp(r'\s+', unicode: true);

  /// Cắt đầu đuôi, gộp khoảng trắng thừa (kể cả xuống dòng) thành một dấu cách.
  static String normalize(String raw) => raw.replaceAll(_spaces, ' ').trim();

  /// Độ dài tính theo ký tự người đọc thấy (rune), không tính đơn vị UTF-16.
  static int length(String text) => text.runes.length;

  static bool _hasForbidden(String text) {
    for (final r in text.runes) {
      if (r < 0x20 || (r >= 0x7f && r <= 0x9f)) return true;
    }
    return !_allowed.hasMatch(text);
  }

  static String _key(String text) => normalize(text).toLowerCase();

  // ---- Tên màn ----

  /// Lỗi của tên màn tự tạo, hoặc null nếu hợp lệ. [taken] là các tên đã có
  /// (màn tự tạo khác và màn có sẵn); so sánh không phân biệt hoa thường.
  static String? levelName(String raw, {Iterable<String> taken = const []}) {
    final text = normalize(raw);
    if (text.isEmpty) return 'Tên màn còn trống trơn, đặt cái tên đi cậu thợ.';
    if (length(text) < nameMin) {
      return 'Tên màn ngắn quá, ít nhất $nameMin ký tự nghen.';
    }
    if (length(text) > nameMax) {
      return 'Tên màn dài quá ${length(text) - nameMax} ký tự, tối đa $nameMax thôi nghen.';
    }
    if (_hasForbidden(text)) {
      return 'Tên màn chỉ dùng chữ, số và dấu câu thường, bỏ ký tự lạ đi nghen.';
    }
    if (!_hasLetterOrDigit.hasMatch(text)) {
      return 'Tên màn phải có chữ hoặc số, cậu thợ.';
    }
    final key = _key(text);
    if (taken.any((t) => _key(t) == key)) {
      return 'Đã có màn tên "$text" rồi, đặt tên khác nghen.';
    }
    return null;
  }

  // ---- Mô tả màn (có thể để trống) ----

  static String? levelDescription(String raw) {
    final text = normalize(raw);
    if (text.isEmpty) return null;
    if (length(text) > descriptionMax) {
      return 'Mô tả dài quá ${length(text) - descriptionMax} ký tự, tối đa $descriptionMax thôi nghen.';
    }
    if (_hasForbidden(text)) {
      return 'Mô tả chỉ dùng chữ, số và dấu câu thường, bỏ ký tự lạ đi nghen.';
    }
    return null;
  }

  // ---- Tên cậu thợ (hồ sơ) ----

  static String? profileName(String raw) {
    final text = normalize(raw);
    if (text.isEmpty) return 'Tên cậu thợ còn trống, điền vô đi nghen.';
    if (length(text) < profileNameMin) {
      return 'Tên ngắn quá, ít nhất $profileNameMin ký tự nghen.';
    }
    if (length(text) > profileNameMax) {
      return 'Tên dài quá ${length(text) - profileNameMax} ký tự, tối đa $profileNameMax thôi nghen.';
    }
    if (_hasForbidden(text) || !_hasLetterOrDigit.hasMatch(text)) {
      return 'Tên chỉ dùng chữ, số và dấu câu thường, bỏ ký tự lạ đi nghen.';
    }
    return null;
  }

  // ---- Số liệu ----

  static String? budget(int value) {
    if (value < budgetMin) {
      return 'Ngân sách thấp quá, ít nhất \$$budgetMin nghen.';
    }
    if (value > budgetMax) {
      return 'Ngân sách cao quá, tối đa \$$budgetMax thôi nghen.';
    }
    return null;
  }

  static String? grid(int width, int height) {
    if (width < gridWidthMin || width > gridWidthMax) {
      return 'Chiều rộng từ $gridWidthMin tới $gridWidthMax cột thôi nghen.';
    }
    if (height < gridHeightMin || height > gridHeightMax) {
      return 'Chiều cao từ $gridHeightMin tới $gridHeightMax tầng thôi nghen.';
    }
    return null;
  }

  /// Điểm A (xuất phát) và B (tới đích): bắt buộc, nằm trong lưới, B bên phải A
  /// và cách nhau ít nhất [minSpan] ô.
  static String? endpoints(
    Anchor? a,
    Anchor? b, {
    required int width,
    required int height,
  }) {
    if (a == null && b == null) {
      return 'Chưa đặt điểm A và điểm B, chấm hai điểm trên bản vẽ đi cậu thợ.';
    }
    if (a == null) return 'Thiếu điểm A (xuất phát), chấm thêm nghen.';
    if (b == null) return 'Thiếu điểm B (tới đích), chấm thêm nghen.';
    bool inside(Anchor p) =>
        p.x >= 0 && p.y >= 0 && p.x <= width - 1 && p.y <= height - 1;
    if (!inside(a) || !inside(b)) {
      return 'Điểm A hoặc B nằm ngoài bản vẽ rồi, cậu thợ.';
    }
    if (a.x >= b.x) return 'Điểm B phải nằm bên phải điểm A nghen.';
    if (b.x - a.x < minSpan) {
      return 'A với B gần quá, cách nhau ít nhất $minSpan cột mới có chỗ bắc cầu.';
    }
    return null;
  }

  static String? groundAnchors(Iterable<Anchor> anchors) {
    final n = anchors.where((a) => a.isGround).length;
    if (n > maxGroundAnchors) {
      return 'Neo nhiều quá ($n), tối đa $maxGroundAnchors neo đất thôi nghen.';
    }
    return null;
  }

  static String? vehicle(VehicleSpec? spec) {
    if (spec == null) return 'Chưa chọn xe thử tải, cậu thợ.';
    if (spec.weight < vehicleWeightMin || spec.weight > vehicleWeightMax) {
      return 'Xe nặng nhẹ bất thường, tải từ $vehicleWeightMin tới $vehicleWeightMax thôi nghen.';
    }
    return null;
  }

  /// Còn chỗ cho một màn tự tạo mới không ([existing] là số màn đang có).
  static String? customLevelCount(int existing, {required bool isNew}) {
    if (isNew && existing >= maxCustomLevels) {
      return 'Sổ màn tự tạo đầy rồi ($maxCustomLevels màn), xóa bớt màn cũ mới thêm được nghen.';
    }
    return null;
  }

  /// Kiểm toàn bộ một màn tự tạo. [others] là các màn tự tạo ĐANG CÓ (kể cả
  /// bản cũ của chính màn này, được bỏ qua theo id); [reserved] là tên màn có
  /// sẵn của trò chơi.
  static List<InputIssue> customLevel(
    Level level, {
    Iterable<Level> others = const [],
    Iterable<String> reserved = const [],
  }) {
    final out = <InputIssue>[];
    void add(String field, String? message) {
      if (message != null) out.add(InputIssue(field, message));
    }

    final existing = others.where((o) => o.isCustom).toList();
    final isNew = !existing.any((o) => o.id == level.id);
    add('count', customLevelCount(existing.length, isNew: isNew));
    add(
      'name',
      levelName(
        level.name,
        taken: [
          for (final o in existing)
            if (o.id != level.id) o.name,
          ...reserved,
        ],
      ),
    );
    add('description', levelDescription(level.description));
    add('budget', budget(level.budget));
    add('grid', grid(level.gridWidth, level.gridHeight));
    Anchor? find(String id) {
      for (final a in level.anchors) {
        if (a.id == id) return a;
      }
      return null;
    }

    final start = find(level.startAnchorId);
    final end = find(level.endAnchorId);
    add(
      'endpoints',
      endpoints(
        start != null && start.isStart ? start : null,
        end != null && end.isEnd ? end : null,
        width: level.gridWidth,
        height: level.gridHeight,
      ),
    );
    add('anchors', groundAnchors(level.anchors));
    add('vehicle', vehicle(level.convoy.isEmpty ? null : level.convoy.first));
    return out;
  }
}
