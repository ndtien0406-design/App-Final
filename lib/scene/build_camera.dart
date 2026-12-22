import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:flutter/foundation.dart';

/// Góc nhìn có sẵn (preset) cho camera xây cầu. Góc tính bằng radian:
/// [yaw] xoay quanh trục đứng (dương = mắt dịch sang phải, thấy mặt phải),
/// [pitch] nghiêng từ trên xuống (0 = nhìn ngang, vuông góc mặt phẳng cầu).
class ViewPreset {
  const ViewPreset(this.id, this.label, this.yaw, this.pitch);

  final String id;
  final String label;
  final double yaw;
  final double pitch;

  /// 2D vuông góc (mặc định).
  static const flat2D = ViewPreset('2d', '2D', 0.0, 0.0);

  /// 3D nghiêng nhẹ từ trên xuống (~28°) và hơi xéo (~20°).
  static const tilt3D = ViewPreset('3d', '3D nghiêng', 0.35, 0.49);

  /// Xéo từ bên trái (~42°) và hơi cao (~18°).
  static const diagLeft = ViewPreset('left', 'Xéo trái', -0.73, 0.31);

  /// Xéo từ bên phải (~42°) và hơi cao (~18°).
  static const diagRight = ViewPreset('right', 'Xéo phải', 0.73, 0.31);

  static const List<ViewPreset> all = [flat2D, tilt3D, diagLeft, diagRight];
}

/// Hệ trục của camera trực giao nghiêng: [r] phải, [u] lên, [e] hướng về mắt
/// (đều là vector đơn vị trong toạ độ thế giới; yaw=pitch=0 cho r=(1,0,0),
/// u=(0,1,0), e=(0,0,1)).
class ViewAxes {
  ViewAxes(this.yaw, this.pitch)
    : _sy = math.sin(yaw),
      _cy = math.cos(yaw),
      _sp = math.sin(pitch),
      _cp = math.cos(pitch);

  final double yaw;
  final double pitch;
  final double _sy, _cy, _sp, _cp;

  double get rx => _cy;
  double get rz => -_sy;
  double get ux => -_sp * _sy;
  double get uy => _cp;
  double get uz => -_sp * _cy;
  double get ex => _sy * _cp;
  double get ey => _sp;
  double get ez => _cy * _cp;
}

/// Điều khiển thu phóng / kéo (pan) / xoay góc nhìn cho camera XÂY CẦU.
///
/// Mặc định là 2D vuông góc (nhìn thẳng ngang vào mặt phẳng cầu z=0); người chơi
/// có thể nghiêng/xoay bằng [orbit] / [setView] / [applyPreset]. Khi
/// [isOrtho2D] camera dùng đúng phép chiếu trực giao phẳng như trước.
///
/// Cách dùng (từ cử chỉ 2 ngón / 1 ngón trong màn chơi):
///  * `onScaleUpdate`: gọi `pinch(details.scale / lastScale, details.localFocalPoint)`
///    — `scale` là hệ số TƯƠNG ĐỐI so với lần gọi trước (ví dụ 1.02 = phóng
///    thêm 2%), `focal` là điểm giữa hai ngón theo toạ độ widget cảnh. Điểm
///    dưới tay giữ nguyên vị trí khi phóng.
///  * Kéo bằng 1 ngón (hoặc 2 ngón): `panBy(details.focalPointDelta)` (pixel).
///  * Thả tay: `endPan()` (tuỳ chọn, để có quán tính ngay lập tức); nếu không
///    gọi thì bộ điều khiển tự nhận ra tay đã dừng nhập và trượt nhẹ.
///  * Nút "về giữa": `reset()` (về khung mặc định có ease).
///
/// Phép biến đổi màn hình: `screen = centre + (base - centre) * zoom + pan`
/// với `base` là toạ độ khi zoom=1,pan=0 (khung vuông góc vừa khít hai bờ).
/// `QuarrySceneWidget` nhận controller, cung cấp kích thước khung (`attach`)
/// và gọi `tick` mỗi khung hình để chạy quán tính / reset.
class BuildCameraController extends ChangeNotifier {
  static const double minZoom = 1.0;
  static const double maxZoom = 2.5;

  /// Giới hạn góc xoay / nghiêng (radian): ±50° và 0..40°.
  static const double maxYaw = 0.8727;
  static const double maxPitch = 0.6981;

