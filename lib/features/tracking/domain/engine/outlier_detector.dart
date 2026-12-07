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
  /// Maximum allowed accuracy (meters) for each of the 3 consecutive fixes
  /// before an automatic re-anchor is permitted.
  static const double maxReanchorAccuracy = 15.0;

  /// Minimum step distance (meters) between consecutive re-anchor candidates
  /// to confirm genuine movement rather than static signal bounce.
  static const double minReanchorStepMeters = 0.5;

  /// Maximum step distance (meters) between consecutive re-anchor candidates
  /// to ensure the 3 fixes form a coherent trajectory.
  static const double maxReanchorStepMeters = 50.0;

  final TrackingProfile profile;

  double? _anchorLat;
  double? _anchorLng;
  DateTime? _anchorTime;
  final List<Position> _outlierCandidates = [];

  GpsOutlierDetector({required this.profile});

  void reset() {
    _anchorLat = null;
    _anchorLng = null;
    _anchorTime = null;
    _outlierCandidates.clear();
  }

  bool _canReanchor(Position p1, Position p2, Position p3) {
    // 1. All 3 consecutive fixes must have high accuracy (<= 15.0 m).
    if (!_hasGoodReanchorAccuracy(p1) ||
        !_hasGoodReanchorAccuracy(p2) ||
        !_hasGoodReanchorAccuracy(p3)) {
      return false;
    }

    // 2. Distances between 1->2 and 2->3 must show reasonable movement,
    // not static jitter or back-and-forth signal bounce.
    final d12 = Geolocator.distanceBetween(
      p1.latitude,
      p1.longitude,
      p2.latitude,
      p2.longitude,
    );
    final d23 = Geolocator.distanceBetween(
      p2.latitude,
      p2.longitude,
      p3.latitude,
      p3.longitude,
    );
    final d13 = Geolocator.distanceBetween(
      p1.latitude,
      p1.longitude,
      p3.latitude,
      p3.longitude,
    );

    if (d12 < minReanchorStepMeters ||
        d12 > maxReanchorStepMeters ||
        d23 < minReanchorStepMeters ||
        d23 > maxReanchorStepMeters) {
      return false;
    }

    // Reject back-and-forth rebound spike inside the candidate window.
    if (d12 > 15.0 && d23 > 15.0 && d13 < (d12 + d23) * 0.5) {
      return false;
    }

    // 3. Inter-candidate speeds must be physically plausible.
    final dt12 = p2.timestamp.difference(p1.timestamp).inMilliseconds / 1000.0;
    final dt23 = p3.timestamp.difference(p2.timestamp).inMilliseconds / 1000.0;
    final speed12 = d12 / (dt12 <= 0.1 ? 0.1 : dt12);
    final speed23 = d23 / (dt23 <= 0.1 ? 0.1 : dt23);

    if (speed12 > profile.maxJumpSpeedMps || speed23 > profile.maxJumpSpeedMps) {
      return false;
    }

    return true;
  }

  bool _hasGoodReanchorAccuracy(Position p) {
    return p.accuracy.isFinite &&
        p.accuracy > 0 &&
        p.accuracy <= maxReanchorAccuracy;
  }

  OutlierCheckResult checkOutlier(Position position) {
    if (_anchorLat == null || _anchorLng == null || _anchorTime == null) {
      _anchorLat = position.latitude;
      _anchorLng = position.longitude;
      _anchorTime = position.timestamp;
      _outlierCandidates.clear();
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
      _outlierCandidates.add(position);
      if (_outlierCandidates.length > 3) {
        _outlierCandidates.removeAt(0);
      }

      // Re-anchor only if 3 consecutive high-accuracy fixes form a coherent movement cluster.
      if (_outlierCandidates.length == 3 &&
          _canReanchor(
            _outlierCandidates[0],
            _outlierCandidates[1],
            _outlierCandidates[2],
          )) {
        _anchorLat = position.latitude;
        _anchorLng = position.longitude;
        _anchorTime = position.timestamp;
        _outlierCandidates.clear();
        return OutlierCheckResult(
          isOutlier: false,
          distanceDelta: distance,
          jumpSpeed: jumpSpeed,
          reason: 'Re-anchored after 3 consecutive verified cluster fixes',
        );
      }
      return OutlierCheckResult(
        isOutlier: true,
        distanceDelta: distance,
        jumpSpeed: jumpSpeed,
        reason: reason,
      );
    }

    // Valid point: update anchor and clear outlier candidates
    _anchorLat = position.latitude;
    _anchorLng = position.longitude;
    _anchorTime = position.timestamp;
    _outlierCandidates.clear();

    return OutlierCheckResult(
      isOutlier: false,
      distanceDelta: distance,
      jumpSpeed: jumpSpeed,
    );
  }
}
