// Filmstrip offline của các chuyển động camera (10 khung đều theo thời gian).
// Chạy: flutter test test/camera_transition_preview_test.dart --dart-define=XC_SHOTS=1
// Ảnh: docs/previews/transitions/camera_*.png (lưới 5x2, mỗi ô là một khung).
// Camera ở chế độ `frozen` nên thời gian do test điều khiển, không phụ thuộc
// đồng hồ thật: mỗi khung = đúng t giây của hoạt cảnh.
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
import 'package:xuong_cau_flutter/ui/theme/motion.dart';
import 'support/test_env.dart';

const _shots = bool.fromEnvironment('XC_SHOTS');
const _frames = 10;

void main() {
  if (!_shots) return;

  Future<void> film(
    WidgetTester tester, {
    required String name,
    required int levelId,
    required Duration total,
    required void Function(BuildCameraController cam) setup,
    required bool orbitAtStart,
    required bool orbitAtEnd,
    void Function(BuildCameraController cam)? afterFirstFrame,
    bool scale = true,
  }) async {
    tester.view.physicalSize = const ui.Size(1356, 610);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    Motion.slowdown.value = 1.0;
    DayTimeSettings.current.value = DayTime.afternoon;
    final level = Levels.all.firstWhere((l) => l.id == levelId);
    final key = GlobalKey();
    final cam = BuildCameraController()..frozen = true;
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

    cam.setRunMode(orbitAtStart, snap: true);
    setup(cam);
    await tester.pumpWidget(scene(orbitAtStart));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    final images = <ui.Image>[];
    Future<void> grab() async {
      // Real time for the scene's own frame limiter, then paint once.
      await tester.runAsync(() => Future<void>.delayed(
        const Duration(milliseconds: 40),
      ));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        images.add(await boundary.toImage(pixelRatio: 1.0));
      });
    }

    final dt = total.inMicroseconds / 1e6 / (_frames - 1);
    for (var i = 0; i < _frames; i++) {
      if (i == 1 && orbitAtStart != orbitAtEnd) {
        // Start the glide just before the second frame is grabbed.
      }
      await grab();
      if (i == 0) {
        afterFirstFrame?.call(cam);
        if (orbitAtStart != orbitAtEnd) {
          await tester.pumpWidget(scene(orbitAtEnd));
        }
      }
      // Advance in small steps (like 60 fps) so eased values are exact.
      var left = dt;
      while (left > 1e-9) {
        final s = left > 1 / 60 ? 1 / 60 : left;
        cam.advance(s);
        left -= s;
      }
    }

    await tester.runAsync(() async {
      const cols = 5, rows = 2;
      const w = 452.0, h = 203.0;
      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, cols * w, rows * h),
        ui.Paint()..color = const ui.Color(0xFF000000),
      );
      for (var i = 0; i < images.length; i++) {
        final x = (i % cols) * w, y = (i ~/ cols) * h;
        canvas.drawImageRect(
          images[i],
          ui.Rect.fromLTWH(
            0,
            0,
            images[i].width.toDouble(),
            images[i].height.toDouble(),
          ),
          ui.Rect.fromLTWH(x + 1, y + 1, w - 2, h - 2),
          ui.Paint()..filterQuality = ui.FilterQuality.medium,
        );
      }
      final img = await rec.endRecording().toImage(
        (cols * w).toInt(),
        (rows * h).toInt(),
      );
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      final dir = previewDir('transitions');
      File(
        '${dir.path}/camera_$name.png',
      ).writeAsBytesSync(bytes!.buffer.asUint8List());
      // Also keep the first/last frame full size for close inspection.
      // Every frame full size (tool/screenshots, not part of the docs) for close
      // inspection.
      for (var idx = 0; idx < images.length; idx++) {
        final b = await images[idx].toByteData(format: ui.ImageByteFormat.png);
        File(
          '${previewDir('screenshots').path}/camera_${name}_$idx.png',
        ).writeAsBytesSync(b!.buffer.asUint8List());
      }
    });
    await tester.pumpWidget(const SizedBox());
  }

  testWidgets('build -> run, level 1', (tester) async {
    await film(
      tester,
      name: 'build_to_run_l1',
      levelId: 1,
      total: Motion.cameraToRun,
      setup: (_) {},
      orbitAtStart: false,
      orbitAtEnd: true,
    );
  });

  testWidgets('run -> build, level 5', (tester) async {
    await film(
      tester,
      name: 'run_to_build_l5',
      levelId: 5,
      total: Motion.cameraToRun,
      setup: (_) {},
      orbitAtStart: true,
      orbitAtEnd: false,
    );
  });

  testWidgets('level intro, level 10', (tester) async {
    await film(
      tester,
      name: 'intro_l10',
      levelId: 10,
      total: Motion.cameraIntro,
      setup: (cam) => cam.armIntro(),
      orbitAtStart: false,
      orbitAtEnd: false,
    );
  });

  testWidgets('preset 2D -> 3D tilt, level 1', (tester) async {
    await film(
      tester,
      name: 'preset_2d_to_3d_l1',
      levelId: 1,
      total: Motion.cameraPreset,
      setup: (_) {},
      orbitAtStart: false,
      orbitAtEnd: false,
      afterFirstFrame: (cam) => cam.applyPreset(ViewPreset.tilt3D),
    );
  });

  testWidgets('finish push, level 1', (tester) async {
    await film(
      tester,
      name: 'finish_push_l1',
      levelId: 1,
      total: Motion.cameraFinish,
      setup: (cam) => cam.setRunMode(true, snap: true),
      orbitAtStart: true,
      orbitAtEnd: true,
      afterFirstFrame: (cam) => cam.beginFinishPush(),
    );
  });
}
