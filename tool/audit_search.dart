// Tìm "tối ưu xấp xỉ" cho từng màn: cầu rẻ nhất thắng được, bằng leo đồi có hạt
// giống cố định xuất phát từ lời giải mẫu (presetEvidence) và `suggestBraces`.
//
//   dart run tool/audit_search.dart [--iters=1500] [--restarts=3] [--levels=1,2]
//
// Ghi `docs/difficulty_data.json` (số liệu thô để lập bảng trong
// docs/difficulty.md) và `test/golden/audit_optima.json` (thiết kế tốt nhất mỗi
// màn, test/logic_audit_balance_test.dart dựng lại và xác nhận thắng).
import 'dart:convert';
import 'dart:io';

import 'package:xuong_cau_flutter/core/api.dart';

import '../test/support/core_probe.dart' show Lcg;

int _cost(List<Beam> b) => b.fold<int>(0, (s, x) => s + x.cost);

String _sig(List<Beam> beams) {
  final parts = [
    for (final b in beams)
      '${b.fromId.compareTo(b.toId) < 0 ? b.fromId : b.toId}|'
          '${b.fromId.compareTo(b.toId) < 0 ? b.toId : b.fromId}|${b.material.index}',
  ]..sort();
  return parts.join(';');
}

/// Thiết kế 3 sao đã biết (lấy từ test/balance_test.dart) làm điểm xuất phát thêm.
const Map<int, String> _kOptimizedSpecs = {
  1: 'W:0,3 1,2; 4,3 3,2; 1,2 2,1 3,2; 2,1 2,2',
  4: 'S:0,3 1,2; 3,3 2,2/W:3,3 4,2; 6,3 5,2',
  8:
      'R:0,2 1,2 2,1.5 3,1.5 4,1.5 5,1.5 6,1.5 7,1.5 8,2 9,2/'
      'C:0,0 1,2; 0,0 2,1.5; tower_450_0 3,1.5; tower_450_0 4,1.5; tower_450_0 5,1.5; tower_450_0 6,1.5; 9,0 7,1.5; 9,0 8,2',
};

List<Beam>? _optimizedStart(Level level) {
  final spec = _kOptimizedSpecs[level.id];
  if (spec == null) return null;
  final custom = <Beam>[];
  for (final part in spec.split('/')) {
    final kv = part.trim().split(':');
    final mat = BridgeMaterial.values.firstWhere(
      (m) => m.serializedName.startsWith(kv[0]),
    );
    custom.addAll(level.chain(mat, kv[1]));
  }
  if (custom.any((b) => b.material.isRoadSurface)) return custom;
  final road = level.presetEvidence!.successful
      .where((b) => b.material == BridgeMaterial.road)
      .toList();
  return [...road, ...custom];
}

class _Eval {
  _Eval(this.level, this.strict, this.collapse);
  final Level level;
  final double collapse;

  /// strict: thắng chỉ khi không thanh nào gãy (cầu nguyên vẹn).
  final bool strict;
  int sims = 0;

  /// Thắng = qua kiểm tra luật + xe tới đích, trong ngân sách.
  ({bool win, double peak, int broken, double time}) run(List<Beam> beams) {
    final r = Rules.evaluate(level, beams);
    if (!r.passed) return (win: false, peak: 9, broken: 99, time: 0);
    sims++;
    final sim = Simulation(level, beams, collapse);
    var i = 0;
    while (!sim.reachedEnd && !sim.failed && i++ < 100) {
      sim.step(0.25);
    }
    return (
      win: sim.reachedEnd && (!strict || sim.brokenCount == 0),
      peak: sim.maxStressEver,
      broken: sim.brokenCount,
      time: sim.elapsed,
    );
  }
}

class _Mutator {
  _Mutator(this.level, this.rnd);
  final Level level;
  final Lcg rnd;
  int _n = 0;
  String _id() => 'm${_n++}';

