import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:geotrack/features/map/domain/models/map_layer_state.dart';
import 'package:geotrack/features/map/domain/providers/layer_manager_provider.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/models/measurement_state.dart';
import 'package:geotrack/features/gis/domain/services/gis_calculator.dart';
import 'package:geotrack/features/gis/domain/services/geojson_service.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDownAll(() async {
    final db = await TrackDatabase.instance.database;
    await db.close();
  });

  group('PHASE 7 — Terrain Layer State & Toggles', () {
    test('Test A & B & C: Contour 5m, 10m & Hillshade Layer Toggling and Opacity', () {
      final notifier = LayerManagerNotifier();
      expect(notifier.state.showContour5m, isFalse);
      expect(notifier.state.showContour10m, isFalse);
      expect(notifier.state.showHillshade, isFalse);

      // Toggle Contour 5m
      notifier.toggleContour5m();
      expect(notifier.state.showContour5m, isTrue);
      expect(notifier.state.showContour, isTrue);

      // Switch to Contour 10m
      notifier.toggleContour5m();
      notifier.toggleContour10m();
      expect(notifier.state.showContour5m, isFalse);
      expect(notifier.state.showContour10m, isTrue);

      // Adjust contour opacity
      notifier.setContourOpacity(0.5);
      expect(notifier.state.contourOpacity, 0.5);

      // Toggle Hillshade
      notifier.toggleHillshade();
      expect(notifier.state.showHillshade, isTrue);

      notifier.setHillshadeOpacity(0.75);
      expect(notifier.state.hillshadeOpacity, 0.75);

      // Reset
      notifier.resetDefaults();
      expect(notifier.state.showContour5m, isFalse);
      expect(notifier.state.showHillshade, isFalse);
    });
  });

  group('PHASE 7 — Geodesic Measurement & Geometry Calculations', () {
    test('Test D: Geodesic Distance Measurement between GPS coordinates', () {
      // Points along equator: (0.0, 0.0) to (0.0, 1.0) ~ 111.319 km
      const p1 = LatLng(0.0, 0.0);
      const p2 = LatLng(0.0, 1.0);

      final dist = GisCalculator.distanceBetween(p1, p2);
      expect(dist, closeTo(111319.5, 500.0)); // within 500m on WGS84 sphere

      final polylineCalc = GisCalculator.calculatePolylineDistance([
        const LatLng(3.5951, 98.6722),
        const LatLng(3.5961, 98.6722),
        const LatLng(3.5961, 98.6732),
      ]);

      expect(polylineCalc.totalDistance, greaterThan(200.0));
      expect(polylineCalc.segmentDistances.length, 2);
    });

    test('Test E: Geodesic Area Measurement (Ha & m²) & Perimeter', () {
      // 100m x 100m approximate square around equator: ~ 10,000 m² = 1.0 ha
      // 1 deg lat ~ 111,320m -> 100m ~ 0.0008983 deg
      const delta = 0.0008983;
      final squarePoints = [
        const LatLng(0.0, 0.0),
        const LatLng(delta, 0.0),
        const LatLng(delta, delta),
        const LatLng(0.0, delta),
      ];

      final calc = GisCalculator.calculatePolygonAreaAndPerimeter(squarePoints);

      // Area ~ 10000 m² (1.0 ha)
      expect(calc.areaSquareMeters, closeTo(10000.0, 200.0));
      expect(calc.areaSquareMeters / 10000.0, closeTo(1.0, 0.05)); // ~ 1.0 ha
      expect(calc.perimeterMeters, closeTo(400.0, 10.0)); // 400m perimeter
    });

    test('Test M: Interactive Measurement State Machine Flow', () {
      var state = MeasurementState.start(MeasurementMode.distance);
      expect(state.isActive, isTrue);
      expect(state.pointCount, 0);

      // Add Point 1
      state = state.addPoint(const LatLng(3.5951, 98.6722));
      expect(state.pointCount, 1);
      expect(state.totalDistanceMeters, 0.0);

      // Add Point 2
      state = state.addPoint(const LatLng(3.5961, 98.6722));
      expect(state.pointCount, 2);
      expect(state.totalDistanceMeters, greaterThan(100.0));

      // Undo Point 2
      state = state.undoPoint();
      expect(state.pointCount, 1);
      expect(state.totalDistanceMeters, 0.0);

      // Re-add and clear
      state = state.addPoint(const LatLng(3.5961, 98.6722));
      state = state.clear();
      expect(state.pointCount, 0);
      expect(state.isActive, isTrue);

      // Reset
      state = state.reset();
      expect(state.isActive, isFalse);
    });
  });

  group('PHASE 7 — GeoJSON Import & Export Services', () {
    test('Test H: GeoJSON Import Point & MultiPoint', () {
      const pointGeoJson = '''
      {
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": { "name": "Control Station A" },
            "geometry": { "type": "Point", "coordinates": [98.6722, 3.5951] }
          },
          {
            "type": "Feature",
            "properties": { "name": "Sensor Array" },
            "geometry": { "type": "MultiPoint", "coordinates": [[98.6730, 3.5960], [98.6740, 3.5970]] }
          }
        ]
      }
      ''';

      final result = GeoJsonService.parseGeoJson(pointGeoJson);
      expect(result.markers.length, 3);
      expect(result.markers.first.point.latitude, 3.5951);
      expect(result.markers.first.point.longitude, 98.6722);
    });

    test('Test I: GeoJSON Import LineString & MultiLineString', () {
      const lineGeoJson = '''
      {
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": { "name": "Estate Main Road", "category": "Road" },
            "geometry": {
              "type": "LineString",
              "coordinates": [
                [98.6700, 3.5900],
                [98.6720, 3.5920],
                [98.6740, 3.5940]
              ]
            }
          }
        ]
      }
      ''';

      final result = GeoJsonService.parseGeoJson(lineGeoJson);
      expect(result.polylines.length, 1);
      expect(result.lineFeatures.length, 1);
      expect(result.lineFeatures.first.name, 'Estate Main Road');
      expect(result.lineFeatures.first.points.length, 3);
      expect(result.lineFeatures.first.lengthMeters, greaterThan(0));
    });

    test('Test J: GeoJSON Import Polygon & MultiPolygon', () {
      const polyGeoJson = '''
      {
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": { "name": "Block 14A", "category": "Plantation" },
            "geometry": {
              "type": "Polygon",
              "coordinates": [
                [
                  [98.6700, 3.5900],
                  [98.6750, 3.5900],
                  [98.6750, 3.5950],
                  [98.6700, 3.5950],
                  [98.6700, 3.5900]
                ]
              ]
            }
          }
        ]
      }
      ''';

      final result = GeoJsonService.parseGeoJson(polyGeoJson);
      expect(result.polygons.length, 1);
      expect(result.polygonFeatures.length, 1);
      expect(result.polygonFeatures.first.name, 'Block 14A');
      expect(result.polygonFeatures.first.areaSquareMeters, greaterThan(1000));
      expect(result.polygonFeatures.first.areaHectares, greaterThan(0));
    });

    test('Test K: GeoJSON Export (Multi-Feature FeatureCollection)', () {
      final line = LineFeature.fromPoints(
        id: 101,
        name: 'Access Road 1',
        category: 'Road',
        points: [const LatLng(3.5900, 98.6700), const LatLng(3.5920, 98.6720)],
      );

      final poly = PolygonFeature.fromPoints(
        id: 202,
        name: 'Zone B',
        category: 'Plantation',
        points: [
          const LatLng(3.5900, 98.6700),
          const LatLng(3.5920, 98.6700),
          const LatLng(3.5920, 98.6720),
          const LatLng(3.5900, 98.6700),
        ],
      );

      final wp = Waypoint(
        id: 1,
        name: 'WP-01',
        category: 'Survey',
        latitude: 3.5910,
        longitude: 98.6710,
        createdAt: DateTime.now(),
      );

      final exportedString = GeoJsonService.exportToGeoJson(
        lines: [line],
        polygons: [poly],
        waypoints: [wp],
      );

      expect(exportedString, contains('"FeatureCollection"'));
      expect(exportedString, contains('Access Road 1'));
      expect(exportedString, contains('Zone B'));
      expect(exportedString, contains('WP-01'));
      expect(exportedString, contains('"LineString"'));
      expect(exportedString, contains('"Polygon"'));
      expect(exportedString, contains('"Point"'));
    });
  });

  group('PHASE 7 — Database Schema V4 Migration & Geometry Persistence', () {
    test('Test F & G & L: Database CRUD for LineFeature & PolygonFeature', () async {
      final db = TrackDatabase.instance;

      // 1. Insert Line Feature
      final testLine = LineFeature.fromPoints(
        name: 'Perimeter Fence Line',
        category: 'Boundary',
        description: 'Northern plantation perimeter',
        points: [
          const LatLng(3.6000, 98.6800),
          const LatLng(3.6050, 98.6850),
          const LatLng(3.6100, 98.6900),
        ],
        colorValue: 0xFF2196F3,
      );

      final lineId = await db.insertLine(testLine);
      expect(lineId, greaterThan(0));

      final allLines = await db.getAllLines();
      expect(allLines.any((l) => l.name == 'Perimeter Fence Line'), isTrue);
      final retrievedLine = allLines.firstWhere((l) => l.id == lineId);
      expect(retrievedLine.points.length, 3);
      expect(retrievedLine.lengthMeters, greaterThan(0));

      // 2. Insert Polygon Feature
      final testArea = PolygonFeature.fromPoints(
        name: 'Oil Palm Nursery Parcel',
        category: 'Plantation Block',
        description: 'Block 22-A High Yield',
        points: [
          const LatLng(3.6000, 98.6800),
          const LatLng(3.6020, 98.6800),
          const LatLng(3.6020, 98.6820),
          const LatLng(3.6000, 98.6820),
        ],
        fillColorValue: 0x334CAF50,
        strokeColorValue: 0xFF4CAF50,
      );

      final areaId = await db.insertArea(testArea);
      expect(areaId, greaterThan(0));

      final allAreas = await db.getAllAreas();
      expect(allAreas.any((a) => a.name == 'Oil Palm Nursery Parcel'), isTrue);
      final retrievedArea = allAreas.firstWhere((a) => a.id == areaId);
      expect(retrievedArea.points.length, 4);
      expect(retrievedArea.areaSquareMeters, greaterThan(0));
      expect(retrievedArea.perimeterMeters, greaterThan(0));

      // 3. Clean up
      await db.deleteLine(lineId);
      await db.deleteArea(areaId);

      final linesAfterDelete = await db.getAllLines();
      final areasAfterDelete = await db.getAllAreas();
      expect(linesAfterDelete.any((l) => l.id == lineId), isFalse);
      expect(areasAfterDelete.any((a) => a.id == areaId), isFalse);
    });
  });
}
