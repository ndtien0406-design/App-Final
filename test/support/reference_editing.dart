// Bản gốc (chưa tối ưu) của suggestBraces / unbracedCount, giữ lại làm chuẩn
// để kiểm tra bản tối ưu cho CÙNG kết quả trên các thiết kế ngẫu nhiên.
import 'package:xuong_cau_flutter/core/api.dart';

class ReferenceEditing {
  const ReferenceEditing._();

  static List<BraceSuggestion> suggestBraces(
    Level level,
    List<Beam> beams,
    BridgeMaterial material,
    BeamIdFactory newId,
  ) {
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    final adj = <String, Set<String>>{};
    for (final b in beams) {
      adj.putIfAbsent(b.fromId, () => <String>{}).add(b.toId);
      adj.putIfAbsent(b.toId, () => <String>{}).add(b.fromId);
    }
    bool linked(String p, String q) => adj[p]?.contains(q) ?? false;

    final seen = <String>{};
    final out = <BraceSuggestion>[];
    final working = [...beams];
    final keys = adj.keys.toList()..sort();
    for (final a in keys) {
      for (final b in adj[a]!.toList()..sort()) {
        for (final c in adj[b]!.toList()..sort()) {
          if (c == a) continue;
          for (final d in adj[c]!.toList()..sort()) {
            if (d == a || d == b) continue;
            if (!linked(d, a)) continue;
            final key = ([a, b, c, d]..sort()).join('|');
            if (!seen.add(key)) continue;
            final pa = byId[a], pb = byId[b], pc = byId[c], pd = byId[d];
            if (pa == null || pb == null || pc == null || pd == null) continue;
            if (linked(a, c) || linked(b, d)) continue;
            final freeCount = [pa, pb, pc, pd].where(Lattice.isFree).length;
            if (freeCount < 2) continue;
            if (_area(pa, pb, pc, pd) < 0.2) continue;
            Beam? best;
            for (final (u, v) in [(pa, pc), (pb, pd)]) {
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
              out.add(BraceSuggestion([a, b, c, d], best));
              working.add(best);
              adj.putIfAbsent(best.fromId, () => <String>{}).add(best.toId);
              adj.putIfAbsent(best.toId, () => <String>{}).add(best.fromId);
            }
          }
        }
      }
    }
    out.sort((p, q) => p.beam.cost.compareTo(q.beam.cost));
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
  static int unbracedCount(Level level, List<Beam> beams) {
    var n = 0;
    final adj = <String, Set<String>>{};
    for (final b in beams) {
      adj.putIfAbsent(b.fromId, () => <String>{}).add(b.toId);
      adj.putIfAbsent(b.toId, () => <String>{}).add(b.fromId);
    }
    final full = Lattice.resolve(level, beams);
    final byId = {for (final a in full.anchors) a.id: a};
    final seen = <String>{};
    bool linked(String p, String q) => adj[p]?.contains(q) ?? false;
    for (final a in adj.keys) {
      for (final b in adj[a]!) {
        for (final c in adj[b]!) {
          if (c == a) continue;
          for (final d in adj[c]!) {
            if (d == a || d == b || !linked(d, a)) continue;
            if (linked(a, c) || linked(b, d)) continue;
            final key = ([a, b, c, d]..sort()).join('|');
            if (!seen.add(key)) continue;
            final pts = [byId[a], byId[b], byId[c], byId[d]];
            if (pts.any((p) => p == null)) continue;
            if (pts.where((p) => Lattice.isFree(p!)).length < 2) continue;
            if (_area(pts[0]!, pts[1]!, pts[2]!, pts[3]!) < 0.2) continue;
            n++;
          }
        }
      }
    }
    return n;
  }


}
