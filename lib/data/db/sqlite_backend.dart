// Backend SQLite thật (sqflite trên Android/iOS; sqflite_common_ffi trong test
// và desktop). Mọi ghi đi qua [apply]: MỘT giao dịch cho cả mẻ nên không bao
// giờ có tình trạng ghi dở dang giữa các bảng.
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'schema.dart';
import 'store_models.dart';

class SqliteStoreBackend implements StoreBackend {
  SqliteStoreBackend._(this._db, this.path, this.historyLimit);

  final Database _db;

  /// Đường dẫn file CSDL (`:memory:` nếu mở trong bộ nhớ).
  final String path;

  /// Số lượt chơi gần nhất nạp vào bộ nhớ khi mở.
  final int historyLimit;

  /// Giữ tối đa chừng này lượt chơi trong CSDL (cũ hơn bị xóa khi ghi).
  static const int historyKeep = kHistoryRetention;

  /// Mở (hoặc tạo) CSDL tại [path] bằng [factory] (mặc định: sqflite của
  /// nền tảng). [steps] cho phép test thử migration với bước giả.
  static Future<SqliteStoreBackend> open({
    DatabaseFactory? factory,
    required String path,
    List<SchemaStep> steps = kSchemaSteps,
    int historyLimit = 200,
  }) async {
    final f = factory ?? databaseFactory;
    final db = await f.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: steps.last.version,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) => _migrate(db, 0, version, steps),
        onUpgrade: (db, from, to) => _migrate(db, from, to, steps),
        onDowngrade: (db, from, to) async {
          throw StateError('SQLite schema $from is newer than supported $to');
        },
      ),
    );
    return SqliteStoreBackend._(db, path, historyLimit);
  }

  /// Mở file `xuong_cau.db` trong thư mục CSDL mặc định của nền tảng.
  static Future<SqliteStoreBackend> openDefault({
    int historyLimit = 200,
  }) async {
    final dir = await getDatabasesPath();
    return open(path: p.join(dir, kDatabaseFile), historyLimit: historyLimit);
  }

  static Future<void> _migrate(
    Database db,
    int from,
    int to,
    List<SchemaStep> steps,
  ) async {
    for (final step in steps) {
      if (step.version <= from || step.version > to) continue;
      for (final sql in step.statements) {
        await db.execute(sql);
      }
      if (step.version == kBestSolutionSchemaVersion && from > 0) {
        final candidates = await db.rawQuery("""
          SELECT d.*, p.best_cost, p.completed
          FROM saved_designs d JOIN level_progress p USING (level_id)
          WHERE d.kind = 'solution' AND p.completed = 1 AND p.best_cost IS NOT NULL
        """);
        for (final row in candidates) {
          final design = DesignRow.fromMap(row);
          if (design.matchesRecord(ProgressRow.fromMap(row))) {
            await db.insert('best_solutions', design.toSolutionMap());
          }
        }
      }
    }
  }

  @override
  String get name => 'sqlite';

  @override
  Duration get debounce => const Duration(milliseconds: 300);

  Database get database => _db;

  @override
  Future<StoreSnapshot> load() async {
    final b = _db.batch()
      ..query('meta')
      ..query('settings')
      ..query('level_progress')
      ..query('saved_designs')
      ..query('stats')
      ..query('achievements')
      ..query('quests')
      ..query('materials_used')
      ..query('custom_levels', orderBy: 'created_at, id')
      ..query('tutorial')
      ..query('play_history', orderBy: 'id DESC', limit: historyLimit)
      ..rawQuery('SELECT COUNT(*) AS c FROM play_history')
      ..query('best_solutions');
    final r = await b.commit();
    List<Map<String, Object?>> rows(int i) =>
        (r[i] as List).cast<Map<String, Object?>>();

    final s = StoreSnapshot();
    for (final m in rows(0)) {
      s.meta[m['key']! as String] = m['value']! as String;
    }
    for (final m in rows(1)) {
      s.settings[m['key']! as String] = m['value']! as String;
    }
    for (final m in rows(2)) {
      final row = ProgressRow.fromMap(m);
      s.progress[row.levelId] = row;
    }
    for (final m in rows(3)) {
      final row = DesignRow.fromMap(m);
      s.designs[row.levelId] = row;
    }
    for (final m in rows(4)) {
      s.stats[m['counter']! as String] = ((m['value'] as num?) ?? 0).toInt();
    }
    for (final m in rows(5)) {
      final row = AchievementRow.fromMap(m);
      s.achievements[row.id] = row;
    }
    for (final m in rows(6)) {
      final row = QuestRow.fromMap(m);
      s.quests[row.key] = row;
    }
    for (final m in rows(7)) {
      s.materials[m['material']! as String] =
          ((m['first_used_at'] as num?) ?? 0).toInt();
    }
    for (final m in rows(8)) {
      final row = CustomLevelRow.fromMap(m);
      s.customLevels[row.id] = row;
    }
    for (final m in rows(9)) {
      s.tutorial[m['step_id']! as String] = ((m['seen'] as num?) ?? 0) != 0;
    }
    s.history.addAll(rows(10).map(PlayRecord.fromMap).toList().reversed);
    s.historyTotal = ((rows(11).first['c'] as num?) ?? 0).toInt();
    for (final m in rows(12)) {
      final solution = DesignRow.fromMap(m)..kind = kDesignSolution;
      s.bestSolutions[solution.levelId] = solution;
    }
    return s;
  }

  @override
  Future<void> apply(WriteBatch w) async {
    if (w.isEmpty) return;
    await _db.transaction((txn) async {
      final b = txn.batch();
      if (w.wipe) {
        // Khóa ngoại ON DELETE CASCADE xóa theo cả lịch sử/nhiệm vụ/bản vẽ;
        // vẫn xóa tường minh để không phụ thuộc cấu hình PRAGMA.
        for (final t in const [
          'play_history',
          'quests',
          'saved_designs',
          'best_solutions',
          'level_progress',
          'stats',
          'achievements',
          'materials_used',
        ]) {
          b.delete(t);
        }
      }
      w.meta.forEach((k, v) {
        if (v == null) {
          b.delete('meta', where: 'key = ?', whereArgs: [k]);
        } else {
          b.insert('meta', {
            'key': k,
            'value': v,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
      final now = DateTime.now().millisecondsSinceEpoch;
      w.settings.forEach((k, v) {
        if (v == null) {
          b.delete('settings', where: 'key = ?', whereArgs: [k]);
        } else {
          b.insert('settings', {
            'key': k,
            'value': v,
            'updated_at': now,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });

      // level_progress: INSERT OR IGNORE + UPDATE (không dùng REPLACE vì nó
      // xóa dòng cũ và kéo theo xóa dây chuyền các bảng con).
      final levelIds = <int>{
        ...w.progress.keys,
        ...w.designs.keys,
        ...w.bestSolutions.keys,
        for (final q in w.quests.values) q.levelId,
        for (final h in w.history) h.levelId,
      };
      for (final id in levelIds) {
        b.rawInsert(
          'INSERT OR IGNORE INTO level_progress(level_id) VALUES (?)',
          [id],
        );
      }
      for (final row in w.progress.values) {
        final m = row.toMap()..remove('level_id');
        b.update(
          'level_progress',
          m,
          where: 'level_id = ?',
          whereArgs: [row.levelId],
        );
      }
      for (final d in w.designs.values) {
        b.insert(
          'saved_designs',
          d.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final solution in w.bestSolutions.values) {
        b.insert(
          'best_solutions',
          solution.toSolutionMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      w.stats.forEach((k, v) {
        b.insert('stats', {
          'counter': k,
          'value': v,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      });
      for (final a in w.achievements.values) {
        b.insert(
          'achievements',
          a.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final q in w.quests.values) {
        b.insert(
          'quests',
          q.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      w.materials.forEach((k, v) {
        b.insert('materials_used', {
          'material': k,
          'first_used_at': v,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      });
      for (final c in w.customLevels.values) {
        b.insert(
          'custom_levels',
          c.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final h in w.history) {
        b.insert('play_history', h.toMap());
      }
      if (w.history.isNotEmpty) {
        b.rawDelete(
          'DELETE FROM play_history WHERE id <= '
          '(SELECT MAX(id) FROM play_history) - ?',
          [historyKeep],
        );
      }
      w.tutorial.forEach((k, v) {
        if (v == null) {
          b.delete('tutorial', where: 'step_id = ?', whereArgs: [k]);
        } else {
          b.insert('tutorial', {
            'step_id': k,
            'seen': v ? 1 : 0,
            'updated_at': now,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
      await b.commit(noResult: true);
    });
  }

  @override
  Future<void> close() => _db.close();
}
