enum TrackingStatus {
  idle,
  recording,
  paused,
}

class Track {
  final int? id;
  final String projectId;
  final String name;
  final DateTime startTime;
  final DateTime? endTime;
  final double distance; // in meters
  final Duration duration;
  final List<TrackPoint> points;

  /// True for a track built from an imported file (GPX/KML/...), not recorded
  /// on this device. Not stored in the database.
  final bool isImported;

  /// Imported layer this track was built from, if any.
  final int? sourceLayerId;

  /// Jeda / Lanjut moments of this track (loaded separately, not part of
  /// the tracks table row).
  final List<TrackEvent> events;

  // Sync metadata (populated from SQLite v14+)
  final String? uuid;
  final int version;
  final DateTime? updatedAt;
  final DateTime? deletedAt;
  final String syncStatus;
  final DateTime? syncedAt;

  Track({
    this.id,
    this.projectId = '00000000-0000-0000-0000-000000000001',
    required this.name,
    required this.startTime,
    this.endTime,
    this.distance = 0,
    this.duration = Duration.zero,
    this.points = const [],
    this.isImported = false,
    this.sourceLayerId,
    this.events = const [],
    this.uuid,
    this.version = 0,
    this.updatedAt,
    this.deletedAt,
    this.syncStatus = 'pending',
    this.syncedAt,
  });

  Track copyWith({
    int? id,
    String? projectId,
    String? name,
    DateTime? startTime,
    DateTime? endTime,
    double? distance,
    Duration? duration,
    List<TrackPoint>? points,
    String? uuid,
    int? version,
    DateTime? updatedAt,
    DateTime? deletedAt,
    String? syncStatus,
    DateTime? syncedAt,
  }) {
    return Track(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      name: name ?? this.name,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      distance: distance ?? this.distance,
      duration: duration ?? this.duration,
      points: points ?? this.points,
      isImported: isImported,
      sourceLayerId: sourceLayerId,
      events: events,
      uuid: uuid ?? this.uuid,
      version: version ?? this.version,
      updatedAt: updatedAt ?? this.updatedAt,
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
      'start_time': startTime.toIso8601String(),
      'end_time': endTime?.toIso8601String(),
      'distance': distance,
      'duration_seconds': duration.inSeconds,
    };
  }

  factory Track.fromMap(Map<String, dynamic> map) {
    return Track(
      id: map['id'],
      projectId: map['project_id'] as String? ?? '00000000-0000-0000-0000-000000000001',
      name: map['name'],
      startTime: DateTime.parse(map['start_time']),
      endTime: map['end_time'] != null ? DateTime.parse(map['end_time']) : null,
      distance: (map['distance'] as num?)?.toDouble() ?? 0.0,
      duration: Duration(seconds: map['duration_seconds'] ?? 0),
      uuid: map['uuid'] as String?,
      version: (map['version'] as int?) ?? 0,
      updatedAt: map['updated_at'] != null ? DateTime.tryParse(map['updated_at'].toString()) : null,
      deletedAt: map['deleted_at'] != null ? DateTime.tryParse(map['deleted_at'].toString()) : null,
      syncStatus: (map['sync_status'] as String?) ?? 'pending',
      syncedAt: map['synced_at'] != null ? DateTime.tryParse(map['synced_at'].toString()) : null,
    );
  }
}

class TrackPoint {
  final int? id;
  final int? trackId;
  final double latitude;
  final double longitude;
  final double? rawLatitude;
  final double? rawLongitude;
  final double? altitude;
  final double? accuracy;
  final double? speed;
  final double? heading;
  final bool isFiltered;
  final bool isOutlier;
  final String eventType;
  final DateTime timestamp;

  TrackPoint({
    this.id,
    this.trackId,
    required this.latitude,
    required this.longitude,
    this.rawLatitude,
    this.rawLongitude,
    this.altitude,
    this.accuracy,
    this.speed,
    this.heading,
    this.isFiltered = true,
    this.isOutlier = false,
    this.eventType = 'FRI',
    required this.timestamp,
  });

  /// Fixes with worse accuracy are kept but drawn/exported as low quality.
  static const double lowQualityAccuracy = 35.0;

