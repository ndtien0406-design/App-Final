// Bộ nhớ đệm ảnh cho các lớp trang trí tĩnh (gỗ, giấy, da, đinh, nếp gấp).
//
// Các painter Viễn Tây dựng hàng chục đường cong, bóng nhiều lớp, nét dày 22dp
// quanh mép giấy... Vẽ lại vector đó mỗi khi lớp chứa chúng cần vẽ lại (cảnh 3D
// đổi khung 8-60 lần/giây, hoạt ảnh trong cùng lớp) tốn cả CPU lẫn GPU. Ở đây
// mỗi trang trí được vẽ MỘT lần vào `ui.Image` (theo kích thước + tỉ lệ điểm
// ảnh của màn hình) rồi các lần sau chỉ là một lệnh `drawImage`.
//
// Hình ảnh giữ nguyên: ảnh được dựng đúng ở độ phân giải thiết bị nên khi
// hiển thị ở vị trí nguyên điểm ảnh thì trùng khớp với vẽ vector.
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../scene/quality.dart';

/// Mức chi tiết trang trí. Chỉ [DecorDetail.simple] (chất lượng Thấp) bỏ vân
/// gỗ, nếp gấp, vết cháy và bóng nhiều lớp; Vừa/Cao giữ nguyên hình ảnh.
class DecorDetail {
  const DecorDetail._();

  /// True khi người chơi chọn (hoặc máy tự chọn) chất lượng Thấp.
  static bool get simple => SceneQualitySettings.current.value == SceneQuality.low;

  /// Đặt trong test để buộc một mức.
  @visibleForTesting
  static bool? debugOverride;

  static bool get isSimple => debugOverride ?? simple;
}

class DecorCache {
  DecorCache._();

  /// Tắt hẳn (vẽ vector trực tiếp). Tự tắt nếu nền tảng không có `toImageSync`.
  static bool enabled = true;

  /// Tổng bộ nhớ ảnh tối đa (byte, RGBA8).
  static int budgetBytes = 40 * 1024 * 1024;

  /// Quá ngưỡng này (điểm ảnh) thì vẽ trực tiếp, không cache (nền toàn màn).
  static int maxPixels = 1600000;

  /// Ghi đè tỉ lệ điểm ảnh (test).
  @visibleForTesting
  static double? debugDpr;

  static final LinkedHashMap<Object, ui.Image> _images =
      LinkedHashMap<Object, ui.Image>();
  static int _bytes = 0;

  /// Thống kê cho test / tài liệu đo.
  static int hits = 0;
  static int misses = 0;
  static int get cachedImages => _images.length;
  static int get cachedBytes => _bytes;

  static final Paint _imagePaint = Paint()..filterQuality = FilterQuality.low;

  static double get _dpr {
    final forced = debugDpr;
    if (forced != null) return forced;
    final dispatcher = ui.PlatformDispatcher.instance;
    final view = dispatcher.implicitView ??
        (dispatcher.views.isEmpty ? null : dispatcher.views.first);
    return view?.devicePixelRatio ?? 1.0;
  }

  /// Vẽ [draw] vào [canvas], dùng ảnh cache theo ([key], [size], dpr).
  ///
  /// [bleed] là phần vẽ tràn ra ngoài [size] (bóng đổ...) tính bằng dp; ảnh
  /// được mở rộng ra mỗi phía một lượng đó.
  static void paint(
    Canvas canvas,
    Size size,
    Object key,
    void Function(Canvas canvas) draw, {
    double bleed = 0,
    int? maxPixels,
  }) {
    if (!enabled) {
      draw(canvas);
      return;
    }
    final dpr = _dpr;
    final w = ((size.width + bleed * 2) * dpr).ceil();
    final h = ((size.height + bleed * 2) * dpr).ceil();
    if (w <= 0 || h <= 0 || w * h > (maxPixels ?? DecorCache.maxPixels)) {
      draw(canvas);
      return;
    }
    final fullKey = (key, size.width, size.height, dpr, bleed);
    var image = _images.remove(fullKey);
    if (image != null) {
      _images[fullKey] = image; // đưa lên cuối (LRU)
      hits++;
    } else {
      misses++;
      try {
        final recorder = ui.PictureRecorder();
        final c = Canvas(recorder);
        c.scale(dpr);
        c.translate(bleed, bleed);
        draw(c);
        final picture = recorder.endRecording();
        image = picture.toImageSync(w, h);
        picture.dispose();
      } catch (e) {
        // Nền tảng không hỗ trợ: quay về vẽ vector, không thử lại.
        enabled = false;
        draw(canvas);
        return;
      }
      _images[fullKey] = image;
      _bytes += w * h * 4;
      _evict();
    }
    canvas.save();
    canvas.translate(-bleed, -bleed);
    canvas.scale(1.0 / dpr);
    canvas.drawImage(image, Offset.zero, _imagePaint);
    canvas.restore();
  }

  static void _evict() {
    while (_bytes > budgetBytes && _images.length > 1) {
      final oldest = _images.keys.first;
      final image = _images.remove(oldest)!;
      _bytes -= image.width * image.height * 4;
      image.dispose();
    }
  }

  /// Xoá toàn bộ (đổi chất lượng, test).
  static void clear() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _bytes = 0;
    hits = 0;
    misses = 0;
  }
}

/// Đường đứt (mối khâu) quanh RRect: tính một lần, gộp mọi đoạn vào một Path
/// thay vì `extractPath` + `drawPath` từng đoạn mỗi lần vẽ.
class DashPathCache {
  DashPathCache._();

  static final LinkedHashMap<Object, Path> _paths =
      LinkedHashMap<Object, Path>();
  static const int _max = 96;

  static Path rrect(RRect rrect, double dashOn, double dashOff) {
    final key = (rrect, dashOn, dashOff);
    final cached = _paths.remove(key);
    if (cached != null) {
      _paths[key] = cached;
      return cached;
    }
    final out = Path();
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var pos = 0.0;
      while (pos < metric.length) {
        final end = pos + dashOn < metric.length ? pos + dashOn : metric.length;
        out.addPath(metric.extractPath(pos, end), Offset.zero);
        pos += dashOn + dashOff;
      }
    }
    _paths[key] = out;
    if (_paths.length > _max) _paths.remove(_paths.keys.first);
    return out;
  }
}
