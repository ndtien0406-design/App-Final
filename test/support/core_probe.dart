// Bộ "thăm dò" xác định (không ngẫu nhiên thật) cho lõi trò chơi: chạy mô phỏng
// và các truy vấn hình học trên cả 12 màn, trả về số liệu để so với bản gốc.
//
// Dùng ở hai nơi:
//  - test/tool/gen_core_golden_test.dart: ghi test/golden/core_baseline.json từ
//    bản CHƯA tối ưu (chỉ chạy tay, khi đặt GEN_CORE_GOLDEN=1);
//  - test/core_equivalence_test.dart: so bản đang chạy với file golden đó.
import 'dart:math' as math;

import 'package:xuong_cau_flutter/core/api.dart';

/// Băm FNV-1a 32 bit (ổn định giữa các lần chạy / nền tảng).
int fnv(String s) {
  var h = 0x811C9DC5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
  }
  return h;
}

/// Bộ sinh số giả ngẫu nhiên tất định (LCG) — không phụ thuộc nền tảng.
class Lcg {
  Lcg(this._s);
  int _s;
  double next() {
    _s = (_s * 6364136223846793005 + 1442695040888963407) & 0x7FFFFFFFFFFFFFFF;
    return ((_s >> 20) & 0xFFFFFFF) / 0xFFFFFFF;
  }

  int nextInt(int n) => (next() * n).floor().clamp(0, n - 1);
}

/// Tập thiết kế mẫu cho từng màn: lời giải mẫu + các bản "phản ví dụ".
Map<String, List<Beam>> sampleDesigns(Level level) {
  final ev = level.presetEvidence;
  if (ev == null) return const {};
  return {
    'successful': ev.successful,
    if (ev.structuralCollapse != null) 'collapse': ev.structuralCollapse!,
    'disconnected': ev.disconnected,
  };
}

/// Chạy trọn một mô phỏng và rút gọn thành các con số so sánh được.
Map<String, Object?> captureSim(
  Level level,
  List<Beam> beams, [
  double collapse = 1.0,
]) {
  final sim = Simulation(level, beams, collapse);
  var i = 0;
  while (!sim.reachedEnd && !sim.failed && i++ < 200) {
    sim.step(0.25);
  }
  final frames = sim.replayFrames();
  var checksum = 0.0;
  var stressSum = 0.0;
  for (var k = 0; k < frames.length; k++) {
    final f = frames[k];
    final w = 1.0 + (k % 7) * 0.13;
    for (final b in f.beams) {
      checksum += w * (b.x1 * 1.1 + b.y1 * 1.3 + b.x2 * 1.7 + b.y2 * 1.9);
      stressSum += w * b.stressRatio;
    }
    for (final v in f.vehicles) {
      checksum += w * (v.x * 2.3 + v.y * 2.9 + v.angle * 3.1);
    }
    checksum += f.time;
  }
  final last = sim.frame();
  return {
    'elapsed': sim.elapsed,
    'maxStress': sim.maxStressEver,
    'broken': sim.brokenCount,
    'reached': sim.reachedEnd,
    'failed': sim.failed,
    'boat': sim.boatCollided,
    'stars': (sim.collectedStarIds.toList()..sort()),
    'events': sim.events.length,
    'eventSeq': fnv(sim.events
        .map((e) => '${e.type.index}:${e.id ?? ''}:${e.time.toStringAsFixed(6)}')
        .join(','))
        ,
    'frames': frames.length,
    'checksum': checksum,
    'stressSum': stressSum,
    'lastTime': last.time,
    'lastBeams': [
      for (final b in last.beams.take(12))
        [b.x1, b.y1, b.x2, b.y2, b.stressRatio],
    ],
    'top': [
      for (final t in sim.topStressed(3)) '${t.beamId}:${t.peakStressRatio}',
    ],
  };
}

/// Cầu "dày" (~[target] thanh): lời giải mẫu cộng lưới gỗ nối các điểm gần
/// nhau. Dùng làm kịch bản xấu nhất (người chơi xây rất nhiều thanh).
List<Beam> denseDesign(Level level, {int target = 90}) {
  final base = [...level.presetEvidence!.successful];
  final full = Lattice.resolve(level, base);
  final pool = <Anchor>[
    for (final a in full.anchors)
      if (!Terrain.isAnchor(a)) a,
  ];
  for (final p in Lattice.points(full)) {
    if (pool.length > 140) break;
    pool.add(Lattice.joint(full, p.x, p.y));
  }
  final wood = level.allowedMaterials.contains(BridgeMaterial.wood)
      ? BridgeMaterial.wood
      : level.allowedMaterials.firstWhere((m) => !m.isRoadSurface,
          orElse: () => level.allowedMaterials.first);
  var n = 0;
  for (var i = 0; i < pool.length && base.length < target; i++) {
    for (var j = i + 1; j < pool.length && base.length < target; j++) {
      final a = pool[i];
      final b = pool[j];
      if (hypot2d(a.x - b.x, a.y - b.y) > 1.6) continue;
      if (a.isGround && b.isGround) continue;
      final c = Rules.validate(a, b, base, full, wood);
      if (!c.allowed) continue;
      base.add(
        Beam(
          id: 'dense${n++}',
          fromId: a.id,
          toId: b.id,
          length: c.length,
          cost: c.cost,
          material: wood,
        ),
      );
    }
  }
  return base;
}