  List<Beam>? mutate(List<Beam> beams) {
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    final nonRoad = [
      for (final b in beams)
        if (!b.material.isRoadSurface) b,
    ];
    final mats = [
      for (final m in level.allowedMaterials)
        if (!m.isRoadSurface) m,
    ];
    final r = rnd.nextInt(100);
    if (r < 22 && nonRoad.isNotEmpty) {
      final victim = nonRoad[rnd.nextInt(nonRoad.length)];
      return beams.where((b) => b.id != victim.id).toList();
    }
    if (r < 40 && nonRoad.isNotEmpty && mats.length > 1) {
      final b = nonRoad[rnd.nextInt(nonRoad.length)];
      final m = mats[rnd.nextInt(mats.length)];
      if (m == b.material) return null;
      final res = EditOps.changeMaterial(full, beams, {b.id}, m);
      return res.ok ? res.beams : null;
    }
    if (r < 68) {
      final free = [
        for (final a in full.anchors)
          if (Lattice.isFree(a)) a,
      ];
      if (free.isEmpty) return null;
      final a = free[rnd.nextInt(free.length)];
      final step = rnd.nextInt(2) == 0 ? 0.25 : 0.5;
      final dx = (rnd.nextInt(3) - 1) * step;
      final dy = (rnd.nextInt(3) - 1) * step;
      if (dx == 0 && dy == 0) return null;
      final out = EditOps.moveJoints(full, beams, {a.id: (a.x + dx, a.y + dy)});
      return out.ok ? out.beams : null;
    }
    if (r < 86) {
      // Thêm một thanh không phải mặt đường giữa hai khớp gần nhau.
      if (mats.isEmpty) return null;
      final pts = [...full.anchors];
      final a = pts[rnd.nextInt(pts.length)];
      Anchor b;
      if (rnd.nextInt(3) == 0) {
        final x = a.x + (rnd.next() - 0.5) * 4;
        final y = a.y + (rnd.next() - 0.5) * 4;
        final sp = Terrain.nearest(full, x, y, radius: 0.8);
        b = sp != null
            ? (Lattice.fixedNear(full, sp.x, sp.y) ??
                  Terrain.anchorAt(sp.x, sp.y))
            : Lattice.joint(full, (x * 2).round() / 2, (y * 2).round() / 2);
      } else {
        final x = a.x + (rnd.nextInt(7) - 3) * 0.5;
        final y = a.y + (rnd.nextInt(7) - 3) * 0.5;
        b = Lattice.joint(full, x, y);
      }
      final m = mats[rnd.nextInt(mats.length)];
      final chk = Rules.validate(a, b, beams, full, m);
      if (!chk.allowed) return null;
      return [
        ...beams,
        Beam(
          id: _id(),
          fromId: a.id,
          toId: b.id,
          length: chk.length,
          cost: chk.cost,
          material: m,
        ),
      ];
    }
    if (r < 94 && beams.isNotEmpty) {
      final b = beams[rnd.nextInt(beams.length)];
      final a = byId[b.fromId]!;
      final c = byId[b.toId]!;
      final res = EditOps.splitBeam(
        full,
        beams,
        b.id,
        (a.x + c.x) / 2,
        (a.y + c.y) / 2,
        _id,
      );
      return res.ok ? res.beams : null;
    }
    // Thay một đầu thanh sang khớp lân cận.
    if (nonRoad.isEmpty) return null;
    final b = nonRoad[rnd.nextInt(nonRoad.length)];
    final end = rnd.nextInt(2) == 0 ? b.fromId : b.toId;
    final other = end == b.fromId ? b.toId : b.fromId;
    final pivot = byId[end]!;
    final x = pivot.x + (rnd.nextInt(5) - 2) * 0.5;
    final y = pivot.y + (rnd.nextInt(5) - 2) * 0.5;
    final target = Lattice.joint(full, x, y);
    if (target.id == end || target.id == other) return null;
    final rest = beams.where((e) => e.id != b.id).toList();
    final chk = Rules.validate(byId[other]!, target, rest, full, b.material);
    if (!chk.allowed) return null;
    return [
      ...rest,
      b.copyWith(
        fromId: other,
        toId: target.id,
        length: chk.length,
        cost: chk.cost,
      ),
    ];
  }
}

