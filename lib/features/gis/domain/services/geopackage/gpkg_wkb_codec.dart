import 'dart:math';
import 'dart:typed_data';
import 'package:latlong2/latlong.dart';

/// Parsed geometry result from GeoPackage Geometry Blob or WKB.
class GpkgGeometryResult {
  final int geometryType; // 1=Point, 2=LineString, 3=Polygon, etc.
  final LatLng? point;
  final List<LatLng>? points;
  final List<List<LatLng>>? polygonRings;
  final List<List<LatLng>>? multiParts;

  const GpkgGeometryResult({
    required this.geometryType,
    this.point,
    this.points,
    this.polygonRings,
    this.multiParts,
  });

  bool get isPoint => geometryType == 1 || geometryType == 4;
  bool get isLine => geometryType == 2 || geometryType == 5;
  bool get isPolygon => geometryType == 3 || geometryType == 6;
}

/// Binary encoder and decoder for OGC GeoPackage Geometry Blobs and WKB payloads.
class GpkgWkbCodec {
  /// Decodes an OGC GeoPackage binary blob into a [GpkgGeometryResult].
  static GpkgGeometryResult decodeGpkgBlob(Uint8List bytes) {
    if (bytes.length < 8) {
      throw const FormatException('Blob GeoPackage terlalu pendek');
    }

    final bd = ByteData.sublistView(bytes);

    // 1. Validate magic bytes ('GP' -> 0x47, 0x50)
    if (bytes[0] != 0x47 || bytes[1] != 0x50) {
      // Fallback: If not GPKG header, try decoding directly as raw WKB
      return decodeWkb(bytes, 0);
    }

    final flags = bytes[3];
    final isLittleEndian = (flags & 0x01) == 1;
    final endian = isLittleEndian ? Endian.little : Endian.big;

    final envelopeIndicator = (flags >> 1) & 0x07;
    int envelopeLength = 0;
    switch (envelopeIndicator) {
      case 0:
        envelopeLength = 0;
        break;
      case 1:
        envelopeLength = 32; // minX, maxX, minY, maxY (each 8 bytes)
        break;
      case 2:
      case 3:
        envelopeLength = 48; // with Z or M
        break;
      case 4:
        envelopeLength = 64; // with Z and M
        break;
      default:
        envelopeLength = 0;
    }

    final headerLength = 8 + envelopeLength;
    if (bytes.length < headerLength) {
      throw const FormatException('Blob GeoPackage header tidak valid');
    }

    final srsId = bd.getInt32(4, endian);
    if (srsId != 4326 && srsId != 0 && srsId != -1) {
      // Non-WGS84 SRS ID detected
    }

    // Decode WKB starting after header
    return decodeWkb(bytes, headerLength);
  }

