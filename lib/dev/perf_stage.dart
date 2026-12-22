// Dev-only per-stage timers for the scene paint (no-ops unless XC_PERF).
import 'perf_harness.dart' show kPerfHarness;

class PerfStage {
  static final Stopwatch _sw = Stopwatch()..start();
  static int _last = 0;
  static final Map<String, int> _acc = {};
  static int paints = 0;
  static int cUnlit = 0, cSmall = 0, cNoEntry = 0, cNear = 0, cExpired = 0;
  static final Map<int, int> shBySize = {};
  static int shMoveUs = 0, shStaticUs = 0, shMoveTris = 0;
  static int occTris = 0, occMiss = 0, occNear = 0;
  static int trisIn = 0, trisOut = 0, meshes = 0, cached = 0;

  static final List<int> queueIn = [];
  static final Map<int, int> _in = {};
  static void meshIn(List<int> q) {
    for (var i = 0; i < q.length; i++) {
      _in[i] = (_in[i] ?? 0) + q[i];
    }
  }

  static int now() => _sw.elapsedMicroseconds;
  static final Map<int, int> _meshUs = {};
  static final Map<int, int> _meshTris = {};
  static void meshTime(int i, int us, int tris) {
    _meshUs[i] = (_meshUs[i] ?? 0) + us;
    _meshTris[i] = (_meshTris[i] ?? 0) + tris;
  }

  static String meshTop(int paints) {
    final n = paints == 0 ? 1 : paints;
    final e = _meshUs.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final s = e
        .take(14)
        .map((x) => '#${x.key}:${(x.value / n / 1000).toStringAsFixed(1)}ms/${(_in[x.key] ?? 0) ~/ n}>${(_meshTris[x.key]! ~/ n)}')
        .join(' ');
    _in.clear();
    _meshUs.clear();
    _meshTris.clear();
    return s;
  }

  static void begin() {
    paints++;
    _last = _sw.elapsedMicroseconds;
  }

  static void mark(String name) {
    final t = _sw.elapsedMicroseconds;
    _acc[name] = (_acc[name] ?? 0) + (t - _last);
    _last = t;
  }

  /// "a:1.2,b:0.4" average ms per scene paint since the last drain.
  static String drain() {
    final n = paints == 0 ? 1 : paints;
    final e = _acc.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final s = e
        .where((x) => x.value / n >= 150)
        .map((x) => '${x.key}:${(x.value / n / 1000).toStringAsFixed(1)}')
        .join(',');
    _acc.clear();
    final p = paints;
    paints = 0;
    final sizes = (shBySize.entries.toList()..sort((a, b) => (b.key * b.value).compareTo(a.key * a.value))).take(4).map((e) => '${e.key}x${e.value ~/ (p == 0 ? 1 : p)}').join('/');
    final r = 'n=$p;sizes=$sizes;top=${meshTop(p).replaceAll('|', '/')};tin=${trisIn ~/ n};tout=${trisOut ~/ n};mesh=${meshes ~/ n};hit=${cached ~/ n};occT=${occTris ~/ n};occMiss=${occMiss ~/ n};reused=${occTris ~/ n};shMove=${(shMoveUs / n / 1000).toStringAsFixed(1)}ms/${shMoveTris ~/ n}t;shStatic=${(shStaticUs / n / 1000).toStringAsFixed(1)};unlit=${cUnlit ~/ n};small=${cSmall ~/ n};noentry=${cNoEntry ~/ n};near=${cNear ~/ n};expired=${cExpired ~/ n};$s';
    trisIn = trisOut = meshes = cached = 0;
    occTris = occMiss = occNear = 0;
    shMoveUs = shStaticUs = shMoveTris = 0;
    shBySize.clear();
    cUnlit = cSmall = cNoEntry = cNear = cExpired = 0;
    return r;
  }
}

/// Marks the end of a stage; compiled out without XC_PERF.
void pmark(String name) {
  if (kPerfHarness) PerfStage.mark(name);
}

void pbegin() {
  if (kPerfHarness) PerfStage.begin();
}
