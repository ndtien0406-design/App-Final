// Time-of-day lighting core: one immutable [LightRig] per frame describes the
// sun/moon, sky gradient, haze and hemisphere light. See docs/lighting-contract.md.
import 'dart:math' as math;

import 'math3d.dart' show Vec3;
import 'scene_style.dart';
import 'weather.dart';

typedef Rgb = (double, double, double);

/// The dominant directional light: sun by day, moon by night.
class SunState {
  const SunState({
    required this.toSun,
    required this.color,
    required this.intensity,
    required this.elevationDeg,
  });

  /// Unit vector pointing FROM the scene TO the light.
  final Vec3 toSun;
  final Rgb color;
  final double intensity;
  final double elevationDeg;
}

/// Everything the renderer needs to light one frame.
class LightRig {
  const LightRig({
    required this.timeOfDay,
    required this.sun,
    required this.sky,
    required this.fogColor,
    required this.fog,
    required this.skyAmbient,
    required this.groundBounce,
    required this.warmth,
    required this.starAlpha,
    required this.rim,
    this.dust = 0,
    this.rain = 0,
    this.wind = 0,
    this.storm = 0,
    this.night = 0,
  });

  /// 0..24. 6 = sunrise, 12 = noon, 18 = sunset.
  final double timeOfDay;
  final SunState sun;

  /// ARGB `[zenith, middle, horizon]`.
  final List<int> sky;
  final int fogColor;
  final double fog;

  /// Hemisphere light: colour reaching up-facing surfaces from the sky.
  final Rgb skyAmbient;

  /// Hemisphere light: warm colour bounced up from the sand.
  final Rgb groundBounce;

  /// 0 cold .. 1 golden / orange (sunrise and sunset).
  final double warmth;
  final double starAlpha;

  /// Strength of the back-light edge glow.
  final double rim;

  /// Horizon dust haze 0..1 (extra low-altitude fog, glowing toward the sun).
  final double dust;
  final double rain;
  final double wind;
  final double storm;

  /// 0 day .. 1 full night.
  final double night;

  static const double dayLengthSecondsDefault = 360;

  /// Advances the clock; wraps at 24.
  static double advance(
    double timeOfDay,
    double dtSeconds, {
    double dayLengthSeconds = dayLengthSecondsDefault,
  }) => _wrap(timeOfDay + dtSeconds * 24.0 / dayLengthSeconds);

  /// Sun elevation in degrees for a clock time (negative = below horizon).
  static double sunElevationDeg(double timeOfDay) {
    final s = math.sin(math.pi * (_wrap(timeOfDay) - 6) / 12);
    return _maxElevation * s.sign * math.pow(s.abs(), 1.25).toDouble();
  }

  static const double _maxElevation = 64;
  // Azimuth of the noon sun, matching the legacy fixed light (-0.24, _, 0.72).
  static final double _noonAzimuthDeg = math.atan2(-0.24, 0.72) * 180 / math.pi;

  static double _wrap(double t) {
    final m = t % 24.0;
    return m < 0 ? m + 24.0 : m;
  }

