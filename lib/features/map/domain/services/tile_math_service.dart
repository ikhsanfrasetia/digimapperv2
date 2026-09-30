import 'dart:math';
import 'package:latlong2/latlong.dart';
import 'package:flutter_map/flutter_map.dart';

class TileCoord {
  final int z;
  final int x;
  final int y;

  const TileCoord(this.z, this.x, this.y);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TileCoord &&
          runtimeType == other.runtimeType &&
          z == other.z &&
          x == other.x &&
          y == other.y;

  @override
  int get hashCode => Object.hash(z, x, y);

  @override
  String toString() => 'TileCoord(z: $z, x: $x, y: $y)';
}

class TileMathService {
  TileMathService._();

  /// Converts a longitude to Tile X coordinate at given zoom level.
  static int lon2tileX(double lon, int zoom) {
    final x = ((lon + 180.0) / 360.0 * pow(2.0, zoom)).floor();
    final maxTile = pow(2, zoom).toInt() - 1;
    return x.clamp(0, maxTile);
  }

  /// Converts a latitude to Tile Y coordinate (XYZ standard, top-down) at given zoom level.
  static int lat2tileY(double lat, int zoom) {
    // Clamp latitude to standard Web Mercator limits (-85.05112878 to 85.05112878)
    final clampedLat = lat.clamp(-85.05112878, 85.05112878);
    final latRad = clampedLat * pi / 180.0;
    final y = ((1.0 - log(tan(latRad) + 1.0 / cos(latRad)) / pi) / 2.0 * pow(2.0, zoom)).floor();
    final maxTile = pow(2, zoom).toInt() - 1;
    return y.clamp(0, maxTile);
  }

  /// Converts Tile X coordinate to Longitude (western boundary).
  static double tileX2lon(int x, int zoom) {
    return x / pow(2.0, zoom) * 360.0 - 180.0;
  }

  /// Converts Tile Y coordinate to Latitude (northern boundary).
  static double tileY2lat(int y, int zoom) {
    final n = pi - 2.0 * pi * y / pow(2.0, zoom);
    return 180.0 / pi * atan(0.5 * (exp(n) - exp(-n)));
  }

  /// Calculates all tile coordinates covering [bounds] across the zoom range [minZoom]..[maxZoom].
  static List<TileCoord> calculateTileCoords({
    required LatLngBounds bounds,
    required int minZoom,
    required int maxZoom,
  }) {
    final List<TileCoord> tiles = [];
    final effectiveMinZoom = minZoom.clamp(0, 22);
    final effectiveMaxZoom = maxZoom.clamp(effectiveMinZoom, 22);

    for (int z = effectiveMinZoom; z <= effectiveMaxZoom; z++) {
      final minX = lon2tileX(bounds.southWest.longitude, z);
      final maxX = lon2tileX(bounds.northEast.longitude, z);

      // In Web Mercator XYZ, higher latitude has smaller Y value
      final minY = lat2tileY(bounds.northEast.latitude, z);
      final maxY = lat2tileY(bounds.southWest.latitude, z);

      final startX = min(minX, maxX);
      final endX = max(minX, maxX);
      final startY = min(minY, maxY);
      final endY = max(minY, maxY);

      for (int x = startX; x <= endX; x++) {
        for (int y = startY; y <= endY; y++) {
          tiles.add(TileCoord(z, x, y));
        }
      }
    }
    return tiles;
  }

  /// Estimates the total count of tiles without generating the full coordinate list in memory.
  static int estimateTileCount({
    required LatLngBounds bounds,
    required int minZoom,
    required int maxZoom,
  }) {
    int count = 0;
    final effectiveMinZoom = minZoom.clamp(0, 22);
    final effectiveMaxZoom = maxZoom.clamp(effectiveMinZoom, 22);

    for (int z = effectiveMinZoom; z <= effectiveMaxZoom; z++) {
      final minX = lon2tileX(bounds.southWest.longitude, z);
      final maxX = lon2tileX(bounds.northEast.longitude, z);
      final minY = lat2tileY(bounds.northEast.latitude, z);
      final maxY = lat2tileY(bounds.southWest.latitude, z);

      final xCount = (max(minX, maxX) - min(minX, maxX)).toInt() + 1;
      final yCount = (max(minY, maxY) - min(minY, maxY)).toInt() + 1;
      count += (xCount * yCount);
    }
    return count;
  }

  /// Estimates the download storage size in bytes based on tile count and format.
  /// (PNG average: 25KB/tile, JPG/WEBP average: 18KB/tile)
  static int estimateStorageBytes({
    required int tileCount,
    String format = 'png',
  }) {
    final avgTileBytes = format.toLowerCase() == 'jpg' || format.toLowerCase() == 'jpeg' || format.toLowerCase() == 'webp'
        ? 18 * 1024
        : 25 * 1024;
    return tileCount * avgTileBytes;
  }

  /// Formats byte size into human readable string (KB, MB, GB).
  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  /// Approximate geographic surface area of [bounds] in Hectares (Ha).
  static double calculateAreaHectares(LatLngBounds bounds) {
    const double r = 6378137.0; // WGS84 Earth radius in meters
    final dLat = (bounds.northEast.latitude - bounds.southWest.latitude).abs() * pi / 180.0;
    final dLon = (bounds.northEast.longitude - bounds.southWest.longitude).abs() * pi / 180.0;
    final avgLat = (bounds.northEast.latitude + bounds.southWest.latitude) / 2.0 * pi / 180.0;

    final widthMeters = dLon * r * cos(avgLat);
    final heightMeters = dLat * r;
    final areaSqMeters = widthMeters * heightMeters;
    return areaSqMeters / 10000.0; // 1 Ha = 10,000 m²
  }
}
