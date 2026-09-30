import 'dart:math';
import 'package:latlong2/latlong.dart';
import '../../../gis/domain/services/gis_calculator.dart';

class NavigationCalculator {
  /// Calculates initial geodesic bearing in degrees (0° - 359.9°) from origin to destination
  static double calculateBearing(LatLng from, LatLng to) {
    if (from.latitude == to.latitude && from.longitude == to.longitude) {
      return 0.0;
    }

    final lat1 = from.latitude * (pi / 180.0);
    final lat2 = to.latitude * (pi / 180.0);
    final dLon = (to.longitude - from.longitude) * (pi / 180.0);

    final y = sin(dLon) * cos(lat2);
    final x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon);

    final rad = atan2(y, x);
    final deg = (rad * (180.0 / pi) + 360.0) % 360.0;
    return deg;
  }

  /// Calculates geodesic distance between two points in meters
  static double calculateDistance(LatLng from, LatLng to) {
    return GisCalculator.distanceBetween(from, to);
  }

  /// Converts bearing angle (0° - 359°) to 8-point cardinal direction string
  static String bearingToCardinal8(double bearing) {
    const cardinals = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    final normalized = (bearing % 360.0 + 360.0) % 360.0;
    final index = ((normalized + 22.5) / 45.0).floor() % 8;
    return cardinals[index];
  }

  /// Converts bearing angle (0° - 359°) to 16-point cardinal direction string
  static String bearingToCardinal16(double bearing) {
    const cardinals = [
      'N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE',
      'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'
    ];
    final normalized = (bearing % 360.0 + 360.0) % 360.0;
    final index = ((normalized + 11.25) / 22.5).floor() % 16;
    return cardinals[index];
  }

  /// Calculates relative target direction relative to device heading or movement course (0° - 359.9°)
  static double calculateRelativeAngle(double targetBearing, double deviceHeadingOrCourse) {
    return (targetBearing - deviceHeadingOrCourse + 360.0) % 360.0;
  }

  /// Normalizes angle into signed relative degrees (-180.0° .. +180.0°)
  /// 0° = straight ahead, positive (>0) = right, negative (<0) = left, ±180° = behind
  static double normalizeSignedAngle(double relativeAngleDeg) {
    var norm = relativeAngleDeg % 360.0;
    if (norm > 180.0) norm -= 360.0;
    if (norm < -180.0) norm += 360.0;
    return norm;
  }

  /// Calculates simple estimated time of arrival (ETA) based on distance and moving speed.
  /// Returns null if speed is too low (< 0.5 m/s or ~1.8 km/h).
  static Duration? calculateEta(double distanceMeters, double speedMps) {
    if (speedMps < 0.5 || distanceMeters <= 0) {
      return null;
    }
    final seconds = (distanceMeters / speedMps).round();
    return Duration(seconds: seconds);
  }

  /// Formats Duration into human-readable ETA (e.g. "2 min", "1 hr 15 min", "45 sec")
  static String formatEta(Duration? duration) {
    if (duration == null) return '--';

    final totalSeconds = duration.inSeconds;
    if (totalSeconds < 60) {
      return '$totalSeconds sec';
    }

    final minutes = duration.inMinutes;
    if (minutes < 60) {
      return '$minutes min';
    }

    final hours = duration.inHours;
    final remMinutes = minutes % 60;
    if (remMinutes == 0) {
      return '$hours hr';
    }
    return '$hours hr $remMinutes min';
  }

  /// Formats bearing into 3-digit padded degree string (e.g. "034°")
  static String formatBearing(double bearing) {
    final deg = (bearing.round() % 360 + 360) % 360;
    return '${deg.toString().padLeft(3, '0')}°';
  }
}
