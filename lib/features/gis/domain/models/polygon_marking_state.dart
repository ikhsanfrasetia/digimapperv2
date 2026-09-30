import 'package:latlong2/latlong.dart';
import '../services/gis_calculator.dart';
import '../services/polygon_validator.dart';

enum CheckpointType {
  start,
  checkpoint,
  end;

  String get label {
    switch (this) {
      case CheckpointType.start:
        return 'START';
      case CheckpointType.checkpoint:
        return 'CHECKPOINT';
      case CheckpointType.end:
        return 'END';
    }
  }
}

class PolygonCheckpoint {
  final LatLng latLng;
  final int sequence; // 1-indexed
  final CheckpointType type;
  final String label;
  final DateTime timestamp;
  final double? accuracy;
  final double? altitude;
  final double? heading;

  const PolygonCheckpoint({
    required this.latLng,
    required this.sequence,
    required this.type,
    required this.label,
    required this.timestamp,
    this.accuracy,
    this.altitude,
    this.heading,
  });

  double get latitude => latLng.latitude;
  double get longitude => latLng.longitude;

  PolygonCheckpoint copyWith({
    LatLng? latLng,
    int? sequence,
    CheckpointType? type,
    String? label,
    DateTime? timestamp,
    double? accuracy,
    double? altitude,
    double? heading,
  }) {
    return PolygonCheckpoint(
      latLng: latLng ?? this.latLng,
      sequence: sequence ?? this.sequence,
      type: type ?? this.type,
      label: label ?? this.label,
      timestamp: timestamp ?? this.timestamp,
      accuracy: accuracy ?? this.accuracy,
      altitude: altitude ?? this.altitude,
      heading: heading ?? this.heading,
    );
  }
}

class PolygonMarkingState {
  final bool isActive;
  final List<PolygonCheckpoint> checkpoints;
  final bool isClosed;
  final double areaSquareMeters;
  final double perimeterMeters;
  final String? validationError;
  final int? draggingIndex;

  const PolygonMarkingState({
    this.isActive = false,
    this.checkpoints = const [],
    this.isClosed = false,
    this.areaSquareMeters = 0.0,
    this.perimeterMeters = 0.0,
    this.validationError,
    this.draggingIndex,
  });

  int get pointCount => checkpoints.length;
  bool get hasEnoughPoints => checkpoints.length >= 3;
  bool get isDragging => draggingIndex != null;
  List<LatLng> get points => checkpoints.map((c) => c.latLng).toList();

  PolygonCheckpoint? get startPoint => checkpoints.firstOrNull;
  PolygonCheckpoint? get endPoint => checkpoints.length >= 3 && isClosed ? checkpoints.last : null;

  double get areaHectares => areaSquareMeters / 10000.0;
  String get formattedAreaHa => GisCalculator.formatArea(areaSquareMeters, unit: 'ha');
  String get formattedAreaSqm => GisCalculator.formatArea(areaSquareMeters, unit: 'm²');
  String get formattedPerimeter => GisCalculator.formatDistance(perimeterMeters);

  PolygonMarkingState copyWith({
    bool? isActive,
    List<PolygonCheckpoint>? checkpoints,
    bool? isClosed,
    double? areaSquareMeters,
    double? perimeterMeters,
    String? validationError,
    bool clearError = false,
    int? draggingIndex,
    bool clearDragging = false,
  }) {
    return PolygonMarkingState(
      isActive: isActive ?? this.isActive,
      checkpoints: checkpoints ?? this.checkpoints,
      isClosed: isClosed ?? this.isClosed,
      areaSquareMeters: areaSquareMeters ?? this.areaSquareMeters,
      perimeterMeters: perimeterMeters ?? this.perimeterMeters,
      validationError: clearError ? null : (validationError ?? this.validationError),
      draggingIndex: clearDragging ? null : (draggingIndex ?? this.draggingIndex),
    );
  }

  factory PolygonMarkingState.start() {
    return const PolygonMarkingState(isActive: true, checkpoints: []);
  }

