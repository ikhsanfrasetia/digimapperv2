import 'tree_side_classification.dart';

/// Status of a tree mapping record in its lifecycle.
enum TreeRecordStatus { candidate, confirmed, duplicate, invalid }

/// Synchronization status for server sync.
enum SyncStatus { pending, synced, failed }

/// A single tree observation persisted to SQLite.
class TreeMappingRecord {
  final int? id;
  final String sessionId;
  final String trackId;
  final TreeSide side;
  final double latitude;
  final double longitude;
  final double? altitude;
  final double accuracy;
  final double deviceLatitude;
  final double deviceLongitude;
  final double? deviceHeading;
  final double? estimatedDistance;
  final double? estimatedBearing;
  final double confidence;
  final String detectionClass; // 'palm_base' or 'palm_trunk'
  final String coordinateMethod;
  final DateTime createdAt;
  final DateTime updatedAt;
  final TreeRecordStatus status;
  final SyncStatus syncStatus;
  final String positionSource;
  final String fixQuality;
  final int detectionCount;
  final String? duplicateOfTreeId;

  const TreeMappingRecord({
    this.id,
    required this.sessionId,
    required this.trackId,
    required this.side,
    required this.latitude,
    required this.longitude,
    this.altitude,
    required this.accuracy,
    required this.deviceLatitude,
    required this.deviceLongitude,
    this.deviceHeading,
    this.estimatedDistance,
    this.estimatedBearing,
    required this.confidence,
    required this.detectionClass,
    this.coordinateMethod = 'CAMERA_RAY_ESTIMATE',
    required this.createdAt,
    required this.updatedAt,
    this.status = TreeRecordStatus.candidate,
    this.syncStatus = SyncStatus.pending,
    this.positionSource = 'GNSS',
    this.fixQuality = 'GPS',
    this.detectionCount = 1,
    this.duplicateOfTreeId,
  });

  TreeMappingRecord copyWith({
    int? id,
    String? sessionId,
    String? trackId,
    TreeSide? side,
    double? latitude,
    double? longitude,
    double? altitude,
    double? accuracy,
    double? deviceLatitude,
    double? deviceLongitude,
    double? deviceHeading,
    double? estimatedDistance,
    double? estimatedBearing,
    double? confidence,
    String? detectionClass,
    String? coordinateMethod,
    DateTime? createdAt,
    DateTime? updatedAt,
    TreeRecordStatus? status,
    SyncStatus? syncStatus,
    String? positionSource,
    String? fixQuality,
    int? detectionCount,
    String? duplicateOfTreeId,
  }) {
    return TreeMappingRecord(
      id: id ?? this.id,
      sessionId: sessionId ?? this.sessionId,
      trackId: trackId ?? this.trackId,
      side: side ?? this.side,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      altitude: altitude ?? this.altitude,
      accuracy: accuracy ?? this.accuracy,
      deviceLatitude: deviceLatitude ?? this.deviceLatitude,
      deviceLongitude: deviceLongitude ?? this.deviceLongitude,
      deviceHeading: deviceHeading ?? this.deviceHeading,
      estimatedDistance: estimatedDistance ?? this.estimatedDistance,
      estimatedBearing: estimatedBearing ?? this.estimatedBearing,
      confidence: confidence ?? this.confidence,
      detectionClass: detectionClass ?? this.detectionClass,
      coordinateMethod: coordinateMethod ?? this.coordinateMethod,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      status: status ?? this.status,
      syncStatus: syncStatus ?? this.syncStatus,
      positionSource: positionSource ?? this.positionSource,
      fixQuality: fixQuality ?? this.fixQuality,
      detectionCount: detectionCount ?? this.detectionCount,
      duplicateOfTreeId: duplicateOfTreeId ?? this.duplicateOfTreeId,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'session_id': sessionId,
      'track_id': trackId,
      'side': side.name,
      'latitude': latitude,
      'longitude': longitude,
      'altitude': altitude,
      'accuracy': accuracy,
      'device_latitude': deviceLatitude,
      'device_longitude': deviceLongitude,
      'device_heading': deviceHeading,
      'estimated_distance': estimatedDistance,
      'estimated_bearing': estimatedBearing,
      'confidence': confidence,
      'detection_class': detectionClass,
      'coordinate_method': coordinateMethod,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'status': status.name,
      'sync_status': syncStatus.name,
      'position_source': positionSource,
      'fix_quality': fixQuality,
      'detection_count': detectionCount,
      'duplicate_of_tree_id': duplicateOfTreeId,
    };
  }

  factory TreeMappingRecord.fromMap(Map<String, dynamic> map) {
    return TreeMappingRecord(
      id: map['id'] as int?,
      sessionId: map['session_id'] as String,
      trackId: map['track_id'] as String,
      side: TreeSide.values.firstWhere(
        (e) => e.name == map['side'],
        orElse: () => TreeSide.left,
      ),
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      altitude: (map['altitude'] as num?)?.toDouble(),
      accuracy: (map['accuracy'] as num).toDouble(),
      deviceLatitude: (map['device_latitude'] as num).toDouble(),
      deviceLongitude: (map['device_longitude'] as num).toDouble(),
      deviceHeading: (map['device_heading'] as num?)?.toDouble(),
      estimatedDistance: (map['estimated_distance'] as num?)?.toDouble(),
      estimatedBearing: (map['estimated_bearing'] as num?)?.toDouble(),
      confidence: (map['confidence'] as num).toDouble(),
      detectionClass: map['detection_class'] as String,
      coordinateMethod: map['coordinate_method'] as String? ?? 'CAMERA_RAY_ESTIMATE',
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      status: TreeRecordStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => TreeRecordStatus.candidate,
      ),
      syncStatus: SyncStatus.values.firstWhere(
        (e) => e.name == map['sync_status'],
        orElse: () => SyncStatus.pending,
      ),
      positionSource: map['position_source'] as String? ?? 'GNSS',
      fixQuality: map['fix_quality'] as String? ?? 'GPS',
      detectionCount: (map['detection_count'] as int?) ?? 1,
      duplicateOfTreeId: map['duplicate_of_tree_id'] as String?,
    );
  }

  /// JSON payload for server sync.
  Map<String, dynamic> toSyncPayload() {
    return {
      'sessionId': sessionId,
      'treeId': trackId,
      'trackId': trackId,
      'side': side.name.toUpperCase(),
      'latitude': latitude,
      'longitude': longitude,
      'accuracy': accuracy,
      'altitude': altitude,
      'heading': deviceHeading,
      'estimatedDistance': estimatedDistance,
      'estimatedBearing': estimatedBearing,
      'confidence': confidence,
      'detectionClass': detectionClass,
      'coordinateMethod': coordinateMethod,
      'positionSource': positionSource,
      'fixQuality': fixQuality,
      'timestamp': createdAt.toIso8601String(),
    };
  }

  @override
  String toString() =>
      'TreeMappingRecord($trackId, $detectionClass, ${side.name}, ${status.name})';
}
