// Campaign levels and example bridge layouts.
import 'geometry.dart';
import 'lattice.dart';
import 'models.dart';

String _id(int x, int y) => 'a_${x}_$y';
Anchor _at(int x, int y) =>
    Anchor(id: _id(x, y), x: x.toDouble(), y: y.toDouble());
Anchor _ground(int x, int y) => _at(x, y).copyWith(isGround: true);
Anchor _start(int x, int y) => _ground(x, y).copyWith(isStart: true);
Anchor _end(int x, int y) => _ground(x, y).copyWith(isEnd: true);
StarCheckpoint _star(String n, double x, double y, String label) =>
    StarCheckpoint(id: n, x: x, y: y, label: label);
VehicleSpec _car(
  String n,
  String name,
  VehicleType type,
  double weight,
  double speed,
  double delay,
  int color,
) => VehicleSpec(
  id: n,
  name: name,
  type: type,
  weight: weight,
  speed: speed,
  delaySeconds: delay,
  color: color,
);

extension LevelChainExtension on Level {
  List<Beam> chain(BridgeMaterial material, String spec) {
    final pairs = <(Anchor, Anchor)>[];
    for (final part in spec.split(';')) {
      final tokens = part.trim().split(' ').where((s) => s.isNotEmpty).toList();
      final pts = tokens.map((p) {
        if (p.contains(',')) {
          final c = p.split(',');
          return Lattice.joint(this, double.parse(c[0]), double.parse(c[1]));
        }
        return anchors.firstWhere((a) => a.id == p);
      }).toList();
      for (var i = 0; i < pts.length - 1; i++) {
        pairs.add((pts[i], pts[i + 1]));
      }
    }
    return pairs.map((pair) {
      final (a, b) = pair;
      final length = hypot2d(b.x - a.x, b.y - a.y);
      return Beam(
        id: '${material.serializedName[0]}:${a.id}-${b.id}',
        fromId: a.id,
        toId: b.id,
        length: length,
        cost: Geometry.beamCost(length, unitRate, material),
        material: material,
      );
    }).toList();
  }
}

String _fmtSec(double seconds) {
  final s = seconds == seconds.roundToDouble()
      ? '${seconds.toInt()}'
      : seconds.toString();
  return s.replaceAll('.', ',');
}

SideQuest _within(double seconds) => SideQuest(
  id: 'time',
  type: QuestType.finishWithin,
  title: 'Xe qua cầu trong ${_fmtSec(seconds)} giây',
  target: seconds,
);

SideQuest _calm(int percent) => SideQuest(
  id: 'stress',
  type: QuestType.peakStressAtMost,
  title: 'Ứng suất đỉnh không quá $percent%',
  target: percent / 100.0,
);

SideQuest _only(String title, List<BridgeMaterial> materials) => SideQuest(
  id: 'materials',
  type: QuestType.onlyMaterials,
  title: title,
  materials: [BridgeMaterial.road, ...materials],
);

SideQuest _tall(int cells) => SideQuest(
  id: 'height',
  type: QuestType.buildHeight,
  title: 'Nối giàn cao hơn mặt cầu $cells ô',
  target: cells.toDouble(),
);

SideQuest _wreck(int percent) => SideQuest(
  id: 'collapse',
  type: QuestType.collapseAtLeast,
  title: 'Thử thách: làm sập ít nhất $percent% cầu',
  target: percent / 100.0,
);

Level _withPresets(Level level, List<Beam> Function(Level) build) {
  final good = build(level);
  final deck = good.where((b) => b.material == BridgeMaterial.road).toList();
  final over = [...good];
  final nonRoad = level.allowedMaterials.where((m) => !m.isRoadSurface).toList()
    ..sort((a, b) => b.unitRate.compareTo(a.unitRate));
  final pricey = nonRoad.first;
  var total = over.fold<int>(0, (sum, b) => sum + b.cost);
  for (final a in level.anchors) {
    if (total > level.budget) break;
    for (final b in level.anchors) {
      if (total > level.budget) break;
      if (a.id.compareTo(b.id) >= 0 || !(a.isGround || b.isGround)) continue;
      final check = Geometry.validate(a, b, over, level, pricey);
      if (!check.allowed) continue;
      over.add(
        Beam(
          id: 'x:${a.id}-${b.id}',
          fromId: a.id,
          toId: b.id,
          length: check.length,
          cost: check.cost,
          material: pricey,
        ),
      );
      total += check.cost;
    }
  }
  return level.copyWith(
    presetEvidence: Evidence(
      disconnected: deck.take(deck.length ~/ 2).toList(),
      overBudget: over,
      successful: good,
      structuralCollapse: deck,
    ),
  );
}

