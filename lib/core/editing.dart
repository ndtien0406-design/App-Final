// Thao tác chỉnh cầu linh hoạt: bắt dính thông minh, di chuyển khớp,
// chia đôi thanh, đối xứng, nhân đôi, chống chéo, đổi vật liệu hàng loạt.
//
// Toàn bộ là hàm thuần (không UI) để dễ kiểm thử; mọi thao tác đều đi qua
// `Geometry.validate` nên vẫn tuân thủ luật cũ (độ dài tối đa, vùng cấm,
// địa hình, thanh trùng, vật liệu bị khóa...). Ngân sách do tầng trên kiểm.
import 'dart:math' as math;
import 'dart:typed_data';

import 'geometry.dart';
import 'lattice.dart';
import 'models.dart';
import 'structure.dart';
import 'terrain.dart';

typedef BeamIdFactory = String Function();

enum SnapKind {
  /// Không bắt dính, đặt tự do (làm tròn 0,05 ô).
  free,

  /// Trùng một khớp/neo có sẵn.
  joint,

  /// Trung điểm của một thanh có sẵn (có thể chia đôi thanh).
  midpoint,

  /// Giao điểm của hai thanh.
  intersection,

  /// Điểm lưới 0,5 ô.
  grid,

  /// Theo góc tròn (15°/30°/45°/90°...) so với đường ngang hoặc thanh liên quan.
  angle,

  /// Thẳng hàng (ngang/dọc) với một khớp khác hoặc trục đối xứng.
  align,

  /// Neo tự do vào bề mặt đất đá (mặt bờ, vách vực): thành neo cố định.
  terrain,
}

enum SnapGuideStyle { ray, align, axis, mark }

/// Đường dẫn bắt dính, toạ độ theo ô của màn chơi (chưa chiếu ra màn hình).
class SnapGuide {
  const SnapGuide(this.style, this.ax, this.ay, this.bx, this.by);
  final SnapGuideStyle style;
  final double ax;
  final double ay;
  final double bx;
  final double by;
}

class SnapResult {
  const SnapResult({
    required this.x,
    required this.y,
    required this.anchor,
    required this.kind,
    this.beamId,
    this.angleDeg,
    this.length,
    this.perpendicular = false,
    this.lengthSnapped = false,
    this.guides = const [],
  });

  final double x;
  final double y;
  final Anchor anchor;
  final SnapKind kind;

  /// Thanh bị chạm khi bắt dính trung điểm / giao điểm.
  final String? beamId;

  /// Góc (độ, 0..90) giữa đoạn đang kéo và đường ngang, null nếu chưa có điểm gốc.
  final double? angleDeg;
  final double? length;

  /// Vuông góc (90°) với một thanh khác tại điểm gốc.
  final bool perpendicular;
  final bool lengthSnapped;
  final List<SnapGuide> guides;

  bool get isExistingJoint => kind == SnapKind.joint;

  /// Nhãn ngắn hiển thị khi kéo: "45° · 1,50 ô".
  String get label {
    final parts = <String>[];
    final a = angleDeg;
    if (a != null) {
      final r = a.roundToDouble();
      parts.add(
        (a - r).abs() < 0.05
            ? '${r.toInt()}°${perpendicular ? ' ⟂' : ''}'
            : '${a.toStringAsFixed(1)}°',
      );
    }
    final l = length;
    if (l != null) parts.add('${l.toStringAsFixed(2).replaceAll('.', ',')} ô');
    if (kind == SnapKind.midpoint) parts.add('trung điểm');
    if (kind == SnapKind.intersection) parts.add('giao thanh');
    if (kind == SnapKind.align) parts.add('thẳng hàng');
    if (kind == SnapKind.terrain) parts.add('neo đất');
    return parts.join(' · ');
  }
}

class EditResult {
  const EditResult({
    required this.beams,
    this.added = const [],
    this.changed = const [],
    this.skipped = 0,
    this.reason,
    this.ok = true,
  });

  const EditResult.failed(this.reason, List<Beam> original)
    : beams = original,
      added = const [],
      changed = const [],
      skipped = 0,
      ok = false;

  final List<Beam> beams;
  final List<Beam> added;
  final List<Beam> changed;
  final int skipped;
  final String? reason;
  final bool ok;
}

class MoveOutcome {
  const MoveOutcome({
    required this.beams,
    required this.violations,
    required this.idMap,
    required this.costDelta,
    this.firstReason,
  });

  /// Thiết kế sau khi di chuyển (chỉ đúng khi [ok]).
  final List<Beam> beams;

  /// beamId (id mới) -> lý do vi phạm.
  final Map<String, String> violations;

  /// id khớp cũ -> id khớp mới.
  final Map<String, String> idMap;
  final int costDelta;
  final String? firstReason;

  bool get ok => violations.isEmpty;
}

class BraceSuggestion {
  const BraceSuggestion(this.quad, this.beam);

  /// Bốn khớp của ô vuông theo thứ tự chu vi.
  final List<String> quad;
  final Beam beam;
}

class EditOps {
  const EditOps._();

  static const double _same = 0.05;

  /// Chỉ cho đặt đầu thanh trên giao điểm lưới và neo/khớp có sẵn: bắt dính
  /// luôn kéo về nút gần nhất (không có điểm tự do giữa hai nút). Đặt false để
  /// quay lại kiểu bắt dính tự do (trung điểm, góc tròn, thẳng hàng...).
  static bool gridOnly = true;

