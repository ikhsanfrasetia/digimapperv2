import 'dart:math';
import 'package:geolocator/geolocator.dart';
import 'tracking_profile.dart';

class TurnDetector {
  final TrackingProfile profile;

  double? _lastLat;
  double? _lastLng;
  double? _lastBearing;
  int _turnHoldCounter = 0;

  TurnDetector({required this.profile});

  void reset() {
    _lastLat = null;
    _lastLng = null;
    _lastBearing = null;
    _turnHoldCounter = 0;
  }

  /// Calculates bearing in degrees [0, 360) from point 1 to point 2
  static double calculateBearing(double lat1, double lon1, double lat2, double lon2) {
    final phi1 = lat1 * (pi / 180.0);
    final phi2 = lat2 * (pi / 180.0);
    final deltaLambda = (lon2 - lon1) * (pi / 180.0);

    final y = sin(deltaLambda) * cos(phi2);
    final x = cos(phi1) * sin(phi2) - sin(phi1) * cos(phi2) * cos(deltaLambda);
    final theta = atan2(y, x);
    final bearing = (theta * (180.0 / pi) + 360.0) % 360.0;
    return bearing;
  }

  /// Calculates minimal difference between two angles in degrees [-180, 180]
  static double angularDifference(double angle1, double angle2) {
    final diff = ((angle2 - angle1 + 540.0) % 360.0) - 180.0;
    return diff.abs();
  }

  /// Evaluates if current point constitutes a turn
  bool processPoint({
    required double lat,
    required double lng,
    required double speed,
    double? heading,
  }) {
    if (_lastLat == null || _lastLng == null) {
      _lastLat = lat;
      _lastLng = lng;
      _lastBearing = heading;
      return false;
    }

    final distance = Geolocator.distanceBetween(_lastLat!, _lastLng!, lat, lng);

    // If movement is very small, maintain existing turn hold counter if active
    if (distance < 1.0) {
      if (_turnHoldCounter > 0) {
        _turnHoldCounter--;
        return true;
      }
      return false;
    }

    // Determine current bearing
    final currentBearing = heading != null && heading >= 0 && heading <= 360
        ? heading
        : calculateBearing(_lastLat!, _lastLng!, lat, lng);

    bool turnDetected = false;

    if (_lastBearing != null) {
      final angleDelta = angularDifference(_lastBearing!, currentBearing);
      if (angleDelta >= profile.turnAngleThreshold && speed >= 0.5) {
        turnDetected = true;
        _turnHoldCounter = 2; // Hold turn mode for next 2 fixes
      }
    }

    _lastLat = lat;
    _lastLng = lng;
    _lastBearing = currentBearing;

    if (!turnDetected && _turnHoldCounter > 0) {
      _turnHoldCounter--;
      return true;
    }

    return turnDetected;
  }
}
