// Benchmark lõi (thuần Dart, không phụ thuộc Flutter): dùng chung cho
//  - test/perf_core_benchmark_test.dart (JIT, trong flutter test),
//  - tool/bench_core.dart (chạy bằng `dart run` hoặc biên dịch AOT:
//    `dart compile exe tool/bench_core.dart`, sát với bản release trên máy).
import 'dart:math' as math;

import 'package:xuong_cau_flutter/core/api.dart';

import 'core_probe.dart';

class _Stat {
  _Stat(this.name);
  final String name;
  final List<double> ms = [];
  void add(double v) => ms.add(v);
  double get mean => ms.isEmpty ? 0 : ms.reduce((a, b) => a + b) / ms.length;

  /// Trung vị — ít bị nhiễu bởi tiến trình khác hơn trung bình.
  double get med {
    if (ms.isEmpty) return 0;
    final s = [...ms]..sort();
    return s[s.length ~/ 2];
  }
  double get max => ms.isEmpty ? 0 : ms.reduce(math.max);
  double get p95 {
    if (ms.isEmpty) return 0;
    final s = [...ms]..sort();
    return s[((s.length - 1) * 0.95).floor()];
  }
}

double _us(Stopwatch sw) => sw.elapsedMicroseconds / 1000.0;

/// Chạy [fn] [iters] lần (sau [warm] lần khởi động) và đo từng lần.
_Stat _time(String name, void Function(int) fn, {int iters = 50, int warm = 3}) {
  for (var i = 0; i < warm; i++) {
    fn(i);
  }
  final st = _Stat(name);
  final sw = Stopwatch();
  for (var i = 0; i < iters; i++) {
    sw.reset();
    sw.start();
    fn(i);
    sw.stop();
    st.add(_us(sw));
  }
  return st;
}

String _fmt(_Stat s) =>
    'med ${s.med.toStringAsFixed(3)} ms   p95 ${s.p95.toStringAsFixed(3)}   max ${s.max.toStringAsFixed(3)}';


