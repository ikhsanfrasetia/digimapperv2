import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:path/path.dart';
import 'package:meta/meta.dart';
import '../../../core/services/user_storage.dart';
import '../domain/models/tree_mapping_record.dart';
import '../domain/models/tree_mapping_session.dart';

/// Dedicated SQLite database for tree mapping tables.
///
/// Does NOT modify any existing GeoTrack tables (tracks, waypoints, etc.).
class TreeMappingDatabase {
  static final TreeMappingDatabase instance = TreeMappingDatabase._init();
  static Database? _database;

  /// Optional custom database path or in-memory override for testing.
  @visibleForTesting
  static String? testDatabasePath;

  TreeMappingDatabase._init();

  /// Injects or overrides the database instance for testing.
  @visibleForTesting
  static void setTestDatabase(Database? db) {
    _database = db;
  }

  /// Closes and resets the static database instance (for testing).
  @visibleForTesting
  Future<void> close() async {
    if (_database != null) {
      if (_database!.isOpen) {
        await _database!.close();
      }
      _database = null;
    }
  }

  /// Closes the connection so the next access opens the database of the
  /// user that is active now (login as another account).
  static Future<void> closeForUserSwitch() => instance.close();

  /// Resets test database override and closes connection.
  @visibleForTesting
  static Future<void> resetForTesting() async {
    await instance.close();
    testDatabasePath = null;
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB(testDatabasePath ?? 'tree_mapping.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      try {
        if (databaseFactory != databaseFactoryFfi) {
          databaseFactory = databaseFactoryFfi;
        }
      } catch (_) {
        databaseFactory = databaseFactoryFfi;
      }
    }

    final String path;
    if (filePath == inMemoryDatabasePath) {
      path = inMemoryDatabasePath;
    } else if (isAbsolute(filePath)) {
      path = filePath;
    } else {
      // Download/DigiMapper/users/<uid>/db: survives uninstall/reinstall.
      final dbPath = await UserStorage.databaseDirectory();
      path = join(dbPath, filePath);
    }

