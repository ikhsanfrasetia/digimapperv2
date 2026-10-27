import 'dart:io';
import 'dart:math';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/basemap_state.dart';
import '../models/offline_basemap_meta.dart';
import '../models/tile_source_config.dart';
import '../services/offline_basemap_registry.dart';
import '../../data/mbtiles_reader.dart';
import '../../data/tile_cache_manager.dart';
import '../../../projects/domain/providers/project_providers.dart';

class BasemapNotifier extends StateNotifier<BasemapState> {
  final String _projectId;
  final TileCacheManager _cacheManager;
  final OfflineBasemapRegistry _registry;
  late final Future<void> initialization;
  SharedPreferences? _prefs;

  BasemapNotifier(
    this._projectId, [
    SharedPreferences? prefs,
    TileCacheManager? cacheManager,
    OfflineBasemapRegistry? registry,
  ]) : _prefs = prefs,
       _registry = registry ?? OfflineBasemapRegistry.instance,
       _cacheManager = cacheManager ?? TileCacheManager.instance,
       super(BasemapState(projectId: _projectId, isLoading: true)) {
    initialization = _init();
  }

  Future<SharedPreferences> _getPrefs() async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  String get _sourceKey => 'basemap_source_type_$_projectId';
  BasemapState get snapshot => state;
  String get _pathKey => 'basemap_mbtiles_path_$_projectId';
  String get _onlineSourceKey => 'basemap_online_source_id_$_projectId';
  static const String _globalPathKey = 'basemap_mbtiles_path_global';
  static const String _globalSourceKey = 'basemap_source_type_global';
  static const String _globalOnlineSourceKey =
      'basemap_online_source_id_global';
  static const String _maptilerApiKeyPrefKey = 'maptiler_api_key';