/// Chạy toàn bộ benchmark lõi, mỗi dòng kết quả đi qua [row].
void runCoreBenchmarks(void Function(String name, String detail) row) {
  // mô phỏng đầy đủ lời giải mẫu mỗi màn
  {
    final total = _Stat('all');
    for (final level in Levels.all) {
      final beams = level.presetEvidence!.successful;
      final st = _time('sim', (_) {
        final sim = Simulation(level, beams, 1.0);
        var i = 0;
        while (!sim.reachedEnd && !sim.failed && i++ < 200) {
          sim.step(0.25);
        }
      }, iters: 12, warm: 2);
      total.add(st.med);
      row(
        'sim đủ chuyến  màn ${level.id} (${beams.length} thanh)',
        _fmt(st),
      );
    }
    row('sim đủ chuyến  TỔNG 12 màn', '${total.ms.reduce((a, b) => a + b).toStringAsFixed(2)} ms');
  }

  // sim theo khung 60fps (advance 1/60) — chi phí mỗi khung
  {
    final worst = _Stat('frame');
    for (final level in Levels.all) {
      final beams = level.presetEvidence!.successful;
      final sim = Simulation(level, beams, 1.0);
      final sw = Stopwatch();
      var frames = 0;
      final st = _Stat('f');
      while (!sim.reachedEnd && !sim.failed && frames++ < 2000) {
        sw.reset();
        sw.start();
        sim.step(1 / 60);
        sw.stop();
        st.add(_us(sw));
      }
      worst.add(st.max);
      if (level.id == 1 || level.id == 6 || level.id == 11 || level.id == 12) {
        row('khung 1/60 màn ${level.id}', _fmt(st));
      }
    }
    row('khung 1/60 xấu nhất mọi màn (max)', '${worst.max.toStringAsFixed(3)} ms');
  }

  // ứng suất tĩnh (phân tích điểm yếu)
  {
    final total = _Stat('t');
    for (final level in Levels.all) {
      final beams = level.presetEvidence!.successful;
      final st = _time('static', (_) {
        Rules.staticStress(level, beams);
      }, iters: 12, warm: 2);
      total.add(st.med);
      if (level.id == 1 || level.id == 6 || level.id == 12) {
        row('staticStress màn ${level.id} (${beams.length} thanh)', _fmt(st));
      }
    }
    row('staticStress TB 12 màn', '${(total.ms.reduce((a, b) => a + b) / 12).toStringAsFixed(2)} ms');
  }

  // phân tích điểm yếu đầy đủ: stress + gợi ý chống chéo
  {
    final total = _Stat('a');
    for (final level in Levels.all) {
      final beams = level.presetEvidence!.successful;
      final st = _time('analysis', (_) {
        EditOps.stress(level, beams);
        EditOps.suggestBraces(level, beams, BridgeMaterial.wood, () => 'h');
      }, iters: 10, warm: 2);
      total.add(st.med);
      if (level.id == 1 || level.id == 6 || level.id == 12) {
        row('phân tích (stress+braces) màn ${level.id}', _fmt(st));
      }
    }
    row('phân tích TB 12 màn', '${(total.ms.reduce((a, b) => a + b) / 12).toStringAsFixed(2)} ms');
    final sg = _Stat('s');
    for (final level in Levels.all) {
      final beams = level.presetEvidence!.successful;
      sg.add(
        _time('braces', (_) {
          EditOps.suggestBraces(level, beams, BridgeMaterial.wood, () => 'h');
        }, iters: 12, warm: 2).med,
      );
    }
    row('suggestBraces TB 12 màn', '${sg.med.toStringAsFixed(3)} ms');
    final un = _Stat('u');
    for (final level in Levels.all) {
      final beams = level.presetEvidence!.successful;
      un.add(
        _time('unbraced', (_) {
          EditOps.unbracedCount(level, beams);
        }, iters: 16, warm: 2).med,
      );
    }
    row('unbracedCount TB 12 màn', '${un.med.toStringAsFixed(3)} ms');
    final mi = _Stat('m');
    for (final level in Levels.all) {
      final beams = level.presetEvidence!.successful;
      mi.add(
        _time('mirror', (_) {
          Rules.mirror(level, beams);
        }, iters: 16, warm: 2).med,
      );
    }
    row('Rules.mirror (đối xứng) TB 12 màn', '${mi.med.toStringAsFixed(3)} ms');
  }

  // kiểm tra hợp lệ khi kéo (validate / bị chôn / bắt dính)
  {
    final val = _Stat('val');
    final valTerrain = _Stat('valT');
    final snap = _Stat('snap');
    final buried = _Stat('buried');
    final move = _Stat('move');
    for (final level in Levels.all) {
      final beams = level.presetEvidence!.successful;
      final full = Lattice.resolve(level, beams);
      final rnd = Lcg(77 + level.id);
      final area = Lattice.buildArea(full);
      final mats = level.allowedMaterials.toList();
      final pool = [...full.anchors];
      for (final p in Lattice.points(full)) {
        pool.add(Lattice.joint(full, p.x, p.y));
      }
      final sw = Stopwatch();
      for (var q = 0; q < 600; q++) {
        final a = pool[rnd.nextInt(pool.length)];
        final x = a.x + (rnd.next() - 0.5) * 2.4;
        final y = a.y + (rnd.next() - 0.5) * 2.4;
        final b = Lattice.joint(full, (x * 20).round() / 20, (y * 20).round() / 20);
        final m = mats[rnd.nextInt(mats.length)];
        sw.reset();
        sw.start();
        final c = Rules.validate(a, b, beams, full, m);
        sw.stop();
        val.add(_us(sw));
        if (c.errorCode == 'NONE' || c.errorCode == 'OBSTACLE_INTERSECTION') {
          valTerrain.add(_us(sw));
        }
      }
      for (var q = 0; q < 300; q++) {
        final x = area.left + rnd.next() * (area.right - area.left);
        final y = area.top + rnd.next() * (area.bottom - area.top);
        final from = pool[rnd.nextInt(pool.length)];
        sw.reset();
        sw.start();
        EditOps.snap(full, beams, x, y, from: from, radius: 0.45);
        sw.stop();
        snap.add(_us(sw));
      }
      for (var q = 0; q < 40; q++) {
        final p = perturbed(level, beams, q + 5);
        sw.reset();
        sw.start();
        Rules.buriedBeams(Lattice.resolve(level, p), p);
        sw.stop();
        buried.add(_us(sw));
      }
      final free = full.anchors.where(Lattice.isFree).toList();
      if (free.isNotEmpty) {
        for (var q = 0; q < 120; q++) {
          final j = free[rnd.nextInt(free.length)];
          final targets = {
            j.id: (j.x + (rnd.next() - 0.5) * 0.8, j.y + (rnd.next() - 0.5) * 0.8),
          };
          sw.reset();
          sw.start();
          EditOps.moveJoints(full, beams, targets);
          sw.stop();
          move.add(_us(sw));
        }
      }
    }
    row('validate 1 thanh (mọi truy vấn)', _fmt(val));
    row('validate 1 thanh (đến bước địa hình)', _fmt(valTerrain));
    row('EditOps.snap 1 lần (mỗi pointer-move)', _fmt(snap));
    row('buriedBeams cả cầu', _fmt(buried));
    row('moveJoints xem trước (kéo 1 khớp)', _fmt(move));
  }

  // cầu dày ~90 thanh (kịch bản xấu nhất)
  {
    final sim = _Stat('sim');
    final stat = _Stat('stat');
    final ana = _Stat('ana');
    final brace = _Stat('brace');
    final unb = _Stat('unb');
    final frame = _Stat('frame');
    final valid = _Stat('valid');
    final resolve = _Stat('resolve');
    final sync = _Stat('sync');
    final evalS = _Stat('eval');
    final tri = _Stat('tri');
    final twins = _Stat('twins');
    final bulk = _Stat('bulk');
    for (final level in Levels.all) {
      final dense = denseDesign(level);
      sim.add(_time('sim', (_) {
        final s = Simulation(level, dense, 1.0);
        var i = 0;
        while (!s.reachedEnd && !s.failed && i++ < 200) {
          s.step(0.25);
        }
      }, iters: 9, warm: 2).med);
      stat.add(_time('stat', (_) {
        Rules.staticStress(level, dense);
      }, iters: 9, warm: 2).med);
      ana.add(_time('ana', (_) {
        EditOps.stress(level, dense);
        EditOps.suggestBraces(level, dense, BridgeMaterial.wood, () => 'h');
      }, iters: 9, warm: 2).med);
      brace.add(_time('brace', (_) {
        EditOps.suggestBraces(level, dense, BridgeMaterial.wood, () => 'h');
      }, iters: 9, warm: 2).med);
      unb.add(_time('unb', (_) {
        EditOps.unbracedCount(level, dense);
      }, iters: 9, warm: 2).med);
      final s = Simulation(level, dense, 1.0);
      final sw = Stopwatch();
      var f = 0;
      while (!s.reachedEnd && !s.failed && f++ < 2000) {
        sw.reset();
        sw.start();
        s.step(1 / 60);
        sw.stop();
        frame.add(_us(sw));
      }
      resolve.add(_time('resolve', (_) {
        Lattice.resolve(level, dense);
      }, iters: 30, warm: 3).med);
      sync.add(_time('sync', (_) {
        Lattice.sync(level, dense);
      }, iters: 30, warm: 3).med);
      evalS.add(_time('eval', (_) {
        Rules.evaluate(level, dense);
      }, iters: 30, warm: 3).med);
      final base = level.presetEvidence!.successful;
      tri.add(_time('tri', (_) {
        Rules.autoTriangulate(level, base.take(base.length - 1).toList(), base.last);
      }, iters: 20, warm: 3).med);
      twins.add(_time('twins', (_) {
        final ids = {for (final b in dense) b.id};
        for (final b in dense) {
          if (ids.contains(b.id)) EditOps.findMirror(level, dense, b);
        }
      }, iters: 8, warm: 2).med);
      bulk.add(_time('bulk', (_) {
        EditOps.withMirrorTwins(level, dense, {for (final b in dense) b.id});
      }, iters: 8, warm: 2).med);
      final full = Lattice.resolve(level, dense);
      final rnd = Lcg(3 + level.id);
      final pool = [...full.anchors];
      for (final p in Lattice.points(full)) {
        pool.add(Lattice.joint(full, p.x, p.y));
      }
      final mats = level.allowedMaterials.toList();
      for (var q = 0; q < 300; q++) {
        final a = pool[rnd.nextInt(pool.length)];
        final b = Lattice.joint(
          full,
          ((a.x + (rnd.next() - 0.5) * 2.4) * 20).round() / 20,
          ((a.y + (rnd.next() - 0.5) * 2.4) * 20).round() / 20,
        );
        sw.reset();
        sw.start();
        Rules.validate(a, b, dense, full, mats[rnd.nextInt(mats.length)]);
        sw.stop();
        valid.add(_us(sw));
      }
    }
    row('DÀY 90 thanh: sim đủ chuyến TB', '${sim.med.toStringAsFixed(2)} ms   max ${sim.max.toStringAsFixed(2)}');
    row('DÀY 90 thanh: khung 1/60', _fmt(frame));
    row('DÀY 90 thanh: staticStress TB', '${stat.med.toStringAsFixed(2)} ms   max ${stat.max.toStringAsFixed(2)}');
    row('DÀY 90 thanh: phân tích (stress+braces)', '${ana.med.toStringAsFixed(2)} ms   max ${ana.max.toStringAsFixed(2)}');
    row('DÀY 90 thanh: suggestBraces', '${brace.med.toStringAsFixed(2)} ms   max ${brace.max.toStringAsFixed(2)}');
    row('DÀY 90 thanh: unbracedCount', '${unb.med.toStringAsFixed(2)} ms   max ${unb.max.toStringAsFixed(2)}');
    row('DÀY 90 thanh: validate 1 thanh', _fmt(valid));
    row('DÀY 90 thanh: Lattice.resolve', '${resolve.med.toStringAsFixed(4)} ms');
    row('DÀY 90 thanh: Lattice.sync', '${sync.med.toStringAsFixed(4)} ms');
    row('DÀY 90 thanh: autoTriangulate 1 thanh', '${tri.med.toStringAsFixed(4)} ms');
    row('DÀY 90 thanh: tìm thanh đối xứng cho cả cầu', '${twins.med.toStringAsFixed(4)} ms');
    row('DÀY 90 thanh: đối xứng cả cầu (withMirrorTwins)', '${bulk.med.toStringAsFixed(4)} ms');
    row('DÀY 90 thanh: Rules.evaluate', '${evalS.med.toStringAsFixed(4)} ms');
  }

  // truy vấn địa hình thô
  {
    final seg = _Stat('seg');
    final nearest = _Stat('nearest');
    final inside = _Stat('inside');
    for (final level in Levels.all) {
      final full = Lattice.resolve(level, level.presetEvidence!.successful);
      final area = Lattice.buildArea(full);
      final rnd = Lcg(5 + level.id);
      final sw = Stopwatch();
      for (var q = 0; q < 400; q++) {
        final x = area.left + rnd.next() * (area.right - area.left);
        final y = area.top + rnd.next() * (area.bottom - area.top);
        sw.reset();
        sw.start();
        Terrain.segmentBuried(full, x, y, x + 1.8 * (rnd.next() - 0.5), y + 1.8 * (rnd.next() - 0.5));
        sw.stop();
        seg.add(_us(sw));
        sw.reset();
        sw.start();
        Terrain.nearest(full, x, y, radius: 0.45);
        sw.stop();
        nearest.add(_us(sw));
        sw.reset();
        sw.start();
        Terrain.isInside(full, x, y);
        sw.stop();
        inside.add(_us(sw));
      }
    }
    row('Terrain.segmentBuried', _fmt(seg));
    row('Terrain.nearest', _fmt(nearest));
    row('Terrain.isInside', _fmt(inside));
  }

}
