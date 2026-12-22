// Connectivity and traversable deck routes.
import 'dart:collection';
import 'models.dart';

class Pathfinding {
  const Pathfinding._();

  static TestResult evaluate(Level level, List<Beam> beams) {
    final start = level.startAnchorId;
    final end = level.endAnchorId;
    final budget = level.budget;
    final total = beams.fold<int>(0, (sum, b) => sum + b.cost);
    final within = total <= budget;

    final parent = _roadParents(start, _roadLinks(level, beams));
    final continuous = end == start || parent.containsKey(end);

    final anchorIds = ListQueue<String>();
    final beamIds = ListQueue<String>();
    if (continuous) {
      var current = end;
      anchorIds.addFirst(current);
      while (current != start) {
        final pair = parent[current];
        if (pair == null) break;
        beamIds.addFirst(pair.$2);
        current = pair.$1;
        anchorIds.addFirst(current);
      }
    }

    final floating = _floatingStructure(level, beams);
    final canRun = parent.isNotEmpty && within && !floating;
    // Nêu đủ MỌI điều kiện chưa đạt (không chỉ điều kiện đầu tiên).
    final reasons = <String>[
      if (!within) 'Vượt ngân sách \$${total - budget}.',
      if (!continuous)
        parent.isEmpty
            ? 'Đặt mặt đường từ bờ xuất phát.'
            : 'Mặt đường chưa nối liền hai bờ.',
      if (floating) 'Kết cấu chưa tới bờ.',
    ];

    return TestResult(
      passed: continuous && canRun,
      isContinuous: continuous,
      isWithinBudget: within,
      totalCost: total,
      remainingBudget: budget - total,
      pathAnchorIds: anchorIds.toList(),
      pathBeamIds: beamIds.toList(),
      unmetReason: reasons.isEmpty ? null : reasons.join(' '),
      canRun: canRun,
      deadEndAnchorIds: continuous ? const [] : deadEnds(level, beams),
      isAnchored: !floating,
      partialBeamIds: continuous ? const [] : partialRoad(level, beams),
    );
  }

  /// Thanh mặt đường đã nối được từ bờ xuất phát (phần mặt đường "còn sống").
  static List<String> partialRoad(Level level, List<Beam> beams) {
    final parents = _roadParents(
      level.startAnchorId,
      _roadLinks(level, beams),
    );
    final reached = {level.startAnchorId, ...parents.keys};
    return [
      for (final b in beams)
        if (b.material.isRoadSurface &&
            reached.contains(b.fromId) &&
            reached.contains(b.toId))
          b.id,
    ];
  }

  /// Đầu mút cụt của mặt đường đi ra từ bờ xuất phát (chưa tới bờ kia): neo
  /// với đúng một thanh mặt đường nối vào. Dùng để tô đỏ chỗ đứt.
  static List<String> deadEnds(Level level, List<Beam> beams) {
    final links = _roadLinks(level, beams);
    final parents = _roadParents(level.startAnchorId, links);
    final out = <String>[];
    for (final id in parents.keys) {
      if (id == level.endAnchorId) continue;
      if ((links[id]?.length ?? 0) == 1) out.add(id);
    }
    // Bờ xuất phát không có mặt đường nào: chính bờ đó là chỗ đứt.
    if (parents.isEmpty) out.add(level.startAnchorId);
    return out;
  }

  static double? launchTipX(Level level, List<Beam> beams) {
    final links = _roadLinks(level, beams);
    final parents = _roadParents(level.startAnchorId, links);
    if (parents.containsKey(level.endAnchorId)) return null;
    final anchors = {for (final a in level.anchors) a.id: a};
    double? best;
    for (final id in parents.keys) {
      final tip = anchors[id];
      final adj = links[id];
      if (tip == null || adj == null || adj.length != 1) continue;
      final incoming = anchors[adj.single.$1];
      if (incoming == null) continue;
      if (tip.x > incoming.x &&
          incoming.y - tip.y >= 0.2 * (tip.x - incoming.x)) {
        if (best == null || tip.x > best) best = tip.x;
      }
    }
    return best;
  }

  static Map<String, List<(String, String)>> _roadLinks(
    Level level,
    List<Beam> beams,
  ) {
    final links = <String, List<(String, String)>>{
      for (final a in level.anchors) a.id: <(String, String)>[],
    };
    for (final beam in beams) {
      if (!beam.material.isRoadSurface) continue;
      final from = links[beam.fromId];
      final to = links[beam.toId];
      if (from == null || to == null) continue;
      from.add((beam.toId, beam.id));
      to.add((beam.fromId, beam.id));
    }
    return links;
  }

  static Map<String, (String, String)> _roadParents(
    String start,
    Map<String, List<(String, String)>> links,
  ) {
    final queue = ListQueue<String>()..add(start);
    final parents = <String, (String, String)>{};
    while (queue.isNotEmpty) {
      final current = queue.removeFirst();
      for (final (next, beamId)
          in links[current] ?? const <(String, String)>[]) {
        if (next == start || parents.containsKey(next)) continue;
        parents[next] = (current, beamId);
        queue.addLast(next);
      }
    }
    return parents;
  }

  static bool _floatingStructure(Level level, List<Beam> beams) {
    final links = <String, List<String>>{};
    for (final b in beams) {
      links.putIfAbsent(b.fromId, () => <String>[]).add(b.toId);
      links.putIfAbsent(b.toId, () => <String>[]).add(b.fromId);
    }
    final grounded = level.anchors
        .where((a) => a.isGround || a.isStart || a.isEnd)
        .map((a) => a.id);
    final reached = grounded.where(links.containsKey).toSet();
    final queue = ListQueue<String>.from(reached);
    while (queue.isNotEmpty) {
      final cur = queue.removeFirst();
      for (final next in links[cur] ?? const <String>[]) {
        if (reached.add(next)) queue.addLast(next);
      }
    }
    return beams.any(
      (b) =>
          !b.material.isRoadSurface &&
          (!reached.contains(b.fromId) || !reached.contains(b.toId)),
    );
  }
}
