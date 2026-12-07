import 'package:flutter_activity_recognition/flutter_activity_recognition.dart';
import 'package:geolocator/geolocator.dart' hide ActivityType;
import '../models/track.dart';

/// Result of feeding a physical activity recognition update into [TelematicsStateMachine].
class TelematicsTransition {
  final bool enteredStationary;
  final bool exitedStationary;

  const TelematicsTransition({
    this.enteredStationary = false,
    this.exitedStationary = false,
  });
}

/// Telematics state machine managing fast stationary confirmation (`STILL` >= 6s
/// on HIGH confidence & speed < 0.3 m/s, or >= 12s on MEDIUM), Location Pinning,
/// indoor multipath wake-up protection, and `IGN_ON` / `FRI` / `HBD` event labeling.
class TelematicsStateMachine {
  static const Duration fastStillHoldDuration = Duration(seconds: 6);
  static const Duration mediumStillHoldDuration = Duration(seconds: 12);
  static const Duration stillHoldDuration = mediumStillHoldDuration;
  static const Duration heartbeatInterval = Duration(minutes: 5);
  static const double extremeWakeDistanceMeters = 50.0;
  static const double extremeWakeStepDistanceMeters = 5.0;
  static const double fallbackWakeDistanceMeters = 25.0;
  static const double wakeMaxAccuracyMeters = 15.0;
  static const double fastStationaryMaxSpeedMps = 0.3;
  static const double stationaryMaxSpeedMps = 0.5;

  bool hasActivityPermission;
  bool isConfirmedStationary = false;
  TrackPoint? pinnedPosition;
  DateTime? _stillSince;
  Activity? _lastTrustedActivity;
  Position? _pendingExtremeWakeFix;
  String _nextEventType = 'FRI';

  TelematicsStateMachine({this.hasActivityPermission = false});

  bool get hasPendingIgnOn => _nextEventType == 'IGN_ON';

  bool get _isActivelyStill =>
      hasActivityPermission &&
      _lastTrustedActivity != null &&
      _lastTrustedActivity!.type == ActivityType.STILL &&
      _isTrustedConfidence(_lastTrustedActivity!.confidence);

  Duration _requiredStillHoldDuration(double lastSpeedMps) {
    if (_lastTrustedActivity?.confidence == ActivityConfidence.HIGH &&
        lastSpeedMps < fastStationaryMaxSpeedMps) {
      return fastStillHoldDuration;
    }
    return mediumStillHoldDuration;
  }

  void reset({bool? hasActivityPermission}) {
    if (hasActivityPermission != null) {
      this.hasActivityPermission = hasActivityPermission;
    }
    isConfirmedStationary = false;
    pinnedPosition = null;
    _stillSince = null;
    _lastTrustedActivity = null;
    _pendingExtremeWakeFix = null;
    _nextEventType = 'FRI';
  }

  void onPause() {
    isConfirmedStationary = false;
    pinnedPosition = null;
    _stillSince = null;
    _lastTrustedActivity = null;
    _pendingExtremeWakeFix = null;
  }

  void onResume() {
    isConfirmedStationary = false;
    pinnedPosition = null;
    _stillSince = null;
    _lastTrustedActivity = null;
    _pendingExtremeWakeFix = null;
  }

  static bool _isTrustedConfidence(ActivityConfidence confidence) {
    return confidence == ActivityConfidence.HIGH ||
        confidence == ActivityConfidence.MEDIUM;
  }

  static bool _isMovingActivity(ActivityType type) {
    return type == ActivityType.WALKING ||
        type == ActivityType.ON_BICYCLE ||
        type == ActivityType.RUNNING ||
        type == ActivityType.IN_VEHICLE;
  }

  /// Evaluates an incoming physical activity recognition event.
  TelematicsTransition onActivity(
    Activity activity, {
    required double lastSpeedMps,
    required TrackPoint? lastRecordedPoint,
    DateTime? now,
  }) {
    if (!hasActivityPermission) {
      return const TelematicsTransition();
    }
    if (!_isTrustedConfidence(activity.confidence)) {
      return const TelematicsTransition();
    }

    final ts = now ?? DateTime.now();
    _lastTrustedActivity = activity;

    if (activity.type == ActivityType.STILL) {
      _stillSince ??= ts;
      final requiredHold = _requiredStillHoldDuration(lastSpeedMps);
      if (!isConfirmedStationary &&
          lastRecordedPoint != null &&
          lastSpeedMps < stationaryMaxSpeedMps &&
          ts.difference(_stillSince!) >= requiredHold) {
        isConfirmedStationary = true;
        pinnedPosition = lastRecordedPoint;
        _pendingExtremeWakeFix = null;
        return const TelematicsTransition(enteredStationary: true);
      }
      return const TelematicsTransition();
    }

    if (_isMovingActivity(activity.type)) {
      _stillSince = null;
      _pendingExtremeWakeFix = null;
      if (isConfirmedStationary) {
        isConfirmedStationary = false;
        pinnedPosition = null;
        _nextEventType = 'IGN_ON';
        return const TelematicsTransition(exitedStationary: true);
      }
    }

    return const TelematicsTransition();
  }

