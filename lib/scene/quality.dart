// Scene quality presets: trade visual detail for CPU/GPU load.
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

enum SceneQuality {
  low(
    'Thấp',
    rainScale: 0.4,
    shadows: false,
    renderScale: 0.8,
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
    msaa: true,
    buildFps: 24,
    sceneFps: 10,
    runFps: 48,
    movingShadowStride: 2,
    shadowTaps: 5,
  ),
  high(
    'Cao',
    rainScale: 1.0,
    shadows: true,
    renderScale: 1.0,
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
    required this.msaa,
    required this.buildFps,
    required this.sceneFps,
    required this.runFps,
    required this.movingShadowStride,
    required this.shadowTaps,
  });

  final String label;

  /// Fraction of rain streaks drawn.
  final double rainScale;

  /// Whether the directional shadow map is rasterized and sampled.
  final bool shadows;

  /// Multiplier on the GPU render-target resolution.
  final double renderScale;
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

  String get serializedName => name;

  static SceneQuality? parse(String? raw) {
    for (final q in values) {
      if (q.name == raw) return q;
    }
    return null;
  }

  /// Picks a preset from the display size, used until the player chooses one.
  static SceneQuality autoDetect() {
    final views = ui.PlatformDispatcher.instance.views;
    if (views.isEmpty) return SceneQuality.medium;
    final size = views.first.physicalSize;
    final longEdge = size.longestSide;
    return longEdge < 1700 ? SceneQuality.low : SceneQuality.medium;
  }
}

/// Process-wide current quality. Set at startup from the store and updated
/// from the settings screen.
class SceneQualitySettings {
  static final ValueNotifier<SceneQuality> current = ValueNotifier(
    SceneQuality.medium,
  );

  /// True when the player has not picked a level yet (automatic choice).
  static bool isAuto = true;

  static void init(SceneQuality? saved) {
    isAuto = saved == null;
    current.value = saved ?? SceneQuality.autoDetect();
  }

  static void set(SceneQuality value) {
    isAuto = false;
    current.value = value;
  }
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