  Future<void> _init() async {
    try {
      final prefs = await _getPrefs();
      final projectPath = prefs.getString(_pathKey);
      final savedSourceStr =
          prefs.getString(_sourceKey) ??
          (prefs.getString(_globalSourceKey) == 'offlineMbtiles'
              ? 'onlineOsm'
              : prefs.getString(_globalSourceKey));
      final savedSource = savedSourceStr == 'offlineMbtiles'
          ? BasemapSourceType.offlineMbtiles
          : (savedSourceStr == 'none'
                ? BasemapSourceType.none
                : BasemapSourceType.onlineOsm);

      // Load MapTiler API key (dart-define or SharedPreferences)
      const envKey = String.fromEnvironment('MAPTILER_API_KEY');
      final savedApiKey = envKey.isNotEmpty
          ? envKey
          : prefs.getString(_maptilerApiKeyPrefKey);

      // Load online source preference (defaults to osm)
      final savedOnlineSourceId =
          prefs.getString(_onlineSourceKey) ??
          prefs.getString(_globalOnlineSourceKey) ??
          'osm';

      final onlineSource = DownloadableTileSource.getSourceById(
        savedOnlineSourceId,
        apiKey: savedApiKey,
      );

      var projectMaps = await _registry.loadByProject(_projectId);

      // Load cache storage statistics
      final cacheSize = await _cacheManager.getDiskCacheSizeBytes();
      final cacheCount = await _cacheManager.getDiskCachedTileCount();

      final savedPath = projectPath;

      if (savedPath != null && File(savedPath).existsSync()) {
        final reader = MBTilesReader(savedPath);
        try {
          await reader.open();
          final raster = await reader.detectTileFormat();
          if (raster == null || raster == 'unknown' || raster == 'pbf') {
            throw const FormatException(
              'MBTiles lama bukan raster yang kompatibel.',
            );
          }
          final bounds = await reader.getBounds();
          final minZ = await reader.getMinZoom();
          final maxZ = await reader.getMaxZoom();
          final metaName = await reader.getName();
          final format = await reader.getFormat();
          final fileSize = File(savedPath).lengthSync();
          final name = metaName ?? p.basenameWithoutExtension(savedPath);

          // A project preference proves the owner of a legacy imported file.
          if (!projectMaps.any((m) => p.equals(m.filePath, savedPath))) {
            await _registry.save(
              OfflineBasemapMeta(
                id: _mapId(savedPath),
                projectId: _projectId,
                name: name,
                source: 'Impor MBTiles',
                filePath: savedPath,
                bounds: bounds,
                minZoom: minZ ?? 0,
                maxZoom: maxZ ?? 22,
                tileCount: 0,
                fileSize: fileSize,
                format: format ?? 'unknown',
                createdAt: DateTime.now(),
              ),
            );
            projectMaps = await _registry.loadByProject(_projectId);
          }

          if (!mounted) {
            await reader.close();
            return;
          }

          state = BasemapState(
            sourceType: savedSource,
            activeMbtilesPath: savedPath,
            activeMbtilesName: name,
            mbtilesSizeBytes: fileSize,
            bounds: bounds,
            minZoom: minZ,
            maxZoom: maxZ,
            format: format,
            reader: reader,
            isLoading: false,
            projectId: _projectId,
            projectOfflineMaps: projectMaps,
            cacheSizeBytes: cacheSize,
            cachedTileCount: cacheCount,
            onlineSourceId: onlineSource.id,
            onlineSourceName: onlineSource.name,
            onlineUrlTemplate: onlineSource.urlTemplate,
            onlineAttribution: onlineSource.attribution,
            onlineMinZoom: onlineSource.minZoom,
            onlineMaxZoom: onlineSource.maxZoom,
            maptilerApiKey: savedApiKey,
            isOnlineConfigured: onlineSource.isConfigured,
          );
          return;
        } catch (e) {
          await reader.close();
          debugPrint(
            '[BasemapNotifier] Error auto-opening saved MBTiles ($savedPath): $e',
          );
        }
      }

      if (!mounted) return;
      state = BasemapState(
        sourceType: savedSource == BasemapSourceType.offlineMbtiles
            ? BasemapSourceType.onlineOsm
            : savedSource,
        isLoading: false,
        projectId: _projectId,
        projectOfflineMaps: projectMaps,
        cacheSizeBytes: cacheSize,
        cachedTileCount: cacheCount,
        onlineSourceId: onlineSource.id,
        onlineSourceName: onlineSource.name,
        onlineUrlTemplate: onlineSource.urlTemplate,
        onlineAttribution: onlineSource.attribution,
        onlineMinZoom: onlineSource.minZoom,
        onlineMaxZoom: onlineSource.maxZoom,
        maptilerApiKey: savedApiKey,
        isOnlineConfigured: onlineSource.isConfigured,
      );
    } catch (e) {
      debugPrint('[BasemapNotifier] Error during initialization: $e');
      if (mounted) {
        state = BasemapState(
          sourceType: BasemapSourceType.onlineOsm,
          isLoading: false,
          errorMessage: 'Gagal memuat preferensi basemap: $e',
          projectId: _projectId,
        );
      }
    }
  }

  String _mapId(String path) =>
      'mb_${sha256.convert(utf8.encode('$_projectId:${p.normalize(p.absolute(path))}'))}';

  Future<String?> legacyGlobalPath() async {
    final prefs = await _getPrefs();
    final path = prefs.getString(_globalPathKey);
    if (path == null || !File(path).existsSync()) return null;
    final maps = await _registry.loadByProject(_projectId);
    if (maps.any(
      (meta) =>
          p.equals(meta.filePath, path) ||
          (meta.importedFromPath != null &&
              p.equals(meta.importedFromPath!, path)),
    )) {
      return null;
    }
    return path;
  }

  /// Sets active online basemap source preset (e.g. 'maptiler_osm', 'maptiler_satellite', 'opentopomap').
  Future<void> setOnlineSource(String sourceId) async {
    final source = DownloadableTileSource.getSourceById(
      sourceId,
      apiKey: state.maptilerApiKey,
    );

    state = state.copyWith(
      onlineSourceId: source.id,
      onlineSourceName: source.name,
      onlineUrlTemplate: source.urlTemplate,
      onlineAttribution: source.attribution,
      onlineMinZoom: source.minZoom,
      onlineMaxZoom: source.maxZoom,
      isOnlineConfigured: source.isConfigured,
    );

    try {
      final prefs = await _getPrefs();
      await prefs.setString(_onlineSourceKey, source.id);
      await prefs.setString(_globalOnlineSourceKey, source.id);
    } catch (e) {
      debugPrint('[BasemapNotifier] Error persisting online source: $e');
    }
  }

