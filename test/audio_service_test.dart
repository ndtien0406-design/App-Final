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
    this.loop = loop;
    this.lowLatency = lowLatency;
  }

  @override
  Future<void> setVolume(double v) async => volume = v;
  @override
  Future<void> setRate(double r) async => rate = r;
  @override
  Future<void> play(String a) async {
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

  Future<void> boot({bool initMusic = true}) async {
    fake = FakeBackend();
    sfx = SfxService(channelFactory: fake.make, clock: () => fake.now);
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
        'sfx/piston.wav',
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
        expect(creaks(), lessThanOrEqualTo(2)); // smoothing tail only
        expect(sfx.strainLevel, 0);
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
      'thunder: overhead plays at once, far one is delayed and cancellable',
      () async {
        await boot();
        music.setScene(MusicScene.play);
        await settle();
        sfx.thunder(distance: 0);
        await settle();
        expect(fake.plays.where((a) => a.contains('thunder_1')), hasLength(1));
        fake.now += 1000;
        sfx.thunder(distance: 1);
        await settle();
        expect(fake.count('thunder_4'), 0);
        sfx.release(); // cancels the pending timer
      },
    );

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
      sfx.wheels(vehicle(2.0), 1.9, 0.016, 0, 10, 0.2, 0);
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
        sfx.wheels(vehicle(x + 0.05), x, 0.05, 0, 100, 0.95, 0);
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
      sfx.wheels(vehicle(2.0), 1.9, 0.016, 0, 10, 0.2, 0.5);
      await settle();
      sfx.release();
      await settle();
      expect(fake.live, isEmpty);
    });
  });

  group('MusicService', () {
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
      expect(music.voiceTarget('rain'), greaterThan(0.9));
      expect(music.voiceTarget('windHigh'), greaterThan(0.7));
      expect(music.voiceTarget('birds'), 0);
      expect(music.voiceTarget('night'), 0);

      music.setAmbience(weather: 'rain');
      music.step(10);
      expect(music.voiceTarget('rain'), inExclusiveRange(0.3, 0.9));

      music.setAmbience(weather: 'day', fire: 0);
      expect(music.voiceTarget('fire'), 0);
      music.setFire(1.0);
      music.step(10);
      expect(music.voiceTarget('fire'), greaterThan(0.7));
      music.setAmbience(biome: 'alpine');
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
