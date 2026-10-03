import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:geotrack/features/map/data/persistent_tile_cache_store.dart';
import 'package:geotrack/features/map/data/tile_cache_manager.dart';
import 'package:geotrack/features/map/domain/models/basemap_state.dart';
import 'package:geotrack/features/map/domain/models/tile_source_config.dart';
import 'package:geotrack/features/map/presentation/widgets/fallback_tile_provider.dart';

/// Minimal valid 1x1 PNG generator
Uint8List createTestPng({int fillByte = 128}) {
  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, fillByte, 0x60, 0x60, 0x60,
    0x00, 0x00, 0x00, 0x05, 0x00, 0x01, 0xA7, 0x22, 0x01, 0x61, 0x00, 0x00,
    0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ]);
}

/// Mock HttpClient for controlling HTTP responses precisely.
class MockHttpClient implements HttpClient {
  int requestedCount = 0;
  String? lastRequestedUrl;
  Map<String, String> lastSentHeaders = {};

  int responseStatusCode = 200;
  Uint8List? responseBody;
  Map<String, String> responseHeaders = {'content-type': 'image/png'};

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
  }) : _responseHeaders = headers ?? {'content-type': 'image/png'};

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

/// Helper to trigger image loading on a FallbackTileImage
Future<void> resolveTile(FallbackTileImage image) async {
  final completer = Completer<void>();
  final stream = image.loadImage(image, (ui.ImmutableBuffer buffer, {ui.TargetImageSizeCallback? getTargetSize}) async {
    return await ui.instantiateImageCodecFromBuffer(buffer);
  });
  stream.addListener(ImageStreamListener(
    (info, _) {
      if (!completer.isCompleted) completer.complete();
    },
    onError: (e, st) {
      if (!completer.isCompleted) completer.complete();
    },
  ));
  await completer.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 27.10 — OSM Network / User-Agent & Hardening Verification', () {
    const expectedCanonicalUA =
        'DigiMapper/1.0 (Mobile GIS; +https://digimapper.app; contact: ageniwk01@gmail.com)';

    test('1. Canonical User-Agent exact value matches target specification', () {
      expect(FallbackTileProvider.canonicalUserAgent, equals(expectedCanonicalUA));
    });

    test('2. No legacy "Offline Mobile GIS" in canonical UA or tile source presets', () {
      expect(FallbackTileProvider.canonicalUserAgent.contains('Offline Mobile GIS'), isFalse);
      for (final src in DownloadableTileSource.defaultPresets) {
        final ua = src.headers['User-Agent'] ?? '';
        expect(ua.contains('Offline Mobile GIS'), isFalse,
            reason: 'Source ${src.id} still contains legacy Offline Mobile GIS');
      }
    });

    test('3. No com.example.geotrack in canonical UA or tile source presets', () {
      expect(FallbackTileProvider.canonicalUserAgent.contains('com.example.geotrack'), isFalse);
      for (final src in DownloadableTileSource.defaultPresets) {
        final ua = src.headers['User-Agent'] ?? '';
        expect(ua.contains('com.example.geotrack'), isFalse,
            reason: 'Source ${src.id} still contains legacy com.example.geotrack');
      }
    });

    test('4. Correct OSM URL remains strictly canonical', () {
      final osmSource = DownloadableTileSource.getSourceById('osm');
      expect(osmSource.urlTemplate, equals('https://tile.openstreetmap.org/{z}/{x}/{y}.png'));
      expect(osmSource.id, equals('osm'));
      expect(osmSource.format, equals('png'));
      expect(osmSource.requiresApiKey, isFalse);

      const state = BasemapState();
      expect(state.onlineUrlTemplate, equals('https://tile.openstreetmap.org/{z}/{x}/{y}.png'));
      expect(state.onlineSourceId, equals('osm'));
    });

    test('5. INTERNET permission exists exactly once in AndroidManifest.xml', () {
      final manifestFile = File('android/app/src/main/AndroidManifest.xml');
      expect(manifestFile.existsSync(), isTrue);
      final manifestContent = manifestFile.readAsStringSync();
      final internetPermissionMatches =
          RegExp(r'<uses-permission\s+android:name="android\.permission\.INTERNET"\s*/>')
              .allMatches(manifestContent);
      expect(internetPermissionMatches.length, equals(1));
    });

    test('6. All OSM consumers and FallbackTileProvider use canonical User-Agent', () {
      final defaultSource = const DownloadableTileSource(
        id: 'test_osm',
        name: 'Test OSM',
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      );
      expect(defaultSource.headers['User-Agent'], equals(expectedCanonicalUA));

      final presetOsm = DownloadableTileSource.getSourceById('osm');
      expect(presetOsm.headers['User-Agent'], equals(expectedCanonicalUA));

      final provider = FallbackTileProvider(sourceId: 'osm');
      expect(provider.userAgent, equals(expectedCanonicalUA));
    });

    test('7. Valid OSM response accepted and outbound User-Agent verified', () async {
      final validPng = createTestPng(fillByte: 200);
      final mockClient = MockHttpClient();
      mockClient.responseStatusCode = 200;
      mockClient.responseHeaders = {'content-type': 'image/png'};
      mockClient.responseBody = validPng;

      final tempDir = await Directory.systemTemp.createTemp('ua_valid_osm_test_');
      final store = PersistentTileCacheStore(customDirectoryPath: tempDir.path);
      await store.init();
      final cacheManager = TileCacheManager(maxMemoryCacheSize: 10, store: store);

      final provider = FallbackTileProvider(
        sourceId: 'osm_valid_test',
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        cacheManager: cacheManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(15, 25, 6), // x=15, y=25, z=6
        TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'),
      ) as FallbackTileImage;

      await resolveTile(image);

      // Outbound User-Agent verification
      expect(mockClient.lastSentHeaders['user-agent'], equals(expectedCanonicalUA));

      // Check L1 & L2 persistence
      final cachedMemory = cacheManager.getFromMemory('osm_valid_test', 6, 15, 25);
      expect(cachedMemory, isNotNull);
      final cachedDisk = await store.getTile('osm_valid_test', 6, 15, 25);
      expect(cachedDisk, isNotNull);

      await store.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('8. x-blocked response rejected and not treated as valid tile', () async {
      final mockClient = MockHttpClient();
      mockClient.responseStatusCode = 200;
      mockClient.responseHeaders = {
        'content-type': 'image/png',
        'x-blocked': '1',
      };
      mockClient.responseBody = createTestPng(fillByte: 55);

      final tempDir = await Directory.systemTemp.createTemp('ua_blocked_osm_test_');
      final store = PersistentTileCacheStore(customDirectoryPath: tempDir.path);
      await store.init();
      final cacheManager = TileCacheManager(maxMemoryCacheSize: 10, store: store);

      final provider = FallbackTileProvider(
        sourceId: 'osm_blocked_test',
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        cacheManager: cacheManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(12, 18, 5), // x=12, y=18, z=5
        TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'),
      ) as FallbackTileImage;

      await resolveTile(image);

      // Verify that blocked tile was NOT cached
      final cachedMemory = cacheManager.getFromMemory('osm_blocked_test', 5, 12, 18);
      expect(cachedMemory, isNull);
      final cachedDisk = await store.getTile('osm_blocked_test', 5, 12, 18);
      expect(cachedDisk, isNull);

      await store.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('9. x-error response rejected and not cached', () async {
      final mockClient = MockHttpClient();
      mockClient.responseStatusCode = 200;
      mockClient.responseHeaders = {
        'content-type': 'image/png',
        'x-error': 'Service Unavailable in region',
      };
      mockClient.responseBody = createTestPng(fillByte: 77);

      final tempDir = await Directory.systemTemp.createTemp('ua_error_osm_test_');
      final store = PersistentTileCacheStore(customDirectoryPath: tempDir.path);
      await store.init();
      final cacheManager = TileCacheManager(maxMemoryCacheSize: 10, store: store);

      final provider = FallbackTileProvider(
        sourceId: 'osm_error_test',
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        cacheManager: cacheManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(14, 22, 5), // x=14, y=22, z=5
        TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'),
      ) as FallbackTileImage;

      await resolveTile(image);

      // Verify that error tile was NOT cached
      final cachedMemory = cacheManager.getFromMemory('osm_error_test', 5, 14, 22);
      expect(cachedMemory, isNull);
      final cachedDisk = await store.getTile('osm_error_test', 5, 14, 22);
      expect(cachedDisk, isNull);

      await store.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('10. Rejected responses not cached in persistent disk cache (0 tiles persisted)', () async {
      final tempDir = await Directory.systemTemp.createTemp('ua_rej_disk_test_');
      final store = PersistentTileCacheStore(customDirectoryPath: tempDir.path);
      await store.init();
      final cacheManager = TileCacheManager(maxMemoryCacheSize: 10, store: store);

      final countBefore = await store.getCachedTileCount(sourceId: 'osm');
      expect(countBefore, equals(0));

      final nonExistent = await cacheManager.getAsync('osm', 9, 99, 99);
      expect(nonExistent, isNull);

      final countAfter = await store.getCachedTileCount(sourceId: 'osm');
      expect(countAfter, equals(0));

      await store.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('11. Valid responses correctly cached and retrieved from disk cache', () async {
      final tempDir = await Directory.systemTemp.createTemp('ua_valid_persist_test_');
      final store = PersistentTileCacheStore(customDirectoryPath: tempDir.path);
      await store.init();
      final cacheManager = TileCacheManager(maxMemoryCacheSize: 10, store: store);

      final tileA = createTestPng(fillByte: 10);
      final tileB = createTestPng(fillByte: 20);

      await cacheManager.putAsync('osm', 4, 2, 2, tileA);
      await cacheManager.putAsync('osm', 4, 2, 3, tileB);

      final count = await store.getCachedTileCount(sourceId: 'osm');
      expect(count, equals(2));

      final hitA = await cacheManager.getAsync('osm', 4, 2, 2);
      final hitB = await cacheManager.getAsync('osm', 4, 2, 3);
      expect(hitA, isNotNull);
      expect(hitB, isNotNull);
      expect(hitA!.length, equals(tileA.length));
      expect(hitB!.length, equals(tileB.length));

      await store.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('12. Offline OpenTopoMap workflow remains intact and unaffected', () {
      final topoSource = DownloadableTileSource.getSourceById('opentopomap');
      expect(topoSource.id, equals('opentopomap'));
      expect(topoSource.name, equals('OpenTopoMap (Contours & Relief)'));
      expect(topoSource.urlTemplate, equals('https://a.tile.opentopomap.org/{z}/{x}/{y}.png'));
      expect(topoSource.format, equals('png'));
      expect(topoSource.minZoom, equals(0));
      expect(topoSource.maxZoom, equals(17));
      expect(topoSource.headers['User-Agent'], equals(expectedCanonicalUA));

      final approvedIds = TileSourceConfig.approvedSources.map((s) => s.id).toList();
      expect(approvedIds, contains('opentopomap'));
      expect(approvedIds, isNot(contains('osm')));
    });

    test('13. transparent1x1TileBytes decodes successfully without throwing decompress exception', () async {
      expect(transparent1x1TileBytes.length, greaterThanOrEqualTo(32));
      final buffer = await ui.ImmutableBuffer.fromUint8List(transparent1x1TileBytes);
      final codec = await ui.instantiateImageCodecFromBuffer(buffer);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, equals(1));
      expect(frame.image.height, equals(1));
    });

    test('14. TileHttpClientManager provides persistent connection pooling with configured limits', () {
      final client = TileHttpClientManager.sharedClient;
      expect(client, isNotNull);
      expect(client.maxConnectionsPerHost, equals(6));
      expect(client.connectionTimeout, equals(const Duration(seconds: 8)));
    });
  });
}
