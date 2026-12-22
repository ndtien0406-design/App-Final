// Engraved icons and vector path rendering.
import 'package:flutter/widgets.dart';
import 'decor_cache.dart';

enum WesternIconId {
  arrowBack('ArrowBack'),
  listAlt('ListAlt'),
  undo('Undo'),
  redo('Redo'),
  replay('Replay'),
  volumeUp('VolumeUp'),
  volumeOff('VolumeOff'),
  accountTree('AccountTree'),
  acUnit('AcUnit'),
  add('Add'),
  barChart('BarChart'),
  build('Build'),
  check('Check'),
  checkBox('CheckBox'),
  checkBoxOutlineBlank('CheckBoxOutlineBlank'),
  checkCircle('CheckCircle'),
  close('Close'),
  contentCopy('ContentCopy'),
  contentCut('ContentCut'),
  delete('Delete'),
  deleteSweep('DeleteSweep'),
  directionsBoat('DirectionsBoat'),
  edit('Edit'),
  emojiEvents('EmojiEvents'),
  flip('Flip'),
  height('Height'),
  home('Home'),
  inventory2('Inventory2'),
  layers('Layers'),
  lightbulb('Lightbulb'),
  localShipping('LocalShipping'),
  lock('Lock'),
  lockOpen('LockOpen'),
  map('Map'),
  movie('Movie'),
  musicNote('MusicNote'),
  musicOff('MusicOff'),
  openWith('OpenWith'),
  pause('Pause'),
  place('Place'),
  playArrow('PlayArrow'),
  scale('Scale'),
  science('Science'),
  settings('Settings'),
  skipNext('SkipNext'),
  speed('Speed'),
  stop('Stop'),
  straighten('Straighten'),
  terrain('Terrain'),
  timer('Timer'),
  upload('Upload'),
  vibration('Vibration'),
  videocam('Videocam'),
  warning('Warning');

  const WesternIconId(this.glyphKey);
  final String glyphKey;
}

class _WesternGlyph {
  _WesternGlyph(String outline, [String engraving = '', this.metal = true])
    : front = _parseSvgPath(outline)..fillType = PathFillType.evenOdd,
      cuts = engraving.isNotEmpty ? _parseSvgPath(engraving) : null;

  final Path front;
  final Path? cuts;
  final bool metal;
}

Path _parseSvgPath(String d) {
  final path = Path();
  final tokenRe = RegExp(r'[MLHVQAZmlhvqaz]|-?\d*\.?\d+');
  final tokens = tokenRe.allMatches(d).map((m) => m.group(0)!).toList();
  var i = 0;
  var cx = 0.0;
  var cy = 0.0;
  var sx = 0.0;
  var sy = 0.0;
  String cmd = 'M';

  bool isNum(int idx) =>
      idx < tokens.length && !RegExp(r'^[A-Za-z]$').hasMatch(tokens[idx]);
  double nextNum() => double.parse(tokens[i++]);

  while (i < tokens.length) {
    if (!isNum(i)) {
      cmd = tokens[i++];
    }
    switch (cmd) {
      case 'M':
        cx = nextNum();
        cy = nextNum();
        sx = cx;
        sy = cy;
        path.moveTo(cx, cy);
        cmd = 'L';
      case 'm':
        cx += nextNum();
        cy += nextNum();
        sx = cx;
        sy = cy;
        path.moveTo(cx, cy);
        cmd = 'l';
      case 'L':
        cx = nextNum();
        cy = nextNum();
        path.lineTo(cx, cy);
      case 'l':
        cx += nextNum();
        cy += nextNum();
        path.lineTo(cx, cy);
      case 'H':
        cx = nextNum();
        path.lineTo(cx, cy);
      case 'h':
        cx += nextNum();
        path.lineTo(cx, cy);
      case 'V':
        cy = nextNum();
        path.lineTo(cx, cy);
      case 'v':
        cy += nextNum();
        path.lineTo(cx, cy);
      case 'Q':
        final x1 = nextNum();
        final y1 = nextNum();
        cx = nextNum();
        cy = nextNum();
        path.quadraticBezierTo(x1, y1, cx, cy);
      case 'q':
        final x1 = cx + nextNum();
        final y1 = cy + nextNum();
        cx += nextNum();
        cy += nextNum();
        path.quadraticBezierTo(x1, y1, cx, cy);
      case 'A':
        final rx = nextNum();
        final ry = nextNum();
        final rot = nextNum();
        final largeArc = nextNum() != 0;
        final sweep = nextNum() != 0;
        cx = nextNum();
        cy = nextNum();
        path.arcToPoint(
          Offset(cx, cy),
          radius: Radius.elliptical(rx, ry),
          rotation: rot,
          largeArc: largeArc,
          clockwise: sweep,
        );
      case 'Z':
      case 'z':
        path.close();
        cx = sx;
        cy = sy;
      default:
        i++;
    }
  }
  return path;
}

