// Địa hình đất đá tại mặt phẳng cầu: nơi được phép neo, khối đặc không được
// xuyên qua. Hai bờ là hai khối đặc: bờ trái (x <= xuất phát, dưới mặt dốc
// dẫn vào cầu) và bờ phải (x >= đích, dưới mặt đường). Mặt trên và vách đứng
// của hai khối này là "bề mặt" để neo.
import 'dart:math' as math;
import 'lattice.dart';
import 'models.dart';

enum SurfaceKind {
  /// Mặt trên của bờ (nền đường, mép dốc).
  top,

  /// Vách đứng dưới mép bờ (mặt vách vực).
  wall,
}

class SurfacePoint {
  const SurfacePoint(this.x, this.y, this.kind, this.distance);
  final double x;
  final double y;
  final SurfaceKind kind;

  /// Khoảng cách từ con trỏ tới điểm bề mặt này (theo ô).
  final double distance;
}

class Terrain {
  const Terrain._();

  /// Cờ bật lại neo tự do trên địa hình (id `t_x_y`, phụ phí bắt vít, giới hạn
  /// số neo, dải sáng mép đất). MẶC ĐỊNH TẮT: thanh chỉ đặt được trên giao
  /// điểm lưới và neo cố định của màn. Kiểm tra không xuyên đất vẫn luôn bật.
  static bool freeAnchoring = false;

  /// Sai số khi xét một điểm "nằm trên bề mặt".
  static const double surfaceTol = 0.04;

  /// Chui sâu quá mức này dưới bề mặt mới tính là "đâm vào đất".
  static const double buryTol = 0.07;

  /// Số điểm neo đất tối đa mỗi màn.
  static const int maxAnchors = 6;

  /// Phí bắt vít vào đất mỗi đầu thanh, tính theo đơn giá của màn (30 khi 100).
  static int boltFee(Level level) =>
      math.max(1, (level.unitRate * 0.3).round());

  /// Lời cảnh báo (giọng miền Tây) khi thanh/khớp chui vào đất.
  static const String buriedReason = 'Thanh này đâm vào đất, cậu thợ!';
  static const String jointBuriedReason = 'Khớp nằm trong đất rồi, cậu thợ!';
  static const String runBlockReason =
      'Có thanh xuyên vào đất, gỡ ra đã cậu thợ';

  static const String idPrefix = 't_';

  static String id(double x, double y) =>
      't_${roundTiesUp(x * 100)}_${roundTiesUp(y * 100)}';

  static GridPoint? parse(String id) => parseGridId(id, 0x74); // 't'

  /// Neo đất là neo cố định mang id `t_x_y`.
  static bool isAnchor(Anchor a) =>
      freeAnchoring && a.isGround && parse(a.id) != null;

  static bool isAnchorId(String id) => freeAnchoring && parse(id) != null;

  static Anchor anchorAt(double x, double y) =>
      Anchor(id: id(x, y), x: x, y: y, isGround: true);

  /// Độ cao mặt đất tại [x] trên hai bờ (null nếu x nằm giữa hai bờ).
  static double? surfaceY(Level level, double x) {
    final g = Lattice.geo(level);
    if (g.deck == null) return null;
    if (x <= g.sx + 1e-9) return g.topY(x);
    if (x >= g.ex - 1e-9) return g.ey;
    return null;
  }

  /// Chân vách: không neo xuống tận đáy sông/vực.
  static double wallBottom(Level level) => Lattice.geo(level).wallBottom;

  /// Điểm (x,y) nằm TRONG khối đặc của hai bờ (sâu hơn [tol] dưới bề mặt).
  static bool isInside(
    Level level,
    double x,
    double y, {
    double tol = buryTol,
  }) {
    final g = Lattice.geo(level);
    if (g.deck == null) return false;
    if (x < g.sx - tol) return y > g.topY(x) + tol;
    if (x > g.ex + tol) return y > g.ey + tol;
    return false;
  }