  /// Configures and persists MapTiler API Key in local storage.
  Future<void> setMaptilerApiKey(String apiKey) async {
    final cleanKey = apiKey.trim();
    try {
      final prefs = await _getPrefs();
      if (cleanKey.isEmpty) {
        await prefs.remove(_maptilerApiKeyPrefKey);
      } else {
        await prefs.setString(_maptilerApiKeyPrefKey, cleanKey);
      }

      final activeSource = DownloadableTileSource.getSourceById(
        state.onlineSourceId,
        apiKey: cleanKey.isNotEmpty ? cleanKey : null,
      );

      state = state.copyWith(
        maptilerApiKey: cleanKey.isNotEmpty ? cleanKey : null,
        clearMaptilerApiKey: cleanKey.isEmpty,
        isOnlineConfigured: activeSource.isConfigured,
      );
    } catch (e) {
      debugPrint('[BasemapNotifier] Error saving MapTiler API key: $e');
    }
  }

  /// Clears configured MapTiler API Key.
  Future<void> clearMaptilerApiKey() async {
    await setMaptilerApiKey('');
  }

  /// Refreshes disk tile cache metrics (size and count).
  Future<void> refreshCacheStats() async {
    try {
      final cacheSize = await _cacheManager.getDiskCacheSizeBytes();
      final cacheCount = await _cacheManager.getDiskCachedTileCount();
      if (mounted) {
        state = state.copyWith(
          cacheSizeBytes: cacheSize,
          cachedTileCount: cacheCount,
        );
      }
    } catch (e) {
      debugPrint('[BasemapNotifier] Error refreshing cache stats: $e');
    }
  }

  /// Clears the automatic persistent online tile cache (does NOT delete MBTiles).
  Future<void> clearTileCache({String? sourceId}) async {
    try {
      await _cacheManager.clearAll(sourceId: sourceId);
      await refreshCacheStats();
    } catch (e) {
      debugPrint('[BasemapNotifier] Error clearing tile cache: $e');
    }
  }

  /// Refreshes the list of downloaded offline basemaps for the active project.
  Future<void> reloadProjectOfflineMaps() async {
    final projectMaps = await _registry.loadByProject(_projectId);
    if (mounted) {
      state = state.copyWith(projectOfflineMaps: projectMaps);
    }
  }

  /// Sets the active basemap source (Online OSM vs Offline MBTiles).
  Future<void> setSourceType(BasemapSourceType type) async {
    state = state.copyWith(sourceType: type, clearError: true);
    try {
      final prefs = await _getPrefs();
      final str = type == BasemapSourceType.offlineMbtiles
          ? 'offlineMbtiles'
          : (type == BasemapSourceType.none ? 'none' : 'onlineOsm');
      await prefs.setString(_sourceKey, str);
      await prefs.setString(_globalSourceKey, str);
    } catch (e) {
      debugPrint('[BasemapNotifier] Error persisting source type: $e');
    }
  }

  /// Toggles between Online OSM and Offline MBTiles.
  Future<void> toggleSource() async {
    final nextType = state.isOnline
        ? BasemapSourceType.offlineMbtiles
        : BasemapSourceType.onlineOsm;
    await setSourceType(nextType);
  }

  /// Activates an offline basemap from the project's downloaded registry.
  Future<bool> selectOfflineBasemap(OfflineBasemapMeta meta) async {
    if (meta.projectId != _projectId) return false;
    final saved = await _registry.getById(meta.id);
    if (saved == null ||
        saved.projectId != _projectId ||
        !p.equals(saved.filePath, meta.filePath)) {
      return false;
    }
    return await loadMbtiles(
      meta.filePath,
      copyToAppStorage: false,
      setAsActive: true,
    );
  }

