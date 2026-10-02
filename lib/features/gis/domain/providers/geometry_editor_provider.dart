import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../models/geometry_editor_state.dart';
import '../models/gis_feature.dart';
import '../models/line_feature.dart';
import '../models/polygon_feature.dart';
import '../services/spatial_snap_engine.dart';
import 'gis_providers.dart';
import '../../../projects/domain/providers/project_providers.dart';
import '../../../markers/domain/providers/markers_providers.dart';

/// Notifier managing post-save geometry vertex editing session lifecycle with Core Spatial Snapping.
class GeometryEditorNotifier extends StateNotifier<GeometryEditorState> {
  final Ref _ref;

  GeometryEditorNotifier(this._ref) : super(const GeometryEditorState());

  /// Toggles or sets spatial snapping capability for the active edit session.
  void toggleSnapping([bool? enabled]) {
    final nextState = enabled ?? !state.isSnappingEnabled;
    state = state.copyWith(
      isSnappingEnabled: nextState,
      clearActiveSnapResult: !nextState,
    );
  }

  /// Configures screen-space snapping tolerances.
  void setSnapTolerance({double? vertexTolerance, double? edgeTolerance}) {
    state = state.copyWith(
      vertexSnapTolerance: vertexTolerance ?? state.vertexSnapTolerance,
      edgeSnapTolerance: edgeTolerance ?? state.edgeSnapTolerance,
    );
  }

  /// Gathers all in-memory GIS features belonging to the active project for candidate search.
  List<GisFeature> getCandidateFeatures() {
    final activeProjectId = _ref.read(activeProjectIdProvider);
    final List<GisFeature> list = [];

    // 1. Project Lines
    final lines = _ref.read(linesProvider).valueOrNull ?? [];
    for (final l in lines) {
      if (l.projectId.isEmpty ||
          l.projectId == '00000000-0000-0000-0000-000000000001' ||
          l.projectId == activeProjectId) {
        list.add(LineGisFeature.fromLine(l));
      }
    }

    // 2. Project Polygons / Areas
    final areas = _ref.read(areasProvider).valueOrNull ?? [];
    for (final a in areas) {
      if (a.projectId.isEmpty ||
          a.projectId == '00000000-0000-0000-0000-000000000001' ||
          a.projectId == activeProjectId) {
        list.add(PolygonGisFeature.fromPolygon(a));
      }
    }

    // 3. Project Waypoints / Points
    final waypoints = _ref.read(waypointsProvider).valueOrNull ?? [];
    for (final wp in waypoints) {
      if (wp.projectId.isEmpty ||
          wp.projectId == '00000000-0000-0000-0000-000000000001' ||
          wp.projectId == activeProjectId) {
        list.add(PointGisFeature.fromWaypoint(wp));
      }
    }

    return list;
  }

  /// Starts an editing session for a saved LineFeature.
  bool startEditingLine(LineFeature line) {
    final activeProjectId = _ref.read(activeProjectIdProvider);
    if (line.projectId.isNotEmpty &&
        line.projectId != '00000000-0000-0000-0000-000000000001' &&
        line.projectId != activeProjectId) {
      return false; // Project isolation violation
    }

    state = GeometryEditorState.fromLine(line, isSnappingEnabled: state.isSnappingEnabled);
    return true;
  }

  /// Starts an editing session for a saved PolygonFeature.
  bool startEditingPolygon(PolygonFeature polygon) {
    final activeProjectId = _ref.read(activeProjectIdProvider);
    if (polygon.projectId.isNotEmpty &&
        polygon.projectId != '00000000-0000-0000-0000-000000000001' &&
        polygon.projectId != activeProjectId) {
      return false; // Project isolation violation
    }

    state = GeometryEditorState.fromPolygon(polygon, isSnappingEnabled: state.isSnappingEnabled);
    return true;
  }

