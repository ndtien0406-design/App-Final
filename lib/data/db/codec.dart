// Mã hóa/giải mã JSON của thanh dầm và màn tự tạo (cột `beams_json`,
// `custom_levels.json`). Định dạng GIỮ NGUYÊN như bản dùng SharedPreferences
// để dữ liệu cũ đọc lại được và để migration không phải chuyển đổi.
import '../../core/models.dart';

Map<String, dynamic> beamToJson(Beam b) => {
  'id': b.id,
  'from': b.fromId,
  'to': b.toId,
  'length': b.length,
  'cost': b.cost,
  'material': b.material.serializedName,
  if (b.hydraulicTargetStrain != null) 'strain': b.hydraulicTargetStrain,
};

Beam beamFromJson(Map<String, dynamic> o) => Beam(
  id: o['id'] as String,
  fromId: o['from'] as String,
  toId: o['to'] as String,
  length: (o['length'] as num).toDouble(),
  cost: (o['cost'] as num).toInt(),
  material: BridgeMaterial.fromSerializedName(o['material'] as String),
  hydraulicTargetStrain: (o['strain'] as num?)?.toDouble(),
);

Map<String, dynamic> levelToJson(Level l) => {
  'id': l.id,
  'name': l.name,
  'subtitle': l.subtitle,
  'description': l.description,
  'biome': l.biome,
  'budget': l.budget,
  'start': l.startAnchorId,
  'end': l.endAnchorId,
  'gw': l.gridWidth,
  'gh': l.gridHeight,
  'unitRate': l.unitRate,
  'maxLen': l.maxBeamLength,
  if (l.vehicleWeight != null) 'weight': l.vehicleWeight,
  'anchors': l.anchors
      .map(
        (a) => {
          'id': a.id,
          'x': a.x,
          'y': a.y,
          'ground': a.isGround,
          'start': a.isStart,
          'end': a.isEnd,
          'split': a.isSplitJoint,
        },
      )
      .toList(),
  'obstacles': l.obstacles
      .map(
        (o) => {
          'id': o.id,
          'x': o.x,
          'y': o.y,
          'w': o.width,
          'h': o.height,
          'label': o.label ?? '',
          'type': o.type ?? '',
        },
      )
      .toList(),
  'vehicle_start': l.vehicleStart.serializedName,
  if (l.dirtApproach != null)
    'dirt_approach': {
      'run': l.dirtApproach!.run,
      'drop': l.dirtApproach!.drop,
      'apron': l.dirtApproach!.apron,
      'speed_boost': l.dirtApproach!.speedBoost,
    },
  'convoy': [l.testVehicle]
      .map(
        (v) => {
          'id': v.id,
          'name': v.name,
          'type': v.type.serializedName,
          'weight': v.weight,
          'speed': v.speed,
          'delay': v.delaySeconds,
          'color': v.color,
        },
      )
      .toList(),
  'stars': l.starCheckpoints
      .map((s) => {'id': s.id, 'x': s.x, 'y': s.y, 'label': s.label ?? ''})
      .toList(),
  if (l.boatChallenge != null)
    'boat': {
      'x': l.boatChallenge!.x,
      'y': l.boatChallenge!.minClearanceY,
      'label': l.boatChallenge!.label ?? '',
    },
};

Level levelFromJson(Map<String, dynamic> o) {
  final anchorsRaw = (o['anchors'] as List?) ?? const [];
  final obsRaw = (o['obstacles'] as List?) ?? const [];
  final convoyRaw = (o['convoy'] as List?) ?? const [];
  final starsRaw = (o['stars'] as List?) ?? const [];
  final da = o['dirt_approach'] as Map<String, dynamic>?;
  final boat = o['boat'] as Map<String, dynamic>?;

  return Level(
    id: (o['id'] as num).toInt(),
    name: o['name'] as String,
    subtitle: o['subtitle'] as String,
    description: o['description'] as String,
    budget: (o['budget'] as num).toInt(),
    startAnchorId: o['start'] as String,
    endAnchorId: o['end'] as String,
    anchors: anchorsRaw.map((e) {
      final m = e as Map<String, dynamic>;
      return Anchor(
        id: m['id'] as String,
        x: (m['x'] as num).toDouble(),
        y: (m['y'] as num).toDouble(),
        isGround: (m['ground'] as bool?) ?? false,
        isStart: (m['start'] as bool?) ?? false,
        isEnd: (m['end'] as bool?) ?? false,
        isSplitJoint: (m['split'] as bool?) ?? false,
      );
    }).toList(),
    obstacles: obsRaw.map((e) {
      final m = e as Map<String, dynamic>;
      return Obstacle(
        id: m['id'] as String,
        x: (m['x'] as num).toDouble(),
        y: (m['y'] as num).toDouble(),
        width: (m['w'] as num).toDouble(),
        height: (m['h'] as num).toDouble(),
        label: m['label'] as String?,
        type: m['type'] as String?,
      );
    }).toList(),
    gridWidth: (o['gw'] as num).toInt(),
    gridHeight: (o['gh'] as num).toInt(),
    unitRate: (o['unitRate'] as num).toInt(),
    maxBeamLength: (o['maxLen'] as num).toDouble(),
    biome: (o['biome'] as String?) ?? 'daylight',
    vehicleWeight: (o['weight'] as num?)?.toDouble(),
    vehicleStart: VehicleStart.fromSerializedName(
      o['vehicle_start'] as String?,
    ),
    dirtApproach: da != null
        ? DirtApproach(
            run: (da['run'] as num).toDouble(),
            drop: (da['drop'] as num).toDouble(),
            apron: (da['apron'] as num).toDouble(),
            speedBoost: (da['speed_boost'] as num?)?.toDouble() ?? 1.15,
          )
        : null,
    convoy: convoyRaw.take(1).map((e) {
      final m = e as Map<String, dynamic>;
      return VehicleSpec(
        id: m['id'] as String,
        name: m['name'] as String,
        type: VehicleType.fromSerializedName(m['type'] as String),
        weight: (m['weight'] as num).toDouble(),
        speed: (m['speed'] as num).toDouble(),
        delaySeconds: (m['delay'] as num).toDouble(),
        color: (m['color'] as num).toInt(),
      );
    }).toList(),
    starCheckpoints: starsRaw.map((e) {
      final m = e as Map<String, dynamic>;
      return StarCheckpoint(
        id: m['id'] as String,
        x: (m['x'] as num).toDouble(),
        y: (m['y'] as num).toDouble(),
        label: m['label'] as String?,
      );
    }).toList(),
    boatChallenge: boat != null
        ? BoatChallenge(
            enabled: true,
            x: (boat['x'] as num).toDouble(),
            minClearanceY: (boat['y'] as num).toDouble(),
            label: boat['label'] as String?,
          )
        : null,
    isCustom: true,
  );
}
