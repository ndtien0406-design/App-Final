// Bridge geometry and construction cost calculations.
import 'dart:math' as math;
import 'lattice.dart';
import 'models.dart';
import 'terrain.dart';

class Geometry {
  const Geometry._();

  static const double _minBeamLength = Lattice.step;

  static int beamCost(double length, int unitRate, BridgeMaterial material) {
    final rate = material == BridgeMaterial.road ? unitRate : material.unitRate;
    // Gọt nhiễu dấu phẩy động (1e-6 đồng) trước khi làm tròn tiền: cùng một
    // thanh phải luôn ra cùng một giá dù toạ độ khớp lấy từ con trỏ (x.xxxxx4)
    // hay từ id `j_x_y` (x.xx), kể cả khi giá nằm đúng nửa đồng (vd 142,5).
    return roundTiesUp((length * rate * 1e6).roundToDouble() / 1e6);
  }

  static String _fmtNum(double v) =>
      v == v.roundToDouble() ? '${v.toInt()}.0' : v.toString();

  static PlacementCheck validate(
    Anchor a,
    Anchor b,
    List<Beam> beams,
    Level level,
    BridgeMaterial material,
  ) {
    final maxLen = material == BridgeMaterial.road
        ? math.min(level.maxBeamLength, material.maxLength)
        : math.max(level.maxBeamLength, material.maxLength);
    if (a.id == b.id) {
      return const PlacementCheck(
        allowed: false,
        errorCode: 'SELF_CONNECTION',
        reason: 'Chọn hai điểm khác nhau.',
        length: 0.0,
        cost: 0,
      );
    }
    if (!level.allowedMaterials.contains(material)) {
      return const PlacementCheck(
        allowed: false,
        errorCode: 'MATERIAL_LOCKED',
        reason: 'Vật liệu chưa mở.',
        length: 0.0,
        cost: 0,
      );
    }
    for (final it in beams) {
      if ((it.fromId == a.id && it.toId == b.id) ||
          (it.fromId == b.id && it.toId == a.id)) {
        return const PlacementCheck(
          allowed: false,
          errorCode: 'DUPLICATE_BEAM',
          reason: 'Đã có thanh ở đây.',
          length: 0.0,
          cost: 0,
        );
      }
    }
    final length = hypot2d(b.x - a.x, b.y - a.y);
    final aGround = Terrain.isAnchor(a);
    final bGround = Terrain.isAnchor(b);
    final bolts = (aGround ? 1 : 0) + (bGround ? 1 : 0);
    final cost =
        beamCost(length, level.unitRate, material) +
        bolts * Terrain.boltFee(level);
    PlacementCheck reject(String code, String reason) => PlacementCheck(
      allowed: false,
      errorCode: code,
      reason: reason,
      length: length,
      cost: cost,
    );

    if (length > maxLen) {
      return reject('LENGTH_EXCEEDED', 'Tối đa ${_fmtNum(maxLen)} ô.');
    }
    if (length + 1e-6 < _minBeamLength) {
      return reject(
        'LENGTH_TOO_SHORT',
        'Tối thiểu ${_fmtNum(_minBeamLength)} ô.',
      );
    }
    if (material.isRoadSurface && !canDriveOn(b.x - a.x, length)) {
      return reject('ROAD_TOO_STEEP', 'Dốc quá đứng.');
    }
    if ((aGround && !Terrain.onSurface(level, a.x, a.y)) ||
        (bGround && !Terrain.onSurface(level, b.x, b.y))) {
      return reject('BAD_ANCHOR', 'Neo phải bám vào mặt đất đá.');
    }
    if (bolts > 0) {
      final used = Terrain.usedAnchorIds(beams);
      if (aGround) used.add(a.id);
      if (bGround) used.add(b.id);
      if (used.length > Terrain.maxAnchors) {
        return reject(
          'ANCHOR_LIMIT',
          'Hết vít neo rồi: tối đa ${Terrain.maxAnchors} điểm neo đất.',
        );
      }
    }
    final aFree = Lattice.isFree(a);
    final bFree = Lattice.isFree(b);
    if (aFree) {
      if (Terrain.isInside(level, a.x, a.y)) {
        return reject('JOINT_IN_TERRAIN', Terrain.jointBuriedReason);
      }
      if (!Lattice.inArea(level, a.x, a.y)) {
        return reject('OUT_OF_AREA', 'Ngoài vùng xây.');
      }
    }
    if (bFree) {
      if (Terrain.isInside(level, b.x, b.y)) {
        return reject('JOINT_IN_TERRAIN', Terrain.jointBuriedReason);
      }
      if (!Lattice.inArea(level, b.x, b.y)) {
        return reject('OUT_OF_AREA', 'Ngoài vùng xây.');
      }
    }
    if (Terrain.segmentBuried(level, a.x, a.y, b.x, b.y)) {
      return reject('OBSTACLE_INTERSECTION', Terrain.buriedReason);
    }
    if ((aFree || bFree) && Lattice.crossesBank(level, a, b)) {
      return reject('OBSTACLE_INTERSECTION', 'Vướng địa hình.');
    }
    for (final obs in level.obstacles) {
      if (_intersectsBox(a, b, obs)) {
        return reject('OBSTACLE_INTERSECTION', 'Vướng địa hình.');
      }
    }
    if (_blocksBoat(a, b, level)) {
      return reject('BOAT_CLEARANCE', 'Chắn luồng tàu.');
    }
    return PlacementCheck(
      allowed: true,
      errorCode: 'NONE',
      reason: null,
      length: length,
      cost: cost,
    );
  }

