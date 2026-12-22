// Keeps the frame rate playable on any phone: watches frame times while the
// scene is busy (vehicle running, camera moving) and steps the graphics level
// down when frames stay late, or when the phone is hot / in battery saver, and
// back up when things are calm again. Hysteresis and a growing back-off after a
// failed step up prevent oscillation. A level the player chose by hand is never
// changed: a lighter one is only suggested ([SceneQualitySettings.suggestion]).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'device_profile.dart';
import 'quality.dart';

/// Thresholds, in one place (documented in docs/performance.md).
class GovernorConfig {
  const GovernorConfig({
    this.lateFloorMs = 33.0,
    this.lateFactor = 1.15,
    this.windowFrames = 40,
    this.windowMinMs = 2500,
    this.downFraction = 0.5,
    this.downCooldownMs = 6000,
    this.upCalmMs = 10000,
    this.upFactor = 0.6,
    this.upCooldownMs = 30000,
    this.upBackoffMax = 4,
    this.suggestFraction = 0.6,
    this.suggestMs = 10000,
  });

  /// A frame is late when its work exceeds `max(lateFloorMs, lateFactor*period)`.
  final double lateFloorMs;
  final double lateFactor;

  /// A decision window: at least this many busy frames AND this long.
  final int windowFrames;
  final int windowMinMs;

  /// Fraction of late frames in a window that triggers a step down.
  final double downFraction;
  final int downCooldownMs;

  /// Calm (no late frame, p90 under [upFactor] x period) for this long => up.
  final int upCalmMs;
  final double upFactor;
  final int upCooldownMs;

  /// Each step up that has to be undone doubles the wait, up to 2^this.
  final int upBackoffMax;

  /// Manual level: suggest a lighter one after this much jank.
  final double suggestFraction;
  final int suggestMs;
}

enum GovernorMove { none, down, up, suggest }

/// The pure decision logic (no Flutter), unit tested with synthetic frames.
class GovernorCore {
  GovernorCore({this.config = const GovernorConfig()});
  final GovernorConfig config;

  int _n = 0, _late = 0;
  int _windowStart = -1;
  int _calmSince = -1;
  double _calmMax = 0;
  int _lastChange = -1000000;
  int _lastUp = -1000000;
  int _backoff = 0;
  final List<double> _work = [];

  /// Feeds one busy frame. [workMs] = max(build, raster), [targetFps] the
  /// level's cap, [nowMs] a monotonic clock. [level] is the current level,
  /// [floorLevel]..[ceilLevel] the allowed range (indices into SceneQuality),
  /// [automatic] false when the player fixed the level.
  GovernorMove onFrame({
    required double workMs,
    required double targetFps,
    required int nowMs,
    required int level,
    required int ceilLevel,
    required bool automatic,
  }) {
    final period = 1000.0 / targetFps;
    final lateAt = _max(config.lateFloorMs, config.lateFactor * period);
    if (_windowStart < 0) _windowStart = nowMs;
    _n++;
    _work.add(workMs);
    final late = workMs > lateAt;
    if (late) {
      _late++;
      _calmSince = -1;
    } else {
      if (_calmSince < 0) {
        _calmSince = nowMs;
        _calmMax = 0;
      }
    }
    if (workMs > _calmMax) _calmMax = workMs;

    final span = nowMs - _windowStart;
    if (_n >= config.windowFrames &&
        span >= (automatic ? config.windowMinMs : config.suggestMs)) {
      final frac = _late / _n;
      final move = _decideDown(frac, nowMs, level, automatic, span);
      _resetWindow(nowMs);
      if (move != GovernorMove.none) return move;
    }
    if (automatic &&
        level < ceilLevel &&
        _calmSince >= 0 &&
        nowMs - _calmSince >= config.upCalmMs &&
        nowMs - _lastChange >= _upWait &&
        _p90() < config.upFactor * period) {
      _lastChange = nowMs;
      _lastUp = nowMs;
      _calmSince = nowMs;
      _calmMax = 0;
      _work.clear();
      return GovernorMove.up;
    }
    if (_work.length > 600) _work.removeRange(0, _work.length - 300);
    return GovernorMove.none;
  }

  int get _upWait =>
      config.upCooldownMs * (1 << (_backoff > config.upBackoffMax ? config.upBackoffMax : _backoff));

  GovernorMove _decideDown(
    double frac,
    int nowMs,
    int level,
    bool automatic,
    int span,
  ) {
    if (level <= 0) return GovernorMove.none;
    if (!automatic) {
      if (frac >= config.suggestFraction && span >= config.suggestMs) {
        return GovernorMove.suggest;
      }
      return GovernorMove.none;
    }
    if (frac >= config.downFraction &&
        nowMs - _lastChange >= config.downCooldownMs) {
      // A step down soon after a step up means the up was a mistake.
      if (nowMs - _lastUp < config.upCooldownMs) _backoff++;
      _lastChange = nowMs;
      return GovernorMove.down;
    }
    return GovernorMove.none;
  }

  double _p90() {
    if (_work.isEmpty) return 1e9;
    final s = List<double>.of(_work)..sort();
    return s[((s.length - 1) * 0.9).floor()];
  }

  void _resetWindow(int nowMs) {
    _n = 0;
    _late = 0;
    _windowStart = nowMs;
    if (_work.length > 200) _work.removeRange(0, _work.length - 100);
  }