  /// Nút lưới gần (x,y) nhất: lưới 0,5 ô và các điểm nội suy trên mặt đường.
  static (double, double) nearestNode(Level level, double x, double y) {
    const s = Lattice.step;
    var bx = (x / s).round() * s;
    var by = (y / s).round() * s;
    var bd = hypot2d(bx - x, by - y);
    final deck = Lattice.deck(level);
    if (deck != null) {
      final (a, b) = deck;
      if (b.x - a.x > 1e-6 && (b.y - a.y).abs() > 1e-6) {
        final gx = ((x / s).round() * s).clamp(a.x, b.x).toDouble();
        final gy = _round2(a.y + (b.y - a.y) * (gx - a.x) / (b.x - a.x));
        final d = hypot2d(gx - x, gy - y);
        if (d < bd) {
          bx = gx;
          by = gy;
          bd = d;
        }
      }
    }
    return (bx, by);
  }

  // ------------------------------------------------------------------
  // Bắt dính
  // ------------------------------------------------------------------

  /// Làm tròn một toạ độ tự do về 0,05 ô.
  static double tidy(double v) => (v * 20).round() / 20.0;

  static double _deg(double rad) => rad * 180 / math.pi;

  /// Góc hiển thị (0..90) của vector (dx,dy) so với đường ngang.
  static double displayAngle(double dx, double dy) {
    final a = _deg(math.atan2(dy.abs(), dx.abs()));
    return a.clamp(0.0, 90.0);
  }

