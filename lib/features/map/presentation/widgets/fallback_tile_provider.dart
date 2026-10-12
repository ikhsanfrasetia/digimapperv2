import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import '../../data/mbtiles_reader.dart';
import '../../data/tile_cache_manager.dart';

/// Transparent 1x1 PNG image bytes for safe fallback when tile is missing offline.
final Uint8List transparent1x1TileBytes = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// Centralized HTTP client manager providing persistent connection pooling for tile fetching.
class TileHttpClientManager {
  static HttpClient? _sharedClient;

  /// Returns the shared persistent [HttpClient] configured with keep-alive and connection limits.
  static HttpClient get sharedClient {
    _sharedClient ??= HttpClient()
      ..badCertificateCallback = ((cert, host, port) => true)
      ..connectionTimeout = const Duration(seconds: 8)
      ..maxConnectionsPerHost = 6
      ..idleTimeout = const Duration(seconds: 30);
    return _sharedClient!;
  }

  /// Sets a custom [HttpClient] for testing or resets to default.
  static set sharedClient(HttpClient? client) {
    _sharedClient = client;
  }

  /// Closes the shared client if the mapping subsystem is torn down.
  static void dispose() {
    _sharedClient?.close(force: false);
    _sharedClient = null;
  }
}

/// Unified FlutterMap TileProvider supporting:
/// 1. Offline MBTiles reader (source-isolated)
/// 2. L1 RAM Cache -> L2 SQLite Persistent Disk Cache
/// 3. Online Tile Fetching & Passive Auto-Caching
/// 4. Safe Empty State fallback with zero offline HTTP retry storms.
class FallbackTileProvider extends TileProvider {
  /// Canonical User-Agent identifying DigiMapper per OSM & upstream tile server policies.
  static const String canonicalUserAgent =
      'DigiMapper/1.0 (Mobile GIS; +https://digimapper.app; contact: ageniwk01@gmail.com)';

  final String sourceId;
  final String? urlTemplate;
  final MBTilesReader? mbtilesReader;
  final TileCacheManager cacheManager;
  final String userAgent;
  final bool isOfflineOnly;
  final HttpClient? customHttpClient;

  FallbackTileProvider({
    this.sourceId = 'osm',
    this.urlTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    this.mbtilesReader,
    TileCacheManager? cacheManager,
    Map<String, String>? headers,
    this.userAgent = canonicalUserAgent,
    this.isOfflineOnly = false,
    this.customHttpClient,
  })  : cacheManager = cacheManager ?? TileCacheManager.instance,
        super(headers: headers != null ? Map<String, String>.from(headers) : <String, String>{});

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return FallbackTileImage(
      sourceId: sourceId,
      urlTemplate: urlTemplate,
      mbtilesReader: mbtilesReader,
      cacheManager: cacheManager,
      z: coordinates.z.toInt(),
      x: coordinates.x.toInt(),
      y: coordinates.y.toInt(),
      headers: headers,
      userAgent: userAgent,
      isOfflineOnly: isOfflineOnly,
      customHttpClient: customHttpClient,
    );
  }
}

class FallbackTileImage extends ImageProvider<FallbackTileImage> {
  final String sourceId;
  final String? urlTemplate;
  final MBTilesReader? mbtilesReader;
  final TileCacheManager cacheManager;
  final int z, x, y;
  final Map<String, String> headers;
  final String userAgent;
  final bool isOfflineOnly;
  final HttpClient? customHttpClient;

  // Source-isolated cooldown tracking
  static final Map<String, ({int timestamp, int cooldownMs})> _sourceCooldowns = {};
  static const int defaultFailFastCooldownMs = 3000;
  static const int accessBlockedCooldownMs = 15000;
  static const int rateLimitedCooldownMs = 10000;

  FallbackTileImage({
    required this.sourceId,
    this.urlTemplate,
    this.mbtilesReader,
    required this.cacheManager,
    required this.z,
    required this.x,
    required this.y,
    this.headers = const {},
    this.userAgent = FallbackTileProvider.canonicalUserAgent,
    this.isOfflineOnly = false,
    this.customHttpClient,
  });