  bool get isLowQuality => accuracy != null && accuracy! > lowQualityAccuracy;

  bool get isHeartbeat => eventType == 'HBD';

  bool get isValidCoordinate {
    return !latitude.isNaN &&
        !longitude.isNaN &&
        latitude >= -90.0 &&
        latitude <= 90.0 &&
        longitude >= -180.0 &&
        longitude <= 180.0;
  }

  TrackPoint copyWith({
    int? id,
    int? trackId,
    double? latitude,
    double? longitude,
    double? rawLatitude,
    double? rawLongitude,
    double? altitude,
    double? accuracy,
    double? speed,
    double? heading,
    bool? isFiltered,
    bool? isOutlier,
    String? eventType,
    DateTime? timestamp,
  }) {
    return TrackPoint(
      id: id ?? this.id,
      trackId: trackId ?? this.trackId,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      rawLatitude: rawLatitude ?? this.rawLatitude,
      rawLongitude: rawLongitude ?? this.rawLongitude,
      altitude: altitude ?? this.altitude,
      accuracy: accuracy ?? this.accuracy,
      speed: speed ?? this.speed,
      heading: heading ?? this.heading,
      isFiltered: isFiltered ?? this.isFiltered,
      isOutlier: isOutlier ?? this.isOutlier,
      eventType: eventType ?? this.eventType,
      timestamp: timestamp ?? this.timestamp,
    );
  }

  Map<String, dynamic> toMap(int trackId) {
    return {
      'id': id,
      'track_id': trackId,
      'latitude': latitude,
      'longitude': longitude,
      'raw_latitude': rawLatitude,
      'raw_longitude': rawLongitude,
      'altitude': altitude,
      'accuracy': accuracy,
      'speed': speed,
      'heading': heading,
      'is_outlier': isOutlier ? 1 : 0,
      'event_type': eventType,
      'timestamp': timestamp.toIso8601String(),
    };
  }

  factory TrackPoint.fromMap(Map<String, dynamic> map) {
    return TrackPoint(
      id: map['id'],
      trackId: map['track_id'],
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      rawLatitude: (map['raw_latitude'] as num?)?.toDouble(),
      rawLongitude: (map['raw_longitude'] as num?)?.toDouble(),
      altitude: (map['altitude'] as num?)?.toDouble(),
      accuracy: (map['accuracy'] as num?)?.toDouble(),
      speed: (map['speed'] as num?)?.toDouble(),
      heading: (map['heading'] as num?)?.toDouble(),
      isFiltered: map['is_filtered'] == null || map['is_filtered'] == 1,
      isOutlier: (map['is_outlier'] ?? 0) == 1,
      eventType: (map['event_type'] as String?) ?? 'FRI',
      timestamp: DateTime.parse(map['timestamp']),
    );
  }
}

enum TrackEventType { pause, resume }

/// A moment the user pressed Jeda (pause) or Lanjut (resume).
///
/// Only the time is required: where it happened is taken from the last point
/// before / first point after it. [latitude]/[longitude] are stored when known.
class TrackEvent {
  final int? id;
  final int trackId;
  final String? trackUuid;
  final TrackEventType type;
  final DateTime timestamp;
  final double? latitude;
  final double? longitude;
  final String? uuid;

  const TrackEvent({
    this.id,
    required this.trackId,
    this.trackUuid,
    required this.type,
    required this.timestamp,
    this.latitude,
    this.longitude,
    this.uuid,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'track_id': trackId,
        'type': type.name,
        'timestamp': timestamp.toIso8601String(),
        'latitude': latitude,
        'longitude': longitude,
      };

  factory TrackEvent.fromMap(Map<String, dynamic> map) => TrackEvent(
        id: map['id'] as int?,
        trackId: map['track_id'] as int,
        trackUuid: map['track_uuid'] as String?,
        type: TrackEventType.values.firstWhere(
          (t) => t.name == map['type'],
          orElse: () => TrackEventType.pause,
        ),
        timestamp: DateTime.parse(map['timestamp'] as String),
        latitude: (map['latitude'] as num?)?.toDouble(),
        longitude: (map['longitude'] as num?)?.toDouble(),
        uuid: map['uuid'] as String?,
      );
}
