import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:latlong2/latlong.dart';

import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/data/project_repository.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/providers/gis_providers.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/map/domain/providers/imported_layers_provider.dart';
import 'package:geotrack/features/tracking/presentation/screens/track_list_screen.dart';
import 'package:geotrack/features/tree_mapping/data/tree_mapping_database.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_session.dart';
import 'package:geotrack/features/tree_mapping/presentation/providers/tree_mapping_providers.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String projectAId = 'project-a-uuid-0001';
  const String projectBId = 'project-b-uuid-0002';

  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('phase2c_project_isolation');
    await TestDbHelper.setupIsolatedTreeMappingDatabase('phase2c_project_isolation');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
    await TestDbHelper.cleanupIsolatedTreeMappingDatabase();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({'active_project_id': projectAId});
    final now = DateTime.now();

    final trackDb = TrackDatabase.instance;
    final treeDb = TreeMappingDatabase.instance;
    final repo = ProjectRepository();

    // Pre-clean fixture IDs
    for (final id in [7101, 7102, 7103, 7104, 7105]) {
      try { await trackDb.deleteWaypoint(id); } catch (_) {}
    }
    for (final id in [7201, 7202, 7203, 7204]) {
      try { await trackDb.deleteFieldMarking(id); } catch (_) {}
    }
    for (final id in [7301, 7302, 7303, 7304]) {
      try { await trackDb.deleteLine(id); } catch (_) {}
    }
    for (final id in [7401, 7402, 7403, 7404]) {
      try { await trackDb.deleteArea(id); } catch (_) {}
    }
    for (final id in [7501, 7502, 7503, 7504]) {
      try { await trackDb.deleteTrack(id); } catch (_) {}
    }
    for (final id in [7601, 7602, 7603, 7604]) {
      try { await trackDb.deleteImportedLayer(id); } catch (_) {}
    }
    for (final id in ['SESSION-A1', 'SESSION-B1', 'SESSION-NEW-01']) {
      try { await treeDb.deleteSession(id); } catch (_) {}
    }
    try { await repo.deleteProject(projectAId); } catch (_) {}
    try { await repo.deleteProject(projectBId); } catch (_) {}

    // Seed Projects
    await repo.insertProject(Project(
      id: projectAId,
      name: 'Project Alpha (Sei Putih)',
      createdAt: now,
      updatedAt: now,
    ));
    await repo.insertProject(Project(
      id: projectBId,
      name: 'Project Beta (Dolok Ilir)',
      createdAt: now,
      updatedAt: now,
    ));

    // Seed Project A:
    // 2 Waypoints, 1 Field Mark, 1 Line, 1 Area, 1 Track, 1 Imported Layer
    await trackDb.insertWaypoint(Waypoint(
      id: 7101,
      projectId: projectAId,
      name: 'WP A1',
      latitude: 3.581,
      longitude: 98.671,
      createdAt: now,
    ));
    await trackDb.insertWaypoint(Waypoint(
      id: 7102,
      projectId: projectAId,
      name: 'WP A2',
      latitude: 3.582,
      longitude: 98.672,
      createdAt: now,
    ));
    await trackDb.insertFieldMarking(FieldMarking(
      id: 7201,
      projectId: projectAId,
      title: 'FM A1',
      latitude: 3.583,
      longitude: 98.673,
      createdAt: now,
    ));
    await trackDb.insertLine(LineFeature.fromPoints(
      id: 7301,
      projectId: projectAId,
      name: 'Line A1',
      category: 'Boundary',
      points: [const LatLng(3.581, 98.671), const LatLng(3.582, 98.672)],
      colorValue: 0xFF2196F3,
    ));
    await trackDb.insertArea(PolygonFeature.fromPoints(
      id: 7401,
      projectId: projectAId,
      name: 'Area A1',
      category: 'Block',
      points: [
        const LatLng(3.581, 98.671),
        const LatLng(3.582, 98.671),
        const LatLng(3.582, 98.672),
        const LatLng(3.581, 98.672),
      ],
      fillColorValue: 0x334CAF50,
      strokeColorValue: 0xFF4CAF50,
    ));
    await trackDb.insertTrack(Track(
      id: 7501,
      projectId: projectAId,
      name: 'Track A1',
      startTime: now,
      distance: 120.0,
      duration: const Duration(minutes: 5),
    ));
    await trackDb.insertImportedLayer(ImportedMapLayer(
      id: 7601,
      projectId: projectAId,
      name: 'Layer A1',
      originalFileName: 'layer_a.kml',
      filePath: '/tmp/layer_a.kml',
      fileType: 'kml',
      rendererType: 'vector',
      fileSize: 1024,
      featureCount: 5,
      createdAt: now,
    ));
    await treeDb.insertSession(TreeMappingSession(
      id: 'SESSION-A1',
      projectId: projectAId,
      startedAt: now,
      createdAt: now,
    ));

    // Seed Project B:
    // 1 Waypoint, 1 Field Mark, 1 Line, 1 Area, 1 Track, 1 Imported Layer, 1 AI Session
    await trackDb.insertWaypoint(Waypoint(
      id: 7103,
      projectId: projectBId,
      name: 'WP B1',
      latitude: 3.101,
      longitude: 99.101,
      createdAt: now,
    ));
    await trackDb.insertFieldMarking(FieldMarking(
      id: 7202,
      projectId: projectBId,
      title: 'FM B1',
      latitude: 3.102,
      longitude: 99.102,
      createdAt: now,
    ));
    await trackDb.insertLine(LineFeature.fromPoints(
      id: 7302,
      projectId: projectBId,
      name: 'Line B1',
      category: 'Road',
      points: [const LatLng(3.101, 99.101), const LatLng(3.102, 99.102)],
      colorValue: 0xFFF44336,
    ));
    await trackDb.insertArea(PolygonFeature.fromPoints(
      id: 7402,
      projectId: projectBId,
      name: 'Area B1',
      category: 'Block',
      points: [
        const LatLng(3.101, 99.101),
        const LatLng(3.102, 99.101),
        const LatLng(3.102, 99.102),
        const LatLng(3.101, 99.102),
      ],
      fillColorValue: 0x33FF9800,
      strokeColorValue: 0xFFFF9800,
    ));
    await trackDb.insertTrack(Track(
      id: 7502,
      projectId: projectBId,
      name: 'Track B1',
      startTime: now,
      distance: 250.0,
      duration: const Duration(minutes: 10),
    ));
    await trackDb.insertImportedLayer(ImportedMapLayer(
      id: 7602,
      projectId: projectBId,
      name: 'Layer B1',
      originalFileName: 'layer_b.geojson',
      filePath: '/tmp/layer_b.geojson',
      fileType: 'geojson',
      rendererType: 'vector',
      fileSize: 2048,
      featureCount: 12,
      createdAt: now,
    ));
    await treeDb.insertSession(TreeMappingSession(
      id: 'SESSION-B1',
      projectId: projectBId,
      startedAt: now,
      createdAt: now,
    ));
  });

  tearDown(() async {
    final trackDb = TrackDatabase.instance;
    final treeDb = TreeMappingDatabase.instance;
    final repo = ProjectRepository();

    for (final id in [7101, 7102, 7103, 7104, 7105]) {
      try { await trackDb.deleteWaypoint(id); } catch (_) {}
    }
    for (final id in [7201, 7202, 7203, 7204]) {
      try { await trackDb.deleteFieldMarking(id); } catch (_) {}
    }
    for (final id in [7301, 7302, 7303, 7304]) {
      try { await trackDb.deleteLine(id); } catch (_) {}
    }
    for (final id in [7401, 7402, 7403, 7404]) {
      try { await trackDb.deleteArea(id); } catch (_) {}
    }
    for (final id in [7501, 7502, 7503, 7504]) {
      try { await trackDb.deleteTrack(id); } catch (_) {}
    }
    for (final id in [7601, 7602, 7603, 7604]) {
      try { await trackDb.deleteImportedLayer(id); } catch (_) {}
    }
    for (final id in ['SESSION-A1', 'SESSION-B1', 'SESSION-NEW-01']) {
      try { await treeDb.deleteSession(id); } catch (_) {}
    }
    try { await repo.deleteProject(projectAId); } catch (_) {}
    try { await repo.deleteProject(projectBId); } catch (_) {}
  });

  group('PHASE 2C — Spatial Data Isolation Tests', () {
    test('TEST 01: Active Project A loads only Project A records', () async {
      SharedPreferences.setMockInitialValues({'active_project_id': projectAId});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(activeProjectProvider.notifier).initialization;
      expect(container.read(activeProjectIdProvider), equals(projectAId));

      final waypoints = await container.read(waypointsProvider.future);
      expect(waypoints.length, equals(2));
      expect(waypoints.every((w) => w.projectId == projectAId), isTrue);

      final markings = await container.read(fieldMarkingsProvider.future);
      expect(markings.length, equals(1));
      expect(markings.first.title, equals('FM A1'));
      expect(markings.first.projectId, equals(projectAId));

      await container.read(linesProvider.notifier).loadLines();
      final lines = container.read(linesProvider).valueOrNull ?? [];
      expect(lines.length, equals(1));
      expect(lines.first.name, equals('Line A1'));
      expect(lines.first.projectId, equals(projectAId));

      await container.read(areasProvider.notifier).loadAreas();
      final areas = container.read(areasProvider).valueOrNull ?? [];
      expect(areas.length, equals(1));
      expect(areas.first.name, equals('Area A1'));
      expect(areas.first.projectId, equals(projectAId));

      final tracks = await container.read(tracksProvider.future);
      expect(tracks.length, equals(1));
      expect(tracks.first.name, equals('Track A1'));
      expect(tracks.first.projectId, equals(projectAId));

      await container.read(importedLayersProvider.notifier).loadLayers();
      final layers = container.read(importedLayersProvider).valueOrNull ?? [];
      expect(layers.length, equals(1));
      expect(layers.first.name, equals('Layer A1'));
      expect(layers.first.projectId, equals(projectAId));

      final sessions = await container.read(treeMappingSessionsProvider.future);
      expect(sessions.length, equals(1));
      expect(sessions.first.id, equals('SESSION-A1'));
      expect(sessions.first.projectId, equals(projectAId));
    });

    test('TEST 02: Switch Project A -> Project B loads only Project B records', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(activeProjectProvider.notifier).initialization;
      final switched = await container.read(activeProjectProvider.notifier).setActiveProject(projectBId);
      expect(switched, isTrue);

      final waypoints = await container.read(waypointsProvider.future);
      expect(waypoints.length, equals(1));
      expect(waypoints.first.name, equals('WP B1'));
      expect(waypoints.first.projectId, equals(projectBId));

      final markings = await container.read(fieldMarkingsProvider.future);
      expect(markings.length, equals(1));
      expect(markings.first.title, equals('FM B1'));
      expect(markings.first.projectId, equals(projectBId));

      await container.read(linesProvider.notifier).loadLines();
      final lines = container.read(linesProvider).valueOrNull ?? [];
      expect(lines.length, equals(1));
      expect(lines.first.name, equals('Line B1'));

      await container.read(areasProvider.notifier).loadAreas();
      final areas = container.read(areasProvider).valueOrNull ?? [];
      expect(areas.length, equals(1));
      expect(areas.first.name, equals('Area B1'));

      final tracks = await container.read(tracksProvider.future);
      expect(tracks.length, equals(1));
      expect(tracks.first.name, equals('Track B1'));

      await container.read(importedLayersProvider.notifier).loadLayers();
      final layers = container.read(importedLayersProvider).valueOrNull ?? [];
      expect(layers.length, equals(1));
      expect(layers.first.name, equals('Layer B1'));

      final sessions = await container.read(treeMappingSessionsProvider.future);
      expect(sessions.length, equals(1));
      expect(sessions.first.id, equals('SESSION-B1'));
    });

    test('TEST 03: Switch back to Project A restores Project A data', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(activeProjectProvider.notifier).initialization;

      // Switch to B
      await container.read(activeProjectProvider.notifier).setActiveProject(projectBId);
      expect((await container.read(waypointsProvider.future)).length, equals(1));

      // Switch back to A
      await container.read(activeProjectProvider.notifier).setActiveProject(projectAId);
      final waypointsA = await container.read(waypointsProvider.future);
      expect(waypointsA.length, equals(2));
      expect(waypointsA.map((w) => w.name), containsAll(['WP A1', 'WP A2']));
    });

    test('TEST 04 & 05: Creating GIS features assigns active project ID', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(activeProjectProvider.notifier).initialization;
      await container.read(activeProjectProvider.notifier).setActiveProject(projectAId);

      // Create line via linesProvider
      final lineId = await container.read(linesProvider.notifier).addLine(LineFeature.fromPoints(
        id: 7303,
        name: 'New Line In A',
        category: 'Boundary',
        points: [const LatLng(3.5, 98.5), const LatLng(3.6, 98.6)],
        colorValue: 0xFF00FF00,
      ));
      expect(lineId, isPositive);

      final trackDb = TrackDatabase.instance;
      final savedLine = await trackDb.getLineById(7303);
      expect(savedLine, isNotNull);
      expect(savedLine!.projectId, equals(projectAId));

      // Create area via areasProvider
      final areaId = await container.read(areasProvider.notifier).addArea(PolygonFeature.fromPoints(
        id: 7403,
        name: 'New Area In A',
        category: 'Block',
        points: [const LatLng(3.5, 98.5), const LatLng(3.6, 98.5), const LatLng(3.6, 98.6)],
        fillColorValue: 0x3300FF00,
        strokeColorValue: 0xFF00FF00,
      ));
      expect(areaId, isPositive);

      final savedArea = await trackDb.getAreaById(7403);
      expect(savedArea, isNotNull);
      expect(savedArea!.projectId, equals(projectAId));
    });

    test('TEST 06: Deleting feature in Project B does NOT affect Project A', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(activeProjectProvider.notifier).initialization;
      await container.read(activeProjectProvider.notifier).setActiveProject(projectBId);

      // Delete Line B1 (id: 7302) while in Project B
      await container.read(linesProvider.notifier).deleteLine(7302);

      // Check DB: Line B1 is deleted
      final trackDb = TrackDatabase.instance;
      expect(await trackDb.getLineById(7302), isNull);

      // Switch to Project A -> Line A1 (id: 7301) is intact
      await container.read(activeProjectProvider.notifier).setActiveProject(projectAId);
      await container.read(linesProvider.notifier).loadLines();
      final linesA = container.read(linesProvider).valueOrNull ?? [];
      expect(linesA.any((l) => l.id == 7301), isTrue);
    });

    test('TEST 07: Scoped track queries prevent cross-project visibility', () async {
      final trackDb = TrackDatabase.instance;
      final tracksA = await trackDb.getTracksByProject(projectAId);
      final tracksB = await trackDb.getTracksByProject(projectBId);

      expect(tracksA.length, equals(1));
      expect(tracksA.first.name, equals('Track A1'));

      expect(tracksB.length, equals(1));
      expect(tracksB.first.name, equals('Track B1'));
    });

    test('TEST 11: Cross-project mutation rejection', () async {
      final trackDb = TrackDatabase.instance;

      // Attempt to delete Project A's waypoint (id: 7101) with Project B context
      final affectedRows = await trackDb.deleteWaypointScoped(7101, projectBId);
      expect(affectedRows, equals(0));

      // Verify Waypoint 7101 still exists
      final wp7101 = await trackDb.getWaypointById(7101);
      expect(wp7101, isNotNull);
      expect(wp7101!.name, equals('WP A1'));

      // Attempt to delete Project A's track (id: 7501) with Project B context
      final affectedTracks = await trackDb.deleteTrackScoped(7501, projectBId);
      expect(affectedTracks, equals(0));
      expect(await trackDb.getTrackById(7501), isNotNull);

      // Attempt to delete Project A's area (id: 7401) with Project B context
      final affectedAreas = await trackDb.deleteAreaScoped(7401, projectBId);
      expect(affectedAreas, equals(0));
      expect(await trackDb.getAreaById(7401), isNotNull);

      // Attempt to delete Project A's imported layer (id: 7601) with Project B context
      final affectedLayers = await trackDb.deleteImportedLayerScoped(7601, projectBId);
      expect(affectedLayers, equals(0));
      expect(await trackDb.getImportedLayerById(7601), isNotNull);

      // Attempt to delete Project A's session ('SESSION-A1') with Project B context
      final treeDb = TreeMappingDatabase.instance;
      final affectedSessions = await treeDb.deleteSessionScoped('SESSION-A1', projectBId);
      expect(affectedSessions, equals(0));
      expect(await treeDb.getSession('SESSION-A1'), isNotNull);
    });
  });
}
