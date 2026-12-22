// Startup, memory-trim and asset-budget checks (docs/performance-assets.md).
@Tags(['slow'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/ui/theme/motion.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/models.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/memory_pressure.dart';
import 'package:xuong_cau_flutter/data/startup_trace.dart';
import 'package:xuong_cau_flutter/main.dart';

void _mockPlatform() {
  for (final name in const [
    'xyz.luan/audioplayers',
    'xyz.luan/audioplayers.global',
  ]) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
  }
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
}

/// Channel that also supports [ReleasableChannel] and counts what happens.
class RelChannel implements AudioChannel, ReleasableChannel {
  RelChannel(this.log);
  final List<String> log;
  String? asset;
  bool disposed = false;
  int releases = 0;

  @override
  Future<void> configure({required bool loop, required bool lowLatency}) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setRate(double rate) async {}
  @override
  Future<void> play(String a) async {
    asset = a;
    log.add('play $a');
  }

  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> release() async {
    releases++;
    log.add('release $asset');
  }

  @override
  Future<void> dispose() async => disposed = true;
}

Future<void> settle() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _mockPlatform();
    StartupTrace.reset();
    StartupTrace.log = false;
    AudioService.setPerformanceTier(AudioPerformanceTier.high);
  });

  group('StartupTrace', () {
    test('records ordered marks and a summary', () {
      StartupTrace.begin();
      StartupTrace.mark('a');
      StartupTrace.mark('b');
      expect(StartupTrace.marks.map((m) => m.$1), ['a', 'b']);
      expect(StartupTrace.msOf('b')!, greaterThanOrEqualTo(StartupTrace.msOf('a')!));
      expect(StartupTrace.msOf('zzz'), isNull);
      expect(StartupTrace.summary(), startsWith('a='));
    });
  });

  group('boot', () {
    test('bootGame finishes fast and does not wait for audio', () async {
      StartupTrace.begin();
      final sw = Stopwatch()..start();
      final boot = await bootGame();
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(3000));
      // Audio players are created after the first frame, never during boot.
      expect(boot.sfx.ready, isFalse);
      expect(boot.sfx.livePlayers, 0);
      final order = StartupTrace.marks.map((m) => m.$1).toList();
      expect(order, containsAllInOrder(['store', 'game', 'gpu']));
      boot.music.release();
      boot.sfx.release();
    });

    testWidgets('splash shows at once and is replaced by the app', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(2712, 1220);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // bootGame áp nhịp chuyển cảnh từ Store (Vừa = 1.0): trả về hệ số test.
      addTearDown(() => Motion.slowdown.value = 0.01);
      final gate = Completer<void>();
      BootResult? seen;
      late BootResult real;
      await tester.pumpWidget(
        BootApp(
          boot: () async {
            await gate.future;
            real = await bootGame();
            return real;
          },
          onFirstFrame: (b) => seen = b,
        ),
      );
      expect(find.byKey(const ValueKey('boot_splash')), findsOneWidget);
      expect(seen, isNull);

      gate.complete();
      await tester.runAsync(() => Future<void>.delayed(
        const Duration(milliseconds: 300),
      ));
      await tester.pump();
      // Màn khởi động mờ dần sang app (Motion.splashFade) rồi mới gỡ: không
      // chớp tắt. (bootGame đặt Motion.slowdown theo Store = 1.0 nên là thời
      // lượng thật.)
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('boot_splash')), findsOneWidget);
      await tester.pump(Motion.scaled(Motion.splashFade) * 0.5);
      expect(find.byKey(const ValueKey('boot_splash')), findsOneWidget);
      await tester.pump(Motion.scaled(Motion.splashFade));
      expect(find.byKey(const ValueKey('boot_splash')), findsNothing);
      expect(seen, same(real));
      expect(StartupTrace.msOf('splash'), isNotNull);
      expect(StartupTrace.msOf('app-frame'), isNotNull);

      await tester.pumpWidget(const SizedBox());
      real.music.release();
      real.sfx.release();
    });
  });

  group('MemoryPressure', () {
    tearDown(MemoryPressure.clearHooks);

    test('calls every hook, survives a failing one, reports critical', () {
      final calls = <bool>[];
      MemoryPressure.register('ok', calls.add);
      MemoryPressure.register('bad', (_) => throw StateError('boom'));
      final n = MemoryPressure.trim(critical: true);
      expect(n, 1);
      expect(calls, [true]);
      MemoryPressure.unregister('ok');
      expect(MemoryPressure.names, ['bad']);
    });

    test('install is idempotent and the OS signal triggers a critical trim', () {
      MemoryPressure.install();
      MemoryPressure.install();
      expect(MemoryPressure.installed, isTrue);
      final calls = <bool>[];
      MemoryPressure.register('probe', calls.add);
      TestWidgetsFlutterBinding.instance.handleMemoryPressure();
      expect(calls, [true]);
      MemoryPressure.uninstall();
    });
  });

  group('audio memory', () {
    late List<String> log;
    late List<RelChannel> made;
    late SfxService sfx;
    late MusicService music;
    var now = 5000000;

    Future<void> boot() async {
      log = [];
      made = [];
      now = 5000000;
      AudioChannel make() {
        final c = RelChannel(log);
        made.add(c);
        return c;
      }

      sfx = SfxService(channelFactory: make, clock: () => now);
      music = MusicService(sfx, channelFactory: make, clock: () => now);
      await sfx.init();
      await music.init();
    }

    tearDown(() {
      music.release();
      sfx.release();
      AudioService.setPerformanceTier(AudioPerformanceTier.high);
    });

    test('the SFX pool is lazy: warm players first, more only on overlap', () async {
      await boot();
      expect(sfx.poolSize, 10);
      expect(sfx.livePlayers, 3);
      for (var i = 0; i < 12; i++) {
        now += 500; // never overlapping
        sfx.tap();
        await settle();
      }
      expect(sfx.livePlayers, 3);
      for (var i = 0; i < 30; i++) {
        now += 5; // overlapping spam across different cues
        sfx
          ..place(BridgeMaterial.steel)
          ..coin()
          ..stamp(true);
        await settle();
      }
      expect(sfx.livePlayers, lessThanOrEqualTo(10));
    });

    test('tier caps pool and ambience layers and shrinks live players', () async {
      await boot();
      AudioService.setPerformanceTier('low');
      expect(AudioService.performanceTier, AudioPerformanceTier.low);
      expect(sfx.poolSize, AudioPerformanceTier.low.sfxPool);
      expect(music.tier, AudioPerformanceTier.low);

      music.setScene(MusicScene.build);
      AudioService.setAmbience(
        biome: 'river',
        timeOfDay: 12,
        weather: 'storm',
        wind: 1,
        fire: 1,
      );
      for (var i = 0; i < 400; i++) {
        now += 40;
        music.step(40);
        await settle();
      }
      final ambience = made.where((c) => !c.disposed && (c.asset ?? '').contains('amb_') && !(c.asset ?? '').contains('tension')).length;
      expect(ambience, lessThanOrEqualTo(AudioPerformanceTier.low.ambienceVoices));

      var targets = 0;
      for (final id in music.voiceIds.where((v) => v != 'tension')) {
        if (music.voiceTarget(id) > 0.001 && !const {'menu', 'guitar', 'oldwest', 'run', 'win'}.contains(id)) targets++;
      }
      expect(targets, lessThanOrEqualTo(AudioPerformanceTier.low.ambienceVoices));
    });

    test('heavy cues are released after they end; short ones keep their sample', () async {
      await boot();
      // gust is a 6.5 s cue, ui_tap a ~150 ms one.
      sfx.playCue('gust');
      await settle();
      expect(log.where((l) => l.startsWith('play sfx/gust')), hasLength(1));
      now += 10000;
      sfx.tap();
      await settle();
      // trimMemory releases all idle samples; critical keeps only the warm players.
      now += 10000;
      sfx.trimMemory();
      await settle();
      expect(made.any((c) => c.releases > 0), isTrue);
      sfx.trimMemory(critical: true);
      expect(sfx.livePlayers, lessThanOrEqualTo(3));
    });

    test('music trim frees silent voices only', () async {
      await boot();
      music.setScene(MusicScene.menu);
      for (var i = 0; i < 100; i++) {
        now += 40;
        music.step(40);
        await settle();
      }
      final before = music.liveVoices;
      expect(before, greaterThan(0));
      music.setScene(MusicScene.none);
      for (var i = 0; i < 200; i++) {
        now += 40;
        music.step(40);
        await settle();
      }
      music.trimMemory();
      expect(music.liveVoices, 0);
    });

    test('AudioService.trimMemory reaches both services', () async {
      await boot();
      AudioService.trimMemory(critical: true);
      expect(sfx.livePlayers, lessThanOrEqualTo(3));
    });
  });

  group('asset budget', () {
    int sizeOf(String dir) => Directory(dir)
        .listSync(recursive: true)
        .whereType<File>()
        .fold(0, (a, f) => a + f.lengthSync());

    test('music and sfx stay inside the size budget', () {
      // After recompression (docs/performance-assets.md): 8.0 MB / 2.8 MB.
      expect(sizeOf('assets/music'), lessThan(8.3 * 1024 * 1024));
      expect(sizeOf('assets/sfx'), lessThan(3.0 * 1024 * 1024));
    });

    test('every ogg is a Vorbis stream and every wav a 16-bit mono PCM', () {
      for (final f in Directory('assets').listSync(recursive: true).whereType<File>()) {
        final bytes = f.readAsBytesSync();
        if (f.path.endsWith('.ogg')) {
          expect(String.fromCharCodes(bytes.sublist(0, 4)), 'OggS', reason: f.path);
        } else if (f.path.endsWith('.wav')) {
          expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF', reason: f.path);
          final bd = ByteData.sublistView(bytes);
          expect(bd.getUint16(22, Endian.little), 1, reason: '${f.path} channels');
          expect(bd.getUint16(34, Endian.little), 16, reason: '${f.path} bits');
          final rate = bd.getUint32(24, Endian.little);
          expect(rate == 44100 || rate == 22050, isTrue, reason: f.path);
        }
      }
    });

    test('loop wavs keep the duration the manifest declares', () {
      final manifest = File('assets/sfx/manifest.json').readAsStringSync();
      for (final name in const ['eng_sports', 'eng_suv', 'eng_truck', 'eng_fire', 'roll_deck', 'eng_delivery', 'roll_dirt', 'piston']) {
        final bytes = File('assets/sfx/$name.wav').readAsBytesSync();
        final bd = ByteData.sublistView(bytes);
        final rate = bd.getUint32(24, Endian.little);
        final dataLen = bd.getUint32(40, Endian.little);
        final ms = dataLen / 2 / rate * 1000;
        final m = RegExp('"$name.wav": \\{\\s*"ms": (\\d+)').firstMatch(manifest);
        expect(m, isNotNull, reason: name);
        expect((ms - int.parse(m!.group(1)!)).abs(), lessThan(5), reason: name);
      }
    });
  });
}
