import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/gis/domain/services/gis_export_service.dart';
import 'package:geotrack/features/gis/domain/services/shapefile/dbf_reader.dart';
import 'package:geotrack/features/gis/domain/services/shapefile/shapefile_reader.dart';
import 'package:geotrack/features/gis/domain/services/shapefile/shapefile_service.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory exportRoot;

  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('track_shapefile_export');
    exportRoot = await Directory.systemTemp.createTemp('track_shape_export_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => exportRoot.path,
        );
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await exportRoot.delete(recursive: true);
  });

  test(
    'project Shapefile ZIP contains track polyline and attributes',
    () async {
      final db = TrackDatabase.instance;
      final startedAt = DateTime.utc(2026, 11, 4, 8);
      final trackId = await db.insertTrack(
        Track(
          projectId: 'track-project-a',
          name: 'Survey Route A',
          startTime: startedAt,
          endTime: startedAt.add(const Duration(minutes: 5)),
          distance: 125.5,
          duration: const Duration(minutes: 5),
        ),
      );
      await db.insertPointsBatch([
        TrackPoint(latitude: 3.59, longitude: 98.67, timestamp: startedAt),
        TrackPoint(
          latitude: 999,
          longitude: 98.68,
          timestamp: startedAt.add(const Duration(minutes: 1)),
        ),
        TrackPoint(
          latitude: 3.591,
          longitude: 98.671,
          timestamp: startedAt.add(const Duration(minutes: 5)),
        ),
      ], trackId);

      final otherId = await db.insertTrack(
        Track(
          projectId: 'track-project-b',
          name: 'Other Project Route',
          startTime: startedAt,
        ),
      );
      await db.insertPointsBatch([
        TrackPoint(latitude: 1, longitude: 100, timestamp: startedAt),
        TrackPoint(
          latitude: 2,
          longitude: 101,
          timestamp: startedAt.add(const Duration(seconds: 1)),
        ),
      ], otherId);

      final zipFile = await GisExportService(db).exportProject(
        projectId: 'track-project-a',
        format: GisExportFormat.shapefile,
        projectName: 'Survey',
      );
      final archive = ZipDecoder().decodeBytes(await zipFile.readAsBytes());
      final shp = archive.files.singleWhere(
        (file) => file.name.endsWith('.shp'),
      );
      final shx = archive.files.singleWhere(
        (file) => file.name.endsWith('.shx'),
      );
      final dbf = archive.files.singleWhere(
        (file) => file.name.endsWith('.dbf'),
      );

      final shpRecords = ShapefileReader.parseShp(
        Uint8List.fromList(shp.content as List<int>),
      );
      final shxRecords = ShapefileReader.parseShx(
        Uint8List.fromList(shx.content as List<int>),
      );
      final attributes = DbfReader.parse(
        Uint8List.fromList(dbf.content as List<int>),
      );
      expect(shpRecords, hasLength(1));
      expect(shxRecords, hasLength(1));
      expect(attributes, hasLength(1));
      expect(shpRecords.single.isPolyLine, isTrue);
      expect(shpRecords.single.parts.single, hasLength(2));
      expect(
        shpRecords.single.parts.single.first.latitude,
        closeTo(3.59, 0.000001),
      );
      expect(
        shpRecords.single.parts.single.last.longitude,
        closeTo(98.671, 0.000001),
      );
      expect(attributes.single['NAME'], 'Survey Route A');
      expect(attributes.single['CATEGORY'], 'TRACK');
      expect(attributes.single['TRACK_ID'], trackId);
      expect(attributes.single['DURATION_S'], 300);

      final imported = await ShapefileService.extractAndParseShapefileZip(
        zipFile.path,
      );
      expect(imported.polylines, hasLength(1));
      expect(imported.polylines.single.points, hasLength(2));
    },
  );

  test(
    'track with fewer than two valid points does not create empty ZIP',
    () async {
      final db = TrackDatabase.instance;
      final startedAt = DateTime.utc(2026, 11, 4, 9);
      final trackId = await db.insertTrack(
        Track(
          projectId: 'track-project-c',
          name: 'One Point Only',
          startTime: startedAt,
        ),
      );
      await db.insertPoint(
        TrackPoint(latitude: 3.59, longitude: 98.67, timestamp: startedAt),
        trackId,
      );

      await expectLater(
        GisExportService(db).exportProject(
          projectId: 'track-project-c',
          format: GisExportFormat.shapefile,
        ),
        throwsA(isA<StateError>()),
      );
    },
  );
}