  static bool canDriveOn(double dx, double length) =>
      length >= 1e-3 && dx.abs() / length >= 0.15;

  static bool _blocksBoat(Anchor a, Anchor b, Level level) {
    final boat = level.boatChallenge;
    if (boat == null || !boat.enabled) return false;
    if (level.allowedMaterials.contains(BridgeMaterial.hydraulic)) return false;
    if (boat.x < math.min(a.x, b.x) - 0.08 ||
        boat.x > math.max(a.x, b.x) + 0.08) {
      return false;
    }
    final span = b.x - a.x;
    final y = span.abs() < 1e-5
        ? math.max(a.y, b.y)
        : a.y + (b.y - a.y) * ((boat.x - a.x) / span).clamp(0.0, 1.0);
    return y > boat.minClearanceY;
  }

  static bool _intersectsBox(Anchor p1, Anchor p2, Obstacle box) {
    final minX = box.x;
    final maxX = box.x + box.width;
    final minY = box.y;
    final maxY = box.y + box.height;
    const eps = 0.05;
    bool inside(double x, double y) =>
        x > minX + eps && x < maxX - eps && y > minY + eps && y < maxY - eps;
    final ax = p1.x, ay = p1.y, bx = p2.x, by = p2.y;
    if (inside(ax, ay) || inside(bx, by)) return true;
    // Bốn cạnh của hộp: (minX,minY)-(maxX,minY)-(maxX,maxY)-(minX,maxY).
    if (_segmentsCross(ax, ay, bx, by, minX, minY, maxX, minY)) return true;
    if (_segmentsCross(ax, ay, bx, by, maxX, minY, maxX, maxY)) return true;
    if (_segmentsCross(ax, ay, bx, by, maxX, maxY, minX, maxY)) return true;
    if (_segmentsCross(ax, ay, bx, by, minX, maxY, minX, minY)) return true;
    return inside((ax + bx) / 2, (ay + by) / 2);
  }

  static double _ccw(
    double ax,
    double ay,
    double bx,
    double by,
    double cx,
    double cy,
  ) => (cy - ay) * (bx - ax) - (by - ay) * (cx - ax);

  static bool _opposite(double u, double v) =>
      (u > 0 && v < 0) || (u < 0 && v > 0);

  static bool _segmentsCross(
    double p1x,
    double p1y,
    double q1x,
    double q1y,
    double p2x,
    double p2y,
    double q2x,
    double q2y,
  ) =>
      _opposite(
        _ccw(p1x, p1y, q1x, q1y, p2x, p2y),
        _ccw(p1x, p1y, q1x, q1y, q2x, q2y),
      ) &&
      _opposite(
        _ccw(p2x, p2y, q2x, q2y, p1x, p1y),
        _ccw(p2x, p2y, q2x, q2y, q1x, q1y),
      );

