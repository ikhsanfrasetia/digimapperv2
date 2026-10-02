import 'package:latlong2/latlong.dart';
import '../models/gis_feature.dart';
import '../models/line_feature.dart';
import '../models/polygon_feature.dart';
import '../services/gis_calculator.dart';
import '../services/polygon_validator.dart';
import '../services/spatial_snap_engine.dart';

/// State representation for an active post-save geometry editing session.
class GeometryEditorState {
  final bool isActive;
  final GisGeometryType? featureType;
  final int? featureId;
  final String projectId;
  final String featureName;
  final String category;
  final String? description;
  final int colorValue;
  final double strokeWidth;
  final int? fillColorValue; // Polygon only
  final Map<String, dynamic> customAttributes;

  final List<LatLng> originalPoints;
  final List<LatLng> workingPoints;
  final int? selectedVertexIndex;
  final int? draggingVertexIndex;
  final List<List<LatLng>> undoStack;
  final List<List<LatLng>> redoStack;
  final String? validationError;
  final bool isSaving;

  final double lengthMeters;
  final double areaSquareMeters;
  final double perimeterMeters;

  /// Phase 20: Core Spatial Snapping fields
  final bool isSnappingEnabled;
  final SnapResult? activeSnapResult;
  final double vertexSnapTolerance;
  final double edgeSnapTolerance;

  const GeometryEditorState({
    this.isActive = false,
    this.featureType,
    this.featureId,
    this.projectId = '',
    this.featureName = '',
    this.category = '',
    this.description,
    this.colorValue = 0xFF2196F3,
    this.strokeWidth = 3.0,
    this.fillColorValue,
    this.customAttributes = const {},
    this.originalPoints = const [],
    this.workingPoints = const [],
    this.selectedVertexIndex,
    this.draggingVertexIndex,
    this.undoStack = const [],
    this.redoStack = const [],
    this.validationError,
    this.isSaving = false,
    this.lengthMeters = 0.0,
    this.areaSquareMeters = 0.0,
    this.perimeterMeters = 0.0,
    this.isSnappingEnabled = true,
    this.activeSnapResult,
    this.vertexSnapTolerance = SpatialSnapEngine.defaultVertexTolerancePixels,
    this.edgeSnapTolerance = SpatialSnapEngine.defaultEdgeTolerancePixels,
  });

  bool get isLine => featureType == GisGeometryType.lineString;
  bool get isPolygon => featureType == GisGeometryType.polygon;
  bool get isDragging => draggingVertexIndex != null;
  bool get isSnapped => activeSnapResult != null;
  bool get canUndo => undoStack.isNotEmpty;
  bool get canRedo => redoStack.isNotEmpty;
  int get vertexCount => workingPoints.length;

  int get minRequiredVertices => isLine ? 2 : 3;
  bool get hasEnoughVertices => workingPoints.length >= minRequiredVertices;
  bool get isValid => hasEnoughVertices && validationError == null;

  bool get isDirty {
    if (workingPoints.length != originalPoints.length) return true;
    for (int i = 0; i < workingPoints.length; i++) {
      if (workingPoints[i] != originalPoints[i]) return true;
    }
    return false;
  }

  double get areaHectares => areaSquareMeters / 10000.0;
  String get formattedLength => GisCalculator.formatDistance(lengthMeters);
  String get formattedAreaHa => GisCalculator.formatArea(areaSquareMeters, unit: 'ha');
  String get formattedPerimeter => GisCalculator.formatDistance(perimeterMeters);

  /// Computes midpoint coordinates between consecutive vertices for insertion.
  List<({int insertIndex, LatLng latLng})> get midpoints {
    if (workingPoints.length < 2) return const [];
    final list = <({int insertIndex, LatLng latLng})>[];

    // For polylines: segments from 0 to N-2
    // For polygons: segments from 0 to N-1 (including closing segment)
    final segmentCount = isPolygon ? workingPoints.length : workingPoints.length - 1;

    for (int i = 0; i < segmentCount; i++) {
      final p1 = workingPoints[i];
      final p2 = workingPoints[(i + 1) % workingPoints.length];
      final midLat = (p1.latitude + p2.latitude) / 2.0;
      final midLon = (p1.longitude + p2.longitude) / 2.0;
      list.add((insertIndex: i + 1, latLng: LatLng(midLat, midLon)));
    }

    return list;
  }

