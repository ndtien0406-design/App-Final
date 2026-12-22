// High-speed zero-allocation 3D math, camera projection, lighting, and bucketed depth-sort batcher.
import '../dev/perf_harness.dart' show kPerfHarness;
import '../dev/perf_stage.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'depth_rasterizer.dart';
import 'directional_shadows.dart';
import 'lighting.dart';
import 'mesh_data.dart';
import 'scene_style.dart';

class Vec3 {
  const Vec3(this.x, this.y, this.z);
  static const Vec3 zero = Vec3(0, 0, 0);
  static const Vec3 up = Vec3(0, 1, 0);

  final double x;
  final double y;
  final double z;

  Vec3 operator +(Vec3 o) => Vec3(x + o.x, y + o.y, z + o.z);
  Vec3 operator -(Vec3 o) => Vec3(x - o.x, y - o.y, z - o.z);
  Vec3 operator *(double s) => Vec3(x * s, y * s, z * s);

  double dot(Vec3 o) => x * o.x + y * o.y + z * o.z;

  Vec3 cross(Vec3 o) =>
      Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);

  double get length => math.sqrt(x * x + y * y + z * z);

  Vec3 normalized() {
    final l = length;
    if (l < 1e-9) return const Vec3(0, 1, 0);
    return Vec3(x / l, y / l, z / l);
  }

  static Vec3 mix(Vec3 a, Vec3 b, double t) =>
      Vec3(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t);
}

/// Column-major 4x4 transform & camera projection matrix.
class Camera3D {
  // View basis: camera at `eye` looking at `target` with world up (0, 1, 0).
  double rx = 1, ry = 0, rz = 0;
  double ux = 0, uy = 1, uz = 0;
  double fx = 0, fy = 0, fz = -1; // Forward unit vector (into scene)
  double ex = 0, ey = 0, ez = 10;

  bool isOrtho = true;
  double halfW = 10;

  /// Subtracted from the view depth before distance fog is applied. The flat
  /// build camera is orthographic and far from the scene; this puts the
  /// bridge plane at the start of the fog ramp instead of deep inside it.
  double fogDepthOffset = 0;
  double halfH = 6;
  double near = 0.1;
  double far = 500.0;
  double tanHalfFovY = 0.4;
  double aspect = 1.77;

  // Directional light (normalized direction FROM surface TO sun).
  double lx = -0.24, ly = 0.66, lz = 0.72;
  double sunR = SceneStyle.sunR;
  double sunG = SceneStyle.sunG;
  double sunB = SceneStyle.sunB;
  double directLight = 1;
  (double, double, double) ambientTint = (1, 1, 1);
  double fogStrength = 0;
  int fogColor = 0xFFB0A087;
  double wetness = 0;
  double lightning = 0;

  // Hemisphere light (defaults reproduce the legacy 0.56 + 0.30 * up ramp).
  double skyR = 0.86 * 0.96, skyG = 0.86 * 0.98, skyB = 0.86 * 1.03;
  double groundR = 0.56 * 0.96, groundG = 0.56 * 0.98, groundB = 0.56 * 1.03;
  // Half-Lambert style softening of the terminator (0 = plain Lambert).
  double wrapLight = 0;
  // Back-light edge glow strength (0 = off) and the sky colour it reflects.
  double rimStrength = 0;
  // Fake ambient occlusion near the floor: strength, base height, ramp height.
  double aoStrength = 0;
  double aoBase = -3.5;
  double aoHeight = 4.0;
  // Dust haze that hugs low ground and glows toward the sun (0..1), warmth
  // of the light (0..1), and fog scattering toward the sun.
  double dust = 0;
  double warmth = 0;
  double fogGlow = 0;
  // Fog thickens below this height and thins above it.
  double hazeTop = 16;

  /// Applies a [LightRig]: sun direction/colour, hemisphere light, fog, rim.
  /// Replaces the individual fields set from a legacy WeatherLight.
  void applyRig(LightRig rig) {
    final d = rig.sun.toSun;
    lx = d.x;
    ly = d.y;
    lz = d.z;
    sunR = rig.sun.color.$1;
    sunG = rig.sun.color.$2;
    sunB = rig.sun.color.$3;
    directLight = rig.sun.intensity;
    ambientTint = (1, 1, 1);
    skyR = rig.skyAmbient.$1;
    skyG = rig.skyAmbient.$2;
    skyB = rig.skyAmbient.$3;
    groundR = rig.groundBounce.$1;
    groundG = rig.groundBounce.$2;
    groundB = rig.groundBounce.$3;
    fogStrength = rig.fog;
    fogColor = rig.fogColor;
    wetness = rig.rain;
    warmth = rig.warmth;
    dust = rig.dust;
    rimStrength = rig.rim;
    // Low sun = longer, softer terminator.
    final low = 1 - (rig.sun.elevationDeg.abs() / 40).clamp(0.0, 1.0);
    wrapLight =
        SceneStyle.wrapMin + (SceneStyle.wrapMax - SceneStyle.wrapMin) * low;
    aoStrength = SceneStyle.aoStrength;
    fogGlow = (0.2 + 0.8 * rig.warmth) * (rig.sun.intensity > 0.2 ? 1 : 0.4);
  }

  void setSunDirection(double dirX, double dirY, double dirZ) {
    final l = math.sqrt(dirX * dirX + dirY * dirY + dirZ * dirZ);
    if (l > 1e-6) {
      lx = -dirX / l;
      ly = -dirY / l;
      lz = -dirZ / l;
    }
  }

  void lookAt(Vec3 eye, Vec3 target) {
    ex = eye.x;
    ey = eye.y;
    ez = eye.z;
    var dx = target.x - ex;
    var dy = target.y - ey;
    var dz = target.z - ez;
    final dl = math.sqrt(dx * dx + dy * dy + dz * dz);
    if (dl < 1e-6) {
      fx = 0;
      fy = 0;
      fz = -1;
    } else {
      fx = dx / dl;
      fy = dy / dl;
      fz = dz / dl;
    }
    // r = normalize(f x (0,1,0)) = normalize((-fz, 0, fx)) -> wait:
    // f x (0, 1, 0) = (fy*0 - fz*1, fz*0 - fx*0, fx*1 - fy*0) = (-fz, 0, fx)
    var crx = -fz;
    var crz = fx;
    final rl = math.sqrt(crx * crx + crz * crz);
    if (rl < 1e-6) {
      rx = 1;
      ry = 0;
      rz = 0;
    } else {
      rx = crx / rl;
      ry = 0;
      rz = crz / rl;
    }
    // u = r x f
    ux = ry * fz - rz * fy;
    uy = rz * fx - rx * fz;
    uz = rx * fy - ry * fx;
  }

  void setOrtho(
    double hw,
    double hh, {
    double nearPlane = 0.1,
    double farPlane = 500.0,
  }) {
    isOrtho = true;
    halfW = hw;
    halfH = hh;
    near = nearPlane;
    far = farPlane;
  }

  void setPerspective(
    double fovVerticalDeg,
    double aspectRatio, {
    double nearPlane = 0.2,
    double farPlane = 500.0,
  }) {
    isOrtho = false;
    aspect = aspectRatio;
    tanHalfFovY = math.tan(fovVerticalDeg * math.pi / 360.0);
    near = nearPlane;
    far = farPlane;
  }
}

/// Projected triangles of one mesh instance, reused while the camera, lights
/// and moving shadow casters stay exactly the same.
class _ProjectedMesh {
  _ProjectedMesh(this.mesh, this.params, this.count, this.hasClip)
    : x0 = Float32List(count),
      y0 = Float32List(count),
      x1 = Float32List(count),
      y1 = Float32List(count),
      x2 = Float32List(count),
      y2 = Float32List(count),
      depth = Float32List(count),
      colors = Int32List(count * 3),
      clip = Float32List(hasClip ? count * 12 : 0);

