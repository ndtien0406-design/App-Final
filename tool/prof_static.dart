// ignore_for_file: avoid_print
import 'package:xuong_cau_flutter/core/api.dart';
import '../test/support/core_probe.dart';

List<double> run(void Function() f, int n) {
  for (var i = 0; i < 20; i++) { f(); }
  final t = <double>[];
  final sw = Stopwatch();
  for (var i = 0; i < n; i++) { sw.reset(); sw.start(); f(); sw.stop(); t.add(sw.elapsedMicroseconds / 1000); }
  t.sort();
  return t;
}

void main() {
  for (final id in [1, 6, 12]) {
    final level = Levels.all.firstWhere((l) => l.id == id);
    for (final (label, beams) in [('mau', level.presetEvidence!.successful), ('day', denseDesign(level))]) {
      final t = run(() => Rules.staticStress(level, beams), 300);
      print('L$id $label n=${beams.length}: min ${t.first.toStringAsFixed(3)} med ${t[t.length ~/ 2].toStringAsFixed(3)}');
    }
  }
}