Map<String, double> captureStatic(Level level, List<Beam> beams) =>
    Rules.staticStress(level, beams);

/// Các truy vấn kiểm tra hợp lệ ngẫu nhiên (kéo thanh) trên [level].
/// Trả về chuỗi một ký tự/kết quả + hash, đủ để phát hiện mọi khác biệt.
Map<String, Object?> captureValidate(Level level, List<Beam> beams, int seed) {
  final rnd = Lcg(seed);
  final full = Lattice.resolve(level, beams);
  final area = Lattice.buildArea(full);
  final pool = <Anchor>[...full.anchors];
  final grid = Lattice.points(full);
  for (final p in grid) {
    pool.add(Lattice.joint(full, p.x, p.y));
  }
  final mats = level.allowedMaterials.toList();
  final buf = StringBuffer();
  var allowed = 0;
  var total = 0;
  var lenSum = 0.0;
  var costSum = 0;
  final codes = <String, int>{};
  for (var q = 0; q < 1500; q++) {
    final a = pool[rnd.nextInt(pool.length)];
    Anchor b;
    final mode = rnd.nextInt(6);
    if (mode == 0) {
      b = pool[rnd.nextInt(pool.length)];
    } else if (mode == 1) {
      // Điểm tự do bất kỳ (0,05 ô) quanh vùng xây.
      final x = ((area.left - 0.5 + rnd.next() * (area.right - area.left + 1)) *
              20)
          .round() /
          20;
      final y = ((area.top - 0.5 + rnd.next() * (area.bottom - area.top + 1)) *
              20)
          .round() /
          20;
      b = Lattice.joint(full, x, y);
    } else if (mode == 2) {
      // Neo đất trên bề mặt (hoặc điểm lệch).
      final x = area.left + rnd.next() * (area.right - area.left);
      final y = area.top + rnd.next() * (area.bottom - area.top);
      final sp = Terrain.nearest(full, x, y, radius: 1.2);
      b = sp != null
          ? Terrain.anchorAt(sp.x, sp.y)
          : Lattice.joint(full, x, y);
    } else {
      // Gần a: thanh ngắn kiểu kéo khớp (đa số các truy vấn).
      final x = a.x + (rnd.next() - 0.5) * 3.0;
      final y = a.y + (rnd.next() - 0.5) * 3.0;
      b = Lattice.joint(full, (x * 20).round() / 20, (y * 20).round() / 20);
    }
    final m = mats[rnd.nextInt(mats.length)];
    final c = Rules.validate(a, b, beams, full, m);
    total++;
    if (c.allowed) allowed++;
    codes.update(c.errorCode, (v) => v + 1, ifAbsent: () => 1);
    lenSum += c.length;
    costSum += c.cost;
    buf.write('${c.errorCode}|${c.length.toStringAsFixed(9)}|${c.cost};');
  }
  return {
    'total': total,
    'allowed': allowed,
    'codes': (codes.entries.toList()..sort((p, q) => p.key.compareTo(q.key)))
        .map((e) => '${e.key}=${e.value}')
        .toList(),
    'lenSum': lenSum,
    'costSum': costSum,
    'hash': fnv(buf.toString()),
  };
}

/// Truy vấn địa hình thô: isInside / segmentBuried / nearest / onSurface.
Map<String, Object?> captureTerrain(Level level, int seed) {
  final rnd = Lcg(seed);
  final area = Lattice.buildArea(level);
  final buf = StringBuffer();
  var inside = 0;
  var buried = 0;
  var near = 0;
  var onSurf = 0;
  for (var q = 0; q < 1500; q++) {
    final x = area.left - 0.6 + rnd.next() * (area.right - area.left + 1.2);
    final y = area.top - 0.6 + rnd.next() * (area.bottom - area.top + 1.2);
    final i = Terrain.isInside(level, x, y);
    if (i) inside++;
    final x2 = x + (rnd.next() - 0.5) * 4;
    final y2 = y + (rnd.next() - 0.5) * 4;
    final s = Terrain.segmentBuried(level, x, y, x2, y2);
    if (s) buried++;
    final n = Terrain.nearest(level, x, y, radius: 0.6);
    if (n != null) near++;
    final o = Terrain.onSurface(level, x, y);
    if (o) onSurf++;
    buf.write('${i ? 1 : 0}${s ? 1 : 0}${o ? 1 : 0}');
    if (n != null) {
      buf.write('${n.x.toStringAsFixed(6)},${n.y.toStringAsFixed(6)},${n.kind.index};');
    }
  }
  return {
    'inside': inside,
    'buried': buried,
    'nearest': near,
    'onSurface': onSurf,
    'hash': fnv(buf.toString()),
  };
}

