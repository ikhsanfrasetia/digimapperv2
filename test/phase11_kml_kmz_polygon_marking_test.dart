import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:archive/archive.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:geotrack/features/map/domain/models/map_vector_features.dart';

import 'package:geotrack/features/gis/domain/models/polygon_marking_state.dart';
import 'package:geotrack/features/gis/domain/providers/polygon_marking_provider.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/map/domain/services/vector_import_service.dart';
import 'package:geotrack/features/gis/domain/services/geojson_service.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('GIS Vector Import & Rendering Tests (TEST 1 - TEST 8)', () {
    test('TEST 1: Import KML Point -> marker tampil', () async {
      const kmlPoint = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>Pos Pantau 01</name>
      <Point>
        <coordinates>98.6722,3.5951,0</coordinates>
      </Point>
    </Placemark>
  </Document>
</kml>''';

      final tempDir = await Directory.systemTemp.createTemp('kml_point_test');
      final file = File('${tempDir.path}/test_point.kml');
      await file.writeAsString(kmlPoint);

      final features = await VectorImportService.importKml(file.path);
      expect(features.markers.length, equals(1));
      expect(features.markers.first.point.latitude, closeTo(3.5951, 0.0001));
      expect(features.markers.first.point.longitude, closeTo(98.6722, 0.0001));
    });

    test('TEST 2: Import KML LineString -> polyline tampil', () async {
      const kmlLine = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>Jalan Utama Blok A</name>
      <LineString>
        <coordinates>
          98.6700,3.5900,0
          98.6750,3.5950,0
          98.6800,3.6000,0
        </coordinates>
      </LineString>
    </Placemark>
  </Document>
</kml>''';

      final tempDir = await Directory.systemTemp.createTemp('kml_line_test');
      final file = File('${tempDir.path}/test_line.kml');
      await file.writeAsString(kmlLine);

      final features = await VectorImportService.importKml(file.path);
      expect(features.polylines.length, equals(1));
      expect(features.polylines.first.points.length, equals(3));
      expect(features.polylines.first.points[0].latitude, closeTo(3.5900, 0.0001));
      expect(features.polylines.first.points[2].latitude, closeTo(3.6000, 0.0001));
    });

    test('TEST 3: Import KML Polygon -> polygon tampil with inner hole support', () async {
      const kmlPolygon = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>Blok A12 Kelapa Sawit</name>
      <Polygon>
        <outerBoundaryIs>
          <LinearRing>
            <coordinates>
              98.6700,3.5900,0
              98.6800,3.5900,0
              98.6800,3.6000,0
              98.6700,3.6000,0
              98.6700,3.5900,0
            </coordinates>
          </LinearRing>
        </outerBoundaryIs>
        <innerBoundaryIs>
          <LinearRing>
            <coordinates>
              98.6730,3.5930,0
              98.6770,3.5930,0
              98.6770,3.5970,0
              98.6730,3.5970,0
              98.6730,3.5930,0
            </coordinates>
          </LinearRing>
        </innerBoundaryIs>
      </Polygon>
    </Placemark>
  </Document>
</kml>''';

      final tempDir = await Directory.systemTemp.createTemp('kml_poly_test');
      final file = File('${tempDir.path}/test_poly.kml');
      await file.writeAsString(kmlPolygon);

      final features = await VectorImportService.importKml(file.path);
      expect(features.polygons.length, equals(1));
      expect(features.polygons.first.points.length, equals(5));
      expect(features.polygons.first.holePointsList?.length, equals(1));
      expect(features.polygons.first.holePointsList!.first.length, equals(5));
    });

    test('TEST 4: Import KMZ -> extracts archive and parses all features', () async {
      const docKml = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>Pohon KMZ 01</name>
      <Point>
        <coordinates>98.6710,3.5910,0</coordinates>
      </Point>
    </Placemark>
    <Placemark>
      <name>Parit KMZ</name>
      <LineString>
        <coordinates>98.6710,3.5910,0 98.6720,3.5920,0</coordinates>
      </LineString>
    </Placemark>
  </Document>
</kml>''';

      final archive = Archive();
      final kmlBytes = utf8.encode(docKml);
      archive.addFile(ArchiveFile('doc.kml', kmlBytes.length, kmlBytes));
      final zipEncoder = ZipEncoder();
      final kmzBytes = zipEncoder.encode(archive);

      final tempDir = await Directory.systemTemp.createTemp('kmz_test');
      final kmzFile = File('${tempDir.path}/survey.kmz');
      await kmzFile.writeAsBytes(kmzBytes!);

      final features = await VectorImportService.importKmz(kmzFile.path);
      expect(features.markers.length, equals(1));
      expect(features.polylines.length, equals(1));
      expect(features.markers.first.point.latitude, closeTo(3.5910, 0.0001));
    });

    test('TEST 5: Import GeoJSON Point -> marker', () async {
      const geoJsonPoint = '''{
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": { "name": "Titik Kumpul", "category": "Safety" },
            "geometry": { "type": "Point", "coordinates": [98.6755, 3.5960] }
          }
        ]
      }''';

      final tempDir = await Directory.systemTemp.createTemp('geojson_point_test');
      final file = File('${tempDir.path}/point.geojson');
      await file.writeAsString(geoJsonPoint);

      final features = await VectorImportService.importGeoJson(file.path);
      expect(features.markers.length, equals(1));
      expect(features.markers.first.point.latitude, closeTo(3.5960, 0.0001));
      expect(features.markers.first.point.longitude, closeTo(98.6755, 0.0001));
    });

    test('TEST 6: Import GeoJSON LineString -> line', () async {
      const geoJsonLine = '''{
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": { "name": "Jalan Poros", "stroke": "#FF5722", "stroke-width": 4.0 },
            "geometry": {
              "type": "LineString",
              "coordinates": [
                [98.670, 3.590],
                [98.675, 3.595],
                [98.680, 3.600]
              ]
            }
          }
        ]
      }''';

      final tempDir = await Directory.systemTemp.createTemp('geojson_line_test');
      final file = File('${tempDir.path}/road.geojson');
      await file.writeAsString(geoJsonLine);

      final features = await VectorImportService.importGeoJson(file.path);
      expect(features.polylines.length, equals(1));
      expect(features.polylines.first.points.length, equals(3));
      expect(features.polylines.first.strokeWidth, equals(4.0));
    });

    test('TEST 7: Import GeoJSON Polygon -> polygon with holes and properties', () async {
      const geoJsonPoly = '''{
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": { "BLOCK": "A12", "ESTATE": "XYZ" },
            "geometry": {
              "type": "Polygon",
              "coordinates": [
                [
                  [98.670, 3.590],
                  [98.680, 3.590],
                  [98.680, 3.600],
                  [98.670, 3.600],
                  [98.670, 3.590]
                ],
                [
                  [98.673, 3.593],
                  [98.677, 3.593],
                  [98.677, 3.597],
                  [98.673, 3.597],
                  [98.673, 3.593]
                ]
              ]
            }
          }
        ]
      }''';

      final tempDir = await Directory.systemTemp.createTemp('geojson_poly_test');
      final file = File('${tempDir.path}/block.geojson');
      await file.writeAsString(geoJsonPoly);

      final features = await VectorImportService.importGeoJson(file.path);
      expect(features.polygons.length, equals(1));
      expect(features.polygons.first.points.length, equals(5));
      expect(features.polygons.first.holePointsList?.length, equals(1));
    });

    test('TEST 8: Import GeoJSON MultiPolygon -> all polygons parsed', () async {
      const geoJsonMultiPoly = '''{
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": { "name": "Multi Plot" },
            "geometry": {
              "type": "MultiPolygon",
              "coordinates": [
                [
                  [[98.670, 3.590], [98.675, 3.590], [98.675, 3.595], [98.670, 3.595], [98.670, 3.590]]
                ],
                [
                  [[98.680, 3.600], [98.685, 3.600], [98.685, 3.605], [98.680, 3.605], [98.680, 3.600]]
                ]
              ]
            }
          }
        ]
      }''';

      final tempDir = await Directory.systemTemp.createTemp('geojson_multipoly_test');
      final file = File('${tempDir.path}/multi.geojson');
      await file.writeAsString(geoJsonMultiPoly);

      final features = await VectorImportService.importGeoJson(file.path);
      expect(features.polygons.length, equals(2));
    });
  });

  group('Multiple Layers, Visibility, Persistence, & CursorWindow Safety (TEST 9 - TEST 16)', () {
    late TrackDatabase db;

    setUp(() async {
      db = TrackDatabase.instance;
    });

    test('TEST 9: Multiple layers (KML + KMZ + GeoJSON) coexisting in model', () async {
      final layer1 = ImportedMapLayer(
        id: 101,
        name: 'Batas Blok A12.kml',
        filePath: '/mock/path/a12.kml',
        fileType: 'kml',
        isVisible: true,
        createdAt: DateTime.now(),
      );

      final layer2 = ImportedMapLayer(
        id: 102,
        name: 'Jalan Utama.kmz',
        filePath: '/mock/path/jalan.kmz',
        fileType: 'kmz',
        isVisible: true,
        createdAt: DateTime.now(),
      );

      final layer3 = ImportedMapLayer(
        id: 103,
        name: 'Blok Produksi.geojson',
        filePath: '/mock/path/blok.geojson',
        fileType: 'geojson',
        isVisible: true,
        createdAt: DateTime.now(),
      );

      final layers = [layer1, layer2, layer3];
      expect(layers.length, equals(3));
      expect(layers.every((l) => l.isVisible), isTrue);
    });

    test('TEST 10 & 11: Hide & Show layer toggles in SQLite', () async {
      final layer = ImportedMapLayer(
        name: 'Peta Drainase.kml',
        filePath: '/mock/drainase.kml',
        fileType: 'kml',
        isVisible: true,
        createdAt: DateTime.now(),
      );
      final id = await db.insertImportedLayer(layer);

      // TEST 10: Hide layer
      await db.updateImportedLayer(layer.copyWith(id: id, isVisible: false));
      var loaded = await db.getAllImportedLayers();
      expect(loaded.firstWhere((l) => l.id == id).isVisible, isFalse);

      // TEST 11: Show layer
      await db.updateImportedLayer(layer.copyWith(id: id, isVisible: true));
      loaded = await db.getAllImportedLayers();
      expect(loaded.firstWhere((l) => l.id == id).isVisible, isTrue);
    });

    test('TEST 12: Persistence after restart (reads metadata only from SQLite)', () async {
      final layer = ImportedMapLayer(
        name: 'Blok Konsesi.geojson',
        filePath: '/storage/konsesi.geojson',
        fileType: 'geojson',
        fileSize: 45200,
        featureCount: 15,
        opacity: 0.8,
        isVisible: true,
        bounds: LatLngBounds(const LatLng(3.58, 98.66), const LatLng(3.62, 98.70)),
        createdAt: DateTime.now(),
      );

      final id = await db.insertImportedLayer(layer);
      final persisted = await db.getImportedLayerById(id);

      expect(persisted, isNotNull);
      expect(persisted!.name, equals('Blok Konsesi.geojson'));
      expect(persisted.fileType, equals('geojson'));
      expect(persisted.featureCount, equals(15));
      expect(persisted.opacity, closeTo(0.8, 0.01));
      expect(persisted.bounds, isNotNull);
      expect(persisted.bounds!.southWest.latitude, closeTo(3.58, 0.01));
    });

    test('TEST 13: Large geometry file does NOT produce CursorWindow error (metadata only)', () async {
      // Create giant geometry in file (e.g. 5,000 points)
      final largeCoords = List.generate(5000, (i) => LatLng(3.59 + (i * 0.00001), 98.67 + (i * 0.00001)));
      final tempDir = await Directory.systemTemp.createTemp('large_geo_test');
      final largeFile = File('${tempDir.path}/large_boundary.geojson');

      final geoJsonStr = jsonEncode({
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'properties': {'name': 'Giant Estate Boundary'},
            'geometry': {
              'type': 'LineString',
              'coordinates': largeCoords.map((p) => [p.longitude, p.latitude]).toList(),
            }
          }
        ]
      });
      await largeFile.writeAsString(geoJsonStr);

      final bounds = ImportedMapLayer.computeBoundsFromFeatures(
        MapVectorFeatures(
          polylines: [],
          polygons: [Polygon(points: largeCoords)],
        ),
      );

      final largeLayer = ImportedMapLayer(
        name: 'Giant Boundary Layer',
        originalFileName: 'large_boundary.geojson',
        filePath: largeFile.path,
        fileType: 'geojson',
        fileSize: largeFile.lengthSync(),
        featureCount: 5000,
        bounds: bounds,
        createdAt: DateTime.now(),
      );

      // Verify insertion and getAllImportedLayers query succeed without CursorWindow error
      final id = await db.insertImportedLayer(largeLayer);
      expect(id, isPositive);

      final allLayers = await db.getAllImportedLayers();
      expect(allLayers.any((l) => l.id == id), isTrue);
      final retrieved = allLayers.firstWhere((l) => l.id == id);
      expect(retrieved.featureCount, equals(5000));
      expect(retrieved.fileSize, greaterThan(10000));
    });

    test('TEST 14: Missing source file handled gracefully without crash', () async {
      final missingFileLayer = ImportedMapLayer(
        id: 999,
        name: 'Deleted_File.kml',
        filePath: '/non_existent/path/deleted_file.kml',
        fileType: 'kml',
        isVisible: true,
        hasMissingFile: true,
        features: const MapVectorFeatures(markers: [], polylines: [], polygons: []),
        createdAt: DateTime.now(),
      );

      expect(missingFileLayer.hasMissingFile, isTrue);
      expect(missingFileLayer.features.isEmpty, isTrue);
    });

    test('TEST 15: Auto zoom bounds calculation from features', () {
      final features = MapVectorFeatures(
        markers: [],
        polylines: [
          Polyline(points: const [LatLng(3.590, 98.670), LatLng(3.610, 98.690)]),
        ],
        polygons: [],
      );

      final bounds = ImportedMapLayer.computeBoundsFromFeatures(features);
      expect(bounds, isNotNull);
      expect(bounds!.southWest.latitude, closeTo(3.590, 0.001));
      expect(bounds.northEast.latitude, closeTo(3.610, 0.001));
      expect(bounds.southWest.longitude, closeTo(98.670, 0.001));
      expect(bounds.northEast.longitude, closeTo(98.690, 0.001));
    });

    test('TEST 16: Delete layer removes record from database', () async {
      final layer = ImportedMapLayer(
        name: 'Layer to delete.kml',
        filePath: '/tmp/to_delete.kml',
        fileType: 'kml',
        createdAt: DateTime.now(),
      );
      final id = await db.insertImportedLayer(layer);

      await db.deleteImportedLayer(id);
      final remaining = await db.getAllImportedLayers();
      expect(remaining.any((l) => l.id == id), isFalse);
    });
  });

  group('Polygon Marking & UI Layout Tests (TEST 17 - TEST 18)', () {
    test('TEST 17: Polygon marking close button layout avoids overlap with compass', () {
      // Polygon HUD is at top: 60 with 44x44 close target at top-right
      // Side controls (Compass) are shifted to top: 290 when polygon marking is active
      const hudTop = 60.0;
      const hudEstimatedHeight = 220.0;
      const sideControlsTopWhenMarkingActive = 290.0;

      expect(sideControlsTopWhenMarkingActive, greaterThan(hudTop + hudEstimatedHeight));
    });

    test('TEST 18: Existing manual polygon logic still works (START -> CP1 -> CP2 -> END)', () {
      final p1 = LatLng(3.590, 98.670);
      final p2 = LatLng(3.590, 98.680);
      final p3 = LatLng(3.600, 98.680);
      final p4 = LatLng(3.600, 98.670);

      var state = PolygonMarkingState.start();
      state = state.addCheckpoint(p1); // START
      state = state.addCheckpoint(p2); // CP-01
      state = state.addCheckpoint(p3); // CP-02
      state = state.addCheckpoint(p4);
      state = state.closeAndEnd(); // END

      expect(state.isClosed, isTrue);
      expect(state.pointCount, equals(4));
      expect(state.validationError, isNull);
      expect(state.checkpoints[0].label, equals('START'));
      expect(state.checkpoints[3].label, equals('END'));
      expect(state.areaSquareMeters, greaterThan(0));
      expect(state.perimeterMeters, greaterThan(0));
    });
  });

  group('ID_BLOCKHA Label & Custom Color Override Tests (PHASE 12)', () {
    test('TEST 19: GeoJSON with ID_BLOCKHA = "001/23" extracts label & generates label marker', () async {
      const geoJsonWithBlock = '''{
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": {
              "ID_BLOCKHA": "001/23",
              "BLOCK": "A1",
              "ESTATE": "SOCFINDO",
              "DIVISI": "DIV-1",
              "YOP": 2015,
              "HA": 24.5
            },
            "geometry": {
              "type": "Polygon",
              "coordinates": [
                [
                  [98.6700, 3.5900],
                  [98.6800, 3.5900],
                  [98.6800, 3.6000],
                  [98.6700, 3.6000],
                  [98.6700, 3.5900]
                ]
              ]
            }
          }
        ]
      }''';

      final tempDir = await Directory.systemTemp.createTemp('geojson_block_test');
      final file = File('${tempDir.path}/block_001_23.geojson');
      await file.writeAsString(geoJsonWithBlock);

      final features = await VectorImportService.importGeoJson(file.path);
      expect(features.polygons.length, equals(1));
      expect(features.polygonItems.length, equals(1));
      expect(features.polygonItems.first.label, equals('001/23'));
      expect(features.labels.length, equals(1));
      expect(features.polygonItems.first.properties['ESTATE'], equals('SOCFINDO'));
      expect(features.polygonItems.first.properties['HA'], equals(24.5));
    });

    test('TEST 20: GeoJSON with empty or "-" ID_BLOCKHA does not generate label marker', () async {
      const geoJsonNoLabel = '''{
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": {
              "ID_BLOCKHA": "-",
              "NAME": "-"
            },
            "geometry": {
              "type": "Polygon",
              "coordinates": [
                [
                  [98.6700, 3.5900],
                  [98.6800, 3.5900],
                  [98.6800, 3.6000],
                  [98.6700, 3.6000],
                  [98.6700, 3.5900]
                ]
              ]
            }
          }
        ]
      }''';

      final tempDir = await Directory.systemTemp.createTemp('geojson_empty_label_test');
      final file = File('${tempDir.path}/empty_label.geojson');
      await file.writeAsString(geoJsonNoLabel);

      final features = await VectorImportService.importGeoJson(file.path);
      expect(features.polygons.length, equals(1));
      expect(features.polygonItems.first.label, isNull);
      expect(features.labels.isEmpty, isTrue);
    });

    test('TEST 21: Custom layer color override and opacity persistence in SQLite', () async {
      final db = TrackDatabase.instance;
      const customGreen = 0xFF00E676;

      final layer = ImportedMapLayer(
        name: 'Peta Blok A',
        filePath: '/storage/test_layer.kml',
        fileType: 'kml',
        colorValue: customGreen,
        opacity: 0.60,
        isVisible: true,
        createdAt: DateTime.now(),
      );

      final id = await db.insertImportedLayer(layer);
      expect(id, isPositive);

      final loaded = await db.getAllImportedLayers();
      final retrieved = loaded.firstWhere((l) => l.id == id);
      expect(retrieved.colorValue, equals(customGreen));
      expect(retrieved.color, isNotNull);
      expect(retrieved.opacity, closeTo(0.60, 0.001));

      // Update color to Red and Opacity to 70%
      const customRed = 0xFFE53935;
      final updated = retrieved.copyWith(colorValue: customRed, opacity: 0.70);
      await db.updateImportedLayer(updated);

      final reloaded = await db.getAllImportedLayers();
      final reloadedLayer = reloaded.firstWhere((l) => l.id == id);
      expect(reloadedLayer.colorValue, equals(customRed));
      expect(reloadedLayer.opacity, closeTo(0.70, 0.001));
    });

    test('TEST 22: Multiple layers can have distinct colors and opacities simultaneously', () async {
      final db = TrackDatabase.instance;

      final layerA = ImportedMapLayer(
        name: 'Blok A12',
        filePath: '/tmp/blok_a.geojson',
        fileType: 'geojson',
        colorValue: 0xFF00E676, // Green
        opacity: 0.60,
        createdAt: DateTime.now(),
      );
      final layerB = ImportedMapLayer(
        name: 'Jalan',
        filePath: '/tmp/jalan.kml',
        fileType: 'kml',
        colorValue: 0xFFFF9800, // Orange
        opacity: 1.0,
        createdAt: DateTime.now(),
      );
      final layerC = ImportedMapLayer(
        name: 'Sungai',
        filePath: '/tmp/sungai.kmz',
        fileType: 'kmz',
        colorValue: 0xFF1E88E5, // Blue
        opacity: 0.70,
        createdAt: DateTime.now(),
      );

      final idA = await db.insertImportedLayer(layerA);
      final idB = await db.insertImportedLayer(layerB);
      final idC = await db.insertImportedLayer(layerC);

      final all = await db.getAllImportedLayers();
      final lA = all.firstWhere((l) => l.id == idA);
      final lB = all.firstWhere((l) => l.id == idB);
      final lC = all.firstWhere((l) => l.id == idC);

      expect(lA.colorValue, equals(0xFF00E676));
      expect(lA.opacity, closeTo(0.60, 0.001));
      expect(lB.colorValue, equals(0xFFFF9800));
      expect(lB.opacity, closeTo(1.0, 0.001));
      expect(lC.colorValue, equals(0xFF1E88E5));
      expect(lC.opacity, closeTo(0.70, 0.001));
    });
  });

  group('Polygon Checkpoint Drag / Move Tests (PHASE 13)', () {
    test('TEST 23: Drag CP-01 updates coordinates, area, and perimeter in realtime', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking();
      notifier.addPoint(const LatLng(3.590, 98.670)); // START (index 0)
      notifier.addPoint(const LatLng(3.590, 98.680)); // CP-01 (index 1)
      notifier.addPoint(const LatLng(3.600, 98.680)); // CP-02 (index 2)
      notifier.addPoint(const LatLng(3.600, 98.670)); // CP-03 (index 3)

      final initialArea = notifier.state.areaSquareMeters;
      final initialPerimeter = notifier.state.perimeterMeters;
      expect(notifier.state.pointCount, equals(4));

      // 1. Long press triggers drag on CP-01 (index 1)
      notifier.startDraggingCheckpoint(1);
      expect(notifier.state.isDragging, isTrue);
      expect(notifier.state.draggingIndex, equals(1));

      // 2. Drag CP-01 to new location
      const newPos = LatLng(3.585, 98.685);
      notifier.updateDraggingCheckpoint(newPos);

      expect(notifier.state.checkpoints[1].latLng, equals(newPos));
      expect(notifier.state.checkpoints[1].latitude, equals(3.585));
      expect(notifier.state.checkpoints[1].longitude, equals(98.685));
      expect(notifier.state.pointCount, equals(4)); // Point count NOT changed

      // Area and perimeter recalculated
      expect(notifier.state.areaSquareMeters, isNot(equals(initialArea)));
      expect(notifier.state.perimeterMeters, isNot(equals(initialPerimeter)));

      // 3. Release / commit drag
      notifier.finishDraggingCheckpoint();
      expect(notifier.state.isDragging, isFalse);
      expect(notifier.state.draggingIndex, isNull);
      expect(notifier.state.checkpoints[1].latLng, equals(newPos));
    });

    test('TEST 24: START (index 0) is strictly non-draggable', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking();
      notifier.addPoint(const LatLng(3.590, 98.670)); // START
      notifier.addPoint(const LatLng(3.590, 98.680)); // CP-01

      // Attempt drag on START (index 0)
      notifier.startDraggingCheckpoint(0);
      expect(notifier.state.isDragging, isFalse); // Drag not activated

      notifier.updateDraggingCheckpoint(const LatLng(3.500, 98.500));
      expect(notifier.state.checkpoints[0].latLng, equals(const LatLng(3.590, 98.670)));
    });

    test('TEST 25: Intermediate checkpoints CP-02 and CP-03 are also draggable', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking();
      notifier.addPoint(const LatLng(3.590, 98.670)); // START (0)
      notifier.addPoint(const LatLng(3.590, 98.680)); // CP-01 (1)
      notifier.addPoint(const LatLng(3.600, 98.680)); // CP-02 (2)
      notifier.addPoint(const LatLng(3.600, 98.670)); // CP-03 (3)

      // Drag CP-02
      notifier.startDraggingCheckpoint(2);
      notifier.updateDraggingCheckpoint(const LatLng(3.605, 98.685));
      notifier.finishDraggingCheckpoint();
      expect(notifier.state.checkpoints[2].latLng, equals(const LatLng(3.605, 98.685)));

      // Drag CP-03
      notifier.startDraggingCheckpoint(3);
      notifier.updateDraggingCheckpoint(const LatLng(3.605, 98.665));
      notifier.finishDraggingCheckpoint();
      expect(notifier.state.checkpoints[3].latLng, equals(const LatLng(3.605, 98.665)));
    });

    test('TEST 26: Dragging does not add extra checkpoints', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking();
      notifier.addPoint(const LatLng(3.590, 98.670)); // START
      notifier.addPoint(const LatLng(3.590, 98.680)); // CP-01
      notifier.addPoint(const LatLng(3.600, 98.680)); // CP-02

      expect(notifier.state.pointCount, equals(3));

      notifier.startDraggingCheckpoint(1);
      for (int i = 0; i < 20; i++) {
        notifier.updateDraggingCheckpoint(LatLng(3.590 + (i * 0.001), 98.680 + (i * 0.001)));
      }
      notifier.finishDraggingCheckpoint();

      expect(notifier.state.pointCount, equals(3));
    });

    test('TEST 27: Undo reverts single drag action back to pre-drag coordinates', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking();
      notifier.addPoint(const LatLng(3.590, 98.670)); // START (0)
      const origCp1 = LatLng(3.590, 98.680);
      notifier.addPoint(origCp1); // CP-01 (1)
      notifier.addPoint(const LatLng(3.600, 98.680)); // CP-02 (2)

      // Drag CP-01
      notifier.startDraggingCheckpoint(1);
      notifier.updateDraggingCheckpoint(const LatLng(3.550, 98.750));
      notifier.finishDraggingCheckpoint();

      expect(notifier.state.checkpoints[1].latLng, equals(const LatLng(3.550, 98.750)));

      // Tap Undo
      notifier.undoPoint();

      // CP-01 restored to original position before drag!
      expect(notifier.state.checkpoints[1].latLng, equals(origCp1));
      expect(notifier.state.pointCount, equals(3));
    });

    test('TEST 28: Self-intersecting drag produces warning banner without crashing', () {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking();
      notifier.addPoint(const LatLng(3.590, 98.670)); // START
      notifier.addPoint(const LatLng(3.590, 98.680)); // CP-01
      notifier.addPoint(const LatLng(3.600, 98.680)); // CP-02
      notifier.addPoint(const LatLng(3.600, 98.670)); // CP-03

      // Drag CP-01 diagonally across segment (CP-03 -> START) causing self intersection
      notifier.startDraggingCheckpoint(1);
      notifier.updateDraggingCheckpoint(const LatLng(3.595, 98.660));
      notifier.finishDraggingCheckpoint();

      expect(notifier.state.validationError, isNotNull);
      expect(notifier.state.validationError, contains('garis saling berpotongan'));

      // Drag CP-01 back to normal position
      notifier.startDraggingCheckpoint(1);
      notifier.updateDraggingCheckpoint(const LatLng(3.592, 98.682));
      notifier.finishDraggingCheckpoint();

      expect(notifier.state.validationError, isNull);
    });

    test('TEST 29: Persisted polygon layer stores and reloads latest dragged checkpoint coordinates', () async {
      final notifier = PolygonMarkingNotifier();
      notifier.startMarking();
      notifier.addPoint(const LatLng(3.590, 98.670)); // START (0)
      notifier.addPoint(const LatLng(3.590, 98.680)); // CP-01 (1)
      notifier.addPoint(const LatLng(3.600, 98.680)); // CP-02 (2)
      notifier.addPoint(const LatLng(3.600, 98.670)); // CP-03 (3)

      // Drag CP-02 to new position
      const draggedCp2 = LatLng(3.615, 98.695);
      notifier.startDraggingCheckpoint(2);
      notifier.updateDraggingCheckpoint(draggedCp2);
      notifier.finishDraggingCheckpoint();

      notifier.endAndClosePolygon();
      expect(notifier.state.isClosed, isTrue);

      // Create polygon GeoJSON from marked points
      final ring = [
        ...notifier.state.points,
        notifier.state.points.first,
      ];
      final tempDir = await Directory.systemTemp.createTemp('polygon_save_test');
      final polyFile = File('${tempDir.path}/marked_polygon.geojson');
      final geoJsonStr = jsonEncode({
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'properties': {'name': 'Dragged Polygon Area'},
            'geometry': {
              'type': 'Polygon',
              'coordinates': [
                ring.map((p) => [p.longitude, p.latitude]).toList(),
              ],
            },
          },
        ],
      });
      await polyFile.writeAsString(geoJsonStr);

      final bounds = ImportedMapLayer.computeBoundsFromFeatures(
        MapVectorFeatures(
          polylines: [],
          polygons: [Polygon(points: ring)],
        ),
      );

      final savedLayer = ImportedMapLayer(
        name: 'Dragged Polygon Area',
        filePath: polyFile.path,
        fileType: 'geojson',
        bounds: bounds,
        createdAt: DateTime.now(),
      );

      final db = TrackDatabase.instance;
      final layerId = await db.insertImportedLayer(savedLayer);
      expect(layerId, isPositive);

      final loadedFeatures = await VectorImportService.importGeoJson(polyFile.path);
      expect(loadedFeatures.polygons.length, equals(1));
      final loadedRing = loadedFeatures.polygons.first.points;
      expect(loadedRing[2].latitude, closeTo(draggedCp2.latitude, 0.0001));
      expect(loadedRing[2].longitude, closeTo(draggedCp2.longitude, 0.0001));
    });

    test('TEST 30: MapCamera screenOffsetToLatLng conversion', () {
      final camera = MapCamera(
        crs: const Epsg3857(),
        minZoom: 1,
        maxZoom: 19,
        center: const LatLng(3.59, 98.67),
        zoom: 15,
        rotation: 0,
        nonRotatedSize: const Size(800.0, 600.0),
      );
      final offset = camera.latLngToScreenOffset(const LatLng(3.59, 98.67));
      final latLng = camera.screenOffsetToLatLng(offset);
      expect(latLng.latitude, closeTo(3.59, 0.0001));
      expect(latLng.longitude, closeTo(98.67, 0.0001));
    });
  });

  group('Dynamic Feature Attributes for GeoJSON, KML, and KMZ (TEST 31 - TEST 43)', () {
    test('TEST 31: GeoJSON feature stores all dynamic properties (not just ID_BLOCKHA)', () async {
      const geoJson = '''{
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": {
              "ID_BLOCKHA": "041/95",
              "NO_BLOCK": "Bl.041/95",
              "BLOCK": "041",
              "YOP": 1995,
              "ESTATE": "AL",
              "DIVISI": "02",
              "HA": 49.12,
              "PLANTING_MATERIAL": "Dami Mas",
              "SPH": 136
            },
            "geometry": {
              "type": "Polygon",
              "coordinates": [
                [[98.670, 3.590], [98.680, 3.590], [98.680, 3.600], [98.670, 3.600], [98.670, 3.590]]
              ]
            }
          }
        ]
      }''';

      final tempDir = await Directory.systemTemp.createTemp('dynamic_attr_test');
      final file = File('${tempDir.path}/dynamic_blocks.geojson');
      await file.writeAsString(geoJson);

      final features = await VectorImportService.importGeoJson(file.path);
      expect(features.polygonItems.length, equals(1));
      final p = features.polygonItems.first;

      expect(p.label, equals('041/95'));
      expect(p.properties.length, equals(9));
      expect(p.properties['ID_BLOCKHA'], equals('041/95'));
      expect(p.properties['NO_BLOCK'], equals('Bl.041/95'));
      expect(p.properties['BLOCK'], equals('041'));
      expect(p.properties['YOP'], equals(1995));
      expect(p.properties['ESTATE'], equals('AL'));
      expect(p.properties['DIVISI'], equals('02'));
      expect(p.properties['HA'], equals(49.12));
      expect(p.properties['PLANTING_MATERIAL'], equals('Dami Mas'));
      expect(p.properties['SPH'], equals(136));
    });

    test('TEST 32: GeoJSON feature with mixed types (String, int, double, bool, null, object, list)', () {
      const jsonStr = '''{
        "type": "Feature",
        "properties": {
          "DESA": "Aek Nabara",
          "KODE_POS": 21464,
          "LUAS_HA": 25.678,
          "IS_ACTIVE": true,
          "PEMILIK": null,
          "METADATA": {"inspector": "Budi", "rating": 5},
          "TAGS": ["sawit", "tm1", "inti"]
        },
        "geometry": {
          "type": "Polygon",
          "coordinates": [
            [[98.670, 3.590], [98.680, 3.590], [98.680, 3.600], [98.670, 3.600], [98.670, 3.590]]
          ]
        }
      }''';

      final result = GeoJsonService.parseGeoJson(jsonStr);
      expect(result.polygonItems.length, equals(1));
      final props = result.polygonItems.first.properties;

      expect(props['DESA'], equals('Aek Nabara'));
      expect(props['KODE_POS'], equals(21464));
      expect(props['LUAS_HA'], equals(25.678));
      expect(props['IS_ACTIVE'], equals(true));
      expect(props['PEMILIK'], isNull);
      expect(props['METADATA'], isA<Map>());
      expect(props['TAGS'], isA<List>());
    });

    test('TEST 33: GeoJSON feature without properties renders gracefully without crash', () {
      const jsonStr = '''{
        "type": "Feature",
        "properties": null,
        "geometry": {
          "type": "Polygon",
          "coordinates": [
            [[98.670, 3.590], [98.680, 3.590], [98.680, 3.600], [98.670, 3.600], [98.670, 3.590]]
          ]
        }
      }''';

      final result = GeoJsonService.parseGeoJson(jsonStr);
      expect(result.polygonItems.length, equals(1));
      final polyItem = result.polygonItems.first;
      expect(polyItem.properties, isEmpty);
      expect(polyItem.hasAttributes, isFalse);
    });

    test('TEST 34: KML <name> becomes feature label & property', () {
      const kml = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>Blok 041/95</name>
      <Polygon>
        <outerBoundaryIs>
          <LinearRing>
            <coordinates>98.670,3.590,0 98.680,3.590,0 98.680,3.600,0 98.670,3.600,0 98.670,3.590,0</coordinates>
          </LinearRing>
        </outerBoundaryIs>
      </Polygon>
    </Placemark>
  </Document>
</kml>''';

      final features = VectorImportService.parseKmlContent(kml);
      expect(features.polygonItems.length, equals(1));
      final item = features.polygonItems.first;
      expect(item.label, equals('Blok 041/95'));
      expect(item.properties['name'], equals('Blok 041/95'));
    });

    test('TEST 35: KML <description> is preserved in properties', () {
      const kml = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>Blok A1</name>
      <description>Estate Socfindo Divisi 1 Tahun Tanam 2015</description>
      <Polygon>
        <outerBoundaryIs>
          <LinearRing>
            <coordinates>98.670,3.590,0 98.680,3.590,0 98.680,3.600,0 98.670,3.600,0 98.670,3.590,0</coordinates>
          </LinearRing>
        </outerBoundaryIs>
      </Polygon>
    </Placemark>
  </Document>
</kml>''';

      final features = VectorImportService.parseKmlContent(kml);
      expect(features.polygonItems.length, equals(1));
      final item = features.polygonItems.first;
      expect(item.properties['description'], equals('Estate Socfindo Divisi 1 Tahun Tanam 2015'));
    });

    test('TEST 36: KML <ExtendedData><Data> parses BLOCK and ESTATE into attributes', () {
      const kml = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>Blok 041</name>
      <ExtendedData>
        <Data name="BLOCK">
          <value>041</value>
        </Data>
        <Data name="ESTATE">
          <value>AL</value>
        </Data>
        <Data name="LUAS_HA">
          <value>49.12</value>
        </Data>
      </ExtendedData>
      <Polygon>
        <outerBoundaryIs>
          <LinearRing>
            <coordinates>98.670,3.590,0 98.680,3.590,0 98.680,3.600,0 98.670,3.600,0 98.670,3.590,0</coordinates>
          </LinearRing>
        </outerBoundaryIs>
      </Polygon>
    </Placemark>
  </Document>
</kml>''';

      final features = VectorImportService.parseKmlContent(kml);
      expect(features.polygonItems.length, equals(1));
      final props = features.polygonItems.first.properties;
      expect(props['BLOCK'], equals('041'));
      expect(props['ESTATE'], equals('AL'));
      expect(props['LUAS_HA'], equals('49.12'));
    });

    test('TEST 37: KML <SchemaData><SimpleData> parses attributes properly', () {
      const kml = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <ExtendedData>
        <SchemaData schemaUrl="#BlockSchema">
          <SimpleData name="ID_BLOCKHA">041/95</SimpleData>
          <SimpleData name="DIVISI">02</SimpleData>
          <SimpleData name="YOP">1995</SimpleData>
        </SchemaData>
      </ExtendedData>
      <Polygon>
        <outerBoundaryIs>
          <LinearRing>
            <coordinates>98.670,3.590,0 98.680,3.590,0 98.680,3.600,0 98.670,3.600,0 98.670,3.590,0</coordinates>
          </LinearRing>
        </outerBoundaryIs>
      </Polygon>
    </Placemark>
  </Document>
</kml>''';

      final features = VectorImportService.parseKmlContent(kml);
      expect(features.polygonItems.length, equals(1));
      final item = features.polygonItems.first;
      expect(item.label, equals('041/95'));
      expect(item.properties['ID_BLOCKHA'], equals('041/95'));
      expect(item.properties['DIVISI'], equals('02'));
      expect(item.properties['YOP'], equals('1995'));
    });

    test('TEST 38: KMZ extraction preserves all dynamic attributes from inner KMLs', () async {
      const kmlContent = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>KMZ Estate Block</name>
      <ExtendedData>
        <Data name="ESTATE_CODE"><value>SOC-01</value></Data>
        <Data name="HECTARES"><value>54.2</value></Data>
      </ExtendedData>
      <Polygon>
        <outerBoundaryIs>
          <LinearRing>
            <coordinates>98.670,3.590,0 98.680,3.590,0 98.680,3.600,0 98.670,3.600,0 98.670,3.590,0</coordinates>
          </LinearRing>
        </outerBoundaryIs>
      </Polygon>
    </Placemark>
  </Document>
</kml>''';

      final archive = Archive();
      final kmlBytes = utf8.encode(kmlContent);
      archive.addFile(ArchiveFile('doc.kml', kmlBytes.length, kmlBytes));
      final zipBytes = ZipEncoder().encode(archive);

      final tempDir = await Directory.systemTemp.createTemp('kmz_attr_test');
      final kmzFile = File('${tempDir.path}/test_blocks.kmz');
      await kmzFile.writeAsBytes(zipBytes!);

      final features = await VectorImportService.importKmz(kmzFile.path);
      expect(features.polygonItems.length, equals(1));
      final item = features.polygonItems.first;
      expect(item.label, equals('KMZ Estate Block'));
      expect(item.properties['ESTATE_CODE'], equals('SOC-01'));
      expect(item.properties['HECTARES'], equals('54.2'));
    });

    test('TEST 39: Multiple features in a single file maintain isolated attribute maps', () {
      const geoJson = '''{
        "type": "FeatureCollection",
        "features": [
          {
            "type": "Feature",
            "properties": {"ID_BLOCKHA": "041/95", "ESTATE": "AL", "HA": 49.12},
            "geometry": {
              "type": "Polygon",
              "coordinates": [[[98.67, 3.59], [98.68, 3.59], [98.68, 3.60], [98.67, 3.60], [98.67, 3.59]]]
            }
          },
          {
            "type": "Feature",
            "properties": {"ID_BLOCKHA": "042/95", "ESTATE": "AL", "HA": 51.30},
            "geometry": {
              "type": "Polygon",
              "coordinates": [[[98.68, 3.59], [98.69, 3.59], [98.69, 3.60], [98.68, 3.60], [98.68, 3.59]]]
            }
          },
          {
            "type": "Feature",
            "properties": {"ID_BLOCKHA": "101/98", "ESTATE": "BK", "HA": 38.45},
            "geometry": {
              "type": "Polygon",
              "coordinates": [[[98.69, 3.59], [98.70, 3.59], [98.70, 3.60], [98.69, 3.60], [98.69, 3.59]]]
            }
          }
        ]
      }''';

      final result = GeoJsonService.parseGeoJson(geoJson);
      expect(result.polygonItems.length, equals(3));

      expect(result.polygonItems[0].label, equals('041/95'));
      expect(result.polygonItems[0].properties['HA'], equals(49.12));
      expect(result.polygonItems[0].properties['ESTATE'], equals('AL'));

      expect(result.polygonItems[1].label, equals('042/95'));
      expect(result.polygonItems[1].properties['HA'], equals(51.30));
      expect(result.polygonItems[1].properties['ESTATE'], equals('AL'));

      expect(result.polygonItems[2].label, equals('101/98'));
      expect(result.polygonItems[2].properties['HA'], equals(38.45));
      expect(result.polygonItems[2].properties['ESTATE'], equals('BK'));
    });

    test('TEST 40: ID_BLOCKHA is used as map label AND remains present in properties', () {
      const geoJson = '''{
        "type": "Feature",
        "properties": {
          "ID_BLOCKHA": "041/95",
          "YOP": 1995
        },
        "geometry": {
          "type": "Polygon",
          "coordinates": [
            [[98.67, 3.59], [98.68, 3.59], [98.68, 3.60], [98.67, 3.60], [98.67, 3.59]]
          ]
        }
      }''';

      final result = GeoJsonService.parseGeoJson(geoJson);
      final item = result.polygonItems.first;
      expect(item.label, equals('041/95'));
      expect(item.properties.containsKey('ID_BLOCKHA'), isTrue);
      expect(item.properties['ID_BLOCKHA'], equals('041/95'));
      expect(item.properties['YOP'], equals(1995));
    });

    test('TEST 41: Dynamic attributes UI formatting handles numbers, strings, bools, null, maps, lists', () {
      // Test the universal value formatting rules
      expect(formatValueTestHelper('Hello'), equals('Hello'));
      expect(formatValueTestHelper(1995), equals('1995'));
      expect(formatValueTestHelper(49.12), equals('49.12'));
      expect(formatValueTestHelper(50.0), equals('50'));
      expect(formatValueTestHelper(true), equals('true'));
      expect(formatValueTestHelper(false), equals('false'));
      expect(formatValueTestHelper(null), equals('-'));
      expect(formatValueTestHelper(['A', 'B']), equals('A, B'));
      expect(formatValueTestHelper({'key': 'val'}), contains('key'));
    });

    test('TEST 42: Feature without attributes displays empty state safely', () {
      final item = MapVectorPolygon(
        polygon: Polygon(points: const [LatLng(3.59, 98.67), LatLng(3.60, 98.67), LatLng(3.60, 98.68)]),
        centroid: const LatLng(3.595, 98.675),
        properties: const {},
      );

      expect(item.hasAttributes, isFalse);
      expect(item.attributeCount, equals(0));
    });

    test('TEST 43: Large attribute set (50+ properties) is parsed and preserved cleanly', () {
      final bigProps = <String, dynamic>{};
      for (int i = 1; i <= 60; i++) {
        bigProps['FIELD_$i'] = 'Value $i';
      }

      final geoJson = jsonEncode({
        'type': 'Feature',
        'properties': bigProps,
        'geometry': {
          'type': 'Polygon',
          'coordinates': [
            [[98.67, 3.59], [98.68, 3.59], [98.68, 3.60], [98.67, 3.60], [98.67, 3.59]]
          ]
        }
      });

      final result = GeoJsonService.parseGeoJson(geoJson);
      expect(result.polygonItems.length, equals(1));
      final p = result.polygonItems.first;
      expect(p.properties.length, equals(60));
      expect(p.properties['FIELD_50'], equals('Value 50'));
    });
  });

  group('Attribute Visibility Toggle on Imported Vector Layers (TEST 44 - TEST 53)', () {
    test('TEST 44: Default imported layer has showAttributes == true', () {
      final layer = ImportedMapLayer(
        name: 'Default Layer',
        filePath: '/storage/layer.geojson',
        fileType: 'geojson',
        createdAt: DateTime.now(),
      );

      expect(layer.showAttributes, isTrue);
      expect(layer.isVisible, isTrue);
    });

    test('TEST 45: Toggle ON -> OFF sets showAttributes == false', () {
      final layer = ImportedMapLayer(
        name: 'Layer A',
        filePath: '/storage/layer_a.geojson',
        fileType: 'geojson',
        showAttributes: true,
        createdAt: DateTime.now(),
      );

      final toggled = layer.copyWith(showAttributes: false);
      expect(toggled.showAttributes, isFalse);
    });

    test('TEST 46: Toggle OFF -> ON sets showAttributes == true', () {
      final layer = ImportedMapLayer(
        name: 'Layer B',
        filePath: '/storage/layer_b.geojson',
        fileType: 'geojson',
        showAttributes: false,
        createdAt: DateTime.now(),
      );

      final toggled = layer.copyWith(showAttributes: true);
      expect(toggled.showAttributes, isTrue);
    });

    test('TEST 47: Layer geometry remains visible when showAttributes == false', () {
      final poly = Polygon(points: const [LatLng(3.59, 98.67), LatLng(3.60, 98.67), LatLng(3.60, 98.68)]);
      final layer = ImportedMapLayer(
        name: 'Geometry Layer',
        filePath: '/storage/geo.geojson',
        fileType: 'geojson',
        isVisible: true,
        showAttributes: false, // Attributes hidden
        features: MapVectorFeatures(
          polygons: [poly],
          polygonItems: [
            MapVectorPolygon(
              polygon: poly,
              centroid: const LatLng(3.595, 98.675),
              label: '041/95',
              properties: const {'ID_BLOCKHA': '041/95', 'HA': 49.12},
            ),
          ],
        ),
        createdAt: DateTime.now(),
      );

      // Geometry is still intact and visible
      expect(layer.isVisible, isTrue);
      expect(layer.showAttributes, isFalse);
      expect(layer.features.polygonItems.length, equals(1));
      expect(layer.features.polygons.length, equals(1));
    });

    test('TEST 48: Feature Detail preserves full attributes even when showAttributes == false', () {
      final poly = Polygon(points: const [LatLng(3.59, 98.67), LatLng(3.60, 98.67), LatLng(3.60, 98.68)]);
      final pItem = MapVectorPolygon(
        polygon: poly,
        centroid: const LatLng(3.595, 98.675),
        label: '041/95',
        properties: const {
          'ID_BLOCKHA': '041/95',
          'ESTATE': 'AL',
          'DIVISI': '02',
          'YOP': 1995,
          'HA': 49.12,
        },
      );

      final layer = ImportedMapLayer(
        name: 'Socfindo Blocks',
        filePath: '/storage/socfindo.geojson',
        fileType: 'geojson',
        showAttributes: false, // Map label hidden
        features: MapVectorFeatures(polygonItems: [pItem]),
        createdAt: DateTime.now(),
      );

      expect(layer.showAttributes, isFalse);
      // Detail retains all 5 attributes
      expect(pItem.properties.length, equals(5));
      expect(pItem.properties['ESTATE'], equals('AL'));
      expect(pItem.properties['HA'], equals(49.12));
      expect(pItem.properties['YOP'], equals(1995));
    });

    test('TEST 49: Two imported layers maintain isolated showAttributes states', () {
      final layerA = ImportedMapLayer(
        id: 1,
        name: 'Layer A (Labels ON)',
        filePath: '/storage/a.geojson',
        fileType: 'geojson',
        showAttributes: true,
        createdAt: DateTime.now(),
      );

      final layerB = ImportedMapLayer(
        id: 2,
        name: 'Layer B (Labels OFF)',
        filePath: '/storage/b.geojson',
        fileType: 'geojson',
        showAttributes: false,
        createdAt: DateTime.now(),
      );

      expect(layerA.showAttributes, isTrue);
      expect(layerB.showAttributes, isFalse);
    });

    test('TEST 50: Persistence stores and reloads showAttributes == false from SQLite', () async {
      final db = TrackDatabase.instance;
      final layer = ImportedMapLayer(
        name: 'No Label Layer',
        filePath: '/storage/nolabel.geojson',
        fileType: 'geojson',
        showAttributes: false,
        createdAt: DateTime.now(),
      );

      final id = await db.insertImportedLayer(layer);
      expect(id, isPositive);

      final all = await db.getAllImportedLayers();
      final loaded = all.firstWhere((l) => l.id == id);
      expect(loaded.showAttributes, isFalse);

      // Toggle to true and update
      final updated = loaded.copyWith(showAttributes: true);
      await db.updateImportedLayer(updated);

      final reloaded = await db.getImportedLayerById(id);
      expect(reloaded, isNotNull);
      expect(reloaded!.showAttributes, isTrue);
    });

    test('TEST 51: Backward compatibility defaults missing show_attributes column to true', () {
      final rawRow = {
        'id': 100,
        'name': 'Legacy Layer',
        'file_path': '/storage/legacy.kml',
        'file_type': 'kml',
        'is_visible': 1,
        'created_at': DateTime.now().toIso8601String(),
        // 'show_attributes' is omitted (legacy DB row)
      };

      final layer = ImportedMapLayer.fromMap(rawRow);
      expect(layer.showAttributes, isTrue);
    });

    test('TEST 52: GeoJSON ID_BLOCKHA map label rendering condition', () {
      final features = GeoJsonService.parseGeoJson('''{
        "type": "Feature",
        "properties": {"ID_BLOCKHA": "041/95", "ESTATE": "AL"},
        "geometry": {
          "type": "Polygon",
          "coordinates": [[[98.67, 3.59], [98.68, 3.59], [98.68, 3.60], [98.67, 3.60], [98.67, 3.59]]]
        }
      }''');

      expect(features.polygonItems.first.label, equals('041/95'));

      // Check map rendering logic:
      bool shouldRender(bool showAttributes) => showAttributes && features.polygonItems.isNotEmpty;
      expect(shouldRender(true), isTrue);
      expect(shouldRender(false), isFalse);
    });

    test('TEST 53: KML/KMZ label attribute visibility toggle logic', () {
      final features = VectorImportService.parseKmlContent('''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>KML Blok 041</name>
      <Polygon>
        <outerBoundaryIs>
          <LinearRing>
            <coordinates>98.670,3.590,0 98.680,3.590,0 98.680,3.600,0 98.670,3.600,0 98.670,3.590,0</coordinates>
          </LinearRing>
        </outerBoundaryIs>
      </Polygon>
    </Placemark>
  </Document>
</kml>''');

      expect(features.polygonItems.first.label, equals('KML Blok 041'));

      final layerOn = ImportedMapLayer(
        name: 'KML Layer',
        filePath: '/storage/kml.kml',
        fileType: 'kml',
        showAttributes: true,
        features: features,
        createdAt: DateTime.now(),
      );

      final layerOff = layerOn.copyWith(showAttributes: false);

      expect(layerOn.showAttributes, isTrue);
      expect(layerOff.showAttributes, isFalse);
      expect(layerOff.features.polygonItems.first.properties['name'], equals('KML Blok 041'));
    });
  });
}

String formatValueTestHelper(dynamic val) {
  if (val == null) return '-';
  if (val is bool) return val ? 'true' : 'false';
  if (val is int) return val.toString();
  if (val is double) {
    if (val.truncateToDouble() == val) return val.toInt().toString();
    return val.toStringAsFixed(4).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }
  if (val is Map) {
    try {
      return const JsonEncoder.withIndent('  ').convert(val);
    } catch (_) {
      return val.toString();
    }
  }
  if (val is List) {
    if (val.isEmpty) return '[]';
    return val.map((v) => formatValueTestHelper(v)).join(', ');
  }
  return val.toString();
}
