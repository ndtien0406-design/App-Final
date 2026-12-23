// Rà soát cân bằng (docs/difficulty.md): các thiết kế rẻ nhất tìm được bằng
// `dart run tool/audit_search.dart --strict` (test/golden/audit_optima.json)
// phải dựng lại được, thắng, nguyên vẹn, và nằm đúng chỗ so với thang sao.
// Nếu đổi vật lý/ngân sách/mốc sao mà test này đỏ: chạy lại công cụ trên, cập
// nhật docs/difficulty.md rồi sinh lại file golden.
@Tags(['fast'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';

import 'support/audit_rig.dart';

List<Beam> _load(List<dynamic> rows) => [
  for (final r in rows)
    Beam(
      id: r['id'] as String,
      fromId: r['from'] as String,
      toId: r['to'] as String,
      length: (r['len'] as num).toDouble(),
      cost: (r['cost'] as num).toInt(),
      material: BridgeMaterial.fromSerializedName(r['mat'] as String),
    ),
];

void main() {
  final golden =
      jsonDecode(File('test/golden/audit_optima.json').readAsStringSync())
          as Map<String, dynamic>;

  test('mọi màn có thiết kế rẻ nhất đã biết, thắng và nguyên vẹn', () {
    expect(golden.keys.length, Levels.all.length);
    for (final level in Levels.all) {
      final beams = _load(golden['${level.id}'] as List);
      expect(Rules.evaluate(level, beams).passed, isTrue, reason: level.name);
      final sim = runBridge(level, beams);
      expect(sim.reachedEnd, isTrue, reason: level.name);
      expect(sim.brokenCount, 0, reason: level.name);
      // Chi phí ghi trong file khớp luật hiện hành (không lệch giá thanh).
      final full = Lattice.resolve(level, beams);
      final byId = {for (final a in full.anchors) a.id: a};
      for (var i = 0; i < beams.length; i++) {
        final b = beams[i];
        final chk = Geometry.validate(
          byId[b.fromId]!,
          byId[b.toId]!,
          [...beams.take(i), ...beams.skip(i + 1)],
          full,
          b.material,
        );
        expect(chk.allowed, isTrue, reason: '${level.name} ${b.id}');
        expect(chk.cost, b.cost, reason: '${level.name} ${b.id}');
      }
    }
  });

  test('3 sao khả thi ở mọi màn, và thang sao không quá lỏng/quá chặt', () {
    for (final level in Levels.all) {
      final beams = _load(golden['${level.id}'] as List);
      final cost = totalCost(beams);
      final sim = runBridge(level, beams);
      expect(sim.budgetStars(cost), 3, reason: level.name);
      // Tối ưu tìm được không rẻ quá nửa ngân sách (không có lối tắt) ...
      expect(cost / level.budget, greaterThan(0.55), reason: level.name);
      // ... và mốc 3 sao nằm cao hơn tối ưu tìm được tối đa 35% (không quá dễ).
      final slack = level.starCostLimit / cost - 1;
      expect(slack, inInclusiveRange(0.0, 0.35), reason: '${level.name} $slack');
      // Ngân sách chừa chỗ cho người chơi (không chặt hơn 1,04x tối ưu).
      expect(level.budget / cost, greaterThan(1.04), reason: level.name);
    }
  });

  test('mốc sao đúng ở các biên', () {
    for (final level in Levels.all) {
      final sim = runBridge(level, level.presetEvidence!.successful);
      final l = level.budgetStarLimits;
      expect(
        [l[2], l[2] + 1, l[1], l[1] + 1, l[0], l[0] + 1].map(sim.budgetStars),
        [3, 2, 2, 1, 1, 0],
        reason: level.name,
      );
    }
  });

  test('chưa màn nào dùng đoàn nhiều xe; thang khó tăng dần theo `difficulty`', () {
    for (final level in Levels.all) {
      expect(level.convoy.length, lessThanOrEqualTo(1), reason: level.name);
    }
    expect(Levels.all.first.difficulty, 1);
    expect(Levels.all.map((l) => l.difficulty).reduce((a, b) => a > b ? a : b), 5);
  });
}
