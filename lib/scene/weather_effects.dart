import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'math3d.dart';
import 'scene_style.dart';
import 'terrain_gen.dart';
import 'weather.dart';

class WeatherEffects {
  final _streaks = Float32List(260 * 4);
  final _rainPhase = [0.0, 0.0];
  final _paint = ui.Paint();
  double? _lastRainTime;

  static double _fract(double n) => n - n.floorToDouble();

  static double lightning(double time, {double period = 19}) {
    // Vary the gap without choosing a new random value on every frame.
    final cycle = (time / period).floor();
    final age =
        (time % period) -
        (period * 0.29 + _fract(cycle * 0.618) * period * 0.47);
    if (age < 0 || age > 0.65) return 0;
    final first = math.max(0.0, 1 - (age - 0.09).abs() / 0.09);
    final second = math.max(0.0, 1 - (age - 0.31).abs() / 0.21);
    return math.max(first * 0.68, second * 0.38);
  }

  void paintStars(
    ui.Canvas canvas,
    ui.Size size,
    Camera3D cam,
    double opacity,
  ) {
    if (opacity <= 0.01 || cam.isOrtho) return;
    for (var i = 0; i < 112; i++) {
      final azimuth = i * 2.399963;
      final elevation = 0.045 + _fract(i * 0.6180339) * 0.76;
      final scale = math.cos(elevation);
      final x = math.cos(azimuth) * scale;
      final y = math.sin(elevation);
      final z = math.sin(azimuth) * scale;
      final depth = x * cam.fx + y * cam.fy + z * cam.fz;
      if (depth < 0.2) continue;
      final u =
          (x * cam.rx + y * cam.ry + z * cam.rz) /
          (depth * cam.tanHalfFovY * cam.aspect);
      final v =
          (x * cam.ux + y * cam.uy + z * cam.uz) / (depth * cam.tanHalfFovY);
      if (u.abs() > 1 || v.abs() > 1) continue;
      final light = _fract(i * 0.4142);
      _paint.color = const ui.Color(
        0xFFDAE9FF,
      ).withValues(alpha: opacity * (0.26 + light * 0.66));
      canvas.drawCircle(
        ui.Offset((u + 1) * size.width / 2, (1 - v) * size.height / 2),
        0.55 + light * 0.65,
        _paint,
      );
    }
  }

  void paintRain(
    ui.Canvas canvas,
    ui.Size size,
    WeatherLight light,
    double time, {
    double density = 1.0,
    double backlight = 0.0,
    int sunColor = 0xFFFFE2A8,
    double flash = 0.0,
  }) {
    final delta = (time - (_lastRainTime ?? time)).clamp(0.0, 0.1);
    _lastRainTime = time;
    if (light.rain <= 0.01 || size.isEmpty) return;
    for (var layer = 0; layer < 2; layer++) {
      final near = layer == 1;
      final count = ((near ? 145 : 260) * density).round();
      final speed = (near ? 1.58 : 1.05) + light.wind * 0.60;
      _rainPhase[layer] = _fract(_rainPhase[layer] + delta * speed);
      final gust = light.wind * (0.83 + 0.17 * math.sin(time * 1.6));
      final slope = 0.14 + 0.76 * gust;
      for (var i = 0; i < count; i++) {
        final phase = _fract(i * 0.75487767 + layer * 0.31);
        final flight = _fract(phase + _rainPhase[layer]);
        final x =
            _fract(
              i * 0.56984029 +
                  layer * 0.15 +
                  flight * slope * size.height / size.width,
            ) *
            size.width;
        final y = flight * (size.height + 44) - 22;
        final length =
            (near ? 14.0 : 7.0) +
            _fract(i * 0.382) * (near ? 15 : 8) +
            gust * 8;
        final index = i * 4;
        _streaks[index] = x;
        _streaks[index + 1] = y;
        _streaks[index + 2] = x + length * slope;
        _streaks[index + 3] = y + length;
      }
      final streaks = Float32List.sublistView(_streaks, 0, count * 4);
      // Facing the sun the drops light up: warm, brighter, with a soft halo.
      final lit = backlight.clamp(0.0, 1.0);
      final baseA = light.rain * (near ? 0.29 : 0.19);
      if (lit > 0.12 && near) {
        _paint
          ..strokeWidth = 2.6
          ..color = ui.Color(sunColor).withValues(alpha: baseA * lit * 0.35);
        canvas.drawRawPoints(ui.PointMode.lines, streaks, _paint);
      }
      final tint = lit > 0.01
          ? ui.Color.lerp(
              const ui.Color(0xFFC9E1EB),
              ui.Color(sunColor),
              lit * 0.55,
            )!
          : const ui.Color(0xFFC9E1EB);
      _paint
        ..strokeWidth = near ? 1.05 : 0.65
        ..color = tint.withValues(
          alpha: math.min(
            1.0,
            baseA * (1 + lit * 1.1) + flash * (near ? 0.35 : 0.2),
          ),
        );
      canvas.drawRawPoints(ui.PointMode.lines, streaks, _paint);
    }
  }

  void submitRipples(
    SoftwareRenderer3D renderer,
    Camera3D cam,
    SceneGrid grid,
    double rain,
    double time, {
    double density = 1.0,
  }) {
    if (rain <= 0.01) return;
    final count = (22 * rain * density).ceil();
    for (var i = 0; i < count; i++) {
      final wave = time * 1.25 + i * 0.618;
      final phase = _fract(wave);
      final z = -16 + 21 * _fract(i * 0.463 + wave.floor() * 0.739);
      final left = grid.bankEdge(-1, z) + 0.75;
      final right = grid.bankEdge(1, z) - 0.75;
      if (right <= left) continue;
      final x =
          left + (right - left) * _fract(i * 0.727 + wave.floor() * 0.417);
      final fade = math.min(1.0, phase * 8) * (1 - phase) * rain;
      final alpha = (102 * fade).round();
      if (alpha < 2) continue;
      final radius = 0.09 + 0.34 * phase;
      renderer.submitMesh(
        cam,
        kRingMesh,
        (alpha << 24) | (SceneStyle.foam & 0xFFFFFF),
        px: x,
        py: grid.waterY + 0.014,
        pz: z,
        sx: radius,
        sz: radius,
        unlit: true,
      );
    }
  }
}
