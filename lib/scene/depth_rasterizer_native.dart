import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_gpu/gpu.dart' as gpu;

class DepthRasterizer {
  /// Quality knobs, set by the scene before each frame.
  static double renderScale = 1.0;
  static bool msaa = true;

  static gpu.GpuContext? _context;
  static gpu.RenderPipeline? _pipeline;

  static Future<void> initialize() async {
    if (!Platform.isAndroid) return;
    try {
      final context = gpu.gpuContext;
      if (context.defaultDepthStencilFormat == gpu.PixelFormat.unknown) return;
      final shaders = await gpu.ShaderLibrary.fromAsset(
        'build/shaderbundles/depth_scene.shaderbundle',
      );
      final vertex = shaders?['DepthSceneVertex'];
      final fragment = shaders?['DepthSceneFragment'];
      if (vertex == null || fragment == null) return;
      _pipeline = context.createRenderPipeline(vertex, fragment);
      _context = context;
    } catch (error) {
      debugPrint('Quarry depth renderer unavailable: $error');
    }
  }

  final _targets = <(gpu.RenderTarget, gpu.Texture)>[];
  int _width = 0;
  int _height = 0;
  int _index = 0;
  bool _msaa = true;
  bool _failed = false;
  bool _reported = false;

  bool get available => _pipeline != null && !_failed;

  bool draw(
    ui.Canvas canvas,
    ui.Size size,
    Float32List vertices,
    int opaqueCount,
    int vertexCount,
  ) {
    final context = _context;
    final pipeline = _pipeline;
    if (context == null || pipeline == null || _failed) return false;
    try {
      final scale =
          math.min(1.6, 1600 / math.max(size.width, size.height)) * renderScale;
      final width = (size.width * scale).ceil();
      final height = (size.height * scale).ceil();
      if (width != _width || height != _height || msaa != _msaa) {
        _msaa = msaa;
        _targets.clear();
        _width = width;
        _height = height;
        _index = 0;
      }
      if (_index == _targets.length) {
        _targets.add(_createTarget(context, width, height));
      }
      final (target, texture) = _targets[_index];
      _index = (_index + 1) % 3;

      const stride = 8 * Float32List.bytesPerElement;
      final buffer = context.createDeviceBufferWithCopy(
        ByteData.sublistView(vertices, 0, vertexCount * 8),
      );
      final commands = context.createCommandBuffer();
      final pass = commands.createRenderPass(target);
      pass.bindPipeline(pipeline);
      pass.setDepthCompareOperation(gpu.CompareFunction.lessEqual);
      if (opaqueCount > 0) {
        pass.setDepthWriteEnable(true);
        pass.bindVertexBuffer(
          gpu.BufferView(
            buffer,
            offsetInBytes: 0,
            lengthInBytes: opaqueCount * stride,
          ),
        );
        pass.draw(opaqueCount);
      }
      final blendedCount = vertexCount - opaqueCount;
      if (blendedCount > 0) {
        pass.setDepthWriteEnable(false);
        pass.setColorBlendEnable(true);
        pass.bindVertexBuffer(
          gpu.BufferView(
            buffer,
            offsetInBytes: opaqueCount * stride,
            lengthInBytes: blendedCount * stride,
          ),
        );
        pass.draw(blendedCount);
      }
      commands.submit();
      final image = texture.asImage();
      canvas.drawImageRect(
        image,
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Offset.zero & size,
        ui.Paint()..filterQuality = ui.FilterQuality.low,
      );
      image.dispose();
      if (!_reported) {
        debugPrint('Quarry depth renderer active (${width}x$height)');
        _reported = true;
      }
      return true;
    } catch (error) {
      _failed = true;
      _targets.clear();
      debugPrint('Quarry depth renderer fell back to Canvas: $error');
      return false;
    }
  }

  (gpu.RenderTarget, gpu.Texture) _createTarget(
    gpu.GpuContext context,
    int width,
    int height,
  ) {
    final samples = msaa && context.doesSupportOffscreenMSAA ? 4 : 1;
    final resolve = context.createTexture(
      gpu.StorageMode.devicePrivate,
      width,
      height,
      format: context.defaultColorFormat,
    );
    final color = samples == 1
        ? resolve
        : context.createTexture(
            gpu.StorageMode.deviceTransient,
            width,
            height,
            format: context.defaultColorFormat,
            sampleCount: samples,
            enableShaderReadUsage: false,
          );
    final depth = context.createTexture(
      gpu.StorageMode.deviceTransient,
      width,
      height,
      format: context.defaultDepthStencilFormat,
      sampleCount: samples,
      enableShaderReadUsage: false,
    );
    final target = gpu.RenderTarget.singleColor(
      gpu.ColorAttachment(
        texture: color,
        resolveTexture: samples == 1 ? null : resolve,
        storeAction: samples == 1
            ? gpu.StoreAction.store
            : gpu.StoreAction.multisampleResolve,
      ),
      depthStencilAttachment: gpu.DepthStencilAttachment(
        texture: depth,
        depthClearValue: 1,
      ),
    );
    return (target, resolve);
  }
}