Map<String, Object?> searchLevel(
  Level level,
  int iters,
  int restarts,
  int seed,
  bool strict,
  double collapse,
) {
  final ev = _Eval(level, strict, collapse);
  final presetCost = _cost(level.presetEvidence!.successful);
  final wins = <String, int>{}; // chữ ký -> chi phí
  final withinStar3 = <String>{};
  var best = level.presetEvidence!.successful;
  // Với hệ số sập khác 1 lời giải mẫu có thể không còn thắng.
  var bestCost = ev.run(best).win ? presetCost : 1 << 30;
  var tried = 0;
  var legal = 0;
  var won = 0;
  var neighbourhoodWins = 0;
  var neighbourhoodTries = 0;
  for (var rs = 0; rs < restarts; rs++) {
    final rnd = Lcg(seed * 101 + rs * 7919 + level.id);
    final mut = _Mutator(level, rnd);
    final starts = <List<Beam>>[
      level.presetEvidence!.successful,
      if (_optimizedStart(level) != null) _optimizedStart(level)!,
    ];
    var cur = [...starts[rs % starts.length]];
    // Khởi đầu thêm: nửa số lần restart bắt đầu từ bản đã được chống chéo.
    var curCost = _cost(cur);
    var curWins = ev.run(cur).win;
    var curFit = curWins ? 0.0 : 1e9;
    for (var it = 0; it < iters; it++) {
      // 1-3 phép biến đổi liên tiếp.
      List<Beam>? cand = cur;
      final k = 1 + rnd.nextInt(rnd.nextInt(4) == 0 ? 3 : 2);
      for (var j = 0; j < k && cand != null; j++) {
        cand = mut.mutate(cand);
      }
      if (cand == null || identical(cand, cur)) continue;
      tried++;
      final c = _cost(cand);
      if (c > level.budget) continue;
      legal++;
      final isNeighbour = k == 1;
      final sig = _sig(cand);
      if (c > curCost + 60 && wins.containsKey(sig)) continue;
      final r = ev.run(cand);
      if (!curWins && !r.win) {
        // Chưa có lời giải thắng: leo theo mức hỏng (ít thanh gãy, ứng suất thấp).
        final fit = r.broken * 10.0 + r.peak;
        if (fit < curFit || curFit >= 1e9) {
          cur = cand;
          curCost = c;
          curFit = fit;
        }
        continue;
      }
      if (isNeighbour) {
        neighbourhoodTries++;
        if (r.win) neighbourhoodWins++;
      }
      if (!r.win) continue;
      won++;
      if (!curWins) {
        curWins = true;
        curCost = c;
        cur = cand;
        if (c < bestCost) {
          best = cand;
          bestCost = c;
        }
      }
      wins[sig] = c;
      if (c <= level.starCostLimit) withinStar3.add(sig);
      // Chấp nhận nếu không đắt hơn (cho phép đi ngang để thoát bẫy).
      if (c <= curCost) {
        cur = cand;
        curCost = c;
        if (c < bestCost) {
          best = cand;
          bestCost = c;
        }
      }
    }
  }
  final costs = wins.values.toList()..sort();
  final bestEval = ev.run(best);
  return {
    'level': level.id,
    'budget': level.budget,
    'star3': level.starCostLimit,
    'star2': level.budgetStarLimits[1],
    'preset': presetCost,
    'presetBeams': level.presetEvidence!.successful.length,
    'best': bestCost >= 1 << 30 ? null : bestCost,
    'bestBeams': best.length,
    'bestNonRoad': best.where((b) => !b.material.isRoadSurface).length,
    'bestPeak': bestEval.peak,
    'bestBroken': bestEval.broken,
    'bestTime': bestEval.time,
    'tried': tried,
    'legal': legal,
    'won': won,
    'sims': ev.sims,
    'distinctWins': wins.length,
    'distinctWinsWithin3Star': withinStar3.length,
    'winCostMin': costs.isEmpty ? null : costs.first,
    'winCostMedian': costs.isEmpty ? null : costs[costs.length ~/ 2],
    'neighbourWinRate': neighbourhoodTries == 0
        ? null
        : neighbourhoodWins / neighbourhoodTries,
    'design': [
      for (final b in best)
        {
          'id': b.id,
          'from': b.fromId,
          'to': b.toId,
          'mat': b.material.serializedName,
          'len': b.length,
          'cost': b.cost,
        },
    ],
  };
}

void main(List<String> args) {
  int arg(String name, int def) {
    for (final a in args) {
      if (a.startsWith('--$name=')) return int.parse(a.split('=')[1]);
    }
    return def;
  }

  final strict = args.contains('--strict');
  final collapse = args
      .where((a) => a.startsWith('--collapse='))
      .map((a) => double.parse(a.split('=')[1]))
      .firstOrNull ?? 1.0;
  final iters = arg('iters', 1500);
  final restarts = arg('restarts', 3);
  final only = args
      .where((a) => a.startsWith('--levels='))
      .expand((a) => a.split('=')[1].split(','))
      .map(int.parse)
      .toSet();
  final results = <Map<String, Object?>>[];
  for (final level in Levels.all) {
    if (only.isNotEmpty && !only.contains(level.id)) continue;
    final sw = Stopwatch()..start();
    final r = searchLevel(level, iters, restarts, 20260101, strict, collapse);
    results.add(r);
    stdout.writeln(
      'L${level.id}: preset ${r['preset']} -> best ${r['best']} '
      '(${r['bestBeams']} thanh) budget ${r['budget']} 3sao ${r['star3']} '
      'distinct=${r['distinctWins']} legal=${r['legal']} won=${r['won']} '
      'peak=${(r['bestPeak'] as double).toStringAsFixed(2)} gãy=${r['bestBroken']} '
      '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)}s',
    );
  }
  final json = const JsonEncoder.withIndent('  ').convert(results);
  File(
    collapse != 1.0
        ? 'docs/difficulty_data_collapse$collapse.json'
        : strict
        ? 'docs/difficulty_data_strict.json'
        : 'docs/difficulty_data.json',
  ).writeAsStringSync(json);
  final optima = {
    for (final r in results) '${r['level']}': r['design'],
  };
  if (strict && only.isEmpty && collapse == 1.0) {
    File(
      'test/golden/audit_optima.json',
    ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(optima));
  }
  stdout.writeln('xong ${results.length} màn');
}
