import 'dart:math' as math;
import 'dart:typed_data';

import '../dev/perf_harness.dart' show kPerfHarness;
import '../dev/perf_stage.dart';
import 'scene_style.dart';

enum ShadowCaster { none, scenery, moving }

/// Stores the highest occluder along each ray parallel to the scene sun.
/// The static depth buffer is reused as the camera orbits the quarry.
class DirectionalShadows {
  static const _size = 384;
  static const _samplesPerUnit = 7.0;
  static const _originX = -_size / (2 * _samplesPerUnit);
  static const _originZ = -32.0;
  static const _maxRay = 7.0; // caps shadow length at very low sun.

  // Horizontal shift of a shadow per unit of height (light travel direction
  // divided by its vertical component). Updated by [setSun].
  double _rayX = SceneStyle.sunX / SceneStyle.sunY;
  double _rayZ = SceneStyle.sunZ / SceneStyle.sunY;
  int _sunRevision = 0;

  /// Shadow filter taps: 1 = hard bilinear edge, 5/9 = soft penumbra.
  int softTaps = 5;

  /// Enables contact shadows (ambient occlusion) under bridges, piers, cars.
  bool contactShadows = true;

  /// Strength of the contact term folded into [occlusion].
  double contactStrength = 0.55;

  final _scenery = Float32List(_size * _size)
    ..fillRange(0, _size * _size, double.negativeInfinity);
  final _moving = Float32List(_size * _size);
  // Top-down height fields for contact shadows (no sun skew).
  final _topScenery = Float32List(_size * _size)
    ..fillRange(0, _size * _size, double.negativeInfinity);
  final _topMoving = Float32List(_size * _size);
  bool _sceneryReady = false;
  bool _movingWritten = false;

  /// Changes whenever the sun direction moves enough to invalidate shadows.
  int get sunRevision => _sunRevision;

  /// Sets the unit-ish vector pointing from the scene towards the sun
  /// (`LightRig.sun.toSun`). Shadows lengthen as the sun drops. Moving the sun
  /// by more than ~0.4 degrees drops the cached scenery depth so it is
  /// re-rasterized, and bumps [sunRevision] (included in [movingChecksum]).
  void setSun(double toX, double toY, double toZ) {
    final y = math.max(toY, 0.12); // never below ~7 degrees: bounded length.
    var rx = toX / y, rz = toZ / y;
    final len = math.sqrt(rx * rx + rz * rz);
    if (len > _maxRay) {
      rx *= _maxRay / len;
      rz *= _maxRay / len;
    }
    if ((rx - _rayX).abs() + (rz - _rayZ).abs() < 0.006) return;
    _rayX = rx;
    _rayZ = rz;
    _sunRevision++;
    _sceneryReady = false;
    _blockMaxFresh = false;
    _scenery.fillRange(0, _scenery.length, double.negativeInfinity);
  }

  /// Length of the shadow cast by a 1-unit-tall object.
  double get shadowLengthPerUnit => math.sqrt(_rayX * _rayX + _rayZ * _rayZ);

  /// Cool shadow colour: pull a shadowed ARGB towards blue-violet. [cool] is
  /// 0..1 (more at midday, less at warm sunset) and [amount] the mix.
  static int coolShadow(int argb, {double amount = 0.22, double warmth = 0.3}) {
    final r = (argb >> 16) & 255, g = (argb >> 8) & 255, b = argb & 255;
    final k = amount.clamp(0.0, 1.0);
    // Sunset shadows lean violet, noon shadows lean blue.
    final tr = 70 + 60 * warmth, tg = 92 + 20 * warmth, tb = 150 - 10 * warmth;
    final nr = (r + (tr - r) * k * 0.55).round().clamp(0, 255);
    final ng = (g + (tg - g) * k * 0.6).round().clamp(0, 255);
    final nb = (b + (tb - b) * k).round().clamp(0, 255);
    return (argb & 0xFF000000) | (nr << 16) | (ng << 8) | nb;
  }

