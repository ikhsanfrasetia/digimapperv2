import 'package:flutter_map/flutter_map.dart';
import '../../data/mbtiles_reader.dart';
import 'offline_basemap_meta.dart';

enum BasemapSourceType {
  onlineOsm,
  offlineMbtiles,
  none,
}

class BasemapState {
  final BasemapSourceType sourceType;
  final String? activeMbtilesPath;
  final String? activeMbtilesName;
  final int? mbtilesSizeBytes;
  final LatLngBounds? bounds;
  final int? minZoom;
  final int? maxZoom;
  final String? attribution;
  final String? format;
  final MBTilesReader? reader;
  final bool isLoading;
  final String? errorMessage;
  final String? projectId;
  final List<OfflineBasemapMeta> projectOfflineMaps;
  final int cacheSizeBytes;
  final int cachedTileCount;

  /// Increased each time an MBTiles file is newly activated, so the map can
  /// move to it once (and not on every rebuild or app start).
  final int focusSerial;

  // Data-driven Online Provider State
  final String onlineSourceId;
  final String? onlineSourceName;
  final String? onlineUrlTemplate;
  final String? onlineAttribution;
  final int? onlineMinZoom;
  final int? onlineMaxZoom;
  final String? maptilerApiKey;
  final bool isOnlineConfigured;

  const BasemapState({
    this.sourceType = BasemapSourceType.onlineOsm,
    this.activeMbtilesPath,
    this.activeMbtilesName,
    this.mbtilesSizeBytes,
    this.bounds,
    this.minZoom,
    this.maxZoom,
    this.attribution,
    this.format,
    this.reader,
    this.isLoading = false,
    this.errorMessage,
    this.projectId,
    this.projectOfflineMaps = const [],
    this.cacheSizeBytes = 0,
    this.cachedTileCount = 0,
    this.focusSerial = 0,
    this.onlineSourceId = 'osm',
    this.onlineSourceName = 'OpenStreetMap Standard',
    this.onlineUrlTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    this.onlineAttribution = '© OpenStreetMap contributors',
    this.onlineMinZoom = 0,
    this.onlineMaxZoom = 19,
    this.maptilerApiKey,
    this.isOnlineConfigured = true,
  });

  bool get isOnline => sourceType == BasemapSourceType.onlineOsm;
  bool get isOffline => sourceType == BasemapSourceType.offlineMbtiles;
  bool get hasActiveMbtiles => activeMbtilesPath != null && reader != null;

  /// Returns active attribution for display (offline metadata or online provider attribution).
  String get activeAttribution {
    if (isOffline) {
      return attribution ?? 'Kartendaten: © OpenStreetMap-Mitwirkende, SRTM | Kartendarstellung: © OpenTopoMap (CC-BY-SA)';
    }
    return onlineAttribution ?? '© OpenStreetMap contributors';
  }

  /// Returns the resolved online URL template if configured, or null.
  String? get resolvedOnlineUrlTemplate {
    if (onlineUrlTemplate == null || onlineUrlTemplate!.isEmpty) return null;
    if (onlineUrlTemplate!.contains('{key}') || onlineUrlTemplate!.contains('{apiKey}')) {
      if (maptilerApiKey == null || maptilerApiKey!.trim().isEmpty) return null;
      return onlineUrlTemplate!
          .replaceAll('{key}', maptilerApiKey!.trim())
          .replaceAll('{apiKey}', maptilerApiKey!.trim());
    }
    return onlineUrlTemplate;
  }

  /// Returns a user-friendly masked representation of the MapTiler API Key.
  String get maskedMaptilerApiKey {
    if (maptilerApiKey == null || maptilerApiKey!.trim().isEmpty) return '(Belum Dikonfigurasi)';
    final key = maptilerApiKey!.trim();
    if (key.length <= 8) return '••••••••';
    return '${key.substring(0, 4)}••••••••${key.substring(key.length - 4)}';
  }

  String get formattedFileSize {
    if (mbtilesSizeBytes == null) return '';
    final bytes = mbtilesSizeBytes!;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String get formattedCacheSize {
    if (cacheSizeBytes < 1024) return '$cacheSizeBytes B';
    if (cacheSizeBytes < 1024 * 1024) return '${(cacheSizeBytes / 1024).toStringAsFixed(1)} KB';
    if (cacheSizeBytes < 1024 * 1024 * 1024) return '${(cacheSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(cacheSizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  BasemapState copyWith({
    BasemapSourceType? sourceType,
    String? activeMbtilesPath,
    bool clearMbtilesPath = false,
    String? activeMbtilesName,
    bool clearMbtilesName = false,
    int? mbtilesSizeBytes,
    bool clearMbtilesSize = false,
    LatLngBounds? bounds,
    bool clearBounds = false,
    int? minZoom,
    int? maxZoom,
    String? attribution,
    String? format,
    MBTilesReader? reader,
    bool clearReader = false,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    String? projectId,
    List<OfflineBasemapMeta>? projectOfflineMaps,
    int? cacheSizeBytes,
    int? cachedTileCount,
    int? focusSerial,
    String? onlineSourceId,
    String? onlineSourceName,
    String? onlineUrlTemplate,
    String? onlineAttribution,
    int? onlineMinZoom,
    int? onlineMaxZoom,
    String? maptilerApiKey,
    bool clearMaptilerApiKey = false,
    bool? isOnlineConfigured,
  }) {
    return BasemapState(
      sourceType: sourceType ?? this.sourceType,
      activeMbtilesPath: clearMbtilesPath ? null : (activeMbtilesPath ?? this.activeMbtilesPath),
      activeMbtilesName: clearMbtilesName ? null : (activeMbtilesName ?? this.activeMbtilesName),
      mbtilesSizeBytes: clearMbtilesSize ? null : (mbtilesSizeBytes ?? this.mbtilesSizeBytes),
      bounds: clearBounds ? null : (bounds ?? this.bounds),
      minZoom: minZoom ?? this.minZoom,
      maxZoom: maxZoom ?? this.maxZoom,
      attribution: attribution ?? this.attribution,
      format: format ?? this.format,
      reader: clearReader ? null : (reader ?? this.reader),
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      projectId: projectId ?? this.projectId,
      projectOfflineMaps: projectOfflineMaps ?? this.projectOfflineMaps,
      cacheSizeBytes: cacheSizeBytes ?? this.cacheSizeBytes,
      cachedTileCount: cachedTileCount ?? this.cachedTileCount,
      focusSerial: focusSerial ?? this.focusSerial,
      onlineSourceId: onlineSourceId ?? this.onlineSourceId,
      onlineSourceName: onlineSourceName ?? this.onlineSourceName,
      onlineUrlTemplate: onlineUrlTemplate ?? this.onlineUrlTemplate,
      onlineAttribution: onlineAttribution ?? this.onlineAttribution,
      onlineMinZoom: onlineMinZoom ?? this.onlineMinZoom,
      onlineMaxZoom: onlineMaxZoom ?? this.onlineMaxZoom,
      maptilerApiKey: clearMaptilerApiKey ? null : (maptilerApiKey ?? this.maptilerApiKey),
      isOnlineConfigured: isOnlineConfigured ?? this.isOnlineConfigured,
    );
  }
}
