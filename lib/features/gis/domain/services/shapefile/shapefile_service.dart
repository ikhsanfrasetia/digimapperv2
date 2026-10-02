import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;

import '../../../../map/domain/models/map_vector_features.dart';
import '../../models/gis_feature.dart';
import '../geojson_service.dart';
import 'dbf_reader.dart';
import 'dbf_writer.dart';
import 'shapefile_reader.dart';
import 'shapefile_writer.dart';

/// Service coordinating ESRI Shapefile import, parsing, decomposition, and export.
class ShapefileService {
  static const String wgs84PrjContent =
      'GEOGCS["GCS_WGS_1984",DATUM["D_WGS_1984",SPHEROID["WGS_1984",6378137.0,298.257223563]],PRIMEM["Greenwich",0.0],UNIT["Degree",0.0174532925199433]]';

  /// Extracts and parses a Shapefile ZIP archive into [MapVectorFeatures] for rendering.
  static Future<MapVectorFeatures> extractAndParseShapefileZip(String zipPath) async {
    final file = File(zipPath);
    if (!file.existsSync()) {
      throw const FileSystemException('Source file Shapefile ZIP tidak ditemukan');
    }

    Directory? tempExtractionDir;
    try {
      final bytes = await file.readAsBytes();
      final Archive archive;
      try {
        archive = ZipDecoder().decodeBytes(bytes);
      } catch (e) {
        throw FormatException('File ZIP tidak valid atau rusak: $e');
      }

      // Create isolated temporary directory for extraction/staging if needed
      tempExtractionDir = await Directory.systemTemp.createTemp('shp_extract_');

      // 1. Discover shapefile components inside ZIP
    final shpFiles = <String, Uint8List>{};
    final shxFiles = <String, Uint8List>{};
    final dbfFiles = <String, Uint8List>{};
    final prjFiles = <String, String>{};
    final cpgFiles = <String, String>{};

    for (final entry in archive) {
      if (!entry.isFile) continue;

      final name = entry.name;
      // Path traversal security check
      if (name.contains('..') || name.startsWith('/') || name.startsWith('\\')) {
        throw const FormatException('File ZIP mengandung path traversal yang tidak aman');
      }

      final contentBytes = Uint8List.fromList(entry.content as List<int>);
      final lowerName = name.toLowerCase();
      final base = p.basenameWithoutExtension(name);

      if (lowerName.endsWith('.shp')) {
        shpFiles[base] = contentBytes;
      } else if (lowerName.endsWith('.shx')) {
        shxFiles[base] = contentBytes;
      } else if (lowerName.endsWith('.dbf')) {
        dbfFiles[base] = contentBytes;
      } else if (lowerName.endsWith('.prj')) {
        prjFiles[base] = utf8.decode(contentBytes, allowMalformed: true);
      } else if (lowerName.endsWith('.cpg')) {
        cpgFiles[base] = utf8.decode(contentBytes, allowMalformed: true).trim();
      }
    }

    if (shpFiles.isEmpty) {
      throw const FormatException('Tidak ditemukan file .shp di dalam arsip ZIP');
    }

    final markers = <Marker>[];
    final polylines = <Polyline>[];
    final polygons = <Polygon>[];
    final labels = <Marker>[];
    final polygonItems = <MapVectorPolygon>[];

    // Process each SHP dataset found in ZIP
    for (final entry in shpFiles.entries) {
      final base = entry.key;
      final shpBytes = entry.value;
      final dbfBytes = dbfFiles[base];
      final cpgString = cpgFiles[base];
      final prjString = prjFiles[base];

      // Check CRS if PRJ exists
      if (prjString != null && prjString.isNotEmpty) {
        _validatePrj(prjString);
      }

      // Determine text encoding
      Encoding encoding = utf8;
      if (cpgString != null && cpgString.isNotEmpty) {
        final upperCpg = cpgString.toUpperCase();
        if (upperCpg.contains('1252') || upperCpg.contains('LATIN1') || upperCpg.contains('ISO-8859-1')) {
          encoding = latin1;
        }
      }

      final shpRecords = ShapefileReader.parseShp(shpBytes);
      final dbfRecords = dbfBytes != null ? DbfReader.parse(dbfBytes, encoding: encoding) : <Map<String, dynamic>>[];

      for (int i = 0; i < shpRecords.length; i++) {
        final rec = shpRecords[i];
        final props = i < dbfRecords.length ? Map<String, dynamic>.from(dbfRecords[i]) : <String, dynamic>{};

        final featureName = props['name']?.toString() ??
            props['NAME']?.toString() ??
            props['label']?.toString() ??
            props['LABEL']?.toString() ??
            'Feature ${rec.recordNumber}';

        final blockLabel = GeoJsonService.extractBlockLabel(props) ??
            (featureName != '-' ? featureName : null);

        if (rec.isPoint && rec.singlePoint != null) {
          final pt = rec.singlePoint!;
          markers.add(Marker(
            point: pt,
            width: 36,
            height: 36,
            child: Tooltip(
              message: featureName,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.blueAccent,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: const [
                    BoxShadow(color: Colors.black45, blurRadius: 4, offset: Offset(0, 2)),
                  ],
                ),
                child: const Icon(Icons.location_on, color: Colors.white, size: 18),
              ),
            ),
          ));
        } else if (rec.isPolyLine) {
          for (final part in rec.parts) {
            if (part.length >= 2) {
              polylines.add(Polyline(
                points: part,
                color: const Color(0xFFE53935),
                strokeWidth: 3.0,
              ));
            }
          }
        } else if (rec.isPolygon) {
          for (final ring in rec.parts) {
            if (ring.length >= 3) {
              final poly = Polygon(
                points: ring,
                color: const Color(0x3300BCD4),
                borderColor: const Color(0xFF00BCD4),
                borderStrokeWidth: 2.5,
              );
              polygons.add(poly);

              final centroid = GeoJsonService.computeCentroid(ring);
              polygonItems.add(MapVectorPolygon(
                polygon: poly,
                centroid: centroid,
                label: blockLabel,
                properties: props,
                sourceFillColor: const Color(0x3300BCD4),
                sourceBorderColor: const Color(0xFF00BCD4),
                sourceBorderWidth: 2.5,
              ));

              if (blockLabel != null && blockLabel.isNotEmpty && blockLabel != '-') {
                labels.add(Marker(
                  point: centroid,
                  width: 80,
                  height: 28,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xE6101820),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.8), width: 1),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 3, offset: Offset(0, 1)),
                        ],
                      ),
                      child: Text(
                        blockLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 10,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ),
                ));
              }
            }
          }
        }
      }
    }

      return MapVectorFeatures(
        markers: markers,
        polylines: polylines,
        polygons: polygons,
        labels: labels,
        polygonItems: polygonItems,
      );
    } finally {
      if (tempExtractionDir != null && tempExtractionDir.existsSync()) {
        try {
          await tempExtractionDir.delete(recursive: true);
        } catch (e) {
          debugPrint('[ShapefileService] Warning: Gagal menghapus temporary extraction directory: $e');
        }
      }
    }
  }

  static void _validatePrj(String prj) {
    final upper = prj.toUpperCase();
    if (!upper.contains('WGS') && !upper.contains('4326') && !upper.contains('GEOGCS') && !upper.contains('LONGITUDE')) {
      // If it's a projected CRS with huge coordinates like UTM, log or flag
      debugPrint('[ShapefileService] Warning: PRJ declares non-standard coordinate system: $prj');
    }
  }

  /// Exports a list of [GisFeature] items into a single Shapefile ZIP archive.
  static Future<File> exportFeaturesToZip({
    required List<GisFeature> features,
    required String baseName,
    required String targetZipPath,
  }) async {
    final archive = Archive();

    // Group features by geometry type
    final points = <({LatLng point, Map<String, dynamic> attributes})>[];
    final lines = <({List<LatLng> points, Map<String, dynamic> attributes})>[];
    final polygons = <({List<LatLng> points, Map<String, dynamic> attributes})>[];

    for (final feat in features) {
      final attrs = <String, dynamic>{
        'name': feat.name,
        'category': feat.category,
        'description': feat.description ?? '',
        ...feat.dynamicAttributes,
      };

      if (feat is PointGisFeature) {
        points.add((point: feat.point, attributes: attrs));
      } else if (feat is LineGisFeature) {
        if (feat.points.length >= 2) {
          lines.add((points: feat.points, attributes: attrs));
        }
      } else if (feat is PolygonGisFeature) {
        if (feat.points.length >= 3) {
          polygons.add((points: feat.points, attributes: attrs));
        }
      }
    }

    final prjBytes = utf8.encode(wgs84PrjContent);
    final cpgBytes = utf8.encode('UTF-8');

    // 1. Points Shapefile
    if (points.isNotEmpty) {
      final shpInputs = points.map((p) => ShpFeatureInput.point(p.point)).toList();
      final dbfInputs = points.map((p) => p.attributes).toList();

      final shpRes = ShapefileWriter.write(shapeType: 1, features: shpInputs);
      final dbfBytes = DbfWriter.write(dbfInputs);

      final prefix = (lines.isEmpty && polygons.isEmpty) ? baseName : '${baseName}_points';
      archive.addFile(ArchiveFile('$prefix.shp', shpRes.shpBytes.length, shpRes.shpBytes));
      archive.addFile(ArchiveFile('$prefix.shx', shpRes.shxBytes.length, shpRes.shxBytes));
      archive.addFile(ArchiveFile('$prefix.dbf', dbfBytes.length, dbfBytes));
      archive.addFile(ArchiveFile('$prefix.prj', prjBytes.length, prjBytes));
      archive.addFile(ArchiveFile('$prefix.cpg', cpgBytes.length, cpgBytes));
    }

    // 2. Lines Shapefile
    if (lines.isNotEmpty) {
      final shpInputs = lines.map((l) => ShpFeatureInput.polyline(l.points)).toList();
      final dbfInputs = lines.map((l) => l.attributes).toList();

      final shpRes = ShapefileWriter.write(shapeType: 3, features: shpInputs);
      final dbfBytes = DbfWriter.write(dbfInputs);

      final prefix = (points.isEmpty && polygons.isEmpty) ? baseName : '${baseName}_lines';
      archive.addFile(ArchiveFile('$prefix.shp', shpRes.shpBytes.length, shpRes.shpBytes));
      archive.addFile(ArchiveFile('$prefix.shx', shpRes.shxBytes.length, shpRes.shxBytes));
      archive.addFile(ArchiveFile('$prefix.dbf', dbfBytes.length, dbfBytes));
      archive.addFile(ArchiveFile('$prefix.prj', prjBytes.length, prjBytes));
      archive.addFile(ArchiveFile('$prefix.cpg', cpgBytes.length, cpgBytes));
    }

    // 3. Polygons Shapefile
    if (polygons.isNotEmpty) {
      final shpInputs = polygons.map((p) => ShpFeatureInput.polygon(p.points)).toList();
      final dbfInputs = polygons.map((p) => p.attributes).toList();

      final shpRes = ShapefileWriter.write(shapeType: 5, features: shpInputs);
      final dbfBytes = DbfWriter.write(dbfInputs);

      final prefix = (points.isEmpty && lines.isEmpty) ? baseName : '${baseName}_polygons';
      archive.addFile(ArchiveFile('$prefix.shp', shpRes.shpBytes.length, shpRes.shpBytes));
      archive.addFile(ArchiveFile('$prefix.shx', shpRes.shxBytes.length, shpRes.shxBytes));
      archive.addFile(ArchiveFile('$prefix.dbf', dbfBytes.length, dbfBytes));
      archive.addFile(ArchiveFile('$prefix.prj', prjBytes.length, prjBytes));
      archive.addFile(ArchiveFile('$prefix.cpg', cpgBytes.length, cpgBytes));
    }

    // If no features, export empty point dataset
    if (points.isEmpty && lines.isEmpty && polygons.isEmpty) {
      final shpRes = ShapefileWriter.write(shapeType: 1, features: []);
      final dbfBytes = DbfWriter.write([]);

      archive.addFile(ArchiveFile('$baseName.shp', shpRes.shpBytes.length, shpRes.shpBytes));
      archive.addFile(ArchiveFile('$baseName.shx', shpRes.shxBytes.length, shpRes.shxBytes));
      archive.addFile(ArchiveFile('$baseName.dbf', dbfBytes.length, dbfBytes));
      archive.addFile(ArchiveFile('$baseName.prj', prjBytes.length, prjBytes));
      archive.addFile(ArchiveFile('$baseName.cpg', cpgBytes.length, cpgBytes));
    }

    final zipBytes = ZipEncoder().encode(archive);
    if (zipBytes == null) {
      throw const FormatException('Gagal melakukan kompresi Shapefile ZIP');
    }

    final targetFile = File(targetZipPath);
    await targetFile.create(recursive: true);
    await targetFile.writeAsBytes(zipBytes);
    return targetFile;
  }
}
