import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'dart:io';
import 'package:path/path.dart';
import 'package:meta/meta.dart';
import '../../../core/services/user_storage.dart';
import '../domain/models/track.dart';
import '../../markers/domain/models/waypoint.dart';
import '../../markers/domain/models/field_marking.dart';
import '../../markers/domain/models/field_marking_photo.dart';
import '../../gis/domain/models/line_feature.dart';
import '../../gis/domain/models/polygon_feature.dart';
import '../../map/domain/models/imported_map_layer.dart';
import '../../projects/domain/models/project.dart';
import '../../plantation/domain/models/estate.dart';
import '../../plantation/domain/models/afdeling.dart';
import '../../plantation/domain/models/block.dart';

class TrackDatabase {
  static final TrackDatabase instance = TrackDatabase._init();
  static Database? _database;

  /// Optional custom database path or in-memory override for testing.
  @visibleForTesting
  static String? testDatabasePath;

  TrackDatabase._init();

  /// Injects or overrides the database instance for testing.
  @visibleForTesting
  static void setTestDatabase(Database? db) {
    _database = db;
  }

  /// Closes and resets the static database instance (for testing).
  @visibleForTesting
  static Future<void> close() async {
    if (_database != null) {
      if (_database!.isOpen) {
        await _database!.close();
      }
      _database = null;
    }
  }

  /// Closes the connection so the next access opens the database of the
  /// user that is active now (login as another account).
  static Future<void> closeForUserSwitch() => close();