Level _level1() => _withPresets(
  Level(
    id: 1,
    name: 'Màn 1: Khe Vực Hẹp',
    subtitle: 'Mặt đường và dốc phóng',
    description:
        'Bắc cây cầu gỗ đầu tiên qua khe nước hẹp: chống mặt đường vào hai mỏm đá để chiếc xe địa hình qua êm.',
    story:
        'Chào thợ mới! Cái khe này hẹp thôi nghen, bắc tạm mấy thanh gỗ cho con xe địa hình qua là xong. Đừng coi thường — gỗ yếu là cả xe lẫn cầu xuống nước hết đó.',
    weather: 'day',
    timeOfDay: 8.0,
    budget: 1180,
    thriftyCost: 940,
    startAnchorId: _id(0, 2),
    endAnchorId: _id(4, 2),
    gridWidth: 5,
    gridHeight: 5,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'daylight',
    vehicleWeight: 0.75,
    dirtApproach: const DirtApproach(run: 3.65, drop: 1.42, apron: 0.5),
    convoy: [
      _car(
        'v1',
        'Xe Địa Hình SUV',
        VehicleType.suv,
        0.75,
        0.44,
        0.0,
        0xFFF59E0B,
      ),
    ],
    starCheckpoints: [
      _star('star_1_1', 1.5, 2.0, 'Sao Nhịp Trái'),
      _star('star_1_2', 2.5, 2.0, 'Sao Nhịp Phải'),
    ],
    anchors: [
      _ground(0, 0),
      _ground(4, 0),
      _start(0, 2),
      _end(4, 2),
      _ground(0, 3),
      _ground(4, 3),
    ],
    obstacles: const [
      Obstacle(
        id: 'water_1',
        x: 0.5,
        y: 3.5,
        width: 3.0,
        height: 1.5,
        label: 'Vực nước sâu',
        type: 'water',
      ),
    ],
    sideQuests: [_within(4.5), _calm(60), _tall(1)],
    difficulty: 1,
    allowedMaterials: const [BridgeMaterial.road, BridgeMaterial.wood],
  ),
  (l) => [
    ...l.chain(BridgeMaterial.road, '0,2 1,2 2,2 3,2 4,2'),
    ...l.chain(BridgeMaterial.wood, '0,3 1,2; 0,3 2,2; 4,3 3,2; 4,3 2,2'),
  ],
);

Level _level2() => _withPresets(
  Level(
    id: 2,
    name: 'Màn 2: Vách Đá Lệch Tầng',
    subtitle: 'Giàn tam giác',
    description:
        'Cầu dốc lên bờ cao, xe tải van chở nặng hơn. Đỡ từng khớp mặt đường bằng giàn gỗ tam giác bám vào các mỏm đá.',
    story:
        'Bờ bên kia cao hơn bờ bên này một khúc, mà xe tải van chở đầy hàng cho tiệm tạp hóa. Làm giàn tam giác cho chắc, đường dốc là chỗ dễ trượt lắm.',
    weather: 'day',
    timeOfDay: 15.5,
    budget: 1270,
    thriftyCost: 1060,
    startAnchorId: _id(0, 3),
    endAnchorId: _id(5, 2),
    gridWidth: 6,
    gridHeight: 6,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'sunset',
    vehicleStart: VehicleStart.road,
    convoy: [
      _car(
        'v1',
        'Xe Tải Van Chở Hàng',
        VehicleType.delivery,
        1.2,
        0.44,
        0.0,
        0xFFF59E0B,
      ),
    ],
    starCheckpoints: [
      _star('star_2_1', 2.5, 2.5, 'Sao Đèo Dốc'),
      _star('star_2_2', 4.0, 2.0, 'Sao Đỉnh Đồi'),
    ],
    anchors: [
      _ground(0, 1),
      _ground(5, 0),
      _start(0, 3),
      _end(5, 2),
      const Anchor(id: 'g0', x: 0.0, y: 3.7, isGround: true),
      const Anchor(id: 'g5', x: 5.0, y: 3.2, isGround: true),
      const Anchor(id: 'g2', x: 2.5, y: 4.1, isGround: true),
    ],
    obstacles: const [
      Obstacle(
        id: 'cliff_left',
        x: 0.8,
        y: 4.2,
        width: 3.4,
        height: 1.8,
        label: 'Vực sâu ngập bùn',
        type: 'abyss',
      ),
    ],
    sideQuests: [_within(5.2), _calm(74), _tall(1)],
    difficulty: 2,
    allowedMaterials: const [BridgeMaterial.road, BridgeMaterial.wood],
  ),
  (l) => [
    ...l.chain(BridgeMaterial.road, '0,3 1,2.8 2,2.6 3,2.4 4,2.2 5,2'),
    ...l.chain(BridgeMaterial.wood, '0,1 1,2.8; g2 2,2.6; g2 3,2.4; g5 4,2.2'),
  ],
);

