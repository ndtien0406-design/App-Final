// Luật kiểm tra dữ liệu người dùng nhập (đề: "validate user input").
//
// Mọi nơi nhận chữ hay số từ người chơi đều đi qua đây: ô nhập hiện lỗi ngay
// (UI), và lớp lưu trữ kiểm lại lần nữa (Store) vì không được tin UI.
// Thông báo viết giọng Viễn Tây, ngắn, nói rõ cậu thợ cần sửa gì.

/// Một lỗi nhập gắn với một ô.
class InputIssue {
  const InputIssue(this.field, this.message);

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
  static const int profileNameMin = 2;
  static const int profileNameMax = 24;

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


}
