// Cấp bậc "Cảnh sát trưởng", thành tích (huy hiệu) và dịch vụ ghi nhận kết quả
// màn chơi. Lớp này không phụ thuộc giao diện; màn chơi chỉ cần gọi
// [AchievementService.recordRun] (hoặc dùng AchievementHost trong main.dart,
// tự bắt kết quả màn từ GameViewModel). Xem docs/achievements-api.md.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../core/api.dart';
import 'store.dart';

// ---------------------------------------------------------------------------
// Cấp bậc
// ---------------------------------------------------------------------------

class SheriffRank {
  const SheriffRank(this.index, this.name, this.fraction, this.blurb);

  /// 0 = thấp nhất.
  final int index;
  final String name;

  /// Tỷ lệ tổng số sao cần có (0-1) để đạt cấp này.
  final double fraction;

  /// Lời bổ nhiệm in trên giấy thăng cấp.
  final String blurb;

  /// Số sao tối thiểu để đạt cấp này khi tổng sao tối đa là [maxStars].
  int minStars(int maxStars) => (fraction * maxStars - 1e-6).ceil();
}

const List<SheriffRank> kRanks = [
  SheriffRank(
    0,
    'Thợ học việc',
    0.0,
    'Cầm búa đứng chân công trường. Mỗi cây cầu là một bài học.',
  ),
  SheriffRank(
    1,
    'Thợ cầu',
    0.08,
    'Thị trấn đã tin tay nghề của anh. Xe qua cầu mà không run.',
  ),
  SheriffRank(
    2,
    'Quản đốc',
    0.25,
    'Cả đội thợ nghe theo anh. Ngân sách nằm trong tay anh rồi.',
  ),
  SheriffRank(
    3,
    'Cảnh sát trưởng',
    0.50,
    'Sao đồng gắn ngực áo. Chẳng cây cầu nào dám sập trước mặt anh.',
  ),
  SheriffRank(
    4,
    'Huyền thoại',
    5 / 6,
    'Người ta kể chuyện anh bên đống lửa trại, từ Hẻm Đá Đỏ tới Đèo Tuyết.',
  ),
  SheriffRank(
    5,
    'Thần cầu Viễn Tây',
    1.0,
    'Ba sao trên mọi nẻo đường. Miền Tây chỉ còn một cái tên: Xưởng Cầu.',
  ),
];

SheriffRank rankForStars(int stars, int maxStars) {
  var rank = kRanks.first;
  for (final r in kRanks) {
    if (stars >= r.minStars(math.max(1, maxStars))) rank = r;
  }
  return rank;
}

/// Cấp hiện tại và quãng đường tới cấp kế tiếp.
class RankProgress {
  const RankProgress({
    required this.rank,
    required this.next,
    required this.stars,
    required this.maxStars,
  });

  final SheriffRank rank;
  final SheriffRank? next;
  final int stars;
  final int maxStars;

  int get nextStars => next?.minStars(maxStars) ?? maxStars;
  int get starsToNext => next == null ? 0 : math.max(0, nextStars - stars);

  /// 0-1 trong khoảng từ cấp này tới cấp kế (1 khi đã tối đa).
  double get fraction {
    if (next == null) return 1.0;
    final lo = rank.minStars(maxStars);
    final hi = nextStars;
    return hi <= lo ? 1.0 : ((stars - lo) / (hi - lo)).clamp(0.0, 1.0);
  }
}

// ---------------------------------------------------------------------------
// Dữ liệu một lượt thử và ảnh chụp tiến độ
// ---------------------------------------------------------------------------

/// Kết quả một lượt thử cầu (sau khi xe chạy xong, thành công hay thất bại).
class RunRecord {
  const RunRecord({
    required this.level,
    required this.passed,
    required this.cost,
    required this.beams,
    this.stars = 0,
    this.peakStress = 0.0,
    this.brokenBeams = 0,
    this.newRecord = false,
    this.firstClear = false,
    this.questsDone = const {},
  });