Level _level3() => _withPresets(
  Level(
    id: 3,
    name: 'Màn 3: Cầu Treo Qua Sông',
    subtitle: 'Neo trên và dây cáp',
    description:
        'Không còn chỗ chống từ bên dưới. Kéo cáp từ hai cột neo cao xuống treo từng khớp mặt đường.',
    story:
        'Sông này chảy xiết, hổng đặt nổi cái trụ nào dưới nước. Mình treo cầu từ trên cao: cáp nhẹ, rẻ, kéo căng là gánh được xe tải nặng.',
    weather: 'day',
    timeOfDay: 11.0,
    budget: 1240,
    thriftyCost: 1110,
    startAnchorId: _id(0, 2),
    endAnchorId: _id(5, 2),
    gridWidth: 6,
    gridHeight: 5,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'daylight',
    vehicleStart: VehicleStart.near,
    convoy: [
      _car(
        'v1',
        'Xe Tải Hạng Nặng',
        VehicleType.truck,
        1.5,
        0.43,
        0.0,
        0xFF10B981,
      ),
    ],
    starCheckpoints: [_star('star_3_1', 2.5, 2.0, 'Sao Tâm Cầu')],
    anchors: [_ground(0, 0), _ground(5, 0), _start(0, 2), _end(5, 2)],
    obstacles: const [
      Obstacle(
        id: 'river_3',
        x: 0.5,
        y: 3.5,
        width: 4.5,
        height: 1.5,
        label: 'Dòng nước chảy xiết',
        type: 'water',
      ),
    ],
    sideQuests: [
      _within(4.1),
      _calm(71),
      _only('Chỉ dùng mặt đường và cáp', const [BridgeMaterial.cable]),
    ],
    difficulty: 3,
    allowedMaterials: const [
      BridgeMaterial.road,
      BridgeMaterial.wood,
      BridgeMaterial.cable,
    ],
  ),
  (l) => [
    ...l.chain(BridgeMaterial.road, '0,2 1,2 2,2 3,2 4,2 5,2'),
    ...l.chain(BridgeMaterial.cable, '0,0 1,2; 0,0 2,2; 5,0 4,2; 5,0 3,2'),
  ],
);

Level _level4() => _withPresets(
  Level(
    id: 4,
    name: 'Màn 4: Trụ Đảo Giữa Vực',
    subtitle: 'Dầm thép',
    description:
        'Hai nhịp qua trụ đá cho xe cứu hỏa hạng nặng. Không dùng cáp: chống nhịp từ chân trụ và hai cột bờ, chỗ gỗ không đủ thì dùng thép.',
    story:
        'Xe cứu hỏa chạy gấp tới đám cháy bên kia sông, nặng ơi là nặng! Có cái trụ đá giữa vực để tựa, nhưng gỗ không gánh nổi — tới lúc xài thép rồi nghen.',
    weather: 'day',
    timeOfDay: 17.0,
    budget: 1630,
    thriftyCost: 1270,
    startAnchorId: _id(0, 2),
    endAnchorId: _id(6, 2),
    gridWidth: 7,
    gridHeight: 6,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'sunset',
    vehicleStart: VehicleStart.near,
    convoy: [
      _car(
        'v1',
        'Xe Cứu Hỏa Chủ Lực',
        VehicleType.firetruck,
        1.36,
        0.57,
        0.0,
        0xFFEF4444,
      ),
    ],
    starCheckpoints: [
      _star('star_4_1', 1.5, 2.0, 'Sao Nhịp Tây'),
      _star('star_4_2', 3.0, 2.0, 'Sao Trụ Đảo'),
      _star('star_4_3', 4.5, 2.0, 'Sao Nhịp Đông'),
    ],
    anchors: [
      _ground(0, 0),
      _ground(6, 0),
      _start(0, 2),
      _ground(3, 2),
      _end(6, 2),
      _ground(0, 3),
      _ground(3, 3),
      _ground(6, 3),
    ],
    obstacles: const [
      Obstacle(
        id: 'water_left',
        x: 0.5,
        y: 3.5,
        width: 2.2,
        height: 2.0,
        label: 'Vực nước Tây',
        type: 'water',
      ),
      Obstacle(
        id: 'water_right',
        x: 3.8,
        y: 3.5,
        width: 2.2,
        height: 2.0,
        label: 'Vực nước Đông',
        type: 'water',
      ),
    ],
    sideQuests: [
      _calm(77),
      _only('Không dùng gỗ: chỉ mặt đường và thép', const [
        BridgeMaterial.steel,
      ]),
      _tall(1),
    ],
    difficulty: 4,
    allowedMaterials: const [
      BridgeMaterial.road,
      BridgeMaterial.wood,
      BridgeMaterial.steel,
    ],
  ),
  (l) => [
    ...l.chain(BridgeMaterial.road, '0,2 1,2 2,2 3,2 4,2 5,2 6,2'),
    ...l.chain(BridgeMaterial.steel, '0,3 1,2; 3,3 2,2; 3,3 4,2; 6,3 5,2'),
  ],
);