  bool _skipMoving = false;

  /// True when the moving-caster maps still hold a previous frame.
  bool get hasMoving => _movingWritten;

  /// Starts a frame. With [keepMoving] the moving-caster maps of the previous
  /// frame are reused instead of being cleared and rasterised again (the
  /// shadows of fast things then lag by one frame, ~1 texel).
  void beginFrame({bool keepMoving = false}) {
    _skipMoving = keepMoving && _movingWritten;
    if (_skipMoving) return;
    if (_blocksUsed) {
      _mvBlocks.fillRange(0, _mvBlocks.length, 0);
      _tpBlocks.fillRange(0, _tpBlocks.length, 0);
      _mvNear.fillRange(0, _mvNear.length, 0);
      _tpNear.fillRange(0, _tpNear.length, 0);
      _blocksUsed = false;
    }
    _movingWritten = false;
  }

  // Coarse occupancy of the texels written by moving casters this frame, in
  // 8x8 texel blocks (sun map and top map), plus the same dilated by one block.
  static const _blockShift = 3;
  static const _blocks = _size >> _blockShift;
  final _mvBlocks = Uint8List(_blocks * _blocks);
  final _tpBlocks = Uint8List(_blocks * _blocks);
  final _mvNear = Uint8List(_blocks * _blocks);
  final _tpNear = Uint8List(_blocks * _blocks);
  bool _blocksUsed = false;
  bool _blocksDilated = false;

  void _markBlocks(Uint8List grid, int minU, int maxU, int minV, int maxV) {
    _blocksUsed = true;
    _blocksDilated = false;
    for (var r = minV >> _blockShift; r <= maxV >> _blockShift; r++) {
      for (var c = minU >> _blockShift; c <= maxU >> _blockShift; c++) {
        grid[r * _blocks + c] = 1;
      }
    }
  }

  void _dilate(Uint8List from, Uint8List to) {
    for (var r = 0; r < _blocks; r++) {
      for (var c = 0; c < _blocks; c++) {
        var hit = 0;
        for (var dr = -1; dr <= 1 && hit == 0; dr++) {
          final rr = r + dr;
          if (rr < 0 || rr >= _blocks) continue;
          for (var dc = -1; dc <= 1; dc++) {
            final cc = c + dc;
            if (cc < 0 || cc >= _blocks) continue;
            if (from[rr * _blocks + cc] != 0) {
              hit = 1;
              break;
            }
          }
        }
        to[r * _blocks + c] = hit;
      }
    }
  }

  /// Bumps when the static (scenery) shadow map is rebuilt.
  int get staticRevision => _sunRevision * 2 + (_sceneryReady ? 1 : 0);

  /// True when [x],[y],[z] is close enough to a moving caster that its shadow
  /// or contact term differs from the static-only result.
  bool nearMoving(double x, double y, double z) {
    if (!_movingWritten) return false;
    if (!_blocksDilated) {
      _dilate(_mvBlocks, _mvNear);
      _dilate(_tpBlocks, _tpNear);
      _blocksDilated = true;
    }
    final u = ((x - _rayX * y - _originX) * _samplesPerUnit).floor();
    final v = ((z - _rayZ * y - _originZ) * _samplesPerUnit).floor();
    if (u >= 0 && u < _size && v >= 0 && v < _size) {
      if (_mvNear[(v >> _blockShift) * _blocks + (u >> _blockShift)] != 0) {
        return true;
      }
    }
    final tu = ((x - _originX) * _samplesPerUnit).floor();
    final tv = ((z - _originZ) * _samplesPerUnit).floor();
    if (tu < 0 || tu >= _size || tv < 0 || tv >= _size) return false;
    return _tpNear[(tv >> _blockShift) * _blocks + (tu >> _blockShift)] != 0;
  }

  late final Int32List _movingBits = _moving.buffer.asInt32List();

