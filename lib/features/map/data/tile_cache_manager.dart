import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'persistent_tile_cache_store.dart';

/// Two-Level (L1 RAM + L2 Persistent SQLite) Tile Cache Manager.
/// Provides ultra-fast in-memory access and persistent disk survival.
///
/// On first launch after Phase 27.1 hardening, performs a one-time
/// sanitization of legacy poisoned OSM network cache entries before
/// any tile read is allowed (gated via [ensureInitialized]).
class TileCacheManager {
  /// SharedPreferences key for the one-time sanitization migration marker.
  static const String _hardeningMigrationKey =
      'PHASE27_1_TILE_CACHE_HARDENING_APPLIED';

  final int maxMemoryCacheSize;
  final PersistentTileCacheStore store;

  /// Optional injected SharedPreferences for testing.
  final SharedPreferences? _injectedPrefs;

  // L1 In-Memory LRU Cache: key = 'sourceId/z/x/y'
  final LinkedHashMap<String, Uint8List> _memoryCache = LinkedHashMap<String, Uint8List>();

  /// Completer-based gate ensuring initialization (including one-time
  /// legacy cache sanitization) completes before any L2 cache read.
  Completer<void>? _initCompleter;
  bool _initialized = false;

  TileCacheManager({
    this.maxMemoryCacheSize = 250,
    PersistentTileCacheStore? store,
    SharedPreferences? prefs,
  })  : store = store ?? PersistentTileCacheStore.instance,
        _injectedPrefs = prefs;

  static final TileCacheManager instance = TileCacheManager();

  String _getKey(String sourceId, int z, int x, int y) => '$sourceId/$z/$x/$y';

  /// Whether the one-time post-hardening initialization has completed.
  bool get isInitialized => _initialized;

  // ==========================================
  // ONE-TIME INITIALIZATION & SANITIZATION GATE
  // ==========================================

  /// Initializes the cache manager and performs a one-time legacy OSM cache
  /// sanitization if the Phase 27.1 hardening migration has not yet been applied.
  ///
  /// This method is safe to call concurrently from multiple callers:
  /// - Exactly one initialization runs.
  /// - All concurrent callers await the same Completer.
  /// - No tile cache reads can occur before initialization completes.
  Future<void> ensureInitialized() async {
    if (_initialized) return;

    if (_initCompleter != null) {
      // Another caller is already running initialization — wait for it.
      return _initCompleter!.future;
    }

    final completer = Completer<void>();
    _initCompleter = completer;

    try {
      // 1. Ensure L2 SQLite store is open
      await store.init();

      // 2. Check migration marker
      final prefs = _injectedPrefs ?? await SharedPreferences.getInstance();
      final alreadyMigrated = prefs.getBool(_hardeningMigrationKey) ?? false;

      if (!alreadyMigrated) {
        // 3. Perform one-time legacy OSM cache sanitization
        debugPrint('[TileCacheManager] Phase 27.1 hardening migration: purging legacy OSM cache...');

        await sanitizeNetworkCache(sourceId: 'osm');

        // 4. Persist migration marker only after successful sanitization
        final markerWritten = await prefs.setBool(_hardeningMigrationKey, true);
        if (markerWritten) {
          debugPrint('[TileCacheManager] Phase 27.1 hardening migration: COMPLETE. Marker persisted.');
        } else {
          debugPrint('[TileCacheManager] Phase 27.1 hardening migration: WARNING — marker write failed. Will retry next launch.');
        }
      } else {
        debugPrint('[TileCacheManager] Phase 27.1 hardening migration: already applied. Skipping.');
      }

      _initialized = true;
      completer.complete();
    } catch (e) {
      debugPrint('[TileCacheManager] Phase 27.1 hardening migration FAILED: $e');
      // Graceful degradation: allow app to continue even if migration fails.
      // Do NOT write the migration marker — sanitization will be retried next launch.
      _initialized = true;
      completer.complete();
    } finally {
      _initCompleter = null;
    }
  }


  // ==========================================
  // L1 RAM CACHE OPERATIONS (Synchronous, no gate required)
  // ==========================================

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

  // ==========================================
  // TWO-LEVEL CACHE OPERATIONS (Gated behind initialization)
  // ==========================================

  /// Two-level get: First checks L1 RAM cache, then falls back to L2 SQLite disk cache.
  /// Waits for initialization (including legacy sanitization) to complete before
  /// accessing L2 SQLite, ensuring no poisoned tiles can be returned.
  Future<Uint8List?> getAsync(String sourceId, int z, int x, int y) async {
    // 1. L1 RAM Cache Hit (no gate needed — RAM is always clean post-startup)
    final memTile = getFromMemory(sourceId, z, x, y);
    if (memTile != null) return memTile;

    // 2. Ensure initialization complete before accessing L2 SQLite
    await ensureInitialized();

    // 3. L2 Persistent Disk Cache Lookup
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

    // Ensure initialization before writing to L2
    await ensureInitialized();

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

  /// Sanitizes network tile cache by purging entries for [sourceId] (defaults to 'osm').
  /// This removes potentially poisoned or outdated network tiles from L1 RAM and L2 SQLite cache.
  /// Does NOT affect offline MBTiles, tracks.db, or tree_mapping.db.
  Future<void> sanitizeNetworkCache({String sourceId = 'osm'}) async {
    await clearAll(sourceId: sourceId);
    debugPrint('[TileCacheManager] Sanitized network cache for source: $sourceId');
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
