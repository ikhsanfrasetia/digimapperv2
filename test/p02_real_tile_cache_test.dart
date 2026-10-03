import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:geotrack/features/settings/presentation/screens/settings_screen.dart';
import 'package:geotrack/features/map/domain/providers/basemap_provider.dart';
import 'package:geotrack/features/map/domain/models/basemap_state.dart';
import 'package:geotrack/features/map/data/persistent_tile_cache_store.dart';
import 'package:geotrack/features/map/data/tile_cache_manager.dart';
import 'package:geotrack/features/map/domain/services/offline_basemap_registry.dart';
import 'package:geotrack/features/map/data/mbtiles_builder.dart';
import 'package:geotrack/features/map/domain/models/offline_basemap_meta.dart';
import 'helpers/test_db_helper.dart';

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

class FakeBasemapNotifier extends StateNotifier<BasemapState> implements BasemapNotifier {
  bool clearTileCacheCalled = false;

  FakeBasemapNotifier(super.initial);

  @override
  Future<void> clearTileCache({String? sourceId}) async {
    clearTileCacheCalled = true;
    state = state.copyWith(cacheSizeBytes: 0, cachedTileCount: 0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory tempDir;

  setUpAll(() {
    TestDbHelper.initTestSqflite();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('p02_tile_cache_test_');
    SharedPreferences.setMockInitialValues({'PHASE27_1_TILE_CACHE_HARDENING_APPLIED': true});
  });

  tearDown(() async {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('P0.2 — Unit Tests: BasemapState Cache Formatting', () {
    test('TEST 01 & 04: BasemapState formats 0 bytes as "0 B" and count as 0', () {
      const state = BasemapState(cacheSizeBytes: 0, cachedTileCount: 0);
      expect(state.formattedCacheSize, equals('0 B'));
      expect(state.cachedTileCount, equals(0));
    });

    test('TEST 02, 03, 05: BasemapState formats populated cache metrics correctly', () {
      const stateKb = BasemapState(cacheSizeBytes: 2048, cachedTileCount: 4);
      expect(stateKb.formattedCacheSize, equals('2.0 KB'));
      expect(stateKb.cachedTileCount, equals(4));

      const stateMb = BasemapState(cacheSizeBytes: 8808038, cachedTileCount: 126);
      expect(stateMb.formattedCacheSize, equals('8.4 MB'));
      expect(stateMb.cachedTileCount, equals(126));
    });
  });

  group('P0.2 — Integration Tests: SettingsScreen UI & Purge Flow', () {
    testWidgets('TEST 01 & 04: Settings does not display hardcoded "12.4 MB" and shows "0 B (0 tile)" when empty', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));

      final fakeNotifier = FakeBasemapNotifier(
        const BasemapState(cacheSizeBytes: 0, cachedTileCount: 0),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            basemapProvider.overrideWith((ref) => fakeNotifier),
          ],
          child: const MaterialApp(
            home: SettingsScreen(),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));

      // Ensure "12.4 MB" is NOT present anywhere
      expect(find.textContaining('12.4 MB'), findsNothing);

      // Verify dynamic zero state
      expect(find.text('Penyimpanan Cache Saat Ini: 0 B (0 tile)'), findsOneWidget);
    });

    testWidgets('TEST 02, 03, 05: Settings reflects populated cache size and tile count from basemapProvider', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));

      final fakeNotifier = FakeBasemapNotifier(
        const BasemapState(cacheSizeBytes: 8808038, cachedTileCount: 126),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            basemapProvider.overrideWith((ref) => fakeNotifier),
          ],
          child: const MaterialApp(
            home: SettingsScreen(),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Penyimpanan Cache Saat Ini: 8.4 MB (126 tile)'), findsOneWidget);
    });

