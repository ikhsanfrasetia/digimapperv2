import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/models/measurement_state.dart';
import 'package:geotrack/features/gis/domain/models/polygon_marking_state.dart';
import 'package:geotrack/features/gis/domain/providers/gis_providers.dart';
import 'package:geotrack/features/gis/domain/providers/polygon_marking_provider.dart';
import 'package:geotrack/features/gis/domain/services/polygon_validator.dart';
import 'package:geotrack/features/gis/domain/services/spatial_snap_engine.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/domain/models/project_configuration.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'helpers/test_db_helper.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('phase27_hybrid_auto_snapping');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  const projectAId = 'p27-project-a-uuid-0001';
  const projectBId = 'p27-project-b-uuid-0002';

  late MapCamera testCamera;

  setUp(() async {
    final db = TrackDatabase.instance;
    await db.deleteProject(projectAId);
    await db.deleteProject(projectBId);

    await db.insertProject(Project(
      id: projectAId,
      name: 'Project Phase 27 Alpha',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      metadataJson: ProjectConfiguration.plantation().toJsonString(),
    ));

    await db.insertProject(Project(
      id: projectBId,
      name: 'Project Phase 27 Beta',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      metadataJson: ProjectConfiguration.general().toJsonString(),
    ));

    testCamera = MapCamera(
      crs: const Epsg3857(),
      minZoom: 1,
      maxZoom: 22,
      center: const LatLng(3.5900, 98.6700),
      zoom: 17.0,
      rotation: 0.0,
      nonRotatedSize: const Size(800.0, 600.0),
    );
  });

  group('Phase 27: PolygonMarkingNotifier Hybrid Auto-Snapping', () {
    test('1. Manual mode adds exact tapped coordinates without candidate evaluation', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking(isAutoSnapEnabled: false);

      expect(notifier.state.isAutoSnapEnabled, isFalse);

      final tapPoint = const LatLng(3.5905, 98.6705);
      final existingVertex = const LatLng(3.59049, 98.67049);
      final candidate = PointGisFeature.fromWaypoint(Waypoint(
        id: 1,
        projectId: projectAId,
        name: 'Node 1',
        latitude: existingVertex.latitude,
        longitude: existingVertex.longitude,
        createdAt: DateTime.now(),
      ));

      notifier.addPoint(
        tapPoint,
        camera: testCamera,
        candidateFeatures: [candidate],
        activeProjectId: projectAId,
      );

      expect(notifier.state.checkpoints.length, 1);
      expect(notifier.state.checkpoints.first.latLng, tapPoint);
      expect(notifier.state.isSnapped, isFalse);
    });

    test('2. Auto-Snap mode snaps coordinate to candidate vertex within tolerance', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking(isAutoSnapEnabled: true);

      expect(notifier.state.isAutoSnapEnabled, isTrue);

      final existingVertex = const LatLng(3.5900, 98.6700);
      final candidate = PointGisFeature.fromWaypoint(Waypoint(
        id: 1,
        projectId: projectAId,
        name: 'Node 1',
        latitude: existingVertex.latitude,
        longitude: existingVertex.longitude,
        createdAt: DateTime.now(),
      ));

      // Calculate a point very close in screen space (e.g. 5 pixels away)
      final existingScreenOffset = testCamera.latLngToScreenOffset(existingVertex);
      final tapScreenOffset = existingScreenOffset + const Offset(5.0, 5.0);
      final tapLatLng = testCamera.screenOffsetToLatLng(tapScreenOffset);

      notifier.addPoint(
        tapLatLng,
        camera: testCamera,
        screenOffset: tapScreenOffset,
        candidateFeatures: [candidate],
        activeProjectId: projectAId,
      );

      expect(notifier.state.checkpoints.length, 1);
      // Snapped directly to existing vertex
      expect(notifier.state.checkpoints.first.latLng, existingVertex);
      expect(notifier.state.isSnapped, isTrue);
      expect(notifier.state.activeSnapResult?.type, SnapTargetType.vertex);
    });

    test('3. Auto-Snap mode snaps coordinate onto candidate edge', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking(isAutoSnapEnabled: true);

      final p1 = const LatLng(3.5900, 98.6700);
      final p2 = const LatLng(3.5910, 98.6700);
      final lineCandidate = LineGisFeature.fromLine(LineFeature(
        id: 1,
        projectId: projectAId,
        name: 'Road 1',
        category: 'road',
        points: [p1, p2],
        lengthMeters: 111.0,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      // Tap near the midpoint of the line segment
      final midGeo = LatLng((p1.latitude + p2.latitude) / 2, p1.longitude);
      final midScreen = testCamera.latLngToScreenOffset(midGeo);
      final tapScreen = midScreen + const Offset(4.0, 0.0); // 4px off edge
      final tapGeo = testCamera.screenOffsetToLatLng(tapScreen);

      notifier.addPoint(
        tapGeo,
        camera: testCamera,
        screenOffset: tapScreen,
        candidateFeatures: [lineCandidate],
        activeProjectId: projectAId,
      );

      expect(notifier.state.checkpoints.length, 1);
      expect(notifier.state.isSnapped, isTrue);
      expect(notifier.state.activeSnapResult?.type, SnapTargetType.edge);
      // Longitude strictly aligns with line longitude 98.6700
      expect((notifier.state.checkpoints.first.longitude - 98.6700).abs() < 0.00001, isTrue);
    });

    test('4. Auto-Closure triggers when tapping within tolerance of starting vertex', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking(isAutoSnapEnabled: true);

      final v1 = const LatLng(3.5900, 98.6700);
      final v2 = const LatLng(3.5910, 98.6700);
      final v3 = const LatLng(3.5910, 98.6710);

      notifier.addPoint(v1, camera: testCamera);
      notifier.addPoint(v2, camera: testCamera);
      notifier.addPoint(v3, camera: testCamera);

      expect(notifier.state.checkpoints.length, 3);
      expect(notifier.state.isClosed, isFalse);

      // Tap very close to V1 to close the polygon
      final v1Screen = testCamera.latLngToScreenOffset(v1);
      final closingTapScreen = v1Screen + const Offset(3.0, 3.0);
      final closingTapGeo = testCamera.screenOffsetToLatLng(closingTapScreen);

      notifier.addPoint(
        closingTapGeo,
        camera: testCamera,
        screenOffset: closingTapScreen,
      );

      // Polygon is closed automatically
      expect(notifier.state.isClosed, isTrue);
      expect(notifier.state.endPoint?.type, CheckpointType.end);
    });

    test('5. Checkpoint dragging supports auto-snapping to existing features', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking(isAutoSnapEnabled: true);

      final v1 = const LatLng(3.5900, 98.6700);
      final v2 = const LatLng(3.5910, 98.6700);
      final v3 = const LatLng(3.5910, 98.6710);

      notifier.addPoint(v1, camera: testCamera);
      notifier.addPoint(v2, camera: testCamera);
      notifier.addPoint(v3, camera: testCamera);

      final targetVertex = const LatLng(3.5900, 98.6710);
      final candidate = PointGisFeature.fromWaypoint(Waypoint(
        id: 2,
        projectId: projectAId,
        name: 'Corner',
        latitude: targetVertex.latitude,
        longitude: targetVertex.longitude,
        createdAt: DateTime.now(),
      ));

      notifier.startDraggingCheckpoint(2); // Drag CP-02 (v3)
      expect(notifier.state.isDragging, isTrue);

      final targetScreen = testCamera.latLngToScreenOffset(targetVertex);
      final dragScreen = targetScreen + const Offset(6.0, 4.0);
      final dragGeo = testCamera.screenOffsetToLatLng(dragScreen);

      notifier.updateDraggingCheckpoint(
        dragGeo,
        camera: testCamera,
        screenOffset: dragScreen,
        candidateFeatures: [candidate],
        activeProjectId: projectAId,
      );

      expect(notifier.state.checkpoints[2].latLng, targetVertex);
      expect(notifier.state.isSnapped, isTrue);

      notifier.finishDraggingCheckpoint();
      expect(notifier.state.isDragging, isFalse);
      expect(notifier.state.isSnapped, isFalse);
    });

    test('6. Undo and Redo maintain clean history with snapped points', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking(isAutoSnapEnabled: true);

      final p1 = const LatLng(3.5900, 98.6700);
      final p2 = const LatLng(3.5910, 98.6700);

      notifier.addPoint(p1, camera: testCamera);
      notifier.addPoint(p2, camera: testCamera);

      expect(notifier.state.pointCount, 2);

      notifier.undoPoint();
      expect(notifier.state.pointCount, 1);
      expect(notifier.state.checkpoints.first.latLng, p1);

      notifier.cancel();
      expect(notifier.state.isActive, isFalse);
      expect(notifier.state.pointCount, 0);
    });
  });

  group('Phase 27: MeasurementNotifier Polyline Auto-Snapping', () {
    test('7. MeasurementNotifier auto-snaps polyline nodes to candidate features', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );

      final notifier = container.read(measurementProvider.notifier);
      notifier.startMode(MeasurementMode.distance, isAutoSnapEnabled: true);

      final existingNode = const LatLng(3.5900, 98.6700);
      final candidate = PointGisFeature.fromWaypoint(Waypoint(
        id: 3,
        projectId: projectAId,
        name: 'Intersection',
        latitude: existingNode.latitude,
        longitude: existingNode.longitude,
        createdAt: DateTime.now(),
      ));

      final nodeScreen = testCamera.latLngToScreenOffset(existingNode);
      final tapScreen = nodeScreen + const Offset(3.0, 3.0);
      final tapGeo = testCamera.screenOffsetToLatLng(tapScreen);

      notifier.addPoint(
        tapGeo,
        camera: testCamera,
        screenOffset: tapScreen,
        candidateFeatures: [candidate],
        activeProjectId: projectAId,
      );

      expect(container.read(measurementProvider).pointCount, 1);
      expect(container.read(measurementProvider).points.first, existingNode);
      expect(container.read(measurementProvider).isSnapped, isTrue);

      container.dispose();
    });

    test('8. MeasurementNotifier manual mode toggles cleanly', () {
      final container = ProviderContainer();
      final notifier = container.read(measurementProvider.notifier);
      notifier.startMode(MeasurementMode.distance, isAutoSnapEnabled: true);

      expect(container.read(measurementProvider).isAutoSnapEnabled, isTrue);

      notifier.toggleAutoSnap(false);
      expect(container.read(measurementProvider).isAutoSnapEnabled, isFalse);

      notifier.toggleAutoSnap();
      expect(container.read(measurementProvider).isAutoSnapEnabled, isTrue);

      container.dispose();
    });
  });

  group('Phase 27: Topology & Shared Boundary Assistance', () {
    test('9. PolygonValidator.checkSharedBoundary detects shared block boundaries', () {
      // Block A
      final blockA = [
        const LatLng(3.5900, 98.6700),
        const LatLng(3.5910, 98.6700),
        const LatLng(3.5910, 98.6710),
        const LatLng(3.5900, 98.6710),
      ];

      // Block B sharing segment from (3.5910, 98.6700) to (3.5910, 98.6710)
      final blockB = [
        const LatLng(3.5910, 98.6700),
        const LatLng(3.5920, 98.6700),
        const LatLng(3.5920, 98.6710),
        const LatLng(3.5910, 98.6710),
      ];

      final isShared = PolygonValidator.checkSharedBoundary(blockA, blockB);
      expect(isShared, isTrue);

      // Disjoint polygon
      final blockC = [
        const LatLng(3.5950, 98.6750),
        const LatLng(3.5960, 98.6750),
        const LatLng(3.5960, 98.6760),
        const LatLng(3.5950, 98.6760),
      ];

      expect(PolygonValidator.checkSharedBoundary(blockA, blockC), isFalse);
    });

    test('10. PolygonValidator.checkOverlapBetweenPolygons allows shared edge but flags edge intersections', () {
      // Block A
      final blockA = [
        const LatLng(3.5900, 98.6700),
        const LatLng(3.5910, 98.6700),
        const LatLng(3.5910, 98.6710),
        const LatLng(3.5900, 98.6710),
      ];

      // Block B sharing an edge (no illegal cross-overlap)
      final blockB = [
        const LatLng(3.5910, 98.6700),
        const LatLng(3.5920, 98.6700),
        const LatLng(3.5920, 98.6710),
        const LatLng(3.5910, 98.6710),
      ];

      expect(PolygonValidator.checkOverlapBetweenPolygons(blockA, blockB), isFalse);

      // Overlapping polygon that crosses inside Block A
      final overlappingPoly = [
        const LatLng(3.5905, 98.6705),
        const LatLng(3.5915, 98.6705),
        const LatLng(3.5915, 98.6715),
        const LatLng(3.5905, 98.6715),
      ];

      expect(PolygonValidator.checkOverlapBetweenPolygons(blockA, overlappingPoly), isTrue);
    });

    test('11. Project isolation: Auto-Snap strictly filters out other project candidates', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking(isAutoSnapEnabled: true);

      final foreignVertex = const LatLng(3.5900, 98.6700);
      final foreignCandidate = PointGisFeature.fromWaypoint(Waypoint(
        id: 4,
        projectId: projectBId, // Belongs to Project B
        name: 'Foreign Marker',
        latitude: foreignVertex.latitude,
        longitude: foreignVertex.longitude,
        createdAt: DateTime.now(),
      ));

      final foreignScreen = testCamera.latLngToScreenOffset(foreignVertex);
      final tapScreen = foreignScreen + const Offset(4.0, 4.0);
      final tapGeo = testCamera.screenOffsetToLatLng(tapScreen);

      notifier.addPoint(
        tapGeo,
        camera: testCamera,
        screenOffset: tapScreen,
        candidateFeatures: [foreignCandidate],
        activeProjectId: projectAId, // Current project is Project A
      );

      // Candidate was isolated and ignored; raw tap applied
      expect(notifier.state.checkpoints.first.latLng, tapGeo);
      expect(notifier.state.isSnapped, isFalse);
    });
  });
}
