// Benchmark lõi trò chơi bằng Dart thuần (không cần Flutter):
//   dart run tool/bench_core.dart                       (JIT)
//   dart compile exe tool/bench_core.dart -o bench.exe  (AOT, sát bản release)
// Số đo được ghi ở docs/performance-core.md.
import '../test/support/core_bench.dart';

void main() {
  final rows = <String>[];
  runCoreBenchmarks((name, detail) => rows.add('${name.padRight(44)} $detail'));
  // ignore: avoid_print
  print(rows.join('\n'));
}
