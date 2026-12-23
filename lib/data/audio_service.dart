// Wild-West audio: one-shot effects (SfxService), music + ambience mixer
// (MusicService) and the static facade used by the scene (AudioService).
//
// See docs/audio-api.md for the public API and docs/CREDITS.md for sources.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import '../core/models.dart';
import 'memory_pressure.dart';

/// Device class used to size the audio mixer (see [AudioService.setPerformanceTier]).
/// [low]: weak / low-RAM phones; [medium]: default for mid-range; [high]: no limits.
enum AudioPerformanceTier {
  low(sfxPool: 6, musicVoices: 2, ambienceVoices: 4, idleFreeMs: 12000),
  medium(sfxPool: 8, musicVoices: 3, ambienceVoices: 6, idleFreeMs: 20000),
  high(sfxPool: 10, musicVoices: 3, ambienceVoices: 7, idleFreeMs: 25000);

  const AudioPerformanceTier({
    required this.sfxPool,
    required this.musicVoices,
    required this.ambienceVoices,
    required this.idleFreeMs,
  });

  /// Max simultaneous one-shot players.
  final int sfxPool;

  /// Max live music players (a fading pair + the tension layer).
  final int musicVoices;

  /// Max live ambience layers (wind, birds, rain, ...).
  final int ambienceVoices;

  /// A silent voice is freed after this many ms.
  final int idleFreeMs;

  static AudioPerformanceTier parse(Object? raw) {
    if (raw is AudioPerformanceTier) return raw;
    final s = raw?.toString().toLowerCase() ?? '';
    final name = s.contains('.') ? s.substring(s.lastIndexOf('.') + 1) : s;
    return switch (name) {
      'low' || 'weak' || 'min' || '0' => AudioPerformanceTier.low,
      'medium' || 'mid' || 'normal' || '1' => AudioPerformanceTier.medium,
      _ => AudioPerformanceTier.high,
    };
  }
}

// ---------------------------------------------------------------------------
// Player abstraction (lets tests run without the audioplayers plugin).
// ---------------------------------------------------------------------------

/// Minimal player surface used by the services. The default implementation
/// wraps [AudioPlayer]; tests inject a fake through [AudioChannelFactory].
abstract class AudioChannel {
  Future<void> configure({required bool loop, required bool lowLatency});
  Future<void> setVolume(double volume);
  Future<void> setRate(double rate);
  Future<void> play(String asset);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> dispose();
}

typedef AudioChannelFactory = AudioChannel Function();

/// Optional capability of a channel: drop the loaded sample / source without
/// destroying the player (frees the decoded PCM kept by Android's SoundPool).
/// Channels that do not implement it simply keep their sample.
abstract interface class ReleasableChannel {
  Future<void> release();
}

final _reportedAudioFailures = <String>{};
const _traceAudio = bool.fromEnvironment('XC_AUDIO_TRACE');

void _reportAudioFailure(String operation, Object error, {String? asset}) {
  final detail = asset == null ? operation : '$operation ($asset)';
  if (_reportedAudioFailures.add(detail)) {
    debugPrint('[audio] $detail: $error');
  }
}

/// Wraps an [AudioPlayer] without its per-frame position updater.
class _PlayerChannel implements AudioChannel, ReleasableChannel {
  _PlayerChannel() : _p = (AudioPlayer()..positionUpdater = null);
  final AudioPlayer _p;
  bool _lowLatency = false;
  String? _asset;

  @override
  Future<void> configure({required bool loop, required bool lowLatency}) async {
    _lowLatency = lowLatency && defaultTargetPlatform == TargetPlatform.android;
    if (_lowLatency) {
      try {
        await _p.setPlayerMode(PlayerMode.lowLatency);
      } catch (error) {
        _reportAudioFailure('SoundPool setup', error);
        await _p.setPlayerMode(PlayerMode.mediaPlayer);
        _lowLatency = false;
      }
    }
    await _p.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.stop);
  }

  @override
  Future<void> play(String asset) async {
    _asset = asset;
    try {
      await _p.play(AssetSource(asset));
    } catch (error) {
      if (!_lowLatency) rethrow;
      _reportAudioFailure('SoundPool playback, retrying with MediaPlayer',
          error, asset: asset);
      await _p.release();
      await _p.setPlayerMode(PlayerMode.mediaPlayer);
      _lowLatency = false;
      await _p.play(AssetSource(asset));
    }
    if (_traceAudio) debugPrint('[audio] started $asset');
  }

  @override
  Future<void> setVolume(double volume) =>
      _bestEffort('set volume', () => _p.setVolume(volume));

  @override
  Future<void> setRate(double rate) =>
      _bestEffort('set rate', () => _p.setPlaybackRate(rate));

  @override
  Future<void> pause() => _bestEffort('pause', _p.pause);

  @override
  Future<void> resume() => _p.resume();

  @override
  Future<void> stop() => _bestEffort('stop', _p.stop);

  @override
  Future<void> release() => _bestEffort('release source', _p.release);

  @override
  Future<void> dispose() => _bestEffort('dispose player', _p.dispose);

  Future<void> _bestEffort(String operation, Future<void> Function() run) async {
    try {
      await run();
    } catch (error) {
      _reportAudioFailure(operation, error, asset: _asset);
    }
  }
}

AudioChannel _defaultChannel() => _PlayerChannel();

// ---------------------------------------------------------------------------
// Facade.
// ---------------------------------------------------------------------------

/// Ambience biome. Level biome strings ('daylight', 'sunset', 'alpine') map
/// through [AmbienceBiome.parse]; unknown names fall back to [desert].
enum AmbienceBiome {
  desert,
  sunset,
  alpine,
  river;

  static AmbienceBiome parse(Object? raw) {
    final s = _nameOf(raw);
    return switch (s) {
      'sunset' || 'dusk' || 'canyon' => AmbienceBiome.sunset,
      'alpine' || 'mountain' || 'snow' => AmbienceBiome.alpine,
      'river' || 'water' || 'oasis' => AmbienceBiome.river,
      _ => AmbienceBiome.desert,
    };
  }
}

/// Ambience weather. `WeatherKind` of the scene (day / night / rain / storm)
/// is accepted by name through [AmbienceWeather.parse].
enum AmbienceWeather {
  clear,
  night,
  rain,
  storm;

  static AmbienceWeather parse(Object? raw) {
    final s = _nameOf(raw);
    return switch (s) {
      'night' => AmbienceWeather.night,
      'rain' || 'drizzle' => AmbienceWeather.rain,
      'storm' || 'thunder' || 'thunderstorm' => AmbienceWeather.storm,
      _ => AmbienceWeather.clear,
    };
  }
}

String _nameOf(Object? raw) {
  if (raw == null) return '';
  if (raw is String) return raw.toLowerCase();
  final s = raw.toString();
  final dot = s.lastIndexOf('.');
  return (dot >= 0 ? s.substring(dot + 1) : s).toLowerCase();
}

/// Static entry point for code that has no reference to the view model
/// (e.g. the 3D scene). Services register themselves on construction and
/// unregister on release, so every call is a harmless no-op when audio is
/// unavailable (tests or missing native plugin).
class AudioService {
  AudioService._();

  static SfxService? sfx;
  static MusicService? music;

  /// Sets the environmental mix. Every argument is optional; omitted ones keep
  /// their previous value. Cheap enough to call every frame.
  ///  * [biome]: 'daylight' | 'sunset' | 'alpine' | 'desert' | 'river' or [AmbienceBiome]
  ///  * [timeOfDay]: hours 0..24 (e.g. `LightRig.timeOfDay`)
  ///  * [weather]: [AmbienceWeather] or any enum/string named day|night|rain|storm
  ///  * [wind]: 0..1 (WeatherLight.wind)
  ///  * [water]: 0..1 stream loudness (default depends on biome)
  ///  * [fire]: 0..1 camp-fire proximity (0 = out of earshot)
  static void setAmbience({
    Object? biome,
    double? timeOfDay,
    Object? weather,
    double? wind,
    double? water,
    double? fire,
  }) => music?.setAmbience(
    biome: biome,
    timeOfDay: timeOfDay,
    weather: weather,
    wind: wind,
    water: water,
    fire: fire,
  );

  /// Camp-fire crackle: 0 = silent, 1 = standing next to it.
  static void setFire(double proximity) => music?.setFire(proximity);

  /// Thunder synced with a lightning flash. [distance] 0 = overhead (crack
  /// first, no delay), 1 = far away (long delayed rumble).
  static void thunder({double distance = 0.35, double intensity = 1.0}) =>
      sfx?.thunder(distance: distance, intensity: intensity);

  /// Bridge stress 0..1 (creaking grows with it).
  static void setStrain(double value, {BridgeMaterial? material}) =>
      sfx?.setStrain(value, material: material);

  /// Plays a one-shot cue from `assets/sfx` by name (e.g. 'coin').
  static void play(String cue, {double gain = 1.0, double rate = 1.0}) =>
      sfx?.playCue(cue, gain: gain, rate: rate);

  static void pauseAll() {
    sfx?.pause();
    music?.pause();
  }

  static void resumeAll() {
    sfx?.resume();
    music?.resume();
  }

  // ---- device class / memory ----

  static AudioPerformanceTier _tier = AudioPerformanceTier.high;

  /// Current mixer tier (default [AudioPerformanceTier.high], i.e. no limits).
  static AudioPerformanceTier get performanceTier => _tier;

  /// Sizes the mixer for the device: fewer simultaneous one-shots, ambience
  /// layers and music players on weak phones. Accepts an
  /// [AudioPerformanceTier] or its name (`'low' | 'medium' | 'high'`), so the
  /// scene's quality level can be passed as-is (e.g. `quality.name`).
  /// Takes effect immediately and also applies to services created later.
  static void setPerformanceTier(Object tier) {
    _tier = AudioPerformanceTier.parse(tier);
    sfx?.setPerformanceTier(_tier);
    music?.setPerformanceTier(_tier);
  }

  /// Frees what can be rebuilt: decoded SFX samples, idle players and silent
  /// ambience layers. [critical] (OS low-memory signal) also shrinks the SFX
  /// player pool and drops engine/roll loop players. Wired to
  /// [MemoryPressure] automatically; call it directly when leaving a level.
  static void trimMemory({bool critical = false}) {
    sfx?.trimMemory(critical: critical);
    music?.trimMemory(critical: critical);
  }