  /// Selects or deselects a specific vertex by its 0-based index.
  void selectVertex(int? index) {
    if (!state.isActive) return;
    if (index != null && (index < 0 || index >= state.workingPoints.length)) return;
    state = state.copyWith(selectedVertexIndex: index, clearSelectedVertex: index == null);
  }

  /// Begins a drag session on a vertex.
  /// Captures pre-drag snapshot into the undo stack.
  void startDraggingVertex(int index) {
    if (!state.isActive || index < 0 || index >= state.workingPoints.length) return;

    final updatedUndo = List<List<LatLng>>.from(state.undoStack)
      ..add(List<LatLng>.from(state.workingPoints));

    state = state.copyWith(
      draggingVertexIndex: index,
      selectedVertexIndex: index,
      undoStack: updatedUndo,
      redoStack: const [], // Clear redo stack on new action
      clearActiveSnapResult: true,
    );
  }

  /// Realtime movement update during active vertex drag with spatial snapping evaluation.
  void updateDraggingVertex(
    LatLng newLatLng, {
    MapCamera? camera,
    Offset? screenOffset,
    List<GisFeature>? candidateFeatures,
  }) {
    if (!state.isActive || state.draggingVertexIndex == null) return;
    final index = state.draggingVertexIndex!;
    if (index < 0 || index >= state.workingPoints.length) return;

    LatLng effectivePoint = newLatLng;
    SnapResult? snapResult;

    // Evaluate snapping if enabled and camera coordinate context is available
    if (state.isSnappingEnabled && camera != null && screenOffset != null) {
      final candidates = candidateFeatures ?? getCandidateFeatures();
      final activeProjId = state.projectId.isNotEmpty
          ? state.projectId
          : _ref.read(activeProjectIdProvider);

      final activeFeatId = state.featureId != null
          ? (state.isLine ? 'line_${state.featureId}' : 'poly_${state.featureId}')
          : null;

      snapResult = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: screenOffset,
        dragLatLng: newLatLng,
        candidateFeatures: candidates,
        camera: camera,
        activeProjectId: activeProjId,
        activeFeatureId: activeFeatId,
        activeVertexIndex: index,
        workingPoints: state.workingPoints,
        isPolygon: state.isPolygon,
        vertexTolerancePixels: state.vertexSnapTolerance,
        edgeTolerancePixels: state.edgeSnapTolerance,
      );

      if (snapResult != null) {
        effectivePoint = snapResult.snappedPoint;
      }
    }

    final updated = List<LatLng>.from(state.workingPoints);
    updated[index] = effectivePoint;

