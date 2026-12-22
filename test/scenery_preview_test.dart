// Offline preview of every level's scenery (build view, level defaults for
// weather / hour unless a case overrides them). Writes PNGs to
// tool/screenshots/scenery. Run:
//   flutter test test/scenery_preview_test.dart --dart-define=XC_SHOTS=1 [--dart-define=XC_ONLY=L11]
@Tags(['preview'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/build_camera.dart';
import 'package:xuong_cau_flutter/scene/quality.dart';
import 'package:xuong_cau_flutter/scene/quarry_scene.dart';
import 'package:xuong_cau_flutter/scene/weather.dart';
import 'support/test_env.dart';

const _shots = bool.fromEnvironment('XC_SHOTS');
const _only = String.fromEnvironment('XC_ONLY');
const _bridge = bool.fromEnvironment('XC_BRIDGE');
const _orbit = bool.fromEnvironment('XC_ORBIT');
const _quality = String.fromEnvironment('XC_Q', defaultValue: 'medium');

void main() {
  if (!_shots) return;
  final cases = <(String, int, DayTime, WeatherKind?)>[
    for (var id = 1; id <= 12; id++) ('L$id-default', id, DayTime.auto, null),
    ('L1-night', 1, DayTime.night, WeatherKind.night),
    ('L2-morning', 2, DayTime.morning, WeatherKind.day),
    ('L5-sunny', 5, DayTime.morning, WeatherKind.day),
    ('L4-night', 4, DayTime.night, WeatherKind.night),
    ('L11-night', 11, DayTime.night, WeatherKind.night),
    ('L11-rain', 11, DayTime.afternoon, WeatherKind.rain),
    ('L12-sunset', 12, DayTime.sunset, WeatherKind.day),
  ];
  for (final c in cases) {
    if (_only.isNotEmpty && !c.$1.contains(_only)) continue;
    testWidgets('shot ${c.$1}', (tester) async {
      tester.view.physicalSize = const ui.Size(2712 / 2, 1220 / 2);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      SceneQualitySettings.current.value = SceneQuality.parse(_quality)!;
      DayTimeSettings.current.value = c.$3;
      final level = Levels.all.firstWhere((l) => l.id == c.$2);
      final key = GlobalKey();
      final cam = BuildCameraController();
      final beams = level.presetEvidence?.successful ?? const <Beam>[];
      final resolved = Lattice.resolve(level, beams);
      final free = [
        for (final a in resolved.anchors)
          if (Lattice.isFree(a)) a,
      ];
      Widget scene(WeatherKind w) => Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: QuarrySceneWidget(
            level: level,
            beams: _bridge ? beams : const [],
            freeJoints: _bridge ? free : const [],
            orbit: _orbit,
            weather: w,
            buildCamera: cam,
            onAnchorsProjected: (_) {},
          ),
        ),
      );
      await tester.pumpWidget(scene(WeatherKind.day));
      if (c.$4 != null) await tester.pumpWidget(scene(c.$4!));
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File(
          '${previewDir('screenshots/scenery').path}/prev-${c.$1}.png',
        ).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      await tester.pumpWidget(const SizedBox());
    });
  }
}
