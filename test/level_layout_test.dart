// Kiểm toán BỐ TRÍ dữ liệu màn: làn tàu, trụ/đá, bờ, điểm neo, mốc sao.
// Các bất biến này bắt lỗi kiểu "tảng đá giữa sông trùng làn thuyền buồm"
// ngay ở dữ liệu (`lib/core/levels.dart`), không cần dựng cảnh.
@Tags(['fast'])
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/terrain_gen.dart';

/// Nửa bề rộng chỗ tàu cần dọc theo x (thân tàu + sóng), tính theo ô.
const double _shipHalf = 0.9;

/// Cột trụ vẽ ở cảnh rộng ±0.56 đơn vị cảnh (~0.32 ô); cộng nửa tàu.
const double _columnGap = _shipHalf + 0.35;

/// Mặt cầu cần nâng được tối đa chừng này (ô) khi có thủy lực.
const double _maxLift = 0.8;

Anchor _a(Level l, String id) => l.anchors.firstWhere((a) => a.id == id);

double _deckGy(Level l, double x) {
  final s = _a(l, l.startAnchorId);
  final e = _a(l, l.endAnchorId);
  final t = ((x - s.x) / (e.x - s.x)).clamp(0.0, 1.0);
  return s.y + (e.y - s.y) * t;
}

/// Độ cao mặt nước thấy được trong cảnh, đổi về toạ độ ô.
double _waterGy(Level l) {
  final g = SceneGrid(l);
  final s = _a(l, l.startAnchorId);
  final e = _a(l, l.endAnchorId);
  final midY = (s.y + e.y) / 2;
  return midY - g.waterY / SceneGrid.tile;
}

bool _overlapX(double a0, double a1, double b0, double b1) =>
    a0 < b1 && b0 < a1;

