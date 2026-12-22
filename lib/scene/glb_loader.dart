// Vehicle mesh loading with separate animated wheels.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import '../core/models.dart';
import 'math3d.dart';
import 'mesh_data.dart';

class GlbVehicleCache {
  GlbVehicleCache._();

  static final Map<VehicleType, MeshData?> _loaded = {};
  static bool _loadingStarted = false;

  /// The Wild West fleet is procedural (vehicle_models.dart). The CC0 Kenney
  /// GLB meshes are only parsed and drawn when this is switched on (before
  /// [preloadAll]); off by default so start-up skips ~1.7 MB of parsing.
  static bool enabled = false;

  static MeshData? get(VehicleType type) => _loaded[type];

  static Future<void> preloadAll() async {
    if (!enabled || _loadingStarted) return;
    _loadingStarted = true;
    for (final type in VehicleType.values) {
      final asset = switch (type) {
        VehicleType.suv => 'assets/vehicles/pickup.glb',
        VehicleType.sports => 'assets/vehicles/sedan-sports.glb',
        VehicleType.delivery => 'assets/vehicles/delivery.glb',
        VehicleType.truck => 'assets/vehicles/truck.glb',
        VehicleType.firetruck => 'assets/vehicles/firetruck.glb',
      };
      try {
        final data = await rootBundle.load(asset);
        final mesh = parseGlb(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
        mesh?.pack();
        _loaded[type] = mesh;
      } catch (_) {
        _loaded[type] = null;
      }
    }
  }

  static bool _isReplacedWheelName(String name) {
    return name == 'wheel_FL_mesh' ||
        name == 'wheel_FR_mesh' ||
        name == 'wheel_RL_mesh' ||
        name == 'wheel_RR_mesh' ||
        name.startsWith('wheel-front-') ||
        name.startsWith('wheel-back-');
  }

  static MeshData? parseGlb(Uint8List bytes) {
    if (bytes.length < 20) return null;
    final bd = ByteData.sublistView(bytes);
    final magic = bd.getUint32(0, Endian.little);
    final version = bd.getUint32(4, Endian.little);
    if (magic != 0x46546C67 || version != 2) return null;

    var offset = 12;
    Map<String, dynamic>? jsonRoot;
    Uint8List? binChunk;

    while (offset + 8 <= bytes.length) {
      final chunkLen = bd.getUint32(offset, Endian.little);
      final chunkType = bd.getUint32(offset + 4, Endian.little);
      final start = offset + 8;
      if (start + chunkLen > bytes.length) break;
      if (chunkType == 0x4E4F534A) {
        final jsonStr = utf8.decode(
          Uint8List.sublistView(bytes, start, start + chunkLen),
        );
        jsonRoot = jsonDecode(jsonStr) as Map<String, dynamic>;
      } else if (chunkType == 0x004E4942) {
        binChunk = Uint8List.sublistView(bytes, start, start + chunkLen);
      }
      offset = start + chunkLen;
    }

    if (jsonRoot == null || binChunk == null) return null;
    final binData = ByteData.sublistView(binChunk);
    final accessors = (jsonRoot['accessors'] as List?) ?? const [];
    final bufferViews = (jsonRoot['bufferViews'] as List?) ?? const [];
    final materials = (jsonRoot['materials'] as List?) ?? const [];
    final meshes = (jsonRoot['meshes'] as List?) ?? const [];
    final nodes = (jsonRoot['nodes'] as List?) ?? const [];
    final scenes = (jsonRoot['scenes'] as List?) ?? const [];
    final sceneIdx = (jsonRoot['scene'] as num?)?.toInt() ?? 0;

    List<double> materialLinearRgba(int? matIdx) {
      if (matIdx == null || matIdx < 0 || matIdx >= materials.length) {
        return const [0.7, 0.7, 0.7, 1.0];
      }
      final mat = materials[matIdx] as Map<String, dynamic>;
      final pbr = mat['pbrMetallicRoughness'] as Map<String, dynamic>?;
      final factor = pbr?['baseColorFactor'] as List?;
      if (factor == null || factor.length < 3) {
        return const [1.0, 1.0, 1.0, 1.0];
      }
      return [
        (factor[0] as num).toDouble().clamp(0.0, 1.0),
        (factor[1] as num).toDouble().clamp(0.0, 1.0),
        (factor[2] as num).toDouble().clamp(0.0, 1.0),
        factor.length >= 4
            ? (factor[3] as num).toDouble().clamp(0.0, 1.0)
            : 1.0,
      ];
    }

    int linearRgbaToSrgbArgb(double lr, double lg, double lb, double la) {
      int toSrgb(double v) => (math.pow(v.clamp(0.0, 1.0), 1.0 / 2.2) * 255.0)
          .round()
          .clamp(0, 255);
      final r = toSrgb(lr);
      final g = toSrgb(lg);
      final b = toSrgb(lb);
      final a = (la.clamp(0.0, 1.0) * 255.0).round().clamp(0, 255);
      return (a << 24) | (r << 16) | (g << 8) | b;
    }

    List<double> readFloats(int accIdx, int components) {
      final acc = accessors[accIdx] as Map<String, dynamic>;
      final bvIdx = (acc['bufferView'] as num).toInt();
      final bv = bufferViews[bvIdx] as Map<String, dynamic>;
      final count = (acc['count'] as num).toInt();
      final compType = (acc['componentType'] as num).toInt();
      final normalized = (acc['normalized'] as bool?) ?? false;
      final baseOffset =
          ((bv['byteOffset'] as num?)?.toInt() ?? 0) +
          ((acc['byteOffset'] as num?)?.toInt() ?? 0);
      final compSize = switch (compType) {
        5126 => 4, // FLOAT
        5122 || 5123 => 2, // SHORT / UNSIGNED_SHORT
        _ => 1, // BYTE / UNSIGNED_BYTE
      };
      final stride =
          (bv['byteStride'] as num?)?.toInt() ?? (components * compSize);
      final out = List<double>.filled(count * components, 0.0);
      for (var i = 0; i < count; i++) {
        final row = baseOffset + i * stride;
        for (var c = 0; c < components; c++) {
          final pos = row + c * compSize;
          final double v;
          if (compType == 5126) {
            v = binData.getFloat32(pos, Endian.little);
          } else if (compType == 5123) {
            final raw = binData.getUint16(pos, Endian.little);
            v = normalized ? raw / 65535.0 : raw.toDouble();
          } else if (compType == 5122) {
            final raw = binData.getInt16(pos, Endian.little);
            v = normalized ? math.max(-1.0, raw / 32767.0) : raw.toDouble();
          } else if (compType == 5121) {
            final raw = binData.getUint8(pos);
            v = normalized ? raw / 255.0 : raw.toDouble();
          } else if (compType == 5120) {
            final raw = binData.getInt8(pos);
            v = normalized ? math.max(-1.0, raw / 127.0) : raw.toDouble();
          } else {
            v = 0.0;
          }
          out[i * components + c] = v;
        }
      }
      return out;
    }

    List<int> readIndices(int accIdx) {
      final acc = accessors[accIdx] as Map<String, dynamic>;
      final bvIdx = (acc['bufferView'] as num).toInt();
      final bv = bufferViews[bvIdx] as Map<String, dynamic>;
      final count = (acc['count'] as num).toInt();
      final compType = (acc['componentType'] as num).toInt();
      final baseOffset =
          ((bv['byteOffset'] as num?)?.toInt() ?? 0) +
          ((acc['byteOffset'] as num?)?.toInt() ?? 0);
      final out = List<int>.filled(count, 0);
      for (var i = 0; i < count; i++) {
        if (compType == 5125) {
          out[i] = binData.getUint32(baseOffset + i * 4, Endian.little);
        } else if (compType == 5123) {
          out[i] = binData.getUint16(baseOffset + i * 2, Endian.little);
        } else {
          out[i] = binData.getUint8(baseOffset + i);
        }
      }
      return out;
    }

    List<double> mul4(List<double> a, List<double> b) {
      final r = List<double>.filled(16, 0.0);
      for (var col = 0; col < 4; col++) {
        for (var row = 0; row < 4; row++) {
          var s = 0.0;
          for (var k = 0; k < 4; k++) {
            s += a[k * 4 + row] * b[col * 4 + k];
          }
          r[col * 4 + row] = s;
        }
      }
      return r;
    }

    List<double> nodeMatrix(Map<String, dynamic> node) {
      final m = node['matrix'] as List?;
      if (m != null && m.length == 16) {
        return m.map((e) => (e as num).toDouble()).toList();
      }
      final t = node['translation'] as List?;
      final q = node['rotation'] as List?;
      final s = node['scale'] as List?;
      final tx = t != null ? (t[0] as num).toDouble() : 0.0;
      final ty = t != null ? (t[1] as num).toDouble() : 0.0;
      final tz = t != null ? (t[2] as num).toDouble() : 0.0;
      final qx = q != null ? (q[0] as num).toDouble() : 0.0;
      final qy = q != null ? (q[1] as num).toDouble() : 0.0;
      final qz = q != null ? (q[2] as num).toDouble() : 0.0;
      final qw = q != null ? (q[3] as num).toDouble() : 1.0;
      final sx = s != null ? (s[0] as num).toDouble() : 1.0;
      final sy = s != null ? (s[1] as num).toDouble() : 1.0;
      final sz = s != null ? (s[2] as num).toDouble() : 1.0;

      final x2 = qx + qx, y2 = qy + qy, z2 = qz + qz;
      final xx = qx * x2, xy = qx * y2, xz = qx * z2;
      final yy = qy * y2, yz = qy * z2, zz = qz * z2;
      final wx = qw * x2, wy = qw * y2, wz = qw * z2;

      return [
        (1.0 - (yy + zz)) * sx,
        (xy + wz) * sx,
        (xz - wy) * sx,
        0.0,
        (xy - wz) * sy,
        (1.0 - (xx + zz)) * sy,
        (yz + wx) * sy,
        0.0,
        (xz + wy) * sz,
        (yz - wx) * sz,
        (1.0 - (xx + yy)) * sz,
        0.0,
        tx,
        ty,
        tz,
        1.0,
      ];
    }

    final out = MeshData();
    Vec3 xformPoint(List<double> m, double x, double y, double z) => Vec3(
      m[0] * x + m[4] * y + m[8] * z + m[12],
      m[1] * x + m[5] * y + m[9] * z + m[13],
      m[2] * x + m[6] * y + m[10] * z + m[14],
    );

    void visitNode(int nodeIdx, List<double> parentMat) {
      if (nodeIdx < 0 || nodeIdx >= nodes.length) return;
      final node = nodes[nodeIdx] as Map<String, dynamic>;
      final name = (node['name'] as String?) ?? '';
      if (_isReplacedWheelName(name)) return;
      final world = mul4(parentMat, nodeMatrix(node));

      final meshIdx = (node['mesh'] as num?)?.toInt();
      if (meshIdx != null && meshIdx >= 0 && meshIdx < meshes.length) {
        final meshObj = meshes[meshIdx] as Map<String, dynamic>;
        final meshName = (meshObj['name'] as String?) ?? '';
        if (!_isReplacedWheelName(meshName)) {
          final prims = (meshObj['primitives'] as List?) ?? const [];
          for (final primRaw in prims) {
            final prim = primRaw as Map<String, dynamic>;
            final mode = (prim['mode'] as num?)?.toInt() ?? 4;
            if (mode != 4) continue; // TRIANGLES
            final attrs = prim['attributes'] as Map<String, dynamic>?;
            if (attrs == null || attrs['POSITION'] == null) continue;
            final posAcc = (attrs['POSITION'] as num).toInt();
            final positions = readFloats(posAcc, 3);
            final vCount = positions.length ~/ 3;
            final idxAcc = (prim['indices'] as num?)?.toInt();
            final indices = idxAcc != null
                ? readIndices(idxAcc)
                : List<int>.generate(vCount, (i) => i);
            final matLinear = materialLinearRgba(
              (prim['material'] as num?)?.toInt(),
            );
            final fallbackColor = linearRgbaToSrgbArgb(
              matLinear[0],
              matLinear[1],
              matLinear[2],
              matLinear[3],
            );
            final colorAccIdx = (attrs['COLOR_0'] as num?)?.toInt();
            List<double>? vColors;
            var colorComps = 3;
            if (colorAccIdx != null &&
                colorAccIdx >= 0 &&
                colorAccIdx < accessors.length) {
              final cAcc = accessors[colorAccIdx] as Map<String, dynamic>;
              colorComps = (cAcc['type'] as String?) == 'VEC4' ? 4 : 3;
              vColors = readFloats(colorAccIdx, colorComps);
            }

            for (var i = 0; i + 2 < indices.length; i += 3) {
              final vi0 = indices[i];
              final vi1 = indices[i + 1];
              final vi2 = indices[i + 2];
              final i0 = vi0 * 3;
              final i1 = vi1 * 3;
              final i2 = vi2 * 3;
              if (i0 + 2 >= positions.length ||
                  i1 + 2 >= positions.length ||
                  i2 + 2 >= positions.length) {
                continue;
              }
              final p0 = xformPoint(
                world,
                positions[i0],
                positions[i0 + 1],
                positions[i0 + 2],
              );
              final p1 = xformPoint(
                world,
                positions[i1],
                positions[i1 + 1],
                positions[i1 + 2],
              );
              final p2 = xformPoint(
                world,
                positions[i2],
                positions[i2 + 1],
                positions[i2 + 2],
              );
              final ux = p1.x - p0.x, uy = p1.y - p0.y, uz = p1.z - p0.z;
              final vx = p2.x - p0.x, vy = p2.y - p0.y, vz = p2.z - p0.z;
              final nx = uy * vz - uz * vy;
              final ny = uz * vx - ux * vz;
              final nz = ux * vy - uy * vx;
              final nl = math.sqrt(nx * nx + ny * ny + nz * nz);
              if (nl < 1e-8) continue;

              var triColor = fallbackColor;
              if (vColors != null) {
                final c0 = vi0 * colorComps;
                final c1 = vi1 * colorComps;
                final c2 = vi2 * colorComps;
                if (c0 + 2 < vColors.length &&
                    c1 + 2 < vColors.length &&
                    c2 + 2 < vColors.length) {
                  final lr =
                      ((vColors[c0] + vColors[c1] + vColors[c2]) / 3.0) *
                      matLinear[0];
                  final lg =
                      ((vColors[c0 + 1] + vColors[c1 + 1] + vColors[c2 + 1]) /
                          3.0) *
                      matLinear[1];
                  final lb =
                      ((vColors[c0 + 2] + vColors[c1 + 2] + vColors[c2 + 2]) /
                          3.0) *
                      matLinear[2];
                  triColor = linearRgbaToSrgbArgb(lr, lg, lb, matLinear[3]);
                }
              }

              out.triDirect(
                p0,
                p1,
                p2,
                Vec3(nx / nl, ny / nl, nz / nl),
                triColor,
              );
            }
          }
        }
      }

      final children = (node['children'] as List?) ?? const [];
      for (final c in children) {
        visitNode((c as num).toInt(), world);
      }
    }

    // Apply the vehicle asset's root transform:
    // scale = fit.scale, position = (0, 0.047, 0), rotation = (0, 90°, 0)
    // Wait: we bake rotation Y=90° right here or apply fit.scale per VehicleType at draw time!
    // Baking identity here lets MotorVehicle apply fit.scale, position=(0, 0.047, 0), ryDeg=90!
    const identity = <double>[1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1];
    if (scenes.isNotEmpty && sceneIdx < scenes.length) {
      final scene = scenes[sceneIdx] as Map<String, dynamic>;
      final rootNodes = (scene['nodes'] as List?) ?? const [];
      for (final n in rootNodes) {
        visitNode((n as num).toInt(), identity);
      }
    } else {
      for (var i = 0; i < nodes.length; i++) {
        visitNode(i, identity);
      }
    }
    return out.triCount > 0 ? out : null;
  }
}
