import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'helpers/test_db_helper.dart';

void main() {
  setUpAll(() async {
    await TestDbHelper.setupIsolatedTrackDatabase('test_db_helper_test');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  group('P0.1 — TestDbHelper & TrackDatabase Isolation Tests', () {
    test('1. Database initializes, writes, reads, and persists with isolated path', () async {
      final db = TrackDatabase.instance;
      final now = DateTime.now();

      final proj = Project(
        id: 'test-helper-proj-001',
        name: 'Isolated Project 1',
        createdAt: now,
        updatedAt: now,
      );
      await db.insertProject(proj);

      final fetchedProj = await db.getProjectById('test-helper-proj-001');
      expect(fetchedProj, isNotNull);
      expect(fetchedProj!.name, equals('Isolated Project 1'));

      final wp = Waypoint(
        projectId: 'test-helper-proj-001',
        name: 'Test WP 1',
        latitude: 3.58,
        longitude: 98.67,
        createdAt: now,
      );
      final wpId = await db.insertWaypoint(wp);
      expect(wpId, isPositive);

      final fetchedWp = await db.getWaypointById(wpId, projectId: 'test-helper-proj-001');
      expect(fetchedWp, isNotNull);
      expect(fetchedWp!.name, equals('Test WP 1'));
    });

    test('2. Database closes cleanly and reopens on next query', () async {
      final db = TrackDatabase.instance;
      await TrackDatabase.close();

      // Reopening happens automatically on getter
      final projects = await db.getAllProjects();
      expect(projects.any((p) => p.id == 'test-helper-proj-001'), isTrue);
    });

    test('3. ResetForTesting closes and allows setting a fresh isolated database', () async {
      await TrackDatabase.resetForTesting();
      await TestDbHelper.setupIsolatedTrackDatabase('test_db_helper_test_fresh');

      final db = TrackDatabase.instance;
      final projects = await db.getAllProjects();
      // Fresh database only contains the default project
      expect(projects.where((p) => p.id == 'test-helper-proj-001'), isEmpty);
    });
  });
}
