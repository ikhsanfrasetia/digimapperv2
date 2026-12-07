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

/// Telematics state machine managing stationary confirmation (`STILL` >= 15s),
/// Location Pinning, and `IGN_ON` / `FRI` / `HBD` event labeling.
class TelematicsStateMachine {
  static const Duration stillHoldDuration = Duration(seconds: 15);
  static const Duration heartbeatInterval = Duration(minutes: 5);
  static const double wakeDistanceMeters = 12.0;
  static const double wakeMaxAccuracyMeters = 20.0;
  static const double stationaryMaxSpeedMps = 0.5;

  bool hasActivityPermission;
  bool isConfirmedStationary = false;
  TrackPoint? pinnedPosition;
  DateTime? _stillSince;
  String _nextEventType = 'FRI';

  TelematicsStateMachine({this.hasActivityPermission = false});

  bool get hasPendingIgnOn => _nextEventType == 'IGN_ON';

  void reset({bool? hasActivityPermission}) {
    if (hasActivityPermission != null) {
      this.hasActivityPermission = hasActivityPermission;
    }
    isConfirmedStationary = false;
    pinnedPosition = null;
    _stillSince = null;
    _nextEventType = 'FRI';
  }

  void onPause() {
    isConfirmedStationary = false;
    pinnedPosition = null;
    _stillSince = null;
  }

  void onResume() {
    isConfirmedStationary = false;
    pinnedPosition = null;
    _stillSince = null;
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

    if (activity.type == ActivityType.STILL) {
      _stillSince ??= ts;
      if (!isConfirmedStationary &&
          lastRecordedPoint != null &&
          lastSpeedMps < stationaryMaxSpeedMps &&
          ts.difference(_stillSince!) >= stillHoldDuration) {
        isConfirmedStationary = true;
        pinnedPosition = lastRecordedPoint;
        return const TelematicsTransition(enteredStationary: true);
      }
      return const TelematicsTransition();
    }

    if (_isMovingActivity(activity.type)) {
      _stillSince = null;
      if (isConfirmedStationary) {
        isConfirmedStationary = false;
        pinnedPosition = null;
        _nextEventType = 'IGN_ON';
        return const TelematicsTransition(exitedStationary: true);
      }
    }

    return const TelematicsTransition();
  }

  /// Checks whether a sustained `STILL` window has reached 15 seconds even if
  /// no new activity event was emitted since entering `STILL`.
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
    if (ts.difference(_stillSince!) >= stillHoldDuration) {
      isConfirmedStationary = true;
      pinnedPosition = lastRecordedPoint;
      return true;
    }
    return false;
  }

  /// Evaluates GPS wake-up condition (`OR` branch) while confirmed stationary:
  /// exits stationary mode when a valid fix moves > 12.0 m from [pinnedPosition]
  /// with horizontal accuracy <= 20.0 m.
  bool evaluateGpsWakeUp(
    Position position, {
    required bool isValidAndNotOutlier,
  }) {
    if (!isConfirmedStationary || pinnedPosition == null) {
      return false;
    }
    if (!isValidAndNotOutlier) {
      return false;
    }
    if (!position.accuracy.isFinite ||
        position.accuracy <= 0 ||
        position.accuracy > wakeMaxAccuracyMeters) {
      return false;
    }

    final distance = Geolocator.distanceBetween(
      pinnedPosition!.latitude,
      pinnedPosition!.longitude,
      position.latitude,
      position.longitude,
    );
    if (distance > wakeDistanceMeters) {
      isConfirmedStationary = false;
      _stillSince = null;
      pinnedPosition = null;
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
