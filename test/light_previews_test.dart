// Offline light previews and readability thresholds. Renders the real terrain
// of a level (plus a plank deck) under different hours and weathers, writes
// docs/previews/light2_*.png and checks that the build area stays readable.
@Tags(['preview'])
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/lighting.dart';
import 'package:xuong_cau_flutter/scene/math3d.dart';
import 'package:xuong_cau_flutter/scene/mesh_data.dart';
import 'package:xuong_cau_flutter/scene/scene_style.dart';
import 'package:xuong_cau_flutter/scene/terrain_gen.dart';
import 'package:xuong_cau_flutter/scene/weather.dart';
import 'support/test_env.dart';

const _w = 400, _h = 240;

class _Look {
  const _Look(this.name, this.hour, this.weather);
  final String name;
  final double hour;
  final WeatherKind weather;
}

const _looks = [
  _Look('morning', 6.9, WeatherKind.day),
  _Look('afternoon', 15.6, WeatherKind.day),
  _Look('sunset', 17.9, WeatherKind.day),
  _Look('night', 22.0, WeatherKind.day),
  _Look('rain', 14.0, WeatherKind.rain),
  _Look('storm', 22.5, WeatherKind.storm),
];

class _Frame {
  _Frame(this.rgba);
  final ByteData rgba;
  int px(int x, int y) => rgba.getUint32((y * _w + x) * 4);

  /// Mean Rec.709 luminance 0..255 over a rectangle.
  double luma(int x0, int y0, int x1, int y1) {
    var sum = 0.0;
    var n = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final p = px(x, y);
        sum +=
            0.2126 * ((p >> 24) & 255) +
            0.7152 * ((p >> 16) & 255) +
            0.0722 * ((p >> 8) & 255);
        n++;
      }
    }
    return sum / n;
  }
}

void _draw(
  ui.Canvas canvas,
  Level level,
  TerrainData t,
  _Look look,
  Camera3D cam,
  SoftwareRenderer3D r,
  MeshData deck,
  MeshData post,
) {
  final rig = LightRig.at(
    timeOfDay: look.hour,
    weather: look.weather,
    biomeSky: SceneStyle.sky(level.biome),
    clockDriven: true,
  );
  cam.applyRig(rig);
  final horizonY = _h * 0.42;
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, _w.toDouble(), _h.toDouble()),
    ui.Paint()
      ..shader = ui.Gradient.linear(
        ui.Offset.zero,
        ui.Offset(0, horizonY),
        [for (final c in rig.sky) ui.Color(c)],
        const [0, 0.55, 1],
        ui.TileMode.clamp,
      ),
  );
  final bio = SceneStyle.look(level.biome);
  r.beginFrame(_w.toDouble(), _h.toDouble());
  r.submitBackdrop(cam, t.basinFloor, bio.sand);
  void m(MeshData mesh, int c, {double metallic = 0}) =>
      r.submitMesh(cam, mesh, c, metallic: metallic);
  m(t.ground, bio.sand);
  m(t.cliff, bio.cliff);
  m(t.band, bio.band);
  m(t.strata, bio.strata);
  m(t.mesa, bio.mesa);
  m(t.far, bio.far);
  m(t.grass, bio.grass);
  m(t.edgeGrass, bio.grassEdge);
  m(t.rock, bio.rock);
  m(t.water, bio.water, metallic: 0.3 + look.weather.index * 0.0);
  r.submitMesh(cam, deck, SceneStyle.plank, py: 0.0);
  r.submitMesh(cam, post, SceneStyle.post);
  r.flush(canvas);
}

Future<List<_Frame>> _renderLevel(Level level, {bool save = true}) async {
  final grid = SceneGrid(level);
  final t = buildTerrainData(grid);
  final cam = Camera3D()
    ..setPerspective(48, _w / _h, nearPlane: 0.5, farPlane: 400)
    ..lookAt(const Vec3(0, 11, 24), const Vec3(0, -1.5, 0));
  final deck = MeshData();
  final post = MeshData();
  // A plank deck across the gap: broad flat quad + a few posts.
  const n = Vec3(0, 1, 0);
  deck
    ..tri(
      const Vec3(-9, 0.0, -0.9),
      const Vec3(-9, 0.0, 0.9),
      const Vec3(9, 0.0, 0.9),
      n,
    )
    ..tri(
      const Vec3(-9, 0.0, -0.9),
      const Vec3(9, 0.0, 0.9),
      const Vec3(9, 0.0, -0.9),
      n,
    );
  for (final x in [-8.0, -4.0, 0.0, 4.0, 8.0]) {
    post
      ..tri(
        Vec3(x - 0.2, 0, 0.9),
        Vec3(x + 0.2, 0, 0.9),
        Vec3(x + 0.2, 1.4, 0.9),
        const Vec3(0, 0, 1),
      )
      ..tri(
        Vec3(x - 0.2, 0, 0.9),
        Vec3(x + 0.2, 1.4, 0.9),
        Vec3(x - 0.2, 1.4, 0.9),
        const Vec3(0, 0, 1),
      );
  }
  final r = SoftwareRenderer3D();
  final frames = <_Frame>[];
  const cols = 3;
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  for (var i = 0; i < _looks.length; i++) {
    canvas.save();
    canvas.translate((i % cols) * _w.toDouble(), (i ~/ cols) * _h.toDouble());
    canvas.clipRect(ui.Rect.fromLTWH(0, 0, _w.toDouble(), _h.toDouble()));
    _draw(canvas, level, t, _looks[i], cam, r, deck, post);
    canvas.restore();
    // Individual frame for measuring.
    final single = ui.PictureRecorder();
    _draw(ui.Canvas(single), level, t, _looks[i], cam, r, deck, post);
    final img = await single.endRecording().toImage(_w, _h);
    frames.add(_Frame((await img.toByteData())!));
    img.dispose();
  }
  if (save) {
    final sheet = await rec.endRecording().toImage(
      _w * cols,
      _h * (_looks.length / cols).ceil(),
    );
    final png = (await sheet.toByteData(format: ui.ImageByteFormat.png))!;
    final outDir = previewDir();
    File(
      '${outDir.path}/light2_level${level.id}.png',
    ).writeAsBytesSync(png.buffer.asUint8List());
    sheet.dispose();
  }
  return frames;
}

void main() {
  final byId = {for (final l in Levels.all) l.id: l};
  for (final id in [1, 4, 5, 11, 12]) {
    test('level $id light previews', () async {
      final frames = await _renderLevel(byId[id]!);
      final report = StringBuffer('level $id:');
      for (var i = 0; i < frames.length; i++) {
        final f = frames[i];
        final area = f.luma(80, 130, 320, 220);
        final deck = f.luma(172, 99, 232, 105);
        final around = f.luma(172, 112, 232, 122);
        report.write(
          ' ${_looks[i].name}=${area.toStringAsFixed(1)}/${(deck - around).abs().toStringAsFixed(1)}',
        );
      }
      for (var i = 0; i < frames.length; i++) {
        final n = _looks[i].name;
        if (n == 'night' || n == 'rain' || n == 'storm') {
          // Mean luminance of the build area. Before the brightening pass the
          // storm frames measured 60-66 and nights 74-88.
          expect(
            frames[i].luma(80, 130, 320, 220),
            greaterThan(62),
            reason: 'level $id $n',
          );
        }
      }
      // ignore: avoid_print
      print(report);
    });
  }
}
