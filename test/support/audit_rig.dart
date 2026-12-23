// Giàn kiểm thử độc lập cho cuộc rà soát logic (docs/logic-audit.md): chạy
// mô phỏng như màn hình thật, dựng cầu ngẫu nhiên có hạt giống và kiểm các
// bất biến của luật xây. Không phụ thuộc UI.
import 'package:xuong_cau_flutter/core/api.dart';

import 'core_probe.dart' show Lcg;

/// Chạy trọn một lượt thử giống `GameViewModel.runTest` (bước 0,25 s/khung).
Simulation runBridge(
  Level level,
  List<Beam> beams, {
  double collapse = 1.0,
  double dt = 0.25,
  int maxSteps = 400,
}) {
  final sim = Simulation(level, beams, collapse);
  var i = 0;
  while (!sim.reachedEnd && !sim.failed && i++ < maxSteps) {
    sim.step(dt);
  }
  return sim;
}

int totalCost(List<Beam> beams) => beams.fold<int>(0, (s, b) => s + b.cost);

/// Một phiên dựng cầu thu nhỏ, đi theo đúng các hàm lõi mà view model gọi.
class AuditSession {
  AuditSession(this.base, int seed) : rnd = Lcg(seed);

  final Level base;
  final Lcg rnd;
  List<Beam> beams = const [];
  final History history = History(limit: 400);
  int _seq = 0;
  final Map<String, int> opCounts = {};
  final Map<String, int> rejectCodes = {};

  /// Điều bất thường phát hiện ngay lúc đặt thanh (không phải bất biến sau thao tác).
  final List<String> anomalies = [];

  Level get level => Lattice.resolve(base, beams);

  String newId() => 'f${_seq++}';

  Design snapshot() => Design(beams, [
    for (final a in level.anchors)
      if (!Lattice.isFixed(a)) a,
  ]);

  void commit(List<Beam> next) {
    history.push(snapshot());
    beams = next;
  }

  // ---- chọn điểm ngẫu nhiên (cố ý có cả điểm xấu) ----

  Anchor randomAnchor(Level lv) {
    final area = Lattice.buildArea(lv);
    final mode = rnd.nextInt(8);
    if (mode <= 1) {
      return lv.anchors[rnd.nextInt(lv.anchors.length)];
    }
    if (mode == 2) {
      final pts = Lattice.points(lv);
      if (pts.isNotEmpty) {
        final p = pts[rnd.nextInt(pts.length)];
        return Lattice.joint(lv, p.x, p.y);
      }
    }
    if (mode == 3 || mode == 4) {
      // Neo đất trên bề mặt (hoặc điểm xê dịch quanh bề mặt).
      final x = area.left + rnd.next() * (area.right - area.left);
      final y = area.top + rnd.next() * (area.bottom - area.top);
      final sp = Terrain.nearest(lv, x, y, radius: 1.5);
      if (sp != null) return Terrain.anchorAt(sp.x, sp.y);
    }
    if (mode == 5) {
      // Điểm sát/trong đất, sát mép vùng xây: để thử các kẽ hở biên.
      final (lo, hi) = Lattice.span(lv);
      final x = rnd.nextInt(2) == 0
          ? lo + (rnd.next() - 0.6) * 1.2
          : hi + (rnd.next() - 0.4) * 1.2;
      final y = area.top + rnd.next() * (area.bottom - area.top);
      return Lattice.joint(lv, _t(x), _t(y));
    }
    // Điểm tự do bất kỳ (0,05 ô), có thể ra ngoài vùng xây.
    final x = area.left - 0.4 + rnd.next() * (area.right - area.left + 0.8);
    final y = area.top - 0.4 + rnd.next() * (area.bottom - area.top + 0.8);
    return Lattice.joint(lv, _t(x), _t(y));
  }

  Anchor nearAnchor(Level lv, Anchor a) {
    final spread = rnd.nextInt(3) == 0 ? 4.5 : 2.6;
    final x = a.x + (rnd.next() - 0.5) * spread;
    final y = a.y + (rnd.next() - 0.5) * spread;
    final mode = rnd.nextInt(5);
    if (mode == 0) {
      final sp = Terrain.nearest(lv, x, y, radius: 1.0);
      if (sp != null) return Terrain.anchorAt(sp.x, sp.y);
    }
    if (mode == 1) {
      return Lattice.joint(lv, (x * 2).round() / 2, (y * 2).round() / 2);
    }
    return Lattice.joint(lv, _t(x), _t(y));
  }

  static double _t(double v) => (v * 20).round() / 20.0;