  static double _smooth(double e0, double e1, double x) {
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static double _mix(double a, double b, double t) => a + (b - a) * t;

  static Rgb _mixRgb(Rgb a, Rgb b, double t) =>
      (_mix(a.$1, b.$1, t), _mix(a.$2, b.$2, t), _mix(a.$3, b.$3, t));

  /// Minimum luminance of the hemisphere light (hue preserved).
  static const double minSkyAmbient = 0.46;
  static const double minGroundBounce = 0.29;

  static Rgb _lift(Rgb c, double minLum) {
    final lum = 0.3 * c.$1 + 0.59 * c.$2 + 0.11 * c.$3;
    return lum >= minLum ? c : _scaleRgb(c, minLum / math.max(lum, 1e-3));
  }

  static Rgb _scaleRgb(Rgb a, double s) => (a.$1 * s, a.$2 * s, a.$3 * s);

  static int _scaleArgb(int c, double s) {
    int ch(int shift) => (((c >> shift) & 0xFF) * s).round().clamp(0, 255);
    return 0xFF000000 | (ch(16) << 16) | (ch(8) << 8) | ch(0);
  }

  /// Lighting at a clock time and weather. [biomeSky] is the clear daytime
  /// gradient of the level; it tints the day frames only.
  /// [sunAzimuthOffsetDeg] rotates the sun's path around the scene.
  ///
  /// [WeatherKind.night] always renders night lighting whatever the clock says
  /// (blend two rigs with [lerp] to fade into it).
  static LightRig at({
    required double timeOfDay,
    required WeatherKind weather,
    required List<int> biomeSky,
    double sunAzimuthOffsetDeg = 0,
    bool clockDriven = false,
    bool clearDaylight = false,
  }) {
    var t = _wrap(timeOfDay);
    // With [clockDriven] the caller owns the clock (see [AutoDayClock]) and
    // [WeatherKind.night] is plain clear sky: darkness comes from the hour.
    final forceNight = weather == WeatherKind.night && !clockDriven;
    if (forceNight && t > 4.8 && t < 19.8) t = 22.0;
    final profile = WeatherLight.of(weather);
    final overcast = switch (weather) {
      WeatherKind.rain => 0.85,
      WeatherKind.storm => 0.92,
      _ => 0.0,
    };

    final k = _sample(t);
    var sky = [
      for (var i = 0; i < 3; i++)
        SceneStyle.blendArgb(k.sky[i], biomeSky[i], k.biome),
    ];

    final elev = sunElevationDeg(t);
    final az =
        (_noonAzimuthDeg + sunAzimuthOffsetDeg + (12 - t) * 15) * math.pi / 180;
    final er = elev * math.pi / 180;
    final ce = math.cos(er);
    var dir = Vec3(math.sin(az) * ce, math.sin(er), math.cos(az) * ce);
    // Below -3 degrees the moon takes over; intensity dips to zero at the
    // hand-over so the direction flip is invisible.
    final moon = elev < -3;
    if (moon) dir = dir * -1;
    final dip = elev < 0 && elev > -6 ? _smooth(0, 3, (elev + 3).abs()) : 1.0;
    final dayLevel = _smooth(-8, 14, elev);

    var sunColor = k.sunColor;
    // A high sun would clip sand to neon yellow: compress it toward noon.
    var intensity = k.sunI * dip * (1 - 0.4 * _smooth(20, 64, elev));
    var skyAmb = k.skyAmb;
    var ground = k.ground;
    var fog = k.fog;
    var fogColor = k.fogColor;
    var warmth = k.warmth;
    var stars = k.stars;
    var rim = k.rim;
    var dust = k.dust;

    if (overcast > 0) {
      final o = overcast;
      final bright = _mix(0.55, 1.0, dayLevel);
      // Moonlight is dimmed less than sunlight so storm nights stay readable.
      intensity *= 1 - (0.47 + 0.25 * dayLevel) * o;
      sunColor = _mixRgb(sunColor, (0.78, 0.86, 0.95), 0.6 * o);
      final grey = _scaleRgb(profile.ambient, 0.86 * bright);
      skyAmb = _mixRgb(skyAmb, grey, 0.65 * o * dayLevel + 0.2 * o);
      ground = _mixRgb(ground, _scaleRgb(grey, 0.8), 0.5 * o);
      final ws = profile.sky!;
      sky = [
        for (var i = 0; i < 3; i++)
          SceneStyle.blendArgb(sky[i], _scaleArgb(ws[i], bright), 0.9 * o),
      ];
      fog = _mix(fog, math.min(profile.fog, 0.58), o);
      fogColor = SceneStyle.blendArgb(
        fogColor,
        _scaleArgb(profile.fogColor, bright),
        0.85 * o,
      );
      warmth *= 1 - 0.8 * o;
      stars *= 1 - o;
      rim *= 1 - 0.7 * o;
      dust *= 1 - o;
    }
    if (clearDaylight && weather == WeatherKind.day) {
      sky = [
        for (var i = 0; i < 3; i++)
          SceneStyle.blendArgb(sky[i], biomeSky[i], 0.78),
      ];
      fogColor = SceneStyle.blendArgb(fogColor, sky[1], 0.70);
      fog *= 0.58;
      dust *= 0.30;
      warmth *= 0.55;
      sunColor = _mixRgb(sunColor, (1.0, 0.97, 0.90), 0.55);
      intensity *= 0.94;
      skyAmb = _scaleRgb(skyAmb, 0.93);
      ground = _scaleRgb(ground, 0.88);
    }
    // Readability floor: nights and storms stay legible, still blue.
    skyAmb = _lift(skyAmb, minSkyAmbient);
    ground = _lift(ground, minGroundBounce);

    return LightRig(
      timeOfDay: t,
      sun: SunState(
        toSun: dir,
        color: sunColor,
        intensity: intensity,
        elevationDeg: math.asin(dir.y.clamp(-1.0, 1.0)) * 180 / math.pi,
      ),
      sky: sky,
      fogColor: fogColor,
      fog: fog,
      skyAmbient: skyAmb,
      groundBounce: ground,
      warmth: warmth,
      starAlpha: stars,
      rim: rim,
      dust: dust,
      rain: profile.rain,
      wind: profile.wind,
      storm: profile.storm,
      night: forceNight
          ? 1.0
          : _smooth(0, 1, 1 - dayLevel * 1.4).clamp(0.0, 1.0),
    );
  }

  /// Blend two rigs; `t` 0..1 (not eased: ease it yourself if needed).
  static LightRig lerp(LightRig a, LightRig b, double t) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    final ad = a.sun.toSun, bd = b.sun.toSun;
    final d = Vec3.mix(ad, bd, t).normalized();
    var dt = b.timeOfDay - a.timeOfDay;
    if (dt > 12) dt -= 24;
    if (dt < -12) dt += 24;
    return LightRig(
      timeOfDay: _wrap(a.timeOfDay + dt * t),
      sun: SunState(
        toSun: d,
        color: _mixRgb(a.sun.color, b.sun.color, t),
        intensity: _mix(a.sun.intensity, b.sun.intensity, t),
        elevationDeg: math.asin(d.y.clamp(-1.0, 1.0)) * 180 / math.pi,
      ),
      sky: [
        for (var i = 0; i < 3; i++) SceneStyle.blendArgb(a.sky[i], b.sky[i], t),
      ],
      fogColor: SceneStyle.blendArgb(a.fogColor, b.fogColor, t),
      fog: _mix(a.fog, b.fog, t),
      skyAmbient: _mixRgb(a.skyAmbient, b.skyAmbient, t),
      groundBounce: _mixRgb(a.groundBounce, b.groundBounce, t),
      warmth: _mix(a.warmth, b.warmth, t),
      starAlpha: _mix(a.starAlpha, b.starAlpha, t),
      rim: _mix(a.rim, b.rim, t),
      dust: _mix(a.dust, b.dust, t),
      rain: _mix(a.rain, b.rain, t),
      wind: _mix(a.wind, b.wind, t),
      storm: _mix(a.storm, b.storm, t),
      night: _mix(a.night, b.night, t),
    );
  }