  final Level level;
  final bool passed;
  final int cost;
  final List<Beam> beams;
  final int stars;

  /// Ứng suất đỉnh trong cả lượt (1.0 = 100%).
  final double peakStress;
  final int brokenBeams;

  /// Phá kỷ lục chi phí của chính mình ở màn này.
  final bool newRecord;

  /// Lần đầu qua màn này.
  final bool firstClear;

  /// Id các mục tiêu phụ đạt được trong lượt này.
  final Set<String> questsDone;

  int get levelId => level.id;
}

/// Mọi số liệu cần để chấm một huy hiệu. Đọc từ [Store] tại thời điểm gọi.
class ProgressSnapshot {
  ProgressSnapshot({
    required this.store,
    required this.levels,
    this.run,
    this.unlocked = const {},
  }) : stats = store.stats {
    for (final l in levels) {
      final p = store.progress(l.id);
      if (p.isCompleted) levelsDone++;
      totalStars += p.starsEarned;
      final ids = l.sideQuests.map((q) => q.id).toSet();
      final done = store.quests(l.id).where(ids.contains).length;
      questsDone += done;
      questsTotal += l.sideQuests.length;
      if (l.sideQuests.isNotEmpty && done >= l.sideQuests.length) {
        fullQuestLevels++;
      }
      failsInCampaign += store.failCount(l.id);
      if (store.runCount(l.id) > 0) levelsWithRuns++;
      if (l.sideQuests.any(
        (q) =>
            q.type == QuestType.collapseAtLeast &&
            store.quests(l.id).contains(q.id),
      )) {
        collapseQuests++;
      }
      if (l.sideQuests.any(
        (q) =>
            q.type == QuestType.buildHeight &&
            store.quests(l.id).contains(q.id),
      )) {
        heightQuests++;
      }
    }
    usedMaterials = store.usedMaterials;
    customLevels = store.customLevels().length;
  }

  final Store store;
  final List<Level> levels;
  final RunRecord? run;
  final Set<String> unlocked;
  final PlayerStats stats;

  int levelsDone = 0;
  int totalStars = 0;
  int questsDone = 0;
  int questsTotal = 0;
  int fullQuestLevels = 0;
  int failsInCampaign = 0;
  int levelsWithRuns = 0;
  int collapseQuests = 0;
  int heightQuests = 0;
  int customLevels = 0;
  late final Set<BridgeMaterial> usedMaterials;

  int get maxStars => levels.length * 3;
  SheriffRank get rank => rankForStars(totalStars, maxStars);
  RunRecord? get passedRun => (run != null && run!.passed) ? run : null;
}

// ---------------------------------------------------------------------------
// Huy hiệu
// ---------------------------------------------------------------------------

enum AchievementTier {
  bronze('Đồng'),
  silver('Bạc'),
  gold('Vàng');

  const AchievementTier(this.label);
  final String label;
}

enum AchievementGroup {
  journey('Hành trình'),
  craft('Tay nghề'),
  hunt('Săn thưởng'),
  grind('Cần cù');

  const AchievementGroup(this.label);
  final String label;
}

/// Tên icon (khớp WesternIconId.name) để lớp dữ liệu không phải import UI.
class AchievementDef {
  const AchievementDef({
    required this.id,
    required this.name,
    required this.description,
    required this.condition,
    required this.icon,
    required this.group,
    required this.tier,
    required this.measure,
    this.target = 1,
  });

  final String id;
  final String name;

  /// Câu kể ngắn (hiện cả khi chưa mở).
  final String description;

  /// Điều kiện cụ thể để mở.
  final String condition;

  /// Tên của `WesternIconId` (vd 'emojiEvents').
  final String icon;
  final AchievementGroup group;
  final AchievementTier tier;

  /// Mức đạt hiện tại; huy hiệu mở khi `measure >= target`.
  final int Function(ProgressSnapshot s) measure;
  final int target;

