// Quarry rendering, camera controls, and construction markers.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import '../core/models.dart';
import '../data/audio_service.dart';
import '../dev/perf_stage.dart';
import 'depth_rasterizer.dart';
import 'directional_shadows.dart';
import 'quality.dart';
import 'effects.dart';
import 'ambient_life.dart';
import 'build_camera.dart';
import 'glb_loader.dart';
import 'lighting.dart';
import 'math3d.dart';
import 'mesh_data.dart';
import 'parts_gen.dart';
import 'vehicle_models.dart';
import 'vehicle_park.dart';
import 'vehicle_render.dart';
import 'scene_style.dart';
import 'scenery.dart';
import 'side_view.dart';
import 'cloud_field.dart';
import 'frame_governor.dart';
import 'sky_postfx.dart';
import 'terrain_gen.dart';
import 'weather.dart';
import 'weather_effects.dart';

class Ghost {
  const Ghost({required this.from, this.to, this.cursor, required this.valid});

  final Anchor from;
  final Anchor? to;
  final Offset? cursor;
  final bool valid;
}

class BuildMarks {
  const BuildMarks({
    this.guide,
    this.selected,
    this.hovered,
    this.warningJoints = const {},
    this.warningBeams = const {},
    this.moving,
    this.cursor,
    this.revealAnchors = const {},
    this.hideIdleAnchors = false,
  });

  /// Ẩn neo cố định chưa nối thanh nào (chỉ dùng khi neo tự do trên địa hình
  /// được bật). Mặc định false: neo cố định hiện thường trực.
  final bool hideIdleAnchors;

  /// Neo cố định chưa nối thanh nào vẫn được vẽ (nút "Gợi ý", hướng dẫn).
  /// Mặc định rỗng: trạng thái nghỉ chỉ có cảnh, lưới mờ và cầu đã xây.
  final Set<String> revealAnchors;
  final Beam? guide;
  final String? selected;
  final String? hovered;
  final Set<String> warningJoints;
  final Set<String> warningBeams;
  final String? moving;
  final Offset? cursor;
}

enum CameraMode { overview, follow, driver }

/// The build view looks straight along -Z (no pitch, no yaw): the image plane
/// is exactly the plane of the bridge (z = 0), so the lattice, the anchors and
/// the beams all line up with the screen axes.
const double _kEditMarkZ = 75.0;
const double _kEyeDistance = 90.0;

/// World units kept in front of the build zone before the near clip plane
/// (tilted build view).
const double _kNearMargin = 18.0;
const double _kHudTop = 0.17;
const double _kHudBottom = 0.20;
const int _kGlints = 12;
const double _kSunAzimuth = 0.0;

/// Unit vector from the bridge plane towards the build camera (0,0,1 in the
/// flat view). Set at the start of every paint.
Vec3 _markEye = const Vec3(0, 0, 1);

/// Where construction marks are drawn: the point (x, y) of the bridge plane
/// pushed towards the camera along the view direction. The camera is
/// orthographic, so the push changes only the depth (the marks sit in front of
/// the whole scene), never the screen position.
Vec3 _markPosition(double x, double y) => Vec3(
  x + _markEye.x * _kEditMarkZ,
  y + _markEye.y * _kEditMarkZ,
  _markEye.z * _kEditMarkZ,
);

/// Orthographic view of the bridge plane. [halfW]/[halfH] frame the edit area
/// (zoom 1, no pan, 2D); the optional [camera] adds the player's pinch-zoom,
/// drag and view angle (yaw / pitch) on top:
/// `screen = centre + (base - centre) * zoom + pan`, where `base` comes from
/// projecting the world point on the camera's right / up axes. In the default
/// 2D angle this is exactly the flat side view; when tilted, [unproject]
/// intersects the camera ray with the bridge plane (z = 0).
class EditView {
  EditView(SceneGrid grid, this.size, {this.camera}) {
    final aspect = size.width / math.max(1.0, size.height);
    final low = grid.editBottom;
    final high = grid.editTop;
    final wide = math.max(grid.editLeft.abs(), grid.editRight.abs()) + 2.4;
    halfH = math.max(
      3.2,
      math.max(
        (high - low + 0.6) / (2 * (1 - _kHudTop - _kHudBottom)),
        wide / aspect,
      ),
    );
    halfW = halfH * aspect;
    lookY = (low + high) / 2 + (_kHudTop - _kHudBottom) * halfH;
    camera?.attach(size);
  }

  final Size size;
  final BuildCameraController? camera;
  late final double halfH;
  late final double halfW;
  late final double lookY;

  double get zoom => camera?.zoom ?? 1.0;
  Offset get pan => camera?.pan ?? Offset.zero;
  double get yaw => camera?.yaw ?? 0.0;
  double get pitch => camera?.pitch ?? 0.0;
  double get tilt => math.max(yaw.abs(), pitch.abs());
  late final ViewAxes axes = camera?.axes ?? ViewAxes(0, 0);

  /// Pixels per world unit at zoom 1.
  double get basePixelsPerUnit => size.height / (2 * halfH);

  Offset _base(double x, double y, double z) {
    final a = axes;
    final dy = y - lookY;
    final ppu = basePixelsPerUnit;
    return Offset(
      size.width / 2 + (a.rx * x + a.rz * z) * ppu,
      size.height / 2 - (a.ux * x + a.uy * dy + a.uz * z) * ppu,
    );
  }

  /// Screen position (px) of the point (x, y) of the bridge plane.
  Offset toScreen(double x, double y) => project(Vec3(x, y, 0));

  /// Screen position (px) of any world point.
  Offset project(Vec3 p) {
    final b = _base(p.x, p.y, p.z);
    final c = camera;
    return c == null ? b : c.apply(b);
  }

  /// Point of the bridge plane (z = 0) under the screen position [p].
  (double, double) toWorld(Offset p) {
    final c = camera;
    final b = c == null ? p : c.invert(p);
    final ppu = basePixelsPerUnit;
    final sx = (b.dx - size.width / 2) / ppu;
    final su = -(b.dy - size.height / 2) / ppu;
    final a = axes;
    // P = T0 + sx*r + su*u + t*e with P.z = 0.
    final t = -(sx * a.rz + su * a.uz) / a.ez;
    return (sx * a.rx + su * a.ux + t * a.ex, lookY + su * a.uy + t * a.ey);
  }

  /// Inverse of [project] on the bridge plane.
  (double, double) unproject(Offset p) => toWorld(p);

  /// Fills [out] with the *virtual perspective camera* the world-space clouds
  /// are projected with while the flat / tilted orthographic build camera is
  /// active. Same target (pan folded in), same yaw; the pitch is attenuated
  /// because the sky is far away. The pan therefore moves a cloud by
  /// `focal / depth` times as much as it moves the bridge plane: near clouds
  /// slide, far clouds hardly move. [horizonY] is the screen y of the drawn
  /// horizon.
  void cloudCamera(CloudCamera out, double horizonY) {
    final z = zoom;
    final ppu = basePixelsPerUnit * z;
    final panR = -pan.dx / ppu;
    final panU = pan.dy / ppu;
    final a = axes;
    final sp = pitch * 0.34;
    final cp = math.cos(sp), sn = math.sin(sp);
    final sy = math.sin(yaw), cyw = math.cos(yaw);
    // Zooming dollies in: the bridge plane grows by `z`, the sky by less.
    final focal =
        size.height *
        0.5 /
        math.tan(20 * math.pi / 180) *
        (1.0 + (z - 1.0) * 0.45);
    // The virtual eye sits a little in front of the target (as the real
    // camera does), so orbiting the view also slides near clouds past far
    // ones.
    const back = 16.0;
    out
      ..setLook(
        panR * a.rx + panU * a.ux + back * sy * cp,
        lookY + panU * a.uy + back * sn,
        panR * a.rz + panU * a.uz + back * cyw * cp,
        -sy * cp,
        -sn,
        -cyw * cp,
      )
      ..focal = focal
      ..cx = size.width / 2
      ..cy = horizonY + focal * math.tan(sp);
  }
}

class SceneCacheEntry {
  SceneCacheEntry(this.grid, this.terrain, this.props);
  final SceneGrid grid;
  final TerrainData terrain;
  final PropsData props;
  final shadows = DirectionalShadows();
  late final side = SideDecorSet(grid, terrain);
  late final scenery = SceneryData(grid, props);

  /// Light sources taken from the emissive prop meshes (computed once).
  late final List<GlowPoint> glows = [
    ..._collectGlows(props.townLit),
    ..._collectGlows(props.lit),
    ..._collectGlows(scenery.lit),
  ];
}

/// One cluster of glowing triangles: a window, lantern, torch or campfire.
class GlowPoint {
  GlowPoint(
    this.x,
    this.y,
    this.z,
    this.radius,
    this.strength,
    this.fire, [
    this.tint = 0,
  ]);
  final double x, y, z, radius, strength;
  final bool fire;

  /// 0 warm lamp, 1 red, 2 green, 3 cold white, 4 amber (see [SceneryGlow]).
  final int tint;
}

List<GlowPoint> _collectGlows(MeshData m) {
  final emissive = m.triEmissive;
  if (emissive == null || m.triCount == 0) return const [];
  final pos = m.positions;
  final sums = <int, List<double>>{};
  for (var t = 0; t < m.triCount; t++) {
    final e = emissive[t];
    if (e < 0.5) continue;
    final b = t * 9;
    final cx = (pos[b] + pos[b + 3] + pos[b + 6]) / 3;
    final cy = (pos[b + 1] + pos[b + 4] + pos[b + 7]) / 3;
    final cz = (pos[b + 2] + pos[b + 5] + pos[b + 8]) / 3;
    final fire = e >= 0.95;
    final cell = fire ? 1.2 : 0.7;
    final key = Object.hash(
      (cx / cell).floor(),
      (cy / cell).floor(),
      (cz / cell).floor(),
      fire,
    );
    final acc = sums.putIfAbsent(key, () => [0, 0, 0, 0, fire ? 1 : 0, 0]);
    acc[0] += cx;
    acc[1] += cy;
    acc[2] += cz;
    acc[3] += 1;
    if (e > acc[5]) acc[5] = e;
  }
  return [
    for (final a in sums.values)
      GlowPoint(
        a[0] / a[3],
        a[1] / a[3],
        a[2] / a[3],
        a[4] > 0 ? 2.4 : 1.15,
        a[5],
        a[4] > 0,
      ),
  ];
}

class SceneCache {
  SceneCache._();
  static final Map<Level, SceneCacheEntry> _entries = {};

  static SceneCacheEntry get(Level level) {
    return _entries.putIfAbsent(level, () {
      final g = SceneGrid(level);
      final t = buildTerrainData(g);
      final p = buildPropsData(g);
      if (_entries.length > 4) {
        _entries.remove(_entries.keys.first);
      }
      return SceneCacheEntry(g, t, p);
    });
  }
}

