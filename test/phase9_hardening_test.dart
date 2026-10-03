import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:geotrack/features/gis/domain/services/gis_calculator.dart';
import 'package:geotrack/features/navigation/domain/services/navigation_calculator.dart';
import 'package:geotrack/features/navigation/domain/models/navigation_session.dart';
import 'package:geotrack/features/navigation/domain/models/navigation_target.dart';
import 'package:geotrack/features/gis/domain/services/geojson_service.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDbHelper.initTestSqflite();
  });

  group('PHASE 9 — 1. Navigation & GIS Calculation Audit', () {
    test('Consistency between GisCalculator and NavigationCalculator distances', () {
      const p1 = LatLng(3.5951, 98.6722);
      const p2 = LatLng(3.6050, 98.6820);

      final gisDist = GisCalculator.distanceBetween(p1, p2);
      final navDist = NavigationCalculator.calculateDistance(p1, p2);

      // Both must be exactly equal since NavigationCalculator delegates to GisCalculator (SSOT)
      expect(navDist, equals(gisDist));
      expect(gisDist, greaterThan(1400.0));
      expect(gisDist, lessThan(1700.0));
    });

    test('Zero distance identical coordinate handling', () {
      const p = LatLng(3.5951, 98.6722);
      expect(GisCalculator.distanceBetween(p, p), 0.0);
      expect(NavigationCalculator.calculateDistance(p, p), 0.0);
      expect(NavigationCalculator.calculateBearing(p, p), 0.0);
    });
  });

  group('PHASE 9 — 2. Relative Angle Normalization (-180° .. +180°)', () {
    test('Normalizes angles from 0..360 into signed -180..+180 degrees', () {
      // 0° -> Ahead (0°)
      expect(NavigationCalculator.normalizeSignedAngle(0.0), closeTo(0.0, 0.001));

      // 45° -> Right (+45°)
      expect(NavigationCalculator.normalizeSignedAngle(45.0), closeTo(45.0, 0.001));

      // 90° -> Right (+90°)
      expect(NavigationCalculator.normalizeSignedAngle(90.0), closeTo(90.0, 0.001));

      // 180° -> Behind (180°)
      expect(NavigationCalculator.normalizeSignedAngle(180.0), closeTo(180.0, 0.001));

      // 270° -> Left (-90°)
      expect(NavigationCalculator.normalizeSignedAngle(270.0), closeTo(-90.0, 0.001));

      // 315° -> Left (-45°)
      expect(NavigationCalculator.normalizeSignedAngle(315.0), closeTo(-45.0, 0.001));

      // 360° -> 0°
      expect(NavigationCalculator.normalizeSignedAngle(360.0), closeTo(0.0, 0.001));
    });

    test('NavigationSession semantic direction labels', () {
      const target = NavigationTarget(
        id: '1',
        title: 'Test',
        latitude: 1,
        longitude: 1,
        sourceType: NavigationTargetType.coordinate,
      );

      // 0° relative -> Ahead
      final sAhead = NavigationSession(
        status: NavigationStatus.navigating,
        target: target,
        relativeArrowAngleDegrees: 0.0,
      );
      expect(sAhead.relativeDirectionLabel, 'Ahead');

      // 45° relative -> 45° Right
      final sRight = NavigationSession(
        status: NavigationStatus.navigating,
        target: target,
        relativeArrowAngleDegrees: 45.0,
      );
      expect(sRight.relativeDirectionLabel, '45° Right');

      // 315° (or -45°) relative -> 45° Left
      final sLeft = NavigationSession(
        status: NavigationStatus.navigating,
        target: target,
        relativeArrowAngleDegrees: 315.0,
      );
      expect(sLeft.relativeDirectionLabel, '45° Left');

      // 180° relative -> Behind
      final sBehind = NavigationSession(
        status: NavigationStatus.navigating,
        target: target,
        relativeArrowAngleDegrees: 180.0,
      );
      expect(sBehind.relativeDirectionLabel, 'Behind');
    });
  });

  group('PHASE 9 — 11. Database Sequential Migration V1 -> V2 -> V3 -> V4', () {
    test('Simulates complete migration lifecycle without data loss', () async {
      final dbDir = await getDatabasesPath();
      final dbPath = '$dbDir/test_migration_hardening_${DateTime.now().microsecondsSinceEpoch}.db';
      await databaseFactory.deleteDatabase(dbPath);

      // 1. Create DB as Version 1
      var db = await openDatabase(
        dbPath,
        version: 1,
        onCreate: (db, version) async {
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
              timestamp TEXT NOT NULL
            )
          ''');
        },
      );

      // Insert V1 data
      await db.insert('tracks', {
        'name': 'Historical Track V1',
        'start_time': '2026-09-20T08:00:00.000',
        'distance': 1250.0,
        'duration_seconds': 900,
      });
      await db.insert('track_points', {
        'track_id': 1,
        'latitude': 3.5951,
        'longitude': 98.6722,
        'timestamp': '2026-09-20T08:01:00.000',
      });
      await db.close();

      // 2. Upgrade to Version 2 (Waypoints & Field Markings)
      db = await openDatabase(
        dbPath,
        version: 2,
        onUpgrade: (db, oldV, newV) async {
          if (oldV < 2) {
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
                updated_at TEXT
              )
            ''');
          }
        },
      );

      // Insert V2 data
      await db.insert('waypoints', {
        'name': 'Survey Peg #1',
        'category': 'Survey',
        'latitude': 3.5960,
        'longitude': 98.6730,
        'created_at': '2026-09-21T09:00:00.000',
      });
      await db.close();

      // 3. Upgrade to Version 3 (Photos)
      db = await openDatabase(
        dbPath,
        version: 3,
        onUpgrade: (db, oldV, newV) async {
          if (oldV < 3) {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS field_marking_photos (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                marking_id INTEGER NOT NULL,
                file_path TEXT NOT NULL,
                created_at TEXT NOT NULL,
                latitude REAL NOT NULL,
                longitude REAL NOT NULL
              )
            ''');
          }
        },
      );
      await db.close();

      // 4. Upgrade to Version 4 (Lines & Areas)
      db = await openDatabase(
        dbPath,
        version: 4,
        onUpgrade: (db, oldV, newV) async {
          if (oldV < 4) {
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
        },
      );

      // Verify V1 track data still intact
      final tracks = await db.query('tracks');
      expect(tracks.length, 1);
      expect(tracks.first['name'], 'Historical Track V1');

      // Verify V2 waypoint data still intact
      final waypoints = await db.query('waypoints');
      expect(waypoints.length, 1);
      expect(waypoints.first['name'], 'Survey Peg #1');

      // Insert V4 Line & Area
      await db.insert('lines', {
        'name': 'North Boundary Line',
        'category': 'Boundary',
        'points_json': '[[98.67, 3.59], [98.68, 3.60]]',
        'length_meters': 1500.0,
        'color_value': 0xFF2196F3,
        'stroke_width': 3.0,
        'created_at': '2026-09-24T12:00:00.000',
      });

      final lines = await db.query('lines');
      expect(lines.length, 1);
      expect(lines.first['name'], 'North Boundary Line');

      await db.close();
      await databaseFactory.deleteDatabase(dbPath);
    });
  });

  group('PHASE 9 — 15. Crash & Error Resilience Tests', () {
    test('Corrupted / invalid GeoJSON string handling without crash', () {
      expect(
        () => GeoJsonService.parseGeoJson('{"invalid_json": true'),
        throwsA(isA<FormatException>()),
      );

      expect(
        () => GeoJsonService.parseGeoJson('[]'),
        throwsA(isA<FormatException>()),
      );
    });

    test('Empty / Malformed coordinates in GeoJSON gracefully ignored', () {
      const geoJsonWithNullCoords = '''
      {
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": { "name": "Broken Feature" },
            "geometry": null
          },
          {
            "type": "Feature",
            "properties": { "name": "Valid Point" },
            "geometry": { "type": "Point", "coordinates": [98.6722, 3.5951] }
          }
        ]
      }
      ''';

      final result = GeoJsonService.parseGeoJson(geoJsonWithNullCoords);
      expect(result.markers.length, 1);
      expect(result.markers.first.point.latitude, 3.5951);
    });
  });
}