  PolygonMarkingState addCheckpoint(
    LatLng point, {
    double? accuracy,
    double? altitude,
    double? heading,
  }) {
    final now = DateTime.now();
    final newSeq = checkpoints.length + 1;

    CheckpointType type;
    String label;

    if (newSeq == 1) {
      type = CheckpointType.start;
      label = 'START';
    } else {
      type = CheckpointType.checkpoint;
      final cpNum = newSeq - 1;
      label = 'CP-${cpNum.toString().padLeft(2, '0')}';
    }

    final newCp = PolygonCheckpoint(
      latLng: point,
      sequence: newSeq,
      type: type,
      label: label,
      timestamp: now,
      accuracy: accuracy,
      altitude: altitude,
      heading: heading,
    );

    final updatedCheckpoints = List<PolygonCheckpoint>.from(checkpoints)..add(newCp);
    return _recalculate(updatedCheckpoints, isClosed: false);
  }

  /// Moves a checkpoint to a new LatLng coordinate.
  /// START is strictly non-draggable.
  PolygonMarkingState moveCheckpoint(int index, LatLng newLatLng) {
    if (index < 0 || index >= checkpoints.length) return this;
    final target = checkpoints[index];
    if (target.type == CheckpointType.start) return this;

    final updated = List<PolygonCheckpoint>.from(checkpoints);
    updated[index] = target.copyWith(latLng: newLatLng);

    // If polygon is closed, also update END if applicable
    if (isClosed && index == checkpoints.length - 1 && target.type == CheckpointType.end) {
      // END moved
    }

    final recalc = _recalculate(updated, isClosed: isClosed);
    return recalc.copyWith(draggingIndex: index);
  }

  PolygonMarkingState undo() {
    if (checkpoints.isEmpty) return this;
    final updated = List<PolygonCheckpoint>.from(checkpoints)..removeLast();

    // If undone after closing, reset isClosed
    return _recalculate(updated, isClosed: false);
  }

  PolygonMarkingState closeAndEnd() {
    if (checkpoints.length < 3) {
      return copyWith(
        validationError: 'Polygon membutuhkan minimal 3 titik.',
      );
    }

    // Update last checkpoint to END type
    final lastIndex = checkpoints.length - 1;
    final lastCp = checkpoints[lastIndex];
    final updatedList = List<PolygonCheckpoint>.from(checkpoints);
    updatedList[lastIndex] = lastCp.copyWith(
      type: CheckpointType.end,
      label: 'END',
    );

    // Validate self intersection
    final pts = updatedList.map((c) => c.latLng).toList();
    final validation = PolygonValidator.validatePolygon(pts);

    if (!validation.isValid) {
      return copyWith(
        checkpoints: updatedList,
        isClosed: false,
        validationError: validation.errorMessage,
      );
    }

    return _recalculate(updatedList, isClosed: true, clearError: true);
  }

  PolygonMarkingState reset() {
    return const PolygonMarkingState();
  }

  /// Public recalculate helper for undo and external state resets
  static PolygonMarkingState recalculate(
    List<PolygonCheckpoint> list, {
    required bool isClosed,
    bool clearError = false,
  }) =>
      _recalculate(list, isClosed: isClosed, clearError: clearError);

  static PolygonMarkingState _recalculate(
    List<PolygonCheckpoint> list, {
    required bool isClosed,
    bool clearError = false,
  }) {
    final pts = list.map((c) => c.latLng).toList();
    final calc = GisCalculator.calculatePolygonAreaAndPerimeter(pts);

    String? error;
    if (pts.length >= 4 && PolygonValidator.hasSelfIntersection(pts)) {
      error = 'Polygon tidak valid karena garis saling berpotongan.';
    }

    return PolygonMarkingState(
      isActive: true,
      checkpoints: list,
      isClosed: isClosed,
      areaSquareMeters: calc.areaSquareMeters,
      perimeterMeters: calc.perimeterMeters,
      validationError: clearError ? null : error,
    );
  }
}
