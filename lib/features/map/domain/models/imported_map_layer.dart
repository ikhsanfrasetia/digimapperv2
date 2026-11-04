import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'map_vector_features.dart';
import 'package:geotrack/features/geopdf/domain/models/geo_pdf_georeference.dart';

/// Represents an imported GIS layer (Vector: KML, KMZ, GeoJSON, GPX, Shapefile; Raster: GeoPDF).
/// Persistence: SQLite stores ONLY metadata (file path, bounds, feature count, settings, custom color, crs, pageIndex).
/// Geometry or raster image is parsed/rendered on-demand from the permanent file in app storage.
class ImportedMapLayer {
  final int? id;
  final String projectId;
  final String name;
  final String? originalFileName;
  final String filePath;
  final String fileType; // 'kml', 'kmz', 'geojson', 'gpx', 'shp', 'geopdf', 'pdf'
  final String rendererType; // 'vector' or 'geoPdf'
  final int? pageIndex; // For GeoPDF documents (0-based)
  final String? crs; // Spatial Reference (e.g. EPSG:4326, UTM Zone 48N)
  final String? renderedImagePath; // Local cache path for rendered GeoPDF raster page
  final int? fileSize;
  final int? featureCount;
  final int? colorValue; // Custom user color override (ARGB) for vector layers
  final double opacity;
  final bool isVisible;
  final bool showAttributes;
  final int zIndex;
  final LatLngBounds? bounds;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final MapVectorFeatures features;
  final GeoPdfGeoreference? geoPdfGeoref;
  final bool hasMissingFile;

  const ImportedMapLayer({
    this.id,
    this.projectId = '00000000-0000-0000-0000-000000000001',
    required this.name,
    this.originalFileName,
    required this.filePath,
    required this.fileType,
    this.rendererType = 'vector',
    this.pageIndex,
    this.crs,
    this.renderedImagePath,
    this.fileSize,
    this.featureCount,
    this.colorValue,
    this.opacity = 1.0,
    this.isVisible = true,
    this.showAttributes = true,
    this.zIndex = 0,
    this.bounds,
    required this.createdAt,
    this.updatedAt,
    this.features = const MapVectorFeatures(),
    this.geoPdfGeoref,
    this.hasMissingFile = false,
  });

  bool get isGeoPdf =>
      rendererType == 'geoPdf' ||
      rendererType == 'geopdf' ||
      fileType.toLowerCase() == 'geopdf' ||
      fileType.toLowerCase() == 'pdf';

  bool get isVector => !isGeoPdf;

  Color? get color => colorValue != null ? Color(colorValue!) : null;

  int get pointCount => features.markers.length;
  int get lineCount => features.polylines.length;
  int get polygonCount => features.polygons.isNotEmpty ? features.polygons.length : features.polygonItems.length;

  int get totalFeatureCount {
    if (isGeoPdf) return 1;
    final inMemoryCount = pointCount + lineCount + polygonCount;
    if (inMemoryCount > 0) return inMemoryCount;
    return featureCount ?? 0;
  }

  ImportedMapLayer copyWith({
    int? id,
    String? projectId,
    String? name,
    String? originalFileName,
    String? filePath,
    String? fileType,
    String? rendererType,
    int? pageIndex,
    String? crs,
    String? renderedImagePath,
    int? fileSize,
    int? featureCount,
    int? colorValue,
    Color? color,
    bool clearColor = false,
    double? opacity,
    bool? isVisible,
    bool? showAttributes,
    int? zIndex,
    LatLngBounds? bounds,
    DateTime? createdAt,
    DateTime? updatedAt,
    MapVectorFeatures? features,
    GeoPdfGeoreference? geoPdfGeoref,
    bool? hasMissingFile,
  }) {
    return ImportedMapLayer(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      name: name ?? this.name,
      originalFileName: originalFileName ?? this.originalFileName,
      filePath: filePath ?? this.filePath,
      fileType: fileType ?? this.fileType,
      rendererType: rendererType ?? this.rendererType,
      pageIndex: pageIndex ?? this.pageIndex,
      crs: crs ?? this.crs,
      renderedImagePath: renderedImagePath ?? this.renderedImagePath,
      fileSize: fileSize ?? this.fileSize,
      featureCount: featureCount ?? this.featureCount,
      colorValue: clearColor ? null : (color != null ? color.toARGB32() : (colorValue ?? this.colorValue)),
      opacity: opacity ?? this.opacity,
      isVisible: isVisible ?? this.isVisible,
      showAttributes: showAttributes ?? this.showAttributes,
      zIndex: zIndex ?? this.zIndex,
      bounds: bounds ?? this.bounds,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      features: features ?? this.features,
      geoPdfGeoref: geoPdfGeoref ?? this.geoPdfGeoref,
      hasMissingFile: hasMissingFile ?? this.hasMissingFile,
    );
  }