  /// Checks whether a sustained `STILL` window has reached its confirmation
  /// threshold (`6s` for HIGH confidence & speed < 0.3 m/s, `12s` for MEDIUM)
  /// even if no new activity event was emitted since entering `STILL`.
  bool checkStillHoldElapsed({
    required double lastSpeedMps,
    required TrackPoint? lastRecordedPoint,
    DateTime? now,
  }) {
    if (!hasActivityPermission ||
        isConfirmedStationary ||
        _stillSince == null ||
        lastRecordedPoint == null ||
        lastSpeedMps >= stationaryMaxSpeedMps) {
      return false;
    }
    final ts = now ?? DateTime.now();
    final requiredHold = _requiredStillHoldDuration(lastSpeedMps);
    if (ts.difference(_stillSince!) >= requiredHold) {
      isConfirmedStationary = true;
      pinnedPosition = lastRecordedPoint;
      _pendingExtremeWakeFix = null;
      return true;
    }
    return false;
  }

  /// Evaluates GPS wake-up condition while confirmed stationary:
  /// - When physical sensor is actively `STILL` (`HIGH` or `MEDIUM`): prevents
  ///   indoor multipath wake-up on 12–25 m jumps and requires 2 consecutive valid
  ///   fixes > 50.0 m from [pinnedPosition] with `accuracy <= 15.0 m` and step
  ///   distance > 5.0 m between fixes.
  /// - When activity permission is unavailable: uses > 25.0 m from
  ///   [pinnedPosition] with `accuracy <= 15.0 m`.
  bool evaluateGpsWakeUp(
    Position position, {
    required bool isValidAndNotOutlier,
  }) {
    if (!isConfirmedStationary || pinnedPosition == null) {
      return false;
    }
    if (!isValidAndNotOutlier) {
      _pendingExtremeWakeFix = null;
      return false;
    }
    if (!position.accuracy.isFinite ||
        position.accuracy <= 0 ||
        position.accuracy > wakeMaxAccuracyMeters) {
      _pendingExtremeWakeFix = null;
      return false;
    }

    final distance = Geolocator.distanceBetween(
      pinnedPosition!.latitude,
      pinnedPosition!.longitude,
      position.latitude,
      position.longitude,
    );

    if (_isActivelyStill) {
      if (distance <= extremeWakeDistanceMeters) {
        _pendingExtremeWakeFix = null;
        return false;
      }
      final prev = _pendingExtremeWakeFix;
      if (prev == null) {
        _pendingExtremeWakeFix = position;
        return false;
      }
      final stepDistance = Geolocator.distanceBetween(
        prev.latitude,
        prev.longitude,
        position.latitude,
        position.longitude,
      );
      if (stepDistance > extremeWakeStepDistanceMeters) {
        isConfirmedStationary = false;
        _stillSince = null;
        pinnedPosition = null;
        _pendingExtremeWakeFix = null;
        _nextEventType = 'IGN_ON';
        return true;
      }
      _pendingExtremeWakeFix = position;
      return false;
    }

    if (distance > fallbackWakeDistanceMeters) {
      isConfirmedStationary = false;
      _stillSince = null;
      pinnedPosition = null;
      _pendingExtremeWakeFix = null;
      _nextEventType = 'IGN_ON';
      return true;
    }
    return false;
  }

  /// Returns the event type (`IGN_ON` or `FRI`) for the next recorded route point
  /// and resets subsequent points to `FRI`.
  String consumeRouteEventType() {
    final type = _nextEventType;
    _nextEventType = 'FRI';
    return type;
  }

  /// Builds an `HBD` heartbeat point anchored at [pinnedPosition].
  TrackPoint? buildHeartbeatPoint({
    required int trackId,
    DateTime? now,
  }) {
    final pin = pinnedPosition;
    if (pin == null) return null;
    return TrackPoint(
      trackId: trackId,
      latitude: pin.latitude,
      longitude: pin.longitude,
      rawLatitude: pin.rawLatitude,
      rawLongitude: pin.rawLongitude,
      altitude: pin.altitude,
      accuracy: pin.accuracy,
      speed: 0.0,
      heading: pin.heading,
      isFiltered: true,
      isOutlier: false,
      eventType: 'HBD',
      timestamp: now ?? DateTime.now(),
    );
  }
}