  GeometryEditorState copyWith({
    bool? isActive,
    GisGeometryType? featureType,
    int? featureId,
    String? projectId,
    String? featureName,
    String? category,
    String? description,
    int? colorValue,
    double? strokeWidth,
    int? fillColorValue,
    Map<String, dynamic>? customAttributes,
    List<LatLng>? originalPoints,
    List<LatLng>? workingPoints,
    int? selectedVertexIndex,
    bool clearSelectedVertex = false,
    int? draggingVertexIndex,
    bool clearDragging = false,
    List<List<LatLng>>? undoStack,
    List<List<LatLng>>? redoStack,
    String? validationError,
    bool clearValidationError = false,
    bool? isSaving,
    double? lengthMeters,
    double? areaSquareMeters,
    double? perimeterMeters,
    bool? isSnappingEnabled,
    SnapResult? activeSnapResult,
    bool clearActiveSnapResult = false,
    double? vertexSnapTolerance,
    double? edgeSnapTolerance,
  }) {
    return GeometryEditorState(
      isActive: isActive ?? this.isActive,
      featureType: featureType ?? this.featureType,
      featureId: featureId ?? this.featureId,
      projectId: projectId ?? this.projectId,
      featureName: featureName ?? this.featureName,
      category: category ?? this.category,
      description: description ?? this.description,
      colorValue: colorValue ?? this.colorValue,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      fillColorValue: fillColorValue ?? this.fillColorValue,
      customAttributes: customAttributes ?? this.customAttributes,
      originalPoints: originalPoints ?? this.originalPoints,
      workingPoints: workingPoints ?? this.workingPoints,
      selectedVertexIndex: clearSelectedVertex ? null : (selectedVertexIndex ?? this.selectedVertexIndex),
      draggingVertexIndex: clearDragging ? null : (draggingVertexIndex ?? this.draggingVertexIndex),
      undoStack: undoStack ?? this.undoStack,
      redoStack: redoStack ?? this.redoStack,
      validationError: clearValidationError ? null : (validationError ?? this.validationError),
      isSaving: isSaving ?? this.isSaving,
      lengthMeters: lengthMeters ?? this.lengthMeters,
      areaSquareMeters: areaSquareMeters ?? this.areaSquareMeters,
      perimeterMeters: perimeterMeters ?? this.perimeterMeters,
      isSnappingEnabled: isSnappingEnabled ?? this.isSnappingEnabled,
      activeSnapResult: clearActiveSnapResult ? null : (activeSnapResult ?? this.activeSnapResult),
      vertexSnapTolerance: vertexSnapTolerance ?? this.vertexSnapTolerance,
      edgeSnapTolerance: edgeSnapTolerance ?? this.edgeSnapTolerance,
    );
  }

  /// Factory for initializing an edit session on a LineFeature.
  factory GeometryEditorState.fromLine(LineFeature line, {bool isSnappingEnabled = true}) {
    final points = List<LatLng>.from(line.points);
    final dist = GisCalculator.calculatePolylineDistance(points).totalDistance;

    return GeometryEditorState(
      isActive: true,
      featureType: GisGeometryType.lineString,
      featureId: line.id,
      projectId: line.projectId,
      featureName: line.name,
      category: line.category,
      description: line.description,
      colorValue: line.colorValue,
      strokeWidth: line.strokeWidth,
      customAttributes: Map<String, dynamic>.from(line.customAttributes),
      originalPoints: points,
      workingPoints: points,
      lengthMeters: dist,
      validationError: points.length < 2 ? 'Garis membutuhkan minimal 2 titik.' : null,
      isSnappingEnabled: isSnappingEnabled,
    );
  }

  /// Factory for initializing an edit session on a PolygonFeature.
  factory GeometryEditorState.fromPolygon(PolygonFeature polygon, {bool isSnappingEnabled = true}) {
    final points = List<LatLng>.from(polygon.points);
    final calc = GisCalculator.calculatePolygonAreaAndPerimeter(points);
    final val = PolygonValidator.validatePolygon(points);

    return GeometryEditorState(
      isActive: true,
      featureType: GisGeometryType.polygon,
      featureId: polygon.id,
      projectId: polygon.projectId,
      featureName: polygon.name,
      category: polygon.category,
      description: polygon.description,
      colorValue: polygon.strokeColorValue,
      fillColorValue: polygon.fillColorValue,
      strokeWidth: polygon.strokeWidth,
      customAttributes: Map<String, dynamic>.from(polygon.customAttributes),
      originalPoints: points,
      workingPoints: points,
      areaSquareMeters: calc.areaSquareMeters,
      perimeterMeters: calc.perimeterMeters,
      validationError: val.isValid ? null : val.errorMessage,
      isSnappingEnabled: isSnappingEnabled,
    );
  }

  /// Recalculates metrics and validation for a modified list of working points.
  GeometryEditorState recalculate(List<LatLng> newPoints) {
    String? error;
    double len = 0.0;
    double area = 0.0;
    double perim = 0.0;

    if (isLine) {
      if (newPoints.length < 2) {
        error = 'Garis membutuhkan minimal 2 titik.';
      } else {
        len = GisCalculator.calculatePolylineDistance(newPoints).totalDistance;
      }
    } else if (isPolygon) {
      final val = PolygonValidator.validatePolygon(newPoints);
      if (!val.isValid) {
        error = val.errorMessage;
      }
      final calc = GisCalculator.calculatePolygonAreaAndPerimeter(newPoints);
      area = calc.areaSquareMeters;
      perim = calc.perimeterMeters;
    }

    return copyWith(
      workingPoints: newPoints,
      lengthMeters: len,
      areaSquareMeters: area,
      perimeterMeters: perim,
      validationError: error,
      clearValidationError: error == null,
    );
  }
}