  final MeshData mesh;
  final Float64List params;
  final int count;
  final bool hasClip;
  final Float32List x0, y0, x1, y1, x2, y2, depth, clip;
  final Int32List colors;
  double minDepth = 1e9;
  double maxDepth = -1e9;
}

/// Shaded per-vertex colours of a static mesh instance (same matrix and
/// material as the previous frame). Lighting, shadows and fog only drift
/// slowly while the camera moves, so each triangle is re-shaded every ~0.1 s
/// instead of every frame (staggered per triangle so no frame pays for all).
/// Triangles near a moving shadow caster are never cached.
class _ColorEntry {
  _ColorEntry(this.mesh, this.triCount, this.key, this.epoch)
    : cols = Int32List(triCount * 3),
      due = Int32List(triCount);
  final MeshData mesh;
  final int triCount;
  final Float64List key;
  int epoch;
  final Int32List cols;
  final Int32List due;
}

/// Reusable 3D triangle batcher with O(N) 1024-bucket counting depth sort and PBR-like directional+sky shading.

@pragma('vm:prefer-inline')
int _c255(double v) => v <= 0.0 ? 0 : (v >= 255.0 ? 255 : (v + 0.5).toInt());

class SoftwareRenderer3D {
  static const int _buckets = 1024;
  int _capacity = 16384;
  late Float32List _triX0 = Float32List(_capacity);
  late Float32List _triY0 = Float32List(_capacity);
  late Float32List _triX1 = Float32List(_capacity);
  late Float32List _triY1 = Float32List(_capacity);
  late Float32List _triX2 = Float32List(_capacity);
  late Float32List _triY2 = Float32List(_capacity);
  late Float32List _triDepth = Float32List(_capacity);
  late Int32List _triColor = Int32List(_capacity * 3);
  late Int32List _order = Int32List(_capacity);
  final Int32List _counts = Int32List(_buckets);
  final Int32List _offsets = Int32List(_buckets);

  late Float32List _outXY = Float32List(_capacity * 6);
  late Int32List _outColors = Int32List(_capacity * 3);

  int _triCount = 0;
  int _backdropCount = 0;
  double _minDepth = 1e9;
  double _maxDepth = -1e9;

  double _halfScreenW = 1;
  double _halfScreenH = 1;
  double _screenW = 2;
  double _screenH = 2;
  DirectionalShadows? _shadows;
  final _meshQueue = <void Function()>[];
  ShadowCaster shadowCaster = ShadowCaster.none;
  final _depthRasterizer = DepthRasterizer();
  var _clipVertices = Float32List(0);
  var _gpuVertices = Float32List(0);
  bool _useDepth = false;

  // Projection cache (see [_ProjectedMesh]).
  static const int _cacheMinTriangles = 96;
  Float64List _stamp = Float64List(0);
  bool _cacheOn = false;
  Camera3D? _stampCamera;
  var _prevColor = <int, _ColorEntry>{};
  var _nextColor = <int, _ColorEntry>{};
  // Moving instances (vehicles, falling parts): matched frame to frame by mesh
  // and submission order instead of by matrix.
  var _mvPrev = <int, _ColorEntry>{};
  var _mvNext = <int, _ColorEntry>{};
  final _mvOrd = <int, int>{};
  var _seenPrev = <int>{};
  var _seenNext = <int>{};
  final Float64List _entryKey = Float64List(18);
  final Stopwatch _clockWatch = Stopwatch()..start();
  int _nowMs = 0;
  int _shadowFrame = 0;

  /// Triangles close to a moving shadow are re-shaded after this many ms (+0..31).
  int nearShadowTtlMs = 20;

  /// 1 = moving shadows every frame, 2 = every other frame, ...
  int movingShadowStride = 1;

  /// Uses box stand-ins for the shadows of big moving meshes (vehicles).
  bool boxShadows = false;

  /// Whether moving parts (bridge members, vehicles) cast shadows.
  bool movingShadows = true;
  int _colorEpoch = 1;
  double _lastLightning = 0;
  double _lastEx = 0, _lastEy = 0, _lastEz = 0;
  double _lastFx = 0, _lastFy = 0, _lastFz = 1;
  bool _hadShadows = false;
  static const int _colorTtlMs = 160;
  var _prevProjected = <int, _ProjectedMesh>{};
  var _nextProjected = <int, _ProjectedMesh>{};

  /// Casts the shadow of an axis-aligned block (centre [cx],[cy],[cz], size
  /// [sx],[sy],[sz]) without drawing it, for parts whose visible mesh is much
  /// taller than what can shade anything (piers sunk into the river).
  void castBlockShadow(
    ShadowCaster caster,
    double cx,
    double cy,
    double cz,
    double sx,
    double sy,
    double sz,
  ) {
    final shadows = _shadows;
    if (shadows == null || !shadows.needs(caster)) return;
    if (!movingShadows && caster == ShadowCaster.moving) return;
    shadows.rasterize(
      MeshData.unitCube.positions,
      caster,
      sx,
      0,
      0,
      cx,
      0,
      sy,
      0,
      cy,
      0,
      0,
      sz,
      cz,
    );
  }

  void beginFrame(double width, double height, {DirectionalShadows? shadows}) {
    _triCount = 0;
    _backdropCount = 0;
    _minDepth = 1e9;
    _maxDepth = -1e9;
    _screenW = width;
    _screenH = height;
    _halfScreenW = width * 0.5;
    _halfScreenH = height * 0.5;
    shadowCaster = ShadowCaster.none;
    _shadows = shadows;
    _meshQueue.clear();
    if (shadows != null) {
      // Moving shadows can be re-rasterised only every few frames: they lag by
      // a texel or two, which a 15-20 fps run never shows.
      _shadowFrame++;
      final reuse =
          movingShadowStride > 1 &&
          shadows.hasMoving &&
          _shadowFrame % movingShadowStride != 0;
      shadows.beginFrame(keepMoving: reuse);
    }
    _useDepth = _depthRasterizer.available;
  }

  /// Submit the floor under the scene before the regular geometry. Canvas
  /// must paint this large surface first, since a single average depth for a
  /// triangle spanning the whole map can put it in front of the river.
  void submitBackdrop(Camera3D cam, MeshData mesh, int color) {
    assert(_triCount == 0 && _meshQueue.isEmpty);
    submitMesh(cam, mesh, color);
    _meshQueue.add(() => _backdropCount = _triCount);
  }

  void _ensureCapacity(int needed) {
    if (needed <= _capacity) return;
    var next = _capacity * 2;
    while (next < needed) {
      next *= 2;
    }
    _triX0 = Float32List(next)..setRange(0, _triCount, _triX0);
    _triY0 = Float32List(next)..setRange(0, _triCount, _triY0);
    _triX1 = Float32List(next)..setRange(0, _triCount, _triX1);
    _triY1 = Float32List(next)..setRange(0, _triCount, _triY1);
    _triX2 = Float32List(next)..setRange(0, _triCount, _triX2);
    _triY2 = Float32List(next)..setRange(0, _triCount, _triY2);
    _triDepth = Float32List(next)..setRange(0, _triCount, _triDepth);
    _triColor = Int32List(next * 3)..setRange(0, _triCount * 3, _triColor);
    _order = Int32List(next);
    _outXY = Float32List(next * 6);
    _outColors = Int32List(next * 3);
    _capacity = next;
  }

