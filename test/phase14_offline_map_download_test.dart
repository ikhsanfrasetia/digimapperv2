import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:geotrack/features/map/domain/services/tile_math_service.dart';
import 'package:geotrack/features/map/domain/models/tile_source_config.dart';
import 'package:geotrack/features/map/data/mbtiles_builder.dart';
import 'package:geotrack/features/map/data/mbtiles_reader.dart';
import 'package:geotrack/features/map/domain/models/offline_basemap_meta.dart';
import 'package:geotrack/features/map/domain/services/offline_basemap_registry.dart';
import 'package:geotrack/features/map/domain/models/offline_download_job.dart';
import 'package:geotrack/features/map/domain/services/map_download_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Phase 14 — TileMathService Tests', () {
    test('1. lon2tile and lat2tile calculation is mathematically accurate', () {
      final x12 = TileMathService.lon2tileX(106.8272, 12);
      final y12 = TileMathService.lat2tileY(-6.1754, 12);

      expect(x12, greaterThan(0));
      expect(y12, greaterThan(0));

      final x0 = TileMathService.lon2tileX(0, 0);
      final y0 = TileMathService.lat2tileY(0, 0);
      expect(x0, equals(0));
      expect(y0, equals(0));
    });

    test('2. Bounds tile list generation covers min and max zoom correctly', () {
      final bounds = LatLngBounds(
        const LatLng(-6.20, 106.80),
        const LatLng(-6.15, 106.85),
      );

      final tiles = TileMathService.calculateTileCoords(
        bounds: bounds,
        minZoom: 12,
        maxZoom: 13,
      );

      expect(tiles.isNotEmpty, isTrue);
      for (final t in tiles) {
        expect(t.z, inInclusiveRange(12, 13));
        expect(t.x, greaterThanOrEqualTo(0));
        expect(t.y, greaterThanOrEqualTo(0));
      }
    });

    test('3. estimateTileCount and estimateStorageBytes return consistent values', () {
      final bounds = LatLngBounds(
        const LatLng(-6.20, 106.80),
        const LatLng(-6.15, 106.85),
      );

      final count = TileMathService.estimateTileCount(
        bounds: bounds,
        minZoom: 12,
        maxZoom: 14,
      );

      expect(count, greaterThan(0));
      final bytes = TileMathService.estimateStorageBytes(tileCount: count);
      expect(bytes, greaterThan(0));

      final formatted = TileMathService.formatBytes(bytes);
      expect(formatted.contains('KB') || formatted.contains('MB'), isTrue);
    });

    test('4. calculateAreaHectares calculates sensible area for bbox', () {
      final bounds = LatLngBounds(
        const LatLng(-6.20, 106.80),
        const LatLng(-6.10, 106.90),
      );

      final hectares = TileMathService.calculateAreaHectares(bounds);
      expect(hectares, greaterThan(1000)); // ~11x11 km is ~12,000 Ha
    });
  });

  group('Phase 14 — TileSourceConfig Provider Abstraction Tests', () {
    test('5. Approved sources do not contain raw tile.openstreetmap.org bulk URL', () {
      for (final source in TileSourceConfig.approvedSources) {
        expect(source.urlTemplate.contains('tile.openstreetmap.org'), isFalse,
            reason: 'tile.openstreetmap.org must not be used for bulk downloading');
      }
    });

    test('6. getTileUrl replaces {z}, {x}, {y} placeholders properly', () {
      const source = DownloadableTileSource(
        id: 'test_src',
        name: 'Test Source',
        urlTemplate: 'https://tiles.example.com/{z}/{x}/{y}.png',
        attribution: 'Test',
      );

      final url = source.getTileUrl(14, 1024, 2048);
      expect(url, equals('https://tiles.example.com/14/1024/2048.png'));
    });
  });

  group('Phase 14 — MBTilesBuilder & MBTilesReader Interoperability Tests', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('mbtiles_test_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('7. MBTilesBuilder creates valid SQLite MBTiles v1.3 with metadata and tiles', () async {
      final targetPath = '${tempDir.path}/test_output.mbtiles';
      final bounds = LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9));

      final builder = MBTilesBuilder(
        targetPath: targetPath,
        name: 'Test Kebun Sawit',
        format: 'png',
        minZoom: 10,
        maxZoom: 12,
        bounds: bounds,
      );

      await builder.initialize();

      // Insert fake tiles
      final dummyTile1 = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]);
      final dummyTile2 = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 5, 6, 7, 8]);

      await builder.insertTile(10, 500, 200, dummyTile1);
      await builder.insertTile(10, 501, 201, dummyTile2);

      final finalFile = await builder.finalizeAndCommit();

      expect(finalFile.path, equals(targetPath));
      expect(File(targetPath).existsSync(), isTrue);

      // Verify with MBTilesReader
      final reader = MBTilesReader(targetPath);
      await reader.open();

      expect(await reader.getName(), equals('Test Kebun Sawit'));
      expect(await reader.getFormat(), equals('png'));
      expect(await reader.getMinZoom(), equals(10));
      expect(await reader.getMaxZoom(), equals(12));

      // Test tile retrieval with XYZ coordinates (MBTilesReader converts XYZ to TMS internally)
      final readTile1 = await reader.getTile(10, 500, 200);
      expect(readTile1, isNotNull);
      expect(readTile1, equals(dummyTile1));

      final readTile2 = await reader.getTile(10, 501, 201);
      expect(readTile2, isNotNull);
      expect(readTile2, equals(dummyTile2));

      final nonExistentTile = await reader.getTile(10, 999, 999);
      expect(nonExistentTile, isNull);

      await reader.close();
    });

    test('8. MBTilesBuilder cancel cleans up .tmp file safely', () async {
      final targetPath = '${tempDir.path}/aborted_test.mbtiles';
      final bounds = LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9));

      final builder = MBTilesBuilder(
        targetPath: targetPath,
        name: 'Aborted Map',
        format: 'png',
        minZoom: 10,
        maxZoom: 12,
        bounds: bounds,
      );

      await builder.initialize();
      expect(File('$targetPath.tmp').existsSync(), isTrue);

      await builder.cancelAndCleanup();
      expect(File('$targetPath.tmp').existsSync(), isFalse);
      expect(File(targetPath).existsSync(), isFalse);
    });
  });

  group('Phase 14 — OfflineBasemapRegistry & Project Isolation Tests', () {
    late Directory tempDir;
    late OfflineBasemapRegistry registry;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('registry_test_');
      registry = OfflineBasemapRegistry(baseDirectoryPath: tempDir.path);
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('9. Register offline basemap and isolate by projectId', () async {
      final fileA = File('${tempDir.path}/map_a.mbtiles');
      await fileA.writeAsString('dummy mbtiles A content');

      final fileB = File('${tempDir.path}/map_b.mbtiles');
      await fileB.writeAsString('dummy mbtiles B content');

      final bounds = LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9));

      final metaA = OfflineBasemapMeta(
        id: 'meta_a',
        projectId: 'project_1',
        name: 'Peta Project 1',
        source: 'MapTiler',
        filePath: fileA.path,
        bounds: bounds,
        minZoom: 12,
        maxZoom: 15,
        tileCount: 100,
        fileSize: 1024 * 50,
        createdAt: DateTime.now(),
      );

      final metaB = OfflineBasemapMeta(
        id: 'meta_b',
        projectId: 'project_2',
        name: 'Peta Project 2',
        source: 'OpenTopoMap',
        filePath: fileB.path,
        bounds: bounds,
        minZoom: 10,
        maxZoom: 14,
        tileCount: 250,
        fileSize: 1024 * 120,
        createdAt: DateTime.now(),
      );

      await registry.register(metaA);
      await registry.register(metaB);

      // Verify project isolation
      final p1Maps = await registry.getByProject('project_1');
      expect(p1Maps.length, equals(1));
      expect(p1Maps.first.id, equals('meta_a'));

      final p2Maps = await registry.getByProject('project_2');
      expect(p2Maps.length, equals(1));
      expect(p2Maps.first.id, equals('meta_b'));

      final p3Maps = await registry.getByProject('project_3');
      expect(p3Maps.isEmpty, isTrue);
    });

    test('10. Deleting offline basemap removes metadata and deletes physical file', () async {
      final fileToDelete = File('${tempDir.path}/delete_target.mbtiles');
      await fileToDelete.writeAsString('to be deleted');

      final bounds = LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9));

      final meta = OfflineBasemapMeta(
        id: 'meta_del',
        projectId: 'project_1',
        name: 'Target Hapus',
        source: 'MapTiler',
        filePath: fileToDelete.path,
        bounds: bounds,
        minZoom: 12,
        maxZoom: 14,
        tileCount: 50,
        fileSize: 1024,
        createdAt: DateTime.now(),
      );

      await registry.register(meta);
      expect(await registry.getById('meta_del'), isNotNull);
      expect(fileToDelete.existsSync(), isTrue);

      await registry.deleteBasemap('meta_del');

      expect(await registry.getById('meta_del'), isNull);
      expect(fileToDelete.existsSync(), isFalse);
    });

    test('11. Registry index persists and recovers on cold restart', () async {
      final file = File('${tempDir.path}/cold_restart.mbtiles');
      await file.writeAsString('cold restart test');

      final bounds = LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9));

      final meta = OfflineBasemapMeta(
        id: 'meta_cold',
        projectId: 'proj_alpha',
        name: 'Alpha Map',
        source: 'Custom XYZ',
        filePath: file.path,
        bounds: bounds,
        minZoom: 11,
        maxZoom: 13,
        tileCount: 80,
        fileSize: 5000,
        createdAt: DateTime.now(),
      );

      await registry.register(meta);

      // Create new registry instance to simulate cold restart
      final newRegistry = OfflineBasemapRegistry(baseDirectoryPath: tempDir.path);
      await newRegistry.init();

      final list = await newRegistry.getByProject('proj_alpha');
      expect(list.length, equals(1));
      expect(list.first.name, equals('Alpha Map'));
      expect(list.first.fileSize, equals(5000));
    });
  });

  group('Phase 14 — MapDownloadService Engine Lifecycle Tests', () {
    test('12. Download service state management controls pause, resume, cancel', () {
      final engine = MapDownloadService();

      expect(engine.isPaused, isFalse);
      expect(engine.isCancelled, isFalse);

      engine.pause();
      expect(engine.isPaused, isTrue);

      engine.resume();
      expect(engine.isPaused, isFalse);

      engine.cancel();
      expect(engine.isCancelled, isTrue);
    });

    test('13. executeJob downloads tiles from server, writes MBTiles, and registers metadata', () async {
      // Setup local mock HTTP server serving 1x1 png tiles
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final dummyPng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final tempDir = await Directory.systemTemp.createTemp('e2e_download_');

      server.listen((HttpRequest request) {
        request.response.headers.contentType = ContentType('image', 'png');
        request.response.statusCode = HttpStatus.ok;
        request.response.add(dummyPng);
        request.response.close();
      });

      try {
        final mockSource = DownloadableTileSource(
          id: 'mock_local_server',
          name: 'Mock Local Server',
          urlTemplate: 'http://${server.address.host}:${server.port}/{z}/{x}/{y}.png',
          format: 'png',
          attribution: 'Mock Local',
        );

        final bounds = LatLngBounds(
          const LatLng(-6.18, 106.82),
          const LatLng(-6.17, 106.83),
        );

        final initialJob = OfflineDownloadJob(
          id: 'job_e2e_test',
          name: 'E2E Peta Uji',
          projectId: 'proj_e2e',
          source: mockSource,
          bounds: bounds,
          minZoom: 12,
          maxZoom: 12,
          totalTiles: 0,
          createdAt: DateTime.now(),
        );

        final engine = MapDownloadService(baseDirectoryPath: tempDir.path);
        final progressUpdates = <OfflineDownloadJob>[];

        final metaResult = await engine.executeJob(
          initialJob,
          onProgress: (job) => progressUpdates.add(job),
        );

        expect(metaResult, isNotNull);
        expect(metaResult!.name, equals('E2E Peta Uji'));
        expect(metaResult.projectId, equals('proj_e2e'));
        expect(File(metaResult.filePath).existsSync(), isTrue);

        // Verify with MBTilesReader
        final reader = MBTilesReader(metaResult.filePath);
        await reader.open();
        expect(await reader.getName(), equals('E2E Peta Uji'));
        expect(await reader.getFormat(), equals('png'));

        // Verify tile is readable
        final tiles = TileMathService.calculateTileCoords(bounds: bounds, minZoom: 12, maxZoom: 12);
        expect(tiles.isNotEmpty, isTrue);
        final tileData = await reader.getTile(tiles.first.z, tiles.first.x, tiles.first.y);
        expect(tileData, isNotNull);
        expect(tileData, equals(dummyPng));

        await reader.close();
      } finally {
        await server.close(force: true);
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });
}

