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
  /// Fixes worse than this are unusable and dropped. Fixes between the
  /// profile's maxAcceptedAccuracy and this are kept but marked as low
  /// quality (typical under palm/rubber canopy), so the trail is not lost.
  static const double hardRejectAccuracy = 100.0;

  final TrackingProfile profile;

  GpsQualityFilter({required this.profile});

  QualityFilterResult validate(Position position, {DateTime? lastTimestamp}) {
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

    // 2. Accuracy check
    if (position.accuracy.isNaN || position.accuracy.isInfinite || position.accuracy <= 0) {
      return QualityFilterResult.invalid('Invalid accuracy value: ${position.accuracy}');
    }

    if (position.accuracy > hardRejectAccuracy) {
      return QualityFilterResult.invalid('Accuracy ${position.accuracy}m exceeds hard limit ${hardRejectAccuracy}m');
    }

    // 3. Timestamp check
    final now = DateTime.now();
    if (position.timestamp.isAfter(now.add(const Duration(minutes: 5)))) {
      return const QualityFilterResult.invalid('Timestamp is from the future');
    }

    if (lastTimestamp != null) {
      final delta = position.timestamp.difference(lastTimestamp);
      if (delta.isNegative) {
        return const QualityFilterResult.invalid('Timestamp is older than previous point (out of order)');
      }
    }

    // 4. Speed sanity check
    if (position.speed.isNaN || position.speed < 0) {
      return QualityFilterResult.invalid('Speed is negative or NaN: ${position.speed}');
    }

    if (position.speed > profile.maxSpeedMps) {
      return QualityFilterResult.invalid('Speed ${position.speed} m/s exceeds max sanity limit ${profile.maxSpeedMps} m/s');
    }

    return const QualityFilterResult.valid();
  }
}
