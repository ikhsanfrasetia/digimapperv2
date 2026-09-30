import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../models/line_feature.dart';
import '../models/polygon_feature.dart';

/// Helper service for performing screen and spatial hit-testing on GIS lines and polygons.
class GeometryHitTester {
  /// Standard Ray-Casting algorithm to check if a geographic point lies inside a polygon ring.
  static bool isPointInPolygon(LatLng point, List<LatLng> polygon) {
    if (polygon.length < 3) return false;

    bool inside = false;
    final n = polygon.length;
    final lat = point.latitude;
    final lon = point.longitude;

    for (int i = 0, j = n - 1; i < n; j = i++) {
      final xi = polygon[i].longitude;
      final yi = polygon[i].latitude;
      final xj = polygon[j].longitude;
      final yj = polygon[j].latitude;

      final intersect = ((yi > lat) != (yj > lat)) &&
          (lon < (xj - xi) * (lat - yi) / (yj - yi) + xi);
      if (intersect) inside = !inside;
    }

    return inside;
  }

  /// Calculates perpendicular distance in screen pixels from tap coordinate to line segment AB.
  static double distanceToSegmentPixels(Offset p, Offset a, Offset b) {
    final l2 = (b.dx - a.dx) * (b.dx - a.dx) + (b.dy - a.dy) * (b.dy - a.dy);
    if (l2 == 0) {
      return (p - a).distance;
    }

    // Consider the line extending the segment, parameterized as a + t (b - a).
    // Find projection of point p onto the line.
    final t = max(0.0, min(1.0, ((p.dx - a.dx) * (b.dx - a.dx) + (p.dy - a.dy) * (b.dy - a.dy)) / l2));
    final projection = Offset(a.dx + t * (b.dx - a.dx), a.dy + t * (b.dy - a.dy));
    return (p - projection).distance;
  }

  /// Finds the closest LineFeature tapped within the given pixel tolerance.
  static LineFeature? findTappedLine(
    LatLng tapPoint,
    List<LineFeature> lines,
    MapCamera camera, {
    double tolerancePixels = 24.0,
  }) {
    final tapOffset = camera.latLngToScreenOffset(tapPoint);
    LineFeature? closestLine;
    double minDistance = tolerancePixels;

    for (final line in lines) {
      if (line.points.length < 2) continue;

      for (int i = 0; i < line.points.length - 1; i++) {
        final aOffset = camera.latLngToScreenOffset(line.points[i]);
        final bOffset = camera.latLngToScreenOffset(line.points[i + 1]);

        final dist = distanceToSegmentPixels(tapOffset, aOffset, bOffset);
        if (dist <= minDistance) {
          minDistance = dist;
          closestLine = line;
        }
      }
    }

    return closestLine;
  }

  /// Finds the first PolygonFeature containing the tapped coordinate.
  static PolygonFeature? findTappedPolygon(
    LatLng tapPoint,
    List<PolygonFeature> polygons,
  ) {
    for (final poly in polygons) {
      if (isPointInPolygon(tapPoint, poly.points)) {
        return poly;
      }
    }
    return null;
  }
}