  /// Bắt dính vị trí (x,y) (theo ô).
  ///
  /// [radius] là bán kính hút (theo ô, thường = số pixel ngón tay / pixel mỗi ô).
  /// [from] là điểm gốc của thanh đang kéo (bật bắt dính góc / độ dài).
  /// [ignoreJoints] bỏ qua các khớp đang được kéo di chuyển.
  /// [axisX] là trục đối xứng (null nếu không bật đối xứng).
  static SnapResult snap(
    Level level,
    List<Beam> beams,
    double x,
    double y, {
    Anchor? from,
    double radius = 0.45,
    bool grid = true,
    bool angles = true,
    bool terrain = true,
    Set<String> ignoreJoints = const {},
    double? axisX,
  }) {
    final byId = {for (final a in level.anchors) a.id: a};
    bool skip(String id) => ignoreJoints.contains(id);

    var bestScore = double.infinity;
    double bx = x, by = y;
    var bestKind = SnapKind.free;
    String? bestBeam;
    double? bestAngle;
    double? bestLength;
    var bestPerp = false;
    var bestLenSnap = false;
    Anchor? bestAnchor;
    final guides = <SnapGuide>[];

    void consider(
      double px,
      double py,
      double score,
      SnapKind kind, {
      String? beamId,
      double? angle,
      double? length,
      bool perp = false,
      bool lenSnap = false,
      Anchor? anchor,
    }) {
      if (score >= bestScore || score > 1.0) return;
      bestScore = score;
      bx = px;
      by = py;
      bestKind = kind;
      bestBeam = beamId;
      bestAngle = angle;
      bestLength = length;
      bestPerp = perp;
      bestLenSnap = lenSnap;
      bestAnchor = anchor;
    }

    // 1. Khớp / neo có sẵn.
    for (final a in level.anchors) {
      if (skip(a.id)) continue;
      final d = hypot2d(a.x - x, a.y - y);
      if (d <= radius) {
        consider(
          a.x,
          a.y,
          d / radius * 0.8,
          SnapKind.joint,
          anchor: a,
          length: from == null ? null : hypot2d(a.x - from.x, a.y - from.y),
          angle: from == null ? null : displayAngle(a.x - from.x, a.y - from.y),
        );
      }
    }

    // 1b. Bề mặt đất đá: neo tự do vào bờ / vách (thành neo cố định).
    if (terrain) {
      final sp = Terrain.nearest(level, x, y, radius: radius);
      final taken =
          sp != null &&
          level.anchors.any(
            (a) =>
                !skip(a.id) &&
                Lattice.isFixed(a) &&
                (a.x - sp.x).abs() <= 0.06 &&
                (a.y - sp.y).abs() <= 0.06,
          );
      if (sp != null && !taken) {
        final t = Terrain.anchorAt(sp.x, sp.y);
        if (!skip(t.id)) {
          consider(
            sp.x,
            sp.y,
            sp.distance / radius * 0.8 + 0.12,
            SnapKind.terrain,
            anchor: t,
            length: from == null ? null : hypot2d(sp.x - from.x, sp.y - from.y),
            angle: from == null
                ? null
                : displayAngle(sp.x - from.x, sp.y - from.y),
          );
        }
      }
    }

    // 2. Trung điểm và giao điểm của các thanh gần con trỏ.
    final near = <(Beam, Anchor, Anchor)>[];
    for (final b in gridOnly ? const <Beam>[] : beams) {
      final a = byId[b.fromId];
      final c = byId[b.toId];
      if (a == null || c == null) continue;
      if (skip(a.id) || skip(c.id)) continue;
      if (_segDist(x, y, a.x, a.y, c.x, c.y) <= radius * 3) {
        near.add((b, a, c));
      }
    }
    for (final (b, a, c) in near) {
      if (from != null && (a.id == from.id || c.id == from.id)) continue;
      final mx = (a.x + c.x) / 2;
      final my = (a.y + c.y) / 2;
      final d = hypot2d(mx - x, my - y);
      if (d <= radius) {
        consider(mx, my, d / radius * 0.9, SnapKind.midpoint, beamId: b.id);
      }
    }
    if (near.length > 1 && near.length <= 40) {
      for (var i = 0; i < near.length; i++) {
        for (var j = i + 1; j < near.length; j++) {
          final p = _intersect(near[i].$2, near[i].$3, near[j].$2, near[j].$3);
          if (p == null) continue;
          final d = hypot2d(p.$1 - x, p.$2 - y);
          if (d <= radius) {
            consider(
              p.$1,
              p.$2,
              d / radius * 0.95,
              SnapKind.intersection,
              beamId: near[i].$1.id,
            );
          }
        }
      }
    }

    // 3. Góc / độ dài tròn so với điểm gốc.
    if (angles && from != null && !gridOnly) {
      final dx = x - from.x;
      final dy = y - from.y;
      final len = hypot2d(dx, dy);
      if (len > 0.2) {
        final ang = math.atan2(dy, dx);
        final refs = <(double, double, bool)>[]; // (góc rad, phạt, ⟂ với thanh)
        for (var k = 0; k < 24; k++) {
          final deg = k * 15.0;
          final penalty = deg % 90 == 0
              ? 0.0
              : (deg % 45 == 0 ? 0.02 : (deg % 30 == 0 ? 0.05 : 0.09));
          refs.add((deg * math.pi / 180, penalty, false));
        }
        for (final b in beams) {
          if (b.fromId != from.id && b.toId != from.id) continue;
          final other = byId[b.fromId == from.id ? b.toId : b.fromId];
          if (other == null) continue;
          final base = math.atan2(other.y - from.y, other.x - from.x);
          for (final k in const [-90, -60, -45, -30, 0, 30, 45, 60, 90, 180]) {
            refs.add((
              base + k * math.pi / 180,
              k == 90 || k == -90 ? 0.0 : (k == 180 ? 0.0 : 0.03),
              k == 90 || k == -90,
            ));
          }
        }
        var rs = double.infinity;
        var rPen = 0.0;
        double rAng = ang;
        var rPerp = false;
        for (final (a, pen, perp) in refs) {
          var diff = (ang - a) % (2 * math.pi);
          if (diff > math.pi) diff -= 2 * math.pi;
          if (diff.abs() > 0.2) continue;
          final perpDist = len * math.sin(diff.abs());
          if (perpDist > radius * 0.7) continue;
          final score = perpDist / radius * 0.9 + pen;
          if (score < rs) {
            rs = score;
            rPen = pen;
            rAng = a;
            rPerp = perp;
          }
        }
        if (rs.isFinite) {
          var l = len * math.cos(ang - rAng);
          var lenSnap = false;
          final half = (l / 0.5).round() * 0.5;
          final quarter = (l / 0.25).round() * 0.25;
          if ((l - half).abs() <= radius * 0.45) {
            l = half;
            lenSnap = true;
          } else if ((l - quarter).abs() <= radius * 0.3) {
            l = quarter;
            lenSnap = true;
          } else {
            l = tidy(l);
          }
          if (l >= 0.2) {
            final px = from.x + math.cos(rAng) * l;
            final py = from.y + math.sin(rAng) * l;
            // Điểm càng bị kéo xa khỏi ngón tay càng kém hấp dẫn: một điểm lưới
            // nằm ngay dưới ngón thắng một góc tròn ở xa hơn.
            final pull = hypot2d(px - x, py - y) / radius * 0.9;
            consider(
              px,
              py,
              pull + rPen + (lenSnap ? 0.0 : 0.08),
              SnapKind.angle,
              angle: displayAngle(px - from.x, py - from.y),
              length: l,
              perp: rPerp,
              lenSnap: lenSnap,
            );
          }
        }
      }
    }

    // 4a. Chỉ-lưới: nút lưới gần nhất luôn là đích (không có điểm giữa hai nút).
    if (gridOnly) {
      final (gx, gy) = nearestNode(level, x, y);
      final d = hypot2d(gx - x, gy - y);
      if (d <= math.max(radius, 0.4)) {
        // Hơi yếu hơn khớp/neo có sẵn cùng khoảng cách để ưu tiên chúng.
        consider(gx, gy, d / math.max(radius, 0.4) * 0.9 + 0.02, SnapKind.grid);
      }
    }

    // 4. Điểm lưới 0,5 ô (hút yếu để vẫn còn chỗ đặt tự do).
    if (grid && !gridOnly) {
      const s = Lattice.step;
      final gx = (x / s).round() * s;
      final gy = (y / s).round() * s;
      final d = hypot2d(gx - x, gy - y);
      if (d <= radius * 0.62 && Lattice.inArea(level, gx, gy)) {
        // Ngón tay gần như nằm trên điểm lưới: ưu tiên hơn các góc tròn.
        final near = d <= radius * 0.25 ? 0.7 : 1.0;
        consider(gx, gy, d / (radius * 0.62) * near, SnapKind.grid);
      }
    }

    // Chỉ-lưới: không có điểm nào trong tầm thì ghim vào nút lưới gần nhất
    // (nút ngoài vùng xây sẽ bị từ chối ở bước kiểm tra, không đặt lệch lưới).
    if (gridOnly && bestKind == SnapKind.free) {
      final (gx, gy) = nearestNode(level, x, y);
      bx = gx;
      by = gy;
    }

    // 5. Thẳng hàng / trục đối xứng (chỉ khi chưa có gì tốt hơn).
    if (!gridOnly && bestKind == SnapKind.free) {
      var px = tidy(x);
      var py = tidy(y);
      var aligned = false;
      double? alignX;
      double? alignY;
      var bestDx = radius * 0.5;
      var bestDy = radius * 0.5;
      if (axisX != null && (x - axisX).abs() <= radius * 0.7) {
        px = axisX;
        alignX = axisX;
        bestDx = 0;
        aligned = true;
      }
      for (final a in level.anchors) {
        if (skip(a.id)) continue;
        final ddx = (a.x - x).abs();
        if (ddx < bestDx) {
          bestDx = ddx;
          px = a.x;
          alignX = a.x;
          aligned = true;
        }
        final ddy = (a.y - y).abs();
        if (ddy < bestDy) {
          bestDy = ddy;
          py = a.y;
          alignY = a.y;
          aligned = true;
        }
      }
      if (aligned) {
        bx = px;
        by = py;
        bestKind = SnapKind.align;
      } else {
        bx = px;
        by = py;
      }
      if (from != null) {
        bestLength = hypot2d(bx - from.x, by - from.y);
        bestAngle = displayAngle(bx - from.x, by - from.y);
      }
      if (alignX != null) {
        guides.add(
          SnapGuide(
            axisX != null && (alignX - axisX).abs() < 1e-6
                ? SnapGuideStyle.axis
                : SnapGuideStyle.align,
            alignX,
            math.min(by, _nearestAnchorY(level, alignX, by)),
            alignX,
            math.max(by, _nearestAnchorY(level, alignX, by)),
          ),
        );
      }
      if (alignY != null) {
        final ax = _nearestAnchorX(level, alignY, bx);
        guides.add(
          SnapGuide(
            SnapGuideStyle.align,
            math.min(bx, ax),
            alignY,
            math.max(bx, ax),
            alignY,
          ),
        );
      }
    }

    // Đường dẫn cho các kiểu bắt dính khác.
    if (bestKind == SnapKind.angle && from != null) {
      guides.add(SnapGuide(SnapGuideStyle.ray, from.x, from.y, bx, by));
    } else if (bestKind == SnapKind.midpoint ||
        bestKind == SnapKind.intersection) {
      guides.add(SnapGuide(SnapGuideStyle.mark, bx, by, bx, by));
    }
    if (axisX != null && bestKind != SnapKind.align) {
      if ((bx - axisX).abs() < 0.02) {
        guides.add(
          SnapGuide(SnapGuideStyle.axis, axisX, by - 0.6, axisX, by + 0.6),
        );
      }
    }

    final anchor = bestAnchor ?? Lattice.joint(level, _round2(bx), _round2(by));
    if (from != null && bestKind != SnapKind.joint) {
      bestLength ??= hypot2d(anchor.x - from.x, anchor.y - from.y);
      bestAngle ??= displayAngle(anchor.x - from.x, anchor.y - from.y);
    }
    return SnapResult(
      x: anchor.x,
      y: anchor.y,
      anchor: anchor,
      kind: bestKind,
      beamId: bestBeam,
      angleDeg: bestAngle,
      length: bestLength,
      perpendicular: bestPerp,
      lengthSnapped: bestLenSnap,
      guides: guides,
    );
  }

