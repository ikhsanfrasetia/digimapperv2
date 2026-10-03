import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/field_marking_photo.dart';
import 'package:geotrack/core/services/photo_watermark_service.dart';

import 'helpers/test_db_helper.dart';

void main() {
  setUpAll(() {
    TestDbHelper.initTestSqflite();
  });

  group('PHASE 3 — Field Marking Photo Model Tests', () {
    test('FieldMarkingPhoto model correctly serializes to and from Map', () {
      final now = DateTime(2026, 9, 24, 13, 42, 18);
      final photo = FieldMarkingPhoto(
        id: 1,
        markingId: 10,
        filePath: '/data/photos/photo_1.png',
        originalFilePath: '/data/photos/orig_1.jpg',
        createdAt: now,
        latitude: -3.753361,
        longitude: 98.672861,
        altitude: 154.2,
        accuracy: 2.1,
        heading: 45.0,
        speed: 1.2,
        hasTimestampOverlay: true,
      );

      expect(photo.isValidCoordinate, isTrue);
      expect(photo.markingId, 10);

      final map = photo.toMap();
      expect(map['marking_id'], 10);
      expect(map['latitude'], -3.753361);
      expect(map['longitude'], 98.672861);
      expect(map['accuracy'], 2.1);
      expect(map['has_timestamp_overlay'], 1);

      final restored = FieldMarkingPhoto.fromMap(map);
      expect(restored.id, 1);
      expect(restored.markingId, 10);
      expect(restored.filePath, '/data/photos/photo_1.png');
      expect(restored.createdAt, now);
      expect(restored.latitude, -3.753361);
      expect(restored.longitude, 98.672861);
      expect(restored.accuracy, 2.1);
      expect(restored.hasTimestampOverlay, isTrue);
    });

    test('FieldMarkingPhoto validates coordinates properly', () {
      final invalidPhoto = FieldMarkingPhoto(
        markingId: 1,
        filePath: '/path',
        createdAt: DateTime.now(),
        latitude: 105.0, // Invalid latitude
        longitude: 98.0,
      );
      expect(invalidPhoto.isValidCoordinate, isFalse);
    });
  });

  group('PHASE 3 — Photo Watermark & Metadata Formatter Tests', () {
    test('DMS formatting generates correct latitude & longitude strings', () {
      // 3°45'12.1"S
      final latStr = PhotoWatermarkService.formatDmsLatitude(-3.753361);
      expect(latStr.contains('3°'), isTrue);
      expect(latStr.endsWith('S'), isTrue);

      // 98°40'22.3"E
      final lngStr = PhotoWatermarkService.formatDmsLongitude(98.672861);
      expect(lngStr.contains('98°'), isTrue);
      expect(lngStr.endsWith('E'), isTrue);
    });

    test('Timestamp formatting formats as expected', () {
      final dt = DateTime(2026, 9, 24, 13, 42, 18);
      final formatted = PhotoWatermarkService.formatTimestamp(dt);
      expect(formatted, contains('24 Sep 2026'));
      expect(formatted, contains('13:42:18'));
    });

    test('Watermark lines include timestamp, coordinate, accuracy, and altitude', () {
      final dt = DateTime(2026, 9, 24, 13, 42, 18);
      final lines = PhotoWatermarkService.buildWatermarkLines(
        timestamp: dt,
        latitude: -3.753361,
        longitude: 98.672861,
        altitude: 154.2,
        accuracy: 2.1,
      );

      expect(lines.length, 3);
      expect(lines[0], contains('24 Sep 2026'));
      expect(lines[1], contains('3°'));
      expect(lines[1], contains('98°'));
      expect(lines[2], contains('Accuracy ±2.1 m'));
      expect(lines[2], contains('Alt 154.2 m'));
    });
  });

  group('PHASE 3 — Database V3 Migration & Cascade Photo Operations', () {
    late Database db;

    setUp(() async {
      db = await openDatabase(
        inMemoryDatabasePath,
        version: 3,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE tracks (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              project_id TEXT DEFAULT '00000000-0000-0000-0000-000000000001',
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
              project_id TEXT DEFAULT '00000000-0000-0000-0000-000000000001',
              name TEXT NOT NULL,
              description TEXT,
              category TEXT NOT NULL,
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
              project_id TEXT DEFAULT '00000000-0000-0000-0000-000000000001',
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
              attributes_json TEXT,
              FOREIGN KEY (track_id) REFERENCES tracks (id) ON DELETE SET NULL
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
              has_timestamp_overlay INTEGER DEFAULT 1,
              FOREIGN KEY (marking_id) REFERENCES field_markings (id) ON DELETE CASCADE
            )
          ''');
        },
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('Test B & C — Create Field Marking without Photo (Count = 0)', () async {
      final marking = FieldMarking(
        title: 'Tanpa Foto KM 10',
        category: 'Inspection',
        latitude: -3.75,
        longitude: 98.67,
        createdAt: DateTime.now(),
      );

      final markingId = await db.insert('field_markings', marking.toMap());
      expect(markingId, greaterThan(0));

      final photos = await db.query(
        'field_marking_photos',
        where: 'marking_id = ?',
        whereArgs: [markingId],
      );
      expect(photos.length, 0);
    });

    test('Test C & D — Create Field Marking with Multiple Photos (1 Marking, 3 Photos)', () async {
      final marking = FieldMarking(
        title: 'Jalan Rusak KM 12',
        category: 'Damage',
        note: 'Jalan amblas ±20 meter',
        latitude: -3.7533,
        longitude: 98.6728,
        accuracy: 2.1,
        altitude: 120.0,
        createdAt: DateTime.now(),
      );

      final markingId = await db.insert('field_markings', marking.toMap());

      // Insert 3 Photos for this single Field Marking
      for (int i = 1; i <= 3; i++) {
        final photo = FieldMarkingPhoto(
          markingId: markingId,
          filePath: '/storage/marking_$markingId/photo_$i.png',
          originalFilePath: '/storage/marking_$markingId/orig_$i.jpg',
          createdAt: DateTime.now(),
          latitude: -3.7533,
          longitude: 98.6728,
          accuracy: 2.1,
          altitude: 120.0,
        );
        await db.insert('field_marking_photos', photo.toMap());
      }

      final photosResult = await db.query(
        'field_marking_photos',
        where: 'marking_id = ?',
        whereArgs: [markingId],
      );

      expect(photosResult.length, 3);
      final restoredPhotos = photosResult.map((m) => FieldMarkingPhoto.fromMap(m)).toList();
      expect(restoredPhotos.every((p) => p.markingId == markingId), isTrue);
      expect(restoredPhotos.every((p) => p.accuracy == 2.1), isTrue);
    });

    test('Test H — Cascading Delete removes associated photo records when marking is deleted', () async {
      final markingId = await db.insert(
        'field_markings',
        FieldMarking(
          title: 'Marking to Delete',
          category: 'Hazard',
          latitude: -3.5,
          longitude: 98.5,
          createdAt: DateTime.now(),
        ).toMap(),
      );

      await db.insert(
        'field_marking_photos',
        FieldMarkingPhoto(
          markingId: markingId,
          filePath: '/path/p1.png',
          createdAt: DateTime.now(),
          latitude: -3.5,
          longitude: 98.5,
        ).toMap(),
      );

      await db.insert(
        'field_marking_photos',
        FieldMarkingPhoto(
          markingId: markingId,
          filePath: '/path/p2.png',
          createdAt: DateTime.now(),
          latitude: -3.5,
          longitude: 98.5,
        ).toMap(),
      );

      // Verify photos exist
      final beforeCount = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM field_marking_photos WHERE marking_id = ?', [markingId]),
      );
      expect(beforeCount, 2);

      // Delete Field Marking
      await db.delete('field_markings', where: 'id = ?', whereArgs: [markingId]);

      // Verify Photos are automatically cascade deleted in DB
      final afterCount = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM field_marking_photos WHERE marking_id = ?', [markingId]),
      );
      expect(afterCount, 0);
    });

    test('Single photo deletion only deletes targeted photo', () async {
      final markingId = await db.insert(
        'field_markings',
        FieldMarking(
          title: 'Marking Multi',
          category: 'Sample',
          latitude: -3.5,
          longitude: 98.5,
          createdAt: DateTime.now(),
        ).toMap(),
      );

      final p1Id = await db.insert(
        'field_marking_photos',
        FieldMarkingPhoto(
          markingId: markingId,
          filePath: '/path/p1.png',
          createdAt: DateTime.now(),
          latitude: -3.5,
          longitude: 98.5,
        ).toMap(),
      );

      final p2Id = await db.insert(
        'field_marking_photos',
        FieldMarkingPhoto(
          markingId: markingId,
          filePath: '/path/p2.png',
          createdAt: DateTime.now(),
          latitude: -3.5,
          longitude: 98.5,
        ).toMap(),
      );

      // Delete only photo 1
      await db.delete('field_marking_photos', where: 'id = ?', whereArgs: [p1Id]);

      final remaining = await db.query(
        'field_marking_photos',
        where: 'marking_id = ?',
        whereArgs: [markingId],
      );

      expect(remaining.length, 1);
      expect(remaining.first['id'], p2Id);
    });
  });
}
