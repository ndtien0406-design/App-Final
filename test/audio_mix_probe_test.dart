// Dumps what the audio mixer would play for every weather x context so the
// offline analysis (tool/audio/mix_analyze.py) can measure loudness, band
// overlap and layer counts. Writes JSON only when XC_AUDIO_PROBE=<path> is set;
// otherwise it just checks that every scenario produces sound.
@Tags(['fast'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/models.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';

class _Ch implements AudioChannel {
  _Ch(this.owner);
  final _Backend owner;
  String? asset;
  double volume = 0;
  double rate = 1;
  bool loop = false;
  bool playing = false;
  bool paused = false;
  bool disposed = false;
  @override
  Future<void> configure({required bool loop, required bool lowLatency}) async =>
      this.loop = loop;
  @override
  Future<void> setVolume(double v) async => volume = v;
  @override
  Future<void> setRate(double r) async => rate = r;
  @override
  Future<void> play(String a) async {
    asset = a;
    playing = true;
    paused = false;
    owner.shots.add({'t': owner.now, 'asset': a, 'vol': volume, 'rate': rate, 'loop': loop});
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

class _Backend {
  final List<_Ch> channels = [];
  final List<Map<String, Object>> shots = [];
  int now = 1000000;
  _Ch make() {
    final c = _Ch(this);
    channels.add(c);
    return c;
  }
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

VehicleFrame _veh(double x) => VehicleFrame(
  id: 'v',
  type: VehicleType.truck,
  color: 0,
  x: x,
  y: 0,
  angle: 0,
  wheelRotation: 0,
  active: true,
);

const _weathers = {
  // name: (weather, hour, wind)
  'day': ('day', 12.0, 0.0),
  'night': ('night', 23.0, 0.0),
  'rain': ('rain', 14.0, 0.23),
  'rain_night': ('rain', 23.0, 0.23),
  'storm': ('storm', 14.0, 0.84),
  'storm_night': ('storm', 23.0, 0.84),
};

Future<Map<String, Object>> _scenario(String weather, String ctx) async {
  final be = _Backend();
  final sfx = SfxService(channelFactory: be.make, clock: () => be.now);
  final music = MusicService(sfx, channelFactory: be.make, clock: () => be.now);
  await sfx.init();
  await music.init();
  final w = _weathers[weather]!;
  if (ctx == 'menu') {
    music.setScene(MusicScene.menu);
  } else {
    music.setScene(MusicScene.play);
    music.setAmbience(biome: 'daylight', timeOfDay: w.$2, weather: w.$1, wind: w.$3);
  }
  if (ctx == 'run') sfx.countdown(0);
  for (var i = 0; i < 400; i++) {
    music.step(40);
    be.now += 40;
    await _settle();
  }
  if (ctx == 'run') {
    var x = 1.0;
    for (var i = 0; i < 600; i++) {
      be.now += 100;
      music.step(100);
      sfx.setStrain(0.7, material: BridgeMaterial.wood);
      sfx.wheels(_veh(x + 0.2), x, 0.1, 0, 200, 0.85, 0);
      x += 0.2;
      await _settle();
    }
  }
  final loops = <Map<String, Object>>[];
  for (final c in be.channels) {
    if (c.disposed || !c.playing || c.paused || c.volume <= 0.0005) continue;
    if (c.loop) loops.add({'asset': c.asset!, 'vol': c.volume});
  }
  final shots = be.shots.where((s) => s['loop'] == false && (s['t'] as int) > be.now - 60000).toList();
  final out = {'loops': loops, 'shots': shots, 'live': be.channels.where((c) => !c.disposed).length};
  music.release();
  sfx.release();
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('mix probe: every weather x context makes sound', () async {
    final all = <String, Object>{};
    for (final w in _weathers.keys) {
      for (final ctx in ['menu', 'build', 'run']) {
        if (ctx == 'menu' && w != 'day') continue;
        final r = await _scenario(w, ctx);
        all['$w/$ctx'] = r;
        expect((r['loops'] as List).isNotEmpty, isTrue, reason: '$w/$ctx');
      }
    }
    final path = Platform.environment['XC_AUDIO_PROBE'];
    if (path != null && path.isNotEmpty) {
      File(path).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(all));
    }
  });
}