  /// Có đếm tiến độ dạng "x/y" hay chỉ là có/không.
  bool get counted => target > 1;
}

class AchievementStatus {
  const AchievementStatus(this.def, this.progress, this.unlockedAt, this.isNew);

  final AchievementDef def;
  final int progress;
  final DateTime? unlockedAt;

  /// Mới mở mà người chơi chưa xem trong sổ.
  final bool isNew;

  bool get unlocked => unlockedAt != null;
  double get fraction => unlocked
      ? 1.0
      : (progress / math.max(1, def.target)).clamp(0.0, 1.0).toDouble();
}

int _flag(bool v) => v ? 1 : 0;

/// Thiết kế gần như đối xứng qua trục giữa cầu (cùng cách mà công cụ đối xứng
/// của màn xây dùng).
bool isSymmetricDesign(Level level, List<Beam> beams, {int minBeams = 6}) {
  if (beams.length < minBeams) return false;
  final full = Lattice.resolve(level, beams);
  final byId = {for (final a in full.anchors) a.id: a};
  var ok = 0;
  for (final b in beams) {
    final a = byId[b.fromId];
    final c = byId[b.toId];
    if (a == null || c == null) continue;
    final ma = EditOps.mirrorAnchor(full, a);
    final mc = EditOps.mirrorAnchor(full, c);
    if (ma == null || mc == null) continue;
    final self =
        (ma.id == a.id && mc.id == c.id) || (ma.id == c.id && mc.id == a.id);
    if (self || EditOps.findMirror(level, beams, b) != null) ok++;
  }
  return ok >= beams.length * 0.9;
}

int _ceilDiv(int a, int b) => (a + b - 1) ~/ b;