Level _level5() => _withPresets(
  Level(
    id: 5,
    name: 'Màn 5: Đá Ngầm & Tàu Lớn',
    subtitle: 'Gầm thoáng cho tàu qua',
    description:
        'Xe rally rời trạm xa. Treo mặt cầu để chừa luồng cho tàu buồm đi qua đá ngầm.',
    story:
        'Sương sớm giăng kín mặt sông, tàu buồm sắp lách qua đá ngầm. Gầm cầu mà thấp là cột buồm quật gãy liền, nên cứ treo cầu lên cho thoáng đường tàu.',
    weather: 'rain',
    timeOfDay: 9.5,
    budget: 1200,
    thriftyCost: 1110,
    startAnchorId: _id(0, 3),
    endAnchorId: _id(5, 3),
    gridWidth: 6,
    gridHeight: 6,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'alpine',
    vehicleStart: VehicleStart.outpost,
    convoy: [
      _car(
        'v1',
        'Xe Thể Thao Rally Tuyết',
        VehicleType.sports,
        1.2,
        0.46,
        0.0,
        0xFF38BDF8,
      ),
    ],
    starCheckpoints: [_star('star_5_1', 2.5, 3.0, 'Sao Giữa Luồng Tàu')],
    boatChallenge: const BoatChallenge(
      enabled: true,
      x: 2.5,
      minClearanceY: 3.45,
      label: 'Luồng tàu buồm: không được có gì dưới gầm cầu',
    ),
    anchors: [
      _ground(0, 0),
      _ground(5, 0),
      _ground(0, 1),
      _ground(5, 1),
      _start(0, 3),
      _end(5, 3),
      _ground(0, 4),
      _ground(5, 4),
    ],
    obstacles: const [
      Obstacle(
        id: 'reef_rock',
        x: 3.7,
        y: 3.8,
        width: 1.0,
        height: 1.2,
        label: 'Đá ngầm nhô cao, nằm ngoài luồng tàu',
        type: 'rock',
      ),
    ],
    sideQuests: [
      _calm(74),
      _only('Chỉ dùng mặt đường và cáp', const [BridgeMaterial.cable]),
      _wreck(20),
    ],
    difficulty: 5,
    allowedMaterials: const [
      BridgeMaterial.road,
      BridgeMaterial.wood,
      BridgeMaterial.cable,
      BridgeMaterial.steel,
    ],
  ),
  (l) => [
    ...l.chain(BridgeMaterial.road, '0,3 1,3 2,3 3,3 4,3 5,3'),
    ...l.chain(BridgeMaterial.cable, '0,1 1,3; 0,1 2,3; 5,1 4,3; 5,1 3,3'),
  ],
);

Level _level6() => _withPresets(
  Level(
    id: 6,
    name: 'Màn 6: Cầu Rút Thủy Lực',
    subtitle: 'Khớp tách và pít-tông',
    description:
        'Khớp mặt đường giữa sông là khớp tách. Pít-tông thủy lực kéo hai cánh cầu lên cho tàu qua, rồi hạ xuống đón xe.',
    story:
        'Tàu cột buồm cao đang vào kênh, cầu phải biết nâng mình lên! Hai pít-tông thủy lực kéo hai cánh cầu dậy, tàu qua rồi mới hạ xuống cho xe chạy.',
    weather: 'day',
    timeOfDay: 7.0,
    budget: 1320,
    thriftyCost: 1160,
    startAnchorId: _id(0, 3),
    endAnchorId: _id(4, 3),
    gridWidth: 5,
    gridHeight: 6,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'alpine',
    vehicleStart: VehicleStart.near,
    convoy: [
      _car(
        'v1',
        'Xe Địa Hình Mở Đường',
        VehicleType.suv,
        1.5,
        0.44,
        2.2,
        0xFF38BDF8,
      ),
    ],
    starCheckpoints: [_star('star_6_1', 2.0, 3.0, 'Sao Khớp Tách Giữa Sông')],
    boatChallenge: const BoatChallenge(
      enabled: true,
      x: 2.0,
      minClearanceY: 2.45,
      label: 'Luồng tàu cột buồm cao: cần nâng cầu bằng thủy lực',
    ),
    anchors: [
      _ground(0, 0),
      _ground(4, 0),
      _ground(0, 1),
      _ground(4, 1),
      _start(0, 3),
      _end(4, 3),
    ],
    obstacles: const [
      Obstacle(
        id: 'canal_6',
        x: 0.6,
        y: 4.1,
        width: 2.8,
        height: 1.5,
        label: 'Kênh tàu biển sâu',
        type: 'water',
      ),
    ],
    sideQuests: [_within(5.6), _calm(72), _wreck(50)],
    difficulty: 5,
    allowedMaterials: BridgeMaterial.values,
    splitJoints: {Lattice.id(2.0, 3.0)},
  ),
  (l) => [
    ...l.chain(BridgeMaterial.road, '0,3 1,3 2,3 3,3 4,3'),
    ...l.chain(BridgeMaterial.cable, '0,3 0.5,2 1,3; 3,2 3,3; 3,2 2,3'),
    ...l.chain(BridgeMaterial.wood, '4,3 3,2'),
    ...l.chain(BridgeMaterial.hydraulic, '0,1 0.5,2; 4,1 3,2'),
  ],
);

