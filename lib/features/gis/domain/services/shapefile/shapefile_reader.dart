import 'dart:typed_data';
import 'package:latlong2/latlong.dart';

/// Parsed geometry record from a Shapefile (.shp).
class ShpRecord {
  final int recordNumber;
  final int shapeType;
  final List<List<LatLng>> parts;
  final List<double>? zValues;
  final LatLng? singlePoint;

  const ShpRecord({
    required this.recordNumber,
    required this.shapeType,
    this.parts = const [],
    this.zValues,
    this.singlePoint,
  });

  bool get isPoint => shapeType == 1 || shapeType == 11 || shapeType == 21;
  bool get isPolyLine => shapeType == 3 || shapeType == 13 || shapeType == 23;
  bool get isPolygon => shapeType == 5 || shapeType == 15 || shapeType == 25;
}

/// Binary parser for ESRI Shapefile (.shp and .shx) geometry files.
class ShapefileReader {
  /// Parses raw SHP bytes into a list of [ShpRecord] geometries.
  static List<ShpRecord> parseShp(Uint8List bytes) {
    if (bytes.length < 100) {
      throw const FormatException('File SHP terlalu kecil atau rusak');
    }

    final byteData = ByteData.sublistView(bytes);

    // Verify File Code (9994 Big-Endian: 0x0000270A)
    final fileCode = byteData.getUint32(0, Endian.big);
    if (fileCode != 9994) {
      throw FormatException('File SHP tidak valid (File Code: $fileCode)');
    }

    final records = <ShpRecord>[];
    int offset = 100; // Geometry records start after 100-byte header

    while (offset + 8 <= bytes.length) {
      final recordNumber = byteData.getUint32(offset, Endian.big);
      final contentLengthWords = byteData.getUint32(offset + 4, Endian.big);
      final contentLengthBytes = contentLengthWords * 2;

      offset += 8;
      if (offset + contentLengthBytes > bytes.length) break;

      if (contentLengthBytes >= 4) {
        final shapeType = byteData.getUint32(offset, Endian.little);

        if (shapeType == 0) {
          // Null shape
          records.add(ShpRecord(
            recordNumber: recordNumber,
            shapeType: 0,
          ));
        } else if (shapeType == 1 || shapeType == 11 || shapeType == 21) {
          // Point / PointZ / PointM
          if (contentLengthBytes >= 20) {
            final x = byteData.getFloat64(offset + 4, Endian.little); // Longitude
            final y = byteData.getFloat64(offset + 12, Endian.little); // Latitude
            final z = (shapeType == 11 && contentLengthBytes >= 28)
                ? byteData.getFloat64(offset + 20, Endian.little)
                : null;

            records.add(ShpRecord(
              recordNumber: recordNumber,
              shapeType: shapeType,
              singlePoint: LatLng(y, x),
              zValues: z != null ? [z] : null,
            ));
          }
        } else if (shapeType == 3 || shapeType == 5 || shapeType == 13 || shapeType == 15 || shapeType == 23 || shapeType == 25) {
          // PolyLine / Polygon / PolyLineZ / PolygonZ
          if (contentLengthBytes >= 44) {
            final numParts = byteData.getUint32(offset + 36, Endian.little);
            final numPoints = byteData.getUint32(offset + 40, Endian.little);

            final partsOffset = offset + 44;
            final pointsOffset = partsOffset + (numParts * 4);

            if (pointsOffset + (numPoints * 16) <= offset + contentLengthBytes) {
              final partIndices = <int>[];
              for (int p = 0; p < numParts; p++) {
                partIndices.add(byteData.getUint32(partsOffset + (p * 4), Endian.little));
              }

              final allPoints = <LatLng>[];
              for (int pt = 0; pt < numPoints; pt++) {
                final x = byteData.getFloat64(pointsOffset + (pt * 16), Endian.little);
                final y = byteData.getFloat64(pointsOffset + (pt * 16) + 8, Endian.little);
                allPoints.add(LatLng(y, x));
              }

              final decomposedParts = <List<LatLng>>[];
              for (int p = 0; p < numParts; p++) {
                final startIdx = partIndices[p];
                final endIdx = (p + 1 < numParts) ? partIndices[p + 1] : numPoints;
                if (startIdx < allPoints.length && endIdx <= allPoints.length && startIdx < endIdx) {
                  decomposedParts.add(allPoints.sublist(startIdx, endIdx));
                }
              }

              records.add(ShpRecord(
                recordNumber: recordNumber,
                shapeType: shapeType,
                parts: decomposedParts.isNotEmpty ? decomposedParts : [allPoints],
              ));
            }
          }
        }
      }

      offset += contentLengthBytes;
    }

    return records;
  }

  /// Parses raw SHX bytes into a list of record (offset, length) offsets in bytes.
  static List<({int offsetBytes, int lengthBytes})> parseShx(Uint8List bytes) {
    if (bytes.length < 100) {
      throw const FormatException('File SHX terlalu kecil atau rusak');
    }

    final byteData = ByteData.sublistView(bytes);
    final fileCode = byteData.getUint32(0, Endian.big);
    if (fileCode != 9994) {
      throw FormatException('File SHX tidak valid (File Code: $fileCode)');
    }

    final indices = <({int offsetBytes, int lengthBytes})>[];
    int offset = 100;

    while (offset + 8 <= bytes.length) {
      final offsetWords = byteData.getUint32(offset, Endian.big);
      final lengthWords = byteData.getUint32(offset + 4, Endian.big);

      indices.add((
        offsetBytes: offsetWords * 2,
        lengthBytes: lengthWords * 2,
      ));

      offset += 8;
    }

    return indices;
  }
}
