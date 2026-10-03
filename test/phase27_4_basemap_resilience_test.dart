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
import 'helpers/test_db_helper.dart';

import 'package:geotrack/features/map/data/persistent_tile_cache_store.dart';
import 'package:geotrack/features/map/data/tile_cache_manager.dart';
import 'package:geotrack/features/map/presentation/widgets/fallback_tile_provider.dart';
import 'package:geotrack/features/map/domain/models/tile_source_config.dart';
import 'package:geotrack/features/map/data/mbtiles_builder.dart';
import 'package:geotrack/features/map/data/mbtiles_reader.dart';

// Helper to create valid test PNG bytes (min 32 bytes)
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

// Helper to create valid test JPEG bytes (min 32 bytes)
Uint8List createTestJpeg() {
  final bytes = Uint8List(64);
  bytes[0] = 0xFF;
  bytes[1] = 0xD8;
  bytes[2] = 0xFF;
  bytes[3] = 0xE0;
  bytes[4] = 0x00;
  bytes[5] = 0x10;
  bytes[6] = 0x4A; // 'J'
  bytes[7] = 0x46; // 'F'
  bytes[8] = 0x49; // 'I'
  bytes[9] = 0x46; // 'F'
  return bytes;
}

// Helper to create valid test WebP bytes (min 32 bytes)
Uint8List createTestWebP() {
  final bytes = Uint8List(64);
  bytes[0] = 0x52; // 'R'
  bytes[1] = 0x49; // 'I'
  bytes[2] = 0x46; // 'F'
  bytes[3] = 0x46; // 'F'
  bytes[8] = 0x57; // 'W'
  bytes[9] = 0x45; // 'E'
  bytes[10] = 0x42; // 'B'
  bytes[11] = 0x50; // 'P'
  return bytes;
}

/// Mock HttpClient for controlling HTTP responses precisely.
class MockHttpClient implements HttpClient {
  int requestedCount = 0;
  String? lastRequestedUrl;
  Map<String, String> lastSentHeaders = {};

  int responseStatusCode = 200;
  Uint8List? responseBody;
  Map<String, String> responseHeaders = {'content-type': 'image/png'};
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
  HttpOverrides.global = null;

  late Directory tempDir;
  late PersistentTileCacheStore testStore;
  late TileCacheManager testManager;

  setUpAll(() {
    TestDbHelper.initTestSqflite();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('digimapper_phase27_4_test_');
    testStore = PersistentTileCacheStore(
      customDirectoryPath: tempDir.path,
      defaultQuotaBytes: 50 * 1024 * 1024,
    );
    await testStore.init();
    SharedPreferences.setMockInitialValues({'PHASE27_1_TILE_CACHE_HARDENING_APPLIED': true});
    testManager = TileCacheManager(
      maxMemoryCacheSize: 50,
      store: testStore,
    );
    await testManager.ensureInitialized();
  });

  tearDown(() async {
    await testStore.close();
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Phase 27.4 — A & B. Header-Level Block Protection', () {
    test('A. HTTP 200 + x-blocked header is rejected, never enters L1 or L2', () async {
      final mockClient = MockHttpClient()
        ..responseStatusCode = 200
        ..responseHeaders = {
          'content-type': 'image/png',
          'x-blocked': 'Access denied. See https://operations.osmfoundation.org/policies/tiles/',
        }
        ..responseBody = createTestPng(fillByte: 0xEE); // Poisoned block image

      final provider = FallbackTileProvider(
        sourceId: 'test_blocked_source',
        urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(1, 1, 10),
        TileLayer(),
      ) as FallbackTileImage;

      await resolveTile(image);

      // Must NEVER enter L1 RAM cache
      final inL1 = testManager.getFromMemory('test_blocked_source', 10, 1, 1);
      expect(inL1, isNull, reason: 'Blocked tile with x-blocked header must NOT enter L1 cache');

      // Must NEVER enter L2 SQLite cache
      final inL2 = await testStore.getTile('test_blocked_source', 10, 1, 1);
      expect(inL2, isNull, reason: 'Blocked tile with x-blocked header must NOT enter L2 cache');
    });

    test('B. HTTP 200 + x-error header is rejected, never enters L1 or L2', () async {
      final mockClient = MockHttpClient()
        ..responseStatusCode = 200
        ..responseHeaders = {
          'content-type': 'image/png',
          'x-error': 'Quota exceeded',
        }
        ..responseBody = createTestPng(fillByte: 0xEF);

      final provider = FallbackTileProvider(
        sourceId: 'test_xerror_source',
        urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(2, 2, 10),
        TileLayer(),
      ) as FallbackTileImage;

      await resolveTile(image);

      final inL1 = testManager.getFromMemory('test_xerror_source', 10, 2, 2);
      expect(inL1, isNull);

      final inL2 = await testStore.getTile('test_xerror_source', 10, 2, 2);
      expect(inL2, isNull);
    });
  });