void main() {
  for (final level in Levels.all) {
    group('Layout ${level.name}', () {
      final s = _a(level, level.startAnchorId);
      final e = _a(level, level.endAnchorId);
      final boat = level.boatChallenge?.enabled == true
          ? level.boatChallenge
          : null;

      test('banksAndAnchorsAreSane', () {
        expect(
          s.x,
          lessThan(e.x - 2.0),
          reason: 'nhịp quá ngắn / bờ chồng nhau',
        );
        expect(s.isStart && s.isGround, isTrue);
        expect(e.isEnd && e.isGround, isTrue);
        expect((e.y - s.y).abs(), lessThanOrEqualTo(1.5));
        final ids = <String>{};
        for (final a in level.anchors) {
          expect(ids.add(a.id), isTrue, reason: 'trùng id ${a.id}');
          expect(a.isGround || a.isStart || a.isEnd, isTrue, reason: a.id);
          expect(
            a.x,
            inInclusiveRange(-0.01, level.gridWidth - 1 + 0.01),
            reason: '${a.id} ngoài lưới',
          );
          expect(
            a.y,
            inInclusiveRange(-0.01, level.gridHeight - 0.5),
            reason: '${a.id} ngoài lưới',
          );
        }
        for (var i = 0; i < level.anchors.length; i++) {
          for (var j = i + 1; j < level.anchors.length; j++) {
            final p = level.anchors[i];
            final q = level.anchors[j];
            expect(
              hypot2d(p.x - q.x, p.y - q.y),
              greaterThan(0.2),
              reason: '${p.id} chồng ${q.id}',
            );
          }
        }
      });

      test('obstaclesStayInTheGapBelowTheDeckAndOffAnchors', () {
        const kinds = {'water', 'abyss', 'rock'};
        final waterGy = _waterGy(level);
        for (final o in level.obstacles) {
          expect(kinds.contains(o.type), isTrue, reason: o.id);
          expect(o.width, greaterThan(0.3), reason: o.id);
          expect(o.height, greaterThan(0.3), reason: o.id);
          expect(o.x, greaterThanOrEqualTo(s.x), reason: '${o.id} lấn bờ trái');
          expect(
            o.x + o.width,
            lessThanOrEqualTo(e.x),
            reason: '${o.id} lấn bờ phải',
          );
          final deckHere = math.max(
            _deckGy(level, o.x),
            _deckGy(level, o.x + o.width),
          );
          expect(
            o.y,
            greaterThanOrEqualTo(deckHere + 0.3),
            reason: '${o.id} chạm mặt cầu',
          );
          for (final a in level.anchors) {
            final inside =
                a.x > o.x + 0.05 &&
                a.x < o.x + o.width - 0.05 &&
                a.y > o.y + 0.05 &&
                a.y < o.y + o.height - 0.05;
            expect(inside, isFalse, reason: 'neo ${a.id} nằm trong ${o.id}');
          }
          if (o.type != 'rock') {
            // Nước/vực phải có đáy: mặt trên không thấp hơn mặt nước thấy được
            // quá xa (khối "lơ lửng" dưới nước không có nghĩa).
            expect(o.y, lessThanOrEqualTo(waterGy + 0.6), reason: o.id);
          }
        }
        // Khối đá không đè nhau.
        final rocks = level.obstacles.where((o) => o.type == 'rock').toList();
        for (var i = 0; i < rocks.length; i++) {
          for (var j = i + 1; j < rocks.length; j++) {
            expect(
              _overlapX(
                rocks[i].x,
                rocks[i].x + rocks[i].width,
                rocks[j].x,
                rocks[j].x + rocks[j].width,
              ),
              isFalse,
              reason: 'đá ${rocks[i].id} đè ${rocks[j].id}',
            );
          }
        }
      });

      test('vehicleStartsOnItsOwnBank', () {
        final x = s.x - level.vehicleStartDistance;
        expect(x, lessThan(s.x));
        expect(level.vehicleStartElevation, inInclusiveRange(0.0, 1.5));
        final d = level.dirtApproach;
        if (d != null) {
          expect(d.drop, lessThanOrEqualTo(1.5));
          expect(d.run, greaterThan(0.5));
        }
        // Mọi xe/ vật nặng đều có khối lượng dương và tốc độ hợp lý.
        final v = level.testVehicle;
        expect(v.weight, greaterThan(0.1));
        expect(v.speed, inInclusiveRange(0.2, 0.8));
      });

      test('starCheckpointsLieOnTheDeck', () {
        for (final c in level.starCheckpoints) {
          expect(c.x, inInclusiveRange(s.x, e.x), reason: c.id);
          expect(
            (c.y - _deckGy(level, c.x)).abs(),
            lessThanOrEqualTo(0.75),
            reason: '${c.id} xa mặt cầu',
          );
          for (final o in level.obstacles) {
            final inside =
                c.x > o.x &&
                c.x < o.x + o.width &&
                c.y > o.y &&
                c.y < o.y + o.height;
            expect(inside, isFalse, reason: '${c.id} nằm trong ${o.id}');
          }
        }
      });

      if (boat == null) return;

      test('boatLaneIsFreeOfRocksAndPiers', () {
        final lo = boat.x - _shipHalf;
        final hi = boat.x + _shipHalf;
        expect(boat.x, greaterThan(s.x + 1.0), reason: 'làn sát bờ trái');
        expect(boat.x, lessThan(e.x - 1.0), reason: 'làn sát bờ phải');
        for (final o in level.obstacles) {
          expect(
            _overlapX(lo, hi, o.x, o.x + o.width) && o.type == 'rock',
            isFalse,
            reason: 'đá ${o.id} nằm trên làn tàu x=${boat.x}',
          );
        }
        // Trụ/neo đất dưới mặt cầu giữa hai bờ được vẽ thành cột đá.
        for (final a in level.anchors) {
          if (!a.isGround || a.x <= s.x || a.x >= e.x) continue;
          final below = a.y >= _deckGy(level, a.x) - 0.1;
          if (!below) continue;
          expect(
            (a.x - boat.x).abs(),
            greaterThanOrEqualTo(_columnGap),
            reason: 'trụ ${a.id} nằm trên làn tàu x=${boat.x}',
          );
        }
      });

      test('sceneColumnsAndRocksStayOffTheShipLane', () {
        final g = SceneGrid(level);
        final laneX = g.x(boat.x);
        // Khoảng cách tối thiểu (đơn vị cảnh): nửa tàu ~0.75 + nửa cột 0.56.
        for (final c in supportColumns(g)) {
          expect(
            (g.x(c.x) - laneX).abs(),
            greaterThanOrEqualTo(1.3),
            reason: 'cột ${c.id} đè làn tàu',
          );
        }
        for (final o in level.obstacles.where((o) => o.type == 'rock')) {
          final x0 = g.x(o.x);
          final x1 = g.x(o.x + o.width);
          expect(
            laneX + 0.75 <= x0 || laneX - 0.75 >= x1,
            isTrue,
            reason: 'đá ${o.id} đè làn tàu',
          );
        }
      });

      test('boatCanActuallyPassUnderAValidSpan', () {
        final deck = _deckGy(level, boat.x);
        final waterGy = _waterGy(level);
        // Cột buồm có chỗ trên mặt nước.
        expect(
          waterGy - boat.minClearanceY,
          greaterThanOrEqualTo(1.0),
          reason: 'mặt nước quá sát khoảng thông thuyền',
        );
        if (level.allowedMaterials.contains(BridgeMaterial.hydraulic)) {
          // Cầu nâng: nâng được ≤ _maxLift, khớp tách đúng làn tàu.
          expect(
            deck - boat.minClearanceY,
            inInclusiveRange(0.0, _maxLift),
            reason: 'mặt cầu không nâng nổi tới khoảng thông thuyền',
          );
          expect(
            level.splitJoints.any((id) {
              final p = Lattice.parse(id);
              return p != null && (p.x - boat.x).abs() < 0.05;
            }),
            isTrue,
            reason: 'thiếu khớp tách đúng làn tàu',
          );
        } else {
          // Không có thủy lực: mặt cầu phải nằm trên đỉnh cột buồm.
          expect(
            deck,
            lessThanOrEqualTo(boat.minClearanceY),
            reason: 'mặt cầu chắn làn tàu',
          );
        }
        // Lời giải mẫu không chạm tàu.
        final sim = Simulation(level, level.presetEvidence!.successful);
        var i = 0;
        while (!sim.reachedEnd && !sim.failed && i++ < 100) {
          sim.step(0.25);
        }
        expect(sim.boatCollided, isFalse);
      });
    });
  }
}