  // ---- app lifecycle (pause when backgrounded) ----
  static final _LifecycleBridge _bridge = _LifecycleBridge();
  static bool _attached = false;

  /// Apply native session settings once, before either mixer creates players.
  /// The plugin's defaults remain usable if setup is rejected or times out.
  static Future<void> configureNative() async {
    try {
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: false,
            stayAwake: false,
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.game,
            audioFocus: AndroidAudioFocus.none,
          ),
        ),
      ).timeout(const Duration(seconds: 3));
    } catch (error) {
      _reportAudioFailure('configure native session', error);
    }
  }

  static void _attach() {
    if (_attached) return;
    try {
      WidgetsBinding.instance.addObserver(_bridge);
      _attached = true;
      MemoryPressure.register('audio', (critical) {
        trimMemory(critical: critical);
      });
      MemoryPressure.install();
    } catch (_) {}
  }

  static void _detachIfUnused() {
    if (!_attached || sfx != null || music != null) return;
    try {
      WidgetsBinding.instance.removeObserver(_bridge);
    } catch (_) {}
    MemoryPressure.unregister('audio');
    _attached = false;
  }
}

class _LifecycleBridge with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        AudioService.resumeAll();
      case AppLifecycleState.paused ||
          AppLifecycleState.hidden ||
          AppLifecycleState.detached:
        AudioService.pauseAll();
      case AppLifecycleState.inactive:
        break;
    }
  }
}

class UiSound {
  UiSound._();
  static SfxService? sfx;
  static void tap() => sfx?.tap();
  static void confirm() => sfx?.confirm();
  static void back() => sfx?.back();
  static void toggle(bool on) => sfx?.toggle(on);
  static void select() => sfx?.select();
  static void page() => sfx?.page();

  /// Revolver-hammer click (decisive buttons).
  static void trigger() => sfx?.trigger();

  /// Wooden knock.
  static void wood() => sfx?.woodKnock();
  static void coin() => sfx?.coin();
  static void stamp(bool success) => sfx?.stamp(success);
}

// ---------------------------------------------------------------------------
// One-shot effects.
// ---------------------------------------------------------------------------

class _Limit {
  _Limit(this.max, this.gapMs) : _end = List<int>.filled(max, 0);
  final int max;
  final int gapMs;
  final List<int> _end;
  int _last = 0;

  bool take(int now, int durMs) {
    if (now - _last < gapMs) return false;
    for (var i = 0; i < max; i++) {
      if (_end[i] <= now) {
        _end[i] = now + durMs;
        _last = now;
        return true;
      }
    }
    return false;
  }
}

class _CueBank {
  _CueBank(this.files, this.ms);
  final List<String> files;
  final List<int> ms;
  int last = -1;
}

class SfxService {
  SfxService({
    AudioChannelFactory? channelFactory,
    int Function()? clock,
    Timer Function(Duration, void Function())? timerFactory,
  }) : _factory = channelFactory ?? _defaultChannel,
       _clock = clock ?? _wallClock,
       _timer = timerFactory ?? Timer.new {
    AudioService.sfx = this;
  }

  static int _wallClock() => DateTime.now().millisecondsSinceEpoch;

  /// Cue names the code relies on (checked against the manifest in tests).
  static const List<String> requiredCues = [
    'ui_tap', 'ui_wood', 'ui_trigger', 'ui_confirm', 'ui_back', 'toggle',
    'select', 'select_wood', 'select_steel', 'select_cable', 'page', //
    'popup_open', 'popup_close', 'tick', 'reject', 'snap', 'lever',
    'place_road', 'place_wood', 'place_steel', 'place_cable',
    'remove', 'break_wood', 'break_steel', 'break_cable',
    'debris', 'splash_big', 'splash_small', 'bump', 'impact', 'deck_joint',
    'plank', 'warn', 'creak', 'wood_groan', 'rope_creak', 'groan', 'crack',
    'count', 'go', 'horn', 'whistle', 'hammer', 'star', 'win', 'lose',
    'stamp_ok', 'stamp_fail', 'coin', 'coins', 'hawk', 'vulture', 'gust',
    'thunder',
  ];

  static const int _poolSize = 10;
  final AudioChannelFactory _factory;
  final int Function() _clock;
  final Timer Function(Duration, void Function()) _timer;
  // One-shot players are created lazily (a few warm ones at init, the rest
  // only when sounds overlap) and capped by the performance tier.
  static const int _warmPlayers = 3;

  /// Cues at least this long (ms) are "heavy": their decoded sample is
  /// dropped from Android's SoundPool right after they finish, so the cache
  /// only keeps the many short UI/impact samples (a few MB at most).
  static const int _heavyMs = 1000;

  final List<AudioChannel?> _pool = List<AudioChannel?>.filled(_poolSize, null);
  final List<bool> _slotConfigured = List<bool>.filled(_poolSize, false);
  final List<String?> _slotAsset = List<String?>.filled(_poolSize, null);
  final List<int> _slotAssetMs = List<int>.filled(_poolSize, 0);
  final List<Timer?> _slotRelease = List<Timer?>.filled(_poolSize, null);
  final List<int> _slotEnd = List<int>.filled(_poolSize, 0);
  final List<int> _slotPriority = List<int>.filled(_poolSize, 0);
  int _poolCap = AudioService.performanceTier.sfxPool;
  int _poolCursor = 0;
  final Map<String, _CueBank> _banks = {};
  final math.Random _random = math.Random();
  MusicService? _music;

  bool _ready = false;
  bool _released = false;
  bool _paused = false;
  double volume = 0.85;
  bool _muted = false;

  bool get ready => _ready;
  bool get released => _released;
  bool get paused => _paused;
  bool get muted => _muted;
  set muted(bool v) {
    _muted = v;
    if (v) stopLoops();
  }

  final _Limit _ui = _Limit(3, 30);
  final _Limit _trigLim = _Limit(2, 25);
  final _Limit _build = _Limit(3, 45);
  final _Limit _snapLim = _Limit(2, 40);
  final _Limit _leverLim = _Limit(1, 80);
  final _Limit _breaks = _Limit(2, 100);
  final _Limit _debrisLim = _Limit(2, 160);
  final _Limit _splashLim = _Limit(2, 140);
  final _Limit _impactLim = _Limit(2, 90);
  final _Limit _plankLim = _Limit(2, 60);
  final _Limit _creakLim = _Limit(1, 0);
  final _Limit _groanLim = _Limit(1, 0);
  final _Limit _crackLim = _Limit(1, 120);
  final _Limit _warnLim = _Limit(1, 1200);
  final _Limit _cueLim = _Limit(1, 0);
  final _Limit _hornLim = _Limit(1, 0);
  final _Limit _stingLim = _Limit(1, 0);
  final _Limit _stampLim = _Limit(1, 0);
  final _Limit _coinLim = _Limit(3, 40);
  final _Limit _pluckLim = _Limit(3, 0);
  final _Limit _hammerLim = _Limit(1, 0);
  final _Limit _hawkLim = _Limit(1, 0);
  final _Limit _thunderLim = _Limit(1, 0);
  final _Limit _gustLim = _Limit(1, 0);

  // Continuous loop players for engine + wheels.
  AudioChannel? _engine;
  String? _currentEngineAsset;
  double _engineVol = -1;
  AudioChannel? _roll;
  String? _currentRollAsset;
  double _rollVol = -1;
  int _nextWheelUpdate = 0;
  bool _pendingDeckKnock = false;
  bool _syncing = false;

  // Structural strain (creaking).
  double _strainSmooth = 0;
  int _strainExplicitAt = -100000;
  int _nextCreak = 0;
  int _nextCrack = 0;
  BridgeMaterial? _strainMaterial;

  int get _now => _clock();

  /// Current smoothed strain 0..1 (for tests / HUD).
  double get strainLevel => _strainSmooth;

  Future<void> init() async {
    if (_released || _ready) return;
    try {
      final raw = await rootBundle.loadString('assets/sfx/manifest.json');
      loadManifest(raw);
    } catch (error) {
      _reportAudioFailure('load manifest', error, asset: 'sfx/manifest.json');
      return;
    }
    if (_released) return;
    // A failed warm-up should not disable the pool. It can try that slot again
    // on the next sound, and other slots can already handle playback.
    for (var i = 0; i < math.min(_warmPlayers, _poolCap); i++) {
      if (_released) return;
      try {
        await _ensureSlot(i);
      } catch (error) {
        _reportAudioFailure('warm up SFX', error);
      }
    }
    if (_released) return;
    _ready = true;
    AudioService._attach();
  }

  /// Parses `assets/sfx/manifest.json` into cue banks (`name_N.ext`).
  @visibleForTesting
  void loadManifest(String raw) {
    final files =
        (jsonDecode(raw) as Map<String, dynamic>)['files']
            as Map<String, dynamic>;
    final re = RegExp(r'^(.+?)_(\d+)\.(ogg|wav)$');
    final tmp = <String, List<(int, String, int)>>{};
    for (final entry in files.entries) {
      final file = entry.key;
      final ms = ((entry.value as Map<String, dynamic>)['ms'] as num).toInt();
      final m = re.firstMatch(file);
      final cue = m != null
          ? m.group(1)!
          : file.substring(0, file.lastIndexOf('.'));
      final idx = m != null ? int.parse(m.group(2)!) : 0;
      tmp.putIfAbsent(cue, () => []).add((idx, file, ms));
    }
    _banks.clear();
    for (final e in tmp.entries) {
      e.value.sort((a, b) => a.$1.compareTo(b.$1));
      _banks[e.key] = _CueBank(
        e.value.map((x) => 'sfx/${x.$2}').toList(),
        e.value.map((x) => x.$3).toList(),
      );
    }
  }

  /// Number of variants loaded for [cue] (0 when unknown).
  @visibleForTesting
  int variantCount(String cue) => _banks[cue]?.files.length ?? 0;

  /// Capacity of the one-shot player pool (set by the performance tier).
  @visibleForTesting
  int get poolSize => _poolCap;