  /// Radian trên mỗi pixel kéo của [orbit].
  static const double orbitRadPerPx = 0.0055;

  /// Khi xoay ngang, góc nghiêng tối thiểu (nhìn gần như song song mặt đất sẽ
  /// bị bờ gần camera che cầu): 0 khi yaw = 0, tối đa ~12.6°.
  static double minPitchFor(double yaw) => math.min(0.22, yaw.abs() * 0.4);

  double _zoom = 1.0;
  Offset _pan = Offset.zero;
  double _yaw = 0.0;
  double _pitch = 0.0;

  // Hoạt ảnh đổi góc nhìn (ease ~350ms).
  bool _viewAnim = false;
  double _vy0 = 0, _vp0 = 0, _vy1 = 0, _vp1 = 0, _vt = 0;
  Size _size = const Size(400, 800);

  // Quán tính.
  Offset _vel = Offset.zero; // px / giây
  int _lastPanMicros = 0;
  bool _coasting = false;
  int _lastTouchMicros = 0;

  void _touch() => _lastTouchMicros = DateTime.now().microsecondsSinceEpoch;

  // Hoạt ảnh reset.
  bool _resetting = false;
  double _rz0 = 1;
  Offset _rp0 = Offset.zero;
  double _rt = 0;

  double get zoom => _zoom;
  Offset get pan => _pan;
  Size get viewSize => _size;

  /// Góc xoay quanh trục đứng (radian, ±[maxYaw]). 0 = nhìn thẳng.
  double get yaw => _yaw;

  /// Góc nghiêng (radian, 0..[maxPitch]). 0 = 2D vuông góc.
  double get pitch => _pitch;

  /// Hệ trục camera hiện tại.
  ViewAxes get axes => ViewAxes(_yaw, _pitch);

  /// Mức nghiêng tổng (radian) = max(|yaw|, |pitch|).
  double get tilt => math.max(_yaw.abs(), _pitch.abs());

  /// true khi đang ở góc 2D vuông góc (đường chiếu trực giao phẳng).
  bool get isOrtho2D => _yaw == 0.0 && _pitch == 0.0;

  /// Preset trùng với góc hiện tại (null nếu người chơi tự xoay).
  ViewPreset? get currentPreset {
    if (_viewAnim) return null;
    for (final p in ViewPreset.all) {
      if ((p.yaw - _yaw).abs() < 0.012 && (p.pitch - _pitch).abs() < 0.012) {
        return p;
      }
    }
    return null;
  }

  /// true khi đang ở khung mặc định (không zoom, không pan, góc 2D).
  bool get isDefault =>
      !_resetting &&
      !_viewAnim &&
      _zoom <= 1.0005 &&
      _pan.distanceSquared < 0.25 &&
      isOrtho2D;

  /// true khi controller còn cần `tick` (quán tính / reset / đổi góc đang chạy).
  bool get isAnimating => _coasting || _resetting || _viewAnim;

  /// true khi người dùng vừa thao tác (dùng để tạm tăng FPS cảnh tĩnh).
  bool get isInteracting =>
      isAnimating ||
      (_lastTouchMicros != 0 &&
          DateTime.now().microsecondsSinceEpoch - _lastTouchMicros < 250000);

  /// Widget cảnh báo kích thước khung vẽ (không notify).
  void attach(Size size) {
    if (size.isEmpty || size == _size) return;
    _size = size;
    final p = _clampPan(_pan, _zoom);
    if (p != _pan) _pan = p;
  }

  Offset get _centre => Offset(_size.width / 2, _size.height / 2);

  Offset _clampPan(Offset p, double z) {
    // Mép cảnh trùng mép khung ở mức zoom hiện tại.
    final mx = (z - 1) * _size.width / 2;
    final my = (z - 1) * _size.height / 2;
    return Offset(
      p.dx.clamp(-mx, mx).toDouble(),
      p.dy.clamp(-my, my).toDouble(),
    );
  }

  /// Phóng/thu tương đối quanh điểm [focal] (toạ độ widget).
  void pinch(double scale, Offset focal) {
    if (scale.isNaN || scale <= 0) return;
    _resetting = false;
    _coasting = false;
    final nz = (_zoom * scale).clamp(minZoom, maxZoom).toDouble();
    if (nz == _zoom) return;
    final c = _centre;
    // Điểm gốc (base) đang nằm dưới focal.
    final b = (focal - c - _pan) / _zoom;
    _zoom = nz;
    _pan = _clampPan(focal - c - b * nz, nz);
    _touch();
    notifyListeners();
  }

