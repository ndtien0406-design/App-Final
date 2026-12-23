// Rà soát luật xây (docs/logic-audit.md, mục 1): fuzz có hạt giống cố định trên
// cả 12 màn + các ca biên cố định. Nhanh (vài giây), không phụ thuộc UI.
@Tags(['fast'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';

import 'support/audit_rig.dart';

void main() {
  group('Chi phí thanh', () {
    test('giá thanh không phụ thuộc nhiễu dấu phẩy động ở đúng nửa đồng', () {
      // 2,375 ô cáp × 60 = 142,5 đồng. Hai cách tính toạ độ khác nhau 1 ulp
      // (con trỏ vs id `j_x_y`) từng ra 142 và 143.
      final lo = Geometry.beamCost(
        2.3749999999999996,
        100,
        BridgeMaterial.cable,
      );
      final hi = Geometry.beamCost(
        2.3750000000000004,
        100,
        BridgeMaterial.cable,
      );
      final mid = Geometry.beamCost(2.375, 100, BridgeMaterial.cable);
      expect([lo, mid, hi], everyElement(143));
      // Không làm đổi giá thường: 1,118 ô × 100 = 111,8.
      expect(Geometry.beamCost(1.118, 100, BridgeMaterial.road), 112);
      expect(Geometry.beamCost(1.114, 100, BridgeMaterial.road), 111);
    });

    test('mọi thanh trong lời giải mẫu có giá đúng bằng validate lại', () {
      for (final level in Levels.all) {
        final beams = level.presetEvidence!.successful;
        final full = Lattice.resolve(level, beams);
        final byId = {for (final a in full.anchors) a.id: a};
        for (var i = 0; i < beams.length; i++) {
          final b = beams[i];
          final chk = Geometry.validate(
            byId[b.fromId]!,
            byId[b.toId]!,
            [...beams.take(i), ...beams.skip(i + 1)],
            full,
            b.material,
          );
          expect(chk.allowed, isTrue, reason: '${level.name} ${b.id}');
          expect(chk.cost, b.cost, reason: '${level.name} ${b.id}');
        }
      }
    });
  });

  // Hai cấu hình: bản phát hành (neo tự do TẮT, chỉ bắt dính lưới) và cấu hình
  // cũ còn dùng cho test neo đất (neo tự do + bắt dính tự do BẬT).
  void suite(String label, {required bool legacy}) {
    final savedAnchoring = Terrain.freeAnchoring;
    final savedGrid = EditOps.gridOnly;
    group(label, () {
      setUp(() {
        Terrain.freeAnchoring = legacy;
        EditOps.gridOnly = !legacy;
      });
      tearDown(() {
        Terrain.freeAnchoring = savedAnchoring;
        EditOps.gridOnly = savedGrid;
      });
      group('Fuzz luật xây', () {
        for (final level in Levels.all) {
          test('Màn ${level.id}: bất biến sau mọi thao tác', () {
            final problems = <String>[];
            for (var seed = 1; seed <= 2; seed++) {
              final s = AuditSession(level, 7000 + level.id * 31 + seed);
              for (var i = 0; i < 450; i++) {
                final op = s.step();
                if (op == null) continue;
                if (op.startsWith('undo!')) {
                  problems.add('seed $seed #$i $op');
                  continue;
                }
                for (final v in auditInvariants(
                  level,
                  s.beams,
                  deep: i % 9 == 0,
                )) {
                  problems.add('seed $seed #$i sau "$op": $v');
                }
                if (problems.length > 5) break;
              }
              problems.addAll(s.anomalies.take(3));
              // Đã chạy đủ loại thao tác (không phải chỉ đặt thanh).
              expect(
                s.opCounts.keys.toSet().containsAll({'place', 'split', 'move'}),
                isTrue,
                reason: '${s.opCounts}',
              );
            }
            expect(problems, isEmpty);
          });
        }

        test(
          'hoàn tác/làm lại sau chia, đối xứng, đổi vật liệu về đúng thiết kế',
          () {
            final level = Levels.all[2]; // Màn 3 có đủ gỗ/cáp
            final s = AuditSession(level, 424242);
            final states = <List<Beam>>[const []];
            final ops = <bool Function()>[
              s.place,
              s.place,
              s.place,
              s.split,
              s.mirrorAll,
              s.changeMaterial,
              s.move,
              s.duplicate,
              s.delete,
            ];
            for (var i = 0; i < 600 && states.length < 60; i++) {
              final before = s.beams;
              if (ops[s.rnd.nextInt(ops.length)]() &&
                  !identical(before, s.beams)) {
                states.add(s.beams);
              }
            }
            expect(states.length, greaterThan(30));
            // Hoàn tác tới đáy rồi làm lại tới đỉnh: mỗi bước phải khớp trạng thái cũ.
            var cur = s.snapshot();
            for (var k = states.length - 2; k >= 0; k--) {
              final prev = s.history.undo(cur);
              expect(prev, isNotNull);
              expect(prev!.beams, states[k], reason: 'undo về bước $k');
              cur = prev;
            }
            for (var k = 1; k < states.length; k++) {
              final next = s.history.redo(cur);
              expect(next, isNotNull);
              expect(next!.beams, states[k], reason: 'redo tới bước $k');
              cur = next;
            }
          },
        );
      });

      group('Ca biên cố định', () {
        Anchor joint(Level l, double x, double y) => Lattice.joint(l, x, y);

        test('thanh đúng độ dài tối đa được, dài hơn một chút thì không', () {
          final level = Levels.all[2]; // gỗ tối đa 2,3
          final a = joint(level, 2.0, 1.0);
          final ok = joint(level, 4.3, 1.0);
          final over = joint(level, 4.35, 1.0);
          expect(
            Rules.validate(a, ok, const [], level, BridgeMaterial.wood).allowed,
            isTrue,
          );
          final r = Rules.validate(
            a,
            over,
            const [],
            level,
            BridgeMaterial.wood,
          );
          expect(r.allowed, isFalse);
          expect(r.errorCode, 'LENGTH_EXCEEDED');
          // Thanh quá ngắn (0,45 < 0,5).
          final s = Rules.validate(
            a,
            joint(level, 2.45, 1.0),
            const [],
            level,
            BridgeMaterial.wood,
          );
          expect(s.errorCode, 'LENGTH_TOO_SHORT');
        });

        test('thanh trùng, kể cả ngược chiều, bị từ chối', () {
          final level = Levels.all[2];
          final a = joint(level, 2.0, 1.0);
          final b = joint(level, 3.0, 1.0);
          final beam = Beam(
            id: 'x',
            fromId: a.id,
            toId: b.id,
            length: 1,
            cost: 80,
            material: BridgeMaterial.wood,
          );
          for (final (p, q) in [(a, b), (b, a)]) {
            for (final m in [BridgeMaterial.wood, BridgeMaterial.cable]) {
              expect(
                Rules.validate(p, q, [beam], level, m).errorCode,
                'DUPLICATE_BEAM',
              );
            }
          }
        });

        test('tối đa 6 neo đất, mỗi đầu thanh neo đất thu phụ phí', () {
          for (final level in Levels.all) {
            final placed = <Beam>[];
            final fee = Terrain.boltFee(level);
            final inner = joint(level, (level.gridWidth - 1) / 2.0, 0.5);
            var seen = <String>{};
            final area = Lattice.buildArea(level);
            for (var i = 0; i < 40; i++) {
              final y = area.top + (area.bottom - area.top) * i / 39;
              final sp = Terrain.nearest(
                level,
                area.left + 0.1,
                y,
                radius: 0.6,
              );
              if (sp == null) continue;
              final t = Terrain.anchorAt(sp.x, sp.y);
              final mid = joint(level, sp.x + 0.5, sp.y - 0.5);
              final chk = Rules.validate(
                t,
                mid,
                placed,
                level,
                BridgeMaterial.wood,
              );
              if (chk.allowed) {
                seen.add(t.id);
                expect(
                  chk.cost,
                  Geometry.beamCost(
                        chk.length,
                        level.unitRate,
                        BridgeMaterial.wood,
                      ) +
                      fee,
                  reason: level.name,
                );
                placed.add(
                  Beam(
                    id: 'b$i',
                    fromId: t.id,
                    toId: mid.id,
                    length: chk.length,
                    cost: chk.cost,
                    material: BridgeMaterial.wood,
                  ),
                );
              } else if (seen.length >= Terrain.maxAnchors) {
                expect(chk.errorCode, isNot('NONE'));
              }
            }
            expect(
              Terrain.usedAnchorIds(placed).length <= Terrain.maxAnchors,
              isTrue,
            );
            expect(inner.id, isNotEmpty);
          }
        });

        test(
          'quét mịn: mọi khớp "trong vùng xây" không nằm trong đất/vật cản',
          () {
            for (final level in Levels.all) {
              final area = Lattice.buildArea(level);
              for (var x = area.left - 0.5; x <= area.right + 0.5; x += 0.05) {
                for (
                  var y = area.top - 0.5;
                  y <= area.bottom + 0.5;
                  y += 0.05
                ) {
                  if (!Lattice.inArea(level, x, y)) continue;
                  expect(
                    Terrain.isInside(level, x, y),
                    isFalse,
                    reason: '${level.name} ($x,$y)',
                  );
                  for (final o in level.obstacles) {
                    final inside =
                        x > o.x + 0.05 &&
                        x < o.x + o.width - 0.05 &&
                        y > o.y + 0.05 &&
                        y < o.y + o.height - 0.05;
                    expect(inside, isFalse, reason: '${level.name} ($x,$y)');
                  }
                }
              }
            }
          },
        );

        test('neo đất sát mép không cho thanh chui vào đất', () {
          for (final level in Levels.all) {
            final area = Lattice.buildArea(level);
            final deck = Lattice.deck(level)!;
            // Thử mọi điểm neo đất mịn × mọi khớp lưới trong tầm 2,3 ô.
            final grid = [
              for (final p in Lattice.points(level)) joint(level, p.x, p.y),
            ];
            for (var i = 0; i < 60; i++) {
              final y = area.top + (area.bottom - area.top) * i / 59;
              for (final x in [deck.$1.x, deck.$2.x, area.left, area.right]) {
                final sp = Terrain.nearest(level, x, y, radius: 0.4);
                if (sp == null) continue;
                final t = Terrain.anchorAt(sp.x, sp.y);
                for (final g in grid) {
                  final chk = Rules.validate(
                    t,
                    g,
                    const [],
                    level,
                    BridgeMaterial.wood,
                  );
                  if (!chk.allowed) continue;
                  final full = Lattice.resolve(level, [
                    Beam(
                      id: 'p',
                      fromId: t.id,
                      toId: g.id,
                      length: chk.length,
                      cost: chk.cost,
                      material: BridgeMaterial.wood,
                    ),
                  ]);
                  expect(
                    auditInvariants(level, [
                      Beam(
                        id: 'p',
                        fromId: t.id,
                        toId: g.id,
                        length: chk.length,
                        cost: chk.cost,
                        material: BridgeMaterial.wood,
                      ),
                    ], deep: false),
                    isEmpty,
                    reason:
                        '${level.name} ${t.id}->${g.id} ${full.anchors.length}',
                  );
                }
              }
            }
          }
        });
      });
    });
  }

  suite('bản phát hành', legacy: false);
  suite('neo tự do bật', legacy: true);
}