final _WesternGlyph _rivet = _WesternGlyph(
  'M12 2L20 7V16L12 21L4 16V7Z M12 8A3 3 0 1 0 12 14A3 3 0 0 0 12 8Z',
);
final _WesternGlyph _leftTurn = _WesternGlyph(
  'M3 9L10 2V6H15Q22 6 22 13Q22 20 15 20H9V16H15Q18 16 18 13Q18 10 15 10H10V15Z',
  'M10 8H15Q19 8 20 11',
);
final _WesternGlyph _rightTurn = _WesternGlyph(
  'M21 9L14 2V6H9Q2 6 2 13Q2 20 9 20H15V16H9Q6 16 6 13Q6 10 9 10H14V15Z',
  'M14 8H9Q5 8 4 11',
);
const String _padlock =
    'M7 10V8Q7 2 12 2Q17 2 17 8V10H14V8Q14 5 12 5Q10 5 10 8V10Z M4 9H20V19L17 22H7L4 19Z M12 12A2 2 0 0 0 11 16L10 18H14L13 16A2 2 0 0 0 12 12Z';
const String _check = 'M3 12L6 9L10 13L19 4L22 7L10 20Z';
const String _trash = 'M4 7H20L18 21H6Z M4 3H8L9 1H15L16 3H20L21 6H3Z';
const String _volume = 'M3 9H7L16 3V21L7 15H3Z';
const String _plaque = 'M3 4L6 2H18L21 5V18L18 21H6L3 18Z';

