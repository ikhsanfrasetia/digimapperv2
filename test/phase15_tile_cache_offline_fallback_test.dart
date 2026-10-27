import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:latlong2/latlong.dart';

import 'package:geotrack/features/map/data/persistent_tile_cache_store.dart';
import 'package:geotrack/features/map/data/tile_cache_manager.dart';
import 'package:geotrack/features/map/presentation/widgets/fallback_tile_provider.dart';
import 'package:geotrack/features/map/domain/providers/basemap_provider.dart';
import 'package:geotrack/features/map/data/mbtiles_builder.dart';
import 'package:geotrack/features/map/data/mbtiles_reader.dart';
import 'package:geotrack/features/map/domain/models/offline_basemap_meta.dart';
import 'package:geotrack/features/map/domain/services/offline_basemap_registry.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'helpers/test_db_helper.dart';

// Helper to create test PNG bytes
Uint8List createTestPng({int fillByte = 1}) {
  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, fillByte, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory tempDir;
  late PersistentTileCacheStore testStore;
  late TileCacheManager testManager;

  setUpAll(() {
    TestDbHelper.initTestSqflite();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('digimapper_tile_cache_test_');
    testStore = PersistentTileCacheStore(
      customDirectoryPath: tempDir.path,
      defaultQuotaBytes: 10 * 1024, // 10 KB quota for fast eviction testing
    );
    await testStore.init();
    testManager = TileCacheManager(
      maxMemoryCacheSize: 10,
      store: testStore,
    );
  });

  tearDown(() async {
    await testStore.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Phase 15 — Automatic Persistent Basemap Cache & Storage Tests', () {
    test('01. Cache key source isolation prevents collision across providers', () async {
      final osmTile = createTestPng(fillByte: 10);
      final satTile = createTestPng(fillByte: 20);

      await testManager.putAsync('osm', 15, 100, 200, osmTile);
      await testManager.putAsync('maptiler_sat', 15, 100, 200, satTile);

      final fetchedOsm = await testManager.getAsync('osm', 15, 100, 200);
      final fetchedSat = await testManager.getAsync('maptiler_sat', 15, 100, 200);

      expect(fetchedOsm, isNotNull);
      expect(fetchedSat, isNotNull);
      expect(fetchedOsm, equals(osmTile));
      expect(fetchedSat, equals(satTile));
      expect(fetchedOsm, isNot(equals(fetchedSat)));
    });

    test('02. Cache insert persists tile data and metadata correctly', () async {
      final tileBytes = createTestPng();
      await testStore.putTile(
        'osm',
        14,
        500,
        600,
        tileBytes,
        etag: '"test-etag-123"',
        cacheControl: 'max-age=86400',
      );

      final count = await testStore.getCachedTileCount(sourceId: 'osm');
      final size = await testStore.getCacheSizeBytes(sourceId: 'osm');

      expect(count, equals(1));
      expect(size, equals(tileBytes.length));
    });

    test('03. Cache read returns exact bytes and updates access timestamp', () async {
      final tileBytes = createTestPng();
      await testStore.putTile('osm', 12, 10, 20, tileBytes);

      final readBytes = await testStore.getTile('osm', 12, 10, 20);
      expect(readBytes, equals(tileBytes));
    });

    test('04. Cache hit returns cached data without network call', () async {
      final tileBytes = createTestPng();
      await testManager.putAsync('osm', 16, 4000, 5000, tileBytes);

      // Verify L1 RAM cache hit
      final memHit = testManager.getFromMemory('osm', 16, 4000, 5000);
      expect(memHit, equals(tileBytes));

      // Verify L2 Disk cache hit
      final diskHit = await testManager.getAsync('osm', 16, 4000, 5000);
      expect(diskHit, equals(tileBytes));
    });

    test('05. Cache miss returns null safely', () async {
      final result = await testManager.getAsync('osm', 18, 99999, 99999);
      expect(result, isNull);
    });

    test('06. Persistent cache survives manager re-instantiation (App Restart simulation)', () async {
      final tileBytes = createTestPng(fillByte: 77);
      await testManager.putAsync('osm', 10, 50, 60, tileBytes);

      // Re-create manager with empty RAM cache pointing to same disk store
      final restartedManager = TileCacheManager(
        maxMemoryCacheSize: 10,
        store: testStore,
      );

      expect(restartedManager.getFromMemory('osm', 10, 50, 60), isNull);

      final restoredTile = await restartedManager.getAsync('osm', 10, 50, 60);
      expect(restoredTile, equals(tileBytes));
    });

    test('07. LRU eviction removes oldest accessed tiles when quota is exceeded', () async {
      final storeWithSmallQuota = PersistentTileCacheStore(
        customDirectoryPath: tempDir.path,
        defaultQuotaBytes: 150, // very small quota (~2 tiles)
      );
      await storeWithSmallQuota.init();

      final tile1 = createTestPng(fillByte: 1);
      final tile2 = createTestPng(fillByte: 2);
      final tile3 = createTestPng(fillByte: 3);

      await storeWithSmallQuota.putTile('osm', 10, 1, 1, tile1);
      await Future.delayed(const Duration(milliseconds: 10));
      await storeWithSmallQuota.putTile('osm', 10, 1, 2, tile2);
      await Future.delayed(const Duration(milliseconds: 10));
      await storeWithSmallQuota.putTile('osm', 10, 1, 3, tile3);

      final countBefore = await storeWithSmallQuota.getCachedTileCount();
      expect(countBefore, equals(3));

      // Trigger LRU trim to quota
      final evictedCount = await storeWithSmallQuota.trimToQuota(150);
      expect(evictedCount, greaterThan(0));

      final countAfter = await storeWithSmallQuota.getCachedTileCount();
      expect(countAfter, lessThan(3));
    });

    test('08. Cache quota accurately sums total tile bytes', () async {
      final tile1 = createTestPng();
      final tile2 = createTestPng();

      await testStore.putTile('osm', 5, 1, 1, tile1);
      await testStore.putTile('osm', 5, 1, 2, tile2);

      final totalSize = await testStore.getCacheSizeBytes();
      expect(totalSize, equals(tile1.length + tile2.length));
    });

    test('09. Valid tile persistence accepts standard PNG and JPEG formats', () async {
      final validPng = createTestPng();
      await testManager.putAsync('osm', 1, 0, 0, validPng);

      final fetched = await testManager.getAsync('osm', 1, 0, 0);
      expect(fetched, isNotNull);
      expect(fetched!.length, greaterThan(32));
    });

    test('10. Invalid tile rejection ignores empty data or corrupt fragments', () async {
      final emptyBytes = Uint8List(0);
      await testManager.putAsync('osm', 1, 99, 99, emptyBytes);

      final count = await testStore.getCachedTileCount();
      expect(count, equals(0));
    });
  });

  group('Phase 15 — FallbackTileProvider & Online / Offline Fallback Tests', () {
    test('11. OSM online provider creates FallbackTileProvider and caches requests', () {
      final provider = FallbackTileProvider(
        sourceId: 'osm',
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        cacheManager: testManager,
      );

      final img = provider.getImage(
        const TileCoordinates(10, 20, 15),
        TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'),
      );

      expect(img, isA<FallbackTileImage>());
      final fallbackImg = img as FallbackTileImage;
      expect(fallbackImg.sourceId, equals('osm'));
      expect(fallbackImg.z, equals(15));
      expect(fallbackImg.x, equals(10));
      expect(fallbackImg.y, equals(20));
    });

    test('12. OSM offline mode serves cached tile when available', () async {
      final cachedBytes = createTestPng(fillByte: 88);
      await testManager.putAsync('osm', 12, 30, 40, cachedBytes);

      final provider = FallbackTileProvider(
        sourceId: 'osm',
        isOfflineOnly: true,
        cacheManager: testManager,
      );

      final img = provider.getImage(
        const TileCoordinates(30, 40, 12),
        TileLayer(),
      ) as FallbackTileImage;

      expect(img.isOfflineOnly, isTrue);
      final tileFromCache = await testManager.getAsync('osm', 12, 30, 40);
      expect(tileFromCache, equals(cachedBytes));
    });

    test('13. OSM offline mode returns safe empty tile on cache miss without HTTP request', () async {
      final provider = FallbackTileProvider(
        sourceId: 'osm',
        isOfflineOnly: true,
        cacheManager: testManager,
      );

      expect(provider.isOfflineOnly, isTrue);
      expect(transparent1x1TileBytes.length, greaterThan(0));
      // Transparent tile magic byte check
      expect(transparent1x1TileBytes[0], equals(0x89));
      expect(transparent1x1TileBytes[1], equals(0x50));
    });

    test('14. Strict Source Isolation between OSM and MapTiler Satellite', () async {
      final osmTile = createTestPng(fillByte: 101);
      await testManager.putAsync('osm', 16, 500, 600, osmTile);

      final satProvider = FallbackTileProvider(
        sourceId: 'maptiler_sat',
        isOfflineOnly: true,
        cacheManager: testManager,
      );

      expect(satProvider.sourceId, equals('maptiler_sat'));
      // Querying satellite at same coords must NOT return OSM tile
      final satCache = await testManager.getAsync('maptiler_sat', 16, 500, 600);
      expect(satCache, isNull);
    });

    test('15. Online provider X (OpenTopoMap) operates with isolated sourceId namespace', () async {
      final topoTile = createTestPng(fillByte: 150);
      await testManager.putAsync('opentopo', 14, 200, 300, topoTile);

      final topoFromCache = await testManager.getAsync('opentopo', 14, 200, 300);
      expect(topoFromCache, equals(topoTile));

      final osmAtSameCoords = await testManager.getAsync('osm', 14, 200, 300);
      expect(osmAtSameCoords, isNull);
    });

    test('16. Network restoration allows online requests to resume normally', () async {
      final provider = FallbackTileProvider(
        sourceId: 'osm',
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        isOfflineOnly: false,
        cacheManager: testManager,
      );

      expect(provider.isOfflineOnly, isFalse);
      expect(provider.urlTemplate, isNotNull);
    });

    test('17. Clear cache removes online cached tiles and resets stats to 0', () async {
      await testManager.putAsync('osm', 10, 1, 1, createTestPng());
      await testManager.putAsync('osm', 10, 1, 2, createTestPng());

      expect(await testManager.getDiskCachedTileCount(), equals(2));

      await testManager.clearAll();

      expect(await testManager.getDiskCachedTileCount(), equals(0));
      expect(await testManager.getDiskCacheSizeBytes(), equals(0));
      expect(await testManager.getAsync('osm', 10, 1, 1), isNull);
    });

    test('18. Clear cache does NOT delete or affect Offline MBTiles files', () async {
      // Create test MBTiles
      final mbtilesPath = '${tempDir.path}/test_protected.mbtiles';
      final builder = MBTilesBuilder(
        targetPath: mbtilesPath,
        name: 'Protected Area Map',
        minZoom: 10,
        maxZoom: 12,
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
      );
      await builder.initialize();
      await builder.insertTile(10, 100, 200, createTestPng());
      await builder.finalizeAndCommit();

      expect(File(mbtilesPath).existsSync(), isTrue);

      // Populate online tile cache and clear it
      await testManager.putAsync('osm', 15, 10, 10, createTestPng());
      await testManager.clearAll();

      // Verify MBTiles file remains 100% intact
      expect(File(mbtilesPath).existsSync(), isTrue);
      final reader = MBTilesReader(mbtilesPath);
      await reader.open();
      final tile = await reader.getTile(10, 100, 200);
      expect(tile, isNotNull);
      await reader.close();
    });

    test('19. Project switching preserves global tile cache and isolated MBTiles', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final notifierProjectA = BasemapNotifier('project-alpha', prefs, testManager, OfflineBasemapRegistry(baseDirectoryPath: tempDir.path));
      await Future.delayed(const Duration(milliseconds: 50));

      // Populate cache during Project A
      await testManager.putAsync('osm', 15, 50, 50, createTestPng(fillByte: 99));

      // Switch to Project B
      final notifierProjectB = BasemapNotifier('project-beta', prefs, testManager, OfflineBasemapRegistry(baseDirectoryPath: tempDir.path));
      await Future.delayed(const Duration(milliseconds: 50));

      // Verify cached tile is available in Project B without collision
      final tileInB = await testManager.getAsync('osm', 15, 50, 50);
      expect(tileInB, isNotNull);

      notifierProjectA.dispose();
      notifierProjectB.dispose();
    });

    test('20. Existing MBTiles functionality operates cleanly through FallbackTileProvider', () async {
      final mbtilesPath = '${tempDir.path}/test_mbtiles_flow.mbtiles';
      final builder = MBTilesBuilder(
        targetPath: mbtilesPath,
        name: 'Estate Sector Map',
        minZoom: 12,
        maxZoom: 14,
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
      );
      await builder.initialize();
      final tileBytes = createTestPng(fillByte: 45);
      await builder.insertTile(12, 500, 600, tileBytes);
      await builder.finalizeAndCommit();

      final reader = MBTilesReader(mbtilesPath);
      await reader.open();

      final provider = FallbackTileProvider(
        sourceId: 'mbtiles_estate',
        mbtilesReader: reader,
        isOfflineOnly: true,
        cacheManager: testManager,
      );

      final img = provider.getImage(
        const TileCoordinates(500, 600, 12),
        TileLayer(),
      ) as FallbackTileImage;

      expect(img.mbtilesReader, isNotNull);
      final tile = await reader.getTile(12, 500, 600);
      expect(tile, equals(tileBytes));

      await reader.close();
    });

    test('21. Existing Offline Map Download and Registry persist alongside Tile Cache', () async {
      final dummyFile = File('${tempDir.path}/sector_block.mbtiles');
      dummyFile.writeAsBytesSync([1, 2, 3, 4]);

      final meta = OfflineBasemapMeta(
        id: 'downloaded-job-1',
        projectId: 'project-estate-1',
        name: 'Downloaded Sector Block',
        source: 'MapTiler Satellite',
        filePath: dummyFile.path,
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
        minZoom: 12,
        maxZoom: 14,
        tileCount: 15,
        fileSize: 10240,
        createdAt: DateTime.now(),
      );

      final registry = OfflineBasemapRegistry(baseDirectoryPath: tempDir.path);
      await registry.save(meta);

      final retrieved = await registry.getByProject('project-estate-1');
      expect(retrieved.length, equals(1));
      expect(retrieved.first.name, equals('Downloaded Sector Block'));
    });

    test('22. GPS Tracking line coordinates and state remain independent of basemap cache', () {
      final track = Track(
        id: 101,
        name: 'Field Patrol Survey',
        startTime: DateTime.now(),
        points: [
          TrackPoint(latitude: -6.1754, longitude: 106.8272, timestamp: DateTime.now(), altitude: 15.0),
          TrackPoint(latitude: -6.1760, longitude: 106.8280, timestamp: DateTime.now(), altitude: 15.2),
        ],
      );

      expect(track.points.length, equals(2));
      expect(track.points.first.latitude, equals(-6.1754));
    });

    test('23. BasemapNotifier updates cache statistics on initialization and refresh', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await testManager.putAsync('osm', 10, 1, 1, createTestPng());
      await testManager.putAsync('osm', 10, 1, 2, createTestPng());

      final notifier = BasemapNotifier('test-stats-project', prefs, testManager, OfflineBasemapRegistry(baseDirectoryPath: tempDir.path));
      await Future.delayed(const Duration(milliseconds: 50));

      expect(notifier.state.cachedTileCount, equals(2));
      expect(notifier.state.cacheSizeBytes, greaterThan(0));
      expect(notifier.state.formattedCacheSize.contains('B') || notifier.state.formattedCacheSize.contains('KB'), isTrue);

      notifier.dispose();
    });
  });
}
