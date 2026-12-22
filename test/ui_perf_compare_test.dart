// So sánh ảnh PNG giao diện trước/sau tối ưu (docs/performance-ui.md).
//
//   $env:UI_BEFORE='before'; $env:UI_AFTER='after'
//   flutter test test/ui_perf_compare_test.dart
//
// Đọc build/ui_perf/<UI_BEFORE>/*.png và build/ui_perf/<UI_AFTER>/*.png; in độ
// lệch điểm ảnh trung bình, tỉ lệ điểm ảnh lệch > 8/255 và ghi ảnh chênh lệch
// (khuếch đại x4) vào build/ui_perf/diff_<UI_AFTER>/. Bỏ qua nếu thiếu thư mục.
@Tags(['slow'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

Future<(ByteData, int, int)> _load(File f) async {
  final codec = await ui.instantiateImageCodec(f.readAsBytesSync());
  final frame = await codec.getNextFrame();
  final img = frame.image;
  final data = (await img.toByteData())!;
  final out = (data, img.width, img.height);
  img.dispose();
  return out;
}

void main() {
  final before = Directory('build/ui_perf/${Platform.environment['UI_BEFORE'] ?? 'before'}');
  final afterLabel = Platform.environment['UI_AFTER'] ?? 'after';
  final after = Directory('build/ui_perf/$afterLabel');
  final run = before.existsSync() && after.existsSync();

  test('so sánh ảnh trước/sau', () async {
    final result = <String, Object?>{};
    await ((() async {
      final diffDir = Directory('build/ui_perf/diff_$afterLabel')
        ..createSync(recursive: true);
      for (final f in before.listSync().whereType<File>()) {
        if (!f.path.endsWith('.png')) continue;
        final name = f.uri.pathSegments.last;
        final other = File('${after.path}/$name');
        if (!other.existsSync()) continue;
        final (a, w, h) = await _load(f);
        final (b, w2, h2) = await _load(other);
        if (w != w2 || h != h2) {
          result[name] = 'kích thước khác';
          continue;
        }
        var sum = 0.0;
        var big = 0;
        final diff = ByteData(w * h * 4);
        for (var i = 0; i < w * h; i++) {
          var m = 0;
          for (var c = 0; c < 3; c++) {
            final d = (a.getUint8(i * 4 + c) - b.getUint8(i * 4 + c)).abs();
            sum += d;
            if (d > m) m = d;
            diff.setUint8(i * 4 + c, (d * 4).clamp(0, 255));
          }
          diff.setUint8(i * 4 + 3, 255);
          if (m > 8) big++;
        }
        result[name] = {
          'meanAbsDiff': double.parse((sum / (w * h * 3)).toStringAsFixed(4)),
          'pctPixelsOver8': double.parse((100.0 * big / (w * h)).toStringAsFixed(3)),
        };
        final completer = ui.ImmutableBuffer.fromUint8List(diff.buffer.asUint8List());
        final buf = await completer;
        final desc = ui.ImageDescriptor.raw(buf, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
        final codec = await desc.instantiateCodec();
        final img = (await codec.getNextFrame()).image;
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${diffDir.path}/$name').writeAsBytesSync(png!.buffer.asUint8List());
        img.dispose();
      }
    })());
    File('build/ui_perf/compare_$afterLabel.json').writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(result),
    );
    // ignore: avoid_print
    print(const JsonEncoder.withIndent('  ').convert(result));
  }, skip: run ? false : 'thiếu thư mục ảnh');
}
