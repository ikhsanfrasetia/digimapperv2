import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import '../../data/mbtiles_reader.dart';
import '../../data/tile_cache_manager.dart';

class MBTilesTileProvider extends TileProvider {
  final MBTilesReader reader;
  final TileCacheManager cache = TileCacheManager();

  MBTilesTileProvider(this.reader);

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MBTileImage(
      reader: reader,
      cache: cache,
      z: coordinates.z.toInt(),
      x: coordinates.x.toInt(),
      y: coordinates.y.toInt(),
    );
  }
}

class MBTileImage extends ImageProvider<MBTileImage> {
  final MBTilesReader reader;
  final TileCacheManager cache;
  final int z, x, y;

  MBTileImage({
    required this.reader,
    required this.cache,
    required this.z,
    required this.x,
    required this.y,
  });

  @override
  Future<MBTileImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<MBTileImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(MBTileImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
      debugLabel: 'MBTileImage($z, $x, $y)',
    );
  }

  Future<ui.Codec> _loadAsync(MBTileImage key, ImageDecoderCallback decode) async {
    var data = cache.get(z, x, y);
    if (data == null) {
      data = await reader.getTile(z, x, y);
      if (data != null) {
        cache.put(z, x, y, data);
      }
    }

    if (data == null) {
      // Fallback or empty tile
      throw Exception('Tile not found');
    }

    final ui.ImmutableBuffer buffer = await ui.ImmutableBuffer.fromUint8List(data);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is MBTileImage &&
        other.z == z &&
        other.x == x &&
        other.y == y &&
        other.reader.path == reader.path;
  }

  @override
  int get hashCode => Object.hash(z, x, y, reader.path);
}