  /// Decodes standard WKB starting from [offset].
  static GpkgGeometryResult decodeWkb(Uint8List bytes, int offset) {
    if (offset + 5 > bytes.length) {
      throw const FormatException('Payload WKB tidak valid (terlalu pendek)');
    }

    final byteOrder = bytes[offset];
    final endian = byteOrder == 1 ? Endian.little : Endian.big;
    final bd = ByteData.sublistView(bytes);

    // Geometry type (WKB 2D type: 1=Point, 2=LineString, 3=Polygon, 4=MultiPoint, 5=MultiLineString, 6=MultiPolygon)
    final rawType = bd.getUint32(offset + 1, endian);
    final geomType = rawType % 1000; // Normalize EWKB/ISO 3D types (e.g. 1001 -> 1)

    int cur = offset + 5;

    switch (geomType) {
      case 1: // Point
        if (cur + 16 > bytes.length) throw const FormatException('WKB Point payload truncated');
        final x = bd.getFloat64(cur, endian); // Longitude
        final y = bd.getFloat64(cur + 8, endian); // Latitude
        return GpkgGeometryResult(
          geometryType: 1,
          point: LatLng(y, x),
        );

      case 2: // LineString
        if (cur + 4 > bytes.length) throw const FormatException('WKB LineString payload truncated');
        final numPoints = bd.getUint32(cur, endian);
        cur += 4;
        final pts = <LatLng>[];
        for (int i = 0; i < numPoints && cur + 16 <= bytes.length; i++) {
          final x = bd.getFloat64(cur, endian);
          final y = bd.getFloat64(cur + 8, endian);
          pts.add(LatLng(y, x));
          cur += 16;
        }
        return GpkgGeometryResult(
          geometryType: 2,
          points: pts,
        );

      case 3: // Polygon
        if (cur + 4 > bytes.length) throw const FormatException('WKB Polygon payload truncated');
        final numRings = bd.getUint32(cur, endian);
        cur += 4;
        final rings = <List<LatLng>>[];
        for (int r = 0; r < numRings && cur + 4 <= bytes.length; r++) {
          final ringPointsCount = bd.getUint32(cur, endian);
          cur += 4;
          final ringPts = <LatLng>[];
          for (int i = 0; i < ringPointsCount && cur + 16 <= bytes.length; i++) {
            final x = bd.getFloat64(cur, endian);
            final y = bd.getFloat64(cur + 8, endian);
            ringPts.add(LatLng(y, x));
            cur += 16;
          }
          if (ringPts.isNotEmpty) {
            rings.add(ringPts);
          }
        }
        return GpkgGeometryResult(
          geometryType: 3,
          points: rings.isNotEmpty ? rings.first : null,
          polygonRings: rings,
        );

      case 4: // MultiPoint
        if (cur + 4 > bytes.length) throw const FormatException('WKB MultiPoint payload truncated');
        final numPoints = bd.getUint32(cur, endian);
        cur += 4;
        final pts = <LatLng>[];
        for (int i = 0; i < numPoints; i++) {
          final sub = decodeWkb(bytes, cur);
          if (sub.point != null) pts.add(sub.point!);
          cur += 21; // 1 byte order + 4 type + 16 coords
        }
        return GpkgGeometryResult(
          geometryType: 4,
          points: pts,
          point: pts.isNotEmpty ? pts.first : null,
        );

      case 5: // MultiLineString
        if (cur + 4 > bytes.length) throw const FormatException('WKB MultiLineString payload truncated');
        final numLines = bd.getUint32(cur, endian);
        cur += 4;
        final parts = <List<LatLng>>[];
        for (int i = 0; i < numLines && cur < bytes.length; i++) {
          final sub = decodeWkb(bytes, cur);
          if (sub.points != null && sub.points!.isNotEmpty) {
            parts.add(sub.points!);
            cur += 5 + 4 + (sub.points!.length * 16);
          } else {
            break;
          }
        }
        return GpkgGeometryResult(
          geometryType: 5,
          points: parts.isNotEmpty ? parts.first : null,
          multiParts: parts,
        );

      case 6: // MultiPolygon
        if (cur + 4 > bytes.length) throw const FormatException('WKB MultiPolygon payload truncated');
        final numPolys = bd.getUint32(cur, endian);
        cur += 4;
        final polyParts = <List<LatLng>>[];
        for (int i = 0; i < numPolys && cur < bytes.length; i++) {
          final sub = decodeWkb(bytes, cur);
          if (sub.polygonRings != null && sub.polygonRings!.isNotEmpty) {
            polyParts.add(sub.polygonRings!.first);
            // Advance cursor
            int polySize = 5 + 4;
            for (final r in sub.polygonRings!) {
              polySize += 4 + (r.length * 16);
            }
            cur += polySize;
          } else {
            break;
          }
        }
        return GpkgGeometryResult(
          geometryType: 6,
          points: polyParts.isNotEmpty ? polyParts.first : null,
          multiParts: polyParts,
        );

      default:
        throw FormatException('Tipe geometri WKB tidak didukung: $geomType');
    }
  }

  /// Encodes a Point geometry into an OGC GeoPackage binary blob.
  static Uint8List encodePointBlob(LatLng pt, {int srsId = 4326}) {
    // Header (8 bytes) + Envelope [minX, maxX, minY, maxY] (32 bytes) + WKB Point (21 bytes) = 61 bytes
    final totalSize = 8 + 32 + 21;
    final buffer = Uint8List(totalSize);
    final bd = ByteData.sublistView(buffer);

    // 1. GeoPackage Header
    buffer[0] = 0x47; // 'G'
    buffer[1] = 0x50; // 'P'
    buffer[2] = 0x00; // Version 0
    buffer[3] = 0x03; // Flags: Little-Endian (bit 0 = 1) + Envelope 1 (bits 1-3 = 1 -> value 2 << 1 = 2 -> 0x01 | 0x02 = 0x03)
    bd.setInt32(4, srsId, Endian.little);

    // Envelope
    bd.setFloat64(8, pt.longitude, Endian.little); // minX
    bd.setFloat64(16, pt.longitude, Endian.little); // maxX
    bd.setFloat64(24, pt.latitude, Endian.little); // minY
    bd.setFloat64(32, pt.latitude, Endian.little); // maxY

    // WKB Point
    int wkbOffset = 40;
    buffer[wkbOffset] = 0x01; // Little-Endian
    bd.setUint32(wkbOffset + 1, 1, Endian.little); // Type = Point (1)
    bd.setFloat64(wkbOffset + 5, pt.longitude, Endian.little);
    bd.setFloat64(wkbOffset + 13, pt.latitude, Endian.little);

    return buffer;
  }