  /// Cheap fingerprint of the moving-caster buffer, so cached shading can be
  /// reused when a casting object moves by less than one shadow texel.
  int movingChecksum() {
    if (!_movingWritten) return _sunRevision;
    var h = 17 + _sunRevision * 7919;
    final bits = _movingBits;
    for (var i = 0; i < bits.length; i++) {
      h = (h * 31 + bits[i]) & 0x3FFFFFFF;
    }
    return h;
  }

  void finishCasters() {
    if (!_sceneryReady || !_blockMaxFresh) {
      _blockMax(_scenery, _scenery3, _sceneryBlock);
      _blockMax(_topScenery, _top3, _topBlock);
      _blockMaxFresh = true;
    }
    _sceneryReady = true;
    if (!_skipMoving) _movingMaxReady = false;
  }

  // Max caster height per 8x8 texel block, dilated by one block (3x3), so a
  // receiver can skip all shadow taps when nothing above it is nearby.
  final _sceneryBlock = Float32List(_blocks * _blocks);
  final _topBlock = Float32List(_blocks * _blocks);
  final _scenery3 = Float32List(_blocks * _blocks);
  final _top3 = Float32List(_blocks * _blocks);
  final _movingBlock = Float32List(_blocks * _blocks);
  final _moving3 = Float32List(_blocks * _blocks);
  final _topMovingBlock = Float32List(_blocks * _blocks);
  final _topMoving3 = Float32List(_blocks * _blocks);
  bool _blockMaxFresh = false;
  bool _movingMaxReady = false;

  void _blockMax(Float32List map, Float32List dilated, Float32List block) {
    block.fillRange(0, block.length, double.negativeInfinity);
    for (var row = 0; row < _size; row++) {
      final rb = (row >> _blockShift) * _blocks;
      final ro = row * _size;
      for (var col = 0; col < _size; col++) {
        final h = map[ro + col];
        final bi = rb + (col >> _blockShift);
        if (h > block[bi]) block[bi] = h;
      }
    }
    _dilateMax(block, dilated);
  }

  static void _dilateMax(Float32List from, Float32List to) {
    for (var r = 0; r < _blocks; r++) {
      for (var c = 0; c < _blocks; c++) {
        var m = double.negativeInfinity;
        for (var dr = -1; dr <= 1; dr++) {
          final rr = r + dr;
          if (rr < 0 || rr >= _blocks) continue;
          for (var dc = -1; dc <= 1; dc++) {
            final cc = c + dc;
            if (cc < 0 || cc >= _blocks) continue;
            final v = from[rr * _blocks + cc];
            if (v > m) m = v;
          }
        }
        to[r * _blocks + c] = m;
      }
    }
  }

  void _prepareMovingMax() {
    _movingMaxReady = true;
    if (!_movingWritten) return;
    _movingBlock.fillRange(0, _movingBlock.length, double.negativeInfinity);
    _topMovingBlock.fillRange(0, _topMovingBlock.length, double.negativeInfinity);
    // Walk only the blocks the moving casters touched.
    for (var b = 0; b < _mvBlocks.length; b++) {
      if (_mvBlocks[b] == 0) continue;
      final r0 = (b ~/ _blocks) << _blockShift, c0 = (b % _blocks) << _blockShift;
      var m = double.negativeInfinity;
      for (var r = r0; r < r0 + 8; r++) {
        for (var c = c0; c < c0 + 8; c++) {
          final h = _moving[r * _size + c];
          if (h > m) m = h;
        }
      }
      _movingBlock[b] = m;
    }
    for (var b = 0; b < _tpBlocks.length; b++) {
      if (_tpBlocks[b] == 0) continue;
      final r0 = (b ~/ _blocks) << _blockShift, c0 = (b % _blocks) << _blockShift;
      var m = double.negativeInfinity;
      for (var r = r0; r < r0 + 8; r++) {
        for (var c = c0; c < c0 + 8; c++) {
          final h = _topMoving[r * _size + c];
          if (h > m) m = h;
        }
      }
      _topMovingBlock[b] = m;
    }
    _dilateMax(_movingBlock, _moving3);
    _dilateMax(_topMovingBlock, _topMoving3);
  }