  /// Kéo cảnh theo [d] pixel (delta của ngón tay).
  void panBy(Offset d) {
    if (d == Offset.zero) return;
    _resetting = false;
    _coasting = false;
    final now = DateTime.now().microsecondsSinceEpoch;
    if (_lastPanMicros != 0) {
      final dt = (now - _lastPanMicros) / 1e6;
      if (dt > 0.001 && dt < 0.12) {
        final v = d / dt;
        _vel = _vel * 0.6 + v * 0.4;
      } else {
        _vel = Offset.zero;
      }
    }
    _lastPanMicros = now;
    _lastTouchMicros = now;
    final np = _clampPan(_pan + d, _zoom);
    if (np == _pan) return;
    _pan = np;
    notifyListeners();
  }

  /// Thả tay: bắt đầu quán tính (vận tốc px/s, mặc định lấy từ lần kéo cuối).
  void endPan([Offset? velocity]) {
    final v = velocity ?? _vel;
    _vel = Offset.zero;
    _lastPanMicros = 0;
    if (v.distance > 80) {
      _vel = v * 0.8;
      if (_vel.distance > 2600) _vel = _vel / _vel.distance * 2600;
      _coasting = true;
    }
  }

  /// Về khung mặc định: zoom 1, pan 0 và góc 2D vuông góc (ease ~0.35 s).
  void reset() {
    if (isDefault) return;
    _coasting = false;
    _vel = Offset.zero;
    _lastPanMicros = 0;
    if (_zoom > 1.0005 || _pan.distanceSquared >= 0.25) {
      _resetting = true;
      _rz0 = _zoom;
      _rp0 = _pan;
      _rt = 0;
    }
    _startViewAnim(0, 0);
    notifyListeners();
  }

  /// Về zoom 1 / pan 0 ngay, không hoạt ảnh (khi vào chạy thử). KHÔNG đổi góc
  /// nhìn người chơi đã chọn; muốn về 2D hãy gọi [snapTo2D].
  void snapToDefault() {
    if (_zoom == 1 && _pan == Offset.zero && !_resetting && !_coasting) return;
    _zoom = 1;
    _pan = Offset.zero;
    _vel = Offset.zero;
    _lastPanMicros = 0;
    _coasting = false;
    _resetting = false;
    notifyListeners();
  }

  /// Về góc 2D vuông góc ngay (khi vào màn mới).
  void snapTo2D() {
    if (isOrtho2D && !_viewAnim) return;
    _viewAnim = false;
    _yaw = 0.0;
    _pitch = 0.0;
    notifyListeners();
  }

  /// Về 2D vuông góc có hoạt ảnh (~0.35 s), giữ nguyên zoom/pan.
  void to2D() => setView(yaw: 0, pitch: 0);

  /// Đổi góc nhìn (radian). Tham số bỏ trống giữ nguyên giá trị hiện tại.
  void setView({double? yaw, double? pitch, bool animate = true}) {
    final ty = (yaw ?? _yaw).clamp(-maxYaw, maxYaw).toDouble();
    final tp = (pitch ?? _pitch).clamp(minPitchFor(ty), maxPitch).toDouble();
    _touch();
    if (!animate) {
      _viewAnim = false;
      if (ty == _yaw && tp == _pitch) return;
      _yaw = ty;
      _pitch = tp;
      notifyListeners();
      return;
    }
    if (ty == _yaw && tp == _pitch && !_viewAnim) return;
    _startViewAnim(ty, tp);
    notifyListeners();
  }

  /// Đổi sang một preset ('2D', '3D nghiêng', 'xéo trái', 'xéo phải').
  void applyPreset(ViewPreset p, {bool animate = true}) =>
      setView(yaw: p.yaw, pitch: p.pitch, animate: animate);

  /// Chuyển nhanh 2D <-> 3D nghiêng.
  void toggle2D3D() {
    if (isOrtho2D && !_viewAnim) {
      applyPreset(ViewPreset.tilt3D);
    } else if (_viewAnim && _vy1 == 0 && _vp1 == 0) {
      applyPreset(ViewPreset.tilt3D);
    } else {
      to2D();
    }
  }