    testWidgets('TEST 06 & 07: Tap "Hapus Cache Tile Peta" shows confirmation dialog and Cancel retains cache', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));

      final fakeNotifier = FakeBasemapNotifier(
        const BasemapState(cacheSizeBytes: 5242880, cachedTileCount: 50),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            basemapProvider.overrideWith((ref) => fakeNotifier),
          ],
          child: const MaterialApp(
            home: SettingsScreen(),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));

      // Tap on Hapus Cache tile
      await tester.tap(find.text('Hapus Cache Tile Peta'));
      await tester.pump(const Duration(milliseconds: 100));

      // Verify dialog is shown
      expect(find.text('Hapus Cache Tile Peta?'), findsOneWidget);
      expect(find.textContaining('Semua tile peta online yang tersimpan secara lokal akan dihapus.'), findsOneWidget);
      expect(find.textContaining('File Peta Offline (MBTiles) dan data GIS/proyek TIDAK akan terhapus.'), findsOneWidget);

      // Tap "Batal"
      await tester.tap(find.text('Batal'));
      await tester.pump(const Duration(milliseconds: 100));

      // Verify dialog is dismissed and clearTileCache was NOT called
      expect(find.text('Hapus Cache Tile Peta?'), findsNothing);
      expect(fakeNotifier.clearTileCacheCalled, isFalse);
      expect(fakeNotifier.state.cachedTileCount, equals(50));
      expect(find.text('Penyimpanan Cache Saat Ini: 5.0 MB (50 tile)'), findsOneWidget);
    });

    testWidgets('TEST 08 & 09: Confirm on dialog triggers clearTileCache(), updates UI to 0 B (0 tile), and shows SnackBar', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));

      final fakeNotifier = FakeBasemapNotifier(
        const BasemapState(cacheSizeBytes: 5242880, cachedTileCount: 50),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            basemapProvider.overrideWith((ref) => fakeNotifier),
          ],
          child: const MaterialApp(
            home: SettingsScreen(),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));

      // Tap Hapus Cache Tile Peta
      await tester.tap(find.text('Hapus Cache Tile Peta'));
      await tester.pump(const Duration(milliseconds: 100));

      // Tap "Hapus Cache" in confirmation dialog
      await tester.tap(find.text('Hapus Cache'));
      await tester.pump(const Duration(milliseconds: 100));

      // Verify SnackBar
      expect(find.text('Cache tile peta berhasil dibersihkan'), findsOneWidget);

      // Verify notifier was invoked and state updated
      expect(fakeNotifier.clearTileCacheCalled, isTrue);
      expect(fakeNotifier.state.cachedTileCount, equals(0));
      expect(fakeNotifier.state.cacheSizeBytes, equals(0));

      // Verify UI updated
      expect(find.text('Penyimpanan Cache Saat Ini: 0 B (0 tile)'), findsOneWidget);
    });
  });

  group('P0.2 — Cache Purge Safety Boundaries (MBTiles & Project GIS Data)', () {
    test('TEST 10: MBTiles files and registry are NOT deleted or corrupted by clearTileCache()', () async {
      final cacheDir = Directory('${tempDir.path}/cache');
      final basemapDir = Directory('${tempDir.path}/basemaps');
      await cacheDir.create(recursive: true);
      await basemapDir.create(recursive: true);

      final store = PersistentTileCacheStore(customDirectoryPath: cacheDir.path);
      await store.init();
      final cacheManager = TileCacheManager(maxMemoryCacheSize: 10, store: store);

      // Add tile to cache
      await cacheManager.putAsync('osm', 1, 1, 1, createTestPng());

      // Create an actual MBTiles file
      final mbtilesPath = '${basemapDir.path}/project_offline_map.mbtiles';
      final builder = MBTilesBuilder(
        targetPath: mbtilesPath,
        name: 'Safe Offline Map',
        minZoom: 0,
        maxZoom: 2,
        bounds: LatLngBounds(const LatLng(-85.0, -180.0), const LatLng(85.0, 180.0)),
      );
      await builder.initialize();
      await builder.insertTile(0, 0, 0, createTestPng());
      await builder.finalizeAndCommit();

      expect(File(mbtilesPath).existsSync(), isTrue);

      // Register offline map in registry
      final registry = OfflineBasemapRegistry(baseDirectoryPath: basemapDir.path);
      final meta = OfflineBasemapMeta(
        id: 'meta_safe_01',
        projectId: 'project_safe',
        name: 'Safe Offline Map',
        source: 'osm',
        filePath: mbtilesPath,
        bounds: LatLngBounds(const LatLng(-85.0, -180.0), const LatLng(85.0, 180.0)),
        minZoom: 0,
        maxZoom: 2,
        tileCount: 1,
        fileSize: File(mbtilesPath).lengthSync(),
        createdAt: DateTime.now(),
      );
      await registry.register(meta);

      // Verify registry has it
      var maps = await registry.loadByProject('project_safe');
      expect(maps.length, equals(1));

      // Perform clearTileCache through notifier
      final prefs = await SharedPreferences.getInstance();
      final notifier = BasemapNotifier('project_safe', prefs, cacheManager);
      await notifier.clearTileCache();

      // Cache is cleared
      expect(notifier.state.cachedTileCount, equals(0));
      expect(await cacheManager.getDiskCachedTileCount(), equals(0));

      // MBTiles file is PRESERVED
      expect(File(mbtilesPath).existsSync(), isTrue);
      expect(File(mbtilesPath).lengthSync(), greaterThan(0));

      // Registry entry is PRESERVED
      maps = await registry.loadByProject('project_safe');
      expect(maps.length, equals(1));
      expect(maps.first.filePath, equals(mbtilesPath));

      await store.close();
      notifier.dispose();
    });

    test('TEST 11: GIS/project SQLite database and non-cache files are NOT touched by clearAll()', () async {
      final cacheDir = Directory('${tempDir.path}/cache');
      final projectDir = Directory('${tempDir.path}/projects');
      await cacheDir.create(recursive: true);
      await projectDir.create(recursive: true);

      final store = PersistentTileCacheStore(customDirectoryPath: cacheDir.path);
      await store.init();
      final cacheManager = TileCacheManager(maxMemoryCacheSize: 10, store: store);

      // Simulate a project GIS database file
      final dummyGisDb = File('${projectDir.path}/tracks.db');
      await dummyGisDb.writeAsString('CRITICAL_GIS_PROJECT_DATA');

      // Populate cache
      await cacheManager.putAsync('osm', 5, 10, 20, createTestPng());
      expect(await cacheManager.getDiskCachedTileCount(), equals(1));

      // Purge cache
      await cacheManager.clearAll();

      // Cache is 0
      expect(await cacheManager.getDiskCachedTileCount(), equals(0));

      // Project database is completely untouched
      expect(dummyGisDb.existsSync(), isTrue);
      expect(await dummyGisDb.readAsString(), equals('CRITICAL_GIS_PROJECT_DATA'));

      await store.close();
    });
  });
}