/// Danh sách huy hiệu của game. [levelCount] chỉ để chia mốc sao/màn cho đẹp.
List<AchievementDef> buildAchievements(int levelCount) {
  final maxStars = levelCount * 3;
  return [
    // ---- Hành trình ----
    AchievementDef(
      id: 'first_bridge',
      name: 'Mẻ cầu đầu tiên',
      description: 'Cái búa đầu tiên gõ xuống ván cầu.',
      condition: 'Hoàn thành một màn bất kỳ.',
      icon: 'build',
      group: AchievementGroup.journey,
      tier: AchievementTier.bronze,
      measure: (s) => s.levelsDone,
    ),
    AchievementDef(
      id: 'levels_half',
      name: 'Nửa đường miền Tây',
      description: 'Bụi đường đã phủ đầy giày.',
      condition: 'Qua ${levelCount ~/ 2} màn.',
      icon: 'map',
      group: AchievementGroup.journey,
      tier: AchievementTier.silver,
      target: math.max(2, levelCount ~/ 2),
      measure: (s) => s.levelsDone,
    ),
    AchievementDef(
      id: 'levels_all',
      name: 'Xuyên Viễn Tây',
      description: 'Từ Hẻm Đá Đỏ đến Hẻm Bão Đêm, đâu cũng có cầu của anh.',
      condition: 'Qua tất cả $levelCount màn.',
      icon: 'terrain',
      group: AchievementGroup.journey,
      tier: AchievementTier.gold,
      target: levelCount,
      measure: (s) => s.levelsDone,
    ),
    AchievementDef(
      id: 'stars_third',
      name: 'Chùm sao nhỏ',
      description: 'Sao bắt đầu lấp lánh trên mũ.',
      condition: 'Gom ${_ceilDiv(maxStars, 3)} sao.',
      icon: 'emojiEvents',
      group: AchievementGroup.journey,
      tier: AchievementTier.bronze,
      target: _ceilDiv(maxStars, 3),
      measure: (s) => s.totalStars,
    ),
    AchievementDef(
      id: 'stars_twothirds',
      name: 'Bầu trời đầy sao',
      description: 'Đêm sa mạc cũng không sáng bằng.',
      condition: 'Gom ${_ceilDiv(maxStars * 2, 3)} sao.',
      icon: 'emojiEvents',
      group: AchievementGroup.journey,
      tier: AchievementTier.silver,
      target: _ceilDiv(maxStars * 2, 3),
      measure: (s) => s.totalStars,
    ),
    AchievementDef(
      id: 'stars_all',
      name: 'Sao đầy túi',
      description: 'Không còn ngôi sao nào sót lại trên bản đồ.',
      condition: 'Đạt ba sao ở cả $levelCount màn ($maxStars sao).',
      icon: 'emojiEvents',
      group: AchievementGroup.journey,
      tier: AchievementTier.gold,
      target: maxStars,
      measure: (s) => s.totalStars,
    ),
    AchievementDef(
      id: 'rank_sheriff',
      name: 'Sao cảnh sát trưởng',
      description: 'Chiếc huy hiệu đồng được gắn lên ngực áo.',
      condition: 'Lên cấp "Cảnh sát trưởng".',
      icon: 'emojiEvents',
      group: AchievementGroup.journey,
      tier: AchievementTier.silver,
      measure: (s) => _flag(s.rank.index >= 3),
    ),
    AchievementDef(
      id: 'rank_legend',
      name: 'Huyền thoại sống',
      description: 'Có người nói anh dựng cầu bằng mắt nhắm.',
      condition: 'Lên cấp "Huyền thoại".',
      icon: 'emojiEvents',
      group: AchievementGroup.journey,
      tier: AchievementTier.gold,
      measure: (s) => _flag(s.rank.index >= 4),
    ),
    // ---- Tay nghề ----
    AchievementDef(
      id: 'thrifty',
      name: 'Cầu tiết kiệm',
      description: 'Công trình đẹp mà ví vẫn dày.',
      condition: 'Qua một màn với ba sao (chi phí dưới mốc tiết kiệm).',
      icon: 'scale',
      group: AchievementGroup.craft,
      tier: AchievementTier.bronze,
      measure: (s) => _flag((s.passedRun?.stars ?? 0) >= 3),
    ),
    AchievementDef(
      id: 'frugal',
      name: 'Tằn tiện từng xu',
      description: 'Ông chủ mỏ khen anh biết tính toán.',
      condition: 'Qua một màn mà chi phí chỉ bằng 55% ngân sách trở xuống.',
      icon: 'inventory2',
      group: AchievementGroup.craft,
      tier: AchievementTier.silver,
      measure: (s) {
        final r = s.passedRun;
        return _flag(r != null && r.cost <= r.level.budget * 0.55);
      },
    ),
    AchievementDef(
      id: 'no_steel',
      name: 'Không dùng thép',
      description: 'Gỗ, cáp và lòng gan dạ là đủ.',
      condition: 'Qua một màn cho phép thép mà không đặt thanh thép nào.',
      icon: 'lightbulb',
      group: AchievementGroup.craft,
      tier: AchievementTier.silver,
      measure: (s) {
        final r = s.passedRun;
        return _flag(
          r != null &&
              r.level.allowedMaterials.contains(BridgeMaterial.steel) &&
              r.beams.every((b) => b.material != BridgeMaterial.steel),
        );
      },
    ),
    AchievementDef(
      id: 'fragile',
      name: 'Cây cầu mong manh',
      description: 'Chỉ cần thêm một hơi thở là sập.',
      condition: 'Qua một màn với ứng suất đỉnh trên 95%.',
      icon: 'warning',
      group: AchievementGroup.craft,
      tier: AchievementTier.silver,
      measure: (s) => _flag((s.passedRun?.peakStress ?? 0) > 0.95),
    ),
    AchievementDef(
      id: 'calm',
      name: 'Êm như ru',
      description: 'Xe lăn qua mà cầu không hề rên rỉ.',
      condition: 'Qua một màn với ứng suất đỉnh không quá 50%.',
      icon: 'speed',
      group: AchievementGroup.craft,
      tier: AchievementTier.silver,
      measure: (s) {
        final r = s.passedRun;
        return _flag(r != null && r.peakStress <= 0.5 && r.brokenBeams == 0);
      },
    ),
    AchievementDef(
      id: 'storm',
      name: 'Bão tố',
      description: 'Sấm rền, mưa quất, xe vẫn qua.',
      condition: 'Qua một màn có bão.',
      icon: 'vibration',
      group: AchievementGroup.craft,
      tier: AchievementTier.gold,
      measure: (s) => _flag(s.passedRun?.level.weather == 'storm'),
    ),
    AchievementDef(
      id: 'rain',
      name: 'Mưa dầm sông bến',
      description: 'Ván ướt trơn, tay vẫn vững.',
      condition: 'Qua một màn có mưa hoặc bão.',
      icon: 'directionsBoat',
      group: AchievementGroup.craft,
      tier: AchievementTier.bronze,
      measure: (s) {
        final w = s.passedRun?.level.weather;
        return _flag(w == 'rain' || w == 'storm');
      },
    ),
    AchievementDef(
      id: 'symmetric',
      name: 'Thợ đối xứng',
      description: 'Bên trái sao, bên phải vậy.',
      condition: 'Qua một màn bằng cầu đối xứng hai bên (ít nhất 6 thanh).',
      icon: 'flip',
      group: AchievementGroup.craft,
      tier: AchievementTier.silver,
      measure: (s) {
        final r = s.passedRun;
        return _flag(r != null && isSymmetricDesign(r.level, r.beams));
      },
    ),
    AchievementDef(
      id: 'one_shot',
      name: 'Phát đầu trúng đích',
      description: 'Không cần thử lại, không cần cầu nguyện.',
      condition: 'Qua một màn ngay lần thử đầu tiên.',
      icon: 'playArrow',
      group: AchievementGroup.craft,
      tier: AchievementTier.bronze,
      measure: (s) {
        final r = s.passedRun;
        return _flag(
          r != null && r.firstClear && s.store.failCount(r.levelId) == 0,
        );
      },
    ),
    AchievementDef(
      id: 'no_retry',
      name: 'Qua hết mà không chạy lại',
      description: 'Một đường thẳng từ màn đầu tới màn cuối.',
      condition:
          'Qua tất cả $levelCount màn mà chưa có cây cầu nào sập '
          '(tính từ khi bắt đầu ghi sổ).',
      icon: 'replay',
      group: AchievementGroup.craft,
      tier: AchievementTier.gold,
      measure: (s) => _flag(
        s.levelsDone >= levelCount &&
            s.levelsWithRuns >= levelCount &&
            s.failsInCampaign == 0,
      ),
    ),
    AchievementDef(
      id: 'persevere',
      name: 'Không bỏ cuộc',
      description: 'Sập năm lần, đứng dậy sáu lần.',
      condition: 'Qua một màn sau khi đã thất bại ít nhất 5 lần ở màn đó.',
      icon: 'lockOpen',
      group: AchievementGroup.craft,
      tier: AchievementTier.bronze,
      measure: (s) {
        final r = s.passedRun;
        return _flag(r != null && s.store.failCount(r.levelId) >= 5);
      },
    ),
    AchievementDef(
      id: 'record',
      name: 'Phá kỷ lục',
      description: 'Tự mình vượt qua chính mình.',
      condition: 'Xây lại một màn rẻ hơn kỷ lục chi phí cũ.',
      icon: 'timer',
      group: AchievementGroup.craft,
      tier: AchievementTier.bronze,
      measure: (s) => _flag(s.passedRun?.newRecord ?? false),
    ),
    // ---- Săn thưởng ----
    AchievementDef(
      id: 'bounty_one',
      name: 'Trọn tiền thưởng',
      description: 'Ba tờ truy nã, ba dấu hoàn thành.',
      condition: 'Hoàn thành cả 3 mục tiêu phụ của một màn.',
      icon: 'checkCircle',
      group: AchievementGroup.hunt,
      tier: AchievementTier.silver,
      measure: (s) => _flag(s.fullQuestLevels >= 1),
    ),
    AchievementDef(
      id: 'bounty_hunter',
      name: 'Thợ săn tiền thưởng',
      description: 'Sổ truy nã dần kín chữ.',
      condition: 'Hoàn thành 12 mục tiêu phụ.',
      icon: 'listAlt',
      group: AchievementGroup.hunt,
      tier: AchievementTier.silver,
      target: 12,
      measure: (s) => s.questsDone,
    ),
    AchievementDef(
      id: 'bounty_king',
      name: 'Vua truy nã',
      description: 'Không tên tội phạm nào còn trốn được.',
      condition: 'Hoàn thành mọi mục tiêu phụ của tất cả các màn.',
      icon: 'listAlt',
      group: AchievementGroup.hunt,
      tier: AchievementTier.gold,
      target: math.max(2, levelCount * 3),
      measure: (s) => s.questsDone,
    ),
    AchievementDef(
      id: 'wrecker',
      name: 'Phá hoại có chủ ý',
      description: 'Đôi khi cách tốt nhất để học là đánh sập nó.',
      condition: 'Hoàn thành một mục tiêu "làm sập cầu".',
      icon: 'deleteSweep',
      group: AchievementGroup.hunt,
      tier: AchievementTier.bronze,
      measure: (s) => _flag(s.collapseQuests >= 1),
    ),
    AchievementDef(
      id: 'skyscraper',
      name: 'Chọc trời',
      description: 'Giàn cao hơn cả tháp nước.',
      condition: 'Hoàn thành một mục tiêu "giàn cao hơn mặt cầu".',
      icon: 'height',
      group: AchievementGroup.hunt,
      tier: AchievementTier.bronze,
      measure: (s) => _flag(s.heightQuests >= 1),
    ),
    AchievementDef(
      id: 'cable',
      name: 'Dây cáp thần kỳ',
      description: 'Căng đúng chỗ là cả nhịp cầu đứng vững.',
      condition: 'Qua một màn bằng cầu có thanh cáp.',
      icon: 'accountTree',
      group: AchievementGroup.hunt,
      tier: AchievementTier.bronze,
      measure: (s) => _flag(
        s.passedRun?.beams.any((b) => b.material == BridgeMaterial.cable) ??
            false,
      ),
    ),
    AchievementDef(
      id: 'hydraulic',
      name: 'Thợ thủy lực',
      description: 'Cầu biết nâng mình khi cần.',
      condition: 'Qua một màn bằng cầu có thanh thủy lực.',
      icon: 'science',
      group: AchievementGroup.hunt,
      tier: AchievementTier.silver,
      measure: (s) => _flag(
        s.passedRun?.beams.any((b) => b.material == BridgeMaterial.hydraulic) ??
            false,
      ),
    ),
    AchievementDef(
      id: 'all_materials',
      name: 'Đủ nghề',
      description: 'Gỗ, thép, cáp, thủy lực, mặt đường: món nào cũng thạo.',
      condition: 'Dùng cả 5 loại vật liệu trong các cầu đã qua.',
      icon: 'layers',
      group: AchievementGroup.hunt,
      tier: AchievementTier.silver,
      target: BridgeMaterial.values.length,
      measure: (s) => s.usedMaterials.length,
    ),
    // ---- Cần cù ----
    AchievementDef(
      id: 'bridges_25',
      name: 'Thợ cầu cần mẫn',
      description: 'Đếm không xuể các nhịp cầu đã dựng.',
      condition: 'Xây xong 25 cây cầu (lượt thử thành công).',
      icon: 'accountTree',
      group: AchievementGroup.grind,
      tier: AchievementTier.silver,
      target: 25,
      measure: (s) => s.stats.bridgesBuilt,
    ),
    AchievementDef(
      id: 'beams_500',
      name: 'Người đặt thanh',
      description: 'Mỗi thanh một đinh, mỗi đinh một nhát búa.',
      condition: 'Đặt 500 thanh dầm.',
      icon: 'straighten',
      group: AchievementGroup.grind,
      tier: AchievementTier.bronze,
      target: 500,
      measure: (s) => s.stats.beamsPlaced,
    ),
    AchievementDef(
      id: 'beams_3000',
      name: 'Rừng giàn giáo',
      description: 'Công trường mọc lên như rừng.',
      condition: 'Đặt 3000 thanh dầm.',
      icon: 'layers',
      group: AchievementGroup.grind,
      tier: AchievementTier.gold,
      target: 3000,
      measure: (s) => s.stats.beamsPlaced,
    ),
    AchievementDef(
      id: 'spender',
      name: 'Nhà thầu lớn',
      description: 'Ngân khố miền Tây chảy qua tay anh.',
      condition: 'Tiêu tổng cộng \$20.000 cho các cầu đã thử.',
      icon: 'inventory2',
      group: AchievementGroup.grind,
      tier: AchievementTier.silver,
      target: 20000,
      measure: (s) => s.stats.moneySpent,
    ),
    AchievementDef(
      id: 'hour',
      name: 'Gắn bó công trường',
      description: 'Đồng hồ nhà ga đã điểm mấy lượt.',
      condition: 'Chơi tổng cộng 1 giờ.',
      icon: 'timer',
      group: AchievementGroup.grind,
      tier: AchievementTier.silver,
      target: 3600,
      measure: (s) => s.stats.playSeconds,
    ),
    AchievementDef(
      id: 'designer',
      name: 'Kiến trúc sư riêng',
      description: 'Màn chơi do chính tay anh vẽ.',
      condition: 'Lưu một màn tự tạo.',
      icon: 'edit',
      group: AchievementGroup.grind,
      tier: AchievementTier.bronze,
      measure: (s) => _flag(s.stats.customLevelsMade > 0 || s.customLevels > 0),
    ),
  ];
}

