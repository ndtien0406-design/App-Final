// Public API for levels, rules, and simulation.
import 'dart:collection';
import 'dart:math' as math;
import 'geometry.dart';
import 'lattice.dart';
import 'levels.dart';
import 'models.dart';
import 'pathfinding.dart';
import 'solver.dart';
import 'structure.dart';
import 'terrain.dart';

export 'editing.dart';
export 'geometry.dart';
export 'lattice.dart';
export 'levels.dart';
export 'models.dart';
export 'pathfinding.dart';
export 'solver.dart';
export 'structure.dart';
export 'terrain.dart';
export 'validation.dart';

class Levels {
  const Levels._();
  static final List<Level> all = builtInLevels();
}

class Rules {
  const Rules._();

  static PlacementCheck validate(
    Anchor from,
    Anchor to,
    List<Beam> beams,
    Level level,
    BridgeMaterial material,
  ) => Geometry.validate(from, to, beams, level, material);

  static TestResult evaluate(Level level, List<Beam> beams) {
    final full = Lattice.resolve(level, beams);
    final r = Pathfinding.evaluate(full, beams);
    if (beams.isEmpty || Terrain.buriedBeams(full, beams).isEmpty) return r;
    // Thanh/khớp nằm trong đất: chặn chạy thử, nói rõ lý do.
    return TestResult(
      passed: false,
      isContinuous: r.isContinuous,
      isWithinBudget: r.isWithinBudget,
      totalCost: r.totalCost,
      remainingBudget: r.remainingBudget,
      pathAnchorIds: r.pathAnchorIds,
      pathBeamIds: r.pathBeamIds,
      unmetReason: Terrain.runBlockReason,
      canRun: false,
      deadEndAnchorIds: r.deadEndAnchorIds,
      isAnchored: r.isAnchored,
      partialBeamIds: r.partialBeamIds,
    );
  }

  /// Các thanh đang đâm vào đất (rỗng nếu cầu hợp lệ).
  static Set<String> buriedBeams(Level level, List<Beam> beams) =>
      Terrain.buriedBeams(level, beams);

  static List<Beam> autoTriangulate(
    Level level,
    List<Beam> beams,
    Beam added,
  ) => Geometry.autoTriangulate(level, beams, added);

  static List<Beam> mirror(Level level, List<Beam> beams) =>
      Geometry.mirror(level, beams);

  static Map<String, double> staticStress(Level level, List<Beam> beams) =>
      StaticStress.estimate(Lattice.resolve(level, beams), beams);
}

class Design {
  const Design(this.beams, this.anchors);
  final List<Beam> beams;
  final List<Anchor> anchors;