  BridgeMaterial randomMaterial() {
    final mats = base.allowedMaterials;
    // Thiên về mặt đường lúc đầu để cầu có hình dạng.
    if (rnd.nextInt(3) == 0 && mats.contains(BridgeMaterial.road)) {
      return BridgeMaterial.road;
    }
    return mats[rnd.nextInt(mats.length)];
  }

  void _count(String op) =>
      opCounts.update(op, (v) => v + 1, ifAbsent: () => 1);

  // ---- thao tác ----

  bool place() {
    final lv = level;
    final a = rnd.nextInt(4) == 0 && beams.isNotEmpty
        ? lv.anchors[rnd.nextInt(lv.anchors.length)]
        : randomAnchor(lv);
    final b = rnd.nextInt(3) == 0 ? randomAnchor(lv) : nearAnchor(lv, a);
    final mat = randomMaterial();
    final chk = Rules.validate(a, b, beams, lv, mat);
    final rev = Rules.validate(b, a, beams, lv, mat);
    if (rev.allowed != chk.allowed || (chk.allowed && rev.cost != chk.cost)) {
      anomalies.add(
        'validate không đối xứng ${a.id}<->${b.id} $mat: '
        '${chk.errorCode}/${chk.cost} vs ${rev.errorCode}/${rev.cost}',
      );
    }
    if (!chk.allowed) {
      rejectCodes.update(chk.errorCode, (v) => v + 1, ifAbsent: () => 1);
      return false;
    }
    final beam = Beam(
      id: newId(),
      fromId: a.id,
      toId: b.id,
      length: chk.length,
      cost: chk.cost,
      material: mat,
    );
    var next = [...beams, beam];
    if (rnd.nextInt(5) == 0) {
      final twin = EditOps.mirrorBeam(
        Lattice.resolve(base, next),
        next,
        beam,
        newId,
      );
      if (twin != null) next = [...next, twin];
    }
    commit(next);
    _count('place');
    return true;
  }

  bool split() {
    if (beams.isEmpty) return false;
    final src = beams[rnd.nextInt(beams.length)];
    final lv = level;
    final byId = {for (final a in lv.anchors) a.id: a};
    final a = byId[src.fromId]!;
    final c = byId[src.toId]!;
    final t = rnd.nextInt(3) == 0 ? rnd.next() : 0.5;
    final x = _t(a.x + (c.x - a.x) * t);
    final y = _t(a.y + (c.y - a.y) * t);
    final r = EditOps.splitBeam(lv, beams, src.id, x, y, newId);
    if (!r.ok) return false;
    commit(r.beams);
    _count('split');
    return true;
  }

  bool move() {
    final lv = level;
    final free = [
      for (final a in lv.anchors)
        if (Lattice.isFree(a)) a,
    ];
    if (free.isEmpty) return false;
    final targets = <String, (double, double)>{};
    final n = 1 + (rnd.nextInt(4) == 0 ? rnd.nextInt(3) : 0);
    for (var i = 0; i < n; i++) {
      final a = free[rnd.nextInt(free.length)];
      targets[a.id] = (
        _t(a.x + (rnd.next() - 0.5) * 3.0),
        _t(a.y + (rnd.next() - 0.5) * 3.0),
      );
    }
    final out = EditOps.moveJoints(lv, beams, targets);
    if (!out.ok || out.idMap.entries.every((e) => e.key == e.value)) {
      return false;
    }
    commit(out.beams);
    _count('move');
    return true;
  }

  bool mirrorAll() {
    final extra = Rules.mirror(level, beams);
    if (extra.isEmpty) return false;
    commit([...beams, ...extra]);
    _count('mirror');
    return true;
  }

  bool duplicate() {
    if (beams.isEmpty) return false;
    final ids = <String>{
      for (final b in beams)
        if (rnd.nextInt(3) == 0) b.id,
    };
    if (ids.isEmpty) ids.add(beams.first.id);
    final dx = (rnd.nextInt(9) - 4) * 0.5;
    final dy = (rnd.nextInt(9) - 4) * 0.5;
    final r = EditOps.duplicate(level, beams, ids, dx, dy, newId);
    if (!r.ok) return false;
    commit(r.beams);
    _count('duplicate');
    return true;
  }

  bool changeMaterial() {
    if (beams.isEmpty) return false;
    final ids = <String>{
      for (final b in beams)
        if (rnd.nextInt(3) == 0) b.id,
    };
    if (ids.isEmpty) ids.add(beams[rnd.nextInt(beams.length)].id);
    final mat =
        base.allowedMaterials[rnd.nextInt(base.allowedMaterials.length)];
    final r = EditOps.changeMaterial(level, beams, ids, mat);
    if (!r.ok) return false;
    commit(r.beams);
    _count('material');
    return true;
  }