  /// Players actually created so far (lazy pool).
  @visibleForTesting
  int get livePlayers => _pool.where((p) => p != null).length;

  /// Creates and configures the player of [slot] on first use.
  Future<AudioChannel> _ensureSlot(int slot) async {
    final existing = _pool[slot];
    if (existing != null && _slotConfigured[slot]) return existing;
    final p = existing ?? (_pool[slot] = _factory());
    if (!_slotConfigured[slot]) {
      _slotConfigured[slot] = true;
      try {
        await p.configure(loop: false, lowLatency: true);
      } catch (_) {
        if (identical(_pool[slot], p)) _disposeSlot(slot);
        rethrow;
      }
    }
    return p;
  }

  void _disposePool() {
    for (var i = 0; i < _poolSize; i++) {
      _slotRelease[i]?.cancel();
      _slotRelease[i] = null;
      final p = _pool[i];
      if (p != null) unawaited(p.dispose());
      _pool[i] = null;
      _slotConfigured[i] = false;
      _slotAsset[i] = null;
    }
  }

  /// Drops the decoded sample held by [slot] (heavy cues only matter).
  void _releaseSlot(int slot) {
    _slotRelease[slot]?.cancel();
    _slotRelease[slot] = null;
    final p = _pool[slot];
    if (p is ReleasableChannel && _slotAsset[slot] != null) {
      _slotAsset[slot] = null;
      unawaited((p as ReleasableChannel).release());
    }
  }

  /// Sizes the pool for the device class; extra idle players are disposed.
  void setPerformanceTier(AudioPerformanceTier tier) {
    _poolCap = tier.sfxPool.clamp(1, _poolSize);
    final now = _now;
    for (var i = _poolCap; i < _poolSize; i++) {
      if (_pool[i] != null && _slotEnd[i] <= now) _disposeSlot(i);
    }
    if (_poolCursor >= _poolCap) _poolCursor = 0;
  }

  void _disposeSlot(int slot) {
    _slotRelease[slot]?.cancel();
    _slotRelease[slot] = null;
    final p = _pool[slot];
    _pool[slot] = null;
    _slotConfigured[slot] = false;
    _slotAsset[slot] = null;
    _slotEnd[slot] = 0;
    if (p != null) unawaited(p.dispose());
  }

  /// Memory trim: release every idle player's sample; when [critical] also
  /// dispose the pool beyond the warm players and the engine/roll loop players
  /// that are not sounding. Everything is re-created on demand.
  void trimMemory({bool critical = false}) {
    if (_released) return;
    final now = _now;
    for (var i = 0; i < _poolSize; i++) {
      if (_pool[i] == null || _slotEnd[i] > now) continue;
      if (critical && i >= _warmPlayers) {
        _disposeSlot(i);
      } else {
        _releaseSlot(i);
      }
    }
    if (critical) {
      if (_engine != null && _currentEngineAsset == null) {
        unawaited(_engine!.dispose());
        _engine = null;
        _engineVol = -1;
      }
      if (_roll != null && _currentRollAsset == null) {
        unawaited(_roll!.dispose());
        _roll = null;
        _rollVol = -1;
      }
    }
  }

  // ---- core one-shot player -------------------------------------------------

  bool _canPlay({bool ambient = false}) {
    if (_released || _paused || !_ready) return false;
    if (!ambient && (_muted || volume <= 0.0)) return false;
    return true;
  }

  int _pickSlot(int now, int priority) {
    final n = _poolCap;
    // Prefer a free slot whose player already exists (no new player, and its
    // last sample may still be loaded); otherwise create one lazily.
    var fresh = -1;
    for (var k = 0; k < n; k++) {
      final i = (_poolCursor + k) % n;
      if (_slotEnd[i] > now) continue;
      if (_pool[i] != null) return i;
      if (fresh < 0) fresh = i;
    }
    if (fresh >= 0) return fresh;
    // All busy: steal the lowest-priority, earliest-ending slot.
    var best = -1;
    for (var i = 0; i < n; i++) {
      if (_slotPriority[i] > priority) continue;
      if (best < 0 ||
          _slotPriority[i] < _slotPriority[best] ||
          (_slotPriority[i] == _slotPriority[best] &&
              _slotEnd[i] < _slotEnd[best])) {
        best = i;
      }
    }
    return best;
  }

  bool _shot(
    String cue,
    _Limit lim,
    double gain, {
    double rate = 1.0,
    double rateJitter = 0.05,
    double volJitter = 0.1,
    int variant = -1,
    bool ambient = false,
    int priority = 1,
    double duck = 1.0,
    int duckMs = 0,
  }) {
    if (!_canPlay(ambient: ambient)) return false;
    final bank = _banks[cue];
    if (bank == null || bank.files.isEmpty || _poolCap <= 0) return false;
    final n = bank.files.length;
    var i = variant >= 0 ? math.min(variant, n - 1) : 0;
    if (variant < 0 && n > 1) {
      final last = bank.last;
      i = _random.nextInt(last < 0 ? n : n - 1);
      if (last >= 0 && i >= last) i++;
    }
    final now = _now;
    if (!lim.take(now, (bank.ms[i] / rate).round())) return false;
    final slot = _pickSlot(now, priority);
    if (slot < 0) return false;
    bank.last = i;

    final r = (rate * (1.0 + (_random.nextDouble() * 2.0 - 1.0) * rateJitter))
        .clamp(0.5, 2.0);
    final master = ambient ? 1.0 : volume;
    final v =
        (gain * (1.0 + (_random.nextDouble() * 2.0 - 1.0) * volJitter) * master)
            .clamp(0.0, 1.0);

    _poolCursor = (slot + 1) % _poolCap;
    final durMs = (bank.ms[i] / r).round();
    _slotEnd[slot] = now + durMs;
    _slotPriority[slot] = priority;
    unawaited(_playOnSlot(slot, bank.files[i], bank.ms[i], v, r, durMs));
    if (duckMs > 0 && duck < 1.0) _music?.sfxDuck(duck, duckMs);
    return true;
  }

  Future<void> _playOnSlot(
    int slot,
    String asset,
    int assetMs,
    double vol,
    double rate,
    int durMs,
  ) async {
    try {
      final p = await _ensureSlot(slot);
      if (_released) return;
      _slotRelease[slot]?.cancel();
      _slotRelease[slot] = null;
      await p.stop();
      // Swapping the sample of this player: free the old one if it was heavy
      // (SoundPool keeps every sample it ever loaded until released).
      final prev = _slotAsset[slot];
      if (prev != null &&
          prev != asset &&
          _slotAssetMs[slot] >= _heavyMs &&
          p is ReleasableChannel) {
        await (p as ReleasableChannel).release();
      }
      _slotAsset[slot] = asset;
      _slotAssetMs[slot] = assetMs;
      await p.setVolume(vol);
      await p.setRate(rate);
      await p.play(asset);
      if (assetMs >= _heavyMs && p is ReleasableChannel && !_released) {
        // Unload the long sample shortly after it ends.
        _slotRelease[slot] = Timer(Duration(milliseconds: durMs + 400), () {
          _slotRelease[slot] = null;
          if (!_released && _slotEnd[slot] <= _now) _releaseSlot(slot);
        });
      }
    } catch (error) {
      if (!_released) _reportAudioFailure('play SFX', error, asset: asset);
    }
  }

  /// Plays any cue by name (first-come variant rotation, default limiter).
  void playCue(String cue, {double gain = 1.0, double rate = 1.0}) {
    _shot(cue, _cueLimiter(cue), gain, rate: rate);
  }

  final Map<String, _Limit> _adhoc = {};
  _Limit _cueLimiter(String cue) =>
      _adhoc.putIfAbsent(cue, () => _Limit(2, 40));

  // ---- UI -------------------------------------------------------------------

  void tap() {
    if (_random.nextDouble() < 0.25) {
      _shot('ui_wood', _ui, 0.9, rateJitter: 0.04);
    } else {
      _shot('ui_tap', _ui, 0.9);
    }
  }

  /// Decisive button: revolver-hammer click or the wood-and-latch knock.
  void confirm() {
    if (_random.nextBool()) {
      trigger();
    } else {
      _shot('ui_confirm', _ui, 0.95);
    }
  }

  void trigger() => _shot('ui_trigger', _trigLim, 0.95, rateJitter: 0.03);
  void woodKnock() => _shot('ui_wood', _ui, 0.9, rateJitter: 0.04);
  void back() => _shot('ui_back', _ui, 0.9);
  void toggle(bool on) =>
      _shot('toggle', _ui, 0.9, variant: on ? 0 : 1, rateJitter: 0.02);
  void select() => _shot('select', _ui, 0.9, rateJitter: 0.03);
  void page() => _shot('page', _ui, 0.8);
  void popup(bool open) =>
      _shot(open ? 'popup_open' : 'popup_close', _ui, 0.85, rateJitter: 0.03);
  void tick() => _shot('tick', _ui, 0.8);
  void error() => _shot('reject', _ui, 1.0, rateJitter: 0.01, volJitter: 0.0);

  int _lastPreview = 0;
  void preview() {
    final now = _now;
    if (now - _lastPreview < 140) return;
    _lastPreview = now;
    tap();
  }

  // ---- building -------------------------------------------------------------

  /// A beam / joint is picked up in the editor.
  void selectBeam(BridgeMaterial material) {
    final cue = switch (material) {
      BridgeMaterial.road || BridgeMaterial.wood => 'select_wood',
      BridgeMaterial.steel => 'select_steel',
      BridgeMaterial.cable => 'select_cable',
    };
    _shot(cue, _ui, 0.9, rateJitter: 0.05);
  }

  /// A dragged endpoint snaps onto a joint / grid point. [pitch] > 1 for
  /// consecutive snaps (e.g. chain building).
  void snap({double pitch = 1.0}) =>
      _shot('snap', _snapLim, 0.85, rate: pitch.clamp(0.8, 1.6));

  void place(BridgeMaterial material) {
    switch (material) {
      case BridgeMaterial.road:
        _shot('place_road', _build, 0.9);
      case BridgeMaterial.wood:
        _shot('place_wood', _build, 0.9);
      case BridgeMaterial.steel:
        _shot('place_steel', _build, 0.85);
      case BridgeMaterial.cable:
        _shot('place_cable', _build, 0.8);

    }
  }

