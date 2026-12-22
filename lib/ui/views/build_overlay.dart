// Lớp cảm ứng xây cầu: đặt khớp tự do có bắt dính, kéo thả, chọn nhiều,
// vuốt xoá, thu phóng bằng hai ngón. Mọi phép chọn điểm đi qua BuildProjector
// (EditView + BuildCameraController) nên đúng cả khi đã thu phóng / kéo cảnh.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import '../../scene/build_camera.dart';
import '../../scene/quarry_scene.dart';
import '../../scene/terrain_gen.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';

/// Chiếu hai chiều giữa toạ độ ô của màn chơi và pixel màn hình, đã gồm zoom/pan.
class BuildProjector {
  BuildProjector({
    required this.level,
    required this.size,
    required this.camera,
  }) : _grid = SceneCache.get(level).grid {
    // EditView đã áp zoom/pan của camera, không áp lần nữa.
    _view = EditView(_grid, size, camera: camera);
    _midY = (_grid.start.y + _grid.end.y) / 2;
  }

  final Level level;
  final Size size;
  final BuildCameraController camera;
  final SceneGrid _grid;
  late final EditView _view;
  late final double _midY;

  /// Toạ độ ô -> pixel màn hình.
  Offset toScreen(double x, double y) => _view.toScreen(_grid.x(x), _grid.y(y));

  /// Pixel màn hình -> toạ độ ô.
  (double, double) toWorld(Offset p) {
    final (wx, wy) = _view.unproject(p);
    return (_grid.gridX(wx), _midY - wy / SceneGrid.tile);
  }

  /// Số pixel của một ô (nhỏ hơn trong hai trục).
  double get pxPerUnit {
    final o = toScreen(0, 0);
    final dx = (toScreen(1, 0) - o).distance;
    final dy = (toScreen(0, 1) - o).distance;
    return math.max(8.0, math.min(dx, dy));
  }
}

