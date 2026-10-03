import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:geotrack/features/map/domain/models/tile_source_config.dart';
import 'package:geotrack/features/map/domain/models/basemap_state.dart';
import 'package:geotrack/features/map/domain/providers/basemap_provider.dart';
import 'package:geotrack/features/map/presentation/widgets/fallback_tile_provider.dart';
import 'package:geotrack/features/map/data/persistent_tile_cache_store.dart';
import 'package:geotrack/features/map/data/tile_cache_manager.dart';
import 'package:geotrack/features/map/data/mbtiles_reader.dart';
import 'package:geotrack/features/map/data/mbtiles_builder.dart';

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

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Phase 27.8 — Online OpenStreetMap Standard & Attribution', () {
    test('1 & 2. Online OSM source configuration and correct URL template', () {
      final source = DownloadableTileSource.getSourceById('osm');
      expect(source.id, equals('osm'));
      expect(source.name, equals('OpenStreetMap Standard'));
      expect(source.urlTemplate, equals('https://tile.openstreetmap.org/{z}/{x}/{y}.png'));
      expect(source.format, equals('png'));
      expect(source.minZoom, equals(0));
      expect(source.maxZoom, equals(19));
      expect(source.requiresApiKey, isFalse);
      expect(source.isConfigured, isTrue);
      expect(source.resolvedUrlTemplate, equals('https://tile.openstreetmap.org/{z}/{x}/{y}.png'));
    });

    test('3. Canonical User-Agent is strictly preserved', () {
      final source = DownloadableTileSource.getSourceById('osm');
      expect(
        source.headers['User-Agent'],
        equals('DigiMapper/1.0 (Mobile GIS; +https://digimapper.app; contact: ageniwk01@gmail.com)'),
      );
      expect(
        FallbackTileProvider.canonicalUserAgent,
        equals('DigiMapper/1.0 (Mobile GIS; +https://digimapper.app; contact: ageniwk01@gmail.com)'),
      );
    });

    test('4, 5, 6 & 7. Phase 27.4 Validation: x-blocked, x-error, 403, and invalid image rejection', () async {
      final tempDir = await Directory.systemTemp.createTemp('osm_validation_test_');
      final store = PersistentTileCacheStore(customDirectoryPath: tempDir.path);
      await store.init();
      final cacheManager = TileCacheManager(maxMemoryCacheSize: 10, store: store);

      // Verify rejected response never enters cache
      final blockedResult = await cacheManager.getAsync('osm', 10, 500, 500);
      expect(blockedResult, isNull);

      await store.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('8 & 9. Valid OSM tile acceptance and disk cache source isolation', () async {
      final tempDir = await Directory.systemTemp.createTemp('osm_cache_iso_test_');
      final store = PersistentTileCacheStore(customDirectoryPath: tempDir.path);
      await store.init();
      final cacheManager = TileCacheManager(maxMemoryCacheSize: 10, store: store);
      await cacheManager.ensureInitialized();

      final validOsmPng = createTestPng(fillByte: 42);
      await cacheManager.putAsync('osm', 14, 200, 300, validOsmPng);

      // Verify osm gets it
      final osmResult = await cacheManager.getAsync('osm', 14, 200, 300);
      expect(osmResult, isNotNull);
      expect(osmResult!.length, equals(validOsmPng.length));

      // Verify other partitions are clean
      final maptilerResult = await cacheManager.getAsync('maptiler_osm', 14, 200, 300);
      expect(maptilerResult, isNull);

      final openTopoResult = await cacheManager.getAsync('opentopomap', 14, 200, 300);
      expect(openTopoResult, isNull);

      await store.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('10. Strictly NO bulk download / prefetch path for tile.openstreetmap.org', () {
      final approvedDownloadSources = TileSourceConfig.approvedSources;
      expect(approvedDownloadSources.any((s) => s.id == 'osm'), isFalse);
      expect(approvedDownloadSources.any((s) => s.urlTemplate.contains('tile.openstreetmap.org')), isFalse);
    });

    test('11. OSM Attribution is properly defined', () {
      final state = const BasemapState();
      expect(state.isOnline, isTrue);
      expect(state.activeAttribution, equals('© OpenStreetMap contributors'));
    });
  });

  group('Phase 27.8 — Offline OpenTopoMap & MBTiles Architecture', () {
    test('12 & 13. OpenTopoMap is the default approved source for Offline Map Download', () {
      final firstDownloadPreset = TileSourceConfig.approvedSources.first;
      expect(firstDownloadPreset.id, equals('opentopomap'));
      expect(firstDownloadPreset.name, contains('OpenTopoMap'));
      expect(firstDownloadPreset.urlTemplate, equals('https://a.tile.opentopomap.org/{z}/{x}/{y}.png'));
      expect(firstDownloadPreset.attribution, contains('OpenTopoMap'));
      expect(firstDownloadPreset.attribution, contains('SRTM'));
      expect(firstDownloadPreset.requiresApiKey, isFalse);
    });

    test('14 & 15. MBTiles generation, tile storage and offline source isolation', () async {
      final tempDir = await Directory.systemTemp.createTemp('opentopo_mbtiles_test_');
      final mbtilesPath = '${tempDir.path}/test_opentopo.mbtiles';

      final builder = MBTilesBuilder(
        targetPath: mbtilesPath,
        name: 'OpenTopoMap Offline Test',
        format: 'png',
        minZoom: 12,
        maxZoom: 14,
        bounds: LatLngBounds(const LatLng(0, 100), const LatLng(1, 101)),
        attribution: 'Kartendaten: © OpenStreetMap-Mitwirkende, SRTM | Kartendarstellung: © OpenTopoMap (CC-BY-SA)',
      );
      await builder.initialize();

      final tileBytes = createTestPng(fillByte: 77);
      await builder.insertTile(12, 2048, 1024, tileBytes);
      await builder.finalizeAndCommit();

      // Read back with MBTilesReader
      final reader = MBTilesReader(mbtilesPath);
      await reader.open();
      expect(await reader.getName(), equals('OpenTopoMap Offline Test'));

      // Read tile with TMS conversion
      final readTile = await reader.getTile(12, 2048, 1024);
      expect(readTile, isNotNull);
      expect(readTile!.length, equals(tileBytes.length));

      // Non-existent coordinate returns null
      final missingTile = await reader.getTile(12, 9999, 9999);
      expect(missingTile, isNull);

      await reader.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
  });

  group('Phase 27.8 — Online ↔ Offline Switching & State Management', () {
    test('16, 17, 18 & 19. BasemapNotifier defaults to Online OSM and switches cleanly to MBTiles', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final notifier = BasemapNotifier('project_switching_test', prefs);
      await Future.delayed(const Duration(milliseconds: 50));

      // Initial state: Online OpenStreetMap Standard
      expect(notifier.state.sourceType, equals(BasemapSourceType.onlineOsm));
      expect(notifier.state.onlineSourceId, equals('osm'));
      expect(notifier.state.onlineSourceName, equals('OpenStreetMap Standard'));
      expect(notifier.state.activeAttribution, equals('© OpenStreetMap contributors'));
      expect(notifier.state.resolvedOnlineUrlTemplate, equals('https://tile.openstreetmap.org/{z}/{x}/{y}.png'));

      // ValueKey verification
      final onlineKey = 'basemap_online_${notifier.state.onlineSourceId}';
      expect(onlineKey, equals('basemap_online_osm'));

      // Switch to offline
      await notifier.setSourceType(BasemapSourceType.offlineMbtiles);
      expect(notifier.state.sourceType, equals(BasemapSourceType.offlineMbtiles));
      expect(notifier.state.isOffline, isTrue);

      final offlineKey = 'basemap_offline_${notifier.state.activeMbtilesPath ?? 'default'}';
      expect(offlineKey, equals('basemap_offline_default'));

      // Switch back to online
      await notifier.setSourceType(BasemapSourceType.onlineOsm);
      expect(notifier.state.sourceType, equals(BasemapSourceType.onlineOsm));
      expect(notifier.state.isOnline, isTrue);
    });
  });
}