  void remove([BridgeMaterial? material]) {
    final rate = switch (material) {
      BridgeMaterial.steel => 0.92,
      BridgeMaterial.cable => 1.1,
      _ => 1.0,
    };
    _shot('remove', _build, 0.9, rate: rate);
  }

  /// Lever switch.
  void lever() => _shot('lever', _leverLim, 0.9, rateJitter: 0.03);

  bool _pendingDebris = false;
  void breakBeam(BridgeMaterial material) {
    final cue = switch (material) {
      BridgeMaterial.wood || BridgeMaterial.road => 'break_wood',
      BridgeMaterial.cable => 'break_cable',
      _ => 'break_steel',
    };
    final ok = _shot(
      cue,
      _breaks,
      1.0,
      rateJitter: 0.06,
      priority: 3,
      duck: 0.5,
      duckMs: 900,
    );
    if (ok && _ready && !_pendingDebris) {
      _pendingDebris = true;
      Future<void>.delayed(
        Duration(milliseconds: 140 + _random.nextInt(180)),
        () {
          _pendingDebris = false;
          if (!_released && !_paused) _shot('debris', _debrisLim, 0.8);
        },
      );
    }
  }

  void splash(bool big) {
    if (big) {
      _shot(
        'splash_big',
        _splashLim,
        0.9,
        rateJitter: 0.06,
        priority: 2,
        duck: 0.7,
        duckMs: 700,
      );
    } else {
      _shot('splash_small', _splashLim, 0.6, rateJitter: 0.08);
    }
  }

  void enterBridge() => _shot('bump', _impactLim, 0.7);

  void impact(double intensity) {
    final k = (0.3 + intensity / 6.0).clamp(0.3, 1.0);
    _shot(
      'impact',
      _impactLim,
      k,
      rate: intensity > 4.0 ? 0.9 : 1.0,
      rateJitter: 0.06,
    );
  }

  /// One-shot beam-strain warning (sim event).
  void strainWarning() => _shot('warn', _warnLim, 0.85, rateJitter: 0.04);

  /// Compatibility name used by the simulation's `beamStrain` event.
  void strain() => strainWarning();

  // ---- structural strain ------------------------------------------------------

  /// Continuous bridge stress 0..1. Fires creaks, rope strums, metal groans
  /// and (above ~0.85) wood cracks with a rate and loudness that grow with
  /// the value, and fades the run-music tension layer in. Call every frame
  /// (or whenever it changes); no timers are used. 0 silences everything.
  void setStrain(double value, {BridgeMaterial? material}) {
    _strainExplicitAt = _now;
    _applyStrain(value, material);
  }

  void _applyStrain(double value, BridgeMaterial? material) {
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    if (material != null) _strainMaterial = material;
    // Rise quickly, fall slowly.
    _strainSmooth += (v - _strainSmooth) * (v > _strainSmooth ? 0.5 : 0.08);
    if (_strainSmooth < 0.004) _strainSmooth = 0;
    _music?.setTension(_strainSmooth);
    if (!_canPlay() || _strainSmooth < 0.18) return;
    final now = _now;
    if (now < _nextCreak) return;
    final s = _strainSmooth;
    final gap = (1700 - 1400 * math.pow(s, 0.8)).clamp(260.0, 1700.0);
    _nextCreak = now + (gap * (0.7 + _random.nextDouble() * 0.6)).round();
    final gain = (0.55 + 0.45 * math.pow(s, 1.1)).clamp(0.0, 1.0).toDouble();
    final rate = 0.92 + s * 0.12;
    final mat = _strainMaterial;
    final roll = _random.nextDouble();
    if (s >= 0.88 && now >= _nextCrack && roll < 0.55) {
      _nextCrack = now + 450 + _random.nextInt(500);
      _shot('crack', _crackLim, gain, rate: rate, priority: 2);
      return;
    }
    final steely =
        mat == BridgeMaterial.steel;
    final ropey = mat == BridgeMaterial.cable;
    if (s >= 0.55 && roll < (steely ? 0.7 : 0.4)) {
      _shot('groan', _groanLim, gain * 0.9, rate: rate, rateJitter: 0.06);
    } else if (ropey || (s >= 0.35 && roll > 0.8)) {
      _shot('rope_creak', _creakLim, gain, rate: rate);
    } else if (roll > 0.45 || steely) {
      _shot('creak', _creakLim, gain, rate: rate);
    } else {
      _shot('wood_groan', _creakLim, gain, rate: rate);
    }
  }

  // ---- run-time cues ----------------------------------------------------------

  void countdown(int n) {
    if (n > 0) {
      _shot(
        'count',
        _cueLim,
        0.9,
        rate: 1.0 + (3 - n) * 0.12,
        rateJitter: 0.0,
        volJitter: 0.02,
      );
    } else {
      _music?.beginRun();
      _shot('go', _hornLim, 0.85, rateJitter: 0.0, volJitter: 0.0);
    }
  }

  void horn() => _shot(
    'horn',
    _hornLim,
    0.7,
    rateJitter: 0.02,
    priority: 3,
    duck: 0.65,
    duckMs: 1800,
  );

  /// Steam-train whistle: [kind] 0 = full, 1 = deep, 2 = short toot.
  void whistle({int kind = -1}) => _shot(
    'whistle',
    _hornLim,
    0.8,
    rateJitter: 0.02,
    variant: kind,
    priority: 3,
    duck: 0.6,
    duckMs: kind == 2 ? 800 : 2200,
  );

  void hammer() =>
      _shot('hammer', _hammerLim, 0.95, rateJitter: 0.02, volJitter: 0.02);

  /// Wax/rubber stamp slammed on the result card.
  void stamp(bool success) => _shot(
    success ? 'stamp_ok' : 'stamp_fail',
    _stampLim,
    1.0,
    rateJitter: 0.02,
    volJitter: 0.04,
    priority: 4,
    duck: 0.5,
    duckMs: 1100,
  );

  void coin() => _shot('coin', _coinLim, 0.85, rateJitter: 0.05);

  /// Coin cascade for the reward screen (1..3 → a few handfuls).
  void coins({int count = 1}) {
    if (count <= 0) return;
    _shot('coins', _coinLim, 0.85, rateJitter: 0.03);
    for (var k = 1; k < math.min(count, 3); k++) {
      Future<void>.delayed(Duration(milliseconds: 260 * k), () {
        if (!_released && !_paused) {
          _shot('coin', _coinLim, 0.8, rateJitter: 0.08);
        }
      });
    }
  }

  void star(int index) {
    final rate = switch (index.clamp(0, 2)) {
      0 => 1.0,
      1 => 1.2599,
      _ => 1.4983,
    };
    _shot('star', _pluckLim, 0.6, rate: rate, rateJitter: 0.0, volJitter: 0.0);
  }