  void _ensureClipCapacity(int needed, int used) {
    if (_clipVertices.length >= needed * 12) return;
    final capacity = math.max(_capacity, needed);
    _clipVertices = Float32List(capacity * 12)
      ..setRange(0, used * 12, _clipVertices);
  }

  int _shadeColor(
    Camera3D cam,
    int argb,
    double nx,
    double ny,
    double nz,
    bool unlit,
    double metallic, [
    double sunVisibility = 1,
    double worldY = 0,
  ]) {
    if (unlit) return argb;
    final a = SceneStyle.alpha8(argb);
    final r0 = (argb >>> 16) & 0xFF;
    final g0 = (argb >>> 8) & 0xFF;
    final b0 = argb & 0xFF;

    final ndotlRaw = nx * cam.lx + ny * cam.ly + nz * cam.lz;
    final ndotl = ndotlRaw > 0.0 ? ndotlRaw : 0.0;
    // Wrap lighting: the terminator softens instead of cutting off at 90deg.
    final wrap = cam.wrapLight;
    final lambert = math.max(0.0, (ndotlRaw + wrap) / (1.0 + wrap));
    final direct = cam.directLight * sunVisibility;
    final diffuse = 0.71 * lambert * direct;

    // Hemisphere light: cool sky from above, warm sand bounce from below.
    final up = ny * 0.5 + 0.5;
    // Cheap ambient occlusion: walls and undersides near the floor get dark.
    var ao = 1.0;
    if (cam.aoStrength > 0) {
      var aoT = (worldY - cam.aoBase) / cam.aoHeight;
      aoT = aoT < 0.0 ? 0.0 : (aoT > 1.0 ? 1.0 : aoT);
      final low = 1.0 - aoT;
      final facing = 1.0 - (ny > 0 ? ny : 0.0) * 0.75;
      ao = 1.0 - cam.aoStrength * low * facing;
    }
    final (tr, tg, tb) = cam.ambientTint;
    final ambR = (cam.groundR + (cam.skyR - cam.groundR) * up) * tr * ao;
    final ambG = (cam.groundG + (cam.skyG - cam.groundG) * up) * tg * ao;
    final ambB = (cam.groundB + (cam.skyB - cam.groundB) * up) * tb * ao;

    // Fresnel term from the view direction (camera forward is -view).
    final facing = -(nx * cam.fx + ny * cam.fy + nz * cam.fz);
    var fres = 1.0 - (facing < 0 ? 0.0 : (facing > 1 ? 1.0 : facing));
    fres = fres * fres * fres;

    // Specular for metal / wet surfaces: sun-coloured, tinted by the metal.
    var spec = 0.0;
    var specTint = 0.0;
    var sheen = 0.0;
    if (metallic > 0.05) {
      specTint = metallic * 1.2 > 1.0 ? 1.0 : metallic * 1.2;
      if (ndotl > 0.0) {
        final hx = cam.lx - cam.fx;
        final hy = cam.ly - cam.fy;
        final hz = cam.lz - cam.fz;
        final hl = math.sqrt(hx * hx + hy * hy + hz * hz);
        if (hl > 1e-4) {
          final ndoth = math.max(0.0, (nx * hx + ny * hy + nz * hz) / hl);
          final h2 = ndoth * ndoth;
          final h4 = h2 * h2;
          final h8 = h4 * h4;
          final h16 = h8 * h8;
          spec =
              metallic *
              (0.30 + 0.26 * cam.wetness) *
              (h16 + 0.25 * h4 * h2) *
              direct;
        }
      }
      // Sky reflection building up at grazing angles.
      sheen = metallic * fres * 0.34;
    }

    // Back-light rim: strongest when the camera looks toward the sun.
    var rim = 0.0;
    if (cam.rimStrength > 0) {
      final back = cam.fx * cam.lx + cam.fy * cam.ly + cam.fz * cam.lz;
      if (back > 0) {
        final lit = 0.5 + 0.5 * sunVisibility;
        final cap = cam.directLight > 1.0 ? 1.0 : cam.directLight;
        rim = cam.rimStrength * 0.42 * fres * (0.2 + 0.8 * back) * lit * cap;
      }
    }

    final flash = cam.lightning;
    final lr = ambR + diffuse * cam.sunR + rim * cam.sunR + flash * 0.72;
    final lg = ambG + diffuse * cam.sunG + rim * cam.sunG + flash * 0.85;
    final lb = ambB + diffuse * cam.sunB + rim * cam.sunB + flash;

    final sr = cam.sunR * (1 - specTint) + (r0 / 255.0) * 1.3 * specTint;
    final sg = cam.sunG * (1 - specTint) + (g0 / 255.0) * 1.3 * specTint;
    final sb = cam.sunB * (1 - specTint) + (b0 / 255.0) * 1.3 * specTint;

    final r = _c255(r0 * lr + 255.0 * (spec * sr + sheen * cam.skyR));
    final g = _c255(g0 * lg + 250.0 * (spec * sg + sheen * cam.skyG));
    final b = _c255(b0 * lb + 240.0 * (spec * sb + sheen * cam.skyB));
    return (a << 24) | (r << 16) | (g << 8) | b;
  }

  /// Distance + height fog. (rx, ry, rz) is the point relative to the camera.
  int _fogColor(
    Camera3D cam,
    int argb,
    double depth,
    double rx,
    double ry,
    double rz,
  ) {
    final fogDepth = depth - cam.fogDepthOffset;
    if (fogDepth <= 11.0) return argb;
    final visibility = math.min(1.0, (fogDepth - 11.0) / 62.0);
    var amount = visibility * visibility * cam.fogStrength;
    // Haze pools near the ground (desert dust at the horizon) and thins
    // toward high peaks.
    final y = ry + cam.ey;
    final top = cam.hazeTop;
    var low = (top - y) / (top + 4.0);
    low = low < 0.0 ? 0.0 : (low > 1.0 ? 1.0 : low);
    var high = (y - top * 0.5) / top;
    high = high < 0.0 ? 0.0 : (high > 1.0 ? 1.0 : high);
    amount *= 1.0 - 0.3 * high + cam.dust * 0.8 * low;
    if (amount > 0.96) amount = 0.96;
    var tint = cam.fogColor;
    if (cam.fogGlow > 0 && amount > 0.01) {
      // Haze lights up in the direction of the sun.
      final len = math.sqrt(rx * rx + ry * ry + rz * rz);
      if (len > 1e-4) {
        final c = (rx * cam.lx + ry * cam.ly + rz * cam.lz) / len;
        if (c > 0.0) {
          final c2 = c * c;
          final c4 = c2 * c2;
          final glow = c4 * c * cam.fogGlow * 0.75;
          final sunArgb =
              0xFF000000 |
              ((cam.sunR * 255).round().clamp(0, 255) << 16) |
              ((cam.sunG * 255).round().clamp(0, 255) << 8) |
              (cam.sunB * 255).round().clamp(0, 255);
          tint = SceneStyle.blendArgb(tint, sunArgb, glow);
        }
      }
    }
    // Keep fog from turning translucent water and particle effects opaque.
    tint = (tint & 0x00FFFFFF) | (argb & 0xFF000000);
    return SceneStyle.blendArgb(argb, tint, amount);
  }

