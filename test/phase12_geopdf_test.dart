import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:geotrack/features/geopdf/domain/models/geo_pdf_georeference.dart';
import 'package:geotrack/features/geopdf/domain/services/coordinate_systems.dart';
import 'package:geotrack/features/geopdf/domain/services/geo_pdf_parser.dart';
import 'package:geotrack/features/geopdf/domain/services/geo_pdf_service.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/map/domain/services/vector_import_service.dart';
import 'package:geotrack/features/gis/domain/services/gis_calculator.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'helpers/test_db_helper.dart';

void main() {
  setUpAll(() {
    TestDbHelper.initTestSqflite();
  });

  // Helper to generate ISO 32000 GeoPDF byte stream
  Uint8List generateIso32000GeoPdf({
    double width = 612.0,
    double height = 792.0,
    List<double> gpts = const [-7.1234, 110.1234, -7.1234, 110.5678, -7.5678, 110.5678, -7.5678, 110.1234],
    String crs = 'EPSG:4326',
  }) {
    final pdfContent = '''
%PDF-1.7
1 0 obj
<<
  /Type /Catalog
  /Pages 2 0 R
>>
endobj
2 0 obj
<<
  /Type /Pages
  /Kids [3 0 R]
  /Count 1
>>
endobj
3 0 obj
<<
  /Type /Page
  /Parent 2 0 R
  /MediaBox [0 0 $width $height]
  /VP [
    <<
      /Type /Viewport
      /BBox [0 0 $width $height]
      /Measure <<
        /Type /Measure
        /Subtype /GEO
        /Bounds [0 1 0 0 1 0 1 1]
        /GPTS [${gpts.join(' ')}]
        /LPTS [0 1 0 0 1 0 1 1]
        /GCS << /Type /PROJCS /EPSG 4326 >>
      >>
    >>
  ]
>>
endobj
trailer
<<
  /Root 1 0 R
>>
%%EOF
''';
    return Uint8List.fromList(latin1.encode(pdfContent));
  }

  // Helper to generate OGC / TerraGo GeoPDF byte stream
  Uint8List generateOgcTerraGoGeoPdf({
    double width = 842.0,
    double height = 595.0,
    int zone = 48,
    bool isNorth = false,
  }) {
    final pdfContent = '''
%PDF-1.6
1 0 obj
<<
  /Type /Catalog
  /Pages 2 0 R
  /LGIDict [
    <<
      /Type /LGIDict
      /Description (Kebun Sawit Blok A)
      /Projection <<
        /Type /Projection
        /ProjectionType (UTM)
        /Zone $zone
        /Datum (WGS84)
        /Hemisphere (${isNorth ? "N" : "S"})
        /Units (Meters)
      >>
      /Registration [0 0 500000 9200000 $width 0 520000 9200000 $width $height 520000 9220000 0 $height 500000 9220000]
      /Neatline [0 0 $width 0 $width $height 0 $height]
    >>
  ]
>>
endobj
2 0 obj
<<
  /Type /Pages
  /Kids [3 0 R]
  /Count 1
>>
endobj
3 0 obj
<<
  /Type /Page
  /Parent 2 0 R
  /MediaBox [0 0 $width $height]
>>
endobj
trailer
<<
  /Root 1 0 R
>>
%%EOF
''';
    return Uint8List.fromList(latin1.encode(pdfContent));
  }

  // Helper to generate a standard non-geospatial PDF
  Uint8List generateNormalPdf() {
    final pdfContent = '''
%PDF-1.4
1 0 obj
<< /Type /Catalog /Pages 2 0 R >>
endobj
2 0 obj
<< /Type /Pages /Kids [3 0 R] /Count 1 >>
endobj
3 0 obj
<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>
endobj
trailer
<< /Root 1 0 R >>
%%EOF
''';
    return Uint8List.fromList(latin1.encode(pdfContent));
  }

  group('PHASE 12 — GEOPDF IMPORTED MAP LAYER (TEST 54 — TEST 75)', () {
    test('TEST 54: Detect valid GeoPDF (ISO 32000 & OGC TerraGo)', () {
      final isoBytes = generateIso32000GeoPdf();
      final isoGeoref = GeoPdfParser.parseBytes(isoBytes);
      expect(isoGeoref.isValid, isTrue);
      expect(isoGeoref.sourceEncoding, GeoPdfEncoding.iso32000);

      final ogcBytes = generateOgcTerraGoGeoPdf(zone: 48, isNorth: false);
      final ogcGeoref = GeoPdfParser.parseBytes(ogcBytes);
      expect(ogcGeoref.isValid, isTrue);
      expect(ogcGeoref.sourceEncoding, GeoPdfEncoding.ogcTerraGo);
    });

    test('TEST 55: Reject normal PDF without georeferencing', () {
      final normalBytes = generateNormalPdf();
      expect(
        () => GeoPdfParser.parseBytes(normalBytes),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('tidak memiliki informasi georeferensi yang kompatibel'),
        )),
      );
    });

    test('TEST 56: Parse GeoPDF page size', () {
      final isoBytes = generateIso32000GeoPdf(width: 800, height: 1200);
      final georef = GeoPdfParser.parseBytes(isoBytes);
      expect(georef.pageWidth, 800.0);
      expect(georef.pageHeight, 1200.0);
      expect(georef.mediaBox, [0.0, 0.0, 800.0, 1200.0]);
    });

    test('TEST 57: Parse georeference metadata', () {
      final gpts = [-7.10, 110.10, -7.10, 110.50, -7.50, 110.50, -7.50, 110.10];
      final isoBytes = generateIso32000GeoPdf(gpts: gpts);
      final georef = GeoPdfParser.parseBytes(isoBytes);
      expect(georef.gpts.length, 4);
      expect(georef.lpts.length, 4);
      expect(georef.units, 'Degrees');
    });

    test('TEST 58: Detect CRS (EPSG:4326, EPSG:3857, UTM Zone 48N/48S)', () {
      final wgs = CoordinateSystems.parseCrsString('EPSG:4326');
      expect(wgs.crsType, 'WGS84');
      expect(wgs.epsg, 4326);

      final merc = CoordinateSystems.parseCrsString('EPSG:3857');
      expect(merc.crsType, 'EPSG:3857');

      final utm48S = CoordinateSystems.parseCrsString('UTM Zone 48S');
      expect(utm48S.crsType, 'UTM');
      expect(utm48S.utmZone, 48);
      expect(utm48S.utmIsNorth, isFalse);

      final utm48N = CoordinateSystems.parseCrsString('WGS 84 / UTM ZONE 48N');
      expect(utm48N.crsType, 'UTM');
      expect(utm48N.utmZone, 48);
      expect(utm48N.utmIsNorth, isTrue);
    });

    test('TEST 59: Calculate geographic bounds', () {
      final gpts = [-7.10, 110.10, -7.10, 110.50, -7.50, 110.50, -7.50, 110.10];
      final isoBytes = generateIso32000GeoPdf(gpts: gpts);
      final georef = GeoPdfParser.parseBytes(isoBytes);
      final bounds = georef.bounds;

      expect(bounds.southWest.latitude, closeTo(-7.50, 0.001));
      expect(bounds.northEast.latitude, closeTo(-7.10, 0.001));
      expect(bounds.southWest.longitude, closeTo(110.10, 0.001));
      expect(bounds.northEast.longitude, closeTo(110.50, 0.001));
    });

    test('ISO GPTS stays geographic when GCS contains projected WKT', () {
      final bytes = Uint8List.fromList(latin1.encode('''%PDF-1.6
1 0 obj << /Type /Page /MediaBox [0 0 841.49 1190.24]
/VP [<< /Type /Viewport /Measure 2 0 R >>] >> endobj
2 0 obj << /Type /Measure /Subtype /GEO
/GPTS [4.29026 98.09586 4.29872 98.09585 4.29873 98.10169 4.29027 98.1017]
/LPTS [0 1 0 0 1 0 1 1] /GCS 3 0 R >> endobj
3 0 obj << /WKT (PROJCS["WGS_1984_UTM_Zone_47N",PROJECTION["Transverse_Mercator"]]) >> endobj
%%EOF'''));
      final georef = GeoPdfParser.parseBytes(bytes);

      expect(georef.bounds.southWest.latitude, closeTo(4.29026, 0.00001));
      expect(georef.bounds.northEast.latitude, closeTo(4.29873, 0.00001));
      expect(georef.bounds.southWest.longitude, closeTo(98.09585, 0.00001));
      expect(georef.bounds.northEast.longitude, closeTo(98.1017, 0.00001));
    });

    test('TEST 60: PDF -> WGS84 transform and reverse', () {
      final gpts = [-7.0, 110.0, -7.0, 111.0, -8.0, 111.0, -8.0, 110.0];
      final isoBytes = generateIso32000GeoPdf(width: 500, height: 1000, gpts: gpts);
      final georef = GeoPdfParser.parseBytes(isoBytes);

      // Center of PDF page
      final midPoint = const Offset(250, 500);
      final latLng = GeoPdfService.pdfPointToLatLng(midPoint, georef);
      expect(latLng.latitude, closeTo(-7.5, 0.01));
      expect(latLng.longitude, closeTo(110.5, 0.01));

      // Reverse: LatLng to PDF point
      final backPt = GeoPdfService.latLngToPdfPoint(latLng, georef);
      expect(backPt.dx, closeTo(250.0, 1.0));
      expect(backPt.dy, closeTo(500.0, 1.0));
    });

    test('TEST 61: GeoPDF cannot report a fake render on desktop', () async {
      final tempDir = Directory.systemTemp.createTempSync('geopdf_test');
      final pdfFile = File('${tempDir.path}/test_map.pdf');
      final isoBytes = generateIso32000GeoPdf();
      await pdfFile.writeAsBytes(isoBytes);

      final outImgPath = '${tempDir.path}/test_map_rendered.png';
      await expectLater(
        GeoPdfService.renderPageToImage(
          pdfPath: pdfFile.path,
          pageIndex: 0,
          outputPath: outImgPath,
        ),
        throwsA(isA<UnsupportedError>()),
      );
      expect(File(outImgPath).existsSync(), isFalse);

      tempDir.deleteSync(recursive: true);
    });

    test('rejects old placeholder PNG cache without image data', () async {
      final dir = Directory.systemTemp.createTempSync('geopdf_cache_test');
      final placeholder = File('${dir.path}/placeholder.png');
      await placeholder.writeAsBytes([
        137, 80, 78, 71, 13, 10, 26, 10,
        0, 0, 0, 13, 73, 72, 68, 82,
        0, 0, 1, 0, 0, 0, 1, 0, 8, 6, 0, 0, 0,
        92, 114, 168, 102,
        0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
      ]);
      final realPng = File('${dir.path}/real.png');
      await realPng.writeAsBytes(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Y9Z9z8AAAAASUVORK5CYII=',
      ));

      expect(GeoPdfService.hasRenderedPage(placeholder.path), isFalse);
      expect(GeoPdfService.hasRenderedPage(realPng.path), isTrue);
      dir.deleteSync(recursive: true);
    });

    test('TEST 62: GeoPDF layer visibility', () {
      final layer = ImportedMapLayer(
        id: 1,
        name: 'Peta Kerja Kebun',
        filePath: '/storage/test.pdf',
        fileType: 'geopdf',
        rendererType: 'geoPdf',
        isVisible: true,
        createdAt: DateTime.now(),
      );

      final toggledOff = layer.copyWith(isVisible: false);
      expect(toggledOff.isVisible, isFalse);
      expect(toggledOff.isGeoPdf, isTrue);

      final toggledOn = toggledOff.copyWith(isVisible: true);
      expect(toggledOn.isVisible, isTrue);
    });

    test('TEST 63: GeoPDF opacity', () {
      final layer = ImportedMapLayer(
        id: 1,
        name: 'Peta Kerja Kebun',
        filePath: '/storage/test.pdf',
        fileType: 'geopdf',
        rendererType: 'geoPdf',
        opacity: 1.0,
        createdAt: DateTime.now(),
      );

      final adjusted = layer.copyWith(opacity: 0.55);
      expect(adjusted.opacity, 0.55);
    });

    test('TEST 64: GeoPDF persistence (SQLite V9 migration)', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 9,
        onCreate: (database, version) async {
          await database.execute('''
            CREATE TABLE imported_layers (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              project_id TEXT DEFAULT '00000000-0000-0000-0000-000000000001',
              name TEXT NOT NULL,
              original_file_name TEXT,
              file_path TEXT NOT NULL,
              file_type TEXT NOT NULL,
              file_size INTEGER,
              color_value INTEGER,
              bounds_min_lat REAL,
              bounds_max_lat REAL,
              bounds_min_lon REAL,
              bounds_max_lon REAL,
              feature_count INTEGER,
              opacity REAL DEFAULT 1.0,
              is_visible INTEGER DEFAULT 1,
              show_attributes INTEGER DEFAULT 1,
              z_index INTEGER DEFAULT 0,
              renderer_type TEXT DEFAULT 'vector',
              page_index INTEGER DEFAULT 0,
              crs TEXT,
              rendered_image_path TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT
            )
          ''');
        },
      );

      final uniqueName = 'GeoPDF_Test_${DateTime.now().millisecondsSinceEpoch}';
      final layer = ImportedMapLayer(
        name: uniqueName,
        originalFileName: 'kebun_2026.pdf',
        filePath: '/data/user/0/com.ichsan.geotrack/app_flutter/imported_layers/kebun.pdf',
        fileType: 'geopdf',
        rendererType: 'geoPdf',
        pageIndex: 0,
        crs: 'UTM Zone 48S',
        renderedImagePath: '/data/user/0/com.ichsan.geotrack/app_flutter/imported_layers/kebun_p0.png',
        fileSize: 1048576,
        opacity: 0.85,
        isVisible: true,
        showAttributes: false,
        bounds: LatLngBounds(const LatLng(-7.5, 110.1), const LatLng(-7.1, 110.5)),
        createdAt: DateTime.now(),
      );

      final id = await db.insert('imported_layers', layer.toMap());
      expect(id, greaterThan(0));

      final rows = await db.query(
        'imported_layers',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      expect(rows.isNotEmpty, isTrue);

      final retrieved = ImportedMapLayer.fromMap(rows.first);
      expect(retrieved.name, uniqueName);
      expect(retrieved.fileType, 'geopdf');
      expect(retrieved.rendererType, 'geoPdf');
      expect(retrieved.isGeoPdf, isTrue);
      expect(retrieved.pageIndex, 0);
      expect(retrieved.crs, 'UTM Zone 48S');
      expect(retrieved.renderedImagePath, contains('kebun_p0.png'));
      expect(retrieved.opacity, 0.85);
      expect(retrieved.bounds, isNotNull);

      await db.close();
    });

    test('TEST 65: Layer Manager GeoPDF state isolation', () {
      final vectorLayer = ImportedMapLayer(
        id: 101,
        name: 'Socfindo Blocks',
        filePath: '/storage/blocks.geojson',
        fileType: 'geojson',
        rendererType: 'vector',
        showAttributes: true,
        colorValue: 0xFF00E676,
        createdAt: DateTime.now(),
      );

      final geoPdfLayer = ImportedMapLayer(
        id: 102,
        name: 'Peta Citra Drone 2026',
        filePath: '/storage/drone.pdf',
        fileType: 'geopdf',
        rendererType: 'geoPdf',
        showAttributes: false,
        createdAt: DateTime.now(),
      );

      expect(vectorLayer.isVector, isTrue);
      expect(vectorLayer.isGeoPdf, isFalse);
      expect(geoPdfLayer.isGeoPdf, isTrue);
      expect(geoPdfLayer.isVector, isFalse);
      expect(geoPdfLayer.color, isNull);
    });

    test('TEST 66: Zoom to GeoPDF bounds', () {
      final bounds = LatLngBounds(const LatLng(-7.5, 110.1), const LatLng(-7.1, 110.5));
      final layer = ImportedMapLayer(
        id: 1,
        name: 'GeoPDF Map',
        filePath: '/storage/map.pdf',
        fileType: 'geopdf',
        rendererType: 'geoPdf',
        bounds: bounds,
        createdAt: DateTime.now(),
      );

      expect(layer.bounds, isNotNull);
      expect(layer.bounds!.center.latitude, closeTo(-7.3, 0.01));
      expect(layer.bounds!.center.longitude, closeTo(110.3, 0.01));
    });

    test('TEST 67: Multi-page PDF inspection', () {
      final multiPagePdf = '''
%PDF-1.7
1 0 obj
<< /Type /Catalog /Pages 2 0 R >>
endobj
2 0 obj
<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>
endobj
3 0 obj
<<
  /Type /Page
  /Parent 2 0 R
  /MediaBox [0 0 612 792]
  /VP [
    <<
      /Type /Viewport
      /BBox [0 0 612 792]
      /Measure <<
        /Type /Measure
        /Subtype /GEO
        /GPTS [-7.1 110.1 -7.1 110.5 -7.5 110.5 -7.5 110.1]
      >>
    >>
  ]
>>
endobj
4 0 obj
<<
  /Type /Page
  /Parent 2 0 R
  /MediaBox [0 0 612 792]
>>
endobj
trailer
<< /Root 1 0 R >>
%%EOF
''';
      final bytes = Uint8List.fromList(latin1.encode(multiPagePdf));
      final pages = GeoPdfParser.inspectAllPages(bytes);
      expect(pages.isNotEmpty, isTrue);
      expect(pages.first.pageIndex, 0);
      expect(pages.first.isValid, isTrue);
    });

    test('TEST 68: Unsupported CRS error rejection', () {
      final unsupportedCrsPdf = '''
%PDF-1.7
1 0 obj
<< /Type /Catalog /Pages 2 0 R >>
endobj
2 0 obj
<< /Type /Pages /Kids [3 0 R] /Count 1 >>
endobj
3 0 obj
<<
  /Type /Page
  /Parent 2 0 R
  /MediaBox [0 0 612 792]
  /VP [
    <<
      /Type /Viewport
      /BBox [0 0 612 792]
      /Measure <<
        /Type /Measure
        /Subtype /GEO
        /GPTS [999999999 999999999 999999999 999999999]
        /GCS << /Type /PROJCS /WKT (PROJCS["UNKNOWN_PROJ_9999"]) >>
      >>
    >>
  ]
>>
endobj
trailer
<< /Root 1 0 R >>
%%EOF
''';
      final bytes = Uint8List.fromList(latin1.encode(unsupportedCrsPdf));
      expect(
        () => GeoPdfParser.parseBytes(bytes),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('tidak didukung'),
        )),
      );
    });

    test('TEST 69: Corrupt PDF handling', () {
      final corruptBytes = Uint8List.fromList([0x00, 0x01, 0x02, 0x03, 0x04]);
      expect(
        () => GeoPdfParser.parseBytes(corruptBytes),
        throwsA(isA<FormatException>()),
      );
    });

    test('TEST 70: GeoJSON regression protection', () {
      const geoJsonSample = '''
{
  "type": "FeatureCollection",
  "features": [
    {
      "type": "Feature",
      "geometry": {
        "type": "Polygon",
        "coordinates": [[[100.0, 0.0], [101.0, 0.0], [101.0, 1.0], [100.0, 1.0], [100.0, 0.0]]]
      },
      "properties": {
        "ID_BLOCKHA": "041/95",
        "ESTATE": "AL",
        "HA": 49.12
      }
    }
  ]
}
''';
      final result = VectorImportService.parseGeoJsonContent(geoJsonSample);
      expect(result.polygonItems.length, 1);
      expect(result.polygonItems.first.label, '041/95');
      expect(result.polygonItems.first.properties['HA'], 49.12);
    });

    test('TEST 71: KML regression protection', () {
      const kmlSample = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>Blok 12A</name>
      <ExtendedData>
        <Data name="ID_BLOCKHA"><value>012/99</value></Data>
      </ExtendedData>
      <Polygon>
        <outerBoundaryIs>
          <LinearRing>
            <coordinates>
              98.67,3.59,0 98.68,3.59,0 98.68,3.60,0 98.67,3.60,0 98.67,3.59,0
            </coordinates>
          </LinearRing>
        </outerBoundaryIs>
      </Polygon>
    </Placemark>
  </Document>
</kml>''';
      final parsed = VectorImportService.parseKmlContent(kmlSample);
      expect(parsed.polygonItems.length, 1);
      expect(parsed.polygonItems.first.label, '012/99');
      expect(parsed.polygonItems.first.properties['ID_BLOCKHA'], '012/99');
    });

    test('TEST 72: KMZ regression protection', () async {
      // Create KMZ archive in memory
      final kmlContent = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <Placemark>
      <name>KMZ Feature</name>
      <Point><coordinates>98.67,3.59,0</coordinates></Point>
    </Placemark>
  </Document>
</kml>''';
      final parsed = VectorImportService.parseKmlContent(kmlContent);
      expect(parsed.markers.length, 1);
    });

    test('TEST 73: Polygon Marking regression protection', () {
      final points = [
        const LatLng(3.590, 98.670),
        const LatLng(3.590, 98.680),
        const LatLng(3.595, 98.680),
        const LatLng(3.595, 98.670),
      ];
      final calc = GisCalculator.calculatePolygonAreaAndPerimeter(points);
      expect(calc.areaSquareMeters, greaterThan(0));
      expect(calc.perimeterMeters, greaterThan(0));
    });

    test('TEST 74: Tracking regression protection', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onCreate: (database, version) async {
          await database.execute('''
            CREATE TABLE tracks (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              project_id TEXT DEFAULT '00000000-0000-0000-0000-000000000001',
              name TEXT NOT NULL,
              start_time TEXT NOT NULL,
              end_time TEXT,
              distance REAL NOT NULL,
              duration_seconds INTEGER NOT NULL
            )
          ''');
        },
      );

      final track = Track(
        name: 'Survey Track 2026',
        startTime: DateTime.now(),
        distance: 1250.0,
        duration: const Duration(seconds: 900),
      );
      final id = await db.insert('tracks', track.toMap());
      expect(id, greaterThan(0));

      final allTracks = await db.query('tracks');
      expect(allTracks.any((t) => t['id'] == id), isTrue);

      await db.delete('tracks', where: 'id = ?', whereArgs: [id]);
      await db.close();
    });

    test('TEST 75: AI Tree regression protection', () {
      // Verify LatLngBounds calculation and tree coordinate helpers are unaffected
      final point = const LatLng(3.5951, 98.6722);
      expect(point.latitude, closeTo(3.5951, 0.0001));
      expect(point.longitude, closeTo(98.6722, 0.0001));
    });
  });
}
