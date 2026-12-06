class FieldMarkingPhoto {
  final int? id;
  final int markingId;
  final String filePath;
  final String? originalFilePath;
  final DateTime createdAt;
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? accuracy;
  final double? heading;
  final double? speed;
  final bool hasTimestampOverlay;
  final String? uuid;
  final String? markingUuid;
  final String? storageObjectId;
  final String? remoteUrl;
  final String uploadStatus;
  final String? checksumSha256;
  final int? fileSize;
  final String? mimeType;
  final int version;
  final DateTime? updatedAt;
  final DateTime? deletedAt;
  final String syncStatus;

  FieldMarkingPhoto({
    this.id,
    required this.markingId,
    required this.filePath,
    this.originalFilePath,
    required this.createdAt,
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.accuracy,
    this.heading,
    this.speed,
    this.hasTimestampOverlay = true,
    this.uuid,
    this.markingUuid,
    this.storageObjectId,
    this.remoteUrl,
    this.uploadStatus = 'pending',
    this.checksumSha256,
    this.fileSize,
    this.mimeType,
    this.version = 0,
    this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'pending',
  });

  bool get isUploaded =>
      uploadStatus == 'uploaded' &&
      storageObjectId != null &&
      storageObjectId!.isNotEmpty;

  bool get isValidCoordinate {
    return !latitude.isNaN &&
        !longitude.isNaN &&
        latitude >= -90.0 &&
        latitude <= 90.0 &&
        longitude >= -180.0 &&
        longitude <= 180.0;
  }

  FieldMarkingPhoto copyWith({
    int? id,
    int? markingId,
    String? filePath,
    String? originalFilePath,
    DateTime? createdAt,
    double? latitude,
    double? longitude,
    double? altitude,
    double? accuracy,
    double? heading,
    double? speed,
    bool? hasTimestampOverlay,
  }) {
    return FieldMarkingPhoto(
      id: id ?? this.id,
      markingId: markingId ?? this.markingId,
      filePath: filePath ?? this.filePath,
      originalFilePath: originalFilePath ?? this.originalFilePath,
      createdAt: createdAt ?? this.createdAt,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      altitude: altitude ?? this.altitude,
      accuracy: accuracy ?? this.accuracy,
      heading: heading ?? this.heading,
      speed: speed ?? this.speed,
      hasTimestampOverlay: hasTimestampOverlay ?? this.hasTimestampOverlay,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'marking_id': markingId,
      'file_path': filePath,
      'original_file_path': originalFilePath,
      'created_at': createdAt.toIso8601String(),
      'latitude': latitude,
      'longitude': longitude,
      'altitude': altitude,
      'accuracy': accuracy,
      'heading': heading,
      'speed': speed,
      'has_timestamp_overlay': hasTimestampOverlay ? 1 : 0,
    };
  }

  factory FieldMarkingPhoto.fromMap(Map<String, dynamic> map) {
    return FieldMarkingPhoto(
      id: map['id'],
      markingId: map['marking_id'],
      filePath: map['file_path'],
      originalFilePath: map['original_file_path'],
      createdAt: DateTime.parse(map['created_at']),
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      altitude: (map['altitude'] as num?)?.toDouble(),
      accuracy: (map['accuracy'] as num?)?.toDouble(),
      heading: (map['heading'] as num?)?.toDouble(),
      speed: (map['speed'] as num?)?.toDouble(),
      hasTimestampOverlay: (map['has_timestamp_overlay'] ?? 1) == 1,
      uuid: map['uuid'] as String?,
      markingUuid: map['marking_uuid'] as String?,
      storageObjectId: map['storage_object_id'] as String?,
      remoteUrl: map['remote_url'] as String?,
      uploadStatus: (map['upload_status'] as String?) ?? 'pending',
      checksumSha256: map['checksum_sha256'] as String?,
      fileSize: map['file_size'] as int?,
      mimeType: map['mime_type'] as String?,
      version: (map['version'] as int?) ?? 0,
      updatedAt: map['updated_at'] != null ? DateTime.tryParse(map['updated_at'].toString()) : null,
      deletedAt: map['deleted_at'] != null ? DateTime.tryParse(map['deleted_at'].toString()) : null,
      syncStatus: (map['sync_status'] as String?) ?? 'pending',
    );
  }
}
