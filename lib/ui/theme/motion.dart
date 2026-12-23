// Thời lượng chuyển cảnh dùng chung cho toàn app (một nơi để chỉnh nhịp).
//
// Người chơi báo: chuyển màn quá nhanh, không kịp thấy hiệu ứng. Mọi hiệu ứng
// chuyển màn/chuyển cảnh phải lấy thời lượng từ đây (không để số rời rạc trong
// widget), để nhịp đồng nhất và có thể nhân hệ số chung.
import 'package:flutter/widgets.dart';

class Motion {
  const Motion._();

  /// Hệ số tốc độ toàn cục: 1.0 = bình thường, >1 = chậm hơn (nhân thời lượng),
  /// <1 = nhanh hơn. Test có thể đặt 0.01 để chạy nhanh; cài đặt người chơi
  /// (nếu có) ghi vào đây.
  static final ValueNotifier<double> slowdown = ValueNotifier<double>(1.0);

  static Duration scaled(Duration d) =>
      Duration(microseconds: (d.inMicroseconds * slowdown.value).round());

  // ---- Chuyển giữa các màn lớn (menu <-> bản đồ, rèm nhung saloon) ----
  /// Rèm kéo xuống che màn cũ.
  static const Duration curtainIn = Duration(milliseconds: 650);

  /// Rèm kéo lên lộ màn mới.
  static const Duration curtainOut = Duration(milliseconds: 650);

  /// Rèm khép kín một nhịp ngắn giữa hai màn (lúc đó mới thay màn bên dưới).
  static const Duration curtainHold = Duration(milliseconds: 120);

  // ---- Các thành phần xuất hiện lần lượt khi vào menu / bản đồ ----
  /// Một thành phần (biển, nút) hiện hẳn trong chừng này.
  static const Duration appearItem = Duration(milliseconds: 520);

  /// Mỗi thành phần đến sau thành phần trước chừng này.
  static const Duration stagger = Duration(milliseconds: 80);

  /// Tiến độ 0..1 của thành phần thứ [index] (trong [count] thành phần) khi cả
  /// cụm đã chạy được [fraction] (0..1) tổng thời gian. Độc lập hệ số
  /// [slowdown] vì chỉ là tỉ lệ; thời lượng cả cụm là [staggerSpan].
  static double itemProgress(double fraction, int index, int count) {
    final total = _staggerMs(count);
    final t =
        (fraction * total - index * stagger.inMilliseconds) /
        appearItem.inMilliseconds;
    return t.clamp(0.0, 1.0);
  }

  static int _staggerMs(int count) =>
      appearItem.inMilliseconds + (count - 1) * stagger.inMilliseconds;

  /// Thời lượng cả cụm [count] thành phần hiện lần lượt (đã nhân [slowdown]).
  static Duration staggerSpan(int count) =>
      scaled(Duration(milliseconds: _staggerMs(count)));

  // ---- Vào màn chơi (cửa saloon + tấm truy nã) ----
  /// Hai cánh cửa khép lại.
  static const Duration doorsClose = Duration(milliseconds: 800);

  /// Giữ cửa đóng để người chơi đọc tấm "TRUY NÃ · NHIỆM VỤ" (tối thiểu).
  static const Duration posterHold = Duration(milliseconds: 1500);

  /// Hai cánh cửa mở ra lộ màn chơi.
  static const Duration doorsOpen = Duration(milliseconds: 900);

  static const Duration doorsRevisit = Duration(milliseconds: 320);

  // ---- Bảng/hộp thoại/thẻ trượt vào (cài đặt, tạm dừng, kết quả, giới thiệu) ----
  static const Duration panel = Duration(milliseconds: 480);
  static const Duration panelOut = Duration(milliseconds: 340);

  // ---- Màn khởi động ----
  /// Thời gian tối thiểu hiện màn khởi động (không chớp tắt).
  static const Duration splashMin = Duration(milliseconds: 1800);
  static const Duration splashFade = Duration(milliseconds: 600);

  // ---- Camera trong cảnh ----
  /// Camera xây cầu <-> chạy thử/theo xe.
  static const Duration cameraToRun = Duration(milliseconds: 1100);

  /// Phân cảnh mở đầu khi vào màn (lia qua cầu rồi về vị trí xây).
  static const Duration cameraIntro = Duration(milliseconds: 1800);

  /// Đổi góc nhìn (preset 2D/3D, về vị trí ban đầu).
  static const Duration cameraPreset = Duration(milliseconds: 550);

  /// Camera đẩy chậm vào khi xe tới đích / cầu sập, trước khi hiện bảng kết quả.
  static const Duration cameraFinish = Duration(milliseconds: 1200);

  // ---- Kết quả màn ----
  /// Dấu "ĐẠT/HỎNG" đóng xuống và các ngôi sao hiện lần lượt.
  static const Duration resultStamp = Duration(milliseconds: 700);
  static const Duration starReveal = Duration(milliseconds: 420);
}

/// Nhịp chuyển cảnh người chơi chọn trong Cài đặt: nhân với mọi thời lượng ở
/// [Motion] qua [Motion.slowdown]. Lưu bằng khóa `motion_speed` (xem Store).
enum MotionPace {
  slow('Chậm', 1.3),
  normal('Vừa', 1.0),
  fast('Nhanh', 0.6);

  const MotionPace(this.label, this.factor);
  final String label;
  final double factor;

  /// Mặc định khi chưa chọn hoặc dữ liệu lạ.
  static MotionPace parse(String? name) {
    for (final p in values) {
      if (p.name == name) return p;
    }
    return MotionPace.normal;
  }

  /// Nhịp gần nhất với hệ số [Motion.slowdown] hiện tại (test có thể đặt 0.01:
  /// khi đó coi như Nhanh).
  static MotionPace nearest(double factor) {
    var best = MotionPace.normal;
    var bestD = double.infinity;
    for (final p in values) {
      final d = (p.factor - factor).abs();
      if (d < bestD) {
        bestD = d;
        best = p;
      }
    }
    return best;
  }

  /// Ghi vào [Motion.slowdown] (gọi lúc khởi động và khi đổi trong Cài đặt).
  void apply() => Motion.slowdown.value = factor;
}

/// Tiến độ vào/ra của bảng trượt, do `PanelHost` cung cấp: 0 = ẩn, 1 = hiện
/// đủ. `WesternScrim` đọc để làm nền tối dần và trượt tấm bảng cùng nhịp;
/// ngoài `PanelHost` thì không có (bảng hiện ngay như cũ).
class PanelPhase extends InheritedWidget {
  const PanelPhase({super.key, required this.animation, required super.child});

  final Animation<double> animation;

  static Animation<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PanelPhase>()?.animation;

  @override
  bool updateShouldNotify(PanelPhase old) => old.animation != animation;
}
