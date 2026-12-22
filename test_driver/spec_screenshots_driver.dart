// Driver cho integration_test/spec_walkthrough_test.dart: nhận ảnh chụp từ máy
// thật (binding.takeScreenshot) và ghi thành PNG đánh số vào
// tool/screenshots/spec/, kèm manifest-<lượt>.md mô tả từng ảnh.
//
// Chạy bằng tool/run_spec_walkthrough.ps1 (xem tool/README.md).
import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  // Giữ lại những ảnh đã chụp được kể cả khi test dừng giữa chừng.
  writeResponseOnFailure: true,
  responseDataCallback: (data) async {
    if (data == null) return;
    final out = Directory('tool/screenshots/spec')
      ..createSync(recursive: true);

    final shots = (data['screenshots'] as List<dynamic>? ?? const []);
    for (final raw in shots) {
      final shot = raw as Map<String, dynamic>;
      final name = shot['screenshotName'] as String;
      final bytes = (shot['bytes'] as List<dynamic>).cast<int>();
      File('${out.path}/$name.png').writeAsBytesSync(bytes);
    }

    final manifest = data['spec_manifest'] as List<dynamic>? ?? const [];
    // Mỗi lượt (build / restore) có manifest riêng, suy từ tiền tố tên ảnh.
    final phase = manifest.isEmpty
        ? 'build'
        : ((manifest.first as Map)['file'] as String).split('-').first;
    final md = StringBuffer()
      ..writeln('# Ảnh chụp từ máy thật (spec walkthrough)')
      ..writeln()
      ..writeln('Sinh tự động bởi `tool/run_spec_walkthrough.ps1`. ')
      ..writeln('Dùng hồ sơ thử riêng, không đụng tiến trình thật.')
      ..writeln()
      ..writeln('| # | Tệp | Yêu cầu | Mô tả |')
      ..writeln('|---|-----|---------|-------|');
    for (final raw in manifest) {
      final m = raw as Map<String, dynamic>;
      md.writeln(
        '| ${m['n']} | `${m['file']}.png` | ${m['req']} | ${m['desc']} |',
      );
    }
    File('${out.path}/manifest-$phase.md').writeAsStringSync(md.toString());
    File(
      '${out.path}/manifest-$phase.json',
    ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifest));
    // ignore: avoid_print
    print('SPEC_SHOTS ${shots.length} ảnh -> ${out.path}');
  },
);
