import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../models/gis_feature.dart';
import '../models/line_feature.dart';
import '../models/polygon_feature.dart';
import '../services/gis_calculator.dart';
import '../../../markers/domain/models/field_marking.dart';
import '../../../tracking/data/track_database.dart';

/// Result wrapper for feature conversion.
class FeatureConversionResult {
  final GisFeature nativeFeature;
  final String successMessage;

  const FeatureConversionResult({
    required this.nativeFeature,
    required this.successMessage,
  });
}

/// Service that copies and converts read-only [ImportedGisFeature] objects
/// into editable, native GIS features scoped to the active project.
///
/// NOTE: Hard requirement: Source imported feature is NOT modified, deleted, or moved.
class FeatureConversionService {
  final TrackDatabase _db;

  FeatureConversionService([TrackDatabase? db]) : _db = db ?? TrackDatabase.instance;

  /// Converts an imported vector polygon into a native [PolygonFeature].
  Future<PolygonFeature> convertToNativePolygon({
    required ImportedGisFeature importedFeature,
    required String projectId,
    String? customName,
    String? customCategory,
  }) async {
    final points = importedFeature.coordinates;
    if (points.length < 3) {
      throw const FormatException('Poligon harus memiliki minimal 3 titik koordinat.');
    }

    // Clean duplicate closing point if present for metric computation
    final cleanPoints = List<LatLng>.from(points);
    if (cleanPoints.length > 3 &&
        cleanPoints.first.latitude == cleanPoints.last.latitude &&
        cleanPoints.first.longitude == cleanPoints.last.longitude) {
      cleanPoints.removeLast();
    }

    final metrics = GisCalculator.calculatePolygonAreaAndPerimeter(cleanPoints);

    final name = (customName?.trim().isNotEmpty == true)
        ? customName!.trim()
        : importedFeature.name;
    final category = (customCategory?.trim().isNotEmpty == true)
        ? customCategory!.trim()
        : (importedFeature.category ?? 'Area Impor');

    final nativePoly = PolygonFeature(
      projectId: projectId,
      name: name,
      category: category,
      description: importedFeature.description ?? 'Dikonversi dari layer impor',
      points: cleanPoints,
      areaSquareMeters: metrics.areaSquareMeters,
      perimeterMeters: metrics.perimeterMeters,
      fillColorValue: const Color(0x3300BFA5).toARGB32(), // Teal semi-transparan
      strokeColorValue: const Color(0xFF00BFA5).toARGB32(),
      strokeWidth: 2.5,
      createdAt: DateTime.now(),
      customAttributes: Map<String, dynamic>.from(importedFeature.customAttributes),
    );

    final id = await _db.insertArea(nativePoly);
    return nativePoly.copyWith(id: id);
  }

  /// Converts an imported vector polyline into a native [LineFeature].
  Future<LineFeature> convertToNativeLine({
    required ImportedGisFeature importedFeature,
    required String projectId,
    String? customName,
    String? customCategory,
  }) async {
    final points = importedFeature.coordinates;
    if (points.length < 2) {
      throw const FormatException('Garis harus memiliki minimal 2 titik koordinat.');
    }

    final metrics = GisCalculator.calculatePolylineDistance(points);
    final name = (customName?.trim().isNotEmpty == true)
        ? customName!.trim()
        : importedFeature.name;
    final category = (customCategory?.trim().isNotEmpty == true)
        ? customCategory!.trim()
        : (importedFeature.category ?? 'Garis Impor');

    final nativeLine = LineFeature(
      projectId: projectId,
      name: name,
      category: category,
      description: importedFeature.description ?? 'Dikonversi dari layer impor',
      points: points,
      lengthMeters: metrics.totalDistance,
      colorValue: const Color(0xFF00E5FF).toARGB32(), // Cyan
      strokeWidth: 3.0,
      createdAt: DateTime.now(),
      customAttributes: Map<String, dynamic>.from(importedFeature.customAttributes),
    );

    final id = await _db.insertLine(nativeLine);
    return nativeLine.copyWith(id: id);
  }

  /// Converts an imported point into a native [FieldMarking].
  Future<FieldMarking> convertToNativePoint({
    required ImportedGisFeature importedFeature,
    required String projectId,
    String? customName,
    String? customCategory,
  }) async {
    final points = importedFeature.coordinates;
    if (points.isEmpty) {
      throw const FormatException('Titik tidak memiliki koordinat valid.');
    }

    final point = points.first;
    final name = (customName?.trim().isNotEmpty == true)
        ? customName!.trim()
        : importedFeature.name;
    final category = (customCategory?.trim().isNotEmpty == true)
        ? customCategory!.trim()
        : (importedFeature.category ?? 'Survey Point');

    final nativeMarking = FieldMarking(
      projectId: projectId,
      title: name,
      category: category,
      note: importedFeature.description ?? 'Dikonversi dari layer impor',
      latitude: point.latitude,
      longitude: point.longitude,
      altitude: 0.0,
      accuracy: 0.0,
      createdAt: DateTime.now(),
      customAttributes: Map<String, dynamic>.from(importedFeature.customAttributes),
    );

    final id = await _db.insertFieldMarking(nativeMarking);
    return nativeMarking.copyWith(id: id);
  }

  /// Universal conversion entry point based on the imported feature's geometry type.
  Future<GisFeature> convertFeature({
    required ImportedGisFeature importedFeature,
    required String projectId,
    String? customName,
    String? customCategory,
  }) async {
    switch (importedFeature.geometryType) {
      case GisGeometryType.polygon:
      case GisGeometryType.multiPolygon:
        final poly = await convertToNativePolygon(
          importedFeature: importedFeature,
          projectId: projectId,
          customName: customName,
          customCategory: customCategory,
        );
        return PolygonGisFeature.fromPolygon(poly);

      case GisGeometryType.lineString:
        final line = await convertToNativeLine(
          importedFeature: importedFeature,
          projectId: projectId,
          customName: customName,
          customCategory: customCategory,
        );
        return LineGisFeature.fromLine(line);

      case GisGeometryType.point:
        final mark = await convertToNativePoint(
          importedFeature: importedFeature,
          projectId: projectId,
          customName: customName,
          customCategory: customCategory,
        );
        return PointGisFeature.fromFieldMarking(mark);

      case GisGeometryType.raster:
        throw const FormatException('Layer raster GeoPDF tidak dapat dikonversi menjadi geometri vektor.');
    }
  }
}
