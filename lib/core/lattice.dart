// Editable grid points and stable joint identifiers.
import 'dart:math' as math;
import 'models.dart';
import 'terrain.dart';

class BuildArea {
  const BuildArea(this.left, this.top, this.right, this.bottom);
  final double left;
  final double top;
  final double right;
  final double bottom;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BuildArea &&
          left == other.left &&
          top == other.top &&
          right == other.right &&
          bottom == other.bottom;

  @override
  int get hashCode => Object.hash(left, top, right, bottom);

  @override
  String toString() => 'BuildArea($left, $top, $right, $bottom)';
}

/// Số liệu hình học dẫn xuất từ một [Level], tính một lần rồi dùng lại cho mọi
/// truy vấn (mặt đường, vùng xây, mặt bờ, chân vách). Trước đây mỗi truy vấn
/// địa hình đều quét lại toàn bộ neo/chướng ngại.
class LevelGeo {
  LevelGeo._(Level level)
    : approach = level.dirtApproach,
      deck = _findDeck(level) {
    final d = deck;
    sx = d?.$1.x ?? 0.0;
    sy = d?.$1.y ?? 0.0;
    ex = d?.$2.x ?? 0.0;
    ey = d?.$2.y ?? 0.0;
    final (left, right) = d != null
        ? (d.$1.x, d.$2.x)
        : (0.0, level.gridWidth - 1.0);
    double? minFixedY;
    for (final a in level.anchors) {
      if (Lattice.isFixed(a)) {
        minFixedY = minFixedY == null ? a.y : math.min(minFixedY, a.y);
      }
    }
    final top = math.min(0.0, minFixedY ?? 0.0);
    area = BuildArea(
      left - Lattice._bankMargin,
      top - Lattice._headroom,
      right + Lattice._bankMargin,
      level.gridHeight - 1.0,
    );
    var bottom = area.bottom;
    for (final o in level.obstacles) {
      if (o.type == 'water' || o.type == 'abyss') {
        bottom = math.min(bottom, o.y);
      }
    }
    wallBottom = bottom;
    // Mặt bờ trái là đường cong từ độ cao xuất phát; tìm biên trên/dưới của nó
    // để loại nhanh các đoạn nằm hẳn phía trên đất.
    final drop = approach?.drop ?? 0.0;
    leftTopMin = sy - math.max(0.0, drop);
  }

  static (Anchor, Anchor)? _findDeck(Level level) {
    Anchor? s;
    Anchor? e;
    for (final a in level.anchors) {
      if (a.id == level.startAnchorId) s = a;
      if (a.id == level.endAnchorId) e = a;
    }
    if (s == null || e == null) return null;
    return s.x <= e.x ? (s, e) : (e, s);
  }

  /// Hai đầu mặt đường (trái, phải) hoặc null.
  final (Anchor, Anchor)? deck;
  final DirtApproach? approach;
  late final double sx;
  late final double sy;
  late final double ex;
  late final double ey;
  late final BuildArea area;
  late final double wallBottom;

  /// Độ cao nhỏ nhất (y bé nhất = cao nhất) có thể có của mặt bờ trái.
  late final double leftTopMin;

  /// Độ cao mặt bờ trái tại [x] (bằng `Geometry.sampleApproach(...).$1`).
  double topY(double x) {
    final a = approach;
    return a == null ? sy : sy - a.elevation(sx - x);
  }
}

class Lattice {
  const Lattice._();

  static const double step = 0.5;
  static const double _same = 0.05;
  static const double _bankMargin = 1.5;
  static const double _headroom = 1.0;
  static const double _bankClearance = step;

  static String id(double x, double y) =>
      'j_${roundTiesUp(x * 100)}_${roundTiesUp(y * 100)}';

  static GridPoint? parse(String id) => parseGridId(id, 0x6A); // 'j'

  static bool isFixed(Anchor a) => a.isGround || a.isStart || a.isEnd;

  static bool isFree(Anchor a) => !isFixed(a) && parse(a.id) != null;

  static final Expando<LevelGeo> _geoCache = Expando<LevelGeo>('levelGeo');

  /// Số liệu hình học đã tính sẵn của [level] (tính một lần theo từng đối tượng).
  static LevelGeo geo(Level level) => _geoCache[level] ??= LevelGeo._(level);

  static (Anchor, Anchor)? _deck(Level level) => geo(level).deck;

  /// Hai đầu mặt đường (trái, phải) hoặc null.
  static (Anchor, Anchor)? deck(Level level) => _deck(level);

  /// Neo cố định có sẵn gần (x,y), hoặc null.
  static Anchor? fixedNear(
    Level level,
    double x,
    double y, [
    double tol = 0.1,
  ]) {
    for (final a in level.anchors) {
      if (isFixed(a) && (a.x - x).abs() <= tol && (a.y - y).abs() <= tol) {
        return a;
      }
    }
    return null;
  }

  static BuildArea buildArea(Level level) => geo(level).area;

  static bool inArea(Level level, double x, double y) {
    final g = geo(level);
    final bounds = g.area;
    if (g.deck == null) return false;
    if (x < bounds.left - 1e-6 ||
        x > bounds.right + 1e-6 ||
        y < bounds.top - 1e-6 ||
        y > bounds.bottom + 1e-6) {
      return false;
    }
    double? shoulder;
    if (x <= g.sx + 1e-6) {
      shoulder = g.topY(x);
    } else if (x >= g.ex - 1e-6) {
      shoulder = g.ey;
    }
    if (shoulder != null && y > shoulder - _bankClearance + 1e-6) {
      return false;
    }
    for (final obs in level.obstacles) {
      if (x > obs.x + 0.05 &&
          x < obs.x + obs.width - 0.05 &&
          y > obs.y + 0.05 &&
          y < obs.y + obs.height - 0.05) {
        return false;
      }
    }
    return true;
  }

