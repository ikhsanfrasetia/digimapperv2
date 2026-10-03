import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../models/gis_feature.dart';
import '../models/line_feature.dart';
import '../models/polygon_feature.dart';
import '../models/measurement_state.dart';
import '../services/geojson_service.dart';
import '../services/spatial_snap_engine.dart';
import '../../../tracking/data/track_database.dart';
import '../../../markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';

// ==================== MEASUREMENT NOTIFIER ====================

class MeasurementNotifier extends StateNotifier<MeasurementState> {
  final Ref? _ref;

  MeasurementNotifier([this._ref]) : super(const MeasurementState());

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

  void startMode(MeasurementMode mode, {bool? isAutoSnapEnabled}) {
    state = MeasurementState.start(
      mode,
      isAutoSnapEnabled: isAutoSnapEnabled ?? state.isAutoSnapEnabled,
    );
  }

  void addPoint(
    LatLng point, {
    MapCamera? camera,
    Offset? screenOffset,
    List<GisFeature>? candidateFeatures,
    String? activeProjectId,
  }) {
    if (!state.isActive) return;

    LatLng effectivePoint = point;
    SnapResult? snapResult;

    if (state.isAutoSnapEnabled && camera != null) {
      final effectiveOffset = screenOffset ?? camera.latLngToScreenOffset(point);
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

    state = state.addPoint(effectivePoint, snapResult: snapResult);
  }

  void undoPoint() {
    if (!state.isActive) return;
    state = state.undoPoint();
  }

  void finish() {
    if (!state.isActive) return;
    state = state.finish();
  }

  void clear() {
    if (!state.isActive) return;
    state = state.clear();
  }

  void stop() {
    state = state.reset();
  }
}

final measurementProvider = StateNotifierProvider<MeasurementNotifier, MeasurementState>((ref) {
  return MeasurementNotifier(ref);
});

// ==================== LINES DATABASE PROVIDER ====================

class LinesNotifier extends StateNotifier<AsyncValue<List<LineFeature>>> {
  final TrackDatabase _db;
  final String _projectId;

  LinesNotifier(this._db, this._projectId) : super(const AsyncValue.loading()) {
    loadLines();
  }

  Future<void> loadLines() async {
    try {
      final lines = await _db.getLinesByProject(_projectId);
      if (!mounted) return;
      state = AsyncValue.data(lines);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<int> addLine(LineFeature line) async {
    final scopedLine = (line.projectId.isEmpty || line.projectId == '00000000-0000-0000-0000-000000000001')
        ? line.copyWith(projectId: _projectId)
        : line;
    final id = await _db.insertLine(scopedLine);
    await loadLines();
    return id;
  }

  Future<void> updateLine(LineFeature line) async {
    await _db.updateLineScoped(line, _projectId);
    await loadLines();
  }

  Future<void> deleteLine(int id) async {
    await _db.deleteLineScoped(id, _projectId);
    await loadLines();
  }
}

final linesProvider = StateNotifierProvider<LinesNotifier, AsyncValue<List<LineFeature>>>((ref) {
  final activeProjectId = ref.watch(activeProjectIdProvider);
  return LinesNotifier(TrackDatabase.instance, activeProjectId);
});

// ==================== AREAS DATABASE PROVIDER ====================

class AreasNotifier extends StateNotifier<AsyncValue<List<PolygonFeature>>> {
  final TrackDatabase _db;
  final String _projectId;

  AreasNotifier(this._db, this._projectId) : super(const AsyncValue.loading()) {
    loadAreas();
  }

  Future<void> loadAreas() async {
    try {
      final areas = await _db.getAreasByProject(_projectId);
      if (!mounted) return;
      state = AsyncValue.data(areas);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<int> addArea(PolygonFeature area) async {
    final scopedArea = (area.projectId.isEmpty || area.projectId == '00000000-0000-0000-0000-000000000001')
        ? area.copyWith(projectId: _projectId)
        : area;
    final id = await _db.insertArea(scopedArea);
    await loadAreas();
    return id;
  }

  Future<void> updateArea(PolygonFeature area) async {
    await _db.updateAreaScoped(area, _projectId);
    await loadAreas();
  }

  Future<void> deleteArea(int id) async {
    await _db.deleteAreaScoped(id, _projectId);
    await loadAreas();
  }
}

final areasProvider = StateNotifierProvider<AreasNotifier, AsyncValue<List<PolygonFeature>>>((ref) {
  final activeProjectId = ref.watch(activeProjectIdProvider);
  return AreasNotifier(TrackDatabase.instance, activeProjectId);
});

// ==================== GEOJSON IMPORTED FEATURES ====================

final geoJsonFeaturesProvider = StateProvider<GeoJsonImportResult?>((ref) => null);
