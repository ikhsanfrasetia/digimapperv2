import 'package:latlong2/latlong.dart';

/// Validates polygon geometry constraints including vertex count and self-intersection.
class PolygonValidator {
  /// Minimum vertices required for a valid closed polygon (excluding duplicate closing point).
  static const int minRequiredPoints = 3;

  /// Validates whether the given list of points can form a valid non-self-intersecting polygon.
  ///
  /// Returns a result containing `isValid` and a user-friendly `errorMessage` if invalid.
  static ({bool isValid, String? errorMessage}) validatePolygon(List<LatLng> points) {
    if (points.length < minRequiredPoints) {
      return (
        isValid: false,
        errorMessage: 'Polygon membutuhkan minimal $minRequiredPoints titik.',
      );
    }

    // Check for distinct points
    final distinctCount = points.toSet().length;
    if (distinctCount < minRequiredPoints) {
      return (
        isValid: false,
        errorMessage: 'Polygon membutuhkan minimal $minRequiredPoints titik unik.',
      );
    }

    // Check for self-intersection on closed polygon edges
    if (hasSelfIntersection(points)) {
      return (
        isValid: false,
        errorMessage: 'Polygon tidak valid karena garis saling berpotongan.',
      );
    }

    return (isValid: true, errorMessage: null);
  }

  /// Checks if any non-adjacent boundary segments of the polygon intersect each other.
  static bool hasSelfIntersection(List<LatLng> points) {
    final n = points.length;
    if (n < 4) return false; // Triangles cannot self-intersect unless degenerate (handled by distinct check)

    // Construct edge list
    for (int i = 0; i < n; i++) {
      final a1 = points[i];
      final a2 = points[(i + 1) % n];

      for (int j = i + 1; j < n; j++) {
        // Skip adjacent edges and the closing edge pair (first and last edge sharing point 0)
        if ((j - i).abs() <= 1) continue;
        if (i == 0 && j == n - 1) continue;

        final b1 = points[j];
        final b2 = points[(j + 1) % n];

        if (_doSegmentsIntersect(a1, a2, b1, b2)) {
          return true;
        }
      }
    }

    return false;
  }

  /// Checks if line segment AB intersects line segment CD.
  static bool _doSegmentsIntersect(LatLng a, LatLng b, LatLng c, LatLng d) {
    final ccw1 = _crossProduct(a, b, c);
    final ccw2 = _crossProduct(a, b, d);
    final ccw3 = _crossProduct(c, d, a);
    final ccw4 = _crossProduct(c, d, b);

    // General case: segments properly straddle each other
    if (((ccw1 > 0 && ccw2 < 0) || (ccw1 < 0 && ccw2 > 0)) &&
        ((ccw3 > 0 && ccw4 < 0) || (ccw3 < 0 && ccw4 > 0))) {
      return true;
    }

    // Special cases: collinear points lying on segments
    if (ccw1 == 0 && _onSegment(a, c, b)) return true;
    if (ccw2 == 0 && _onSegment(a, d, b)) return true;
    if (ccw3 == 0 && _onSegment(c, a, d)) return true;
    if (ccw4 == 0 && _onSegment(c, b, d)) return true;

    return false;
  }

  /// 2D cross product of vector AB and AC
  static double _crossProduct(LatLng a, LatLng b, LatLng c) {
    return (b.longitude - a.longitude) * (c.latitude - a.latitude) -
        (b.latitude - a.latitude) * (c.longitude - a.longitude);
  }

  /// Checks if point q lies on line segment pr (assuming p, q, r are collinear)
  static bool _onSegment(LatLng p, LatLng q, LatLng r) {
    return q.longitude <= (p.longitude > r.longitude ? p.longitude : r.longitude) &&
        q.longitude >= (p.longitude < r.longitude ? p.longitude : r.longitude) &&
        q.latitude <= (p.latitude > r.latitude ? p.latitude : r.latitude) &&
        q.latitude >= (p.latitude < r.latitude ? p.latitude : r.latitude);
  }

  /// Phase 27: Checks whether two polygons share at least one boundary segment or 2 coincident vertices.
  static bool checkSharedBoundary(List<LatLng> polygonA, List<LatLng> polygonB, {double toleranceMeters = 0.5}) {
    if (polygonA.length < 3 || polygonB.length < 3) return false;

    int sharedVertexCount = 0;
    for (final pA in polygonA) {
      for (final pB in polygonB) {
        if ((pA.latitude - pB.latitude).abs() < 0.00001 &&
            (pA.longitude - pB.longitude).abs() < 0.00001) {
          sharedVertexCount++;
          break;
        }
      }
    }

    return sharedVertexCount >= 2;
  }

  /// Phase 27: Checks if two separate polygons intersect/overlap non-destructively.
  /// Shared boundary edges (collinear and coincident) are allowed and not flagged as overlaps.
  static bool checkOverlapBetweenPolygons(List<LatLng> polygonA, List<LatLng> polygonB) {
    if (polygonA.length < 3 || polygonB.length < 3) return false;

    final nA = polygonA.length;
    final nB = polygonB.length;

    for (int i = 0; i < nA; i++) {
      final a1 = polygonA[i];
      final a2 = polygonA[(i + 1) % nA];

      for (int j = 0; j < nB; j++) {
        final b1 = polygonB[j];
        final b2 = polygonB[(j + 1) % nB];

        // If segments are identical or reversed (shared boundary edge), not an overlap
        final isExactSame = (a1 == b1 && a2 == b2) || (a1 == b2 && a2 == b1);
        if (isExactSame) continue;

        // If endpoints touch at a single vertex, not an edge-crossing overlap
        final isVertexTouch = a1 == b1 || a1 == b2 || a2 == b1 || a2 == b2;
        if (isVertexTouch) continue;

        if (_doSegmentsIntersect(a1, a2, b1, b2)) {
          return true;
        }
      }
    }

    return false;
  }
}