  /// Encodes a LineString geometry into an OGC GeoPackage binary blob.
  static Uint8List encodeLineStringBlob(List<LatLng> points, {int srsId = 4326}) {
    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;

    for (final p in points) {
      minX = min(minX, p.longitude);
      minY = min(minY, p.latitude);
      maxX = max(maxX, p.longitude);
      maxY = max(maxY, p.latitude);
    }
    if (minX.isInfinite) {
      minX = 0;
      minY = 0;
      maxX = 0;
      maxY = 0;
    }

    final wkbSize = 1 + 4 + 4 + (points.length * 16);
    final totalSize = 8 + 32 + wkbSize;
    final buffer = Uint8List(totalSize);
    final bd = ByteData.sublistView(buffer);

    // GP Header
    buffer[0] = 0x47;
    buffer[1] = 0x50;
    buffer[2] = 0x00;
    buffer[3] = 0x03; // LE + Envelope 1
    bd.setInt32(4, srsId, Endian.little);

    // Envelope
    bd.setFloat64(8, minX, Endian.little);
    bd.setFloat64(16, maxX, Endian.little);
    bd.setFloat64(24, minY, Endian.little);
    bd.setFloat64(32, maxY, Endian.little);

    // WKB LineString
    int wkbOffset = 40;
    buffer[wkbOffset] = 0x01;
    bd.setUint32(wkbOffset + 1, 2, Endian.little); // Type = LineString (2)
    bd.setUint32(wkbOffset + 5, points.length, Endian.little);

    int cur = wkbOffset + 9;
    for (final p in points) {
      bd.setFloat64(cur, p.longitude, Endian.little);
      bd.setFloat64(cur + 8, p.latitude, Endian.little);
      cur += 16;
    }

    return buffer;
  }

  /// Encodes a Polygon geometry into an OGC GeoPackage binary blob.
  static Uint8List encodePolygonBlob(List<LatLng> points, {int srsId = 4326}) {
    // Ensure ring is closed
    final ring = List<LatLng>.from(points);
    if (ring.isNotEmpty && (ring.first.latitude != ring.last.latitude || ring.first.longitude != ring.last.longitude)) {
      ring.add(ring.first);
    }

    double minX = double.infinity, minY = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity;

    for (final p in ring) {
      minX = min(minX, p.longitude);
      minY = min(minY, p.latitude);
      maxX = max(maxX, p.longitude);
      maxY = max(maxY, p.latitude);
    }
    if (minX.isInfinite) {
      minX = 0;
      minY = 0;
      maxX = 0;
      maxY = 0;
    }

    final wkbSize = 1 + 4 + 4 + 4 + (ring.length * 16);
    final totalSize = 8 + 32 + wkbSize;
    final buffer = Uint8List(totalSize);
    final bd = ByteData.sublistView(buffer);

    // GP Header
    buffer[0] = 0x47;
    buffer[1] = 0x50;
    buffer[2] = 0x00;
    buffer[3] = 0x03; // LE + Envelope 1
    bd.setInt32(4, srsId, Endian.little);

    // Envelope
    bd.setFloat64(8, minX, Endian.little);
    bd.setFloat64(16, maxX, Endian.little);
    bd.setFloat64(24, minY, Endian.little);
    bd.setFloat64(32, maxY, Endian.little);

    // WKB Polygon
    int wkbOffset = 40;
    buffer[wkbOffset] = 0x01;
    bd.setUint32(wkbOffset + 1, 3, Endian.little); // Type = Polygon (3)
    bd.setUint32(wkbOffset + 5, 1, Endian.little); // 1 Ring (exterior)
    bd.setUint32(wkbOffset + 9, ring.length, Endian.little);

    int cur = wkbOffset + 13;
    for (final p in ring) {
      bd.setFloat64(cur, p.longitude, Endian.little);
      bd.setFloat64(cur + 8, p.latitude, Endian.little);
      cur += 16;
    }

    return buffer;
  }
}
