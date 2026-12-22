// Lược đồ SQLite của `xuong_cau.db` và cơ chế migration có kiểm soát.
//
// Phiên bản CSDL nằm ở `PRAGMA user_version`. Mỗi [SchemaStep] đưa CSDL từ
// phiên bản `version - 1` lên `version`, chạy trong một giao dịch của
// sqflite (hỏng giữa chừng thì quay lại phiên bản cũ). Quy tắc thêm đổi:
//   1. KHÔNG sửa bước đã phát hành; thêm bước mới với `version` kế tiếp.
//   2. Tăng [kSchemaVersion] bằng số của bước mới nhất.
//   3. Thêm test trong test/sqlite_store_test.dart (migration giữ dữ liệu).
// Mô tả từng bảng/cột: docs/sqlite-database.md.

const String kDatabaseFile = 'xuong_cau.db';
const int kBestSolutionSchemaVersion = 2;

class SchemaStep {
  const SchemaStep(this.version, this.description, this.statements);
  final int version;
  final String description;
  final List<String> statements;
}

/// Các bước đã phát hành, theo thứ tự tăng dần.
const List<SchemaStep> kSchemaSteps = [
  SchemaStep(1, 'Lược đồ đầu tiên (chuyển từ shared_preferences)', [
    // Thông tin nội bộ: cờ đã chuyển dữ liệu cũ, thời điểm tạo...
    '''
CREATE TABLE meta(
  key   TEXT PRIMARY KEY NOT NULL,
  value TEXT NOT NULL
) WITHOUT ROWID''',
    // Tùy chọn người chơi: âm thanh, rung, chế độ xây, đồ họa, giờ, màn cuối...
    '''
CREATE TABLE settings(
  key        TEXT PRIMARY KEY NOT NULL,
  value      TEXT NOT NULL,
  updated_at INTEGER NOT NULL DEFAULT 0
) WITHOUT ROWID''',
    // Một dòng cho mỗi màn từng chơi: sao, kỷ lục, số lượt thử/thất bại.
    '''
CREATE TABLE level_progress(
  level_id     INTEGER PRIMARY KEY NOT NULL,
  completed    INTEGER NOT NULL DEFAULT 0 CHECK (completed IN (0, 1)),
  stars        INTEGER NOT NULL DEFAULT 0 CHECK (stars BETWEEN 0 AND 3),
  best_cost    INTEGER CHECK (best_cost IS NULL OR best_cost >= 0),
  best_stress  REAL    CHECK (best_stress IS NULL OR best_stress >= 0),
  attempts     INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  failures     INTEGER NOT NULL DEFAULT 0 CHECK (failures >= 0),
  completed_at INTEGER,
  updated_at   INTEGER NOT NULL DEFAULT 0
)''',
    // Lịch sử từng lượt chạy thử cầu (thắng/thua).
    '''
CREATE TABLE play_history(
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  level_id    INTEGER NOT NULL REFERENCES level_progress(level_id) ON DELETE CASCADE,
  result      TEXT NOT NULL CHECK (result IN ('pass', 'fail')),
  cost        INTEGER NOT NULL DEFAULT 0,
  stars       INTEGER CHECK (stars IS NULL OR stars BETWEEN 0 AND 3),
  peak_stress REAL,
  played_at   INTEGER NOT NULL
)''',
    'CREATE INDEX idx_play_history_level ON play_history(level_id, played_at DESC)',
    'CREATE INDEX idx_play_history_time ON play_history(played_at DESC)',
    // Bộ đếm cộng dồn của PlayerStats.
    '''
CREATE TABLE stats(
  counter TEXT PRIMARY KEY NOT NULL,
  value   INTEGER NOT NULL DEFAULT 0 CHECK (value >= 0)
) WITHOUT ROWID''',
    // Huy hiệu đã mở; seen = 0 nghĩa là còn chấm "MỚI" trong Sổ.
    '''
CREATE TABLE achievements(
  id          TEXT PRIMARY KEY NOT NULL,
  unlocked_at INTEGER NOT NULL,
  seen        INTEGER NOT NULL DEFAULT 0 CHECK (seen IN (0, 1))
) WITHOUT ROWID''',
    'CREATE INDEX idx_achievements_unseen ON achievements(unlocked_at) WHERE seen = 0',
    // Mục tiêu phụ (nhiệm vụ) đã hoàn thành của từng màn.
    '''
CREATE TABLE quests(
  level_id     INTEGER NOT NULL REFERENCES level_progress(level_id) ON DELETE CASCADE,
  objective_id TEXT NOT NULL,
  done_at      INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (level_id, objective_id)
) WITHOUT ROWID''',
    // Cầu đang xây dở (draft) hoặc lời giải đã qua màn (solution).
    '''
CREATE TABLE saved_designs(
  level_id   INTEGER PRIMARY KEY NOT NULL REFERENCES level_progress(level_id) ON DELETE CASCADE,
  kind       TEXT NOT NULL DEFAULT 'draft' CHECK (kind IN ('draft', 'solution')),
  beams_json TEXT NOT NULL,
  split_json TEXT,
  beam_count INTEGER NOT NULL DEFAULT 0 CHECK (beam_count >= 0),
  updated_at INTEGER NOT NULL DEFAULT 0
)''',
    // Vật liệu đã từng dùng trong một cầu qua được.
    '''
CREATE TABLE materials_used(
  material      TEXT PRIMARY KEY NOT NULL,
  first_used_at INTEGER NOT NULL DEFAULT 0
) WITHOUT ROWID''',
    // Màn do người chơi tự tạo.
    '''
CREATE TABLE custom_levels(
  id         INTEGER PRIMARY KEY NOT NULL,
  name       TEXT NOT NULL,
  json       TEXT NOT NULL,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0
)''',
    // Hướng dẫn: mục nào đã xem (`level_3`, `tip_snap`...).
    '''
CREATE TABLE tutorial(
  step_id    TEXT PRIMARY KEY NOT NULL,
  seen       INTEGER NOT NULL DEFAULT 0 CHECK (seen IN (0, 1)),
  updated_at INTEGER NOT NULL DEFAULT 0
) WITHOUT ROWID''',
  ]),
  SchemaStep(kBestSolutionSchemaVersion, 'Lưu riêng lời giải kỷ lục', [
    """
CREATE TABLE best_solutions(
  level_id   INTEGER PRIMARY KEY NOT NULL REFERENCES level_progress(level_id) ON DELETE CASCADE,
  beams_json TEXT NOT NULL,
  split_json TEXT,
  beam_count INTEGER NOT NULL CHECK (beam_count > 0),
  updated_at INTEGER NOT NULL
)""",
  ]),
];

/// Phiên bản mới nhất của lược đồ.
int get kSchemaVersion => kSchemaSteps.last.version;

/// Tên các bảng nghiệp vụ (theo thứ tự tài liệu).
const List<String> kTables = [
  'meta',
  'settings',
  'level_progress',
  'play_history',
  'stats',
  'achievements',
  'quests',
  'saved_designs',
  'best_solutions',
  'materials_used',
  'custom_levels',
  'tutorial',
];

/// Các khóa trong bảng `meta`.
const String kMetaLegacyMigrated = 'legacy_prefs_migrated';
const String kMetaCreatedAt = 'created_at';
const String kMetaSampleLoaded = 'sample_profile';
