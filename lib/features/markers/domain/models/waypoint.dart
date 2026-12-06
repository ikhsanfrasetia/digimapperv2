import 'dart:convert';
import 'marker_category.dart';

class Waypoint {
  final int? id;
  final String projectId;
  final String name;
  final String? description;
  final String category;
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? accuracy;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final Map<String, dynamic> customAttributes;
  final String? uuid;
  final int version;
  final DateTime? deletedAt;
  final String syncStatus;
  final DateTime? syncedAt;

  Waypoint({
    this.id,
    this.projectId = '00000000-0000-0000-0000-000000000001',
    required this.name,
    this.description,
    this.category = 'Other',
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.accuracy,
    required this.createdAt,
    this.updatedAt,
    this.customAttributes = const {},
    this.uuid,
    this.version = 0,
    this.deletedAt,
    this.syncStatus = 'pending',
    this.syncedAt,
  });

  MarkerCategory get markerCategory => MarkerCategory.fromString(category);

  List<Map<String, dynamic>> get photos {
    final raw = customAttributes['photos'];
    if (raw is List) {
      return raw.whereType<Map<String, dynamic>>().toList();
    }
    return const [];
  }

  bool get hasPhotos => photos.isNotEmpty;

  bool get isValidCoordinate {
    return !latitude.isNaN &&
        !longitude.isNaN &&
        latitude >= -90.0 &&
        latitude <= 90.0 &&
        longitude >= -180.0 &&
        longitude <= 180.0;
  }

  Waypoint copyWith({
    int? id,
    String? projectId,
    String? name,
    String? description,
    String? category,
    double? latitude,
    double? longitude,
    double? altitude,
    double? accuracy,
    DateTime? createdAt,
    DateTime? updatedAt,
    Map<String, dynamic>? customAttributes,
    String? uuid,
    int? version,
    DateTime? deletedAt,
    String? syncStatus,
    DateTime? syncedAt,
  }) {
    return Waypoint(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      name: name ?? this.name,
      description: description ?? this.description,
      category: category ?? this.category,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      altitude: altitude ?? this.altitude,
      accuracy: accuracy ?? this.accuracy,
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

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'project_id': projectId,
      'name': name,
      'description': description,
      'category': category,
      'latitude': latitude,
      'longitude': longitude,
      'altitude': altitude,
      'accuracy': accuracy,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
      'attributes_json': customAttributes.isNotEmpty ? jsonEncode(customAttributes) : null,
    };
  }

  factory Waypoint.fromMap(Map<String, dynamic> map) {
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

    return Waypoint(
      id: map['id'],
      projectId: map['project_id'] as String? ?? '00000000-0000-0000-0000-000000000001',
      name: map['name'],
      description: map['description'],
      category: map['category'] ?? 'Other',
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      altitude: (map['altitude'] as num?)?.toDouble(),
      accuracy: (map['accuracy'] as num?)?.toDouble(),
      createdAt: DateTime.parse(map['created_at']),
      updatedAt: map['updated_at'] != null ? DateTime.parse(map['updated_at']) : null,
      customAttributes: parsedAttributes,
      uuid: map['uuid'] as String?,
      version: (map['version'] as int?) ?? 0,
      deletedAt: map['deleted_at'] != null ? DateTime.tryParse(map['deleted_at'].toString()) : null,
      syncStatus: (map['sync_status'] as String?) ?? 'pending',
      syncedAt: map['synced_at'] != null ? DateTime.tryParse(map['synced_at'].toString()) : null,
    );
  }
}

