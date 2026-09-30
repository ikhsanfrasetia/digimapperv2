import 'dart:math';
import 'package:latlong2/latlong.dart';

class GisCalculator {
  static const double earthRadiusMeters = 6378137.0; // WGS84 Semi-major axis

  /// Calculates geodesic distance between two points in meters using Haversine
  static double distanceBetween(LatLng p1, LatLng p2) {
    const latLngDistance = Distance();
    return latLngDistance.as(LengthUnit.Meter, p1, p2);
  }

  /// Calculates total length and individual segment lengths for a list of points
  static ({double totalDistance, List<double> segmentDistances}) calculatePolylineDistance(List<LatLng> points) {
    if (points.length < 2) {
      return (totalDistance: 0.0, segmentDistances: <double>[]);
    }

    double total = 0.0;
    final segments = <double>[];

    for (int i = 0; i < points.length - 1; i++) {
      final segDist = distanceBetween(points[i], points[i + 1]);
      segments.add(segDist);
      total += segDist;
    }

    return (totalDistance: total, segmentDistances: segments);
  }

  /// Calculates geodesic area in square meters and perimeter in meters for a closed polygon.
  /// Uses the spherical excess / Karney spherical polygon area formula.
  static ({double areaSquareMeters, double perimeterMeters}) calculatePolygonAreaAndPerimeter(List<LatLng> points) {
    if (points.length < 3) {
      final polylineResult = calculatePolylineDistance(points);
      return (areaSquareMeters: 0.0, perimeterMeters: polylineResult.totalDistance);
    }

    // 1. Calculate Perimeter
    double perimeter = 0.0;
    for (int i = 0; i < points.length; i++) {
      final p1 = points[i];
      final p2 = points[(i + 1) % points.length];
      perimeter += distanceBetween(p1, p2);
    }

    // 2. Calculate Geodesic Area on WGS84 sphere
    // Area = R^2 * sum( (lon[i+1] - lon[i-1]) * sin(lat[i]) ) / 2
    double totalArea = 0.0;
    final int len = points.length;

    for (int i = 0; i < len; i++) {
      final pPrev = points[(i - 1 + len) % len];
      final pNext = points[(i + 1) % len];
      final pCurr = points[i];

      final double latRad = pCurr.latitude * (pi / 180.0);
      final double lonDiffRad = (pNext.longitude - pPrev.longitude) * (pi / 180.0);

      totalArea += lonDiffRad * sin(latRad);
    }

    totalArea = (totalArea * earthRadiusMeters * earthRadiusMeters / 2.0).abs();

    return (areaSquareMeters: totalArea, perimeterMeters: perimeter);
  }

  /// Format distance into readable string (e.g. "350 m" or "4.25 km")
  static String formatDistance(double meters) {
    if (meters < 1000.0) {
      return '${meters.toStringAsFixed(1)} m';
    }
    return '${(meters / 1000.0).toStringAsFixed(2)} km';
  }

  /// Format area into hectares, square meters, and square km
  static String formatArea(double squareMeters, {String unit = 'ha'}) {
    switch (unit) {
      case 'm²':
      case 'sqm':
        return '${squareMeters.toStringAsFixed(1)} m²';
      case 'km²':
      case 'sqkm':
        return '${(squareMeters / 1000000.0).toStringAsFixed(3)} km²';
      case 'ha':
      default:
        final ha = squareMeters / 10000.0;
        if (ha < 0.01) {
          return '${squareMeters.toStringAsFixed(1)} m²';
        }
        return '${ha.toStringAsFixed(2)} ha';
    }
  }
}