const int _kBudget7 = 1250;
const int _kThrifty7 = 1120;
const double _kQuestTime7 = 4.8;
const int _kQuestWreck7 = 25;
const String _kModel7 = '0,3 2,2; 4,3 2,2; 0,0 1,2; 4,0 3,2';

const int _kBudget8 = 2220;
const int _kThrifty8 = 1960;
const double _kQuestTime8 = 8.0;
const int _kQuestCalm8 = 80;
const String _kModel8 =
    '0,0 1,2; 0,0 2,2; tower_450_0 3,2; tower_450_0 4,2; tower_450_0 5,2; tower_450_0 6,2; 9,0 7,2; 9,0 8,2';

const int _kBudget9 = 1160;
const int _kThrifty9 = 1060;
const double _kQuestTime9 = 4.9;
const int _kQuestCalm9 = 90;
const String _kModel9 = 'g5 1,2.2; g2 2,2.4; g2 3,2.6; 5,1 4,2.8';

const int _kBudget10 = 1740;
const int _kThrifty10 = 1640;
const double _kQuestTime10 = 7.9;
const int _kQuestWreck10 = 33;
const String _kModel10 =
    '0,0 1,2; 0,0 2,2; 0,0 3,1.5; 6,0 3,1.5; 6,0 4,2; 6,0 5,2';

Level _level7() => _withPresets(
  Level(
    id: 7,
    name: 'Màn 7: Xe Hàng Qua Khe',
    subtitle: 'Chở nặng qua khe đá',
    description:
        'Xe tải van đầy hàng hạ từ đường dẫn thấp xuống đầu cầu. Gia cố nhịp giữa bằng gỗ để chia tải về hai bờ.',
    story:
        'Chuyến hàng chợ phiên nặng trĩu, xe lăn xuống từ đường dẫn thấp rồi lao thẳng vô cầu. Gia cố nhịp giữa cho khéo để tải chia về hai bờ nghen.',
    weather: 'day',
    timeOfDay: 13.0,
    budget: _kBudget7,
    thriftyCost: _kThrifty7,
    startAnchorId: _id(0, 2),
    endAnchorId: _id(4, 2),
    gridWidth: 5,
    gridHeight: 5,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'daylight',
    dirtApproach: const DirtApproach(
      run: 2.35,
      drop: 0.48,
      apron: 0.65,
      speedBoost: 0.32,
    ),
    convoy: [
      _car(
        'v1',
        'Xe Tải Van Chở Hàng',
        VehicleType.delivery,
        1.2,
        0.44,
        0.0,
        0xFF38BDF8,
      ),
    ],
    starCheckpoints: [_star('star_7_1', 2.0, 2.0, 'Sao Nhịp Giữa')],
    anchors: [
      _ground(0, 0),
      _ground(4, 0),
      _start(0, 2),
      _end(4, 2),
      _ground(0, 3),
      _ground(4, 3),
    ],
    obstacles: const [
      Obstacle(
        id: 'water_7',
        x: 0.5,
        y: 3.5,
        width: 3.0,
        height: 1.5,
        label: 'Vực nước sâu',
        type: 'water',
      ),
    ],
    sideQuests: [_within(_kQuestTime7), _tall(1), _wreck(_kQuestWreck7)],
    difficulty: 2,
    allowedMaterials: const [BridgeMaterial.road, BridgeMaterial.wood],
  ),
  (l) => [
    ...l.chain(BridgeMaterial.road, '0,2 1,2 2,2 3,2 4,2'),
    ...l.chain(BridgeMaterial.wood, _kModel7),
  ],
);