  /// Submit a MeshData with optional local->world transform (pos, Euler XYZ degrees, scale) and base ARGB color.
  void submitMesh(
    Camera3D cam,
    MeshData mesh,
    int color, {
    double px = 0,
    double py = 0,
    double pz = 0,
    double rxDeg = 0,
    double ryDeg = 0,
    double rzDeg = 0,
    double sx = 1,
    double sy = 1,
    double sz = 1,
    bool unlit = false,
    double metallic = 0.0,
    bool twoSidedCullOff = false,
    double depthBias = 0.0,
    bool useMeshColors = false,
  }) {
    final triN = mesh.triCount;
    if (triN == 0) return;
    _ensureCapacity(_triCount + triN);

    final hasRot = rxDeg != 0 || ryDeg != 0 || rzDeg != 0;
    double m00 = sx, m01 = 0, m02 = 0;
    double m10 = 0, m11 = sy, m12 = 0;
    double m20 = 0, m21 = 0, m22 = sz;
    double n00 = 1, n01 = 0, n02 = 0;
    double n10 = 0, n11 = 1, n12 = 0;
    double n20 = 0, n21 = 0, n22 = 1;

    if (hasRot) {
      // Compose the yaw, pitch, and roll rotations.
      final ax = rxDeg * math.pi / 180.0;
      final ay = ryDeg * math.pi / 180.0;
      final az = rzDeg * math.pi / 180.0;
      final cx = math.cos(ax), sinx = math.sin(ax);
      final cy = math.cos(ay), siny = math.sin(ay);
      final cz = math.cos(az), sinz = math.sin(az);

      // R = Ry * Rz * Rx (covers single-axis X=90 cylinders, Y=90 GLBs, Z=roll beams cleanly!)
      // Wait: in MotorVehicle wheels: parent has Rz(-spin), child Cylinder has Rx(90).
      // Rotation order: Rz * Ry * Rx (intrinsic XYZ / extrinsic ZYX).
      final r00 = cy * cz;
      final r01 = cz * sinx * siny - cx * sinz;
      final r02 = cx * cz * siny + sinx * sinz;
      final r10 = cy * sinz;
      final r11 = cx * cz + sinx * siny * sinz;
      final r12 = cx * siny * sinz - cz * sinx;
      final r20 = -siny;
      final r21 = cy * sinx;
      final r22 = cx * cy;

      n00 = r00;
      n01 = r01;
      n02 = r02;
      n10 = r10;
      n11 = r11;
      n12 = r12;
      n20 = r20;
      n21 = r21;
      n22 = r22;

      m00 = r00 * sx;
      m01 = r01 * sy;
      m02 = r02 * sz;
      m10 = r10 * sx;
      m11 = r11 * sy;
      m12 = r12 * sz;
      m20 = r20 * sx;
      m21 = r21 * sy;
      m22 = r22 * sz;
    }

    submitMeshMatrix(
      cam,
      mesh,
      color,
      m00,
      m01,
      m02,
      px,
      m10,
      m11,
      m12,
      py,
      m20,
      m21,
      m22,
      pz,
      n00,
      n01,
      n02,
      n10,
      n11,
      n12,
      n20,
      n21,
      n22,
      unlit: unlit,
      metallic: metallic,
      twoSidedCullOff: twoSidedCullOff,
      depthBias: depthBias,
      useMeshColors: useMeshColors,
    );
  }

  void submitMeshMatrix(
    Camera3D cam,
    MeshData mesh,
    int overrideColor,
    double m00,
    double m01,
    double m02,
    double tx,
    double m10,
    double m11,
    double m12,
    double ty,
    double m20,
    double m21,
    double m22,
    double tz,
    double n00,
    double n01,
    double n02,
    double n10,
    double n11,
    double n12,
    double n20,
    double n21,
    double n22, {
    bool unlit = false,
    double metallic = 0.0,
    bool twoSidedCullOff = false,
    double depthBias = 0.0,
    bool useMeshColors = false,
  }) {
    if (mesh.triCount == 0) return;
    final shadows = _shadows;
    final caster = shadowCaster;
    _stampCamera = cam;
    if (!unlit &&
        shadows != null &&
        shadows.needs(caster) &&
        (movingShadows || caster != ShadowCaster.moving)) {
      shadows.rasterize(
        caster == ShadowCaster.moving
            ? (boxShadows ? mesh.shadowBoxes : mesh.shadowPositions)
            : mesh.positions,
        caster,
        m00,
        m01,
        m02,
        tx,
        m10,
        m11,
        m12,
        ty,
        m20,
        m21,
        m22,
        tz,
      );
    }

    void project() {
      if (!_cacheOn || mesh.triCount < _cacheMinTriangles) {
        _projectMesh(
          cam,
          mesh,
          overrideColor,
          m00,
          m01,
          m02,
          tx,
          m10,
          m11,
          m12,
          ty,
          m20,
          m21,
          m22,
          tz,
          n00,
          n01,
          n02,
          n10,
          n11,
          n12,
          n20,
          n21,
          n22,
          unlit,
          metallic,
          twoSidedCullOff,
          depthBias,
          useMeshColors,
        );
        return;
      }
      _projectCached(
        mesh,
        Float64List.fromList([
          m00, m01, m02, tx, m10, m11, m12, ty, m20, m21, m22, tz, //
          n00, n01, n02, n10, n11, n12, n20, n21, n22,
          overrideColor.toDouble(),
          unlit ? 1 : 0,
          metallic,
          twoSidedCullOff ? 1 : 0,
          depthBias,
          useMeshColors ? 1 : 0,
        ]),
        () => _projectMesh(
          cam,
          mesh,
          overrideColor,
          m00,
          m01,
          m02,
          tx,
          m10,
          m11,
          m12,
          ty,
          m20,
          m21,
          m22,
          tz,
          n00,
          n01,
          n02,
          n10,
          n11,
          n12,
          n20,
          n21,
          n22,
          unlit,
          metallic,
          twoSidedCullOff,
          depthBias,
          useMeshColors,
        ),
      );
    }

    if (kPerfHarness) PerfStage.queueIn.add(mesh.triCount);
    _meshQueue.add(project);
  }

