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
      _zoomRange = null;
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

  /// Coverage of the file. Uses the "bounds" metadata, or the tiles
  /// themselves when that entry is missing or invalid (common in files
  /// exported from QGIS or GDAL).
  Future<LatLngBounds?> getBounds() async {
    final meta = await getMetadata();
    final boundsStr = meta['bounds'];
    if (boundsStr != null && boundsStr.trim().isNotEmpty) {
      try {
        // Format: "minLon,minLat,maxLon,maxLat"
        final parts = boundsStr.split(',').map((s) => double.parse(s.trim())).toList();
        if (parts.length >= 4) {
          final minLon = parts[0];
          final minLat = parts[1];
          final maxLon = parts[2];
          final maxLat = parts[3];
          final valid = minLat >= -90 && maxLat <= 90 && minLon >= -180 && maxLon <= 180 &&
              minLat < maxLat && minLon < maxLon;
          if (valid) {
            return LatLngBounds(LatLng(minLat, minLon), LatLng(maxLat, maxLon));
          }
        }
      } catch (e) {
        debugPrint('[MBTilesReader] Error parsing bounds "$boundsStr": $e');
      }
    }
    return _boundsFromTiles();
  }

  Future<LatLngBounds?> _boundsFromTiles() async {
    if (_database == null || !_database!.isOpen) return null;
    try {
      final zoom = (await _zoomRangeFromTiles())?.max;
      if (zoom == null) return null;

      final rows = await _database!.rawQuery(
        'SELECT MIN(tile_column) AS min_x, MAX(tile_column) AS max_x, '
        'MIN(tile_row) AS min_y, MAX(tile_row) AS max_y FROM tiles WHERE zoom_level = ?',
        [zoom],
      );
      final row = rows.first;
      final minX = (row['min_x'] as num?)?.toInt();
      final maxX = (row['max_x'] as num?)?.toInt();
      final minY = (row['min_y'] as num?)?.toInt();
      final maxY = (row['max_y'] as num?)?.toInt();
      if (minX == null || maxX == null || minY == null || maxY == null) return null;

      final n = pow(2, zoom).toDouble();
      double lngOf(num x) => x / n * 360.0 - 180.0;
      double latOf(num xyzY) {
        final a = pi * (1 - 2 * xyzY / n);
        return atan((exp(a) - exp(-a)) / 2) * 180.0 / pi;
      }

      // tile_row is TMS (counted from the south), XYZ y = n - 1 - row.
      final north = latOf(n - 1 - maxY);
      final south = latOf(n - minY);
      return LatLngBounds(LatLng(south, lngOf(minX)), LatLng(north, lngOf(maxX + 1)));
    } catch (e) {
      debugPrint('[MBTilesReader] Error computing bounds from tiles: $e');
      return null;
    }
  }

  ({int min, int max})? _zoomRange;

  Future<({int min, int max})?> _zoomRangeFromTiles() async {
    if (_zoomRange != null) return _zoomRange;
    if (_database == null || !_database!.isOpen) return null;
    try {
      final rows = await _database!.rawQuery(
        'SELECT MIN(zoom_level) AS min_z, MAX(zoom_level) AS max_z FROM tiles',
      );
      final minZ = (rows.first['min_z'] as num?)?.toInt();
      final maxZ = (rows.first['max_z'] as num?)?.toInt();
      if (minZ == null || maxZ == null) return null;
      _zoomRange = (min: minZ, max: maxZ);
      return _zoomRange;
    } catch (e) {
      debugPrint('[MBTilesReader] Error reading zoom range: $e');
      return null;
    }
  }

  Future<int?> getMinZoom() async {
    final meta = await getMetadata();
    final fromMeta = int.tryParse(meta['minzoom']?.trim() ?? '');
    if (fromMeta != null) return fromMeta;
    return (await _zoomRangeFromTiles())?.min;
  }

  Future<int?> getMaxZoom() async {
    final meta = await getMetadata();
    final fromMeta = int.tryParse(meta['maxzoom']?.trim() ?? '');
    if (fromMeta != null) return fromMeta;
    return (await _zoomRangeFromTiles())?.max;
  }

  /// Format of the stored tiles, read from one tile: 'png', 'jpg', 'webp',
  /// 'gif', 'pbf' (vector tiles, gzip or raw protobuf), or null when the
  /// file holds no tiles at all.
  Future<String?> detectTileFormat() async {
    if (_database == null || !_database!.isOpen) return null;
    final rows = await _database!.rawQuery('SELECT tile_data FROM tiles LIMIT 1');
    if (rows.isEmpty) return null;
    final data = rows.first['tile_data'];
    if (data is! Uint8List || data.length < 4) return 'unknown';
    if (data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47) return 'png';
    if (data[0] == 0xFF && data[1] == 0xD8) return 'jpg';
    if (data.length >= 12 && data[0] == 0x52 && data[1] == 0x49 && data[8] == 0x57 && data[9] == 0x45) {
      return 'webp';
    }
    if (data[0] == 0x47 && data[1] == 0x49 && data[2] == 0x46) return 'gif';
    // gzip-compressed or raw (field 3 "layers") Mapbox vector tile
    if (data[0] == 0x1F && data[1] == 0x8B) return 'pbf';
    if (data[0] == 0x1A) return 'pbf';
    return 'unknown';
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
