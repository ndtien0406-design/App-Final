// Tương đương số học: kết quả của lõi đã tối ưu phải bằng bản gốc (golden ghi
// từ bản chưa tối ưu, test/golden/core_baseline.json) trong sai số 1e-9 trên
// mọi lời giải mẫu: mô phỏng đầy đủ, ứng suất tĩnh, kiểm tra hợp lệ, địa hình,
// chống chéo, đối xứng, thanh bị chôn.
@Tags(['fast'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';

import 'support/core_probe.dart';
import 'support/reference_editing.dart';

/// Vòng lặp gốc của StaticStress.estimate, giữ lại làm chuẩn: ghi nhận cả việc
/// thử nhân mảng Float64List (nhanh gấp 2 trên JIT nhưng chậm hơn ~13% trên AOT
/// nên đã bỏ) để mọi cách viết lại sau này phải giữ đúng từng bit.
Map<String, double> _referenceStatic(Level level, List<Beam> beams) {
  final result = <String, double>{for (final b in beams) b.id: 0.0};
  final s = Structure(level, beams, 1.0);
  if (s.members.isEmpty) return result;
  final deckSet = <StructureNode>{};
  for (final m in s.members) {
    if (m.isRoad) {
      if (!m.a.isFixed) deckSet.add(m.a);
      if (!m.b.isFixed) deckSet.add(m.b);
    }
  }
  final deck = deckSet.toList();
  final heaviest = vehicleMass(level.testVehicle);
  final load = deck.isEmpty
      ? 0.0
      : heaviest * kGravity / math.max(1.0, deck.length * 0.6);
  const h = 1.0 / 480;
  for (var i = 0; i < 720; i++) {
    s.accumulate(kGravity);
    for (final n in deck) {
      n.fy += load;
    }
    s.integrate(h, 12.0, double.maxFinite, level.gridHeight + 4.0);
  }
  s.accumulate(kGravity);
  s.stress();
  for (final m in s.members) {
    result[m.src.id] = m.stressRatio.clamp(0.0, 1.2);
  }
  return result;
}

/// Bản gốc (quét lại địa hình ở mỗi mẫu) của Terrain.isInside / segmentBuried.
bool _naiveInside(Level level, double x, double y, {double tol = 0.07}) {
  final d = Lattice.deck(level);
  if (d == null) return false;
  final (s, e) = d;
  if (x < s.x - tol) {
    final top = Geometry.sampleApproach(x, s.x, s.y, level.dirtApproach).$1;
    return y > top + tol;
  }
  if (x > e.x + tol) return y > e.y + tol;
  return false;
}

bool _naiveBuried(Level level, double ax, double ay, double bx, double by) {
  final len = hypot2d(bx - ax, by - ay);
  final steps = math.max(2, (len / 0.04).ceil());
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    if (_naiveInside(level, ax + (bx - ax) * t, ay + (by - ay) * t)) {
      return true;
    }
  }
  return false;
}

void main() {
  // Golden ghi khi neo tự do trên địa hình và bắt dính tự do còn bật: giữ hai
  // cờ đó bật trong test này để vẫn kiểm chứng tương đương số học của các
  // đường mã ấy (mặc định của game là TẮT, xem Terrain.freeAnchoring).
  setUpAll(() {
    Terrain.freeAnchoring = true;
    EditOps.gridOnly = false;
  });
  tearDownAll(() {
    Terrain.freeAnchoring = false;
    EditOps.gridOnly = true;
  });
  final golden =
      jsonDecode(File('test/golden/core_baseline.json').readAsStringSync())
          as Map<String, dynamic>;

  for (final level in Levels.all) {
    test('màn ${level.id}: lõi tối ưu khớp bản gốc (sai số ≤ 1e-9)', () {
      final now = jsonDecode(jsonEncode(captureLevel(level)));
      final want = golden['level${level.id}'];
      final diffs = <String>[];
      diffReport(want, now, 'level${level.id}', diffs);
      expect(diffs, isEmpty, reason: diffs.join('\n'));
    });
  }

  test('ứng suất tĩnh: StaticStress.estimate giống HỆT TỪNG BIT vòng lặp gốc', () {
    for (final level in Levels.all) {
      for (final beams in [
        level.presetEvidence!.successful,
        denseDesign(level),
        ...[level.presetEvidence!.structuralCollapse ?? const <Beam>[]],
      ]) {
        final full = Lattice.resolve(level, beams);
        final want = _referenceStatic(full, beams);
        final got = StaticStress.estimate(full, beams);
        expect(got.length, want.length);
        for (final e in want.entries) {
          expect(got[e.key], e.value, reason: 'màn ${level.id} ${e.key}');
        }
      }
    }
  });

  test('đọc id khớp/neo: bản không RegExp giống bản RegExp gốc', () {
    final jRe = RegExp(r'^j_(-?\d+)_(-?\d+)$');
    final tRe = RegExp(r'^t_(-?\d+)_(-?\d+)$');
    GridPoint? ref(RegExp re, String id) {
      final m = re.firstMatch(id);
      if (m == null) return null;
      return GridPoint(
        int.parse(m.group(1)!) / 100.0,
        int.parse(m.group(2)!) / 100.0,
      );
    }

    final samples = <String>[
      'j_0_0', 'j_95_170', 'j_-50_-120', 't_-20_300', 't_100_100', 'j_1_',
      'j__1', 'j_-_1', 'j_1_-', 'j_1_2_3', 'j_a_1', 'J_1_1', 'x_1_1', '',
      'j', 'j_', 'j_12', 'j_12_34\n', ' j_1_1', 'j_1_1 ', 'a_0_2', 'tower',
      'j_007_-008', 'j_--1_2', 'j_1_--2', 'quarry-123-4', 'j_٣_٤',
      'j_99999999999_1', 't_5_6', 'j_-0_-0',
    ];
    final rnd = Lcg(2024);
    const alphabet = 'jt_-0123456789a';
    for (var i = 0; i < 4000; i++) {
      final len = 1 + rnd.nextInt(12);
      samples.add(
        String.fromCharCodes([
          for (var k = 0; k < len; k++)
            alphabet.codeUnitAt(rnd.nextInt(alphabet.length)),
        ]),
      );
    }
    for (final id in samples) {
      expect(Lattice.parse(id), ref(jRe, id), reason: 'Lattice.parse "$id"');
      expect(Terrain.parse(id), ref(tRe, id), reason: 'Terrain.parse "$id"');
    }
  });

  test('địa hình: isInside / segmentBuried giống bản quét thô', () {
    var buried = 0;
    var clear = 0;
    for (final level in Levels.all) {
      final area = Lattice.buildArea(level);
      final d = Lattice.deck(level)!;
      final rnd = Lcg(900 + level.id);
      for (var q = 0; q < 6000; q++) {
        // Đầu mút tập trung quanh hai mép bờ để thử các đoạn sát biên.
        final edge = q.isEven ? d.$1.x : d.$2.x;
        final x = q % 3 == 0
            ? edge + (rnd.next() - 0.5) * 1.2
            : area.left - 0.5 + rnd.next() * (area.right - area.left + 1);
        final y = area.top - 0.5 + rnd.next() * (area.bottom - area.top + 1);
        final x2 = x + (rnd.next() - 0.5) * 3.2;
        final y2 = y + (rnd.next() - 0.5) * 3.2;
        expect(
          Terrain.isInside(level, x, y),
          _naiveInside(level, x, y),
          reason: 'isInside màn ${level.id} $x,$y',
        );
        final got = Terrain.segmentBuried(level, x, y, x2, y2);
        expect(
          got,
          _naiveBuried(level, x, y, x2, y2),
          reason: 'segmentBuried màn ${level.id} $x,$y→$x2,$y2',
        );
        got ? buried++ : clear++;
      }
    }
    expect(buried, greaterThan(1000));
    expect(clear, greaterThan(1000));
  });

  test('chống chéo / đếm ô lỏng: giống bản gốc trên thiết kế ngẫu nhiên', () {
    var checked = 0;
    for (final level in Levels.all) {
      final dense = denseDesign(level, target: 120);
      final rnd = Lcg(40 + level.id);
      for (var trial = 0; trial < 14; trial++) {
        // Lấy tập con ngẫu nhiên (giữ thứ tự) của cầu dày.
        final keep = 0.35 + rnd.next() * 0.65;
        final beams = [
          for (final b in dense)
            if (rnd.next() < keep) b,
        ];
        final mat = trial.isEven ? BridgeMaterial.wood : BridgeMaterial.steel;
        var n1 = 0;
        var n2 = 0;
        final want = ReferenceEditing.suggestBraces(
          level,
          beams,
          mat,
          () => 'x${n1++}',
        );
        final got = EditOps.suggestBraces(level, beams, mat, () => 'x${n2++}');
        expect(got.length, want.length, reason: 'màn ${level.id} #$trial');
        for (var i = 0; i < want.length; i++) {
          expect(got[i].quad, want[i].quad);
          expect(got[i].beam.id, want[i].beam.id);
          expect(got[i].beam.fromId, want[i].beam.fromId);
          expect(got[i].beam.toId, want[i].beam.toId);
          expect(got[i].beam.cost, want[i].beam.cost);
        }
        expect(
          EditOps.unbracedCount(level, beams),
          ReferenceEditing.unbracedCount(level, beams),
          reason: 'màn ${level.id} #$trial',
        );
        checked += want.length + 1;
      }
    }
    expect(checked, greaterThan(100));
  });

  test('lời giải mẫu cả 10 màn vẫn thắng và đúng mốc sao', () {
    for (final level in Levels.all) {
      final beams = level.presetEvidence!.successful;
      final sim = Simulation(level, beams, 1.0);
      var i = 0;
      while (!sim.reachedEnd && !sim.failed && i++ < 200) {
        sim.step(0.25);
      }
      expect(sim.reachedEnd, isTrue, reason: 'màn ${level.id} phải thắng');
      expect(sim.failed, isFalse);
      final want = golden['level${level.id}']['sim.successful.1.0'];
      final cost = beams.fold<int>(0, (s, b) => s + b.cost);
      expect(sim.brokenCount, want['broken']);
      expect(sim.stars(cost) >= 1, isTrue);
      expect(sim.maxStressEver, closeTo(want['maxStress'] as double, 1e-9));
    }
  });
}