  void _projectMesh(
    Camera3D cam,
    MeshData mesh,
    int overrideColor,
    double m00,
    double m01,
    double m02,
    double tx,
    double m10,
    double m11,
    double m12,
    double ty,
    double m20,
    double m21,
    double m22,
    double tz,
    double n00,
    double n01,
    double n02,
    double n10,
    double n11,
    double n12,
    double n20,
    double n21,
    double n22,
    bool unlit,
    double metallic,
    bool twoSidedCullOff,
    double depthBias,
    bool useMeshColors,
  ) {
    final triN = mesh.triCount;
    _ensureCapacity(_triCount + triN);
    if (_useDepth) _ensureClipCapacity(_triCount + triN, _triCount);

    final pos = mesh.positions;
    final nrm = mesh.normals;
    final cols = mesh.triColors;

    final ex = cam.ex, ey = cam.ey, ez = cam.ez;
    final rx = cam.rx, ry = cam.ry, rz = cam.rz;
    final ux = cam.ux, uy = cam.uy, uz = cam.uz;
    final fx = cam.fx, fy = cam.fy, fz = cam.fz;
    final isOrtho = cam.isOrtho;
    final invHalfW = isOrtho
        ? 1.0 / cam.halfW
        : 1.0 / (cam.tanHalfFovY * cam.aspect);
    final invHalfH = isOrtho ? 1.0 / cam.halfH : 1.0 / cam.tanHalfFovY;
    final near = cam.near;
    final far = cam.far;
    final depthRange = 1 / (far - near);
    final hw = _halfScreenW;
    final hh = _halfScreenH;
    final sw = _screenW;
    final sh = _screenH;
    final shadows = unlit ? null : _shadows;

    // Static instances keep their shaded colours between frames.
    _ColorEntry? entry;
    var movingEntry = false;
    if (!unlit && triN >= 48) {
      final k = _entryKey;
      k[0] = m00; k[1] = m01; k[2] = m02; k[3] = tx;
      k[4] = m10; k[5] = m11; k[6] = m12; k[7] = ty;
      k[8] = m20; k[9] = m21; k[10] = m22; k[11] = tz;
      k[12] = overrideColor.toDouble();
      k[13] = metallic;
      k[14] = (twoSidedCullOff ? 1 : 0) + (useMeshColors ? 2 : 0);
      k[15] = depthBias;
      k[16] = triN.toDouble();
      k[17] = 0;
      final key = Object.hash(identityHashCode(mesh), Object.hashAll(k));
      var e = _prevColor.remove(key) ?? _nextColor[key];
      if (e != null) {
        var same = identical(e.mesh, mesh);
        for (var i = 0; same && i < 18; i++) {
          if (e.key[i] != k[i]) same = false;
        }
        if (!same) e = null;
      }
      if (e == null) {
        if (_seenPrev.contains(key)) {
          e = _ColorEntry(mesh, triN, Float64List.fromList(k), _colorEpoch);
        } else {
          _seenNext.add(key);
        }
      } else if (e.epoch != _colorEpoch) {
        e.due.fillRange(0, e.due.length, 0);
        e.epoch = _colorEpoch;
      }
      if (e != null) {
        _nextColor[key] = e;
      } else {
        // Not a still instance: follow it as a moving one.
        final mid = identityHashCode(mesh);
        final ord = (_mvOrd[mid] ?? 0) + 1;
        _mvOrd[mid] = ord;
        final mkey = Object.hash(mid, ord);
        var m = _mvPrev.remove(mkey) ?? _mvNext[mkey];
        if (m != null) {
          final mk = m.key;
          var ok =
              identical(m.mesh, mesh) &&
              m.triCount == triN &&
              mk[12] == k[12] &&
              mk[13] == k[13] &&
              mk[14] == k[14] &&
              mk[15] == k[15];
          if (ok) {
            for (var i = 0; i < 12 && ok; i++) {
              final d = (mk[i] - k[i]).abs();
              if (d > ((i & 3) == 3 ? 1.5 : 0.08)) ok = false;
            }
          }
          if (!ok) m = null;
        }
        if (m == null) {
          m = _ColorEntry(mesh, triN, Float64List.fromList(k), _colorEpoch);
        } else {
          for (var i = 0; i < 12; i++) {
            m.key[i] = k[i];
          }
          if (m.epoch != _colorEpoch) {
            m.due.fillRange(0, m.due.length, 0);
            m.epoch = _colorEpoch;
          }
        }
        _mvNext[mkey] = m;
        e = m;
        movingEntry = true;
      }
      entry = e;
    }
    final cCols = entry?.cols;
    final cDue = entry?.due;
    final nowMs = _nowMs;
    final nearBase = nearShadowTtlMs;

    var outIdx = _triCount;
    final startTri = outIdx;
    final chunks = mesh.chunks;
    final chunkOrder = chunks.order;
    final chunkStarts = chunks.starts;
    final chunkBoxes = chunks.boxes;
    final chunkCount = chunks.count;
    for (var ci = 0; ci < chunkCount; ci++) {
      // Skip a whole chunk when its box is behind, beyond or off to one side.
      final bo = ci * 6;
      var behind = 0, beyond = 0, left = 0, right = 0, above = 0, below = 0;
      for (var corner = 0; corner < 8; corner++) {
        final lx = (corner & 1) == 0 ? chunkBoxes[bo] : chunkBoxes[bo + 3];
        final ly = (corner & 2) == 0 ? chunkBoxes[bo + 1] : chunkBoxes[bo + 4];
        final lz = (corner & 4) == 0 ? chunkBoxes[bo + 2] : chunkBoxes[bo + 5];
        final wx = m00 * lx + m01 * ly + m02 * lz + tx - ex;
        final wy = m10 * lx + m11 * ly + m12 * lz + ty - ey;
        final wz = m20 * lx + m21 * ly + m22 * lz + tz - ez;
        final dz = wx * fx + wy * fy + wz * fz;
        if (dz < near) behind++;
        if (dz > far) beyond++;
        final dx = wx * rx + wy * ry + wz * rz;
        final dy = wx * ux + wy * uy + wz * uz;
        double px, py;
        if (isOrtho) {
          px = hw * (1.0 + dx * invHalfW);
          py = hh * (1.0 - dy * invHalfH);
        } else {
          final iz = 1.0 / (dz < near ? near : dz);
          px = hw * (1.0 + dx * iz * invHalfW);
          py = hh * (1.0 - dy * iz * invHalfH);
        }
        if (px < -80) left++;
        if (px > sw + 80) right++;
        if (py < -80) above++;
        if (py > sh + 80) below++;
      }
      if (behind == 8 || beyond == 8) continue;
      // Side tests are only valid when no corner is behind the camera.
      if (behind == 0 && (left == 8 || right == 8 || above == 8 || below == 8)) {
        continue;
      }
      final slotEnd = chunkStarts[ci + 1];
      for (var slot = chunkStarts[ci]; slot < slotEnd; slot++) {
      final t = chunkOrder == null ? slot : chunkOrder[slot];
      final base = t * 9;
      final ax0 = pos[base], ay0 = pos[base + 1], az0 = pos[base + 2];
      final bx0 = pos[base + 3], by0 = pos[base + 4], bz0 = pos[base + 5];
      final cx0 = pos[base + 6], cy0 = pos[base + 7], cz0 = pos[base + 8];

      final awx = m00 * ax0 + m01 * ay0 + m02 * az0 + tx - ex;
      final awy = m10 * ax0 + m11 * ay0 + m12 * az0 + ty - ey;
      final awz = m20 * ax0 + m21 * ay0 + m22 * az0 + tz - ez;

      final az = awx * fx + awy * fy + awz * fz;

      final bwx = m00 * bx0 + m01 * by0 + m02 * bz0 + tx - ex;
      final bwy = m10 * bx0 + m11 * by0 + m12 * bz0 + ty - ey;
      final bwz = m20 * bx0 + m21 * by0 + m22 * bz0 + tz - ez;

      final bz = bwx * fx + bwy * fy + bwz * fz;

      final cwx = m00 * cx0 + m01 * cy0 + m02 * cz0 + tx - ex;
      final cwy = m10 * cx0 + m11 * cy0 + m12 * cz0 + ty - ey;
      final cwz = m20 * cx0 + m21 * cy0 + m22 * cz0 + tz - ez;

      final cz = cwx * fx + cwy * fy + cwz * fz;

      if (az < near && bz < near && cz < near) continue;
      if (az > far && bz > far && cz > far) continue;
      final crossesNear = az < near || bz < near || cz < near;
      final crossesFar = az > far || bz > far || cz > far;
      final needsClip = crossesNear || crossesFar;
      final daz = az < near ? near : az;
      final dbz = bz < near ? near : bz;
      final dcz = cz < near ? near : cz;

      final ax = awx * rx + awy * ry + awz * rz;
      final ay = awx * ux + awy * uy + awz * uz;
      final bx = bwx * rx + bwy * ry + bwz * rz;
      final by = bwx * ux + bwy * uy + bwz * uz;
      final cx = cwx * rx + cwy * ry + cwz * rz;
      final cy = cwx * ux + cwy * uy + cwz * uz;

      double sx0, sy0, sx1, sy1, sx2, sy2;
      if (isOrtho) {
        sx0 = hw * (1.0 + ax * invHalfW);
        sy0 = hh * (1.0 - ay * invHalfH);
        sx1 = hw * (1.0 + bx * invHalfW);
        sy1 = hh * (1.0 - by * invHalfH);
        sx2 = hw * (1.0 + cx * invHalfW);
        sy2 = hh * (1.0 - cy * invHalfH);
      } else {
        final ia = 1.0 / daz;
        final ib = 1.0 / dbz;
        final ic = 1.0 / dcz;
        sx0 = hw * (1.0 + ax * ia * invHalfW);
        sy0 = hh * (1.0 - ay * ia * invHalfH);
        sx1 = hw * (1.0 + bx * ib * invHalfW);
        sy1 = hh * (1.0 - by * ib * invHalfH);
        sx2 = hw * (1.0 + cx * ic * invHalfW);
        sy2 = hh * (1.0 - cy * ic * invHalfH);
      }

      // Screen-space bounding box frustum cull.
      if (!needsClip) {
        if (sx0 < -80 && sx1 < -80 && sx2 < -80) continue;
        if (sx0 > sw + 80 && sx1 > sw + 80 && sx2 > sw + 80) continue;
        if (sy0 < -80 && sy1 < -80 && sy2 < -80) continue;
        if (sy0 > sh + 80 && sy1 > sh + 80 && sy2 > sh + 80) continue;
      }

      // Backface culling in screen space (CCW in 3D right-handed -> negative 2D cross product because screen Y is down).
      final area2 = (sx1 - sx0) * (sy2 - sy0) - (sy1 - sy0) * (sx2 - sx0);
      if (!needsClip && !twoSidedCullOff && area2 >= 0.0) continue;
      if (!needsClip && area2.abs() < 0.05) continue;

      final nb = t * 3;
      final lnx = nrm[nb], lny = nrm[nb + 1], lnz = nrm[nb + 2];
      var wnx = n00 * lnx + n01 * lny + n02 * lnz;
      var wny = n10 * lnx + n11 * lny + n12 * lnz;
      var wnz = n20 * lnx + n21 * lny + n22 * lnz;
      final backFacing = needsClip && !isOrtho
          ? awx * wnx + awy * wny + awz * wnz > 0
          : area2 > 0;
      if (needsClip && backFacing && !twoSidedCullOff) continue;
      if (twoSidedCullOff && backFacing) {
        wnx = -wnx;
        wny = -wny;
        wnz = -wnz;
      }

      final colorBase = outIdx * 3;
      var reused = false;
      var nearMoving = false;
      if (kPerfHarness) {
        if (cCols == null) {
          if (unlit) {
            PerfStage.cUnlit++;
          } else if (triN < 48) {
            PerfStage.cSmall++;
          } else {
            PerfStage.cNoEntry++;
          }
        }
      }
      if (cCols != null && !needsClip) {
        final shadowsNow = _shadows;
        nearMoving =
            !movingEntry &&
            shadowsNow != null &&
            (shadowsNow.nearMoving(awx + ex, awy + ey, awz + ez) ||
                shadowsNow.nearMoving(bwx + ex, bwy + ey, bwz + ez) ||
                shadowsNow.nearMoving(cwx + ex, cwy + ey, cwz + ez));
        final left = cDue![t] - nowMs;
        // Near a moving caster a triangle is re-shaded every ~40 ms.
        if (left > 0 && (!nearMoving || left <= nearBase + 40)) {
          final o = t * 3;
          _triColor[colorBase] = cCols[o];
          _triColor[colorBase + 1] = cCols[o + 1];
          _triColor[colorBase + 2] = cCols[o + 2];
          reused = true;
          if (kPerfHarness) PerfStage.occTris++;
        }
      }
      if (kPerfHarness && cCols != null && !reused) {
        if (nearMoving) {
          PerfStage.cNear++;
        } else {
          PerfStage.cExpired++;
        }
      }
      if (!reused) {
        final rawCol = useMeshColors ? cols[t] : overrideColor;
        final centroidY = ey + (awy + bwy + cwy) * 0.3333333;
        final shaded = _shadeColor(
          cam,
          rawCol,
          wnx,
          wny,
          wnz,
          unlit,
          metallic,
          1,
          centroidY,
        );
        final normalLight = wnx * cam.lx + wny * cam.ly + wnz * cam.lz;
        if (shadows != null && normalLight > 0.01) {
          final a = shadows.occlusion(awx + ex, awy + ey, awz + ez, normalLight);
          final b = shadows.occlusion(bwx + ex, bwy + ey, bwz + ez, normalLight);
          final c = shadows.occlusion(cwx + ex, cwy + ey, cwz + ez, normalLight);
          if (a + b + c > 0) {
            final shadowed = _shadeColor(
              cam,
              rawCol,
              wnx,
              wny,
              wnz,
              false,
              metallic,
              SceneStyle.shadowSunVisibility,
              centroidY,
            );
            _triColor[colorBase] = SceneStyle.blendArgb(shaded, shadowed, a);
            _triColor[colorBase + 1] = SceneStyle.blendArgb(shaded, shadowed, b);
            _triColor[colorBase + 2] = SceneStyle.blendArgb(shaded, shadowed, c);
          } else {
            _triColor[colorBase] = _triColor[colorBase + 1] =
                _triColor[colorBase + 2] = shaded;
          }
        } else {
          _triColor[colorBase] = _triColor[colorBase + 1] =
              _triColor[colorBase + 2] = shaded;
        }

        if (!unlit && cam.fogStrength > 0) {
          _triColor[colorBase] = _fogColor(
            cam,
            _triColor[colorBase],
            az,
            awx,
            awy,
            awz,
          );
          _triColor[colorBase + 1] = _fogColor(
            cam,
            _triColor[colorBase + 1],
            bz,
            bwx,
            bwy,
            bwz,
          );
          _triColor[colorBase + 2] = _fogColor(
            cam,
            _triColor[colorBase + 2],
            cz,
            cwx,
            cwy,
            cwz,
          );
        }
        if (cCols != null && !needsClip) {
          final o = t * 3;
          cCols[o] = _triColor[colorBase];
          cCols[o + 1] = _triColor[colorBase + 1];
          cCols[o + 2] = _triColor[colorBase + 2];
          final jitter = ((t * 40503) >> 4) & 127;
          cDue![t] =
              nowMs +
              (nearMoving
                  ? nearBase + (jitter & 31)
                  : movingEntry
                  ? 90 + (jitter & 63)
                  : _colorTtlMs + jitter);
        }
      }

      if (needsClip) {
        // Cut edges where they meet the camera plane before dividing by Z.
        // Clamping individual vertex depths stretches nearby faces on Canvas.
        var polygon = [
          (ax, ay, az, _triColor[colorBase]),
          (bx, by, bz, _triColor[colorBase + 1]),
          (cx, cy, cz, _triColor[colorBase + 2]),
        ];
        if (crossesNear) {
          polygon = _clipAtDepth(polygon, near, keepBeyond: true);
        }
        if (crossesFar) polygon = _clipAtDepth(polygon, far, keepBeyond: false);
        _triCount = outIdx;
        // A clipped triangle can contribute extra faces. Leave room for the
        // remaining triangles in this mesh as well.
        final needed = outIdx + polygon.length - 2 + triN;
        _ensureCapacity(needed);
        if (_useDepth) _ensureClipCapacity(needed, outIdx);
        for (var i = 1; i + 1 < polygon.length; i++) {
          _writeClippedFace(
            outIdx++,
            [polygon[0], polygon[i], polygon[i + 1]],
            cam,
            invHalfW,
            invHalfH,
            depthBias,
          );
        }
        continue;
      }

      final avgZ = (daz + dbz + dcz) * 0.3333333 + depthBias;
      if (avgZ < _minDepth) _minDepth = avgZ;
      if (avgZ > _maxDepth) _maxDepth = avgZ;

      _triX0[outIdx] = sx0;
      _triY0[outIdx] = sy0;
      _triX1[outIdx] = sx1;
      _triY1[outIdx] = sy1;
      _triX2[outIdx] = sx2;
      _triY2[outIdx] = sy2;
      _triDepth[outIdx] = avgZ;
      if (_useDepth) {
        // Keep the real geometry depth for visibility. Existing decal biases
        // used by Canvas only need a small offset with a hardware depth test.
        final offset = depthBias.clamp(-0.8, 0.8) * 0.02;
        final zScale = isOrtho ? depthRange : far * depthRange;
        final start = outIdx * 12;
        _clipVertices[start] = ax * invHalfW;
        _clipVertices[start + 1] = ay * invHalfH;
        _clipVertices[start + 2] = (az - near + offset) * zScale;
        _clipVertices[start + 3] = isOrtho ? 1 : az;
        _clipVertices[start + 4] = bx * invHalfW;
        _clipVertices[start + 5] = by * invHalfH;
        _clipVertices[start + 6] = (bz - near + offset) * zScale;
        _clipVertices[start + 7] = isOrtho ? 1 : bz;
        _clipVertices[start + 8] = cx * invHalfW;
        _clipVertices[start + 9] = cy * invHalfH;
        _clipVertices[start + 10] = (cz - near + offset) * zScale;
        _clipVertices[start + 11] = isOrtho ? 1 : cz;
      }
      outIdx++;
      }
    }
    _triCount = outIdx;
    if (kPerfHarness) {
      PerfStage.trisIn += triN;
      PerfStage.trisOut += outIdx - startTri;
      PerfStage.meshes++;
    }
  }