  bool needs(ShadowCaster caster) => switch (caster) {
    ShadowCaster.none => false,
    ShadowCaster.scenery => !_sceneryReady,
    ShadowCaster.moving => true,
  };

  void rasterize(
    Float32List positions,
    ShadowCaster caster,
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
  ) {
    if (!kPerfHarness) {
      _rasterize(positions, caster, m00, m01, m02, tx, m10, m11, m12, ty, m20, m21, m22, tz);
      return;
    }
    final t0 = PerfStage.now();
    _rasterize(positions, caster, m00, m01, m02, tx, m10, m11, m12, ty, m20, m21, m22, tz);
    final dt = PerfStage.now() - t0;
    if (caster == ShadowCaster.moving) {
      PerfStage.shMoveUs += dt;
      PerfStage.shMoveTris += positions.length ~/ 9;
      PerfStage.shBySize[positions.length ~/ 9] = (PerfStage.shBySize[positions.length ~/ 9] ?? 0) + 1;
    } else {
      PerfStage.shStaticUs += dt;
    }
  }

  void _rasterize(
    Float32List positions,
    ShadowCaster caster,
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
  ) {
    final moving = caster == ShadowCaster.moving;
    if (moving && _skipMoving) return;
    if (moving && !_movingWritten) {
      _moving.fillRange(0, _moving.length, double.negativeInfinity);
      _movingWritten = true;
    }
    final sunBuffer = moving ? _moving : _scenery;
    final topBuffer = moving ? _topMoving : _topScenery;
    final contact = contactShadows;
    const s = _samplesPerUnit;
    final rayX = _rayX, rayZ = _rayZ;
    final ox = _originX, oz = _originZ;
    for (var i = 0; i < positions.length; i += 9) {
      final ax = positions[i], ay = positions[i + 1], az = positions[i + 2];
      final bx = positions[i + 3], by = positions[i + 4], bz = positions[i + 5];
      final cx = positions[i + 6], cy = positions[i + 7], cz = positions[i + 8];
      final aWx = m00 * ax + m01 * ay + m02 * az + tx;
      final aWy = m10 * ax + m11 * ay + m12 * az + ty;
      final aWz = m20 * ax + m21 * ay + m22 * az + tz;
      final bWx = m00 * bx + m01 * by + m02 * bz + tx;
      final bWy = m10 * bx + m11 * by + m12 * bz + ty;
      final bWz = m20 * bx + m21 * by + m22 * bz + tz;
      final cWx = m00 * cx + m01 * cy + m02 * cz + tx;
      final cWy = m10 * cx + m11 * cy + m12 * cz + ty;
      final cWz = m20 * cx + m21 * cy + m22 * cz + tz;
      if (contact) {
        _fillTriangle(
          topBuffer,
          (aWx - ox) * s,
          (aWz - oz) * s,
          (bWx - ox) * s,
          (bWz - oz) * s,
          (cWx - ox) * s,
          (cWz - oz) * s,
          aWy,
          bWy,
          cWy,
          moving ? _tpBlocks : null,
        );
      }
      _fillTriangle(
        sunBuffer,
        (aWx - rayX * aWy - ox) * s,
        (aWz - rayZ * aWy - oz) * s,
        (bWx - rayX * bWy - ox) * s,
        (bWz - rayZ * bWy - oz) * s,
        (cWx - rayX * cWy - ox) * s,
        (cWz - rayZ * cWy - oz) * s,
        aWy,
        bWy,
        cWy,
        moving ? _mvBlocks : null,
      );
    }
  }