final Map<String, _WesternGlyph> _westernGlyphs = {
  'ArrowBack': _WesternGlyph('M2 12L10 4V8H20L22 12L20 16H10V20Z', 'M7 12H18'),
  'ListAlt': _WesternGlyph(_plaque, 'M7 7H17M7 11H17M7 15H14', false),
  'Undo': _leftTurn,
  'Redo': _rightTurn,
  'Replay': _WesternGlyph(
    'M4 3L4 12H13L10 9Q16 4 19 10Q22 16 15 19Q10 21 7 17L4 19Q8 24 16 22Q25 19 22 10Q19 1 8 6Z',
    'M12 7Q18 5 20 11',
  ),
  'VolumeUp': _WesternGlyph(
    '$_volume M17 5Q24 5 23 12Q23 18 17 19L17 16Q20 15 20 12Q20 9 17 8Z',
    'M6 11L12 8V16',
  ),
  'VolumeOff': _WesternGlyph(
    '$_volume M17 8L22 13L23 12L19 8L23 4L22 3Z',
    'M6 11L12 8V16',
  ),
  'AccountTree': _WesternGlyph(
    'M2 17L11 3H14L22 17V21H2Z M6 17H11V9Z M14 9V17H18Z',
    'M5 19H19',
    false,
  ),
  'AcUnit': _WesternGlyph(
    'M10 2H14V8L19 5L21 8L16 12L21 16L19 19L14 16V22H10V16L5 19L3 16L8 12L3 8L5 5L10 8Z',
    'M12 5V19',
  ),
  'Add': _WesternGlyph('M9 3H15V9H21V15H15V21H9V15H3V9H9Z', 'M12 6V12H18'),
  'BarChart': _WesternGlyph(
    'M3 13H8V21H3Z M10 8H15V21H10Z M17 3H22V21H17Z',
    'M5 15V18M12 11V16M19 6V11',
    false,
  ),
  'Build': _WesternGlyph(
    'M3 4Q8 1 12 4L10 7L12 9L15 6Q18 10 14 13L11 14L8 21L5 22L3 20L4 17L8 12Q3 10 3 4Z',
    'M6 18L10 13',
  ),
  'Check': _WesternGlyph(_check, 'M6 12L10 16L19 7'),
  'CheckBox': _WesternGlyph(_plaque, 'M6 12L10 16L18 8'),
  'CheckBoxOutlineBlank': _WesternGlyph('$_plaque M7 7H17V17H7Z'),
  'CheckCircle': _WesternGlyph(
    'M12 2L15 4L19 4L20 8L22 12L20 15L19 19L15 20L12 22L8 20L4 19L4 15L2 12L4 8L5 4L9 4Z',
    'M6 12L10 16L18 8',
  ),
  'Close': _WesternGlyph(
    'M5 3L12 9L19 3L22 6L15 12L22 19L19 22L12 15L5 22L2 19L9 12L2 6Z',
    'M5 6L18 19',
  ),
  'ContentCopy': _WesternGlyph(
    'M3 7L6 4H15V18H3Z M8 2H20V16H17V4H8Z',
    'M6 9H12M6 13H12',
    false,
  ),
  'ContentCut': _WesternGlyph(
    'M3 3L7 2L21 18L20 21L16 20Z M17 2L21 3L11 15L8 21H4L3 17Z M6 17A1 1 0 1 0 6 19A1 1 0 0 0 6 17Z M18 17A1 1 0 1 0 18 19A1 1 0 0 0 18 17Z',
  ),
  'Delete': _WesternGlyph(_trash, 'M8 10L9 18M12 10V18M16 10L15 18'),
  'DeleteSweep': _WesternGlyph(
    'M3 7H16L15 21H5Z M3 3H7L9 1L11 3H16V6H3Z M17 9H22V11H17Z M17 14H21V16H17Z',
    'M7 10L8 18M12 10V18',
  ),
  'DirectionsBoat': _WesternGlyph(
    'M2 16L22 15L18 21H6Z M11 2H13V14H4Z M14 5L20 13H14Z',
    'M6 18L17 17',
    false,
  ),
  'Edit': _WesternGlyph(
    'M3 20L5 13L16 2L21 7L10 19Z M4 20L7 19L5 17Z',
    'M7 14L17 4M13 5L19 11',
    false,
  ),
  'EmojiEvents': _WesternGlyph(
    'M5 4H19V10Q18 15 14 16V18H18V21H6V18H10V16Q6 15 5 10Z M2 6H5V8H4V10L6 11V13Q2 12 2 9Z M19 6H22V9Q22 12 18 13V11L20 10V8H19Z',
    'M9 7H15M12 7V12',
  ),
  'Flip': _WesternGlyph(
    'M2 19L10 5V19Z M14 5L22 19H14Z M11 2H13V22H11Z',
    'M5 17H8M16 17H19',
  ),
  'Height': _WesternGlyph(
    'M10 2L16 8H13V16H16L10 22L4 16H7V8H4Z M18 3H21V21H18Z',
    'M10 6V18M18 7H20M18 12H20M18 17H20',
  ),
  'Home': _WesternGlyph(
    'M2 10L12 2L22 10H20V21H4V10Z M10 14H14V21H10Z',
    'M6 11L12 6L18 11M8 13H16',
    false,
  ),
  'Inventory2': _WesternGlyph(
    'M2 7L6 3H18L22 7V19L18 22H6L2 19Z',
    'M3 8H21M5 9L19 18M19 9L5 18M10 5H14',
    false,
  ),
  'Layers': _WesternGlyph(
    'M2 7L12 2L22 7L12 12Z M2 11L12 16L22 11V14L12 19L2 14Z M3 17L12 21L21 17V19L12 23L3 19Z',
    'M7 7L12 5L17 7',
    false,
  ),
  'Lightbulb': _WesternGlyph(
    'M9 3H15L16 7L19 9L18 18L15 21H9L6 18L5 9L8 7Z M10 11L8 16H16L13 10Z',
    'M7 9H17M8 18H16',
  ),
  'LocalShipping': _WesternGlyph(
    'M2 8L5 4H14V8H18L22 13V18H2Z M6 17A3 3 0 1 0 6 23A3 3 0 0 0 6 17Z M17 17A3 3 0 1 0 17 23A3 3 0 0 0 17 17Z',
    'M4 8H13M4 12H13M16 10L19 13',
    false,
  ),
  'Lock': _WesternGlyph(_padlock),
  'LockOpen': _WesternGlyph(
    'M13 9V7Q13 2 18 2Q22 2 22 7H19Q19 5 18 5Q16 5 16 7V11Z M4 9H19V18L16 21H7L4 18Z',
    'M11 13V17',
  ),
  'Map': _WesternGlyph(
    'M2 5L8 3L15 5L21 2V19L15 22L8 20L2 22Z',
    'M8 4V19M15 6V21M5 14L11 11L14 14L19 8',
    false,
  ),
  'Movie': _WesternGlyph(
    'M3 9H21V20H3Z M3 7L19 2L21 6L4 11Z',
    'M8 6L9 8M13 4L14 7M10 12L15 15L10 18Z',
    false,
  ),
  'MusicNote': _WesternGlyph(
    'M9 6L20 3V17Q19 21 15 21Q12 20 13 17Q14 15 17 15V8L12 10V19Q11 23 6 23Q2 22 3 19Q4 17 9 17Z',
    'M12 7L17 6',
  ),
  'MusicOff': _WesternGlyph(
    'M8 5L19 2V17Q18 21 14 21Q11 20 12 17Q13 15 16 15V7L11 9V18Q10 22 5 22Q2 21 3 18Q4 16 8 16Z M2 4L4 2L23 21L21 23Z',
  ),
  'OpenWith': _WesternGlyph(
    'M12 2L16 6H14V10H18V8L22 12L18 16V14H14V18H16L12 22L8 18H10V14H6V16L2 12L6 8V10H10V6H8Z',
    'M9 12H15M12 9V15',
  ),
  'Pause': _WesternGlyph(
    'M4 3L9 2L10 4V20L5 21L4 19Z M14 3L19 2L20 4V20L15 21L14 19Z',
    'M7 7V16M17 7V16',
    false,
  ),
  'Place': _WesternGlyph(
    'M12 2Q20 2 20 10Q20 15 12 22Q4 15 4 10Q4 2 12 2Z M12 6A3 3 0 1 0 12 12A3 3 0 0 0 12 6Z',
  ),
  'PlayArrow': _WesternGlyph('M5 3L9 3L21 11V13L9 21H5Z', 'M8 7L16 12L8 17Z'),
  'Scale': _WesternGlyph(
    'M3 7H21L19 21H5Z M7 7V5Q7 2 12 2Q17 2 17 5V7H14V5H10V7Z',
    'M7 12H17M12 12V17',
  ),
  'Science': _WesternGlyph(
    'M3 5L6 3H18L21 5V19L18 21H6L3 19Z M10 7L6 16L8 18H16L18 16L14 7Z',
    'M8 14H16M10 9H14',
    false,
  ),
  'Settings': _WesternGlyph(
    'M9 2H15L16 5L19 5L22 9L20 12L22 15L19 19H16L15 22H9L8 19H5L2 15L4 12L2 9L5 5H8Z M12 8A4 4 0 1 0 12 16A4 4 0 0 0 12 8Z',
    'M12 4V6M4 12H6M20 12H18M12 18V20',
  ),
  'SkipNext': _WesternGlyph(
    'M3 4L16 12L3 20Z M17 4H21V20H17Z',
    'M6 8L12 12L6 16Z',
  ),
  'Speed': _WesternGlyph(
    'M2 18V13Q2 4 12 4Q22 4 22 13V18L19 21H5Z',
    'M6 15L7 11L10 8M18 14L17 11M12 16L16 10',
  ),
  'Stop': _WesternGlyph('M6 3H18L21 6V18L18 21H6L3 18V6Z', 'M7 7H17V17H7Z'),
  'Straighten': _WesternGlyph(
    'M2 14L16 2L22 9L8 21Z',
    'M6 14L9 17M9 11L11 13M12 8L15 11M15 5L17 7',
    false,
  ),
  'Terrain': _WesternGlyph(
    'M2 20L7 8L10 12L14 3L22 20Z',
    'M7 13L9 15M12 10L14 7L17 12',
    false,
  ),
  'Timer': _WesternGlyph(
    'M9 2H15V5H9Z M12 6A8 8 0 1 0 12 22A8 8 0 0 0 12 6Z',
    'M12 9V14L15 16M7 14H8M16 10H17',
  ),
  'Upload': _WesternGlyph(
    'M12 2L20 10H15V17H9V10H4Z M3 16H6V19H18V16H21V22H3Z',
    'M12 6V14',
  ),
  'Vibration': _WesternGlyph(
    'M7 3H17V21H7Z M3 7H5V17H3Z M19 7H21V17H19Z',
    'M10 6H14M10 17H14',
  ),
  'Videocam': _WesternGlyph(
    'M2 6H15L17 8V10L22 7V18L17 15V17L15 19H2Z',
    'M5 10H12V15H5Z',
    false,
  ),
  'Warning': _WesternGlyph('M12 2L22 20H2Z M11 8H13V15H11Z M11 17H13V19H11Z'),
};