  static double _round2(double v) => roundTiesUp(v * 100) / 100.0;

  static double _nearestAnchorY(Level level, double x, double fallback) {
    var best = fallback;
    var bestD = double.infinity;
    for (final a in level.anchors) {
      if ((a.x - x).abs() < 1e-6) {
        final d = (a.y - fallback).abs();
        if (d < bestD) {
          bestD = d;
          best = a.y;
        }
      }
    }
    return best;
  }

  static double _nearestAnchorX(Level level, double y, double fallback) {
    var best = fallback;
    var bestD = double.infinity;
    for (final a in level.anchors) {
      if ((a.y - y).abs() < 1e-6) {
        final d = (a.x - fallback).abs();
        if (d < bestD) {
          bestD = d;
          best = a.x;
        }
      }
    }
    return best;
  }

  static double _segDist(
    double px,
    double py,
    double ax,
    double ay,
    double bx,
    double by,
  ) {
    final abx = bx - ax;
    final aby = by - ay;
    final l2 = abx * abx + aby * aby;
    final t = l2 < 1e-12
        ? 0.0
        : (((px - ax) * abx + (py - ay) * aby) / l2).clamp(0.0, 1.0);
    return hypot2d(px - (ax + abx * t), py - (ay + aby * t));
  }

  static (double, double)? _intersect(Anchor a, Anchor b, Anchor c, Anchor d) {
    if (a.id == c.id || a.id == d.id || b.id == c.id || b.id == d.id) {
      return null;
    }
    final r = (b.x - a.x, b.y - a.y);
    final s = (d.x - c.x, d.y - c.y);
    final den = r.$1 * s.$2 - r.$2 * s.$1;
    if (den.abs() < 1e-9) return null;
    final qpx = c.x - a.x;
    final qpy = c.y - a.y;
    final t = (qpx * s.$2 - qpy * s.$1) / den;
    final u = (qpx * r.$2 - qpy * r.$1) / den;
    if (t <= 0.02 || t >= 0.98 || u <= 0.02 || u >= 0.98) return null;
    return (a.x + r.$1 * t, a.y + r.$2 * t);
  }

  // ------------------------------------------------------------------
  // Điểm tự do / tạo thanh
  // ------------------------------------------------------------------

  /// Khớp ứng với vị trí (x,y): tái dùng neo có sẵn hoặc tạo khớp tự do.
  static Anchor jointAt(Level level, double x, double y) =>
      Lattice.joint(level, _round2(x), _round2(y));

  static Beam? makeBeam(
    Level level,
    List<Beam> beams,
    Anchor a,
    Anchor b,
    BridgeMaterial material,
    String id,
  ) {
    final chk = Geometry.validate(a, b, beams, level, material);
    if (!chk.allowed) return null;
    return Beam(
      id: id,
      fromId: a.id,
      toId: b.id,
      length: chk.length,
      cost: chk.cost,
      material: material,
    );
  }

  // ------------------------------------------------------------------
  // Chia đôi thanh
  // ------------------------------------------------------------------

