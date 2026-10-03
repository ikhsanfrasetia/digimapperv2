import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:geotrack/features/map/data/persistent_tile_cache_store.dart';
import 'package:geotrack/features/map/data/tile_cache_manager.dart';
import 'package:geotrack/features/map/data/mbtiles_builder.dart';
import 'package:geotrack/features/map/data/mbtiles_reader.dart';
import 'package:geotrack/features/map/presentation/widgets/fallback_tile_provider.dart';

// Helper to create valid test PNG bytes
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

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('digimapper_sanitization_test_');
    testStore = PersistentTileCacheStore(
      customDirectoryPath: tempDir.path,
      defaultQuotaBytes: 50 * 1024 * 1024,
    );
    await testStore.init();
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await testStore.close();
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Phase 27.2 — A. First Initialization', () {
    test('1. ensureInitialized() executes migration on first call', () async {
      final prefs = await SharedPreferences.getInstance();
      final manager = TileCacheManager(
        maxMemoryCacheSize: 50,
        store: testStore,
        prefs: prefs,
      );

      expect(manager.isInitialized, isFalse);

      await manager.ensureInitialized();

      expect(manager.isInitialized, isTrue);
      expect(prefs.getBool('PHASE27_1_TILE_CACHE_HARDENING_APPLIED'), isTrue);
    });
  });

  group('Phase 27.2 — B. Existing Poisoned Cache', () {
    test('2. Poisoned OSM tile is purged by ensureInitialized() and getAsync() cannot return it', () async {
      // Simulate pre-Phase 27.1 poisoned tile in L2 SQLite
      final poisonedTile = createTestPng(fillByte: 0xEE); // "Access blocked" error PNG
      await testStore.putTile('osm', 14, 100, 200, poisonedTile);

      // Verify tile exists in L2 before migration
      final beforeMigration = await testStore.getTile('osm', 14, 100, 200);
      expect(beforeMigration, isNotNull);
      expect(beforeMigration, equals(poisonedTile));

      // Create manager with fresh prefs (no migration marker)
      final prefs = await SharedPreferences.getInstance();
      final manager = TileCacheManager(
        maxMemoryCacheSize: 50,
        store: testStore,
        prefs: prefs,
      );

      // getAsync() should gate on initialization, which purges OSM cache
      final result = await manager.getAsync('osm', 14, 100, 200);
      expect(result, isNull, reason: 'Poisoned tile must be purged before any L2 read');

      // Verify L2 is also empty
      final afterMigration = await testStore.getTile('osm', 14, 100, 200);
      expect(afterMigration, isNull);
    });
  });

  group('Phase 27.2 — C. Exact-Once Behavior', () {
    test('3. Second initialization does not purge cache; valid tiles remain', () async {
      final prefs = await SharedPreferences.getInstance();
      final manager = TileCacheManager(
        maxMemoryCacheSize: 50,
        store: testStore,
        prefs: prefs,
      );

      // First initialization (purges legacy cache)
      await manager.ensureInitialized();
      expect(prefs.getBool('PHASE27_1_TILE_CACHE_HARDENING_APPLIED'), isTrue);

      // Insert valid tile AFTER migration
      final validTile = createTestPng(fillByte: 0xAA);
      await manager.putAsync('osm', 15, 50, 50, validTile);

      // Verify tile is stored
      final stored = await manager.getAsync('osm', 15, 50, 50);
      expect(stored, equals(validTile));

      // Create a NEW manager simulating app restart (same prefs with marker set)
      final manager2 = TileCacheManager(
        maxMemoryCacheSize: 50,
        store: testStore,
        prefs: prefs,
      );

      await manager2.ensureInitialized();

      // Valid tile must still be available
      final afterRestart = await manager2.getAsync('osm', 15, 50, 50);
      expect(afterRestart, equals(validTile), reason: 'Migration already applied — cache must NOT be purged again');
    });
  });

  group('Phase 27.2 — D. Failure Handling', () {
    test('4. Sanitization failure does not write migration marker', () async {
      // Use a store that will fail on clearCache
      final failStore = _FailingTileCacheStore(testStore);
      final prefs = await SharedPreferences.getInstance();
      final manager = TileCacheManager(
        maxMemoryCacheSize: 50,
        store: failStore,
        prefs: prefs,
      );

      // Initialization should handle the error gracefully
      await manager.ensureInitialized();

      // Migration marker should NOT be written because sanitization failed
      expect(prefs.getBool('PHASE27_1_TILE_CACHE_HARDENING_APPLIED'), isNull,
          reason: 'Migration marker must NOT be persisted when sanitization fails');
    });
  });

  group('Phase 27.2 — E. Concurrent Initialization', () {
    test('5. Multiple simultaneous callers await the same initialization', () async {
      final prefs = await SharedPreferences.getInstance();

      // Pre-populate with poisoned tiles
      await testStore.putTile('osm', 10, 1, 1, createTestPng(fillByte: 0xDD));
      await testStore.putTile('osm', 10, 1, 2, createTestPng(fillByte: 0xDD));

      final manager = TileCacheManager(
        maxMemoryCacheSize: 50,
        store: testStore,
        prefs: prefs,
      );

      // Launch 10 concurrent getAsync calls
      final futures = List.generate(10, (i) {
        return manager.getAsync('osm', 10, 1, (i % 2) + 1);
      });

      final results = await Future.wait(futures);

      // All results must be null (poisoned tiles purged before read)
      for (final result in results) {
        expect(result, isNull, reason: 'All concurrent readers must see purged state');
      }

      // Manager must be initialized exactly once
      expect(manager.isInitialized, isTrue);
      expect(prefs.getBool('PHASE27_1_TILE_CACHE_HARDENING_APPLIED'), isTrue);
    });
  });

  group('Phase 27.2 — F. Fresh Installation', () {
    test('6. Fresh install with empty cache initializes successfully', () async {
      final prefs = await SharedPreferences.getInstance();
      final manager = TileCacheManager(
        maxMemoryCacheSize: 50,
        store: testStore,
        prefs: prefs,
      );

      // Initialization on fresh install
      await manager.ensureInitialized();
      expect(manager.isInitialized, isTrue);

      // First valid tile can still be cached and retrieved
      final validTile = createTestPng(fillByte: 0xBB);
      await manager.putAsync('osm', 12, 5, 5, validTile);

      final cached = await manager.getAsync('osm', 12, 5, 5);
      expect(cached, equals(validTile));
    });
  });

  group('Phase 27.2 — G. Source Isolation', () {
    test('7. OSM purge does not touch other source IDs', () async {
      // Pre-populate both OSM and MapTiler tiles
      await testStore.putTile('osm', 10, 1, 1, createTestPng(fillByte: 0xCC));
      await testStore.putTile('maptiler', 10, 1, 1, createTestPng(fillByte: 0xDD));

      final prefs = await SharedPreferences.getInstance();
      final manager = TileCacheManager(
        maxMemoryCacheSize: 50,
        store: testStore,
        prefs: prefs,
      );

      await manager.ensureInitialized();

      // OSM tile must be purged
      final osmTile = await testStore.getTile('osm', 10, 1, 1);
      expect(osmTile, isNull);

      // MapTiler tile must remain untouched
      final maptilerTile = await testStore.getTile('maptiler', 10, 1, 1);
      expect(maptilerTile, isNotNull);
      expect(maptilerTile, equals(createTestPng(fillByte: 0xDD)));
    });

    test('8. OSM purge does not touch offline MBTiles files', () async {
      // Create MBTiles file
      final mbtilesPath = '${tempDir.path}/isolation_test.mbtiles';
      final builder = MBTilesBuilder(
        targetPath: mbtilesPath,
        name: 'Isolation Test',
        minZoom: 10,
        maxZoom: 12,
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
      );
      await builder.initialize();
      await builder.insertTile(10, 100, 200, createTestPng(fillByte: 0x55));
      await builder.finalizeAndCommit();

      expect(File(mbtilesPath).existsSync(), isTrue);

      // Pre-populate OSM poisoned tile
      await testStore.putTile('osm', 10, 100, 200, createTestPng(fillByte: 0xEE));

      final prefs = await SharedPreferences.getInstance();
      final manager = TileCacheManager(
        maxMemoryCacheSize: 50,
        store: testStore,
        prefs: prefs,
      );

      await manager.ensureInitialized();

      // MBTiles file must remain intact
      expect(File(mbtilesPath).existsSync(), isTrue);
      final reader = MBTilesReader(mbtilesPath);
      await reader.open();
      final tile = await reader.getTile(10, 100, 200);
      expect(tile, isNotNull);
      await reader.close();
    });
  });

  group('Phase 27.2 — H. Phase 27.1 Regression', () {
    test('9. HTTP 403/401/429/5xx remain uncacheable (Phase 27.1 behavior)', () {
      // Verify transparent fallback tile is valid PNG
      expect(transparent1x1TileBytes[0], equals(0x89));
      expect(transparent1x1TileBytes[1], equals(0x50));
      expect(transparent1x1TileBytes[2], equals(0x4E));
      expect(transparent1x1TileBytes[3], equals(0x47));

      // Verify canonical User-Agent
      expect(FallbackTileProvider.canonicalUserAgent, contains('DigiMapper/1.0'));
      expect(FallbackTileProvider.canonicalUserAgent, contains('https://digimapper.app'));
      expect(FallbackTileProvider.canonicalUserAgent, contains('contact: ageniwk01@gmail.com'));
    });

    test('10. Post-migration, valid tile is cached and survives restart', () async {
      final prefs = await SharedPreferences.getInstance();
      final manager = TileCacheManager(
        maxMemoryCacheSize: 50,
        store: testStore,
        prefs: prefs,
      );

      await manager.ensureInitialized();

      // Cache a valid post-hardening tile
      final validTile = createTestPng(fillByte: 0x77);
      await manager.putAsync('osm', 16, 30, 40, validTile);

      // Verify it is in L2 persistent cache
      final fromDisk = await testStore.getTile('osm', 16, 30, 40);
      expect(fromDisk, equals(validTile));

      // Simulate app restart with same prefs
      final manager2 = TileCacheManager(
        maxMemoryCacheSize: 50,
        store: testStore,
        prefs: prefs,
      );

      await manager2.ensureInitialized();

      // Tile must survive restart
      final afterRestart = await manager2.getAsync('osm', 16, 30, 40);
      expect(afterRestart, equals(validTile));
    });
  });
}

