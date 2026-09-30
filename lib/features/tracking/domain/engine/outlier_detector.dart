import 'package:geolocator/geolocator.dart';
import 'tracking_profile.dart';

class OutlierCheckResult {
  final bool isOutlier;
  final double distanceDelta;
  final double jumpSpeed;
  final String? reason;

  const OutlierCheckResult({
    required this.isOutlier,
    required this.distanceDelta,
    required this.jumpSpeed,
    this.reason,
  });
}

class GpsOutlierDetector {
  final TrackingProfile profile;
  
  double? _anchorLat;
  double? _anchorLng;
  DateTime? _anchorTime;
  int _consecutiveOutliersCount = 0;

  GpsOutlierDetector({required this.profile});

  void reset() {
    _anchorLat = null;
    _anchorLng = null;
    _anchorTime = null;
    _consecutiveOutliersCount = 0;
  }

  OutlierCheckResult checkOutlier(Position position) {
    if (_anchorLat == null || _anchorLng == null || _anchorTime == null) {
      _anchorLat = position.latitude;
      _anchorLng = position.longitude;
      _anchorTime = position.timestamp;
      _consecutiveOutliersCount = 0;
      return const OutlierCheckResult(
        isOutlier: false,
        distanceDelta: 0.0,
        jumpSpeed: 0.0,
      );
    }

    final distance = Geolocator.distanceBetween(
      _anchorLat!,
      _anchorLng!,
      position.latitude,
      position.longitude,
    );

    final timeDeltaSec = position.timestamp.difference(_anchorTime!).inMilliseconds / 1000.0;
    final effectiveTimeDelta = timeDeltaSec <= 0.1 ? 0.1 : timeDeltaSec;
    final jumpSpeed = distance / effectiveTimeDelta;

    // Check if jump is physically impossible given speed profile and threshold
    bool isOutlier = false;
    String? reason;

    if (distance > 200.0 && timeDeltaSec < 3.0) {
      isOutlier = true;
      reason = 'Massive position jump of ${distance.toStringAsFixed(1)}m in ${timeDeltaSec.toStringAsFixed(1)}s';
    } else if (distance > 50.0 && jumpSpeed > profile.maxJumpSpeedMps && position.speed < (profile.maxJumpSpeedMps * 0.4)) {
      isOutlier = true;
      reason = 'Suspicious jump speed of ${jumpSpeed.toStringAsFixed(1)} m/s exceeds max threshold';
    }

    if (isOutlier) {
      _consecutiveOutliersCount++;
      // If 3 consecutive points land in the new cluster, re-anchor (device genuinely relocated)
      if (_consecutiveOutliersCount >= 3) {
        _anchorLat = position.latitude;
        _anchorLng = position.longitude;
        _anchorTime = position.timestamp;
        _consecutiveOutliersCount = 0;
        return OutlierCheckResult(
          isOutlier: false,
          distanceDelta: distance,
          jumpSpeed: jumpSpeed,
          reason: 'Re-anchored after 3 consecutive cluster fixes',
        );
      }
      return OutlierCheckResult(
        isOutlier: true,
        distanceDelta: distance,
        jumpSpeed: jumpSpeed,
        reason: reason,
      );
    }

    // Valid point: update anchor
    _anchorLat = position.latitude;
    _anchorLng = position.longitude;
    _anchorTime = position.timestamp;
    _consecutiveOutliersCount = 0;

    return OutlierCheckResult(
      isOutlier: false,
      distanceDelta: distance,
      jumpSpeed: jumpSpeed,
    );
  }
}
