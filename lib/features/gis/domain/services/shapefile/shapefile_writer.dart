import 'dart:math';
import 'dart:typed_data';
import 'package:latlong2/latlong.dart';

/// Geometry payload for Shapefile generation.
class ShpFeatureInput {
  final int shapeType; // 1 = Point, 3 = PolyLine, 5 = Polygon
  final LatLng? point;
  final List<LatLng>? points;
  final List<List<LatLng>>? parts;

  const ShpFeatureInput.point(LatLng p)
      : shapeType = 1,
        point = p,
        points = null,
        parts = null;

  const ShpFeatureInput.polyline(List<LatLng> pts)
      : shapeType = 3,
        point = null,
        points = pts,
        parts = null;

  const ShpFeatureInput.polygon(List<LatLng> ring)
      : shapeType = 5,
        point = null,
        points = ring,
        parts = null;

  const ShpFeatureInput.multipartPolygon(List<List<LatLng>> polygonParts)
      : shapeType = 5,
        point = null,
        points = null,
        parts = polygonParts;
}

/// Binary generator for ESRI Shapefile (.shp and .shx) files.
class ShapefileWriter {
  /// Generates synchronized (.shp and .shx) file byte buffers.
  static ({Uint8List shpBytes, Uint8List shxBytes}) write({
    required int shapeType,
    required List<ShpFeatureInput> features,
  }) {
    // 1. Calculate overall dataset bounding box
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = -double.infinity;
    double maxY = -double.infinity;

    void updateBounds(LatLng pt) {
      minX = min(minX, pt.longitude);
      minY = min(minY, pt.latitude);
      maxX = max(maxX, pt.longitude);
      maxY = max(maxY, pt.latitude);
    }

    for (final feat in features) {
      if (feat.point != null) {
        updateBounds(feat.point!);
      }
      if (feat.points != null) {
        for (final pt in feat.points!) {
          updateBounds(pt);
        }
      }
      if (feat.parts != null) {
        for (final part in feat.parts!) {
          for (final pt in part) {
            updateBounds(pt);
          }
        }
      }
    }

    if (minX.isInfinite) {
      minX = 0.0;
      minY = 0.0;
      maxX = 0.0;
      maxY = 0.0;
    }

    // 2. Build record buffers and index entries
    final recordBytesList = <Uint8List>[];
    final shxEntries = <({int offsetWords, int lengthWords})>[];

    int currentShpOffsetBytes = 100; // Header size

    for (int i = 0; i < features.length; i++) {
      final feat = features[i];
      final recordNumber = i + 1;

      final Uint8List recordContentBytes;

      if (shapeType == 1) {
        // Point
        final pt = feat.point ?? const LatLng(0, 0);
        recordContentBytes = Uint8List(20);
        final bd = ByteData.sublistView(recordContentBytes);
        bd.setUint32(0, 1, Endian.little); // Shape type = 1
        bd.setFloat64(4, pt.longitude, Endian.little); // X
        bd.setFloat64(12, pt.latitude, Endian.little); // Y
      } else if (shapeType == 3 || shapeType == 5) {
        // PolyLine or Polygon
        final partsList = feat.parts ?? (feat.points != null ? [feat.points!] : <List<LatLng>>[]);
        final numParts = partsList.length;
        final numPoints = partsList.fold<int>(0, (sum, p) => sum + p.length);

        double featMinX = double.infinity, featMinY = double.infinity;
        double featMaxX = -double.infinity, featMaxY = -double.infinity;

        for (final p in partsList) {
          for (final pt in p) {
            featMinX = min(featMinX, pt.longitude);
            featMinY = min(featMinY, pt.latitude);
            featMaxX = max(featMaxX, pt.longitude);
            featMaxY = max(featMaxY, pt.latitude);
          }
        }

        if (featMinX.isInfinite) {
          featMinX = 0;
          featMinY = 0;
          featMaxX = 0;
          featMaxY = 0;
        }

        final contentSize = 44 + (numParts * 4) + (numPoints * 16);
        recordContentBytes = Uint8List(contentSize);
        final bd = ByteData.sublistView(recordContentBytes);

        bd.setUint32(0, shapeType, Endian.little);
        bd.setFloat64(4, featMinX, Endian.little);
        bd.setFloat64(12, featMinY, Endian.little);
        bd.setFloat64(20, featMaxX, Endian.little);
        bd.setFloat64(28, featMaxY, Endian.little);
        bd.setUint32(36, numParts, Endian.little);
        bd.setUint32(40, numPoints, Endian.little);

        int partIdxOffset = 44;
        int ptOffset = 44 + (numParts * 4);
        int currentPtIndex = 0;

        for (final p in partsList) {
          bd.setUint32(partIdxOffset, currentPtIndex, Endian.little);
          partIdxOffset += 4;

          for (final pt in p) {
            bd.setFloat64(ptOffset, pt.longitude, Endian.little);
            bd.setFloat64(ptOffset + 8, pt.latitude, Endian.little);
            ptOffset += 16;
            currentPtIndex++;
          }
        }
      } else {
        // Fallback null record
        recordContentBytes = Uint8List(4);
        ByteData.sublistView(recordContentBytes).setUint32(0, 0, Endian.little);
      }

      final contentLengthWords = (recordContentBytes.length / 2).ceil();
      final recordHeaderBytes = Uint8List(8);
      final rhBd = ByteData.sublistView(recordHeaderBytes);
      rhBd.setUint32(0, recordNumber, Endian.big);
      rhBd.setUint32(4, contentLengthWords, Endian.big);

      final fullRecord = Uint8List(8 + recordContentBytes.length);
      fullRecord.setRange(0, 8, recordHeaderBytes);
      fullRecord.setRange(8, fullRecord.length, recordContentBytes);

      recordBytesList.add(fullRecord);

      shxEntries.add((
        offsetWords: currentShpOffsetBytes ~/ 2,
        lengthWords: contentLengthWords,
      ));

      currentShpOffsetBytes += fullRecord.length;
    }

    // ── 3. GENERATE SHP BUFFER ─────────────────────────────────────
    final totalShpBytes = currentShpOffsetBytes;
    final shpBuffer = Uint8List(totalShpBytes);
    final shpBd = ByteData.sublistView(shpBuffer);

    _write100ByteHeader(
      bd: shpBd,
      fileLengthWords: totalShpBytes ~/ 2,
      shapeType: shapeType,
      minX: minX,
      minY: minY,
      maxX: maxX,
      maxY: maxY,
    );

    int writeOffset = 100;
    for (final rec in recordBytesList) {
      shpBuffer.setRange(writeOffset, writeOffset + rec.length, rec);
      writeOffset += rec.length;
    }

    // ── 4. GENERATE SHX BUFFER ─────────────────────────────────────
    final totalShxBytes = 100 + (shxEntries.length * 8);
    final shxBuffer = Uint8List(totalShxBytes);
    final shxBd = ByteData.sublistView(shxBuffer);

    _write100ByteHeader(
      bd: shxBd,
      fileLengthWords: totalShxBytes ~/ 2,
      shapeType: shapeType,
      minX: minX,
      minY: minY,
      maxX: maxX,
      maxY: maxY,
    );

    int shxOffset = 100;
    for (final entry in shxEntries) {
      shxBd.setUint32(shxOffset, entry.offsetWords, Endian.big);
      shxBd.setUint32(shxOffset + 4, entry.lengthWords, Endian.big);
      shxOffset += 8;
    }

    return (
      shpBytes: shpBuffer,
      shxBytes: shxBuffer,
    );
  }

  static void _write100ByteHeader({
    required ByteData bd,
    required int fileLengthWords,
    required int shapeType,
    required double minX,
    required double minY,
    required double maxX,
    required double maxY,
  }) {
    bd.setUint32(0, 9994, Endian.big); // File code
    // 4..23 are unused (0)
    bd.setUint32(24, fileLengthWords, Endian.big);
    bd.setUint32(28, 1000, Endian.little); // Version 1000
    bd.setUint32(32, shapeType, Endian.little);
    bd.setFloat64(36, minX, Endian.little);
    bd.setFloat64(44, minY, Endian.little);
    bd.setFloat64(52, maxX, Endian.little);
    bd.setFloat64(60, maxY, Endian.little);
    // 68..99 are Z & M ranges (0.0)
  }
}
