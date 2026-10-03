import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../domain/services/tile_math_service.dart';

class MBTilesBuilder {
  final String targetPath;
  final String tempPath;
  final String name;
  final String format;
  final int minZoom;
  final int maxZoom;
  final LatLngBounds bounds;
  final String attribution;

  Database? _database;
  bool _isInitialized = false;
  int _insertedTileCount = 0;

  MBTilesBuilder({
    required this.targetPath,
    required this.name,
    this.format = 'jpg',
    required this.minZoom,
    required this.maxZoom,
    required this.bounds,
    this.attribution = 'DigiMapper Offline Basemap',
  }) : tempPath = '$targetPath.tmp';

  bool get isInitialized => _isInitialized && _database != null && _database!.isOpen;
  int get insertedTileCount => _insertedTileCount;

  /// Initializes the SQLite MBTiles database file at temporary path and creates tables.
  Future<void> initialize() async {
    if (isInitialized) return;

    if (Platform.isWindows || Platform.isLinux) {
      databaseFactory = databaseFactoryFfi;
    }

    final tempFile = File(tempPath);
    if (tempFile.existsSync()) {
      try {
        tempFile.deleteSync();
      } catch (_) {}
    }

    final targetFile = File(targetPath);
    if (targetFile.existsSync()) {
      try {
        targetFile.deleteSync();
      } catch (_) {}
    }

    // Ensure parent directories exist
    final parentDir = tempFile.parent;
    if (!parentDir.existsSync()) {
      parentDir.createSync(recursive: true);
    }

    _database = await openDatabase(
      tempPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE metadata (name TEXT, value TEXT)');
        await db.execute('CREATE TABLE tiles (zoom_level INTEGER, tile_column INTEGER, tile_row INTEGER, tile_data BLOB)');
        await db.execute('CREATE UNIQUE INDEX tile_index ON tiles (zoom_level, tile_column, tile_row)');

        // Format bounds string: "minLon,minLat,maxLon,maxLat"
        final boundsStr = '${bounds.southWest.longitude.toStringAsFixed(6)},${bounds.southWest.latitude.toStringAsFixed(6)},${bounds.northEast.longitude.toStringAsFixed(6)},${bounds.northEast.latitude.toStringAsFixed(6)}';
        final centerLon = (bounds.southWest.longitude + bounds.northEast.longitude) / 2.0;
        final centerLat = (bounds.southWest.latitude + bounds.northEast.latitude) / 2.0;
        final centerZoom = ((minZoom + maxZoom) / 2.0).round();
        final centerStr = '${centerLon.toStringAsFixed(6)},${centerLat.toStringAsFixed(6)},$centerZoom';

        final metaEntries = {
          'name': name,
          'type': 'baselayer',
          'version': '1.3',
          'description': 'DigiMapper Offline Basemap Dataset',
          'format': format.toLowerCase(),
          'bounds': boundsStr,
          'center': centerStr,
          'minzoom': minZoom.toString(),
          'maxzoom': maxZoom.toString(),
          'attribution': attribution,
        };

        for (final entry in metaEntries.entries) {
          await db.rawInsert(
            'INSERT INTO metadata (name, value) VALUES (?, ?)',
            [entry.key, entry.value],
          );
        }
      },
    );

    // Performance optimizations for bulk insertion
    await _database!.execute('PRAGMA synchronous = OFF');
    await _database!.rawQuery('PRAGMA journal_mode = MEMORY');


    _isInitialized = true;
    _insertedTileCount = 0;
  }

  /// Inserts a single tile into the MBTiles database converting XYZ to TMS.
  Future<void> insertTile(int z, int x, int yXyz, Uint8List tileData) async {
    if (!isInitialized) {
      throw StateError('MBTilesBuilder must be initialized before inserting tiles.');
    }

    // Convert XYZ to TMS for standard MBTiles
    final int yTms = (pow(2, z).toInt() - 1) - yXyz;

    await _database!.rawInsert(
      'INSERT OR REPLACE INTO tiles (zoom_level, tile_column, tile_row, tile_data) VALUES (?, ?, ?, ?)',
      [z, x, yTms, tileData],
    );
    _insertedTileCount++;
  }

  /// Inserts a batch of downloaded tiles within a single SQLite transaction.
  Future<void> insertTilesBatch(List<MapEntry<TileCoord, Uint8List>> batchList) async {
    if (!isInitialized || batchList.isEmpty) return;

    final batch = _database!.batch();
    for (final item in batchList) {
      final coord = item.key;
      final data = item.value;
      final int yTms = (pow(2, coord.z).toInt() - 1) - coord.y;

      batch.rawInsert(
        'INSERT OR REPLACE INTO tiles (zoom_level, tile_column, tile_row, tile_data) VALUES (?, ?, ?, ?)',
        [coord.z, coord.x, yTms, data],
      );
    }
    await batch.commit(noResult: true);
    _insertedTileCount += batchList.length;
  }

  /// Commits all changes, closes the database, and atomically renames the temporary file to target path.
  Future<File> finalizeAndCommit() async {
    if (_database != null && _database!.isOpen) {
      await _database!.execute('PRAGMA synchronous = NORMAL');
      await _database!.close();
    }
    _database = null;
    _isInitialized = false;

    final tempFile = File(tempPath);
    if (!tempFile.existsSync()) {
      throw FileSystemException('Temporary MBTiles file not found during finalize', tempPath);
    }

    // Atomic move / rename
    final targetFile = File(targetPath);
    if (targetFile.existsSync()) {
      targetFile.deleteSync();
    }

    try {
      return await tempFile.rename(targetPath);
    } catch (_) {
      // Fallback if cross-device link error
      final copied = await tempFile.copy(targetPath);
      tempFile.deleteSync();
      return copied;
    }
  }

  /// Cancels the build and removes temporary SQLite file.
  Future<void> cancelAndCleanup() async {
    try {
      if (_database != null && _database!.isOpen) {
        await _database!.close();
      }
    } catch (e) {
      debugPrint('[MBTilesBuilder] Error closing database on cancel: $e');
    } finally {
      _database = null;
      _isInitialized = false;
    }

    final tempFile = File(tempPath);
    if (tempFile.existsSync()) {
      try {
        tempFile.deleteSync();
      } catch (_) {}
    }
  }
}
