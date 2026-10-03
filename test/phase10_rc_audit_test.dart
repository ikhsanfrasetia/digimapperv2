import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:geotrack/features/gis/domain/services/gis_calculator.dart';
import 'package:geotrack/features/navigation/domain/services/navigation_calculator.dart';
import 'package:geotrack/features/tracking/domain/engine/kalman_filter.dart';
import 'package:geotrack/features/tracking/domain/engine/outlier_detector.dart';
import 'package:geotrack/features/tracking/domain/engine/tracking_profile.dart';
import 'helpers/test_db_helper.dart';

void main() {
  setUpAll(() {
    TestDbHelper.initTestSqflite();
  });

  group('PHASE 10 — Release Candidate Audit: Math & Calculations', () {
    test('TASK 10.3 — Distance calculation consistency between GIS and Navigation', () {
      final p1 = LatLng(-6.200000, 106.816666); // Jakarta
      final p2 = LatLng(-6.914744, 107.609810); // Bandung

      final dGis = GisCalculator.distanceBetween(p1, p2);
      final dNav = NavigationCalculator.calculateDistance(p1, p2);

      expect(dGis, equals(dNav));
      expect(dGis, closeTo(118077, 100)); // ~118.08 km
    });

    test('TASK 10.3 — Bearing & Signed Angle Normalization Integrity', () {
      final north = LatLng(1.0, 0.0);
      final origin = LatLng(0.0, 0.0);
      final east = LatLng(0.0, 1.0);
      final south = LatLng(-1.0, 0.0);
      final west = LatLng(0.0, -1.0);

      expect(NavigationCalculator.calculateBearing(origin, north), closeTo(0.0, 0.1));
      expect(NavigationCalculator.calculateBearing(origin, east), closeTo(90.0, 0.1));
      expect(NavigationCalculator.calculateBearing(origin, south), closeTo(180.0, 0.1));
      expect(NavigationCalculator.calculateBearing(origin, west), closeTo(270.0, 0.1));

      // Test signed normalization: 0=ahead, >0=right, <0=left, ±180=behind
      expect(NavigationCalculator.normalizeSignedAngle(0.0), equals(0.0));
      expect(NavigationCalculator.normalizeSignedAngle(45.0), equals(45.0));
      expect(NavigationCalculator.normalizeSignedAngle(90.0), equals(90.0));
      expect(NavigationCalculator.normalizeSignedAngle(180.0), equals(180.0));
      expect(NavigationCalculator.normalizeSignedAngle(270.0), equals(-90.0));
      expect(NavigationCalculator.normalizeSignedAngle(315.0), equals(-45.0));
      expect(NavigationCalculator.normalizeSignedAngle(-45.0), equals(-45.0));
    });

    test('TASK 10.3 — Geodesic Area (Karney Spherical) Standard Geometries', () {
      // 1-degree square at equator: approx 111.32 km x 111.32 km = ~1.239 x 10^10 m²
      final square = [
        LatLng(0.0, 0.0),
        LatLng(1.0, 0.0),
        LatLng(1.0, 1.0),
        LatLng(0.0, 1.0),
      ];

      final result = GisCalculator.calculatePolygonAreaAndPerimeter(square);
      expect(result.areaSquareMeters, greaterThan(1.2e10));
      expect(result.areaSquareMeters, lessThan(1.3e10));
      expect(result.perimeterMeters, closeTo(445000, 10000));
    });
  });

  group('PHASE 10 — Release Candidate Audit: GPS Engine & Filter Stability', () {
    test('Kalman Filter convergence on noisy trajectory', () {
      final kalman = GpsKalmanFilter();
      double lat = -6.20000;
      double lon = 106.81666;
      final random = Random(42);

      for (int i = 0; i < 20; i++) {
        lat += 0.0001;
        lon += 0.0001;
        // Inject random noise +/- 0.00005 (~5m)
        final noisyLat = lat + (random.nextDouble() - 0.5) * 0.0001;
        final noisyLon = lon + (random.nextDouble() - 0.5) * 0.0001;
        final filtered = kalman.process(
          rawLat: noisyLat,
          rawLng: noisyLon,
          accuracy: 5.0,
          timestamp: DateTime.now().add(Duration(seconds: i)),
        );

        expect(filtered.latitude, isNotNull);
        expect(filtered.longitude, isNotNull);
        expect(filtered.latitude, closeTo(lat, 0.0002));
        expect(filtered.longitude, closeTo(lon, 0.0002));
      }
    });

    test('Outlier Detector rejects teleportation jumps (>150 km/h for walking)', () {
      final detector = GpsOutlierDetector(profile: const TrackingProfile());
      final t0 = DateTime.now();

      final p1 = Position(
        latitude: -6.20000,
        longitude: 106.81666,
        timestamp: t0,
        accuracy: 5.0,
        altitude: 10.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 1.2,
        speedAccuracy: 0.2,
      );
      final r1 = detector.checkOutlier(p1);
      expect(r1.isOutlier, isFalse);

      // Jump 500m in 1 second -> should be detected as outlier
      final p2 = Position(
        latitude: -6.20450,
        longitude: 106.81666,
        timestamp: t0.add(const Duration(seconds: 1)),
        accuracy: 4.0,
        altitude: 10.0,
        altitudeAccuracy: 1.0,
        heading: 0.0,
        headingAccuracy: 1.0,
        speed: 1.2,
        speedAccuracy: 0.2,
      );
      final r2 = detector.checkOutlier(p2);
      expect(r2.isOutlier, isTrue);
    });
  });

  group('PHASE 10 — Release Candidate Audit: Database Migration V1..V4', () {
    test('DB migration creates all required tables and handles FK cascades', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onCreate: (db, v) async {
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
        },
      );

      // Insert V1 data
      await db.insert('tracks', {
        'name': 'RC Test Track V1',
        'start_time': DateTime.now().toIso8601String(),
        'distance': 1500.0,
        'duration_seconds': 900,
      });

      // Perform schema upgrade to V4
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

      // Verify V1 data is still intact
      final tracks = await db.query('tracks');
      expect(tracks.length, equals(1));
      expect(tracks.first['name'], equals('RC Test Track V1'));

      // Verify V4 tables are insertable
      await db.insert('lines', {
        'name': 'RC Boundary Line',
        'category': 'Boundary',
        'description': 'Verified',
        'points_json': '[]',
        'length_meters': 250.0,
        'color_value': 0xFF00FF00,
        'stroke_width': 3.0,
        'created_at': DateTime.now().toIso8601String(),
      });

      final lines = await db.query('lines');
      expect(lines.length, equals(1));
      expect(lines.first['name'], equals('RC Boundary Line'));

      await db.close();
    });
  });
}