// ---------------------------------------------------------------------------
// Dịch vụ
// ---------------------------------------------------------------------------

/// Ghi nhận kết quả màn chơi, chấm huy hiệu, theo dõi thăng cấp.
///
/// Mỗi [Store] có đúng một dịch vụ: dùng [AchievementService.forStore].
class AchievementService extends ChangeNotifier {
  AchievementService._(this.store, this.levels, this._now)
    : defs = buildAchievements(levels.length) {
    _bootstrap();
  }

  static final Expando<AchievementService> _cache = Expando();

  factory AchievementService.forStore(
    Store store, {
    List<Level>? levels,
    DateTime Function()? now,
  }) {
    final existing = _cache[store];
    if (existing != null) return existing;
    final made = AchievementService._(
      store,
      levels ?? Levels.all,
      now ?? DateTime.now,
    );
    _cache[store] = made;
    return made;
  }

  final Store store;
  final List<Level> levels;
  final List<AchievementDef> defs;
  final DateTime Function() _now;

  final StreamController<AchievementDef> _unlocks =
      StreamController<AchievementDef>.broadcast();

  /// Phát ra mỗi khi một huy hiệu vừa mở (dùng để hiện điện tín nhỏ).
  Stream<AchievementDef> get unlocks => _unlocks.stream;