class WesternIcon extends StatelessWidget {
  const WesternIcon({
    super.key,
    required this.icon,
    this.label,
    required this.size,
    required this.tint,
  });

  final WesternIconId icon;
  final String? label;
  final double size;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final glyph = _westernGlyphs[icon.glyphKey] ?? _rivet;
    final paint = CustomPaint(
      size: Size(size, size),
      painter: _WesternIconPainter(glyph: glyph, tint: tint),
    );
    if (label == null) return SizedBox(width: size, height: size, child: paint);
    return Semantics(
      label: label,
      image: true,
      child: SizedBox(width: size, height: size, child: paint),
    );
  }
}

class _WesternIconPainter extends CustomPainter {
  const _WesternIconPainter({required this.glyph, required this.tint});

  final _WesternGlyph glyph;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    DecorCache.paint(
      canvas,
      size,
      ('icon', glyph, tint),
      (c) => _paintGlyph(c, size),
      bleed: 6.0,
    );
  }

  void _paintGlyph(Canvas canvas, Size size) {
    final bright = tint.computeLuminance() > 0.44;
    final material = glyph.metal
        ? const Color(0xFFC88F46)
        : const Color(0xFFB27043);
    final body = Color.lerp(material, tint, bright ? 0.61 : 0.43)!;
    final edge = bright
        ? const Color(0xFF6F3923)
        : Color.lerp(const Color(0xFF28170F), tint, 0.20)!;
    final glow = Color.lerp(body, const Color(0xFFFFECC1), 0.59)!;
    final alpha = tint.a;

    final factor = size.shortestSide / 24.0;
    final ox = (size.width - 24.0 * factor) / 2.0;
    final oy = (size.height - 24.0 * factor) / 2.0;

    canvas.save();
    canvas.translate(ox, oy);
    canvas.scale(factor, factor);

    // Drop shadow
    canvas.save();
    canvas.translate(1.05, 1.85);
    canvas.drawPath(
      glyph.front,
      Paint()
        ..color = edge.withValues(alpha: alpha * 0.88)
        ..style = PaintingStyle.fill,
    );
    canvas.restore();

    // Gradient body
    final shader = const LinearGradient(
      begin: Alignment(-0.83, -0.91),
      end: Alignment(0.75, 0.83),
      colors: [],
    );
    final _ = shader;
    final bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          glow.withValues(alpha: alpha),
          body.withValues(alpha: alpha),
          Color.lerp(body, edge, 0.33)!.withValues(alpha: alpha),
        ],
      ).createShader(const Rect.fromLTWH(2, 1, 19, 21))
      ..style = PaintingStyle.fill;
    canvas.drawPath(glyph.front, bodyPaint);

    // Bevel outline
    canvas.drawPath(
      glyph.front,
      Paint()
        ..color = edge.withValues(alpha: alpha * 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Engraving cuts
    final cuts = glyph.cuts;
    if (cuts != null) {
      canvas.save();
      canvas.translate(0, -0.34);
      canvas.drawPath(
        cuts,
        Paint()
          ..color = glow.withValues(alpha: alpha * 0.80)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.05
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.restore();

      canvas.drawPath(
        cuts,
        Paint()
          ..color = edge.withValues(alpha: alpha * 0.86)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.05
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WesternIconPainter old) =>
      old.glyph != glyph || old.tint != tint;
}
