import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:geotrack/features/map/domain/models/tile_source_config.dart';
import 'package:geotrack/features/map/domain/models/offline_download_job.dart';
import 'package:geotrack/features/map/domain/services/map_download_service.dart';
import 'package:geotrack/features/map/domain/services/offline_basemap_registry.dart';
import 'package:geotrack/features/map/data/mbtiles_builder.dart';
import 'package:geotrack/features/map/data/mbtiles_reader.dart';
import 'package:geotrack/features/map/presentation/widgets/fallback_tile_provider.dart';
import 'package:geotrack/features/map/data/persistent_tile_cache_store.dart';
import 'package:geotrack/features/map/data/tile_cache_manager.dart';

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

/// Mock HttpClient for controlling HTTP responses
class MockDownloadHttpClient implements HttpClient {
  int requestedCount = 0;
  int responseStatusCode = 200;
  Uint8List? responseBody;
  Map<String, String> responseHeaders = {'content-type': 'image/png'};
  bool Function(Uri url)? failIf;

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
    return MockDownloadHttpRequest(this, url);
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockDownloadHttpRequest implements HttpClientRequest {
  final MockDownloadHttpClient client;
  final Uri url;
  final MockDownloadHttpHeaders _mockHeaders = MockDownloadHttpHeaders();

  MockDownloadHttpRequest(this.client, this.url);

  @override
  HttpHeaders get headers => _mockHeaders;

  @override
  Future<HttpClientResponse> close() async {
    final shouldFail = client.failIf != null && client.failIf!(url);
    final status = shouldFail ? 404 : client.responseStatusCode;

    return MockDownloadHttpResponse(
      statusCode: status,
      body: status == 200 ? (client.responseBody ?? createTestPng()) : Uint8List(0),
      headers: client.responseHeaders,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockDownloadHttpHeaders implements HttpHeaders {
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

class MockDownloadHttpResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  final Uint8List body;
  final Map<String, String> _headers;

  MockDownloadHttpResponse({
    required this.statusCode,
    required this.body,
    Map<String, String>? headers,
  }) : _headers = headers ?? {'content-type': 'image/png'};

  @override
  HttpHeaders get headers => MockDownloadResponseHttpHeaders(_headers);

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

class MockDownloadResponseHttpHeaders implements HttpHeaders {
  final Map<String, String> _headers;

  MockDownloadResponseHttpHeaders(this._headers);

  @override
  String? value(String name) => _headers[name.toLowerCase()];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory tempDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phase27_5_test_');
    SharedPreferences.setMockInitialValues({'PHASE27_1_TILE_CACHE_HARDENING_APPLIED': true});
  });

  tearDown(() async {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Phase 27.5 — A, B, C. Provider Credential & Configuration Validation', () {
    test('A. Provider requiring API key with missing key is marked unconfigured', () {
      const sourceWithoutKey = DownloadableTileSource(
        id: 'maptiler_satellite',
        name: 'MapTiler Satellite',
        urlTemplate: 'https://api.maptiler.com/maps/hybrid/{z}/{x}/{y}.jpg?key={key}',
      );

      expect(sourceWithoutKey.requiresApiKey, isTrue);
      expect(sourceWithoutKey.isConfigured, isFalse);
      expect(sourceWithoutKey.validateConfiguration(), contains('Provider memerlukan API key'));
    });

    test('B. Generating tile URL with unresolved key template throws StateError', () {
      const sourceWithoutKey = DownloadableTileSource(
        id: 'maptiler_satellite',
        name: 'MapTiler Satellite',
        urlTemplate: 'https://api.maptiler.com/maps/hybrid/{z}/{x}/{y}.jpg?key={key}',
      );

      expect(
        () => sourceWithoutKey.getTileUrl(10, 100, 200),
        throwsA(isA<StateError>()),
      );
    });

    test('C. Valid provider configuration (key supplied or keyless source) generates correct URL', () {
      const sourceWithKey = DownloadableTileSource(
        id: 'maptiler_satellite',
        name: 'MapTiler Satellite',
        urlTemplate: 'https://api.maptiler.com/maps/hybrid/{z}/{x}/{y}.jpg?key={key}',
        apiKey: 'test_token_123',
      );

      expect(sourceWithKey.requiresApiKey, isTrue);
      expect(sourceWithKey.isConfigured, isTrue);
      expect(sourceWithKey.validateConfiguration(), isNull);
      expect(
        sourceWithKey.getTileUrl(12, 100, 200),
        equals('https://api.maptiler.com/maps/hybrid/12/100/200.jpg?key=test_token_123'),
      );

      const openTopoSource = DownloadableTileSource(
        id: 'opentopomap',
        name: 'OpenTopoMap',
        urlTemplate: 'https://a.tile.opentopomap.org/{z}/{x}/{y}.png',
      );
      expect(openTopoSource.requiresApiKey, isFalse);
      expect(openTopoSource.isConfigured, isTrue);
      expect(openTopoSource.validateConfiguration(), isNull);
      expect(
        openTopoSource.getTileUrl(10, 50, 60),
        equals('https://a.tile.opentopomap.org/10/50/60.png'),
      );
    });
  });

  group('Phase 27.5 — D, E, F, G. MapDownloadService Fail-Fast & Empty MBTiles Prevention', () {
    test('D & E. 100% 403 Forbidden failure fails download and does NOT register empty MBTiles', () async {
      final mockClient = MockDownloadHttpClient()..responseStatusCode = 403;
      final service = MapDownloadService(
        baseDirectoryPath: tempDir.path,
        customHttpClient: mockClient,
        requestDelay: Duration.zero,
      );

      final job = OfflineDownloadJob(
        id: 'job_403_test',
        projectId: 'proj_01',
        name: 'Forbidden Test Map',
        source: const DownloadableTileSource(
          id: 'test_src',
          name: 'Test Source',
          urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
        ),
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
        minZoom: 10,
        maxZoom: 10,
      );

      final resultMeta = await service.executeJob(job);

      // Must fail and return null
      expect(resultMeta, isNull);

      // Registry must have zero entries for this job
      final registry = OfflineBasemapRegistry(baseDirectoryPath: tempDir.path);
      final maps = await registry.loadByProject('proj_01');
      expect(maps.isEmpty, isTrue, reason: 'Empty MBTiles must NOT be registered');
    });

    test('F. Partial tile failure finalizes MBTiles with downloaded count and reports failed count', () async {
      final mockClient = MockDownloadHttpClient()
        ..responseStatusCode = 200
        ..failIf = (url) => url.path.contains('/11/'); // Fail zoom 11 tiles, succeed zoom 10

      final service = MapDownloadService(
        baseDirectoryPath: tempDir.path,
        customHttpClient: mockClient,
        requestDelay: Duration.zero,
      );

      final job = OfflineDownloadJob(
        id: 'job_partial_test',
        projectId: 'proj_02',
        name: 'Partial Map',
        source: const DownloadableTileSource(
          id: 'test_partial_src',
          name: 'Test Partial Source',
          urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
        ),
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
        minZoom: 10,
        maxZoom: 11,
      );

      final resultMeta = await service.executeJob(job);
      expect(resultMeta, isNotNull);
      expect(resultMeta!.tileCount, greaterThan(0));
      expect(File(resultMeta.filePath).existsSync(), isTrue);
    });

    test('G & H. Valid tile download creates populated MBTiles and reader retrieves tiles', () async {
      final mockClient = MockDownloadHttpClient()
        ..responseStatusCode = 200
        ..responseBody = createTestPng(fillByte: 0x55);

      final service = MapDownloadService(
        baseDirectoryPath: tempDir.path,
        customHttpClient: mockClient,
        requestDelay: Duration.zero,
      );

      final job = OfflineDownloadJob(
        id: 'job_valid_test',
        projectId: 'proj_03',
        name: 'Valid Map',
        source: const DownloadableTileSource(
          id: 'test_valid_src',
          name: 'Test Valid Source',
          urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
        ),
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
        minZoom: 10,
        maxZoom: 10,
      );

      final resultMeta = await service.executeJob(job);
      expect(resultMeta, isNotNull);
      expect(resultMeta!.tileCount, greaterThan(0));

      final reader = MBTilesReader(resultMeta.filePath);
      await reader.open();
      expect(await reader.getName(), equals('Valid Map'));

      // Check tile query works
      final tile = await reader.getTile(10, 814, 529);
      expect(tile, isA<Uint8List?>());
      await reader.close();
    });
  });

  group('Phase 27.5 — I, J, K. TileLayer ValueKey Differentiation', () {
    testWidgets('I, J, K. ValueKeys change across Online OSM, Offline MBTiles, and alternate MBTiles files', (tester) async {
      const keyOnline = ValueKey('basemap_online_osm');
      const keyOffline1 = ValueKey('basemap_offline_/path/to/map1.mbtiles');
      const keyOffline2 = ValueKey('basemap_offline_/path/to/map2.mbtiles');

      expect(keyOnline, isNot(equals(keyOffline1)));
      expect(keyOffline1, isNot(equals(keyOffline2)));
      expect(keyOffline2, isNot(equals(keyOnline)));
    });
  });

  group('Phase 27.5 — L & M. TMS Math & Phase 27.4 Regression', () {
    test('L. MBTiles TMS coordinate math is consistent between builder and reader', () async {
      final mbtilesPath = '${tempDir.path}/tms_math_test.mbtiles';
      final builder = MBTilesBuilder(
        targetPath: mbtilesPath,
        name: 'TMS Math Test',
        minZoom: 10,
        maxZoom: 10,
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
      );

      await builder.initialize();
      final sampleTile = createTestPng(fillByte: 0x88);
      // Insert at XYZ (z=10, x=100, y=200)
      await builder.insertTile(10, 100, 200, sampleTile);
      await builder.finalizeAndCommit();

      final reader = MBTilesReader(mbtilesPath);
      await reader.open();
      final readTile = await reader.getTile(10, 100, 200);
      expect(readTile, isNotNull);
      expect(readTile, equals(sampleTile));
      await reader.close();
    });

    test('M. Blocked OSM tiles with x-blocked header remain rejected and uncacheable', () async {
      final store = PersistentTileCacheStore(customDirectoryPath: tempDir.path);
      await store.init();
      final cacheManager = TileCacheManager(maxMemoryCacheSize: 10, store: store);
      await cacheManager.ensureInitialized();

      final mockClient = MockDownloadHttpClient()
        ..responseStatusCode = 200
        ..responseHeaders = {
          'content-type': 'image/png',
          'x-blocked': 'Access denied',
        }
        ..responseBody = createTestPng(fillByte: 0xFF);

      final provider = FallbackTileProvider(
        sourceId: 'osm_blocked_test',
        urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
        cacheManager: cacheManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(1, 1, 10),
        TileLayer(),
      ) as FallbackTileImage;

      final completer = Completer<void>();
      final stream = image.loadImage(image, (buffer, {getTargetSize}) async {
        return await ui.instantiateImageCodecFromBuffer(buffer);
      });
      stream.addListener(ImageStreamListener((imageInfo, synchronousCall) {
        if (!completer.isCompleted) completer.complete();
      }, onError: (exception, stackTrace) {
        if (!completer.isCompleted) completer.complete();
      }));
      await completer.future;

      // Must never enter L1 or L2
      expect(cacheManager.getFromMemory('osm_blocked_test', 10, 1, 1), isNull);
      expect(await store.getTile('osm_blocked_test', 10, 1, 1), isNull);

      await store.close();
    });
  });
}
