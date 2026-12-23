@Tags(['fast'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/models.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';

class FakeChannel implements AudioChannel {
  FakeChannel(this.owner);
  final FakeBackend owner;
  String? asset;
  double volume = 0;
  double rate = 1;
  bool loop = false;
  bool lowLatency = false;
  bool playing = false;
  bool paused = false;
  bool disposed = false;
  int plays = 0;
  final List<String> assets = [];

  @override
  Future<void> configure({required bool loop, required bool lowLatency}) async {
    if (owner.configureFailures > 0) {
      owner.configureFailures--;
      throw StateError('audio setup failed');
    }
    this.loop = loop;
    this.lowLatency = lowLatency;
  }

  @override
  Future<void> setVolume(double v) async => volume = v;
  @override
  Future<void> setRate(double r) async => rate = r;
  @override
  Future<void> play(String a) async {
    final failures = owner.playFailures[a] ?? 0;
    if (failures > 0) {
      owner.playFailures[a] = failures - 1;
      throw StateError('audio playback failed');
    }
    asset = a;
    assets.add(a);
    plays++;
    playing = true;
    paused = false;
    owner.plays.add(a);
  }

  @override
  Future<void> pause() async => paused = true;
  @override
  Future<void> resume() async => paused = false;
  @override
  Future<void> stop() async => playing = false;
  @override
  Future<void> dispose() async {
    disposed = true;
    playing = false;
  }
}

class FakeBackend {
  final List<FakeChannel> channels = [];
  final List<String> plays = [];
  int now = 1000000;
  int configureFailures = 0;
  final playFailures = <String, int>{};
  FakeChannel make() {
    final c = FakeChannel(this);
    channels.add(c);
    return c;
  }

  Iterable<FakeChannel> get live => channels.where((c) => !c.disposed);
  FakeChannel? byAsset(String asset) {
    for (final c in live) {
      if (c.asset == asset) return c;
    }
    return null;
  }

  int count(Pattern p) => plays.where((a) => a.contains(p)).length;
}

/// Deterministic timers driven by the fake clock (thunder delay).
class FakeTimers {
  final List<_FakeTimer> _q = [];
  int get pending => _q.where((t) => t.isActive).length;

  Timer make(FakeBackend b, Duration d, void Function() f) {
    final t = _FakeTimer(b.now + d.inMilliseconds, f);
    _q.add(t);
    return t;
  }

  /// Advances the fake clock by [ms], firing due timers in order.
  void advance(FakeBackend b, int ms) {
    final end = b.now + ms;
    while (true) {
      _FakeTimer? next;
      for (final t in _q) {
        if (t.isActive && t.at <= end && (next == null || t.at < next.at)) {
          next = t;
        }
      }
      if (next == null) break;
      if (next.at > b.now) b.now = next.at;
      next.fire();
    }
    _q.removeWhere((t) => !t.isActive);
    b.now = end;
  }
}

class _FakeTimer implements Timer {
  _FakeTimer(this.at, this.f);
  final int at;
  final void Function() f;
  bool _active = true;
  void fire() {
    _active = false;
    f();
  }

  @override
  void cancel() => _active = false;
  @override
  bool get isActive => _active;
  @override
  int get tick => 0;
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

class _Weather {
  const _Weather(this.name);
  final String name;
  @override
  String toString() => 'WeatherKind.$name';
}

VehicleFrame vehicle(double x, {VehicleType type = VehicleType.sports}) =>
    VehicleFrame(
      id: 'v',
      type: type,
      color: 0xFFAA0000,
      x: x,
      y: 0,
      angle: 0,
      wheelRotation: 0,
      active: true,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeBackend fake;
  late SfxService sfx;
  late MusicService music;
  late FakeTimers timers;

  Future<void> boot({
    bool initMusic = true,
    int configureFailures = 0,
  }) async {
    fake = FakeBackend()..configureFailures = configureFailures;
    timers = FakeTimers();
    sfx = SfxService(
      channelFactory: fake.make,
      clock: () => fake.now,
      timerFactory: (d, f) => timers.make(fake, d, f),
    );
    music = MusicService(sfx, channelFactory: fake.make, clock: () => fake.now);
    await sfx.init();
    if (initMusic) await music.init();
  }

  tearDown(() {
    music.release();
    sfx.release();
  });

  group('asset integrity', () {
    test('manifest, files, cues and credits agree', () async {
      final manifest =
          jsonDecode(File('assets/sfx/manifest.json').readAsStringSync())
              as Map<String, dynamic>;
      final files = (manifest['files'] as Map<String, dynamic>).keys.toSet();
      for (final f in files) {
        expect(File('assets/sfx/$f').existsSync(), isTrue, reason: f);
        final ms = (manifest['files'][f]['ms'] as num).toInt();
        expect(ms, greaterThan(20), reason: f);
      }
      final onDisk = Directory('assets/sfx')
          .listSync()
          .map((e) => e.uri.pathSegments.last)
          .where((n) => n.endsWith('.ogg') || n.endsWith('.wav'))
          .toSet();
      expect(onDisk.difference(files), isEmpty, reason: 'not in manifest');

      fake = FakeBackend();
      sfx = SfxService(channelFactory: fake.make, clock: () => fake.now);
      music = MusicService(sfx, channelFactory: fake.make);
      await sfx.init();
      for (final cue in SfxService.requiredCues) {
        expect(sfx.variantCount(cue), greaterThan(0), reason: 'cue $cue');
      }
      for (final a in MusicService.assetPaths) {
        expect(File('assets/$a').existsSync(), isTrue, reason: a);
      }
      for (final a in const [
        'sfx/eng_sports.wav',
        'sfx/eng_suv.wav',
        'sfx/eng_delivery.wav',
        'sfx/eng_truck.wav',
        'sfx/eng_fire.wav',
        'sfx/roll_deck.wav',
        'sfx/roll_dirt.wav',
      ]) {
        expect(File('assets/$a').existsSync(), isTrue, reason: a);
      }

      final credits = File('../docs/CREDITS.md');
      if (credits.existsSync()) {
        final text = credits.readAsStringSync();
        for (final f in onDisk) {
          final base = f.replaceAll(RegExp(r'_\d+(?=\.)'), '');
          final stem = base.substring(0, base.lastIndexOf('.'));
          expect(text.contains(stem), isTrue, reason: 'CREDITS lacks $stem');
        }
        for (final a in MusicService.assetPaths) {
          expect(text.contains(a.split('/').last), isTrue, reason: a);
        }
      }
    });

    test('pubspec declares both audio folders', () {
      final y = File('pubspec.yaml').readAsStringSync();
      expect(y, contains('assets/sfx/'));
      expect(y, contains('assets/music/'));
    });
  });

  group('without plugin / before init', () {
    test('every call is a safe no-op and creates no timers or players', () {
      fake = FakeBackend();
      sfx = SfxService(channelFactory: fake.make, clock: () => fake.now);
      music = MusicService(
        sfx,
        channelFactory: fake.make,
        clock: () => fake.now,
      );
      sfx
        ..tap()
        ..confirm()
        ..trigger()
        ..selectBeam(BridgeMaterial.steel)
        ..snap()
        ..place(BridgeMaterial.wood)
        ..remove()
        ..lever()
        ..breakBeam(BridgeMaterial.cable)
        ..splash(true)
        ..stamp(true)
        ..coins(count: 3)
        ..whistle()
        ..hawk(0.5)
        ..setStrain(0.9)
        ..thunder(distance: 1)
        ..countdown(0)
        ..result(true, 3)
        ..stopLoops()
        ..pause()
        ..resume();
      music
        ..setScene(MusicScene.play)
        ..setAmbience(biome: 'alpine', timeOfDay: 3, weather: 'storm', wind: 1)
        ..setFire(1)
        ..duck(true)
        ..clearDuck()
        ..result(false)
        ..pause()
        ..resume();
      AudioService.setAmbience(weather: 'rain');
      AudioService.thunder();
      AudioService.setStrain(0.5);
      AudioService.setFire(0.2);
      expect(fake.channels, isEmpty);
    });

    test('the facade is a no-op once services are released', () {
      fake = FakeBackend();
      sfx = SfxService(channelFactory: fake.make);
      music = MusicService(sfx, channelFactory: fake.make);
      expect(AudioService.sfx, same(sfx));
      expect(AudioService.music, same(music));
      music.release();
      sfx.release();
      expect(AudioService.sfx, isNull);
      expect(AudioService.music, isNull);
      AudioService.thunder();
      AudioService.setAmbience(weather: 'storm');
      AudioService.play('coin');
    });
  });

  group('SfxService', () {
    test('one broken warm player does not disable effects', () async {
      await boot(initMusic: false, configureFailures: 1);
      expect(sfx.ready, isTrue);
      expect(fake.channels.first.disposed, isTrue);
      sfx.tap();
      await settle();
      expect(fake.plays.single, startsWith('sfx/ui_tap_'));
    });

    test('plays variants from a bounded pool', () async {
      await boot(initMusic: false);
      expect(sfx.ready, isTrue);
      expect(sfx.poolSize, 10);
      sfx.tap();
      await settle();
      expect(fake.plays.single, startsWith('sfx/ui_'));
      for (var i = 0; i < 400; i++) {
        fake.now += 7;
        sfx
          ..tap()
          ..place(BridgeMaterial.steel)
          ..breakBeam(BridgeMaterial.wood)
          ..selectBeam(BridgeMaterial.cable)
          ..snap()
          ..impact(5)
          ..coin()
          ..stamp(i.isEven);
      }
      await settle();
      expect(fake.channels.length, lessThanOrEqualTo(10));
    });

    test('limiter drops same-cue spam within the gap', () async {
      await boot(initMusic: false);
      for (var i = 0; i < 20; i++) {
        sfx.error();
      }
      await settle();
      expect(fake.count('reject'), lessThanOrEqualTo(1));
    });

    test('mute, zero volume and release silence everything', () async {
      await boot(initMusic: false);
      sfx.muted = true;
      sfx.tap();
      sfx.stamp(true);
      await settle();
      expect(fake.plays, isEmpty);
      sfx.muted = false;
      sfx.volume = 0;
      sfx.tap();
      await settle();
      expect(fake.plays, isEmpty);
      sfx.volume = 0.8;
      sfx.release();
      sfx.tap();
      await settle();
      expect(fake.plays, isEmpty);
      expect(fake.channels.every((c) => c.disposed), isTrue);
    });

    test('pause blocks sounds until resume', () async {
      await boot(initMusic: false);
      sfx.pause();
      sfx.tap();
      await settle();
      expect(fake.plays, isEmpty);
      sfx.resume();
      fake.now += 100;
      sfx.tap();
      await settle();
      expect(fake.plays, hasLength(1));
    });

    test(
      'setStrain: no creaks at rest, more and louder when strained',
      () async {
        await boot(initMusic: false);
        int creaks() => fake.plays
            .where(
              (a) =>
                  a.contains('creak') ||
                  a.contains('groan') ||
                  a.contains('crack'),
            )
            .length;
        for (var i = 0; i < 300; i++) {
          fake.now += 100;
          sfx.setStrain(0.1);
        }
        await settle();
        expect(creaks(), 0);

        fake.plays.clear();
        for (var i = 0; i < 100; i++) {
          fake.now += 100; // 10 s
          sfx.setStrain(0.4);
        }
        await settle();
        final mid = creaks();
        expect(mid, greaterThan(0));

        fake.plays.clear();
        for (var i = 0; i < 100; i++) {
          fake.now += 100;
          sfx.setStrain(1.0);
        }
        await settle();
        final high = creaks();
        expect(high, greaterThan(mid));
        expect(fake.count('crack_'), greaterThan(0));

        fake.plays.clear();
        for (var i = 0; i < 100; i++) {
          fake.now += 100;
          sfx.setStrain(0);
        }
        await settle();
        expect(creaks(), lessThanOrEqualTo(4)); // smoothing tail only
        expect(sfx.strainLevel, 0);
        fake.plays.clear();
        for (var i = 0; i < 100; i++) {
          fake.now += 100;
          sfx.setStrain(0);
        }
        await settle();
        expect(creaks(), 0); // fully silent afterwards
      },
    );

    test('strain material picks matching sounds', () async {
      await boot(initMusic: false);
      for (var i = 0; i < 200; i++) {
        fake.now += 100;
        sfx.setStrain(0.6, material: BridgeMaterial.cable);
      }
      await settle();
      expect(fake.count('rope_creak'), greaterThan(3));
    });

    test(
      'thunder: overhead is almost at once, far one is delayed and cancellable',
      () async {
        await boot();
        music.setScene(MusicScene.play);
        await settle();
        sfx.thunder(distance: 0);
        await settle();
        expect(fake.count('thunder_'), 0); // 120 ms flash-to-bang minimum
        timers.advance(fake, 200);
        await settle();
        expect(fake.count('thunder_1') + fake.count('thunder_2'), 1);

        // Far flash a long time later: the rumble comes ~3 s after the flash.
        timers.advance(fake, 30000);
        fake.plays.clear();
        sfx.thunder(distance: 1);
        timers.advance(fake, 1500);
        await settle();
        expect(fake.count('thunder_'), 0);
        timers.advance(fake, 2500);
        await settle();
        expect(fake.count('thunder_5') + fake.count('thunder_6'), 1);

        timers.advance(fake, 30000);
        fake.plays.clear();
        sfx.thunder(distance: 1);
        expect(timers.pending, 1);
        sfx.release(); // cancels the pending timer
        timers.advance(fake, 10000);
        await settle();
        expect(fake.count('thunder_'), 0);
      },
    );

    test('thunder: distance picks near / mid / far variants', () async {
      await boot();
      music.setScene(MusicScene.play);
      final seen = <double, Set<String>>{};
      for (final d in [0.05, 0.45, 0.9]) {
        for (var i = 0; i < 12; i++) {
          timers.advance(fake, 40000);
          fake.plays.clear();
          sfx.thunder(distance: d);
          timers.advance(fake, 4000);
          await settle();
          seen
              .putIfAbsent(d, () => {})
              .addAll(fake.plays.where((a) => a.contains('thunder_')));
        }
      }
      bool only(double d, List<int> n) => seen[d]!.every(
        (a) => n.any((k) => a.endsWith('thunder_$k.ogg')),
      );
      expect(only(0.05, [1, 2]), isTrue, reason: '${seen[0.05]}');
      expect(only(0.45, [3, 4]), isTrue, reason: '${seen[0.45]}');
      expect(only(0.9, [5, 6]), isTrue, reason: '${seen[0.9]}');
      expect(seen[0.05]!.length, 2); // variants alternate, never the same twice
    });

    test('thunder: spaced 8-15 s apart, never overlapping, no flicker', () async {
      await boot();
      music.setScene(MusicScene.play);
      final manifest =
          jsonDecode(File('assets/sfx/manifest.json').readAsStringSync())
              as Map<String, dynamic>;
      int lenOf(String asset) =>
          (manifest['files'][asset.split('/').last]['ms'] as num).toInt();
      final starts = <int>[];
      final ends = <int>[];
      var seenPlays = 0;
      // The scene's lightning: two flashes ~0.25 s apart every 19 s plus a
      // second independent source, i.e. up to 4 calls per cycle.
      for (var t = 0; t < 200000; t += 50) {
        if (t % 19000 == 0 || t % 19000 == 250 || t % 7300 == 0) {
          sfx.thunder(distance: (t % 5) / 5 + 0.1, intensity: 0.8);
        }
        timers.advance(fake, 50);
        await settle();
        final n = fake.count('thunder_');
        if (n > seenPlays) {
          seenPlays = n;
          starts.add(fake.now);
          ends.add(
            fake.now + lenOf(fake.plays.lastWhere((a) => a.contains('thunder_'))),
          );
        }
      }
      expect(starts.length, greaterThan(6));
      expect(starts.length, lessThanOrEqualTo(200000 ~/ 8000 + 1));
      for (var i = 1; i < starts.length; i++) {
        expect(starts[i] - starts[i - 1], greaterThanOrEqualTo(8000));
        expect(starts[i], greaterThanOrEqualTo(ends[i - 1] + 1000));
      }
      // Two calls in the same instant make one thunder.
      timers.advance(fake, 40000);
      fake.plays.clear();
      sfx
        ..thunder(distance: 0.5)
        ..thunder(distance: 0.2);
      timers.advance(fake, 4000);
      await settle();
      expect(fake.count('thunder_'), 1);
    });

    test('thunder ducks music and ambience, then releases', () async {
      await boot();
      music.setVolume(1.0);
      music.setScene(MusicScene.play);
      music.setAmbience(weather: 'storm', wind: 0.9);
      for (var i = 0; i < 100; i++) {
        music.step(40);
        await settle();
      }
      expect(music.musicDuck, 1.0);
      expect(music.ambienceDuck, 1.0);
      sfx.thunder(distance: 0.1);
      timers.advance(fake, 600);
      for (var i = 0; i < 20; i++) {
        music.step(40);
      }
      expect(music.musicDuck, lessThan(0.75));
      expect(music.ambienceDuck, lessThan(0.92));
      expect(music.ambienceDuck, greaterThanOrEqualTo(0.5));
      for (var i = 0; i < 250; i++) {
        music.step(40);
      }
      expect(music.musicDuck, closeTo(1.0, 0.01));
      expect(music.ambienceDuck, closeTo(1.0, 0.005));
    });

    test(
      'thunder stays silent when the music/ambience switch is off',
      () async {
        await boot();
        music.setScene(MusicScene.play);
        music.setEnabled(false);
        await settle();
        sfx.thunder(distance: 0);
        await settle();
        expect(fake.count('thunder_'), 0);
      },
    );

    test('wheels create loops and stopLoops/pause stop them', () async {
      await boot(initMusic: false);
      sfx.wheels(vehicle(2.0), 1.9, 0.016, 0, 10, 0.2);
      await settle();
      expect(fake.byAsset('sfx/eng_sports.wav'), isNotNull);
      expect(fake.byAsset('sfx/roll_deck.wav'), isNotNull);
      expect(fake.byAsset('sfx/eng_sports.wav')!.loop, isTrue);
      sfx.pause();
      await settle();
      expect(fake.byAsset('sfx/eng_sports.wav')!.playing, isFalse);
      expect(fake.byAsset('sfx/roll_deck.wav')!.playing, isFalse);
    });

    test('wheels turn bridge stress into creaking', () async {
      await boot(initMusic: false);
      var x = 1.0;
      for (var i = 0; i < 200; i++) {
        fake.now += 50;
        sfx.wheels(vehicle(x + 0.05), x, 0.05, 0, 100, 0.95);
        x += 0.05;
      }
      await settle();
      expect(
        fake.plays.where((a) => a.contains('creak') || a.contains('groan')),
        isNotEmpty,
      );
    });

    test('release disposes loops and pool', () async {
      await boot(initMusic: false);
      sfx.wheels(vehicle(2.0), 1.9, 0.016, 0, 10, 0.2);
      await settle();
      sfx.release();
      await settle();
      expect(fake.live, isEmpty);
    });
  });

  group('MusicService', () {
    testWidgets('retries music when the first native play fails', (tester) async {
      // rootBundle and binary asset loading need the real event loop.
      await tester.runAsync(boot);
      const asset = 'music/menu_settlement.ogg';
      fake.playFailures[asset] = 1;
      music.setScene(MusicScene.menu);
      await tester.pump();
      expect(fake.byAsset(asset), isNull);

      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(fake.byAsset(asset)?.playing, isTrue);
      expect(fake.count(asset), 1);
      music.release();
      sfx.release();
    });

    test('menu music + ambience fade in through live players', () async {
      await boot();
      music.setVolume(1.0);
      music.setScene(MusicScene.menu);
      await settle();
      for (var i = 0; i < 80; i++) {
        music.step(40);
        await settle();
      }
      expect(music.voiceTarget('menu'), 1.0);
      expect(music.voiceGain('menu'), 1.0);
      final ch = fake.byAsset('music/menu_settlement.ogg')!;
      expect(ch.loop, isTrue);
      expect(ch.volume, closeTo(0.55, 0.02));
      expect(fake.byAsset('music/amb_desert.ogg'), isNotNull);
      expect(music.liveVoices, lessThanOrEqualTo(MusicService.maxLiveVoices));
    });

    test('scene change cross-fades and idles the old track', () async {
      await boot();
      music.setVolume(1.0);
      music.setScene(MusicScene.menu);
      for (var i = 0; i < 80; i++) {
        music.step(40);
        await settle();
      }
      music.setScene(MusicScene.play);
      await settle();
      music.step(900);
      await settle();
      expect(music.voiceGain('menu'), inExclusiveRange(0.0, 1.0));
      expect(music.voiceGain('guitar'), inExclusiveRange(0.0, 1.0));
      for (var i = 0; i < 80; i++) {
        music.step(40);
        await settle();
      }
      expect(music.voiceGain('menu'), 0);
      expect(music.voiceGain('guitar'), 1);
      expect(fake.byAsset('music/menu_settlement.ogg')!.paused, isTrue);
      expect(fake.byAsset('music/build_guitar.ogg')!.paused, isFalse);
    });

    test('in-level music follows countdown, result and clearDuck', () async {
      await boot();
      music.setScene(MusicScene.play);
      expect(music.effectiveScene, MusicScene.build);
      sfx.countdown(0);
      expect(music.effectiveScene, MusicScene.run);
      expect(music.currentTrack, 'run');
      sfx.result(true, 3);
      expect(music.effectiveScene, MusicScene.win);
      expect(music.currentTrack, 'win');
      music.clearDuck();
      expect(music.effectiveScene, MusicScene.build);
      sfx.countdown(0);
      sfx.result(false, 0);
      expect(music.effectiveScene, MusicScene.lose);
      music.setScene(MusicScene.menu);
      expect(music.effectiveScene, MusicScene.menu);
    });

    test('build music changes with the time of day', () async {
      await boot();
      music.setScene(MusicScene.build);
      music.setAmbience(timeOfDay: 11, weather: 'day', biome: 'daylight');
      expect(music.currentTrack, 'guitar');
      music.setAmbience(timeOfDay: 17.8);
      expect(music.currentTrack, 'oldwest');
      music.setAmbience(timeOfDay: 23, weather: 'night');
      expect(music.currentTrack, 'guitar');
    });

    test('tension layer follows strain only during the run', () async {
      await boot();
      music.setScene(MusicScene.play);
      sfx.setStrain(1.0);
      music.step(100);
      expect(music.voiceTarget('tension'), 0);
      sfx.countdown(0);
      for (var i = 0; i < 6; i++) {
        sfx.setStrain(1.0);
      }
      music.step(100);
      expect(music.voiceTarget('tension'), greaterThan(0.5));
      sfx.setStrain(0);
      for (var i = 0; i < 80; i++) {
        sfx.setStrain(0);
      }
      music.step(100);
      expect(music.voiceTarget('tension'), 0);
    });

    test('ducking dips on important sfx and recovers', () async {
      await boot();
      music.setVolume(1.0);
      music.setScene(MusicScene.menu);
      for (var i = 0; i < 80; i++) {
        music.step(40);
        await settle();
      }
      final ch = fake.byAsset('music/menu_settlement.ogg')!;
      final calm = ch.volume;
      sfx.breakBeam(BridgeMaterial.wood);
      for (var i = 0; i < 10; i++) {
        music.step(40);
        await settle();
      }
      expect(ch.volume, lessThan(calm * 0.7));
      for (var i = 0; i < 200; i++) {
        music.step(40);
        await settle();
      }
      expect(ch.volume, closeTo(calm, calm * 0.06));
    });

    test('setAmbience maps weather and time of day to layers', () async {
      await boot();
      music.setScene(MusicScene.play);
      music.setAmbience(
        biome: 'daylight',
        timeOfDay: 12,
        weather: 'day',
        wind: 0.2,
      );
      music.step(10);
      expect(music.voiceTarget('birds'), greaterThan(0.3));
      expect(music.voiceTarget('night'), 0);
      expect(music.voiceTarget('rain'), 0);
      expect(music.voiceTarget('windHigh'), 0);

      music.setAmbience(timeOfDay: 23.5, weather: const _Weather('night'));
      music.step(10);
      expect(music.voiceTarget('night'), greaterThan(0.5));
      expect(music.voiceTarget('birds'), 0);

      music.setAmbience(
        timeOfDay: 14,
        weather: const _Weather('storm'),
        wind: 0.9,
      );
      music.step(10);
      expect(music.voiceTarget('rainHeavy'), greaterThan(0.5));
      expect(music.voiceTarget('rain'), 0);
      expect(music.voiceTarget('windHigh'), greaterThan(0.35));
      expect(music.voiceTarget('windLow'), 0);
      expect(music.voiceTarget('birds'), 0);
      expect(music.voiceTarget('night'), 0);

      music.setAmbience(weather: 'rain');
      music.step(10);
      expect(music.voiceTarget('rain'), inExclusiveRange(0.4, 0.9));
      expect(music.voiceTarget('rainHeavy'), 0);
      expect(music.voiceTarget('windHigh'), 0);

      music.setAmbience(weather: 'day', fire: 0);
      expect(music.voiceTarget('fire'), 0);
      music.setFire(1.0);
      music.step(10);
      expect(music.voiceTarget('fire'), greaterThan(0.7));
      music.setFire(0);
      music.setAmbience(biome: 'alpine', wind: 0.1);
      music.step(10);
      expect(music.voiceTarget('stream'), greaterThan(0.3));
    });

    test('never exceeds the live player cap', () async {
      await boot();
      final weathers = ['day', 'night', 'rain', 'storm'];
      final scenes = [
        MusicScene.menu,
        MusicScene.build,
        MusicScene.run,
        MusicScene.win,
        MusicScene.lose,
        MusicScene.play,
      ];
      var k = 0;
      for (var i = 0; i < 60; i++) {
        music.setScene(scenes[i % scenes.length]);
        music.setAmbience(
          biome: ['daylight', 'sunset', 'alpine', 'river'][i % 4],
          timeOfDay: (i * 3.7) % 24,
          weather: weathers[i % 4],
          wind: (i % 5) / 4,
          fire: (i % 3) / 2,
        );
        sfx.setStrain((i % 7) / 6);
        for (var j = 0; j < 12; j++) {
          music.step(50);
          await settle();
          k++;
          expect(
            music.liveVoices,
            lessThanOrEqualTo(MusicService.maxLiveVoices),
          );
        }
      }
      expect(k, greaterThan(100));
      expect(
        fake.live.where((c) => c.asset?.startsWith('music/') ?? false).length,
        lessThanOrEqualTo(MusicService.maxLiveVoices),
      );
    });

    Future<void> run(int ms) async {
      for (var t = 0; t < ms; t += 40) {
        music.step(40);
        await settle();
      }
    }

    test('layer budget per weather and context (and per tier)', () async {
      const budget = {
        // weather: [build, run]
        'day': [4, 3],
        'night': [4, 3],
        'rain': [3, 2],
        'storm': [3, 2],
      };
      await boot();
      for (final tier in AudioPerformanceTier.values) {
        music.setPerformanceTier(tier);
        final cap = switch (tier) {
          AudioPerformanceTier.low => 2,
          AudioPerformanceTier.medium => 3,
          AudioPerformanceTier.high => 4,
        };
        for (final w in budget.keys) {
          for (final biome in ['daylight', 'sunset', 'alpine', 'river']) {
            for (final h in [3.0, 8.0, 12.0, 18.5, 23.0]) {
              for (final fire in [0.0, 1.0]) {
                for (final scene in [
                  MusicScene.menu,
                  MusicScene.build,
                  MusicScene.run,
                ]) {
                  music.setScene(scene);
                  music.setAmbience(
                    biome: biome,
                    timeOfDay: h,
                    weather: w,
                    wind: 0.9,
                    water: 0.95,
                    fire: fire,
                  );
                  music.step(1);
                  final n = music.activeLayers.length;
                  final max = scene == MusicScene.menu
                      ? 2
                      : budget[w]![scene == MusicScene.run ? 1 : 0];
                  expect(
                    n,
                    lessThanOrEqualTo(cap < max ? cap : max),
                    reason: '$tier $w $biome $h $scene fire=$fire '
                        '${music.activeLayers}',
                  );
                  expect(n, greaterThan(0));
                }
              }
            }
          }
        }
      }
    });

    test('rain and storm are clean: one rain bed, no birds/crickets/desert', () async {
      await boot();
      music.setScene(MusicScene.build);
      music.setAmbience(timeOfDay: 22, weather: 'rain', wind: 0.23);
      music.step(1);
      expect(music.activeLayers, unorderedEquals(['rain', 'windLow']));
      music.setAmbience(timeOfDay: 12, weather: 'storm', wind: 0.84);
      music.step(1);
      expect(music.activeLayers, unorderedEquals(['rainHeavy', 'windHigh']));
      music.setAmbience(water: 0.95); // rapids of Màn 12
      music.step(1);
      expect(
        music.activeLayers,
        unorderedEquals(['rainHeavy', 'windHigh', 'stream']),
      );
      // Night with clear sky: crickets, but no rain layers.
      music.setAmbience(timeOfDay: 23, weather: 'night', water: 0.3);
      music.step(1);
      expect(music.activeLayers, contains('night'));
      expect(music.activeLayers, isNot(contains('rain')));
      expect(music.activeLayers, isNot(contains('rainHeavy')));
    });

    test('music is nearly off in a storm and eases back in clear weather', () async {
      await boot();
      music.setVolume(1.0);
      music.setScene(MusicScene.play);
      music.setAmbience(timeOfDay: 12, weather: 'day');
      await run(5000);
      final day = fake.byAsset('music/build_guitar.ogg')!.volume;
      expect(day, greaterThan(0.3));
      music.setAmbience(weather: 'storm', wind: 0.9);
      await run(6000);
      final storm = fake.byAsset('music/build_guitar.ogg')!.volume;
      expect(storm, lessThan(day * 0.2));
      expect(music.musicScale, closeTo(0.12, 0.01));
      sfx.countdown(0); // test run: a little more music, still low
      await run(6000);
      expect(music.musicScale, closeTo(0.30, 0.01));
      music.setAmbience(weather: 'day');
      sfx.result(true, 3); // victory theme is never ducked by the weather
      await run(6000);
      expect(music.musicScale, 1.0);
    });

    test('weather change cross-fades over 3+ seconds, no sudden jump', () async {
      await boot();
      music.setVolume(1.0);
      music.setScene(MusicScene.build);
      music.setAmbience(timeOfDay: 12, weather: 'day', wind: 0.2);
      await run(8000);
      final bed = fake.byAsset('music/amb_desert.ogg')!;
      final bedDay = bed.volume;
      expect(bedDay, greaterThan(0.3));
      music.setAmbience(weather: 'rain', wind: 0.23);
      var tIn = 0;
      var prev = 0.0;
      var maxStep = 0.0;
      for (var t = 40; t <= 8000; t += 40) {
        music.step(40);
        await settle();
        final r = fake.byAsset('music/amb_rain.ogg');
        final v = r?.volume ?? 0.0;
        if (v - prev > maxStep) maxStep = v - prev;
        prev = v;
        if (tIn == 0 && music.voiceGain('rain') >= music.voiceTarget('rain')) {
          tIn = t;
        }
      }
      expect(tIn, greaterThanOrEqualTo(3000));
      expect(tIn, lessThanOrEqualTo(4500));
      expect(maxStep, lessThan(0.02)); // per 40 ms
      expect(music.voiceGain('bed'), 0);
      // the old bed took as long to go away
      music.setAmbience(weather: 'day');
      var tOut = 0;
      for (var t = 40; t <= 8000; t += 40) {
        music.step(40);
        await settle();
        if (tOut == 0 && music.voiceGain('rain') == 0) tOut = t;
      }
      expect(tOut, greaterThanOrEqualTo(3000));
    });

    test('repeated identical setAmbience calls leave the mixer asleep', () async {
      await boot();
      music.setScene(MusicScene.build);
      music.setAmbience(
        biome: 'daylight',
        timeOfDay: 12,
        weather: 'storm',
        wind: 0.84,
      );
      await run(9000);
      expect(music.ticking, isFalse);
      final before = fake.channels.length;
      for (var i = 0; i < 200; i++) {
        music.setAmbience(
          biome: 'daylight',
          timeOfDay: 12.01,
          weather: 'storm',
          wind: 0.841,
          water: null,
        );
      }
      expect(music.ticking, isFalse);
      await run(2000);
      expect(fake.channels.length, before);
    });

    test('no loop is ever played twice at the same time', () async {
      await boot();
      music.setScene(MusicScene.play);
      final weathers = ['day', 'rain', 'storm', 'night', 'storm', 'rain'];
      for (var i = 0; i < 90; i++) {
        music.setAmbience(
          timeOfDay: (i * 1.7) % 24,
          weather: weathers[i % weathers.length],
          wind: (i % 4) / 3,
          water: i % 5 == 0 ? 0.95 : null,
        );
        if (i == 40) sfx.countdown(0);
        await run(700);
        final playing = fake.live
            .where((c) => c.playing && !c.paused && c.loop)
            .map((c) => c.asset)
            .toList();
        expect(playing.toSet().length, playing.length, reason: '$playing');
        final owned = music.liveLayerAssets;
        expect(owned.toSet().length, owned.length);
      }
    });

    test('endless weather changes leak no players or timers', () async {
      await boot();
      music.setScene(MusicScene.play);
      final weathers = ['day', 'rain', 'storm', 'night'];
      for (var i = 0; i < 400; i++) {
        music.setAmbience(
          weather: weathers[(i * 7) % 4],
          timeOfDay: (i * 0.9) % 24,
          wind: (i % 6) / 5,
        );
        if (i % 50 == 20) sfx.countdown(0);
        if (i % 50 == 40) music.clearDuck();
        sfx.thunder(distance: (i % 10) / 10);
        timers.advance(fake, 900);
        await run(80);
        expect(music.liveVoices, lessThanOrEqualTo(MusicService.maxLiveVoices));
        expect(timers.pending, lessThanOrEqualTo(1));
      }
      // Players are recycled, not accumulated: music/ambience cap + one-shot
      // pool + the three vehicle loops.
      expect(
        fake.live.length,
        lessThanOrEqualTo(MusicService.maxLiveVoices + 10 + 3),
      );
      music.release();
      sfx.release();
      await settle();
      expect(fake.live, isEmpty);
      expect(timers.pending, 0);
    });

    test('a moving vehicle gently lowers rain/wind/music, then restores', () async {
      await boot();
      music.setVolume(1.0);
      music.setScene(MusicScene.play);
      music.setAmbience(weather: 'storm', wind: 0.9);
      sfx.countdown(0);
      await run(8000);
      final rain = fake.byAsset('music/amb_rain_heavy.ogg')!;
      final calm = rain.volume;
      expect(calm, greaterThan(0.2));
      for (var i = 0; i < 40; i++) {
        fake.now += 100;
        sfx.wheels(vehicle(2.0 + i * 0.1), 1.9 + i * 0.1, 0.016, 0, 40, 0.2);
        music.step(100);
        await settle();
      }
      expect(music.vehicleTrim, 1.0);
      expect(rain.volume, lessThan(calm * 0.75));
      expect(rain.volume, greaterThan(calm * 0.55)); // gentle, not a mute
      // The truck is clearly louder than before: engine above the idle level.
      expect(fake.byAsset('sfx/eng_sports.wav')!.volume, greaterThan(0.45));
      sfx.stopLoops();
      await run(6000);
      expect(music.vehicleTrim, 0.0);
      expect(rain.volume, closeTo(calm, calm * 0.03));
    });

    test('engine, wheels and creaks stand clear of the storm bed', () async {
      await boot();
      music.setVolume(0.7);
      music.setScene(MusicScene.play);
      music.setAmbience(weather: 'storm', wind: 0.84);
      sfx.countdown(0);
      for (var i = 0; i < 60; i++) {
        fake.now += 100;
        sfx.setStrain(0.8, material: BridgeMaterial.wood);
        sfx.wheels(vehicle(2.0 + i * 0.1), 1.9 + i * 0.1, 0.016, 0, 40, 0.9);
        music.step(100);
        await settle();
      }
      final eng = fake.byAsset('sfx/eng_sports.wav')!.volume;
      final roll = fake.byAsset('sfx/roll_deck.wav')!.volume;
      final rain = fake.byAsset('music/amb_rain_heavy.ogg')!.volume;
      expect(eng, greaterThan(rain));
      expect(roll, greaterThan(rain * 1.2));
      expect(fake.plays.where((a) => a.contains('creak') || a.contains('groan')), isNotEmpty);
    });

    test('pause/resume pauses every player and mutes it', () async {
      await boot();
      music.setScene(MusicScene.menu);
      music.setAmbience(fire: 1, weather: 'rain');
      for (var i = 0; i < 40; i++) {
        music.step(40);
        await settle();
      }
      final active = fake.live.where((c) => c.playing && !c.paused).toList();
      expect(active, isNotEmpty);
      music.pause();
      await settle();
      expect(active.every((c) => c.paused), isTrue);
      expect(active.every((c) => c.volume == 0), isTrue);
      music.resume();
      for (var i = 0; i < 20; i++) {
        music.step(40);
        await settle();
      }
      expect(active.any((c) => !c.paused && c.volume > 0), isTrue);
    });

    test('setEnabled(false) silences and keeps state', () async {
      await boot();
      music.setScene(MusicScene.menu);
      for (var i = 0; i < 40; i++) {
        music.step(40);
        await settle();
      }
      music.setEnabled(false);
      await settle();
      expect(fake.live.where((c) => c.playing && !c.paused), isEmpty);
      music.setEnabled(true);
      for (var i = 0; i < 5; i++) {
        music.step(40);
        await settle();
      }
      expect(fake.live.where((c) => c.playing && !c.paused), isNotEmpty);
    });

    test('release disposes every player and ignores later calls', () async {
      await boot();
      music.setScene(MusicScene.menu);
      music.setAmbience(fire: 1);
      for (var i = 0; i < 20; i++) {
        music.step(40);
        await settle();
      }
      music.release();
      sfx.release();
      await settle();
      expect(fake.live, isEmpty);
      music
        ..setScene(MusicScene.play)
        ..setAmbience(weather: 'storm')
        ..step(40)
        ..duck(true);
      sfx.tap();
      await settle();
      expect(fake.live, isEmpty);
    });
  });
}
