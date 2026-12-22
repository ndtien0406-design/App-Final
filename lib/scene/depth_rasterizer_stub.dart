import 'dart:typed_data';
import 'dart:ui' as ui;

class DepthRasterizer {
  static double renderScale = 1.0;
  static bool msaa = true;

  static Future<void> initialize() async {}

  bool get available => false;

  bool draw(
    ui.Canvas canvas,
    ui.Size size,
    Float32List vertices,
    int opaqueCount,
    int vertexCount,
  ) => false;
}
