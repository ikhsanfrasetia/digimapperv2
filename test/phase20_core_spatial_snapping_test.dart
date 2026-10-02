import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/models/geometry_editor_state.dart';
import 'package:geotrack/features/gis/domain/providers/geometry_editor_provider.dart';
import 'package:geotrack/features/gis/domain/services/spatial_snap_engine.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/domain/models/project_configuration.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  const projectAId = 'p20-project-a-uuid-0001';
  const projectBId = 'p20-project-b-uuid-0002';

  late MapCamera testCamera;

  setUp(() async {
    final db = TrackDatabase.instance;
    await db.deleteProject(projectAId);
    await db.deleteProject(projectBId);

    await db.insertProject(Project(
      id: projectAId,
      name: 'Project Phase 20 Alpha',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      metadataJson: ProjectConfiguration.plantation().toJsonString(),
    ));

    await db.insertProject(Project(
      id: projectBId,
      name: 'Project Phase 20 Beta',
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

  tearDown(() async {
    final db = TrackDatabase.instance;
    await db.deleteProject(projectAId);
    await db.deleteProject(projectBId);
  });

  // ══════════════════════════════════════════════════════════════════════
  // GROUP A: CORE MATHEMATICAL & PROJECTION SERVICES
  // ══════════════════════════════════════════════════════════════════════
  group('Phase 20 — A. Math & Projection Tests', () {
    test('1. Nearest vertex snapping within pixel tolerance', () {
      final targetVertex = const LatLng(3.5900, 98.6700);
      final targetOffset = testCamera.latLngToScreenOffset(targetVertex);

      // Create a candidate line feature with targetVertex
      final line = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 1,
        projectId: projectAId,
        name: 'Target Road',
        category: 'Road',
        points: [targetVertex, const LatLng(3.5920, 98.6700)],
      ));

      // Pointer is 10 pixels away (within 20px tolerance)
      final dragOffset = Offset(targetOffset.dx + 6.0, targetOffset.dy + 8.0);
      final dragLatLng = testCamera.screenOffsetToLatLng(dragOffset);

      final result = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: dragOffset,
        dragLatLng: dragLatLng,
        candidateFeatures: [line],
        camera: testCamera,
        activeProjectId: projectAId,
      );

      expect(result, isNotNull);
      expect(result!.type, SnapTargetType.vertex);
      expect(result.snappedPoint, targetVertex);
      expect(result.distancePixels, closeTo(10.0, 0.1));
    });

    test('2. Point-to-segment orthogonal projection calculation', () {
      const a = Offset(100, 100);
      const b = Offset(300, 100); // Horizontal segment from x=100 to x=300
      const p = Offset(200, 110); // 10 pixels directly below midpoint

      final proj = SpatialSnapEngine.projectPointToSegmentPixels(p, a, b);

      expect(proj.projection.dx, closeTo(200.0, 0.01));
      expect(proj.projection.dy, closeTo(100.0, 0.01));
      expect(proj.t, closeTo(0.5, 0.01));
      expect(proj.distance, closeTo(10.0, 0.01));
    });

    test('3. Endpoint projection clamping (no projection outside segment)', () {
      const a = Offset(100, 100);
      const b = Offset(200, 100);
      const pBefore = Offset(50, 120); // Past endpoint A
      const pAfter = Offset(250, 120); // Past endpoint B

      final projBefore = SpatialSnapEngine.projectPointToSegmentPixels(pBefore, a, b);
      expect(projBefore.t, 0.0);
      expect(projBefore.projection, a);

      final projAfter = SpatialSnapEngine.projectPointToSegmentPixels(pAfter, a, b);
      expect(projAfter.t, 1.0);
      expect(projAfter.projection, b);
    });

    test('4. Tolerance thresholding (rejects candidates beyond tolerance)', () {
      final targetVertex = const LatLng(3.5900, 98.6700);
      final targetOffset = testCamera.latLngToScreenOffset(targetVertex);

      final line = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 1,
        projectId: projectAId,
        name: 'Target Line',
        category: 'Boundary',
        points: [targetVertex, const LatLng(3.5920, 98.6700)],
      ));

      // Pointer is 25 pixels away (exceeds 20px vertex tolerance and 16px edge tolerance)
      final dragOffset = Offset(targetOffset.dx + 25.0, targetOffset.dy);
      final dragLatLng = testCamera.screenOffsetToLatLng(dragOffset);

      final result = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: dragOffset,
        dragLatLng: dragLatLng,
        candidateFeatures: [line],
        camera: testCamera,
        activeProjectId: projectAId,
      );

      expect(result, isNull);
    });

    test('5. Vertex priority over edge candidate when both are within tolerance', () {
      final p1 = const LatLng(3.5900, 98.6700);
      final p2 = const LatLng(3.5920, 98.6700);
      final p1Offset = testCamera.latLngToScreenOffset(p1);

      final line = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 1,
        projectId: projectAId,
        name: 'Target Line',
        category: 'Road',
        points: [p1, p2],
      ));

      // Position drag offset 5px away from p1 (within both vertex and edge tolerance)
      final dragOffset = Offset(p1Offset.dx + 4.0, p1Offset.dy + 3.0);
      final dragLatLng = testCamera.screenOffsetToLatLng(dragOffset);

      final result = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: dragOffset,
        dragLatLng: dragLatLng,
        candidateFeatures: [line],
        camera: testCamera,
        activeProjectId: projectAId,
      );

      expect(result, isNotNull);
      expect(result!.type, SnapTargetType.vertex);
      expect(result.snappedPoint, p1);
    });

    test('6. Edge fallback when vertex is out of tolerance but edge is within tolerance', () {
      final p1 = const LatLng(3.5900, 98.6700);
      final p2 = const LatLng(3.5920, 98.6700);
      final p1Offset = testCamera.latLngToScreenOffset(p1);
      final p2Offset = testCamera.latLngToScreenOffset(p2);

      final midOffset = Offset((p1Offset.dx + p2Offset.dx) / 2, (p1Offset.dy + p2Offset.dy) / 2);

      final line = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 1,
        projectId: projectAId,
        name: 'Target Road',
        category: 'Road',
        points: [p1, p2],
      ));

      // Midpoint offset + 8px orthogonal shift (far from endpoints > 50px, but 8px to edge)
      final dragOffset = Offset(midOffset.dx + 8.0, midOffset.dy);
      final dragLatLng = testCamera.screenOffsetToLatLng(dragOffset);

      final result = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: dragOffset,
        dragLatLng: dragLatLng,
        candidateFeatures: [line],
        camera: testCamera,
        activeProjectId: projectAId,
      );

      expect(result, isNotNull);
      expect(result!.type, SnapTargetType.edge);
      expect(result.targetSegment, isNotNull);
    });
  });

  // ══════════════════════════════════════════════════════════════════════
  // GROUP B: SNAP RULES & EXCLUSIONS
  // ══════════════════════════════════════════════════════════════════════
  group('Phase 20 — B. Snapping Rules & Exclusions', () {
    test('7. Self exclusion: dragged vertex does not snap to itself', () {
      final points = [
        const LatLng(3.5900, 98.6700),
        const LatLng(3.5920, 98.6700),
        const LatLng(3.5940, 98.6700),
      ];

      final line = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 1,
        projectId: projectAId,
        name: 'Active Editing Line',
        category: 'Road',
        points: points,
      ));

      final activeVertexOffset = testCamera.latLngToScreenOffset(points[1]);

      // Pointer dragged right on top of vertex 1
      final result = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: activeVertexOffset,
        dragLatLng: points[1],
        candidateFeatures: [line],
        camera: testCamera,
        activeProjectId: projectAId,
        activeFeatureId: 'line_1',
        activeVertexIndex: 1,
        workingPoints: points,
      );

      // Vertex 1 cannot snap to itself, and adjacent vertices (0 and 2) are far away
      expect(result, isNull);
    });

    test('8. Adjacent neighbor exclusion: vertex does not snap to immediate neighbor', () {
      final points = [
        const LatLng(3.5900, 98.6700),
        const LatLng(3.5902, 98.6700), // Very close to index 0
        const LatLng(3.5950, 98.6700),
      ];

      final line = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 1,
        projectId: projectAId,
        name: 'Line with close vertices',
        category: 'Road',
        points: points,
      ));

      // Drag vertex 1 onto adjacent neighbor vertex 0
      final v0Offset = testCamera.latLngToScreenOffset(points[0]);

      final result = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: v0Offset,
        dragLatLng: points[0],
        candidateFeatures: [line],
        camera: testCamera,
        activeProjectId: projectAId,
        activeFeatureId: 'line_1',
        activeVertexIndex: 1,
        workingPoints: points,
      );

      // Adjacent neighbor is excluded from self-snapping
      expect(result, isNull);
    });

    test('9. Strict project isolation (cross-project features ignored)', () {
      final foreignVertex = const LatLng(3.5900, 98.6700);
      final foreignOffset = testCamera.latLngToScreenOffset(foreignVertex);

      // Feature belongs to Project B
      final foreignLine = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 99,
        projectId: projectBId,
        name: 'Project B Line',
        category: 'Road',
        points: [foreignVertex, const LatLng(3.5920, 98.6700)],
      ));

      // Active edit session is in Project A
      final result = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: foreignOffset,
        dragLatLng: foreignVertex,
        candidateFeatures: [foreignLine],
        camera: testCamera,
        activeProjectId: projectAId,
      );

      // Foreign project feature is strictly isolated and excluded
      expect(result, isNull);
    });

    test('10. Deterministic nearest candidate tie-breaking', () {
      final v1 = const LatLng(3.5900, 98.6700);
      final v2 = const LatLng(3.5901, 98.6700);

      final line1 = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 10,
        projectId: projectAId,
        name: 'Line 1',
        category: 'Road',
        points: [v1, const LatLng(3.5950, 98.6700)],
      ));

      final line2 = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 20,
        projectId: projectAId,
        name: 'Line 2',
        category: 'Road',
        points: [v2, const LatLng(3.5950, 98.6700)],
      ));

      final v1Offset = testCamera.latLngToScreenOffset(v1);
      final dragOffset = Offset(v1Offset.dx + 2.0, v1Offset.dy); // Closer to v1 than v2
      final dragLatLng = testCamera.screenOffsetToLatLng(dragOffset);

      final result = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: dragOffset,
        dragLatLng: dragLatLng,
        candidateFeatures: [line1, line2],
        camera: testCamera,
        activeProjectId: projectAId,
      );

      expect(result, isNotNull);
      expect(result!.targetFeatureId, 'line_10');
      expect(result.snappedPoint, v1);
    });
  });

  // ══════════════════════════════════════════════════════════════════════
  // GROUP C: GEOMETRY TYPES & TOPOLOGY INTEGRITY
  // ══════════════════════════════════════════════════════════════════════
  group('Phase 20 — C. Geometry Types & Topology', () {
    test('11. LineString vertex snapping to another LineString', () {
      final lineA = LineFeature.fromPoints(
        id: 1,
        projectId: projectAId,
        name: 'Jalan Koleksi 1',
        category: 'Road Collection',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5920, 98.6700),
        ],
      );

      final lineB = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 2,
        projectId: projectAId,
        name: 'Jalan Utama',
        category: 'Road Main',
        points: const [
          LatLng(3.5920, 98.6700),
          LatLng(3.5920, 98.6750),
        ],
      ));

      final state = GeometryEditorState.fromLine(lineA);
      expect(state.isLine, isTrue);

      final targetOffset = testCamera.latLngToScreenOffset(const LatLng(3.5920, 98.6700));

      final snap = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: targetOffset,
        dragLatLng: const LatLng(3.5920, 98.6700),
        candidateFeatures: [lineB],
        camera: testCamera,
        activeProjectId: projectAId,
        activeFeatureId: 'line_1',
        activeVertexIndex: 1,
      );

      expect(snap, isNotNull);
      expect(snap!.snappedPoint, const LatLng(3.5920, 98.6700));
    });

    test('12. Polygon vertex snapping to adjacent Polygon vertex', () {
      final polyB = PolygonGisFeature.fromPolygon(PolygonFeature.fromPoints(
        id: 20,
        projectId: projectAId,
        name: 'Block A2',
        category: 'Block',
        points: const [
          LatLng(3.5920, 98.6700),
          LatLng(3.5940, 98.6700),
          LatLng(3.5940, 98.6720),
          LatLng(3.5920, 98.6720),
        ],
      ));

      final targetOffset = testCamera.latLngToScreenOffset(const LatLng(3.5940, 98.6700));

      final snap = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: targetOffset,
        dragLatLng: const LatLng(3.5940, 98.6700),
        candidateFeatures: [polyB],
        camera: testCamera,
        activeProjectId: projectAId,
        activeFeatureId: 'poly_10',
        activeVertexIndex: 1,
        isPolygon: true,
      );

      expect(snap, isNotNull);
      expect(snap!.type, SnapTargetType.vertex);
      expect(snap.snappedPoint, const LatLng(3.5940, 98.6700));
    });

    test('13. Polygon closing edge snapping includes closing segment (N-1 to 0)', () {
      final polyTarget = PolygonGisFeature.fromPolygon(PolygonFeature.fromPoints(
        id: 30,
        projectId: projectAId,
        name: 'Closed Polygon',
        category: 'Estate',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5920, 98.6700),
          LatLng(3.5920, 98.6720),
          LatLng(3.5900, 98.6720),
        ],
      ));

      // Segment from (3.5900, 98.6720) [index 3] to (3.5900, 98.6700) [index 0]
      final p1 = const LatLng(3.5900, 98.6720);
      final p2 = const LatLng(3.5900, 98.6700);
      final p1Offset = testCamera.latLngToScreenOffset(p1);
      final p2Offset = testCamera.latLngToScreenOffset(p2);
      final midOffset = Offset((p1Offset.dx + p2Offset.dx) / 2, (p1Offset.dy + p2Offset.dy) / 2 + 5.0);

      final snap = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: midOffset,
        dragLatLng: testCamera.screenOffsetToLatLng(midOffset),
        candidateFeatures: [polyTarget],
        camera: testCamera,
        activeProjectId: projectAId,
      );

      expect(snap, isNotNull);
      expect(snap!.type, SnapTargetType.edge);
      expect(snap.targetSegment!.$1, p1);
      expect(snap.targetSegment!.$2, p2);
    });

    test('14. Recalculation detects polygon self-intersection and flags validation error', () {
      final state = GeometryEditorState.fromPolygon(PolygonFeature.fromPoints(
        id: 40,
        projectId: projectAId,
        name: 'Self Intersecting Test',
        category: 'Block',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5920, 98.6700),
          LatLng(3.5920, 98.6720),
          LatLng(3.5900, 98.6720),
        ],
      ));

      expect(state.isValid, isTrue);

      // Mutate to cross segments: (0,0) -> (1,1) -> (1,0) -> (0,1)
      final mutated = state.recalculate(const [
        LatLng(3.5900, 98.6700),
        LatLng(3.5920, 98.6720),
        LatLng(3.5920, 98.6700),
        LatLng(3.5900, 98.6720),
      ]);

      expect(mutated.isValid, isFalse);
      expect(mutated.validationError, contains('berpotongan'));
    });
  });

  // ══════════════════════════════════════════════════════════════════════
  // GROUP D: GEOMETRY EDITOR LIFECYCLE & UNDO/REDO INTEGRATION
  // ══════════════════════════════════════════════════════════════════════
  group('Phase 20 — D. Geometry Editor & Undo/Redo Lifecycle', () {
    test('15. Dragging integration with spatial snapping in GeometryEditorNotifier', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final lineA = LineFeature.fromPoints(
        id: 100,
        projectId: projectAId,
        name: 'Road Alpha',
        category: 'Road',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5910, 98.6700),
        ],
      );

      final lineB = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 200,
        projectId: projectAId,
        name: 'Road Beta Target',
        category: 'Road',
        points: const [
          LatLng(3.5950, 98.6750),
          LatLng(3.5960, 98.6750),
        ],
      ));

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(lineA);

      notifier.startDraggingVertex(1);
      expect(container.read(geometryEditorProvider).isDragging, isTrue);

      final targetVertex = const LatLng(3.5950, 98.6750);
      final targetOffset = testCamera.latLngToScreenOffset(targetVertex);
      final nearOffset = Offset(targetOffset.dx + 4.0, targetOffset.dy + 4.0);

      notifier.updateDraggingVertex(
        testCamera.screenOffsetToLatLng(nearOffset),
        camera: testCamera,
        screenOffset: nearOffset,
        candidateFeatures: [lineB],
      );

      final editorState = container.read(geometryEditorProvider);
      expect(editorState.isSnapped, isTrue);
      expect(editorState.activeSnapResult!.type, SnapTargetType.vertex);
      expect(editorState.workingPoints[1], targetVertex);

      notifier.finishDraggingVertex();
      final finishedState = container.read(geometryEditorProvider);
      expect(finishedState.isDragging, isFalse);
      expect(finishedState.isSnapped, isFalse); // Temporary feedback released
      expect(finishedState.workingPoints[1], targetVertex); // Snapped point retained
    });

    test('16. Undo restores pre-drag geometry and discards snapping', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final initialPoints = const [
        LatLng(3.5900, 98.6700),
        LatLng(3.5910, 98.6700),
      ];

      final line = LineFeature.fromPoints(
        id: 100,
        projectId: projectAId,
        name: 'Road Undo Test',
        category: 'Road',
        points: initialPoints,
      );

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(line);

      notifier.startDraggingVertex(1);
      notifier.updateDraggingVertex(const LatLng(3.5950, 98.6750));
      notifier.finishDraggingVertex();

      expect(container.read(geometryEditorProvider).workingPoints[1], const LatLng(3.5950, 98.6750));
      expect(container.read(geometryEditorProvider).canUndo, isTrue);

      notifier.undo();
      expect(container.read(geometryEditorProvider).workingPoints[1], initialPoints[1]);
      expect(container.read(geometryEditorProvider).canRedo, isTrue);
    });

    test('17. Redo restores committed snap geometry', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final line = LineFeature.fromPoints(
        id: 100,
        projectId: projectAId,
        name: 'Road Redo Test',
        category: 'Road',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5910, 98.6700),
        ],
      );

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(line);

      notifier.startDraggingVertex(1);
      notifier.updateDraggingVertex(const LatLng(3.5950, 98.6750));
      notifier.finishDraggingVertex();

      notifier.undo();
      expect(container.read(geometryEditorProvider).workingPoints[1], const LatLng(3.5910, 98.6700));

      notifier.redo();
      expect(container.read(geometryEditorProvider).workingPoints[1], const LatLng(3.5950, 98.6750));
    });

    test('18. Single gesture history: 50 drag frames create exactly 1 undo entry', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final line = LineFeature.fromPoints(
        id: 100,
        projectId: projectAId,
        name: 'Continuous Drag Test',
        category: 'Road',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5910, 98.6700),
        ],
      );

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(line);

      notifier.startDraggingVertex(1);

      // Simulate 50 realtime drag updates (60fps pointer move)
      for (int i = 1; i <= 50; i++) {
        notifier.updateDraggingVertex(LatLng(3.5910 + (i * 0.0001), 98.6700));
      }

      notifier.finishDraggingVertex();

      final state = container.read(geometryEditorProvider);
      expect(state.undoStack.length, 1); // Exactly 1 undo snapshot
    });

    test('19. Snap toggle OFF disables candidate magnetization', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final lineA = LineFeature.fromPoints(
        id: 100,
        projectId: projectAId,
        name: 'Road A',
        category: 'Road',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5910, 98.6700),
        ],
      );

      final lineB = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 200,
        projectId: projectAId,
        name: 'Road B Target',
        category: 'Road',
        points: const [
          LatLng(3.5950, 98.6750),
          LatLng(3.5960, 98.6750),
        ],
      ));

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(lineA);

      // Disable snapping
      notifier.toggleSnapping(false);
      expect(container.read(geometryEditorProvider).isSnappingEnabled, isFalse);

      notifier.startDraggingVertex(1);

      final targetVertex = const LatLng(3.5950, 98.6750);
      final targetOffset = testCamera.latLngToScreenOffset(targetVertex);
      final nearOffset = Offset(targetOffset.dx + 4.0, targetOffset.dy + 4.0);
      final rawDragLatLng = testCamera.screenOffsetToLatLng(nearOffset);

      notifier.updateDraggingVertex(
        rawDragLatLng,
        camera: testCamera,
        screenOffset: nearOffset,
        candidateFeatures: [lineB],
      );

      final state = container.read(geometryEditorProvider);
      expect(state.isSnapped, isFalse);
      expect(state.workingPoints[1], rawDragLatLng); // Stays at raw pointer, no snap
    });

    test('20. Snap toggle ON enables magnetization immediately', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final line = LineFeature.fromPoints(
        id: 100,
        projectId: projectAId,
        name: 'Road A',
        category: 'Road',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5910, 98.6700),
        ],
      );

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(line);

      notifier.toggleSnapping(false);
      expect(container.read(geometryEditorProvider).isSnappingEnabled, isFalse);

      notifier.toggleSnapping(true);
      expect(container.read(geometryEditorProvider).isSnappingEnabled, isTrue);
    });
  });

  // ══════════════════════════════════════════════════════════════════════
  // GROUP E: DOMAIN INTEGRATION (PHASE 18, PHASE 19, GENERAL GIS)
  // ══════════════════════════════════════════════════════════════════════
  group('Phase 20 — E. Domain Integration & Persistence', () {
    test('21. Phase 18 Block compatibility: snapping Block polygon vertex to Road line', () {
      final blockPolygon = PolygonFeature.fromPoints(
        id: 301,
        projectId: projectAId,
        name: 'Blok OP-A1',
        category: 'Block',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5920, 98.6700),
          LatLng(3.5920, 98.6720),
          LatLng(3.5900, 98.6720),
        ],
      );

      final roadFeature = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 501,
        projectId: projectAId,
        name: 'Jalan Utama 1',
        category: 'Road Main',
        points: const [
          LatLng(3.5920, 98.6650),
          LatLng(3.5920, 98.6750),
        ],
      ));

      final state = GeometryEditorState.fromPolygon(blockPolygon);
      expect(state.isActive, isTrue);

      final targetOffset = testCamera.latLngToScreenOffset(const LatLng(3.5920, 98.6700));

      final snap = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: targetOffset,
        dragLatLng: const LatLng(3.5920, 98.6700),
        candidateFeatures: [roadFeature],
        camera: testCamera,
        activeProjectId: projectAId,
        activeFeatureId: 'poly_301',
        activeVertexIndex: 1,
        isPolygon: true,
      );

      expect(snap, isNotNull);
      expect(snap!.targetFeatureId, 'line_501');
    });

    test('22. Phase 19 Infrastructure compatibility: snapping Culvert point to Drain line', () {
      final drainFeature = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 601,
        projectId: projectAId,
        name: 'Parit Primer 1',
        category: 'Drain Primary',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5940, 98.6700),
        ],
      ));

      final culvertPoint = PointGisFeature.fromWaypoint(Waypoint(
        id: 701,
        projectId: projectAId,
        name: 'Gorong-gorong G-01',
        category: 'Culvert',
        latitude: 3.5920,
        longitude: 98.67005,
        createdAt: DateTime.now(),
      ));

      final culvertOffset = testCamera.latLngToScreenOffset(LatLng(culvertPoint.latitude, culvertPoint.longitude));

      final snap = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: culvertOffset,
        dragLatLng: LatLng(culvertPoint.latitude, culvertPoint.longitude),
        candidateFeatures: [drainFeature],
        camera: testCamera,
        activeProjectId: projectAId,
        activeFeatureId: culvertPoint.id,
      );

      expect(snap, isNotNull);
      expect(snap!.type, SnapTargetType.edge);
      expect(snap.snappedPoint.latitude, closeTo(3.5920, 0.0001));
    });

    test('23. General GIS compatibility (standard line & polygon without plantation tags)', () {
      final generalConfig = ProjectConfiguration.general();
      expect(generalConfig.toCapabilities().enableSnapping, isTrue);
      expect(generalConfig.toCapabilities().isPlantation, isFalse);

      final generalLine = LineGisFeature.fromLine(LineFeature.fromPoints(
        id: 801,
        projectId: projectBId,
        name: 'Survey Track 1',
        category: 'General Line',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5930, 98.6700),
        ],
      ));

      final generalSnap = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: testCamera.latLngToScreenOffset(const LatLng(3.5900, 98.6700)),
        dragLatLng: const LatLng(3.5900, 98.6700),
        candidateFeatures: [generalLine],
        camera: testCamera,
        activeProjectId: projectBId,
      );

      expect(generalSnap, isNotNull);
      expect(generalSnap!.targetFeatureId, 'line_801');
    });

    test('24. Dynamic attributes preservation during snapping and save', () async {
      final db = TrackDatabase.instance;
      final line = LineFeature.fromPoints(
        id: null,
        projectId: projectAId,
        name: 'Road With Attributes',
        category: 'Road Collection',
        description: 'Paved collection road',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5920, 98.6700),
        ],
        colorValue: 0xFFFF5722,
        strokeWidth: 3.5,
        customAttributes: {
          'road_condition': 'good',
          'width_meters': 6.0,
          'surface_type': 'laterite',
        },
      );
      final lineId = await db.insertLine(line);

      final lines = await db.getLinesByProject(projectAId);
      final lineFromDb = lines.firstWhere((l) => l.id == lineId);
      expect(lineFromDb.customAttributes['surface_type'], 'laterite');

      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(lineFromDb);

      // Perform a drag & snap
      notifier.startDraggingVertex(1);
      notifier.updateDraggingVertex(const LatLng(3.5930, 98.6700));
      notifier.finishDraggingVertex();

      final saved = await notifier.save();
      expect(saved, isTrue);

      final updatedLines = await db.getLinesByProject(projectAId);
      final updatedLine = updatedLines.firstWhere((l) => l.id == lineId);
      expect(updatedLine.points[1].latitude, closeTo(3.5930, 0.0001));
      // Dynamic attributes remain 100% intact
      expect(updatedLine.customAttributes['road_condition'], 'good');
      expect(updatedLine.customAttributes['surface_type'], 'laterite');
      expect(updatedLine.customAttributes['width_meters'], 6.0);
    });

    test('25. Persistence after save & reload via TrackDatabase V12', () async {
      final db = TrackDatabase.instance;
      final poly = PolygonFeature.fromPoints(
        id: null,
        projectId: projectAId,
        name: 'Block OP-01 Saved',
        category: 'Block',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5920, 98.6700),
          LatLng(3.5920, 98.6720),
          LatLng(3.5900, 98.6720),
        ],
        fillColorValue: 0x334CAF50,
        strokeColorValue: 0xFF2E7D32,
      );
      final polyId = await db.insertArea(poly);

      final areas = await db.getAreasByProject(projectAId);
      final polyFromDb = areas.firstWhere((a) => a.id == polyId);

      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingPolygon(polyFromDb);

      // Drag vertex 2
      notifier.startDraggingVertex(2);
      notifier.updateDraggingVertex(const LatLng(3.5925, 98.6725));
      notifier.finishDraggingVertex();

      final saved = await notifier.save();
      expect(saved, isTrue);

      // Reload from DB and verify persistence
      final reloadedAreas = await db.getAreasByProject(projectAId);
      final reloaded = reloadedAreas.firstWhere((a) => a.id == polyId);
      expect(reloaded.points[2].latitude, closeTo(3.5925, 0.0001));
      expect(reloaded.areaSquareMeters, greaterThan(0));
    });
  });
}