  /// Legacy view of this rig for code that still reads [WeatherLight].
  WeatherLight toWeatherLight() {
    // Legacy shading used 0.56 + 0.30 * hemisphere, i.e. about 0.71 average.
    Rgb legacyAmbient() => (
      (skyAmbient.$1 + groundBounce.$1) * 0.5 / 0.71,
      (skyAmbient.$2 + groundBounce.$2) * 0.5 / 0.71,
      (skyAmbient.$3 + groundBounce.$3) * 0.5 / 0.71,
    );
    return WeatherLight(
      ambient: legacyAmbient(),
      sun: sun.color,
      direct: sun.intensity,
      fog: fog,
      fogColor: fogColor,
      sky: sky,
      rain: rain,
      wind: wind,
      night: night,
      storm: storm,
    );
  }

  // ---- keyframes -------------------------------------------------------

  static _Key _sample(double t) {
    var i = 0;
    while (i < _keys.length - 2 && t >= _keys[i + 1].t) {
      i++;
    }
    final a = _keys[i], b = _keys[i + 1];
    final u = _smooth(a.t, b.t, t);
    return _Key.blend(a, b, u);
  }

  /// Clock time of the keyframes, exposed so UI / tests can jump to moments.
  static const double dawn = 5.5;
  static const double sunrise = 6.2;
  static const double crispMorning = 6.9;
  static const double earlyMorning = 7.5;
  static const double morning = 10;
  static const double noon = 12;
  static const double afternoon = 15;
  static const double goldenHour = 16.5;
  static const double sunsetGlow = 17.4;
  static const double sunsetPeak = 18.0;
  static const double dusk = 18.6;
  static const double night0 = 21;