  bool delete() {
    if (beams.isEmpty) return false;
    final ids = <String>{
      for (final b in beams)
        if (rnd.nextInt(6) == 0) b.id,
    };
    if (ids.isEmpty) ids.add(beams[rnd.nextInt(beams.length)].id);
    commit(beams.where((b) => !ids.contains(b.id)).toList());
    _count('delete');
    return true;
  }

  /// Như `commitConnect` khi bật giàn tự động: đặt một thanh mới rồi tam giác hoá.
  bool triangulate() {
    final lv = level;
    final a = randomAnchor(lv);
    final b = nearAnchor(lv, a);
    final mat = randomMaterial();
    final chk = Rules.validate(a, b, beams, lv, mat);
    if (!chk.allowed) return false;
    final beam = Beam(
      id: newId(),
      fromId: a.id,
      toId: b.id,
      length: chk.length,
      cost: chk.cost,
      material: mat,
    );
    final next = [...beams, beam];
    final extra = Rules.autoTriangulate(
      Lattice.resolve(base, next),
      next,
      beam,
    );
    commit([...next, ...extra]);
    _count('triangulate');
    return true;
  }

  bool brace() {
    if (beams.length < 3) return false;
    final mat = base.allowedMaterials.contains(BridgeMaterial.wood)
        ? BridgeMaterial.wood
        : base.allowedMaterials.firstWhere(
            (m) => !m.isRoadSurface,
            orElse: () => BridgeMaterial.road,
          );
    final found = EditOps.suggestBraces(level, beams, mat, newId);
    if (found.isEmpty) return false;
    commit([...beams, found[rnd.nextInt(found.length)].beam]);
    _count('brace');
    return true;
  }

  /// Hoàn tác rồi làm lại: phải về đúng thiết kế trước và sau.
  String? undoRedoRoundTrip() {
    if (!history.canUndo) return null;
    final now = snapshot();
    final before = history.undo(now);
    if (before == null) return 'undo null';
    final again = history.redo(before);
    if (again == null) return 'redo null';
    if (again != now) return 'redo khác trạng thái trước undo';
    return null;
  }

  /// Một bước ngẫu nhiên; trả về tên thao tác đã thực hiện (hoặc null).
  String? step() {
    if (beams.length > 45) {
      // Giữ cầu đủ nhỏ để kiểm sâu nhanh: dỡ ngẫu nhiên khoảng nửa số thanh.
      final keep = [
        for (final b in beams)
          if (rnd.nextInt(2) == 0) b,
      ];
      commit(keep);
      return 'prune';
    }
    final r = rnd.nextInt(100);
    bool ok;
    String name;
    if (r < 55) {
      name = 'place';
      ok = place();
    } else if (r < 63) {
      name = 'split';
      ok = split();
    } else if (r < 73) {
      name = 'move';
      ok = move();
    } else if (r < 77) {
      name = 'mirror';
      ok = mirrorAll();
    } else if (r < 81) {
      name = 'duplicate';
      ok = duplicate();
    } else if (r < 86) {
      name = 'material';
      ok = changeMaterial();
    } else if (r < 92) {
      name = 'delete';
      ok = delete();
    } else if (r < 95) {
      name = 'triangulate';
      ok = triangulate();
    } else if (r < 97) {
      name = 'brace';
      ok = brace();
    } else {
      name = 'undo';
      final before = beams;
      final rt = undoRedoRoundTrip();
      if (rt != null) return 'undo!$rt';
      // Hoàn tác thật rồi giữ trạng thái đó.
      if (history.canUndo) {
        final prev = history.undo(snapshot());
        if (prev != null) beams = prev.beams;
      }
      if (before.length > 400) return null;
      return 'undo';
    }
    return ok ? name : null;
  }
}