  /// Writes the highest surface of one triangle into [buffer] (texel space).
  void _fillTriangle(
    Float32List buffer,
    double aU,
    double aV,
    double bU,
    double bV,
    double cU,
    double cV,
    double aH,
    double bH,
    double cH,
    Uint8List? blocks,
  ) {
    var loU = aU < bU ? aU : bU;
    if (cU < loU) loU = cU;
    var hiU = aU > bU ? aU : bU;
    if (cU > hiU) hiU = cU;
    var loV = aV < bV ? aV : bV;
    if (cV < loV) loV = cV;
    var hiV = aV > bV ? aV : bV;
    if (cV > hiV) hiV = cV;
    var minU = (loU - 0.5).ceil();
    if (minU < 0) minU = 0;
    var maxU = (hiU - 0.5).floor();
    if (maxU > _size - 1) maxU = _size - 1;
    var minV = (loV - 0.5).ceil();
    if (minV < 0) minV = 0;
    var maxV = (hiV - 0.5).floor();
    if (maxV > _size - 1) maxV = _size - 1;
    if (minU > maxU || minV > maxV) return;
    final abU = bU - aU, abV = bV - aV;
    final acU = cU - aU, acV = cV - aV;
    final area = abU * acV - abV * acU;
    if (area.abs() < 1e-5) return;
    if (blocks != null) _markBlocks(blocks, minU, maxU, minV, maxV);
    final abH = bH - aH, acH = cH - aH;
    final inv = 1.0 / area;
    for (var row = minV; row <= maxV; row++) {
      final dv = row + 0.5 - aV;
      final rowBase = row * _size;
      for (var col = minU; col <= maxU; col++) {
        final du = col + 0.5 - aU;
        final b = (du * acV - dv * acU) * inv;
        final c = (abU * dv - abV * du) * inv;
        if (b < 0 || c < 0 || b + c > 1) continue;
        final height = aH + b * abH + c * acH;
        final index = rowBase + col;
        if (height > buffer[index]) buffer[index] = height;
      }
    }
  }

  /// Contact shadow / ambient occlusion 0..1: dark just beneath decks and
  /// around the feet of tall objects. Independent of the sun direction.
  double contact(double x, double y, double z) {
    const s = _samplesPerUnit;
    final cu = ((x - _originX) * s).floor();
    final cv = ((z - _originZ) * s).floor();
    if (cu < 4 || cu >= _size - 4 || cv < 4 || cv >= _size - 4) return 0;
    var sum = 0.0;
    var weight = 0.0;
    double tap(int du, int dv, double w) {
      final i = (cv + dv) * _size + cu + du;
      var h = _topScenery[i];
      if (_movingWritten && _topMoving[i] > h) h = _topMoving[i];
      weight += w;
      final d = h - y;
      if (d < 0.07 || d > 1.5) return 0;
      // Overhead: strongest when close above. Side: feet of a wall/pier.
      return w * (d < 0.5 ? 1.0 : (1.5 - d));
    }

    sum += tap(0, 0, 2.0);
    sum += tap(-2, 0, 1.0) + tap(2, 0, 1.0) + tap(0, -2, 1.0) + tap(0, 2, 1.0);
    sum += tap(-4, 0, 0.6) + tap(4, 0, 0.6) + tap(0, -4, 0.6) + tap(0, 4, 0.6);
    return (sum / weight * 1.6).clamp(0.0, 1.0);
  }