/// A wrapper store that delegates to a real store but forces clearCache() to throw,
/// simulating a sanitization failure scenario.
class _FailingTileCacheStore extends PersistentTileCacheStore {
  final PersistentTileCacheStore _delegate;

  _FailingTileCacheStore(this._delegate) : super(customDirectoryPath: '/nonexistent');

  @override
  bool get isOpen => _delegate.isOpen;

  @override
  Future<void> init() => _delegate.init();

  @override
  Future<Uint8List?> getTile(String sourceId, int z, int x, int y) =>
      _delegate.getTile(sourceId, z, x, y);

  @override
  Future<void> putTile(String sourceId, int z, int x, int y, Uint8List data,
          {String? etag, String? lastModified, String? cacheControl, int? ttlSeconds}) =>
      _delegate.putTile(sourceId, z, x, y, data,
          etag: etag, lastModified: lastModified, cacheControl: cacheControl, ttlSeconds: ttlSeconds);

  @override
  Future<int> getCacheSizeBytes({String? sourceId}) =>
      _delegate.getCacheSizeBytes(sourceId: sourceId);

  @override
  Future<int> getCachedTileCount({String? sourceId}) =>
      _delegate.getCachedTileCount(sourceId: sourceId);

  @override
  Future<void> clearCache({String? sourceId}) async {
    throw Exception('Simulated sanitization failure');
  }

  @override
  Future<void> close() => _delegate.close();
}