    final isShared = path != inMemoryDatabasePath && testDatabasePath == null;
    return await openDatabase(
      path,
      version: 2,
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
      onConfigure: (db) async {
        if (isShared) await UserStorage.configureDatabase(db);
      },
    );
  }

  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE tree_mapping_sessions (
        id TEXT PRIMARY KEY,
        project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001',
        started_at TEXT NOT NULL,
        ended_at TEXT,
        status TEXT NOT NULL DEFAULT 'active',
        position_source TEXT NOT NULL DEFAULT 'GNSS',
        tree_count INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE tree_mapping_records (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id TEXT NOT NULL,
        track_id TEXT NOT NULL,
        side TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        altitude REAL,
        accuracy REAL NOT NULL,
        device_latitude REAL NOT NULL,
        device_longitude REAL NOT NULL,
        device_heading REAL,
        estimated_distance REAL,
        estimated_bearing REAL,
        confidence REAL NOT NULL,
        detection_class TEXT NOT NULL,
        coordinate_method TEXT NOT NULL DEFAULT 'CAMERA_RAY_ESTIMATE',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'candidate',
        sync_status TEXT NOT NULL DEFAULT 'pending',
        position_source TEXT NOT NULL DEFAULT 'GNSS',
        fix_quality TEXT NOT NULL DEFAULT 'GPS',
        detection_count INTEGER NOT NULL DEFAULT 1,
        duplicate_of_tree_id TEXT,
        FOREIGN KEY (session_id) REFERENCES tree_mapping_sessions (id)
      )
    ''');

    await db.execute('''
      CREATE TABLE tree_mapping_sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        record_id INTEGER NOT NULL,
        payload_json TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        attempts INTEGER NOT NULL DEFAULT 0,
        last_attempt_at TEXT,
        created_at TEXT NOT NULL,
        FOREIGN KEY (record_id) REFERENCES tree_mapping_records (id) ON DELETE CASCADE
      )
    ''');

    // Index for spatial duplicate queries
    await db.execute('''
      CREATE INDEX idx_tree_records_location ON tree_mapping_records (latitude, longitude)
    ''');

    await db.execute('''
      CREATE INDEX idx_tree_records_session ON tree_mapping_records (session_id)
    ''');

    await db.execute('''
      CREATE INDEX idx_sync_queue_status ON tree_mapping_sync_queue (sync_status)
    ''');

    await db.execute('''
      CREATE INDEX idx_tree_sessions_project ON tree_mapping_sessions (project_id)
    ''');
  }

  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _upgradeToV2(db);
    }
  }

  Future<void> _upgradeToV2(Database db) async {
    final tableCheck = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='tree_mapping_sessions'",
    );
    if (tableCheck.isNotEmpty) {
      final tableInfo = await db.rawQuery("PRAGMA table_info(tree_mapping_sessions)");
      final colNames = tableInfo.map((c) => c['name']?.toString()).toSet();
      if (!colNames.contains('project_id')) {
        await db.execute("ALTER TABLE tree_mapping_sessions ADD COLUMN project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001'");
      }
      await db.execute("UPDATE tree_mapping_sessions SET project_id = '00000000-0000-0000-0000-000000000001' WHERE project_id IS NULL OR project_id = ''");
      await db.execute("CREATE INDEX IF NOT EXISTS idx_tree_sessions_project ON tree_mapping_sessions (project_id)");
    }
  }

  // ==================== SESSION OPERATIONS ====================

  Future<void> insertSession(TreeMappingSession session) async {
    final db = await database;
    await db.insert('tree_mapping_sessions', session.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> updateSession(TreeMappingSession session) async {
    final db = await database;
    await db.update(
      'tree_mapping_sessions',
      session.toMap(),
      where: 'id = ?',
      whereArgs: [session.id],
    );
  }

  Future<TreeMappingSession?> getSession(String id) async {
    final db = await database;
    final rows = await db.query(
      'tree_mapping_sessions',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return TreeMappingSession.fromMap(rows.first);
  }

  Future<List<TreeMappingSession>> getAllSessions() async {
    final db = await database;
    final rows = await db.query('tree_mapping_sessions', orderBy: 'started_at DESC');
    return rows.map((r) => TreeMappingSession.fromMap(r)).toList();
  }

  Future<List<TreeMappingSession>> getSessionsByProject(String projectId) async {
    final db = await database;
    final rows = await db.query(
      'tree_mapping_sessions',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'started_at DESC',
    );
    return rows.map((r) => TreeMappingSession.fromMap(r)).toList();
  }

  Future<TreeMappingSession?> getSessionScoped(String id, String projectId) async {
    final db = await database;
    final rows = await db.query(
      'tree_mapping_sessions',
      where: 'id = ? AND project_id = ?',
      whereArgs: [id, projectId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return TreeMappingSession.fromMap(rows.first);
  }

  Future<void> deleteSession(String sessionId) async {
    final db = await database;
    await db.transaction((txn) async {
      final records = await txn.query(
        'tree_mapping_records',
        columns: ['id'],
        where: 'session_id = ?',
        whereArgs: [sessionId],
      );
      final recordIds = records.map((r) => r['id'] as int).toList();
      if (recordIds.isNotEmpty) {
        final idList = recordIds.join(',');
        await txn.rawDelete(
          'DELETE FROM tree_mapping_sync_queue WHERE record_id IN ($idList)',
        );
      }
      await txn.delete(
        'tree_mapping_records',
        where: 'session_id = ?',
        whereArgs: [sessionId],
      );
      await txn.delete(
        'tree_mapping_sessions',
        where: 'id = ?',
        whereArgs: [sessionId],
      );
    });
  }

  Future<int> deleteSessionScoped(String sessionId, String projectId) async {
    final session = await getSessionScoped(sessionId, projectId);
    if (session == null) return 0;
    await deleteSession(sessionId);
    return 1;
  }

  Future<({int total, int left, int right})> getSessionTreeStats(String sessionId) async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT 
        COUNT(*) as total,
        SUM(CASE WHEN side = 'left' THEN 1 ELSE 0 END) as left_count,
        SUM(CASE WHEN side = 'right' THEN 1 ELSE 0 END) as right_count
      FROM tree_mapping_records
      WHERE session_id = ? AND status = 'confirmed'
    ''', [sessionId]);
    if (result.isEmpty) return (total: 0, left: 0, right: 0);
    return (
      total: (result.first['total'] as int?) ?? 0,
      left: (result.first['left_count'] as int?) ?? 0,
      right: (result.first['right_count'] as int?) ?? 0,
    );
  }

  // ==================== RECORD OPERATIONS ====================

  Future<int> insertRecord(TreeMappingRecord record) async {
    final db = await database;
    return await db.insert('tree_mapping_records', record.toMap());
  }

  Future<void> updateRecord(TreeMappingRecord record) async {
    final db = await database;
    await db.update(
      'tree_mapping_records',
      record.toMap(),
      where: 'id = ?',
      whereArgs: [record.id],
    );
  }

  Future<List<TreeMappingRecord>> getRecordsBySession(String sessionId) async {
    final db = await database;
    final rows = await db.query(
      'tree_mapping_records',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'created_at DESC',
    );
    return rows.map((r) => TreeMappingRecord.fromMap(r)).toList();
  }

  Future<List<TreeMappingRecord>> getConfirmedRecords() async {
    final db = await database;
    final rows = await db.query(
      'tree_mapping_records',
      where: 'status = ?',
      whereArgs: ['confirmed'],
    );
    return rows.map((r) => TreeMappingRecord.fromMap(r)).toList();
  }

  Future<List<TreeMappingRecord>> getConfirmedRecordsByProject(String projectId) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT r.* FROM tree_mapping_records r
      INNER JOIN tree_mapping_sessions s ON r.session_id = s.id
      WHERE r.status = 'confirmed' AND s.project_id = ?
    ''', [projectId]);
    return rows.map((r) => TreeMappingRecord.fromMap(r)).toList();
  }

  Future<int> getTreeCountForSession(String sessionId) async {
    final db = await database;
    final result = await db.rawQuery(
      "SELECT COUNT(*) as cnt FROM tree_mapping_records WHERE session_id = ? AND status = 'confirmed'",
      [sessionId],
    );
    return result.first['cnt'] as int? ?? 0;
  }

  // ==================== SYNC QUEUE OPERATIONS ====================

  Future<void> enqueueSync(int recordId, String payloadJson) async {
    final db = await database;
    await db.insert('tree_mapping_sync_queue', {
      'record_id': recordId,
      'payload_json': payloadJson,
      'sync_status': 'pending',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getPendingSyncItems({int limit = 50}) async {
    final db = await database;
    return await db.query(
      'tree_mapping_sync_queue',
      where: "sync_status = 'pending'",
      orderBy: 'created_at ASC',
      limit: limit,
    );
  }

  Future<void> markSynced(int queueId) async {
    final db = await database;
    await db.update(
      'tree_mapping_sync_queue',
      {'sync_status': 'synced', 'last_attempt_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [queueId],
    );
  }

  Future<void> markSyncFailed(int queueId) async {
    final db = await database;
    await db.rawUpdate(
      "UPDATE tree_mapping_sync_queue SET sync_status = 'pending', attempts = attempts + 1, last_attempt_at = ? WHERE id = ?",
      [DateTime.now().toIso8601String(), queueId],
    );
  }

  Future<({int synced, int pending, int failed})> getSyncStats() async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT 
        SUM(CASE WHEN sync_status = 'synced' THEN 1 ELSE 0 END) as synced,
        SUM(CASE WHEN sync_status = 'pending' THEN 1 ELSE 0 END) as pending,
        SUM(CASE WHEN sync_status = 'failed' THEN 1 ELSE 0 END) as failed
      FROM tree_mapping_sync_queue
    ''');
    if (result.isEmpty) return (synced: 0, pending: 0, failed: 0);
    return (
      synced: (result.first['synced'] as int?) ?? 0,
      pending: (result.first['pending'] as int?) ?? 0,
      failed: (result.first['failed'] as int?) ?? 0,
    );
  }
}
