import 'scene_style.dart';

enum WeatherKind { day, night, rain, storm }

/// Lighting and atmosphere for one rendered frame.
class WeatherLight {
  static const transitionSeconds = 6.0;

  const WeatherLight({
    this.ambient = (1.0, 1.0, 1.0),
    this.sun = (SceneStyle.sunR, SceneStyle.sunG, SceneStyle.sunB),
    this.direct = 1,
    this.fog = 0,
    this.fogColor = 0xFFB0A087,
    this.sky,
    this.rain = 0,
    this.wind = 0,
    this.night = 0,
    this.storm = 0,
  });

  final (double, double, double) ambient;
  final (double, double, double) sun;
  final double direct;
  final double fog;
  final int fogColor;
  final List<int>? sky;
  final double rain;
  final double wind;
  final double night;
  final double storm;

  static WeatherLight of(WeatherKind kind) => switch (kind) {
    WeatherKind.day => const WeatherLight(),
    WeatherKind.night => const WeatherLight(
      ambient: (0.31, 0.42, 0.71),
      sun: (0.53, 0.68, 1.0),
      direct: 0.35,
      fog: 0.24,
      fogColor: 0xFF2A3D56,
      sky: [0xFF344C65, 0xFF1A304F, 0xFF101C36],
      night: 1,
    ),
    WeatherKind.rain => const WeatherLight(
      ambient: (0.76, 0.84, 0.90),
      sun: (0.73, 0.86, 0.95),
      direct: 0.39,
      fog: 0.55,
      fogColor: 0xFF859A9F,
      sky: [0xFF9EAEAD, 0xFF788D97, 0xFF536873],
      rain: 0.6,
      wind: 0.23,
    ),
    WeatherKind.storm => const WeatherLight(
      ambient: (0.45, 0.54, 0.67),
      sun: (0.63, 0.75, 0.93),
      direct: 0.23,
      fog: 0.74,
      fogColor: 0xFF677786,
      sky: [0xFF80909A, 0xFF48576A, 0xFF303A4C],
      rain: 1,
      wind: 0.84,
      storm: 1,
    ),
  };

  static WeatherLight blend(
    WeatherKind from,
    WeatherKind to,
    double progress,
    List<int> biomeSky,
  ) {
    final a = of(from);
    final b = of(to);
    if (from == to || progress >= 1) return b;
    final t = progress * progress * (3 - 2 * progress);
    double mix(double a, double b) => a + (b - a) * t;
    (double, double, double) mixRgb(
      (double, double, double) a,
      (double, double, double) b,
    ) => (mix(a.$1, b.$1), mix(a.$2, b.$2), mix(a.$3, b.$3));

    return WeatherLight(
      ambient: mixRgb(a.ambient, b.ambient),
      sun: mixRgb(a.sun, b.sun),
      direct: mix(a.direct, b.direct),
      fog: mix(a.fog, b.fog),
      fogColor: SceneStyle.blendArgb(a.fogColor, b.fogColor, t),
      sky: [
        for (var i = 0; i < biomeSky.length; i++)
          SceneStyle.blendArgb(
            (a.sky ?? biomeSky)[i],
            (b.sky ?? biomeSky)[i],
            t,
          ),
      ],
      rain: mix(a.rain, b.rain),
      wind: mix(a.wind, b.wind),
      night: mix(a.night, b.night),
      storm: mix(a.storm, b.storm),
    );
  }
}