  static List<Beam> autoTriangulate(Level input, List<Beam> beams, Beam added) {
    final level = Lattice.resolve(input, [...beams, added]);
    Anchor? from;
    Anchor? to;
    for (final a in level.anchors) {
      if (a.id == added.fromId) from = a;
      if (a.id == added.toId) to = a;
    }
    if (from == null || to == null) return const [];
    final all = beams.any((b) => b.id == added.id) ? beams : [...beams, added];
    bool usable(PlacementCheck c) =>
        c.allowed || c.errorCode == 'DUPLICATE_BEAM';

    final pool = [
      ...level.anchors,
      ...Lattice.points(level).map((p) => Lattice.joint(level, p.x, p.y)),
    ];
    final f = from;
    final t = to;
    pool.sort((a, b) {
      final ga = (a.isGround || a.isStart || a.isEnd) ? 0 : 1;
      final gb = (b.isGround || b.isStart || b.isEnd) ? 0 : 1;
      if (ga != gb) return ga.compareTo(gb);
      final da = hypot2d(a.x - f.x, a.y - f.y) + hypot2d(a.x - t.x, a.y - t.y);
      final db = hypot2d(b.x - f.x, b.y - f.y) + hypot2d(b.x - t.x, b.y - t.y);
      return da.compareTo(db);
    });

    for (final third in pool) {
      if (third.id == f.id || third.id == t.id) continue;
      final cross =
          (t.x - f.x) * (third.y - f.y) - (t.y - f.y) * (third.x - f.x);
      if (cross.abs() < 0.1) continue;
      final c1 = validate(f, third, all, level, BridgeMaterial.wood);
      final c2 = validate(t, third, all, level, BridgeMaterial.wood);
      if (!(c1.allowed || c2.allowed) || !usable(c1) || !usable(c2)) continue;
      if (hypot2d(third.x - f.x, third.y - f.y) > level.maxBeamLength) continue;
      if (hypot2d(third.x - t.x, third.y - t.y) > level.maxBeamLength) continue;
      final out = <Beam>[];
      for (final (anchor, check) in [(f, c1), (t, c2)]) {
        if (check.allowed) {
          out.add(
            Beam(
              id: '${added.id}-${anchor.id}',
              fromId: anchor.id,
              toId: third.id,
              length: check.length,
              cost: check.cost,
              material: BridgeMaterial.wood,
            ),
          );
        }
      }
      return out;
    }
    return const [];
  }

  static List<Beam> mirror(Level level, List<Beam> beams) {
    final resolved = Lattice.resolve(level, beams);
    final byId = {for (final a in resolved.anchors) a.id: a};
    final (lo, hi) = Lattice.span(level);
    Anchor? mirrored(Anchor src) {
      final x = lo + hi - src.x;
      for (final a in level.anchors) {
        if ((a.x - x).abs() <= 0.08 && (a.y - src.y).abs() <= 0.08) return a;
      }
      if (Terrain.isAnchor(src)) return Terrain.mirrored(level, src, x);
      return Lattice.inArea(level, x, src.y)
          ? Lattice.joint(level, x, src.y)
          : null;
    }

    final working = [...beams];
    final ids = beams.map((b) => b.id).toSet();
    final generated = <Beam>[];
    for (final src in beams) {
      final a1 = byId[src.fromId];
      final a2 = byId[src.toId];
      if (a1 == null || a2 == null) continue;
      final m1 = mirrored(a1);
      final m2 = mirrored(a2);
      if (m1 == null || m2 == null) continue;
      final check = validate(m1, m2, working, level, src.material);
      if (!check.allowed) continue;
      var id = 'mir_${src.id}';
      while (!ids.add(id)) {
        id = '${id}_';
      }
      final beam = Beam(
        id: id,
        fromId: m1.id,
        toId: m2.id,
        length: check.length,
        cost: check.cost,
        material: src.material,
        hydraulicTargetStrain: src.hydraulicTargetStrain,
      );
      generated.add(beam);
      working.add(beam);
    }
    return generated;
  }

  static (double, double) sampleApproach(
    double x,
    double startX,
    double startY,
    DirtApproach? approach,
  ) {
    if (approach == null) return (startY, 0.0);
    final distance = startX - x;
    final t = approach.progress(distance);
    return (
      startY - approach.elevation(distance),
      approach.drop * 6 * t * (1 - t) / approach.run,
    );
  }
}