double _rideHeight(VehicleType type) => switch (type) {
  VehicleType.sports => 0.37,
  VehicleType.suv => 0.42,
  VehicleType.delivery => 0.44,
  VehicleType.truck => 0.46,
  VehicleType.firetruck => 0.47,
};

double _mix(double a, double b, double t) => a + (b - a) * t;

int _argbOf((double, double, double) c) =>
    0xFF000000 |
    ((c.$1 * 255).round().clamp(0, 255) << 16) |
    ((c.$2 * 255).round().clamp(0, 255) << 8) |
    (c.$3 * 255).round().clamp(0, 255);

double _smooth01(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _wrapAngle(double a) =>
    ((a + math.pi) % (2 * math.pi) + 2 * math.pi) % (2 * math.pi) - math.pi;

/// Screen height fraction of the horizon line for the sky painter.
double _horizonFraction(Camera3D cam) {
  if (cam.isOrtho) return 0.56;
  final hl = math.sqrt(cam.fx * cam.fx + cam.fz * cam.fz);
  if (hl < 1e-4) return 0.5;
  final v = (cam.fx * cam.ux + cam.fz * cam.uz) / (hl * hl * cam.tanHalfFovY);
  return ((1 - v) / 2).clamp(0.15, 0.9);
}

class QuarrySceneWidget extends StatefulWidget {
  const QuarrySceneWidget({
    super.key,
    required this.level,
    required this.beams,
    this.frame,
    required this.orbit,
    this.ghost,
    required this.onAnchorsProjected,
    this.cameraMode = CameraMode.overview,
    this.buildMarks,
    this.showcase = false,
    this.freeJoints = const [],
    this.gridPoints = const [],
    this.arriving = false,
    this.readFrame,
    this.liveRun = false,
    this.routeBeamIds = const {},
    this.weather = WeatherKind.day,
    this.buildCamera,
  });

  final Level level;
  final List<Beam> beams;
  final SimFrame? frame;
  final bool orbit;
  final Ghost? ghost;
  final ValueChanged<Map<String, Offset>> onAnchorsProjected;
  final CameraMode cameraMode;
  final BuildMarks? buildMarks;
  final bool showcase;
  final List<Anchor> freeJoints;
  final List<Anchor> gridPoints;
  final bool arriving;
  final SimFrame? Function()? readFrame;
  final bool liveRun;
  final Set<String> routeBeamIds;
  final WeatherKind weather;

  /// Zoom / pan of the flat build view (optional).
  final BuildCameraController? buildCamera;

  @override
  State<QuarrySceneWidget> createState() => _QuarrySceneWidgetState();
}

class _QuarrySceneWidgetState extends State<QuarrySceneWidget>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final SoftwareRenderer3D _renderer = SoftwareRenderer3D();
  final Camera3D _camera = Camera3D()
    ..setSunDirection(SceneStyle.sunX, SceneStyle.sunY, SceneStyle.sunZ);
  SceneEffects _effects = _makeEffects();
  final _sky = SkyPainter();
  final _cloudBuild = CloudCamera();
  final _cloudRun = CloudCamera();
  final _cloudMix = CloudCamera();
  final _postFx = PostFx()
    ..grain = false
    ..bloom = false
    ..flare = false;
  final _ambient = AmbientLife();
  LightRig? _rig;
  WeatherLight _rigLight = const WeatherLight();
  int _rigKey = 0;
  double _ambientClock = -1;
  final List<ui.Paint> _glowPaints = [];
  final _weatherEffects = WeatherEffects();
  late WeatherKind _wx = _initialWeather();
  late WeatherKind _previousWeather = _wx;
  double _weatherChangedAt = 0;
  // True once the shared weather cycle moved on after this level was entered:
  // from then on the cycle wins over the level's own hint (storm levels keep
  // their storm).
  bool _cycleMoved = false;
  bool _reduceWeatherMotion = false;

  static SceneEffects _makeEffects() => SceneEffects()
    ..drawBirds = false
    ..drawClouds = false;

  static const String _pinnedWeather = String.fromEnvironment('XC_WEATHER');

  /// Weather suggested by the level (`Level.weather`), if any.
  static WeatherKind? _hintOf(Level l) {
    final name = l.weather;
    if (name == null) return null;
    for (final k in WeatherKind.values) {
      if (k.name == name) return k;
    }
    return null;
  }

  WeatherKind _initialWeather() => _resolveWeather(false);

  /// The weather the scene shows: the level's hint at first, the shared
  /// cycle's value once it changed (a test pin always wins).
  WeatherKind _resolveWeather(bool cycleMoved) {
    final hint = _hintOf(widget.level);
    if (hint == null || _pinnedWeather.isNotEmpty) return widget.weather;
    if (cycleMoved && hint != WeatherKind.storm) return widget.weather;
    return hint;
  }

  /// Hour of day (0..24) the scene is lit for.
  double _hourOfDay(double clock) {
    const forced = int.fromEnvironment('XC_HOUR', defaultValue: -1) / 10.0;
    if (forced >= 0) return forced;
    final mode = DayTimeSettings.current.value;
    final fixed = mode.hour;
    if (fixed != null) return fixed;
    // Auto: the clock follows the weather cycle (morning -> sunset -> night).
    final level = widget.level;
    var clockState = _autoClock;
    if (clockState == null || _autoClockLevel != level.id) {
      final own = level.timeOfDay;
      // Levels authored for sunset or night keep their hour; every other
      // level opens in the early morning of its biome.
      final start = own != null && (own >= 17 || own < 5)
          ? own
          : _biomeHour(level.biome);
      clockState = _autoClock = AutoDayClock(startHour: start);
      _autoClockLevel = level.id;
    }
    clockState.update(clock, _wx);
    return clockState.hour;
  }

  AutoDayClock? _autoClock;
  int? _autoClockLevel;

  /// Opening hour of a level with a daytime weather: crisp early morning.
  static double _biomeHour(String biome) => switch (biome) {
    'sunset' => 7.4,
    'alpine' => 6.4,
    _ => 6.9,
  };

  /// Light rig for the current time, weather and weather transition. Cached:
  /// a new rig invalidates the projection cache, so it only changes when the
  /// quantised hour or the transition step does.
  LightRig rigNow(double clock) {
    final age = math.max(0.0, clock - _weatherChangedAt);
    final u = (age / WeatherLight.transitionSeconds).clamp(0.0, 1.0);
    final uq = (u * 40).round() / 40.0;
    final tod = (_hourOfDay(clock) * 25).round() / 25.0;
    final key = Object.hash(tod, _wx, _previousWeather, uq, widget.level.biome);
    final cached = _rig;
    if (cached != null && key == _rigKey) return cached;
    final sky = SceneStyle.sky(widget.level.sceneBiome);
    LightRig at(WeatherKind k) => LightRig.at(
      timeOfDay: tod,
      weather: k,
      biomeSky: sky,
      sunAzimuthOffsetDeg: _kSunAzimuth,
      clockDriven: true,
    );
    final to = at(_wx);
    final rig = (uq >= 1 || _previousWeather == _wx)
        ? to
        : LightRig.lerp(at(_previousWeather), to, uq);
    _rig = rig;
    _rigLight = rig.toWeatherLight();
    _rigKey = key;
    return rig;
  }

  /// Position and slope of the visible vehicle (for the night headlights).
  (double, double, double, double)? _headlight;

  // ---- audio bridge --------------------------------------------------------
  double _audioAt = -10;
  int _audioKey = 0;
  bool _wasFlashing = false;
  bool _wasWhistle = false;

  /// Feeds the audio service from the scene: ambience (biome, hour, weather,
  /// wind, campfire nearness) when a quantised value changes, and thunder on
  /// the rising edge of a lightning flash. Cheap: runs every 0.3 s at most.
  void _driveAudio(
    double clock,
    SceneCacheEntry entry,
    WeatherLight weather,
    double flash,
  ) {
    final flashing = flash > 0.3;
    if (flashing && !_wasFlashing) {
      AudioService.thunder(
        distance: (0.95 - flash * 1.3).clamp(0.1, 0.9),
        intensity: (flash / 0.7).clamp(0.3, 1.0),
      );
    }
    _wasFlashing = flashing;
    final whistle = entry.scenery.whistleDue(clock);
    if (whistle && !_wasWhistle) AudioService.sfx?.whistle(kind: 1);
    _wasWhistle = whistle;
    if (clock >= _audioAt && clock - _audioAt < 0.3) return;
    _audioAt = clock;
    var fire = 0.0;
    final fires = entry.props.campfires;
    if (fires.isNotEmpty) {
      final f = fires.first;
      final cam = _camera;
      final d = cam.isOrtho
          ? hypot2d(f.x - cam.ex, f.y - cam.ey) / (cam.halfW * 1.25)
          : math.sqrt(
                  math.pow(f.x - cam.ex, 2) +
                      math.pow(f.y - cam.ey, 2) +
                      math.pow(f.z - cam.ez, 2),
                ) /
                14.0;
      fire = (1.0 - d).clamp(0.0, 1.0);
    }
    final tod = _hourOfDay(clock);
    final wind = weather.wind;
    final water = widget.level.id == 12 ? 0.95 : null;
    final key = Object.hash(
      (tod * 4).round(),
      (wind * 20).round(),
      (fire * 20).round(),
      _wx,
      widget.level.id,
    );
    if (key == _audioKey) return;
    _audioKey = key;
    AudioService.setAmbience(
      biome: widget.level.biome,
      timeOfDay: tod,
      weather: _wx,
      wind: wind,
      water: water,
      fire: fire,
    );
  }

  late Ticker _ticker;
  double _lastEmit = -1;
  double _boostUntil = 0;
  ui.Picture? _scenePicture;
  double _scenePictureAt = -1;
  Size _scenePictureSize = Size.zero;
  bool _sceneDirty = true;
  bool _inBackground = false;
  SceneQuality _quality = SceneQualitySettings.current.value;
  final _sceneFrame = ValueNotifier<double>(0);
  double get _clock => _sceneFrame.value;
  Size _lastSize = Size.zero;

  double _yaw = -32.0;
  double _pitch = 14.0;
  double _distance = 15.0;
  double _homeDistance = 15.0;
  static const double _targetY = -0.6;
  double _previousScale = 1.0;

  // Camera follow and transition state.
  final List<double> _follow = [0, 0, 0, 0, 0, 0];
  final List<double> _ride = [0, 0, 0, 0, 0];
  bool _settlingArrival = false;

  /// 0 = flat side build view, 1 = full 3D scene (set each frame). Grows with
  /// the run camera and also with the player's tilt of the build view.
  double _sideBlend = 0.0;

  /// 0 = orthographic build camera, 1 = free perspective run camera.
  double _runBlend = 0.0;

  // Test builds only (--dart-define=XC_DEMO_CAM=true): drives a private
  // controller through zoom / pan / reset so the gesture path can be filmed
  // without touching the screen.
  static const bool _demoCamOn = bool.fromEnvironment('XC_DEMO_CAM');
  final BuildCameraController? _demoCam = _demoCamOn
      ? BuildCameraController()
      : null;
  Timer? _demoTimer;
  // Fallback so that the scene always has a controller (it owns the camera
  // transitions: build <-> run, level intro, finish push).
  final BuildCameraController _ownCam = BuildCameraController();
  BuildCameraController? get _cam => widget.buildCamera ?? _demoCam ?? _ownCam;
  bool _wasCamBusy = false;

  /// True while the camera is still travelling back to the build frame (return
  /// from the run camera or the level intro): the build overlay (anchors,
  /// ghost, marks) would not line up with the moving picture.
  bool get _camBusy {
    final c = _cam;
    return c != null &&
        !widget.orbit &&
        (c.runBlend > 0.0005 || c.introBlend > 0.0005);
  }
  double _viewDist = _kEyeDistance;
  final _sideWater = SideWaterPainter();

  final Map<String, double> _brokenAt = {};
  SimFrame? _previousFrame;
  Map<String, (double, Anchor, Anchor)> _designMembers = const {};
  final Set<String> _knownBeams = {};
  final Map<String, double> _placedAt = {};
  double _refuseStart = -10.0;
  bool? _lastGhostValid;

  int _lastProjectedHash = 0;

  @override
  void initState() {
    super.initState();
    GlbVehicleCache.preloadAll();
    _applyQualityFlags();
    _configureAmbient();
    DayTimeSettings.current.addListener(_onDayTimeChanged);
    _resetCameraForLevel();
    _syncDesign();
    _follow[4] = (widget.orbit || widget.arriving) ? 1.0 : 0.0;
    _cam?.setRunMode(widget.orbit || widget.arriving, snap: true);
    _settlingArrival = widget.arriving;
    for (final b in widget.beams) {
      _knownBeams.add(b.id);
    }
    WidgetsBinding.instance.addObserver(this);
    _cam?.addListener(_onBuildCamera);
    _startDemoCam();
    SceneQualitySettings.current.addListener(_onQualityChanged);
    _ticker = createTicker((_) {
      // Cap the repaint rate: the scene is drawn on the CPU, so every frame
      // that adds no visible change is wasted work.
      final fps = _targetFps();
      final now = _watch.elapsedMicroseconds / 1e6;
      if (now - _lastEmit < 1.0 / fps - 0.004) return;
      _emit();
      if (fps <= _tickerAboveFps) {
        // A running Ticker wakes the engine on every vsync even when nothing
        // is repainted, so slow rates are driven by a timer instead.
        _ticker.muted = true;
        _armTimer(fps);
      }
    })..start();
  }

  static const double _tickerAboveFps = 40;
  final Stopwatch _watch = Stopwatch()..start();
  Timer? _slowTimer;

  void _emit() {
    // Tell the frame governor whether the scene is busy (and its frame cap).
    FrameGovernor.report(
      (_inBackground || _idleScene()) ? 0 : _quality.runFps.toDouble(),
    );
    final t = _watch.elapsedMicroseconds / 1e6;
    _lastEmit = t;
    if ((t - _clock).abs() > 0.001) _sceneFrame.value = t;
  }

  void _armTimer(double fps) {
    _slowTimer?.cancel();
    _slowTimer = Timer(Duration(milliseconds: (1000 / fps).round()), () {
      _slowTimer = null;
      if (!mounted || _inBackground) return;
      _emit();
      final next = _targetFps();
      if (next > _tickerAboveFps) {
        _ticker.muted = false;
      } else {
        _armTimer(next);
      }
    });
  }

  void _onQualityChanged() {
    if (!mounted) return;
    setState(() {
      _quality = SceneQualitySettings.current.value;
      _applyQualityFlags();
      _sceneDirty = true;
    });
  }

  void _configureAmbient() {
    final entry = SceneCache.get(widget.level);
    _ambient.configure(entry.grid);
    // Animated flames sit on the 3D campfire mesh; no mesh => no fire.
    _ambient.clearProps();
    for (final f in entry.scenery.flagTops) {
      _ambient.addFlag(f.x, f.y, f.z);
    }
    final fires = entry.props.campfires;
    _ambient.campfireOn = fires.isNotEmpty;
    if (fires.isNotEmpty) {
      final f = fires.first;
      _ambient
        ..fireX = f.x
        ..fireY = f.y + 0.09
        ..fireZ = f.z;
    }
  }

  void _onDayTimeChanged() {
    _sceneDirty = true;
  }

  void _applyQualityFlags() {
    BridgeMeshes.detail =
        !SceneQualitySettings.current.value.isLow;
  }

  void _dropScenePicture() {
    _scenePicture?.dispose();
    _scenePicture = null;
  }

  bool get _raining => _wx == WeatherKind.rain || _wx == WeatherKind.storm;

  /// True when only slow ambient motion (water, clouds, rain) is on screen,
  /// so the 3D scene can be redrawn at a low rate.
  bool _idleScene() {
    if (widget.liveRun ||
        widget.frame != null ||
        widget.readFrame?.call() != null ||
        widget.arriving ||
        _settlingArrival ||
        (_cam?.isInteracting ?? false) ||
        (_follow[4] > 0.001 && _follow[4] < 0.999)) {
      return false;
    }
    return _clock >= _boostUntil &&
        !_effects.busy(_clock) &&
        _clock - _weatherChangedAt >= WeatherLight.transitionSeconds + 0.2;
  }

  /// Frames per second the scene needs right now.
  double _targetFps() {
    final q = _quality;
    if (!_idleScene()) return q.runFps.toDouble();
    return (_raining ? q.buildFps : q.sceneFps).toDouble();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final background = state != AppLifecycleState.resumed;
    if (background == _inBackground) return;
    _inBackground = background;
    if (background) {
      _slowTimer?.cancel();
      _slowTimer = null;
      _ticker.muted = true;
    } else {
      _sceneDirty = true;
      _ticker.muted = false;
    }
  }

  void _resetCameraForLevel() {
    final g = SceneCache.get(widget.level).grid;
    _yaw = -32.0;
    _pitch = 14.0;
    _homeDistance = math.max(
      13.0,
      ((g.right - g.left) / 2 + 3.8) / math.tan(27.0 * math.pi / 180.0),
    );
    _distance = _homeDistance;
    _brokenAt.clear();
    _previousFrame = null;
    _knownBeams
      ..clear()
      ..addAll(widget.beams.map((b) => b.id));
    _placedAt.clear();
    _lastProjectedHash = 0;
  }

  @override
  void didUpdateWidget(covariant QuarrySceneWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.buildCamera != widget.buildCamera) {
      (oldWidget.buildCamera ?? _demoCam ?? _ownCam).removeListener(
        _onBuildCamera,
      );
      _cam?.addListener(_onBuildCamera);
      _cam?.setRunMode(widget.orbit, snap: true);
      _lastProjectedHash = 0;
    } else if (oldWidget.orbit != widget.orbit) {
      // The camera controller animates build <-> run (Motion.cameraToRun).
      _cam?.setRunMode(widget.orbit);
      _wake();
    }
    _sceneDirty = true;
    _boostUntil = _clock + 0.6;
    final levelChanged = oldWidget.level != widget.level;
    if (levelChanged) {
      _cycleMoved = false;
    } else if (oldWidget.weather != widget.weather) {
      _cycleMoved = true;
    }
    final nextWeather = _resolveWeather(_cycleMoved);
    if (nextWeather != _wx) {
      _previousWeather = _wx;
      _wx = nextWeather;
      _weatherChangedAt = _clock;
      _rigKey = 0;
    }
    if (levelChanged) {
      _effects = _makeEffects();
      _configureAmbient();
      _rigKey = 0;
      _resetCameraForLevel();
    }
    if (oldWidget.level != widget.level ||
        oldWidget.beams != widget.beams ||
        !listEquals(oldWidget.freeJoints, widget.freeJoints)) {
      _syncDesign();
    }
    if (!widget.liveRun && widget.frame == null) {
      for (final b in widget.beams) {
        if (_knownBeams.add(b.id)) {
          _placedAt[b.id] = _clock;
          final g = SceneCache.get(widget.level).grid;
          final pins = {
            for (final a in [...widget.level.anchors, ...widget.freeJoints])
              a.id: a,
          };
          final a = pins[b.fromId];
          final c = pins[b.toId];
          if (a != null && c != null) {
            _effects.puff(g.x(a.x), g.y(a.y));
            _effects.puff(g.x(c.x), g.y(c.y));
          }
        }
      }
      _knownBeams.retainAll(widget.beams.map((b) => b.id));
      _placedAt.removeWhere((id, _) => !_knownBeams.contains(id));
    }
    final gv = widget.ghost?.valid;
    if (gv == false && _lastGhostValid != false) {
      _refuseStart = _clock;
    }
    _lastGhostValid = gv;
    _maybeProjectAnchors(_lastSize);
  }

  void _syncDesign() {
    final g = SceneCache.get(widget.level).grid;
    final anchors = {
      for (final a in [...widget.level.anchors, ...widget.freeJoints]) a.id: a,
    };
    final members = <String, (double, Anchor, Anchor)>{};
    for (final beam in widget.beams) {
      final from = anchors[beam.fromId];
      final to = anchors[beam.toId];
      if (from == null || to == null) continue;
      final length = hypot2d(g.x(to.x) - g.x(from.x), g.y(to.y) - g.y(from.y));
      members[beam.id] = (length, from, to);
    }
    _designMembers = members;
  }

  void _maybeProjectAnchors(Size size) {
    if (size.width <= 1 || size.height <= 1) return;
    if (widget.arriving || _settlingArrival || _camBusy) {
      if (_lastProjectedHash != -1) {
        _lastProjectedHash = -1;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onAnchorsProjected(const {});
        });
      }
      return;
    }
    if (widget.orbit) return;

    final bc = _cam;
    final h = Object.hash(
      widget.level.id,
      size.width.round(),
      size.height.round(),
      widget.freeJoints.length,
      widget.gridPoints.length,
      widget.freeJoints.isEmpty ? '' : widget.freeJoints.last.id,
      bc?.zoom,
      bc?.pan,
      bc?.yaw,
      bc?.pitch,
    );
    if (h == _lastProjectedHash) return;
    _lastProjectedHash = h;
    if (_projectPending) return;
    _projectPending = true;
    // Computed in the callback so that several camera updates inside one
    // frame produce a single, up-to-date map.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _projectPending = false;
      if (!mounted ||
          widget.orbit ||
          widget.arriving ||
          _settlingArrival ||
          _camBusy) {
        return;
      }
      final g = SceneCache.get(widget.level).grid;
      final view = EditView(g, _lastSize, camera: _cam);
      final map = <String, Offset>{};
      for (final a in [
        ...widget.gridPoints,
        ...widget.level.anchors,
        ...widget.freeJoints,
      ]) {
        map[a.id] = view.toScreen(g.x(a.x), g.y(a.y));
      }
      widget.onAnchorsProjected(map);
    });
  }

  bool _projectPending = false;

  void _startDemoCam() {
    final c = _demoCam;
    if (c == null) return;
    var step = 0;
    _demoTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted) return;
      final t = step++ * 0.05; // seconds
      final cycle = t % 24.0;
      final size = _lastSize;
      final focal = Offset(size.width * 0.5, size.height * 0.5);
      if (cycle > 4 && cycle < 6.7) {
        c.pinch(1.03, focal); // ~2.3x
      } else if (cycle > 7 && cycle < 9.5) {
        c.panBy(const Offset(-14, 2));
      } else if (cycle > 10 && cycle < 12.5) {
        c.panBy(const Offset(22, -3));
      } else if (cycle >= 12.5 && cycle < 12.6) {
        c.endPan();
      } else if (cycle >= 15 && cycle < 15.1) {
        c.reset();
      }
    });
  }

  void _onBuildCamera() {
    if (!mounted) return;
    _sceneDirty = true;
    _boostUntil = _clock + 0.3;
    _maybeProjectAnchors(_lastSize);
    _wake();
  }

  /// Leaves the slow timer-driven mode so the next frames are drawn at once.
  void _wake() {
    if (_inBackground) return;
    _slowTimer?.cancel();
    _slowTimer = null;
    _ticker.muted = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cam?.removeListener(_onBuildCamera);
    _demoTimer?.cancel();
    _demoCam?.dispose();
    _ownCam.dispose();
    FrameGovernor.report(0);
    SceneQualitySettings.current.removeListener(_onQualityChanged);
    DayTimeSettings.current.removeListener(_onDayTimeChanged);
    _sky.dispose();
    _postFx.dispose();
    _slowTimer?.cancel();
    _dropScenePicture();
    _ticker.dispose();
    _sceneFrame.dispose();
    super.dispose();
  }

  double _fallSag(double seconds) {
    if (seconds >= 0.33) {
      return 1.25 - 0.25 * math.min(1.0, (seconds - 0.33) / 0.12);
    }
    final phase = (seconds / 0.33).clamp(0.0, 1.0);
    return 1.25 * phase * phase;
  }

  void _updateCameraAndEffects(
    SceneCacheEntry entry,
    Size size,
    SimFrame? snapshot,
  ) {
    final g = entry.grid;
    final previous = _previousFrame;
    if (snapshot == null ||
        (previous != null && snapshot.time < previous.time)) {
      _brokenAt.clear();
    }
    _previousFrame = snapshot;
    _effects.consume(snapshot, g);
    _effects.update(_clock);

    final rawDt = _follow[3] == 0 ? 0.0 : _clock - _follow[3];
    final dt = (_clock - _follow[3]).clamp(0.0, 0.05);
    _follow[3] = _clock;
    if (size.width <= 1 || size.height <= 1) return;

    final bc = _cam;
    // Camera transitions run in real time: not limited to the 50 ms of `dt`.
    bc?.tick(rawDt.clamp(0.0, 0.12));
    final v = EditView(g, size, camera: bc);
    final aspect = size.width / size.height;
    // Side view framing with the player's zoom / pan applied.
    final zoomIn = v.zoom;
    final sideHalf = v.halfH / zoomIn;
    final ppu = v.basePixelsPerUnit * zoomIn;
    // Camera target: the pan folded in along the camera's right / up axes
    // (a = b = 0 and axes = identity in the plain 2D view).
    final ax = v.axes;
    final panR = -v.pan.dx / ppu;
    final panU = v.pan.dy / ppu;
    final sideX = panR * ax.rx + panU * ax.ux;
    final sideY = v.lookY + panU * ax.uy;
    final sideZ = panR * ax.rz + panU * ax.uz;
    final viewYaw = v.yaw;
    final viewPitch = v.pitch;
    _sideBlend = 0.0;
    _runBlend = 0.0;

    // Level intro (controller driven): the camera starts high and oblique and
    // glides over the gap down to the flat build frame.
    final intro = bc?.introBlend ?? 0.0;
    final introOn = intro > 0.0005 && !widget.orbit && !widget.arriving;
    var blend = 0.0;
    if (widget.arriving) {
      _settlingArrival = true;
      _follow[0] = 0;
      _follow[1] = 0;
      _follow[2] = 0;
      _follow[5] = 0;
      for (var i = 0; i < 5; i++) {
        _ride[i] = 0;
      }
      _follow[4] = 1.0;
      blend = 1.0;
    } else {
      final prevSettling = _settlingArrival;
      // Build <-> run is animated by the controller (Motion.cameraToRun, ease
      // in-out, interruptible); the value is already eased.
      final runB = bc?.runBlend ?? 0.0;
      _follow[4] = runB;
      if (introOn) {
        _settlingArrival = true;
        blend = intro;
      } else {
        if (_settlingArrival) _settlingArrival = false;
        blend = runB;
      }
      if (prevSettling && !_settlingArrival) {
        _maybeProjectAnchors(size);
      }
    }
    final busyNow = _camBusy;
    if (_wasCamBusy && !busyNow) _maybeProjectAnchors(size);
    _wasCamBusy = busyNow;
    _runBlend = blend;
    // The flat-view section (bedrock slab, water column) only makes sense when
    // looking (almost) straight at the plane: past ~1.7 degrees of tilt it
    // gives way to the full 3D terrain.
    _sideBlend = math.max(blend, v.tilt >= 0.03 ? 1.0 : 0.0);
    if (blend == 0.0) {
      final eyeX = sideX + _kEyeDistance * ax.ex;
      final eyeY = sideY + _kEyeDistance * ax.ey;
      final eyeZ = sideZ + _kEyeDistance * ax.ez;
      var near = 0.1;
      if (v.tilt >= 0.03) {
        // Tilted: a near clip plane (parallel to the screen) cuts away
        // everything between the camera and the build zone, so no hill or
        // prop in the foreground can hide the bridge.
        var front = -1e9;
        for (final x in [g.editLeft, g.editRight]) {
          for (final y in [g.editBottom, g.editTop]) {
            for (final z in [-1.0, 1.0]) {
              front = math.max(front, ax.ex * x + ax.ey * y + ax.ez * z);
            }
          }
        }
        final eyeAlong = ax.ex * eyeX + ax.ey * eyeY + ax.ez * eyeZ;
        near = math.max(0.1, eyeAlong - front - _kNearMargin);
      }
      _camera.setOrtho(
        sideHalf * aspect,
        sideHalf,
        nearPlane: near,
        farPlane: 500.0,
      );
      _camera.lookAt(Vec3(eyeX, eyeY, eyeZ), Vec3(sideX, sideY, sideZ));
      _viewDist = _kEyeDistance;
      _follow[0] = 0;
      _follow[1] = 0;
      _follow[2] = 0;
      _follow[5] = 0;
      for (var i = 0; i < 5; i++) {
        _ride[i] = 0;
      }
    } else {
      final k = introOn ? 1.0 : 1.0 - math.exp(-dt * 4.0);
      final broke = _settlingArrival ? 0.0 : _effects.focus(_clock);
      VehicleFrame? lead;
      if (!_settlingArrival &&
          snapshot != null &&
          snapshot.vehicles.isNotEmpty) {
        final v0 = snapshot.vehicles.first;
        if (v0.active) lead = v0;
      }
      // Intro: the look-at point sweeps along the gap (right bank -> left bank)
      // while the camera descends; it fades with `blend` so it ends centred.
      final wantX = introOn
          ? g.right * 0.55 * (1.0 - 2.0 * Curves.easeInOutSine.transform(
              (bc?.introProgress ?? 0.0).clamp(0.0, 1.0),
            ))
          : widget.showcase
          ? g.left * 0.8
          : broke > 0.0
          ? _effects.breakX * 0.7
          : lead != null
          ? g.x(lead.x).clamp(g.left, g.right) * 0.6
          : 0.0;
      final wantY = broke > 0.0 ? (_effects.breakY - _targetY) * 0.6 : 0.0;
      _follow[0] += (wantX - _follow[0]) * k;
      _follow[1] += (wantY - _follow[1]) * k;
      _follow[2] += (broke - _follow[2]) * k;
      _follow[5] += ((lead != null ? 1.0 : 0.0) - _follow[5]) * k;
      final shake = _settlingArrival ? 0.0 : _effects.shake(_clock);

      // Finish push: slow dolly-in after the vehicle arrives / the bridge falls.
      final push = bc?.finishPush ?? 0.0;
      final zoom =
          math.max(1.0 - 0.22 * _follow[2], 0.5) /
          (1.0 + 0.15 * _follow[5]) *
          (1.0 - 0.16 * push);
      final dist = _settlingArrival ? _homeDistance * 1.3 : _distance;
      final d =
          dist * math.pow(math.max(1.0, 1.0 / aspect), 0.6).toDouble() * zoom;
      // Starts as a very narrow lens at the side-view eye distance, which is
      // visually the orthographic build camera; opens up to the cinematic one.
      final fov0 = 2.0 * math.atan(sideHalf / 400.0) * 180.0 / math.pi;
      final fov = _mix(fov0, 43.0, blend);
      final half = _mix(sideHalf, d * math.tan(21.5 * math.pi / 180.0), blend);
      final away = half / math.tan((fov / 2.0) * math.pi / 180.0);
      final orbitYaw = _settlingArrival ? -40.0 : _yaw;
      final orbitPitch = _settlingArrival ? 24.0 : _pitch;
      final yaw = _mix(
        viewYaw,
        (((orbitYaw + 540.0) % 360.0) - 180.0) * math.pi / 180.0,
        blend,
      );
      final pitch = _mix(viewPitch, orbitPitch * math.pi / 180.0, blend);
      final tx = _mix(
        sideX,
        _follow[0] + math.sin(_clock * 46.0) * shake,
        blend,
      );
      final ty = _mix(
        sideY,
        _targetY + _follow[1] + math.sin(_clock * 37.0) * shake,
        blend,
      );

      final tz = _mix(sideZ, 0.0, blend);
      var eye = entry.terrain.clearOrbitEye(
        Vec3(
          tx + away * math.cos(pitch) * math.sin(yaw),
          ty + away * math.sin(pitch),
          tz + away * math.cos(pitch) * math.cos(yaw),
        ),
      );
      var target = Vec3(tx, ty, tz);
      var lens = fov;

      if (lead != null) {
        final s = (_ride[0] + _ride[1] < 0.01)
            ? 1.0
            : 1.0 - math.exp(-dt * 12.0);
        _ride[2] += (g.x(lead.x) - _ride[2]) * s;
        _ride[3] += (g.y(lead.y + _rideHeight(lead.type)) - _ride[3]) * s;
        _ride[4] += (-lead.angle - _ride[4]) * s;
      }
      final turn = 1.0 - math.exp(-dt * 3.0);
      _ride[0] +=
          ((lead != null && widget.cameraMode == CameraMode.follow
                  ? 1.0
                  : 0.0) -
              _ride[0]) *
          turn;
      _ride[1] +=
          ((lead != null && widget.cameraMode == CameraMode.driver
                  ? 1.0
                  : 0.0) -
              _ride[1]) *
          turn;

      final near = _ride[0] * blend;
      if (near > 0.001) {
        final reach =
            2.6 *
            (_distance / _homeDistance) *
            math.pow(math.max(1.0, 1.0 / aspect), 0.6).toDouble() /
            math.tan(21.5 * math.pi / 180.0);
        final at = Vec3(_ride[2] + 0.6, _ride[3] + 0.4, 0);
        final from = entry.terrain.clearOrbitEye(
          Vec3(
            at.x + reach * math.cos(pitch) * math.sin(yaw),
            at.y + reach * math.sin(pitch),
            reach * math.cos(pitch) * math.cos(yaw),
          ),
        );
        eye = entry.terrain.clearOrbitEye(Vec3.mix(eye, from, near));
        target = Vec3.mix(target, at, near);
        lens = _mix(lens, 43.0, near);
      }

      final seat = _ride[1] * blend;
      if (seat > 0.001) {
        final ax = math.cos(_ride[4]);
        final ay = math.sin(_ride[4]);
        final at = Vec3(
          _ride[2] + ax * 0.15 - ay * 1.7,
          _ride[3] + ay * 0.15 + ax * 1.7,
          0,
        );
        eye = Vec3.mix(eye, at, seat);
        target = Vec3.mix(
          target,
          Vec3(at.x + ax * 4.0, at.y + ay * 4.0 - 1.15, 0),
          seat,
        );
        lens = _mix(lens, 62.0, seat);
      }

      _camera.setPerspective(lens, aspect, nearPlane: 0.2, farPlane: 1200.0);
      _camera.lookAt(eye, target);
      _viewDist = math.sqrt(
        math.pow(eye.x - target.x, 2) +
            math.pow(eye.y - target.y, 2) +
            math.pow(eye.z - target.z, 2),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = SceneCache.get(widget.level);
    _reduceWeatherMotion = MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        if (size != _lastSize) {
          _lastSize = size;
          _maybeProjectAnchors(size);
        }
        Widget scenePaint = RepaintBoundary(
          child: CustomPaint(
            painter: _QuarryPainter(state: this, entry: entry),
            size: Size.infinite,
          ),
        );

        if (widget.orbit) {
          final pixelsPerDp = MediaQuery.devicePixelRatioOf(context);
          scenePaint = GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: (d) {
              _previousScale = 1;
            },
            onScaleUpdate: (d) {
              setState(() {
                _sceneDirty = true;
                final pan = d.focalPointDelta * pixelsPerDp;
                _yaw = (_yaw - pan.dx * 0.3) % 360.0;
                _pitch = (_pitch + pan.dy * 0.2).clamp(2.0, 75.0);
                if (d.scale > 0) {
                  _distance = (_distance * _previousScale / d.scale).clamp(
                    5.0,
                    36.0,
                  );
                  _previousScale = d.scale;
                }
              });
            },
            child: scenePaint,
          );
        }
        return ClipRect(child: scenePaint);
      },
    );
  }
}

