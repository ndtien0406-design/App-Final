import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import '../support/audit_rig.dart';

void main() {
  test('probe fuzz', () {
    final sw = Stopwatch()..start();
    final kinds = <String, int>{};
    final samples = <String, String>{};
    for (final level in Levels.all) {
      for (var seed = 1; seed <= 6; seed++) {
        final s = AuditSession(level, 1000 * level.id + seed);
        for (var i = 0; i < 1200; i++) {
          final op = s.step();
          if (op == null) continue;
          if (op.startsWith('undo!')) {
            kinds['L${level.id} $op'] = (kinds['L${level.id} $op'] ?? 0) + 1;
            continue;
          }
          final v = auditInvariants(level, s.beams, deep: i % 7 == 0);
          for (final m in v) {
            final k = 'L${level.id} $op: ${m.replaceAll(RegExp(r'[\d.]+'), '#').split(':').first}';
            kinds[k] = (kinds[k] ?? 0) + 1;
            samples.putIfAbsent(k, () => 'seed=$seed i=$i $m');
          }
        }
        for (final an in s.anomalies.take(3)) print('ANOM L${level.id} $an');
        print('L${level.id} seed$seed beams=${s.beams.length} ops=${s.opCounts} rej=${s.rejectCodes} t=${sw.elapsedMilliseconds}');
      }
    }
    for (final e in kinds.entries) print('${e.value}x ${e.key} :: ${samples[e.key]}');
  }, timeout: const Timeout(Duration(minutes: 10)));
}