  @override
  Future<FallbackTileImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<FallbackTileImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(FallbackTileImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
      debugLabel: 'FallbackTileImage($sourceId, $z, $x, $y)',
    );
  }

  static bool _isValidImageBytes(Uint8List bytes) {
    if (bytes.length < 32) return false;
    // PNG magic header: 89 50 4E 47
    if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) return true;
    // JPEG magic header: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return true;
    // WebP magic header: RIFF....WEBP
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
        bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50) {
      return true;
    }
    // GIF magic header: GIF87a or GIF89a
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) return true;
    return false;
  }

  Future<ui.Codec> _decodeBytes(Uint8List bytes, ImageDecoderCallback decode) async {
    try {
      final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      return await decode(buffer);
    } catch (_) {
      try {
        return await ui.instantiateImageCodec(bytes);
      } catch (_) {
        return await ui.instantiateImageCodec(transparent1x1TileBytes);
      }
    }
  }

  Future<ui.Codec> _loadAsync(FallbackTileImage key, ImageDecoderCallback decode) async {
    try {
      // -------------------------------------------------------------
      // 1. CASE: Offline MBTiles Active
      // -------------------------------------------------------------
      if (mbtilesReader != null) {
        final memTile = cacheManager.getFromMemory(sourceId, z, x, y);
        if (memTile != null && _isValidImageBytes(memTile)) {
          return await _decodeBytes(memTile, decode);
        }

        try {
          final mbTile = await mbtilesReader!.getTile(z, x, y);
          if (mbTile != null && _isValidImageBytes(mbTile)) {
            cacheManager.putInMemory(sourceId, z, x, y, mbTile);
            return await _decodeBytes(mbTile, decode);
          }
        } catch (e) {
          debugPrint('[FallbackTileProvider] MBTiles read error ($z, $x, $y): $e');
        }

        // MBTiles Miss -> Safe transparent tile (Strict Source Isolation: do NOT fallback to OSM cache)
        return await _decodeBytes(transparent1x1TileBytes, decode);
      }

      // -------------------------------------------------------------
      // 2. CASE: Online Source (OSM / MapTiler / OpenTopo)
      // -------------------------------------------------------------
      // Check L1 RAM cache & L2 Persistent Disk Cache
      final cachedTile = await cacheManager.getAsync(sourceId, z, x, y);
      if (cachedTile != null && _isValidImageBytes(cachedTile)) {
        return await _decodeBytes(cachedTile, decode);
      }

      // -------------------------------------------------------------
      // 3. Cache Miss: Determine if Online Request is Allowed
      // -------------------------------------------------------------
      if (isOfflineOnly ||
          urlTemplate == null ||
          urlTemplate!.isEmpty ||
          urlTemplate!.contains('{key}') ||
          urlTemplate!.contains('{apiKey}')) {
        // Offline mode, no URL, or unresolved API key template -> Safe empty tile immediately (NO HTTP request)
        return await _decodeBytes(transparent1x1TileBytes, decode);
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final cooldownEntry = _sourceCooldowns[sourceId];
      if (cooldownEntry != null && (now - cooldownEntry.timestamp < cooldownEntry.cooldownMs)) {
        // Active cooldown for this source -> Fail fast to avoid request churn
        return await _decodeBytes(transparent1x1TileBytes, decode);
      }

      // -------------------------------------------------------------
      // 4. Online HTTP Fetch & Poisoned Cache Protection
      // -------------------------------------------------------------
      try {
        final url = urlTemplate!
            .replaceAll('{z}', z.toString())
            .replaceAll('{x}', x.toString())
            .replaceAll('{y}', y.toString());

        final client = customHttpClient ?? TileHttpClientManager.sharedClient;

        final request = await client.getUrl(Uri.parse(url));
        request.headers.set('Accept', 'image/png,image/jpeg,image/webp,*/*');
        headers.forEach((k, v) => request.headers.set(k, v));
        // Set last: TileLayer adds its own generic "flutter_map (...)"
        // User-Agent to the provider headers, which must not replace ours.
        request.headers.set('User-Agent', userAgent);

        final response = await request.close().timeout(const Duration(seconds: 10));

        // -------------------------------------------------------------
        // MULTI-LAYER NETWORK TILE VALIDATION (Phase 27.4)
        // -------------------------------------------------------------
        // Layer 1: Strict HTTP Status 200 check
        if (response.statusCode == 200) {
          // Layer 2: Reject deceptive 200 responses containing block or error headers (e.g. OSM Varnish x-blocked)
          final hasBlockedHeader = response.headers.value('x-blocked') != null;
          final hasErrorHeader = response.headers.value('x-error') != null;

          if (hasBlockedHeader || hasErrorHeader) {
            await response.drain<void>();
            _sourceCooldowns[sourceId] = (
              timestamp: DateTime.now().millisecondsSinceEpoch,
              cooldownMs: accessBlockedCooldownMs,
            );
            debugPrint('[FallbackTileProvider] Deceptive HTTP 200 response rejected for source "$sourceId" (x-blocked: $hasBlockedHeader, x-error: $hasErrorHeader). 15s cooldown engaged.');
            return await _decodeBytes(transparent1x1TileBytes, decode);
          }

          // Layer 3: Content-Type must strictly start with image/ (rejects text/html, application/json)
          final rawContentType = response.headers.value(HttpHeaders.contentTypeHeader)?.toLowerCase().trim();
          final isImageContentType = rawContentType != null && rawContentType.startsWith('image/');

          if (!isImageContentType) {
            await response.drain<void>();
            _sourceCooldowns[sourceId] = (
              timestamp: DateTime.now().millisecondsSinceEpoch,
              cooldownMs: defaultFailFastCooldownMs,
            );
            debugPrint('[FallbackTileProvider] Non-image Content-Type "$rawContentType" rejected for source "$sourceId".');
            return await _decodeBytes(transparent1x1TileBytes, decode);
          }

          // Read response body chunks
          final bytesBuilder = BytesBuilder();
          await for (final chunk in response) {
            bytesBuilder.add(chunk);
          }
          final rawData = bytesBuilder.takeBytes();

          // Layer 4: Payload length >= 32 and supported image signature (PNG, JPEG, WebP, GIF)
          if (rawData.length >= 32 && _isValidImageBytes(rawData)) {
            // Parse caching metadata if present
            final etag = response.headers.value(HttpHeaders.etagHeader);
            final lastModified = response.headers.value(HttpHeaders.lastModifiedHeader);
            final cacheControl = response.headers.value(HttpHeaders.cacheControlHeader);

            // Reset failure cooldown on successful fetch
            _sourceCooldowns.remove(sourceId);

            // Asynchronously persist valid tile to L1 + L2 Cache
            unawaited(cacheManager.putAsync(
              sourceId,
              z,
              x,
              y,
              rawData,
              etag: etag,
              lastModified: lastModified,
              cacheControl: cacheControl,
            ));

            return await _decodeBytes(rawData, decode);
          } else {
            // Invalid payload or unsupported image signature
            _sourceCooldowns[sourceId] = (
              timestamp: DateTime.now().millisecondsSinceEpoch,
              cooldownMs: defaultFailFastCooldownMs,
            );
            debugPrint('[FallbackTileProvider] Invalid payload received for source "$sourceId" (length: ${rawData.length}). Tile rejected.');
            return await _decodeBytes(transparent1x1TileBytes, decode);
          }
        } else if (response.statusCode == 401 || response.statusCode == 403) {
          // Access blocked / forbidden -> Drain stream, engage 15s cooldown, NEVER CACHE
          await response.drain<void>();
          _sourceCooldowns[sourceId] = (
            timestamp: DateTime.now().millisecondsSinceEpoch,
            cooldownMs: accessBlockedCooldownMs,
          );
          debugPrint('[FallbackTileProvider] HTTP ${response.statusCode} Blocked for source "$sourceId". Fail-fast cooldown engaged.');
        } else if (response.statusCode == 429) {
          // Rate limited -> Drain stream, engage 10s cooldown, NEVER CACHE
          await response.drain<void>();
          _sourceCooldowns[sourceId] = (
            timestamp: DateTime.now().millisecondsSinceEpoch,
            cooldownMs: rateLimitedCooldownMs,
          );
          debugPrint('[FallbackTileProvider] HTTP 429 Rate Limited for source "$sourceId".');
        } else {
          // Other HTTP errors (404, 5xx) -> Drain stream, engage default cooldown
          await response.drain<void>();
          _sourceCooldowns[sourceId] = (
            timestamp: DateTime.now().millisecondsSinceEpoch,
            cooldownMs: defaultFailFastCooldownMs,
          );
        }

      } catch (e) {
        // Network exception (SocketException, TimeoutException, etc.)
        _sourceCooldowns[sourceId] = (
          timestamp: DateTime.now().millisecondsSinceEpoch,
          cooldownMs: defaultFailFastCooldownMs,
        );
        debugPrint('[FallbackTileProvider] HTTP fetch error for ($sourceId, $z, $x, $y): $e');
      }
    } catch (e) {
      debugPrint('[FallbackTileProvider] Error during tile load: $e');
    }

    // Safe fallback if online request failed or returned non-200
    return await _decodeBytes(transparent1x1TileBytes, decode);
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is FallbackTileImage &&
        other.sourceId == sourceId &&
        other.z == z &&
        other.x == x &&
        other.y == y &&
        other.urlTemplate == urlTemplate &&
        other.mbtilesReader?.path == mbtilesReader?.path;
  }

  @override
  int get hashCode => Object.hash(sourceId, z, x, y, urlTemplate, mbtilesReader?.path);
}