Level _level8() => _withPresets(
  Level(
    id: 8,
    name: 'Màn 8: Tháp Cáp Giữa Sông',
    subtitle: 'Cầu dây văng',
    description:
        'Xe tải nặng qua nhịp rộng 9 ô. Văng cáp từ tháp giữa sông để chia tải dọc mặt cầu.',
    story:
        'Sông rộng chín ô, mưa rả rích hoài. Dựng cái tháp giữa sông rồi văng cáp tỏa ra như cánh quạt, xe tải nặng chạy tới đâu cáp gánh tới đó.',
    weather: 'rain',
    timeOfDay: 14.0,
    budget: _kBudget8,
    thriftyCost: _kThrifty8,
    startAnchorId: _id(0, 2),
    endAnchorId: _id(9, 2),
    gridWidth: 10,
    gridHeight: 5,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'daylight',
    vehicleStart: VehicleStart.near,
    convoy: [
      _car(
        'v1',
        'Xe Tải Hạng Nặng',
        VehicleType.truck,
        1.5,
        0.43,
        0.0,
        0xFF10B981,
      ),
    ],
    starCheckpoints: [
      _star('star_8_1', 1.5, 2.0, 'Sao Nhịp Tây'),
      _star('star_8_2', 7.5, 2.0, 'Sao Nhịp Đông'),
    ],
    anchors: [
      _ground(0, 0),
      const Anchor(id: 'tower_450_0', x: 4.5, y: 0.0, isGround: true),
      _ground(9, 0),
      _start(0, 2),
      _end(9, 2),
    ],
    obstacles: const [
      Obstacle(
        id: 'river_8',
        x: 0.5,
        y: 3.5,
        width: 8.0,
        height: 1.5,
        label: 'Sông rộng chảy xiết',
        type: 'water',
      ),
    ],
    sideQuests: [
      _within(_kQuestTime8),
      _calm(_kQuestCalm8),
      _only('Chỉ dùng mặt đường và cáp', const [BridgeMaterial.cable]),
    ],
    difficulty: 3,
    allowedMaterials: const [
      BridgeMaterial.road,
      BridgeMaterial.wood,
      BridgeMaterial.cable,
    ],
  ),
  (l) => [
    ...l.chain(BridgeMaterial.road, '0,2 1,2 2,2 3,2 4,2 5,2 6,2 7,2 8,2 9,2'),
    ...l.chain(BridgeMaterial.cable, _kModel8),
  ],
);

Level _level9() => _withPresets(
  Level(
    id: 9,
    name: 'Màn 9: Dốc Xuống Thung',
    subtitle: 'Xe lao xuống dốc',
    description:
        'Xe tải van lấy đà trên đường đất rồi lao xuống nhịp cầu dốc. Gia cố cả lối vào lẫn đầu cầu bên thấp.',
    story:
        'Chiều tà, thung lũng đá vụn đỏ như lửa. Xe lấy đà từ trên dốc rồi lao xuống cầu, đầu cầu bên thấp chịu cú đập mạnh nhất — gia cố chỗ đó trước.',
    weather: 'day',
    timeOfDay: 18.0,
    budget: _kBudget9,
    thriftyCost: _kThrifty9,
    startAnchorId: _id(0, 2),
    endAnchorId: _id(5, 3),
    gridWidth: 6,
    gridHeight: 6,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'sunset',
    dirtApproach: const DirtApproach(
      run: 3.25,
      drop: 1.25,
      apron: 0.6,
      speedBoost: 0.72,
    ),
    convoy: [
      _car(
        'v1',
        'Xe Tải Van Chở Hàng',
        VehicleType.delivery,
        1.25,
        0.44,
        0.0,
        0xFFF59E0B,
      ),
    ],
    starCheckpoints: [
      _star('star_9_1', 1.0, 2.0, 'Sao Đỉnh Dốc'),
      _star('star_9_2', 2.5, 2.5, 'Sao Lưng Đèo'),
    ],
    anchors: [
      _ground(0, 0),
      _ground(5, 1),
      _start(0, 2),
      _end(5, 3),
      const Anchor(id: 'g5', x: 0.0, y: 3.2, isGround: true),
      const Anchor(id: 'g0', x: 5.0, y: 3.7, isGround: true),
      const Anchor(id: 'g2', x: 2.5, y: 4.1, isGround: true),
    ],
    obstacles: const [
      Obstacle(
        id: 'cliff_9',
        x: 0.8,
        y: 4.2,
        width: 3.4,
        height: 1.8,
        label: 'Thung lũng đá vụn',
        type: 'abyss',
      ),
    ],
    sideQuests: [_within(_kQuestTime9), _calm(_kQuestCalm9), _tall(1)],
    difficulty: 4,
    allowedMaterials: const [BridgeMaterial.road, BridgeMaterial.wood],
  ),
  (l) => [
    ...l.chain(BridgeMaterial.road, '0,2 1,2.2 2,2.4 3,2.6 4,2.8 5,3'),
    ...l.chain(BridgeMaterial.wood, _kModel9),
  ],
);