/// Biến dạng thiết kế mẫu (xê dịch khớp tự do) để có thanh chui vào đất.
List<Beam> perturbed(Level level, List<Beam> beams, int seed) {
  final rnd = Lcg(seed);
  final full = Lattice.resolve(level, beams);
  final byId = {for (final a in full.anchors) a.id: a};
  final shifted = <String, Anchor>{};
  Anchor mv(Anchor a) {
    if (!Lattice.isFree(a)) return a;
    return shifted.putIfAbsent(a.id, () {
      final dx = (rnd.next() - 0.5) * 1.6;
      final dy = (rnd.next() - 0.5) * 1.6;
      return Lattice.joint(
        full,
        ((a.x + dx) * 100).round() / 100,
        ((a.y + dy) * 100).round() / 100,
      );
    });
  }

  return [
    for (final b in beams)
      if (byId[b.fromId] != null && byId[b.toId] != null)
        b.copyWith(
          fromId: mv(byId[b.fromId]!).id,
          toId: mv(byId[b.toId]!).id,
        ),
  ];
}

Map<String, Object?> captureEdit(Level level, List<Beam> beams) {
  final full = Lattice.resolve(level, beams);
  var n = 0;
  String newId() => 'b${n++}';
  final braces = EditOps.suggestBraces(
    full,
    beams,
    BridgeMaterial.wood,
    newId,
  );
  final mirrored = Rules.mirror(level, beams);
  final buriedPerturbed = <String>[];
  for (var s = 1; s <= 3; s++) {
    final p = perturbed(level, beams, s * 977);
    final set = Rules.buriedBeams(Lattice.resolve(level, p), p).toList()
      ..sort();
    buriedPerturbed.add(set.join(','));
  }
  return {
    'unbraced': EditOps.unbracedCount(level, beams),
    'braces': [
      for (final b in braces) '${b.quad.join('/')}>${b.beam.fromId}-${b.beam.toId}:${b.beam.cost}',
    ],
    'mirror': [
      for (final b in mirrored) '${b.fromId}-${b.toId}:${b.cost}:${b.material.index}',
    ],
    'buried': (Rules.buriedBeams(full, beams).toList()..sort()).join(','),
    'buriedPerturbed': buriedPerturbed,
    'points': Lattice.points(full).length,
    'pointsHash': fnv(
      Lattice.points(full).map((p) => '${p.x},${p.y}').join(';'),
    ),
  };
}

/// Toàn bộ số liệu của một màn.
Map<String, Object?> captureLevel(Level level) {
  final out = <String, Object?>{};
  final designs = sampleDesigns(level);
  for (final e in designs.entries) {
    for (final collapse in const [1.0, 0.45]) {
      out['sim.${e.key}.$collapse'] = captureSim(level, e.value, collapse);
    }
  }
  final ok = designs['successful']!;
  final dense = denseDesign(level);
  out['dense.n'] = dense.length;
  out['sim.dense'] = captureSim(level, dense);
  out['static.dense'] = {
    for (final e in captureStatic(level, dense).entries) e.key: e.value,
  };
  out['edit.dense'] = captureEdit(level, dense);
  out['static'] = {
    for (final e in captureStatic(level, ok).entries) e.key: e.value,
  };
  out['validate'] = captureValidate(level, ok, 1000 + level.id);
  out['validateEmpty'] = captureValidate(level, const [], 2000 + level.id);
  out['terrain'] = captureTerrain(
    Lattice.resolve(level, ok),
    3000 + level.id,
  );
  out['edit'] = captureEdit(level, ok);
  return out;
}

double maxAbsDiff(Object? a, Object? b, [String path = '']) {
  if (a is num && b is num) {
    final d = (a - b).abs();
    final scale = math.max(1.0, math.max(a.abs(), b.abs()));
    return d / scale;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return double.infinity;
    var m = 0.0;
    for (var i = 0; i < a.length; i++) {
      m = math.max(m, maxAbsDiff(a[i], b[i], '$path[$i]'));
    }
    return m;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return double.infinity;
    var m = 0.0;
    for (final k in a.keys) {
      if (!b.containsKey(k)) return double.infinity;
      m = math.max(m, maxAbsDiff(a[k], b[k], '$path.$k'));
    }
    return m;
  }
  return a == b ? 0.0 : double.infinity;
}

/// Liệt kê khác biệt (để in khi test đỏ).
void diffReport(Object? a, Object? b, String path, List<String> out) {
  if (out.length > 30) return;
  if (a is num && b is num) {
    final scale = math.max(1.0, math.max(a.abs(), b.abs()));
    if ((a - b).abs() / scale > 1e-9) out.add('$path: $a vs $b');
    return;
  }
  if (a is List && b is List) {
    if (a.length != b.length) {
      out.add('$path: len ${a.length} vs ${b.length}');
      return;
    }
    for (var i = 0; i < a.length; i++) {
      diffReport(a[i], b[i], '$path[$i]', out);
    }
    return;
  }
  if (a is Map && b is Map) {
    for (final k in {...a.keys, ...b.keys}) {
      if (!a.containsKey(k) || !b.containsKey(k)) {
        out.add('$path.$k: missing');
      } else {
        diffReport(a[k], b[k], '$path.$k', out);
      }
    }
    return;
  }
  if (a != b) out.add('$path: $a vs $b');
}