  static const _night = _Key(
    t: 0,
    sunColor: (0.52, 0.70, 1.0),
    sunI: 0.85,
    sky: [0xFF0E1B44, 0xFF1D3466, 0xFF34508A],
    biome: 0,
    skyAmb: (0.32, 0.50, 0.90),
    ground: (0.20, 0.32, 0.58),
    fogColor: 0xFF2A4068,
    fog: 0.22,
    warmth: 0,
    stars: 1,
    rim: 0.55,
    dust: 0,
  );

  static const List<_Key> _keys = [
    _night,
    _Key(
      t: 4.6,
      sunColor: (0.58, 0.70, 1.0),
      sunI: 0.50,
      sky: [0xFF111C48, 0xFF2A3C6C, 0xFF4F5E86],
      biome: 0,
      skyAmb: (0.40, 0.50, 0.80),
      ground: (0.32, 0.32, 0.46),
      fogColor: 0xFF3A4668,
      fog: 0.26,
      warmth: 0.05,
      stars: 0.8,
      rim: 0.6,
      dust: 0.1,
    ),
    // Dawn: cold pink-orange.
    _Key(
      t: dawn,
      sunColor: (0.98, 0.58, 0.52),
      sunI: 0.55,
      sky: [0xFF3A4C84, 0xFFB886A0, 0xFFF2A584],
      biome: 0.1,
      skyAmb: (0.50, 0.52, 0.76),
      ground: (0.56, 0.42, 0.42),
      fogColor: 0xFFD9A090,
      fog: 0.34,
      warmth: 0.55,
      stars: 0.2,
      rim: 0.95,
      dust: 0.3,
    ),
    _Key(
      t: sunrise,
      sunColor: (1.0, 0.66, 0.40),
      sunI: 0.9,
      sky: [0xFF4D78B0, 0xFFE8A890, 0xFFFFC080],
      biome: 0.2,
      skyAmb: (0.62, 0.66, 0.84),
      ground: (0.66, 0.50, 0.38),
      fogColor: 0xFFEDB48E,
      fog: 0.32,
      warmth: 0.8,
      stars: 0,
      rim: 1.0,
      dust: 0.4,
    ),
    // Crisp early morning: low pale-gold sun from the east, azure sky with a
    // pink horizon, cool blue shadows, light mist hugging the river.
    _Key(
      t: crispMorning,
      sunColor: (1.0, 0.82, 0.60),
      sunI: 1.0,
      sky: [0xFF5C9AD2, 0xFFA6CCE2, 0xFFFFD2BA],
      biome: 0.3,
      skyAmb: (0.64, 0.74, 0.92),
      ground: (0.66, 0.54, 0.46),
      fogColor: 0xFFEBD8D2,
      fog: 0.34,
      warmth: 0.45,
      stars: 0,
      rim: 0.8,
      dust: 0.5,
    ),
    _Key(
      t: earlyMorning,
      sunColor: (1.0, 0.82, 0.62),
      sunI: 1.0,
      sky: [0xFF4C86BC, 0xFF9EC0CC, 0xFFF0D2A8],
      biome: 0.5,
      skyAmb: (0.74, 0.80, 0.92),
      ground: (0.62, 0.52, 0.40),
      fogColor: 0xFFE0C49C,
      fog: 0.22,
      warmth: 0.35,
      stars: 0,
      rim: 0.7,
      dust: 0.25,
    ),
    _Key(
      t: morning,
      sunColor: (1.0, 0.90, 0.74),
      sunI: 1.05,
      sky: [0xFF3F84B8, 0xFF8DB8C6, 0xFFE6D3AE],
      biome: 0.85,
      skyAmb: (0.78, 0.83, 0.93),
      ground: (0.60, 0.52, 0.42),
      fogColor: 0xFFD9C29B,
      fog: 0.16,
      warmth: 0.12,
      stars: 0,
      rim: 0.45,
      dust: 0.2,
    ),
    // Noon: harsh, high, slightly bleached.
    _Key(
      t: noon,
      sunColor: (1.0, 0.95, 0.84),
      sunI: 1.15,
      sky: [0xFF2F78B8, 0xFF7FB0C8, 0xFFE0D2B0],
      biome: 1,
      skyAmb: (0.72, 0.77, 0.87),
      ground: (0.58, 0.50, 0.40),
      fogColor: 0xFFDCC8A0,
      fog: 0.14,
      warmth: 0,
      stars: 0,
      rim: 0.35,
      dust: 0.35,
    ),
    _Key(
      t: afternoon,
      sunColor: (1.0, 0.84, 0.54),
      sunI: 1.25,
      sky: [0xFF3A80B8, 0xFF86B4C6, 0xFFE8D0A6],
      biome: 0.85,
      skyAmb: (0.78, 0.82, 0.92),
      ground: (0.62, 0.52, 0.40),
      fogColor: 0xFFDEC59A,
      fog: 0.16,
      warmth: 0.32,
      stars: 0,
      rim: 0.5,
      dust: 0.3,
    ),
    // Golden afternoon.
    _Key(
      t: goldenHour,
      sunColor: (1.0, 0.78, 0.46),
      sunI: 1.1,
      sky: [0xFF4A82B0, 0xFFC8B896, 0xFFF5C98A],
      biome: 0.3,
      skyAmb: (0.80, 0.80, 0.88),
      ground: (0.68, 0.52, 0.36),
      fogColor: 0xFFE8BC84,
      fog: 0.24,
      warmth: 0.6,
      stars: 0,
      rim: 0.95,
      dust: 0.45,
    ),
    _Key(
      t: sunsetGlow,
      sunColor: (1.0, 0.52, 0.20),
      sunI: 1.2,
      sky: [0xFF4A4E88, 0xFFE0705A, 0xFFFFA23C],
      biome: 0,
      skyAmb: (0.62, 0.56, 0.76),
      ground: (0.74, 0.44, 0.28),
      fogColor: 0xFFF08A4A,
      fog: 0.36,
      warmth: 1,
      stars: 0,
      rim: 1.3,
      dust: 0.6,
    ),
    // Sunset peak: the red-orange blaze.
    _Key(
      t: sunsetPeak,
      sunColor: (1.0, 0.38, 0.10),
      sunI: 0.95,
      sky: [0xFF3A3470, 0xFFD0485A, 0xFFFF7A28],
      biome: 0,
      skyAmb: (0.52, 0.44, 0.72),
      ground: (0.64, 0.34, 0.22),
      fogColor: 0xFFE06A3A,
      fog: 0.42,
      warmth: 1,
      stars: 0,
      rim: 1.5,
      dust: 0.7,
    ),
    // Blue-violet twilight.
    _Key(
      t: dusk,
      sunColor: (0.55, 0.45, 0.85),
      sunI: 0.14,
      sky: [0xFF1E2358, 0xFF5A4388, 0xFFC0587A],
      biome: 0,
      skyAmb: (0.36, 0.38, 0.68),
      ground: (0.34, 0.26, 0.34),
      fogColor: 0xFF6A4A7C,
      fog: 0.34,
      warmth: 0.35,
      stars: 0.3,
      rim: 0.9,
      dust: 0.3,
    ),
    _Key(
      t: 19.6,
      sunColor: (0.50, 0.62, 1.0),
      sunI: 0.50,
      sky: [0xFF16235A, 0xFF30407A, 0xFF58548A],
      biome: 0,
      skyAmb: (0.40, 0.50, 0.82),
      ground: (0.30, 0.33, 0.48),
      fogColor: 0xFF34416A,
      fog: 0.26,
      warmth: 0,
      stars: 0.85,
      rim: 0.6,
      dust: 0.05,
    ),
    _Key(
      t: night0,
      sunColor: (0.52, 0.70, 1.0),
      sunI: 0.85,
      sky: [0xFF0E1B44, 0xFF1D3466, 0xFF34508A],
      biome: 0,
      skyAmb: (0.32, 0.50, 0.90),
      ground: (0.20, 0.32, 0.58),
      fogColor: 0xFF2A4068,
      fog: 0.22,
      warmth: 0,
      stars: 1,
      rim: 0.55,
      dust: 0,
    ),
    _Key(
      t: 24,
      sunColor: (0.52, 0.70, 1.0),
      sunI: 0.85,
      sky: [0xFF0E1B44, 0xFF1D3466, 0xFF34508A],
      biome: 0,
      skyAmb: (0.32, 0.50, 0.90),
      ground: (0.20, 0.32, 0.58),
      fogColor: 0xFF2A4068,
      fog: 0.22,
      warmth: 0,
      stars: 1,
      rim: 0.55,
      dust: 0,
    ),
  ];
}