  double occlusion(double x, double y, double z, double normalLight) {
    var topClear = false;
    if (_sceneryReady) {
      if (_movingWritten && !_movingMaxReady) _prepareMovingMax();
      // Nothing tall enough nearby: no shadow and no contact term.
      var sunClear = true;
      final u = ((x - _rayX * y - _originX) * _samplesPerUnit).floor();
      final v = ((z - _rayZ * y - _originZ) * _samplesPerUnit).floor();
      if (u >= 0 && u < _size && v >= 0 && v < _size) {
        final bi = (v >> _blockShift) * _blocks + (u >> _blockShift);
        var top = _scenery3[bi];
        if (_movingWritten && _moving3[bi] > top) top = _moving3[bi];
        sunClear = top <= y + 0.055;
      }
      topClear = true;
      if (contactShadows) {
        final tu = ((x - _originX) * _samplesPerUnit).floor();
        final tv = ((z - _originZ) * _samplesPerUnit).floor();
        if (tu >= 0 && tu < _size && tv >= 0 && tv < _size) {
          final bi = (tv >> _blockShift) * _blocks + (tu >> _blockShift);
          var top = _top3[bi];
          if (_movingWritten && _topMoving3[bi] > top) top = _topMoving3[bi];
          topClear = top < y + 0.07;
        }
      }
      if (sunClear && topClear) return 0.0;
      if (sunClear) {
        final ao = contact(x, y, z) * contactStrength;
        return ao <= 0 ? 0.0 : ao;
      }
    }
    final shadow = _sunOcclusion(x, y, z, normalLight);
    if (!contactShadows || shadow >= 1 || topClear) return shadow;
    final ao = contact(x, y, z) * contactStrength;
    if (ao <= 0) return shadow;
    return 1 - (1 - shadow) * (1 - ao);
  }

  double _sunOcclusion(double x, double y, double z, double normalLight) {
    if (softTaps <= 1) return _filtered(x, y, z, normalLight, 0, 0, 0);
    // Penumbra widens with the gap between receiver and the occluder found at
    // the centre, so shadows are crisp at contact and soft far away.
    final u = (x - _rayX * y - _originX) * _samplesPerUnit;
    final v = (z - _rayZ * y - _originZ) * _samplesPerUnit;
    final ci =
        u.floor().clamp(0, _size - 1) + v.floor().clamp(0, _size - 1) * _size;
    var top = _scenery[ci];
    if (_movingWritten && _moving[ci] > top) top = _moving[ci];
    final gap = top.isFinite ? math.max(0.0, top - y) : 0.0;
    final center = _filtered(x, y, z, normalLight, 0, 0, gap);
    // Fully lit / fully shadowed interiors skip the extra taps.
    final r = 0.7 + math.min(2.4, gap * 0.8 * (1 + shadowLengthPerUnit * 0.25));
    final d = r * 0.7071;
    var sum = center * 2;
    var n = 2.0;
    void add(double du, double dv) {
      sum += _filtered(x, y, z, normalLight, du, dv, gap);
      n += 1;
    }

    add(r, 0);
    add(-r, 0);
    add(0, r);
    add(0, -r);
    if (softTaps >= 9) {
      add(d, d);
      add(-d, d);
      add(d, -d);
      add(-d, -d);
    }
    final coverage = sum / n;
    return coverage * coverage * (3 - 2 * coverage);
  }

  double _filtered(
    double x,
    double y,
    double z,
    double normalLight,
    double offU,
    double offV,
    double gap,
  ) {
    final u = (x - _rayX * y - _originX) * _samplesPerUnit - 0.5 + offU;
    final v = (z - _rayZ * y - _originZ) * _samplesPerUnit - 0.5 + offV;
    if (u < 0 || u >= _size - 1 || v < 0 || v >= _size - 1) return 0;
    final col = u.floor(), row = v.floor();
    final tx = u - col, ty = v - row;
    final index = row * _size + col;
    // Suppress self-shadowing across adjacent texels on sloping faces.
    final depth = y + 0.055 + (1 - normalLight) * 0.065;
    final top = _hit(index, depth) * (1 - tx) + _hit(index + 1, depth) * tx;
    final bottom =
        _hit(index + _size, depth) * (1 - tx) +
        _hit(index + _size + 1, depth) * tx;
    final coverage = top * (1 - ty) + bottom * ty;
    if (softTaps > 1) return coverage;
    // Keep a soft penumbra while trimming the faint fringe from bilinear
    // sampling. Full coverage and fully lit surfaces retain their endpoints.
    return coverage * coverage * (3 - 2 * coverage);
  }

  int _hit(int index, double height) =>
      (_scenery[index] > height || (_movingWritten && _moving[index] > height))
      ? 1
      : 0;
}
