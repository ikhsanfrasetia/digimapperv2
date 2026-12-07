import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'tracking_profile.dart';
import 'gps_quality_filter.dart';
import 'outlier_detector.dart';
import 'kalman_filter.dart';
import 'turn_detector.dart';

class GpsProcessResult {
  final bool isAccepted;
  final bool isOutlier;
  final bool shouldRecordPoint;
  final SamplingMode mode;
  final double rawLatitude;
  final double rawLongitude;
  final double filteredLatitude;
  final double filteredLongitude;
  final double? altitude;
  final double accuracy;
  /// Accuracy reported by the GPS for this fix (before smoothing).
  final double? rawAccuracy;
  final double speed;
  final double? heading;
  final DateTime timestamp;
  final double distanceDelta;
  final String? rejectionReason;

  const GpsProcessResult({
    required this.isAccepted,
    required this.isOutlier,
    required this.shouldRecordPoint,
    required this.mode,
    required this.rawLatitude,
    required this.rawLongitude,
    required this.filteredLatitude,
    required this.filteredLongitude,
    this.altitude,
    required this.accuracy,
    this.rawAccuracy,
    required this.speed,
    this.heading,
    required this.timestamp,
    required this.distanceDelta,
    this.rejectionReason,
  });

  factory GpsProcessResult.rejected({
    required Position rawPosition,
    required String reason,
  }) {
    return GpsProcessResult(
      isAccepted: false,
      isOutlier: false,
      shouldRecordPoint: false,
      mode: SamplingMode.poorGps,
      rawLatitude: rawPosition.latitude,
      rawLongitude: rawPosition.longitude,
      filteredLatitude: rawPosition.latitude,
      filteredLongitude: rawPosition.longitude,
      altitude: rawPosition.altitude,
      accuracy: rawPosition.accuracy,
      speed: rawPosition.speed,
      heading: rawPosition.heading,
      timestamp: rawPosition.timestamp,
      distanceDelta: 0.0,
      rejectionReason: reason,
    );
  }

  factory GpsProcessResult.outlier({
    required Position rawPosition,
    required String reason,
  }) {
    return GpsProcessResult(
      isAccepted: false,
      isOutlier: true,
      shouldRecordPoint: false,
      mode: SamplingMode.poorGps,
      rawLatitude: rawPosition.latitude,
      rawLongitude: rawPosition.longitude,
      filteredLatitude: rawPosition.latitude,
      filteredLongitude: rawPosition.longitude,
      altitude: rawPosition.altitude,
      accuracy: rawPosition.accuracy,
      speed: rawPosition.speed,
      heading: rawPosition.heading,
      timestamp: rawPosition.timestamp,
      distanceDelta: 0.0,
      rejectionReason: reason,
    );
  }
}

class AdaptiveGpsEngine {
  final TrackingProfile profile;
  late final GpsQualityFilter _qualityFilter;
  late final GpsOutlierDetector _outlierDetector;
  late final GpsKalmanFilter _kalmanFilter;
  late final TurnDetector _turnDetector;

  DateTime? _lastTimestamp;
  double? _lastRecordedLat;
  double? _lastRecordedLng;
  DateTime? _lastRecordedTime;
  double _totalDistance = 0.0;

  AdaptiveGpsEngine({TrackingProfile? profile}) : profile = profile ?? const TrackingProfile() {
    _qualityFilter = GpsQualityFilter(profile: this.profile);
    _outlierDetector = GpsOutlierDetector(profile: this.profile);
    _kalmanFilter = GpsKalmanFilter();
    _turnDetector = TurnDetector(profile: this.profile);
  }

  double get totalDistance => _totalDistance;

  /// Seeds the accumulated distance when a recording session is restored after
  /// the background service was restarted. A fresh engine starts at zero and
  /// would otherwise overwrite the distance already recorded for the track.
  void restoreTotalDistance(double meters) {
    _totalDistance = meters.isFinite && meters > 0 ? meters : 0.0;
  }