class _Key {
  const _Key({
    required this.t,
    required this.sunColor,
    required this.sunI,
    required this.sky,
    required this.biome,
    required this.skyAmb,
    required this.ground,
    required this.fogColor,
    required this.fog,
    required this.warmth,
    required this.stars,
    required this.rim,
    required this.dust,
  });

  final double t;
  final Rgb sunColor;
  final double sunI;
  final List<int> sky;
  final double biome;
  final Rgb skyAmb;
  final Rgb ground;
  final int fogColor;
  final double fog;
  final double warmth;
  final double stars;
  final double rim;
  final double dust;

  static _Key blend(_Key a, _Key b, double u) {
    double m(double x, double y) => x + (y - x) * u;
    Rgb c(Rgb x, Rgb y) => (m(x.$1, y.$1), m(x.$2, y.$2), m(x.$3, y.$3));
    return _Key(
      t: m(a.t, b.t),
      sunColor: c(a.sunColor, b.sunColor),
      sunI: m(a.sunI, b.sunI),
      sky: [
        for (var i = 0; i < 3; i++) SceneStyle.blendArgb(a.sky[i], b.sky[i], u),
      ],
      biome: m(a.biome, b.biome),
      skyAmb: c(a.skyAmb, b.skyAmb),
      ground: c(a.ground, b.ground),
      fogColor: SceneStyle.blendArgb(a.fogColor, b.fogColor, u),
      fog: m(a.fog, b.fog),
      warmth: m(a.warmth, b.warmth),
      stars: m(a.stars, b.stars),
      rim: m(a.rim, b.rim),
      dust: m(a.dust, b.dust),
    );
  }
}

