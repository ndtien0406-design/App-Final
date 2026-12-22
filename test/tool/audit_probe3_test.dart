import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import '../support/audit_rig.dart';

String sig(Simulation s) =>
    '${s.reachedEnd}/${s.failed}/${s.brokenCount}/${s.elapsed.toStringAsFixed(6)}/${s.maxStressEver.toStringAsFixed(9)}/${s.collectedStarIds.length}/${s.events.length}';

void main() {
  test('determinism & timing', () {
    for (final l in Levels.all) {
      final beams = l.presetEvidence!.successful;
      final sw = Stopwatch()..start();
      final base = runBridge(l, beams);
      final t = sw.elapsedMilliseconds;
      final res = <String>[];
      for (final dt in [1 / 60, 1 / 30, 0.1, 0.0161, 0.25, 0.007]) {
        final r = runBridge(l, beams, dt: dt, maxSteps: 4000);
        res.add(sig(r) == sig(base) ? 'same' : 'DIFF ${sig(r)}');
      }
      print('L${l.id} ${sig(base)} ${t}ms  $res');
      for (final name in ['collapse', 'disconnected']) {
        final d = name == 'collapse' ? l.presetEvidence!.structuralCollapse : l.presetEvidence!.disconnected;
        if (d == null) continue;
        final r = runBridge(l, d);
        print('   $name: ${sig(r)} passed=${Rules.evaluate(l, d).passed}');
      }
    }
  });
}
