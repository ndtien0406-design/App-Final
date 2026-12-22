import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:xuong_cau_flutter/data/db/sqlite_backend.dart';
import 'package:xuong_cau_flutter/data/startup_trace.dart';
import 'package:xuong_cau_flutter/data/store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('SQLite restores the profile and settings after reopen', (
    tester,
  ) async {
    final path = p.join(
      await getDatabasesPath(),
      'persistence_test_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    Future<Store> open() async => Store.open(
      backend: await SqliteStoreBackend.open(path: path),
      migrateLegacy: false,
    );

    Store? active;
    try {
      final before = active = await open();
      before
        ..music = false
        ..musicVolume = 0.27
        ..sfxVolume = 0.43
        ..vibration = false
        ..buildMode = BuildMode.expert
        ..setTutorialSeen('tip_snap', true);
      await before.loadSampleProfile();
      before.didChangeAppLifecycleState(AppLifecycleState.paused);
      final expected = before.digest();
      await before.close();

      StartupTrace.begin();
      final after = active = await open();
      expect(after.backend.name, 'sqlite');
      expect(after.digest(), expected);
      expect(after.sampleProfileName, 'Cậu thợ Mẫu');
      expect(after.lastLevel, 6);
      expect(after.music, isFalse);
      expect(after.musicVolume, 0.27);
      expect(after.sfxVolume, 0.43);
      expect(after.vibration, isFalse);
      expect(after.buildMode, BuildMode.expert);
      expect(after.tutorialSeen('tip_snap'), isTrue);
      expect(after.totalRuns, 12);
      expect(after.progress(1).savedBeams, isNotEmpty);
      expect(after.bestSolution(1), isNotEmpty);
      expect(after.achievementUnlocks, isNotEmpty);
      debugPrint(
        'PERSISTENCE_OK ${after.debugSummary()} ${StartupTrace.summary()}',
      );
    } finally {
      try {
        await active?.close();
      } finally {
        await deleteDatabase(path);
      }
    }
  });
}
