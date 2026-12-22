// Bộ nội suy chuyển động camera (không đụng tới đồ hoạ): một tiến độ 0..1 đi
// về phía mục tiêu với thời lượng lấy từ `Motion.*`, ease, nhân hệ số
// `Motion.slowdown`, có thể ngắt giữa chừng và đảo chiều mượt (vận tốc đổi dấu
// qua 0 chứ không đảo tức thì), và có thể "tăng tốc về đích" khi người chơi
// chạm vào.
import 'package:flutter/animation.dart';

import '../ui/theme/motion.dart';

/// Số giây thật của một khoảng thời lượng chuyển cảnh (đã nhân `Motion.slowdown`).
/// Không tạo đối tượng mới, dùng được mỗi khung hình.
double motionSeconds(Duration d) =>
    d.inMicroseconds * 1e-6 * Motion.slowdown.value;

/// Tiến độ [linear] 0..1 đi về [target]; [eased] là giá trị sau ease.
class CameraBlend {
  CameraBlend({
    double value = 0.0,
    this.curve = Curves.easeInOutCubic,
    this.reverseSettle = 0.14,
  }) : _t = value.clamp(0.0, 1.0).toDouble(),
       target = value.clamp(0.0, 1.0).toDouble();

  /// Đường ease áp lên tiến độ tuyến tính (đổi được giữa hai lần chạy).
  Curve curve;

  /// Số giây (thật) để dừng hẳn rồi quay đầu khi bị đảo chiều giữa chừng.
  final double reverseSettle;

  /// Đích hiện tại (0 hoặc 1, hoặc giá trị bất kỳ trong 0..1).
  double target;

  double _t;

  /// Vận tốc hiện tại, đơn vị "toàn tiến độ" mỗi giây (có dấu).
  double _rate = 0.0;

  /// 1 = thời lượng đầy đủ; <1 = đang được tăng tốc về đích ([expedite]).
  double _speedUp = 1.0;

  double get linear => _t;
  double get eased => _t <= 0.0
      ? 0.0
      : (_t >= 1.0 ? 1.0 : curve.transform(_t));
  bool get moving => _t != target || _rate != 0.0;
  double get rate => _rate;

  /// Đặt thẳng tiến độ (không hoạt ảnh).
  void snap(double v) {
    _t = v.clamp(0.0, 1.0).toDouble();
    target = _t;
    _rate = 0.0;
    _speedUp = 1.0;
  }

  /// Đổi đích. Vận tốc hiện có được giữ, [step] sẽ làm mượt việc đảo chiều.
  void goTo(double v) {
    final nv = v.clamp(0.0, 1.0).toDouble();
    if (nv == target) return;
    target = nv;
    _speedUp = 1.0;
  }

  /// Về đích nhanh gấp [factor] lần (người chơi chạm vào: bỏ qua hoạt cảnh
  /// nhưng KHÔNG nhảy cóc: vẫn đi tiếp từ đúng vị trí hiện tại).
  void expedite([double factor = 4.0]) {
    if (!moving) return;
    _speedUp = 1.0 / factor;
    if (_rate != 0.0) _rate *= factor;
  }

  /// Tiến [dt] giây thật; [seconds] là thời lượng đầy đủ 0 -> 1 (đã nhân
  /// `Motion.slowdown`). Trả về true nếu còn chuyển động.
  bool step(double dt, double seconds) {
    if (!moving) return false;
    if (dt <= 0) return true;
    final full = (seconds * _speedUp).clamp(0.001, 1e6).toDouble();
    final dir = target > _t ? 1.0 : (target < _t ? -1.0 : 0.0);
    if (dir == 0.0) {
      _rate = 0.0;
      _speedUp = 1.0;
      return false;
    }
    final want = dir / full;
    if (_rate != 0.0 && (_rate > 0) != (want > 0)) {
      // Đảo chiều / đến nơi: giảm tốc dần về 0 rồi mới quay đầu.
      final settle = (reverseSettle * (full < 0.55 ? full / 0.55 : 1.0)).clamp(
        0.02,
        1.0,
      );
      final limit = (1.0 / full) / settle * dt;
      if (_rate.abs() <= limit) {
        _rate = 0.0;
      } else {
        _rate -= limit * (_rate > 0 ? 1.0 : -1.0);
      }
    } else {
      _rate = want;
    }
    _t += _rate * dt;
    if (_t <= 0.0) {
      _t = 0.0;
      if (_rate < 0) _rate = 0.0;
    } else if (_t >= 1.0) {
      _t = 1.0;
      if (_rate > 0) _rate = 0.0;
    }
    // Đến đích (hoặc vượt đích do vận tốc dư) thì chốt.
    if ((dir > 0 && _t >= target) || (dir < 0 && _t <= target)) {
      _t = target;
      _rate = 0.0;
      _speedUp = 1.0;
    }
    return moving;
  }
}
