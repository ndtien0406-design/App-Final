// Dev-only startup timing: marks the milestones of the boot sequence and logs
// them (`[startup] +123ms store`). Logging is on in debug/profile builds and in
// release only with `--dart-define=XC_STARTUP=true`; marks are always kept so
// tests (test/startup_test.dart) can assert on the order and duration.
import 'package:flutter/foundation.dart';

class StartupTrace {
  StartupTrace._();

  static const bool _forced = bool.fromEnvironment('XC_STARTUP');

  /// Print every mark with [debugPrint].
  static bool log = !kReleaseMode || _forced;

  static final Stopwatch _clock = Stopwatch();
  static final List<(String, int)> _marks = <(String, int)>[];

  /// Starts (or restarts) the clock; call first thing in `main()`.
  static void begin() {
    _marks.clear();
    _clock
      ..reset()
      ..start();
  }

  /// Records a milestone; first mark starts the clock if [begin] was skipped.
  static void mark(String label) {
    if (!_clock.isRunning) _clock.start();
    final ms = _clock.elapsedMilliseconds;
    _marks.add((label, ms));
    if (log) debugPrint('[startup] +${ms}ms $label');
  }

  /// All marks in order (label, ms since [begin]).
  static List<(String, int)> get marks => List.unmodifiable(_marks);

  /// Elapsed ms of the first mark called [label], or null.
  static int? msOf(String label) {
    for (final m in _marks) {
      if (m.$1 == label) return m.$2;
    }
    return null;
  }

  /// One-line summary, e.g. `binding=12 splash=40 store=95 ready=180`.
  static String summary() => _marks.map((m) => '${m.$1}=${m.$2}').join(' ');

  @visibleForTesting
  static void reset() {
    _marks.clear();
    _clock
      ..stop()
      ..reset();
  }
}
