import 'package:latlong2/latlong.dart';
import '../services/gis_calculator.dart';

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

  const MeasurementState({
    this.mode = MeasurementMode.none,
    this.points = const [],
    this.totalDistanceMeters = 0.0,
    this.segmentDistances = const [],
    this.areaSquareMeters = 0.0,
    this.perimeterMeters = 0.0,
    this.isFinished = false,
  });

  bool get isActive => mode != MeasurementMode.none;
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
  }) {
    return MeasurementState(
      mode: mode ?? this.mode,
      points: points ?? this.points,
      totalDistanceMeters: totalDistanceMeters ?? this.totalDistanceMeters,
      segmentDistances: segmentDistances ?? this.segmentDistances,
      areaSquareMeters: areaSquareMeters ?? this.areaSquareMeters,
      perimeterMeters: perimeterMeters ?? this.perimeterMeters,
      isFinished: isFinished ?? this.isFinished,
    );
  }

  factory MeasurementState.start(MeasurementMode mode) {
    return MeasurementState(mode: mode, points: const [], isFinished: false);
  }

  MeasurementState addPoint(LatLng point) {
    final updatedPoints = List<LatLng>.from(points)..add(point);
    return _recalculate(updatedPoints, mode, isFinished);
  }

  MeasurementState undoPoint() {
    if (points.isEmpty) return this;
    final updatedPoints = List<LatLng>.from(points)..removeLast();
    return _recalculate(updatedPoints, mode, false);
  }

  MeasurementState finish() {
    return copyWith(isFinished: true);
  }

  MeasurementState clear() {
    return MeasurementState(mode: mode, points: const [], isFinished: false);
  }

  MeasurementState reset() {
    return const MeasurementState();
  }

  static MeasurementState _recalculate(List<LatLng> newPoints, MeasurementMode mode, bool finished) {
    if (mode == MeasurementMode.distance) {
      final calc = GisCalculator.calculatePolylineDistance(newPoints);
      return MeasurementState(
        mode: mode,
        points: newPoints,
        totalDistanceMeters: calc.totalDistance,
        segmentDistances: calc.segmentDistances,
        isFinished: finished,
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
      );
    }
    return MeasurementState(mode: mode, points: newPoints, isFinished: finished);
  }
}