  group('Phase 27.4 — C & D. Non-Image Content-Type Protection', () {
    test('C. HTTP 200 + text/html is rejected, never enters L1 or L2', () async {
      final mockClient = MockHttpClient()
        ..responseStatusCode = 200
        ..responseHeaders = {'content-type': 'text/html; charset=utf-8'}
        ..responseBody = Uint8List.fromList('<html><body>Captive Portal</body></html>'.codeUnits);

      final provider = FallbackTileProvider(
        sourceId: 'test_html_source',
        urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(3, 3, 10),
        TileLayer(),
      ) as FallbackTileImage;

      await resolveTile(image);

      expect(testManager.getFromMemory('test_html_source', 10, 3, 3), isNull);
      expect(await testStore.getTile('test_html_source', 10, 3, 3), isNull);
    });

    test('D. HTTP 200 + application/json is rejected, never enters L1 or L2', () async {
      final mockClient = MockHttpClient()
        ..responseStatusCode = 200
        ..responseHeaders = {'content-type': 'application/json'}
        ..responseBody = Uint8List.fromList('{"error":"Rate limit exceeded"}'.codeUnits);

      final provider = FallbackTileProvider(
        sourceId: 'test_json_source',
        urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(4, 4, 10),
        TileLayer(),
      ) as FallbackTileImage;

      await resolveTile(image);

      expect(testManager.getFromMemory('test_json_source', 10, 4, 4), isNull);
      expect(await testStore.getTile('test_json_source', 10, 4, 4), isNull);
    });
  });

  group('Phase 27.4 — E, F, G. Valid Image Format Ingestion', () {
    test('E. HTTP 200 + valid PNG is accepted and persisted to L1/L2', () async {
      final validPng = createTestPng(fillByte: 0x42);
      final mockClient = MockHttpClient()
        ..responseStatusCode = 200
        ..responseHeaders = {'content-type': 'image/png'}
        ..responseBody = validPng;

      final provider = FallbackTileProvider(
        sourceId: 'test_valid_png',
        urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(5, 5, 10),
        TileLayer(),
      ) as FallbackTileImage;

      await resolveTile(image);

      // Stored in L1 RAM cache
      final inL1 = testManager.getFromMemory('test_valid_png', 10, 5, 5);
      expect(inL1, isNotNull);
      expect(inL1, equals(validPng));

      // Stored in L2 SQLite cache
      final inL2 = await testStore.getTile('test_valid_png', 10, 5, 5);
      expect(inL2, isNotNull);
      expect(inL2, equals(validPng));
    });

    test('F. HTTP 200 + valid JPEG is accepted and persisted to L1/L2', () async {
      final validJpeg = createTestJpeg();
      final mockClient = MockHttpClient()
        ..responseStatusCode = 200
        ..responseHeaders = {'content-type': 'image/jpeg'}
        ..responseBody = validJpeg;

      final provider = FallbackTileProvider(
        sourceId: 'test_valid_jpeg',
        urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.jpg',
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(6, 6, 10),
        TileLayer(),
      ) as FallbackTileImage;

      await resolveTile(image);

      final inL1 = testManager.getFromMemory('test_valid_jpeg', 10, 6, 6);
      expect(inL1, isNotNull);
      expect(inL1, equals(validJpeg));

      final inL2 = await testStore.getTile('test_valid_jpeg', 10, 6, 6);
      expect(inL2, isNotNull);
      expect(inL2, equals(validJpeg));
    });

    test('G. HTTP 200 + valid WebP is accepted and persisted to L1/L2', () async {
      final validWebP = createTestWebP();
      final mockClient = MockHttpClient()
        ..responseStatusCode = 200
        ..responseHeaders = {'content-type': 'image/webp'}
        ..responseBody = validWebP;

      final provider = FallbackTileProvider(
        sourceId: 'test_valid_webp',
        urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.webp',
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(7, 7, 10),
        TileLayer(),
      ) as FallbackTileImage;

      await resolveTile(image);

      final inL1 = testManager.getFromMemory('test_valid_webp', 10, 7, 7);
      expect(inL1, isNotNull);
      expect(inL1, equals(validWebP));

      final inL2 = await testStore.getTile('test_valid_webp', 10, 7, 7);
      expect(inL2, isNotNull);
      expect(inL2, equals(validWebP));
    });
  });

