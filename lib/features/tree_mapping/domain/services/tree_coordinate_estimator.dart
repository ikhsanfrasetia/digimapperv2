import 'dart:math';
import '../models/position_fix.dart';
import '../models/detected_tree_box.dart';
import '../models/relative_tree_geometry.dart';

/// Estimated tree coordinate from camera ray projection.
class TreeCoordinateEstimate {
  final double latitude;
  final double longitude;
  final double estimatedDistance; // meters
  final double estimatedBearing; // degrees
  final double accuracyEstimate; // meters (always >= GPS accuracy)
  final String coordinateMethod;
  final RelativeTreeGeometry? relativeGeometry;

  const TreeCoordinateEstimate({
    required this.latitude,
    required this.longitude,
    required this.estimatedDistance,
    required this.estimatedBearing,
    required this.accuracyEstimate,
    this.coordinateMethod = 'CAMERA_RAY_ESTIMATE',
    this.relativeGeometry,
  });
}

/// Configuration for tree coordinate estimation.
class CoordinateEstimatorConfig {
  /// Camera horizontal field of view in degrees.
  final double cameraHFov;

  /// Default estimated distance to tree in meters when no depth info available.
  final double defaultDistanceMeters;

  /// Minimum distance estimate in meters.
  final double minDistanceMeters;

  /// Maximum distance estimate in meters.
  final double maxDistanceMeters;

  const CoordinateEstimatorConfig({
    this.cameraHFov = 65.0,
    this.defaultDistanceMeters = 2.2,
    this.minDistanceMeters = 1.0,
    this.maxDistanceMeters = 15.0,
  });
}

/// Estimates tree geographic coordinates and relative geometry using camera ray projection.
class TreeCoordinateEstimator {
  final CoordinateEstimatorConfig config;

  const TreeCoordinateEstimator({
    this.config = const CoordinateEstimatorConfig(),
  });

  /// Estimates the geographic position of a detected tree.
  TreeCoordinateEstimate? estimate({
    required PositionFix devicePosition,
    required NormalizedBoundingBox bbox,
  }) {
    if (!devicePosition.isValid) return null;
    final double heading = devicePosition.heading ?? 0.0;

    // 1. Calculate bearing offset from camera center
    final double centerX = bbox.centroid.dx; // 0.0 = left, 1.0 = right
    final double offsetFromCenter = centerX - 0.5; // -0.5 to +0.5
    final double bearingOffset = offsetFromCenter * config.cameraHFov;

    // 2. Calculate absolute bearing to tree
    final double bearing = (heading + bearingOffset) % 360.0;

    // 3. Estimate distance using bounding box apparent size
    final double bboxHeight = bbox.height;
    double estimatedDistance;
    if (bboxHeight > 0.05) {
      estimatedDistance = config.defaultDistanceMeters / bboxHeight;
      estimatedDistance = estimatedDistance.clamp(
        config.minDistanceMeters,
        config.maxDistanceMeters,
      );
    } else {
      estimatedDistance = 5.0;
    }

    // 4. Project point from device position along bearing at estimated distance
    final destination = _projectPoint(
      devicePosition.latitude,
      devicePosition.longitude,
      bearing,
      estimatedDistance,
    );

    // 5. Accuracy estimate: GPS accuracy + distance uncertainty
    final accuracyEstimate = devicePosition.accuracy + estimatedDistance * 0.3;

    // 6. Compute local relative ENU geometry (forward & lateral displacement)
    final relGeometry = RelativeTreeGeometry.fromDistanceAndBearing(
      distance: estimatedDistance,
      treeBearing: bearing,
      deviceHeading: heading,
    );

    return TreeCoordinateEstimate(
      latitude: destination.latitude,
      longitude: destination.longitude,
      estimatedDistance: estimatedDistance,
      estimatedBearing: bearing,
      accuracyEstimate: accuracyEstimate,
      relativeGeometry: relGeometry,
    );
  }

  /// Projects a geographic point from [lat, lon] along [bearing] degrees at [distance] meters.
  _LatLon _projectPoint(double lat, double lon, double bearing, double distance) {
    const double earthRadius = 6378137.0; // WGS84 equatorial radius
    final double latRad = lat * pi / 180.0;
    final double lonRad = lon * pi / 180.0;
    final double bearingRad = bearing * pi / 180.0;
    final double angularDist = distance / earthRadius;

    final double newLat = asin(
      sin(latRad) * cos(angularDist) +
          cos(latRad) * sin(angularDist) * cos(bearingRad),
    );
    final double newLon = lonRad +
        atan2(
          sin(bearingRad) * sin(angularDist) * cos(latRad),
          cos(angularDist) - sin(latRad) * sin(newLat),
        );

    return _LatLon(newLat * 180.0 / pi, newLon * 180.0 / pi);
  }
}

class _LatLon {
  final double latitude;
  final double longitude;
  const _LatLon(this.latitude, this.longitude);
}
