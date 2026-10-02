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
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x60, 0x60, 0x60, 0x60,
  0x00, 0x00, 0x00, 0x05, 0x00, 0x01, 0xA7, 0x22, 0x01, 0x61, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// Unified FlutterMap TileProvider supporting:
/// 1. Offline MBTiles reader (source-isolated)
/// 2. L1 RAM Cache -> L2 SQLite Persistent Disk Cache
/// 3. Online Tile Fetching & Passive Auto-Caching
/// 4. Safe Empty State fallback with zero offline HTTP retry storms.
class FallbackTileProvider extends TileProvider {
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
    this.userAgent = 'DigiMapper/1.0 (Offline Mobile GIS; contact: info@digimapper.app)',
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

  static int _lastNetworkFailureTimestamp = 0;
  static const int _offlineFailFastCooldownMs = 3000;

  FallbackTileImage({
    required this.sourceId,
    this.urlTemplate,
    this.mbtilesReader,
    required this.cacheManager,
    required this.z,
    required this.x,
    required this.y,
    this.headers = const {},
    required this.userAgent,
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
      if (isOfflineOnly || urlTemplate == null || urlTemplate!.isEmpty) {
        // Offline mode or no URL -> Safe empty tile immediately (NO HTTP request)
        return await _decodeBytes(transparent1x1TileBytes, decode);
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - _lastNetworkFailureTimestamp < _offlineFailFastCooldownMs) {
        // Recent network failure -> Fail fast to avoid socket exhaustion
        return await _decodeBytes(transparent1x1TileBytes, decode);
      }

      // -------------------------------------------------------------
      // 4. Online HTTP Fetch & Passive Cache Persistence
      // -------------------------------------------------------------
      try {
        final url = urlTemplate!
            .replaceAll('{z}', z.toString())
            .replaceAll('{x}', x.toString())
            .replaceAll('{y}', y.toString());

        final client = customHttpClient ?? HttpClient()
          ..connectionTimeout = const Duration(seconds: 8);

        final request = await client.getUrl(Uri.parse(url));
        request.headers.set('User-Agent', userAgent);
        headers.forEach((k, v) => request.headers.set(k, v));

        final response = await request.close().timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          final bytesBuilder = BytesBuilder();
          await for (final chunk in response) {
            bytesBuilder.add(chunk);
          }
          final rawData = bytesBuilder.takeBytes();

          if (_isValidImageBytes(rawData)) {
            // Parse caching metadata if present
            final etag = response.headers.value(HttpHeaders.etagHeader);
            final lastModified = response.headers.value(HttpHeaders.lastModifiedHeader);
            final cacheControl = response.headers.value(HttpHeaders.cacheControlHeader);

            // Reset network failure cooldown
            _lastNetworkFailureTimestamp = 0;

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

            if (customHttpClient == null) client.close(force: true);
            return await _decodeBytes(rawData, decode);
          }
        }

        if (customHttpClient == null) client.close(force: true);
      } catch (e) {
        // Network exception (SocketException, TimeoutException, etc.)
        _lastNetworkFailureTimestamp = DateTime.now().millisecondsSinceEpoch;
        debugPrint('[FallbackTileProvider] HTTP fetch error for ($sourceId, $z, $x, $y): $e');
      }
    } catch (e) {
      debugPrint('[FallbackTileProvider] Error during tile load: $e');
    }

    // Safe fallback if online request failed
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
