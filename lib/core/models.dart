// Bridge materials, entities, and simulation data.
import 'dart:math' as math;

enum BridgeMaterial {
  road(
    shortName: 'Mặt đường',
    unitRate: 100,
    maxLength: 1.2,
    maxStressThreshold: 0.15,
    stiffnessK: 32000.0,
    dampingC: 340.0,
    massPerMeter: 16.0,
    color: 0xFFF59E0B,
    isRoadSurface: true,
  ),
  wood(
    shortName: 'Gỗ',
    unitRate: 80,
    maxLength: 2.3,
    maxStressThreshold: 0.14,
    stiffnessK: 25000.0,
    dampingC: 280.0,
    massPerMeter: 12.0,
    color: 0xFFD97706,
  ),
  steel(
    shortName: 'Thép',
    unitRate: 150,
    maxLength: 2.8,
    maxStressThreshold: 0.24,
    stiffnessK: 85000.0,
    dampingC: 420.0,
    massPerMeter: 26.0,
    color: 0xFF38BDF8,
  ),
  cable(
    shortName: 'Cáp',
    unitRate: 60,
    maxLength: 3.6,
    maxStressThreshold: 0.20,
    stiffnessK: 45000.0,
    dampingC: 260.0,
    massPerMeter: 8.0,
    color: 0xFFA855F7,
    tensionOnly: true,
  ),
  hydraulic(
    shortName: 'Thủy lực',
    unitRate: 170,
    maxLength: 2.8,
    maxStressThreshold: 0.26,
    stiffnessK: 78000.0,
    dampingC: 460.0,
    massPerMeter: 24.0,
    color: 0xFF06B6D4,
    hydraulicStrokeRatio: -0.32,
  );

  const BridgeMaterial({
    required this.shortName,
    required this.unitRate,
    required this.maxLength,
    required this.maxStressThreshold,
    required this.stiffnessK,
    required this.dampingC,
    required this.massPerMeter,
    required this.color,
    this.tensionOnly = false,
    this.isRoadSurface = false,
    this.hydraulicStrokeRatio = 0.0,
  });

  final String shortName;
  final int unitRate;
  final double maxLength;
  final double maxStressThreshold;
  final double stiffnessK;
  final double dampingC;
  final double massPerMeter;
  final int color;
  final bool tensionOnly;
  final bool isRoadSurface;
  final double hydraulicStrokeRatio;

  String get serializedName => name.toUpperCase();

  static BridgeMaterial fromSerializedName(String raw) {
    final upper = raw.toUpperCase();
    for (final m in BridgeMaterial.values) {
      if (m.serializedName == upper) return m;
    }
    return BridgeMaterial.road;
  }
}

class GridPoint {
  const GridPoint(this.x, this.y);
  final double x;
  final double y;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GridPoint && x == other.x && y == other.y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'Point($x, $y)';
}

class Anchor {
  const Anchor({
    required this.id,
    required this.x,
    required this.y,
    this.isGround = false,
    this.isStart = false,
    this.isEnd = false,
    this.isSplitJoint = false,
  });

  final String id;
  final double x;
  final double y;
  final bool isGround;
  final bool isStart;
  final bool isEnd;
  final bool isSplitJoint;

