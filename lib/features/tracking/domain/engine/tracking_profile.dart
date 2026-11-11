enum SamplingMode {
  stationary,
  slowMovement,
  normalMovement,
  highSpeed,
  turnDetected,
  poorGps,
}

class TrackingProfile {
  final Duration stationaryInterval;
  final Duration slowMovementInterval;
  final Duration normalMovementInterval;
  final Duration highSpeedInterval;
  final Duration turnInterval;
  final double distanceThreshold; // in meters
  final double stationaryDistanceThreshold; // in meters
  final double turnAngleThreshold; // in degrees
  final double maxAcceptedAccuracy; // in meters
  final double maxSpeedMps; // in m/s (e.g. 75 m/s = 270 km/h)
  final double maxJumpSpeedMps; // in m/s (e.g. 50 m/s for outlier detection)
  final bool enableDiagnosticsLogging;

  const TrackingProfile({
    this.stationaryInterval = const Duration(seconds: 5),
    this.slowMovementInterval = const Duration(seconds: 3),
    this.normalMovementInterval = const Duration(seconds: 2),
    this.highSpeedInterval = const Duration(seconds: 1),
    this.turnInterval = const Duration(seconds: 1),
    this.distanceThreshold = 3.0,
    this.stationaryDistanceThreshold = 1.5,
    this.turnAngleThreshold = 25.0,
    this.maxAcceptedAccuracy = 35.0,
    this.maxSpeedMps = 75.0,
    this.maxJumpSpeedMps = 50.0,
    this.enableDiagnosticsLogging = false,
  });

  /// Factory for high-precision field survey profile
  factory TrackingProfile.highPrecision() {
    return const TrackingProfile(
      stationaryInterval: Duration(seconds: 4),
      slowMovementInterval: Duration(seconds: 2),
      normalMovementInterval: Duration(seconds: 1),
      highSpeedInterval: Duration(seconds: 1),
      turnInterval: Duration(seconds: 1),
      distanceThreshold: 2.0,
      stationaryDistanceThreshold: 1.0,
      turnAngleThreshold: 20.0,
      maxAcceptedAccuracy: 25.0,
    );
  }

  /// Factory for battery saving long-distance patrol profile
  factory TrackingProfile.batterySaver() {
    return const TrackingProfile(
      stationaryInterval: Duration(seconds: 10),
      slowMovementInterval: Duration(seconds: 5),
      normalMovementInterval: Duration(seconds: 4),
      // 1 s at vehicle speed in every profile: at 100 km/h 2 s means a point
      // every ~56 m, which turns bends into straight chords.
      highSpeedInterval: Duration(seconds: 1),
      turnInterval: Duration(seconds: 2),
      distanceThreshold: 5.0,
      stationaryDistanceThreshold: 3.0,
      turnAngleThreshold: 30.0,
      maxAcceptedAccuracy: 40.0,
    );
  }

  TrackingProfile copyWith({
    Duration? stationaryInterval,
    Duration? slowMovementInterval,
    Duration? normalMovementInterval,
    Duration? highSpeedInterval,
    Duration? turnInterval,
    double? distanceThreshold,
    double? stationaryDistanceThreshold,
    double? turnAngleThreshold,
    double? maxAcceptedAccuracy,
    double? maxSpeedMps,
    double? maxJumpSpeedMps,
    bool? enableDiagnosticsLogging,
  }) {
    return TrackingProfile(
      stationaryInterval: stationaryInterval ?? this.stationaryInterval,
      slowMovementInterval: slowMovementInterval ?? this.slowMovementInterval,
      normalMovementInterval: normalMovementInterval ?? this.normalMovementInterval,
      highSpeedInterval: highSpeedInterval ?? this.highSpeedInterval,
      turnInterval: turnInterval ?? this.turnInterval,
      distanceThreshold: distanceThreshold ?? this.distanceThreshold,
      stationaryDistanceThreshold: stationaryDistanceThreshold ?? this.stationaryDistanceThreshold,
      turnAngleThreshold: turnAngleThreshold ?? this.turnAngleThreshold,
      maxAcceptedAccuracy: maxAcceptedAccuracy ?? this.maxAcceptedAccuracy,
      maxSpeedMps: maxSpeedMps ?? this.maxSpeedMps,
      maxJumpSpeedMps: maxJumpSpeedMps ?? this.maxJumpSpeedMps,
      enableDiagnosticsLogging: enableDiagnosticsLogging ?? this.enableDiagnosticsLogging,
    );
  }
}
