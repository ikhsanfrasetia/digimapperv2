import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:geotrack/features/map/data/mbtiles_reader.dart';
import 'package:geotrack/features/map/data/tile_cache_manager.dart';
import 'package:geotrack/features/map/domain/models/basemap_state.dart';
import 'package:geotrack/features/map/domain/providers/basemap_provider.dart';
import 'package:geotrack/features/map/domain/providers/layer_manager_provider.dart';
import 'package:geotrack/features/map/presentation/widgets/mbtiles_tile_provider.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'helpers/test_db_helper.dart';

Future<String> createTestMBTiles({
  required Directory dir,
  required String filename,
  String name = 'Kebun Sawit Sei Putih (High-Res)',
  String format = 'png',
  String bounds = '98.5,3.5,98.8,3.8',
  String minZoom = '10',
  String maxZoom = '19',
  bool includeTiles = true,
}) async {
  final filePath = p.join(dir.path, filename);
  final db = await databaseFactoryFfi.openDatabase(
    filePath,
    options: OpenDatabaseOptions(
      version: 1,
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE metadata (name TEXT, value TEXT)');
        await db.rawInsert('INSERT INTO metadata (name, value) VALUES (?, ?)', ['name', name]);
        await db.rawInsert('INSERT INTO metadata (name, value) VALUES (?, ?)', ['format', format]);
        await db.rawInsert('INSERT INTO metadata (name, value) VALUES (?, ?)', ['bounds', bounds]);
        await db.rawInsert('INSERT INTO metadata (name, value) VALUES (?, ?)', ['minzoom', minZoom]);
        await db.rawInsert('INSERT INTO metadata (name, value) VALUES (?, ?)', ['maxzoom', maxZoom]);

        if (includeTiles) {
          await db.execute(
            'CREATE TABLE tiles (zoom_level INTEGER, tile_column INTEGER, tile_row INTEGER, tile_data BLOB)',
          );
          final dummyPng = Uint8List.fromList([
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
            0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
            0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
            0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
            0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
            0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82
          ]);
          // TMS y for z=15, y_xyz=15000 -> y_tms = (2^15 - 1) - 15000 = 32767 - 15000 = 17767
          await db.rawInsert(
            'INSERT INTO tiles (zoom_level, tile_column, tile_row, tile_data) VALUES (?, ?, ?, ?)',
            [15, 25000, 17767, dummyPng],
          );
        }
      },
    ),
  );
  await db.close();
  return filePath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDbHelper.initTestSqflite();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('offline_basemap_tests_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tempDir.path);
  });

  tearDownAll(() async {
    await TileCacheManager.instance.store.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('PHASE 13: OFFLINE BASEMAP & MBTILES PIPELINE TESTS', () {
    test('TEST 01: Default basemap state initializes as online OSM without crashing', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final notifier = BasemapNotifier('test-project-01', prefs);
      while (notifier.state.isLoading) {
        await Future.delayed(const Duration(milliseconds: 10));
      }

      expect(notifier.state.sourceType, equals(BasemapSourceType.onlineOsm));
      expect(notifier.state.isOnline, isTrue);
      expect(notifier.state.isOffline, isFalse);
      expect(notifier.state.activeMbtilesPath, isNull);
      expect(notifier.state.reader, isNull);
      expect(notifier.state.hasActiveMbtiles, isFalse);
      expect(notifier.state.isLoading, isFalse);
      notifier.dispose();
    });

    test('TEST 02: MBTiles selection, opening, metadata parsing, and TMS query', () async {
      final mbtilesPath = await createTestMBTiles(
        dir: tempDir,
        filename: 'sei_putih_test.mbtiles',
        name: 'Sei Putih High Resolution',
        minZoom: '12',
        maxZoom: '18',
        bounds: '98.60,3.50,98.75,3.65',
      );

      final reader = MBTilesReader(mbtilesPath);
      await reader.open();
      expect(reader.isOpen, isTrue);

      final name = await reader.getName();
      expect(name, equals('Sei Putih High Resolution'));

      final minZ = await reader.getMinZoom();
      final maxZ = await reader.getMaxZoom();
      expect(minZ, equals(12));
      expect(maxZ, equals(18));

      final bounds = await reader.getBounds();
      expect(bounds, isNotNull);
      expect(bounds!.southWest.latitude, closeTo(3.50, 0.001));
      expect(bounds.northEast.longitude, closeTo(98.75, 0.001));

      // Query tile with XYZ coordinates (z=15, x=25000, y=15000)
      final tileBytes = await reader.getTile(15, 25000, 15000);
      expect(tileBytes, isNotNull);
      expect(tileBytes!.length, greaterThan(10));

      // Query missing tile returns null safely
      final missingTile = await reader.getTile(15, 99999, 99999);
      expect(missingTile, isNull);

      await reader.close();
      expect(reader.isOpen, isFalse);
    });

    test('TEST 03: MBTiles persistence saves active path and source in SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final mbtilesPath = await createTestMBTiles(
        dir: tempDir,
        filename: 'persist_test.mbtiles',
      );

      final notifier = BasemapNotifier('project-alpha-uuid', prefs);
      final loaded = await notifier.loadMbtiles(
        mbtilesPath,
        copyToAppStorage: false,
        setAsActive: true,
      );

      expect(loaded, isTrue);
      expect(notifier.state.sourceType, equals(BasemapSourceType.offlineMbtiles));
      expect(notifier.state.activeMbtilesPath, equals(mbtilesPath));
      expect(notifier.state.hasActiveMbtiles, isTrue);

      // Verify SharedPreferences persistence
      expect(prefs.getString('basemap_source_type_project-alpha-uuid'), equals('offlineMbtiles'));
      expect(prefs.getString('basemap_mbtiles_path_project-alpha-uuid'), equals(mbtilesPath));

      notifier.dispose();
    });

    test('TEST 04: App restart / reload simulation automatically restores saved MBTiles', () async {
      final mbtilesPath = await createTestMBTiles(
        dir: tempDir,
        filename: 'restart_test.mbtiles',
        name: 'Restart Restored Map',
      );

      SharedPreferences.setMockInitialValues({
        'basemap_source_type_project-alpha-uuid': 'offlineMbtiles',
        'basemap_mbtiles_path_project-alpha-uuid': mbtilesPath,
      });
      final prefs = await SharedPreferences.getInstance();

      // Simulate new session startup
      final newSessionNotifier = BasemapNotifier('project-alpha-uuid', prefs);
      // Wait for async initialization
      await Future.delayed(const Duration(milliseconds: 100));

      expect(newSessionNotifier.state.sourceType, equals(BasemapSourceType.offlineMbtiles));
      expect(newSessionNotifier.state.activeMbtilesPath, equals(mbtilesPath));
      expect(newSessionNotifier.state.activeMbtilesName, equals('Restart Restored Map'));
      expect(newSessionNotifier.state.reader, isNotNull);
      expect(newSessionNotifier.state.hasActiveMbtiles, isTrue);

      newSessionNotifier.dispose();
    });

    test('TEST 05: Offline mode selection activates MBTilesTileProvider with LRU Cache', () async {
      final mbtilesPath = await createTestMBTiles(
        dir: tempDir,
        filename: 'cache_test.mbtiles',
      );
      final reader = MBTilesReader(mbtilesPath);
      await reader.open();

      final provider = MBTilesTileProvider(reader);
      expect(provider.cache, isA<TileCacheManager>());

      // Test TileCacheManager LRU behavior
      final testData = Uint8List.fromList([1, 2, 3, 4]);
      provider.cache.put(15, 100, 200, testData);
      expect(provider.cache.get(15, 100, 200), equals(testData));
      expect(provider.cache.get(15, 999, 999), isNull);

      provider.cache.clear();
      expect(provider.cache.get(15, 100, 200), isNull);

      await reader.close();
    });

    test('TEST 06: Offline + no MBTiles renders safe fallback without crashing', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final notifier = BasemapNotifier('test-no-mbtiles', prefs);
      await Future.delayed(const Duration(milliseconds: 50));

      await notifier.setSourceType(BasemapSourceType.offlineMbtiles);
      expect(notifier.state.sourceType, equals(BasemapSourceType.offlineMbtiles));
      expect(notifier.state.reader, isNull);
      expect(notifier.state.hasActiveMbtiles, isFalse);

      notifier.dispose();
    });

    test('TEST 07: Online mode toggles back to OSM cleanly', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final notifier = BasemapNotifier('test-toggle', prefs);
      await Future.delayed(const Duration(milliseconds: 50));

      await notifier.setSourceType(BasemapSourceType.offlineMbtiles);
      expect(notifier.state.isOffline, isTrue);

      await notifier.setSourceType(BasemapSourceType.onlineOsm);
      expect(notifier.state.isOnline, isTrue);
      expect(prefs.getString('basemap_source_type_test-toggle'), equals('onlineOsm'));

      notifier.dispose();
    });

    test('TEST 08: Invalid MBTiles (corrupted or missing "tiles" table) handled safely', () async {
      // Create SQLite file WITHOUT "tiles" table
      final invalidPath = await createTestMBTiles(
        dir: tempDir,
        filename: 'invalid_corrupt.mbtiles',
        includeTiles: false,
      );

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final notifier = BasemapNotifier('test-invalid', prefs);

      final success = await notifier.loadMbtiles(invalidPath, copyToAppStorage: false);
      expect(success, isFalse);
      expect(notifier.state.errorMessage, isNotNull);
      expect(notifier.state.errorMessage, contains('tiles'));
      expect(notifier.state.hasActiveMbtiles, isFalse);

      notifier.dispose();
    });

    test('TEST 09: Project Isolation ensures Basemap settings stay scoped to active project', () async {
      final pathA = await createTestMBTiles(dir: tempDir, filename: 'project_a.mbtiles', name: 'Project A Map');
      final pathB = await createTestMBTiles(dir: tempDir, filename: 'project_b.mbtiles', name: 'Project B Map');

      SharedPreferences.setMockInitialValues({
        'basemap_source_type_project-A': 'offlineMbtiles',
        'basemap_mbtiles_path_project-A': pathA,
        'basemap_source_type_project-B': 'offlineMbtiles',
        'basemap_mbtiles_path_project-B': pathB,
      });
      final prefs = await SharedPreferences.getInstance();

      final notifierA = BasemapNotifier('project-A', prefs);
      final notifierB = BasemapNotifier('project-B', prefs);
      await Future.delayed(const Duration(milliseconds: 100));

      expect(notifierA.state.activeMbtilesName, equals('Project A Map'));
      expect(notifierB.state.activeMbtilesName, equals('Project B Map'));
      expect(notifierA.state.activeMbtilesPath, equals(pathA));
      expect(notifierB.state.activeMbtilesPath, equals(pathB));

      notifierA.dispose();
      notifierB.dispose();
    });

    test('TEST 10: Tracking engine and GPS models run seamlessly alongside Basemap', () async {
      final container = ProviderContainer();
      final stats = container.read(trackingStatsProvider);
      expect(stats.status, equals(TrackingStatus.idle));
      expect(stats.distance, equals(0.0));

      // Verify layerManagerProvider integration
      final layerState = container.read(layerManagerProvider);
      expect(layerState.showBaseMap, isTrue);

      container.read(layerManagerProvider.notifier).toggleBaseMap();
      expect(container.read(layerManagerProvider).showBaseMap, isFalse);

      container.read(layerManagerProvider.notifier).toggleBaseMap();
      expect(container.read(layerManagerProvider).showBaseMap, isTrue);

      container.dispose();
    });
  });
}