  void result(bool passed, int stars) {
    _music?.endRun(passed);
    if (_muted || _released || _paused || !_ready) return;
    if (passed) {
      stamp(true);
      final v = (stars.clamp(1, 3)) - 1;
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        if (!_released && !_paused) {
          _shot(
            'win',
            _stingLim,
            0.85,
            rateJitter: 0.0,
            volJitter: 0.0,
            variant: v,
            priority: 4,
          );
        }
      });
      if (stars > 0) {
        Future<void>.delayed(const Duration(milliseconds: 900), () {
          if (!_released && !_paused) coins(count: stars);
        });
      }
    } else {
      stamp(false);
      Future<void>.delayed(const Duration(milliseconds: 420), () {
        if (!_released && !_paused) {
          _shot(
            'lose',
            _stingLim,
            0.85,
            rateJitter: 0.0,
            volJitter: 0.0,
            priority: 4,
          );
        }
      });
    }
  }

  // ---- environment one-shots (obey the music/ambience switch, not sfx mute) ----

  /// Hawk / eagle cry (compat). [vol] is already scaled by the music volume.
  void hawk(double vol) {
    if (vol <= 0.0) return;
    _shot(
      'hawk',
      _hawkLim,
      vol.clamp(0.0, 1.0),
      rate: 0.94 + _random.nextDouble() * 0.06,
      rateJitter: 0.03,
      volJitter: 0.0,
      ambient: true,
    );
  }

  /// Vulture cry (deeper, hoarser than the hawk).
  void vulture(double vol) {
    if (vol <= 0.0) return;
    _shot(
      'vulture',
      _hawkLim,
      vol.clamp(0.0, 1.0),
      rate: 0.96 + _random.nextDouble() * 0.06,
      rateJitter: 0.03,
      volJitter: 0.0,
      ambient: true,
    );
  }

  /// A distant gust of wind with tumbleweed.
  void gust(double vol) {
    if (vol <= 0.0) return;
    _shot(
      'gust',
      _gustLim,
      vol.clamp(0.0, 1.0),
      rateJitter: 0.04,
      volJitter: 0.0,
      ambient: true,
    );
  }

  Timer? _thunderTimer;
  int _thunderNextOk = 0; // earliest accepted call (ms, service clock)
  int _thunderLastVariant = -1;

  /// Shortest / longest quiet time between two thunders (random in between).
  static const int thunderMinGapMs = 8000;
  static const int thunderMaxGapMs = 15000;

  /// Thunder spacing: after each rumble the next call is accepted at the
  /// earliest [thunderMinGapMs]…[thunderMaxGapMs] later (and never before the
  /// previous rumble has ended + 1.5 s), so two thunders can never overlap or
  /// flicker. Lightning flashes inside that window stay silent.
  bool get thunderReady => _now >= _thunderNextOk && _thunderTimer == null;

  /// Thunder for a lightning flash. [distance] 0 (overhead: sharp crack,
  /// almost no delay) … 1 (far: long low rumble, delayed up to ~3.3 s).
  /// [intensity] 0..1. Variants: near 1-2, mid 3-4, far 5-6.
  void thunder({double distance = 0.35, double intensity = 1.0}) {
    if (!_canPlay(ambient: true)) return;
    final music = _music;
    final base = music != null ? music.ambienceVolume : volume;
    if (base <= 0.0) return;
    final start = _now;
    if (!thunderReady) return;
    final d = distance.isNaN ? 0.35 : distance.clamp(0.0, 1.0);
    final k = intensity.isNaN ? 1.0 : intensity.clamp(0.0, 1.0);
    _thunderNextOk =
        start +
        thunderMinGapMs +
        _random.nextInt(thunderMaxGapMs - thunderMinGapMs + 1);

    void fire() {
      _thunderTimer = null;
      if (_released || _paused) return;
      final n = _banks['thunder']?.files.length ?? 0;
      if (n == 0) return;
      // near → 0,1   mid → 2,3   far → 4,5 (clamped to the files present)
      final lo = d < 0.3 ? 0 : (d < 0.65 ? 2 : 4);
      var variant = math.min(n - 1, lo + _random.nextInt(2));
      if (variant == _thunderLastVariant && n > 1) {
        variant = math.min(n - 1, lo + (variant - lo + 1) % 2);
      }
      _thunderLastVariant = variant;
      final gain = ((0.70 + 0.30 * k) * (1.0 - 0.30 * d) * base).clamp(
        0.0,
        1.0,
      );
      final ms = _banks['thunder']!.ms[variant];
      final ok = _shot(
        'thunder',
        _thunderLim,
        gain,
        variant: variant,
        rate: 1.0 - 0.05 * d,
        rateJitter: 0.02,
        volJitter: 0.05,
        ambient: true,
        priority: 3,
        duck: 0.5,
        duckMs: 3000,
      );
      if (ok) {
        _thunderNextOk = math.max(_thunderNextOk, _now + ms + 1500);
      }
    }

    final delayMs = (120 + d * 3200).round();
    _thunderTimer = _timer(Duration(milliseconds: delayMs), fire);
  }

  // ---- vehicle loops ------------------------------------------------------------

  void wheels(
    VehicleFrame? vehicle,
    double? previousX,
    double elapsed,
    double start,
    double end,
    double stress,
  ) {
    if (_muted || !_ready || _paused || _released) return;
    if (vehicle != null &&
        !vehicle.airborne &&
        previousX != null &&
        vehicle.x >= start &&
        vehicle.x <= end &&
        ((vehicle.x - start) * 2).floor() !=
            ((previousX - start) * 2).floor()) {
      _pendingDeckKnock = true;
    }
    final now = _now;
    // Stress only creaks while a vehicle is crossing; explicit setStrain wins.
    final crossing =
        vehicle != null &&
        previousX != null &&
        !vehicle.airborne &&
        vehicle.x >= start &&
        vehicle.x <= end &&
        (vehicle.x - previousX).abs() > 1e-5;
    if (now - _strainExplicitAt > 600) {
      _applyStrain(
        crossing ? ((stress - 0.5) / 0.5).clamp(0.0, 1.0) : 0.0,
        null,
      );
    }
    if (now < _nextWheelUpdate) return;
    _nextWheelUpdate = now + 90;
    final knock = _pendingDeckKnock;
    _pendingDeckKnock = false;

    final speed = (vehicle != null && previousX != null && elapsed > 1e-6)
        ? (vehicle.x - previousX).abs() / elapsed
        : 0.0;
    final running = vehicle != null && previousX != null;
    final moving = running && !vehicle.airborne && speed >= 0.04;
    final onDeck = vehicle != null && vehicle.x >= start && vehicle.x <= end;
    final s = speed.clamp(0.0, 4.0);
    final rollRate = (0.7 + s * 0.18).clamp(0.7, 1.6);

    if (knock) {
      if (_random.nextBool()) {
        _shot(
          'deck_joint',
          _impactLim,
          0.45,
          rate: rollRate.clamp(0.85, 1.2),
          rateJitter: 0.04,
        );
      } else {
        _shot(
          'plank',
          _plankLim,
          0.5,
          rate: rollRate.clamp(0.85, 1.2),
          rateJitter: 0.05,
        );
      }
    }

    if (_syncing) return;
    _syncing = true;
    unawaited(
      _syncLoops(
        vehicle,
        running,
        moving,
        onDeck,
        s,
      ).whenComplete(() => _syncing = false),
    );
  }

  Future<void> _setLoopVolume(
    AudioChannel ch,
    double value,
    double last,
    void Function(double) store,
  ) async {
    if ((value - last).abs() < 0.015) return;
    store(value);
    await ch.setVolume(value);
  }

  Future<void> _syncLoops(
    VehicleFrame? vehicle,
    bool running,
    bool moving,
    bool onDeck,
    double s,
  ) async {
    try {
      _music?.setVehicle(moving ? 1.0 : (running ? 0.4 : 0.0));
      if (running && vehicle != null && volume > 0.01) {
        final asset = switch (vehicle.type) {
          VehicleType.sports => 'sfx/eng_sports.wav',
          VehicleType.suv => 'sfx/eng_suv.wav',
          VehicleType.delivery => 'sfx/eng_delivery.wav',
          VehicleType.truck => 'sfx/eng_truck.wav',
          VehicleType.firetruck => 'sfx/eng_fire.wav',
        };
        var created = false;
        if (_engine == null) {
          _engine = _factory();
          await _engine!.configure(loop: true, lowLatency: false);
          created = true;
        }
        final engine = _engine!;
        final vol =
            ((moving ? 0.90 * (0.6 + 0.4 * math.min(1.0, s / 3.0)) : 0.26) *
                    volume)
                .clamp(0.0, 1.0);
        await _setLoopVolume(
          engine,
          vol,
          created ? -1 : _engineVol,
          (v) => _engineVol = v,
        );
        if (_currentEngineAsset != asset) {
          await engine.play(asset);
          _currentEngineAsset = asset;
        }
      } else if (_engine != null && _currentEngineAsset != null) {
        await _engine!.stop();
        _currentEngineAsset = null;
      }

      if (moving && volume > 0.01) {
        final rollAsset = onDeck ? 'sfx/roll_deck.wav' : 'sfx/roll_dirt.wav';
        var created = false;
        if (_roll == null) {
          _roll = _factory();
          await _roll!.configure(loop: true, lowLatency: false);
          created = true;
        }
        final roll = _roll!;
        final w = ((0.55 + 0.50 * math.min(1.0, s / 3.0)) * volume).clamp(
          0.0,
          1.0,
        );
        await _setLoopVolume(
          roll,
          w,
          created ? -1 : _rollVol,
          (v) => _rollVol = v,
        );
        if (_currentRollAsset != rollAsset) {
          await roll.play(rollAsset);
          _currentRollAsset = rollAsset;
        }
      } else if (_roll != null && _currentRollAsset != null) {
        await _roll!.stop();
        _currentRollAsset = null;
      }

    } catch (error) {
      if (!_released) {
        _reportAudioFailure('play vehicle audio', error);
        final engine = _engine, roll = _roll;
        _engine = _roll = null;
        _currentEngineAsset = _currentRollAsset = null;
        if (engine != null) unawaited(engine.dispose());
        if (roll != null) unawaited(roll.dispose());
      }
    }
  }

  void stopLoops() {
    _nextWheelUpdate = 0;
    _pendingDeckKnock = false;
    _currentEngineAsset = null;
    _currentRollAsset = null;
    _engineVol = -1;
    _rollVol = -1;
    _strainSmooth = 0;
    _nextCreak = 0;
    _music?.setTension(0);
    _music?.setVehicle(0);
    _engine?.stop();
    _roll?.stop();
  }

  void pause() {
    _paused = true;
    _thunderTimer?.cancel();
    _thunderTimer = null;
    stopLoops();
  }

  void resume() {
    _paused = false;
  }

  void release() {
    if (_released) return;
    _released = true;
    _thunderTimer?.cancel();
    _thunderTimer = null;
    stopLoops();
    _disposePool();
    final e = _engine, r = _roll;
    _engine = _roll = null;
    if (e != null) unawaited(e.dispose());
    if (r != null) unawaited(r.dispose());
    if (identical(AudioService.sfx, this)) AudioService.sfx = null;
    AudioService._detachIfUnused();
  }
}

// ---------------------------------------------------------------------------
// Music + ambience.
// ---------------------------------------------------------------------------

/// Which music context is requested. [play] is the in-level context: it
/// switches automatically between the build, run, win and lose music from the
/// sfx events (`countdown(0)`, `result`, `clearDuck`). The explicit values can
/// be used by callers that want full control.
enum MusicScene { none, menu, play, build, run, win, lose }

enum _Bus { music, ambience }

class _Voice {
  _Voice(this.id, this.asset, this.bus, this.fadeMs);
  final String id;
  final String asset;
  final _Bus bus;
  final double fadeMs;

  /// Logical gain 0..1 (follows [target] at 1/fadeMs per ms).
  double gain = 0;
  double target = 0;
  AudioChannel? channel;
  bool starting = false;
  bool playing = false;
  bool paused = false;
  double applied = -1;
  int idleSince = -1;
  int failures = 0;
  Timer? retry;
}

/// One row of the weather mix table ([MusicService.mixDay] …).
class WeatherMix {
  const WeatherMix({
    this.bed = 0,
    this.windLow = 0,
    this.windHigh = 0,
    this.night = 0,
    this.birds = 0,
    this.rain = 0,
    this.rainHeavy = 0,
    this.stream = 0,
    required this.musicBuild,
    required this.musicRun,
    required this.layers,
    required this.runLayers,
    this.waterOnly = false,
  });

  final double bed, windLow, windHigh, night, birds, rain, rainHeavy, stream;
  final double musicBuild, musicRun;
  final int layers, runLayers;

  /// The stream layer only sounds near water (biome / level `water`), so the
  /// rain rows stay at "rain + soft wind" elsewhere.
  final bool waterOnly;