Level _level10() => _withPresets(
  Level(
    id: 10,
    name: 'Màn 10: Xe Cứu Hỏa Qua Đèo Tuyết',
    subtitle: 'Cầu treo chịu xe cứu hỏa',
    description:
        'Xe cứu hỏa đổ đèo từ lưng chừng sườn tuyết. Nâng giữa nhịp và giăng cáp từ hai bờ để chia tải khi xe vào cầu.',
    story:
        'Tuyết phủ trắng đèo, xe cứu hỏa hạng nặng từ lưng chừng núi đổ xuống cứu cả bản. Nâng giữa nhịp, giăng cáp hai bờ — cầu phải chịu nổi cú lao đèo.',
    weather: 'rain',
    timeOfDay: 15.0,
    budget: _kBudget10,
    thriftyCost: _kThrifty10,
    startAnchorId: _id(0, 2),
    endAnchorId: _id(6, 2),
    gridWidth: 7,
    gridHeight: 5,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'alpine',
    dirtApproach: const DirtApproach(
      run: 2.8,
      drop: 0.94,
      apron: 0.6,
      speedBoost: 0.48,
    ),
    convoy: [
      _car(
        'v1',
        'Xe Cứu Hỏa Hạng Nặng',
        VehicleType.firetruck,
        2.3,
        0.41,
        0.0,
        0xFFEF4444,
      ),
    ],
    starCheckpoints: [_star('star_10_1', 3.0, 1.5, 'Sao Tâm Cầu Băng')],
    anchors: [_ground(0, 0), _ground(6, 0), _start(0, 2), _end(6, 2)],
    obstacles: const [
      Obstacle(
        id: 'river_10',
        x: 0.5,
        y: 3.5,
        width: 5.0,
        height: 1.5,
        label: 'Sông băng',
        type: 'water',
      ),
    ],
    sideQuests: [
      _within(_kQuestTime10),
      _wreck(_kQuestWreck10),
      _only('Chỉ dùng mặt đường và cáp', const [BridgeMaterial.cable]),
    ],
    difficulty: 5,
    allowedMaterials: const [
      BridgeMaterial.road,
      BridgeMaterial.wood,
      BridgeMaterial.cable,
      BridgeMaterial.steel,
    ],
  ),
  (l) => [
    ...l.chain(BridgeMaterial.road, '0,2 1,2 2,2 3,1.5 4,2 5,2 6,2'),
    ...l.chain(BridgeMaterial.cable, _kModel10),
  ],
);

const int _kBudget11 = 2700;
const int _kThrifty11 = 2450;
const int _kCalm11 = 88;
const String _kModel11 =
    'tower_3 2,2; tower_3 3,2; tower_3 4,2; tower_3 5,2; tower_7 5,2; tower_7 6,2; tower_7 7,2; tower_7 8,2; tower_7 9,2; 0,0 1,2; 10,0 9,2';

const int _kBudget12 = 2230;
const int _kThrifty12 = 1800;
const int _kCalm12 = 80;
const double _kQuestTime12 = 7.2;
const int _kQuestWreck12 = 30;
const String _kModel12Cable =
    '0,3 1,2 1,3; 1,2 2,3; 1,2 3,3; 6,3 5,2; 5,2 5,3; 5,2 4,3; 5,2 3,3; 0,1 2,3; 6,1 4,3';
const String _kModel12Hydraulic = '1,1 1,2; 5,1 5,2';

Level _level11() => _withPresets(
  Level(
    id: 11,
    name: 'Màn 11: Vực Tàu Hỏa',
    subtitle: 'Đầu máy hơi nước qua hẻm trụ gỗ',
    description:
        'Đầu máy hơi nước nặng nhất vùng phải qua hẻm rộng 10 ô, giữa hẻm chỉ còn hai trụ gỗ cũ nhô cao. Dựng cầu và giăng cáp từ đầu trụ để chia tải cho từng nhịp.',
    story:
        'Ông Tám bác tài tàu dặn: "Con Hỏa Mã nặng bằng cả chục xe bán tải, hổng tin thì cứ thử!" '
        'Hai trụ gỗ già giữa hẻm cọt kẹt cả ngày, nhưng đầu trụ còn trụ vững để neo cáp. '
        'Giăng cho khéo nghen, rớt xuống vực là hết chuyến tàu chiều.',
    weather: 'day',
    timeOfDay: 17.6,
    budget: _kBudget11,
    thriftyCost: _kThrifty11,
    startAnchorId: _id(0, 2),
    endAnchorId: _id(10, 2),
    gridWidth: 11,
    gridHeight: 6,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'sunset',
    vehicleStart: VehicleStart.near,
    convoy: [
      _car(
        'v1',
        'Đầu Máy Hơi Nước Hỏa Mã',
        VehicleType.truck,
        3.0,
        0.38,
        0.0,
        0xFF334155,
      ),
    ],
    starCheckpoints: [
      _star('star_11_1', 1.5, 2.0, 'Sao Nhịp Đầu Hẻm'),
      _star('star_11_2', 5.0, 2.0, 'Sao Giữa Hai Trụ'),
      _star('star_11_3', 8.5, 2.0, 'Sao Ga Cuối'),
    ],
    anchors: [
      _ground(0, 0),
      _ground(10, 0),
      _start(0, 2),
      _end(10, 2),
      _ground(0, 3),
      _ground(10, 3),
      _ground(3, 3),
      _ground(7, 3),
      const Anchor(id: 'tower_3', x: 3.0, y: 0.0, isGround: true),
      const Anchor(id: 'tower_7', x: 7.0, y: 0.0, isGround: true),
    ],
    obstacles: const [
      Obstacle(
        id: 'gorge_w',
        x: 0.5,
        y: 3.5,
        width: 2.2,
        height: 2.0,
        label: 'Vực Tây',
        type: 'abyss',
      ),
      Obstacle(
        id: 'gorge_m',
        x: 3.3,
        y: 3.5,
        width: 3.4,
        height: 2.0,
        label: 'Vực Giữa',
        type: 'abyss',
      ),
      Obstacle(
        id: 'gorge_e',
        x: 7.3,
        y: 3.5,
        width: 2.2,
        height: 2.0,
        label: 'Vực Đông',
        type: 'abyss',
      ),
    ],
    sideQuests: [
      _calm(_kCalm11),
      _only('Chỉ dùng mặt đường và cáp', const [BridgeMaterial.cable]),
      _tall(1),
    ],
    difficulty: 5,
    allowedMaterials: const [
      BridgeMaterial.road,
      BridgeMaterial.wood,
      BridgeMaterial.cable,
      BridgeMaterial.steel,
    ],
  ),
  (l) => [
    ...l.chain(
      BridgeMaterial.road,
      '0,2 1,2 2,2 3,2 4,2 5,2 6,2 7,2 8,2 9,2 10,2',
    ),
    ...l.chain(BridgeMaterial.cable, _kModel11),
  ],
);