/// Auto-mode day clock that follows the weather cycle: a clear day plays a
/// slow arc from early morning toward afternoon, then a switch to night runs
/// the hour through sunset (slowed at the blaze), blue-violet twilight and into
/// night; night back to day runs through dawn. Rain and storm keep daylight.
/// Time is compressed (about 45 s from morning to night).
class AutoDayClock {
  AutoDayClock({required double startHour})
    : _h = startHour,
      _anchor = startHour;

  static const double baseSpeed =
      0.5; // clock hours per second while travelling
  static const double creepSpeed = 0.03; // slow drift while a phase lasts
  static const double nightHour = 22.0;
  static const double dawnHour = 6.8;

  double _h;
  double _anchor;
  double _phaseAt = 0;
  double _last = -1;
  WeatherKind? _kind;

  /// Current hour, wrapped to 0..24.
  double get hour => LightRig._wrap(_h);

  static bool _nighty(double h) {
    final w = LightRig._wrap(h);
    return w >= 19.5 || w < 5;
  }

  /// Travel speed (hours per second) at an hour: dawn and sunset are slowed.
  static double speedAt(double h) {
    final w = LightRig._wrap(h);
    if (w >= 17.2 && w <= 18.8) return 0.13;
    if (w >= 5.2 && w <= 6.6) return 0.2;
    return baseSpeed;
  }

  /// Advances to scene clock [clock] (seconds). Safe to call repeatedly with
  /// the same clock.
  void update(double clock, WeatherKind kind) {
    if (_last < 0) {
      _last = clock;
      _phaseAt = clock;
      _kind = kind;
    }
    final dt = (clock - _last).clamp(0.0, 1.5);
    _last = clock;
    if (kind != _kind) {
      _kind = kind;
      _phaseAt = clock;
      if (kind != WeatherKind.night) {
        _anchor = _nighty(_h) ? dawnHour : LightRig._wrap(_h);
      }
    }
    final base = (_h / 24).floorToDouble() * 24;
    double target;
    if (kind == WeatherKind.night) {
      final w = LightRig._wrap(_h);
      if (w >= 19.5 && w < nightHour) {
        target = _h - w + nightHour; // still twilight: keep going
      } else if (_nighty(_h)) {
        target = _h; // already night: hold
      } else {
        target = base + nightHour;
        if (target < _h - 4) target += 24;
      }
    } else {
      final drift = _anchor < 16
          ? math.min(_anchor + creepSpeed * (clock - _phaseAt), 16.0)
          : _anchor;
      target = base + drift;
      if (target < _h - 4) target += 24;
    }
    final diff = target - _h;
    if (diff.abs() < 1e-6 || dt <= 0) return;
    final ease = (diff.abs() / 1.0).clamp(0.15, 1.0);
    final step = math.min(diff.abs(), speedAt(_h) * dt * ease + 1e-9);
    _h += diff.sign * step;
  }
}
