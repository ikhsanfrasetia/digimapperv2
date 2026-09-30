import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MBTilesReader {
  Database? _database;
  final String path;
  Map<String, String>? _cachedMetadata;

  MBTilesReader(this.path);

  bool get isOpen => _database != null && _database!.isOpen;

  Future<void> open() async {
    if (isOpen) return;

    if (Platform.isWindows || Platform.isLinux) {
      databaseFactory = databaseFactoryFfi;
    }

    final file = File(path);
    if (!file.existsSync()) {
      throw FileSystemException('File MBTiles tidak ditemukan', path);
    }

    try {
      _database = await openDatabase(
        path,
        readOnly: true,
        singleInstance: false,
      );
      // Validate schema has tiles table or view
      final tables = await _database!.rawQuery(
        "SELECT name FROM sqlite_master WHERE type IN ('table', 'view') AND name = 'tiles'",
      );
      if (tables.isEmpty) {
        await close();
        throw const FormatException('File SQLite bukan format MBTiles yang valid (tabel "tiles" tidak ditemukan).');
      }
    } catch (e) {
      if (isOpen) {
        await close();
      }
      rethrow;
    }
  }

  Future<void> close() async {
    try {
      if (_database != null && _database!.isOpen) {
        await _database!.close();
      }
    } catch (e) {
      debugPrint('[MBTilesReader] Error closing database: $e');
    } finally {
      _database = null;
      _cachedMetadata = null;
    }
  }

  Future<Uint8List?> getTile(int z, int x, int y) async {
    if (_database == null || !_database!.isOpen) return null;

    try {
      // Convert XYZ to TMS for standard MBTiles
      // y_tms = (2^z - 1) - y_xyz
      final int yTms = (pow(2, z).toInt() - 1) - y;

      final List<Map<String, dynamic>> results = await _database!.query(
        'tiles',
        columns: ['tile_data'],
        where: 'zoom_level = ? AND tile_column = ? AND tile_row = ?',
        whereArgs: [z, x, yTms],
      );

      if (results.isNotEmpty) {
        return results.first['tile_data'] as Uint8List?;
      }
    } catch (e) {
      debugPrint('[MBTilesReader] Error querying tile ($z, $x, $y): $e');
    }
    return null;
  }

  Future<Map<String, String>> getMetadata() async {
    if (_cachedMetadata != null) return _cachedMetadata!;
    if (_database == null || !_database!.isOpen) return {};

    try {
      final List<Map<String, dynamic>> results = await _database!.query('metadata');
      final Map<String, String> metadata = {};
      for (var row in results) {
        final name = row['name']?.toString();
        final val = row['value']?.toString();
        if (name != null && val != null) {
          metadata[name] = val;
        }
      }
      _cachedMetadata = metadata;
      return metadata;
    } catch (e) {
      debugPrint('[MBTilesReader] Error querying metadata: $e');
      return {};
    }
  }

  Future<LatLngBounds?> getBounds() async {
    final meta = await getMetadata();
    final boundsStr = meta['bounds'];
    if (boundsStr == null || boundsStr.isEmpty) return null;

    try {
      // Format: "minLon,minLat,maxLon,maxLat"
      final parts = boundsStr.split(',').map((s) => double.parse(s.trim())).toList();
      if (parts.length >= 4) {
        final minLon = parts[0];
        final minLat = parts[1];
        final maxLon = parts[2];
        final maxLat = parts[3];
        return LatLngBounds(LatLng(minLat, minLon), LatLng(maxLat, maxLon));
      }
    } catch (e) {
      debugPrint('[MBTilesReader] Error parsing bounds "$boundsStr": $e');
    }
    return null;
  }

  Future<int?> getMinZoom() async {
    final meta = await getMetadata();
    final zoomStr = meta['minzoom'];
    if (zoomStr != null) {
      return int.tryParse(zoomStr.trim());
    }
    return null;
  }

  Future<int?> getMaxZoom() async {
    final meta = await getMetadata();
    final zoomStr = meta['maxzoom'];
    if (zoomStr != null) {
      return int.tryParse(zoomStr.trim());
    }
    return null;
  }

  Future<String?> getName() async {
    final meta = await getMetadata();
    return meta['name'];
  }

  Future<String?> getFormat() async {
    final meta = await getMetadata();
    return meta['format'];
  }
}
