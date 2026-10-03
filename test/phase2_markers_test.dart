import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/marker_category.dart';
import 'helpers/test_db_helper.dart';

void main() {
  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('phase2_markers');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  group('MarkerCategory Enum Tests', () {
    test('Category matching works case-insensitively with default fallback', () {
      expect(MarkerCategory.fromString('road'), MarkerCategory.road);
      expect(MarkerCategory.fromString('Boundary'), MarkerCategory.boundary);
      expect(MarkerCategory.fromString('PEST'), MarkerCategory.pest);
      expect(MarkerCategory.fromString('unknown_category'), MarkerCategory.other);
      expect(MarkerCategory.fromString(null), MarkerCategory.other);
    });
  });

  group('Waypoint & FieldMarking Models Tests', () {
    test('Waypoint coordinate validation works', () {
      final valid = Waypoint(
        name: 'Patok A',
        latitude: -6.2000,
        longitude: 106.8166,
        createdAt: DateTime.now(),
      );
      expect(valid.isValidCoordinate, isTrue);

      final invalid = Waypoint(
        name: 'Bad Coord',
        latitude: 91.0,
        longitude: 106.8166,
        createdAt: DateTime.now(),
      );
      expect(invalid.isValidCoordinate, isFalse);
    });

    test('FieldMarking coordinate validation and copyWith work', () {
      final mark = FieldMarking(
        title: 'Jalan Rusak',
        category: 'Road',
        note: 'Lubang 2m',
        latitude: 3.5951,
        longitude: 98.6722,
        createdAt: DateTime.now(),
      );
      expect(mark.isValidCoordinate, isTrue);

      final updated = mark.copyWith(note: 'Sudah ditambal');
      expect(updated.note, 'Sudah ditambal');
      expect(updated.title, mark.title);
      expect(updated.latitude, mark.latitude);
    });
  });

  group('Phase 2 Database Operations & Integrity Tests', () {
    test('Insert, query, edit, delete Waypoints', () async {
      final db = TrackDatabase.instance;

      final wp = Waypoint(
        name: 'Pos Utama',
        description: 'Pintu masuk pos perkebunan',
        category: 'Facility',
        latitude: 3.5800,
        longitude: 98.6600,
        altitude: 45.0,
        accuracy: 2.1,
        createdAt: DateTime.now(),
      );

      final wpId = await db.insertWaypoint(wp);
      expect(wpId, isPositive);

      final allWp = await db.getAllWaypoints();
      expect(allWp.any((w) => w.id == wpId && w.name == 'Pos Utama'), isTrue);

      // Query by Category
      final facilityWp = await db.getWaypointsByCategory('Facility');
      expect(facilityWp.any((w) => w.id == wpId), isTrue);

      // Edit
      final toUpdate = wp.copyWith(id: wpId, name: 'Pos Utama Barat');
      await db.updateWaypoint(toUpdate);
      final updatedList = await db.getAllWaypoints();
      final updated = updatedList.firstWhere((w) => w.id == wpId);
      expect(updated.name, 'Pos Utama Barat');

      // Delete
      await db.deleteWaypoint(wpId);
      final afterDelete = await db.getAllWaypoints();
      expect(afterDelete.any((w) => w.id == wpId), isFalse);
    });

    test('Insert FieldMarking with and without trackId', () async {
      final db = TrackDatabase.instance;

      // 1. Create a Track
      final track = Track(
        name: 'Survey Rute Barat',
        startTime: DateTime.now(),
        distance: 1200.0,
        duration: const Duration(minutes: 15),
      );
      final trackId = await db.insertTrack(track);

      // 2. Mark with trackId (Active Tracking Mark)
      final markWithTrack = FieldMarking(
        trackId: trackId,
        title: 'Pohon Tumbang',
        category: 'Damage',
        note: 'Menghalangi parit',
        latitude: 3.5850,
        longitude: 98.6650,
        accuracy: 1.8,
        createdAt: DateTime.now(),
      );
      final markId1 = await db.insertFieldMarking(markWithTrack);
      expect(markId1, isPositive);

      // 3. Mark without trackId (Idle Mark)
      final markIdle = FieldMarking(
        trackId: null,
        title: 'Patok Batas 01',
        category: 'Boundary',
        latitude: 3.5900,
        longitude: 98.6700,
        createdAt: DateTime.now(),
      );
      final markId2 = await db.insertFieldMarking(markIdle);
      expect(markId2, isPositive);

      // 4. Query by Track
      final trackMarks = await db.getFieldMarkingsForTrack(trackId);
      expect(trackMarks.length, 1);
      expect(trackMarks.first.id, markId1);
      expect(trackMarks.first.trackId, trackId);

      // 5. Query by Category
      final boundaryMarks = await db.getFieldMarkingsByCategory('Boundary');
      expect(boundaryMarks.any((m) => m.id == markId2), isTrue);

      // 6. Delete Track -> Verify ON DELETE SET NULL (Marking is preserved with trackId = null)
      await db.deleteTrack(trackId);
      final allMarkings = await db.getAllFieldMarkings();
      final preservedMark = allMarkings.firstWhere((m) => m.id == markId1);
      expect(preservedMark.trackId, isNull); // track_id set to null

      // Cleanup
      await db.deleteFieldMarking(markId1);
      await db.deleteFieldMarking(markId2);
    });
  });
}