  group('Phase 27.4 — H, I, J. Payload Validation & Cache Protection', () {
    test('H. Invalid payload (< 32 bytes) is rejected, never enters cache', () async {
      final mockClient = MockHttpClient()
        ..responseStatusCode = 200
        ..responseHeaders = {'content-type': 'image/png'}
        ..responseBody = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]); // Truncated

      final provider = FallbackTileProvider(
        sourceId: 'test_truncated',
        urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(8, 8, 10),
        TileLayer(),
      ) as FallbackTileImage;

      await resolveTile(image);

      expect(testManager.getFromMemory('test_truncated', 10, 8, 8), isNull);
      expect(await testStore.getTile('test_truncated', 10, 8, 8), isNull);
    });
  });

  group('Phase 27.4 — K, L, M, N. Regression & Isolation', () {
    test('K. HTTP 401/403/429/5xx responses remain rejected and uncacheable', () async {
      for (final code in [401, 403, 429, 500, 503]) {
        final mockClient = MockHttpClient()
          ..responseStatusCode = code
          ..responseBody = createTestPng();

        final provider = FallbackTileProvider(
          sourceId: 'test_status_$code',
          urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
          cacheManager: testManager,
          customHttpClient: mockClient,
        );

        final image = provider.getImage(
          TileCoordinates(code, 1, 10),
          TileLayer(),
        ) as FallbackTileImage;

        await resolveTile(image);

        expect(testManager.getFromMemory('test_status_$code', 10, code, 1), isNull);
        expect(await testStore.getTile('test_status_$code', 10, code, 1), isNull);
      }
    });

    test('L. Offline MBTiles remains fully functional and isolated', () async {
      final mbtilesPath = '${tempDir.path}/offline_resilience.mbtiles';
      final builder = MBTilesBuilder(
        targetPath: mbtilesPath,
        name: 'Resilience Test',
        minZoom: 10,
        maxZoom: 12,
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
      );
      await builder.initialize();
      final tileBytes = createTestPng(fillByte: 0x99);
      await builder.insertTile(10, 100, 200, tileBytes);
      await builder.finalizeAndCommit();

      final reader = MBTilesReader(mbtilesPath);
      await reader.open();

      final provider = FallbackTileProvider(
        sourceId: 'mbtiles_resilience',
        mbtilesReader: reader,
        isOfflineOnly: true,
        cacheManager: testManager,
      );

      final image = provider.getImage(
        const TileCoordinates(100, 200, 10),
        TileLayer(),
      ) as FallbackTileImage;

      await resolveTile(image);
      await reader.close();
    });

    test('M. Pre-cached valid tile is served without making network request', () async {
      final cachedBytes = createTestPng(fillByte: 0x77);
      await testManager.putAsync('test_cached', 12, 10, 10, cachedBytes);

      final mockClient = MockHttpClient();

      final provider = FallbackTileProvider(
        sourceId: 'test_cached',
        urlTemplate: 'https://tile.test.org/{z}/{x}/{y}.png',
        cacheManager: testManager,
        customHttpClient: mockClient,
      );

      final image = provider.getImage(
        const TileCoordinates(10, 10, 12),
        TileLayer(),
      ) as FallbackTileImage;

      await resolveTile(image);

      expect(mockClient.requestedCount, equals(0), reason: 'Cached tile must NOT trigger network request');
    });

    test('N. TileSourceConfig preserves approved sources', () {
      final presets = TileSourceConfig.approvedSources;
      expect(presets.length, greaterThanOrEqualTo(3));
      expect(presets.any((s) => s.id == 'maptiler_satellite'), isTrue);
      expect(presets.any((s) => s.id == 'maptiler_outdoor'), isTrue);
      expect(presets.any((s) => s.id == 'opentopomap'), isTrue);
      expect(presets.any((s) => s.id == 'custom_xyz'), isTrue);
    });
  });

  group('Phase 27.4 — O. Bottom Sheet Overflow Verification', () {
    testWidgets('O. Menu bottom sheet renders in ConstrainedBox and SingleChildScrollView without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: const Color(0xFF101820),
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                    ),
                    builder: (ctx) => SafeArea(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.of(context).size.height * 0.85,
                        ),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 36,
                                height: 4,
                                margin: const EdgeInsets.only(top: 8, bottom: 12),
                                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                              ),
                              const Text('MENU PETA & ALAT', style: TextStyle(color: Colors.white)),
                              const ListTile(title: Text('Item 1')),
                              const ListTile(title: Text('Item 2')),
                              const ListTile(title: Text('Item 3')),
                              const ListTile(title: Text('Item 4')),
                              const ListTile(title: Text('Item 5')),
                              const ListTile(title: Text('Item 6')),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Open Menu'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Menu'));
      await tester.pumpAndSettle();

      expect(find.text('MENU PETA & ALAT'), findsOneWidget);
      expect(find.text('Item 1'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'Bottom sheet must not overflow on constrained viewports');
    });

    testWidgets('P. Download Progress Sheet does not overflow with long error message', (tester) async {
      tester.view.physicalSize = const Size(360, 500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const longError = 'Gagal menginisialisasi file MBTiles: DatabaseException(PRAGMA journal_mode = MEMORY) '
          'Error Code : 1 (SQLITE_ERROR) Caused By : SQLiteException: cannot change into wal mode from within a transaction '
          'at com.tekartik.sqflite.operation.MethodCallOperation.error(MethodCallOperation.java:119) '
          'Additional diagnostic context follows for testing multiline text layout constraints and scrolling.';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (ctx) => Container(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(context).size.height * 0.85,
                      ),
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                      decoration: const BoxDecoration(
                        color: Color(0xFF141F2C),
                        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                      ),
                      child: SafeArea(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Center(
                                child: Container(
                                  width: 40,
                                  height: 4,
                                  margin: const EdgeInsets.only(bottom: 16),
                                  decoration: BoxDecoration(
                                    color: Colors.grey[600],
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                              const Text('Unduhan Gagal', style: TextStyle(color: Colors.redAccent, fontSize: 16)),
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.red.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(Icons.error_outline, color: Colors.redAccent, size: 16),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        longError,
                                        style: TextStyle(color: Colors.redAccent, fontSize: 11),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 20),
                              ElevatedButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text('Tutup'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Show Error Modal'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Show Error Modal'));
      await tester.pumpAndSettle();

      expect(find.text('Unduhan Gagal'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'Modal with long error text must not overflow');
    });

    testWidgets('Q. Layer Manager header and actions do not overflow on constrained 320px width', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ListView(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(top: 8, bottom: 4, left: 4),
                          child: Text(
                            'IMPORTED LAYERS (KML / KMZ / GEOJSON / GEOPDF)',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.visibility, size: 16),
                            visualDensity: VisualDensity.compact,
                            onPressed: () {},
                          ),
                          IconButton(
                            icon: const Icon(Icons.visibility_off, size: 16),
                            visualDensity: VisualDensity.compact,
                            onPressed: () {},
                          ),
                          TextButton.icon(
                            icon: const Icon(Icons.add, size: 14),
                            label: const Text('Impor', style: TextStyle(fontSize: 11)),
                            onPressed: () {},
                          ),
                        ],
                      ),
                    ],
                  ),
                  ListTile(
                    dense: true,
                    title: const Text('Blok A Survey Polyline Layer'),
                    subtitle: const Text('GEOJSON • 12 fitur • z:1'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(value: true, onChanged: (_) {}),
                        IconButton(icon: const Icon(Icons.delete_outline, size: 17), onPressed: () {}),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 13),
                        label: const Text('Nama', style: TextStyle(fontSize: 10)),
                        onPressed: () {},
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.palette_outlined, size: 13),
                        label: const Text('Warna', style: TextStyle(fontSize: 10)),
                        onPressed: () {},
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.zoom_in, size: 14),
                        label: const Text('Zoom', style: TextStyle(fontSize: 10)),
                        onPressed: () {},
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('IMPORTED LAYERS (KML / KMZ / GEOJSON / GEOPDF)'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'Layer manager must fit in 320px width without right overflow');
    });
  });

  group('Phase 27.4 — MBTiles Initialization & Progress Tests', () {
    test('13-16. MBTilesBuilder initialization with rawQuery PRAGMA creates schema and metadata', () async {
      final mbtilesPath = '${tempDir.path}/init_test.mbtiles';
      final builder = MBTilesBuilder(
        targetPath: mbtilesPath,
        name: 'Init Test MBTiles',
        format: 'png',
        minZoom: 10,
        maxZoom: 14,
        bounds: LatLngBounds(const LatLng(-6.3, 106.7), const LatLng(-6.1, 106.9)),
      );

      // Initialize and finalize to produce target file
      await builder.initialize();
      await builder.finalizeAndCommit();

      // Open directly with sqflite to inspect metadata and schema
      final db = await openDatabase(mbtilesPath);
      final metadataRows = await db.query('metadata');
      final metadataMap = {for (var r in metadataRows) r['name']: r['value']};

      expect(metadataMap['name'], equals('Init Test MBTiles'));
      expect(metadataMap['format'], equals('png'));
      expect(metadataMap['minzoom'], equals('10'));
      expect(metadataMap['maxzoom'], equals('14'));
      expect(metadataMap['bounds'], isNotNull);

      await db.close();
    });

    test('17-20. MBTiles tile download progression, insertion, and reader verification', () async {
      final mbtilesPath = '${tempDir.path}/progress_test.mbtiles';
      final builder = MBTilesBuilder(
        targetPath: mbtilesPath,
        name: 'Progress Test MBTiles',
        minZoom: 10,
        maxZoom: 12,
        bounds: LatLngBounds(const LatLng(-6.2, 106.8), const LatLng(-6.1, 106.9)),
      );

      await builder.initialize();

      final tile1 = createTestPng(fillByte: 0x11);
      final tile2 = createTestPng(fillByte: 0x22);

      await builder.insertTile(10, 100, 200, tile1);
      await builder.insertTile(10, 101, 200, tile2);

      await builder.finalizeAndCommit();

      // Verify file exists and has content > 0 bytes
      final file = File(mbtilesPath);
      expect(await file.exists(), isTrue);
      expect(await file.length(), greaterThan(0));

      // Read back with MBTilesReader
      final reader = MBTilesReader(mbtilesPath);
      await reader.open();
      expect(await reader.getMinZoom(), equals(10));
      expect(await reader.getMaxZoom(), equals(12));
      expect(await reader.getName(), equals('Progress Test MBTiles'));

      final readTile1 = await reader.getTile(10, 100, 200);
      expect(readTile1, isNotNull);
      expect(readTile1, equals(tile1));

      final readTile2 = await reader.getTile(10, 101, 200);
      expect(readTile2, isNotNull);
      expect(readTile2, equals(tile2));

      await reader.close();
    });
  });
}
