import 'dart:typed_data';
import 'dart:collection';

class TileCacheManager {
  final int maxCacheSize;
  final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap<String, Uint8List>();

  TileCacheManager({this.maxCacheSize = 200});

  void put(int z, int x, int y, Uint8List data) {
    final key = _getKey(z, x, y);
    if (_cache.containsKey(key)) {
      _cache.remove(key); // Move to end (most recent)
    } else if (_cache.length >= maxCacheSize) {
      _cache.remove(_cache.keys.first); // Remove oldest
    }
    _cache[key] = data;
  }

  Uint8List? get(int z, int x, int y) {
    final key = _getKey(z, x, y);
    if (!_cache.containsKey(key)) return null;
    
    final data = _cache.remove(key)!;
    _cache[key] = data; // Move to end (most recent)
    return data;
  }

  void clear() {
    _cache.clear();
  }

  String _getKey(int z, int x, int y) => '$z/$x/$y';
}