  /// Forget history (level changed by someone else, scene went idle for long).
  void reset() {
    _n = 0;
    _late = 0;
    _windowStart = -1;
    _calmSince = -1;
    _work.clear();
  }

  static double _max(double a, double b) => a > b ? a : b;
}

/// Wires [GovernorCore] to the engine: frame timings, thermal and battery
/// saver state, and [SceneQualitySettings].
class FrameGovernor {
  FrameGovernor._();

  static final GovernorCore _core = GovernorCore();
  static bool _started = false;
  static final Stopwatch _clock = Stopwatch()..start();

  /// The scene sets this: its frame cap while busy, 0 while idle/backgrounded.
  static double busyFps = 0;

  static bool _wasBusy = false;
  static int? _learned; // level index that was playable during the last busy spell
  static Timer? _restoreTimer;

  /// The scene reports its state: [fps] = frame cap while busy, 0 when idle or
  /// in the background. A busy spell starts at the level learned last time; once
  /// the scene has been idle for 2 s the level goes back up to the device's
  /// ceiling so the build screen stays pretty.
  static void report(double fps) {
    busyFps = fps;
    final busy = fps > 0;
    if (busy == _wasBusy) return;
    _wasBusy = busy;
    if (!_started) return;
    if (busy) {
      _restoreTimer?.cancel();
      final l = _learned;
      if (l != null && _automatic && SceneQualitySettings.current.value.index > l) {
        SceneQualitySettings.adapt(SceneQuality.values[l]);
      }
    } else {
      _restoreTimer?.cancel();
      _restoreTimer = Timer(const Duration(seconds: 2), () {
        if (!_automatic || _wasBusy) return;
        final cur = SceneQualitySettings.current.value.index;
        final cap = _ceilIndex;
        _learned = cur < cap ? cur : null;
        if (cur < cap) SceneQualitySettings.adapt(SceneQuality.values[cap]);
      });
    }
  }

  static bool get _automatic =>
      SceneQualitySettings.isAuto && SceneQualitySettings.adaptive.value;

  /// Dev switch (`--dart-define=XC_NOGOV=true`) to measure fixed levels.
  static const bool disabled = bool.fromEnvironment('XC_NOGOV');

  /// Lowest/highest level index the device state allows right now.
  static int _heatCeiling = SceneQuality.high.index;
  static DeviceStatus? lastStatus;

  static void start() {
    if (_started || disabled) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    SceneQualitySettings.current.addListener(_core.reset);
    unawaited(_pollStatus());
    Timer.periodic(const Duration(seconds: 15), (_) => _pollStatus());
  }

  static Future<void> _pollStatus() async {
    final st = await DeviceProfile.status();
    lastStatus = st;
    var cap = SceneQuality.high.index;
    if (st != null) {
      if (st.thermal >= 3) {
        cap = SceneQuality.veryLow.index;
      } else if (st.thermal == 2) {
        cap = SceneQuality.low.index;
      } else if (st.thermal == 1) {
        cap = SceneQuality.medium.index;
      }
      if (st.powerSave && cap > SceneQuality.low.index) {
        cap = SceneQuality.low.index;
      }
    }
    _heatCeiling = cap;
    _enforceCeiling();
  }

  static int get _ceilIndex {
    final c = SceneQualitySettings.ceiling.index;
    return c < _heatCeiling ? c : _heatCeiling;
  }

  static void _enforceCeiling() {
    if (!SceneQualitySettings.isAuto || !SceneQualitySettings.adaptive.value) {
      return;
    }
    final cur = SceneQualitySettings.current.value;
    final cap = _ceilIndex;
    if (cur.index > cap) {
      SceneQualitySettings.adapt(SceneQuality.values[cap]);
    }
  }

  static void _onTimings(List<FrameTiming> timings) {
    final fps = busyFps;
    if (fps <= 0) {
      _core.reset();
      return;
    }
    final now = _clock.elapsedMilliseconds;
    for (final t in timings) {
      final build = t.buildDuration.inMicroseconds / 1000.0;
      final raster = t.rasterDuration.inMicroseconds / 1000.0;
      final work = build > raster ? build : raster;
      final cur = SceneQualitySettings.current.value;
      final auto = SceneQualitySettings.isAuto &&
          SceneQualitySettings.adaptive.value;
      final move = _core.onFrame(
        workMs: work,
        targetFps: fps,
        nowMs: now,
        level: cur.index,
        ceilLevel: _ceilIndex,
        automatic: auto,
      );
      switch (move) {
        case GovernorMove.down:
          SceneQualitySettings.adapt(SceneQuality.values[cur.index - 1]);
        case GovernorMove.up:
          SceneQualitySettings.adapt(SceneQuality.values[cur.index + 1]);
        case GovernorMove.suggest:
          if (SceneQualitySettings.suggestion.value == null &&
              !SceneQualitySettings.isAuto) {
            SceneQualitySettings.suggestion.value =
                SceneQuality.values[cur.index - 1];
          }
        case GovernorMove.none:
          break;
      }
      if (move != GovernorMove.none) {
        if (!kReleaseMode) {
          debugPrint('XCGOV ${move.name} from=${cur.name} work=${work.toStringAsFixed(1)}ms at=${now}ms');
        }
        break;
      }
    }
  }
}
