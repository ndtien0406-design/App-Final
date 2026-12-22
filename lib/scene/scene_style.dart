// Biome palettes and material colors for the quarry.
import '../core/models.dart';

class BiomeLook {
  const BiomeLook({
    required this.cliff,
    required this.band,
    required this.strata,
    required this.sand,
    required this.grass,
    required this.grassEdge,
    required this.foliage,
    required this.mesa,
    required this.mesaBand,
    required this.far,
    required this.farTop,
    required this.water,
    required this.waterDeep,
    required this.sheen,
    required this.foam,
    required this.rock,
    required this.stands,
    required this.grassThreshold,
    required this.cacti,
    required this.bushes,
    required this.pines,
    required this.peaks,
    required this.snow,
  });

  final int cliff;
  final int band;
  final int strata;
  final int sand;
  final int grass;
  final int grassEdge;
  final int foliage;
  final int mesa;
  final int mesaBand;
  final int far;
  final int farTop;
  final int water;
  final int waterDeep;
  final int sheen;
  final int foam;
  final int rock;
  final int stands;
  final double grassThreshold;
  final int cacti;
  final int bushes;
  final int pines;
  final bool peaks;
  final bool snow;
}

/// Scene variant of a level. Levels 11 and 12 share their base biome with
/// earlier levels but get their own palette and set dressing.
extension LevelSceneBiome on Level {
  String get sceneBiome => switch (id) {
    11 => 'railway',
    12 => 'stormport',
    _ => biome,
  };
}

class SceneStyle {
  const SceneStyle._();

  static const int sand = 0xFFC9A06A;
  static const int cliffLight = 0xFF955642;
  static const int cliffDark = 0xFF693B30;
  static const int mesa = 0xFF8F6654;
  static const int water = 0xFF6B7F5E;
  static const int waterDeep = 0xFF3E5143;
  static const int waterClear = 0xFF497E79;
  static const int foam = 0xFFB9B58F;
  static const int dirt = 0xFF8E6B48;
  static const int rock = 0xFF8D6A55;
  static const int cactus = 0xFF66714A;
  static const int dryBush = 0xFF8A7048;

  static const int plank = 0xFFB59566;
  static const int plankAlt = 0xFFA6865A;
  static const int stringer = 0xFF3B3430;
  static const int wood = 0xFFB0702C;
  static const int steel = 0xFF55585C;
  static const int rope = 0xFFD2BC85;
  static const int brass = 0xFFB8893B;
  static const int post = 0xFF4A3526;
  static const int broken = 0xFF7E2F20;
  static const int ghostOk = 0xB37C8A5C;
  static const int ghostBad = 0xB39C4A32;
  static const int ghostOutline = 0x8C2A1D14;

  static const int meadow = 0xFF809360;
  static const int scrub = 0xFF9A925C;
  static const int pine = 0xFF41694F;
  static const int tire = 0xFF26282A;
  static const int rim = 0xFFB6BCC0;
  static const int fence = 0xFF8C7454;
  static const int snowColor = 0xFFD3E1E3;
  static const int iceWater = 0xFF608C9D;
  static const int guideMark = 0xFFFFDA72;
  static const int invalidMark = 0xFFF56A51;

  static const double stressWarning = 0.80;
  static const double stressCritical = 1.0;
  static const int stressAmber = 0xFFC99A3E;
  static const int stressRed = 0xFFB03A28;

  static const int haze = 0x2ED9B988;
  static const int cloud = 0xFFEFE0BF;
  static const int clearance = 0x8CA8402A;

  static const int canvas = 0xFFE6D3AE;
  static const int leather = 0xFF7A4E2D;
  static const int brick = 0xFF9C4A32;
  static const int iron = 0xFF2A1D14;

  static const int wire = 0xFF2E2620;
  static const int bird = 0xFF3A2E28;
  static const int tumble = 0xFFA88A5A;
  static const int flower = 0xFFD9A35A;

