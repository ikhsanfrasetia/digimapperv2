import 'dart:math';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../models/track.dart';

/// Configuration profile for TrackQualityEngine
class TrackQualityProfile {
  final double maxAcceptedAccuracy; // meters (default: 35.0)
  final double maxSpeedMps; // max reasonable speed in m/s (default: 40.0 = 144 km/h)
  final double spikeDistanceThreshold; // minimum spike jump distance in meters (default: 20.0)
  final double spikeAcuteAngleThreshold; // max angle in degrees for acute spike rebound (default: 30.0)

  const TrackQualityProfile({
    // Low-accuracy fixes (35–100 m, e.g. under canopy) are recorded and kept
    // as "low quality" instead of disappearing from the line.
    this.maxAcceptedAccuracy = 100.0,
    this.maxSpeedMps = 40.0,
    this.spikeDistanceThreshold = 20.0,
    this.spikeAcuteAngleThreshold = 30.0,
  });

  static const TrackQualityProfile standard = TrackQualityProfile();
}

/// Dedicated Track Quality Processing Layer.
/// Evaluates raw track points, identifies GPS spikes, abnormal jumps,
/// and low-quality points, and produces a clean polyline for map visualization.
///
/// HARD REQUIREMENT:
/// Raw track points stored in SQLite are NEVER mutated or overwritten.
class TrackQualityEngine {
  final TrackQualityProfile profile;

  const TrackQualityEngine({this.profile = TrackQualityProfile.standard});

  static const TrackQualityEngine instance = TrackQualityEngine();

  /// Processes raw track points and returns a filtered list of high-quality TrackPoints.
  /// Heartbeat points (`event_type == 'HBD'`) are excluded from the route line
  /// so they do not add phantom distance or distort spike geometry.
  List<TrackPoint> cleanPoints(List<TrackPoint> rawPoints) {
    if (rawPoints.isEmpty) return const [];

    // Step 1: Filter heartbeat markers, invalid coordinates & severe accuracy degradation
    final validBasics = <TrackPoint>[];
    for (final p in rawPoints) {
      if (p.isHeartbeat) continue;
      if (_isValidSinglePoint(p)) {
        validBasics.add(p);
      }
    }

    if (validBasics.length <= 1) {
      return validBasics;
    }

    // Step 2: Detect isolated GPS spikes (3-point sliding window) & speed jumps
    final List<bool> isOutlier = List.filled(validBasics.length, false);

    if (validBasics.length >= 3) {
      for (int i = 1; i < validBasics.length - 1; i++) {
        final prev = validBasics[i - 1];
        final curr = validBasics[i];
        final next = validBasics[i + 1];

        // Check if curr is an isolated spike bouncing away and returning
        if (_isIsolatedSpike(prev, curr, next)) {
          isOutlier[i] = true;
        }
      }
    }

    // Step 3: Speed / distance jump anomaly check relative to previous confirmed point
    final cleanList = <TrackPoint>[];
    TrackPoint? lastConfirmed;

    for (int i = 0; i < validBasics.length; i++) {
      if (isOutlier[i]) continue;

      final curr = validBasics[i];
      if (lastConfirmed == null) {
        cleanList.add(curr);
        lastConfirmed = curr;
        continue;
      }

      if (_isReasonableTransition(lastConfirmed, curr)) {
        cleanList.add(curr);
        lastConfirmed = curr;
      } else {
        // Lookahead: if subsequent points also cluster near curr, re-anchor (real high-speed movement)
        if (i + 1 < validBasics.length &&
            _isReasonableTransition(curr, validBasics[i + 1])) {
          cleanList.add(curr);
          lastConfirmed = curr;
        }
      }
    }

    return cleanList;
  }

  /// Extracts valid heartbeat (`HBD`) points for stop/parking markers on the map.
  List<TrackPoint> heartbeatPoints(List<TrackPoint> rawPoints) {
    return rawPoints
        .where((p) => p.isHeartbeat && _isValidSinglePoint(p))
        .toList();
  }

  /// Converts raw track points into a clean, continuous `List<LatLng>` for PolylineLayer rendering.
  List<LatLng> cleanPolyline(List<TrackPoint> rawPoints) {
    final cleaned = cleanPoints(rawPoints);
    return cleaned.map((p) => LatLng(p.latitude, p.longitude)).toList();
  }

  /// Checks basic validity of coordinate values and accuracy limits
  bool _isValidSinglePoint(TrackPoint p) {
    if (p.latitude.isNaN || p.longitude.isNaN || p.latitude.isInfinite || p.longitude.isInfinite) {
      return false;
    }
    if (p.latitude < -90.0 || p.latitude > 90.0 || p.longitude < -180.0 || p.longitude > 180.0) {
      return false;
    }
    if (p.accuracy != null && (p.accuracy! <= 0 || p.accuracy! > profile.maxAcceptedAccuracy)) {
      return false;
    }
    return true;
  }

  /// Checks if movement between two consecutive points is physically plausible
  bool _isReasonableTransition(TrackPoint p1, TrackPoint p2) {
    final distance = Geolocator.distanceBetween(
      p1.latitude,
      p1.longitude,
      p2.latitude,
      p2.longitude,
    );

    final timeDeltaSec = p2.timestamp.difference(p1.timestamp).inMilliseconds.abs() / 1000.0;
    final effectiveDt = timeDeltaSec <= 0.1 ? 0.1 : timeDeltaSec;
    final speed = distance / effectiveDt;

    // Reject massive jump (e.g. > 150m in < 2 seconds) or speed exceeding profile limit
    if (distance > 150.0 && timeDeltaSec < 2.5) {
      return false;
    }

    if (speed > profile.maxSpeedMps && distance > 25.0) {
      return false;
    }

    return true;
  }

  /// Detects isolated GPS triangle spikes where point B bounces far away from A and returns to C
  bool _isIsolatedSpike(TrackPoint a, TrackPoint b, TrackPoint c) {
    final dAB = Geolocator.distanceBetween(a.latitude, a.longitude, b.latitude, b.longitude);
    final dBC = Geolocator.distanceBetween(b.latitude, b.longitude, c.latitude, c.longitude);
    final dAC = Geolocator.distanceBetween(a.latitude, a.longitude, c.latitude, c.longitude);

    // If jump to B and return from B are significant
    if (dAB >= profile.spikeDistanceThreshold && dBC >= profile.spikeDistanceThreshold) {
      // If direct route AC is much shorter than going through B
      if (dAC <= (dAB + dBC) * 0.4) {
        // Calculate angle at B using law of cosines
        final angleB = _calculateTriangleAngle(dAB, dBC, dAC);
        if (angleB <= profile.spikeAcuteAngleThreshold) {
          return true;
        }
      }
    }

    return false;
  }

  /// Calculates interior angle at point B in degrees using law of cosines
  double _calculateTriangleAngle(double a, double b, double c) {
    if (a <= 0 || b <= 0) return 180.0;
    final cosB = ((a * a) + (b * b) - (c * c)) / (2.0 * a * b);
    final clampedCos = cosB.clamp(-1.0, 1.0);
    return acos(clampedCos) * (180.0 / pi);
  }
}
