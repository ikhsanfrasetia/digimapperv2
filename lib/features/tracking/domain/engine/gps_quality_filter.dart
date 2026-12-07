import 'package:geolocator/geolocator.dart';
import 'tracking_profile.dart';

class QualityFilterResult {
  final bool isValid;
  final String? rejectionReason;

  const QualityFilterResult.valid()
      : isValid = true,
        rejectionReason = null;

  const QualityFilterResult.invalid(this.rejectionReason) : isValid = false;
}

class GpsQualityFilter {
  /// Default maximum horizontal accuracy (meters) for accepting a fix.
  static const double hardRejectAccuracy = 30.0;

  /// Relaxed accuracy limit (meters) used temporarily under dense canopy
  /// when the user is moving and no valid fix has passed for >= 15 seconds.
  static const double canopyGraceAccuracy = 45.0;

  /// Duration without a valid fix before canopy grace period activates.
  static const Duration canopyGraceDuration = Duration(seconds: 15);

  /// Maximum allowed age of a GPS fix compared to current wall-clock time.
  static const int maxFixAgeSeconds = 10;

  final TrackingProfile profile;
  DateTime? _lastValidFixTime;

  GpsQualityFilter({required this.profile});

  /// Resets internal state (e.g. when starting a new track or pausing).
  void reset() {
    _lastValidFixTime = null;
  }

  /// Current effective accuracy limit based on dynamic canopy grace state.
  double effectiveHardRejectAccuracy(
    DateTime timestamp, {
    bool isConfirmedStationary = false,
  }) {
    if (!isConfirmedStationary &&
        _lastValidFixTime != null &&
        timestamp.difference(_lastValidFixTime!) >= canopyGraceDuration) {
      return canopyGraceAccuracy;
    }
    return hardRejectAccuracy;
  }

  QualityFilterResult validate(
    Position position, {
    DateTime? lastTimestamp,
    DateTime? now,
    bool isConfirmedStationary = false,
  }) {
    // 1. Latitude & Longitude validity check
    if (position.latitude.isNaN ||
        position.longitude.isNaN ||
        position.latitude.isInfinite ||
        position.longitude.isInfinite) {
      return const QualityFilterResult.invalid('Coordinate is NaN or Infinite');
    }

    if (position.latitude < -90.0 || position.latitude > 90.0) {
      return QualityFilterResult.invalid('Latitude ${position.latitude} out of range [-90, 90]');
    }

    if (position.longitude < -180.0 || position.longitude > 180.0) {
      return QualityFilterResult.invalid('Longitude ${position.longitude} out of range [-180, 180]');
    }

    // 2. Timestamp & stale fix check
    final currentNow = now ?? DateTime.now();
    if (position.timestamp.isAfter(currentNow.add(const Duration(minutes: 5)))) {
      return const QualityFilterResult.invalid('Timestamp is from the future');
    }

    if (currentNow.difference(position.timestamp).inSeconds > maxFixAgeSeconds) {
      return QualityFilterResult.invalid(
        'Stale GPS fix: age ${currentNow.difference(position.timestamp).inSeconds}s exceeds ${maxFixAgeSeconds}s',
      );
    }

    if (lastTimestamp != null) {
      final delta = position.timestamp.difference(lastTimestamp);
      if (delta.isNegative) {
        return const QualityFilterResult.invalid('Timestamp is older than previous point (out of order)');
      }
    }

    // 3. Speed sanity check
    if (position.speed.isNaN || position.speed < 0) {
      return QualityFilterResult.invalid('Speed is negative or NaN: ${position.speed}');
    }

    if (position.speed > profile.maxSpeedMps) {
      return QualityFilterResult.invalid('Speed ${position.speed} m/s exceeds max sanity limit ${profile.maxSpeedMps} m/s');
    }

    // 4. Accuracy check with dynamic canopy grace period
    if (position.accuracy.isNaN || position.accuracy.isInfinite || position.accuracy <= 0) {
      return QualityFilterResult.invalid('Invalid accuracy value: ${position.accuracy}');
    }

    final accuracyLimit = effectiveHardRejectAccuracy(
      position.timestamp,
      isConfirmedStationary: isConfirmedStationary,
    );

    if (position.accuracy > accuracyLimit) {
      return QualityFilterResult.invalid(
        'Accuracy ${position.accuracy}m exceeds hard limit ${accuracyLimit}m',
      );
    }

    // Fix accepted: record timestamp so accuracy limit immediately returns to 30.0m.
    _lastValidFixTime = position.timestamp;

    return const QualityFilterResult.valid();
  }
}
