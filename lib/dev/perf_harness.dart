// Dev-only measurement harness (compiled in only with --dart-define=XC_PERF=true).
//
// Listens on 127.0.0.1:8765 (use `adb forward tcp:8765 tcp:8765`), POST scenario
// lines to /run, GET /out for one result line per scenario (also logcat,
// prefix `XCPERF`). CPU comes from
// /proc/self (same unit as `top`: 100% = one core), frame stats from FrameTiming.
//
// Scenario line:  label | key=value key=value ...
//   screen=menu|map|settings|build|run   level=1..12   q=low|medium|high
//   hour=auto|morning|afternoon|sunset|night   wx=day|night|rain|storm
//   view=flat|tilt   warm=<s>  meas=<s>
//   pan=1  (simulate a continuous camera pan while measuring)
import 'dart:async';
import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:ui' as ui;


import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Offset;
import 'package:flutter/scheduler.dart';

import '../core/api.dart';
import '../scene/build_camera.dart';
import '../scene/frame_governor.dart';
import '../scene/quality.dart';
import '../scene/weather.dart';
import 'perf_stage.dart';
import '../ui/view_models/game_view_model.dart';

const bool kPerfHarness = bool.fromEnvironment('XC_PERF');

class PerfHarness {
  PerfHarness(this.game);
  final GameViewModel game;

  final _log = StringBuffer();
  bool _busy = false;
  final _timings = <_T>[];

  static void start(GameViewModel game) {
    if (!kPerfHarness) return;
    PerfHarness(game)._init();
  }

  Future<void> _init() async {
    SchedulerBinding.instance.addTimingsCallback((list) {
      for (final t in list) {
        _timings.add(
          _T(
            t.timestampInMicroseconds(ui.FramePhase.rasterFinish),
            t.buildDuration.inMicroseconds / 1000,
            t.rasterDuration.inMicroseconds / 1000,
            t.totalSpan.inMicroseconds / 1000,
          ),
        );
      }
      if (_timings.length > 20000) _timings.removeRange(0, 10000);
    });
    // adb forward tcp:8765 tcp:8765; POST scenarios to /run, GET /out for results.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8765);
    server.listen((req) async {
      if (req.method == 'POST' && req.uri.path == '/run') {
        final text = await utf8.decoder.bind(req).join();
        if (_busy) {
          req.response.write('busy');
        } else {
          _log.clear();
          _busy = true;
          unawaited(_runAll(text));
          req.response.write('started');
        }
      } else {
        req.response.write(_log.toString());
      }
      await req.response.close();
    });
    debugPrint('XCPERF ready');
  }

  Future<void> _runAll(String text) async {
    try {
      for (final raw in text.split('\n')) {
        final line = raw.trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        await _scenario(line);
      }
    } catch (e, st) {
      _emit('XCPERF error $e $st');
    } finally {
      _emit('XCPERF done');
      _busy = false;
    }
  }

  void _emit(String s) {
    debugPrint(s);
    _log.writeln(s);
  }

  static Future<void> _wait(double s) =>
      Future<void>.delayed(Duration(milliseconds: (s * 1000).round()));

