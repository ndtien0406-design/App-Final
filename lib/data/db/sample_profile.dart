import 'dart:math' as math;

import '../../core/api.dart';
import 'schema.dart';
import 'store_models.dart';

const sampleProfileName = 'Cậu thợ Mẫu';

/// A single transaction inserts the complete, self-contained demo profile.
WriteBatch buildSampleProfile(int now) {
  final batch = WriteBatch()..meta[kMetaSampleLoaded] = sampleProfileName;
  final levels = Levels.all.take(6).toList();
  var spent = 0;
  var beamsPlaced = 0;
  var starsTotal = 0;

  for (final (index, level) in levels.indexed) {
    final at = now - (levels.length - index) * 600000;
    final evidence = level.presetEvidence!;
    final sampleStars = [2, 1, 3, 1, 3, 2][index];
    final marks = level.budgetStarLimits;
    // The history is illustrative. Costs are chosen within each star tier.
    final illustrativeCost = switch (sampleStars) {
      3 => marks[2],
      2 => math.min(marks[1], marks[2] + 10),
      _ => math.min(marks[0], marks[1] + 10),
    };
    final hasDesign = index < 3;
    final cost = hasDesign
        ? evidence.successful.fold<int>(0, (sum, beam) => sum + beam.cost)
        : illustrativeCost;
    final stars = marks.where((limit) => cost <= limit).length;
    final stress = (35 + index * 4) / 100;
    final failedCost = evidence.structuralCollapse!.fold<int>(
      0,
      (sum, beam) => sum + beam.cost,
    );
    spent += cost + failedCost;
    beamsPlaced +=
        evidence.successful.length + evidence.structuralCollapse!.length;
    starsTotal += stars;
    batch.progress[level.id] = ProgressRow(
      level.id,
      completed: true,
      stars: stars,
      bestCost: cost,
      bestStress: stress,
      attempts: 2,
      failures: 1,
      completedAt: at,
      updatedAt: at,
    );
    batch.history.addAll([
      PlayRecord(
        levelId: level.id,
        passed: false,
        cost: failedCost,
        peakStress: 1.15,
        playedAt: at - 120000,
      ),
      PlayRecord(
        levelId: level.id,
        passed: true,
        cost: cost,
        stars: stars,
        peakStress: stress,
        playedAt: at,
      ),
    ]);
    if (hasDesign) {
      batch.bestSolutions[level.id] = DesignRow.fromBeams(
        level.id,
        evidence.successful,
        kind: kDesignSolution,
        updatedAt: at,
      );
    }
    if (level.sideQuests.isNotEmpty && index < 2) {
      final quest = QuestRow(level.id, level.sideQuests.first.id, at);
      batch.quests[quest.key] = quest;
    }
    for (final beam in evidence.successful) {
      batch.materials.putIfAbsent(beam.material.serializedName, () => at);
    }
    if (index == 0) {
      batch.achievements['first_bridge'] = AchievementRow(
        'first_bridge',
        at,
        seen: true,
      );
    }
  }

  final last = levels.last.id;
  final completedAt = batch.progress[last]!.completedAt!;
  if (levels.length >= math.max(2, Levels.all.length ~/ 2)) {
    batch.achievements['levels_half'] = AchievementRow(
      'levels_half',
      completedAt,
    );
  }
  if (starsTotal >= Levels.all.length) {
    batch.achievements['stars_third'] = AchievementRow(
      'stars_third',
      completedAt,
    );
  }
  batch.settings['last_level'] = '$last';
  batch.stats.addAll({
    'bridges_built': levels.length,
    'beams_placed': beamsPlaced,
    'money_spent': spent,
    'play_seconds': levels.length * 480,
    'runs': batch.history.length,
    'failures': levels.length,
  });
  return batch;
}