  static const BiomeLook _daylight = BiomeLook(
    cliff: cliffLight,
    band: cliffDark,
    strata: 0xFFAD6E4F,
    sand: sand,
    grass: 0xFF809360,
    grassEdge: 0xFFA39A62,
    foliage: 0xFF5E7550,
    mesa: mesa,
    mesaBand: 0xFF7A5345,
    far: 0xFFB8977F,
    farTop: 0xFFC9AB8E,
    water: waterClear,
    waterDeep: waterDeep,
    sheen: 0xFF6E9C8F,
    foam: foam,
    rock: rock,
    stands: 42,
    grassThreshold: -0.08,
    cacti: 9,
    bushes: 12,
    pines: 0,
    peaks: false,
    snow: false,
  );

  static const BiomeLook _sunset = BiomeLook(
    cliff: 0xFFA65B3C,
    band: 0xFF6A3328,
    strata: 0xFFC07A4C,
    sand: 0xFFCF9A5C,
    grass: 0xFF9A925C,
    grassEdge: 0xFFB89E62,
    foliage: 0xFF7D7A48,
    mesa: 0xFF9A5E48,
    mesaBand: 0xFF74402F,
    far: 0xFFB07A68,
    farTop: 0xFFC9937A,
    water: 0xFF3F6A68,
    waterDeep: 0xFF2E4440,
    sheen: 0xFFB08F68,
    foam: 0xFFD2B28A,
    rock: 0xFF8E5A44,
    stands: 16,
    grassThreshold: 0.65,
    cacti: 16,
    bushes: 14,
    pines: 0,
    peaks: false,
    snow: false,
  );

  static const BiomeLook _alpine = BiomeLook(
    cliff: 0xFF8A7B6C,
    band: 0xFF5C524A,
    strata: 0xFFA39483,
    sand: 0xFFB9AD8C,
    grass: 0xFF6F8A5A,
    grassEdge: 0xFF94956A,
    foliage: 0xFF41694F,
    mesa: 0xFF7F7468,
    mesaBand: 0xFF625950,
    far: 0xFF8E979A,
    farTop: 0xFFEDEBE2,
    water: 0xFF4E7F84,
    waterDeep: 0xFF35504F,
    sheen: 0xFF86ABA8,
    foam: 0xFFD9D8C8,
    rock: 0xFF7B746B,
    stands: 42,
    grassThreshold: -0.3,
    cacti: 0,
    bushes: 6,
    pines: 10,
    peaks: true,
    snow: true,
  );

  /// Railway canyon (level 11): red rock, grey ballast, dusty violet haze.
  static const BiomeLook _railway = BiomeLook(
    cliff: 0xFF94472F,
    band: 0xFF572920,
    strata: 0xFFB46A44,
    sand: 0xFFBE8D58,
    grass: 0xFF8A8650,
    grassEdge: 0xFFA8955C,
    foliage: 0xFF6E7243,
    mesa: 0xFF8A4F3E,
    mesaBand: 0xFF6A3A2E,
    far: 0xFFA07060,
    farTop: 0xFFBD8A72,
    water: 0xFF3A5C5C,
    waterDeep: 0xFF28403F,
    sheen: 0xFFA88A68,
    foam: 0xFFCDB08C,
    rock: 0xFF84503D,
    stands: 18,
    grassThreshold: 0.7,
    cacti: 9,
    bushes: 12,
    pines: 0,
    peaks: false,
    snow: false,
  );

  /// Storm harbour (level 12): cold wet slate cliffs, dark pines, no snow.
  static const BiomeLook _stormport = BiomeLook(
    cliff: 0xFF5C6268,
    band: 0xFF3A3F46,
    strata: 0xFF6E747A,
    sand: 0xFF8E8A78,
    grass: 0xFF4F6A4E,
    grassEdge: 0xFF6A7656,
    foliage: 0xFF2E4A3E,
    mesa: 0xFF565C62,
    mesaBand: 0xFF3E4348,
    far: 0xFF6A7580,
    farTop: 0xFF8A949C,
    water: 0xFF2F4E5A,
    waterDeep: 0xFF1C2F38,
    sheen: 0xFF6A8E96,
    foam: 0xFFCFD6D4,
    rock: 0xFF565A5E,
    stands: 12,
    grassThreshold: -0.2,
    cacti: 0,
    bushes: 6,
    pines: 4,
    peaks: true,
    snow: false,
  );

  static BiomeLook look(String biome) => switch (biome) {
    'sunset' => _sunset,
    'alpine' => _alpine,
    'railway' => _railway,
    'stormport' => _stormport,
    _ => _daylight,
  };

