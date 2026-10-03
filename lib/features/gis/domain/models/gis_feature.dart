import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'line_feature.dart';
import 'polygon_feature.dart';
import '../../../markers/domain/models/waypoint.dart';
import '../../../markers/domain/models/field_marking.dart';
import '../../../markers/domain/models/field_marking_photo.dart';
import '../../../map/domain/models/map_vector_features.dart';

/// Supported GIS geometry classifications.
enum GisGeometryType {
  point,
  lineString,
  polygon,
  multiPolygon,
  raster,
}

/// Visual styling rules associated with a GIS feature.
class GisFeatureStyle {
  final Color strokeColor;
  final Color fillColor;
  final double strokeWidth;
  final double opacity;
  final IconData? icon;
  final Color? iconColor;

  const GisFeatureStyle({
    this.strokeColor = Colors.tealAccent,
    this.fillColor = Colors.transparent,
    this.strokeWidth = 2.5,
    this.opacity = 1.0,
    this.icon,
    this.iconColor,
  });
}

/// Core polymorphic abstraction for all GIS entities in GeoTrack.
///
/// Implements the Hybrid Polymorphic Adapter pattern to wrap existing
/// models (Waypoint, FieldMarking, LineFeature, PolygonFeature, Imported layers)
/// without altering underlying SQLite tables.
abstract class GisFeature {
  String get id;
  String get projectId;
  GisGeometryType get geometryType;
  String get name;
  String? get category;
  String? get description;
  DateTime get createdAt;
  DateTime? get updatedAt;
  Map<String, dynamic> get attributes;
  Map<String, dynamic> get customAttributes;
  GisFeatureStyle get style;
  List<LatLng> get coordinates;
  LatLngBounds? get bounds;
  bool get isImported => false;
  bool get isEditable => true;
}

/// Hybrid adapter wrapping either a [Waypoint] or [FieldMarking] into a unified Point GIS feature.
class PointGisFeature implements GisFeature {
  final Waypoint? _waypoint;
  final FieldMarking? _fieldMarking;
  final List<FieldMarkingPhoto> photos;
  final Map<String, dynamic> _customAttributes;

  PointGisFeature.fromWaypoint(
    Waypoint waypoint, {
    List<FieldMarkingPhoto>? photos,
    Map<String, dynamic>? customAttributes,
  })  : _waypoint = waypoint,
        _fieldMarking = null,
        photos = photos ?? _extractPhotosFromWaypoint(waypoint),
        _customAttributes = customAttributes ?? {};

  static List<FieldMarkingPhoto> _extractPhotosFromWaypoint(Waypoint waypoint) {
    final rawPhotos = waypoint.customAttributes['photos'];
    if (rawPhotos is List) {
      final list = <FieldMarkingPhoto>[];
      for (final item in rawPhotos) {
        if (item is Map) {
          try {
            list.add(FieldMarkingPhoto(
              id: item['id'] as int?,
              markingId: waypoint.id ?? 0,
              filePath: item['file_path'] as String? ?? '',
              originalFilePath: item['original_file_path'] as String?,
              createdAt: item['created_at'] != null ? DateTime.parse(item['created_at']) : waypoint.createdAt,
              latitude: (item['latitude'] as num?)?.toDouble() ?? waypoint.latitude,
              longitude: (item['longitude'] as num?)?.toDouble() ?? waypoint.longitude,
              altitude: (item['altitude'] as num?)?.toDouble() ?? waypoint.altitude,
              accuracy: (item['accuracy'] as num?)?.toDouble() ?? waypoint.accuracy,
              heading: (item['heading'] as num?)?.toDouble(),
              speed: (item['speed'] as num?)?.toDouble(),
              hasTimestampOverlay: (item['has_timestamp_overlay'] as int? ?? 1) == 1,
            ));
          } catch (_) {}
        }
      }
      return list;
    }
    return const [];
  }

  PointGisFeature.fromFieldMarking(
    FieldMarking fieldMarking, {
    this.photos = const [],
    Map<String, dynamic>? customAttributes,
  })  : _fieldMarking = fieldMarking,
        _waypoint = null,
        _customAttributes = customAttributes ?? {};

  bool get isFieldMarking => _fieldMarking != null;
  bool get isWaypoint => _waypoint != null;