  SheriffRank? _pendingPromotion;

  /// Cấp mới vừa đạt mà người chơi chưa được xem giấy thăng cấp.
  SheriffRank? get pendingPromotion => _pendingPromotion;

  void _bootstrap() {
    // Dữ liệu cũ: ghi nhận cấp hiện tại và các huy hiệu suy ra từ tiến độ cũ
    // một cách lặng lẽ (không điện tín, không giấy thăng cấp).
    store.rankSeen ??= rank.index;
    final snap = snapshot();
    final backfill = <String, int>{
      for (final d in defs)
        if (!snap.unlocked.contains(d.id) && d.measure(snap) >= d.target)
          d.id: _now().millisecondsSinceEpoch,
    };
    if (backfill.isNotEmpty) store.unlockAchievements(backfill, unseen: false);
    _refreshPromotion();
  }

  // ---- Cấp bậc ----

  int get totalStars =>
      levels.fold<int>(0, (s, l) => s + store.progress(l.id).starsEarned);

  int get maxStars => levels.length * 3;

  SheriffRank get rank => rankForStars(totalStars, maxStars);

  RankProgress get rankProgress {
    final r = rank;
    return RankProgress(
      rank: r,
      next: r.index + 1 < kRanks.length ? kRanks[r.index + 1] : null,
      stars: totalStars,
      maxStars: maxStars,
    );
  }