  static List<int> sky(String biome) => switch (biome) {
    'sunset' || 'railway' => const [0xFF8C6F6A, 0xFFC08A5E, 0xFFE3B77E],
    'alpine' || 'stormport' => const [0xFF8A969A, 0xFFB9B29C, 0xFFDCC9A2],
    _ => const [0xFF508AB0, 0xFF92B9C3, 0xFFE6D3AE],
  };

  static const double sunR = 1.0;
  static const double sunG = 0.86;
  static const double sunB = 0.66;
  static const double sunX = 0.2;
  static const double sunY = -0.55;
  static const double sunZ = -0.6;

  // ---- lighting palette (time-of-day; LightRig uses these as anchors) ----
  static const int sunDawn = 0xFFFA9485; // cold pink
  static const int sunRise = 0xFFFFA866;
  static const int sunMorning = 0xFFFFE6BD;
  static const int sunNoon = 0xFFFFF2D6; // harsh, bleached
  static const int sunGolden = 0xFFFFC775;
  static const int sunSetGlow = 0xFFFF8433;
  static const int sunSetPeak = 0xFFFF611A; // red-orange blaze
  static const int sunDusk = 0xFF8C73D9; // blue-violet
  static const int moon = 0xFF80A3FF;

  // Cool shadow fill and warm sand bounce used by the hemisphere light.
  static const int shadowCool = 0xFF506CA8;
  static const int sandBounce = 0xFFAD8560;

  // Renderer constants.
  static const double aoStrength = 0.22;
  static const double wrapMin = 0.12;
  static const double wrapMax = 0.32;
  static const double rimScale = 0.42;
  static const double fogStartDistance = 11.0;
  static const double fogRange = 62.0;

  /// Colour of the sun for a clock time (0..24), for UI tints and effects.
  static int sunColorAt(double timeOfDay) {
    const stops = <(double, int)>[
      (0.0, moon),
      (4.6, moon),
      (5.5, sunDawn),
      (6.2, sunRise),
      (7.5, sunMorning),
      (12.0, sunNoon),
      (15.0, sunMorning),
      (16.5, sunGolden),
      (17.4, sunSetGlow),
      (18.0, sunSetPeak),
      (18.6, sunDusk),
      (19.6, moon),
      (24.0, moon),
    ];
    final t = timeOfDay % 24.0;
    for (var i = 0; i + 1 < stops.length; i++) {
      final (t0, c0) = stops[i];
      final (t1, c1) = stops[i + 1];
      if (t >= t0 && t <= t1) {
        final u = (t - t0) / (t1 - t0);
        return blendArgb(c0, c1, u * u * (3 - 2 * u));
      }
    }
    return moon;
  }

  // Retain part of the direct light response in shadowed areas.
  static const double shadowSunVisibility = 0.36;

  static int alpha8(int argb) => (argb >>> 24) & 0xFF;

  static int blendArgb(int a, int b, double t) {
    int ch(int shift) =>
        ((((a >> shift) & 0xFF) * (1.0 - t) + ((b >> shift) & 0xFF) * t)
            .toInt()) &
        0xFF;
    // Shadow shading keeps the material's alpha, including opaque faces
    // that need to remain in the depth-writing pass.
    final alpha = alpha8(a) == alpha8(b) ? alpha8(a) : ch(24);
    return (alpha << 24) | (ch(16) << 16) | (ch(8) << 8) | ch(0);
  }

  static final List<int> _stressColors = List<int>.generate(
    8,
    (i) => blendArgb(stressAmber, stressRed, i / 7.0),
  );

  static int? stressColor(double? ratio) {
    if (ratio == null || ratio < stressWarning) return null;
    final intensity =
        ((ratio - stressWarning) / (stressCritical - stressWarning)).clamp(
          0.0,
          1.0,
        );
    return _stressColors[(intensity * 7).toInt()];
  }

  static int materialColor(BridgeMaterial m) => switch (m) {
    BridgeMaterial.road => plank,
    BridgeMaterial.wood => wood,
    BridgeMaterial.steel => steel,
    BridgeMaterial.cable => rope,
    BridgeMaterial.hydraulic => brass,
  };
}
