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
  });

  bool get isOnline => sourceType == BasemapSourceType.onlineOsm;
  bool get isOffline => sourceType == BasemapSourceType.offlineMbtiles;
  bool get hasActiveMbtiles => activeMbtilesPath != null && reader != null;

  String get formattedFileSize {
    if (mbtilesSizeBytes == null) return '';
    final bytes = mbtilesSizeBytes!;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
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
    );
  }
}