  Waypoint? get underlyingWaypoint => _waypoint;
  FieldMarking? get underlyingFieldMarking => _fieldMarking;

  @override
  bool get isImported => false;

  @override
  bool get isEditable => true;

  @override
  String get id => _waypoint != null ? 'wp_${_waypoint.id}' : 'fm_${_fieldMarking!.id}';

  @override
  String get projectId => _waypoint?.projectId ?? _fieldMarking?.projectId ?? '00000000-0000-0000-0000-000000000001';

  @override
  GisGeometryType get geometryType => GisGeometryType.point;

  @override
  String get name => _waypoint?.name ?? _fieldMarking?.title ?? 'Titik Tanpa Nama';

  @override
  String? get category => _waypoint?.category ?? _fieldMarking?.category;

  @override
  String? get description => _waypoint?.description ?? _fieldMarking?.note;

  @override
  DateTime get createdAt => _waypoint?.createdAt ?? _fieldMarking?.createdAt ?? DateTime.now();

  @override
  DateTime? get updatedAt => _waypoint?.updatedAt ?? _fieldMarking?.updatedAt;

  @override
  Map<String, dynamic> get customAttributes {
    return {
      if (_waypoint != null) ..._waypoint.customAttributes,
      if (_fieldMarking != null) ..._fieldMarking.customAttributes,
      ..._customAttributes,
    };
  }

  @override
  Map<String, dynamic> get attributes {
    return {
      'latitude': latitude,
      'longitude': longitude,
      'altitude': altitude,
      'accuracy': accuracy,
      if (_fieldMarking?.heading != null) 'heading': _fieldMarking!.heading,
      if (photos.isNotEmpty) 'photo_count': photos.length,
      ...customAttributes,
    };
  }

  double get latitude => _waypoint?.latitude ?? _fieldMarking?.latitude ?? 0.0;
  double get longitude => _waypoint?.longitude ?? _fieldMarking?.longitude ?? 0.0;
  LatLng get point => LatLng(latitude, longitude);
  double? get altitude => _waypoint?.altitude ?? _fieldMarking?.altitude;
  double? get accuracy => _waypoint?.accuracy ?? _fieldMarking?.accuracy;

  @override
  GisFeatureStyle get style {
    final cat = _waypoint?.markerCategory ?? _fieldMarking?.markerCategory;
    return GisFeatureStyle(
      strokeColor: cat?.color ?? Colors.amberAccent,
      fillColor: cat?.color ?? Colors.amberAccent,
      icon: cat?.icon ?? Icons.location_on,
      iconColor: Colors.white,
    );
  }

  @override
  List<LatLng> get coordinates => [LatLng(latitude, longitude)];

  @override
  LatLngBounds? get bounds => LatLngBounds(LatLng(latitude, longitude), LatLng(latitude, longitude));
}

/// Hybrid adapter wrapping [LineFeature].
class LineGisFeature implements GisFeature {
  final LineFeature _line;
  final Map<String, dynamic> _customAttributes;

  LineGisFeature.fromLine(
    LineFeature line, {
    Map<String, dynamic>? customAttributes,
  })  : _line = line,
        _customAttributes = customAttributes ?? {};

  LineFeature get underlyingLine => _line;

  @override
  bool get isImported => false;

  @override
  bool get isEditable => true;

  @override
  String get id => 'line_${_line.id}';

  @override
  String get projectId => _line.projectId;

  @override
  GisGeometryType get geometryType => GisGeometryType.lineString;

  @override
  String get name => _line.name;

  @override
  String? get category => _line.category;

  @override
  String? get description => _line.description;

  @override
  DateTime get createdAt => _line.createdAt;

  @override
  DateTime? get updatedAt => _line.updatedAt;

  @override
  Map<String, dynamic> get customAttributes => {
        ..._line.customAttributes,
        ..._customAttributes,
      };

  @override
  Map<String, dynamic> get attributes {
    return {
      'vertex_count': _line.points.length,
      'length_meters': _line.lengthMeters,
      ...customAttributes,
    };
  }

  double get lengthMeters => _line.lengthMeters;
  List<LatLng> get points => _line.points;

  @override
  GisFeatureStyle get style {
    return GisFeatureStyle(
      strokeColor: _line.color,
      strokeWidth: _line.strokeWidth,
    );
  }

  @override
  List<LatLng> get coordinates => _line.points;