  /// Deletes an offline basemap from disk & registry, switching to safe fallback if currently active.
  Future<bool> deleteOfflineBasemap(String id) async {
    final target = state.projectOfflineMaps
        .where((m) => m.id == id)
        .firstOrNull;
    final isCurrentlyActive =
        target != null && target.filePath == state.activeMbtilesPath;

    if (target == null || target.projectId != _projectId) return false;
    if (isCurrentlyActive) await state.reader?.close();
    try {
      if (!await _registry.delete(id, projectId: _projectId)) return false;
    } catch (error) {
      if (isCurrentlyActive) await state.reader?.open();
      rethrow;
    }
    await reloadProjectOfflineMaps();

    if (isCurrentlyActive) {
      await clearActiveMbtiles();
    }
    return true;
  }

  /// Loads and validates an MBTiles file, persists the path, and activates it as the offline basemap.
  Future<bool> loadMbtiles(
    String sourcePath, {
    bool copyToAppStorage = true,
    bool setAsActive = true,
    Future<void> Function()? validateProject,
  }) async {
    await initialization;
    if (!mounted) return false;
    final previous = state;
    state = previous.copyWith(isLoading: true, clearError: true);
    String finalPath = sourcePath;
    MBTilesReader? newReader;
    String? createdMetaId;
    bool registered = false;
    SharedPreferences? prefs;
    String? oldPath;
    String? oldSource;
    try {
      await validateProject?.call();
      final sourceFile = File(sourcePath);
      if (!await sourceFile.exists()) {
        throw const FileSystemException('File MBTiles tidak ditemukan');
      }
      if (copyToAppStorage) {
        final appDir = await getApplicationDocumentsDirectory();
        final directory = Directory(p.join(appDir.path, 'basemaps'));
        await directory.create(recursive: true);
        // Imports own a copy, even when the source belongs to another project.
        final known = (await _registry.loadByProject(
          _projectId,
        )).any((m) => p.equals(m.filePath, sourcePath));
        if (!known) {
          final safeName =
              '${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(0x100000000).toRadixString(16)}_${p.basename(sourcePath).replaceAll(RegExp(r'[^\w.\-]'), '_')}';
          finalPath = p.join(directory.path, safeName);
          await sourceFile.copy(finalPath);
        }
      }
      newReader = MBTilesReader(finalPath);
      await newReader.open();
      final tileFormat = await newReader.detectTileFormat();
      final format = (await newReader.getFormat())?.toLowerCase().trim();
      if (tileFormat == null) {
        throw const FormatException('File MBTiles kosong (tidak berisi tile).');
      }
      if (tileFormat == 'unknown') {
        throw const FormatException(
          'Format tile di dalam MBTiles tidak dikenali.',
        );
      }
      if (tileFormat == 'pbf' || format == 'pbf' || format == 'mvt') {
        throw const FormatException(
          'MBTiles ini berisi vector tiles (pbf) dan belum bisa ditampilkan. Gunakan MBTiles raster (PNG/JPG/WEBP).',
        );
      }
      final bounds = await newReader.getBounds();
      final minZ = await newReader.getMinZoom();
      final maxZ = await newReader.getMaxZoom();
      final name =
          await newReader.getName() ?? p.basenameWithoutExtension(sourcePath);
      final size = await File(finalPath).length();
      final entries = await _registry.loadByProject(_projectId);
      final existing = entries
          .where((m) => p.equals(m.filePath, finalPath))
          .firstOrNull;
      await validateProject?.call();
      if (existing == null) {
        final meta = OfflineBasemapMeta(
          id: _mapId(finalPath),
          projectId: _projectId,
          name: name,
          source: 'Impor MBTiles',
          filePath: finalPath,
          importedFromPath: sourcePath,
          bounds: bounds,
          minZoom: minZ ?? 0,
          maxZoom: maxZ ?? 22,
          tileCount: 0,
          fileSize: size,
          format: format ?? tileFormat,
          createdAt: DateTime.now(),
        );
        await _registry.save(meta);
        createdMetaId = meta.id;
      }
      registered = true;
      await validateProject?.call();
      prefs = await _getPrefs();
      oldPath = prefs.getString(_pathKey);
      oldSource = prefs.getString(_sourceKey);
      if (!await prefs.setString(_pathKey, finalPath)) {
        throw StateError('Gagal menyimpan pilihan peta proyek.');
      }
      if (setAsActive && !await prefs.setString(_sourceKey, 'offlineMbtiles')) {
        throw StateError('Gagal menyimpan sumber peta proyek.');
      }
      final projectMaps = await _registry.loadByProject(_projectId);
      if (!mounted) {
        await newReader.close();
        return true;
      }
      // Publish only after registration and preferences succeeded.
      await previous.reader?.close();
      state = previous.copyWith(
        sourceType: setAsActive
            ? BasemapSourceType.offlineMbtiles
            : previous.sourceType,
        activeMbtilesPath: finalPath,
        activeMbtilesName: name,
        mbtilesSizeBytes: size,
        bounds: bounds,
        clearBounds: bounds == null,
        minZoom: minZ ?? 0,
        maxZoom: maxZ ?? 22,
        format: format ?? tileFormat,
        reader: newReader,
        projectOfflineMaps: projectMaps,
        isLoading: false,
        clearError: true,
        focusSerial: setAsActive
            ? previous.focusSerial + 1
            : previous.focusSerial,
      );
      return true;
    } catch (error) {
      await newReader?.close();
      if (prefs != null) {
        try {
          if (oldPath == null) {
            await prefs.remove(_pathKey);
          } else {
            await prefs.setString(_pathKey, oldPath);
          }
          if (oldSource == null) {
            await prefs.remove(_sourceKey);
          } else {
            await prefs.setString(_sourceKey, oldSource);
          }
        } catch (_) {}
      }
      // Preserve a registered copy if a failed preference rollback still
      // references it, rather than leave a persisted path pointing nowhere.
      var keepReferencedCopy = false;
      if (prefs != null) {
        try {
          keepReferencedCopy =
              registered &&
              prefs.getString(_pathKey) == finalPath &&
              oldPath != finalPath;
        } catch (_) {
          keepReferencedCopy = registered;
        }
      }
      if (createdMetaId != null && !keepReferencedCopy) {
        try {
          await _registry.delete(
            createdMetaId,
            projectId: _projectId,
            deleteFile: false,
          );
          registered = false;
        } catch (_) {
          /* Keep the referenced copy if compensation could not commit. */
        }
      }
      if (!registered && finalPath != sourcePath) {
        try {
          if (await File(finalPath).exists()) await File(finalPath).delete();
        } catch (_) {}
      }
      if (mounted) {
        final reason = error is FormatException ? error.message : '$error';
        state = previous.copyWith(
          isLoading: false,
          errorMessage: 'Gagal memuat MBTiles: $reason',
        );
      }
      return false;
    }
  }