  /// Chia thanh [beamId] tại (x,y): thay bằng hai thanh cùng vật liệu nối qua khớp mới.
  static EditResult splitBeam(
    Level level,
    List<Beam> beams,
    String beamId,
    double x,
    double y,
    BeamIdFactory newId,
  ) {
    final src = beams.where((b) => b.id == beamId).firstOrNull;
    if (src == null) return EditResult.failed('Không thấy thanh này.', beams);
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    final a = byId[src.fromId];
    final c = byId[src.toId];
    if (a == null || c == null) {
      return EditResult.failed('Thanh này hỏng đầu nối.', beams);
    }
    final p = jointAt(full, x, y);
    if (p.id == a.id || p.id == c.id) {
      return EditResult.failed('Điểm chia trùng đầu thanh.', beams);
    }
    final others = beams.where((b) => b.id != beamId).toList();
    final b1 = makeBeam(full, others, a, p, src.material, newId());
    if (b1 == null) {
      return EditResult.failed(_why(full, others, a, p, src.material), beams);
    }
    final b2 = makeBeam(full, [...others, b1], p, c, src.material, newId());
    if (b2 == null) {
      return EditResult.failed(
        _why(full, [...others, b1], p, c, src.material),
        beams,
      );
    }
    final h = src.hydraulicTargetStrain;
    final n1 = h == null ? b1 : b1.copyWith(hydraulicTargetStrain: h);
    final n2 = h == null ? b2 : b2.copyWith(hydraulicTargetStrain: h);
    final out = <Beam>[];
    for (final b in beams) {
      if (b.id == beamId) {
        out
          ..add(n1)
          ..add(n2);
      } else {
        out.add(b);
      }
    }
    return EditResult(beams: out, added: [n1, n2]);
  }

  static String _why(
    Level level,
    List<Beam> beams,
    Anchor a,
    Anchor b,
    BridgeMaterial m,
  ) =>
      Geometry.validate(a, b, beams, level, m).reason ?? 'Không đặt được ở đó.';

  // ------------------------------------------------------------------
  // Di chuyển khớp
  // ------------------------------------------------------------------

  /// Di chuyển các khớp tự do trong [targets] (id -> vị trí mới) và kiểm lại
  /// từng thanh liên quan. Không ném lỗi: vi phạm được trả về để xem trước.
  static MoveOutcome moveJoints(
    Level level,
    List<Beam> beams,
    Map<String, (double, double)> targets,
  ) {
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    final remap = <String, Anchor>{};
    for (final e in targets.entries) {
      final src = byId[e.key];
      if (src == null || Lattice.isFixed(src)) continue;
      // Không cho tái dùng chính khớp đang dời làm điểm đến.
      final moving = {for (final k in targets.keys) k};
      Anchor? hit;
      for (final a in full.anchors) {
        if (moving.contains(a.id)) continue;
        if ((a.x - e.value.$1).abs() < _same &&
            (a.y - e.value.$2).abs() < _same) {
          hit = a;
          break;
        }
      }
      final dest =
          hit ?? jointAt(_without(full, moving), e.value.$1, e.value.$2);
      remap[e.key] = dest;
    }

    final accepted = <Beam>[];
    final violations = <String, String>{};
    var before = 0;
    var after = 0;
    String? first;
    final touched = <Beam>[];
    for (final b in beams) {
      if (remap.containsKey(b.fromId) || remap.containsKey(b.toId)) {
        touched.add(b);
        before += b.cost;
      } else {
        accepted.add(b);
      }
    }
    for (final b in touched) {
      final a = remap[b.fromId] ?? byId[b.fromId];
      final c = remap[b.toId] ?? byId[b.toId];
      if (a == null || c == null) continue;
      final chk = Geometry.validate(a, c, accepted, full, b.material);
      final moved = b.copyWith(
        fromId: a.id,
        toId: c.id,
        length: chk.length > 0 ? chk.length : hypot2d(c.x - a.x, c.y - a.y),
        cost: chk.cost,
      );
      if (!chk.allowed) {
        violations[moved.id] = chk.reason ?? 'Không dời được.';
        first ??= chk.reason;
      }
      accepted.add(moved);
      after += moved.cost;
    }
    // Giữ thứ tự ban đầu.
    final order = {for (var i = 0; i < beams.length; i++) beams[i].id: i};
    accepted.sort((p, q) => (order[p.id] ?? 0).compareTo(order[q.id] ?? 0));
    return MoveOutcome(
      beams: accepted,
      violations: violations,
      idMap: {for (final e in remap.entries) e.key: e.value.id},
      costDelta: after - before,
      firstReason: first,
    );
  }

  static Level _without(Level level, Set<String> ids) => level.copyWith(
    anchors: level.anchors.where((a) => !ids.contains(a.id)).toList(),
  );

  // ------------------------------------------------------------------
  // Đối xứng
  // ------------------------------------------------------------------

  static double axis(Level level) {
    final (lo, hi) = Lattice.span(level);
    return (lo + hi) / 2;
  }

  /// Khớp đối xứng của [src] qua trục giữa cầu (null nếu ra ngoài vùng xây).
  static Anchor? mirrorAnchor(Level level, Anchor src) {
    final (lo, hi) = Lattice.span(level);
    final x = lo + hi - src.x;
    for (final a in level.anchors) {
      if ((a.x - x).abs() <= 0.08 && (a.y - src.y).abs() <= 0.08) return a;
    }
    if (Terrain.isAnchor(src)) return Terrain.mirrored(level, src, x);
    return Lattice.inArea(level, x, src.y)
        ? Lattice.joint(level, _round2(x), _round2(src.y))
        : null;
  }

