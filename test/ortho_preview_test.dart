// Offline preview of the build-view scene: writes PNGs to tool/screenshots/ortho.
// Run: flutter test test/ortho_preview_test.dart --dart-define=XC_SHOTS=1
@Tags(['preview'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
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
// Comma separated view presets (2d,3d,left,right) or raw 'yawDeg:pitchDeg'.
const _angles = String.fromEnvironment('XC_ANGLE');
// Film the transition build -> run -> build starting from the given angle.
const _run = bool.fromEnvironment('XC_RUN');
// Extra player zoom (e.g. 2.0) and pan in px ('dx:dy') for the parallax shots.
// Film the orbiting main-menu / run camera (orbit scene) at 3, 6 and 9 s.
const _menu = bool.fromEnvironment('XC_MENU');
const _zoomOpt = String.fromEnvironment('XC_ZOOM');
const _panOpt = String.fromEnvironment('XC_PAN');

void main() {
  if (!_shots) return;
  final cases = <(String, int, DayTime, WeatherKind, bool, double, double)>[
    ('L1-morning', 1, DayTime.morning, WeatherKind.day, false, 1.0, 0),
    ('L1-afternoon', 1, DayTime.afternoon, WeatherKind.day, false, 1.0, 0),
    ('L2-sunset', 2, DayTime.sunset, WeatherKind.day, false, 1.0, 0),
    ('L4-sunset', 4, DayTime.sunset, WeatherKind.day, false, 1.0, 0),
    ('L5-alpine-morning', 5, DayTime.morning, WeatherKind.day, false, 1.0, 0),
    ('L1-night', 1, DayTime.night, WeatherKind.night, false, 1.0, 0),
    ('L3-rain', 3, DayTime.afternoon, WeatherKind.rain, false, 1.0, 0),
    ('L8-afternoon', 8, DayTime.afternoon, WeatherKind.day, false, 1.0, 0),
    ('L11-afternoon', 11, DayTime.afternoon, WeatherKind.day, false, 1.0, 0),
    ('L5-sunset', 5, DayTime.sunset, WeatherKind.day, false, 1.0, 0),
    ('L1-zoom2', 1, DayTime.afternoon, WeatherKind.day, true, 2.0, 0),
  ];
  final angles = <(String, double, double)>[];
  for (final id in (_angles.isEmpty ? '2d' : _angles).split(',')) {
    if (id.contains(':')) {
      final p = id.split(':');
      angles.add((
        'a$id'.replaceAll(':', '_'),
        double.parse(p[0]) * 3.14159265 / 180,
        double.parse(p[1]) * 3.14159265 / 180,
      ));
    } else {
      final pr = ViewPreset.all.firstWhere((e) => e.id == id);
      angles.add((id == '2d' ? '' : id, pr.yaw, pr.pitch));
    }
  }
  for (final c in cases) {
    if (_only.isNotEmpty && !c.$1.contains(_only)) continue;
    for (final ang in angles) {
      testWidgets('shot ${c.$1} ${ang.$1}', (tester) async {
        tester.view.physicalSize = const ui.Size(2712 / 2, 1220 / 2);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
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
        final grid = [
          for (final p in Lattice.points(level)) Lattice.joint(level, p.x, p.y),
        ];
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: RepaintBoundary(
              key: key,
              child: QuarrySceneWidget(
                level: level,
                beams: _bridge ? beams : const [],
                freeJoints: _bridge ? free : const [],
                gridPoints: grid,
                buildMarks: BuildMarks(
                  selected: free.isEmpty ? null : free.first.id,
                ),
                orbit: false,
                weather: c.$4,
                buildCamera: cam,
                onAnchorsProjected: (_) {},
              ),
            ),
          ),
        );
        if (c.$5) {
          cam.pinch(c.$6, const Offset(500, 250));
        }
        if (_zoomOpt.isNotEmpty) {
          cam.pinch(double.parse(_zoomOpt), const Offset(500, 250));
        }
        if (_panOpt.isNotEmpty) {
          final p = _panOpt.split(':');
          cam.panBy(Offset(double.parse(p[0]), double.parse(p[1])));
          cam.endPan();
        }
        cam.setView(yaw: ang.$2, pitch: ang.$3, animate: false);
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 120));
        }
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1.0);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File(
            '${previewDir('screenshots/ortho').path}/prev-${c.$1}${ang.$1.isEmpty ? '' : '-${ang.$1}'}${_zoomOpt.isEmpty ? '' : '-z$_zoomOpt'}${_panOpt.isEmpty ? '' : '-p${_panOpt.replaceAll(':', '_')}'}.png',
          ).writeAsBytesSync(bytes!.buffer.asUint8List());
        });
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  if (_run) {
    testWidgets('run transition from the chosen angle', (tester) async {
      tester.view.physicalSize = const ui.Size(2712 / 2, 1220 / 2);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      DayTimeSettings.current.value = DayTime.afternoon;
      final level = Levels.all.firstWhere((l) => l.id == 1);
      final key = GlobalKey();
      final cam = BuildCameraController();
      final beams = level.presetEvidence?.successful ?? const <Beam>[];
      final resolved = Lattice.resolve(level, beams);
      final free = [
        for (final a in resolved.anchors)
          if (Lattice.isFree(a)) a,
      ];
      Widget scene(bool orbit) => Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: QuarrySceneWidget(
            level: level,
            beams: beams,
            freeJoints: free,
            orbit: orbit,
            weather: WeatherKind.day,
            buildCamera: cam,
            onAnchorsProjected: (_) {},
          ),
        ),
      );
      Future<void> shot(String name) async {
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1.0);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File(
            '${previewDir('screenshots/ortho').path}/run-$name.png',
          ).writeAsBytesSync(bytes!.buffer.asUint8List());
        });
      }

      final start = angles.first;
      await tester.pumpWidget(scene(false));
      cam.setView(yaw: start.$2, pitch: start.$3, animate: false);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
      await shot('0-build');
      await tester.pumpWidget(scene(true));
      for (final (i, ms) in [(1, 150), (2, 250), (3, 500)]) {
        await tester.pump(Duration(milliseconds: ms));
        await shot('$i-to-run');
      }
      await tester.pumpWidget(scene(false));
      for (final (i, ms) in [(4, 150), (5, 250), (6, 600)]) {
        await tester.pump(Duration(milliseconds: ms));
        await shot('$i-back');
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  if (_menu) {
    testWidgets('menu orbit camera', (tester) async {
      tester.view.physicalSize = const ui.Size(2712 / 2, 1220 / 2);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      DayTimeSettings.current.value = DayTime.afternoon;
      final level = Levels.all.firstWhere((l) => l.id == 1);
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: key,
            child: QuarrySceneWidget(
              level: level,
              beams: const [],
              orbit: true,
              showcase: true,
              weather: WeatherKind.day,
              onAnchorsProjected: (_) {},
            ),
          ),
        ),
      );
      for (final secs in [3, 6, 9]) {
        for (var i = 0; i < 25; i++) {
          await tester.pump(const Duration(milliseconds: 120));
        }
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1.0);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File(
            '${previewDir('screenshots/ortho').path}/prev-menu-$secs.png',
          ).writeAsBytesSync(bytes!.buffer.asUint8List());
        });
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