double _distToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final l2 = ab.dx * ab.dx + ab.dy * ab.dy;
  final t = l2 == 0.0
      ? 0.0
      : (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / l2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

bool _segmentsCross(Offset p1, Offset q1, Offset p2, Offset q2) {
  double ccw(Offset a, Offset b, Offset c) =>
      (c.dy - a.dy) * (b.dx - a.dx) - (b.dy - a.dy) * (c.dx - a.dx);
  bool opp(double u, double v) => (u > 0 && v < 0) || (u < 0 && v > 0);
  return opp(ccw(p1, q1, p2), ccw(p1, q1, q2)) &&
      opp(ccw(p2, q2, p1), ccw(p2, q2, q1));
}

enum _Mode { none, wire, lift, splitDrag, marquee, sweep, camera }

/// Trạng thái hình ảnh tạm thời của một cử chỉ (không đụng PointerState để
/// khỏi dựng lại cả màn hình ở mỗi lần ngón tay nhích).
class _Live extends ChangeNotifier {
  void ping() => notifyListeners();

  Offset? finger;

  /// Vị trí ngón tay cuối cùng khi kéo (giữ lại để dải đất đá mờ dần).
  Offset? edgeAt;
  SnapResult? snap;
  bool snapValid = true;
  String? snapReason;
  int snapCost = 0;
  Anchor? from;
  MoveOutcome? move;
  Map<String, (double, double)> moveTargets = const {};
  Set<String> moving = const {};
  EditResult? split;
  String? splitBeam;
  Rect? marquee;
  Set<String> marqueeJoints = const {};
  Set<String> marqueeBeams = const {};
  List<Offset> sweep = const [];
  Set<String> sweepHit = const {};

  void clear() {
    finger = null;
    snap = null;
    from = null;
    move = null;
    moveTargets = const {};
    moving = const {};
    split = null;
    splitBeam = null;
    marquee = null;
    marqueeJoints = const {};
    marqueeBeams = const {};
    sweep = const [];
    sweepHit = const {};
    notifyListeners();
  }

  void changed() => notifyListeners();
}

class BuildOverlay extends StatefulWidget {
  const BuildOverlay({super.key, required this.game});
  final GameViewModel game;

  /// Đồng hồ cho phép chạm đúp. Mặc định là đồng hồ thật; test thay bằng đồng hồ
  /// giả của widget test để kết quả không phụ thuộc tốc độ vẽ của máy chạy test.
  @visibleForTesting
  static Duration Function()? debugClock;

  @override
  State<BuildOverlay> createState() => _BuildOverlayState();
}

class _BuildOverlayState extends State<BuildOverlay>
    with TickerProviderStateMixin {
  static const double _grab = 32.0; // bán kính chạm (dp)
  static const double _beamGrab = 14.0;
  static const double _release = 35.0;
  static const double _touchSlop = 14.0;
  static const double _snapPx = 28.0;
  static const int _longPressMs = 420;
  static const int _deleteHoldMs = 520;

  final _Live _live = _Live();
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  /// Dải đất đá hợp lệ để neo: sáng nhẹ gần ngón tay khi đang kéo một đầu
  /// thanh, mờ dần khi nhả.
  late final AnimationController _edge = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  int _seenStamp = 0;

  final Map<int, Offset> _pts = {};
  _Mode _mode = _Mode.none;
  EditToolMode _tool = EditToolMode.build;
  int? _primary;
  Offset _down = Offset.zero;
  Duration _downTime = Duration.zero;
  bool _moved = false;
  Timer? _hold;

  // Mục tiêu của cử chỉ
  Anchor? _startAnchor; // khớp/điểm lưới chạm trúng khi bấm xuống
  String? _startBeam;
  Offset _grabOffset = Offset.zero;
  (double, double) _grabWorld = (0, 0);
  String? _grabId;
  Set<String> _moving = const {};

  // Camera 2 ngón
  double _lastSpan = 0;
  Offset _lastFocal = Offset.zero;

  // Chạm đúp để đặt lại camera
  final Stopwatch _clock = Stopwatch()..start();
  Duration _now() => BuildOverlay.debugClock?.call() ?? _clock.elapsed;
  Duration? _lastTapTime;
  Offset _lastTapPos = const Offset(-999, -999);

  BuildProjector? _proj;
  Size _size = Size.zero;

  GameViewModel get _game => widget.game;
  PointerState get _pointer => widget.game.pointer;

  @override
  void initState() {
    super.initState();
    _seenStamp = _game.editStamp;
    _game.addListener(_onGame);
    _game.pointer.camera.addListener(_onCamera);
  }

  /// Scene gọi `camera.tick` ngay trong lúc vẽ; vẽ lại lớp phủ phải hoãn sang
  /// sau khung hình đó (không được đánh dấu cần vẽ giữa lúc đang vẽ).
  void _onCamera() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _live.ping();
      });
    } else {
      _live.ping();
    }
  }

  @override
  void didUpdateWidget(covariant BuildOverlay old) {
    super.didUpdateWidget(old);
    if (old.game != widget.game) {
      old.game.removeListener(_onGame);
      widget.game.addListener(_onGame);
    }
  }

  void _onGame() {
    if (_game.editStamp != _seenStamp) {
      _seenStamp = _game.editStamp;
      _pop.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _hold?.cancel();
    _game.removeListener(_onGame);
    _game.pointer.camera.removeListener(_onCamera);
    _pop.dispose();
    _edge.dispose();
    _live.dispose();
    super.dispose();
  }

  BuildProjector _projector(Size size) {
    final cached = _proj;
    if (cached != null &&
        cached.size == size &&
        identical(cached.level, _game.base)) {
      return cached;
    }
    _size = size;
    return _proj = BuildProjector(
      level: _game.base,
      size: size,
      camera: _pointer.camera,
    );
  }

  BuildProjector get _p => _projector(_size);

  double get _radius {
    final r = _snapPx / _p.pxPerUnit;
    return r.clamp(0.12, 0.6).toDouble();
  }

  // ---- Truy vấn vị trí ----
  Offset _scr(Anchor a) => _p.toScreen(a.x, a.y);

  Anchor? _nearestJoint(Offset at, {bool grid = false, double? reach}) {
    final limit = reach ?? _grab;
    Anchor? best;
    var bestD = limit;
    final hidden = _game.hiddenHintIds;
    for (final a in _game.level.anchors) {
      if (hidden.contains(a.id)) continue;
      final d = (_scr(a) - at).distance;
      if (d <= bestD) {
        bestD = d;
        best = a;
      }
    }
    if (grid) {
      for (final a in _game.gridPoints) {
        final d = (_scr(a) - at).distance;
        if (d < bestD) {
          bestD = d;
          best = a;
        }
      }
      // Bề mặt đất đá: nhấc bút từ chỗ nào trên bờ/vách cũng được (neo tự do).
      final (wx, wy) = _p.toWorld(at);
      final sp = Terrain.nearest(
        _game.level,
        wx,
        wy,
        radius: bestD / _p.pxPerUnit,
      );
      if (sp != null) {
        final d = (_p.toScreen(sp.x, sp.y) - at).distance;
        final taken = _game.level.anchors.any(
          (a) =>
              !hidden.contains(a.id) &&
              Lattice.isFixed(a) &&
              (a.x - sp.x).abs() <= 0.06 &&
              (a.y - sp.y).abs() <= 0.06,
        );
        if (d < bestD && !taken) {
          bestD = d;
          best = Terrain.anchorAt(sp.x, sp.y);
        }
      }
    }
    return best;
  }

  String? _beamNear(Offset at, double reach) {
    final byId = {for (final a in _game.level.anchors) a.id: a};
    String? hit;
    var best = reach;
    for (final b in _game.beams) {
      final a = byId[b.fromId];
      final c = byId[b.toId];
      if (a == null || c == null) continue;
      final d = _distToSegment(at, _scr(a), _scr(c));
      if (d <= best) {
        best = d;
        hit = b.id;
      }
    }
    return hit;
  }

  /// Chạm trúng gì? Khớp gần (<22dp) thắng; kế đến thân thanh; rồi tới khớp xa
  /// hơn và điểm lưới. Nhờ vậy giữa thanh luôn còn chỗ để kéo chia đôi.
  ({Anchor? joint, String? beam}) _pick(Offset pos, {bool grid = false}) {
    final near = _nearestJoint(pos, reach: 22);
    if (near != null) return (joint: near, beam: null);
    final beam = _beamNear(pos, _beamGrab);
    if (beam != null) return (joint: null, beam: beam);
    return (joint: _nearestJoint(pos, grid: grid), beam: null);
  }

  bool _isFreeBuilt(Anchor a) =>
      Lattice.isFree(a) && _game.level.anchors.any((x) => x.id == a.id);

  // ---- Sự kiện thô ----
  void _onDown(PointerDownEvent e) {
    _pts[e.pointer] = e.localPosition;
    if (_pts.length >= 2) {
      _cancelSingle();
      _mode = _Mode.camera;
      _beginCamera();
      return;
    }
    _primary = e.pointer;
    _down = e.localPosition;
    _downTime = e.timeStamp;
    _moved = false;
    _tool = _pointer.tool;
    _live.finger = e.localPosition;
    _begin(e.localPosition);
    _live.changed();
  }

  void _begin(Offset pos) {
    _startAnchor = null;
    _startBeam = null;
    _grabId = null;
    _moving = const {};
    _mode = _Mode.none;
    _hold?.cancel();

    final pick = _pick(pos, grid: _tool == EditToolMode.build);
    final built = pick.joint;
    switch (_tool) {
      case EditToolMode.delete:
        _mode = _Mode.sweep;
        _live.sweep = [pos];
      case EditToolMode.split:
        _startAnchor = built;
      case EditToolMode.move:
        if (built != null && _isFreeBuilt(built)) {
          _startAnchor = built;
          _beginLift(built, pos, single: true);
          _pointer.dragFrom = built.id;
        }
      case EditToolMode.select:
        if (built != null) {
          _startAnchor = built;
        } else {
          _startBeam = pick.beam ?? _beamNear(pos, _beamGrab + 4);
          if (_startBeam == null) _mode = _Mode.marquee;
        }
      case EditToolMode.build:
        if (built != null) {
          _startAnchor = built;
          _mode = _Mode.wire;
          _pointer.dragFrom = built.id;
          _live.from = built;
          if (_isFreeBuilt(built)) {
            _hold = Timer(const Duration(milliseconds: _longPressMs), () {
              if (!mounted || _moved || _mode != _Mode.wire) return;
              _beginLift(built, _down, single: true);
              _pointer.dragFrom = null;
              _live.from = null;
              _game.sfx.tick();
              _game.buzz(HapticKind.lift);
              _live.changed();
            });
          }
        } else if (pick.beam != null) {
          _startBeam = pick.beam;
          _mode = _Mode.splitDrag;
          _live.splitBeam = pick.beam;
        }
    }
  }

  void _beginLift(Anchor joint, Offset pos, {required bool single}) {
    _mode = _Mode.lift;
    _grabId = joint.id;
    _grabWorld = (joint.x, joint.y);
    _grabOffset = _scr(joint) - pos;
    _moving = single
        ? {joint.id}
        : (_game.selectionJointIds.contains(joint.id)
              ? _game.selectionJointIds
              : {joint.id});
    _live.moving = _moving;
  }

  void _onMove(PointerMoveEvent e) {
    if (!_pts.containsKey(e.pointer)) return;
    _pts[e.pointer] = e.localPosition;
    if (_mode == _Mode.camera) {
      _updateCamera();
      return;
    }
    if (e.pointer != _primary) return;
    final pos = e.localPosition;
    _live.finger = pos;
    if (!_moved && (pos - _down).distance > _touchSlop) {
      _moved = true;
      _hold?.cancel();
      _onSlop(pos);
    }
    if (_moved) {
      switch (_mode) {
        case _Mode.wire:
          _updateWire(pos);
        case _Mode.lift:
          _updateLift(pos);
        case _Mode.splitDrag:
          _updateSplit(pos);
        case _Mode.marquee:
          _updateMarquee(pos);
        case _Mode.sweep:
          _updateSweep(pos);
        case _Mode.none:
        case _Mode.camera:
          break;
      }
    }
    _live.changed();
  }

  /// Vừa vượt ngưỡng kéo: quyết định kiểu cử chỉ theo công cụ.
  void _onSlop(Offset pos) {
    if (_tool == EditToolMode.select && _mode == _Mode.none) {
      final a = _startAnchor;
      if (a != null && _isFreeBuilt(a)) {
        final already = _game.selectionJointIds.contains(a.id);
        if (!already) {
          _pointer.setSelection(beams: const {}, joints: {a.id});
        }
        _beginLift(a, _down, single: false);
      } else if (_startBeam != null &&
          _game.selectionBeamIds.contains(_startBeam)) {
        // Kéo thanh đã chọn: dời cả nhóm theo khớp gần nhất.
        final near = _nearestJoint(_down, reach: 120);
        if (near != null && _isFreeBuilt(near)) {
          _beginLift(near, _down, single: false);
        }
      }
    }
  }

  void _onUp(PointerUpEvent e) => _release_(e, cancelled: false);
  void _onCancel(PointerCancelEvent e) => _release_(e, cancelled: true);

  void _release_(PointerEvent e, {required bool cancelled}) {
    final had = _pts.remove(e.pointer) != null;
    if (!had) return;
    if (_mode == _Mode.camera) {
      if (_pts.isEmpty) {
        _pointer.camera.endPan();
        _mode = _Mode.none;
        _primary = null;
      } else {
        _beginCamera();
      }
      return;
    }
    if (e.pointer != _primary) return;
    _hold?.cancel();
    _primary = null;
    final pos = e.localPosition;
    final mode = _mode;
    final moved = _moved;
    final heldMs = (e.timeStamp - _downTime).inMilliseconds;
    _mode = _Mode.none;
    if (!cancelled) {
      _commit(mode, moved, pos, heldMs, e.timeStamp);
    }
    _pointer.dragFrom = null;
    _pointer.hovered = null;
    _pointer.cursor = null;
    _edge.reverse();
    _live.clear();
  }

  void _cancelSingle() {
    _hold?.cancel();
    _primary = null;
    _moved = false;
    _mode = _Mode.none;
    _pointer.dragFrom = null;
    _pointer.hovered = null;
    _pointer.cursor = null;
    _edge.reverse();
    _live.clear();
  }

  // ---- Camera hai ngón ----
  void _beginCamera() {
    final list = _pts.values.toList();
    if (list.length >= 2) {
      _lastSpan = (list[0] - list[1]).distance;
      _lastFocal = (list[0] + list[1]) / 2;
    } else if (list.length == 1) {
      _lastSpan = 0;
      _lastFocal = list.first;
    }
  }

  void _updateCamera() {
    final cam = _pointer.camera;
    final list = _pts.values.toList();
    if (list.length >= 2) {
      final span = (list[0] - list[1]).distance;
      final focal = (list[0] + list[1]) / 2;
      cam.panBy(focal - _lastFocal);
      if (_lastSpan > 8 && span > 8) cam.pinch(span / _lastSpan, focal);
      _lastSpan = span;
      _lastFocal = focal;
    } else if (list.length == 1) {
      cam.panBy(list.first - _lastFocal);
      _lastFocal = list.first;
    }
  }

  // ---- Cập nhật khi kéo ----
  void _updateWire(Offset pos) {
    final from = _live.from;
    if (from == null) return;
    _live.edgeAt = pos;
    if (_edge.status != AnimationStatus.forward && _edge.value < 1.0) {
      _edge.forward();
    }
    final (wx, wy) = _p.toWorld(pos);
    var snap = _game.snapAt(wx, wy, from: from, radius: _radius);
    final prev = _live.snap;
    if (prev != null &&
        prev.kind == SnapKind.joint &&
        snap.anchor.id != prev.anchor.id) {
      final dPrev = (_p.toScreen(prev.x, prev.y) - pos).distance;
      final dNew = (_p.toScreen(snap.x, snap.y) - pos).distance;
      if (dPrev <= _release &&
          !(snap.kind == SnapKind.joint && dNew + 5 < dPrev)) {
        snap = prev;
      }
    }
    if (snap.anchor.id == from.id) {
      _live.snap = null;
      _pointer.hovered = null;
      return;
    }
    final fresh =
        prev == null ||
        prev.anchor.id != snap.anchor.id ||
        prev.kind != snap.kind;
    _live.snap = snap;
    final chk = _game.check(from, snap.anchor);
    final wasBuried = _live.snapReason == Terrain.buriedReason;
    _live.snapValid = chk.allowed;
    _live.snapReason = chk.reason;
    _live.snapCost = chk.cost;
    _pointer.hovered = snap.anchor.id;
    if (!chk.allowed && chk.reason == Terrain.buriedReason && !wasBuried) {
      _game.buzz(HapticKind.reject);
    }
    if (fresh && snap.kind != SnapKind.free) {
      _game.sfx.tick();
      _game.buzz(HapticKind.snap);
    }
  }

  void _updateLift(Offset pos) {
    final id = _grabId;
    if (id == null) return;
    _live.edgeAt = pos;
    if (_edge.status != AnimationStatus.forward && _edge.value < 1.0) {
      _edge.forward();
    }
    final (wx, wy) = _p.toWorld(pos + _grabOffset);
    final snap = _game.snapAt(wx, wy, radius: _radius, ignore: _moving);
    final dx = snap.x - _grabWorld.$1;
    final dy = snap.y - _grabWorld.$2;
    final byId = {for (final a in _game.level.anchors) a.id: a};
    final targets = <String, (double, double)>{};
    for (final mid in _moving) {
      final a = byId[mid];
      if (a == null || !Lattice.isFree(a)) continue;
      targets[mid] = mid == id ? (snap.x, snap.y) : (a.x + dx, a.y + dy);
    }
    final prev = _live.snap;
    _live.snap = snap;
    _live.moveTargets = targets;
    final out = _game.previewMove(targets);
    _live.move = out;
    if (prev == null ||
        prev.anchor.id != snap.anchor.id ||
        prev.kind != snap.kind) {
      if (snap.kind != SnapKind.free) {
        _game.sfx.tick();
        _game.buzz(HapticKind.snap);
      }
    }
    if (_tool == EditToolMode.move) _pointer.hovered = snap.anchor.id;
  }

  void _updateSplit(Offset pos) {
    final id = _startBeam;
    if (id == null) return;
    final beam = _game.beams.where((b) => b.id == id).firstOrNull;
    if (beam == null) return;
    final (wx, wy) = _p.toWorld(pos);
    final snap = _game.snapAt(
      wx,
      wy,
      radius: _radius,
      ignore: {beam.fromId, beam.toId},
    );
    final prev = _live.snap;
    _live.snap = snap;
    _live.split = EditOps.splitBeam(
      _game.level,
      _game.beams,
      id,
      snap.x,
      snap.y,
      () => 'preview',
    );
    if (prev == null || prev.anchor.id != snap.anchor.id) {
      if (snap.kind != SnapKind.free) {
        _game.sfx.tick();
        _game.buzz(HapticKind.snap);
      }
    }
  }

  void _updateMarquee(Offset pos) {
    final rect = Rect.fromPoints(_down, pos);
    _live.marquee = rect;
    final joints = <String>{};
    final inside = <String>{};
    for (final a in _game.level.anchors) {
      if (rect.contains(_scr(a))) {
        inside.add(a.id);
        if (Lattice.isFree(a)) joints.add(a.id);
      }
    }
    _live.marqueeJoints = joints;
    _live.marqueeBeams = {
      for (final b in _game.beams)
        if (inside.contains(b.fromId) && inside.contains(b.toId)) b.id,
    };
  }

  void _updateSweep(Offset pos) {
    final path = [..._live.sweep, pos];
    _live.sweep = path;
    final byId = {for (final a in _game.level.anchors) a.id: a};
    final hit = {..._live.sweepHit};
    if (path.length >= 2) {
      final p0 = path[path.length - 2];
      final p1 = path.last;
      for (final b in _game.beams) {
        if (hit.contains(b.id)) continue;
        final a = byId[b.fromId];
        final c = byId[b.toId];
        if (a == null || c == null) continue;
        final sa = _scr(a);
        final sc = _scr(c);
        if (_segmentsCross(p0, p1, sa, sc) ||
            _distToSegment(p1, sa, sc) < 8.0) {
          hit.add(b.id);
          _game.sfx.tick();
          _game.buzz(HapticKind.snap);
        }
      }
    }
    _live.sweepHit = hit;
  }

  // ---- Chốt thao tác khi nhả tay ----
  void _commit(_Mode mode, bool moved, Offset pos, int heldMs, Duration at) {
    final game = _game;
    switch (mode) {
      case _Mode.wire:
        if (moved) {
          final from = _live.from;
          final snap = _live.snap;
          if (from != null && snap != null) game.commitConnect(from, snap);
          _pointer.selected = null;
          _pointer.clearSelection();
          return;
        }
        _tap(pos, heldMs, at);
      case _Mode.lift:
        if (moved && _live.moveTargets.isNotEmpty) {
          game.commitMove(_live.moveTargets);
        } else if (!moved) {
          _tap(pos, heldMs, at);
        }
        _pointer.selected = null;
      case _Mode.splitDrag:
        if (moved) {
          final snap = _live.snap;
          final id = _startBeam;
          if (snap != null && id != null) {
            game.splitBeamAt(id, snap.x, snap.y);
          }
        } else {
          _tap(pos, heldMs, at);
        }
      case _Mode.marquee:
        if (moved) {
          _pointer.setSelection(
            beams: _live.marqueeBeams,
            joints: _live.marqueeJoints,
          );
          final n = _live.marqueeBeams.length + _live.marqueeJoints.length;
          if (n > 0) {
            game.sfx.select();
            game.buzz(HapticKind.place);
          }
        } else {
          _tap(pos, heldMs, at);
        }
      case _Mode.sweep:
        if (moved && _live.sweepHit.isNotEmpty) {
          final n = game.removeBeams(_live.sweepHit);
          if (n > 1) game.setMessage('Vuốt tháo $n thanh một lượt.');
        } else if (!moved) {
          final bid = _beamNear(pos, 18.0);
          if (bid != null) game.remove(bid);
        }
      case _Mode.none:
        if (!moved) _tap(pos, heldMs, at);
      case _Mode.camera:
        break;
    }
  }

  void _tap(Offset pos, int heldMs, Duration at) {
    final game = _game;
    final pointer = _pointer;
    if (_isDoubleTap(pos, at)) {
      pointer.selected = null;
      pointer.clearSelection();
      pointer.camera.reset();
      game.sfx.tick();
      game.buzz(HapticKind.snap);
      return;
    }
    _lastTapPos = pos;
    switch (_tool) {
      case EditToolMode.delete:
      case EditToolMode.split:
      case EditToolMode.move:
        return;
      case EditToolMode.select:
        final pick = _pick(pos);
        final a = pick.joint;
        if (a != null && _isFreeBuilt(a)) {
          pointer.toggleJoint(a.id);
          game.sfx.select();
          return;
        }
        final bid = pick.beam ?? _beamNear(pos, _beamGrab + 4);
        if (bid != null) {
          pointer.toggleBeam(bid);
          game.sfx.select();
          return;
        }
        if (pointer.hasSelection) pointer.clearSelection();
      case EditToolMode.build:
        final pick = _pick(pos, grid: true);
        final sel = game.point(pointer.selected);
        final onJoint =
            pick.joint != null &&
            game.level.anchors.any((x) => x.id == pick.joint!.id);
        game.setMessage('');
        if (sel == null) {
          final end = pick.joint;
          if (end != null) {
            pointer.selected = end.id;
            pointer.setSelection(
              beams: const {},
              joints: _isFreeBuilt(end) ? {end.id} : const {},
            );
            game.sfx.select();
            game.buzz(HapticKind.snap);
            return;
          }
          final bid = pick.beam ?? _beamNear(pos, _beamGrab + 2);
          if (bid != null) {
            if (heldMs >= _deleteHoldMs) {
              game.remove(bid);
            } else {
              pointer.setSelection(beams: {bid}, joints: const {});
              game.sfx.select();
              game.buzz(HapticKind.snap);
            }
            return;
          }
          if (pointer.hasSelection) pointer.clearSelection();
          return;
        }
        // Đang cầm một khớp: chạm khớp có sẵn thì nối, chạm chỗ khác thì
        // đặt khớp mới ở điểm bắt dính (lưới / góc tròn / tự do).
        if (onJoint) {
          final end = pick.joint!;
          if (end.id != sel.id) game.connect(sel, end);
        } else {
          final (wx, wy) = _p.toWorld(pos);
          final snap = game.snapAt(wx, wy, from: sel, radius: _radius);
          if (snap.anchor.id != sel.id) game.commitConnect(sel, snap);
        }
        pointer.selected = null;
        pointer.clearSelection();
    }
  }

  /// Chạm hai lần liền tại gần một chỗ khi đã thu phóng/kéo: đặt lại camera.
  bool _isDoubleTap(Offset pos, Duration at) {
    // Dùng đồng hồ riêng thay cho dấu thời gian sự kiện (bằng 0 khi chạy test).
    final now = _now();
    final last = _lastTapTime;
    final hit =
        last != null &&
        (now - last).inMilliseconds < 340 &&
        (pos - _lastTapPos).distance < 30 &&
        !_pointer.camera.isDefault;
    _lastTapTime = hit ? null : now;
    return hit;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        _projector(size);
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: _onCancel,
          child: RepaintBoundary(
            child: IgnorePointer(
              child: CustomPaint(
                size: Size.infinite,
                painter: _OverlayPainter(
                  game: _game,
                  live: _live,
                  pop: _pop,
                  edge: _edge,
                  projector: _projector,
                  grab: _grab,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ======================================================================
// Vẽ
// ======================================================================

Color stressColor(double ratio, [double alpha = 1.0]) {
  final t = ratio.clamp(0.0, 1.0);
  const low = Color(0xFF59C46B);
  const mid = Color(0xFFF2C14E);
  const high = Color(0xFFE5483A);
  final c = t < 0.55
      ? Color.lerp(low, mid, t / 0.55)!
      : Color.lerp(mid, high, ((t - 0.55) / 0.45).clamp(0.0, 1.0))!;
  return c.withValues(alpha: alpha);
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter({
    required this.game,
    required this.live,
    required this.pop,
    required this.edge,
    required this.projector,
    required this.grab,
  }) : super(repaint: Listenable.merge([game, game.pointer, live, pop, edge]));

  final GameViewModel game;
  final _Live live;
  final Animation<double> pop;
  final Animation<double> edge;
  final BuildProjector Function(Size) projector;
  final double grab;

  static const Color _cyan = Color(0xFF7FD6E8);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final proj = projector(size);
    final level = game.level;
    final pos = <String, Offset>{
      for (final a in level.anchors) a.id: proj.toScreen(a.x, a.y),
    };
    final byId = {for (final a in level.anchors) a.id: a};
    Offset? at(String id) {
      final known = pos[id];
      if (known != null) return known;
      final a = byId[id] ?? game.point(id);
      return a == null ? null : proj.toScreen(a.x, a.y);
    }

    final pointer = game.pointer;
    final tool = pointer.tool;

    _paintAxis(canvas, size, proj);
    _paintTerrainEdge(canvas, proj);
    _paintBuried(canvas, size, at);
    _paintCheck(canvas, size, at);
    if (game.analysis) _paintStress(canvas, at);
    _paintSelection(canvas, pos, at);
    _paintMarquee(canvas, size, pos, at);
    _paintSweep(canvas, at);
    _paintMove(canvas, proj, at, pos);
    _paintSplit(canvas, proj, at);
    _paintPop(canvas, at);
    _paintHalo(canvas, size, proj, pos, tool);
    _paintSnap(canvas, size, proj, at);
  }

  // Trục đối xứng
  void _paintAxis(Canvas canvas, Size size, BuildProjector proj) {
    if (!game.symmetry) return;
    final level = game.level;
    final x = EditOps.axis(level);
    final area = Lattice.buildArea(level);
    final a = proj.toScreen(x, area.top);
    final b = proj.toScreen(x, area.bottom);
    _dashed(canvas, a, b, kBrassHi.withValues(alpha: 0.75), 1.6, 9, 6);
    _label(
      canvas,
      'TRỤC ĐỐI XỨNG',
      a + const Offset(0, -6),
      size,
      color: kBrassHi,
      fontSize: 10,
      bg: false,
      up: true,
    );
  }

  void _paintStress(Canvas canvas, Offset? Function(String) at) {
    final stress = game.stressMap;
    for (final b in game.beams) {
      final a = at(b.fromId);
      final c = at(b.toId);
      if (a == null || c == null) continue;
      final r = stress[b.id] ?? 0.0;
      canvas.drawLine(
        a,
        c,
        Paint()
          ..color = stressColor(r, 0.28 + 0.34 * r.clamp(0.0, 1.0))
          ..strokeWidth = 12
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        a,
        c,
        Paint()
          ..color = stressColor(r, 0.95)
          ..strokeWidth = 4.0
          ..strokeCap = StrokeCap.round,
      );
      if (r >= 0.8) {
        final m = (a + c) / 2;
        _badge(canvas, '${(r * 100).round()}%', m, color: stressColor(r));
      }
    }
    for (final h in game.braceHints) {
      final a = at(h.beam.fromId);
      final c = at(h.beam.toId);
      if (a == null || c == null) continue;
      _dashed(canvas, a, c, _cyan.withValues(alpha: 0.9), 2.4, 8, 6);
    }
  }

  /// Mép đất đá hợp lệ để neo: dải vàng ấm mảnh, chỉ sáng ở gần ngón tay đang
  /// kéo một đầu thanh, mờ dần khi nhả. Không vẽ chấm hay vòng nào.
  void _paintTerrainEdge(Canvas canvas, BuildProjector proj) {
    if (!Terrain.freeAnchoring) return;
    final fade = edge.value;
    final f = live.edgeAt;
    if (fade <= 0.01 || f == null) return;
    final level = game.level;
    final deck = Lattice.deck(level);
    if (deck == null) return;
    final (s, e) = deck;
    final area = Lattice.buildArea(level);
    final wb = Terrain.wallBottom(level);
    final lines = <List<Offset>>[];
    final leftTop = <Offset>[];
    for (var x = area.left; x < s.x - 1e-6; x += 0.1) {
      final y = Terrain.surfaceY(level, x);
      if (y != null && y >= area.top) leftTop.add(proj.toScreen(x, y));
    }
    leftTop.add(proj.toScreen(s.x, s.y));
    lines.add(leftTop);
    lines.add([proj.toScreen(s.x, s.y), proj.toScreen(s.x, wb)]);
    lines.add([proj.toScreen(e.x, e.y), proj.toScreen(area.right, e.y)]);
    lines.add([proj.toScreen(e.x, e.y), proj.toScreen(e.x, wb)]);
    const reach = 240.0;
    final soft = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 9
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final core = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.6;
    for (final pts in lines) {
      for (var i = 0; i + 1 < pts.length; i++) {
        final a = pts[i];
        final b = pts[i + 1];
        // Chia nhỏ đoạn dài để độ sáng giảm đều theo khoảng cách tới ngón tay.
        final n = math.max(1, ((b - a).distance / 14).ceil());
        for (var k = 0; k < n; k++) {
          final p0 = Offset.lerp(a, b, k / n)!;
          final p1 = Offset.lerp(a, b, (k + 1) / n)!;
          final d = ((p0 + p1) / 2 - f).distance;
          final t = (1 - d / reach).clamp(0.0, 1.0) * fade;
          if (t < 0.03) continue;
          canvas.drawLine(
            p0,
            p1,
            soft..color = kActionGold.withValues(alpha: 0.4 * t),
          );
          canvas.drawLine(
            p0,
            p1,
            core..color = kBrassHi.withValues(alpha: 0.95 * t),
          );
        }
      }
    }
  }

  /// Kết quả nút "Kiểm tra": đường hợp lệ nối hai bờ sáng xanh (giữ tới khi sửa
  /// cầu); chưa đạt thì phần mặt đường còn nối được màu hổ phách, các đầu mút
  /// cụt (chỗ đứt) vòng đỏ kèm nhãn.
  void _paintCheck(Canvas canvas, Size size, Offset? Function(String) at) {
    final r = game.checkResult;
    if (r == null) return;
    final byId = {for (final b in game.beams) b.id: b};
    void stroke(Iterable<String> ids, Color glow, Color core) {
      for (final id in ids) {
        final b = byId[id];
        if (b == null) continue;
        final a = at(b.fromId);
        final c = at(b.toId);
        if (a == null || c == null) continue;
        canvas.drawLine(
          a,
          c,
          Paint()
            ..color = glow.withValues(alpha: 0.5)
            ..strokeWidth = 12
            ..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
        canvas.drawLine(
          a,
          c,
          Paint()
            ..color = core
            ..strokeWidth = 4.5
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    const green = Color(0xFF4EDB8C);
    const amber = Color(0xFFF2B24A);
    const red = Color(0xFFE5483A);
    if (r.isContinuous) {
      // Nối liền: xanh nếu đạt, hổ phách nếu còn vướng (vượt ngân sách...).
      stroke(
        r.pathBeamIds,
        r.passed ? green : amber,
        r.passed ? const Color(0xFFD8FFE8) : const Color(0xFFFFE9B8),
      );
      for (final id in r.pathAnchorIds) {
        final p = at(id);
        if (p == null) continue;
        canvas.drawCircle(
          p,
          5.5,
          Paint()..color = r.passed ? green : amber,
        );
        canvas.drawCircle(p, 2.2, Paint()..color = const Color(0xFFFFFFFF));
      }
      return;
    }
    stroke(r.partialBeamIds, amber, const Color(0xFFFFE9B8));
    var labelled = false;
    for (final id in r.deadEndAnchorIds) {
      final p = at(id);
      if (p == null) continue;
      canvas.drawCircle(
        p,
        13,
        Paint()
          ..color = red.withValues(alpha: 0.3)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        p,
        13,
        Paint()
          ..color = red
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      canvas.drawLine(
        p + const Offset(-6, -6),
        p + const Offset(6, 6),
        Paint()
          ..color = red
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        p + const Offset(6, -6),
        p + const Offset(-6, 6),
        Paint()
          ..color = red
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
      if (!labelled) {
        labelled = true;
        _label(
          canvas,
          'Đứt ở đây',
          p + const Offset(0, -22),
          size,
          color: kCream,
          fontSize: 12,
          bad: true,
          up: true,
        );
      }
    }
  }

  /// Thanh đang đâm vào đất (do kéo khớp, hoàn tác, nạp lời giải...): tô đỏ
  /// kèm cảnh báo; nút "Chạy thử" bị chặn cho tới khi gỡ ra.
  void _paintBuried(Canvas canvas, Size size, Offset? Function(String) at) {
    final ids = game.buriedBeamIds;
    if (ids.isEmpty) return;
    final byId = {for (final b in game.beams) b.id: b};
    const red = Color(0xFFE5483A);
    Offset? first;
    for (final id in ids) {
      final b = byId[id];
      if (b == null) continue;
      final a = at(b.fromId);
      final c = at(b.toId);
      if (a == null || c == null) continue;
      canvas.drawLine(
        a,
        c,
        Paint()
          ..color = red.withValues(alpha: 0.9)
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        a,
        c,
        Paint()
          ..color = const Color(0xFFFFD9D2)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
      first ??= Offset.lerp(a, c, 0.5);
    }
    if (first != null) {
      _label(
        canvas,
        Terrain.buriedReason,
        first + const Offset(0, -30),
        size,
        color: kCream,
        fontSize: 12,
        bad: true,
        up: true,
      );
    }
  }

  void _paintSelection(
    Canvas canvas,
    Map<String, Offset> pos,
    Offset? Function(String) at,
  ) {
    final pointer = game.pointer;
    final beams = {...pointer.selectedBeams, ...live.marqueeBeams};
    final joints = {...pointer.selectedJoints, ...live.marqueeJoints};
    if (beams.isEmpty && joints.isEmpty) return;
    for (final b in game.beams) {
      if (!beams.contains(b.id)) continue;
      final a = at(b.fromId);
      final c = at(b.toId);
      if (a == null || c == null) continue;
      canvas.drawLine(
        a,
        c,
        Paint()
          ..color = kActionGold.withValues(alpha: 0.4)
          ..strokeWidth = 11
          ..strokeCap = StrokeCap.round,
      );
    }
    final t = (pop.isAnimating ? 0.0 : 1.0);
    for (final id in joints) {
      final p = pos[id];
      if (p == null) continue;
      canvas.drawCircle(
        p,
        13 + 0 * t,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = kActionGold,
      );
      canvas.drawCircle(
        p,
        13,
        Paint()..color = kActionGold.withValues(alpha: 0.15),
      );
    }
  }

  void _paintMarquee(
    Canvas canvas,
    Size size,
    Map<String, Offset> pos,
    Offset? Function(String) at,
  ) {
    final r = live.marquee;
    if (r == null) return;
    canvas.drawRect(r, Paint()..color = kActionGold.withValues(alpha: 0.10));
    final path = Path()..addRect(r);
    _dashedPath(canvas, path, kActionGold.withValues(alpha: 0.9), 1.6, 8, 5);
    final n = live.marqueeBeams.length + live.marqueeJoints.length;
    if (n > 0) {
      _label(
        canvas,
        'Chọn $n',
        r.topLeft + const Offset(0, -6),
        size,
        color: kCream,
        fontSize: 11,
        up: true,
      );
    }
  }

  void _paintSweep(Canvas canvas, Offset? Function(String) at) {
    if (live.sweep.length < 2) return;
    final path = Path()..moveTo(live.sweep.first.dx, live.sweep.first.dy);
    for (final p in live.sweep.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFFE5483A).withValues(alpha: 0.85),
    );
    for (final b in game.beams) {
      if (!live.sweepHit.contains(b.id)) continue;
      final a = at(b.fromId);
      final c = at(b.toId);
      if (a == null || c == null) continue;
      canvas.drawLine(
        a,
        c,
        Paint()
          ..color = const Color(0xFFE5483A).withValues(alpha: 0.55)
          ..strokeWidth = 12
          ..strokeCap = StrokeCap.round,
      );
    }
    if (live.sweepHit.isNotEmpty) {
      _label(
        canvas,
        'Tháo ${live.sweepHit.length} thanh',
        live.sweep.last + const Offset(0, -34),
        Size.infinite,
        color: kCream,
        fontSize: 12,
        bad: true,
        up: true,
      );
    }
  }

  void _paintMove(
    Canvas canvas,
    BuildProjector proj,
    Offset? Function(String) at,
    Map<String, Offset> pos,
  ) {
    final out = live.move;
    if (out == null) return;
    // Vị trí cũ mờ đi.
    for (final b in game.beams) {
      final touches =
          live.moving.contains(b.fromId) || live.moving.contains(b.toId);
      if (!touches) continue;
      final a = at(b.fromId);
      final c = at(b.toId);
      if (a == null || c == null) continue;
      _dashed(canvas, a, c, kCream.withValues(alpha: 0.4), 1.6, 5, 5);
    }
    final level = Lattice.resolve(game.level, out.beams);
    final byId = {for (final a in level.anchors) a.id: a};
    final moved = out.idMap.values.toSet();
    for (final b in out.beams) {
      if (!moved.contains(b.fromId) && !moved.contains(b.toId)) continue;
      final a = byId[b.fromId];
      final c = byId[b.toId];
      if (a == null || c == null) continue;
      final sa = proj.toScreen(a.x, a.y);
      final sc = proj.toScreen(c.x, c.y);
      final bad = out.violations.containsKey(b.id);
      canvas.drawLine(
        sa,
        sc,
        Paint()
          ..color = (bad ? const Color(0xFFE5483A) : materialColor(b.material))
              .withValues(alpha: 0.9)
          ..strokeWidth = bad ? 5 : 6
          ..strokeCap = StrokeCap.round,
      );
      if (bad) {
        _badge(canvas, '✕', (sa + sc) / 2, color: const Color(0xFFE5483A));
      }
    }
    for (final id in moved) {
      final a = byId[id];
      if (a == null) continue;
      final p = proj.toScreen(a.x, a.y);
      canvas.drawCircle(
        p,
        10,
        Paint()..color = (out.ok ? kActionGold : const Color(0xFFE5483A)),
      );
      canvas.drawCircle(
        p,
        10,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = kCream,
      );
    }
    final f = live.finger;
    if (f != null) {
      final cost = out.costDelta;
      final txt = out.ok
          ? (cost == 0 ? 'Dời khớp' : '${cost > 0 ? '+' : '−'}\$${cost.abs()}')
          : (out.firstReason ?? 'Không dời được');
      _label(
        canvas,
        txt,
        f + const Offset(0, -56),
        Size.infinite,
        color: kCream,
        fontSize: 12,
        bad: !out.ok,
        up: true,
      );
    }
  }

  void _paintSplit(
    Canvas canvas,
    BuildProjector proj,
    Offset? Function(String) at,
  ) {
    final id = live.splitBeam;
    final snap = live.snap;
    final res = live.split;
    if (id == null || snap == null || res == null) return;
    final beam = game.beams.where((b) => b.id == id).firstOrNull;
    if (beam == null) return;
    final a = at(beam.fromId);
    final c = at(beam.toId);
    if (a == null || c == null) return;
    final s = proj.toScreen(snap.x, snap.y);
    final color = res.ok
        ? materialColor(beam.material)
        : const Color(0xFFE5483A);
    _dashed(canvas, a, c, kCream.withValues(alpha: 0.35), 1.4, 5, 5);
    for (final e in [a, c]) {
      canvas.drawLine(
        e,
        s,
        Paint()
          ..color = color.withValues(alpha: 0.9)
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(
      s,
      10,
      Paint()..color = res.ok ? kActionGold : const Color(0xFFE5483A),
    );
    canvas.drawCircle(
      s,
      10,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = kCream,
    );
    _label(
      canvas,
      res.ok ? 'Chia đôi · khớp mới' : (res.reason ?? 'Không chia được'),
      s + const Offset(0, -34),
      Size.infinite,
      color: kCream,
      fontSize: 12,
      bad: !res.ok,
      up: true,
    );
  }

  void _paintPop(Canvas canvas, Offset? Function(String) at) {
    final t = pop.value;
    if (!pop.isAnimating || t >= 1.0) return;
    final ease = Curves.easeOutCubic.transform(t);
    for (final b in game.beams) {
      if (!game.popBeams.contains(b.id)) continue;
      final a = at(b.fromId);
      final c = at(b.toId);
      if (a == null || c == null) continue;
      // Thanh "co dãn" ra từ đầu nối: vệt sáng chạy dọc thân rồi tắt.
      final head = Offset.lerp(
        a,
        c,
        Curves.easeOutBack.transform((t * 1.8).clamp(0.0, 1.0)),
      )!;
      canvas.drawLine(
        a,
        head,
        Paint()
          ..color = kCream.withValues(alpha: (1 - t) * 0.9)
          ..strokeWidth = 9 * (1 - ease) + 3
          ..strokeCap = StrokeCap.round,
      );
    }
    for (final id in game.popJoints) {
      final p = at(id);
      if (p == null) continue;
      final bounce = 1.0 + 0.5 * math.sin(t * math.pi) * (1 - t);
      canvas.drawCircle(
        p,
        8 * bounce,
        Paint()..color = kActionGold.withValues(alpha: (1 - t) * 0.9),
      );
      canvas.drawCircle(
        p,
        10 + 26 * ease,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * (1 - t) + 0.5
          ..color = kActionGold.withValues(alpha: (1 - t) * 0.8),
      );
    }
  }

  /// Vòng sáng chỉ xuất hiện khi đang chạm: quanh điểm đang nhắm (bắt dính,
  /// gốc thanh, đang chọn) và duy nhất một điểm gần ngón tay nhất. Không chạm
  /// thì không vẽ vòng nào; không rải vòng lên cả vùng xây.
  void _paintHalo(
    Canvas canvas,
    Size size,
    BuildProjector proj,
    Map<String, Offset> pos,
    EditToolMode tool,
  ) {
    final f = live.finger;
    if (f == null || tool == EditToolMode.delete) return;
    final pointer = game.pointer;
    final aimed = <String>{
      if (pointer.hovered != null) pointer.hovered!,
      if (pointer.dragFrom != null) pointer.dragFrom!,
      if (pointer.selected != null) pointer.selected!,
    };
    Offset? where(String id) {
      final known = pos[id];
      if (known != null) return known;
      final a = game.point(id);
      return a == null ? null : proj.toScreen(a.x, a.y);
    }

    String? nearest;
    var nd = grab;
    void probe(String id, Offset c) {
      if (game.hiddenHintIds.contains(id)) return;
      final d = (c - f).distance;
      if (d <= nd) {
        nd = d;
        nearest = id;
      }
    }

    for (final e in pos.entries) {
      probe(e.key, e.value);
    }
    if (tool == EditToolMode.build) {
      for (final g in game.gridPoints) {
        final p = proj.toScreen(g.x, g.y);
        if ((p - f).distance <= grab) probe(g.id, p);
      }
    }
    final ids = <String>{...aimed, if (nearest != null) nearest!};
    for (final id in ids) {
      final c = where(id);
      if (c == null) continue;
      final active = aimed.contains(id);
      final r = active ? 22.0 : 16.0;
      canvas.drawCircle(
        c,
        r,
        Paint()..color = kActionGold.withValues(alpha: active ? 0.18 : 0.12),
      );
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = active ? 2.5 : 1.5
          ..color = (active ? kActionGold : kCream).withValues(
            alpha: active ? 0.95 : 0.7,
          ),
      );
    }
  }

  void _paintSnap(
    Canvas canvas,
    Size size,
    BuildProjector proj,
    Offset? Function(String) at,
  ) {
    final snap = live.snap;
    final from = live.from;
    if (snap == null || from == null) return;
    final bad = !live.snapValid;
    final base = bad ? const Color(0xFFE5483A) : kActionGold;
    final fp = proj.toScreen(from.x, from.y);
    final sp = proj.toScreen(snap.x, snap.y);

    for (final g in snap.guides) {
      final a = proj.toScreen(g.ax, g.ay);
      final b = proj.toScreen(g.bx, g.by);
      switch (g.style) {
        case SnapGuideStyle.ray:
          final dir = b - a;
          final len = dir.distance;
          if (len > 1) {
            final ext = b + dir / len * 22;
            _dashed(canvas, a, ext, kCream.withValues(alpha: 0.85), 1.6, 7, 5);
          }
          _paintAngleArc(canvas, a, b, snap);
        case SnapGuideStyle.align:
          _dashed(canvas, a, b, _cyan.withValues(alpha: 0.85), 1.3, 5, 5);
        case SnapGuideStyle.axis:
          _dashed(canvas, a, b, kBrassHi.withValues(alpha: 0.9), 1.6, 7, 5);
        case SnapGuideStyle.mark:
          break;
      }
    }

    // Điểm bắt dính
    final Paint ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..color = base;
    switch (snap.kind) {
      case SnapKind.joint:
        canvas.drawCircle(sp, 16, ring);
      case SnapKind.midpoint:
        _diamond(canvas, sp, 11, _cyan);
      case SnapKind.intersection:
        _cross(canvas, sp, 10, _cyan);
      case SnapKind.terrain:
        _diamond(canvas, sp, 12, base);
        canvas.drawCircle(sp, 4, Paint()..color = base);
      case SnapKind.grid:
        canvas.drawCircle(sp, 6, Paint()..color = base);
        canvas.drawCircle(sp, 13, ring);
      case SnapKind.angle:
      case SnapKind.align:
        canvas.drawCircle(sp, 5, Paint()..color = base);
        canvas.drawCircle(sp, 12, ring);
      case SnapKind.free:
        canvas.drawCircle(
          sp,
          9,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..color = base.withValues(alpha: 0.9),
        );
        canvas.drawCircle(sp, 2.5, Paint()..color = base);
    }
    if (bad) {
      _cross(canvas, sp, 7, const Color(0xFFE5483A));
    }

    // Nhãn góc / độ dài + giá
    final parts = <String>[];
    final lbl = snap.label;
    if (lbl.isNotEmpty) parts.add(lbl);
    if (live.snapValid && live.snapCost > 0) parts.add('\$${live.snapCost}');
    if (!live.snapValid && live.snapReason != null) {
      parts
        ..clear()
        ..add(live.snapReason!);
    }
    if (parts.isNotEmpty) {
      final dir = sp - fp;
      final offset = dir.dy > 0 ? const Offset(0, -46) : const Offset(0, 46);
      _label(
        canvas,
        parts.join(' · '),
        sp + offset,
        size,
        color: kCream,
        fontSize: 12,
        bad: bad,
        up: dir.dy <= 0,
      );
    }
  }

  void _paintAngleArc(Canvas canvas, Offset a, Offset b, SnapResult snap) {
    final v = b - a;
    if (v.distance < 40) return;
    final ang = math.atan2(v.dy, v.dx);
    // Cung nhỏ nối đường ngang (về phía thanh) với thanh.
    final horiz = v.dx >= 0 ? 0.0 : math.pi;
    var sweep = ang - horiz;
    while (sweep > math.pi) {
      sweep -= 2 * math.pi;
    }
    while (sweep < -math.pi) {
      sweep += 2 * math.pi;
    }
    canvas.drawArc(
      Rect.fromCircle(center: a, radius: 24),
      horiz,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = kCream.withValues(alpha: 0.8),
    );
    _dashed(
      canvas,
      a,
      a + Offset(v.dx >= 0 ? 34 : -34, 0),
      kCream.withValues(alpha: 0.35),
      1.2,
      4,
      4,
    );
  }

  // ---- tiện ích vẽ ----
  void _diamond(Canvas canvas, Offset c, double r, Color color) {
    final p = Path()
      ..moveTo(c.dx, c.dy - r)
      ..lineTo(c.dx + r, c.dy)
      ..lineTo(c.dx, c.dy + r)
      ..lineTo(c.dx - r, c.dy)
      ..close();
    canvas.drawPath(p, Paint()..color = color.withValues(alpha: 0.25));
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = color,
    );
  }

  void _cross(Canvas canvas, Offset c, double r, Color color) {
    final paint = Paint()
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawLine(c + Offset(-r, -r), c + Offset(r, r), paint);
    canvas.drawLine(c + Offset(-r, r), c + Offset(r, -r), paint);
  }

  void _dashed(
    Canvas canvas,
    Offset a,
    Offset b,
    Color color,
    double width,
    double dash,
    double gap,
  ) {
    final d = b - a;
    final len = d.distance;
    if (len < 1) return;
    final dir = d / len;
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    var t = 0.0;
    while (t < len) {
      final e = math.min(len, t + dash);
      canvas.drawLine(a + dir * t, a + dir * e, paint);
      t += dash + gap;
    }
  }

  void _dashedPath(
    Canvas canvas,
    Path path,
    Color color,
    double width,
    double dash,
    double gap,
  ) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color;
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, math.min(m.length, d + dash)), paint);
        d += dash + gap;
      }
    }
  }

  void _badge(Canvas canvas, String text, Offset c, {required Color color}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Color(0xFF1C1208),
          fontFamily: 'RokkittBody',
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final r = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: tp.width + 10, height: tp.height + 4),
      const Radius.circular(8),
    );
    canvas.drawRRect(r, Paint()..color = color);
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  void _label(
    Canvas canvas,
    String text,
    Offset c,
    Size bounds, {
    required Color color,
    double fontSize = 12,
    bool bad = false,
    bool bg = true,
    bool up = true,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontFamily: 'RokkittBody',
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: 260);
    var center = c;
    if (bounds.isFinite) {
      center = Offset(
        center.dx.clamp(tp.width / 2 + 10, bounds.width - tp.width / 2 - 10),
        center.dy.clamp(tp.height / 2 + 6, bounds.height - tp.height / 2 - 6),
      );
    }
    if (bg) {
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center,
          width: tp.width + 16,
          height: tp.height + 8,
        ),
        const Radius.circular(10),
      );
      canvas.drawRRect(
        r,
        Paint()
          ..color = (bad ? const Color(0xE6A12B20) : const Color(0xE62A1C10)),
      );
      canvas.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = bad
              ? const Color(0xFFFFB4A8)
              : kBrassHi.withValues(alpha: 0.8),
      );
    }
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter old) =>
      old.game != game || old.live != live;
}

Color materialColor(BridgeMaterial m) => Color(m.color);
