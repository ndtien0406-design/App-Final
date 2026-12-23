// Application startup, Android orientation, and root dependencies.
//
// Boot order (see docs/performance-assets.md):
//   1. `runApp(BootApp)` right after the binding: a light Wild-West splash is
//      painted before any plugin / asset / GPU work starts.
//   2. [bootGame] runs the slow independent parts side by side (preferences,
//      depth-renderer shader bundle, system chrome), then builds the view model.
//   3. The real app replaces the splash. Everything that is not needed for the
//      first interactive frame (audio players, perf harness, memory hooks) starts
//      after that frame.
// Milestones are logged by [StartupTrace] (debug/profile builds, or release with
// `--dart-define=XC_STARTUP=true`).
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'data/audio_service.dart';
import 'data/memory_pressure.dart';
import 'data/startup_trace.dart';
import 'data/store.dart';
import 'dev/perf_harness.dart';
import 'scene/depth_rasterizer.dart';
import 'scene/device_profile.dart';
import 'scene/frame_governor.dart';
import 'scene/glb_loader.dart';
import 'scene/quality.dart';
import 'ui/theme/decor_cache.dart';
import 'ui/theme/western_painters.dart';
import 'ui/view_models/game_view_model.dart';
import 'ui/views/app_shell.dart';
import 'ui/views/progress_screens.dart';
import 'ui/views/screen_transitions.dart';

Future<void> main() async {
  StartupTrace.begin();
  WidgetsFlutterBinding.ensureInitialized();
  StartupTrace.mark('binding');
  runApp(BootApp(boot: bootGame, onFirstFrame: afterFirstFrame));
}

/// What [bootGame] hands to the app.
class BootResult {
  const BootResult({
    required this.game,
    required this.sfx,
    required this.music,
  });
  final GameViewModel game;
  final SfxService sfx;
  final MusicService music;
}

/// Heavy startup work. Independent parts run concurrently; nothing here waits
/// for audio (it starts after the first frame, see [afterFirstFrame]).
Future<BootResult> bootGame() async {
  // Slow, independent: start them all, then collect.
  final chrome = Future.wait<void>([
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]),
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
  ]);
  final storeFuture = Store.open();
  final profileFuture = DeviceProfile.detect();
  final gpuFuture = DepthRasterizer.initialize();

  final store = await storeFuture;
  StartupTrace.mark('store');
  // Nhịp chuyển cảnh người chơi đã chọn (Chậm / Vừa / Nhanh).
  store.motionSpeed.apply();
  final profile = await profileFuture;
  SceneQualitySettings.init(store.sceneQuality, profile: profile);
  StartupTrace.mark('device: $profile');
  _followSceneQuality();
  // No-op unless the legacy GLB fleet is switched on (GlbVehicleCache.enabled).
  await GlbVehicleCache.preloadAll();
  final sfx = SfxService();
  final music = MusicService(sfx);
  final game = GameViewModel(store: store, sfx: sfx, music: music);
  StartupTrace.mark('game');

  await gpuFuture;
  StartupTrace.mark('gpu');
  await chrome;
  StartupTrace.mark('chrome');
  return BootResult(game: game, sfx: sfx, music: music);
}

/// Weak devices get a lighter audio mixer (fewer ambience layers / players).
void _followSceneQuality() {
  void apply() =>
      AudioService.setPerformanceTier(SceneQualitySettings.current.value.name);
  apply();
  SceneQualitySettings.current.addListener(apply);
}

/// Runs once the real app has painted its first frame.
void afterFirstFrame(BootResult boot) {
  StartupTrace.mark('interactive');
  MemoryPressure.install();
  MemoryPressure.register('decor', (critical) {
    if (critical) DecorCache.clear();
  });
  FrameGovernor.start();
  PerfHarness.start(boot.game);
  unawaited(_startAudio(boot));
}

Future<void> _startAudio(BootResult boot) async {
  await AudioService.configureNative();
  await Future.wait([
    boot.sfx.init().then((_) => StartupTrace.mark('sfx')),
    boot.music.init().then((_) => StartupTrace.mark('music')),
  ]);
}

/// Root widget: Wild-West splash until [boot] completes, then [XuongCauApp].
class BootApp extends StatefulWidget {
  const BootApp({super.key, required this.boot, this.onFirstFrame});

  final Future<BootResult> Function() boot;

  /// Called after the first frame of the real app.
  final void Function(BootResult boot)? onFirstFrame;

  @override
  State<BootApp> createState() => _BootAppState();
}

class _BootAppState extends State<BootApp> {
  BootResult? _result;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => StartupTrace.mark('splash'),
    );
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      final result = await widget.boot();
      if (!mounted) return;
      setState(() => _result = result);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        StartupTrace.mark('app-frame');
        widget.onFirstFrame?.call(result);
      });
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'startup',
        ),
      );
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    // Màn khởi động mờ dần sang app thật (không chớp tắt).
    return BootHandoff(
      splash: BootSplash(failed: _error != null),
      app: result == null ? null : XuongCauApp(game: result.game),
    );
  }
}

/// Minimal splash: no images, no animation, nothing to load. It also warms the
/// two Rokkitt font families before the menu needs them.
class BootSplash extends StatelessWidget {
  const BootSplash({super.key, this.failed = false});
  final bool failed;

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'Xưởng Cầu',
      color: kAmber,
      debugShowCheckedModeBanner: false,
      textStyle: const TextStyle(color: kCream, fontFamily: 'RokkittBody'),
      pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) {
        return PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        );
      },
      home: ColoredBox(
        key: const ValueKey('boot_splash'),
        color: kWood,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _Rule(),
              const SizedBox(height: 14),
              const Text(
                'XƯỞNG CẦU',
                style: TextStyle(
                  color: kBrassHi,
                  fontFamily: 'RokkittSlab',
                  fontWeight: FontWeight.w900,
                  fontSize: 44,
                  letterSpacing: 4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                failed ? 'Không khởi động được — hãy mở lại' : 'Viễn Tây · đang dựng giàn giáo…',
                style: const TextStyle(
                  color: kCommandMute,
                  fontFamily: 'RokkittBody',
                  fontWeight: FontWeight.w500,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 14),
              const _Rule(),
            ],
          ),
        ),
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 220,
    height: 3,
    child: DecoratedBox(decoration: BoxDecoration(color: kGold)),
  );
}

class XuongCauApp extends StatelessWidget {
  const XuongCauApp({super.key, required this.game});
  final GameViewModel game;

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'Xưởng Cầu',
      color: kAmber,
      debugShowCheckedModeBanner: false,
      textStyle: const TextStyle(
        color: kInk,
        fontFamily: 'RokkittBody',
        fontSize: 14,
      ),
      pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) {
        return PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        );
      },
      // AchievementHost tự bắt kết quả màn từ GameViewModel, đếm thống kê và hiện
      // điện tín/giấy thăng cấp; không cần sửa màn chơi (docs/achievements-api.md).
      home: AchievementHost(
        game: game,
        child: AppShell(game: game),
      ),
    );
  }
}
