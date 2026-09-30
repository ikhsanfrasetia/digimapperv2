import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../models/line_feature.dart';
import '../models/polygon_feature.dart';
import '../models/measurement_state.dart';
import '../services/geojson_service.dart';
import '../../../tracking/data/track_database.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';

// ==================== MEASUREMENT NOTIFIER ====================

class MeasurementNotifier extends StateNotifier<MeasurementState> {
  MeasurementNotifier() : super(const MeasurementState());

  void startMode(MeasurementMode mode) {
    state = MeasurementState.start(mode);
  }

  void addPoint(LatLng point) {
    if (!state.isActive) return;
    state = state.addPoint(point);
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
  return MeasurementNotifier();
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
