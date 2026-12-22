@Tags(['fast'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/db/schema.dart';
import 'package:xuong_cau_flutter/data/db/sqlite_backend.dart';
import 'package:xuong_cau_flutter/data/db/store_models.dart';
import 'package:xuong_cau_flutter/data/startup_trace.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/data/tutorial_store.dart';

class _FailingWrite implements StoreBackend {
  _FailingWrite(this.sqlite);
  final SqliteStoreBackend sqlite;
  final started = Completer<void>();
  final resume = Completer<void>();
  bool _fail = false;

  @override
  String get name => sqlite.name;

  @override
  Duration get debounce => sqlite.debounce;

  @override
  Future<StoreSnapshot> load() => sqlite.load();

  @override
  Future<void> apply(WriteBatch batch) async {
    if (_fail) {
      _fail = false;
      started.complete();
      await resume.future;
      throw StateError('simulated write failure');
    }
    await sqlite.apply(batch);
  }

  @override
  Future<void> close() => sqlite.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late String path;

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('xc-sqlite-');
    addTearDown(() => temp.delete(recursive: true));
    path = p.join(temp.path, kDatabaseFile);
  });

  Future<SqliteStoreBackend> sqlite({List<SchemaStep> steps = kSchemaSteps}) =>
      SqliteStoreBackend.open(
        factory: databaseFactoryFfi,
        path: path,
        steps: steps,
      );

  Future<Store> open({bool migrate = false, StoreBackend? backend}) async =>
      Store.open(
        backend: backend ?? await sqlite(),
        migrateLegacy: migrate,
        clock: () => 1766404800000,
      );

  test('real SQLite preserves all data groups over close/reopen', () async {
    final store = await open();
    final level = Levels.all.firstWhere((l) => l.presetEvidence != null);
    final id = level.id;
    final beams = level.presetEvidence!.successful;
    final cost = beams.fold<int>(0, (sum, beam) => sum + beam.cost);
    store
      ..muted = true
      ..music = false
      ..musicVolume = 0.27
      ..sfxVolume = 0.44
      ..vibration = false
      ..buildMode = BuildMode.guided
      ..lastLevel = id
      ..addBeamsPlaced(beams.length)
      ..addPlayTime(87)
      ..addQuests(id, ['demo-objective'])
      ..unlockAchievements({'first_bridge': 1000})
      ..saveCustomLevel(
        level.copyWith(id: 1001, isCustom: true, name: 'Cầu mẫu'),
      )
      ..saveProgress(
        id,
        LevelProgress(
          isCompleted: true,
          lowestCost: cost,
          starsEarned: 2,
          savedBeams: beams,
        ),
      )
      ..saveDesign(id, store.progress(id), {'j_100_200'})
      ..recordRun(
        levelId: id,
        passed: true,
        cost: cost,
        stars: 2,
        peakStress: 0.41,
        materials: beams.map((b) => b.material),
      )
      ..recordRun(levelId: id, passed: false, cost: 400);
    final tutorial = TutorialStore(store: store)
      ..setLevelDone(id, true)
      ..markTipSeen(ToolTipId.snap)
      ..railCollapsed = true;
    addTearDown(tutorial.dispose);
    final expected = store.digest();
    await store.close();

    final restored = await open();
    addTearDown(restored.close);
    expect(restored.digest(), expected);
    expect(restored.progress(id).savedBeams, hasLength(beams.length));
    expect(restored.bestSolution(id), hasLength(beams.length));
    expect(restored.progress(id).starsEarned, 2);
    expect(restored.splitJoints(id), {'j_100_200'});
    expect(restored.lowestStress(id), 0.41);
    expect(restored.runCount(id), 2);
    expect(restored.failCount(id), 1);
    expect(restored.recentRuns.map((r) => r.passed), [true, false]);
    expect(restored.unseenAchievements, {'first_bridge'});
    expect(restored.customLevels().single.name, 'Cầu mẫu');
    expect(restored.tutorialSeen('tip_snap'), isTrue);
    expect(restored.setting('tutorial_rail_collapsed'), '1');
    expect(restored.setting('music_volume'), '0.27');
  });

  test(
    'draft edits and later wins preserve the cheapest winning bridge',
    () async {
      final original = Levels.all.first.presetEvidence!.successful.first;
      final first = original.copyWith(id: 'first', cost: 120);
      final expensive = original.copyWith(id: 'expensive', cost: 160);
      final tied = original.copyWith(id: 'tie', cost: 120);
      final cheapest = original.copyWith(id: 'cheapest', cost: 100);
      final draft = original.copyWith(id: 'draft', cost: 50);
      final store = await open();

      void win(Store s, Beam beam) {
        s.saveProgress(
          1,
          LevelProgress(
            isCompleted: true,
            lowestCost: beam.cost,
            starsEarned: 2,
            savedBeams: [beam],
          ),
        );
      }

      win(store, first);
      store.saveDesign(1, LevelProgress(savedBeams: [draft]), {'draft_joint'});
      win(store, expensive);
      win(store, tied);
      expect(store.bestSolution(1).single.id, 'first');
      expect(store.progress(1).lowestCost, 120);
      win(store, cheapest);
      await store.close();

      final restored = await open();
      addTearDown(restored.close);
      expect(restored.bestSolution(1).single.id, 'cheapest');
      expect(restored.progress(1).lowestCost, 100);
      expect(restored.progress(1).isCompleted, isTrue);
      expect(restored.progress(1).savedBeams.single.id, 'draft');
      expect(restored.splitJoints(1), {'draft_joint'});
    },
  );

  test(
    'v1 migration copies only solutions matching the recorded cost',
    () async {
      final old = await sqlite(steps: [kSchemaSteps.first]);
      final beam = Levels.all.first.presetEvidence!.successful.first;
      for (final id in [1, 2, 3]) {
        await old.database.insert(
          'level_progress',
          ProgressRow(
            id,
            completed: true,
            bestCost: id == 2 ? beam.cost - 1 : beam.cost,
          ).toMap(),
        );
        await old.database.insert(
          'saved_designs',
          DesignRow.fromBeams(
            id,
            [beam],
            kind: id == 3 ? kDesignDraft : kDesignSolution,
            splitJson: '["old_joint"]',
          ).toMap(),
        );
      }
      await old.close();
      final migrated = await open();
      addTearDown(migrated.close);
      expect(migrated.bestSolution(1).single.id, beam.id);
      expect(migrated.bestSolution(2), isEmpty);
      expect(migrated.bestSolution(3), isEmpty);
      for (final id in [1, 2, 3]) {
        expect(migrated.progress(id).savedBeams.single.id, beam.id);
        expect(migrated.splitJoints(id), {'old_joint'});
      }
    },
  );

  test('legacy saves are imported once and backup keys are kept', () async {
    SharedPreferences.setMockInitialValues({
      'last_level': 11,
      'music': false,
      'p2_1': jsonEncode({'done': true, 'stars': 2, 'low': 980}),
      'progress_11': jsonEncode({'done': true, 'stars': 1, 'low': 1350}),
      'p2_8': jsonEncode({'done': true, 'stars': 2, 'low': 1210}),
      'low_stress_11': 0.46,
      'quests_11': ['budget'],
      'tutorial_done_levels': ['1', '3'],
      'mats_used': false,
    });
    StartupTrace.begin();
    final first = await open(migrate: true);
    final importTrace = StartupTrace.summary();
    expect(first.lastLevel, 11);
    expect(first.progress(1).starsEarned, 2);
    expect(first.progress(8).starsEarned, 2);
    expect(first.progress(11).starsEarned, 1);
    expect(first.lowestStress(11), 0.46);
    expect(first.tutorialSeen('level_3'), isTrue);
    expect(first.music, isFalse);
    await first.close();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('progress_11'), isNotNull);
    await prefs.setInt('last_level', 2);
    StartupTrace.begin();
    final second = await open(migrate: true);
    addTearDown(second.close);
    debugPrint(
      'SQLITE_TIMING first_import $importTrace | reopen ${StartupTrace.summary()}',
    );
    expect(second.lastLevel, 11);
    expect(StartupTrace.msOf('db-migrate'), isNull);
    expect(second.snapshotForTest.meta[kMetaLegacyMigrated], '1');
    await second.clearProgress();
    await second.close();
    final cleared = await open(migrate: true);
    addTearDown(cleared.close);
    expect(cleared.progress(11).isCompleted, isFalse);
  });

  test(
    'schema keys, foreign keys, transactions and versioned upgrades',
    () async {
      final original = await sqlite();
      final db = original.database;
      expect(await db.getVersion(), kSchemaVersion);
      final names = (await db.query(
        'sqlite_master',
        where: "type = 'table'",
      )).map((row) => row['name']);
      expect(names, containsAll(kTables));
      final indexes = await db.rawQuery('PRAGMA index_list(play_history)');
      expect(
        indexes.map((row) => row['name']),
        containsAll(['idx_play_history_level', 'idx_play_history_time']),
      );
      final columns = await db.rawQuery('PRAGMA table_info(quests)');
      expect(columns.where((row) => row['pk'] != 0).map((row) => row['name']), [
        'level_id',
        'objective_id',
      ]);
      await expectLater(
        db.insert('quests', {'level_id': 99, 'objective_id': 'x'}),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        original.apply(
          WriteBatch()
            ..settings['rolled_back'] = 'yes'
            ..progress[1] = ProgressRow(1, stars: 5),
        ),
        throwsA(isA<DatabaseException>()),
      );
      expect((await original.load()).settings, isEmpty);
      await original.apply(WriteBatch()..settings['music'] = '1');
      await original.close();

      final upgradedSteps = [
        ...kSchemaSteps,
        SchemaStep(kSchemaVersion + 1, 'test', [
          'CREATE TABLE future_step(id INTEGER PRIMARY KEY)',
        ]),
      ];
      final upgraded = await sqlite(steps: upgradedSteps);
      expect(await upgraded.database.getVersion(), kSchemaVersion + 1);
      expect((await upgraded.load()).settings['music'], '1');
      await upgraded.close();
      await expectLater(sqlite(), throwsStateError);
      final reread = await sqlite(steps: upgradedSteps);
      addTearDown(reread.close);
      expect((await reread.load()).settings['music'], '1');
    },
  );

  test(
    'sample loads once, restores after restart and clears only play data',
    () async {
      final store = await open();
      store
        ..vibration = false
        ..setTutorialSeen('tip_snap', true);
      await store.loadSampleProfile();
      expect(store.sampleProfileName, 'Cậu thợ Mẫu');
      expect(store.recentRuns, hasLength(12));
      expect(store.snapshotForTest.bestSolutions, hasLength(3));
      expect(
        store.snapshotForTest.progress.values.map((r) => r.stars).toSet(),
        {1, 2, 3},
      );
      expect(store.achievementUnlocks, isNotEmpty);
      expect(() => store.loadSampleProfile(), throwsStateError);
      final expected = store.digest();
      await store.close();
      final restored = await open();
      expect(restored.digest(), expected);
      await restored.clearProgress();
      await restored.close();
      final cleared = await open();
      addTearDown(cleared.close);
      expect(cleared.canLoadSampleProfile, isTrue);
      expect(cleared.isSampleProfile, isFalse);
      expect(cleared.totalRuns, 0);
      expect(cleared.stats.runs, 0);
      expect(cleared.achievementUnlocks, isEmpty);
      expect(cleared.snapshotForTest.designs, isEmpty);
      expect(cleared.snapshotForTest.bestSolutions, isEmpty);
      expect(cleared.vibration, isFalse);
      expect(cleared.tutorialSeen('tip_snap'), isTrue);
    },
  );

  test(
    'pause flushes draft and a failed batch cannot overtake newer edits',
    () async {
      final backend = _FailingWrite(await sqlite());
      final store = await open(backend: backend);
      backend._fail = true;
      store.musicVolume = 0.2;
      final pending = store.flush();
      await backend.started.future;
      store.musicVolume = 0.65;
      store.prepareSuspend = () {
        store.saveDesign(1, const LevelProgress(), {'j_100_200'});
      };
      store.didChangeAppLifecycleState(AppLifecycleState.paused);
      final paused = store.flush();
      backend.resume.complete();
      await Future.wait([pending, paused]);
      expect(store.failedWriteCount, 1);
      await store.close();

      final restored = await open();
      addTearDown(restored.close);
      expect(restored.musicVolume, 0.65);
      expect(restored.splitJoints(1), {'j_100_200'});
      expect(restored.digest(), store.digest());
    },
  );
}