  void _refreshPromotion() {
    final seen = store.rankSeen ?? 0;
    final now = rank;
    _pendingPromotion = now.index > seen ? now : null;
    if (now.index < seen) store.rankSeen = now.index;
  }

  /// Người chơi đã xem giấy thăng cấp.
  void acknowledgePromotion() {
    store.rankSeen = rank.index;
    _pendingPromotion = null;
    notifyListeners();
  }

  // ---- Trạng thái huy hiệu ----

  ProgressSnapshot snapshot({RunRecord? run}) => ProgressSnapshot(
    store: store,
    levels: levels,
    run: run,
    unlocked: store.achievementUnlocks.keys.toSet(),
  );

  List<AchievementStatus> statuses() {
    final snap = snapshot();
    final got = store.achievementUnlocks;
    final fresh = store.unseenAchievements;
    return [
      for (final d in defs)
        AchievementStatus(
          d,
          got.containsKey(d.id)
              ? d.target
              : math.min(d.measure(snap), d.target),
          got.containsKey(d.id)
              ? DateTime.fromMillisecondsSinceEpoch(got[d.id]!)
              : null,
          fresh.contains(d.id),
        ),
    ];
  }

  int get total => defs.length;
  int get unlockedCount => store.achievementUnlocks.length;
  int get unseenCount => store.unseenAchievements.length;

