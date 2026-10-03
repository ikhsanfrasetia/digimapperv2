import 'package:latlong2/latlong.dart';
import '../services/gis_calculator.dart';
import '../services/spatial_snap_engine.dart';

enum MeasurementMode {
  none,
  distance,
  area;

  String get label {
    switch (this) {
      case MeasurementMode.none:
        return 'Inactive';
      case MeasurementMode.distance:
        return 'MEASURE DISTANCE';
      case MeasurementMode.area:
        return 'MEASURE AREA';
    }
  }
}

class MeasurementState {
  final MeasurementMode mode;
  final List<LatLng> points;
  final double totalDistanceMeters;
  final List<double> segmentDistances;
  final double areaSquareMeters;
  final double perimeterMeters;
  final bool isFinished;

  /// Phase 27: Hybrid Auto-Snapping fields
  final bool isAutoSnapEnabled;
  final SnapResult? activeSnapResult;
  final double vertexSnapTolerance;
  final double edgeSnapTolerance;

  const MeasurementState({
    this.mode = MeasurementMode.none,
    this.points = const [],
    this.totalDistanceMeters = 0.0,
    this.segmentDistances = const [],
    this.areaSquareMeters = 0.0,
    this.perimeterMeters = 0.0,
    this.isFinished = false,
    this.isAutoSnapEnabled = true,
    this.activeSnapResult,
    this.vertexSnapTolerance = SpatialSnapEngine.defaultVertexTolerancePixels,
    this.edgeSnapTolerance = SpatialSnapEngine.defaultEdgeTolerancePixels,
  });

  bool get isActive => mode != MeasurementMode.none;
  bool get isSnapped => activeSnapResult != null;
  int get pointCount => points.length;

  double get areaHectares => areaSquareMeters / 10000.0;
  double get areaSquareKm => areaSquareMeters / 1000000.0;

  String get formattedDistance => GisCalculator.formatDistance(totalDistanceMeters);
  String get formattedAreaHa => GisCalculator.formatArea(areaSquareMeters, unit: 'ha');
  String get formattedAreaSqm => GisCalculator.formatArea(areaSquareMeters, unit: 'm²');
  String get formattedPerimeter => GisCalculator.formatDistance(perimeterMeters);

  MeasurementState copyWith({
    MeasurementMode? mode,
    List<LatLng>? points,
    double? totalDistanceMeters,
    List<double>? segmentDistances,
    double? areaSquareMeters,
    double? perimeterMeters,
    bool? isFinished,
    bool? isAutoSnapEnabled,
    SnapResult? activeSnapResult,
    bool clearActiveSnapResult = false,
    double? vertexSnapTolerance,
    double? edgeSnapTolerance,
  }) {
    return MeasurementState(
      mode: mode ?? this.mode,
      points: points ?? this.points,
      totalDistanceMeters: totalDistanceMeters ?? this.totalDistanceMeters,
      segmentDistances: segmentDistances ?? this.segmentDistances,
      areaSquareMeters: areaSquareMeters ?? this.areaSquareMeters,
      perimeterMeters: perimeterMeters ?? this.perimeterMeters,
      isFinished: isFinished ?? this.isFinished,
      isAutoSnapEnabled: isAutoSnapEnabled ?? this.isAutoSnapEnabled,
      activeSnapResult: clearActiveSnapResult ? null : (activeSnapResult ?? this.activeSnapResult),
      vertexSnapTolerance: vertexSnapTolerance ?? this.vertexSnapTolerance,
      edgeSnapTolerance: edgeSnapTolerance ?? this.edgeSnapTolerance,
    );
  }

  factory MeasurementState.start(MeasurementMode mode, {bool isAutoSnapEnabled = true}) {
    return MeasurementState(mode: mode, points: const [], isFinished: false, isAutoSnapEnabled: isAutoSnapEnabled);
  }

  MeasurementState addPoint(LatLng point, {SnapResult? snapResult}) {
    final updatedPoints = List<LatLng>.from(points)..add(point);
    return _recalculate(
      updatedPoints,
      mode,
      isFinished,
      isAutoSnapEnabled: isAutoSnapEnabled,
      activeSnapResult: snapResult,
      vertexSnapTolerance: vertexSnapTolerance,
      edgeSnapTolerance: edgeSnapTolerance,
    );
  }

  MeasurementState undoPoint() {
    if (points.isEmpty) return this;
    final updatedPoints = List<LatLng>.from(points)..removeLast();
    return _recalculate(
      updatedPoints,
      mode,
      false,
      isAutoSnapEnabled: isAutoSnapEnabled,
      vertexSnapTolerance: vertexSnapTolerance,
      edgeSnapTolerance: edgeSnapTolerance,
    );
  }

  MeasurementState finish() {
    return copyWith(isFinished: true);
  }

  MeasurementState clear() {
    return MeasurementState(mode: mode, points: const [], isFinished: false, isAutoSnapEnabled: isAutoSnapEnabled);
  }

  MeasurementState reset() {
    return const MeasurementState();
  }

  static MeasurementState _recalculate(
    List<LatLng> newPoints,
    MeasurementMode mode,
    bool finished, {
    bool isAutoSnapEnabled = true,
    SnapResult? activeSnapResult,
    double vertexSnapTolerance = SpatialSnapEngine.defaultVertexTolerancePixels,
    double edgeSnapTolerance = SpatialSnapEngine.defaultEdgeTolerancePixels,
  }) {
    if (mode == MeasurementMode.distance) {
      final calc = GisCalculator.calculatePolylineDistance(newPoints);
      return MeasurementState(
        mode: mode,
        points: newPoints,
        totalDistanceMeters: calc.totalDistance,
        segmentDistances: calc.segmentDistances,
        isFinished: finished,
        isAutoSnapEnabled: isAutoSnapEnabled,
        activeSnapResult: activeSnapResult,
        vertexSnapTolerance: vertexSnapTolerance,
        edgeSnapTolerance: edgeSnapTolerance,
      );
    } else if (mode == MeasurementMode.area) {
      final calc = GisCalculator.calculatePolygonAreaAndPerimeter(newPoints);
      return MeasurementState(
        mode: mode,
        points: newPoints,
        totalDistanceMeters: calc.perimeterMeters,
        areaSquareMeters: calc.areaSquareMeters,
        perimeterMeters: calc.perimeterMeters,
        isFinished: finished,
        isAutoSnapEnabled: isAutoSnapEnabled,
        activeSnapResult: activeSnapResult,
        vertexSnapTolerance: vertexSnapTolerance,
        edgeSnapTolerance: edgeSnapTolerance,
      );
    }
    return MeasurementState(
      mode: mode,
      points: newPoints,
      isFinished: finished,
      isAutoSnapEnabled: isAutoSnapEnabled,
      activeSnapResult: activeSnapResult,
      vertexSnapTolerance: vertexSnapTolerance,
      edgeSnapTolerance: edgeSnapTolerance,
    );
  }
}
