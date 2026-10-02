import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../models/offline_basemap_meta.dart';

class OfflineBasemapRegistry {
  static const String _indexFileName = 'basemap_meta_index.json';
  final String? baseDirectoryPath;

  OfflineBasemapRegistry({this.baseDirectoryPath});

  static final OfflineBasemapRegistry instance = OfflineBasemapRegistry();

  Future<File> _getIndexFile() async {
    if (baseDirectoryPath != null) {
      final dir = Directory(baseDirectoryPath!);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return File(p.join(dir.path, _indexFileName));
    }

    try {
      final appDir = await getApplicationDocumentsDirectory();
      final basemapsDir = Directory(p.join(appDir.path, 'basemaps'));
      if (!basemapsDir.existsSync()) {
        basemapsDir.createSync(recursive: true);
      }
      return File(p.join(basemapsDir.path, _indexFileName));
    } catch (_) {
      final tempDir = Directory.systemTemp;
      final basemapsDir = Directory(p.join(tempDir.path, 'digimapper_basemaps'));
      if (!basemapsDir.existsSync()) {
        basemapsDir.createSync(recursive: true);
      }
      return File(p.join(basemapsDir.path, _indexFileName));
    }
  }

  /// Initializes the registry if needed.
  Future<void> init() async {
    await _getIndexFile();
  }

  /// Loads all registered offline basemaps from the JSON index file.
  Future<List<OfflineBasemapMeta>> loadAll() async {
    try {
      final file = await _getIndexFile();
      if (!file.existsSync()) return [];

      final content = await file.readAsString();
      if (content.trim().isEmpty) return [];

      final List<dynamic> jsonList = jsonDecode(content);
      final List<OfflineBasemapMeta> result = [];

      for (final item in jsonList) {
        try {
          final meta = OfflineBasemapMeta.fromJson(item as Map<String, dynamic>);
          if (File(meta.filePath).existsSync()) {
            result.add(meta);
          }
        } catch (e) {
          debugPrint('[OfflineBasemapRegistry] Skipping corrupted entry: $e');
        }
      }
      return result;
    } catch (e) {
      debugPrint('[OfflineBasemapRegistry] Error loading registry index: $e');
      return [];
    }
  }

  /// Loads offline basemaps strictly associated with [projectId].
  Future<List<OfflineBasemapMeta>> loadByProject(String projectId) async {
    final all = await loadAll();
    return all.where((m) => m.projectId == projectId).toList();
  }

  /// Alias for loadByProject
  Future<List<OfflineBasemapMeta>> getByProject(String projectId) => loadByProject(projectId);

  /// Finds an offline basemap by its ID.
  Future<OfflineBasemapMeta?> getById(String id) async {
    final all = await loadAll();
    return all.where((m) => m.id == id).firstOrNull;
  }

  /// Saves or updates an offline basemap in the registry index.
  Future<void> save(OfflineBasemapMeta meta) async {
    try {
      final all = await loadAll();
      final updated = [
        meta,
        ...all.where((m) => m.id != meta.id),
      ];

      final file = await _getIndexFile();
      final jsonStr = jsonEncode(updated.map((m) => m.toJson()).toList());
      await file.writeAsString(jsonStr, flush: true);
    } catch (e) {
      debugPrint('[OfflineBasemapRegistry] Error saving basemap meta: $e');
    }
  }

  /// Alias for save
  Future<void> register(OfflineBasemapMeta meta) => save(meta);

  /// Deletes an offline basemap from registry and removes its .mbtiles file from disk.
  Future<bool> delete(String id) async {
    try {
      final all = await loadAll();
      final target = all.where((m) => m.id == id).firstOrNull;

      if (target != null) {
        final targetFile = File(target.filePath);
        if (targetFile.existsSync()) {
          try {
            targetFile.deleteSync();
          } catch (_) {}
        }
      }

      final filtered = all.where((m) => m.id != id).toList();
      final file = await _getIndexFile();
      final jsonStr = jsonEncode(filtered.map((m) => m.toJson()).toList());
      await file.writeAsString(jsonStr, flush: true);
      return true;
    } catch (e) {
      debugPrint('[OfflineBasemapRegistry] Error deleting basemap $id: $e');
      return false;
    }
  }

  /// Alias for delete
  Future<bool> deleteBasemap(String id) => delete(id);

  // Static helpers via default instance
  static Future<List<OfflineBasemapMeta>> staticLoadAll() => instance.loadAll();
  static Future<List<OfflineBasemapMeta>> staticLoadByProject(String projectId) => instance.loadByProject(projectId);
  static Future<OfflineBasemapMeta?> staticGetById(String id) => instance.getById(id);
  static Future<void> staticSave(OfflineBasemapMeta meta) => instance.save(meta);
  static Future<bool> staticDelete(String id) => instance.delete(id);
}
