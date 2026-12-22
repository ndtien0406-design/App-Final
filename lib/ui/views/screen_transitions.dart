// Chuyển giữa các màn lớn (rèm nhung saloon) và bảng trượt vào/ra.
//
// Cả hai đều lấy thời lượng từ `Motion` (nhân hệ số `Motion.slowdown`), tự giữ
// AnimationController của mình (dispose đúng chỗ) và chặn chạm khi cần.
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../theme/motion.dart';
import '../theme/western_extras.dart';
import '../view_models/game_view_model.dart';

/// Hiển thị một màn lớn; khi [target] khác [shown] thì chạy rèm: rèm kéo xuống
/// che màn cũ ([Motion.curtainIn]), khép kín một nhịp ([Motion.curtainHold]) —
/// lúc đó gọi [onSwap] để cha đổi [shown] sang màn mới — rồi kéo lên lộ màn mới
/// ([Motion.curtainOut]).
///
/// * Chặn chạm suốt lúc chạy (`AbsorbPointer`).
/// * Bấm/đổi màn liên tiếp không kẹt: một lần chạy duy nhất, [onSwap] luôn
///   chuyển sang màn ĐÍCH mới nhất; nếu đích đổi tiếp lúc rèm đang kéo lên thì
///   chạy thêm một lượt sau khi xong.
/// * Màn bên dưới nằm trong `RepaintBoundary` nên rèm chỉ vẽ lại lớp rèm.
class ScreenCurtainHost extends StatefulWidget {
  const ScreenCurtainHost({
    super.key,
    required this.shown,
    required this.target,
    required this.onSwap,
    required this.child,
  });

  /// Màn đang hiển thị ([child] là màn này).
  final AppScreen shown;

  /// Màn người chơi muốn tới.
  final AppScreen target;

  /// Gọi đúng lúc rèm khép kín: cha đặt `shown = target` mới nhất.
  final VoidCallback onSwap;
  final Widget child;

  @override
  State<ScreenCurtainHost> createState() => _ScreenCurtainHostState();
}

