import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class OfflineBasemapMeta {
  final String id;
  final String projectId;
  final String name;
  final String source;
  final String filePath;

  /// Original import path is provenance, not ownership or deletion permission.
  final String? importedFromPath;
  final LatLngBounds? bounds;
  final int minZoom;
  final int maxZoom;
  final int tileCount;
  final int fileSize;
  final String format;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const OfflineBasemapMeta({
    required this.id,
    required this.projectId,
    required this.name,
    required this.source,
    required this.filePath,
    this.importedFromPath,
    required this.bounds,
    required this.minZoom,
    required this.maxZoom,
    required this.tileCount,
    required this.fileSize,
    this.format = 'jpg',
    required this.createdAt,
    this.updatedAt,
  });

  String get formattedFileSize {
    if (fileSize < 1024) return '$fileSize B';
    if (fileSize < 1024 * 1024) {
      return '${(fileSize / 1024).toStringAsFixed(1)} KB';
    }
    if (fileSize < 1024 * 1024 * 1024) {
      return '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(fileSize / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'projectId': projectId,
      'name': name,
      'source': source,
      'filePath': filePath,
      if (importedFromPath != null) 'importedFromPath': importedFromPath,
      'bounds': bounds == null
          ? null
          : {
              'swLat': bounds!.southWest.latitude,
              'swLon': bounds!.southWest.longitude,
              'neLat': bounds!.northEast.latitude,
              'neLon': bounds!.northEast.longitude,
            },
      'minZoom': minZoom,
      'maxZoom': maxZoom,
      'tileCount': tileCount,
      'fileSize': fileSize,
      'format': format,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
    };
  }

  factory OfflineBasemapMeta.fromJson(Map<String, dynamic> json) {
    final b = json['bounds'] as Map<String, dynamic>?;
    final bounds = b == null
        ? null
        : LatLngBounds(
            LatLng(
              (b['swLat'] as num).toDouble(),
              (b['swLon'] as num).toDouble(),
            ),
            LatLng(
              (b['neLat'] as num).toDouble(),
              (b['neLon'] as num).toDouble(),
            ),
          );

    return OfflineBasemapMeta(
      id: json['id'] as String,
      projectId: json['projectId'] as String,
      name: json['name'] as String,
      source: json['source'] as String,
      filePath: json['filePath'] as String,
      importedFromPath: json['importedFromPath'] as String?,
      bounds: bounds,
      minZoom: json['minZoom'] as int,
      maxZoom: json['maxZoom'] as int,
      tileCount: json['tileCount'] as int,
      fileSize: json['fileSize'] as int,
      format: json['format'] as String? ?? 'jpg',
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'] as String)
          : null,
    );
  }

  OfflineBasemapMeta copyWith({
    String? id,
    String? projectId,
    String? name,
    String? source,
    String? filePath,
    String? importedFromPath,
    LatLngBounds? bounds,
    int? minZoom,
    int? maxZoom,
    int? tileCount,
    int? fileSize,
    String? format,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return OfflineBasemapMeta(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      name: name ?? this.name,
      source: source ?? this.source,
      filePath: filePath ?? this.filePath,
      importedFromPath: importedFromPath ?? this.importedFromPath,
      bounds: bounds ?? this.bounds,
      minZoom: minZoom ?? this.minZoom,
      maxZoom: maxZoom ?? this.maxZoom,
      tileCount: tileCount ?? this.tileCount,
      fileSize: fileSize ?? this.fileSize,
      format: format ?? this.format,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
