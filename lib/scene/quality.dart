// Scene quality presets: trade visual detail for CPU/GPU load.
//
// Four levels, from the weakest phones to the strongest. The level is chosen
// from the device ([DeviceProfile.recommend]) until the player picks one, and
// while it is still automatic [FrameGovernor] may step it down (and back up)
// when frames stay late or the phone gets hot. See docs/performance.md.
import 'package:flutter/foundation.dart';

import 'device_profile.dart';

enum SceneQuality {
  veryLow(
    'Rất thấp',
    rainScale: 0.2,
    shadows: false,
    renderScale: 0.65,
    idleRenderScale: 0.85,
    idleMsaa: false,
    msaa: false,
    buildFps: 15,
    sceneFps: 5,
    runFps: 30,
    movingShadowStride: 0,
    shadowTaps: 1,
  ),
  low(
    'Thấp',
    rainScale: 0.4,
    shadows: false,
    renderScale: 0.85,
    idleRenderScale: 1.0,
    idleMsaa: true,
    msaa: false,
    buildFps: 24,
    sceneFps: 8,
    runFps: 45,
    movingShadowStride: 0,
    shadowTaps: 1,
  ),
  medium(
    'Vừa',
    rainScale: 0.7,
    shadows: true,
    renderScale: 0.9,
    idleRenderScale: 1.25,
    idleMsaa: true,
    msaa: true,
    buildFps: 20,
    sceneFps: 10,
    runFps: 48,
    movingShadowStride: 2,
    shadowTaps: 5,
    nearShadowTtlMs: 60,
  ),
  high(
    'Cao',
    rainScale: 1.0,
    shadows: true,
    renderScale: 1.0,
    idleRenderScale: 1.4,
    idleMsaa: true,
    msaa: true,
    buildFps: 45,
    sceneFps: 20,
    runFps: 60,
    movingShadowStride: 1,
    shadowTaps: 5,
  );

  const SceneQuality(
    this.label, {
    required this.rainScale,
    required this.shadows,
    required this.renderScale,
    required this.idleRenderScale,
    required this.idleMsaa,
    required this.msaa,
    required this.buildFps,
    required this.sceneFps,
    required this.runFps,
    required this.movingShadowStride,
    required this.shadowTaps,
    this.nearShadowTtlMs = 20,
  });

  final String label;

  /// Fraction of rain streaks drawn.
  final double rainScale;

  /// Whether the directional shadow map is rasterized and sampled.
  final bool shadows;

  /// Multiplier on the GPU render-target resolution while the scene is busy
  /// (vehicle running, camera moving).
  final double renderScale;

  /// Same, while the scene is at rest (building): drawn at the slow ambient
  /// rate, so full resolution is affordable and keeps edges sharp.
  final double idleRenderScale;

  /// MSAA while at rest (see [msaa] for the busy case).
  final bool idleMsaa;
  final bool msaa;

  /// Frame cap while the player is editing and the scene is only ambient.
  final int buildFps;

  /// How often the 3D scene itself is redrawn while only ambient motion
  /// (water, clouds, windmill) is visible. Rain is drawn at [buildFps].
  final int sceneFps;

  /// Frame cap while a vehicle is running or the camera is moving.
  final int runFps;

  /// Moving parts (vehicle, bridge members) cast shadows: 0 = never, 1 = every
  /// frame, 2 = rasterised every other frame (lags by a texel or two).
  final int movingShadowStride;

  /// Shadow filter taps (1 hard, 5 soft penumbra).
  final int shadowTaps;

  /// Ground right next to a moving shadow is re-shaded this often (ms, +0..31):
  /// longer = cheaper, the edge of a moving shadow trails a little.
  final int nearShadowTtlMs;

  /// Thấp and Rất thấp: no extra detail (props, effects, accents).
  bool get isLow => index <= SceneQuality.low.index;

  /// Rất thấp only: also no post-processing, sky accents or small particles.
  bool get isMinimal => this == SceneQuality.veryLow;

  String get serializedName => name;

  static SceneQuality? parse(String? raw) {
    for (final q in values) {
      if (q.name == raw) return q;
    }
    return null;
  }

  /// Picks a preset from the display size only (kept for callers without a
  /// [DeviceProfile]); [DeviceProfile.detect] is the real choice.
  static SceneQuality autoDetect() => DeviceProfile.fromView().recommend();
}

/// Process-wide current quality. Set at startup from the store and updated
/// from the settings screen; the frame governor may lower it while it is
/// automatic.
class SceneQualitySettings {
  static final ValueNotifier<SceneQuality> current = ValueNotifier(
    SceneQuality.medium,
  );

  /// True when the player has not picked a level yet (automatic choice).
  static bool isAuto = true;

  /// Highest level the device should run (from [DeviceProfile], lowered by
  /// heat or battery saver). The governor never goes above it.
  static SceneQuality ceiling = SceneQuality.high;

  /// "Đồ họa: tự giảm khi máy nóng/giật". Off by default: stepping the level
  /// down visibly softens the picture. Only acts while [isAuto].
  static final ValueNotifier<bool> adaptive = ValueNotifier(false);

  /// When the player fixed a level that keeps stuttering, a lighter level is
  /// suggested here instead of being applied (null = nothing to suggest).
  static final ValueNotifier<SceneQuality?> suggestion = ValueNotifier(null);

  static void init(
    SceneQuality? saved, {
    DeviceProfile? profile,
    bool adaptiveOn = false,
  }) {
    isAuto = saved == null;
    final rec = (profile ?? DeviceProfile.fromView()).recommend();
    ceiling = rec;
    adaptive.value = adaptiveOn;
    suggestion.value = null;
    current.value = saved ?? rec;
  }

  /// Player's own choice: never changed by the governor afterwards.
  static void set(SceneQuality value) {
    isAuto = false;
    suggestion.value = null;
    current.value = value;
  }

  /// Back to the device's recommended level.
  static void resetToAuto() {
    isAuto = true;
    suggestion.value = null;
    current.value = ceiling;
  }

  /// Level change made by the governor (does not clear [isAuto]).
  static void adapt(SceneQuality value) => current.value = value;
}

/// Time-of-day choice: [auto] follows the level's biome (and drifts slowly).
enum DayTime {
  auto('Tự động', null),
  morning('Sáng', 6.9),
  afternoon('Chiều', 15.6),
  sunset('Hoàng hôn', 17.9),
  night('Đêm', 22.0);

  const DayTime(this.label, this.hour);
  final String label;

  /// Fixed hour of day, or null when the biome decides.
  final double? hour;

  static DayTime? parse(String? raw) {
    for (final d in values) {
      if (d.name == raw) return d;
    }
    return null;
  }
}

class DayTimeSettings {
  static final ValueNotifier<DayTime> current = ValueNotifier(DayTime.auto);
  static void init(DayTime? saved) => current.value = saved ?? DayTime.auto;
}