  /// Resets test database override and closes connection.
  @visibleForTesting
  static Future<void> resetForTesting() async {
    await close();
    testDatabasePath = null;
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB(testDatabasePath ?? 'tracks.db');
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
      version: 13,
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
      onConfigure: (db) async {
        if (isShared) await UserStorage.configureDatabase(db);
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );
  }

  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE tracks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        project_id TEXT NOT NULL DEFAULT '${Project.defaultProjectId}',
        name TEXT NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT,
        distance REAL NOT NULL,
        duration_seconds INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE track_points (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        track_id INTEGER NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        altitude REAL,
        accuracy REAL,
        speed REAL,
        timestamp TEXT NOT NULL,
        FOREIGN KEY (track_id) REFERENCES tracks (id) ON DELETE CASCADE
      )
    ''');

    await _createV2Tables(db);
    await _createV3Tables(db);
    await _createV4Tables(db);
    await _createV6Tables(db);
    await _createV10Tables(db);
    await _createV11Tables(db);
    await _createV12Tables(db);
    await _createV13Tables(db);
  }

  /// v13: Jeda / Lanjut moments per track.
  Future _createV13Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS track_events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        track_id INTEGER NOT NULL,
        type TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        latitude REAL,
        longitude REAL,
        FOREIGN KEY (track_id) REFERENCES tracks (id) ON DELETE CASCADE
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_track_events_track ON track_events (track_id)');
  }

  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createV2Tables(db);
    }
    if (oldVersion < 3) {
      await _createV3Tables(db);
    }
    if (oldVersion < 4) {
      await _createV4Tables(db);
    }
    if (oldVersion < 6) {
      await _upgradeToV6(db);
    }
    if (oldVersion < 7) {
      await _upgradeToV7(db);
    }
    if (oldVersion < 8) {
      await _upgradeToV8(db);
    }
    if (oldVersion < 9) {
      await _upgradeToV9(db);
    }
    if (oldVersion < 10) {
      await _upgradeToV10(db);
    }
    if (oldVersion < 11) {
      await _upgradeToV11(db);
    }
    if (oldVersion < 12) {
      await _upgradeToV12(db);
    }
    if (oldVersion < 13) {
      await _createV13Tables(db);
    }
  }

  Future _createV2Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS waypoints (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        description TEXT,
        category TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        altitude REAL,
        accuracy REAL,
        created_at TEXT NOT NULL,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS field_markings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        track_id INTEGER,
        title TEXT NOT NULL,
        category TEXT NOT NULL,
        note TEXT,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        altitude REAL,
        accuracy REAL,
        heading REAL,
        speed REAL,
        created_at TEXT NOT NULL,
        updated_at TEXT,
        FOREIGN KEY (track_id) REFERENCES tracks (id) ON DELETE SET NULL
      )
    ''');
  }

  Future _createV3Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS field_marking_photos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        marking_id INTEGER NOT NULL,
        file_path TEXT NOT NULL,
        original_file_path TEXT,
        created_at TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        altitude REAL,
        accuracy REAL,
        heading REAL,
        speed REAL,
        has_timestamp_overlay INTEGER DEFAULT 1,
        FOREIGN KEY (marking_id) REFERENCES field_markings (id) ON DELETE CASCADE
      )
    ''');
  }

  Future _createV4Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS lines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        description TEXT,
        points_json TEXT NOT NULL,
        length_meters REAL NOT NULL,
        color_value INTEGER NOT NULL,
        stroke_width REAL NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS areas (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        description TEXT,
        points_json TEXT NOT NULL,
        area_square_meters REAL NOT NULL,
        perimeter_meters REAL NOT NULL,
        fill_color_value INTEGER NOT NULL,
        stroke_color_value INTEGER NOT NULL,
        stroke_width REAL NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT
      )
    ''');
  }

  Future _createV6Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS imported_layers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        original_file_name TEXT,
        file_path TEXT NOT NULL,
        file_type TEXT NOT NULL,
        file_size INTEGER,
        color_value INTEGER,
        bounds_min_lat REAL,
        bounds_max_lat REAL,
        bounds_min_lon REAL,
        bounds_max_lon REAL,
        feature_count INTEGER,
        opacity REAL DEFAULT 1.0,
        is_visible INTEGER DEFAULT 1,
        show_attributes INTEGER DEFAULT 1,
        z_index INTEGER DEFAULT 0,
        renderer_type TEXT DEFAULT 'vector',
        page_index INTEGER DEFAULT 0,
        crs TEXT,
        rendered_image_path TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT
      )
    ''');
  }

  Future<void> _upgradeToV6(Database db) async {
    final tableCheck = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='imported_layers'",
    );
    if (tableCheck.isNotEmpty) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS imported_layers_v6 (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          original_file_name TEXT,
          file_path TEXT NOT NULL,
          file_type TEXT NOT NULL,
          file_size INTEGER,
          color_value INTEGER,
          bounds_min_lat REAL,
          bounds_max_lat REAL,
          bounds_min_lon REAL,
          bounds_max_lon REAL,
          feature_count INTEGER,
          opacity REAL DEFAULT 1.0,
          is_visible INTEGER DEFAULT 1,
          show_attributes INTEGER DEFAULT 1,
          z_index INTEGER DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT
        )
      ''');

      final tableInfo = await db.rawQuery("PRAGMA table_info(imported_layers)");
      final colNames = tableInfo.map((c) => c['name']?.toString()).toSet();

      final minLatCol = colNames.contains('bounds_min_lat')
          ? 'bounds_min_lat'
          : (colNames.contains('min_lat') ? 'min_lat' : 'NULL');
      final maxLatCol = colNames.contains('bounds_max_lat')
          ? 'bounds_max_lat'
          : (colNames.contains('max_lat') ? 'max_lat' : 'NULL');
      final minLonCol = colNames.contains('bounds_min_lon')
          ? 'bounds_min_lon'
          : (colNames.contains('min_lon') ? 'min_lon' : 'NULL');
      final maxLonCol = colNames.contains('bounds_max_lon')
          ? 'bounds_max_lon'
          : (colNames.contains('max_lon') ? 'max_lon' : 'NULL');
      final origNameCol = colNames.contains('original_file_name') ? 'original_file_name' : 'name';
      final fileSizeCol = colNames.contains('file_size') ? 'file_size' : 'NULL';
      final colorValCol = colNames.contains('color_value') ? 'color_value' : 'NULL';
      final featCountCol = colNames.contains('feature_count') ? 'feature_count' : 'NULL';
      final opacityCol = colNames.contains('opacity') ? 'opacity' : '1.0';
      final zIndexCol = colNames.contains('z_index') ? 'z_index' : '0';
      final updatedCol = colNames.contains('updated_at') ? 'updated_at' : 'created_at';

      await db.execute('''
        INSERT INTO imported_layers_v6 (
          id, name, original_file_name, file_path, file_type, file_size, color_value,
          bounds_min_lat, bounds_max_lat, bounds_min_lon, bounds_max_lon,
          feature_count, opacity, is_visible, show_attributes, z_index, created_at, updated_at
        )
        SELECT
          id, name, $origNameCol, file_path, file_type, $fileSizeCol, $colorValCol,
          $minLatCol, $maxLatCol, $minLonCol, $maxLonCol,
          $featCountCol, $opacityCol, is_visible, 1, $zIndexCol, created_at, $updatedCol
        FROM imported_layers
      ''');

      await db.execute('DROP TABLE imported_layers');
      await db.execute('ALTER TABLE imported_layers_v6 RENAME TO imported_layers');
    } else {
      await _createV6Tables(db);
    }
  }

  Future<void> _upgradeToV7(Database db) async {
    final tableCheck = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='imported_layers'",
    );
    if (tableCheck.isNotEmpty) {
      final tableInfo = await db.rawQuery("PRAGMA table_info(imported_layers)");
      final colNames = tableInfo.map((c) => c['name']?.toString()).toSet();
      if (!colNames.contains('color_value')) {
        await db.execute('ALTER TABLE imported_layers ADD COLUMN color_value INTEGER');
      }
    } else {
      await _createV6Tables(db);
    }
  }

  Future<void> _upgradeToV8(Database db) async {
    final tableCheck = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='imported_layers'",
    );
    if (tableCheck.isNotEmpty) {
      final tableInfo = await db.rawQuery("PRAGMA table_info(imported_layers)");
      final colNames = tableInfo.map((c) => c['name']?.toString()).toSet();
      if (!colNames.contains('show_attributes')) {
        await db.execute('ALTER TABLE imported_layers ADD COLUMN show_attributes INTEGER DEFAULT 1');
      }
    } else {
      await _createV6Tables(db);
    }
  }

  Future<void> _upgradeToV9(Database db) async {
    final tableCheck = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='imported_layers'",
    );
    if (tableCheck.isNotEmpty) {
      final tableInfo = await db.rawQuery("PRAGMA table_info(imported_layers)");
      final colNames = tableInfo.map((c) => c['name']?.toString()).toSet();
      if (!colNames.contains('renderer_type')) {
        await db.execute("ALTER TABLE imported_layers ADD COLUMN renderer_type TEXT DEFAULT 'vector'");
      }
      if (!colNames.contains('page_index')) {
        await db.execute("ALTER TABLE imported_layers ADD COLUMN page_index INTEGER DEFAULT 0");
      }
      if (!colNames.contains('crs')) {
        await db.execute("ALTER TABLE imported_layers ADD COLUMN crs TEXT");
      }
      if (!colNames.contains('rendered_image_path')) {
        await db.execute("ALTER TABLE imported_layers ADD COLUMN rendered_image_path TEXT");
      }
    } else {
      await _createV6Tables(db);
    }
  }

  Future<void> _createV10Tables(Database db) async {
    await _upgradeToV10(db);
  }

  Future<void> _upgradeToV10(Database db) async {
    // 1. Create projects table if not exists
    await db.execute('''
      CREATE TABLE IF NOT EXISTS projects (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT,
        location_description TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'active',
        last_camera_lat REAL,
        last_camera_lon REAL,
        last_camera_zoom REAL,
        metadata_json TEXT
      )
    ''');

    // 2. Insert Default Project (Idempotent)
    await db.execute('''
      INSERT OR IGNORE INTO projects (
        id, name, description, location_description, created_at, updated_at, status
      ) VALUES (
        '${Project.defaultProjectId}',
        '${Project.defaultProjectName}',
        'Proyek utama berisi data survei sebelum migrasi workspace.',
        'Default Workspace',
        '${DateTime.now().toIso8601String()}',
        '${DateTime.now().toIso8601String()}',
        'active'
      )
    ''');

    // Helper to add project_id column and backfill safely
    Future<void> addProjectIdColumn(String tableName) async {
      final tableCheck = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
        [tableName],
      );
      if (tableCheck.isEmpty) return;

      final tableInfo = await db.rawQuery("PRAGMA table_info($tableName)");
      final colNames = tableInfo.map((c) => c['name']?.toString()).toSet();
      if (!colNames.contains('project_id')) {
        await db.execute("ALTER TABLE $tableName ADD COLUMN project_id TEXT NOT NULL DEFAULT '${Project.defaultProjectId}'");
      }
      // Ensure all rows have default project_id if null or empty
      await db.execute("UPDATE $tableName SET project_id = '${Project.defaultProjectId}' WHERE project_id IS NULL OR project_id = ''");
    }

    // 3. Add project_id column to tables
    await addProjectIdColumn('waypoints');
    await addProjectIdColumn('field_markings');
    await addProjectIdColumn('lines');
    await addProjectIdColumn('areas');
    await addProjectIdColumn('tracks');
    await addProjectIdColumn('imported_layers');

    // 4. Create indexes for project_id
    await db.execute('CREATE INDEX IF NOT EXISTS idx_waypoints_project ON waypoints (project_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_field_markings_project ON field_markings (project_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_lines_project ON lines (project_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_areas_project ON areas (project_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_tracks_project ON tracks (project_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_imported_layers_project ON imported_layers (project_id)');
  }

  Future<void> _createV11Tables(Database db) async {
    await _upgradeToV11(db);
  }

  Future<void> _upgradeToV11(Database db) async {
    Future<void> addAttributesJsonColumn(String tableName) async {
      final tableCheck = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
        [tableName],
      );
      if (tableCheck.isEmpty) return;

      final tableInfo = await db.rawQuery("PRAGMA table_info($tableName)");
      final colNames = tableInfo.map((c) => c['name']?.toString()).toSet();
      if (!colNames.contains('attributes_json')) {
        await db.execute("ALTER TABLE $tableName ADD COLUMN attributes_json TEXT");
      }
    }

    await addAttributesJsonColumn('waypoints');
    await addAttributesJsonColumn('field_markings');
    await addAttributesJsonColumn('lines');
    await addAttributesJsonColumn('areas');
  }

  // ==================== TRACK OPERATIONS ====================

  Future<int> insertTrack(Track track) async {
    final db = await instance.database;
    return await db.insert('tracks', track.toMap());
  }

  Future<int> updateTrack(Track track) async {
    if (track.id == null) return 0;
    final db = await instance.database;
    return await db.update(
      'tracks',
      track.toMap(),
      where: 'id = ?',
      whereArgs: [track.id],
    );
  }

  Future<int> insertPoint(TrackPoint point, int trackId) async {
    final db = await instance.database;
    return await db.insert('track_points', point.toMap(trackId));
  }

  Future<void> insertPointsBatch(List<TrackPoint> points, int trackId) async {
    if (points.isEmpty) return;
    final db = await instance.database;
    final batch = db.batch();
    for (final point in points) {
      batch.insert('track_points', point.toMap(trackId));
    }
    await batch.commit(noResult: true);
  }

  Future<List<Track>> getAllTracks() async {
    final db = await instance.database;
    final result = await db.query('tracks', orderBy: 'start_time DESC');
    return result.map((json) => Track.fromMap(json)).toList();
  }

  Future<List<Track>> getTracksByProject(String projectId) async {
    final db = await instance.database;
    final result = await db.query(
      'tracks',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'start_time DESC',
    );
    return result.map((json) => Track.fromMap(json)).toList();
  }

  Future<Track?> getTrackById(int id, {String? projectId}) async {
    final db = await instance.database;
    final result = await db.query(
      'tracks',
      where: projectId != null ? 'id = ? AND project_id = ?' : 'id = ?',
      whereArgs: projectId != null ? [id, projectId] : [id],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return Track.fromMap(result.first);
  }

  Future<List<TrackPoint>> getPointsForTrack(int trackId) async {
    final db = await instance.database;
    final result = await db.query(
      'track_points',
      where: 'track_id = ?',
      whereArgs: [trackId],
      orderBy: 'timestamp ASC',
    );
    return result.map((json) => TrackPoint.fromMap(json)).toList();
  }

  // ==================== TRACK EVENTS (JEDA / LANJUT) ====================

  Future<int> insertTrackEvent(TrackEvent event) async {
    final db = await instance.database;
    final map = event.toMap()..remove('id');
    return db.insert('track_events', map);
  }

  Future<List<TrackEvent>> getEventsForTrack(int trackId) async {
    final db = await instance.database;
    final rows = await db.query(
      'track_events',
      where: 'track_id = ?',
      whereArgs: [trackId],
      orderBy: 'timestamp ASC',
    );
    return rows.map(TrackEvent.fromMap).toList();
  }

  Future<void> deleteTrack(int id) async {
    final db = await instance.database;
    await db.delete('tracks', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteTrackScoped(int id, String projectId) async {
    final db = await instance.database;
    return await db.delete('tracks', where: 'id = ? AND project_id = ?', whereArgs: [id, projectId]);
  }

  // ==================== WAYPOINT OPERATIONS ====================

  Future<int> insertWaypoint(Waypoint waypoint) async {
    final db = await instance.database;
    return await db.insert('waypoints', waypoint.toMap());
  }

  Future<int> updateWaypoint(Waypoint waypoint) async {
    if (waypoint.id == null) return 0;
    final db = await instance.database;
    return await db.update(
      'waypoints',
      waypoint.toMap(),
      where: 'id = ?',
      whereArgs: [waypoint.id],
    );
  }

  Future<int> updateWaypointScoped(Waypoint waypoint, String projectId) async {
    if (waypoint.id == null) return 0;
    final db = await instance.database;
    return await db.update(
      'waypoints',
      waypoint.toMap(),
      where: 'id = ? AND project_id = ?',
      whereArgs: [waypoint.id, projectId],
    );
  }

  Future<void> deleteWaypoint(int id) async {
    final db = await instance.database;
    try {
      final wp = await getWaypointById(id);
      if (wp != null) {
        _cleanupWaypointPhotos(wp);
      }
    } catch (_) {}
    await db.delete('waypoints', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteWaypointScoped(int id, String projectId) async {
    final db = await instance.database;
    try {
      final wp = await getWaypointById(id, projectId: projectId);
      if (wp != null) {
        _cleanupWaypointPhotos(wp);
      }
    } catch (_) {}
    return await db.delete('waypoints', where: 'id = ? AND project_id = ?', whereArgs: [id, projectId]);
  }

  void _cleanupWaypointPhotos(Waypoint wp) {
    for (final pItem in wp.photos) {
      final filePath = pItem['file_path'] as String?;
      final origPath = pItem['original_file_path'] as String?;
      if (filePath != null) _deletePhysicalFile(filePath);
      if (origPath != null) _deletePhysicalFile(origPath);
    }
  }

  Future<List<Waypoint>> getAllWaypoints() async {
    final db = await instance.database;
    final result = await db.query('waypoints', orderBy: 'created_at DESC');
    return result.map((json) => Waypoint.fromMap(json)).toList();
  }

  Future<List<Waypoint>> getWaypointsByProject(String projectId) async {
    final db = await instance.database;
    final result = await db.query(
      'waypoints',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'created_at DESC',
    );
    return result.map((json) => Waypoint.fromMap(json)).toList();
  }

  Future<Waypoint?> getWaypointById(int id, {String? projectId}) async {
    final db = await instance.database;
    final result = await db.query(
      'waypoints',
      where: projectId != null ? 'id = ? AND project_id = ?' : 'id = ?',
      whereArgs: projectId != null ? [id, projectId] : [id],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return Waypoint.fromMap(result.first);
  }

  Future<List<Waypoint>> getWaypointsByCategory(String category) async {
    final db = await instance.database;
    final result = await db.query(
      'waypoints',
      where: 'category = ?',
      whereArgs: [category],
      orderBy: 'created_at DESC',
    );
    return result.map((json) => Waypoint.fromMap(json)).toList();
  }

  // ==================== FIELD MARKING OPERATIONS ====================

  Future<int> insertFieldMarking(FieldMarking marking) async {
    final db = await instance.database;
    return await db.insert('field_markings', marking.toMap());
  }

  Future<int> updateFieldMarking(FieldMarking marking) async {
    if (marking.id == null) return 0;
    final db = await instance.database;
    return await db.update(
      'field_markings',
      marking.toMap(),
      where: 'id = ?',
      whereArgs: [marking.id],
    );
  }

  Future<int> updateFieldMarkingScoped(FieldMarking marking, String projectId) async {
    if (marking.id == null) return 0;
    final db = await instance.database;
    return await db.update(
      'field_markings',
      marking.toMap(),
      where: 'id = ? AND project_id = ?',
      whereArgs: [marking.id, projectId],
    );
  }

  Future<void> deleteFieldMarking(int id) async {
    final db = await instance.database;
    // Also clean up associated physical photo files safely
    try {
      final photos = await getPhotosForMarking(id);
      for (final p in photos) {
        _deletePhysicalFile(p.filePath);
        if (p.originalFilePath != null) {
          _deletePhysicalFile(p.originalFilePath!);
        }
      }
    } catch (_) {}

    await db.delete('field_markings', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteFieldMarkingScoped(int id, String projectId) async {
    final db = await instance.database;
    final marking = await getFieldMarkingById(id, projectId: projectId);
    if (marking == null) return 0;

    try {
      final photos = await getPhotosForMarking(id);
      for (final p in photos) {
        _deletePhysicalFile(p.filePath);
        if (p.originalFilePath != null) {
          _deletePhysicalFile(p.originalFilePath!);
        }
      }
    } catch (_) {}

    return await db.delete('field_markings', where: 'id = ? AND project_id = ?', whereArgs: [id, projectId]);
  }

  Future<List<FieldMarking>> getAllFieldMarkings() async {
    final db = await instance.database;
    final result = await db.query('field_markings', orderBy: 'created_at DESC');
    return result.map((json) => FieldMarking.fromMap(json)).toList();
  }

  Future<List<FieldMarking>> getFieldMarkingsByProject(String projectId) async {
    final db = await instance.database;
    final result = await db.query(
      'field_markings',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'created_at DESC',
    );
    return result.map((json) => FieldMarking.fromMap(json)).toList();
  }

  Future<FieldMarking?> getFieldMarkingById(int id, {String? projectId}) async {
    final db = await instance.database;
    final result = await db.query(
      'field_markings',
      where: projectId != null ? 'id = ? AND project_id = ?' : 'id = ?',
      whereArgs: projectId != null ? [id, projectId] : [id],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return FieldMarking.fromMap(result.first);
  }

  Future<List<FieldMarking>> getFieldMarkingsForTrack(int trackId) async {
    final db = await instance.database;
    final result = await db.query(
      'field_markings',
      where: 'track_id = ?',
      whereArgs: [trackId],
      orderBy: 'created_at ASC',
    );
    return result.map((json) => FieldMarking.fromMap(json)).toList();
  }

  Future<List<FieldMarking>> getFieldMarkingsByCategory(String category) async {
    final db = await instance.database;
    final result = await db.query(
      'field_markings',
      where: 'category = ?',
      whereArgs: [category],
      orderBy: 'created_at DESC',
    );
    return result.map((json) => FieldMarking.fromMap(json)).toList();
  }

  // ==================== PHOTO OPERATIONS ====================

  Future<int> insertFieldMarkingPhoto(FieldMarkingPhoto photo) async {
    final db = await instance.database;
    return await db.insert('field_marking_photos', photo.toMap());
  }

  Future<List<FieldMarkingPhoto>> getPhotosForMarking(int markingId) async {
    final db = await instance.database;
    final result = await db.query(
      'field_marking_photos',
      where: 'marking_id = ?',
      whereArgs: [markingId],
      orderBy: 'created_at ASC',
    );
    return result.map((json) => FieldMarkingPhoto.fromMap(json)).toList();
  }

  Future<FieldMarkingPhoto?> getPhotoById(int id) async {
    final db = await instance.database;
    final result = await db.query(
      'field_marking_photos',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (result.isNotEmpty) {
      return FieldMarkingPhoto.fromMap(result.first);
    }
    return null;
  }

  Future<void> deleteFieldMarkingPhoto(int id) async {
    final db = await instance.database;
    final photo = await getPhotoById(id);
    if (photo != null) {
      _deletePhysicalFile(photo.filePath);
      if (photo.originalFilePath != null) {
        _deletePhysicalFile(photo.originalFilePath!);
      }
    }
    await db.delete('field_marking_photos', where: 'id = ?', whereArgs: [id]);
  }

  // ==================== LINE FEATURE OPERATIONS (PHASE 7) ====================

  Future<int> insertLine(LineFeature line) async {
    final db = await instance.database;
    return await db.insert('lines', line.toMap());
  }

  Future<int> updateLine(LineFeature line) async {
    if (line.id == null) return 0;
    final db = await instance.database;
    return await db.update(
      'lines',
      line.toMap(),
      where: 'id = ?',
      whereArgs: [line.id],
    );
  }

  Future<int> updateLineScoped(LineFeature line, String projectId) async {
    if (line.id == null) return 0;
    final db = await instance.database;
    return await db.update(
      'lines',
      line.toMap(),
      where: 'id = ? AND project_id = ?',
      whereArgs: [line.id, projectId],
    );
  }

  Future<void> deleteLine(int id) async {
    final db = await instance.database;
    await db.delete('lines', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteLineScoped(int id, String projectId) async {
    final db = await instance.database;
    return await db.delete('lines', where: 'id = ? AND project_id = ?', whereArgs: [id, projectId]);
  }

  Future<List<LineFeature>> getAllLines() async {
    final db = await instance.database;
    final result = await db.query('lines', orderBy: 'created_at DESC');
    return result.map((json) => LineFeature.fromMap(json)).toList();
  }

  Future<List<LineFeature>> getLinesByProject(String projectId) async {
    final db = await instance.database;
    final result = await db.query(
      'lines',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'created_at DESC',
    );
    return result.map((json) => LineFeature.fromMap(json)).toList();
  }

  Future<LineFeature?> getLineById(int id, {String? projectId}) async {
    final db = await instance.database;
    final result = await db.query(
      'lines',
      where: projectId != null ? 'id = ? AND project_id = ?' : 'id = ?',
      whereArgs: projectId != null ? [id, projectId] : [id],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return LineFeature.fromMap(result.first);
  }

  // ==================== POLYGON / AREA OPERATIONS (PHASE 7) ====================

  Future<int> insertArea(PolygonFeature area) async {
    final db = await instance.database;
    return await db.insert('areas', area.toMap());
  }

  Future<int> updateArea(PolygonFeature area) async {
    if (area.id == null) return 0;
    final db = await instance.database;
    return await db.update(
      'areas',
      area.toMap(),
      where: 'id = ?',
      whereArgs: [area.id],
    );
  }

  Future<int> updateAreaScoped(PolygonFeature area, String projectId) async {
    if (area.id == null) return 0;
    final db = await instance.database;
    return await db.update(
      'areas',
      area.toMap(),
      where: 'id = ? AND project_id = ?',
      whereArgs: [area.id, projectId],
    );
  }

  Future<void> deleteArea(int id) async {
    final db = await instance.database;
    await db.delete('areas', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteAreaScoped(int id, String projectId) async {
    final db = await instance.database;
    return await db.delete('areas', where: 'id = ? AND project_id = ?', whereArgs: [id, projectId]);
  }

  Future<List<PolygonFeature>> getAllAreas() async {
    final db = await instance.database;
    final result = await db.query('areas', orderBy: 'created_at DESC');
    return result.map((json) => PolygonFeature.fromMap(json)).toList();
  }

  Future<List<PolygonFeature>> getAreasByProject(String projectId) async {
    final db = await instance.database;
    final result = await db.query(
      'areas',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'created_at DESC',
    );
    return result.map((json) => PolygonFeature.fromMap(json)).toList();
  }

  Future<PolygonFeature?> getAreaById(int id, {String? projectId}) async {
    final db = await instance.database;
    final result = await db.query(
      'areas',
      where: projectId != null ? 'id = ? AND project_id = ?' : 'id = ?',
      whereArgs: projectId != null ? [id, projectId] : [id],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return PolygonFeature.fromMap(result.first);
  }

  // ==================== IMPORTED LAYERS OPERATIONS ====================

  static const List<String> _importedLayerColumns = [
    'id',
    'project_id',
    'name',
    'original_file_name',
    'file_path',
    'file_type',
    'file_size',
    'color_value',
    'bounds_min_lat',
    'bounds_max_lat',
    'bounds_min_lon',
    'bounds_max_lon',
    'feature_count',
    'opacity',
    'is_visible',
    'show_attributes',
    'z_index',
    'renderer_type',
    'page_index',
    'crs',
    'rendered_image_path',
    'created_at',
    'updated_at',
  ];

  Future<int> insertImportedLayer(ImportedMapLayer layer) async {
    final db = await instance.database;
    return await db.insert('imported_layers', layer.toMap());
  }

  Future<int> updateImportedLayer(ImportedMapLayer layer) async {
    if (layer.id == null) return 0;
    final db = await instance.database;
    return await db.update(
      'imported_layers',
      layer.toMap(),
      where: 'id = ?',
      whereArgs: [layer.id],
    );
  }

  Future<void> deleteImportedLayer(int id) async {
    final db = await instance.database;
    await db.delete('imported_layers', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteImportedLayerScoped(int id, String projectId) async {
    final db = await instance.database;
    return await db.delete('imported_layers', where: 'id = ? AND project_id = ?', whereArgs: [id, projectId]);
  }

  Future<List<ImportedMapLayer>> getAllImportedLayers() async {
    final db = await instance.database;
    final result = await db.query(
      'imported_layers',
      columns: _importedLayerColumns,
      orderBy: 'created_at DESC',
    );
    return result.map((json) => ImportedMapLayer.fromMap(json)).toList();
  }

  Future<List<ImportedMapLayer>> getImportedLayersByProject(String projectId) async {
    final db = await instance.database;
    final result = await db.query(
      'imported_layers',
      columns: _importedLayerColumns,
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'z_index ASC, created_at DESC',
    );
    return result.map((json) => ImportedMapLayer.fromMap(json)).toList();
  }

  Future<ImportedMapLayer?> getImportedLayerById(int id) async {
    final db = await instance.database;
    final result = await db.query(
      'imported_layers',
      columns: _importedLayerColumns,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return ImportedMapLayer.fromMap(result.first);
  }

  Future<ImportedMapLayer?> getImportedLayerByIdScoped(int id, String projectId) async {
    final db = await instance.database;
    final result = await db.query(
      'imported_layers',
      columns: _importedLayerColumns,
      where: 'id = ? AND project_id = ?',
      whereArgs: [id, projectId],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return ImportedMapLayer.fromMap(result.first);
  }

  Future<void> updateLayerZIndexes(Map<int, int> idToZIndex) async {
    if (idToZIndex.isEmpty) return;
    final db = await instance.database;
    final batch = db.batch();
    for (final entry in idToZIndex.entries) {
      batch.update(
        'imported_layers',
        {'z_index': entry.value},
        where: 'id = ?',
        whereArgs: [entry.key],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<int> updateImportedLayerName(int id, String newName, String projectId) async {
    final db = await instance.database;
    return await db.update(
      'imported_layers',
      {'name': newName, 'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ? AND project_id = ?',
      whereArgs: [id, projectId],
    );
  }

  // ==================== BULK DELETE OPERATIONS (PHASE 3D) ====================

  Future<int> bulkDeleteWaypoints(List<int> ids, String projectId) async {
    if (ids.isEmpty) return 0;
    final db = await instance.database;
    final placeholders = List.filled(ids.length, '?').join(',');
    return await db.delete(
      'waypoints',
      where: 'id IN ($placeholders) AND project_id = ?',
      whereArgs: [...ids, projectId],
    );
  }

  Future<int> bulkDeleteFieldMarkings(List<int> ids, String projectId) async {
    if (ids.isEmpty) return 0;
    final db = await instance.database;
    final placeholders = List.filled(ids.length, '?').join(',');
    return await db.delete(
      'field_markings',
      where: 'id IN ($placeholders) AND project_id = ?',
      whereArgs: [...ids, projectId],
    );
  }

  Future<int> bulkDeleteLines(List<int> ids, String projectId) async {
    if (ids.isEmpty) return 0;
    final db = await instance.database;
    final placeholders = List.filled(ids.length, '?').join(',');
    return await db.delete(
      'lines',
      where: 'id IN ($placeholders) AND project_id = ?',
      whereArgs: [...ids, projectId],
    );
  }

  Future<int> bulkDeleteAreas(List<int> ids, String projectId) async {
    if (ids.isEmpty) return 0;
    final db = await instance.database;
    final placeholders = List.filled(ids.length, '?').join(',');
    return await db.delete(
      'areas',
      where: 'id IN ($placeholders) AND project_id = ?',
      whereArgs: [...ids, projectId],
    );
  }

  // ==================== PROJECT OPERATIONS (PHASE 2A) ====================

  Future<void> insertProject(Project project) async {
    final db = await instance.database;
    await db.insert('projects', project.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> updateProject(Project project) async {
    final db = await instance.database;
    return await db.update(
      'projects',
      project.toMap(),
      where: 'id = ?',
      whereArgs: [project.id],
    );
  }

  Future<void> deleteProject(String id) async {
    final db = await instance.database;
    await db.delete('projects', where: 'id = ?', whereArgs: [id]);
  }

  Future<Project?> getProjectById(String id) async {
    final db = await instance.database;
    final result = await db.query('projects', where: 'id = ?', whereArgs: [id], limit: 1);
    if (result.isEmpty) return null;
    return Project.fromMap(result.first);
  }

  Future<List<Project>> getAllProjects() async {
    final db = await instance.database;
    final result = await db.query('projects', orderBy: 'created_at DESC');
    return result.map((json) => Project.fromMap(json)).toList();
  }

  Future<Project> getDefaultProject() async {
    final proj = await getProjectById(Project.defaultProjectId);
    if (proj != null) return proj;
    final defaultProj = Project.createDefault();
    await insertProject(defaultProj);
    return defaultProj;
  }

  // ==================== SCHEMA V12: PLANTATION HIERARCHY ====================

  Future<void> _createV12Tables(Database db) async {
    await _upgradeToV12(db);
  }

  Future<void> _upgradeToV12(Database db) async {
    // Estate table — top of plantation hierarchy
    await db.execute('''
      CREATE TABLE IF NOT EXISTS estates (
        id TEXT PRIMARY KEY,
        project_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        metadata_json TEXT,
        FOREIGN KEY (project_id) REFERENCES projects (id) ON DELETE CASCADE
      )
    ''');

    // Afdeling table — mid-level plantation hierarchy
    await db.execute('''
      CREATE TABLE IF NOT EXISTS afdelings (
        id TEXT PRIMARY KEY,
        estate_id TEXT NOT NULL,
        project_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (estate_id) REFERENCES estates (id) ON DELETE CASCADE
      )
    ''');

    // Block table — leaf-level plantation hierarchy
    await db.execute('''
      CREATE TABLE IF NOT EXISTS blocks (
        id TEXT PRIMARY KEY,
        afdeling_id TEXT NOT NULL,
        project_id TEXT NOT NULL,
        code TEXT NOT NULL,
        planting_year INTEGER,
        crop_type TEXT,
        area_feature_id INTEGER,
        area_ha REAL,
        sph_target INTEGER,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        attributes_json TEXT,
        FOREIGN KEY (afdeling_id) REFERENCES afdelings (id) ON DELETE CASCADE
      )
    ''');

    // Project-scoped indexes for efficient queries
    await db.execute('CREATE INDEX IF NOT EXISTS idx_estates_project ON estates (project_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_afdelings_project ON afdelings (project_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_afdelings_estate ON afdelings (estate_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_blocks_project ON blocks (project_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_blocks_afdeling ON blocks (afdeling_id)');
  }

  // ==================== ESTATE OPERATIONS (PHASE 18) ====================

  Future<void> insertEstate(Estate estate) async {
    final db = await instance.database;
    await db.insert('estates', estate.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> updateEstate(Estate estate) async {
    final db = await instance.database;
    return await db.update(
      'estates',
      estate.toMap(),
      where: 'id = ?',
      whereArgs: [estate.id],
    );
  }

  Future<void> deleteEstate(String id) async {
    final db = await instance.database;
    await db.delete('estates', where: 'id = ?', whereArgs: [id]);
  }

  Future<Estate?> getEstateById(String id) async {
    final db = await instance.database;
    final result = await db.query('estates', where: 'id = ?', whereArgs: [id], limit: 1);
    if (result.isEmpty) return null;
    return Estate.fromMap(result.first);
  }

  Future<List<Estate>> getEstatesByProject(String projectId) async {
    final db = await instance.database;
    final result = await db.query(
      'estates',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'created_at ASC',
    );
    return result.map((row) => Estate.fromMap(row)).toList();
  }

  // ==================== AFDELING OPERATIONS (PHASE 18) ====================

  Future<void> insertAfdeling(Afdeling afdeling) async {
    final db = await instance.database;
    await db.insert('afdelings', afdeling.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> updateAfdeling(Afdeling afdeling) async {
    final db = await instance.database;
    return await db.update(
      'afdelings',
      afdeling.toMap(),
      where: 'id = ?',
      whereArgs: [afdeling.id],
    );
  }

  Future<void> deleteAfdeling(String id) async {
    final db = await instance.database;
    await db.delete('afdelings', where: 'id = ?', whereArgs: [id]);
  }

  Future<Afdeling?> getAfdelingById(String id) async {
    final db = await instance.database;
    final result = await db.query('afdelings', where: 'id = ?', whereArgs: [id], limit: 1);
    if (result.isEmpty) return null;
    return Afdeling.fromMap(result.first);
  }

  Future<List<Afdeling>> getAfdelingsByEstate(String estateId) async {
    final db = await instance.database;
    final result = await db.query(
      'afdelings',
      where: 'estate_id = ?',
      whereArgs: [estateId],
      orderBy: 'created_at ASC',
    );
    return result.map((row) => Afdeling.fromMap(row)).toList();
  }

  Future<List<Afdeling>> getAfdelingsByProject(String projectId) async {
    final db = await instance.database;
    final result = await db.query(
      'afdelings',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'created_at ASC',
    );
    return result.map((row) => Afdeling.fromMap(row)).toList();
  }

  // ==================== BLOCK OPERATIONS (PHASE 18) ====================

  Future<void> insertBlock(Block block) async {
    final db = await instance.database;
    await db.insert('blocks', block.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> updateBlock(Block block) async {
    final db = await instance.database;
    return await db.update(
      'blocks',
      block.toMap(),
      where: 'id = ?',
      whereArgs: [block.id],
    );
  }

  Future<void> deleteBlock(String id) async {
    final db = await instance.database;
    await db.delete('blocks', where: 'id = ?', whereArgs: [id]);
  }

  Future<Block?> getBlockById(String id) async {
    final db = await instance.database;
    final result = await db.query('blocks', where: 'id = ?', whereArgs: [id], limit: 1);
    if (result.isEmpty) return null;
    return Block.fromMap(result.first);
  }

  Future<List<Block>> getBlocksByAfdeling(String afdelingId) async {
    final db = await instance.database;
    final result = await db.query(
      'blocks',
      where: 'afdeling_id = ?',
      whereArgs: [afdelingId],
      orderBy: 'code ASC',
    );
    return result.map((row) => Block.fromMap(row)).toList();
  }

  Future<List<Block>> getBlocksByProject(String projectId) async {
    final db = await instance.database;
    final result = await db.query(
      'blocks',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'code ASC',
    );
    return result.map((row) => Block.fromMap(row)).toList();
  }

  void _deletePhysicalFile(String path) {
    try {
      final file = File(path);
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {
      // Safe cleanup ignores file system deletion errors
    }
  }
}