  /// Blend of two rows (dusk / dawn): levels interpolate, budgets follow [t].
  static WeatherMix lerp(WeatherMix a, WeatherMix b, double t) {
    double m(double x, double y) => x + (y - x) * t;
    return WeatherMix(
      bed: m(a.bed, b.bed),
      windLow: m(a.windLow, b.windLow),
      windHigh: m(a.windHigh, b.windHigh),
      night: m(a.night, b.night),
      birds: m(a.birds, b.birds),
      rain: m(a.rain, b.rain),
      rainHeavy: m(a.rainHeavy, b.rainHeavy),
      stream: m(a.stream, b.stream),
      musicBuild: m(a.musicBuild, b.musicBuild),
      musicRun: m(a.musicRun, b.musicRun),
      layers: t >= 0.5 ? b.layers : a.layers,
      runLayers: t >= 0.5 ? b.runLayers : a.runLayers,
      waterOnly: t >= 0.5 ? b.waterOnly : a.waterOnly,
    );
  }
}

class MusicService {
  MusicService(
    this._sfx, {
    AudioChannelFactory? channelFactory,
    int Function()? clock,
  }) : _factory = channelFactory ?? _defaultChannel,
       _clock = clock ?? SfxService._wallClock {
    _sfx._music = this;
    AudioService.music = this;
    _voices = {
      for (final e in _trackAssets.entries)
        e.key: _Voice('track:${e.key}', e.value, _Bus.music, musicFadeMs),
      for (final e in _layerAssets.entries)
        e.key: _Voice('layer:${e.key}', e.value, _Bus.ambience, ambienceFadeMs),
    };
  }

  static const double _musicBase = 0.55;
  static const double _ambienceBase = 1.0;

  /// Time a layer needs to fade in / out (ambient changes).
  static const double ambienceFadeMs = 3500;
  static const double musicFadeMs = 1800;

  /// The music bus eases towards the weather's music level over this time.
  static const double _musicScaleMs = 2500;

  /// Depth of the music-ducking that is also applied to the ambience bus
  /// (thunder, important sfx, results): ambience = 1 - (1 - duck) * depth.
  static const double _ambienceDuckDepth = 0.45;

  /// How much a moving vehicle lowers the ambience / music buses so that the
  /// engine, wheels and bridge creaks stay clearly on top of rain and wind.
  static const double _vehicleAmbienceTrim = 0.38;
  static const double _vehicleMusicTrim = 0.20;
  static const double _fireLevel = 0.85;
  static const double _menuAmbienceScale = 0.7;
  static const int _menuLayers = 2;

  // ---- THE MIX TABLE ---------------------------------------------------
  // Every per-weather level lives here (see docs/audio-mix.md). Layer values
  // are player gains (0..1, before the master music volume and the buses'
  // ducking) at full effect; [layers] / [runLayers] are the most layers that
  // may sound at once while building / test-running (the highest priority
  // layers win: fire, rain, wind-high, bed, night, birds, wind-low, stream).
  // musicBuild / musicRun scale the music bus.
  static const WeatherMix mixDay = WeatherMix(
    bed: 0.55, windLow: 0.42, windHigh: 0.25, birds: 0.80, stream: 0.50,
    musicBuild: 1.0, musicRun: 1.0, layers: 4, runLayers: 3, //
  );
  static const WeatherMix mixNight = WeatherMix(
    bed: 0.45, windLow: 0.40, night: 0.60, stream: 0.45,
    musicBuild: 0.80, musicRun: 0.90, layers: 4, runLayers: 3, //
  );
  static const WeatherMix mixRain = WeatherMix(
    rain: 0.65, windLow: 0.50, stream: 0.30, waterOnly: true,
    musicBuild: 0.50, musicRun: 0.70, layers: 3, runLayers: 2, //
  );
  static const WeatherMix mixStorm = WeatherMix(
    rainHeavy: 0.58, windHigh: 0.62, stream: 0.30, waterOnly: true,
    musicBuild: 0.12, musicRun: 0.30, layers: 3, runLayers: 2, //
  );

  /// Layer priority when the budget is exceeded (first = kept first).
  static const List<String> _layerPriority = [
    'fire', 'rainHeavy', 'rain', 'windHigh', 'bed', 'night', 'birds',
    'windLow', 'stream', //
  ];

  /// Live (created, maybe paused) players per bus; music can never be starved
  /// by ambience layers. Total cap = [maxLiveVoices].
  static const int maxMusicVoices = 3;
  static const int maxAmbienceVoices = 7;
  static const int maxLiveVoices = maxMusicVoices + maxAmbienceVoices;

  static const Map<String, String> _trackAssets = {
    'menu': 'music/menu_settlement.ogg',
    'guitar': 'music/build_guitar.ogg',
    'oldwest': 'music/build_oldwest.ogg',
    'run': 'music/play_wasteland.ogg',
    'win': 'music/win_trumpet.ogg',
    'tension': 'music/amb_tension.ogg',
  };
  static const Map<String, String> _layerAssets = {
    'bed': 'music/amb_desert.ogg',
    'windLow': 'music/amb_wind_low.ogg',
    'windHigh': 'music/amb_wind_high.ogg',
    'night': 'music/amb_night.ogg',
    'birds': 'music/amb_birds.ogg',
    'rain': 'music/amb_rain.ogg',
    'rainHeavy': 'music/amb_rain_heavy.ogg',
    'stream': 'music/amb_stream.ogg',
    'fire': 'music/amb_fire.ogg',
  };

  /// All asset paths (relative to `assets/`), for integrity tests.
  static List<String> get assetPaths => [
    ..._trackAssets.values,
    ..._layerAssets.values,
  ];

  final SfxService _sfx;
  final AudioChannelFactory _factory;
  final int Function() _clock;
  late final Map<String, _Voice> _voices;

  bool _initialized = false;
  bool _released = false;
  bool _enabled = true;
  bool _foreground = true;
  double _volume = 0.7;
  MusicScene _scene = MusicScene.none;
  MusicScene _phase = MusicScene.build; // sub-state of MusicScene.play

  // Ambience state.
  AmbienceBiome _biome = AmbienceBiome.desert;
  double _hour = 12;
  AmbienceWeather _weather = AmbienceWeather.clear;
  double _wind = 0.3;
  double? _water;
  double _fire = 0;
  double _tension = 0;
  bool autoThunder = false;

  // Weather music level and moving-vehicle trim (both eased in [step]).
  double _musicScaleNow = 1.0;
  double _musicScaleTarget = 1.0;
  double _vehNow = 0.0;
  double _vehTarget = 0.0;

  double _duckNow = 1.0;
  double _duckTarget = 1.0;
  double _rest = 1.0;
  int _duckUntil = 0;
  int _t = 0; // mixer time (ms), advanced by [step]

  Timer? _ticker;
  Timer? _lifeTimer;
  Timer? _gcTimer;
  int _lastTick = 0;
  final math.Random _random = math.Random();
  bool _targetsDirty = true;
  AudioPerformanceTier _tier = AudioService.performanceTier;

  /// Master level of environmental one-shots (music volume; 0 when the music
  /// switch is off, nothing is playing or the app is backgrounded).
  double get ambienceVolume => _shouldPlay ? _volume : 0.0;

  Future<void> init() async {
    if (_released || _initialized) return;
    _initialized = true;
    AudioService._attach();
    _targetsDirty = true;
    await _syncPlayback();
  }

  /// Sizes the mixer for the device class (see [AudioPerformanceTier]).
  void setPerformanceTier(AudioPerformanceTier tier) {
    if (_released || _tier == tier) return;
    _tier = tier;
    _targetsDirty = true;
    if (_initialized) _wake();
  }

  @visibleForTesting
  AudioPerformanceTier get tier => _tier;

  /// Frees every silent player at once (they are re-created when a layer or
  /// track is needed again). Audible voices are never touched.
  void trimMemory({bool critical = false}) {
    if (_released) return;
    for (final v in _all) {
      if (v.channel != null && v.gain == 0 && v.target == 0 && !v.starting) {
        _disposeVoice(v);
      }
    }
  }

  void setEnabled(bool value) {
    if (_released || _enabled == value) return;
    _enabled = value;
    unawaited(_syncPlayback());
  }

  void setVolume(double value) {
    if (_released) return;
    _volume = value.clamp(0.0, 1.0);
    _wake();
  }

  void setScene(MusicScene next) {
    if (_released || _scene == next) return;
    _scene = next;
    if (next == MusicScene.play) _phase = MusicScene.build;
    _targetsDirty = true;
    unawaited(_syncPlayback());
    _wake();
  }

  /// The scene currently producing sound (resolves [MusicScene.play]).
  MusicScene get effectiveScene => _scene == MusicScene.play ? _phase : _scene;

  // ---- phases (auto-wired from the sfx events) ----

  /// The countdown reached "go": switch the level music to the tense run.
  void beginRun() {
    if (_released || _scene != MusicScene.play) return;
    _phase = MusicScene.run;
    _rest = 1.0;
    _targetsDirty = true;
    _wake();
  }

  /// The run ended: win → trumpet theme, lose → lone guitar.
  void endRun(bool passed) {
    if (_released) return;
    if (_scene == MusicScene.play) {
      _phase = passed ? MusicScene.win : MusicScene.lose;
      _targetsDirty = true;
    }
    result(passed);
  }

  // ---- ducking ----

  void duck(bool low) {
    if (low) {
      _duckFor(0.32, 2400);
    } else {
      clearDuck();
    }
  }

  /// Back to the calm state: no ducking, build music in the level.
  void clearDuck() {
    if (_released) return;
    _rest = 1.0;
    _duckTarget = 1.0;
    _duckUntil = 0;
    if (_scene == MusicScene.play && _phase != MusicScene.build) {
      _phase = MusicScene.build;
      _targetsDirty = true;
    }
    _wake();
  }

  void result(bool passed) {
    if (_released) return;
    _rest = passed ? 0.5 : 0.4;
    _duckFor(passed ? 0.16 : 0.12, passed ? 3600 : 3200);
  }

  /// Short ducking requested by an important sound effect.
  void sfxDuck(double level, int holdMs) {
    if (_released || !_initialized) return;
    _duckFor(level, holdMs);
  }

  /// Ducks to [level] for [holdMs]. Overlapping requests keep the deeper level
  /// and the longer hold, then the music swells back to its resting level.
  void _duckFor(double level, int holdMs) {
    final lvl = level.clamp(0.0, 1.0);
    final holding = _t < _duckUntil;
    _duckTarget = holding ? math.min(_duckTarget, lvl) : lvl;
    _duckUntil = math.max(_duckUntil, _t + holdMs);
    _wake();
  }

