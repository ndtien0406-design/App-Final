// JSON thanh dầm dùng chung cho SQLite và hồ sơ SharedPreferences cũ.
import '../../core/models.dart';

Map<String, dynamic> beamToJson(Beam b) => {
  'id': b.id,
  'from': b.fromId,
  'to': b.toId,
  'length': b.length,
  'cost': b.cost,
  'material': b.material.serializedName,
};

Beam? beamFromJson(Map<String, dynamic> o) {
  final material = o['material'] as String;
  // Loại thanh thủy lực khỏi bản nháp cũ; giữ nguyên các thanh còn lại.
  if (material.toUpperCase() == 'HYDRAULIC') return null;
  return Beam(
    id: o['id'] as String,
    fromId: o['from'] as String,
    toId: o['to'] as String,
    length: (o['length'] as num).toDouble(),
    cost: (o['cost'] as num).toInt(),
    material: BridgeMaterial.fromSerializedName(material),
  );
}