  Anchor copyWith({
    String? id,
    double? x,
    double? y,
    bool? isGround,
    bool? isStart,
    bool? isEnd,
    bool? isSplitJoint,
  }) {
    return Anchor(
      id: id ?? this.id,
      x: x ?? this.x,
      y: y ?? this.y,
      isGround: isGround ?? this.isGround,
      isStart: isStart ?? this.isStart,
      isEnd: isEnd ?? this.isEnd,
      isSplitJoint: isSplitJoint ?? this.isSplitJoint,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Anchor &&
          id == other.id &&
          x == other.x &&
          y == other.y &&
          isGround == other.isGround &&
          isStart == other.isStart &&
          isEnd == other.isEnd &&
          isSplitJoint == other.isSplitJoint;

  @override
  int get hashCode =>
      Object.hash(id, x, y, isGround, isStart, isEnd, isSplitJoint);
}

class Beam {
  const Beam({
    required this.id,
    required this.fromId,
    required this.toId,
    required this.length,
    required this.cost,
    this.material = BridgeMaterial.road,
    this.hydraulicTargetStrain,
  });

  final String id;
  final String fromId;
  final String toId;
  final double length;
  final int cost;
  final BridgeMaterial material;
  final double? hydraulicTargetStrain;

  Beam copyWith({
    String? id,
    String? fromId,
    String? toId,
    double? length,
    int? cost,
    BridgeMaterial? material,
    double? hydraulicTargetStrain,
  }) {
    return Beam(
      id: id ?? this.id,
      fromId: fromId ?? this.fromId,
      toId: toId ?? this.toId,
      length: length ?? this.length,
      cost: cost ?? this.cost,
      material: material ?? this.material,
      hydraulicTargetStrain:
          hydraulicTargetStrain ?? this.hydraulicTargetStrain,
    );
  }

  bool spans(Beam other) =>
      (fromId == other.fromId && toId == other.toId) ||
      (fromId == other.toId && toId == other.fromId);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Beam &&
          id == other.id &&
          fromId == other.fromId &&
          toId == other.toId &&
          length == other.length &&
          cost == other.cost &&
          material == other.material &&
          hydraulicTargetStrain == other.hydraulicTargetStrain;

  @override
  int get hashCode => Object.hash(
    id,
    fromId,
    toId,
    length,
    cost,
    material,
    hydraulicTargetStrain,
  );
}

class Obstacle {
  const Obstacle({
    required this.id,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.label,
    this.type,
  });

  final String id;
  final double x;
  final double y;
  final double width;
  final double height;
  final String? label;
  final String? type;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Obstacle &&
          id == other.id &&
          x == other.x &&
          y == other.y &&
          width == other.width &&
          height == other.height &&
          label == other.label &&
          type == other.type;

  @override
  int get hashCode => Object.hash(id, x, y, width, height, label, type);
}

enum VehicleType {
  sports('Xe thể thao'),
  suv('Xe bán tải'),
  delivery('Xe tải van'),
  truck('Xe tải nặng'),
  firetruck('Xe cứu hỏa');

  const VehicleType(this.label);
  final String label;

  String get serializedName => name.toUpperCase();

  static VehicleType fromSerializedName(String raw) {
    final upper = raw.toUpperCase();
    for (final v in VehicleType.values) {
      if (v.serializedName == upper) return v;
    }
    return VehicleType.suv;
  }
}

class VehicleSpec {
  const VehicleSpec({
    required this.id,
    required this.name,
    required this.type,
    required this.weight,
    required this.speed,
    required this.delaySeconds,
    required this.color,
  });

  final String id;
  final String name;
  final VehicleType type;
  final double weight;
  final double speed;
  final double delaySeconds;
  final int color;
}

class BoatChallenge {
  const BoatChallenge({
    required this.enabled,
    required this.x,
    required this.minClearanceY,
    this.width,
    this.label,
  });

  final bool enabled;
  final double x;
  final double minClearanceY;
  final double? width;
  final String? label;
}

enum VehicleStart {
  approach('Đầu dốc lấy đà', null),
  near('Ngay đầu cầu', 0.45),
  road('Trên đường dẫn', 1.35),
  outpost('Từ trạm xa', 2.65);

  const VehicleStart(this.label, this.distance);
  final String label;
  final double? distance;

  String get serializedName => name.toUpperCase();

  static VehicleStart fromSerializedName(String? raw) {
    if (raw == null || raw.isEmpty) return VehicleStart.approach;
    final upper = raw.toUpperCase();
    for (final s in VehicleStart.values) {
      if (s.serializedName == upper) return s;
    }
    return VehicleStart.approach;
  }
}

class DirtApproach {
  const DirtApproach({
    required this.run,
    required this.drop,
    required this.apron,
    this.speedBoost = 1.15,
  });

  final double run;
  final double drop;
  final double apron;
  final double speedBoost;

  DirtApproach copyWith({
    double? run,
    double? drop,
    double? apron,
    double? speedBoost,
  }) {
    return DirtApproach(
      run: run ?? this.run,
      drop: drop ?? this.drop,
      apron: apron ?? this.apron,
      speedBoost: speedBoost ?? this.speedBoost,
    );
  }

  double progress(double distance) =>
      ((distance - apron) / run).clamp(0.0, 1.0);

  double elevation(double distance) {
    final t = progress(distance);
    return drop * t * t * (3 - 2 * t);
  }
}

class StarCheckpoint {
  const StarCheckpoint({
    required this.id,
    required this.x,
    required this.y,
    this.label,
  });

  final String id;
  final double x;
  final double y;
  final String? label;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StarCheckpoint &&
          id == other.id &&
          x == other.x &&
          y == other.y &&
          label == other.label;

  @override
  int get hashCode => Object.hash(id, x, y, label);
}

class Evidence {
  const Evidence({
    required this.disconnected,
    required this.overBudget,
    required this.successful,
    this.structuralCollapse,
  });

  final List<Beam> disconnected;
  final List<Beam> overBudget;
  final List<Beam> successful;
  final List<Beam>? structuralCollapse;
}

class Level {
  const Level({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.description,
    required this.budget,
    required this.startAnchorId,
    required this.endAnchorId,
    required this.anchors,
    required this.obstacles,
    required this.gridWidth,
    required this.gridHeight,
    required this.unitRate,
    required this.maxBeamLength,
    this.biome = 'daylight',
    this.vehicleWeight,
    this.vehicleMass,
    this.dirtApproach,
    this.convoy = const [],
    this.starCheckpoints = const [],
    this.boatChallenge,
    this.isCustom = false,
    this.presetEvidence,
    this.difficulty = 1,
    this.allowedMaterials = BridgeMaterial.values,
    this.thriftyCost,
    this.sideQuests = const [],
    this.splitJoints = const {},
    this.vehicleStart = VehicleStart.approach,
    this.story,
    this.weather,
    this.timeOfDay,
  });

  final int id;
  final String name;
  final String subtitle;
  final String description;
  final int budget;
  final String startAnchorId;
  final String endAnchorId;
  final List<Anchor> anchors;
  final List<Obstacle> obstacles;
  final int gridWidth;
  final int gridHeight;
  final int unitRate;
  final double maxBeamLength;
  final String biome;
  final double? vehicleWeight;
  final double? vehicleMass;
  final DirtApproach? dirtApproach;
  final List<VehicleSpec> convoy;
  final List<StarCheckpoint> starCheckpoints;
  final BoatChallenge? boatChallenge;
  final bool isCustom;
  final Evidence? presetEvidence;
  final int difficulty;
  final List<BridgeMaterial> allowedMaterials;
  final int? thriftyCost;
  final List<SideQuest> sideQuests;
  final Set<String> splitJoints;
  final VehicleStart vehicleStart;

  /// Lời dẫn của màn (tùy chọn, cho màn giới thiệu).
  final String? story;

  /// Gợi ý thời tiết của màn: tên `WeatherKind` (day, night, rain, storm).
  final String? weather;

  /// Gợi ý giờ trong ngày của màn (0-24), tùy chọn.
  final double? timeOfDay;

  static const Object _unset = Object();

  Level copyWith({
    int? id,
    String? name,
    String? subtitle,
    String? description,
    int? budget,
    String? startAnchorId,
    String? endAnchorId,
    List<Anchor>? anchors,
    List<Obstacle>? obstacles,
    int? gridWidth,
    int? gridHeight,
    int? unitRate,
    double? maxBeamLength,
    String? biome,
    double? vehicleWeight,
    double? vehicleMass,
    Object? dirtApproach = _unset,
    List<VehicleSpec>? convoy,
    List<StarCheckpoint>? starCheckpoints,
    BoatChallenge? boatChallenge,
    bool? isCustom,
    Evidence? presetEvidence,
    int? difficulty,
    List<BridgeMaterial>? allowedMaterials,
    Object? thriftyCost = _unset,
    List<SideQuest>? sideQuests,
    Set<String>? splitJoints,
    VehicleStart? vehicleStart,
    String? story,
    String? weather,
    double? timeOfDay,
  }) {
    return Level(
      id: id ?? this.id,
      name: name ?? this.name,
      subtitle: subtitle ?? this.subtitle,
      description: description ?? this.description,
      budget: budget ?? this.budget,
      startAnchorId: startAnchorId ?? this.startAnchorId,
      endAnchorId: endAnchorId ?? this.endAnchorId,
      anchors: anchors ?? this.anchors,
      obstacles: obstacles ?? this.obstacles,
      gridWidth: gridWidth ?? this.gridWidth,
      gridHeight: gridHeight ?? this.gridHeight,
      unitRate: unitRate ?? this.unitRate,
      maxBeamLength: maxBeamLength ?? this.maxBeamLength,
      biome: biome ?? this.biome,
      vehicleWeight: vehicleWeight ?? this.vehicleWeight,
      vehicleMass: vehicleMass ?? this.vehicleMass,
      dirtApproach: identical(dirtApproach, _unset)
          ? this.dirtApproach
          : dirtApproach as DirtApproach?,
      convoy: convoy ?? this.convoy,
      starCheckpoints: starCheckpoints ?? this.starCheckpoints,
      boatChallenge: boatChallenge ?? this.boatChallenge,
      isCustom: isCustom ?? this.isCustom,
      presetEvidence: presetEvidence ?? this.presetEvidence,
      difficulty: difficulty ?? this.difficulty,
      allowedMaterials: allowedMaterials ?? this.allowedMaterials,
      thriftyCost: identical(thriftyCost, _unset)
          ? this.thriftyCost
          : thriftyCost as int?,
      sideQuests: sideQuests ?? this.sideQuests,
      splitJoints: splitJoints ?? this.splitJoints,
      vehicleStart: vehicleStart ?? this.vehicleStart,
      story: story ?? this.story,
      weather: weather ?? this.weather,
      timeOfDay: timeOfDay ?? this.timeOfDay,
    );
  }

  /// Bản gọn chỉ giữ những gì mô phỏng/kiểm tra luật cần (bỏ lời dẫn, lời giải
  /// mẫu, nhiệm vụ phụ...). Dùng để gửi sang isolate nền cho nhẹ.
  Level compact() => Level(
    id: id,
    name: '',
    subtitle: '',
    description: '',
    budget: budget,
    startAnchorId: startAnchorId,
    endAnchorId: endAnchorId,
    anchors: anchors,
    obstacles: obstacles,
    gridWidth: gridWidth,
    gridHeight: gridHeight,
    unitRate: unitRate,
    maxBeamLength: maxBeamLength,
    biome: biome,
    vehicleWeight: vehicleWeight,
    vehicleMass: vehicleMass,
    dirtApproach: dirtApproach,
    convoy: convoy,
    starCheckpoints: starCheckpoints,
    boatChallenge: boatChallenge,
    isCustom: isCustom,
    difficulty: difficulty,
    allowedMaterials: allowedMaterials,
    thriftyCost: thriftyCost,
    splitJoints: splitJoints,
    vehicleStart: vehicleStart,
  );

  double get vehicleStartDistance =>
      vehicleStart.distance ??
      (dirtApproach != null
          ? dirtApproach!.run + dirtApproach!.apron - 0.25
          : 0.45);

  double get vehicleStartElevation =>
      dirtApproach?.elevation(vehicleStartDistance) ?? 0.0;

  String get vehicleStartLabel =>
      (vehicleStart == VehicleStart.approach && dirtApproach == null)
      ? VehicleStart.near.label
      : vehicleStart.label;

  VehicleSpec get testVehicle => convoy.isNotEmpty
      ? convoy.first
      : VehicleSpec(
          id: 'v1',
          name: VehicleType.suv.label,
          type: VehicleType.suv,
          weight:
              vehicleMass ??
              (vehicleWeight != null ? vehicleWeight! * 220 : 165.0),
          speed: 0.44,
          delaySeconds: 0.0,
          color: 0xFF38BDF8,
        );

  List<int> get budgetStarLimits => [
    budget,
    ((budget + starCostLimit) ~/ 2) ~/ 10 * 10,
    starCostLimit,
  ];

  int get starCostLimit => thriftyCost ?? (budget * 7 ~/ 10);

  String get difficultyName => const [
    'Tập sự',
    'Thợ cầu',
    'Kỹ sư',
    'Kỹ sư trưởng',
    'Bậc thầy',
  ][difficulty.clamp(1, 5) - 1];

  String get title =>
      name.replaceFirst(RegExp(r'^Màn[^:]*:\s*', caseSensitive: false), '');

  String get tag => isCustom ? 'Màn tự tạo' : 'Màn $id';
}

class PlacementCheck {
  const PlacementCheck({
    required this.allowed,
    required this.errorCode,
    required this.reason,
    required this.length,
    required this.cost,
  });

  final bool allowed;
  final String errorCode;
  final String? reason;
  final double length;
  final int cost;
}

class TestResult {
  const TestResult({
    required this.passed,
    required this.isContinuous,
    required this.isWithinBudget,
    required this.totalCost,
    required this.remainingBudget,
    required this.pathAnchorIds,
    required this.pathBeamIds,
    this.unmetReason,
    bool? canRun,
    this.deadEndAnchorIds = const [],
    this.isAnchored = true,
    this.partialBeamIds = const [],
  }) : canRun = canRun ?? passed;

  final bool passed;
  final bool isContinuous;
  final bool isWithinBudget;
  final int totalCost;
  final int remainingBudget;
  final List<String> pathAnchorIds;
  final List<String> pathBeamIds;
  final String? unmetReason;
  final bool canRun;

  /// Khi mặt đường chưa nối liền: các đầu mút cụt của mặt đường đi ra từ bờ
  /// xuất phát (chỗ đứt cần nối tiếp). Rỗng khi đã nối liền.
  final List<String> deadEndAnchorIds;

  /// Mọi thanh kết cấu (không phải mặt đường) đều nối được tới bờ.
  final bool isAnchored;

  /// Khi chưa nối liền: các thanh mặt đường đã nối được từ bờ xuất phát.
  final List<String> partialBeamIds;
}

class LevelProgress {
  const LevelProgress({
    this.isCompleted = false,
    this.lowestCost,
    this.starsEarned = 0,
    this.savedBeams = const [],
  });

  final bool isCompleted;
  final int? lowestCost;
  final int starsEarned;
  final List<Beam> savedBeams;

  LevelProgress copyWith({
    bool? isCompleted,
    int? lowestCost,
    int? starsEarned,
    List<Beam>? savedBeams,
  }) {
    return LevelProgress(
      isCompleted: isCompleted ?? this.isCompleted,
      lowestCost: lowestCost ?? this.lowestCost,
      starsEarned: starsEarned ?? this.starsEarned,
      savedBeams: savedBeams ?? this.savedBeams,
    );
  }
}

class BeamFrame {
  const BeamFrame({
    required this.id,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.material,
    required this.stressRatio,
    required this.isBroken,
    required this.isRoad,
  });

  final String id;
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final BridgeMaterial material;
  final double stressRatio;
  final bool isBroken;
  final bool isRoad;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BeamFrame &&
          id == other.id &&
          x1 == other.x1 &&
          y1 == other.y1 &&
          x2 == other.x2 &&
          y2 == other.y2 &&
          material == other.material &&
          stressRatio == other.stressRatio &&
          isBroken == other.isBroken &&
          isRoad == other.isRoad;

  @override
  int get hashCode =>
      Object.hash(id, x1, y1, x2, y2, material, stressRatio, isBroken, isRoad);
}

class VehicleFrame {
  const VehicleFrame({
    required this.id,
    required this.type,
    required this.color,
    required this.x,
    required this.y,
    required this.angle,
    required this.wheelRotation,
    required this.active,
    this.airborne = false,
  });

  final String id;
  final VehicleType type;
  final int color;
  final double x;
  final double y;
  final double angle;
  final double wheelRotation;
  final bool active;
  final bool airborne;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VehicleFrame &&
          id == other.id &&
          type == other.type &&
          color == other.color &&
          x == other.x &&
          y == other.y &&
          angle == other.angle &&
          wheelRotation == other.wheelRotation &&
          active == other.active &&
          airborne == other.airborne;

  @override
  int get hashCode => Object.hash(
    id,
    type,
    color,
    x,
    y,
    angle,
    wheelRotation,
    active,
    airborne,
  );
}

class StarBreakdown {
  const StarBreakdown({
    required this.completed,
    required this.thrifty,
    required this.safe,
    required this.costLimit,
    required this.stressLimit,
  });

  final bool completed;
  final bool thrifty;
  final bool safe;
  final int costLimit;
  final double stressLimit;

  int get count => (completed ? 1 : 0) + (thrifty ? 1 : 0) + (safe ? 1 : 0);
}

enum QuestType {
  finishWithin,
  peakStressAtMost,
  onlyMaterials,
  buildHeight,
  collapseAtLeast,
}

class SideQuest {
  const SideQuest({
    required this.id,
    required this.type,
    required this.title,
    this.target = 0.0,
    this.materials = const [],
  });

  final String id;
  final QuestType type;
  final String title;
  final double target;
  final List<BridgeMaterial> materials;
}

class QuestResult {
  const QuestResult({required this.quest, required this.done, this.measured});

  final SideQuest quest;
  final bool done;
  final double? measured;
}

enum SimEventType {
  beamBreak,
  vehicleEnterBridge,
  vehicleImpact,
  vehicleSplash,
  debrisSplash,
  beamStrain,
}

class SimEvent {
  const SimEvent({
    required this.type,
    required this.time,
    required this.x,
    required this.y,
    this.id,
    this.intensity = 0.0,
  });

  final SimEventType type;
  final double time;
  final double x;
  final double y;
  final String? id;
  final double intensity;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SimEvent &&
          type == other.type &&
          time == other.time &&
          x == other.x &&
          y == other.y &&
          id == other.id &&
          intensity == other.intensity;

  @override
  int get hashCode => Object.hash(type, time, x, y, id, intensity);
}

class SimFrame {
  const SimFrame({
    required this.time,
    required this.beams,
    required this.vehicles,
    required this.maxStressRatio,
    required this.brokenBeamCount,
    this.boatZProgress,
    this.events = const [],
    this.slowMotion = false,
  });

  final double time;
  final List<BeamFrame> beams;
  final List<VehicleFrame> vehicles;
  final double maxStressRatio;
  final int brokenBeamCount;
  final double? boatZProgress;
  final List<SimEvent> events;
  final bool slowMotion;

  SimFrame copyWith({List<SimEvent>? events}) => SimFrame(
    time: time,
    beams: beams,
    vehicles: vehicles,
    maxStressRatio: maxStressRatio,
    brokenBeamCount: brokenBeamCount,
    boatZProgress: boatZProgress,
    events: events ?? this.events,
    slowMotion: slowMotion,
  );
}

class StressedBeam {
  const StressedBeam({
    required this.rank,
    required this.beamId,
    required this.fromId,
    required this.toId,
    required this.material,
    required this.peakStressRatio,
    required this.didBreak,
  });

  final int rank;
  final String beamId;
  final String fromId;
  final String toId;
  final BridgeMaterial material;
  final double peakStressRatio;
  final bool didBreak;
}

/// Round to the nearest integer, with ties toward positive infinity.
/// Đọc id dạng `<tiền tố>_<x100>_<y100>` (vd `j_95_170`, `t_-20_300`) thành
/// toạ độ theo ô; null nếu sai khuôn. Tương đương `^p_(-?\d+)_(-?\d+)$` nhưng
/// không dùng RegExp (được gọi cho từng đầu thanh ở mỗi lần dựng lại màn).
GridPoint? parseGridId(String id, int prefix) {
  final n = id.length;
  if (n < 5 || id.codeUnitAt(0) != prefix || id.codeUnitAt(1) != 0x5F) {
    return null;
  }
  var i = 2;
  var neg1 = false;
  if (id.codeUnitAt(i) == 0x2D) {
    neg1 = true;
    i++;
  }
  var v1 = 0;
  var d1 = 0;
  while (i < n) {
    final c = id.codeUnitAt(i) - 0x30;
    if (c < 0 || c > 9) break;
    v1 = v1 * 10 + c;
    d1++;
    i++;
  }
  if (d1 == 0 || d1 > 17 || i >= n || id.codeUnitAt(i) != 0x5F) return null;
  i++;
  var neg2 = false;
  if (i < n && id.codeUnitAt(i) == 0x2D) {
    neg2 = true;
    i++;
  }
  var v2 = 0;
  var d2 = 0;
  while (i < n) {
    final c = id.codeUnitAt(i) - 0x30;
    if (c < 0 || c > 9) return null;
    v2 = v2 * 10 + c;
    d2++;
    i++;
  }
  if (d2 == 0 || d2 > 17) return null;
  return GridPoint((neg1 ? -v1 : v1) / 100.0, (neg2 ? -v2 : v2) / 100.0);
}

int roundTiesUp(double v) => (v + 0.5).floor();

double hypot2d(double dx, double dy) => math.sqrt(dx * dx + dy * dy);
