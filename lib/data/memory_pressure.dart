// One place for "free memory now" requests.
//
// Anything that owns a global cache (audio samples, meshes, pictures...)
// registers a trim callback; the OS low-memory signal
// (`WidgetsBindingObserver.didHaveMemoryPressure`) and the app going to the
// background call them. Callbacks must be cheap, idempotent and must never
// throw away something that is visible right now.
//
//   MemoryPressure.register('scene', (critical) => SceneCache.trim(critical));
//
// `critical == true` : the OS is short of memory (drop everything rebuildable).
// `critical == false`: soft trim (leaving a level, app hidden): drop only what
//                      is cold and cheap to rebuild.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

typedef TrimCallback = void Function(bool critical);

class MemoryPressure {
  MemoryPressure._();

  static final Map<String, TrimCallback> _hooks = <String, TrimCallback>{};
  static final _MemoryObserver _observer = _MemoryObserver();
  static bool _installed = false;

  /// Number of trims requested so far (tests / diagnostics).
  static int trimCount = 0;

  /// Adds or replaces the callback called [name].
  static void register(String name, TrimCallback trim) => _hooks[name] = trim;

  static void unregister(String name) => _hooks.remove(name);

  static Iterable<String> get names => _hooks.keys;

  /// Calls every registered callback; a failing one never stops the others.
  static int trim({bool critical = false}) {
    trimCount++;
    var n = 0;
    for (final cb in List<TrimCallback>.of(_hooks.values)) {
      try {
        cb(critical);
        n++;
      } catch (e) {
        if (kDebugMode) debugPrint('MemoryPressure hook failed: $e');
      }
    }
    return n;
  }

  /// Starts listening to the OS memory-pressure and lifecycle signals.
  /// Safe to call repeatedly and before the binding exists (no-op then).
  static void install() {
    if (_installed) return;
    try {
      WidgetsBinding.instance.addObserver(_observer);
      _installed = true;
    } catch (_) {}
  }

  static void uninstall() {
    if (!_installed) return;
    try {
      WidgetsBinding.instance.removeObserver(_observer);
    } catch (_) {}
    _installed = false;
  }

  @visibleForTesting
  static bool get installed => _installed;

  @visibleForTesting
  static void clearHooks() => _hooks.clear();
}

class _MemoryObserver with WidgetsBindingObserver {
  @override
  void didHaveMemoryPressure() => MemoryPressure.trim(critical: true);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      MemoryPressure.trim();
    }
  }
}
