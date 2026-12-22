// Bộ nhớ đệm ảnh trang trí (lib/ui/theme/decor_cache.dart): ảnh cache phải
// trùng với vẽ vector ở độ phân giải thiết bị, và chế độ chất lượng Thấp phải
// vẽ nền phẳng (ít lệnh hơn) mà vẫn ra hình.
@Tags(['fast'])
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/ui/theme/decor_cache.dart';
import 'package:xuong_cau_flutter/ui/theme/western_theme.dart';

Future<Uint8List> _render(CustomPainter p, Size size, double dpr) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.scale(dpr);
  // chừa lề cho bóng đổ
  canvas.translate(16, 16);
  p.paint(canvas, size);
  final picture = recorder.endRecording();
  final w = ((size.width + 32) * dpr).ceil();
  final h = ((size.height + 32) * dpr).ceil();
  final image = await picture.toImage(w, h);
  final data = (await image.toByteData())!;
  image.dispose();
  picture.dispose();
  return data.buffer.asUint8List();
}

double _meanDiff(Uint8List a, Uint8List b) {
  var sum = 0.0;
  for (var i = 0; i < a.length; i++) {
    sum += (a[i] - b[i]).abs();
  }
  return sum / a.length;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    DecorCache.enabled = true;
    DecorCache.debugDpr = null;
    DecorDetail.debugOverride = null;
    DecorCache.clear();
  });

  final cases = <String, (CustomPainter, Size)>{
    'plank': (const PlankPainter(seed: 3), const Size(220, 64)),
    'parchment': (const ParchmentPainter(seed: 5), const Size(300, 180)),
    'skin': (
      const SkinPainter(kind: SkinKind.brass, glow: 0, corner: 12),
      const Size(140, 52),
    ),
  };

  for (final e in cases.entries) {
    test('ảnh cache ≈ vẽ vector: ${e.key}', () async {
      DecorCache.debugDpr = 3.0;
      DecorCache.enabled = false;
      final vector = await _render(e.value.$1, e.value.$2, 3.0);
      DecorCache.enabled = true;
      DecorCache.clear();
      final cached = await _render(e.value.$1, e.value.$2, 3.0);
      final again = await _render(e.value.$1, e.value.$2, 3.0);
      expect(DecorCache.misses, 1, reason: 'lần đầu dựng ảnh');
      expect(DecorCache.hits, 1, reason: 'lần sau dùng lại');
      expect(_meanDiff(vector, cached), lessThan(0.6));
      expect(_meanDiff(cached, again), 0.0);
    });
  }

  test('chất lượng Thấp: vẫn vẽ được và khác bản đầy đủ', () async {
    DecorCache.debugDpr = 2.0;
    DecorCache.enabled = false;
    DecorDetail.debugOverride = false;
    final full = await _render(
      const ParchmentPainter(seed: 5),
      const Size(300, 180),
      2.0,
    );
    DecorDetail.debugOverride = true;
    final low = await _render(
      const ParchmentPainter(seed: 5),
      const Size(300, 180),
      2.0,
    );
    expect(_meanDiff(full, low), greaterThan(0.1));
    expect(_meanDiff(full, low), lessThan(8.0), reason: 'vẫn đúng phong cách');
  });

  test('bộ nhớ ảnh bị chặn bởi ngân sách', () async {
    DecorCache.debugDpr = 2.0;
    final old = DecorCache.budgetBytes;
    DecorCache.budgetBytes = 600 * 1024;
    addTearDown(() => DecorCache.budgetBytes = old);
    for (var i = 0; i < 12; i++) {
      await _render(PlankPainter(seed: i), const Size(200, 60), 2.0);
    }
    expect(DecorCache.cachedBytes, lessThanOrEqualTo(600 * 1024 + 200 * 60 * 16));
    expect(DecorCache.cachedImages, lessThan(12));
  });
}