  Future<void> _scenario(String line) async {
    final parts = line.split('|');
    final label = parts.first.trim();
    final kv = <String, String>{};
    if (parts.length > 1) {
      for (final tok in parts[1].trim().split(RegExp(r'\s+'))) {
        final i = tok.indexOf('=');
        if (i > 0) kv[tok.substring(0, i)] = tok.substring(i + 1);
      }
    }
    final screen = kv['screen'] ?? 'build';
    final warm = double.tryParse(kv['warm'] ?? '') ?? 5;
    final meas = double.tryParse(kv['meas'] ?? '') ?? 8;

    final q = SceneQuality.parse(kv['q']);
    if (kv['q'] == 'auto') {
      SceneQualitySettings.resetToAuto();
    } else if (q != null) {
      SceneQualitySettings.current.value = q;
    }
    final hour = kv['hour'];
    if (hour != null) {
      DayTimeSettings.current.value = DayTime.parse(hour) ?? DayTime.auto;
    }
    final wx = kv['wx'];
    if (wx != null) {
      for (final k in WeatherKind.values) {
        if (k.name == wx) WeatherCycle.debugLatest?.value = k;
      }
    }

    // Always start from the menu so every scenario begins from the same state.
    game.panel = null;
    game.goTo(AppScreen.menu);
    await _wait(1.0);
    final levelNo = int.tryParse(kv['level'] ?? '') ?? 1;
    final level = Levels.all[(levelNo - 1).clamp(0, Levels.all.length - 1)];
    switch (screen) {
      case 'menu':
        break;
      case 'map':
        game.goTo(AppScreen.map);
        break;
      case 'settings':
        game.goTo(AppScreen.menu);
        game.panel = AppPanel.settings;
        break;
      case 'build':
      case 'run':
        game.play(level, showIntro: false);
        await _wait(2.5);
        if (kv['view'] == 'tilt') {
          game.pointer.camera.applyPreset(ViewPreset.tilt3D, animate: false);
        } else {
          game.pointer.camera.snapTo2D();
        }
        if (screen == 'run') {
          game.loadPreset(level.presetEvidence!.successful, 'perf');
          await _wait(0.4);
          game.runTest();
        }
        break;
    }
    Timer? panTimer;
    if (kv['pan'] == '1') {
      var n = 0;
      game.pointer.camera.pinch(1.6, const Offset(500, 250));
      panTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
        n++;
        game.pointer.camera.panBy(Offset((n ~/ 60).isEven ? 3 : -3, 0));
      });
    }
    await _wait(warm);

    PerfStage.drain();
    final cpu0 = _cpuSample();
    final t0 = Timeline.now;
    final wall = Stopwatch()..start();
    await _wait(meas);
    wall.stop();
    final t1 = Timeline.now;
    final cpu1 = _cpuSample();
    final stages = PerfStage.drain();
    await _wait(1.3); // FrameTiming arrives in batches.
    panTimer?.cancel();
    if (kv['pan'] == '1') game.pointer.camera.reset();

    final secs = wall.elapsedMicroseconds / 1e6;
    final frames = _timings
        .where((t) => t.finish >= t0 && t.finish <= t1)
        .toList();
    final n = frames.length;
    double avg(Iterable<double> v) => v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
    double pct(List<double> v, double p) {
      if (v.isEmpty) return 0;
      final s = [...v]..sort();
      return s[((s.length - 1) * p).round()];
    }

    final tot = frames.map((f) => f.total).toList();
    final gaps = <double>[];
    for (var i = 1; i < frames.length; i++) {
      gaps.add((frames[i].finish - frames[i - 1].finish) / 1000);
    }
    final cpuTotal = (cpu1.total - cpu0.total) / secs * 100;
    final byThread = <String, double>{};
    cpu1.byName.forEach((k, v) {
      final d = (v - (cpu0.byName[k] ?? 0)) / secs * 100;
      if (d >= 1) byThread[k] = d;
    });
    final top = byThread.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final threads = top
        .take(6)
        .map((e) => '${e.key}:${e.value.toStringAsFixed(0)}')
        .join(',');

    String f1(double v) => v.toStringAsFixed(1);
    _emit(
      'XCPERF $label|fps=${f1(n / secs)}|cpu=${f1(cpuTotal)}|build=${f1(avg(frames.map((f) => f.build)))}'
      '|raster=${f1(avg(frames.map((f) => f.raster)))}|p90=${f1(pct(tot, .9))}|p99=${f1(pct(tot, .99))}'
      '|gap99=${f1(pct(gaps, .99))}|gt16=${tot.where((x) => x > 16.7).length}|gt33=${tot.where((x) => x > 33.4).length}'
      '|stage=$stages|out=${game.outcome != null ? 1 : 0}|frames=$n|gov=${SceneQualitySettings.isAuto}/${SceneQualitySettings.adaptive.value}/${FrameGovernor.busyFps}/${SceneQualitySettings.ceiling.name}|qend=${SceneQualitySettings.current.value.name}|rss=${_rssMb().toStringAsFixed(0)}|temp=${_batteryTemp()}|thr=$threads',
    );
  }

  double _rssMb() {
    try {
      final parts = File('/proc/self/statm').readAsStringSync().split(' ');
      return int.parse(parts[1]) * 4096 / 1048576;
    } catch (_) {
      return 0;
    }
  }

  String _batteryTemp() {
    try {
      final v = int.parse(
        File('/sys/class/power_supply/battery/temp').readAsStringSync().trim(),
      );
      return (v / 10).toStringAsFixed(1);
    } catch (_) {
      return '?';
    }
  }

  _Cpu _cpuSample() {
    final byName = <String, double>{};
    var total = 0.0;
    try {
      for (final e in Directory('/proc/self/task').listSync()) {
        try {
          final s = File('${e.path}/stat').readAsStringSync();
          final open = s.indexOf('(');
          final close = s.lastIndexOf(')');
          final name = s.substring(open + 1, close);
          final rest = s.substring(close + 2).split(' ');
          final ticks = double.parse(rest[11]) + double.parse(rest[12]);
          final sec = ticks / 100.0;
          total += sec;
          final key = name.replaceAll(RegExp(r'\d+$'), '');
          byName[key] = (byName[key] ?? 0) + sec;
        } catch (_) {}
      }
    } catch (_) {}
    return _Cpu(total, byName);
  }
}

class _T {
  _T(this.finish, this.build, this.raster, this.total);
  final int finish;
  final double build, raster, total;
}

class _Cpu {
  _Cpu(this.total, this.byName);
  final double total;
  final Map<String, double> byName;
}
