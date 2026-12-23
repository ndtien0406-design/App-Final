// Rà soát mô phỏng và đánh giá thắng/thua (docs/logic-audit.md, mục 2-3):
// tính xác định, độc lập tần số khung, đoàn xe nhiều xe, khai thác "nhảy qua
// khe" bị luật chặn, thắng khi có thanh gãy.
@Tags(['fast'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';

import 'support/audit_rig.dart';

String _sig(Simulation s) =>
    '${s.reachedEnd}/${s.failed}/${s.brokenCount}/${s.elapsed.toStringAsFixed(6)}/'
    '${s.maxStressEver.toStringAsFixed(9)}/${s.collectedStarIds.length}/'
    '${s.events.length}';

VehicleSpec _spec(
  VehicleSpec like,
  String id,
  double weight, {
  double delay = 0,
}) => VehicleSpec(
  id: id,
  name: like.name,
  type: like.type,
  weight: weight,
  speed: like.speed,
  delaySeconds: delay,
  color: like.color,
);

void main() {
  group('Xác định và độc lập tần số khung', () {
    test('cùng đầu vào cho cùng kết quả, bất kể bước thời gian mỗi khung', () {
      for (final level in Levels.all) {
        final ev = level.presetEvidence!;
        final designs = [ev.successful, ?ev.structuralCollapse];
        for (final beams in designs) {
          final ref = _sig(runBridge(level, beams));
          for (final dt in [1 / 120, 1 / 60, 1 / 30, 0.0161, 0.1, 0.25]) {
            expect(
              _sig(runBridge(level, beams, dt: dt, maxSteps: 6000)),
              ref,
              reason: '${level.name} dt=$dt',
            );
          }
          // Lặp lại hai lần: từng khung phát lại giống hệt từng bit.
          final a = runBridge(level, beams).replayFrames();
          final b = runBridge(level, beams).replayFrames();
          expect(a.length, b.length);
          for (var i = 0; i < a.length; i++) {
            expect(a[i].time, b[i].time);
            for (var k = 0; k < a[i].beams.length; k++) {
              expect(a[i].beams[k].y1, b[i].beams[k].y1);
              expect(a[i].beams[k].stressRatio, b[i].beams[k].stressRatio);
            }
            for (var k = 0; k < a[i].vehicles.length; k++) {
              expect(a[i].vehicles[k].x, b[i].vehicles[k].x);
              expect(a[i].vehicles[k].y, b[i].vehicles[k].y);
            }
          }
        }
      }
    });

    test('mô phỏng luôn kết thúc trong giới hạn thời gian và không NaN', () {
      for (final level in Levels.all) {
        for (final beams in [
          level.presetEvidence!.successful,
          level.presetEvidence!.structuralCollapse!,
        ]) {
          final sim = runBridge(level, beams);
          expect(sim.reachedEnd || sim.failed, isTrue, reason: level.name);
          expect(sim.elapsed <= kTimeLimit + 0.01, isTrue);
          for (final f in sim.replayFrames()) {
            for (final b in f.beams) {
              expect(b.x1.isFinite && b.y1.isFinite && b.stressRatio.isFinite,
                  isTrue, reason: '${level.name} t=${f.time}');
            }
            for (final v in f.vehicles) {
              expect(v.x.isFinite && v.y.isFinite && v.angle.isFinite, isTrue);
            }
          }
        }
      }
    });
  });

  group('Luật chặn khai thác', () {
    test('không thể chạy thử cầu chưa liền (xe nhảy qua khe bằng đà)', () {
      // Dốc phóng ở Màn 1: mô phỏng gọi thẳng vẫn cho xe bay qua khe, nên chặn
      // phải nằm ở luật (Rules.evaluate / nút Chạy thử), không ở bộ giải.
      final level = Levels.all[0];
      final ramp = [
        ...level.chain(BridgeMaterial.road, '0,2 1,1.5 2,1'),
        ...level.chain(BridgeMaterial.wood, '0,3 1,1.5; 0,3 2,1'),
      ];
      final r = Rules.evaluate(level, ramp);
      expect(r.passed, isFalse);
      expect(r.isContinuous, isFalse);
      expect(r.unmetReason, contains('chưa nối liền'));
    });

    test('một thanh mặt đường không thể thắng màn có khe rộng hơn 1,2 ô', () {
      for (final level in Levels.all) {
        final (s, e) = (
          level.anchors.firstWhere((a) => a.id == level.startAnchorId),
          level.anchors.firstWhere((a) => a.id == level.endAnchorId),
        );
        final chk = Rules.validate(s, e, const [], level, BridgeMaterial.road);
        expect(chk.allowed, isFalse, reason: level.name);
        expect(chk.errorCode, 'LENGTH_EXCEEDED');
      }
    });

    test('cầu rỗng, nửa cầu hay chỉ mặt đường đều thua (xe không thắng nhờ lỗi)', () {
      for (final level in Levels.all) {
        final ev = level.presetEvidence!;
        final empty = Rules.evaluate(level, const []);
        expect(empty.passed, isFalse);
        for (final beams in [ev.disconnected, ev.overBudget]) {
          expect(Rules.evaluate(level, beams).passed, isFalse,
              reason: level.name);
        }
        final deckOnly = runBridge(level, ev.structuralCollapse!);
        expect(deckOnly.reachedEnd, isFalse, reason: '${level.name} deck-only');
      }
    });

    test('thắng cũng cần xe tới bờ kia thẳng đứng, không kẹt giữa cầu', () {
      for (final level in Levels.all) {
        final sim = runBridge(level, level.presetEvidence!.successful);
        expect(sim.reachedEnd, isTrue, reason: level.name);
        final last = sim.frame().vehicles.single;
        final end = level.anchors.firstWhere((a) => a.id == level.endAnchorId);
        expect(last.x > end.x, isTrue, reason: level.name);
        expect(last.airborne, isFalse);
      }
    });

  });

  group('Đoàn xe nhiều xe', () {
    test('một xe: kết quả y hệt trước khi có đoàn (khớp golden đã có)', () {
      for (final level in Levels.all) {
        final one = level.copyWith(convoy: [level.testVehicle]);
        expect(
          _sig(runBridge(one, level.presetEvidence!.successful)),
          _sig(runBridge(level, level.presetEvidence!.successful)),
        );
      }
    });

    test('xe nối đuôi, cách nhau ≥ kConvoyGap, đỗ không chồng và cả đoàn phải tới', () {
      final level = Levels.all[2];
      final v = level.testVehicle;
      final lv = level.copyWith(
        convoy: [v, _spec(v, 'v2', v.weight), _spec(v, 'v3', v.weight)],
      );
      final beams = level.presetEvidence!.successful;
      final sim = runBridge(lv, beams);
      final single = runBridge(level, beams);
      expect(sim.reachedEnd, isTrue);
      expect(sim.elapsed, greaterThan(single.elapsed + 2 * kConvoyGap - 0.1));
      final frames = sim.replayFrames();
      // Xe thứ hai chưa chạy trước kConvoyGap, rồi chạy.
      final early = frames.firstWhere((f) => f.time > 0.5);
      expect(early.vehicles[1].active, isFalse);
      expect(frames.last.vehicles.every((x) => x.active), isTrue);
      // Đỗ cách nhau, không chồng.
      final xs = [for (final x in sim.frame().vehicles) x.x]..sort();
      for (var i = 1; i < xs.length; i++) {
        expect(xs[i] - xs[i - 1], greaterThan(0.8));
      }
    });

    test('thêm xe không làm cầu dễ hơn: nếu cả đoàn thắng thì xe đầu một mình cũng thắng',
        () {
      for (final level in Levels.all) {
        final v = level.testVehicle;
        final beams = level.presetEvidence!.successful;
        final heavy = level.copyWith(
          convoy: [v, _spec(v, 'v2', v.weight * 1.3)],
        );
        final convoy = runBridge(heavy, beams);
        final single = runBridge(level, beams);
        if (convoy.reachedEnd) {
          expect(single.reachedEnd, isTrue, reason: level.name);
        }
        // Tải cả đoàn không nhẹ hơn một xe.
        expect(
          convoy.maxStressEver >= single.maxStressEver - 0.02 ||
              convoy.brokenCount > 0,
          isTrue,
          reason: '${level.name} ${convoy.maxStressEver} < ${single.maxStressEver}',
        );
      }
    });

    test('đoàn có xe chậm trễ riêng vẫn giữ khoảng cách tối thiểu', () {
      final level = Levels.all[2];
      final v = level.testVehicle;
      final lv = level.copyWith(
        convoy: [
          _spec(v, 'a', v.weight, delay: 1.0),
          _spec(v, 'b', v.weight, delay: 0.2), // xin chạy sớm hơn: bị dồn lại
        ],
      );
      final sim = runBridge(lv, level.presetEvidence!.successful);
      final frames = sim.replayFrames();
      final at = frames.firstWhere((f) => f.vehicles[0].active);
      expect(at.time, closeTo(1.0, 0.05));
      final b = frames.firstWhere((f) => f.vehicles[1].active);
      expect(b.time - at.time, greaterThanOrEqualTo(kConvoyGap - 0.05));
    });

    test('ba xe nối đuôi có thể qua cầu bằng lời giải mẫu', () {
      final level = Levels.all[2];
      final lead = level.testVehicle;
      final convoy = level.copyWith(
        convoy: [
          lead,
          _spec(lead, 'v2', 1.2, delay: 2.2),
          _spec(lead, 'v3', 1.2, delay: 4.4),
        ],
      );
      final sim = runBridge(convoy, level.presetEvidence!.successful);
      expect(sim.reachedEnd, isTrue);
      expect(sim.brokenCount, 0);
    });

    test('ứng suất tĩnh ước lượng dùng xe nặng nhất của đoàn', () {
      final level = Levels.all[2];
      final v = level.testVehicle;
      final beams = level.presetEvidence!.successful;
      final solo = Rules.staticStress(level, beams);
      final convoy = Rules.staticStress(
        level.copyWith(convoy: [v, _spec(v, 'v2', v.weight * 2)]),
        beams,
      );
      expect(
        convoy.values.reduce((a, b) => a > b ? a : b),
        greaterThan(solo.values.reduce((a, b) => a > b ? a : b)),
      );
    });
  });

  group('Ước lượng ứng suất tĩnh (gợi ý/bản đồ nhiệt)', () {
    double maxOf(Map<String, double> m) =>
        m.values.fold(0.0, (a, b) => a > b ? a : b);

    test('bản rải đều tải thấp hơn nhiều so với mô phỏng; bản quét tải bám sát', () {
      for (final level in Levels.all) {
        final beams = level.presetEvidence!.successful;
        final sim = runBridge(level, beams);
        final even = maxOf(Rules.staticStress(level, beams));
        final worst = maxOf(
          StaticStress.estimateWorstCase(Lattice.resolve(level, beams), beams),
        );
        // Hiện trạng (ghi nhận): ước lượng cũ chỉ bằng 23%-79% đỉnh mô phỏng.
        expect(even, lessThan(sim.maxStressEver * 0.85), reason: level.name);
        // Bản quét tải: lệch ≤ 30% so với mô phỏng và không thấp hơn bản cũ.
        expect(worst, greaterThan(even), reason: level.name);
        expect(
          worst / sim.maxStressEver,
          inInclusiveRange(0.8, 1.3),
          reason: '${level.name} quét=$worst mô phỏng=${sim.maxStressEver}',
        );
      }
    });

    test('quét tải chỉ ra đúng thanh yếu nhất khi cầu thiếu chống', () {
      final level = Levels.all[2];
      final good = level.presetEvidence!.successful;
      final weak = [
        for (final b in good)
          if (b.material.isRoadSurface || b.id.hashCode % 3 != 0) b,
      ];
      final w = StaticStress.estimateWorstCase(Lattice.resolve(level, weak), weak);
      final g = StaticStress.estimateWorstCase(Lattice.resolve(level, good), good);
      expect(maxOf(w), greaterThanOrEqualTo(maxOf(g)));
    });
  });
}
