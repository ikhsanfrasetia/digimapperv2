class WaypointPhoto {
  final int? id;
  final String? uuid;
  final int waypointId;
  final String? waypointUuid;
  final String filePath;
  final String? originalFilePath;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? accuracy;
  final double? heading;
  final double? speed;
  final bool hasTimestampOverlay;
  final String? storageObjectId;
  final String? remoteUrl;
  final String uploadStatus; // 'pending' | 'uploaded' | 'failed'
  final String? checksumSha256;
  final int? fileSize;
  final String? mimeType;
  final int version;
  final String syncStatus;

  const WaypointPhoto({
    this.id,
    this.uuid,
    required this.waypointId,
    this.waypointUuid,
    required this.filePath,
    this.originalFilePath,
    required this.createdAt,
    this.updatedAt,
    this.deletedAt,
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.accuracy,
    this.heading,
    this.speed,
    this.hasTimestampOverlay = true,
    this.storageObjectId,
    this.remoteUrl,
    this.uploadStatus = 'pending',
    this.checksumSha256,
    this.fileSize,
    this.mimeType,
    this.version = 0,
    this.syncStatus = 'pending',
  });

  bool get isUploaded =>
      uploadStatus == 'uploaded' &&
      storageObjectId != null &&
      storageObjectId!.isNotEmpty;

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (uuid != null) 'uuid': uuid,
      'waypoint_id': waypointId,
      if (waypointUuid != null) 'waypoint_uuid': waypointUuid,
      'file_path': filePath,
      'original_file_path': originalFilePath,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
      'deleted_at': deletedAt?.toIso8601String(),
      'latitude': latitude,
      'longitude': longitude,
      'altitude': altitude,
      'accuracy': accuracy,
      'heading': heading,
      'speed': speed,
      'has_timestamp_overlay': hasTimestampOverlay ? 1 : 0,
      'storage_object_id': storageObjectId,
      'remote_url': remoteUrl,
      'upload_status': uploadStatus,
      'checksum_sha256': checksumSha256,
      'file_size': fileSize,
      'mime_type': mimeType,
      'version': version,
      'sync_status': syncStatus,
    };
  }

  factory WaypointPhoto.fromMap(Map<String, dynamic> map) {
    return WaypointPhoto(
      id: map['id'] as int?,
      uuid: map['uuid'] as String?,
      waypointId: map['waypoint_id'] as int,
      waypointUuid: map['waypoint_uuid'] as String?,
      filePath: map['file_path'] as String,
      originalFilePath: map['original_file_path'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: map['updated_at'] != null
          ? DateTime.tryParse(map['updated_at'].toString())
          : null,
      deletedAt: map['deleted_at'] != null
          ? DateTime.tryParse(map['deleted_at'].toString())
          : null,
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      altitude: (map['altitude'] as num?)?.toDouble(),
      accuracy: (map['accuracy'] as num?)?.toDouble(),
      heading: (map['heading'] as num?)?.toDouble(),
      speed: (map['speed'] as num?)?.toDouble(),
      hasTimestampOverlay: (map['has_timestamp_overlay'] ?? 1) == 1,
      storageObjectId: map['storage_object_id'] as String?,
      remoteUrl: map['remote_url'] as String?,
      uploadStatus: (map['upload_status'] as String?) ?? 'pending',
      checksumSha256: map['checksum_sha256'] as String?,
      fileSize: map['file_size'] as int?,
      mimeType: map['mime_type'] as String?,
      version: (map['version'] as int?) ?? 0,
      syncStatus: (map['sync_status'] as String?) ?? 'pending',
    );
  }
}