  void pause() {
    _foreground = false;
    unawaited(_syncPlayback());
  }

  void resume() {
    _foreground = true;
    unawaited(_syncPlayback());
  }

  // ---- ambience API ----

  /// See [AudioService.setAmbience]. Omitted arguments keep their value.
  void setAmbience({
    Object? biome,
    double? timeOfDay,
    Object? weather,
    double? wind,
    double? water,
    double? fire,
  }) {
    if (_released) return;
    var changed = false;
    if (biome != null) {
      final b = biome is AmbienceBiome ? biome : AmbienceBiome.parse(biome);
      if (b != _biome) {
        _biome = b;
        changed = true;
      }
    }
    if (timeOfDay != null && timeOfDay.isFinite) {
      final h = ((timeOfDay % 24) + 24) % 24;
      final q = (h * 20).roundToDouble() / 20; // 0.05 h steps
      if ((q - _hour).abs() > 1e-9) {
        _hour = q;
        changed = true;
      }
    }
    if (weather != null) {
      final w = weather is AmbienceWeather
          ? weather
          : AmbienceWeather.parse(weather);
      if (w != _weather) {
        _weather = w;
        changed = true;
      }
    }
    if (wind != null && wind.isFinite) {
      final q = (wind.clamp(0.0, 1.0) * 25).roundToDouble() / 25;
      if ((q - _wind).abs() > 1e-9) {
        _wind = q;
        changed = true;
      }
    }
    if (water != null && water.isFinite) {
      final q = (water.clamp(0.0, 1.0) * 25).roundToDouble() / 25;
      if (_water == null || (q - _water!).abs() > 1e-9) {
        _water = q;
        changed = true;
      }
    }
    if (fire != null) changed = _setFire(fire) || changed;
    if (changed) {
      _targetsDirty = true;
      _wake();
    }
  }

  void setFire(double proximity) {
    if (_released) return;
    if (_setFire(proximity)) {
      _targetsDirty = true;
      _wake();
    }
  }

  bool _setFire(double proximity) {
    final q =
        (proximity.isNaN ? 0.0 : proximity.clamp(0.0, 1.0) * 25)
            .roundToDouble() /
        25;
    if ((q - _fire).abs() < 1e-9) return false;
    _fire = q;
    return true;
  }

  /// Bridge strain from [SfxService.setStrain] → tension layer of the run
  /// music (called per frame; only reacts to changes ≥ 0.02).
  void setTension(double strain) {
    if (_released) return;
    final q = (strain.clamp(0.0, 1.0) * 50).roundToDouble() / 50;
    if ((q - _tension).abs() < 1e-9) return;
    _tension = q;
    if (effectiveScene == MusicScene.run || _tensionVoice.target > 0) {
      _targetsDirty = true;
      _wake();
    }
  }

  _Voice get _tensionVoice => _voices['tension']!;

  /// A vehicle is driving (0 = none … 1 = moving): the ambience and music
  /// buses give way a little so engine, wheels and creaks stay on top.
  /// Called by [SfxService] from its loop sync.
  void setVehicle(double activity) {
    if (_released) return;
    final q = (activity.isNaN ? 0.0 : activity.clamp(0.0, 1.0) * 10)
            .roundToDouble() /
        10;
    if ((q - _vehTarget).abs() < 1e-9) return;
    _vehTarget = q;
    _wake();
  }

  // ---- target computation ----