Level _level12() => _withPresets(
  Level(
    id: 12,
    name: 'Màn 12: Hẻm Bão Đêm',
    subtitle: 'Cầu nâng trong bão',
    description:
        'Đêm bão, tàu hơi nước cột buồm cao ngược hẻm. Nâng hai cánh cầu bằng pít-tông cho tàu lách qua rồi hạ xuống kịp đón chuyến xe tải thuốc cuối đêm.',
    story:
        'Gió gào, sấm rền, nước sông nổi sóng bạc đầu nghen! '
        'Tàu Bão Đêm tới đúng giờ là cầu phải nâng lên liền, không là cột buồm quật gãy nhịp giữa. '
        'Xe tải chở thuốc cho cả thị trấn đang chờ đầu cầu — nâng nhanh, hạ chắc, hổng được sập giữa hẻm.',
    weather: 'storm',
    timeOfDay: 22.5,
    budget: _kBudget12,
    thriftyCost: _kThrifty12,
    startAnchorId: _id(0, 3),
    endAnchorId: _id(6, 3),
    gridWidth: 7,
    gridHeight: 6,
    unitRate: 100,
    maxBeamLength: 2.3,
    biome: 'alpine',
    vehicleStart: VehicleStart.near,
    convoy: [
      _car(
        'v1',
        'Xe Tải Chở Thuốc Đêm',
        VehicleType.truck,
        2.2,
        0.43,
        2.2,
        0xFF38BDF8,
      ),
    ],
    starCheckpoints: [
      _star('star_12_1', 1.5, 3.0, 'Sao Cánh Tây'),
      _star('star_12_2', 3.0, 3.0, 'Sao Khớp Nâng'),
      _star('star_12_3', 4.5, 3.0, 'Sao Cánh Đông'),
    ],
    boatChallenge: const BoatChallenge(
      enabled: true,
      x: 3.0,
      minClearanceY: 2.4,
      label: 'Tàu Bão Đêm cột buồm cao: phải nâng cầu bằng thủy lực',
    ),
    anchors: [
      _start(0, 3),
      _end(6, 3),
      _ground(0, 0),
      _ground(6, 0),
      _ground(0, 1),
      _ground(6, 1),
      _ground(1, 1),
      _ground(5, 1),
    ],
    obstacles: const [
      Obstacle(
        id: 'canal_12',
        x: 0.6,
        y: 4.1,
        width: 4.8,
        height: 1.5,
        label: 'Luồng tàu nổi sóng',
        type: 'water',
      ),
    ],
    sideQuests: [
      _calm(_kCalm12),
      _wreck(_kQuestWreck12),
      _within(_kQuestTime12),
    ],
    difficulty: 5,
    allowedMaterials: BridgeMaterial.values,
    splitJoints: {Lattice.id(3.0, 3.0)},
  ),
  (l) => [
    ...l.chain(BridgeMaterial.road, '0,3 1,3 2,3 3,3 4,3 5,3 6,3'),
    ...l.chain(BridgeMaterial.cable, _kModel12Cable),
    ...l.chain(BridgeMaterial.hydraulic, _kModel12Hydraulic),
  ],
);

List<Level> builtInLevels() => [
  _level1(),
  _level2(),
  _level3(),
  _level4(),
  _level5(),
  _level6(),
  _level7(),
  _level8(),
  _level9(),
  _level10(),
  _level11(),
  _level12(),
];
