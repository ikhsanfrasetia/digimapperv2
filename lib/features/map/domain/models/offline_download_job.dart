import 'package:flutter_map/flutter_map.dart';
import 'tile_source_config.dart';

enum DownloadStatus {
  idle,
  calculating,
  downloading,
  paused,
  completed,
  failed,
  cancelled,
}

typedef OfflineDownloadStatus = DownloadStatus;

class OfflineDownloadJob {
  final String id;
  final String projectId;
  final String name;
  final DownloadableTileSource source;
  final LatLngBounds bounds;
  final int minZoom;
  final int maxZoom;
  final DownloadStatus status;
  final int totalTiles;
  final int downloadedTiles;
  final int failedTiles;
  final int bytesWritten;
  final String? errorMessage;
  final String? outputFilePath;
  final DateTime? createdAt;

  const OfflineDownloadJob({
    required this.id,
    required this.projectId,
    required this.name,
    required this.source,
    required this.bounds,
    required this.minZoom,
    required this.maxZoom,
    this.status = DownloadStatus.idle,
    this.totalTiles = 0,
    this.downloadedTiles = 0,
    this.failedTiles = 0,
    this.bytesWritten = 0,
    this.errorMessage,
    this.outputFilePath,
    this.createdAt,
  });

  double get progressFraction => totalTiles > 0 ? (downloadedTiles / totalTiles).clamp(0.0, 1.0) : 0.0;
  double get progressPercentage => progressFraction * 100.0;

  bool get isIdle => status == DownloadStatus.idle;
  bool get isDownloading => status == DownloadStatus.downloading;
  bool get isPaused => status == DownloadStatus.paused;
  bool get isCompleted => status == DownloadStatus.completed;
  bool get isFailed => status == DownloadStatus.failed;
  bool get isCancelled => status == DownloadStatus.cancelled;

  String get formattedBytes {
    if (bytesWritten < 1024) return '$bytesWritten B';
    if (bytesWritten < 1024 * 1024) return '${(bytesWritten / 1024).toStringAsFixed(1)} KB';
    if (bytesWritten < 1024 * 1024 * 1024) return '${(bytesWritten / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytesWritten / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String get formattedDownloadedSize => formattedBytes;

  OfflineDownloadJob copyWith({
    String? id,
    String? projectId,
    String? name,
    DownloadableTileSource? source,
    LatLngBounds? bounds,
    int? minZoom,
    int? maxZoom,
    DownloadStatus? status,
    int? totalTiles,
    int? downloadedTiles,
    int? failedTiles,
    int? bytesWritten,
    String? errorMessage,
    String? outputFilePath,
    DateTime? createdAt,
    bool clearError = false,
  }) {
    return OfflineDownloadJob(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      name: name ?? this.name,
      source: source ?? this.source,
      bounds: bounds ?? this.bounds,
      minZoom: minZoom ?? this.minZoom,
      maxZoom: maxZoom ?? this.maxZoom,
      status: status ?? this.status,
      totalTiles: totalTiles ?? this.totalTiles,
      downloadedTiles: downloadedTiles ?? this.downloadedTiles,
      failedTiles: failedTiles ?? this.failedTiles,
      bytesWritten: bytesWritten ?? this.bytesWritten,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      outputFilePath: outputFilePath ?? this.outputFilePath,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