  @override
  LatLngBounds? get bounds {
    if (_line.points.isEmpty) return null;
    return LatLngBounds.fromPoints(_line.points);
  }
}

/// Hybrid adapter wrapping [PolygonFeature].
class PolygonGisFeature implements GisFeature {
  final PolygonFeature _polygon;
  final Map<String, dynamic> _customAttributes;

  PolygonGisFeature.fromPolygon(
    PolygonFeature polygon, {
    Map<String, dynamic>? customAttributes,
  })  : _polygon = polygon,
        _customAttributes = customAttributes ?? {};

  PolygonFeature get underlyingPolygon => _polygon;

  @override
  bool get isImported => false;

  @override
  bool get isEditable => true;

  @override
  String get id => 'poly_${_polygon.id}';

  @override
  String get projectId => _polygon.projectId;

  @override
  GisGeometryType get geometryType => GisGeometryType.polygon;

  @override
  String get name => _polygon.name;

  @override
  String? get category => _polygon.category;

  @override
  String? get description => _polygon.description;

  @override
  DateTime get createdAt => _polygon.createdAt;

  @override
  DateTime? get updatedAt => _polygon.updatedAt;

  @override
  Map<String, dynamic> get customAttributes => {
        ..._polygon.customAttributes,
        ..._customAttributes,
      };

  @override
  Map<String, dynamic> get attributes {
    return {
      'vertex_count': _polygon.points.length,
      'area_m2': _polygon.areaSquareMeters,
      'area_ha': _polygon.areaHectares,
      'perimeter_m': _polygon.perimeterMeters,
      ...customAttributes,
    };
  }

  double get areaHectares => _polygon.areaHectares;
  double get perimeterMeters => _polygon.perimeterMeters;
  List<LatLng> get points => _polygon.points;

  @override
  GisFeatureStyle get style {
    return GisFeatureStyle(
      strokeColor: _polygon.strokeColor,
      fillColor: _polygon.fillColor,
      strokeWidth: _polygon.strokeWidth,
    );
  }

  @override
  List<LatLng> get coordinates => _polygon.points;

  @override
  LatLngBounds? get bounds {
    if (_polygon.points.isEmpty) return null;
    return LatLngBounds.fromPoints(_polygon.points);
  }
}

/// Hybrid adapter wrapping an imported vector polygon item [MapVectorPolygon].
class ImportedGisFeature implements GisFeature {
  final String _layerId;
  final String _projectId;
  final MapVectorPolygon _polygonItem;

  ImportedGisFeature.fromVectorPolygon({
    required String layerId,
    required String projectId,
    required MapVectorPolygon polygonItem,
  })  : _layerId = layerId,
        _projectId = projectId,
        _polygonItem = polygonItem;

  @override
  String get id => 'imp_${_layerId}_${_polygonItem.label ?? _polygonItem.polygon.points.hashCode}';

  @override
  String get projectId => _projectId;

  @override
  GisGeometryType get geometryType => GisGeometryType.polygon;

  @override
  String get name => _polygonItem.label ?? 'Imported Polygon';

  @override
  String? get category => 'Imported Layer';

  @override
  String? get description => null;

  @override
  DateTime get createdAt => DateTime.now();

  @override
  bool get isImported => true;

  @override
  bool get isEditable => false;

  @override
  DateTime? get updatedAt => null;

  @override
  Map<String, dynamic> get customAttributes => _polygonItem.properties;

  @override
  Map<String, dynamic> get attributes => _polygonItem.properties;

  @override
  GisFeatureStyle get style {
    return GisFeatureStyle(
      strokeColor: _polygonItem.sourceBorderColor ?? Colors.greenAccent,
      fillColor: _polygonItem.sourceFillColor ?? Colors.green.withValues(alpha: 0.25),
      strokeWidth: _polygonItem.sourceBorderWidth ?? 2.0,
    );
  }

  @override
  List<LatLng> get coordinates => _polygonItem.polygon.points;

  @override
  LatLngBounds? get bounds {
    if (_polygonItem.polygon.points.isEmpty) return null;
    return LatLngBounds.fromPoints(_polygonItem.polygon.points);
  }
}

extension GisFeatureDynamicAttributesExtension on GisFeature {
  Map<String, dynamic> get dynamicAttributes => customAttributes;
}
