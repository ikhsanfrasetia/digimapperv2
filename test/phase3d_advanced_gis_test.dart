import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:archive/archive.dart';

import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/services/gis_export_service.dart';
import 'package:geotrack/features/gis/domain/services/feature_conversion_service.dart';
import 'package:geotrack/features/gis/domain/providers/geometry_editor_provider.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/field_marking_photo.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/map/domain/models/map_vector_features.dart';
import 'package:geotrack/features/map/domain/providers/imported_layers_provider.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('phase3d_advanced_gis');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return Directory.systemTemp.path;
      },
    );
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  const projectAId = '3d-project-a-uuid-0001';
  const projectBId = '3d-project-b-uuid-0002';

  setUp(() async {
    final db = TrackDatabase.instance;
    final sqldb = await db.database;
    await sqldb.delete('imported_layers', where: 'project_id IN (?, ?)', whereArgs: [projectAId, projectBId]);
    await sqldb.delete('waypoints', where: 'project_id IN (?, ?)', whereArgs: [projectAId, projectBId]);
    await sqldb.delete('field_markings', where: 'project_id IN (?, ?)', whereArgs: [projectAId, projectBId]);
    await sqldb.delete('lines', where: 'project_id IN (?, ?)', whereArgs: [projectAId, projectBId]);
    await sqldb.delete('areas', where: 'project_id IN (?, ?)', whereArgs: [projectAId, projectBId]);
    await db.deleteProject(projectAId);
    await db.deleteProject(projectBId);

    await db.insertProject(Project(
      id: projectAId,
      name: 'Project 3D Alpha',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));

    await db.insertProject(Project(
      id: projectBId,
      name: 'Project 3D Beta',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));
  });

  tearDownAll(() async {
    final db = TrackDatabase.instance;
    final sqldb = await db.database;
    await sqldb.delete('imported_layers', where: 'project_id IN (?, ?)', whereArgs: [projectAId, projectBId]);
    await sqldb.delete('waypoints', where: 'project_id IN (?, ?)', whereArgs: [projectAId, projectBId]);
    await sqldb.delete('field_markings', where: 'project_id IN (?, ?)', whereArgs: [projectAId, projectBId]);
    await sqldb.delete('lines', where: 'project_id IN (?, ?)', whereArgs: [projectAId, projectBId]);
    await sqldb.delete('areas', where: 'project_id IN (?, ?)', whereArgs: [projectAId, projectBId]);
    await db.deleteProject(projectAId);
    await db.deleteProject(projectBId);
  });

  group('Phase 3D — Multi-Format GIS Export Engine Tests', () {
    test('1. GeoJSON export produces valid RFC 7946 output with all dynamic attributes', () {
      final waypoints = [
        Waypoint(
          id: 101,
          projectId: projectAId,
          name: 'WP Alpha',
          category: 'Boundary',
          latitude: 3.595,
          longitude: 98.672,
          altitude: 45.0,
          createdAt: DateTime.parse('2026-09-30T08:00:00Z'),
          customAttributes: {'soil_type': 'Alluvial', 'ph_level': 6.5},
        ),
      ];

      final markings = [
        FieldMarking(
          id: 201,
          projectId: projectAId,
          title: 'Marking Alpha',
          category: 'Tree',
          latitude: 3.596,
          longitude: 98.673,
          createdAt: DateTime.parse('2026-09-30T08:15:00Z'),
          customAttributes: {'tree_species': 'Elaeis guineensis', 'height_m': 12},
        ),
      ];

      final lines = [
        LineFeature(
          id: 301,
          projectId: projectAId,
          name: 'Main Road',
          category: 'Infrastructure',
          points: const [LatLng(3.595, 98.672), LatLng(3.596, 98.673)],
          lengthMeters: 155.0,
          colorValue: 0xFF2196F3,
          createdAt: DateTime.parse('2026-09-30T08:30:00Z'),
          customAttributes: {'surface': 'Asphalt', 'lanes': 2},
        ),
      ];

      final polygons = [
        PolygonFeature(
          id: 401,
          projectId: projectAId,
          name: 'Block A1',
          category: 'Plantation',
          points: const [
            LatLng(3.595, 98.672),
            LatLng(3.596, 98.672),
            LatLng(3.596, 98.673),
            LatLng(3.595, 98.673),
          ],
          areaSquareMeters: 12000.0,
          perimeterMeters: 440.0,
          fillColorValue: 0x3300E676,
          strokeColorValue: 0xFF00E676,
          createdAt: DateTime.parse('2026-09-30T08:45:00Z'),
          customAttributes: {'crop_year': 2018, 'is_productive': true},
        ),
      ];

      final jsonStr = GisExportService.buildGeoJson(
        waypoints: waypoints,
        fieldMarkings: markings,
        lines: lines,
        polygons: polygons,
        projectName: 'Project 3D Alpha',
      );

      expect(jsonStr, contains('"type": "FeatureCollection"'));
      expect(jsonStr, contains('"soil_type": "Alluvial"'));
      expect(jsonStr, contains('"ph_level": 6.5'));
      expect(jsonStr, contains('"tree_species": "Elaeis guineensis"'));
      expect(jsonStr, contains('"height_m": 12'));
      expect(jsonStr, contains('"surface": "Asphalt"'));
      expect(jsonStr, contains('"lanes": 2'));
      expect(jsonStr, contains('"crop_year": 2018'));
      expect(jsonStr, contains('"is_productive": true'));
    });

    test('2. KML export generates valid XML Placemarks with ExtendedData and Styles', () {
      final waypoints = [
        Waypoint(
          id: 102,
          projectId: projectAId,
          name: 'WP Beta',
          category: 'Tower',
          latitude: 3.597,
          longitude: 98.674,
          createdAt: DateTime.now(),
          customAttributes: {'tower_height': 35},
        ),
      ];

      final polygons = [
        PolygonFeature(
          id: 402,
          projectId: projectAId,
          name: 'Block B2',
          category: 'Plot',
          points: const [
            LatLng(3.590, 98.670),
            LatLng(3.591, 98.670),
            LatLng(3.591, 98.671),
          ],
          areaSquareMeters: 5000.0,
          perimeterMeters: 300.0,
          fillColorValue: 0x4400E676,
          strokeColorValue: 0xFF00E676,
          createdAt: DateTime.now(),
          customAttributes: {'block_id': 'B2-01'},
        ),
      ];

      final kmlStr = GisExportService.buildKml(
        waypoints: waypoints,
        polygons: polygons,
        projectName: 'KML Test',
      );

      expect(kmlStr, contains('<?xml version="1.0" encoding="UTF-8"?>'));
      expect(kmlStr, contains('<kml xmlns="http://www.opengis.net/kml/2.2">'));
      expect(kmlStr, contains('<name>WP Beta</name>'));
      expect(kmlStr, contains('<Data name="tower_height">'));
      expect(kmlStr, contains('<value>35</value>'));
      expect(kmlStr, contains('<Polygon>'));
      expect(kmlStr, contains('<Data name="block_id">'));
    });

    test('3. CSV / GeoCSV export produces tabular headers with WKT and dynamic columns', () {
      final waypoints = [
        Waypoint(
          id: 103,
          projectId: projectAId,
          name: 'P1',
          category: 'Point',
          latitude: 3.590,
          longitude: 98.670,
          createdAt: DateTime.now(),
          customAttributes: {'elevation_m': 50},
        ),
      ];

      final lines = [
        LineFeature(
          id: 303,
          projectId: projectAId,
          name: 'L1',
          category: 'Track',
          points: const [LatLng(3.590, 98.670), LatLng(3.591, 98.671)],
          lengthMeters: 100.0,
          colorValue: 0xFF00E5FF,
          createdAt: DateTime.now(),
          customAttributes: {'condition': 'Good'},
        ),
      ];

      final csvStr = GisExportService.buildCsv(
        waypoints: waypoints,
        lines: lines,
      );

      expect(csvStr, contains('feature_type,id,name,category,description'));
      expect(csvStr, contains('wkt_geometry'));
      expect(csvStr, contains('attr_condition'));
      expect(csvStr, contains('attr_elevation_m'));
      expect(csvStr, contains('POINT(98.67 3.59)'));
      expect(csvStr, contains('LINESTRING(98.67 3.59, 98.671 3.591)'));
    });

    test('4. Full exportProject creates physical file and preserves project isolation', () async {
      final db = TrackDatabase.instance;
      // Insert feature in Project A
      await db.insertWaypoint(Waypoint(
        projectId: projectAId,
        name: 'Project A Only Point',
        category: 'Test',
        latitude: 3.595,
        longitude: 98.672,
        createdAt: DateTime.now(),
        customAttributes: {'secret': 'AlphaSecret'},
      ));

      // Insert feature in Project B
      await db.insertWaypoint(Waypoint(
        projectId: projectBId,
        name: 'Project B Only Point',
        category: 'Test',
        latitude: 3.599,
        longitude: 98.679,
        createdAt: DateTime.now(),
        customAttributes: {'secret': 'BetaSecret'},
      ));

      final service = GisExportService(db);
      final fileA = await service.exportProject(
        projectId: projectAId,
        format: GisExportFormat.geojson,
      );

      expect(fileA.existsSync(), isTrue);
      final contentA = await fileA.readAsString();
      expect(contentA, contains('Project A Only Point'));
      expect(contentA, contains('AlphaSecret'));
      expect(contentA, isNot(contains('Project B Only Point')));
      expect(contentA, isNot(contains('BetaSecret')));
    });

    test('5. Export Selected features creates export file for only chosen items', () async {
      final service = GisExportService(TrackDatabase.instance);

      final selectedWp = PointGisFeature.fromWaypoint(Waypoint(
        id: 777,
        projectId: projectAId,
        name: 'Selected Point',
        category: 'Selected',
        latitude: 3.590,
        longitude: 98.670,
        createdAt: DateTime.now(),
        customAttributes: {'selected_tag': 'YES'},
      ));

      final file = await service.exportFeatures(
        features: [selectedWp],
        projectId: projectAId,
        format: GisExportFormat.geojson,
      );

      expect(file.existsSync(), isTrue);
      final content = await file.readAsString();
      expect(content, contains('Selected Point'));
      expect(content, contains('"selected_tag": "YES"'));
    });
  });

  group('Phase 3D — Imported Feature to Native COPY Conversion Tests', () {
    test('6. Imported polygon conversion creates new native PolygonFeature, computes area, and maps attributes', () async {
      final db = TrackDatabase.instance;
      final service = FeatureConversionService(db);

      final importedItem = MapVectorPolygon(
        centroid: const LatLng(3.591, 98.671),
        polygon: Polygon(
          points: const [
            LatLng(3.590, 98.670),
            LatLng(3.592, 98.670),
            LatLng(3.592, 98.672),
            LatLng(3.590, 98.672),
          ],
        ),
        properties: {
          'BLOCK_NAME': 'Blok Afdeling III',
          'ESTATE': 'Kebun Sei Putih',
          'HECTARES': 4.5,
        },
      );

      final importedFeature = ImportedGisFeature.fromVectorPolygon(
        layerId: 'layer-kml-001',
        projectId: projectAId,
        polygonItem: importedItem,
      );

      final nativePoly = await service.convertToNativePolygon(
        importedFeature: importedFeature,
        projectId: projectAId,
        customName: 'Blok Afdeling III (Native)',
      );

      expect(nativePoly.id, isNotNull);
      expect(nativePoly.name, equals('Blok Afdeling III (Native)'));
      expect(nativePoly.projectId, equals(projectAId));
      expect(nativePoly.areaSquareMeters, greaterThan(1000.0));
      expect(nativePoly.customAttributes['BLOCK_NAME'], equals('Blok Afdeling III'));
      expect(nativePoly.customAttributes['HECTARES'], equals(4.5));

      // Verify stored in database
      final loaded = await db.getAreaById(nativePoly.id!);
      expect(loaded, isNotNull);
      expect(loaded!.name, equals('Blok Afdeling III (Native)'));
      expect(loaded.customAttributes['ESTATE'], equals('Kebun Sei Putih'));
    });

    test('7. Original imported feature remains preserved and untouched after conversion', () async {
      final importedItem = MapVectorPolygon(
        centroid: const LatLng(3.591, 98.671),
        polygon: Polygon(
          points: const [
            LatLng(3.590, 98.670),
            LatLng(3.592, 98.670),
            LatLng(3.592, 98.672),
          ],
        ),
        properties: {'ORIGINAL_KEY': 'ORIGINAL_VALUE'},
      );

      final importedFeature = ImportedGisFeature.fromVectorPolygon(
        layerId: 'layer-kml-002',
        projectId: projectAId,
        polygonItem: importedItem,
      );

      final service = FeatureConversionService(TrackDatabase.instance);
      await service.convertToNativePolygon(
        importedFeature: importedFeature,
        projectId: projectAId,
      );

      // Verify original imported feature is unchanged
      expect(importedFeature.isImported, isTrue);
      expect(importedFeature.customAttributes['ORIGINAL_KEY'], equals('ORIGINAL_VALUE'));
      expect(importedFeature.coordinates.length, equals(3));
    });

    test('8. Native converted polygon is fully editable by GeometryEditorNotifier (Phase 3B integration)', () async {
      final db = TrackDatabase.instance;
      final service = FeatureConversionService(db);

      final importedItem = MapVectorPolygon(
        centroid: const LatLng(3.591, 98.671),
        polygon: Polygon(
          points: const [
            LatLng(3.590, 98.670),
            LatLng(3.592, 98.670),
            LatLng(3.592, 98.672),
          ],
        ),
        properties: {'SOURCE': 'KML'},
      );

      final importedFeature = ImportedGisFeature.fromVectorPolygon(
        layerId: 'layer-kml-003',
        projectId: projectAId,
        polygonItem: importedItem,
      );

      final nativePoly = await service.convertToNativePolygon(
        importedFeature: importedFeature,
        projectId: projectAId,
      );

      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );

      final editorNotifier = container.read(geometryEditorProvider.notifier);
      final canEdit = editorNotifier.startEditingPolygon(nativePoly);
      expect(canEdit, isTrue);

      // Drag vertex
      editorNotifier.startDraggingVertex(1);
      editorNotifier.updateDraggingVertex(const LatLng(3.595, 98.675));
      editorNotifier.finishDraggingVertex();
      expect(editorNotifier.state.canUndo, isTrue);

      // Save geometry
      final saved = await editorNotifier.save();
      expect(saved, isTrue);

      final updatedInDb = await db.getAreaById(nativePoly.id!);
      expect(updatedInDb!.points[1].latitude, equals(3.595));
      expect(updatedInDb.points[1].longitude, equals(98.675));
    });
  });

  group('Phase 3D — Layer Reordering & Z-Index Tests', () {
    test('9. updateLayerZIndexes updates z_index in SQLite and sorts query ascending', () async {
      final db = TrackDatabase.instance;

      final layer1Id = await db.insertImportedLayer(ImportedMapLayer(
        projectId: projectAId,
        name: 'Layer 1 (Bottom)',
        filePath: 'path/1.kml',
        fileType: 'kml',
        createdAt: DateTime.now(),
        zIndex: 0,
      ));

      final layer2Id = await db.insertImportedLayer(ImportedMapLayer(
        projectId: projectAId,
        name: 'Layer 2 (Top)',
        filePath: 'path/2.kml',
        fileType: 'kml',
        createdAt: DateTime.now(),
        zIndex: 1,
      ));

      // Swap z_index
      await db.updateLayerZIndexes({
        layer1Id: 5,
        layer2Id: 2,
      });

      final layers = await db.getImportedLayersByProject(projectAId);
      expect(layers.first.id, equals(layer2Id)); // layer 2 has z_index 2 (lower)
      expect(layers.last.id, equals(layer1Id));  // layer 1 has z_index 5 (higher)
    });

    test('10. ImportedLayersNotifier.reorderLayers persists new ordering', () async {
      final db = TrackDatabase.instance;

      final l1Id = await db.insertImportedLayer(ImportedMapLayer(
        projectId: projectAId,
        name: 'A',
        filePath: 'path/a.kml',
        fileType: 'kml',
        createdAt: DateTime.now(),
        zIndex: 0,
      ));

      final l2Id = await db.insertImportedLayer(ImportedMapLayer(
        projectId: projectAId,
        name: 'B',
        filePath: 'path/b.kml',
        fileType: 'kml',
        createdAt: DateTime.now(),
        zIndex: 1,
      ));

      final notifier = ImportedLayersNotifier(db, projectAId);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await notifier.loadLayers();

      // Move index 0 to index 2
      await notifier.reorderLayers(0, 2);

      final state = notifier.state.valueOrNull ?? [];
      expect(state.first.id, equals(l2Id));
      expect(state.first.zIndex, equals(0));
      expect(state.last.id, equals(l1Id));
      expect(state.last.zIndex, equals(1));
    });

    test('11. Rename imported layer updates name in database and state', () async {
      final db = TrackDatabase.instance;
      final layerId = await db.insertImportedLayer(ImportedMapLayer(
        projectId: projectAId,
        name: 'Original Layer Name',
        filePath: 'path/orig.kml',
        fileType: 'kml',
        createdAt: DateTime.now(),
        zIndex: 0,
      ));

      final notifier = ImportedLayersNotifier(db, projectAId);
      await notifier.loadLayers();

      await notifier.renameLayer(layerId, 'Renamed Layer 2026');

      final updated = await db.getImportedLayerByIdScoped(layerId, projectAId);
      expect(updated!.name, equals('Renamed Layer 2026'));
    });
  });

  group('Phase 3D — Bulk Operations & Project Isolation Tests', () {
    test('12. Bulk delete removes multiple waypoints and markings scoped to project', () async {
      final db = TrackDatabase.instance;

      final w1 = await db.insertWaypoint(Waypoint(
        projectId: projectAId,
        name: 'Bulk W1',
        category: 'Test',
        latitude: 3.590,
        longitude: 98.670,
        createdAt: DateTime.now(),
      ));

      final w2 = await db.insertWaypoint(Waypoint(
        projectId: projectAId,
        name: 'Bulk W2',
        category: 'Test',
        latitude: 3.591,
        longitude: 98.671,
        createdAt: DateTime.now(),
      ));

      final w3OtherProj = await db.insertWaypoint(Waypoint(
        projectId: projectBId,
        name: 'Project B Point',
        category: 'Test',
        latitude: 3.592,
        longitude: 98.672,
        createdAt: DateTime.now(),
      ));

      // Bulk delete w1 and w2 under project A
      final deletedCount = await db.bulkDeleteWaypoints([w1, w2, w3OtherProj], projectAId);
      expect(deletedCount, equals(2)); // Only w1 and w2 deleted because w3 belongs to project B

      final remainingA = await db.getWaypointsByProject(projectAId);
      expect(remainingA.any((w) => w.id == w1 || w.id == w2), isFalse);

      final remainingB = await db.getWaypointsByProject(projectBId);
      expect(remainingB.any((w) => w.id == w3OtherProj), isTrue);
    });

    test('13. Bulk delete lines and areas removes all specified IDs scoped to project', () async {
      final db = TrackDatabase.instance;

      final lineId = await db.insertLine(LineFeature(
        projectId: projectAId,
        name: 'Bulk Line',
        category: 'Test',
        points: const [LatLng(3.590, 98.670), LatLng(3.591, 98.671)],
        lengthMeters: 100.0,
        colorValue: 0xFF2196F3,
        createdAt: DateTime.now(),
      ));

      final areaId = await db.insertArea(PolygonFeature(
        projectId: projectAId,
        name: 'Bulk Area',
        category: 'Test',
        points: const [LatLng(3.590, 98.670), LatLng(3.591, 98.670), LatLng(3.591, 98.671)],
        areaSquareMeters: 500.0,
        perimeterMeters: 100.0,
        fillColorValue: 0x3300E676,
        strokeColorValue: 0xFF00E676,
        createdAt: DateTime.now(),
      ));

      await db.bulkDeleteLines([lineId], projectAId);
      await db.bulkDeleteAreas([areaId], projectAId);

      final remainingLines = await db.getLinesByProject(projectAId);
      final remainingAreas = await db.getAreasByProject(projectAId);

      expect(remainingLines.any((l) => l.id == lineId), isFalse);
      expect(remainingAreas.any((a) => a.id == areaId), isFalse);
    });

    test('14. KMZ export packages doc.kml and attaches original photos inside zip archive', () async {
      final db = TrackDatabase.instance;
      // Create temp image file
      final tempDir = Directory.systemTemp;
      final dummyPhoto = File('${tempDir.path}/test_kmz_photo.jpg');
      await dummyPhoto.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46]);

      final markingId = await db.insertFieldMarking(FieldMarking(
        projectId: projectAId,
        title: 'KMZ Tree Marker',
        category: 'Tree',
        latitude: 3.595,
        longitude: 98.672,
        createdAt: DateTime.now(),
      ));

      await db.insertFieldMarkingPhoto(FieldMarkingPhoto(
        markingId: markingId,
        filePath: dummyPhoto.path,
        createdAt: DateTime.now(),
        latitude: 3.595,
        longitude: 98.672,
      ));

      final service = GisExportService(db);
      final kmzFile = await service.exportProject(
        projectId: projectAId,
        format: GisExportFormat.kmz,
      );

      expect(kmzFile.existsSync(), isTrue);
      final bytes = await kmzFile.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);

      // Verify doc.kml exists in KMZ archive
      final docKml = archive.findFile('doc.kml');
      expect(docKml, isNotNull);
      final docContent = String.fromCharCodes(docKml!.content as List<int>);
      expect(docContent, contains('KMZ Tree Marker'));
      expect(docContent, contains('<img src="images/'));

      // Verify photo is packaged in archive
      final photoInZip = archive.files.any((f) => f.name.startsWith('images/'));
      expect(photoInZip, isTrue);

      // Clean up
      try {
        dummyPhoto.deleteSync();
        kmzFile.deleteSync();
      } catch (_) {}
    });

    test('15. Imported line conversion creates new native LineFeature with mapped coordinates and attributes', () async {
      final db = TrackDatabase.instance;
      final service = FeatureConversionService(db);

      final importedPolyItem = MapVectorPolygon(
        centroid: const LatLng(3.591, 98.671),
        polygon: Polygon(
          points: const [
            LatLng(3.590, 98.670),
            LatLng(3.591, 98.671),
            LatLng(3.592, 98.673),
          ],
        ),
        properties: {
          'ROAD_TYPE': 'Primary',
          'SURFACE': 'Gravel',
        },
      );

      final importedFeature = ImportedGisFeature.fromVectorPolygon(
        layerId: 'layer-line-001',
        projectId: projectAId,
        polygonItem: importedPolyItem,
      );

      final nativeLine = await service.convertToNativeLine(
        importedFeature: importedFeature,
        projectId: projectAId,
        customName: 'Jalan Produksi A (Native)',
      );

      expect(nativeLine.id, isNotNull);
      expect(nativeLine.name, equals('Jalan Produksi A (Native)'));
      expect(nativeLine.projectId, equals(projectAId));
      expect(nativeLine.lengthMeters, greaterThan(100.0));
      expect(nativeLine.customAttributes['ROAD_TYPE'], equals('Primary'));
      expect(nativeLine.customAttributes['SURFACE'], equals('Gravel'));

      final loaded = await db.getLineById(nativeLine.id!);
      expect(loaded, isNotNull);
      expect(loaded!.name, equals('Jalan Produksi A (Native)'));
    });

    test('16. setAllLayersVisibility toggles all layers for active project in database and state', () async {
      final db = TrackDatabase.instance;

      final l1 = await db.insertImportedLayer(ImportedMapLayer(
        projectId: projectAId,
        name: 'L1',
        filePath: 'path/1.kml',
        fileType: 'kml',
        isVisible: true,
        createdAt: DateTime.now(),
      ));

      final l2 = await db.insertImportedLayer(ImportedMapLayer(
        projectId: projectAId,
        name: 'L2',
        filePath: 'path/2.kml',
        fileType: 'kml',
        isVisible: true,
        createdAt: DateTime.now(),
      ));

      final notifier = ImportedLayersNotifier(db, projectAId);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await notifier.loadLayers();

      // Hide all
      await notifier.setAllLayersVisibility(false);
      final hidden1 = await db.getImportedLayerByIdScoped(l1, projectAId);
      final hidden2 = await db.getImportedLayerByIdScoped(l2, projectAId);
      expect(hidden1!.isVisible, isFalse);
      expect(hidden2!.isVisible, isFalse);

      // Show all
      await notifier.setAllLayersVisibility(true);
      final shown1 = await db.getImportedLayerByIdScoped(l1, projectAId);
      final shown2 = await db.getImportedLayerByIdScoped(l2, projectAId);
      expect(shown1!.isVisible, isTrue);
      expect(shown2!.isVisible, isTrue);
    });
  });
}
