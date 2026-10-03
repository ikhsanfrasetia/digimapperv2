import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../models/gis_feature.dart';
import '../models/polygon_marking_state.dart';
import '../services/spatial_snap_engine.dart';
import 'gis_providers.dart';
import '../../../projects/domain/providers/project_providers.dart';
import '../../../markers/domain/providers/markers_providers.dart';

class PolygonMarkingNotifier extends StateNotifier<PolygonMarkingState> {
  final Ref? _ref;
  final List<List<PolygonCheckpoint>> _history = [];

  PolygonMarkingNotifier([this._ref]) : super(const PolygonMarkingState());

  /// Toggles or sets automatic spatial snapping.
  void toggleAutoSnap([bool? enabled]) {
    final nextState = enabled ?? !state.isAutoSnapEnabled;
    state = state.copyWith(
      isAutoSnapEnabled: nextState,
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
    if (_ref == null) return const [];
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

  void startMarking({bool? isAutoSnapEnabled}) {
    _history.clear();
    state = PolygonMarkingState.start(
      isAutoSnapEnabled: isAutoSnapEnabled ?? state.isAutoSnapEnabled,
    );
  }

  void addPoint(
    LatLng point, {
    double? accuracy,
    double? altitude,
    double? heading,
    MapCamera? camera,
    Offset? screenOffset,
    List<GisFeature>? candidateFeatures,
    String? activeProjectId,
  }) {
    if (!state.isActive) return;

    LatLng effectivePoint = point;
    SnapResult? snapResult;

    // Check auto-snap if enabled and camera context is available
    if (state.isAutoSnapEnabled && camera != null) {
      final effectiveOffset = screenOffset ?? camera.latLngToScreenOffset(point);

      // 1. Check Auto-Closure against starting vertex (when >= 3 points)
      if (state.checkpoints.length >= 3 && state.startPoint != null) {
        final startOffset = camera.latLngToScreenOffset(state.startPoint!.latLng);
        final distToStart = (effectiveOffset - startOffset).distance;
        if (distToStart <= state.vertexSnapTolerance) {
          // Auto-close polygon on first vertex tap
          HapticFeedback.mediumImpact();
          endAndClosePolygon();
          return;
        }
      }

      // 2. Evaluate Spatial Snapping against project candidates
      final candidates = candidateFeatures ?? getCandidateFeatures();
      final projId = activeProjectId ??
          _ref?.read(activeProjectIdProvider) ??
          '';

      snapResult = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: effectiveOffset,
        dragLatLng: point,
        candidateFeatures: candidates,
        camera: camera,
        activeProjectId: projId,
        vertexTolerancePixels: state.vertexSnapTolerance,
        edgeTolerancePixels: state.edgeSnapTolerance,
      );

      if (snapResult != null) {
        effectivePoint = snapResult.snappedPoint;
        HapticFeedback.lightImpact();
      }
    }

    _history.add(List<PolygonCheckpoint>.from(state.checkpoints));
    state = state.addCheckpoint(
      effectivePoint,
      accuracy: accuracy,
      altitude: altitude,
      heading: heading,
      snapResult: snapResult,
    );
  }

  /// Begins a drag session on a checkpoint (index > 0, non-start).
  /// Captures the pre-drag snapshot as exactly one undo history entry.
  void startDraggingCheckpoint(int index) {
    if (!state.isActive || index < 0 || index >= state.checkpoints.length) return;
    if (state.checkpoints[index].type == CheckpointType.start) return;

    _history.add(List<PolygonCheckpoint>.from(state.checkpoints));
    state = state.copyWith(draggingIndex: index, clearActiveSnapResult: true);
  }

  /// Realtime movement update during active drag with optional auto-snap assistance.
  void updateDraggingCheckpoint(
    LatLng newLatLng, {
    MapCamera? camera,
    Offset? screenOffset,
    List<GisFeature>? candidateFeatures,
    String? activeProjectId,
  }) {
    if (!state.isActive || state.draggingIndex == null) return;
    final index = state.draggingIndex!;

    LatLng effectivePoint = newLatLng;
    SnapResult? snapResult;

    if (state.isAutoSnapEnabled && camera != null) {
      final effectiveOffset = screenOffset ?? camera.latLngToScreenOffset(newLatLng);
      final candidates = candidateFeatures ?? getCandidateFeatures();
      final projId = activeProjectId ??
          _ref?.read(activeProjectIdProvider) ??
          '';

      snapResult = SpatialSnapEngine.evaluateSnap(
        dragScreenOffset: effectiveOffset,
        dragLatLng: newLatLng,
        candidateFeatures: candidates,
        camera: camera,
        activeProjectId: projId,
        activeVertexIndex: index,
        workingPoints: state.points,
        isPolygon: state.isClosed,
        vertexTolerancePixels: state.vertexSnapTolerance,
        edgeTolerancePixels: state.edgeSnapTolerance,
      );

      if (snapResult != null) {
        effectivePoint = snapResult.snappedPoint;
      }
    }

    state = state.moveCheckpoint(index, effectivePoint, snapResult: snapResult);
  }

  /// Commits the dragged checkpoint coordinate and exits drag mode.
  void finishDraggingCheckpoint() {
    if (!state.isActive) return;
    state = state.copyWith(clearDragging: true, clearActiveSnapResult: true);
  }

  void undoPoint() {
    if (!state.isActive) return;
    if (_history.isNotEmpty) {
      final prevCheckpoints = _history.removeLast();
      state = PolygonMarkingState.recalculate(
        prevCheckpoints,
        isClosed: false,
        isAutoSnapEnabled: state.isAutoSnapEnabled,
        vertexSnapTolerance: state.vertexSnapTolerance,
        edgeSnapTolerance: state.edgeSnapTolerance,
      );
    } else {
      state = state.undo();
    }
  }

  bool endAndClosePolygon() {
    if (!state.isActive) return false;
    _history.add(List<PolygonCheckpoint>.from(state.checkpoints));
    state = state.closeAndEnd();
    return state.isClosed;
  }

  void clearAll() {
    if (!state.isActive) return;
    _history.clear();
    state = PolygonMarkingState.start(isAutoSnapEnabled: state.isAutoSnapEnabled);
  }

  void cancel() {
    _history.clear();
    state = state.reset();
  }
}

final polygonMarkingProvider =
    StateNotifierProvider<PolygonMarkingNotifier, PolygonMarkingState>((ref) {
  return PolygonMarkingNotifier(ref);
});
