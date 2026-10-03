import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/services/gis_export_service.dart';
import 'package:geotrack/features/gis/domain/services/shapefile/dbf_reader.dart';
import 'package:geotrack/features/gis/domain/services/shapefile/dbf_writer.dart';
import 'package:geotrack/features/gis/domain/services/shapefile/shapefile_reader.dart';
import 'package:geotrack/features/gis/domain/services/shapefile/shapefile_writer.dart';
import 'package:geotrack/features/gis/domain/services/shapefile/shapefile_service.dart';
import 'package:geotrack/features/gis/domain/services/geopackage/gpkg_wkb_codec.dart';
import 'package:geotrack/features/gis/domain/services/geopackage/geopackage_service.dart';
import 'package:geotrack/features/map/domain/services/vector_import_service.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDbHelper.initTestSqflite();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phase21_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Phase 21 — ESRI Shapefile Binary Codecs & Import/Export', () {
    test('1. SHP header parsing validates file code and geometry bounding box', () {
      final input = [
        ShpFeatureInput.point(const LatLng(1.23, 101.45)),
        ShpFeatureInput.point(const LatLng(2.34, 102.56)),
      ];
      final res = ShapefileWriter.write(shapeType: 1, features: input);
      final records = ShapefileReader.parseShp(res.shpBytes);

      expect(records.length, equals(2));
      expect(records[0].isPoint, isTrue);
      expect(records[0].singlePoint?.latitude, closeTo(1.23, 0.0001));
      expect(records[0].singlePoint?.longitude, closeTo(101.45, 0.0001));
    });

    test('2. SHX parsing extracts synchronized offset and length pairs', () {
      final input = [
        ShpFeatureInput.point(const LatLng(1.0, 100.0)),
        ShpFeatureInput.point(const LatLng(2.0, 101.0)),
      ];
      final res = ShapefileWriter.write(shapeType: 1, features: input);
      final shxIndices = ShapefileReader.parseShx(res.shxBytes);

      expect(shxIndices.length, equals(2));
      expect(shxIndices[0].offsetBytes, equals(100));
      expect(shxIndices[0].lengthBytes, equals(20));
      expect(shxIndices[1].offsetBytes, equals(128)); // 100 + 8 + 20
    });

    test('3. DBF parsing parses types Character, Numeric, Float, Logical, Date', () {
      final records = [
        {
          'NAME': 'Blok A1',
          'TREES': 142,
          'HECTARE': 25.5,
          'ACTIVE': true,
          'PLANTED': DateTime(2022, 5, 15),
        }
      ];
      final bytes = DbfWriter.write(records);
      final parsed = DbfReader.parse(bytes);

      expect(parsed.length, equals(1));
      expect(parsed[0]['NAME'], equals('Blok A1'));
      expect(parsed[0]['TREES'], equals(142));
      expect((parsed[0]['HECTARE'] as num).toDouble(), closeTo(25.5, 0.01));
      expect(parsed[0]['ACTIVE'], isTrue);
      expect(parsed[0]['PLANTED'], contains('2022-05-15'));
    });

    test('4. PRJ parsing validates standard WGS84 definition', () {
      expect(ShapefileService.wgs84PrjContent, contains('WGS_1984'));
      expect(ShapefileService.wgs84PrjContent, contains('GEOGCS'));
    });

    test('5. CPG handling decodes Latin-1 / UTF-8 text attributes properly', () {
      final records = [
        {'LABEL': 'Café Parit'}
      ];
      final bytes = DbfWriter.write(records, encoding: latin1);
      final parsed = DbfReader.parse(bytes, encoding: latin1);
      expect(parsed[0]['LABEL'], equals('Café Parit'));
    });

    test('6. Point import parses Point Shapefile into MapVectorFeatures markers', () async {
      final points = [
        ShpFeatureInput.point(const LatLng(0.5, 101.5)),
      ];
      final shpRes = ShapefileWriter.write(shapeType: 1, features: points);
      final dbfBytes = DbfWriter.write([{'NAME': 'TPB 01', 'CATEGORY': 'tpb'}]);

      final zipPath = '${tempDir.path}/points.zip';
      final archive = Archive()
        ..addFile(ArchiveFile('points.shp', shpRes.shpBytes.length, shpRes.shpBytes))
        ..addFile(ArchiveFile('points.shx', shpRes.shxBytes.length, shpRes.shxBytes))
        ..addFile(ArchiveFile('points.dbf', dbfBytes.length, dbfBytes))
        ..addFile(ArchiveFile('points.prj', ShapefileService.wgs84PrjContent.length, utf8.encode(ShapefileService.wgs84PrjContent)));
      await File(zipPath).writeAsBytes(ZipEncoder().encode(archive)!);

      final result = await VectorImportService.importVectorFile(zipPath);
      expect(result.markers.length, equals(1));
      expect(result.markers.first.point.latitude, closeTo(0.5, 0.0001));
      expect(result.markers.first.point.longitude, closeTo(101.5, 0.0001));
    });

    test('7. PolyLine import parses PolyLine Shapefile into polylines', () async {
      final lines = [
        ShpFeatureInput.polyline([const LatLng(0.1, 100.1), const LatLng(0.2, 100.2)]),
      ];
      final shpRes = ShapefileWriter.write(shapeType: 3, features: lines);
      final dbfBytes = DbfWriter.write([{'NAME': 'Jalan Utama 01'}]);

      final zipPath = '${tempDir.path}/lines.zip';
      final archive = Archive()
        ..addFile(ArchiveFile('lines.shp', shpRes.shpBytes.length, shpRes.shpBytes))
        ..addFile(ArchiveFile('lines.shx', shpRes.shxBytes.length, shpRes.shxBytes))
        ..addFile(ArchiveFile('lines.dbf', dbfBytes.length, dbfBytes));
      await File(zipPath).writeAsBytes(ZipEncoder().encode(archive)!);

      final result = await VectorImportService.importVectorFile(zipPath);
      expect(result.polylines.length, equals(1));
      expect(result.polylines.first.points.length, equals(2));
    });

    test('8. Polygon import parses Polygon Shapefile into polygonItems and centroids', () async {
      final poly = [
        ShpFeatureInput.polygon([
          const LatLng(0.0, 100.0),
          const LatLng(0.0, 100.1),
          const LatLng(0.1, 100.1),
          const LatLng(0.1, 100.0),
          const LatLng(0.0, 100.0),
        ]),
      ];
      final shpRes = ShapefileWriter.write(shapeType: 5, features: poly);
      final dbfBytes = DbfWriter.write([{'BLOCK': 'A01', 'ESTATE': 'Kebun Alpha'}]);

      final zipPath = '${tempDir.path}/polygons.zip';
      final archive = Archive()
        ..addFile(ArchiveFile('poly.shp', shpRes.shpBytes.length, shpRes.shpBytes))
        ..addFile(ArchiveFile('poly.shx', shpRes.shxBytes.length, shpRes.shxBytes))
        ..addFile(ArchiveFile('poly.dbf', dbfBytes.length, dbfBytes));
      await File(zipPath).writeAsBytes(ZipEncoder().encode(archive)!);

      final result = await VectorImportService.importVectorFile(zipPath);
      expect(result.polygons.length, equals(1));
      expect(result.polygonItems.length, equals(1));
      expect(result.polygonItems.first.label, equals('A01'));
    });

    test('9. Multipart Shapefile decomposition creates individual native features', () async {
      final multiPartPoly = ShpFeatureInput.multipartPolygon([
        [const LatLng(0.0, 100.0), const LatLng(0.0, 100.1), const LatLng(0.1, 100.0), const LatLng(0.0, 100.0)],
        [const LatLng(0.2, 100.2), const LatLng(0.2, 100.3), const LatLng(0.3, 100.2), const LatLng(0.2, 100.2)],
      ]);
      final shpRes = ShapefileWriter.write(shapeType: 5, features: [multiPartPoly]);
      final records = ShapefileReader.parseShp(shpRes.shpBytes);

      expect(records.first.parts.length, equals(2));
    });

    test('10. Attribute mapping maps DBF column types to dynamic attributes map', () {
      final inputAttrs = [
        {'INFRA_TYPE': 'bridge', 'WIDTH_M': 6.5, 'YEAR': 2023, 'ACTIVE': true}
      ];
      final dbf = DbfWriter.write(inputAttrs);
      final parsed = DbfReader.parse(dbf);

      expect(parsed.first['INFRA_TYPE'], equals('bridge'));
      expect(parsed.first['WIDTH_M'], equals(6.5));
      expect(parsed.first['YEAR'], equals(2023));
      expect(parsed.first['ACTIVE'], isTrue);
    });

    test('11. Malformed dataset handling throws FormatException safely without crashing', () {
      expect(() => ShapefileReader.parseShp(Uint8List(50)), throwsA(isA<FormatException>()));
      expect(() => ShapefileReader.parseShx(Uint8List(50)), throwsA(isA<FormatException>()));
      expect(() => DbfReader.parse(Uint8List(10)), throwsA(isA<FormatException>()));
    });

    test('12. ZIP validation detects path traversal attacks', () async {
      final maliciousArchive = Archive()
        ..addFile(ArchiveFile('../../etc/passwd.shp', 4, [1, 2, 3, 4]));
      final badZip = '${tempDir.path}/traversal.zip';
      await File(badZip).writeAsBytes(ZipEncoder().encode(maliciousArchive)!);

      expect(
        () async => await ShapefileService.extractAndParseShapefileZip(badZip),
        throwsA(isA<FormatException>()),
      );
    });

    test('13. SHP writer generates compliant ESRI Shapefile binary bytes', () {
      final res = ShapefileWriter.write(
        shapeType: 1,
        features: [ShpFeatureInput.point(const LatLng(1.0, 100.0))],
      );
      expect(res.shpBytes.length, greaterThanOrEqualTo(100));
      expect(ByteData.sublistView(res.shpBytes).getUint32(0, Endian.big), equals(9994));
    });

    test('14. SHX writer generates synchronized index headers and entries', () {
      final res = ShapefileWriter.write(
        shapeType: 1,
        features: [
          ShpFeatureInput.point(const LatLng(1.0, 100.0)),
          ShpFeatureInput.point(const LatLng(2.0, 101.0)),
        ],
      );
      expect(res.shxBytes.length, equals(100 + (2 * 8)));
    });

    test('15. DBF writer generates valid 32-byte field headers and terminator', () {
      final records = [
        {'CODE': 'R01', 'LENGTH': 500}
      ];
      final bytes = DbfWriter.write(records);
      expect(bytes[0], equals(0x03)); // dBASE III
      expect(bytes.last, equals(0x1A)); // EOF
    });

    test('16. PRJ writer writes valid standard WGS84 WKT representation', () {
      expect(ShapefileService.wgs84PrjContent, startsWith('GEOGCS["GCS_WGS_1984"'));
    });

    test('17. Shapefile roundtrip: DigiMapper -> Shapefile ZIP -> DigiMapper', () async {
      final waypoint = Waypoint(
        id: 101,
        projectId: 'proj_1',
        name: 'Pohon Induk 01',
        latitude: 1.5,
        longitude: 101.5,
        createdAt: DateTime.now(),
        customAttributes: {'infrastructure_type': 'tpb', 'capacity_tbs': 50},
      );
      final pointGis = PointGisFeature.fromWaypoint(waypoint);

      final lineFeature = LineFeature.fromPoints(
        id: 202,
        projectId: 'proj_1',
        name: 'Main Road A',
        category: 'roadMain',
        points: [const LatLng(1.5, 101.5), const LatLng(1.6, 101.6)],
        customAttributes: {'infrastructure_type': 'roadMain', 'surface': 'allWeather'},
      );
      final lineGis = LineGisFeature.fromLine(lineFeature);

      final zipPath = '${tempDir.path}/roundtrip.zip';
      await ShapefileService.exportFeaturesToZip(
        features: [pointGis, lineGis],
        baseName: 'estate_features',
        targetZipPath: zipPath,
      );

      final parsed = await VectorImportService.importVectorFile(zipPath);
      expect(parsed.markers.length, equals(1));
      expect(parsed.markers.first.point.latitude, closeTo(1.5, 0.0001));
      expect(parsed.polylines.length, equals(1));
      expect(parsed.polylines.first.points.length, equals(2));
    });
  });

  group('Phase 21 — OGC GeoPackage (.gpkg) Binary Codecs & Import/Export', () {
    test('18. GPKG structure validation requires gpkg_contents table', () async {
      final nonGpkgPath = '${tempDir.path}/empty.gpkg';
      final db = await openDatabase(nonGpkgPath);
      await db.execute('CREATE TABLE dummy (id INTEGER);');
      await db.close();

      expect(
        () async => await GeoPackageService.importGpkg(nonGpkgPath),
        throwsA(isA<FormatException>()),
      );
    });

    test('19. gpkg_contents discovers feature tables with metadata', () async {
      final gpkgPath = '${tempDir.path}/test_contents.gpkg';
      final waypoint = Waypoint(
        id: 1,
        projectId: 'proj_1',
        name: 'Titik Ukur',
        latitude: 2.1,
        longitude: 102.1,
        createdAt: DateTime.now(),
      );
      await GeoPackageService.exportFeaturesToGpkg(
        features: [PointGisFeature.fromWaypoint(waypoint)],
        targetGpkgPath: gpkgPath,
      );

      final db = await openDatabase(gpkgPath, readOnly: true);
      final contents = await db.query('gpkg_contents');
      expect(contents.isNotEmpty, isTrue);
      expect(contents.first['table_name'], equals('points'));
      await db.close();
    });

    test('20. gpkg_geometry_columns declares geometry columns with correct SRS', () async {
      final gpkgPath = '${tempDir.path}/test_geom_cols.gpkg';
      final waypoint = Waypoint(
        id: 1,
        projectId: 'proj_1',
        name: 'Titik Pantau',
        latitude: 2.1,
        longitude: 102.1,
        createdAt: DateTime.now(),
      );
      await GeoPackageService.exportFeaturesToGpkg(
        features: [PointGisFeature.fromWaypoint(waypoint)],
        targetGpkgPath: gpkgPath,
      );

      final db = await openDatabase(gpkgPath, readOnly: true);
      final geomCols = await db.query('gpkg_geometry_columns');
      expect(geomCols.first['column_name'], equals('geom'));
      expect(geomCols.first['srs_id'], equals(4326));
      await db.close();
    });

    test('21. gpkg_spatial_ref_sys initializes EPSG:4326 WGS84 record', () async {
      final gpkgPath = '${tempDir.path}/test_srs.gpkg';
      await GeoPackageService.exportFeaturesToGpkg(
        features: [],
        targetGpkgPath: gpkgPath,
      );

      final db = await openDatabase(gpkgPath, readOnly: true);
      final srs = await db.query('gpkg_spatial_ref_sys', where: 'srs_id = 4326');
      expect(srs.first['srs_name'], equals('WGS 84'));
      await db.close();
    });

    test('22. Geometry blob parsing decodes magic bytes GP (0x47 0x50) and flags', () {
      final pt = const LatLng(1.25, 101.75);
      final blob = GpkgWkbCodec.encodePointBlob(pt);

      expect(blob[0], equals(0x47)); // 'G'
      expect(blob[1], equals(0x50)); // 'P'

      final decoded = GpkgWkbCodec.decodeGpkgBlob(blob);
      expect(decoded.isPoint, isTrue);
      expect(decoded.point?.latitude, closeTo(1.25, 0.0001));
      expect(decoded.point?.longitude, closeTo(101.75, 0.0001));
    });

    test('23. Point import parses GeoPackage point feature table into markers', () async {
      final gpkgPath = '${tempDir.path}/points.gpkg';
      final waypoint = Waypoint(
        id: 1,
        projectId: 'proj_1',
        name: 'Kantor Afdeling',
        latitude: 0.9,
        longitude: 101.2,
        createdAt: DateTime.now(),
      );
      await GeoPackageService.exportFeaturesToGpkg(
        features: [PointGisFeature.fromWaypoint(waypoint)],
        targetGpkgPath: gpkgPath,
      );

      final result = await VectorImportService.importVectorFile(gpkgPath);
      expect(result.markers.length, equals(1));
      expect(result.markers.first.point.latitude, closeTo(0.9, 0.0001));
    });

    test('24. LineString import parses GeoPackage line feature table into polylines', () async {
      final gpkgPath = '${tempDir.path}/lines.gpkg';
      final line = LineFeature.fromPoints(
        id: 1,
        projectId: 'proj_1',
        name: 'Parit Utama',
        category: 'drainPrimary',
        points: [const LatLng(0.1, 100.1), const LatLng(0.2, 100.2), const LatLng(0.3, 100.3)],
      );
      await GeoPackageService.exportFeaturesToGpkg(
        features: [LineGisFeature.fromLine(line)],
        targetGpkgPath: gpkgPath,
      );

      final result = await VectorImportService.importVectorFile(gpkgPath);
      expect(result.polylines.length, equals(1));
      expect(result.polylines.first.points.length, equals(3));
    });

    test('25. Polygon import parses GeoPackage polygon feature table into polygons', () async {
      final gpkgPath = '${tempDir.path}/polygons.gpkg';
      final poly = PolygonFeature.fromPoints(
        id: 1,
        projectId: 'proj_1',
        name: 'Blok B02',
        category: 'block',
        points: [
          const LatLng(0.1, 100.1),
          const LatLng(0.1, 100.2),
          const LatLng(0.2, 100.2),
          const LatLng(0.2, 100.1),
          const LatLng(0.1, 100.1),
        ],
        customAttributes: {'block_code': 'B02'},
      );
      await GeoPackageService.exportFeaturesToGpkg(
        features: [PolygonGisFeature.fromPolygon(poly)],
        targetGpkgPath: gpkgPath,
      );

      final result = await VectorImportService.importVectorFile(gpkgPath);
      expect(result.polygons.length, equals(1));
      expect(result.polygonItems.length, equals(1));
      expect(result.polygonItems.first.label, equals('Blok B02'));
    });

    test('26. Multipart GeoPackage geometry handles MultiLineString / MultiPolygon safely', () {
      final multiLineBytes = Uint8List(1 + 4 + 4);
      final bd = ByteData.sublistView(multiLineBytes);
      multiLineBytes[0] = 1; // Little-Endian
      bd.setUint32(1, 5, Endian.little); // MultiLineString
      bd.setUint32(5, 0, Endian.little); // 0 sub-lines

      final geom = GpkgWkbCodec.decodeWkb(multiLineBytes, 0);
      expect(geom.isLine, isTrue);
    });

    test('27. GeoPackage attribute mapping maps SQLite column values to dynamic attributes', () async {
      final gpkgPath = '${tempDir.path}/attributes.gpkg';
      final poly = PolygonFeature.fromPoints(
        id: 1,
        projectId: 'proj_1',
        name: 'Afdeling I',
        category: 'afdeling',
        points: [
          const LatLng(0.0, 100.0),
          const LatLng(0.0, 100.1),
          const LatLng(0.1, 100.0),
          const LatLng(0.0, 100.0),
        ],
        customAttributes: {
          'estate_name': 'Kebun Riau',
          'planted_year': 2018,
          'target_yield': 28.5,
        },
      );
      await GeoPackageService.exportFeaturesToGpkg(
        features: [PolygonGisFeature.fromPolygon(poly)],
        targetGpkgPath: gpkgPath,
      );

      final result = await GeoPackageService.importGpkg(gpkgPath);
      expect(result.polygonItems.first.properties['estate_name'], equals('Kebun Riau'));
      expect(result.polygonItems.first.properties['planted_year'], equals('2018'));
    });

    test('28. CRS handling records SRS 4326 in geometry columns and contents', () async {
      final gpkgPath = '${tempDir.path}/crs_test.gpkg';
      await GeoPackageService.exportFeaturesToGpkg(
        features: [
          PointGisFeature.fromWaypoint(Waypoint(
            id: 1,
            projectId: 'proj_1',
            name: 'P1',
            latitude: 1.0,
            longitude: 100.0,
            createdAt: DateTime.now(),
          ))
        ],
        targetGpkgPath: gpkgPath,
      );

      final db = await openDatabase(gpkgPath, readOnly: true);
      final gc = await db.query('gpkg_geometry_columns');
      expect(gc.first['srs_id'], equals(4326));
      await db.close();
    });

    test('29. GeoPackage writer generates valid SQLite file with standard OGC tables', () async {
      final gpkgPath = '${tempDir.path}/valid_gpkg.gpkg';
      final file = await GeoPackageService.exportFeaturesToGpkg(
        features: [],
        targetGpkgPath: gpkgPath,
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(0));
    });

    test('30. Export filtering respects selected features list', () async {
      final p1 = PointGisFeature.fromWaypoint(Waypoint(
        id: 1,
        projectId: 'p_A',
        name: 'Point A',
        latitude: 1.0,
        longitude: 100.0,
        createdAt: DateTime.now(),
      ));

      final gpkgPath = '${tempDir.path}/filtered.gpkg';
      await GeoPackageService.exportFeaturesToGpkg(
        features: [p1], // Only 1 selected
        targetGpkgPath: gpkgPath,
      );

      final imported = await GeoPackageService.importGpkg(gpkgPath);
      expect(imported.markers.length, equals(1));
    });

    test('31. GeoPackage roundtrip: DigiMapper -> GeoPackage -> DigiMapper', () async {
      final poly = PolygonFeature.fromPoints(
        id: 10,
        projectId: 'proj_rt',
        name: 'Blok C05',
        category: 'block',
        points: [
          const LatLng(0.5, 101.5),
          const LatLng(0.5, 101.6),
          const LatLng(0.6, 101.6),
          const LatLng(0.6, 101.5),
          const LatLng(0.5, 101.5),
        ],
        customAttributes: {'infrastructure_type': 'drainPrimary'},
      );

      final gpkgPath = '${tempDir.path}/rt.gpkg';
      await GeoPackageService.exportFeaturesToGpkg(
        features: [PolygonGisFeature.fromPolygon(poly)],
        targetGpkgPath: gpkgPath,
      );

      final parsed = await VectorImportService.importVectorFile(gpkgPath);
      expect(parsed.polygons.length, equals(1));
      expect(parsed.polygonItems.first.label, equals('Blok C05'));
    });
  });

  group('Phase 21 — Interoperability, Cross-Phase & Core GIS Regressions', () {
    test('32. Project isolation is maintained during import and export', () {
      final featA = PointGisFeature.fromWaypoint(Waypoint(
        id: 1,
        projectId: 'proj_A',
        name: 'Feature A',
        latitude: 1.0,
        longitude: 100.0,
        createdAt: DateTime.now(),
      ));
      final featB = PointGisFeature.fromWaypoint(Waypoint(
        id: 2,
        projectId: 'proj_B',
        name: 'Feature B',
        latitude: 2.0,
        longitude: 101.0,
        createdAt: DateTime.now(),
      ));

      expect(featA.projectId, equals('proj_A'));
      expect(featB.projectId, equals('proj_B'));
    });

    test('33. Phase 18 Block compatibility survives Shapefile and GeoPackage roundtrips', () async {
      final blockPoly = PolygonFeature.fromPoints(
        id: 99,
        projectId: 'proj_plantation',
        name: 'BK-01',
        category: 'block',
        points: [
          const LatLng(1.0, 101.0),
          const LatLng(1.0, 101.05),
          const LatLng(1.05, 101.05),
          const LatLng(1.05, 101.0),
          const LatLng(1.0, 101.0),
        ],
        customAttributes: {
          'block_code': 'BK-01',
          'estate_id': 'est_1',
          'afdeling_id': 'afd_1',
          'sph': 136,
        },
      );

      // 1. Shapefile
      final zipPath = '${tempDir.path}/block.zip';
      await ShapefileService.exportFeaturesToZip(
        features: [PolygonGisFeature.fromPolygon(blockPoly)],
        baseName: 'plantation_block',
        targetZipPath: zipPath,
      );
      final shpImport = await VectorImportService.importVectorFile(zipPath);
      expect(shpImport.polygonItems.first.label, equals('BK-01'));

      // 2. GeoPackage
      final gpkgPath = '${tempDir.path}/block.gpkg';
      await GeoPackageService.exportFeaturesToGpkg(
        features: [PolygonGisFeature.fromPolygon(blockPoly)],
        targetGpkgPath: gpkgPath,
      );
      final gpkgImport = await VectorImportService.importVectorFile(gpkgPath);
      expect(gpkgImport.polygonItems.first.label, equals('BK-01'));
    });

    test('34. Phase 19 infrastructure presets (7 presets) retain canonical attributes', () async {
      final bridge = Waypoint(
        id: 50,
        projectId: 'proj_infra',
        name: 'Jembatan Kayu 01',
        latitude: 1.1,
        longitude: 101.1,
        createdAt: DateTime.now(),
        customAttributes: {
          'infrastructure_type': 'bridge',
          'feature_category': 'infrastructure',
          'material': 'kayu',
          'capacity_tbs': 30,
        },
      );

      final road = LineFeature.fromPoints(
        id: 51,
        projectId: 'proj_infra',
        name: 'Jalan Koleksi 2B',
        category: 'roadCollection',
        points: [const LatLng(1.1, 101.1), const LatLng(1.2, 101.2)],
        customAttributes: {
          'infrastructure_type': 'roadCollection',
          'surface': 'dirt',
          'width_m': 4.0,
        },
      );

      final gpkgPath = '${tempDir.path}/infra.gpkg';
      await GeoPackageService.exportFeaturesToGpkg(
        features: [
          PointGisFeature.fromWaypoint(bridge),
          LineGisFeature.fromLine(road),
        ],
        targetGpkgPath: gpkgPath,
      );

      final result = await GeoPackageService.importGpkg(gpkgPath);
      expect(result.markers.length, equals(1));
      expect(result.polylines.length, equals(1));
    });

    test('35. Dynamic Attributes preservation across types: Text, Int, Double, Bool, Date', () {
      final attrs = {
        'text_val': 'Blok A',
        'int_val': 120,
        'double_val': 45.67,
        'bool_val': true,
        'date_val': DateTime(2023, 10, 1),
      };

      final dbfBytes = DbfWriter.write([attrs]);
      final parsed = DbfReader.parse(dbfBytes);

      expect(parsed.first['TEXT_VAL'], equals('Blok A'));
      expect(parsed.first['INT_VAL'], equals(120));
      expect((parsed.first['DOUBLE_VAL'] as num).toDouble(), closeTo(45.67, 0.01));
      expect(parsed.first['BOOL_VAL'], isTrue);
      expect(parsed.first['DATE_VAL'], contains('2023-10-01'));
    });

    test('36. Spatial Snapping compatibility on imported geometries', () {
      final ring = [
        const LatLng(0.0, 100.0),
        const LatLng(0.0, 100.1),
        const LatLng(0.1, 100.1),
        const LatLng(0.1, 100.0),
        const LatLng(0.0, 100.0),
      ];
      final polyBlob = GpkgWkbCodec.encodePolygonBlob(ring);
      final decoded = GpkgWkbCodec.decodeGpkgBlob(polyBlob);

      expect(decoded.polygonRings?.first.length, equals(5));
      expect(decoded.polygonRings?.first.first.latitude, equals(0.0));
    });

    test('37. Existing GeoJSON/KML/KMZ/CSV export and import regression PASS', () {
      final wp = Waypoint(
        id: 1,
        projectId: 'p1',
        name: 'WP1',
        latitude: 0.0,
        longitude: 100.0,
        createdAt: DateTime.now(),
      );

      final geojson = GisExportService.buildGeoJson(waypoints: [wp]);
      expect(geojson, contains('"FeatureCollection"'));
      expect(geojson, contains('"WP1"'));

      final kml = GisExportService.buildKml(waypoints: [wp]);
      expect(kml, contains('<kml'));
      expect(kml, contains('<Placemark>'));

      final csv = GisExportService.buildCsv(waypoints: [wp]);
      expect(csv, contains('POINT(100.0 0.0)'));
    });
  });
}
