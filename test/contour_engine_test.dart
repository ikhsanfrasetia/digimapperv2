import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/map/domain/services/contour_engine.dart';

void main() {
  group('ContourArea', () {
    test('snaps the view outward to a lattice', () {
      final area = ContourArea.snapped(
        south: 3.5012,
        north: 3.5188,
        west: 98.6011,
        east: 98.6142,
      );

      expect(area.minLat, closeTo(3.500, 1e-9));
      expect(area.maxLat, closeTo(3.520, 1e-9));
      expect(area.minLng, closeTo(98.600, 1e-9));
      expect(area.maxLng, closeTo(98.616, 1e-9));
    });

    test('a small pan resolves to the same area, so the cache is reused', () {
      final first = ContourArea.snapped(
        south: 3.5012,
        north: 3.5188,
        west: 98.6011,
        east: 98.6142,
      );
      final panned = ContourArea.snapped(
        south: 3.5014,
        north: 3.5186,
        west: 98.6013,
        east: 98.6145,
      );

      expect(panned.cacheKey, first.cacheKey);
    });

    test('grid is capped so one build needs at most 36 requests', () {
      const tenKilometres = ContourArea(
        minLat: 3.50,
        maxLat: 3.59,
        minLng: 98.60,
        maxLng: 98.69,
      );

      expect(tenKilometres.isTooLarge, isFalse);
      expect(tenKilometres.gridRows, ContourArea.maxGridSize);
      expect(tenKilometres.gridCols, ContourArea.maxGridSize);
      expect(tenKilometres.requestCount, 36);
    });

    test('grid never drops below the minimum on a tiny view', () {
      const tiny = ContourArea(
        minLat: 3.5000,
        maxLat: 3.5005,
        minLng: 98.6000,
        maxLng: 98.6005,
      );

      expect(tiny.gridRows, ContourArea.minGridSize);
      expect(tiny.gridCols, ContourArea.minGridSize);
      expect(tiny.requestCount, 4);
    });

    test('a view wider than the limit is refused', () {
      const wide = ContourArea(
        minLat: 3.5,
        maxLat: 3.7,
        minLng: 98.6,
        maxLng: 98.8,
      );

      expect(wide.isTooLarge, isTrue);
    });
  });

  group('ContourBuilder.intervalForRange', () {
    test('uses wider intervals on steeper terrain', () {
      expect(ContourBuilder.intervalForRange(20), 2.5);
      expect(ContourBuilder.intervalForRange(100), 5.0);
      expect(ContourBuilder.intervalForRange(200), 10.0);
    });
  });

  group('buildContoursIsolate', () {
    test('traces straight contours across an evenly sloping plane', () {
      // 11 x 11 grid, elevation 0 m on the north edge rising 1 m per row to
      // 10 m on the south edge. The 5 m contour must run along the middle.
      const size = 11;
      final values = <double>[
        for (var row = 0; row < size; row++)
          for (var col = 0; col < size; col++) row.toDouble(),
      ];

      final lines = buildContoursIsolate(ContourRequest(
        values: values,
        rows: size,
        cols: size,
        minLat: 0,
        maxLat: 1,
        minLng: 0,
        maxLng: 1,
        interval: 5,
      ));

      expect(lines.map((line) => line.elevation).toSet(), {5.0, 10.0});

      final middle = lines.firstWhere((line) => line.elevation == 5.0);
      expect(middle.closed, isFalse);
      for (final point in middle.points) {
        expect(point[0], closeTo(0.5, 1e-9));
      }
      final longitudes = middle.points.map((point) => point[1]).toList();
      expect(longitudes.reduce((a, b) => a < b ? a : b), closeTo(0.0, 1e-9));
      expect(longitudes.reduce((a, b) => a > b ? a : b), closeTo(1.0, 1e-9));
    });

    test('a flat grid has no contours', () {
      final lines = buildContoursIsolate(ContourRequest(
        values: List<double>.filled(25, 12.0),
        rows: 5,
        cols: 5,
        minLat: 0,
        maxLat: 1,
        minLng: 0,
        maxLng: 1,
        interval: 2.5,
      ));

      expect(lines, isEmpty);
    });

    test('lines are clipped to the polygon when one is given', () {
      const size = 11;
      final values = <double>[
        for (var row = 0; row < size; row++)
          for (var col = 0; col < size; col++) row.toDouble(),
      ];

      final lines = buildContoursIsolate(ContourRequest(
        values: values,
        rows: size,
        cols: size,
        minLat: 0,
        maxLat: 1,
        minLng: 0,
        maxLng: 1,
        interval: 5,
        // Western half of the grid only.
        clipPolygon: const [
          [-0.1, -0.1],
          [1.1, -0.1],
          [1.1, 0.5],
          [-0.1, 0.5],
        ],
      ));

      final middle = lines.firstWhere((line) => line.elevation == 5.0);
      for (final point in middle.points) {
        expect(point[1], lessThanOrEqualTo(0.5));
      }
    });
  });
}
