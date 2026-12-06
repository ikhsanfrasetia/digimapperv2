import 'dart:convert';
import 'marker_category.dart';

class FieldMarking {
  final int? id;
  final String projectId;
  final int? trackId;
  final String title;
  final String category;
  final String? note;
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? accuracy;
  final double? heading;
  final double? speed;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final Map<String, dynamic> customAttributes;
  final String? uuid;
  final String? trackUuid;
  final int version;
  final DateTime? deletedAt;
  final String syncStatus;
  final DateTime? syncedAt;

  FieldMarking({
    this.id,
    this.projectId = '00000000-0000-0000-0000-000000000001',
    this.trackId,
    required this.title,
    this.category = 'Other',
    this.note,
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.accuracy,
    this.heading,
    this.speed,
    required this.createdAt,
    this.updatedAt,
    this.customAttributes = const {},
    this.uuid,
    this.trackUuid,
    this.version = 0,
    this.deletedAt,
    this.syncStatus = 'pending',
    this.syncedAt,
  });

  MarkerCategory get markerCategory => MarkerCategory.fromString(category);

  bool get isValidCoordinate {
    return !latitude.isNaN &&
        !longitude.isNaN &&
        latitude >= -90.0 &&
        latitude <= 90.0 &&
        longitude >= -180.0 &&
        longitude <= 180.0;
  }

  FieldMarking copyWith({
    int? id,
    String? projectId,
    int? trackId,
    String? title,
    String? category,
    String? note,
    double? latitude,
    double? longitude,
    double? altitude,
    double? accuracy,
    double? heading,
    double? speed,
    DateTime? createdAt,
    DateTime? updatedAt,
    Map<String, dynamic>? customAttributes,
    String? uuid,
    String? trackUuid,
    int? version,
    DateTime? deletedAt,
    String? syncStatus,
    DateTime? syncedAt,
  }) {
    return FieldMarking(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      trackId: trackId ?? this.trackId,
      title: title ?? this.title,
      category: category ?? this.category,
      note: note ?? this.note,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      altitude: altitude ?? this.altitude,
      accuracy: accuracy ?? this.accuracy,
      heading: heading ?? this.heading,
      speed: speed ?? this.speed,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      customAttributes: customAttributes ?? this.customAttributes,
      uuid: uuid ?? this.uuid,
      trackUuid: trackUuid ?? this.trackUuid,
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
      'track_id': trackId,
      'title': title,
      'category': category,
      'note': note,
      'latitude': latitude,
      'longitude': longitude,
      'altitude': altitude,
      'accuracy': accuracy,
      'heading': heading,
      'speed': speed,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
      'attributes_json': customAttributes.isNotEmpty ? jsonEncode(customAttributes) : null,
    };
  }

  factory FieldMarking.fromMap(Map<String, dynamic> map) {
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

    return FieldMarking(
      id: map['id'],
      projectId: map['project_id'] as String? ?? '00000000-0000-0000-0000-000000000001',
      trackId: map['track_id'],
      title: map['title'],
      category: map['category'] ?? 'Other',
      note: map['note'],
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      altitude: (map['altitude'] as num?)?.toDouble(),
      accuracy: (map['accuracy'] as num?)?.toDouble(),
      heading: (map['heading'] as num?)?.toDouble(),
      speed: (map['speed'] as num?)?.toDouble(),
      createdAt: DateTime.parse(map['created_at']),
      updatedAt: map['updated_at'] != null ? DateTime.parse(map['updated_at']) : null,
      customAttributes: parsedAttributes,
      uuid: map['uuid'] as String?,
      trackUuid: map['track_uuid'] as String?,
      version: (map['version'] as int?) ?? 0,
      deletedAt: map['deleted_at'] != null ? DateTime.tryParse(map['deleted_at'].toString()) : null,
      syncStatus: (map['sync_status'] as String?) ?? 'pending',
      syncedAt: map['synced_at'] != null ? DateTime.tryParse(map['synced_at'].toString()) : null,
    );
  }
}

