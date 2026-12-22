// Ghi test/golden/core_baseline.json từ lõi hiện tại. CHỈ chạy tay trên bản
// chưa tối ưu:  GEN_CORE_GOLDEN=1 flutter test test/tool/gen_core_golden_test.dart
@Tags(['slow'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';

import '../support/core_probe.dart';

void main() {
  test('ghi golden lõi', () {
    if (Platform.environment['GEN_CORE_GOLDEN'] != '1') {
      return; // bỏ qua khi chạy bộ test thường
    }
    final out = <String, Object?>{};
    final sw = Stopwatch()..start();
    for (final level in Levels.all) {
      out['level${level.id}'] = captureLevel(level);
    }
    File('test/golden/core_baseline.json').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert(out),
    );
    // ignore: avoid_print
    print('golden ghi xong sau ${sw.elapsedMilliseconds} ms');
  }, timeout: const Timeout(Duration(minutes: 10)));
}