class _ScreenCurtainHostState extends State<ScreenCurtainHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this)
    ..addListener(_onTick)
    ..addStatusListener(_onStatus);

  bool _running = false;
  bool _swapped = true;
  // Mốc (tỉ lệ 0..1 của cả lượt): rèm xuống xong / bắt đầu kéo lên.
  double _closedAt = 0.4;
  double _openAt = 0.5;
  double _totalSec = 1.0;

  /// Số lượt rèm đã chạy (test dùng để kiểm hàng đợi).
  int runs = 0;

  @override
  void initState() {
    super.initState();
    _maybeStart();
  }

  @override
  void didUpdateWidget(covariant ScreenCurtainHost old) {
    super.didUpdateWidget(old);
    _maybeStart();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _maybeStart() {
    if (_running || widget.target == widget.shown) return;
    final dIn = Motion.scaled(Motion.curtainIn);
    final dHold = Motion.scaled(Motion.curtainHold);
    final dOut = Motion.scaled(Motion.curtainOut);
    final total = dIn + dHold + dOut;
    runs++;
    if (total <= Duration.zero) {
      // Hệ số 0: không có hiệu ứng, đổi màn ngay sau khung dựng này.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onSwap();
      });
      return;
    }
    final t = total.inMicroseconds.toDouble();
    _closedAt = dIn.inMicroseconds / t;
    _openAt = (dIn + dHold).inMicroseconds / t;
    _totalSec = t / 1e6;
    _swapped = false;
    _running = true;
    _c.duration = total;
    _c.forward(from: 0);
  }

  void _swap() {
    if (_swapped) return;
    _swapped = true;
    widget.onSwap();
  }

  void _onTick() {
    if (!_swapped && _c.value >= (_closedAt + _openAt) / 2) _swap();
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _swap();
    if (!mounted) return;
    setState(() => _running = false);
    // Đích có thể đã đổi lúc rèm kéo lên: chạy tiếp sau khung này.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeStart();
      if (mounted && _running) setState(() {});
    });
  }

  double _extent() {
    final v = _c.value;
    if (v < _closedAt) {
      return Curves.easeInOutCubic.transform((v / _closedAt).clamp(0.0, 1.0));
    }
    if (v < _openAt) return 1.0;
    final u = ((v - _openAt) / (1.0 - _openAt)).clamp(0.0, 1.0);
    return Curves.easeInOutCubic.transform(1.0 - u);
  }

  double _sway() => _c.value * _totalSec;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        AbsorbPointer(
          absorbing: _running,
          child: RepaintBoundary(child: widget.child),
        ),
        if (_running)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.infinite,
                painter: AnimatedCurtainPainter(
                  repaint: _c,
                  extent: _extent,
                  sway: _sway,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Giữ bảng đang hiện để chạy được hiệu ứng RA (cái `AnimatedSwitcher` cũ làm
/// bảng mới và bảng cũ mờ chồng nhau, nền tối lại trượt theo bảng).
///
/// * [id] khác null = có bảng; [child] là bảng đó (dựng lại theo trạng thái).
/// * Vào: [Motion.panel], ease-out; ra: [Motion.panelOut], ease-in. Tiến độ
///   phát cho `WesternScrim` qua [PanelPhase]: nền tối dần và tấm bảng trượt
///   cùng nhịp.
/// * Đang ra thì chặn chạm. Đổi sang bảng khác: bảng cũ ra hết rồi bảng mới vào
///   (mở/đóng liên tiếp chỉ nhớ đích mới nhất, không kẹt).
class PanelHost extends StatefulWidget {
  const PanelHost({super.key, required this.id, required this.child});

  final Object? id;
  final Widget child;

  @override
  State<PanelHost> createState() => _PanelHostState();
}

class _PanelHostState extends State<PanelHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this)
    ..addStatusListener(_onStatus);
  late final CurvedAnimation _phase = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  Object? _id; // bảng đang hiện (kể cả đang ra)
  Widget? _child;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    if (widget.id != null) {
      _id = widget.id;
      _child = widget.child;
      _c.duration = Motion.scaled(Motion.panel);
      _c.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(covariant PanelHost old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _phase.dispose();
    _c.dispose();
    super.dispose();
  }

  void _sync() {
    final want = widget.id;
    if (_id == null) {
      if (want != null) _open(want);
      return;
    }
    if (want == _id) {
      _child = widget.child;
      if (_closing) {
        _closing = false;
        _c.duration = Motion.scaled(Motion.panel);
        _c.forward();
      }
      return;
    }
    // Đang có bảng khác (hoặc không còn bảng): cho bảng cũ ra trước.
    if (!_closing) {
      _closing = true;
      _c.reverseDuration = Motion.scaled(Motion.panelOut);
      if (_c.value <= 0.0) {
        _finishClose();
      } else {
        _c.reverse();
      }
    }
  }

  void _open(Object id) {
    _id = id;
    _child = widget.child;
    _closing = false;
    _c.duration = Motion.scaled(Motion.panel);
    _c.forward(from: 0);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _closing) _finishClose();
  }

  void _finishClose() {
    _closing = false;
    _id = null;
    _child = null;
    if (widget.id != null) {
      _open(widget.id!);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final child = _child;
    if (_id == null || child == null) {
      return const SizedBox.shrink(key: ValueKey<String>('no-panel'));
    }
    return AbsorbPointer(
      absorbing: _closing,
      child: PanelPhase(
        animation: _phase,
        child: KeyedSubtree(key: ValueKey<Object>(_id!), child: child),
      ),
    );
  }
}

/// Giao ca giữa màn khởi động tối giản ([splash]) và app thật ([app]): app dựng
/// bên dưới, [splash] mờ dần trong `Motion.splashFade` rồi mới gỡ — không chớp
/// tắt. Chưa có [app] thì chỉ hiện [splash].
class BootHandoff extends StatefulWidget {
  const BootHandoff({super.key, required this.splash, this.app});

  final Widget splash;
  final Widget? app;

  @override
  State<BootHandoff> createState() => _BootHandoffState();
}

class _BootHandoffState extends State<BootHandoff>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    value: 1.0,
  )..addStatusListener(_onStatus);
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    if (widget.app != null) _gone = true;
  }

  @override
  void didUpdateWidget(covariant BootHandoff old) {
    super.didUpdateWidget(old);
    if (old.app == null && widget.app != null && !_gone) {
      _fade.reverseDuration = Motion.scaled(Motion.splashFade);
      _fade.reverse(from: 1.0);
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      setState(() => _gone = true);
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: [
        if (widget.app != null)
          KeyedSubtree(key: const ValueKey('boot-app'), child: widget.app!),
        if (!_gone)
          FadeTransition(
            key: const ValueKey('boot-splash'),
            opacity: _fade,
            child: widget.splash,
          ),
      ],
    );
  }
}