  /// Thanh đối xứng của [beam]; null nếu nó tự đối xứng hoặc không đặt được.
  /// [reason] nhận lý do khi không đặt được (không phải tự đối xứng).
  static Beam? mirrorBeam(
    Level level,
    List<Beam> beams,
    Beam beam,
    BeamIdFactory newId, {
    void Function(String reason)? reason,
  }) {
    final full = Lattice.resolve(level, [...beams, beam]);
    final byId = {for (final a in full.anchors) a.id: a};
    final a = byId[beam.fromId];
    final c = byId[beam.toId];
    if (a == null || c == null) return null;
    final ma = mirrorAnchor(full, a);
    final mc = mirrorAnchor(full, c);
    if (ma == null || mc == null) {
      reason?.call('Nửa đối xứng nằm ngoài vùng xây.');
      return null;
    }
    if (ma.id == mc.id) return null;
    if ((ma.id == a.id && mc.id == c.id) || (ma.id == c.id && mc.id == a.id)) {
      return null;
    }
    final chk = Geometry.validate(ma, mc, beams, full, beam.material);
    if (!chk.allowed) {
      if (chk.errorCode != 'DUPLICATE_BEAM') {
        reason?.call('Nửa đối xứng: ${chk.reason ?? 'không đặt được'}');
      }
      return null;
    }
    return Beam(
      id: newId(),
      fromId: ma.id,
      toId: mc.id,
      length: chk.length,
      cost: chk.cost,
      material: beam.material,
      hydraulicTargetStrain: beam.hydraulicTargetStrain,
    );
  }

  /// Thanh nằm đối xứng với [beam] trong thiết kế (cùng vật liệu), nếu có.
  static Beam? findMirror(Level level, List<Beam> beams, Beam beam) {
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    return _findMirrorIn(full, byId, beams, beam);
  }

  /// [ids] cộng thêm thanh đối xứng của từng thanh trong đó (nếu có). Dựng
  /// bản đồ khớp một lần cho cả nhóm thay vì mỗi thanh một lần (O(n) thay O(n²)).
  static Set<String> withMirrorTwins(
    Level level,
    List<Beam> beams,
    Set<String> ids,
  ) {
    final out = {...ids};
    if (ids.isEmpty) return out;
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    for (final b in beams) {
      if (!ids.contains(b.id)) continue;
      final twin = _findMirrorIn(full, byId, beams, b);
      if (twin != null) out.add(twin.id);
    }
    return out;
  }

  static Beam? _findMirrorIn(
    Level full,
    Map<String, Anchor> byId,
    List<Beam> beams,
    Beam beam,
  ) {
    final a = byId[beam.fromId];
    final c = byId[beam.toId];
    if (a == null || c == null) return null;
    final ma = mirrorAnchor(full, a);
    final mc = mirrorAnchor(full, c);
    if (ma == null || mc == null) return null;
    for (final b in beams) {
      if (b.id == beam.id) continue;
      if ((b.fromId == ma.id && b.toId == mc.id) ||
          (b.fromId == mc.id && b.toId == ma.id)) {
        return b;
      }
    }
    return null;
  }

  // ------------------------------------------------------------------
  // Nhân đôi đoạn
  // ------------------------------------------------------------------

  static EditResult duplicate(
    Level level,
    List<Beam> beams,
    Set<String> ids,
    double dx,
    double dy,
    BeamIdFactory newId,
  ) {
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    final out = [...beams];
    final added = <Beam>[];
    var skipped = 0;
    final cache = <String, Anchor?>{};
    Anchor? shifted(Anchor a) => cache.putIfAbsent(a.id, () {
      final x = a.x + dx;
      final y = a.y + dy;
      return Lattice.inArea(full, x, y) ? jointAt(full, x, y) : null;
    });
    for (final b in beams) {
      if (!ids.contains(b.id)) continue;
      final a = byId[b.fromId];
      final c = byId[b.toId];
      if (a == null || c == null) continue;
      final na = shifted(a);
      final nc = shifted(c);
      if (na == null || nc == null) {
        skipped++;
        continue;
      }
      final chk = Geometry.validate(na, nc, out, full, b.material);
      if (!chk.allowed) {
        if (chk.errorCode != 'DUPLICATE_BEAM') skipped++;
        continue;
      }
      final nb = Beam(
        id: newId(),
        fromId: na.id,
        toId: nc.id,
        length: chk.length,
        cost: chk.cost,
        material: b.material,
        hydraulicTargetStrain: b.hydraulicTargetStrain,
      );
      out.add(nb);
      added.add(nb);
    }
    if (added.isEmpty) {
      return EditResult.failed(
        'Chỗ đó chưa chép được, kéo sang chỗ rộng hơn nghen.',
        beams,
      );
    }
    return EditResult(beams: out, added: added, skipped: skipped);
  }

  // ------------------------------------------------------------------
  // Đổi vật liệu hàng loạt
  // ------------------------------------------------------------------

  static EditResult changeMaterial(
    Level level,
    List<Beam> beams,
    Set<String> ids,
    BridgeMaterial material,
  ) {
    if (!level.allowedMaterials.contains(material)) {
      return EditResult.failed('Vật liệu này chưa mở.', beams);
    }
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    final out = <Beam>[];
    final changed = <Beam>[];
    var skipped = 0;
    String? reason;
    final others = beams.where((b) => !ids.contains(b.id)).toList();
    final working = [...others];
    for (final b in beams) {
      if (!ids.contains(b.id)) {
        out.add(b);
        continue;
      }
      if (b.material == material) {
        out.add(b);
        working.add(b);
        continue;
      }
      final a = byId[b.fromId];
      final c = byId[b.toId];
      if (a == null || c == null) {
        out.add(b);
        working.add(b);
        continue;
      }
      final chk = Geometry.validate(a, c, working, full, material);
      if (!chk.allowed) {
        skipped++;
        reason ??= chk.reason;
        out.add(b);
        working.add(b);
        continue;
      }
      final nb = b.copyWith(
        material: material,
        cost: chk.cost,
        length: chk.length,
      );
      out.add(nb);
      working.add(nb);
      changed.add(nb);
    }
    if (changed.isEmpty) {
      return EditResult.failed(reason ?? 'Không có thanh nào đổi được.', beams);
    }
    return EditResult(beams: out, changed: changed, skipped: skipped);
  }