  static double _smooth(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// Day factor 1 = full daylight, 0 = night.
  double get _dayFactor {
    if (_weather == AmbienceWeather.night) return 0.0;
    return _smooth(5.2, 6.8, _hour) * (1.0 - _smooth(17.6, 19.4, _hour));
  }

  String _trackFor(MusicScene s) {
    switch (s) {
      case MusicScene.menu:
        return 'menu';
      case MusicScene.run:
        return 'run';
      case MusicScene.win:
        return 'win';
      case MusicScene.lose:
        return 'guitar';
      case MusicScene.build:
      case MusicScene.play:
        final dusk =
            _biome == AmbienceBiome.sunset || (_hour >= 16.5 && _hour < 19.8);
        return dusk && _weather != AmbienceWeather.night ? 'oldwest' : 'guitar';
      case MusicScene.none:
        return '';
    }
  }

  double _trackGain(MusicScene s) {
    var g = 1.0;
    if (s == MusicScene.lose) g = 0.6;
    if (s == MusicScene.win) g = 0.9;
    return g;
  }

  /// The mix-table row in effect (clear weather blends night ↔ day by hour).
  WeatherMix get _mix => switch (_weather) {
    AmbienceWeather.rain => mixRain,
    AmbienceWeather.storm => mixStorm,
    _ => WeatherMix.lerp(mixNight, mixDay, _dayFactor),
  };

  /// Music bus level of the weather for the current scene.
  double _musicScaleFor(MusicScene scene) => switch (scene) {
    MusicScene.build || MusicScene.play => _mix.musicBuild,
    MusicScene.run => _mix.musicRun,
    _ => 1.0, // menu, win, lose: always the full theme
  };

  int get _tierLayerCap => switch (_tier) {
    AudioPerformanceTier.low => 2,
    AudioPerformanceTier.medium => 3,
    AudioPerformanceTier.high => 4,
  };

  void _recomputeTargets() {
    _targetsDirty = false;
    final scene = effectiveScene;
    final track = _trackFor(scene);
    for (final e in _trackAssets.keys) {
      if (e == 'tension') continue;
      _voices[e]!.target = e == track ? _trackGain(scene) : 0.0;
    }
    _tensionVoice.target = scene == MusicScene.run
        ? _smooth(0.45, 0.95, _tension) * 0.85
        : 0.0;

    _musicScaleTarget = _musicScaleFor(scene);
    // Nothing of the music is audible yet: start at the weather's level.
    if (_trackAssets.keys.every((k) => _voices[k]!.gain == 0)) {
      _musicScaleNow = _musicScaleTarget;
    }
    final inMenu = scene == MusicScene.menu;
    final scale = scene == MusicScene.none
        ? 0.0
        : (inMenu ? _menuAmbienceScale : 1.0);
    final mix = _mix;
    final storm = _weather == AmbienceWeather.storm;
    final alpine = _biome == AmbienceBiome.alpine;
    final river = _biome == AmbienceBiome.river;
    final waterBase =
        _water ??
        switch (_biome) {
          AmbienceBiome.alpine => 0.55,
          AmbienceBiome.river => 0.7,
          AmbienceBiome.sunset => 0.28,
          AmbienceBiome.desert => 0.3,
        };
    final windEff = (_wind + (storm ? 0.3 : 0.0) + (alpine ? 0.15 : 0.0)).clamp(
      0.0,
      1.0,
    );
    final t = <String, double>{
      'bed': mix.bed * (alpine ? 0.5 : 1.0),
      'windLow': mix.windLow * (0.55 + 0.45 * windEff),
      'windHigh': mix.windHigh * _smooth(0.35, 0.9, windEff),
      'night': mix.night * (alpine ? 0.5 : 1.0),
      'birds':
          mix.birds * (alpine ? 0.5 : 1.0) * (1.0 - 0.6 * _wind) * (river ? 1.15 : 1.0),
      'rain': mix.rain,
      'rainHeavy': mix.rainHeavy,
      'stream':
          mix.stream *
          (0.4 + 1.4 * waterBase).clamp(0.4, 1.5) *
          (mix.waterOnly ? _smooth(0.45, 0.7, waterBase) : 1.0),
      'fire': math.pow(_fire, 1.2).toDouble() * _fireLevel,
    };
    // Layer budget: the highest-priority layers win, the rest fade out and
    // their players are freed. Weak devices get fewer layers still.
    final inRun = scene == MusicScene.run;
    var budget = inRun ? mix.runLayers : mix.layers;
    if (inMenu) budget = math.min(budget, _menuLayers);
    budget = math.min(budget, _tierLayerCap);
    final out = <String, double>{};
    for (final id in _layerPriority) {
      var v = (t[id]! * scale).clamp(0.0, 1.0);
      if (v > 0.001) {
        if (budget > 0) {
          budget--;
        } else {
          v = 0.0;
        }
      } else {
        v = 0.0;
      }
      // Ignore tiny drifts of a sounding layer (no micro-crossfades).
      final cur = _voices[id]!.target;
      if (v > 0 && cur > 0 && (v - cur).abs() < 0.02) v = cur;
      out[id] = v;
    }
    for (final e in out.entries) {
      _voices[e.key]!.target = e.value;
    }
  }

  // ---- mixer ----

  bool get _shouldPlay =>
      _initialized &&
      _enabled &&
      _foreground &&
      !_released &&
      _scene != MusicScene.none;

  Iterable<_Voice> get _all => _voices.values;

  void _wake() {
    if (_released || !_initialized || _ticker != null) return;
    _lastTick = _clock();
    _ticker = Timer.periodic(const Duration(milliseconds: 40), (_) {
      final now = _clock();
      final dt = (now - _lastTick).clamp(1, 250);
      _lastTick = now;
      step(dt);
    });
    // Apply immediately instead of waiting for the first tick.
    step(1);
  }

  /// Advances the mixer by [dtMs] (called by the internal ticker; exposed so
  /// tests can drive it deterministically).
  @visibleForTesting
  void step(int dtMs) {
    if (_released) return;
    _t += dtMs;
    if (_targetsDirty) _recomputeTargets();
    var moving = false;

    // Ducking envelope: fast attack, slow release.
    if (_t >= _duckUntil && _duckTarget < _rest) _duckTarget = _rest;
    if ((_duckNow - _duckTarget).abs() >= 0.004) {
      moving = true;
      final tau = _duckTarget < _duckNow ? 100.0 : 700.0;
      _duckNow += (_duckTarget - _duckNow) * (dtMs / (dtMs + tau));
    } else {
      _duckNow = _duckTarget;
    }
    if (_t < _duckUntil || _duckTarget < _rest) moving = true;

    // Weather music level and vehicle trim glide (no zipper noise).
    if (_musicScaleNow != _musicScaleTarget) {
      moving = true;
      final d = dtMs / _musicScaleMs;
      _musicScaleNow = _musicScaleNow < _musicScaleTarget
          ? math.min(_musicScaleTarget, _musicScaleNow + d)
          : math.max(_musicScaleTarget, _musicScaleNow - d);
    }
    if (_vehNow != _vehTarget) {
      moving = true;
      _vehNow += (_vehTarget - _vehNow) * (dtMs / (dtMs + 700.0));
      if ((_vehNow - _vehTarget).abs() < 0.01) _vehNow = _vehTarget;
    }

    final play = _shouldPlay;
    for (final v in _all) {
      if (v.gain != v.target) {
        moving = true;
        // Ambience layers fade in ambienceFadeMs whatever their level.
        final ref = v.bus == _Bus.ambience
            ? math.max(0.25, math.max(v.target, v.gain))
            : 1.0;
        final s = dtMs / v.fadeMs * ref;
        v.gain = v.gain < v.target
            ? math.min(v.target, v.gain + s)
            : math.max(v.target, v.gain - s);
        if ((v.gain - v.target).abs() < 0.004) v.gain = v.target;
      }
      final wanted = v.gain > 0 || v.target > 0;
      if (wanted) {
        v.idleSince = -1;
        if (play) _ensurePlaying(v);
      } else {
        _resetRetry(v);
        if (v.channel == null || v.idleSince >= 0) continue;
        v.idleSince = _clock();
        if (v.playing && !v.paused) {
          v.paused = true;
          unawaited(v.channel!.pause());
        }
        _gcTimer ??= Timer(
          Duration(milliseconds: _tier.idleFreeMs + 5000),
          _collect,
        );
      }
      _applyVolume(v);
    }

    if (!moving) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  void _applyVolume(_Voice v) {
    final ch = v.channel;
    if (ch == null || !v.playing) return;
    final double vol;
    if (!_shouldPlay) {
      vol = 0.0;
    } else if (v.bus == _Bus.music) {
      vol =
          _volume *
          _musicBase *
          _duckNow *
          _musicScaleNow *
          (1.0 - _vehicleMusicTrim * _vehNow) *
          _curve(v.gain);
    } else {
      // Ambience follows the music duck (thunder, key sfx) more gently and
      // gives way to a moving vehicle; linear amplitude (no level boost on
      // quiet layers).
      final ambDuck = math.max(0.5, 1.0 - (1.0 - _duckNow) * _ambienceDuckDepth);
      vol =
          _volume *
          _ambienceBase *
          ambDuck *
          (1.0 - _vehicleAmbienceTrim * _vehNow) *
          v.gain;
    }
    final c = vol.clamp(0.0, 1.0);
    if ((c - v.applied).abs() >= 0.004 || (c == 0 && v.applied != 0)) {
      v.applied = c;
      unawaited(ch.setVolume(c));
    }
  }

  double _curve(double g) => math.sin(g.clamp(0.0, 1.0) * math.pi / 2);

  int _liveOn(_Bus bus) =>
      _all.where((v) => v.bus == bus && v.channel != null).length;

  void _ensurePlaying(_Voice v) {
    if (v.starting || v.retry != null || v.failures >= 2) return;
    final existing = v.channel;
    if (existing != null && v.playing) {
      if (v.paused) unawaited(_resumeVoice(v, existing));
      return;
    }
    final cap = v.bus == _Bus.music ? _tier.musicVoices : _tier.ambienceVoices;
    if (v.channel == null && _liveOn(v.bus) >= cap) {
      // Free the longest-idle voice of the same bus; otherwise wait.
      _Voice? victim;
      for (final o in _all) {
        if (o.bus == v.bus &&
            o.channel != null &&
            o.gain == 0 &&
            o.target == 0 &&
            !o.starting &&
            (victim == null || o.idleSince < victim.idleSince)) {
          victim = o;
        }
      }
      if (victim == null) return;
      _disposeVoice(victim);
    }
    unawaited(_start(v));
  }

  Future<void> _resumeVoice(_Voice v, AudioChannel channel) async {
    v.starting = true;
    v.paused = false;
    try {
      await channel.resume();
    } catch (error) {
      if (identical(v.channel, channel)) _retryVoice(v, 'resume music', error);
    } finally {
      v.starting = false;
    }
  }

  void _resetRetry(_Voice voice) {
    voice.retry?.cancel();
    voice.retry = null;
    voice.failures = 0;
  }

  void _retryVoice(_Voice voice, String operation, Object error) {
    if (_released) return;
    _reportAudioFailure(operation, error, asset: voice.asset);
    _disposeVoice(voice);
    if (!_shouldPlay || voice.target <= 0) return;
    if (++voice.failures == 1) {
      voice.retry = Timer(const Duration(seconds: 5), () {
        voice.retry = null;
        if (_shouldPlay && voice.target > 0) _wake();
      });
    }
  }

  Future<void> _start(_Voice v) async {
    v.starting = true;
    try {
      final ch = v.channel ?? _factory();
      v.channel = ch;
      await ch.configure(loop: true, lowLatency: false);
      await ch.setVolume(0);
      if (_released) {
        _disposeVoice(v);
        return;
      }
      await ch.play(v.asset);
      if (_released) return;
      v.failures = 0;
      v.playing = true;
      v.paused = false;
      v.applied = 0;
      if (!_shouldPlay) {
        v.paused = true;
        await ch.pause();
      }
    } catch (error) {
      _retryVoice(v, 'start music or ambience', error);
    } finally {
      v.starting = false;
    }
    if (!_released) {
      _applyVolume(v);
      if (v.gain != v.target) _wake();
    }
  }

  void _disposeVoice(_Voice v) {
    final ch = v.channel;
    v.channel = null;
    v.playing = false;
    v.paused = false;
    v.applied = -1;
    v.idleSince = -1;
    v.gain = math.min(v.gain, v.target);
    if (ch != null) unawaited(ch.dispose());
  }

  /// Frees players that stayed silent for a while.
  void _collect() {
    _gcTimer = null;
    if (_released) return;
    var pending = false;
    for (final v in _all) {
      if (v.channel == null) continue;
      if (v.gain == 0 && v.target == 0 && !v.starting) {
        if (v.idleSince >= 0 && _clock() - v.idleSince >= _tier.idleFreeMs) {
          _disposeVoice(v);
        } else {
          pending = true;
        }
      }
    }
    if (pending) _gcTimer = Timer(const Duration(seconds: 15), _collect);
  }

  Future<void> _syncPlayback() async {
    if (!_initialized || _released) return;
    try {
      if (_shouldPlay) {
        _targetsDirty = true;
        _scheduleLife();
      } else {
        _lifeTimer?.cancel();
        _lifeTimer = null;
        for (final v in _all) {
          _resetRetry(v);
          final ch = v.channel;
          if (ch != null && v.playing && !v.paused) {
            v.paused = true;
            v.applied = -1;
            await ch.pause();
          }
        }
      }
      _wake();
      if (_ticker != null) step(1); // apply (mute / resume) without waiting
    } catch (_) {}
  }

  // ---- wildlife / weather one-shots ----

  void _scheduleLife() {
    if (_lifeTimer != null || _released) return;
    _lifeTimer = Timer(
      Duration(milliseconds: 9000 + _random.nextInt(20000)),
      _fireLife,
    );
  }

  void _fireLife() {
    _lifeTimer = null;
    if (!_shouldPlay) return;
    final day = _dayFactor;
    final vol = _volume * 0.55 * _duckNow;
    if (_weather == AmbienceWeather.storm && autoThunder) {
      _sfx.thunder(distance: _random.nextDouble(), intensity: 0.6);
    } else if (_weather == AmbienceWeather.clear && day > 0.5) {
      if (_random.nextDouble() < 0.45) {
        _sfx.vulture(vol * 0.9);
      } else {
        _sfx.hawk(vol);
      }
    } else if (_weather == AmbienceWeather.clear &&
        _wind > 0.45 &&
        _random.nextBool()) {
      _sfx.gust(vol * 0.9);
    }
    _lifeTimer = Timer(
      Duration(milliseconds: 22000 + _random.nextInt(45000)),
      _fireLife,
    );
  }

  // ---- debug / tests ----

  @visibleForTesting
  double voiceGain(String id) => _voices[id]?.gain ?? -1;

  /// Ambience layers whose target level is above zero (the layer budget).
  @visibleForTesting
  List<String> get activeLayers => [
    for (final e in _voices.entries)
      if (e.value.bus == _Bus.ambience && e.value.target > 0.001) e.key,
  ];

  /// Current music-bus weather level and ambience duck / vehicle trim.
  @visibleForTesting
  double get musicScale => _musicScaleNow;

  @visibleForTesting
  double get ambienceDuck =>
      math.max(0.5, 1.0 - (1.0 - _duckNow) * _ambienceDuckDepth);

  @visibleForTesting
  double get musicDuck => _duckNow;

  @visibleForTesting
  double get vehicleTrim => _vehNow;

  /// True while the mixer ticker is running (it sleeps when nothing moves).
  @visibleForTesting
  bool get ticking => _ticker != null;

  /// Layer ids that currently own a live player (duplicate-loop checks).
  @visibleForTesting
  List<String> get liveLayerAssets => [
    for (final v in _all)
      if (v.channel != null) v.asset,
  ];

  @visibleForTesting
  double voiceTarget(String id) => _voices[id]?.target ?? -1;

  @visibleForTesting
  double voiceVolume(String id) => math.max(0.0, _voices[id]?.applied ?? 0.0);

  @visibleForTesting
  int get liveVoices => _all.where((v) => v.channel != null).length;

  @visibleForTesting
  Iterable<String> get voiceIds => _voices.keys;

  /// Name of the music track that should currently be audible ('' if none).
  @visibleForTesting
  String get currentTrack => _trackFor(effectiveScene);

  void release() {
    if (_released) return;
    _released = true;
    _ticker?.cancel();
    _lifeTimer?.cancel();
    _gcTimer?.cancel();
    _ticker = _lifeTimer = _gcTimer = null;
    for (final v in _all) {
      _resetRetry(v);
      _disposeVoice(v);
    }
    if (identical(_sfx._music, this)) _sfx._music = null;
    if (identical(AudioService.music, this)) AudioService.music = null;
    AudioService._detachIfUnused();
  }
}