/// Kiểm bất biến của một thiết kế đã dựng bằng các thao tác hợp lệ. Trả về
/// danh sách vi phạm (rỗng nếu ổn). [deep] kiểm lại từng thanh với phần còn lại.
List<String> auditInvariants(Level base, List<Beam> beams, {bool deep = true}) {
  final out = <String>[];
  final full = Lattice.resolve(base, beams);
  final byId = {for (final a in full.anchors) a.id: a};
  final ids = <String>{};
  final pairs = <String>{};
  var sum = 0;
  for (final b in beams) {
    if (!ids.add(b.id)) out.add('trùng id thanh ${b.id}');
    final a = byId[b.fromId];
    final c = byId[b.toId];
    if (a == null || c == null) {
      out.add('thanh ${b.id} thiếu đầu nối');
      continue;
    }
    if (b.fromId == b.toId) out.add('thanh ${b.id} tự nối');
    final key = b.fromId.compareTo(b.toId) < 0
        ? '${b.fromId}|${b.toId}'
        : '${b.toId}|${b.fromId}';
    if (!pairs.add(key)) out.add('thanh trùng cặp khớp $key');
    final len = hypot2d(c.x - a.x, c.y - a.y);
    if (len < Lattice.step - 1e-6) out.add('thanh ${b.id} quá ngắn $len');
    if ((len - b.length).abs() > 1e-6) {
      out.add('thanh ${b.id} length=${b.length} thật=$len');
    }
    sum += b.cost;
  }
  if (Terrain.usedAnchorIds(beams).length > Terrain.maxAnchors) {
    out.add('quá ${Terrain.maxAnchors} neo đất');
  }
  final buried = Terrain.buriedBeams(full, beams);
  if (buried.isNotEmpty) out.add('thanh chôn trong đất: $buried');
  for (final a in full.anchors) {
    if (Lattice.isFree(a)) {
      if (!Lattice.inArea(full, a.x, a.y)) {
        out.add('khớp ${a.id} ngoài vùng xây');
      }
    } else if (Terrain.isAnchor(a)) {
      if (!Terrain.onSurface(full, a.x, a.y)) {
        out.add('neo đất ${a.id} không nằm trên bề mặt');
      }
    }
  }
  // Hai khớp tự do khác id nhưng gần nhau hơn 0,05 ô.
  final free = [
    for (final a in full.anchors)
      if (Lattice.isFree(a)) a,
  ];
  for (var i = 0; i < free.length; i++) {
    for (var j = i + 1; j < free.length; j++) {
      if ((free[i].x - free[j].x).abs() < 0.05 - 1e-6 &&
          (free[i].y - free[j].y).abs() < 0.05 - 1e-6) {
        out.add('khớp trùng vị trí ${free[i].id} ~ ${free[j].id}');
      }
    }
  }
  out.addAll(_geometryOracle(full, beams, byId));
  final r = Rules.evaluate(full, beams);
  if (r.totalCost != sum) out.add('totalCost ${r.totalCost} != $sum');
  if (r.remainingBudget != base.budget - sum) {
    out.add('remainingBudget ${r.remainingBudget} != ${base.budget - sum}');
  }
  if (deep) {
    for (var i = 0; i < beams.length; i++) {
      final b = beams[i];
      final a = byId[b.fromId];
      final c = byId[b.toId];
      if (a == null || c == null) continue;
      final others = [...beams.take(i), ...beams.skip(i + 1)];
      final chk = Geometry.validate(a, c, others, full, b.material);
      if (!chk.allowed) {
        out.add('thanh ${b.id} không qua validate lại: ${chk.errorCode}');
      } else if (chk.cost != b.cost) {
        out.add('thanh ${b.id} cost=${b.cost} nhưng validate=${chk.cost}');
      }
    }
  }
  return out;
}

/// Kiểm độc lập (lấy mẫu từng 0,02 ô) rằng không thanh nào xuyên vật cản hay
/// đất: dùng ngưỡng nới hơn luật thật nên chỉ báo khi có kẽ hở rõ ràng.
List<String> _geometryOracle(
  Level full,
  List<Beam> beams,
  Map<String, Anchor> byId,
) {
  final out = <String>[];
  final deck = Lattice.deck(full);
  for (final b in beams) {
    final a = byId[b.fromId];
    final c = byId[b.toId];
    if (a == null || c == null) continue;
    final len = hypot2d(c.x - a.x, c.y - a.y);
    final n = (len / 0.02).ceil().clamp(1, 1000);
    var bad = false;
    for (var i = 0; i <= n && !bad; i++) {
      final t = i / n;
      final x = a.x + (c.x - a.x) * t;
      final y = a.y + (c.y - a.y) * t;
      for (final o in full.obstacles) {
        if (x > o.x + 0.12 &&
            x < o.x + o.width - 0.12 &&
            y > o.y + 0.12 &&
            y < o.y + o.height - 0.12) {
          out.add('thanh ${b.id} xuyên vật cản ${o.id} tại ($x,$y)');
          bad = true;
          break;
        }
      }
      if (deck != null && !bad) {
        final (s, e) = deck;
        if (x < s.x - 0.12 && y > Terrain.surfaceY(full, x)! + 0.12) {
          out.add('thanh ${b.id} xuyên đất bờ trái tại ($x,$y)');
          bad = true;
        } else if (x > e.x + 0.12 && y > e.y + 0.12) {
          out.add('thanh ${b.id} xuyên đất bờ phải tại ($x,$y)');
          bad = true;
        }
      }
    }
  }
  return out;
}