  /// Đoạn (a)-(b) có đi xuyên qua khối đặc của bờ không.
  ///
  /// Kết quả đúng bằng cách lấy mẫu mỗi 0,04 ô như trước; chỉ thêm hai phép
  /// loại nhanh (đoạn nằm hẳn giữa hai bờ, hoặc nằm hẳn phía trên mặt đất) và
  /// vòng lặp không còn quét lại số liệu địa hình ở mỗi mẫu.
  static bool segmentBuried(
    Level level,
    double ax,
    double ay,
    double bx,
    double by,
  ) {
    final g = Lattice.geo(level);
    if (g.deck == null) return false; // isInside luôn false
    const tol = buryTol;
    final leftEdge = g.sx - tol;
    final rightEdge = g.ex + tol;
    // Biên 1e-7 lớn hơn nhiều sai số làm tròn của phép nội suy mẫu.
    if (math.min(ax, bx) >= leftEdge + 1e-7 &&
        math.max(ax, bx) <= rightEdge - 1e-7) {
      return false;
    }
    if (math.max(ay, by) <= math.min(g.leftTopMin, g.ey) + tol - 1e-7) {
      return false;
    }
    final len = hypot2d(bx - ax, by - ay);
    final steps = math.max(2, (len / 0.04).ceil());
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = ax + (bx - ax) * t;
      final y = ay + (by - ay) * t;
      if (x < leftEdge) {
        if (y > g.topY(x) + tol) return true;
      } else if (x > rightEdge) {
        if (y > g.ey + tol) return true;
      }
    }
    return false;
  }

  /// Điểm neo đất [a] có thật sự nằm trên bề mặt trong vùng xây không.
  static bool onSurface(Level level, double x, double y) {
    final g = Lattice.geo(level);
    if (g.deck == null) return false;
    final area = g.area;
    if (x < area.left - 1e-6 ||
        x > area.right + 1e-6 ||
        y < area.top - 1e-6 ||
        y > area.bottom + 1e-6) {
      return false;
    }
    final wb = g.wallBottom;
    // Mặt trên.
    final top = surfaceY(level, x);
    if (top != null && (x <= g.sx + surfaceTol || x >= g.ex - surfaceTol)) {
      if ((y - top).abs() <= surfaceTol) return true;
    }
    // Vách đứng hai bờ.
    if ((x - g.sx).abs() <= surfaceTol &&
        y >= g.sy - surfaceTol &&
        y <= wb + surfaceTol) {
      return true;
    }
    if ((x - g.ex).abs() <= surfaceTol &&
        y >= g.ey - surfaceTol &&
        y <= wb + surfaceTol) {
      return true;
    }
    return false;
  }

  static double _snap05(double v) => (v * 20).round() / 20.0;
  static double _round2(double v) => roundTiesUp(v * 100) / 100.0;

  /// Điểm bề mặt gần (x,y) nhất trong bán kính [radius], đã làm tròn để đặt
  /// neo (0,05 ô dọc bề mặt). Null nếu không có.
  static SurfacePoint? nearest(
    Level level,
    double x,
    double y, {
    double radius = 0.45,
  }) {
    if (!freeAnchoring) return null;
    final g = Lattice.geo(level);
    if (g.deck == null) return null;
    final s = (x: g.sx, y: g.sy);
    final e = (x: g.ex, y: g.ey);
    final area = g.area;
    final wb = g.wallBottom;
    SurfacePoint? best;

    void offer(double px, double py, SurfaceKind kind) {
      if (px < area.left - 1e-6 ||
          px > area.right + 1e-6 ||
          py < area.top - 1e-6 ||
          py > area.bottom + 1e-6) {
        return;
      }
      final dd = hypot2d(px - x, py - y);
      if (dd > radius) return;
      if (best == null || dd < best!.distance) {
        best = SurfacePoint(px, py, kind, dd);
      }
    }

    // Mặt trên bờ trái (theo đường cong dốc dẫn vào cầu).
    final lo = math.max(area.left, x - radius);
    final hi = math.min(s.x, x + radius);
    for (var px = lo; px <= hi + 1e-9; px += 0.02) {
      final sx = math.min(_snap05(px), s.x);
      final sx2 = math.max(sx, area.left);
      final top = surfaceY(level, sx2);
      if (top != null) offer(sx2, _round2(top), SurfaceKind.top);
    }
    // Mặt trên bờ phải.
    if (x + radius >= e.x) {
      final px = math.max(e.x, math.min(_snap05(x), area.right));
      offer(px, e.y, SurfaceKind.top);
    }
    // Vách đứng.
    final ly = math.max(s.y, math.min(_snap05(y), wb));
    offer(s.x, ly, SurfaceKind.wall);
    final ry = math.max(e.y, math.min(_snap05(y), wb));
    offer(e.x, ry, SurfaceKind.wall);
    return best;
  }

  /// Neo đối xứng của [src] qua trục x = [axisX] (null nếu không có chỗ neo).
  static Anchor? mirrored(Level level, Anchor src, double mirrorX) {
    if (!freeAnchoring) return null;
    final sp = nearest(level, mirrorX, src.y, radius: 0.3);
    if (sp == null) return null;
    final fixed = Lattice.fixedNear(level, sp.x, sp.y);
    return fixed ?? anchorAt(sp.x, sp.y);
  }

  /// Số neo đất khác nhau đang dùng trong [beams].
  static Set<String> usedAnchorIds(Iterable<Beam> beams) {
    final out = <String>{};
    for (final b in beams) {
      if (isAnchorId(b.fromId)) out.add(b.fromId);
      if (isAnchorId(b.toId)) out.add(b.toId);
    }
    return out;
  }

  /// Các thanh đang đâm vào đất (do kéo khớp, hoàn tác, nạp lời giải...).
  static Set<String> buriedBeams(Level level, List<Beam> beams) {
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    final out = <String>{};
    for (final b in beams) {
      final a = byId[b.fromId];
      final c = byId[b.toId];
      if (a == null || c == null) continue;
      if (segmentBuried(level, a.x, a.y, c.x, c.y)) {
        out.add(b.id);
        continue;
      }
      if ((Lattice.isFree(a) && isInside(level, a.x, a.y)) ||
          (Lattice.isFree(c) && isInside(level, c.x, c.y))) {
        out.add(b.id);
      }
    }
    return out;
  }
}