class _QuarryPainter extends CustomPainter {
  _QuarryPainter({required this.state, required this.entry})
    : super(repaint: state._sceneFrame);

  final _QuarrySceneWidgetState state;
  final SceneCacheEntry entry;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 1 || size.height <= 1) return;
    final st = state;
    if (!st._idleScene()) {
      st._dropScenePicture();
      _paintScene(canvas, size);
      _paintRain(canvas, size);
      return;
    }
    // Nothing but ambient motion is happening: redraw the 3D scene at a low
    // rate and replay the recorded picture in between. Rain stays smooth
    // because it is drawn on top of the picture every frame.
    final interval = 1.0 / st._quality.sceneFps;
    final stale =
        st._scenePicture == null ||
        st._sceneDirty ||
        st._scenePictureSize != size ||
        st._clock - st._scenePictureAt >= interval - 0.004;
    if (stale) {
      final recorder = ui.PictureRecorder();
      _paintScene(Canvas(recorder), size);
      st._dropScenePicture();
      st._scenePicture = recorder.endRecording();
      st._scenePictureAt = st._clock;
      st._scenePictureSize = size;
      st._sceneDirty = false;
    }
    canvas.drawPicture(st._scenePicture!);
    _paintRain(canvas, size);
  }

  void _paintRain(Canvas canvas, Size size) {
    final rig = state.rigNow(state._clock);
    final weather = state._rigLight;
    if (weather.rain <= 0.01) return;
    final cam = state._camera;
    final toSun = rig.sun.toSun;
    final facing = math.max(0.0, cam.fx * toSun.x + cam.fz * toSun.z);
    state._weatherEffects.paintRain(
      canvas,
      size,
      weather,
      state._reduceWeatherMotion ? 0.0 : state._clock,
      density: state._quality.rainScale,
      backlight: facing * (1 - rig.night),
      sunColor: _argbOf(rig.sun.color),
      flash: state._ambient.flash,
    );
  }

  void _paintScene(Canvas canvas, Size size) {
    pbegin();
    final w = state.widget;
    final g = entry.grid;
    final snapshot = w.readFrame?.call() ?? w.frame;
    state._updateCameraAndEffects(entry, size, snapshot);
    pmark('cam');
    final t = entry.terrain;
    final p = entry.props;
    final look = SceneStyle.look(w.level.sceneBiome);
    final cam = state._camera;
    final r = state._renderer;
    final clock = state._clock;

    final rig = state.rigNow(clock);
    final weather = state._rigLight;
    final q = state._quality;
    final lightningBase = state._reduceWeatherMotion || weather.storm <= 0.01
        ? 0.0
        : WeatherEffects.lightning(
                clock,
                period: w.level.id == 12 ? 8.0 : 19.0,
              ) *
              weather.storm;
    final weatherClock = state._reduceWeatherMotion ? 0.0 : clock;

    final ambient = state._ambient;
    final ambientDt = state._ambientClock < 0
        ? 0.0
        : (clock - state._ambientClock).clamp(0.0, 0.1);
    state._ambientClock = clock;
    ambient.lightningPeriod = w.level.id == 12 ? 8.0 : 19.0;
    ambient.updateRig(ambientDt, rig, weather.wind, q);
    final lightning = state._reduceWeatherMotion
        ? 0.0
        : math.max(lightningBase, ambient.flash);

    pmark('ambientUpd');
    state._driveAudio(clock, entry, weather, lightning);
    pmark('audio');
    cam.applyRig(rig);
    cam.lightning = lightning;
    final toSun = rig.sun.toSun;
    entry.shadows.setSun(toSun.x, toSun.y, toSun.z);

    final blend = state._sideBlend;
    final runBlend = state._runBlend;
    final flat = blend <= 0.0005;
    final view = EditView(g, size, camera: state._cam);
    _markEye = Vec3(view.axes.ex, view.axes.ey, view.axes.ez);
    cam.fogDepthOffset = runBlend <= 0.0005
        ? _kEyeDistance - 12.0
        : math.max(0.0, state._viewDist - 12.0) * (1.0 - runBlend);

    // Sky: in the flat view the horizon sits just behind the bank tops and
    // the sun / moon is turned into view on the side the light comes from.
    final roadRef = math.max(g.y(g.start.y), g.y(g.end.y));
    // The far world moves less than the bridge plane when the player pans.
    final flatView = EditView(g, size);
    final sideHorizon =
        _mix(
          flatView.toScreen(0, roadRef + 0.6).dy,
          view.toScreen(0, roadRef + 0.6).dy,
          0.4,
        ) /
        size.height;
    // Looking down lifts the horizon on screen.
    final sideHorizonC = (sideHorizon - 0.5 * math.sin(view.pitch)).clamp(
      0.12,
      0.85,
    );
    final camYaw = math.atan2(cam.fx, cam.fz);
    final sunAz = math.atan2(toSun.x, toSun.z);
    final sunSide = toSun.x < -0.02 ? -1.0 : 1.0;
    final sideYaw =
        sunAz -
        sunSide * 0.2 * 1.15 -
        view.pan.dx / size.width * 0.3 +
        view.yaw;
    final skyYaw = sideYaw + _wrapAngle(camYaw - sideYaw) * runBlend;
    final skyHorizon = _mix(
      sideHorizonC,
      cam.isOrtho ? sideHorizonC : _horizonFraction(cam),
      runBlend,
    );
    // World-space clouds follow the scene camera: the virtual perspective
    // camera of the build view, blended into the real run / menu camera.
    view.cloudCamera(state._cloudBuild, skyHorizon * size.height);
    var cloudCam = state._cloudBuild;
    if (!cam.isOrtho && runBlend > 0.0005) {
      state._cloudRun
        ..setLook(cam.ex, cam.ey, cam.ez, cam.fx, cam.fy, cam.fz)
        ..focal = size.height * 0.5 / cam.tanHalfFovY
        ..cx = size.width / 2
        ..cy = size.height / 2;
      state._cloudMix.lerp(state._cloudBuild, state._cloudRun, runBlend);
      cloudCam = state._cloudMix;
    }
    pmark('skyprep');
    state._sky.paint(
      canvas,
      size,
      rig,
      q,
      time: weatherClock,
      cameraYaw: skyYaw,
      biome: w.level.sceneBiome,
      horizon: skyHorizon,
      cloudCamera: cloudCam,
      wind: weather.wind,
      cloudBaseY: view.lookY,
    );
    pmark('sky');
    ambient.paintBack(canvas, size, cam);
    // The flat section slabs are alpha-faded meshes: kept short so that the
    // translucent "walls" are not on screen for long while the camera lifts.
    final sideAlpha = 1.0 - _smooth01(0.0, 0.2, blend);
    if (sideAlpha > 0.03) {
      state._sideWater.farRiver(
        canvas,
        size,
        sideHorizonC * size.height,
        view.toScreen(0, g.waterY).dy,
        rig,
        look.water,
        weatherClock,
        sideAlpha,
      );
    }

    pmark('back+river');
    // Full resolution and MSAA at rest (the scene is redrawn at a slow rate
    // then); slightly lower only while the vehicle runs or the camera moves.
    final atRest = state._idleScene();
    DepthRasterizer.renderScale = atRest
        ? state._quality.idleRenderScale
        : state._quality.renderScale;
    DepthRasterizer.msaa = atRest
        ? state._quality.idleMsaa
        : state._quality.msaa;
    r.movingShadows = state._quality.movingShadowStride > 0;
    r.movingShadowStride = math.max(1, state._quality.movingShadowStride);
    r.nearShadowTtlMs = state._quality.nearShadowTtlMs;
    entry.shadows.softTaps = state._quality.shadowTaps;
    r.beginFrame(
      size.width,
      size.height,
      shadows: state._quality.shadows ? entry.shadows : null,
    );
    if (!flat) {
      // Edge-on in the flat view, so only needed once the camera lifts.
      r.submitBackdrop(cam, t.basinFloor, look.mesa);
      r.submitMesh(
        cam,
        t.water.waterShadowReceiver,
        look.water,
        useMeshColors: true,
        twoSidedCullOff: true,
        metallic: weather.rain * 0.45,
      );
      state._weatherEffects.submitRipples(
        r,
        cam,
        g,
        weather.rain,
        weatherClock,
        density: state._quality.rainScale,
      );
      for (var i = 0; i < _kGlints; i++) {
        final gx =
            g.left + 0.6 + (g.right - g.left - 1.2) * ((i * 0.618) % 1.0);
        final gz = -14.0 + ((i * 7.3 + clock * (0.5 + (i % 3) * 0.2)) % 16.0);
        renderBlock(
          r,
          cam,
          Vec3(gx, g.waterY + 0.01, gz),
          Vec3(0.3 + (i % 4) * 0.16, 0.01, 0.035 + (i % 2) * 0.02),
          look.foam,
        );
      }
    }

    // Vertical section in the bridge plane (bedrock + water column).
    final decor = sideAlpha > 0.03 ? entry.side.at(sideAlpha) : null;
    if (decor != null) {
      r.shadowCaster = ShadowCaster.none;
      r.submitMesh(cam, decor.rock, 0, useMeshColors: true);
      r.submitMesh(cam, decor.water, 0, useMeshColors: true, unlit: true);
      r.submitMesh(cam, decor.lip, 0, useMeshColors: true);
      r.submitMesh(cam, decor.veil, 0, useMeshColors: true, unlit: true);
    }

    pmark('sub-water');
    // 3. Terrain meshes. The far ranges are drawn by the sky in the flat
    // view and fade in with the free camera.
    // (Orthographic tilt keeps them off too: they would look huge there.)
    // Short fade: big alpha-blended ranges look like translucent walls while the
    // camera is lifting, so they spend as little time as possible half-faded.
    final farFade = _smooth01(0.22, 0.38, runBlend);
    if (farFade > 0.01) {
      int far(int c) => farFade >= 0.99
          ? c
          : (((255 * farFade).round()) << 24) | (c & 0xFFFFFF);
      r.submitMesh(cam, t.far, far(look.far));
      r.submitMesh(cam, t.farTop, far(look.farTop));
      r.submitMesh(cam, t.mesa, far(look.mesa));
      r.submitMesh(cam, t.mesaBand, far(look.mesaBand));
    }
    // In the flat view the terrain far in front of the bridge plane is cut.
    // Foreground props are also cut when the player tilts the view, so that
    // nothing hides the build area.
    final trimFront = blend <= 0.12;
    final trimProps = runBlend <= 0.12;
    MeshData m(MeshData src, {bool prop = false}) =>
        (prop ? trimProps : trimFront) ? entry.side.cut(src, prop: prop) : src;
    r.shadowCaster = ShadowCaster.scenery;
    r.submitMesh(cam, m(t.cliff), look.cliff);
    r.submitMesh(cam, m(t.band), look.band);
    r.submitMesh(cam, m(t.strata), look.strata);
    r.submitMesh(cam, m(t.ground).shadowReceiver, look.sand);
    r.submitMesh(cam, m(t.grass).shadowReceiver, look.grass);
    r.submitMesh(cam, m(t.edgeGrass).shadowReceiver, look.grassEdge);
    r.shadowCaster = ShadowCaster.none;
    r.submitMesh(cam, m(t.gravel), look.strata, depthBias: -0.28);
    r.submitMesh(cam, t.road.shadowReceiver, SceneStyle.dirt, depthBias: -0.40);
    r.submitMesh(cam, t.tracks, look.band, depthBias: -0.48);
    r.shadowCaster = ShadowCaster.scenery;
    r.submitMesh(cam, m(t.rock, prop: true), look.rock);
    r.submitMesh(cam, m(t.trunk, prop: true), SceneStyle.post);
    r.submitMesh(cam, m(t.foliage, prop: true), look.foliage);
    r.shadowCaster = ShadowCaster.none;
    r.submitMesh(cam, t.foam, look.foam);
    r.submitMesh(cam, t.sheen, look.sheen);

    pmark('sub-terrain');
    // 4. Scenery props, GoalFlag, WaterTower, AnchorFootings
    r.shadowCaster = ShadowCaster.scenery;
    r.submitMesh(cam, m(p.cactus, prop: true), SceneStyle.cactus);
    r.submitMesh(cam, m(p.bush, prop: true), SceneStyle.dryBush);
    r.submitMesh(cam, m(p.rock, prop: true), look.rock);
    r.submitMesh(cam, m(p.wood, prop: true), SceneStyle.fence);
    r.submitMesh(cam, m(p.post, prop: true), SceneStyle.post);
    r.submitMesh(cam, m(p.wire, prop: true), SceneStyle.iron);
    r.submitMesh(cam, m(p.flower, prop: true), SceneStyle.flower);

    // Wild West set dressing. Lamps switch on (drawn unlit) at dusk and night.
    final lamp = math
        .max(
          math.max(rig.night, rig.starAlpha),
          math.max(rig.warmth * 0.62, rig.rain * 0.5),
        )
        .clamp(0.0, 1.0);
    final lampsOn = lamp > 0.3;
    r.submitMesh(cam, p.camp, 0, useMeshColors: true);
    r.submitMesh(cam, p.lit, 0, useMeshColors: true, unlit: lampsOn);
    if (!q.isLow) {
      r.shadowCaster = ShadowCaster.none;
      r.submitMesh(cam, p.town, 0, useMeshColors: true);
      r.submitMesh(cam, p.townLit, 0, useMeshColors: true, unlit: lampsOn);
      r.shadowCaster = ShadowCaster.scenery;
    }

    pmark('sub-props');
    entry.scenery.render(
      r,
      cam,
      clock,
      weather,
      rig,
      q,
      lampsOn: lampsOn,
      flat: flat,
      wind: weather.wind,
    );
    pmark('sub-scenery');
    r.shadowCaster = ShadowCaster.scenery;
    renderGoalFlag(r, cam, g);
    pmark('flag');
    renderWaterTower(r, cam, g);
    pmark('tower');
    r.shadowCaster = ShadowCaster.moving;
    renderAnchorFootings(r, cam, g, w.beams, look.rock);

    pmark('sub-flag');
    // 5. Effects (clouds, windmill wheel, birds, tumbleweed, water ripples, debris/splash/dust particles)
    r.shadowCaster = ShadowCaster.none;
    state._effects.render(r, cam, g, clock, weather: weather);

    pmark('sub-effects');
    // 6. Bridge members + joints
    r.shadowCaster = ShadowCaster.moving;
    final grounded = w.level.anchors
        .where((a) => a.isGround)
        .map((a) => (g.x(a.x), g.y(a.y)))
        .toList();
    final jointPositions = <(int, int), (double, double)>{};
    final runJoints = <String, (double, double, bool)>{};

    if (snapshot case final frame?) {
      final tremor = math.sin(frame.time * 113.0) * 0.026;
      for (final bf in frame.beams) {
        final x1 = g.x(bf.x1);
        final x2 = g.x(bf.x2);
        final wiggle = (bf.stressRatio > 0.8 && !bf.isBroken) ? tremor : 0.0;
        final y1 = g.y(bf.y1) + wiggle;
        final y2 = g.y(bf.y2) + wiggle;
        final design = state._designMembers[bf.id];
        final rest = design?.$1 ?? hypot2d(x2 - x1, y2 - y1);

        var drop = 0.0;
        if (bf.isBroken) {
          final brokenTime = state._brokenAt.putIfAbsent(bf.id, () => clock);
          drop = state._fallSag(math.max(0.0, clock - brokenTime));
        } else {
          state._brokenAt.remove(bf.id);
        }

        final mat = bf.isRoad ? BridgeMaterial.road : bf.material;
        if (mat == BridgeMaterial.road) {
          renderDeckMember(
            r,
            cam,
            x1,
            y1,
            x2,
            y2,
            bf.stressRatio,
            bf.isBroken,
            1.0,
            drop,
            rest,
            highlightRoute: w.routeBeamIds.contains(bf.id),
          );
        } else {
          renderTrussMember(
            r,
            cam,
            x1,
            y1,
            x2,
            y2,
            mat,
            bf.stressRatio,
            bf.isBroken,
            1.0,
            drop,
            rest,
          );
          if (!bf.isBroken) {
            if (w.liveRun && design != null) {
              for (final (anchor, x, y) in [
                (design.$2, x1, y1),
                (design.$3, x2, y2),
              ]) {
                if (anchor.isGround) continue;
                runJoints.putIfAbsent(
                  anchor.id,
                  () => (
                    x,
                    y,
                    (g.y(anchor.y) - g.deckY(g.x(anchor.x))).abs() < 0.2,
                  ),
                );
              }
            } else {
              jointPositions.putIfAbsent((
                (x1 * 4).toInt(),
                (y1 * 4).toInt(),
              ), () => (x1, y1));
              jointPositions.putIfAbsent((
                (x2 * 4).toInt(),
                (y2 * 4).toInt(),
              ), () => (x2, y2));
            }
          }
        }
      }
    } else {
      final pins = {
        for (final a in [...w.level.anchors, ...w.freeJoints]) a.id: a,
      };
      for (final b in w.beams) {
        final a1 = pins[b.fromId];
        final a2 = pins[b.toId];
        if (a1 == null || a2 == null) continue;
        final x1 = g.x(a1.x);
        final y1 = g.y(a1.y);
        final x2 = g.x(a2.x);
        final y2 = g.y(a2.y);
        final rest = hypot2d(x2 - x1, y2 - y1);

        var pop = 1.0;
        final placedTime = state._placedAt[b.id];
        if (placedTime != null) {
          final age = clock - placedTime;
          if (age < 0.18) {
            final u = (age / 0.18).clamp(0.0, 1.0);
            pop = _mix(1.6, 1, const Cubic(0.34, 1.56, 0.64, 1).transform(u));
          }
        }

        if (b.material == BridgeMaterial.road) {
          renderDeckMember(r, cam, x1, y1, x2, y2, null, false, pop, 0.0, rest);
        } else {
          renderTrussMember(
            r,
            cam,
            x1,
            y1,
            x2,
            y2,
            b.material,
            null,
            false,
            pop,
            0.0,
            rest,
          );
          jointPositions.putIfAbsent((
            (x1 * 4).toInt(),
            (y1 * 4).toInt(),
          ), () => (x1, y1));
          jointPositions.putIfAbsent((
            (x2 * 4).toInt(),
            (y2 * 4).toInt(),
          ), () => (x2, y2));
        }
      }
    }

    for (final (x, y, onDeck) in runJoints.values) {
      renderBrace(r, cam, x, y, onDeck);
    }

    for (final (jx, jy) in jointPositions.values) {
      final onGround = grounded.any(
        (gp) => (gp.$1 - jx).abs() < 0.1 && (gp.$2 - jy).abs() < 0.1,
      );
      if (!onGround) {
        renderBrace(r, cam, jx, jy, (jy - g.deckY(jx)).abs() < 0.2);
      }
    }

    pmark('sub-bridge');
    // 7. Boat clearance zone & Boat mesh
    final boat = w.level.boatChallenge;
    if (boat != null && boat.enabled) {
      if (!w.orbit) {
        r.shadowCaster = ShadowCaster.none;
        final top = g.y(boat.minClearanceY);
        renderBlock(
          r,
          cam,
          Vec3(g.x(boat.x), (top + g.waterY) / 2, -1.2),
          Vec3(1.3, top - g.waterY, 0.02),
          SceneStyle.clearance,
          unlit: true,
        );
        renderBlock(
          r,
          cam,
          Vec3(g.x(boat.x), top, 0),
          const Vec3(1.5, 0.1, 0.1),
          SceneStyle.broken,
        );
        var dy = top - 0.25;
        var dash = 0;
        while (dy > g.waterY + 0.1 && dash < 16) {
          for (final side in [-0.68, 0.68]) {
            renderBlock(
              r,
              cam,
              Vec3(g.x(boat.x) + side, dy, 0),
              const Vec3(0.07, 0.22, 0.05),
              SceneStyle.broken,
            );
          }
          dy -= 0.4;
          dash++;
        }
      }
      r.shadowCaster = ShadowCaster.moving;
      final bx = g.x(boat.x);
      final by = g.waterY;
      final mast = math.max(0.6, g.y(boat.minClearanceY) - by);
      final progress = snapshot?.boatZProgress ?? 0.0;
      final bz = -8.7 + progress * 17.4;
      final ship = playShip(math.max(1.4, mast - 0.4));
      final rock = math.sin(clock * 1.2) * (1.0 + weather.storm * 2.5);
      final pitch = math.sin(clock * 0.8 + 1.0) * (0.6 + weather.storm * 1.5);
      r.submitMesh(
        cam,
        ship.$1,
        0,
        px: bx,
        py: by + 0.4 + math.sin(clock * 1.1) * 0.02 * (1 + weather.storm * 3),
        pz: bz,
        ryDeg: -90.0,
        rxDeg: pitch,
        rzDeg: rock,
        useMeshColors: true,
      );
      r.submitMesh(
        cam,
        ship.$2,
        0,
        px: bx,
        py: by + 0.4 + math.sin(clock * 1.1) * 0.02 * (1 + weather.storm * 3),
        pz: bz,
        ryDeg: -90.0,
        rxDeg: pitch,
        rzDeg: rock,
        useMeshColors: true,
        unlit: lampsOn,
      );
    }

    pmark('sub-boat');
    // 8. Vehicle (parked or moving during simulation/replay)
    final vf = snapshot?.vehicles.firstOrNull;
    final vType = w.readFrame != null
        ? w.level.testVehicle.type
        : vf?.type ?? w.level.testVehicle.type;
    final isVisible = w.readFrame != null
        ? vf != null || snapshot == null
        : vf?.active ?? true;
    if (isVisible) {
      final look = VehicleLook.ofSpec(w.level.testVehicle);
      // A long vehicle (the locomotive) is parked further back so that none
      // of it hangs over the gorge; it catches up in the first seconds.
      final park =
          vehicleParkShift(g, look) *
          (vf != null ? vehicleParkBlend(snapshot?.time ?? 0.0) : 1.0);
      final parkedX = g.x(g.spawn) - park;
      final origin = _rideHeight(vType);
      final simX = vf != null
          ? g.x(vf.x - math.sin(vf.angle) * origin)
          : parkedX;
      final vx = vf != null ? simX - park : parkedX;
      final vy = vf != null
          ? g.y(vf.y + math.cos(vf.angle) * origin) +
                (park > 0.0 ? g.roadHeight(vx) - g.roadHeight(simX) : 0.0)
          : g.roadHeight(vx);
      final slope = vf != null
          ? -vf.angle
          : math.atan2(g.roadHeight(vx + 0.5) - g.roadHeight(vx - 0.5), 1.0);
      final spin = vf?.wheelRotation ?? 0.0;
      renderMotorVehicle(
        r,
        cam,
        vType,
        vx,
        vy + 0.042,
        slope,
        spin,
        spec: w.level.testVehicle,
        night: lamp,
        clock: clock,
        wind: weather.wind,
        airborne: vf?.airborne ?? false,
      );
      // Real lamp position and direction from the vehicle rig (a steam
      // locomotive carries its lamp high on the nose); falls back to a
      // fixed point ahead of the bonnet.
      final em = VehicleRig.shared.emitters;
      var lampX = vx + math.cos(slope) * 0.95;
      var lampY = vy + 0.042 + 0.34 + math.sin(slope) * 0.95;
      var dirX = math.cos(slope), dirY = math.sin(slope);
      for (var i = 0; i < em.count; i++) {
        final e = em.items[i];
        if (e.kind == VehicleEmitterKind.headlight) {
          lampX = e.x;
          lampY = e.y;
          dirX = e.dirX;
          dirY = e.dirY;
          break;
        }
      }
      state._headlight = (lampX, lampY, dirX, dirY);
    } else {
      state._headlight = null;
    }

    pmark('sub-vehicle');
    // 9. Ghost preview & Construction Marks (when in Edit Mode)
    r.shadowCaster = ShadowCaster.none;
    if (!w.orbit &&
        !w.arriving &&
        !state._settlingArrival &&
        !state._camBusy) {
      final ghost = w.ghost;
      if (ghost != null) {
        final ax = g.x(ghost.from.x);
        final ay = g.y(ghost.from.y);
        final (double, double)? to = ghost.to != null
            ? (g.x(ghost.to!.x), g.y(ghost.to!.y))
            : ghost.cursor != null
            ? view.toWorld(ghost.cursor!)
            : null;
        if (to != null) {
          final dx = to.$1 - ax;
          final dy = to.$2 - ay;
          final refuseAge =
              (clock - state._refuseStart).clamp(0.0, 0.16) / 0.16;
          final wobble = ghost.valid
              ? 0.0
              : math.sin(refuseAge * 4 * math.pi) * 0.09;
          final mid = _markPosition(
            (ax + to.$1) / 2 + wobble,
            (ay + to.$2) / 2,
          );
          final len = hypot2d(dx, dy);
          final roll = radToDeg(math.atan2(dy, dx));
          // Dark outline under the translucent ghost so it stays readable on
          // the pale cliff faces.
          renderBlock(
            r,
            cam,
            mid,
            Vec3(len + 0.06, 0.15, 0.15),
            SceneStyle.ghostOutline,
            rollDeg: roll,
            unlit: true,
            depthBias: -0.45,
          );
          renderBlock(
            r,
            cam,
            mid,
            Vec3(len, 0.08, 0.08),
            ghost.valid ? SceneStyle.ghostOk : SceneStyle.ghostBad,
            rollDeg: roll,
            unlit: true,
            depthBias: -0.5,
          );
        }
      }
      final marks = w.buildMarks;
      if (marks != null) {
        _renderConstructionMarks(r, cam, g, marks, ghost, view, w);
      }
    }

    pmark('sub-marks');
    r.flush(canvas);
    pmark('flush');

    if (decor != null && sideAlpha > 0.5) {
      state._sideWater.tint(
        canvas,
        view.toScreen,
        decor.outline,
        rig,
        view.basePixelsPerUnit * view.zoom,
      );
      final columns = <double>[
        for (final c in supportColumns(g)) g.x(c.x),
        for (final a in w.level.anchors)
          if (a.isGround &&
              g.x(a.x) > g.left + 0.5 &&
              g.x(a.x) < g.right - 0.5 &&
              g.y(a.y) > g.deckY(g.x(a.x)) + 0.3)
            g.x(a.x),
      ];
      state._sideWater.paint(
        canvas,
        size,
        view.toScreen,
        view.basePixelsPerUnit * view.zoom,
        g.waterY,
        decor.shoreLeft,
        decor.shoreRight,
        columns,
        rig,
        weatherClock,
        look.water,
        look.foam,
      );
    }

    pmark('sidewater');
    entry.scenery.paintBeam(
      canvas,
      size,
      (p) => _screenOf(cam, size, p.x, p.y, p.z)?.o,
      clock,
      lamp,
      flat
          ? view.basePixelsPerUnit * view.zoom
          : size.height * 0.5 / math.max(0.5, cam.halfH),
      weather,
    );
    if (lamp > 0.08) _paintGlows(canvas, size, cam, lamp, clock);
    _paintHeadlights(canvas, size, cam, rig, lamp);
    pmark('beam+glow+head');
    ambient.paintFront(canvas, size, cam);
    pmark('ambFront');
    if (!q.isMinimal) {
      state._postFx.paint(
        canvas,
        size,
        rig,
        q,
        sunScreen: state._sky.sunScreen,
        time: weatherClock,
      );
    }
    pmark('postfx');
    if (lightning > 0.02) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = Color.fromRGBO(220, 232, 255, lightning * 0.28),
      );
    }
  }

  /// Warm cone of light thrown ahead of the vehicle's lamps at dusk / night.
  void _paintHeadlights(
    Canvas canvas,
    Size size,
    Camera3D cam,
    LightRig rig,
    double lamp,
  ) {
    final h = state._headlight;
    if (h == null) return;
    final dark = math.max(
      rig.night,
      math.max(rig.rain * 0.45, rig.warmth * 0.3),
    );
    final on = ((dark - 0.2) / 0.5).clamp(0.0, 1.0);
    if (on <= 0.02) return;
    final (x, y, cs, sn) = h;
    final lampP = _screenOf(cam, size, x, y, 0.0);
    final far = _screenOf(cam, size, x + cs * 6.0, y - 0.14 + sn * 6.0, 0.0);
    final nearHigh = _screenOf(
      cam,
      size,
      x + cs * 5.2,
      y + 0.76 + sn * 5.2,
      0.0,
    );
    final nearLow = _screenOf(
      cam,
      size,
      x + cs * 5.2,
      y - 0.84 + sn * 5.2,
      0.0,
    );
    if (lampP == null || far == null || nearHigh == null || nearLow == null) {
      return;
    }
    final path = Path()
      ..moveTo(lampP.o.dx, lampP.o.dy - 1)
      ..lineTo(nearHigh.o.dx, nearHigh.o.dy)
      ..lineTo(nearLow.o.dx, nearLow.o.dy)
      ..lineTo(lampP.o.dx, lampP.o.dy + 1)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(lampP.o, far.o, [
          Color.fromRGBO(255, 236, 180, 0.3 * on),
          const Color.fromRGBO(255, 236, 180, 0.0),
        ]),
    );
    canvas.drawCircle(
      lampP.o,
      lampP.ps * 0.55,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(lampP.o, lampP.ps * 0.55, [
          Color.fromRGBO(255, 240, 200, 0.7 * on),
          const Color.fromRGBO(255, 240, 200, 0.0),
        ]),
    );
  }

  /// Screen position and pixels-per-unit of a world point, or null when it is
  /// behind the camera / off screen.
  ({Offset o, double ps})? _screenOf(
    Camera3D cam,
    Size size,
    double x,
    double y,
    double z,
  ) {
    final dx = x - cam.ex, dy = y - cam.ey, dz = z - cam.ez;
    final depth = dx * cam.fx + dy * cam.fy + dz * cam.fz;
    if (depth < cam.near) return null;
    final rr = dx * cam.rx + dy * cam.ry + dz * cam.rz;
    final uu = dx * cam.ux + dy * cam.uy + dz * cam.uz;
    double u, v, ps;
    if (cam.isOrtho) {
      u = rr / cam.halfW;
      v = uu / cam.halfH;
      ps = size.height * 0.5 / cam.halfH;
    } else {
      final k = depth * cam.tanHalfFovY;
      u = rr / (k * cam.aspect);
      v = uu / k;
      ps = size.height * 0.5 / k;
    }
    if (u < -1.3 || u > 1.3 || v < -1.3 || v > 1.3) return null;
    return (
      o: Offset((u + 1) * size.width * 0.5, (1 - v) * size.height * 0.5),
      ps: ps,
    );
  }

  static const _glowColors = <List<Color>>[
    [Color(0xFFFFB45A), Color(0x66FF8A32), Color(0x00FF7A20)],
    [Color(0xFFFF6A5A), Color(0x66E02818), Color(0x00D01808)],
    [Color(0xFF7CFFA0), Color(0x6636D060), Color(0x0020C050)],
    [Color(0xFFE8F2FF), Color(0x669AB8E8), Color(0x007090D0)],
    [Color(0xFFFFCC70), Color(0x66FFA030), Color(0x00FF9020)],
  ];

  /// Warm additive halos around windows, lanterns, torches and campfires, plus
  /// the tinted lights of the scenery layer (signals, beacon, ship lanterns).
  void _paintGlows(
    Canvas canvas,
    Size size,
    Camera3D cam,
    double lamp,
    double clock,
  ) {
    final st = state;
    if (st._glowPaints.isEmpty) {
      for (final colors in _glowColors) {
        final shader = ui.Gradient.radial(Offset.zero, 1.0, colors, const [
          0.0,
          0.35,
          1.0,
        ]);
        for (var i = 0; i < 8; i++) {
          st._glowPaints.add(
            Paint()
              ..shader = shader
              ..blendMode = BlendMode.plus
              ..colorFilter = ColorFilter.mode(
                Color.fromARGB(40 + i * 30, 255, 255, 255),
                BlendMode.modulate,
              ),
          );
        }
      }
    }
    // Halos are strong at night and in rain, gentle in the dusk glow.
    final rig = st.rigNow(clock);
    final glowBase = math.max(
      math.max(rig.night, rig.starAlpha),
      math.max(rig.warmth * 0.4, rig.rain * 0.5),
    );
    final on = ((glowBase - 0.08) / 0.6).clamp(0.0, 1.0);
    final flat = st._sideBlend <= 0.0005;
    final g = entry.grid;

    void halo(
      double x,
      double y,
      double z,
      double rad,
      double strength,
      bool fire,
      int tint,
    ) {
      if (flat) {
        // Lights behind the cut bank / water column, or in the cut-away front
        // terrain, are not visible in the flat view.
        if (z > SideDecorSet.propCut) return;
        if (z < kSectionZ) {
          final hidden = x <= g.left || x >= g.right
              ? y < g.roadHeight(x) - 0.05
              : y < g.waterY;
          if (hidden) return;
        }
      }
      final sp = _screenOf(cam, size, x, y, z);
      if (sp == null) return;
      final flick = fire
          ? 0.82 + 0.18 * math.sin(clock * 17 + x * 3) * math.sin(clock * 5.3)
          : 0.94 + 0.06 * math.sin(clock * 2.1 + x * 7);
      final radius = rad * sp.ps * (0.9 + 0.1 * flick);
      if (radius < 2) return;
      final level = (on * strength * flick * (fire ? 0.9 : 0.7) * 7)
          .round()
          .clamp(0, 7);
      canvas.save();
      canvas.translate(sp.o.dx, sp.o.dy);
      canvas.scale(radius);
      canvas.drawCircle(Offset.zero, 1.0, st._glowPaints[tint * 8 + level]);
      canvas.restore();
    }

    for (final gp in entry.glows) {
      halo(gp.x, gp.y, gp.z, gp.radius, 1.0, gp.fire, gp.tint);
    }
    final sc = entry.scenery;
    for (final gp in sc.staticGlows) {
      halo(gp.x, gp.y, gp.z, gp.radius, gp.strength, false, gp.tint);
    }
    for (final gp in sc.dynamicGlows(clock, st._rigLight)) {
      halo(gp.x, gp.y, gp.z, gp.radius, gp.strength, false, gp.tint);
    }
  }

  void _renderMarkBeam(
    SoftwareRenderer3D r,
    Camera3D cam,
    (double, double) a,
    (double, double) b,
    int color,
    double width,
  ) {
    final dx = b.$1 - a.$1;
    final dy = b.$2 - a.$2;
    final len = hypot2d(dx, dy);
    if (len < 0.001) return;
    renderBlock(
      r,
      cam,
      _markPosition((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2),
      Vec3(len, width, width),
      color,
      rollDeg: radToDeg(math.atan2(dy, dx)),
      unlit: true,
      depthBias: -0.4,
    );
  }

  void _renderConstructionMarks(
    SoftwareRenderer3D r,
    Camera3D cam,
    SceneGrid g,
    BuildMarks marks,
    Ghost? ghost,
    EditView view,
    QuarrySceneWidget w,
  ) {
    final anchors = <String, Anchor>{
      for (final a in [...w.gridPoints, ...w.level.anchors, ...w.freeJoints])
        a.id: a,
    };
    (double, double) point(Anchor a) => (g.x(a.x), g.y(a.y));

    final (double, double)? movingTo =
        marks.hovered != null && anchors[marks.hovered!] != null
        ? point(anchors[marks.hovered!]!)
        : marks.cursor != null
        ? view.toWorld(marks.cursor!)
        : null;

    final highlighted = marks.guide;
    if (highlighted != null) {
      final a = anchors[highlighted.fromId];
      final b = anchors[highlighted.toId];
      if (a != null && b != null) {
        final pa = point(a);
        final pb = point(b);
        for (var i = 0; i < 7; i++) {
          final s = i / 7.0;
          final e = s + 0.085;
          _renderMarkBeam(
            r,
            cam,
            (_mix(pa.$1, pb.$1, s), _mix(pa.$2, pb.$2, s)),
            (_mix(pa.$1, pb.$1, e), _mix(pa.$2, pb.$2, e)),
            SceneStyle.guideMark,
            0.095,
          );
        }
      }
    }

    for (final beam in w.beams) {
      final a = anchors[beam.fromId];
      final b = anchors[beam.toId];
      if (a == null || b == null) continue;
      if (marks.warningBeams.contains(beam.id)) {
        _renderMarkBeam(
          r,
          cam,
          point(a),
          point(b),
          SceneStyle.invalidMark,
          0.065,
        );
      }
      if (marks.moving != null && movingTo != null) {
        final other = marks.moving == a.id
            ? b
            : marks.moving == b.id
            ? a
            : null;
        if (other != null) {
          _renderMarkBeam(
            r,
            cam,
            point(other),
            movingTo,
            SceneStyle.guideMark,
            0.075,
          );
        }
      }
    }

    final built = {
      for (final a in [...w.level.anchors, ...w.freeJoints]) a.id,
    };
    final pointed = <String>{
      if (marks.hovered != null) marks.hovered!,
      if (marks.selected != null) marks.selected!,
      if (highlighted != null) highlighted.fromId,
      if (highlighted != null) highlighted.toId,
    };
    final shown = [
      ...w.level.anchors,
      ...w.freeJoints,
      ...w.gridPoints.where(
        (gp) => pointed.contains(gp.id) && !built.contains(gp.id),
      ),
    ];
    final usedIds = <String>{
      for (final b in w.beams) ...[b.fromId, b.toId],
    };

    for (final anchor in shown) {
      final empty = !built.contains(anchor.id);
      final target =
          anchor.id == highlighted?.fromId || anchor.id == highlighted?.toId;
      final active = anchor.id == marks.selected || anchor.id == marks.hovered;
      final deckEnd =
          anchor.id == w.level.startAnchorId ||
          anchor.id == w.level.endAnchorId;
      final revealed = marks.revealAnchors.contains(anchor.id);
      // Neo cố định chưa dùng (hình thoi vàng cũ) không vẽ khi nghỉ.
      if (marks.hideIdleAnchors &&
          anchor.isGround &&
          !deckEnd &&
          !usedIds.contains(anchor.id) &&
          !target &&
          !active &&
          !revealed) {
        continue;
      }
      final warning =
          marks.warningJoints.contains(anchor.id) ||
          (ghost?.valid == false && anchor.id == ghost?.to?.id);
      // Hình thoi chỉ còn cho khớp tách (thủy lực) và neo đang được gợi ý;
      // đầu/cuối mặt đường là đinh tán tròn nhỏ.
      final diamond =
          anchor.isSplitJoint ||
          anchor.isGround && (!marks.hideIdleAnchors || (revealed && !deckEnd));
      final radius = (target || active)
          ? (empty ? 0.15 : 0.19)
          : diamond
          ? 0.14
          : deckEnd
          ? 0.075
          : anchor.isGround
          ? 0.115
          : 0.105;
      final at = _markPosition(g.x(anchor.x), g.y(anchor.y));
      final face = warning
          ? SceneStyle.invalidMark
          : target
          ? SceneStyle.guideMark
          : (active || anchor.isGround || anchor.isSplitJoint)
          ? SceneStyle.brass
          : SceneStyle.canvas;
      final sides = diamond ? 4 : 12;
      // Neo cố định luôn có viền sắt để dễ thấy trên nền đá; khớp trống thì không.
      if (!empty || (anchor.isGround && !marks.hideIdleAnchors)) {
        r.submitMesh(
          cam,
          MeshData.cachedCylinder(radius * 1.32, 0.15, sides),
          SceneStyle.iron,
          px: at.x,
          py: at.y,
          pz: at.z,
          rxDeg: 90,
          depthBias: -0.6,
        );
      }
      r.submitMesh(
        cam,
        MeshData.cachedCylinder(radius, 0.10, sides),
        face,
        px: at.x,
        py: at.y,
        pz: at.z + 0.09,
        rxDeg: 90,
        unlit: warning || target,
        metallic: face == SceneStyle.brass ? 0.5 : 0.0,
        depthBias: -0.7,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _QuarryPainter oldDelegate) => true;
}
