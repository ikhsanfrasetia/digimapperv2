import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../services/gis_calculator.dart';

class PolygonFeature {
  final int? id;
  final String projectId;
  final String name;
  final String category;
  final String? description;
  final List<LatLng> points;
  final double areaSquareMeters;
  final double perimeterMeters;
  final int fillColorValue;
  final int strokeColorValue;
  final double strokeWidth;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final Map<String, dynamic> customAttributes;
  final String? uuid;
  final int version;
  final DateTime? deletedAt;
  final String syncStatus;
  final DateTime? syncedAt;

  const PolygonFeature({
    this.id,
    this.projectId = '00000000-0000-0000-0000-000000000001',
    required this.name,
    required this.category,
    this.description,
    required this.points,
    required this.areaSquareMeters,
    required this.perimeterMeters,
    this.fillColorValue = 0x334CAF50, // Semi-transparent green
    this.strokeColorValue = 0xFF4CAF50, // Green
    this.strokeWidth = 2.0,
    required this.createdAt,
    this.updatedAt,
    this.customAttributes = const {},
    this.uuid,
    this.version = 0,
    this.deletedAt,
    this.syncStatus = 'pending',
    this.syncedAt,
  });

  Color get fillColor => Color(fillColorValue);
  Color get strokeColor => Color(strokeColorValue);

  double get areaHectares => areaSquareMeters / 10000.0;
  double get areaSquareKm => areaSquareMeters / 1000000.0;

  String get formattedArea => GisCalculator.formatArea(areaSquareMeters, unit: 'ha');
  String get formattedPerimeter => GisCalculator.formatDistance(perimeterMeters);

  factory PolygonFeature.fromPoints({
    int? id,
    String projectId = '00000000-0000-0000-0000-000000000001',
    required String name,
    required String category,
    String? description,
    required List<LatLng> points,
    int fillColorValue = 0x334CAF50,
    int strokeColorValue = 0xFF4CAF50,
    double strokeWidth = 2.0,
    DateTime? createdAt,
    Map<String, dynamic>? customAttributes,
  }) {
    final calc = GisCalculator.calculatePolygonAreaAndPerimeter(points);
    return PolygonFeature(
      id: id,
      projectId: projectId,
      name: name,
      category: category,
      description: description,
      points: points,
      areaSquareMeters: calc.areaSquareMeters,
      perimeterMeters: calc.perimeterMeters,
      fillColorValue: fillColorValue,
      strokeColorValue: strokeColorValue,
      strokeWidth: strokeWidth,
      createdAt: createdAt ?? DateTime.now(),
      customAttributes: customAttributes ?? const {},
    );
  }

  Map<String, dynamic> toMap() {
    final pointsJson = jsonEncode(
      points.map((p) => [p.longitude, p.latitude]).toList(),
    );
    return {
      if (id != null) 'id': id,
      'project_id': projectId,
      'name': name,
      'category': category,
      'description': description,
      'points_json': pointsJson,
      'area_square_meters': areaSquareMeters,
      'perimeter_meters': perimeterMeters,
      'fill_color_value': fillColorValue,
      'stroke_color_value': strokeColorValue,
      'stroke_width': strokeWidth,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
      'attributes_json': customAttributes.isNotEmpty ? jsonEncode(customAttributes) : null,
    };
  }

  factory PolygonFeature.fromMap(Map<String, dynamic> map) {
    final rawPoints = jsonDecode(map['points_json'] as String) as List<dynamic>;
    final points = rawPoints.map((coord) {
      final list = coord as List<dynamic>;
      return LatLng(
        (list[1] as num).toDouble(),
        (list[0] as num).toDouble(),
      );
    }).toList();

    Map<String, dynamic> parsedAttributes = {};
    if (map['attributes_json'] != null) {
      try {
        final raw = map['attributes_json'];
        if (raw is String && raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            parsedAttributes = Map<String, dynamic>.from(decoded);
          }
        }
      } catch (_) {}
    }

    return PolygonFeature(
      id: map['id'] as int?,
      projectId: map['project_id'] as String? ?? '00000000-0000-0000-0000-000000000001',
      name: map['name'] as String,
      category: map['category'] as String,
      description: map['description'] as String?,
      points: points,
      areaSquareMeters: (map['area_square_meters'] as num).toDouble(),
      perimeterMeters: (map['perimeter_meters'] as num).toDouble(),
      fillColorValue: map['fill_color_value'] as int? ?? 0x334CAF50,
      strokeColorValue: map['stroke_color_value'] as int? ?? 0xFF4CAF50,
      strokeWidth: (map['stroke_width'] as num?)?.toDouble() ?? 2.0,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: map['updated_at'] != null ? DateTime.parse(map['updated_at'] as String) : null,
      customAttributes: parsedAttributes,
      uuid: map['uuid'] as String?,
      version: (map['version'] as int?) ?? 0,
      deletedAt: map['deleted_at'] != null ? DateTime.tryParse(map['deleted_at'].toString()) : null,
      syncStatus: (map['sync_status'] as String?) ?? 'pending',
      syncedAt: map['synced_at'] != null ? DateTime.tryParse(map['synced_at'].toString()) : null,
    );
  }

  Map<String, dynamic> toGeoJsonFeature() {
    // GeoJSON Polygon coordinate ring must be closed (first coordinate equals last)
    final coords = points.map((p) => [p.longitude, p.latitude]).toList();
    if (coords.isNotEmpty &&
        (coords.first[0] != coords.last[0] || coords.first[1] != coords.last[1])) {
      coords.add(coords.first);
    }

    return {
      'type': 'Feature',
      'id': id,
      'properties': {
        'name': name,
        'category': category,
        'description': description,
        'area_sqm': areaSquareMeters,
        'area_ha': areaHectares,
        'perimeter_m': perimeterMeters,
        'fill': '#${(fillColorValue & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
        'fill-opacity': ((fillColorValue >> 24) & 0xFF) / 255.0,
        'stroke': '#${(strokeColorValue & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
        'stroke-width': strokeWidth,
        'created_at': createdAt.toIso8601String(),
        ...customAttributes,
      },
      'geometry': {
        'type': 'Polygon',
        'coordinates': [coords],
      },
    };
  }

  PolygonFeature copyWith({
    int? id,
    String? projectId,
    String? name,
    String? category,
    String? description,
    List<LatLng>? points,
    double? areaSquareMeters,
    double? perimeterMeters,
    int? fillColorValue,
    int? strokeColorValue,
    double? strokeWidth,
    DateTime? createdAt,
    DateTime? updatedAt,
    Map<String, dynamic>? customAttributes,
    String? uuid,
    int? version,
    DateTime? deletedAt,
    String? syncStatus,
    DateTime? syncedAt,
  }) {
    return PolygonFeature(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      name: name ?? this.name,
      category: category ?? this.category,
      description: description ?? this.description,
      points: points ?? this.points,
      areaSquareMeters: areaSquareMeters ?? this.areaSquareMeters,
      perimeterMeters: perimeterMeters ?? this.perimeterMeters,
      fillColorValue: fillColorValue ?? this.fillColorValue,
      strokeColorValue: strokeColorValue ?? this.strokeColorValue,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      customAttributes: customAttributes ?? this.customAttributes,
      uuid: uuid ?? this.uuid,
      version: version ?? this.version,
      deletedAt: deletedAt ?? this.deletedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      syncedAt: syncedAt ?? this.syncedAt,
    );
  }
}

