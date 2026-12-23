@Tags(['fast'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';

final Level _base = Levels.all[0].copyWith(
  allowedMaterials: BridgeMaterial.values,
);

int _seq = 0;
String _id() => 't${_seq++}';

Anchor _at(Level level, double x, double y) => Lattice.joint(level, x, y);

/// Dựng thanh bằng đúng luật hiện có (ném lỗi nếu bị từ chối).
List<Beam> _add(
  Level level,
  List<Beam> beams,
  Anchor a,
  Anchor b,
  BridgeMaterial m,
) {
  final full = Lattice.resolve(level, [
    ...beams,
    Beam(id: 'x', fromId: a.id, toId: b.id, length: 1, cost: 0),
  ]);
  final chk = Rules.validate(a, b, beams, full, m);
  expect(chk.allowed, isTrue, reason: '${a.id}->${b.id} ${chk.reason}');
  return [
    ...beams,
    Beam(
      id: _id(),
      fromId: a.id,
      toId: b.id,
      length: chk.length,
      cost: chk.cost,
      material: m,
    ),
  ];
}

Level _work(List<Beam> beams) => Lattice.sync(_base, beams);

void main() {
  final start = _base.anchors.firstWhere((a) => a.id == _base.startAnchorId);

  group('snap tự do (EditOps.gridOnly = false)', () {
    setUp(() => EditOps.gridOnly = false);
    tearDown(() => EditOps.gridOnly = true);

    test('khớp có sẵn thắng điểm lưới và điểm tự do', () {
      final r = EditOps.snap(_base, const [], 0.12, 2.1, radius: 0.45);
      expect(r.kind, SnapKind.joint);
      expect(r.anchor.id, start.id);
    });

    test('góc 30° và độ dài tròn từ điểm gốc', () {
      final r = EditOps.snap(
        _base,
        const [],
        1.3,
        1.27,
        from: start,
        radius: 0.45,
      );
      expect(r.kind, SnapKind.angle);
      expect(r.angleDeg, closeTo(30, 0.6));
      expect(r.lengthSnapped, isTrue);
      expect(r.length, closeTo(1.5, 0.02));
      expect(r.label, contains('30°'));
      expect(r.guides.any((g) => g.style == SnapGuideStyle.ray), isTrue);
    });

    test(
      'ngón tay nằm trên điểm lưới thì bắt điểm lưới, không kéo sang góc khác',
      () {
        final r = EditOps.snap(
          _base,
          const [],
          1.03,
          1.04,
          from: start,
          radius: 0.45,
        );
        expect(r.kind, SnapKind.grid);
        expect(r.anchor.id, Lattice.id(1.0, 1.0));
      },
    );

    test('đường ngang 0° và vuông góc với thanh liên quan', () {
      final r = EditOps.snap(
        _base,
        const [],
        1.5,
        2.08,
        from: start,
        radius: 0.45,
      );
      expect(r.angleDeg, closeTo(0, 0.5));
      expect(r.y, closeTo(2.0, 1e-6));

      final beams = _add(
        _base,
        const [],
        start,
        _at(_base, 1.0, 1.0),
        BridgeMaterial.wood,
      );
      final lvl = _work(beams);
      // thanh dốc 45° lên; kéo vuông góc với nó từ start sẽ ra hướng 135°.
      final r2 = EditOps.snap(lvl, beams, 0.5, 2.5, from: start, radius: 0.4);
      expect(r2.perpendicular || r2.kind != SnapKind.free, isTrue);
    });

    test('trung điểm và giao thanh', () {
      var beams = <Beam>[];
      final a = _at(_base, 1.0, 2.0);
      final b = _at(_base, 2.0, 2.0);
      beams = _add(_base, beams, a, b, BridgeMaterial.road);
      final c = _at(_base, 1.0, 1.0);
      final d = _at(_base, 2.0, 3.0);
      beams = _add(_base, beams, c, d, BridgeMaterial.wood);
      final lvl = _work(beams);
      final mid = EditOps.snap(lvl, beams, 1.52, 2.03, radius: 0.35);
      expect(mid.kind, SnapKind.midpoint);
      expect(mid.x, closeTo(1.5, 1e-9));
      expect(mid.beamId, beams.first.id);

      final cross = EditOps.snap(lvl, beams, 1.5, 2.0, radius: 0.35);
      // (1.5,2) là cả trung điểm lẫn giao điểm: phải bắt được một trong hai.
      expect(
        cross.kind == SnapKind.midpoint || cross.kind == SnapKind.intersection,
        isTrue,
      );
    });

    test('đặt tự do làm tròn 0,05 và thẳng hàng với khớp khác', () {
      final r = EditOps.snap(
        _base,
        const [],
        2.27,
        1.13,
        radius: 0.1,
        grid: false,
      );
      expect(r.kind, SnapKind.free);
      expect(r.x, closeTo(2.25, 1e-9));
      expect(r.y, closeTo(1.15, 1e-9));
      final al = EditOps.snap(
        _base,
        const [],
        0.03,
        1.2,
        radius: 0.3,
        grid: false,
      );
      expect(al.kind, SnapKind.align);
      expect(al.x, closeTo(0.0, 1e-9));
    });

    test('trục đối xứng hút điểm lại gần', () {
      final axis = EditOps.axis(_base);
      expect(axis, 2.0);
      final r = EditOps.snap(
        _base,
        const [],
        axis + 0.08,
        1.3,
        radius: 0.3,
        grid: false,
        axisX: axis,
      );
      expect(r.x, closeTo(axis, 1e-9));
    });
  });

  group('snap chỉ lưới + neo cố định (mặc định)', () {
    test('mặc định: chỉ-lưới bật, neo đất tự do tắt', () {
      expect(EditOps.gridOnly, isTrue);
      expect(Terrain.freeAnchoring, isFalse);
    });

    test('ngón tay giữa hai nút vẫn bị kéo về một nút lưới', () {
      // (1.2, 1.3) cách nút (1.0, 1.5) và (1.5, 1.5)... luôn ghim vào nút gần nhất.
      final r = EditOps.snap(_base, const [], 1.2, 1.3, radius: 0.45);
      expect(r.x, closeTo(1.0, 1e-9));
      expect(r.y, closeTo(1.5, 1e-9));
      expect(r.kind, SnapKind.grid);
      final r2 = EditOps.snap(_base, const [], 1.3, 1.3, radius: 0.45);
      expect(r2.x, closeTo(1.5, 1e-9));
    });

    test('neo cố định thắng nút lưới gần đó', () {
      final r = EditOps.snap(_base, const [], 0.12, 2.1, radius: 0.45);
      expect(r.kind, SnapKind.joint);
      expect(r.anchor.id, start.id);
    });

    test('không còn trung điểm, góc tròn, thẳng hàng, điểm tự do', () {
      final m = _add(_base, const [], start, _at(_base, 2.0, 2.0), BridgeMaterial.wood);
      final r = EditOps.snap(_base, m, 1.03, 1.97, radius: 0.45, from: start);
      expect(r.kind, isNot(SnapKind.midpoint));
      expect(r.kind, isNot(SnapKind.angle));
      expect(r.kind, isNot(SnapKind.align));
      expect(r.kind, isNot(SnapKind.free));
      expect(r.x, closeTo(1.0, 1e-9));
    });

    test('ngẫu nhiên: kết quả luôn là nút lưới hoặc neo/khớp có sẵn', () {
      final nodes = {
        for (final p in Lattice.points(_base)) (p.x, p.y),
        for (final a in _base.anchors) (a.x, a.y),
      };
      var seed = 12345;
      double rnd() {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        return seed / 0x7fffffff;
      }

      final area = Lattice.buildArea(_base);
      for (var i = 0; i < 600; i++) {
        final x = area.left - 0.4 + rnd() * (area.right - area.left + 0.8);
        final y = area.top - 0.4 + rnd() * (area.bottom - area.top + 0.8);
        final r = EditOps.snap(_base, const [], x, y, radius: 0.3 + rnd() * 0.3);
        final onNode = nodes.any(
          (n) => (n.$1 - r.x).abs() < 1e-6 && (n.$2 - r.y).abs() < 1e-6,
        );
        final onSteppedGrid =
            ((r.x / Lattice.step).round() * Lattice.step - r.x).abs() < 1e-6 &&
            ((r.y / Lattice.step).round() * Lattice.step - r.y).abs() < 1e-6;
        expect(
          onNode || onSteppedGrid,
          isTrue,
          reason: '($x,$y) -> (${r.x},${r.y}) ${r.kind}',
        );
      }
    });
  });

  group('thao tác', () {
    late List<Beam> beams;
    late Anchor a, b, c;
    setUp(() {
      a = _at(_base, 1.0, 2.0);
      b = _at(_base, 2.0, 2.0);
      c = _at(_base, 1.5, 1.0);
      beams = <Beam>[];
      beams = _add(_base, beams, start, a, BridgeMaterial.road);
      beams = _add(_base, beams, a, b, BridgeMaterial.road);
      beams = _add(_base, beams, a, c, BridgeMaterial.wood);
      beams = _add(_base, beams, b, c, BridgeMaterial.wood);
    });

    test('chia đôi thanh giữ vật liệu và thêm khớp', () {
      final target = beams[1];
      final r = EditOps.splitBeam(
        _work(beams),
        beams,
        target.id,
        1.5,
        2.0,
        _id,
      );
      expect(r.ok, isTrue, reason: r.reason);
      expect(r.beams.length, beams.length + 1);
      expect(r.added.every((e) => e.material == target.material), isTrue);
      final lenSum = r.added.fold<double>(0, (s, e) => s + e.length);
      expect(lenSum, closeTo(target.length, 1e-6));
      expect(r.beams.any((e) => e.id == target.id), isFalse);
      // kéo điểm giữa lệch xuống: vẫn hợp lệ
      final bent = EditOps.splitBeam(
        _work(beams),
        beams,
        target.id,
        1.5,
        2.4,
        _id,
      );
      expect(bent.ok, isTrue, reason: bent.reason);
    });

    test('chia đôi tại đầu thanh bị từ chối', () {
      final r = EditOps.splitBeam(
        _work(beams),
        beams,
        beams[1].id,
        1.0,
        2.0,
        _id,
      );
      expect(r.ok, isFalse);
    });

    test('dời khớp: co giãn thanh theo khớp, id mới, báo vi phạm', () {
      final lvl = _work(beams);
      final ok = EditOps.moveJoints(lvl, beams, {c.id: (1.5, 0.5)});
      expect(ok.ok, isTrue, reason: ok.firstReason);
      expect(ok.idMap[c.id], Lattice.id(1.5, 0.5));
      expect(ok.beams.length, beams.length);
      final moved = ok.beams.where(
        (e) =>
            e.fromId == Lattice.id(1.5, 0.5) || e.toId == Lattice.id(1.5, 0.5),
      );
      expect(moved.length, 2);
      expect(ok.costDelta, isNot(0));

      // xa quá: vượt độ dài tối đa của gỗ => vi phạm, vẫn trả về bản xem trước.
      final far = EditOps.moveJoints(lvl, beams, {c.id: (1.5, -1.0)});
      expect(far.ok, isFalse);
      expect(far.violations, isNotEmpty);
      expect(far.firstReason, isNotNull);
      // không đụng neo cố định
      final fixed = EditOps.moveJoints(lvl, beams, {start.id: (0.0, 1.0)});
      expect(fixed.idMap, isEmpty);
    });

    test('dời nhiều khớp cùng lúc giữ hình', () {
      final lvl = _work(beams);
      final r = EditOps.moveJoints(lvl, beams, {
        b.id: (2.0, 2.5),
        c.id: (1.5, 1.5),
      });
      expect(r.idMap.length, 2);
      expect(r.beams.length, beams.length);
    });

    test('đối xứng qua trục giữa', () {
      final full = _work(beams);
      final m = EditOps.mirrorBeam(full, beams, beams[1], _id);
      // a(1,2) - b(2,2): b nằm trên trục (x=2), a phản chiếu thành (3,2)
      expect(m, isNotNull);
      expect(m!.fromId, Lattice.id(3.0, 2.0));
      expect(m.toId, b.id);
      expect(m.material, BridgeMaterial.road);
      final withMirror = [...beams, m];
      final found = EditOps.findMirror(_work(withMirror), withMirror, beams[1]);
      expect(found?.id, m.id);
      // thanh nằm trên trục không có bản đối xứng
      final onAxis = _at(_base, 2.0, 1.0);
      final nb = Beam(
        id: 'ax',
        fromId: b.id,
        toId: onAxis.id,
        length: 1,
        cost: 80,
        material: BridgeMaterial.wood,
      );
      expect(
        EditOps.mirrorBeam(_work([...beams, nb]), [...beams, nb], nb, _id),
        isNull,
      );
    });

    test('nhân đôi đoạn sang bên phải', () {
      final ids = {beams[1].id, beams[2].id};
      final r = EditOps.duplicate(_work(beams), beams, ids, 1.0, 0.0, _id);
      expect(r.ok, isTrue, reason: r.reason);
      expect(r.added.length, greaterThanOrEqualTo(1));
      expect(r.beams.length, beams.length + r.added.length);
      final fail = EditOps.duplicate(_work(beams), beams, ids, 40.0, 0.0, _id);
      expect(fail.ok, isFalse);
    });

    test('đổi vật liệu hàng loạt kiểm lại luật', () {
      final woods = {beams[2].id, beams[3].id};
      final r = EditOps.changeMaterial(
        _work(beams),
        beams,
        woods,
        BridgeMaterial.steel,
      );
      expect(r.ok, isTrue);
      expect(r.changed.length, 2);
      expect(
        r.changed.every((e) => e.material == BridgeMaterial.steel),
        isTrue,
      );
      expect(r.changed.first.cost, isNot(beams[2].cost));
      final locked = _base.copyWith(
        allowedMaterials: const [BridgeMaterial.road],
      );
      final bad = EditOps.changeMaterial(
        locked,
        beams,
        woods,
        BridgeMaterial.steel,
      );
      expect(bad.ok, isFalse);
    });

    test('chống chéo cho ô vuông chưa ổn định', () {
      // ô: start(0,2) - a(1,2) - a2(1,1) - s2(0,1)? dùng 4 khớp tự do.
      final p1 = _at(_base, 1.0, 1.0);
      final p2 = _at(_base, 2.0, 1.0);
      final p3 = _at(_base, 2.0, 2.0);
      final p4 = _at(_base, 1.0, 2.0);
      var sq = <Beam>[];
      sq = _add(_base, sq, p1, p2, BridgeMaterial.wood);
      sq = _add(_base, sq, p2, p3, BridgeMaterial.wood);
      sq = _add(_base, sq, p3, p4, BridgeMaterial.wood);
      sq = _add(_base, sq, p4, p1, BridgeMaterial.wood);
      final lvl = _work(sq);
      expect(EditOps.unbracedCount(lvl, sq), 1);
      final s = EditOps.suggestBraces(lvl, sq, BridgeMaterial.wood, _id);
      expect(s.length, 1);
      expect(s.first.quad.toSet(), {p1.id, p2.id, p3.id, p4.id});
      final withBrace = [...sq, s.first.beam];
      expect(EditOps.unbracedCount(_work(withBrace), withBrace), 0);
      expect(
        EditOps.suggestBraces(
          _work(withBrace),
          withBrace,
          BridgeMaterial.wood,
          _id,
        ),
        isEmpty,
      );
    });

    test('vuốt qua thanh để xóa', () {
      final lvl = _work(beams);
      final hit = EditOps.beamsCrossedBy(lvl, beams, 1.5, 1.6, 1.5, 2.6);
      expect(hit.contains(beams[1].id), isTrue); // a-b nằm ngang y=2
      final none = EditOps.beamsCrossedBy(lvl, beams, 3.0, 0.0, 3.0, 1.0);
      expect(none, isEmpty);
    });

    test('phân tích điểm yếu chạy được và có giá trị hợp lệ', () {
      final s = EditOps.stress(_work(beams), beams);
      expect(s.length, beams.length);
      expect(s.values.every((v) => v >= 0 && v <= 1.2), isTrue);
      final weakest = EditOps.weakest(s, over: 0.0);
      expect(weakest.length, beams.length);
    });

    test('hoàn tác / làm lại nhiều bước', () {
      final history = History();
      var cur = Design(const [], _base.anchors);
      final states = <Design>[cur];
      for (var i = 0; i < beams.length; i++) {
        history.push(cur);
        cur = Design(
          beams.sublist(0, i + 1),
          _work(beams.sublist(0, i + 1)).anchors,
        );
        states.add(cur);
      }
      for (var i = states.length - 2; i >= 0; i--) {
        final back = history.undo(cur);
        expect(back, equals(states[i]));
        cur = back!;
      }
      expect(history.canUndo, isFalse);
      for (var i = 1; i < states.length; i++) {
        final fwd = history.redo(cur);
        expect(fwd, equals(states[i]));
        cur = fwd!;
      }
      expect(history.canRedo, isFalse);
    });
  });
}
