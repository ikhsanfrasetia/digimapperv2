import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../services/gis_calculator.dart';

class LineFeature {
  final int? id;
  final String projectId;
  final String name;
  final String category;
  final String? description;
  final List<LatLng> points;
  final double lengthMeters;
  final int colorValue;
  final double strokeWidth;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final Map<String, dynamic> customAttributes;
  final String? uuid;
  final int version;
  final DateTime? deletedAt;
  final String syncStatus;
  final DateTime? syncedAt;

  const LineFeature({
    this.id,
    this.projectId = '00000000-0000-0000-0000-000000000001',
    required this.name,
    required this.category,
    this.description,
    required this.points,
    required this.lengthMeters,
    this.colorValue = 0xFF2196F3, // Colors.blue
    this.strokeWidth = 3.0,
    required this.createdAt,
    this.updatedAt,
    this.customAttributes = const {},
    this.uuid,
    this.version = 0,
    this.deletedAt,
    this.syncStatus = 'pending',
    this.syncedAt,
  });

  Color get color => Color(colorValue);

  String get formattedLength => GisCalculator.formatDistance(lengthMeters);

  factory LineFeature.fromPoints({
    int? id,
    String projectId = '00000000-0000-0000-0000-000000000001',
    required String name,
    required String category,
    String? description,
    required List<LatLng> points,
    int colorValue = 0xFF2196F3,
    double strokeWidth = 3.0,
    DateTime? createdAt,
    Map<String, dynamic>? customAttributes,
  }) {
    final length = GisCalculator.calculatePolylineDistance(points).totalDistance;
    return LineFeature(
      id: id,
      projectId: projectId,
      name: name,
      category: category,
      description: description,
      points: points,
      lengthMeters: length,
      colorValue: colorValue,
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
      'length_meters': lengthMeters,
      'color_value': colorValue,
      'stroke_width': strokeWidth,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
      'attributes_json': customAttributes.isNotEmpty ? jsonEncode(customAttributes) : null,
    };
  }

  factory LineFeature.fromMap(Map<String, dynamic> map) {
    final rawPoints = jsonDecode(map['points_json'] as String) as List<dynamic>;
    final points = rawPoints.map((coord) {
      final list = coord as List<dynamic>;
      return LatLng(
        (list[1] as num).toDouble(), // Lat
        (list[0] as num).toDouble(), // Lon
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

    return LineFeature(
      id: map['id'] as int?,
      projectId: map['project_id'] as String? ?? '00000000-0000-0000-0000-000000000001',
      name: map['name'] as String,
      category: map['category'] as String,
      description: map['description'] as String?,
      points: points,
      lengthMeters: (map['length_meters'] as num).toDouble(),
      colorValue: map['color_value'] as int? ?? 0xFF2196F3,
      strokeWidth: (map['stroke_width'] as num?)?.toDouble() ?? 3.0,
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
    return {
      'type': 'Feature',
      'id': id,
      'properties': {
        'name': name,
        'category': category,
        'description': description,
        'length_meters': lengthMeters,
        'stroke': '#${(colorValue & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
        'stroke-width': strokeWidth,
        'created_at': createdAt.toIso8601String(),
        ...customAttributes,
      },
      'geometry': {
        'type': 'LineString',
        'coordinates': points.map((p) => [p.longitude, p.latitude]).toList(),
      },
    };
  }

  LineFeature copyWith({
    int? id,
    String? projectId,
    String? name,
    String? category,
    String? description,
    List<LatLng>? points,
    double? lengthMeters,
    int? colorValue,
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
    return LineFeature(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      name: name ?? this.name,
      category: category ?? this.category,
      description: description ?? this.description,
      points: points ?? this.points,
      lengthMeters: lengthMeters ?? this.lengthMeters,
      colorValue: colorValue ?? this.colorValue,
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