  List<(double, double, double, int)> _clipAtDepth(
    List<(double, double, double, int)> polygon,
    double plane, {
    required bool keepBeyond,
  }) {
    final result = <(double, double, double, int)>[];
    if (polygon.isEmpty) return result;
    bool inside(double z) => keepBeyond ? z >= plane : z <= plane;
    // Always interpolate from the same end of a shared edge. Adjacent faces
    // can have opposite winding and still need identical cut positions.
    var a = polygon.last;
    for (final b in polygon) {
      final aInside = inside(a.$3);
      final bInside = inside(b.$3);
      if (aInside != bInside && a.$3 != plane && b.$3 != plane) {
        final low = a.$3 < b.$3 ? a : b;
        final high = a.$3 < b.$3 ? b : a;
        final t = (plane - low.$3) / (high.$3 - low.$3);
        result.add((
          low.$1 + (high.$1 - low.$1) * t,
          low.$2 + (high.$2 - low.$2) * t,
          plane,
          SceneStyle.blendArgb(low.$4, high.$4, t),
        ));
      }
      if (bInside) result.add(b);
      a = b;
    }
    return result;
  }

  void _writeClippedFace(
    int index,
    List<(double, double, double, int)> vertices,
    Camera3D cam,
    double invHalfW,
    double invHalfH,
    double depthBias,
  ) {
    final isOrtho = cam.isOrtho;
    final zScale = (isOrtho ? 1.0 : cam.far) / (cam.far - cam.near);
    final offset = depthBias.clamp(-0.8, 0.8) * 0.02;
    final screenX = [_triX0, _triX1, _triX2];
    final screenY = [_triY0, _triY1, _triY2];
    var depthSum = 0.0;
    for (var i = 0; i < vertices.length; i++) {
      final (x, y, z, color) = vertices[i];
      final w = isOrtho ? 1.0 : z;
      final clipX = x * invHalfW;
      final clipY = y * invHalfH;
      screenX[i][index] = _halfScreenW * (1 + clipX / w);
      screenY[i][index] = _halfScreenH * (1 - clipY / w);
      _triColor[index * 3 + i] = color;
      depthSum += z;
      if (_useDepth) {
        final position = index * 12 + i * 4;
        _clipVertices[position] = clipX;
        _clipVertices[position + 1] = clipY;
        _clipVertices[position + 2] = ((z - cam.near + offset) * zScale).clamp(
          0.0,
          w,
        );
        _clipVertices[position + 3] = w;
      }
    }
    final depth = depthSum / 3 + depthBias;
    _triDepth[index] = depth;
    _minDepth = math.min(_minDepth, depth);
    _maxDepth = math.max(_maxDepth, depth);
  }

