import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';

void main() {
  test('dump', () {
    for (final l in Levels.all) {
      print('L${l.id} ${l.name} grid=${l.gridWidth}x${l.gridHeight} budget=${l.budget} thrifty=${l.starCostLimit} limits=${l.budgetStarLimits} unit=${l.unitRate} maxBeam=${l.maxBeamLength} mats=${l.allowedMaterials.map((m)=>m.name)}');
      print('  start=${l.startAnchorId} end=${l.endAnchorId} approach=${l.dirtApproach == null ? null : "run=${l.dirtApproach!.run} drop=${l.dirtApproach!.drop} apron=${l.dirtApproach!.apron} boost=${l.dirtApproach!.speedBoost}"} vstart=${l.vehicleStart} dist=${l.vehicleStartDistance}');
      print('  convoy=${l.convoy.map((v)=>"${v.type.name} w=${v.weight} sp=${v.speed} d=${v.delaySeconds}").toList()} boat=${l.boatChallenge == null ? null : "x=${l.boatChallenge!.x} clr=${l.boatChallenge!.minClearanceY}"} splits=${l.splitJoints} diff=${l.difficulty}');
      print('  anchors=${l.anchors.map((a)=>"${a.id}(${a.x},${a.y})${a.isGround?"G":""}${a.isStart?"S":""}${a.isEnd?"E":""}").join(" ")}');
      print('  obstacles=${l.obstacles.map((o)=>"${o.id}:${o.type}@${o.x},${o.y} ${o.width}x${o.height}").join(" | ")}');
      print('  stars=${l.starCheckpoints.map((s)=>"${s.id}@${s.x},${s.y}").join(" ")} quests=${l.sideQuests.map((q)=>"${q.id}:${q.target}").join(",")}');
      final ev = l.presetEvidence!;
      print('  preset cost=${ev.successful.fold<int>(0,(s,b)=>s+b.cost)} beams=${ev.successful.length}');
    }
  });
}