  /// Xoay quanh cảnh theo [delta] pixel của ngón tay (kéo ngang = xoay,
  /// kéo dọc = nghiêng). Kéo sang phải xoay cảnh sang phải (mắt sang trái).
  void orbit(Offset delta) {
    if (delta == Offset.zero) return;
    _viewAnim = false;
    final ny = (_yaw - delta.dx * orbitRadPerPx)
        .clamp(-maxYaw, maxYaw)
        .toDouble();
    final np = (_pitch + delta.dy * orbitRadPerPx)
        .clamp(minPitchFor(ny), maxPitch)
        .toDouble();
    _touch();
    if (ny == _yaw && np == _pitch) return;
    _yaw = ny;
    _pitch = np;
    notifyListeners();
  }

  void _startViewAnim(double ty, double tp) {
    _viewAnim = true;
    _vy0 = _yaw;
    _vp0 = _pitch;
    _vy1 = ty;
    _vp1 = tp;
    _vt = 0;
  }

  /// Gọi mỗi khung hình bởi widget cảnh. [dt] giây. Trả về true nếu còn chạy.
  bool tick(double dt) {
    if (dt <= 0) return isAnimating;
    if (!_resetting && !_coasting && _lastPanMicros != 0) {
      // Tay đã ngừng nhập > 60ms mà chưa gọi endPan: coi như thả.
      final gap = DateTime.now().microsecondsSinceEpoch - _lastPanMicros;
      if (gap > 60000 && gap < 160000 && _vel.distance > 160) {
        endPan();
      } else if (gap >= 160000) {
        _lastPanMicros = 0;
        _vel = Offset.zero;
      }
    }
    if (_viewAnim) {
      _vt += dt / 0.35;
      final t = _vt.clamp(0.0, 1.0).toDouble();
      final e = t * t * (3 - 2 * t);
      if (t >= 1) {
        _viewAnim = false;
        _yaw = _vy1;
        _pitch = _vp1;
      } else {
        _yaw = _vy0 + (_vy1 - _vy0) * e;
        _pitch = _vp0 + (_vp1 - _vp0) * e;
      }
      if (_resetting) {
        _rt += dt / 0.35;
        final tr = _rt.clamp(0.0, 1.0).toDouble();
        final er = 1 - math.pow(1 - tr, 3).toDouble();
        _zoom = _rz0 + (1 - _rz0) * er;
        _pan = _rp0 * (1 - er);
        if (tr >= 1) {
          _resetting = false;
          _zoom = 1;
          _pan = Offset.zero;
        }
      }
      notifyListeners();
      return true;
    }
    if (_resetting) {
      _rt += dt / 0.35;
      final t = _rt.clamp(0.0, 1.0).toDouble();
      final e = 1 - math.pow(1 - t, 3).toDouble();
      _zoom = _rz0 + (1 - _rz0) * e;
      _pan = _rp0 * (1 - e);
      if (t >= 1) {
        _resetting = false;
        _zoom = 1;
        _pan = Offset.zero;
      }
      notifyListeners();
      return _resetting;
    }
    if (_coasting) {
      final np = _clampPan(_pan + _vel * dt, _zoom);
      // Va vào mép: triệt tiêu thành phần bị chặn.
      var v = _vel;
      if ((np.dx - (_pan.dx + _vel.dx * dt)).abs() > 1e-6) v = Offset(0, v.dy);
      if ((np.dy - (_pan.dy + _vel.dy * dt)).abs() > 1e-6) v = Offset(v.dx, 0);
      _pan = np;
      _vel = v * math.pow(0.0035, dt).toDouble(); // ~ nửa vận tốc / 0.12s
      if (_vel.distance < 25) {
        _vel = Offset.zero;
        _coasting = false;
      }
      notifyListeners();
      return _coasting;
    }
    return false;
  }

  /// toạ độ cơ sở (zoom=1,pan=0) -> toạ độ màn hình.
  Offset apply(Offset base) {
    final c = _centre;
    return c + (base - c) * _zoom + _pan;
  }

  /// toạ độ màn hình -> toạ độ cơ sở.
  Offset invert(Offset screen) {
    final c = _centre;
    return c + (screen - c - _pan) / _zoom;
  }
}