  // ------------------------------------------------------------------
  // Chống chéo
  // ------------------------------------------------------------------

  /// Tìm các ô tứ giác chưa có thanh chéo và đề xuất thanh chéo rẻ nhất.
  ///
  /// Thuật toán giữ nguyên thứ tự duyệt của bản gốc (khớp theo id, hàng xóm
  /// theo id), nhưng làm việc trên chỉ số nguyên: danh sách kề dạng mảng có
  /// thứ tự (sao chép khi thêm cạnh nên các vòng lặp đang chạy thấy "ảnh chụp"
  /// như bản cũ), ma trận bit cho `linked`, khóa ô tứ giác là một số nguyên.
  static List<BraceSuggestion> suggestBraces(
    Level level,
    List<Beam> beams,
    BridgeMaterial material,
    BeamIdFactory newId,
  ) {
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    final idSet = <String>{};
    for (final b in beams) {
      idSet.add(b.fromId);
      idSet.add(b.toId);
    }
    final ids = idSet.toList()..sort();
    final n = ids.length;
    final index = <String, int>{for (var i = 0; i < n; i++) ids[i]: i};
    final linkedBits = _PairSet(n);
    final nbrs = List<List<int>>.generate(n, (_) => const <int>[]);
    void connect(int p, int q) {
      if (linkedBits.add(p, q)) nbrs[p] = _insertSorted(nbrs[p], q);
      if (linkedBits.add(q, p)) nbrs[q] = _insertSorted(nbrs[q], p);
    }

    for (final b in beams) {
      connect(index[b.fromId]!, index[b.toId]!);
    }
    final pts = List<Anchor?>.generate(n, (i) => byId[ids[i]]);
    final free = Uint8List(n);
    for (var i = 0; i < n; i++) {
      final p = pts[i];
      if (p != null && Lattice.isFree(p)) free[i] = 1;
    }

    final seen = <int>{};
    final out = <BraceSuggestion>[];
    final working = [...beams];
    for (var a = 0; a < n; a++) {
      for (final b in nbrs[a]) {
        for (final c in nbrs[b]) {
          if (c == a) continue;
          for (final d in nbrs[c]) {
            if (d == a || d == b) continue;
            if (!linkedBits.has(d, a)) continue;
            if (!seen.add(_quadKey(a, b, c, d, n))) continue;
            final pa = pts[a], pb = pts[b], pc = pts[c], pd = pts[d];
            if (pa == null || pb == null || pc == null || pd == null) continue;
            if (linkedBits.has(a, c) || linkedBits.has(b, d)) continue;
            if (free[a] + free[b] + free[c] + free[d] < 2) continue;
            if (_area(pa, pb, pc, pd) < 0.2) continue;
            Beam? best;
            for (var k = 0; k < 2; k++) {
              final u = k == 0 ? pa : pb;
              final v = k == 0 ? pc : pd;
              final chk = Geometry.validate(u, v, working, full, material);
              if (!chk.allowed) continue;
              if (best == null || chk.cost < best.cost) {
                best = Beam(
                  id: newId(),
                  fromId: u.id,
                  toId: v.id,
                  length: chk.length,
                  cost: chk.cost,
                  material: material,
                );
              }
            }
            if (best != null) {
              out.add(BraceSuggestion([ids[a], ids[b], ids[c], ids[d]], best));
              working.add(best);
              connect(index[best.fromId]!, index[best.toId]!);
            }
          }
        }
      }
    }
    out.sort((p, q) => p.beam.cost.compareTo(q.beam.cost));
    return out;
  }

  /// Khóa số nguyên của tập 4 khớp (không phụ thuộc thứ tự).
  static int _quadKey(int a, int b, int c, int d, int n) {
    var lo1 = a < b ? a : b, hi1 = a < b ? b : a;
    var lo2 = c < d ? c : d, hi2 = c < d ? d : c;
    final i0 = lo1 < lo2 ? lo1 : lo2;
    final i3 = hi1 > hi2 ? hi1 : hi2;
    final m1 = lo1 < lo2 ? lo2 : lo1;
    final m2 = hi1 > hi2 ? hi2 : hi1;
    final i1 = m1 < m2 ? m1 : m2;
    final i2 = m1 < m2 ? m2 : m1;
    return ((i0 * n + i1) * n + i2) * n + i3;
  }

  /// Bản sao có thứ tự của [list] sau khi chèn [v] (giữ nguyên nếu đã có).
  static List<int> _insertSorted(List<int> list, int v) {
    final out = List<int>.filled(list.length + 1, 0);
    var i = 0;
    while (i < list.length && list[i] < v) {
      out[i] = list[i];
      i++;
    }
    out[i] = v;
    while (i < list.length) {
      out[i + 1] = list[i];
      i++;
    }
    return out;
  }

  static double _area(Anchor a, Anchor b, Anchor c, Anchor d) =>
      0.5 *
      ((a.x * b.y - b.x * a.y) +
              (b.x * c.y - c.x * b.y) +
              (c.x * d.y - d.x * c.y) +
              (d.x * a.y - a.x * d.y))
          .abs();

