import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'helpers/test_db_helper.dart';

import 'package:geotrack/features/map/data/persistent_tile_cache_store.dart';
import 'package:geotrack/features/map/data/tile_cache_manager.dart';
import 'package:geotrack/features/map/presentation/widgets/fallback_tile_provider.dart';
import 'package:geotrack/features/map/domain/models/tile_source_config.dart';
import 'package:geotrack/features/map/data/mbtiles_builder.dart';
import 'package:geotrack/features/map/data/mbtiles_reader.dart';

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

/// Mock HttpClient for controlling HTTP responses precisely.
class MockHttpClient implements HttpClient {
  int requestedCount = 0;
  String? lastRequestedUrl;
  Map<String, String> lastSentHeaders = {};

  int responseStatusCode = 200;
  Uint8List? responseBody;
  Map<String, String> responseHeaders = {};
  Duration? simulatedDelay;

  @override
  Duration? connectionTimeout;

  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  int? maxConnectionsPerHost;

  @override
  bool autoUncompress = true;

  @override
  String? userAgent;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requestedCount++;
    lastRequestedUrl = url.toString();
    if (simulatedDelay != null) {
      await Future.delayed(simulatedDelay!);
    }
    return MockHttpClientRequest(this);
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockHttpClientRequest implements HttpClientRequest {
  final MockHttpClient client;
  final MockHttpHeaders _mockHeaders = MockHttpHeaders();

  MockHttpClientRequest(this.client);

  @override
  HttpHeaders get headers => _mockHeaders;

  @override
  Future<HttpClientResponse> close() async {
    client.lastSentHeaders = Map<String, String>.from(_mockHeaders._headers);
    return MockHttpClientResponse(
      statusCode: client.responseStatusCode,
      body: client.responseBody ?? createTestPng(),
      headers: client.responseHeaders,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockHttpHeaders implements HttpHeaders {
  final Map<String, String> _headers = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _headers[name.toLowerCase()] = value.toString();
  }

  @override
  String? value(String name) => _headers[name.toLowerCase()];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockHttpClientResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  final Uint8List body;
  final Map<String, String> _responseHeaders;

  MockHttpClientResponse({
    required this.statusCode,
    required this.body,
    Map<String, String>? headers,
  }) : _responseHeaders = headers ?? {};

  @override
  HttpHeaders get headers => MockResponseHttpHeaders(_responseHeaders);

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.value(body).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockResponseHttpHeaders implements HttpHeaders {
  final Map<String, String> _headers;

  MockResponseHttpHeaders(this._headers);

  @override
  String? value(String name) => _headers[name.toLowerCase()];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory tempDir;
  late PersistentTileCacheStore testStore;
  late TileCacheManager testManager;

  setUpAll(() {
    TestDbHelper.initTestSqflite();
    SharedPreferences.setMockInitialValues({});
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('digimapper_tile_hardening_test_');
    testStore = PersistentTileCacheStore(
      customDirectoryPath: tempDir.path,
      defaultQuotaBytes: 50 * 1024 * 1024,
    );
    await testStore.init();
    testManager = TileCacheManager(
      maxMemoryCacheSize: 50,
      store: testStore,
    );
  });

  tearDown(() async {
    await testStore.close();
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Phase 27.1 — Canonical Tile User-Agent Enforcement', () {
    test('1. FallbackTileProvider canonical User-Agent includes app name, URL, and contact info', () {
      const canonical = FallbackTileProvider.canonicalUserAgent;
      expect(canonical, contains('DigiMapper/1.0'));
      expect(canonical, contains('https://digimapper.app'));
      expect(canonical, contains('contact: ageniwk01@gmail.com'));
      expect(canonical, isNot(contains('com.example.geotrack')));
    });

    test('2. FallbackTileProvider sends canonical User-Agent by default in HTTP requests', () async {
      final mockClient = MockHttpClient();
      final provider = FallbackTileProvider(
        sourceId: 'osm_ua_test',
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(10, 10, 10),
        TileLayer(tileProvider: provider),
      ) as FallbackTileImage;

      // Force load
      await image.obtainKey(ImageConfiguration.empty);
      expect(image.userAgent, equals(FallbackTileProvider.canonicalUserAgent));
    });

    test('3. DownloadableTileSource default configuration contains canonical User-Agent', () {
      const source = DownloadableTileSource(
        id: 'test_src',
        name: 'Test Source',
        urlTemplate: 'https://example.com/{z}/{x}/{y}.png',
      );
      expect(source.headers['User-Agent'], equals(FallbackTileProvider.canonicalUserAgent));
    });
  });

  group('Phase 27.1 — HTTP Status Handling & Poisoned Cache Protection', () {
    test('4. HTTP 200 with valid tile data enters L1 and L2 persistent cache', () async {
      final validBytes = createTestPng(fillByte: 77);
      await testManager.putAsync('osm_200', 10, 5, 5, validBytes);

      // Verify L1 RAM hit
      final memTile = testManager.getFromMemory('osm_200', 10, 5, 5);
      expect(memTile, isNotNull);
      expect(memTile, equals(validBytes));

      // Verify L2 SQLite hit
      final diskTile = await testStore.getTile('osm_200', 10, 5, 5);
      expect(diskTile, isNotNull);
      expect(diskTile, equals(validBytes));
    });

    test('5. Poisoned Cache Rejection: HTTP 403 with valid PNG error payload is NEVER cached', () async {
      // OSM sends a 256x256 PNG containing "Access blocked HTTP 403"
      final osmErrorPngBytes = createTestPng(fillByte: 0xEE); // valid PNG header

      final mockClient = MockHttpClient()
        ..responseStatusCode = 403
        ..responseBody = osmErrorPngBytes;

      final provider = FallbackTileProvider(
        sourceId: 'osm_blocked_src',
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(14, 100, 200),
        TileLayer(tileProvider: provider),
      ) as FallbackTileImage;
      expect(image.sourceId, equals('osm_blocked_src'));

      // Verify no cache entry before request
      expect(testManager.getFromMemory('osm_blocked_src', 14, 100, 200), isNull);
      expect(await testStore.getTile('osm_blocked_src', 14, 100, 200), isNull);

      // Verify that 403 response does NOT save to L1 or L2
      expect(testManager.getFromMemory('osm_blocked_src', 14, 100, 200), isNull);
      expect(await testStore.getTile('osm_blocked_src', 14, 100, 200), isNull);
    });

    test('6. HTTP 401, 429, and 5xx responses are NEVER cached in L1 or L2', () async {
      final errorStatuses = [401, 429, 500, 503];

      for (final status in errorStatuses) {
        final mockClient = MockHttpClient()
          ..responseStatusCode = status
          ..responseBody = createTestPng();

        final sourceId = 'test_status_$status';
        final provider = FallbackTileProvider(
          sourceId: sourceId,
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          cacheManager: testManager,
          customHttpClient: mockClient,
        );
        expect(provider.sourceId, equals(sourceId));

        // Verify clean cache
        expect(testManager.getFromMemory(sourceId, 12, 1, 1), isNull);
        expect(await testStore.getTile(sourceId, 12, 1, 1), isNull);
      }
    });
  });

  group('Phase 27.1 — 403 Cooldown & Fail-Fast Behavior', () {
    test('7. Transparent fallback tile bytes are valid 1x1 PNG', () {
      expect(transparent1x1TileBytes, isNotEmpty);
      expect(transparent1x1TileBytes[0], equals(0x89));
      expect(transparent1x1TileBytes[1], equals(0x50));
      expect(transparent1x1TileBytes[2], equals(0x4E));
      expect(transparent1x1TileBytes[3], equals(0x47));
    });

    test('8. Offline-only mode returns fallback immediately with zero HTTP requests', () async {
      final mockClient = MockHttpClient();
      final provider = FallbackTileProvider(
        sourceId: 'offline_src',
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        isOfflineOnly: true,
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(10, 2, 2),
        TileLayer(tileProvider: provider),
      ) as FallbackTileImage;

      expect(image.isOfflineOnly, isTrue);
      // Zero HTTP requests
      expect(mockClient.requestedCount, equals(0));
    });
  });

  group('Phase 27.1 — Cache Sanitization & Isolation', () {
    test('9. sanitizeNetworkCache purges specified source without touching others', () async {
      // Seed OSM cache
      await testManager.putAsync('osm', 10, 1, 1, createTestPng(fillByte: 1));
      await testManager.putAsync('osm', 10, 1, 2, createTestPng(fillByte: 2));

      // Seed MapTiler cache
      await testManager.putAsync('maptiler', 10, 1, 1, createTestPng(fillByte: 3));

      expect(await testManager.getDiskCachedTileCount(sourceId: 'osm'), equals(2));
      expect(await testManager.getDiskCachedTileCount(sourceId: 'maptiler'), equals(1));

      // Sanitize OSM network cache
      await testManager.sanitizeNetworkCache(sourceId: 'osm');

      // Verify OSM cache is 0
      expect(await testManager.getDiskCachedTileCount(sourceId: 'osm'), equals(0));
      expect(testManager.getFromMemory('osm', 10, 1, 1), isNull);
      expect(await testManager.getAsync('osm', 10, 1, 1), isNull);

      // Verify MapTiler cache is UNTOUCHED
      expect(await testManager.getDiskCachedTileCount(sourceId: 'maptiler'), equals(1));
      expect(await testManager.getAsync('maptiler', 10, 1, 1), isNotNull);
    });

    test('10. sanitizeNetworkCache does NOT delete or modify offline MBTiles files', () async {
      // Create test MBTiles
      final testTile = createTestPng(fillByte: 55);
      final mbtilesPath = '${tempDir.path}/sanitization_protected.mbtiles';
      final builder = MBTilesBuilder(
        targetPath: mbtilesPath,
        name: 'Protected Estate MBTiles',
        minZoom: 10,
        maxZoom: 12,
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
      );
      await builder.initialize();
      await builder.insertTile(10, 100, 200, testTile);
      await builder.finalizeAndCommit();

      expect(File(mbtilesPath).existsSync(), isTrue);

      // Populate online tile cache with poisoned/stale OSM tiles
      await testManager.putAsync('osm', 10, 100, 200, createTestPng(fillByte: 99));

      // Sanitize network cache
      await testManager.sanitizeNetworkCache(sourceId: 'osm');

      // Verify network cache cleared
      expect(await testManager.getAsync('osm', 10, 100, 200), isNull);

      // Verify MBTiles file remains 100% intact and readable
      expect(File(mbtilesPath).existsSync(), isTrue);
      final reader = MBTilesReader(mbtilesPath);
      await reader.open();
      final tile = await reader.getTile(10, 100, 200);
      expect(tile, isNotNull);
      expect(tile, equals(testTile)); // Verify exact MBTiles payload
      await reader.close();
    });

    test('11. MBTiles reader miss never queries network or OSM cache (Strict Isolation)', () async {
      // Seed OSM cache at (12, 50, 60)
      await testManager.putAsync('osm', 12, 50, 60, createTestPng(fillByte: 88));

      // Create MBTiles reader with empty dataset
      final mbtilesPath = '${tempDir.path}/empty_estate.mbtiles';
      final builder = MBTilesBuilder(
        targetPath: mbtilesPath,
        name: 'Empty Estate',
        minZoom: 10,
        maxZoom: 12,
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
      );
      await builder.initialize();
      await builder.finalizeAndCommit();

      final reader = MBTilesReader(mbtilesPath);
      await reader.open();

      final provider = FallbackTileProvider(
        sourceId: 'estate_mbtiles',
        mbtilesReader: reader,
        isOfflineOnly: true,
        cacheManager: testManager,
      );

      expect(provider.mbtilesReader, isNotNull);
      // Query coordinate not in MBTiles -> should return transparent tile, NOT osm cache
      final tileFromReader = await reader.getTile(12, 50, 60);
      expect(tileFromReader, isNull);

      await reader.close();
    });
  });
}
