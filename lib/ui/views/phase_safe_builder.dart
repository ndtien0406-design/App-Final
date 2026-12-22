// ListenableBuilder an toàn khi nguồn phát tín hiệu trong lúc vẽ khung hình
// (camera xây cầu gọi notifyListeners ngay trong paint của cảnh): nếu đang ở
// pha vẽ thì dời setState sang sau khung hình, tránh lỗi setState-trong-paint.
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

class PhaseSafeListenableBuilder extends StatefulWidget {
  const PhaseSafeListenableBuilder({
    super.key,
    required this.listenable,
    required this.builder,
  });

  final Listenable listenable;
  final WidgetBuilder builder;

  @override
  State<PhaseSafeListenableBuilder> createState() =>
      _PhaseSafeListenableBuilderState();
}

class _PhaseSafeListenableBuilderState
    extends State<PhaseSafeListenableBuilder> {
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant PhaseSafeListenableBuilder old) {
    super.didUpdateWidget(old);
    if (old.listenable != widget.listenable) {
      old.listenable.removeListener(_changed);
      widget.listenable.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_pending) return;
      _pending = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _pending = false;
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
