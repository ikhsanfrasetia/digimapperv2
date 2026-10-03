import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/models/geometry_editor_state.dart';
import 'package:geotrack/features/gis/domain/providers/geometry_editor_provider.dart';
import 'package:geotrack/features/gis/domain/services/geometry_hit_tester.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/domain/services/project_safety_interlock.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'helpers/test_db_helper.dart';

void main() {
  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('phase3b_geometry_editor');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  const projectAId = '3b-project-a-uuid-0001';
  const projectBId = '3b-project-b-uuid-0002';

  setUp(() async {
    final db = TrackDatabase.instance;
    await db.deleteProject(projectAId);
    await db.deleteProject(projectBId);

    await db.insertProject(Project(
      id: projectAId,
      name: 'Project 3B Alpha',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));

    await db.insertProject(Project(
      id: projectBId,
      name: 'Project 3B Beta',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));
  });

  tearDown(() async {
    final db = TrackDatabase.instance;
    await db.deleteProject(projectAId);
    await db.deleteProject(projectBId);
  });

  group('Phase 3B — GeometryEditorState & Logic Unit Tests', () {
    test('1. LineFeature initialization & metric computation in GeometryEditorState', () {
      final line = LineFeature.fromPoints(
        id: 101,
        projectId: projectAId,
        name: 'Batas Blok 1',
        category: 'Boundary',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5950, 98.6700),
          LatLng(3.6000, 98.6700),
        ],
      );

      final state = GeometryEditorState.fromLine(line);

      expect(state.isActive, isTrue);
      expect(state.isLine, isTrue);
      expect(state.isPolygon, isFalse);
      expect(state.featureId, 101);
      expect(state.vertexCount, 3);
      expect(state.lengthMeters, greaterThan(1000));
      expect(state.canUndo, isFalse);
      expect(state.canRedo, isFalse);
      expect(state.isDirty, isFalse);
      expect(state.isValid, isTrue);
    });

    test('2. PolygonFeature initialization & metric computation in GeometryEditorState', () {
      final polygon = PolygonFeature.fromPoints(
        id: 202,
        projectId: projectAId,
        name: 'Blok Sawit A1',
        category: 'Estate',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.5950, 98.6700),
          LatLng(3.5950, 98.6750),
          LatLng(3.5900, 98.6750),
        ],
      );

      final state = GeometryEditorState.fromPolygon(polygon);

      expect(state.isActive, isTrue);
      expect(state.isPolygon, isTrue);
      expect(state.featureId, 202);
      expect(state.vertexCount, 4);
      expect(state.areaHectares, greaterThan(0));
      expect(state.perimeterMeters, greaterThan(0));
      expect(state.isValid, isTrue);
      expect(state.validationError, isNull);
    });

    test('3. Vertex dragging and metric recalculation', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final line = LineFeature.fromPoints(
        id: 101,
        projectId: projectAId,
        name: 'Jalan Utama',
        category: 'Road',
        points: const [
          LatLng(3.5900, 98.6700),
          LatLng(3.6000, 98.6700),
        ],
      );

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(line);

      final initialLength = container.read(geometryEditorProvider).lengthMeters;

      // Start drag on vertex 1
      notifier.startDraggingVertex(1);
      expect(container.read(geometryEditorProvider).isDragging, isTrue);
      expect(container.read(geometryEditorProvider).canUndo, isTrue); // Pre-drag snapshot pushed

      // Move vertex 1 further north
      notifier.updateDraggingVertex(const LatLng(3.6100, 98.6700));
      final updatedLength = container.read(geometryEditorProvider).lengthMeters;
      expect(updatedLength, greaterThan(initialLength));
      expect(container.read(geometryEditorProvider).isDirty, isTrue);

      // Finish drag
      notifier.finishDraggingVertex();
      expect(container.read(geometryEditorProvider).isDragging, isFalse);
    });

    test('4. Midpoint insertion (Add Vertex) calculates correct index and sequence', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final line = LineFeature.fromPoints(
        id: 101,
        projectId: projectAId,
        name: 'Garis Batas',
        category: 'Boundary',
        points: const [
          LatLng(3.5000, 98.5000),
          LatLng(3.6000, 98.5000),
        ],
      );

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(line);

      final midpoints = container.read(geometryEditorProvider).midpoints;
      expect(midpoints.length, 1);
      expect(midpoints.first.insertIndex, 1);
      expect(midpoints.first.latLng.latitude, closeTo(3.5500, 0.0001));

      // Insert midpoint
      notifier.insertVertexAt(midpoints.first.insertIndex, midpoints.first.latLng);
      final state = container.read(geometryEditorProvider);
      expect(state.vertexCount, 3);
      expect(state.workingPoints[1].latitude, closeTo(3.5500, 0.0001));
      expect(state.canUndo, isTrue);
    });

    test('5. Vertex deletion with minimum point protection', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final line = LineFeature.fromPoints(
        id: 101,
        projectId: projectAId,
        name: 'Jalur Pipa',
        category: 'Pipeline',
        points: const [
          LatLng(3.5000, 98.5000),
          LatLng(3.5500, 98.5000),
          LatLng(3.6000, 98.5000),
        ],
      );

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(line);
      expect(container.read(geometryEditorProvider).vertexCount, 3);

      // Delete vertex 1 (middle)
      final deleted = notifier.deleteVertex(index: 1);
      expect(deleted, isTrue);
      expect(container.read(geometryEditorProvider).vertexCount, 2);

      // Attempt to delete when count is at minimum (2 points for line)
      final deletedBlocked = notifier.deleteVertex(index: 0);
      expect(deletedBlocked, isFalse);
      expect(container.read(geometryEditorProvider).vertexCount, 2);
    });

    test('6. Bidirectional Undo and Redo operations', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final line = LineFeature.fromPoints(
        id: 101,
        projectId: projectAId,
        name: 'Garis Uji Undo',
        category: 'Test',
        points: const [
          LatLng(3.5000, 98.5000),
          LatLng(3.6000, 98.5000),
        ],
      );

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(line);

      // Action 1: Insert vertex
      notifier.insertVertexAt(1, const LatLng(3.5500, 98.5500));
      expect(container.read(geometryEditorProvider).vertexCount, 3);

      // Action 2: Drag vertex 1
      notifier.startDraggingVertex(1);
      notifier.updateDraggingVertex(const LatLng(3.5500, 98.5800));
      notifier.finishDraggingVertex();

      // Undo Action 2
      notifier.undo();
      expect(container.read(geometryEditorProvider).workingPoints[1], const LatLng(3.5500, 98.5500));
      expect(container.read(geometryEditorProvider).canRedo, isTrue);

      // Undo Action 1
      notifier.undo();
      expect(container.read(geometryEditorProvider).vertexCount, 2);

      // Redo Action 1
      notifier.redo();
      expect(container.read(geometryEditorProvider).vertexCount, 3);
      expect(container.read(geometryEditorProvider).workingPoints[1], const LatLng(3.5500, 98.5500));

      // Redo Action 2
      notifier.redo();
      expect(container.read(geometryEditorProvider).workingPoints[1], const LatLng(3.5500, 98.5800));
    });

    test('7. Polygon self-intersection validation and block save', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      // Start with square: (0,0), (2,2), (0,2), (2,0) with vertex 1 at (0,2)
      final polygon = PolygonFeature.fromPoints(
        id: 202,
        projectId: projectAId,
        name: 'Area Uji Topologi',
        category: 'Test',
        points: const [
          LatLng(0.0, 0.0),
          LatLng(0.0, 2.0),
          LatLng(2.0, 2.0),
          LatLng(2.0, 0.0),
        ],
      );

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingPolygon(polygon);
      expect(container.read(geometryEditorProvider).isValid, isTrue);

      // Drag vertex 1 from (0,2) to (2,2) and vertex 2 from (2,2) to (0,2) -> crossing diagonals
      notifier.startDraggingVertex(1);
      notifier.updateDraggingVertex(const LatLng(2.0, 2.0));
      notifier.finishDraggingVertex();

      notifier.startDraggingVertex(2);
      notifier.updateDraggingVertex(const LatLng(0.0, 2.0));
      notifier.finishDraggingVertex();

      final state = container.read(geometryEditorProvider);
      expect(state.validationError, isNotNull);
      expect(state.isValid, isFalse);
    });

    test('8. GeometryHitTester detects tapped polygon via ray-casting', () {
      const polygon = [
        LatLng(3.5000, 98.5000),
        LatLng(3.5000, 98.6000),
        LatLng(3.6000, 98.6000),
        LatLng(3.6000, 98.5000),
      ];

      // Point inside
      expect(GeometryHitTester.isPointInPolygon(const LatLng(3.5500, 98.5500), polygon), isTrue);

      // Point outside
      expect(GeometryHitTester.isPointInPolygon(const LatLng(3.7000, 98.5500), polygon), isFalse);
    });
  });

  group('Phase 3B — Integration, Persistence & Project Isolation Tests', () {
    test('9. Save modified LineFeature persists single SQLite UPDATE', () async {
      final db = TrackDatabase.instance;
      final lineId = await db.insertLine(LineFeature.fromPoints(
        projectId: projectAId,
        name: 'Garis Survei A',
        category: 'Survey',
        points: const [
          LatLng(3.5000, 98.5000),
          LatLng(3.6000, 98.5000),
        ],
      ));

      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final initialLine = await db.getLineById(lineId);
      expect(initialLine, isNotNull);

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(initialLine!);

      // Drag vertex 1 to new position
      notifier.startDraggingVertex(1);
      notifier.updateDraggingVertex(const LatLng(3.7500, 98.5000));
      notifier.finishDraggingVertex();

      // Commit Save
      final saveResult = await notifier.save();
      expect(saveResult, isTrue);

      // Verify DB reflects updated coordinates and length
      final updatedLine = await db.getLineById(lineId);
      expect(updatedLine, isNotNull);
      expect(updatedLine!.points.length, 2);
      expect(updatedLine.points[1].latitude, 3.7500);
      expect(updatedLine.lengthMeters, greaterThan(initialLine.lengthMeters));
      expect(updatedLine.projectId, projectAId); // Project ID preserved
    });

    test('10. Save modified PolygonFeature persists single SQLite UPDATE with recalculated area', () async {
      final db = TrackDatabase.instance;
      final areaId = await db.insertArea(PolygonFeature.fromPoints(
        projectId: projectAId,
        name: 'Blok Kebun A',
        category: 'Estate',
        points: const [
          LatLng(3.5000, 98.5000),
          LatLng(3.5000, 98.6000),
          LatLng(3.6000, 98.6000),
          LatLng(3.6000, 98.5000),
        ],
      ));

      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final initialArea = await db.getAreaById(areaId);
      expect(initialArea, isNotNull);

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingPolygon(initialArea!);

      // Expand polygon by moving vertex 2
      notifier.startDraggingVertex(2);
      notifier.updateDraggingVertex(const LatLng(3.7000, 98.7000));
      notifier.finishDraggingVertex();

      // Commit Save
      final saveResult = await notifier.save();
      expect(saveResult, isTrue);

      final updatedArea = await db.getAreaById(areaId);
      expect(updatedArea, isNotNull);
      expect(updatedArea!.areaSquareMeters, greaterThan(initialArea.areaSquareMeters));
      expect(updatedArea.projectId, projectAId);
    });

    test('11. Project Isolation: Editing feature belonging to Project B while in Project A is BLOCKED', () async {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final foreignLine = LineFeature.fromPoints(
        id: 999,
        projectId: projectBId, // Project B feature
        name: 'Garis Rahasia B',
        category: 'Secret',
        points: const [
          LatLng(3.5000, 98.5000),
          LatLng(3.6000, 98.5000),
        ],
      );

      final notifier = container.read(geometryEditorProvider.notifier);
      final allowed = notifier.startEditingLine(foreignLine);

      expect(allowed, isFalse);
      expect(container.read(geometryEditorProvider).isActive, isFalse);
    });

    test('12. ProjectSafetyInterlock BLOCKS project switching when geometry editing is active', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      // Initially idle -> safe
      final initialCheck = ProjectSafetyInterlock.check(container);
      expect(initialCheck.isBlocked, isFalse);

      // Start editing
      final line = LineFeature.fromPoints(
        id: 101,
        projectId: projectAId,
        name: 'Garis Aktif',
        category: 'Road',
        points: const [
          LatLng(3.5000, 98.5000),
          LatLng(3.6000, 98.5000),
        ],
      );
      container.read(geometryEditorProvider.notifier).startEditingLine(line);

      // Now active -> blocked by safety interlock
      final activeCheck = ProjectSafetyInterlock.check(container);
      expect(activeCheck.isBlocked, isTrue);
      expect(activeCheck.activityTitle, contains('Edit Geometri'));

      // Cancel editing -> safe again
      container.read(geometryEditorProvider.notifier).cancel();
      final afterCancelCheck = ProjectSafetyInterlock.check(container);
      expect(afterCancelCheck.isBlocked, isFalse);
    });
  });
}