  /// Clears active MBTiles reference and switches basemap back to online OSM.
  Future<void> clearActiveMbtiles() async {
    try {
      await state.reader?.close();
      final prefs = await _getPrefs();
      if (prefs.getString(_globalPathKey) == prefs.getString(_pathKey)) {
        await prefs.remove(_globalPathKey);
        if (prefs.getString(_globalSourceKey) == 'offlineMbtiles') {
          await prefs.setString(_globalSourceKey, 'onlineOsm');
        }
      }
      await prefs.remove(_pathKey);
      await setSourceType(BasemapSourceType.onlineOsm);

      if (mounted) {
        state = state.copyWith(
          clearMbtilesPath: true,
          clearMbtilesName: true,
          clearMbtilesSize: true,
          clearBounds: true,
          clearReader: true,
          sourceType: BasemapSourceType.onlineOsm,
          clearError: true,
        );
      }
    } catch (e) {
      debugPrint('[BasemapNotifier] Error clearing MBTiles: $e');
    }
  }

  @override
  void dispose() {
    state.reader?.close();
    super.dispose();
  }

  /// Standalone import workers must release SQLite handles before returning.
  Future<void> close() async {
    if (!mounted) return;
    await state.reader?.close();
    if (mounted) dispose();
  }
}

/// Project-scoped Single Source of Truth for Basemap Configuration.
final basemapProvider = StateNotifierProvider<BasemapNotifier, BasemapState>((
  ref,
) {
  final projectId = ref.watch(activeProjectIdProvider);
  return BasemapNotifier(projectId);
});