  /// Số ô tứ giác chưa chống chéo (để hiện trên nút).
  ///
  /// Duyệt theo đúng thứ tự xuất hiện của bản gốc (khớp theo lần đầu gặp,
  /// hàng xóm theo thứ tự thêm) vì kết quả phụ thuộc thứ tự gặp chu trình.
  static int unbracedCount(Level level, List<Beam> beams) {
    final order = <String, int>{};
    int idx(String id) => order.putIfAbsent(id, () => order.length);
    final edges = <(int, int)>[];
    for (final b in beams) {
      final f = idx(b.fromId);
      final t = idx(b.toId);
      edges.add((f, t));
    }
    final n = order.length;
    final linkedBits = _PairSet(n);
    final nbrs = List<List<int>>.generate(n, (_) => <int>[], growable: false);
    for (final (f, t) in edges) {
      if (linkedBits.add(f, t)) nbrs[f].add(t);
      if (linkedBits.add(t, f)) nbrs[t].add(f);
    }
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    final pts = List<Anchor?>.filled(n, null);
    final free = Uint8List(n);
    for (final e in order.entries) {
      final p = byId[e.key];
      pts[e.value] = p;
      if (p != null && Lattice.isFree(p)) free[e.value] = 1;
    }
    var count = 0;
    final seen = <int>{};
    for (var a = 0; a < n; a++) {
      for (final b in nbrs[a]) {
        for (final c in nbrs[b]) {
          if (c == a) continue;
          for (final d in nbrs[c]) {
            if (d == a || d == b || !linkedBits.has(d, a)) continue;
            if (linkedBits.has(a, c) || linkedBits.has(b, d)) continue;
            if (!seen.add(_quadKey(a, b, c, d, n))) continue;
            final pa = pts[a], pb = pts[b], pc = pts[c], pd = pts[d];
            if (pa == null || pb == null || pc == null || pd == null) continue;
            if (free[a] + free[b] + free[c] + free[d] < 2) continue;
            if (_area(pa, pb, pc, pd) < 0.2) continue;
            count++;
          }
        }
      }
    }
    return count;
  }

  // ------------------------------------------------------------------
  // Phân tích điểm yếu
  // ------------------------------------------------------------------

  /// Ứng suất tĩnh ước lượng (0..1,2) cho từng thanh; dùng bộ giải có sẵn.
  static Map<String, double> stress(Level level, List<Beam> beams) =>
      StaticStress.estimate(Lattice.resolve(level, beams), beams);

  /// Thanh kém nhất đứng đầu.
  static List<String> weakest(Map<String, double> stress, {double over = 0.8}) {
    final list = stress.entries.where((e) => e.value >= over).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [for (final e in list) e.key];
  }

  // ------------------------------------------------------------------
  // Vuốt xoá
  // ------------------------------------------------------------------

  /// Các thanh bị đoạn vuốt (p0 -> p1, theo ô) cắt qua.
  static Set<String> beamsCrossedBy(
    Level level,
    List<Beam> beams,
    double x0,
    double y0,
    double x1,
    double y1, {
    double tolerance = 0.12,
  }) {
    final byId = {for (final a in level.anchors) a.id: a};
    final out = <String>{};
    for (final b in beams) {
      final a = byId[b.fromId];
      final c = byId[b.toId];
      if (a == null || c == null) continue;
      if (_segSegDist(x0, y0, x1, y1, a.x, a.y, c.x, c.y) <= tolerance) {
        out.add(b.id);
      }
    }
    return out;
  }

  static double _segSegDist(
    double ax,
    double ay,
    double bx,
    double by,
    double cx,
    double cy,
    double dx,
    double dy,
  ) {
    final r = (bx - ax, by - ay);
    final s = (dx - cx, dy - cy);
    final den = r.$1 * s.$2 - r.$2 * s.$1;
    if (den.abs() > 1e-12) {
      final t = ((cx - ax) * s.$2 - (cy - ay) * s.$1) / den;
      final u = ((cx - ax) * r.$2 - (cy - ay) * r.$1) / den;
      if (t >= 0 && t <= 1 && u >= 0 && u <= 1) return 0.0;
    }
    return math.min(
      math.min(
        _segDist(ax, ay, cx, cy, dx, dy),
        _segDist(bx, by, cx, cy, dx, dy),
      ),
      math.min(
        _segDist(cx, cy, ax, ay, bx, by),
        _segDist(dx, dy, ax, ay, bx, by),
      ),
    );
  }

  /// Các khớp tự do nằm trong hình chữ nhật (theo ô).
  static Set<String> jointsInRect(
    Level level,
    double left,
    double top,
    double right,
    double bottom,
  ) => {
    for (final a in level.anchors)
      if (Lattice.isFree(a) &&
          a.x >= left &&
          a.x <= right &&
          a.y >= top &&
          a.y <= bottom)
        a.id,
  };
}

/// Tập cặp (p, q) trên n khớp: ma trận bit khi n nhỏ, ngược lại dùng Set.
class _PairSet {
  _PairSet(this.n)
    : _bits = n * n <= 4000000 ? Uint8List(n * n) : null,
      _set = n * n <= 4000000 ? null : <int>{};

  final int n;
  final Uint8List? _bits;
  final Set<int>? _set;

  bool has(int p, int q) {
    final bits = _bits;
    return bits != null ? bits[p * n + q] != 0 : _set!.contains(p * n + q);
  }

  /// Thêm cặp; true nếu cặp chưa có.
  bool add(int p, int q) {
    final bits = _bits;
    if (bits != null) {
      final i = p * n + q;
      if (bits[i] != 0) return false;
      bits[i] = 1;
      return true;
    }
    return _set!.add(p * n + q);
  }
}
