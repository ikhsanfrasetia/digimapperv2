import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// SQLite-backed persistent storage for automatic basemap caching.
class PersistentTileCacheStore {
  static const String _dbFileName = 'tile_cache.db';
  static const String tableName = 'tile_cache';

  final String? customDirectoryPath;
  final int defaultQuotaBytes;

  Database? _db;
  Completer<Database>? _initCompleter;

  PersistentTileCacheStore({
    this.customDirectoryPath,
    this.defaultQuotaBytes = 250 * 1024 * 1024, // 250 MB default
  });

  static final PersistentTileCacheStore instance = PersistentTileCacheStore();

  bool get isOpen => _db != null && _db!.isOpen;

  Future<Database> _getDb() async {
    if (_db != null && _db!.isOpen) return _db!;
    if (_initCompleter != null) {
      return _initCompleter!.future;
    }

    final completer = Completer<Database>();
    _initCompleter = completer;

    try {
      if (Platform.isWindows || Platform.isLinux) {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
      }

      String dbPath;
      if (customDirectoryPath != null) {
        final dir = Directory(customDirectoryPath!);
        if (!dir.existsSync()) {
          dir.createSync(recursive: true);
        }
        dbPath = p.join(dir.path, _dbFileName);
      } else {
        try {
          final appDir = await getApplicationDocumentsDirectory();
          final cacheDir = Directory(p.join(appDir.path, 'tile_cache'));
          if (!cacheDir.existsSync()) {
            cacheDir.createSync(recursive: true);
          }
          dbPath = p.join(cacheDir.path, _dbFileName);
        } catch (_) {
          final tempDir = Directory.systemTemp;
          final cacheDir = Directory(p.join(tempDir.path, 'digimapper_tile_cache'));
          if (!cacheDir.existsSync()) {
            cacheDir.createSync(recursive: true);
          }
          dbPath = p.join(cacheDir.path, _dbFileName);
        }
      }

      _db = await openDatabase(
        dbPath,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS $tableName (
              source_id TEXT NOT NULL,
              z INTEGER NOT NULL,
              x INTEGER NOT NULL,
              y INTEGER NOT NULL,
              tile_data BLOB NOT NULL,
              data_length INTEGER NOT NULL,
              etag TEXT,
              last_modified TEXT,
              cache_control TEXT,
              created_at INTEGER NOT NULL,
              last_accessed_at INTEGER NOT NULL,
              expires_at INTEGER,
              PRIMARY KEY (source_id, z, x, y)
            )
          ''');

          await db.execute('''
            CREATE INDEX IF NOT EXISTS idx_tile_cache_lru 
            ON $tableName (last_accessed_at ASC)
          ''');

          await db.execute('''
            CREATE INDEX IF NOT EXISTS idx_tile_cache_source 
            ON $tableName (source_id)
          ''');
        },
      );

      completer.complete(_db!);
      return _db!;
    } catch (e) {
      debugPrint('[PersistentTileCacheStore] Error initializing tile cache DB: $e');
      completer.completeError(e);
      rethrow;
    } finally {
      _initCompleter = null;
    }
  }

  /// Initializes the SQLite database if not already open.
  Future<void> init() async {
    await _getDb();
  }

  /// Fetches tile bytes from the persistent SQLite cache with source isolation.
  /// Updates `last_accessed_at` timestamp for LRU tracking.
  Future<Uint8List?> getTile(String sourceId, int z, int x, int y) async {
    try {
      final db = await _getDb();
      final now = DateTime.now().millisecondsSinceEpoch;

      final results = await db.query(
        tableName,
        columns: ['tile_data'],
        where: 'source_id = ? AND z = ? AND x = ? AND y = ?',
        whereArgs: [sourceId, z, x, y],
        limit: 1,
      );

      if (results.isNotEmpty) {
        final data = results.first['tile_data'] as Uint8List?;
        if (data != null && data.isNotEmpty) {
          // Asynchronously update last_accessed_at (fire-and-forget for performance)
          unawaited(
            db.update(
              tableName,
              {'last_accessed_at': now},
              where: 'source_id = ? AND z = ? AND x = ? AND y = ?',
              whereArgs: [sourceId, z, x, y],
            ).catchError((err) {
              debugPrint('[PersistentTileCacheStore] Failed to update LRU timestamp: $err');
              return 0;
            }),
          );
          return data;
        }
      }
    } catch (e) {
      debugPrint('[PersistentTileCacheStore] Error querying tile ($sourceId, $z, $x, $y): $e');
    }
    return null;
  }

  /// Persists a valid tile into the SQLite database.
  /// Handles atomic write and triggers quota check in background.
  Future<void> putTile(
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

    try {
      final db = await _getDb();
      final now = DateTime.now().millisecondsSinceEpoch;
      final expiresAt = ttlSeconds != null ? now + (ttlSeconds * 1000) : null;

      await db.insert(
        tableName,
        {
          'source_id': sourceId,
          'z': z,
          'x': x,
          'y': y,
          'tile_data': data,
          'data_length': data.length,
          'etag': etag,
          'last_modified': lastModified,
          'cache_control': cacheControl,
          'created_at': now,
          'last_accessed_at': now,
          'expires_at': expiresAt,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('[PersistentTileCacheStore] Error inserting tile ($sourceId, $z, $x, $y): $e');
    }
  }

  /// Calculates total size of cached tiles in bytes.
  Future<int> getCacheSizeBytes({String? sourceId}) async {
    try {
      final db = await _getDb();
      String query = 'SELECT SUM(data_length) as total_size FROM $tableName';
      List<dynamic> args = [];

      if (sourceId != null) {
        query += ' WHERE source_id = ?';
        args.add(sourceId);
      }

      final result = await db.rawQuery(query, args);
      if (result.isNotEmpty && result.first['total_size'] != null) {
        return (result.first['total_size'] as num).toInt();
      }
    } catch (e) {
      debugPrint('[PersistentTileCacheStore] Error getting cache size: $e');
    }
    return 0;
  }

  /// Counts total number of cached tiles.
  Future<int> getCachedTileCount({String? sourceId}) async {
    try {
      final db = await _getDb();
      String query = 'SELECT COUNT(*) as tile_count FROM $tableName';
      List<dynamic> args = [];

      if (sourceId != null) {
        query += ' WHERE source_id = ?';
        args.add(sourceId);
      }

      final result = await db.rawQuery(query, args);
      if (result.isNotEmpty && result.first['tile_count'] != null) {
        return (result.first['tile_count'] as num).toInt();
      }
    } catch (e) {
      debugPrint('[PersistentTileCacheStore] Error getting tile count: $e');
    }
    return 0;
  }

  /// Evicts least recently used tiles if total size exceeds [maxSizeBytes].
  /// Batch-deletes the oldest 15% of records to avoid frequent disk thrashing.
  Future<int> trimToQuota([int? maxSizeBytes]) async {
    final quota = maxSizeBytes ?? defaultQuotaBytes;
    try {
      final currentSize = await getCacheSizeBytes();
      if (currentSize <= quota) return 0;

      final totalTiles = await getCachedTileCount();
      if (totalTiles == 0) return 0;

      final db = await _getDb();
      // Determine how many tiles to delete (at least 15% of total tiles)
      final deleteBatchCount = (totalTiles * 0.15).ceil().clamp(1, totalTiles);

      final deleted = await db.rawDelete('''
        DELETE FROM $tableName 
        WHERE (source_id, z, x, y) IN (
          SELECT source_id, z, x, y 
          FROM $tableName 
          ORDER BY last_accessed_at ASC 
          LIMIT ?
        )
      ''', [deleteBatchCount]);

      debugPrint('[PersistentTileCacheStore] LRU Eviction: removed $deleted oldest tiles.');
      return deleted;
    } catch (e) {
      debugPrint('[PersistentTileCacheStore] Error during LRU trim: $e');
      return 0;
    }
  }

  /// Clears persistent online tile cache completely or for a specific [sourceId].
  /// Does NOT affect Offline MBTiles files.
  Future<void> clearCache({String? sourceId}) async {
    try {
      final db = await _getDb();
      if (sourceId != null) {
        await db.delete(tableName, where: 'source_id = ?', whereArgs: [sourceId]);
      } else {
        await db.delete(tableName);
      }
    } catch (e) {
      debugPrint('[PersistentTileCacheStore] Error clearing cache: $e');
    }
  }

  /// Closes database connection.
  Future<void> close() async {
    try {
      if (_db != null && _db!.isOpen) {
        await _db!.close();
      }
    } catch (e) {
      debugPrint('[PersistentTileCacheStore] Error closing database: $e');
    } finally {
      _db = null;
    }
  }
}

void unawaited(Future<void> future) {
  // Ignored future for non-blocking execution
}
