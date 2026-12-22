import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import '../support/audit_rig.dart';
import '../support/core_probe.dart' show Lcg;

void main() {
  test('perturbation: lose without breaking', () {
    for (final l in Levels.all) {
      final base = l.presetEvidence!.successful;
      final rnd = Lcg(99 + l.id);
      var n = 0, win = 0, brokenFail = 0, unbrokenFail = 0;
      final samples = <String>[];
      for (var k = 0; k < 120; k++) {
        final full = Lattice.resolve(l, base);
        final free = [for (final a in full.anchors) if (Lattice.isFree(a)) a];
        final targets = <String, (double, double)>{};
        for (final a in free) {
          if (rnd.nextInt(3) == 0) {
            targets[a.id] = (((a.x + (rnd.next() - 0.5) * 0.5) * 20).round() / 20, ((a.y + (rnd.next() - 0.5) * 0.5) * 20).round() / 20);
          }
        }
        if (targets.isEmpty) continue;
        final out = EditOps.moveJoints(full, base, targets);
        if (!out.ok) continue;
        final r = Rules.evaluate(l, out.beams);
        if (!r.passed) continue;
        n++;
        final s = runBridge(l, out.beams);
        if (s.reachedEnd) { win++; }
        else if (s.brokenCount > 0) { brokenFail++; }
        else { unbrokenFail++; samples.add('peak=${s.maxStressEver.toStringAsFixed(2)} t=${s.elapsed.toStringAsFixed(1)} reason=${s.failureReason}'); }
      }
      print('L${l.id} n=$n win=$win brokenFail=$brokenFail UNBROKEN_FAIL=$unbrokenFail ${samples.take(2)}');
    }
  });

  test('jump probe L1 without connection', () {
    final l = Levels.all[0];
    // ramp rising road from start: (0,2)->(1,1.5)->(2,1) only
    final beams = l.chain(BridgeMaterial.road, '0,2 1,1.5 2,1');
    final withSupport = [...beams, ...l.chain(BridgeMaterial.wood, '0,3 1,1.5; 0,3 2,1')];
    for (final b in [beams, withSupport]) {
      final s = runBridge(l, b);
      print('jump: passed=${Rules.evaluate(l, b).passed} reached=${s.reachedEnd} failed=${s.failed} t=${s.elapsed} broken=${s.brokenCount}');
    }
  });
}