  /// Decides whether last frame's projected meshes are still valid: same
  /// camera, lighting, viewport and moving shadow casters.
  void _prepareCache() {
    final cam = _stampCamera;
    if (cam == null) {
      _cacheOn = false;
      return;
    }
    final next = Float64List.fromList([
      cam.rx, cam.ry, cam.rz, cam.ux, cam.uy, cam.uz, cam.fx, cam.fy, cam.fz, //
      cam.ex, cam.ey, cam.ez, cam.isOrtho ? 1 : 0, cam.halfW, cam.halfH,
      cam.near, cam.far, cam.tanHalfFovY, cam.aspect, //
      cam.lx, cam.ly, cam.lz, cam.sunR, cam.sunG, cam.sunB, cam.directLight,
      cam.ambientTint.$1, cam.ambientTint.$2, cam.ambientTint.$3,
      cam.fogStrength, cam.fogColor.toDouble(), cam.wetness, cam.lightning,
      cam.skyR, cam.skyG, cam.skyB, cam.groundR, cam.groundG, cam.groundB,
      cam.wrapLight, cam.rimStrength, cam.aoStrength, cam.aoBase, cam.aoHeight,
      cam.dust, cam.warmth, cam.fogGlow, cam.hazeTop, cam.fogDepthOffset,
      _screenW, _screenH, _useDepth ? 1 : 0, _shadows == null ? 0 : 1,
      (_shadows?.movingChecksum() ?? 0).toDouble(),
    ]);
    var same = next.length == _stamp.length;
    for (var i = 0; same && i < next.length; i++) {
      if (next[i] != _stamp[i]) same = false;
    }
    _stamp = next;
    _cacheOn = same;
    if (!same) {
      _prevProjected.clear();
      _nextProjected.clear();
    }
  }

  /// Drops cached colours on a camera cut, a lightning flash or when shadows
  /// switch on/off. Gradual changes are picked up by the per-triangle expiry.
  void _prepareColorEpoch() {
    final cam = _stampCamera;
    _nowMs = _clockWatch.elapsedMilliseconds;
    if (cam == null) return;
    var bump = false;
    final dx = cam.ex - _lastEx, dy = cam.ey - _lastEy, dz = cam.ez - _lastEz;
    if (dx * dx + dy * dy + dz * dz > 2.25) bump = true;
    final fdot = cam.fx * _lastFx + cam.fy * _lastFy + cam.fz * _lastFz;
    if (fdot < 0.999) bump = true;
    if ((cam.lightning - _lastLightning).abs() > 0.002) bump = true;
    if ((_shadows != null) != _hadShadows) bump = true;
    _lastEx = cam.ex;
    _lastEy = cam.ey;
    _lastEz = cam.ez;
    _lastFx = cam.fx;
    _lastFy = cam.fy;
    _lastFz = cam.fz;
    _lastLightning = cam.lightning;
    _hadShadows = _shadows != null;
    if (bump) {
      _colorEpoch++;
      if (kPerfHarness) {
        PerfStage.occMiss++;
        if (dx * dx + dy * dy + dz * dz > 2.25) PerfStage.occNear += 1;
        if (fdot < 0.999) PerfStage.occNear += 1000;
      }
    }
  }