  Design snapshot() =>
      Design(List.unmodifiable(beams), List.unmodifiable(anchors));

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Design) return false;
    if (beams.length != other.beams.length ||
        anchors.length != other.anchors.length) {
      return false;
    }
    for (var i = 0; i < beams.length; i++) {
      if (beams[i] != other.beams[i]) return false;
    }
    for (var i = 0; i < anchors.length; i++) {
      if (anchors[i] != other.anchors[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(beams), Object.hashAll(anchors));
}

class History {
  History({this.limit = 120});

  final int limit;
  final ListQueue<Design> _undoStack = ListQueue<Design>();
  final ListQueue<Design> _redoStack = ListQueue<Design>();

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  void push(Design before) {
    _undoStack.addLast(before.snapshot());
    if (_undoStack.length > limit) _undoStack.removeFirst();
    _redoStack.clear();
  }

  Design? undo(Design current) {
    if (_undoStack.isEmpty) return null;
    final previous = _undoStack.removeLast();
    _redoStack.addLast(current.snapshot());
    return previous;
  }

  Design? redo(Design current) {
    if (_redoStack.isEmpty) return null;
    final next = _redoStack.removeLast();
    _undoStack.addLast(current.snapshot());
    return next;
  }

  void clear() {
    _undoStack.clear();
    _redoStack.clear();
  }
}

const double _kSafeStress = 0.85;

class Simulation {
  Simulation(this.level, this.beams, [this.collapseMultiplier = 1.0])
    : _full = Lattice.resolve(level, beams) {
    _solver = Solver(_full, beams, collapseMultiplier);
  }

  final Level level;
  final List<Beam> beams;
  final double collapseMultiplier;
  final Level _full;
  late final Solver _solver;

  SimFrame step(double dt) => _solver.advance(dt);
  SimFrame frame() => _solver.frame();

  bool get reachedEnd => _solver.allReached;
  bool get failed => !_solver.allReached && _solver.finished;

  String? get failureReason {
    if (!failed) return null;
    if (_solver.boatCollided) {
      return 'Gầm cầu quá thấp! Cột buồm tàu thủy đã va trúng và làm gãy nhịp cầu ở giữa sông.';
    }
    if (_solver.brokenCount > 0) {
      return 'Cầu bị sập dây chuyền (Progressive Collapse)! Đã đứt gãy ${_solver.brokenCount} thanh dầm. '
          'Hãy xem Top 3 thanh chịu lực bên dưới để gia cố!';
    }
    return 'Xe chưa thể vượt cầu đến đích!';
  }

  double get elapsed => _solver.elapsed;
  double get maxStressEver => _solver.maxStressEver;
  int get brokenCount => _solver.brokenCount;
  bool get boatCollided => _solver.boatCollided;
  Set<String> get collectedStarIds => Set.unmodifiable(_solver.collectedStars);
  List<SimEvent> get events => List.unmodifiable(_solver.events);
  List<StressedBeam> topStressed([int k = 3]) => _solver.topStressed(k);
  List<SimFrame> replayFrames() => List.unmodifiable(_solver.replay);

  String? get firstBrokenId {
    for (final e in _solver.events) {
      if (e.type == SimEventType.beamBreak) return e.id;
    }
    return null;
  }

  StarBreakdown starBreakdown(int cost) => StarBreakdown(
    completed: reachedEnd,
    thrifty: reachedEnd && cost <= level.starCostLimit,
    safe: reachedEnd && brokenCount == 0 && maxStressEver <= _kSafeStress,
    costLimit: level.starCostLimit,
    stressLimit: _kSafeStress,
  );

  int budgetStars(int cost) =>
      !reachedEnd ? 0 : level.budgetStarLimits.where((l) => cost <= l).length;

  List<QuestResult> questResults() {
    return level.sideQuests.map((quest) {
      final double? measured = switch (quest.type) {
        QuestType.finishWithin => reachedEnd ? elapsed : null,
        QuestType.peakStressAtMost => maxStressEver,
        QuestType.onlyMaterials => null,
        QuestType.buildHeight => math.max(0.0, _buildHeight()),
        QuestType.collapseAtLeast => brokenCount / math.max(1, beams.length),
      };
      return QuestResult(
        quest: quest,
        done: _isDone(quest),
        measured: measured,
      );
    }).toList();
  }

  bool _isDone(SideQuest quest) => switch (quest.type) {
    QuestType.finishWithin => reachedEnd && elapsed <= quest.target,
    QuestType.peakStressAtMost => reachedEnd && maxStressEver <= quest.target,
    QuestType.onlyMaterials =>
      reachedEnd && beams.every((b) => quest.materials.contains(b.material)),
    QuestType.buildHeight =>
      reachedEnd && _buildHeight() >= quest.target - 1e-6,
    QuestType.collapseAtLeast =>
      _solver.finished && brokenCount >= quest.target * beams.length - 1e-6,
  };

  double _buildHeight() {
    final anchors = {for (final a in _full.anchors) a.id: a};
    final start = anchors[_full.startAnchorId];
    final end = anchors[_full.endAnchorId];
    if (start == null || end == null) return 0.0;
    final span = end.x - start.x;
    if (span.abs() < 1e-6) return 0.0;

    final roadJoints = <String>{};
    final structure = <String, List<String>>{};
    for (final beam in beams) {
      if (beam.material.isRoadSurface) {
        roadJoints.add(beam.fromId);
        roadJoints.add(beam.toId);
      } else {
        structure.putIfAbsent(beam.fromId, () => <String>[]).add(beam.toId);
        structure.putIfAbsent(beam.toId, () => <String>[]).add(beam.fromId);
      }
    }
    final queue = ListQueue<String>.from(roadJoints);
    final visited = Set<String>.from(roadJoints);
    while (queue.isNotEmpty) {
      final id = queue.removeFirst();
      final a = anchors[id];
      if (!roadJoints.contains(id) && a != null && Lattice.isFixed(a)) continue;
      for (final neighbour in structure[id] ?? const <String>[]) {
        if (visited.add(neighbour)) queue.addLast(neighbour);
      }
    }
    var best = 0.0;
    var found = false;
    for (final a in _full.anchors) {
      if (visited.contains(a.id) && !Lattice.isFixed(a)) {
        final localDeckY =
            start.y +
            (end.y - start.y) * ((a.x - start.x) / span).clamp(0.0, 1.0);
        final h = localDeckY - a.y;
        if (!found || h > best) {
          best = h;
          found = true;
        }
      }
    }
    return found ? best : 0.0;
  }

  int stars(int cost) => starBreakdown(cost).count;
}
