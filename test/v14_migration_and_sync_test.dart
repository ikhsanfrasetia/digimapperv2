import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/core/network/api_config.dart';
import 'package:geotrack/core/network/central_api_client.dart';
import 'package:geotrack/core/services/user_storage.dart';
import 'package:geotrack/features/auth/data/auth_session_storage.dart';
import 'package:geotrack/features/auth/domain/models/auth_session.dart';
import 'package:geotrack/features/auth/domain/providers/auth_providers.dart';
import 'package:geotrack/features/auth/domain/services/device_identity_service.dart';
import 'package:geotrack/features/auth/domain/services/device_metadata_service.dart';
import 'package:geotrack/features/data_hub/presentation/screens/data_hub_screen.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/map/domain/services/offline_basemap_registry.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/field_marking_photo.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/sync/data/central_sync_engine.dart';
import 'package:geotrack/features/sync/data/media_upload_service.dart';
import 'package:geotrack/features/sync/data/mobile_package_service.dart';
import 'package:geotrack/features/sync/domain/models/sync_models.dart';
import 'package:geotrack/features/sync/domain/providers/sync_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/data/track_database_v14_migration.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'helpers/test_db_helper.dart';

/// Builds a synthetic `tracks.db` matching the exact pre-integration v13 schema
/// populated with survey rows across all 13 tables (no sync columns yet).
Future<void> _createV13SnapshotDatabase(String dbPath, {String? photoPath}) async {
  TestDbHelper.initTestSqflite();
  try {
    await databaseFactory.deleteDatabase(dbPath);
  } catch (_) {}

  final db = await databaseFactory.openDatabase(
    dbPath,
    options: OpenDatabaseOptions(
      version: 13,
      singleInstance: false,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE projects (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            description TEXT,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'active'
          )
        ''');
        await db.execute('''
          CREATE TABLE estates (
            id TEXT PRIMARY KEY,
            project_id TEXT NOT NULL,
            name TEXT NOT NULL,
            code TEXT,
            created_at TEXT NOT NULL,
            FOREIGN KEY (project_id) REFERENCES projects (id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE TABLE afdelings (
            id TEXT PRIMARY KEY,
            estate_id TEXT NOT NULL,
            project_id TEXT NOT NULL,
            name TEXT NOT NULL,
            code TEXT,
            created_at TEXT NOT NULL,
            FOREIGN KEY (estate_id) REFERENCES estates (id) ON DELETE CASCADE,
            FOREIGN KEY (project_id) REFERENCES projects (id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE TABLE blocks (
            id TEXT PRIMARY KEY,
            afdeling_id TEXT NOT NULL,
            estate_id TEXT NOT NULL,
            project_id TEXT NOT NULL,
            name TEXT NOT NULL,
            code TEXT,
            area_feature_id INTEGER,
            planting_year INTEGER,
            variety TEXT,
            area_ha REAL,
            created_at TEXT NOT NULL,
            FOREIGN KEY (afdeling_id) REFERENCES afdelings (id) ON DELETE CASCADE,
            FOREIGN KEY (estate_id) REFERENCES estates (id) ON DELETE CASCADE,
            FOREIGN KEY (project_id) REFERENCES projects (id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE TABLE tracks (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001',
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
            raw_latitude REAL,
            raw_longitude REAL,
            altitude REAL,
            accuracy REAL,
            speed REAL,
            heading REAL,
            is_filtered INTEGER NOT NULL DEFAULT 1,
            is_outlier INTEGER NOT NULL DEFAULT 0,
            timestamp TEXT NOT NULL,
            FOREIGN KEY (track_id) REFERENCES tracks (id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE TABLE track_events (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            track_id INTEGER NOT NULL,
            type TEXT NOT NULL,
            timestamp TEXT NOT NULL,
            latitude REAL,
            longitude REAL,
            FOREIGN KEY (track_id) REFERENCES tracks (id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE TABLE waypoints (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001',
            name TEXT NOT NULL,
            description TEXT,
            category TEXT NOT NULL DEFAULT 'Other',
            latitude REAL NOT NULL,
            longitude REAL NOT NULL,
            altitude REAL,
            accuracy REAL,
            created_at TEXT NOT NULL,
            updated_at TEXT,
            attributes_json TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE field_markings (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001',
            track_id INTEGER,
            title TEXT NOT NULL,
            category TEXT NOT NULL DEFAULT 'Other',
            note TEXT,
            latitude REAL NOT NULL,
            longitude REAL NOT NULL,
            altitude REAL,
            accuracy REAL,
            heading REAL,
            speed REAL,
            created_at TEXT NOT NULL,
            updated_at TEXT,
            attributes_json TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE field_marking_photos (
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
            has_timestamp_overlay INTEGER NOT NULL DEFAULT 1,
            FOREIGN KEY (marking_id) REFERENCES field_markings (id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE TABLE lines (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001',
            name TEXT NOT NULL,
            category TEXT NOT NULL,
            description TEXT,
            points_json TEXT NOT NULL,
            length_meters REAL NOT NULL,
            color_value INTEGER NOT NULL,
            stroke_width REAL NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT,
            attributes_json TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE areas (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001',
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
            updated_at TEXT,
            attributes_json TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE imported_layers (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001',
            name TEXT NOT NULL,
            file_path TEXT NOT NULL,
            format TEXT NOT NULL,
            geometry_type TEXT NOT NULL,
            feature_count INTEGER NOT NULL DEFAULT 0,
            color_value INTEGER NOT NULL,
            is_visible INTEGER NOT NULL DEFAULT 1,
            geojson_json TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');

        const projId = '00000000-0000-0000-0000-000000000001';
        const now = '2026-04-01T08:00:00.000Z';
        await db.insert('projects', {
          'id': projId,
          'name': 'Kebun Sawit Utama',
          'created_at': now,
          'updated_at': now,
          'status': 'active',
        });
        await db.insert('estates', {
          'id': 'est-1',
          'project_id': projId,
          'name': 'Estate A',
          'code': 'EA',
          'created_at': now,
        });
        await db.insert('afdelings', {
          'id': 'afd-1',
          'estate_id': 'est-1',
          'project_id': projId,
          'name': 'Afdeling 1',
          'code': 'AFD1',
          'created_at': now,
        });
        final areaId = await db.insert('areas', {
          'project_id': projId,
          'name': 'Blok A1 Poligon',
          'category': 'Block',
          'description': 'Batas blok tanam',
          'points_json': jsonEncode([
            [101.4, 0.5],
            [101.401, 0.5],
            [101.401, 0.501],
            [101.4, 0.501],
          ]),
          'area_square_meters': 12300.0,
          'perimeter_meters': 444.0,
          'fill_color_value': 0x334CAF50,
          'stroke_color_value': 0xFF4CAF50,
          'stroke_width': 2.0,
          'created_at': now,
        });
        await db.insert('blocks', {
          'id': 'blk-1',
          'afdeling_id': 'afd-1',
          'estate_id': 'est-1',
          'project_id': projId,
          'name': 'Blok A1',
          'code': 'A01',
          'area_feature_id': areaId,
          'created_at': now,
        });
        final trackId = await db.insert('tracks', {
          'project_id': projId,
          'name': 'Jejak Survei Pagi',
          'start_time': now,
          'end_time': '2026-04-01T08:30:00.000Z',
          'distance': 450.5,
          'duration_seconds': 1800,
        });
        await db.insert('track_points', {
          'track_id': trackId,
          'latitude': 0.5001,
          'longitude': 101.4001,
          'altitude': 25.0,
          'accuracy': 4.2,
          'timestamp': now,
        });
        await db.insert('track_points', {
          'track_id': trackId,
          'latitude': 0.5008,
          'longitude': 101.4008,
          'altitude': 26.0,
          'accuracy': 3.8,
          'timestamp': '2026-04-01T08:15:00.000Z',
        });
        await db.insert('track_events', {
          'track_id': trackId,
          'type': 'pause',
          'timestamp': '2026-04-01T08:10:00.000Z',
          'latitude': 0.5004,
          'longitude': 101.4004,
        });
        final wpPhotoFile = photoPath ?? '/tmp/photo_wp_1.png';
        await db.insert('waypoints', {
          'project_id': projId,
          'name': 'Tugu Batas Barat',
          'description': 'Patok beton kondisi baik',
          'category': 'Patok',
          'latitude': 0.5002,
          'longitude': 101.4002,
          'altitude': 24.5,
          'accuracy': 3.5,
          'created_at': now,
          'attributes_json': jsonEncode({
            'kode': 'PTK-01',
            'photos': [
              {
                'file_path': wpPhotoFile,
                'created_at': now,
                'latitude': 0.5002,
                'longitude': 101.4002,
                'has_timestamp_overlay': 1,
              },
            ],
          }),
        });
        final markingId = await db.insert('field_markings', {
          'project_id': projId,
          'track_id': trackId,
          'title': 'Temuan Hama Oryctes',
          'category': 'Hama',
          'note': 'Perlu pengendalian segera',
          'latitude': 0.5005,
          'longitude': 101.4005,
          'created_at': now,
        });
        await db.insert('field_marking_photos', {
          'marking_id': markingId,
          'file_path': photoPath ?? '/tmp/photo_marking_1.png',
          'created_at': now,
          'latitude': 0.5005,
          'longitude': 101.4005,
          'has_timestamp_overlay': 1,
        });
        await db.insert('lines', {
          'project_id': projId,
          'name': 'Jalan Koleksi Utama',
          'category': 'Road',
          'description': 'Lebar 6m',
          'points_json': jsonEncode([
            [101.4, 0.5],
            [101.402, 0.502],
          ]),
          'length_meters': 314.0,
          'color_value': 0xFF2196F3,
          'stroke_width': 3.0,
          'created_at': now,
        });
        await db.insert('imported_layers', {
          'project_id': projId,
          'name': 'Batas HGU',
          'file_path': '/tmp/hgu.geojson',
          'format': 'GeoJSON',
          'geometry_type': 'Polygon',
          'feature_count': 1,
          'color_value': 0xFF9C27B0,
          'is_visible': 1,
          'geojson_json': '{"type":"FeatureCollection","features":[]}',
          'created_at': now,
        });
      },
    ),
  );
  await db.close();
}

Future<AuthSessionStorage> _seededAuthStorage() async {
  final storage = AuthSessionStorage();
  await storage.saveSession(
    AuthSession(
      accessToken: 'jwt-access-token',
      refreshToken: 'jwt-refresh-token',
      user: const AuthUser(
        id: 'central-user-999',
        email: 'surveyor@kebun.id',
        displayName: 'Budi Surveyor',
        emailVerified: true,
        organizationId: 'org-1',
      ),
    ),
  );
  return storage;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const installId = '11111111-2222-4333-8444-555555555555';
  late Directory tempDir;

  setUp(() async {
    TestDbHelper.initTestSqflite();
    DeviceIdentityService.resetForTesting();
    DeviceMetadataService.setTestMetadata(
      const DeviceMetadata(
        platform: 'ANDROID',
        brand: 'Samsung',
        model: 'SM-A546E',
        osVersion: 'Android 14 (API 34)',
        appVersion: '1.0.2+3',
        serialNumber: 'TEST-SERIAL-01',
      ),
    );
    SharedPreferences.setMockInitialValues({
      DeviceIdentityService.prefKey: installId,
    });
    FlutterSecureStorage.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('digimapper_v14_test_');
  });

  tearDown(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  test('Additive v13 -> v14 migration preserves 100% survey data, creates backup, backfills UUIDs & outbox', () async {
    final dbPath = p.join(tempDir.path, 'tracks.db');
    await _createV13SnapshotDatabase(dbPath);

    TrackDatabase.testDatabasePath = dbPath;
    final db = await TrackDatabase.instance.database;

    // 1. Pre-v14 backup file was created inside backup/ subfolder
    final backupDir = Directory(p.join(tempDir.path, 'backup'));
    expect(await backupDir.exists(), isTrue);
    final backups = backupDir
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).startsWith('tracks_v13_pre_v14_'))
        .toList();
    expect(backups.length, 1);

    // 2. Version bumped to latest schema (>= 15, currently 16)
    final verRow = await db.rawQuery('PRAGMA user_version');
    expect(verRow.first.values.first, 16);

    // 3. Zero data lost across all 13 tables
    const tables = [
      'projects',
      'estates',
      'afdelings',
      'blocks',
      'tracks',
      'track_points',
      'track_events',
      'waypoints',
      'field_markings',
      'field_marking_photos',
      'lines',
      'areas',
      'imported_layers',
    ];
    for (final t in tables) {
      final rows = await db.query(t);
      expect(rows, isNotEmpty, reason: 'Table $t must keep synthetic v13 rows');
      for (final r in rows) {
        expect((r['uuid'] ?? '').toString(), isNotEmpty, reason: '$t.uuid missing');
        expect(r['sync_status'], 'pending');
        expect(r['version'], 0);
      }
    }

    // 4. Cross-device UUID FKs populated cleanly
    final tracks = await TrackDatabase.instance.getTracksByProject('00000000-0000-0000-0000-000000000001');
    expect(tracks.length, 1);
    final track = tracks.first;
    final tpRows = await db.query('track_points', where: 'track_id = ?', whereArgs: [track.id]);
    expect(tpRows.length, 2);
    expect(tpRows.first['track_uuid'], track.uuid);
    final teRows = await db.query('track_events', where: 'track_id = ?', whereArgs: [track.id]);
    expect(teRows.length, 1);
    expect(teRows.first['track_uuid'], track.uuid);

    final markings = await TrackDatabase.instance.getFieldMarkingsByProject('00000000-0000-0000-0000-000000000001');
    expect(markings.length, 1);
    expect(markings.first.trackUuid, track.uuid);
    final markingPhotos = await TrackDatabase.instance.getPhotosForMarking(markings.first.id!);
    expect(markingPhotos.length, 1);
    expect(markingPhotos.first.markingUuid, markings.first.uuid);

    // 5. Non-destructive waypoint_photos migration + preserved attributes_json
    final waypoints = await TrackDatabase.instance.getWaypointsByProject('00000000-0000-0000-0000-000000000001');
    expect(waypoints.length, 1);
    expect(waypoints.first.customAttributes['kode'], 'PTK-01');
    expect(waypoints.first.photos.length, 1);
    final wpPhotos = await TrackDatabase.instance.getPhotosForWaypoint(waypoints.first.id!);
    expect(wpPhotos.length, 1);
    expect(wpPhotos.first.waypointUuid, waypoints.first.uuid);

    // 6. Sync outbox seeded for TRACK, WAYPOINT, FIELD_MARKING, LINE, POLYGON
    final outbox = await TrackDatabase.instance.getPendingOutboxItems(limit: 50);
    expect(outbox.map((e) => e.entityKind).toSet(), {
      'TRACK',
      'WAYPOINT',
      'FIELD_MARKING',
      'LINE',
      'POLYGON',
    });

    // 7. Running migration again is idempotent (no duplicate waypoint_photos / outbox)
    await TrackDatabaseV14Migration.apply(db);
    expect((await TrackDatabase.instance.getPhotosForWaypoint(waypoints.first.id!)).length, 1);
    expect((await TrackDatabase.instance.getPendingOutboxItems(limit: 50)).length, 5);

    // 8. Soft-delete vs hard-delete rule:
    // Mark waypoint as synced -> deleteWaypoint soft-deletes & queues DELETE
    await db.update(
      'waypoints',
      {'version': 3, 'sync_status': 'synced'},
      where: 'id = ?',
      whereArgs: [waypoints.first.id],
    );
    await db.delete('sync_outbox', where: 'client_uuid = ?', whereArgs: [waypoints.first.uuid]);
    await TrackDatabase.instance.deleteWaypoint(waypoints.first.id!);
    expect(await TrackDatabase.instance.getWaypointsByProject('00000000-0000-0000-0000-000000000001'), isEmpty);
    final rawDeletedWp = await db.query('waypoints', where: 'id = ?', whereArgs: [waypoints.first.id]);
    expect(rawDeletedWp.length, 1);
    expect(rawDeletedWp.first['deleted_at'], isNotNull);
    final deleteOutbox = await db.query(
      'sync_outbox',
      where: 'client_uuid = ?',
      whereArgs: [waypoints.first.uuid],
    );
    expect(deleteOutbox.single['operation'], 'DELETE');
    expect(deleteOutbox.single['base_version'], 3);
  });

  test('UserStorage.resolveOrMigrateWorkspace migrates Firebase workspace safely & repairs paths without overwriting', () async {
    final baseDir = tempDir.path;
    final usersDir = p.join(baseDir, 'users');
    const legacyUid = 'firebase_uid_old';
    const centralUid = 'central_uuid_new';

    final legacyUserDir = Directory(p.join(usersDir, legacyUid));
    final legacyDbDir = Directory(p.join(legacyUserDir.path, 'db'))..createSync(recursive: true);
    final legacyBasemapDir = Directory(p.join(legacyUserDir.path, 'basemaps'))..createSync(recursive: true);
    final legacyPhotosDir = Directory(p.join(legacyUserDir.path, 'photos'))..createSync(recursive: true);

    final oldPhoto = File(p.join(legacyPhotosDir.path, 'photo_1.png'))..writeAsBytesSync([1, 2, 3, 4]);
    await _createV13SnapshotDatabase(p.join(legacyDbDir.path, 'tracks.db'), photoPath: oldPhoto.path);
    await File(p.join(legacyBasemapDir.path, 'basemap_meta_index.json')).writeAsString(
      jsonEncode([
        {'name': 'Estate', 'filePath': p.join(legacyBasemapDir.path, 'estate.mbtiles')},
      ]),
    );

    final prefs = await SharedPreferences.getInstance();
    await UserStorage.resolveOrMigrateWorkspace(
      centralUid: centralUid,
      legacyUidHint: legacyUid,
      customBaseDir: baseDir,
      customPrefs: prefs,
    );

    final newDbFile = File(p.join(usersDir, centralUid, 'db', 'tracks.db'));
    final newPhotoFile = File(p.join(usersDir, centralUid, 'photos', 'photo_1.png'));
    final newBasemapIdx = File(p.join(usersDir, centralUid, 'basemaps', 'basemap_meta_index.json'));
    expect(await newDbFile.exists(), isTrue);
    expect(await newPhotoFile.exists(), isTrue);
    expect(await newBasemapIdx.readAsString(), contains(centralUid));

    // Verify paths inside SQLite tracks.db were rewritten to centralUid
    final migratedDb = await databaseFactory.openDatabase(
      newDbFile.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final mp = await migratedDb.query('field_marking_photos');
    expect(mp.single['file_path'].toString(), contains(centralUid));
    await migratedDb.close();

    // Verify non-overwrite protection if centralUid already has tracks.db
    final sentinelBytes = await newDbFile.readAsBytes();
    await UserStorage.resolveOrMigrateWorkspace(
      centralUid: centralUid,
      legacyUidHint: legacyUid,
      customBaseDir: baseDir,
      customPrefs: prefs,
    );
    expect(await newDbFile.readAsBytes(), sentinelBytes);
  });

  test('MediaUploadService uploads watermarked photos via presign -> PUT -> confirm', () async {
    final db = await TestDbHelper.setupIsolatedTrackDatabase('media_upload');
    final storage = await _seededAuthStorage();
    final requests = <ApiHttpRequest>[];
    var putCalled = false;

    final apiClient = CentralApiClient(
      configReader: () => const ApiConfig(baseUrl: 'http://server.local:3000/api/v1'),
      sessionStorage: storage,
      installationIdReader: () async => installId,
      transport: (req) async {
        requests.add(req);
        if (req.uri.path.endsWith('/storage/presign-upload')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'object_id': 'obj-photo-1',
              'upload_url': 'http://s3.local:8333/bucket/photo_1.png?sig=abc',
              'headers': {'x-amz-acl': 'private'},
            }),
          );
        }
        if (req.uri.path.endsWith('/storage/objects/obj-photo-1/confirm')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'id': 'obj-photo-1',
              'url': 'https://cdn.local/bucket/photo_1.png',
            }),
          );
        }
        return const ApiHttpResponse(statusCode: 404, body: '{}');
      },
    );

    final photoFile = File(p.join(tempDir.path, 'photo_watermarked.png'));
    final rawBytes = List<int>.generate(128, (i) => i % 256);
    await photoFile.writeAsBytes(rawBytes);
    final expectedSha = sha256.convert(rawBytes).toString();

    final markingId = await db.insertFieldMarking(
      FieldMarking(
        title: 'Buah Busuk',
        latitude: 0.51,
        longitude: 101.41,
        createdAt: DateTime.utc(2026, 4, 1, 9),
      ),
    );
    await db.insertFieldMarkingPhoto(
      FieldMarkingPhoto(
        markingId: markingId,
        filePath: photoFile.path,
        createdAt: DateTime.utc(2026, 4, 1, 9),
        latitude: 0.51,
        longitude: 101.41,
      ),
    );

    final uploader = MediaUploadService(
      apiClient: apiClient,
      db: db,
      putTransport: ({
        required Uri uploadUrl,
        required File file,
        required int fileSize,
        required String mimeType,
        required Map<String, String> headers,
      }) async {
        putCalled = true;
        expect(uploadUrl.host, 's3.local');
        expect(fileSize, rawBytes.length);
        expect(mimeType, 'image/png');
        expect(headers['x-amz-acl'], 'private');
        return 200;
      },
    );

    final count = await uploader.uploadPhotosForFieldMarking(markingId);
    expect(count, 1);
    expect(putCalled, isTrue);
    expect(requests.map((r) => r.uri.path).toList(), [
      '/api/v1/storage/presign-upload',
      '/api/v1/storage/objects/obj-photo-1/confirm',
    ]);

    final presignBody = jsonDecode(requests.first.body!) as Map<String, dynamic>;
    expect(presignBody['checksum_sha256'], expectedSha);
    expect(presignBody['file_size'], rawBytes.length);

    final savedPhotos = await db.getPhotosForMarking(markingId);
    expect(savedPhotos.single.uploadStatus, 'uploaded');
    expect(savedPhotos.single.storageObjectId, 'obj-photo-1');
    expect(savedPhotos.single.remoteUrl, 'https://cdn.local/bucket/photo_1.png');
    expect(savedPhotos.single.checksumSha256, expectedSha);
  });

  test('MediaUploadService compresses oversized photos (>= 300 KB) to JPEG < 300 KB before upload', () async {
    final db = await TestDbHelper.setupIsolatedTrackDatabase('media_upload_compress');
    final storage = await _seededAuthStorage();
    final requests = <ApiHttpRequest>[];
    int? uploadedSize;
    String? uploadedMime;

    // Generate a 900x900 pseudo-random PNG well above 300 KB
    final rng = math.Random(42);
    final image = img.Image(width: 900, height: 900);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        image.setPixelRgb(x, y, rng.nextInt(256), rng.nextInt(256), rng.nextInt(256));
      }
    }
    final largePngBytes = img.encodePng(image);
    expect(largePngBytes.length, greaterThanOrEqualTo(MediaUploadService.maxUploadBytes));

    final photoFile = File(p.join(tempDir.path, 'photo_oversized.png'));
    await photoFile.writeAsBytes(largePngBytes);

    final markingId = await db.insertFieldMarking(
      FieldMarking(
        title: 'Foto Besar',
        latitude: 0.51,
        longitude: 101.41,
        createdAt: DateTime.utc(2026, 4, 1, 9),
      ),
    );
    await db.insertFieldMarkingPhoto(
      FieldMarkingPhoto(
        markingId: markingId,
        filePath: photoFile.path,
        createdAt: DateTime.utc(2026, 4, 1, 9),
        latitude: 0.51,
        longitude: 101.41,
      ),
    );

    final apiClient = CentralApiClient(
      configReader: () => const ApiConfig(baseUrl: 'http://server.local:3000/api/v1'),
      sessionStorage: storage,
      installationIdReader: () async => installId,
      transport: (req) async {
        requests.add(req);
        if (req.uri.path.endsWith('/storage/presign-upload')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'object_id': 'obj-photo-compressed',
              'upload_url': 'http://s3.local:8333/bucket/photo_oversized.jpg?sig=xyz',
            }),
          );
        }
        if (req.uri.path.endsWith('/storage/objects/obj-photo-compressed/confirm')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'id': 'obj-photo-compressed',
              'url': 'https://cdn.local/bucket/photo_oversized.jpg',
            }),
          );
        }
        return const ApiHttpResponse(statusCode: 404, body: '{}');
      },
    );

    final uploader = MediaUploadService(
      apiClient: apiClient,
      db: db,
      putTransport: ({
        required Uri uploadUrl,
        required File file,
        required int fileSize,
        required String mimeType,
        required Map<String, String> headers,
      }) async {
        uploadedSize = fileSize;
        uploadedMime = mimeType;
        expect(fileSize, lessThan(MediaUploadService.maxUploadBytes));
        expect(mimeType, 'image/jpeg');
        return 200;
      },
    );

    final count = await uploader.uploadPhotosForFieldMarking(markingId);
    expect(count, 1);
    expect(uploadedSize, isNotNull);
    expect(uploadedSize!, lessThan(MediaUploadService.maxUploadBytes));
    expect(uploadedMime, 'image/jpeg');

    final presignBody = jsonDecode(requests.first.body!) as Map<String, dynamic>;
    expect(presignBody['file_name'], 'photo_oversized.jpg');
    expect(presignBody['mime_type'], 'image/jpeg');
    expect(presignBody['file_size'], lessThan(MediaUploadService.maxUploadBytes));

    // Original local archive remains untouched
    expect(await photoFile.length(), largePngBytes.length);
  });

  test('MobilePackageService downloads, verifies checksum, extracts ZIP and registers MBTiles + GeoJSON', () async {
    final db = await TestDbHelper.setupIsolatedTrackDatabase('mobile_packages');
    final storage = await _seededAuthStorage();

    // Build a valid minimal MBTiles SQLite file inside tempDir
    final srcMbtilesPath = p.join(tempDir.path, 'kebun_orthophoto.mbtiles');
    final mbDb = await databaseFactory.openDatabase(
      srcMbtilesPath,
      options: OpenDatabaseOptions(
        version: 1,
        singleInstance: false,
        onCreate: (d, _) async {
          await d.execute('CREATE TABLE metadata (name TEXT, value TEXT)');
          await d.execute(
            'CREATE TABLE tiles (zoom_level INTEGER, tile_column INTEGER, tile_row INTEGER, tile_data BLOB)',
          );
          await d.insert('metadata', {'name': 'name', 'value': 'Orthophoto Kebun'});
          await d.insert('metadata', {'name': 'bounds', 'value': '101.4,0.5,101.41,0.51'});
          await d.insert('metadata', {'name': 'minzoom', 'value': '14'});
          await d.insert('metadata', {'name': 'maxzoom', 'value': '17'});
        },
      ),
    );
    await mbDb.close();

    final geojsonBytes = utf8.encode(
      jsonEncode({
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'properties': {'name': 'Blok 1'},
            'geometry': {
              'type': 'Polygon',
              'coordinates': [
                [
                  [101.4, 0.5],
                  [101.402, 0.5],
                  [101.402, 0.502],
                  [101.4, 0.502],
                  [101.4, 0.5],
                ],
              ],
            },
          },
        ],
      }),
    );

    final archive = Archive()
      ..addFile(
        ArchiveFile(
          'basemaps/kebun_orthophoto.mbtiles',
          File(srcMbtilesPath).lengthSync(),
          File(srcMbtilesPath).readAsBytesSync(),
        ),
      )
      ..addFile(
        ArchiveFile('layers/blok_1.geojson', geojsonBytes.length, geojsonBytes),
      );
    final zipBytes = ZipEncoder().encode(archive);
    expect(zipBytes, isNotNull);
    final zipData = zipBytes!;
    final zipSha = sha256.convert(zipData).toString();

    final basemapsDir = p.join(tempDir.path, 'ws_basemaps');
    final layersDir = p.join(tempDir.path, 'ws_imported_layers');
    final packagesDir = p.join(tempDir.path, 'ws_packages');
    final registry = OfflineBasemapRegistry(baseDirectoryPath: basemapsDir);

    final apiClient = CentralApiClient(
      configReader: () => const ApiConfig(baseUrl: 'http://server.local:3000/api/v1'),
      sessionStorage: storage,
      installationIdReader: () async => installId,
      transport: (req) async {
        if (req.uri.path.endsWith('/mobile-packages')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'items': [
                {
                  'id': 'pkg-1',
                  'name': 'Paket Kebun Utara',
                  'package_type': 'BUNDLE',
                  'version': '2026.04',
                  'checksum_sha256': zipSha,
                  'file_size': zipData.length,
                },
              ],
            }),
          );
        }
        if (req.uri.path.endsWith('/mobile-packages/pkg-1/download-url')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'download_url': 'http://s3.local:8333/bucket/pkg-1.zip',
              'checksum_sha256': zipSha,
            }),
          );
        }
        return const ApiHttpResponse(statusCode: 404, body: '{}');
      },
    );

    final service = MobilePackageService(
      apiClient: apiClient,
      db: db,
      basemapRegistry: registry,
      subDirResolver: (name) async {
        if (name == 'basemaps') return basemapsDir;
        if (name == 'imported_layers') return layersDir;
        return packagesDir;
      },
      downloadTransport: ({
        required Uri downloadUrl,
        required File targetFile,
        void Function(int receivedBytes, int totalBytes)? onProgress,
      }) async {
        await targetFile.writeAsBytes(zipData);
        onProgress?.call(zipData.length, zipData.length);
      },
    );

    final available = await service.fetchAvailablePackages();
    expect(available.length, 1);
    final installed = await service.downloadAndInstallPackage(available.single);
    expect(installed.status, 'ready');
    expect(installed.extractedPaths.length, 2);

    final basemaps = await registry.loadAll();
    expect(basemaps.length, 1);
    expect(basemaps.first.filePath, contains('kebun_orthophoto.mbtiles'));

    final layers = await db.getImportedLayersByProject('00000000-0000-0000-0000-000000000001');
    expect(layers.length, 1);
    expect(layers.first.name, 'blok_1');
  });

  test('CentralSyncEngine pushes TRACK/WAYPOINT/FIELD_MARKING/LINE/POLYGON with Idempotency-Key, pulls safely & resolves conflicts', () async {
    final db = await TestDbHelper.setupIsolatedTrackDatabase('sync_engine');
    final storage = await _seededAuthStorage();
    final requests = <ApiHttpRequest>[];
    Map<String, dynamic>? pushBody;

    final photoFile = File(p.join(tempDir.path, 'photo_sync.png'))
      ..writeAsBytesSync([9, 8, 7, 6, 5]);

    final trackId = await db.insertTrack(
      Track(
        name: 'Track Push',
        startTime: DateTime.utc(2026, 4, 2, 7, 0),
        endTime: DateTime.utc(2026, 4, 2, 7, 15),
        distance: 120.0,
        duration: const Duration(minutes: 15),
      ),
    );
    await db.insertPoint(
      TrackPoint(
        trackId: trackId,
        latitude: 0.501,
        longitude: 101.401,
        timestamp: DateTime.utc(2026, 4, 2, 7, 0),
      ),
      trackId,
    );
    await db.insertPoint(
      TrackPoint(
        trackId: trackId,
        latitude: 0.502,
        longitude: 101.402,
        timestamp: DateTime.utc(2026, 4, 2, 7, 15),
      ),
      trackId,
    );
    await db.insertTrackEvent(
      TrackEvent(
        trackId: trackId,
        type: TrackEventType.pause,
        timestamp: DateTime.utc(2026, 4, 2, 7, 5),
      ),
    );
    final wpId = await db.insertWaypoint(
      Waypoint(
        name: 'Waypoint Push',
        category: 'Landmark',
        latitude: 0.501,
        longitude: 101.401,
        createdAt: DateTime.utc(2026, 4, 2, 7, 2),
      ),
    );
    final markingId = await db.insertFieldMarking(
      FieldMarking(
        trackId: trackId,
        title: 'Marking Push',
        category: 'Note',
        latitude: 0.5015,
        longitude: 101.4015,
        createdAt: DateTime.utc(2026, 4, 2, 7, 3),
      ),
    );
    await db.insertFieldMarkingPhoto(
      FieldMarkingPhoto(
        markingId: markingId,
        filePath: photoFile.path,
        createdAt: DateTime.utc(2026, 4, 2, 7, 3),
        latitude: 0.5015,
        longitude: 101.4015,
      ),
    );
    await db.insertLine(
      LineFeature.fromPoints(
        name: 'Line Push',
        category: 'Road',
        points: const [LatLng(0.5, 101.4), LatLng(0.501, 101.401)],
      ),
    );
    await db.insertArea(
      PolygonFeature.fromPoints(
        name: 'Area Push',
        category: 'Block',
        points: const [
          LatLng(0.5, 101.4),
          LatLng(0.501, 101.4),
          LatLng(0.501, 101.401),
        ],
      ),
    );

    final wp = (await db.getWaypointById(wpId))!;
    final wpUuid = wp.uuid!;
    final track = (await db.getTrackById(trackId))!;
    final trackUuid = track.uuid!;
    var serverConflictOpen = true;

    final apiClient = CentralApiClient(
      configReader: () => const ApiConfig(baseUrl: 'http://server.local:3000/api/v1'),
      sessionStorage: storage,
      installationIdReader: () async => installId,
      transport: (req) async {
        requests.add(req);
        final path = req.uri.path;
        if (path.endsWith('/storage/presign-upload')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'object_id': 'obj-sync-photo',
              'upload_url': 'http://s3.local:8333/bucket/sync.png',
            }),
          );
        }
        if (path.endsWith('/storage/objects/obj-sync-photo/confirm')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'id': 'obj-sync-photo',
              'url': 'https://cdn.local/bucket/sync.png',
            }),
          );
        }
        if (path.endsWith('/sync/push')) {
          expect(req.headers['Idempotency-Key'], isNotEmpty);
          expect(req.headers['X-Device-Installation-Id'], installId);
          expect(req.headers['X-Device-Platform'], isNotEmpty);
          expect(req.headers['X-Device-Brand'], isNotEmpty);
          expect(req.headers['X-Device-Model'], isNotEmpty);
          expect(req.headers['X-Device-Os-Version'], isNotEmpty);
          expect(req.headers['X-Device-App-Version'], isNotEmpty);
          expect(req.headers['X-Device-Serial'], isNotEmpty);
          expect(req.headers['X-Device-Serial']!.toLowerCase(), isNot('unknown'));
          pushBody = jsonDecode(req.body!) as Map<String, dynamic>;
          final items = (pushBody!['items'] as List).cast<Map<String, dynamic>>();
          final results = items.map((it) {
            if (it['client_uuid'] == wpUuid) {
              return {
                'operation_id': it['operation_id'],
                'client_uuid': wpUuid,
                'status': 'CONFLICT',
                'server_version': 5,
                'conflict': {
                  'id': 'conf-1',
                  'entity_kind': 'WAYPOINT',
                  'client_uuid': wpUuid,
                  'server_version': 5,
                  'client_version': 0,
                  'reason': 'Diubah oleh pengguna lain di Portal Web',
                  'server_payload': {
                    'name': 'Waypoint Versi Server',
                    'category': 'Patok',
                    'geometry': {
                      'type': 'Point',
                      'coordinates': [101.409, 0.509],
                    },
                  },
                  'client_payload': {'name': 'Waypoint Push'},
                },
              };
            }
            return {
              'operation_id': it['operation_id'],
              'client_uuid': it['client_uuid'],
              'status': 'APPLIED',
              'version': 1,
            };
          }).toList();
          return ApiHttpResponse(statusCode: 200, body: jsonEncode({'results': results}));
        }
        if (path.endsWith('/sync/pull')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'has_more': false,
              'next_since': '2026-04-02T08:00:00.000Z',
              'items': [
                // Dirty/conflicting wpUuid should NOT be silently overwritten without resolution
                {
                  'entity_kind': 'WAYPOINT',
                  'client_uuid': wpUuid,
                  'version': 5,
                  'name': 'Should Be Ignored While Pending',
                  'geometry': {
                    'type': 'Point',
                    'coordinates': [101.9, 0.9],
                  },
                  'updated_at': '2026-04-02T07:59:00.000Z',
                },
                // Clean server entity must be inserted locally
                {
                  'entity_kind': 'WAYPOINT',
                  'client_uuid': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
                  'version': 2,
                  'name': 'Waypoint Dari Server',
                  'category': 'Patok',
                  'geometry': {
                    'type': 'Point',
                    'coordinates': [101.45, 0.55],
                  },
                  'updated_at': '2026-04-02T07:58:00.000Z',
                },
              ],
            }),
          );
        }
        if (path.endsWith('/sync/conflicts')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'conflicts': serverConflictOpen
                  ? [
                      {
                        'id': 'conf-1',
                        'entity_kind': 'WAYPOINT',
                        'client_uuid': wpUuid,
                        'server_version': 5,
                        'client_version': 0,
                        'reason': 'Diubah oleh pengguna lain di Portal Web',
                        'server_payload': {
                          'name': 'Waypoint Versi Server',
                          'category': 'Patok',
                          'geometry': {
                            'type': 'Point',
                            'coordinates': [101.409, 0.509],
                          },
                        },
                        'client_payload': {'name': 'Waypoint Push'},
                        'status': 'OPEN',
                      },
                    ]
                  : const [],
            }),
          );
        }
        if (path.contains('/sync/conflicts/') && path.endsWith('/resolve')) {
          serverConflictOpen = false;
          return ApiHttpResponse(statusCode: 200, body: jsonEncode({'ok': true}));
        }
        return const ApiHttpResponse(statusCode: 404, body: '{}');
      },
    );

    final uploader = MediaUploadService(
      apiClient: apiClient,
      db: db,
      putTransport: ({
        required Uri uploadUrl,
        required File file,
        required int fileSize,
        required String mimeType,
        required Map<String, String> headers,
      }) async => 200,
    );

    final engine = CentralSyncEngine(
      apiClient: apiClient,
      mediaUploadService: uploader,
      installationIdResolver: () async => installId,
      db: db,
    );

    final result = await engine.syncNow();
    expect(result.uploadedPhotosCount, 1);
    expect(result.pushedCount, 4); // TRACK, FIELD_MARKING, LINE, POLYGON applied; WAYPOINT conflicted
    expect(result.pulledCount, 1); // Only clean server waypoint applied; conflicted wpUuid protected!
    expect(result.conflictCount, 1);

    // Check push payload contract
    expect(pushBody!['device_installation_id'], installId);
    final pushedItems = (pushBody!['items'] as List).cast<Map<String, dynamic>>();
    final pushedTrack = pushedItems.firstWhere((e) => e['entity_kind'] == 'TRACK');
    expect(pushedTrack['client_uuid'], trackUuid);
    expect(pushedTrack['source_srid'], 4326);
    expect(pushedTrack['point_count'], 2);
    expect((pushedTrack['geometry'] as Map)['type'], 'LineString');
    expect(((pushedTrack['attributes_json'] as Map)['track_events'] as List).length, 1);

    final pushedMarking = pushedItems.firstWhere((e) => e['entity_kind'] == 'FIELD_MARKING');
    final markingPhotosMeta = ((pushedMarking['attributes_json'] as Map)['photos'] as List).first as Map;
    expect(markingPhotosMeta['storage_object_id'], 'obj-sync-photo');

    // Track marked synced v1 with syncedAt populated
    final syncedTrack = (await db.getTrackById(trackId))!;
    expect(syncedTrack.syncStatus, 'synced');
    expect(syncedTrack.version, 1);
    expect(syncedTrack.syncedAt, isNotNull);

    // Waypoint marked conflict on entity row as well
    final conflictWp = (await db.getWaypointById(wpId))!;
    expect(conflictWp.syncStatus, 'conflict');

    // Pulled server waypoint inserted locally with syncedAt
    final allWaypoints = await db.getWaypointsByProject('00000000-0000-0000-0000-000000000001');
    final pulledWp = allWaypoints.firstWhere((w) => w.name == 'Waypoint Dari Server');
    expect(pulledWp.syncStatus, 'synced');
    expect(pulledWp.syncedAt, isNotNull);

    // Local update reverts synced item back to pending & clears syncedAt
    await db.updateTrack(syncedTrack.copyWith(name: 'Track Push Edited'));
    final dirtyTrack = (await db.getTrackById(trackId))!;
    expect(dirtyTrack.syncStatus, 'pending');
    expect(dirtyTrack.syncedAt, isNull);
    final reSyncRes = await engine.syncNow();
    expect(reSyncRes.pushedCount, 1);
    final reSyncedTrack = (await db.getTrackById(trackId))!;
    expect(reSyncedTrack.syncStatus, 'synced');
    expect(reSyncedTrack.syncedAt, isNotNull);

    // Resolve conflict KEEP_SERVER
    final conflicts = await engine.getCachedOpenConflicts();
    expect(conflicts.length, 1);
    await engine.resolveConflict(conflicts.single, 'KEEP_SERVER');
    expect(await db.getOpenConflictCount(), 0);
    final resolvedWp = (await db.getWaypointById(wpId))!;
    expect(resolvedWp.name, 'Waypoint Versi Server');
    expect(resolvedWp.version, 5);

    // Soft-delete synced track & push DELETE -> physically cleaned up locally once ACKed
    await db.deleteTrack(trackId);
    expect(await db.getPendingSyncCount(), 1);
    final deleteRes = await engine.syncNow();
    expect(deleteRes.pushedCount, 1);
    final sqfliteDb = await db.database;
    final leftTrackRows = await sqfliteDb.query('tracks', where: 'id = ?', whereArgs: [trackId]);
    expect(leftTrackRows, isEmpty);

    // KEEP_CLIENT conflict resolution re-queues local version for next push
    final rawConflict = SyncConflict(
      id: 'conf-keep-client',
      entityKind: 'WAYPOINT',
      clientUuid: wpUuid,
      serverVersion: 5,
      clientVersion: 5,
      createdAt: DateTime.utc(2026, 4, 2, 9),
    );
    await db.upsertConflict(rawConflict);
    await engine.resolveConflict(rawConflict, 'KEEP_CLIENT');
    expect(await db.getOpenConflictCount(), 0);
  });

  testWidgets('DataHubScreen shows Belum sync offline and updates all 4 tabs (TITIK, GARIS, AREA, TRACK) to Sync · <time> after Sync Sekarang without overflow', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    late AuthSessionStorage storage;
    await tester.runAsync(() async {
      final db = await TestDbHelper.setupIsolatedTrackDatabase('data_hub_sync_badges');
      storage = await _seededAuthStorage();

      await db.insertFieldMarking(
        FieldMarking(
          title: 'Marking Offline',
          category: 'Plant',
          latitude: 0.511,
          longitude: 101.411,
          createdAt: DateTime.utc(2026, 4, 3, 8),
        ),
      );
      await db.insertWaypoint(
        Waypoint(
          name: 'Waypoint Offline',
          category: 'Landmark',
          latitude: 0.512,
          longitude: 101.412,
          createdAt: DateTime.utc(2026, 4, 3, 8, 5),
        ),
      );
      await db.insertLine(
        LineFeature.fromPoints(
          name: 'Garis Offline',
          category: 'Road',
          points: const [LatLng(0.51, 101.41), LatLng(0.515, 101.415)],
        ),
      );
      await db.insertArea(
        PolygonFeature.fromPoints(
          name: 'Area Offline',
          category: 'Block',
          points: const [
            LatLng(0.51, 101.41),
            LatLng(0.512, 101.41),
            LatLng(0.512, 101.412),
          ],
        ),
      );
      final tId = await db.insertTrack(
        Track(
          name: 'Track Offline',
          startTime: DateTime.utc(2026, 4, 3, 8, 10),
          endTime: DateTime.utc(2026, 4, 3, 8, 25),
          distance: 250.0,
          duration: const Duration(minutes: 15),
        ),
      );
      await db.insertPoint(
        TrackPoint(
          trackId: tId,
          latitude: 0.51,
          longitude: 101.41,
          timestamp: DateTime.utc(2026, 4, 3, 8, 10),
        ),
        tId,
      );
      await db.insertPoint(
        TrackPoint(
          trackId: tId,
          latitude: 0.512,
          longitude: 101.412,
          timestamp: DateTime.utc(2026, 4, 3, 8, 25),
        ),
        tId,
      );
    });

    final apiClient = CentralApiClient(
      configReader: () => const ApiConfig(baseUrl: 'http://server.local:3000/api/v1'),
      sessionStorage: storage,
      installationIdReader: () async => installId,
      transport: (req) async {
        final path = req.uri.path;
        if (path.endsWith('/sync/push')) {
          final body = jsonDecode(req.body!) as Map<String, dynamic>;
          final items = (body['items'] as List).cast<Map<String, dynamic>>();
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'results': items
                  .map(
                    (it) => {
                      'operation_id': it['operation_id'],
                      'client_uuid': it['client_uuid'],
                      'status': 'APPLIED',
                      'version': 1,
                      'synced_at': '2026-12-06T09:20:00.000Z',
                    },
                  )
                  .toList(),
            }),
          );
        }
        if (path.endsWith('/sync/pull')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({'has_more': false, 'items': []}),
          );
        }
        if (path.endsWith('/sync/conflicts')) {
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({'conflicts': []}),
          );
        }
        return const ApiHttpResponse(statusCode: 404, body: '{}');
      },
    );

    Future<void> flushDbAndPump([int cycles = 2]) async {
      for (var i = 0; i < cycles; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          centralApiClientProvider.overrideWithValue(apiClient),
          installationIdProvider.overrideWith((ref) async => installId),
        ],
        child: const MaterialApp(home: DataHubScreen()),
      ),
    );
    await flushDbAndPump();

    // 1. Offline items on TITIK show "Belum sync"
    expect(find.text('Marking Offline'), findsOneWidget);
    expect(find.text('Waypoint Offline'), findsOneWidget);
    expect(find.text('Belum sync'), findsNWidgets(2));

    // Check GARIS, AREA, TRACK tabs show "Belum sync" too
    await tester.tap(find.text('GARIS'));
    await flushDbAndPump();
    expect(find.text('Garis Offline'), findsOneWidget);
    expect(find.text('Belum sync'), findsOneWidget);

    await tester.tap(find.text('AREA'));
    await flushDbAndPump();
    expect(find.text('Area Offline'), findsOneWidget);
    expect(find.text('Belum sync'), findsOneWidget);

    await tester.tap(find.text('TRACK'));
    await flushDbAndPump();
    expect(find.text('Track Offline'), findsOneWidget);
    expect(find.text('Belum sync'), findsOneWidget);

    // 2. Tap "Sync Sekarang" -> updates active card badge & all tabs to "Sync · <time>"
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DataHubScreen)),
    );
    await tester.tap(find.text('Sync Sekarang'));
    await tester.pump();
    for (var i = 0; i < 80; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump();
      if (!container.read(syncSummaryProvider).isSyncing) break;
    }
    await flushDbAndPump(2);
    expect(container.read(syncSummaryProvider).lastError, isNull);
    expect(find.textContaining('Sync · '), findsOneWidget);
    expect(find.text('Belum sync'), findsNothing);

    await tester.tap(find.text('TITIK'));
    await flushDbAndPump();
    expect(find.textContaining('Sync · '), findsNWidgets(2));
    expect(find.text('Belum sync'), findsNothing);

    await tester.tap(find.text('GARIS'));
    await flushDbAndPump();
    expect(find.textContaining('Sync · '), findsOneWidget);

    await tester.tap(find.text('AREA'));
    await flushDbAndPump();
    expect(find.textContaining('Sync · '), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => TestDbHelper.cleanupIsolatedTrackDatabase());
  });
}
