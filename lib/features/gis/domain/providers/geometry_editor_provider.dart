import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../models/geometry_editor_state.dart';
import '../models/line_feature.dart';
import '../models/polygon_feature.dart';
import 'gis_providers.dart';
import '../../../projects/domain/providers/project_providers.dart';

/// Notifier managing post-save geometry vertex editing session lifecycle.
class GeometryEditorNotifier extends StateNotifier<GeometryEditorState> {
  final Ref _ref;

  GeometryEditorNotifier(this._ref) : super(const GeometryEditorState());

  /// Starts an editing session for a saved LineFeature.
  bool startEditingLine(LineFeature line) {
    final activeProjectId = _ref.read(activeProjectIdProvider);
    if (line.projectId.isNotEmpty &&
        line.projectId != '00000000-0000-0000-0000-000000000001' &&
        line.projectId != activeProjectId) {
      return false; // Project isolation violation
    }

    state = GeometryEditorState.fromLine(line);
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

    state = GeometryEditorState.fromPolygon(polygon);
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
    );
  }

  /// Realtime movement update during active vertex drag.
  void updateDraggingVertex(LatLng newLatLng) {
    if (!state.isActive || state.draggingVertexIndex == null) return;
    final index = state.draggingVertexIndex!;
    if (index < 0 || index >= state.workingPoints.length) return;

    final updated = List<LatLng>.from(state.workingPoints);
    updated[index] = newLatLng;

    final recalculated = state.recalculate(updated);
    state = recalculated.copyWith(
      draggingVertexIndex: index,
      selectedVertexIndex: index,
    );
  }

  /// Commits the dragged vertex coordinate and exits drag mode.
  void finishDraggingVertex() {
    if (!state.isActive) return;
    state = state.copyWith(clearDragging: true);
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
