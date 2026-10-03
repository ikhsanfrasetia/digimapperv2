import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:latlong2/latlong.dart';

import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/data/project_repository.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/projects/domain/services/project_safety_interlock.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/tree_mapping/data/tree_mapping_database.dart';
import 'package:geotrack/features/tree_mapping/data/tree_mapping_repository.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_session.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_record.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_side_classification.dart';
import 'package:geotrack/features/tree_mapping/presentation/providers/tree_mapping_providers.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String projectAId = '2e-project-a-uuid-0001';
  const String projectBId = '2e-project-b-uuid-0002';

  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('phase2e_project_integration');
    await TestDbHelper.setupIsolatedTreeMappingDatabase('phase2e_project_integration');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
    await TestDbHelper.cleanupIsolatedTreeMappingDatabase();
  });

  Future<void> cleanupFixtures() async {
    final trackDb = TrackDatabase.instance;
    final treeDb = TreeMappingDatabase.instance;
    final repo = ProjectRepository();

    try { await treeDb.deleteSession('SESSION-A-COMPLETED'); } catch (_) {}
    try { await treeDb.deleteSession('SESSION-B-ACTIVE'); } catch (_) {}
    try { await trackDb.deleteWaypoint(8801); } catch (_) {}
    try { await trackDb.deleteLine(8802); } catch (_) {}
    try { await trackDb.deleteArea(8803); } catch (_) {}
    try { await repo.deleteProject(projectAId); } catch (_) {}
    try { await repo.deleteProject(projectBId); } catch (_) {}
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({'active_project_id': projectAId});
    final now = DateTime.now();

    await cleanupFixtures();

    final repo = ProjectRepository();

    // Ensure test projects exist in database
    await repo.insertProject(Project(
      id: projectAId,
      name: 'Project 2E Alpha',
      createdAt: now,
      updatedAt: now,
    ));
    await repo.insertProject(Project(
      id: projectBId,
      name: 'Project 2E Beta',
      createdAt: now,
      updatedAt: now,
    ));
  });

  tearDown(() async {
    await cleanupFixtures();
  });

  group('Phase 2E — Mandatory Validation Scenarios', () {
    test('Scenario 1: Project A -> Start Track -> Background/Lifecycle -> Stop (Track retains Project A)', () async {
      final trackDb = TrackDatabase.instance;
      final startTime = DateTime.now();

      // Start track in Project A
      final trackA = Track(
        projectId: projectAId,
        name: 'Track Alpha 1',
        startTime: startTime,
        distance: 0,
        duration: Duration.zero,
      );
      final trackId = await trackDb.insertTrack(trackA);
      expect(trackId, isPositive);

      // Simulate GPS points logging in background
      await trackDb.insertPoint(TrackPoint(
        trackId: trackId,
        latitude: -6.2088,
        longitude: 106.8456,
        timestamp: startTime.add(const Duration(seconds: 1)),
      ), trackId);

      // Simulate pause -> resume lifecycle updates
      final pausedTrack = Track(
        id: trackId,
        projectId: projectAId,
        name: 'Track Alpha 1',
        startTime: startTime,
        distance: 150.0,
        duration: const Duration(minutes: 5),
      );
      await trackDb.updateTrack(pausedTrack);

      // Finalize / Stop track
      final stoppedTrack = Track(
        id: trackId,
        projectId: projectAId,
        name: 'Track Alpha 1',
        startTime: startTime,
        endTime: startTime.add(const Duration(minutes: 10)),
        distance: 350.0,
        duration: const Duration(minutes: 10),
      );
      await trackDb.updateTrack(stoppedTrack);

      // Verify track in database
      final savedTrack = await trackDb.getTrackById(trackId);
      expect(savedTrack, isNotNull);
      expect(savedTrack!.projectId, equals(projectAId));
      expect(savedTrack.distance, equals(350.0));

      // Verify scoped query returns this track for Project A, but empty for Project B
      final tracksA = await trackDb.getTracksByProject(projectAId);
      final tracksB = await trackDb.getTracksByProject(projectBId);
      expect(tracksA.any((t) => t.id == trackId), isTrue);
      expect(tracksB.any((t) => t.id == trackId), isFalse);
    });

    test('Scenario 2: Project A -> Start Track -> Attempt Switch B (Switching BLOCKED by Safety Interlock)', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWithValue(projectAId),
        ],
      );
      addTearDown(container.dispose);

      // Mock active recording tracking state
      container.read(trackingStatsProvider.notifier).state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: 991,
        trackName: 'Active Survey Track',
      );

      final check = ProjectSafetyInterlock.check(container);

      expect(check.isBlocked, isTrue);
      expect(check.activityTitle, contains('Track Aktif'));
      expect(check.reason, contains('Perekaman GPS Track sedang berjalan'));
    });

    test('Scenario 3: Project A -> Start Track -> Service Restart / Background Interruption -> Stop (Preserves Project Context)', () async {
      final trackDb = TrackDatabase.instance;
      final startTime = DateTime.now();

      // Track started under Project A
      final track = Track(
        projectId: projectAId,
        name: 'Track Resilience Test',
        startTime: startTime,
      );
      final trackId = await trackDb.insertTrack(track);

      // Simulate isolate interruption & restart: read track from DB
      final recoveredTrack = await trackDb.getTrackById(trackId);
      expect(recoveredTrack, isNotNull);
      expect(recoveredTrack!.projectId, equals(projectAId));

      // Re-attached tracking stops and updates track
      final finalTrack = recoveredTrack.copyWith(
        endTime: DateTime.now(),
        distance: 500.0,
        duration: const Duration(minutes: 15),
      );
      await trackDb.updateTrack(finalTrack);

      final verified = await trackDb.getTrackById(trackId);
      expect(verified!.projectId, equals(projectAId));
      expect(verified.distance, equals(500.0));
    });

    test('Scenario 4: Project A -> Import Layer -> Switch B -> Import Layer -> Switch A/B (Layer Isolation)', () async {
      final trackDb = TrackDatabase.instance;
      final now = DateTime.now();

      final layerA = ImportedMapLayer(
        projectId: projectAId,
        name: 'Alpha Parcels.geojson',
        filePath: '/data/user/0/app/Alpha_Parcels.geojson',
        fileType: 'geojson',
        rendererType: 'vector',
        featureCount: 15,
        createdAt: now,
      );
      final layerAId = await trackDb.insertImportedLayer(layerA);

      final layerB = ImportedMapLayer(
        projectId: projectBId,
        name: 'Beta Estate.kml',
        filePath: '/data/user/0/app/Beta_Estate.kml',
        fileType: 'kml',
        rendererType: 'vector',
        featureCount: 8,
        createdAt: now,
      );
      final layerBId = await trackDb.insertImportedLayer(layerB);

      // Query Project A
      final layersA = await trackDb.getImportedLayersByProject(projectAId);
      expect(layersA.any((l) => l.id == layerAId), isTrue);
      expect(layersA.any((l) => l.id == layerBId), isFalse);

      // Query Project B
      final layersB = await trackDb.getImportedLayersByProject(projectBId);
      expect(layersB.any((l) => l.id == layerBId), isTrue);
      expect(layersB.any((l) => l.id == layerAId), isFalse);
    });

    test('Scenario 5: Project A -> Start AI -> Attempt Switch B (Switching BLOCKED by Safety Interlock)', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWithValue(projectAId),
        ],
      );
      addTearDown(container.dispose);

      // Set AI session state to active
      container.read(mappingSessionProvider.notifier).state = MappingSessionState(
        status: MappingStatus.active,
        session: TreeMappingSession(
          id: 'SESSION-A-01',
          projectId: projectAId,
          startedAt: DateTime.now(),
          createdAt: DateTime.now(),
        ),
      );

      final check = ProjectSafetyInterlock.check(container);

      expect(check.isBlocked, isTrue);
      expect(check.activityTitle, contains('Sensus AI'));
      expect(check.reason, contains('Sesi sensus dan deteksi AI'));
    });

    test('Scenario 6: Project A -> Complete AI -> Switch B -> Start AI (Session scoped to Project B, Scoped Records)', () async {
      final treeDb = TreeMappingDatabase.instance;
      final repo = TreeMappingRepository(db: treeDb);
      final now = DateTime.now();

      // Session A in Project A
      final sessionA = TreeMappingSession(
        id: 'SESSION-A-COMPLETED',
        projectId: projectAId,
        startedAt: now.subtract(const Duration(minutes: 30)),
        endedAt: now.subtract(const Duration(minutes: 10)),
        status: MappingSessionStatus.finished,
        treeCount: 1,
        createdAt: now,
      );
      await repo.saveSession(sessionA);

      // Add confirmed tree record to Session A
      final treeA = TreeMappingRecord(
        sessionId: 'SESSION-A-COMPLETED',
        trackId: '101',
        side: TreeSide.left,
        latitude: -6.2000,
        longitude: 106.8000,
        accuracy: 1.0,
        deviceLatitude: -6.2000,
        deviceLongitude: 106.8000,
        confidence: 0.95,
        detectionClass: 'palm_base',
        coordinateMethod: 'gnss',
        createdAt: now,
        updatedAt: now,
        status: TreeRecordStatus.confirmed,
        syncStatus: SyncStatus.pending,
        positionSource: 'gnss',
        fixQuality: 'rtk',
        detectionCount: 1,
      );
      await repo.saveConfirmedTree(treeA);

      // Session B in Project B
      final sessionB = TreeMappingSession(
        id: 'SESSION-B-ACTIVE',
        projectId: projectBId,
        startedAt: now,
        status: MappingSessionStatus.active,
        treeCount: 1,
        createdAt: now,
      );
      await repo.saveSession(sessionB);

      // Add confirmed tree record to Session B
      final treeB = TreeMappingRecord(
        sessionId: 'SESSION-B-ACTIVE',
        trackId: '102',
        side: TreeSide.right,
        latitude: -7.1000,
        longitude: 110.2000,
        accuracy: 1.2,
        deviceLatitude: -7.1000,
        deviceLongitude: 110.2000,
        confidence: 0.98,
        detectionClass: 'palm_base',
        coordinateMethod: 'gnss',
        createdAt: now,
        updatedAt: now,
        status: TreeRecordStatus.confirmed,
        syncStatus: SyncStatus.pending,
        positionSource: 'gnss',
        fixQuality: 'rtk',
        detectionCount: 1,
      );
      await repo.saveConfirmedTree(treeB);

      // Verify session scoping
      final sessionsA = await repo.getSessionsByProject(projectAId);
      final sessionsB = await repo.getSessionsByProject(projectBId);
      expect(sessionsA.length, equals(1));
      expect(sessionsA.first.id, equals('SESSION-A-COMPLETED'));
      expect(sessionsB.length, equals(1));
      expect(sessionsB.first.id, equals('SESSION-B-ACTIVE'));

      // Verify confirmed tree scoping per project
      final confirmedA = await repo.getConfirmedRecordsByProject(projectAId);
      final confirmedB = await repo.getConfirmedRecordsByProject(projectBId);
      expect(confirmedA.length, equals(1));
      expect(confirmedA.first.sessionId, equals('SESSION-A-COMPLETED'));
      expect(confirmedB.length, equals(1));
      expect(confirmedB.first.sessionId, equals('SESSION-B-ACTIVE'));
    });

    test('Scenario 7 & 8: Cold Boot & App Restart Recovery with Fallback', () async {
      final repo = ProjectRepository();

      // Case 1: Stored Project B UUID is restored on cold boot
      SharedPreferences.setMockInitialValues({'active_project_id': projectBId});
      final prefs1 = await SharedPreferences.getInstance();
      final storedId1 = prefs1.getString('active_project_id');
      expect(storedId1, equals(projectBId));

      final activeProject1 = await repo.getProjectById(storedId1!);
      expect(activeProject1, isNotNull);
      expect(activeProject1!.name, equals('Project 2E Beta'));

      // Case 2: Stored ID is invalid/corrupted -> fallback safely to default project
      SharedPreferences.setMockInitialValues({'active_project_id': 'corrupted-non-existent-id'});
      final prefs2 = await SharedPreferences.getInstance();
      final storedId2 = prefs2.getString('active_project_id');
      final fallbackProject = await repo.getProjectById(storedId2!) ?? await repo.getDefaultProject();
      expect(fallbackProject, isNotNull);
      expect(fallbackProject.id, equals(Project.defaultProjectId));
    });

    test('Scenario 9: Offline Mode (All Operations Function 100% Locally Without Network)', () async {
      final trackDb = TrackDatabase.instance;
      final now = DateTime.now();

      // 1. Waypoint creation (Offline)
      final wp = Waypoint(
        id: 8801,
        projectId: projectAId,
        name: 'Offline Boundary Post',
        latitude: -6.2100,
        longitude: 106.8500,
        createdAt: now,
      );
      await trackDb.insertWaypoint(wp);

      // 2. Line creation (Offline)
      final line = LineFeature.fromPoints(
        id: 8802,
        projectId: projectAId,
        name: 'Offline Canal',
        category: 'Canal',
        points: const [LatLng(-6.2100, 106.8500), LatLng(-6.2150, 106.8550)],
      );
      await trackDb.insertLine(line);

      // 3. Polygon creation (Offline)
      final area = PolygonFeature.fromPoints(
        id: 8803,
        projectId: projectAId,
        name: 'Offline Block A',
        category: 'Estate Block',
        points: const [
          LatLng(-6.2100, 106.8500),
          LatLng(-6.2150, 106.8500),
          LatLng(-6.2150, 106.8550),
          LatLng(-6.2100, 106.8550),
        ],
      );
      await trackDb.insertArea(area);

      // 4. Query all scoped features (Offline)
      final wps = await trackDb.getWaypointsByProject(projectAId);
      final lines = await trackDb.getLinesByProject(projectAId);
      final areas = await trackDb.getAreasByProject(projectAId);

      expect(wps.any((w) => w.id == 8801), isTrue);
      expect(lines.any((l) => l.id == 8802), isTrue);
      expect(areas.any((a) => a.id == 8803), isTrue);
    });
  });
}