  static bool crossesBank(Level level, Anchor a, Anchor b) {
    final g = geo(level);
    if (g.deck == null) return false;
    if (math.min(a.x, b.x) >= g.sx && math.max(a.x, b.x) <= g.ex) {
      return false;
    }
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final steps = math.max(1, (math.max(dx.abs(), dy.abs()) * 8).ceil());
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = a.x + dx * t;
      final y = a.y + dy * t;
      double shoulder;
      if (x < g.sx - 1e-6) {
        shoulder = g.topY(x);
      } else if (x > g.ex + 1e-6) {
        shoulder = g.ey;
      } else {
        continue;
      }
      if (y > shoulder + 0.02) return true;
    }
    return false;
  }

  static List<GridPoint> points(Level level) {
    final d = _deck(level);
    if (d == null) return const [];
    final (s, e) = d;
    final bounds = buildArea(level);
    final out = <GridPoint>[];
    // Chỉ mục ô băm (ô 0,1) để kiểm tra "trùng điểm" (< _same) trong O(1)
    // thay vì quét toàn bộ neo và điểm đã nhận cho mỗi ứng viên.
    final index = <int, List<double>>{};
    int cell(double v) => (v / 0.1).floor();
    int key(int cx, int cy) => cx * 1000003 + cy;
    void put(double x, double y) {
      (index[key(cell(x), cell(y))] ??= <double>[])
        ..add(x)
        ..add(y);
    }

    bool taken(double x, double y) {
      final cx = cell(x);
      final cy = cell(y);
      for (var i = cx - 1; i <= cx + 1; i++) {
        for (var j = cy - 1; j <= cy + 1; j++) {
          final bucket = index[key(i, j)];
          if (bucket == null) continue;
          for (var k = 0; k < bucket.length; k += 2) {
            if ((bucket[k] - x).abs() < _same &&
                (bucket[k + 1] - y).abs() < _same) {
              return true;
            }
          }
        }
      }
      return false;
    }

    for (final a in level.anchors) {
      put(a.x, a.y);
    }
    void add(double x, double y) {
      if (!inArea(level, x, y)) return;
      if (taken(x, y)) return;
      put(x, y);
      out.add(GridPoint(x, y));
    }

    final i0 = (bounds.left / step).ceil();
    final i1 = (bounds.right / step).floor();
    final j0 = (bounds.top / step).ceil();
    final j1 = (bounds.bottom / step).floor();
    for (var i = i0; i <= i1; i++) {
      final x = i * step;
      for (var j = j0; j <= j1; j++) {
        add(x, j * step);
      }
      if (x >= s.x && x <= e.x && (e.x - s.x).abs() > 1e-6) {
        add(x, _round2(s.y + (e.y - s.y) * (x - s.x) / (e.x - s.x)));
      }
    }
    return out;
  }

  static double _round2(double v) => roundTiesUp(v * 100) / 100.0;

  static Anchor joint(Level level, double x, double y) {
    for (final a in level.anchors) {
      if ((a.x - x).abs() < _same && (a.y - y).abs() < _same) return a;
    }
    final jId = id(x, y);
    return Anchor(
      id: jId,
      x: x,
      y: y,
      isSplitJoint: level.splitJoints.contains(jId),
    );
  }

  static Level resolve(Level level, List<Beam> beams) {
    final known = level.anchors.map((a) => a.id).toSet();
    final extra = <String, Anchor>{};
    for (final b in beams) {
      for (final ref in [b.fromId, b.toId]) {
        if (known.contains(ref) || extra.containsKey(ref)) continue;
        final t = Terrain.freeAnchoring ? Terrain.parse(ref) : null;
        if (t != null) {
          extra[ref] = Anchor(id: ref, x: t.x, y: t.y, isGround: true);
          continue;
        }
        final p = parse(ref);
        if (p == null) continue;
        extra[ref] = Anchor(
          id: ref,
          x: p.x,
          y: p.y,
          isSplitJoint: level.splitJoints.contains(ref),
        );
      }
    }
    return extra.isEmpty
        ? level
        : level.copyWith(anchors: [...level.anchors, ...extra.values]);
  }

  /// Các thanh mà cả hai đầu đều có thật trong màn (bỏ thanh dùng neo đất
  /// tự do `t_*` khi tính năng đó đang tắt, hoặc khớp hỏng của thiết kế cũ).
  static List<Beam> resolvable(Level level, List<Beam> beams) {
    final full = resolve(level, beams);
    final ids = {for (final a in full.anchors) a.id};
    return [
      for (final b in beams)
        if (ids.contains(b.fromId) && ids.contains(b.toId)) b,
    ];
  }

  static Level sync(Level level, List<Beam> beams) {
    final full = resolve(level, beams);
    final used = <String>{};
    for (final b in beams) {
      used.add(b.fromId);
      used.add(b.toId);
    }
    final kept = full.anchors
        .where(
          (a) => (!isFree(a) && !Terrain.isAnchor(a)) || used.contains(a.id),
        )
        .toList();
    return kept.length == full.anchors.length
        ? full
        : full.copyWith(anchors: kept);
  }

  static GridPoint? nearest(Level level, double x, double y) {
    final candidates = [
      ...points(level),
      ...level.anchors.map((a) => GridPoint(a.x, a.y)),
    ];
    GridPoint? best;
    var bestDist = double.infinity;
    for (final p in candidates) {
      final d = (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y);
      if (d < bestDist) {
        bestDist = d;
        best = p;
      }
    }
    return best;
  }

  static (double, double) span(Level level) {
    final d = _deck(level);
    return d != null ? (d.$1.x, d.$2.x) : (0.0, level.gridWidth - 1.0);
  }
}
