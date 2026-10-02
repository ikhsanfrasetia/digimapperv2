import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'persistent_tile_cache_store.dart';

/// Two-Level (L1 RAM + L2 Persistent SQLite) Tile Cache Manager.
/// Provides ultra-fast in-memory access and persistent disk survival.
class TileCacheManager {
  final int maxMemoryCacheSize;
  final PersistentTileCacheStore store;

  // L1 In-Memory LRU Cache: key = 'sourceId/z/x/y'
  final LinkedHashMap<String, Uint8List> _memoryCache = LinkedHashMap<String, Uint8List>();

  TileCacheManager({
    this.maxMemoryCacheSize = 250,
    PersistentTileCacheStore? store,
  }) : store = store ?? PersistentTileCacheStore.instance;

  static final TileCacheManager instance = TileCacheManager();

  String _getKey(String sourceId, int z, int x, int y) => '$sourceId/$z/$x/$y';

  /// Saves tile to L1 memory cache synchronously.
  void putInMemory(String sourceId, int z, int x, int y, Uint8List data) {
    final key = _getKey(sourceId, z, x, y);
    if (_memoryCache.containsKey(key)) {
      _memoryCache.remove(key);
    } else if (_memoryCache.length >= maxMemoryCacheSize) {
      _memoryCache.remove(_memoryCache.keys.first); // Evict oldest
    }
    _memoryCache[key] = data;
  }

  /// Retrieves tile from L1 memory cache synchronously.
  Uint8List? getFromMemory(String sourceId, int z, int x, int y) {
    final key = _getKey(sourceId, z, x, y);
    if (!_memoryCache.containsKey(key)) return null;

    final data = _memoryCache.remove(key)!;
    _memoryCache[key] = data; // Move to end (most recent)
    return data;
  }

  /// Two-level get: First checks L1 RAM cache, then falls back to L2 SQLite disk cache.
  Future<Uint8List?> getAsync(String sourceId, int z, int x, int y) async {
    // 1. L1 RAM Cache Hit
    final memTile = getFromMemory(sourceId, z, x, y);
    if (memTile != null) return memTile;

    // 2. L2 Persistent Disk Cache Lookup
    final diskTile = await store.getTile(sourceId, z, x, y);
    if (diskTile != null) {
      putInMemory(sourceId, z, x, y, diskTile);
      return diskTile;
    }

    return null;
  }

  /// Two-level put: Stores in L1 RAM cache and persists asynchronously to L2 SQLite disk store.
  Future<void> putAsync(
    String sourceId,
    int z,
    int x,
    int y,
    Uint8List data, {
    String? etag,
    String? lastModified,
    String? cacheControl,
    int? ttlSeconds,
  }) async {
    if (data.isEmpty) return;

    // Put in L1 RAM cache immediately
    putInMemory(sourceId, z, x, y, data);

    // Persist to L2 SQLite storage asynchronously
    try {
      await store.putTile(
        sourceId,
        z,
        x,
        y,
        data,
        etag: etag,
        lastModified: lastModified,
        cacheControl: cacheControl,
        ttlSeconds: ttlSeconds,
      );
    } catch (e) {
      debugPrint('[TileCacheManager] Failed to persist tile to SQLite: $e');
    }
  }

  /// Returns total disk cache footprint in bytes.
  Future<int> getDiskCacheSizeBytes({String? sourceId}) =>
      store.getCacheSizeBytes(sourceId: sourceId);

  /// Returns total count of persisted tiles in disk cache.
  Future<int> getDiskCachedTileCount({String? sourceId}) =>
      store.getCachedTileCount(sourceId: sourceId);

  /// Clears both L1 memory cache and L2 SQLite disk cache.
  Future<void> clearAll({String? sourceId}) async {
    if (sourceId != null) {
      _memoryCache.removeWhere((key, _) => key.startsWith('$sourceId/'));
    } else {
      _memoryCache.clear();
    }
    await store.clearCache(sourceId: sourceId);
  }

  // ==========================================
  // BACKWARD-COMPATIBILITY OVERLOADS
  // ==========================================

  /// Backward-compatible synchronous put using default 'osm' source.
  void put(int z, int x, int y, Uint8List data, [String sourceId = 'osm']) {
    putInMemory(sourceId, z, x, y, data);
    // Non-blocking disk persist
    store.putTile(sourceId, z, x, y, data).catchError((_) {});
  }

  /// Backward-compatible synchronous get from L1 RAM cache.
  Uint8List? get(int z, int x, int y, [String sourceId = 'osm']) {
    return getFromMemory(sourceId, z, x, y);
  }

  /// Backward-compatible clear of in-memory cache.
  void clear() {
    _memoryCache.clear();
  }
}