  void markAllSeen() {
    if (unseenCount == 0) return;
    store.markAchievementsSeen();
    notifyListeners();
  }

  // ---- Ghi nhận ----

  /// Gọi khi một lượt thử cầu kết thúc (thắng hay thua). Trả về các huy hiệu
  /// vừa mở. Gọi một lần cho mỗi lượt.
  List<AchievementDef> recordRun(RunRecord run) {
    store.recordRun(
      levelId: run.levelId,
      passed: run.passed,
      cost: run.cost,
      stars: run.stars,
      peakStress: run.passed ? run.peakStress : null,
      materials: run.passed
          ? run.beams.map((b) => b.material)
          : const <BridgeMaterial>[],
    );
    return _evaluate(run);
  }

  /// Chấm lại các huy hiệu theo số liệu hiện có (không có lượt chạy). Dùng sau
  /// khi cộng thời gian chơi, lưu màn tự tạo, mở sổ...
  List<AchievementDef> evaluate() => _evaluate(null);

  void addBeamsPlaced(int count) {
    store.addBeamsPlaced(count);
  }

  void addPlayTime(int seconds) {
    store.addPlayTime(seconds);
  }

  List<AchievementDef> _evaluate(RunRecord? run) {
    final snap = snapshot(run: run);
    final fresh = <AchievementDef>[];
    final stamp = _now().millisecondsSinceEpoch;
    for (final d in defs) {
      if (snap.unlocked.contains(d.id)) continue;
      if (d.measure(snap) >= d.target) fresh.add(d);
    }
    if (fresh.isNotEmpty) {
      store.unlockAchievements({for (final d in fresh) d.id: stamp});
    }
    _refreshPromotion();
    for (final d in fresh) {
      _unlocks.add(d);
    }
    if (fresh.isNotEmpty || run != null) notifyListeners();
    return fresh;
  }

  @override
  void dispose() {
    _unlocks.close();
    super.dispose();
  }
}