  void _projectCached(MeshData mesh, Float64List params, void Function() run) {
    final key = Object.hash(identityHashCode(mesh), Object.hashAll(params));
    final hit = _prevProjected[key];
    if (hit != null &&
        identical(hit.mesh, mesh) &&
        _sameParams(hit.params, params)) {
      _restore(hit);
      if (kPerfHarness) PerfStage.cached++;
      _nextProjected[key] = hit;
      return;
    }
    final start = _triCount;
    run();
    final count = _triCount - start;
    if (count <= 0) return;
    final entry = _ProjectedMesh(mesh, params, count, _useDepth);
    entry.x0.setRange(0, count, _triX0, start);
    entry.y0.setRange(0, count, _triY0, start);
    entry.x1.setRange(0, count, _triX1, start);
    entry.y1.setRange(0, count, _triY1, start);
    entry.x2.setRange(0, count, _triX2, start);
    entry.y2.setRange(0, count, _triY2, start);
    entry.depth.setRange(0, count, _triDepth, start);
    entry.colors.setRange(0, count * 3, _triColor, start * 3);
    if (_useDepth) {
      entry.clip.setRange(0, count * 12, _clipVertices, start * 12);
    }
    var lo = 1e9, hi = -1e9;
    for (var i = 0; i < count; i++) {
      final d = entry.depth[i];
      if (d < lo) lo = d;
      if (d > hi) hi = d;
    }
    entry.minDepth = lo;
    entry.maxDepth = hi;
    _nextProjected[key] = entry;
  }

  static bool _sameParams(Float64List a, Float64List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _restore(_ProjectedMesh e) {
    final start = _triCount;
    final end = start + e.count;
    _ensureCapacity(end);
    if (_useDepth) _ensureClipCapacity(end, start);
    _triX0.setRange(start, end, e.x0);
    _triY0.setRange(start, end, e.y0);
    _triX1.setRange(start, end, e.x1);
    _triY1.setRange(start, end, e.y1);
    _triX2.setRange(start, end, e.x2);
    _triY2.setRange(start, end, e.y2);
    _triDepth.setRange(start, end, e.depth);
    _triColor.setRange(start * 3, end * 3, e.colors);
    if (_useDepth && e.hasClip) {
      _clipVertices.setRange(start * 12, end * 12, e.clip);
    }
    if (e.minDepth < _minDepth) _minDepth = e.minDepth;
    if (e.maxDepth > _maxDepth) _maxDepth = e.maxDepth;
    _triCount = end;
  }

  void flush(ui.Canvas canvas) {
    pmark('f-pre');
    _shadows?.finishCasters();
    pmark('f-shadowFinish');
    _prepareCache();
    _prepareColorEpoch();
    if (kPerfHarness) {
      for (var i = 0; i < _meshQueue.length; i++) {
        final before = _triCount;
        final t0 = PerfStage.now();
        _meshQueue[i]();
        PerfStage.meshTime(i, PerfStage.now() - t0, _triCount - before);
      }
      PerfStage.meshIn(PerfStage.queueIn);
      PerfStage.queueIn.clear();
    } else {
      for (final project in _meshQueue) {
        project();
      }
    }
    _meshQueue.clear();
    pmark('f-project');
    final spare = _prevProjected;
    _prevProjected = _nextProjected;
    _nextProjected = spare..clear();
    final spareColor = _prevColor;
    _prevColor = _nextColor;
    _nextColor = spareColor..clear();
    final spareMv = _mvPrev;
    _mvPrev = _mvNext;
    _mvNext = spareMv..clear();
    _mvOrd.clear();
    final spareSeen = _seenPrev;
    _seenPrev = _seenNext;
    _seenNext = spareSeen..clear();
    final n = _triCount;
    if (n == 0) return;

    // 1024-bucket counting sort from FAR (_maxDepth) to NEAR (_minDepth).
    _counts.fillRange(0, _buckets, 0);
    final span = math.max(1e-4, _maxDepth - _minDepth);
    final scale = (_buckets - 1) / span;

    // Backdrop faces are opaque and still use real depth on the GPU. Only
    // the Canvas painter order puts this prefix behind the rest of the scene.
    for (var i = 0; i < _backdropCount; i++) {
      _order[i] = i;
    }
    for (var i = _backdropCount; i < n; i++) {
      // bucket 0 = farthest, bucket 1023 = nearest
      var b = ((_maxDepth - _triDepth[i]) * scale).toInt();
      if (b < 0) {
        b = 0;
      } else if (b >= _buckets) {
        b = _buckets - 1;
      }
      _counts[b]++;
    }

    var acc = _backdropCount;
    for (var b = 0; b < _buckets; b++) {
      _offsets[b] = acc;
      acc += _counts[b];
    }

    for (var i = _backdropCount; i < n; i++) {
      var b = ((_maxDepth - _triDepth[i]) * scale).toInt();
      if (b < 0) {
        b = 0;
      } else if (b >= _buckets) {
        b = _buckets - 1;
      }
      final pos = _offsets[b]++;
      _order[pos] = i;
    }

    pmark('f-sort');
    if (_useDepth && _drawDepth(canvas, n)) {
      pmark('f-gpu');
      return;
    }

    final xy = Float32List.sublistView(_outXY, 0, n * 6);
    final cols = Int32List.sublistView(_outColors, 0, n * 3);

    for (var k = 0; k < n; k++) {
      final idx = _order[k];
      final vBase = k * 6;
      xy[vBase] = _triX0[idx];
      xy[vBase + 1] = _triY0[idx];
      xy[vBase + 2] = _triX1[idx];
      xy[vBase + 3] = _triY1[idx];
      xy[vBase + 4] = _triX2[idx];
      xy[vBase + 5] = _triY2[idx];

      final cBase = k * 3;
      final source = idx * 3;
      cols[cBase] = _triColor[source];
      cols[cBase + 1] = _triColor[source + 1];
      cols[cBase + 2] = _triColor[source + 2];
    }

    final vertices = ui.Vertices.raw(ui.VertexMode.triangles, xy, colors: cols);
    final paint = ui.Paint()
      ..color = const ui.Color(0xFFFFFFFF)
      ..style = ui.PaintingStyle.fill;
    canvas.drawVertices(vertices, ui.BlendMode.modulate, paint);
  }

  bool _drawDepth(ui.Canvas canvas, int count) {
    if (_gpuVertices.length < count * 24) {
      _gpuVertices = Float32List(_capacity * 24);
    }
    var offset = 0;
    void append(int tri) {
      for (var vertex = 0; vertex < 3; vertex++) {
        final clip = tri * 12 + vertex * 4;
        final argb = _triColor[tri * 3 + vertex];
        _gpuVertices[offset++] = _clipVertices[clip];
        _gpuVertices[offset++] = _clipVertices[clip + 1];
        _gpuVertices[offset++] = _clipVertices[clip + 2];
        _gpuVertices[offset++] = _clipVertices[clip + 3];
        _gpuVertices[offset++] = ((argb >>> 16) & 255) / 255;
        _gpuVertices[offset++] = ((argb >>> 8) & 255) / 255;
        _gpuVertices[offset++] = (argb & 255) / 255;
        _gpuVertices[offset++] = SceneStyle.alpha8(argb) / 255;
      }
    }

    for (var i = 0; i < count; i++) {
      if (SceneStyle.alpha8(_triColor[i * 3]) == 255) append(i);
    }
    final opaqueCount = offset ~/ 8;
    for (var i = 0; i < count; i++) {
      final tri = _order[i];
      if (SceneStyle.alpha8(_triColor[tri * 3]) != 255) append(tri);
    }
    pmark('f-pack');
    return _depthRasterizer.draw(
      canvas,
      ui.Size(_screenW, _screenH),
      _gpuVertices,
      opaqueCount,
      offset ~/ 8,
    );
  }
}