  /// SQLite serializes ONLY lightweight metadata fields (NO giant geometry strings or blobs).
  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'project_id': projectId,
      'name': name,
      'original_file_name': originalFileName ?? name,
      'file_path': filePath,
      'file_type': fileType,
      'renderer_type': rendererType,
      'page_index': pageIndex ?? 0,
      'crs': crs,
      'rendered_image_path': renderedImagePath,
      'file_size': fileSize,
      'color_value': colorValue,
      'bounds_min_lat': bounds?.southWest.latitude,
      'bounds_max_lat': bounds?.northEast.latitude,
      'bounds_min_lon': bounds?.southWest.longitude,
      'bounds_max_lon': bounds?.northEast.longitude,
      'feature_count': featureCount ?? totalFeatureCount,
      'opacity': opacity,
      'is_visible': isVisible ? 1 : 0,
      'show_attributes': showAttributes ? 1 : 0,
      'z_index': zIndex,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String() ?? DateTime.now().toIso8601String(),
    };
  }

  /// Deserializes metadata from SQLite row.
  factory ImportedMapLayer.fromMap(
    Map<String, dynamic> map, {
    MapVectorFeatures? features,
    GeoPdfGeoreference? geoPdfGeoref,
    bool hasMissingFile = false,
  }) {
    LatLngBounds? bounds;
    final minLat = (map['bounds_min_lat'] ?? map['min_lat']) as num?;
    final maxLat = (map['bounds_max_lat'] ?? map['max_lat']) as num?;
    final minLon = (map['bounds_min_lon'] ?? map['min_lon']) as num?;
    final maxLon = (map['bounds_max_lon'] ?? map['max_lon']) as num?;

    if (minLat != null && maxLat != null && minLon != null && maxLon != null) {
      bounds = LatLngBounds(
        LatLng(minLat.toDouble(), minLon.toDouble()),
        LatLng(maxLat.toDouble(), maxLon.toDouble()),
      );
    }

    final fType = (map['file_type'] as String? ?? 'kml').toLowerCase();
    final rType = (map['renderer_type'] as String?) ??
        ((fType == 'geopdf' || fType == 'pdf') ? 'geoPdf' : 'vector');

    return ImportedMapLayer(
      id: map['id'] as int?,
      projectId: map['project_id'] as String? ?? '00000000-0000-0000-0000-000000000001',
      name: map['name'] as String? ?? 'Layer',
      originalFileName: map['original_file_name'] as String?,
      filePath: map['file_path'] as String? ?? '',
      fileType: fType,
      rendererType: rType,
      pageIndex: map['page_index'] as int?,
      crs: map['crs'] as String?,
      renderedImagePath: map['rendered_image_path'] as String?,
      fileSize: map['file_size'] as int?,
      featureCount: map['feature_count'] as int?,
      colorValue: map['color_value'] as int?,
      opacity: (map['opacity'] as num?)?.toDouble() ?? 1.0,
      isVisible: (map['is_visible'] as int? ?? 1) == 1,
      showAttributes: map['show_attributes'] != null ? ((map['show_attributes'] as int) == 1) : true,
      zIndex: map['z_index'] as int? ?? 0,
      bounds: bounds,
      createdAt: map['created_at'] != null
          ? (DateTime.tryParse(map['created_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
      updatedAt: map['updated_at'] != null
          ? DateTime.tryParse(map['updated_at'].toString())
          : null,
      features: features ?? const MapVectorFeatures(),
      geoPdfGeoref: geoPdfGeoref,
      hasMissingFile: hasMissingFile,
    );
  }

  /// Helper to calculate bounding box from vector features.
  static LatLngBounds? computeBoundsFromFeatures(MapVectorFeatures features) {
    final allPoints = <LatLng>[];
    for (final m in features.markers) {
      allPoints.add(m.point);
    }
    for (final p in features.polylines) {
      allPoints.addAll(p.points);
    }
    for (final poly in features.polygons) {
      allPoints.addAll(poly.points);
    }
    for (final pItem in features.polygonItems) {
      allPoints.addAll(pItem.polygon.points);
    }

    if (allPoints.isEmpty) return null;

    final lats = allPoints.map((p) => p.latitude).toList();
    final lngs = allPoints.map((p) => p.longitude).toList();

    return LatLngBounds(
      LatLng(lats.reduce((a, b) => a < b ? a : b), lngs.reduce((a, b) => a < b ? a : b)),
      LatLng(lats.reduce((a, b) => a > b ? a : b), lngs.reduce((a, b) => a > b ? a : b)),
    );
  }
}