  void reset() {
    _lastTimestamp = null;
    _lastRecordedLat = null;
    _lastRecordedLng = null;
    _lastRecordedTime = null;
    _totalDistance = 0.0;
    _qualityFilter.reset();
    _outlierDetector.reset();
    _kalmanFilter.reset();
    _turnDetector.reset();
  }

  void onPause() {
    // Flush / reset Kalman internal temporal delta to avoid coordinate jumps upon resume
    _qualityFilter.reset();
    _kalmanFilter.reset();
    _outlierDetector.reset();
    _turnDetector.reset();
    _lastTimestamp = null;
  }

  void onResume() {
    _lastTimestamp = null;
  }

  void resetVelocity() {
    _kalmanFilter.resetVelocity();
  }

  GpsProcessResult processPosition(
    Position rawPosition, {
    DateTime? now,
    bool isConfirmedStationary = false,
    bool forceRecord = false,
  }) {
    // 1. Quality Filter check
    final qualityCheck = _qualityFilter.validate(
      rawPosition,
      lastTimestamp: _lastTimestamp,
      now: now,
      isConfirmedStationary: isConfirmedStationary,
    );
    if (!qualityCheck.isValid) {
      if (profile.enableDiagnosticsLogging) {
        debugPrint('[GNSS ENGINE] Quality Filter Rejected: ${qualityCheck.rejectionReason}');
      }
      return GpsProcessResult.rejected(
        rawPosition: rawPosition,
        reason: qualityCheck.rejectionReason ?? 'Failed quality check',
      );
    }

    // 2. Outlier / Suspicious Jump Check
    final outlierCheck = _outlierDetector.checkOutlier(rawPosition);
    if (outlierCheck.isOutlier) {
      if (profile.enableDiagnosticsLogging) {
        debugPrint('[GNSS ENGINE] Outlier Detected: ${outlierCheck.reason}');
      }
      return GpsProcessResult.outlier(
        rawPosition: rawPosition,
        reason: outlierCheck.reason ?? 'Outlier jump detected',
      );
    }

    _lastTimestamp = rawPosition.timestamp;

    // 3. If confirmed stationary (Location Pinning), zero Kalman velocity and
    // suppress route point recording & odometer distance accumulation.
    if (isConfirmedStationary) {
      _kalmanFilter.resetVelocity();
      final pinned = _kalmanFilter.process(
        rawLat: rawPosition.latitude,
        rawLng: rawPosition.longitude,
        accuracy: rawPosition.accuracy,
        timestamp: rawPosition.timestamp,
        speed: 0.0,
        heading: rawPosition.heading,
        isTurnActive: false,
      );
      _kalmanFilter.resetVelocity();
      return GpsProcessResult(
        isAccepted: true,
        isOutlier: false,
        shouldRecordPoint: false,
        mode: SamplingMode.stationary,
        rawLatitude: rawPosition.latitude,
        rawLongitude: rawPosition.longitude,
        filteredLatitude: pinned.latitude,
        filteredLongitude: pinned.longitude,
        altitude: rawPosition.altitude,
        accuracy: pinned.estimatedAccuracy,
        rawAccuracy: rawPosition.accuracy,
        speed: 0.0,
        heading: rawPosition.heading,
        timestamp: rawPosition.timestamp,
        distanceDelta: 0.0,
      );
    }

    // 4. Turn Detection
    final isTurn = _turnDetector.processPoint(
      lat: rawPosition.latitude,
      lng: rawPosition.longitude,
      speed: rawPosition.speed,
      heading: rawPosition.heading,
    );

    // 4. Sampling Mode Selection
    final SamplingMode mode;
    if (rawPosition.accuracy > (profile.maxAcceptedAccuracy * 0.75)) {
      mode = SamplingMode.poorGps;
    } else if (isTurn) {
      mode = SamplingMode.turnDetected;
    } else if (rawPosition.speed < 0.5) {
      mode = SamplingMode.stationary;
    } else if (rawPosition.speed < 2.0) {
      mode = SamplingMode.slowMovement;
    } else if (rawPosition.speed < 10.0) {
      mode = SamplingMode.normalMovement;
    } else {
      mode = SamplingMode.highSpeed;
    }

    // 5. Kalman Filter Smoothing
    final filteredCoord = _kalmanFilter.process(
      rawLat: rawPosition.latitude,
      rawLng: rawPosition.longitude,
      accuracy: rawPosition.accuracy,
      timestamp: rawPosition.timestamp,
      speed: rawPosition.speed,
      heading: rawPosition.heading,
      isTurnActive: isTurn,
    );

    // 6. Adaptive Decimation & Recording Decider
    double distanceDelta = 0.0;
    bool shouldRecord = false;

    if (_lastRecordedLat == null || _lastRecordedLng == null || _lastRecordedTime == null) {
      // First point always recorded
      shouldRecord = true;
      distanceDelta = 0.0;
    } else {
      distanceDelta = Geolocator.distanceBetween(
        _lastRecordedLat!,
        _lastRecordedLng!,
        filteredCoord.latitude,
        filteredCoord.longitude,
      );

      final timeSinceLastRecord = rawPosition.timestamp.difference(_lastRecordedTime!);

      switch (mode) {
        case SamplingMode.stationary:
          // In stationary mode, only record if displacement is meaningful and interval expired
          if (forceRecord ||
              (distanceDelta >= profile.stationaryDistanceThreshold &&
                  timeSinceLastRecord >= profile.stationaryInterval)) {
            shouldRecord = true;
          }
          break;

        case SamplingMode.turnDetected:
          // In turn mode, record with high resolution to capture curve geometry
          if (forceRecord ||
              distanceDelta >= 1.0 ||
              timeSinceLastRecord >= profile.turnInterval) {
            shouldRecord = true;
          }
          break;

        case SamplingMode.slowMovement:
          if (forceRecord ||
              distanceDelta >= profile.distanceThreshold ||
              timeSinceLastRecord >= profile.slowMovementInterval) {
            shouldRecord = true;
          }
          break;

        case SamplingMode.normalMovement:
          if (forceRecord ||
              distanceDelta >= profile.distanceThreshold ||
              timeSinceLastRecord >= profile.normalMovementInterval) {
            shouldRecord = true;
          }
          break;

        case SamplingMode.highSpeed:
          if (forceRecord ||
              distanceDelta >= (profile.distanceThreshold * 2.0) ||
              timeSinceLastRecord >= profile.highSpeedInterval) {
            shouldRecord = true;
          }
          break;

        case SamplingMode.poorGps:
          if (forceRecord ||
              (distanceDelta >= (profile.distanceThreshold * 1.5) &&
                  timeSinceLastRecord >= profile.normalMovementInterval)) {
            shouldRecord = true;
          }
          break;
      }
    }

    if (shouldRecord) {
      _lastRecordedLat = filteredCoord.latitude;
      _lastRecordedLng = filteredCoord.longitude;
      _lastRecordedTime = rawPosition.timestamp;
      _totalDistance += distanceDelta;
    }

    if (profile.enableDiagnosticsLogging) {
      debugPrint('[GNSS ENGINE] Mode: ${mode.name}, Record: $shouldRecord, Dist: ${distanceDelta.toStringAsFixed(1)}m, Turn: $isTurn');
    }

    return GpsProcessResult(
      isAccepted: true,
      isOutlier: false,
      shouldRecordPoint: shouldRecord,
      mode: mode,
      rawLatitude: rawPosition.latitude,
      rawLongitude: rawPosition.longitude,
      filteredLatitude: filteredCoord.latitude,
      filteredLongitude: filteredCoord.longitude,
      altitude: rawPosition.altitude,
      accuracy: filteredCoord.estimatedAccuracy,
      rawAccuracy: rawPosition.accuracy,
      speed: rawPosition.speed,
      heading: rawPosition.heading,
      timestamp: rawPosition.timestamp,
      distanceDelta: distanceDelta,
    );
  }
}