    final recalculated = state.recalculate(updated);
    state = recalculated.copyWith(
      draggingVertexIndex: index,
      selectedVertexIndex: index,
      activeSnapResult: snapResult,
      clearActiveSnapResult: snapResult == null,
    );
  }

  /// Commits the dragged vertex coordinate and exits drag mode.
  void finishDraggingVertex() {
    if (!state.isActive) return;
    state = state.copyWith(
      clearDragging: true,
      clearActiveSnapResult: true,
    );
  }

  /// Inserts a new vertex at the given index (e.g. from midpoint tap).
  void insertVertexAt(int index, LatLng latLng) {
    if (!state.isActive || index < 0 || index > state.workingPoints.length) return;

    final updatedUndo = List<List<LatLng>>.from(state.undoStack)
      ..add(List<LatLng>.from(state.workingPoints));

    final updatedPoints = List<LatLng>.from(state.workingPoints)..insert(index, latLng);
    final recalculated = state.recalculate(updatedPoints);

    state = recalculated.copyWith(
      selectedVertexIndex: index,
      undoStack: updatedUndo,
      redoStack: const [],
      clearActiveSnapResult: true,
    );
  }

  /// Deletes the vertex at the given index or the currently selected vertex.
  bool deleteVertex({int? index}) {
    if (!state.isActive) return false;
    final targetIndex = index ?? state.selectedVertexIndex;
    if (targetIndex == null || targetIndex < 0 || targetIndex >= state.workingPoints.length) {
      return false;
    }

    if (state.workingPoints.length <= state.minRequiredVertices) {
      return false; // Cannot violate minimum points requirement
    }

    final updatedUndo = List<List<LatLng>>.from(state.undoStack)
      ..add(List<LatLng>.from(state.workingPoints));

    final updatedPoints = List<LatLng>.from(state.workingPoints)..removeAt(targetIndex);
    final recalculated = state.recalculate(updatedPoints);

    state = recalculated.copyWith(
      clearSelectedVertex: true,
      undoStack: updatedUndo,
      redoStack: const [],
      clearActiveSnapResult: true,
    );
    return true;
  }

  /// Reverts the most recent geometry mutation.
  void undo() {
    if (!state.isActive || !state.canUndo) return;

    final undoStackCopy = List<List<LatLng>>.from(state.undoStack);
    final previousPoints = undoStackCopy.removeLast();

    final redoStackCopy = List<List<LatLng>>.from(state.redoStack)
      ..add(List<LatLng>.from(state.workingPoints));

    final recalculated = state.recalculate(previousPoints);
    state = recalculated.copyWith(
      clearSelectedVertex: true,
      clearDragging: true,
      clearActiveSnapResult: true,
      undoStack: undoStackCopy,
      redoStack: redoStackCopy,
    );
  }

  /// Reapplies the most recently undone geometry mutation.
  void redo() {
    if (!state.isActive || !state.canRedo) return;

    final redoStackCopy = List<List<LatLng>>.from(state.redoStack);
    final nextPoints = redoStackCopy.removeLast();

    final undoStackCopy = List<List<LatLng>>.from(state.undoStack)
      ..add(List<LatLng>.from(state.workingPoints));

    final recalculated = state.recalculate(nextPoints);
    state = recalculated.copyWith(
      clearSelectedVertex: true,
      clearDragging: true,
      clearActiveSnapResult: true,
      undoStack: undoStackCopy,
      redoStack: redoStackCopy,
    );
  }

  /// Cancels editing session and discards all changes.
  void cancel() {
    state = const GeometryEditorState();
  }

  /// Commits updated geometry to SQLite via single UPDATE transaction.
  Future<bool> save() async {
    if (!state.isActive || !state.isValid || state.isSaving || state.featureId == null) {
      return false;
    }

    state = state.copyWith(isSaving: true);

    try {
      if (state.isLine) {
        final updatedLine = LineFeature(
          id: state.featureId,
          projectId: state.projectId,
          name: state.featureName,
          category: state.category,
          description: state.description,
          points: List<LatLng>.from(state.workingPoints),
          lengthMeters: state.lengthMeters,
          colorValue: state.colorValue,
          strokeWidth: state.strokeWidth,
          customAttributes: state.customAttributes,
          createdAt: DateTime.now(), // Original creation time preserved in DB update
          updatedAt: DateTime.now(),
        );

        await _ref.read(linesProvider.notifier).updateLine(updatedLine);
      } else if (state.isPolygon) {
        final updatedPolygon = PolygonFeature(
          id: state.featureId,
          projectId: state.projectId,
          name: state.featureName,
          category: state.category,
          description: state.description,
          points: List<LatLng>.from(state.workingPoints),
          areaSquareMeters: state.areaSquareMeters,
          perimeterMeters: state.perimeterMeters,
          fillColorValue: state.fillColorValue ?? 0x334CAF50,
          strokeColorValue: state.colorValue,
          strokeWidth: state.strokeWidth,
          customAttributes: state.customAttributes,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        await _ref.read(areasProvider.notifier).updateArea(updatedPolygon);
      }

      state = const GeometryEditorState();
      return true;
    } catch (e) {
      state = state.copyWith(isSaving: false, validationError: 'Gagal menyimpan geometri: $e');
      return false;
    }
  }
}

final geometryEditorProvider =
    StateNotifierProvider<GeometryEditorNotifier, GeometryEditorState>((ref) {
  return GeometryEditorNotifier(ref);
});
