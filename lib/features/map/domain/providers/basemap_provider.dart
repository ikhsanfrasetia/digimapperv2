import 'dart:io';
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
  SharedPreferences? _prefs;

  BasemapNotifier(
    this._projectId, [
    SharedPreferences? prefs,
    TileCacheManager? cacheManager,
  ])  : _prefs = prefs,
        _cacheManager = cacheManager ?? TileCacheManager.instance,
        super(BasemapState(projectId: _projectId, isLoading: true)) {
    _init();
  }

  Future<SharedPreferences> _getPrefs() async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  String get _sourceKey => 'basemap_source_type_$_projectId';
  String get _pathKey => 'basemap_mbtiles_path_$_projectId';
  String get _onlineSourceKey => 'basemap_online_source_id_$_projectId';
  static const String _globalPathKey = 'basemap_mbtiles_path_global';
  static const String _globalSourceKey = 'basemap_source_type_global';
  static const String _globalOnlineSourceKey = 'basemap_online_source_id_global';
  static const String _maptilerApiKeyPrefKey = 'maptiler_api_key';

  Future<void> _init() async {
    try {
      final prefs = await _getPrefs();
      final savedSourceStr = prefs.getString(_sourceKey) ?? prefs.getString(_globalSourceKey);
      final savedSource = savedSourceStr == 'offlineMbtiles'
          ? BasemapSourceType.offlineMbtiles
          : (savedSourceStr == 'none' ? BasemapSourceType.none : BasemapSourceType.onlineOsm);

      // Load MapTiler API key (dart-define or SharedPreferences)
      const envKey = String.fromEnvironment('MAPTILER_API_KEY');
      final savedApiKey = envKey.isNotEmpty
          ? envKey
          : prefs.getString(_maptilerApiKeyPrefKey);

      // Load online source preference (defaults to osm)
      final savedOnlineSourceId = prefs.getString(_onlineSourceKey) ??
          prefs.getString(_globalOnlineSourceKey) ??
          'osm';

      final onlineSource = DownloadableTileSource.getSourceById(
        savedOnlineSourceId,
        apiKey: savedApiKey,
      );

      final projectMaps = await OfflineBasemapRegistry.instance.loadByProject(_projectId);

      // Load cache storage statistics
      final cacheSize = await _cacheManager.getDiskCacheSizeBytes();
      final cacheCount = await _cacheManager.getDiskCachedTileCount();

      final savedPath = prefs.getString(_pathKey) ?? prefs.getString(_globalPathKey);

      if (savedPath != null && File(savedPath).existsSync()) {
        try {
          final reader = MBTilesReader(savedPath);
          await reader.open();
          final bounds = await reader.getBounds();
          final minZ = await reader.getMinZoom();
          final maxZ = await reader.getMaxZoom();
          final metaName = await reader.getName();
          final format = await reader.getFormat();
          final fileSize = File(savedPath).lengthSync();
          final name = metaName ?? p.basenameWithoutExtension(savedPath);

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
          debugPrint('[BasemapNotifier] Error auto-opening saved MBTiles ($savedPath): $e');
        }
      }

      if (!mounted) return;
      state = BasemapState(
        sourceType: savedSource,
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
    final projectMaps = await OfflineBasemapRegistry.instance.loadByProject(_projectId);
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
    return await loadMbtiles(
      meta.filePath,
      copyToAppStorage: false,
      setAsActive: true,
    );
  }

  /// Deletes an offline basemap from disk & registry, switching to safe fallback if currently active.
  Future<void> deleteOfflineBasemap(String id) async {
    final target = state.projectOfflineMaps.where((m) => m.id == id).firstOrNull;
    final isCurrentlyActive = target != null && target.filePath == state.activeMbtilesPath;

    await OfflineBasemapRegistry.instance.delete(id);
    await reloadProjectOfflineMaps();

    if (isCurrentlyActive) {
      await clearActiveMbtiles();
    }
  }

  /// Loads and validates an MBTiles file, persists the path, and activates it as the offline basemap.
  Future<bool> loadMbtiles(
    String sourcePath, {
    bool copyToAppStorage = true,
    bool setAsActive = true,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    final sourceFile = File(sourcePath);
    if (!sourceFile.existsSync()) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'File MBTiles tidak ditemukan di path: $sourcePath',
      );
      return false;
    }

    String finalPath = sourcePath;

    try {
      if (copyToAppStorage) {
        final appDir = await getApplicationDocumentsDirectory();
        final basemapsDir = Directory(p.join(appDir.path, 'basemaps'));
        if (!basemapsDir.existsSync()) {
          await basemapsDir.create(recursive: true);
        }

        final fileName = p.basename(sourcePath);
        // Only copy if not already in basemapsDir
        if (!sourcePath.startsWith(basemapsDir.path)) {
          final safeName = '${DateTime.now().millisecondsSinceEpoch}_${fileName.replaceAll(RegExp(r'[^\w\.\-]'), '_')}';
          final targetPath = p.join(basemapsDir.path, safeName);
          final copiedFile = await sourceFile.copy(targetPath);
          finalPath = copiedFile.path;
        }
      }

      final newReader = MBTilesReader(finalPath);
      await newReader.open();

      // Only raster tiles can be drawn. Vector MBTiles (pbf) would load
      // "successfully" and then show nothing at all.
      final tileFormat = await newReader.detectTileFormat();
      final metaFormat = (await newReader.getFormat())?.toLowerCase().trim();
      if (tileFormat == null) {
        await newReader.close();
        throw const FormatException('File MBTiles kosong (tidak berisi tile).');
      }
      if (tileFormat == 'unknown') {
        await newReader.close();
        throw const FormatException('Format tile di dalam MBTiles tidak dikenali.');
      }
      if (tileFormat == 'pbf' || metaFormat == 'pbf' || metaFormat == 'mvt') {
        await newReader.close();
        throw const FormatException(
          'MBTiles ini berisi vector tiles (pbf) dan belum bisa ditampilkan. '
          'Gunakan MBTiles raster (PNG/JPG/WEBP).',
        );
      }

      final bounds = await newReader.getBounds();
      final minZ = await newReader.getMinZoom();
      final maxZ = await newReader.getMaxZoom();
      final metaName = await newReader.getName();
      final format = await newReader.getFormat();
      final fileSize = File(finalPath).lengthSync();
      final name = metaName ?? p.basenameWithoutExtension(finalPath);

      // Close previous reader if open
      await state.reader?.close();

      final prefs = await _getPrefs();
      await prefs.setString(_pathKey, finalPath);
      await prefs.setString(_globalPathKey, finalPath);

      BasemapSourceType newSource = state.sourceType;
      if (setAsActive) {
        newSource = BasemapSourceType.offlineMbtiles;
        await prefs.setString(_sourceKey, 'offlineMbtiles');
        await prefs.setString(_globalSourceKey, 'offlineMbtiles');
      }

      // Reload registry to reflect any new files
      final projectMaps = await OfflineBasemapRegistry.instance.loadByProject(_projectId);

      if (!mounted) {
        await newReader.close();
        return true;
      }

      // Built directly (not copyWith) so values of the previous file, such
      // as its bounds or zoom range, cannot leak into this one.
      state = BasemapState(
        sourceType: newSource,
        activeMbtilesPath: finalPath,
        activeMbtilesName: name,
        mbtilesSizeBytes: fileSize,
        bounds: bounds,
        minZoom: minZ,
        maxZoom: maxZ,
        attribution: state.attribution,
        format: format ?? tileFormat,
        reader: newReader,
        isLoading: false,
        projectId: state.projectId,
        projectOfflineMaps: projectMaps,
        cacheSizeBytes: state.cacheSizeBytes,
        cachedTileCount: state.cachedTileCount,
        focusSerial: setAsActive ? state.focusSerial + 1 : state.focusSerial,
        onlineSourceId: state.onlineSourceId,
        onlineSourceName: state.onlineSourceName,
        onlineUrlTemplate: state.onlineUrlTemplate,
        onlineAttribution: state.onlineAttribution,
        onlineMinZoom: state.onlineMinZoom,
        onlineMaxZoom: state.onlineMaxZoom,
        maptilerApiKey: state.maptilerApiKey,
        isOnlineConfigured: state.isOnlineConfigured,
      );
      return true;
    } catch (e) {
      debugPrint('[BasemapNotifier] Error loading MBTiles "$sourcePath": $e');
      // Do not leave a rejected copy behind in app storage.
      if (finalPath != sourcePath) {
        try {
          final copy = File(finalPath);
          if (copy.existsSync()) await copy.delete();
        } catch (_) {}
      }
      if (mounted) {
        final reason = e is FormatException ? e.message : '$e';
        state = state.copyWith(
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
}

/// Project-scoped Single Source of Truth for Basemap Configuration.
final basemapProvider = StateNotifierProvider<BasemapNotifier, BasemapState>((ref) {
  final projectId = ref.watch(activeProjectIdProvider);
  return BasemapNotifier(projectId);
});
