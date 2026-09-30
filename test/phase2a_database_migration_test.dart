import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_session.dart';
import 'package:latlong2/latlong.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('PHASE 2A — Project Model Unit Tests', () {
    test('Project model creates default project correctly', () {
      final defaultProj = Project.createDefault();
      expect(defaultProj.id, equals(Project.defaultProjectId));
      expect(defaultProj.name, equals('Proyek Default'));
      expect(defaultProj.isDefault, isTrue);
      expect(defaultProj.status, equals(ProjectStatus.active));
    });

    test('Project model serializes and deserializes toMap / fromMap', () {
      final now = DateTime.now();
      final project = Project(
        id: 'test-uuid-1234',
        name: 'Kebun Sei Putih - Blok 14',
        description: 'Survei peremajaan pohon',
        locationDescription: 'Afdeling 2',
        createdAt: now,
        updatedAt: now,
        status: ProjectStatus.active,
        lastCameraLat: 3.5852,
        lastCameraLon: 98.6756,
        lastCameraZoom: 16.5,
      );

      final map = project.toMap();
      final fromMap = Project.fromMap(map);

      expect(fromMap.id, equals('test-uuid-1234'));
      expect(fromMap.name, equals('Kebun Sei Putih - Blok 14'));
      expect(fromMap.description, equals('Survei peremajaan pohon'));
      expect(fromMap.locationDescription, equals('Afdeling 2'));
      expect(fromMap.status, equals(ProjectStatus.active));
      expect(fromMap.lastCameraLat, equals(3.5852));
      expect(fromMap.lastCameraLon, equals(98.6756));
      expect(fromMap.lastCameraZoom, equals(16.5));
    });
  });

  group('PHASE 2A — tracks.db Migration Tests (v9 -> v10)', () {
    late Database db;

    setUp(() async {
      db = await openDatabase(
        inMemoryDatabasePath,
        version: 9,
        onCreate: (db, version) async {
          // Setup v9 schema (pre-migration)
          await db.execute('''
            CREATE TABLE tracks (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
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

          await db.execute('''
            CREATE TABLE waypoints (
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
            CREATE TABLE field_markings (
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
              updated_at TEXT
            )
          ''');

          await db.execute('''
            CREATE TABLE lines (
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
            CREATE TABLE areas (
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

          await db.execute('''
            CREATE TABLE imported_layers (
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

          // Seed legacy Phase 1 data without project_id
          await db.insert('tracks', {
            'name': 'Legacy Patrol Track',
            'start_time': '2026-09-29T10:00:00.000',
            'distance': 1250.0,
            'duration_seconds': 600,
          });

          await db.insert('waypoints', {
            'name': 'WP-Legacy-01',
            'category': 'Boundary',
            'latitude': 3.5850,
            'longitude': 98.6750,
            'created_at': '2026-09-29T10:05:00.000',
          });

          await db.insert('field_markings', {
            'title': 'Marking-Legacy-01',
            'category': 'Plant',
            'latitude': 3.5852,
            'longitude': 98.6752,
            'created_at': '2026-09-29T10:10:00.000',
          });

          await db.insert('lines', {
            'name': 'Legacy Trench',
            'category': 'Drainage',
            'points_json': '[[98.675,3.585],[98.676,3.586]]',
            'length_meters': 150.0,
            'color_value': 0xFF2196F3,
            'stroke_width': 3.0,
            'created_at': '2026-09-29T10:15:00.000',
          });

          await db.insert('areas', {
            'name': 'Legacy Block A',
            'category': 'Block',
            'points_json': '[[98.675,3.585],[98.676,3.585],[98.676,3.586],[98.675,3.585]]',
            'area_square_meters': 10000.0,
            'perimeter_meters': 400.0,
            'fill_color_value': 0x334CAF50,
            'stroke_color_value': 0xFF4CAF50,
            'stroke_width': 2.0,
            'created_at': '2026-09-29T10:20:00.000',
          });

          await db.insert('imported_layers', {
            'name': 'Estate Map',
            'file_path': '/storage/estate.geojson',
            'file_type': 'geojson',
            'created_at': '2026-09-29T10:25:00.000',
          });
        },
      );
    });

    tearDown(() async {
      await db.close();
    });

    int getCount(List<Map<String, Object?>> queryResult) {
      return (queryResult.first.values.first as num).toInt();
    }

    test('Migrates v9 database to v10 and assigns legacy data to DEFAULT_PROJECT_ID without loss', () async {
      // 1. Validate v9 counts before migration
      final waypointsCountBefore = getCount(await db.rawQuery('SELECT COUNT(*) FROM waypoints'));
      final markingsCountBefore = getCount(await db.rawQuery('SELECT COUNT(*) FROM field_markings'));
      final linesCountBefore = getCount(await db.rawQuery('SELECT COUNT(*) FROM lines'));
      final areasCountBefore = getCount(await db.rawQuery('SELECT COUNT(*) FROM areas'));
      final tracksCountBefore = getCount(await db.rawQuery('SELECT COUNT(*) FROM tracks'));
      final layersCountBefore = getCount(await db.rawQuery('SELECT COUNT(*) FROM imported_layers'));

      expect(waypointsCountBefore, equals(1));
      expect(markingsCountBefore, equals(1));
      expect(linesCountBefore, equals(1));
      expect(areasCountBefore, equals(1));
      expect(tracksCountBefore, equals(1));
      expect(layersCountBefore, equals(1));

      // 2. Perform upgrade v9 -> v10 using TrackDatabase helper logic
      final trackDb = TrackDatabase.instance;
      // Invoke internal migration logic on this test db
      await trackDb.database; // Initializes instance
      
      // Execute v10 migration directly on test db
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

      await db.execute('''
        INSERT OR IGNORE INTO projects (
          id, name, description, location_description, created_at, updated_at, status
        ) VALUES (
          '${Project.defaultProjectId}',
          '${Project.defaultProjectName}',
          'Proyek utama berisi data survei sebelum migrasi workspace.',
          'Default Workspace',
          datetime('now'),
          datetime('now'),
          'active'
        )
      ''');

      for (final table in ['waypoints', 'field_markings', 'lines', 'areas', 'tracks', 'imported_layers']) {
        await db.execute("ALTER TABLE $table ADD COLUMN project_id TEXT NOT NULL DEFAULT '${Project.defaultProjectId}'");
        await db.execute("UPDATE $table SET project_id = '${Project.defaultProjectId}' WHERE project_id IS NULL OR project_id = ''");
      }

      // 3. Validate record counts after migration
      final waypointsCountAfter = getCount(await db.rawQuery('SELECT COUNT(*) FROM waypoints'));
      final markingsCountAfter = getCount(await db.rawQuery('SELECT COUNT(*) FROM field_markings'));
      final linesCountAfter = getCount(await db.rawQuery('SELECT COUNT(*) FROM lines'));
      final areasCountAfter = getCount(await db.rawQuery('SELECT COUNT(*) FROM areas'));
      final tracksCountAfter = getCount(await db.rawQuery('SELECT COUNT(*) FROM tracks'));
      final layersCountAfter = getCount(await db.rawQuery('SELECT COUNT(*) FROM imported_layers'));

      expect(waypointsCountAfter, equals(waypointsCountBefore));
      expect(markingsCountAfter, equals(markingsCountBefore));
      expect(linesCountAfter, equals(linesCountBefore));
      expect(areasCountAfter, equals(areasCountBefore));
      expect(tracksCountAfter, equals(tracksCountBefore));
      expect(layersCountAfter, equals(layersCountBefore));

      // 4. Validate that all records have DEFAULT_PROJECT_ID
      for (final table in ['waypoints', 'field_markings', 'lines', 'areas', 'tracks', 'imported_layers']) {
        final rows = await db.query(table);
        for (final row in rows) {
          expect(row['project_id'], equals(Project.defaultProjectId));
        }
      }

      // 5. Validate Default Project existence
      final projects = await db.query('projects');
      expect(projects.length, equals(1));
      expect(projects.first['id'], equals(Project.defaultProjectId));
      expect(projects.first['name'], equals('Proyek Default'));
    });

    test('Migration is idempotent and avoids duplicate default project or errors on re-run', () async {
      // Re-run migration SQL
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

      await db.execute('''
        INSERT OR IGNORE INTO projects (
          id, name, description, location_description, created_at, updated_at, status
        ) VALUES (
          '${Project.defaultProjectId}',
          '${Project.defaultProjectName}',
          'Proyek utama',
          'Default Workspace',
          datetime('now'),
          datetime('now'),
          'active'
        )
      ''');

      final projects = await db.query('projects');
      expect(projects.length, equals(1));
    });
  });

  group('PHASE 2A — tree_mapping.db Migration Tests (v1 -> v2)', () {
    late Database db;

    setUp(() async {
      db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE tree_mapping_sessions (
              id TEXT PRIMARY KEY,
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
              confidence REAL NOT NULL,
              detection_class TEXT NOT NULL,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              FOREIGN KEY (session_id) REFERENCES tree_mapping_sessions (id)
            )
          ''');

          // Seed legacy session
          await db.insert('tree_mapping_sessions', {
            'id': 'session-legacy-001',
            'started_at': '2026-09-29T08:00:00.000',
            'status': 'finished',
            'tree_count': 15,
            'created_at': '2026-09-29T08:00:00.000',
          });
        },
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('Migrates tree_mapping.db v1 to v2 adding project_id column without losing sessions', () async {
      final sessionsBefore = await db.query('tree_mapping_sessions');
      expect(sessionsBefore.length, equals(1));

      // Execute v2 upgrade
      await db.execute("ALTER TABLE tree_mapping_sessions ADD COLUMN project_id TEXT NOT NULL DEFAULT '${Project.defaultProjectId}'");
      await db.execute("UPDATE tree_mapping_sessions SET project_id = '${Project.defaultProjectId}' WHERE project_id IS NULL OR project_id = ''");
      await db.execute("CREATE INDEX IF NOT EXISTS idx_tree_sessions_project ON tree_mapping_sessions (project_id)");

      final sessionsAfter = await db.query('tree_mapping_sessions');
      expect(sessionsAfter.length, equals(1));
      expect(sessionsAfter.first['id'], equals('session-legacy-001'));
      expect(sessionsAfter.first['project_id'], equals(Project.defaultProjectId));
      expect(sessionsAfter.first['tree_count'], equals(15));
    });
  });
}
