import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import '../models/geo_pdf_georeference.dart';
import 'geo_pdf_parser.dart';

/// Coordinator Service for GeoPDF operations: parsing, georeferencing, rendering, and coordinate transforms.
class GeoPdfService {
  static const MethodChannel _channel = MethodChannel('com.ichsan.geotrack/pdf_renderer');

  /// Detects whether the file at [filePath] is a valid GeoPDF document.
  static Future<bool> isGeoPdf(String filePath) async {
    try {
      final file = File(filePath);
      if (!file.existsSync()) return false;
      final bytes = await file.readAsBytes();
      final georef = GeoPdfParser.parseBytes(bytes);
      return georef.isValid;
    } catch (_) {
      return false;
    }
  }

  /// Parses geospatial metadata and computes geographic bounds for a GeoPDF page.
  static Future<GeoPdfGeoreference> parseGeoreference(String filePath, {int pageIndex = 0}) async {
    return await GeoPdfParser.parseFile(filePath, pageIndex: pageIndex);
  }

  /// Inspects all pages in a GeoPDF to find georeferenced pages.
  static Future<List<GeoPdfGeoreference>> inspectPages(String filePath) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw const FileSystemException('File PDF tidak ditemukan');
    }
    final bytes = await file.readAsBytes();
    return GeoPdfParser.inspectAllPages(bytes);
  }

  /// An old import could leave a non-rendered PNG header in this cache.
  static bool hasRenderedPage(String? path) {
    if (path == null) return false;
    RandomAccessFile? reader;
    try {
      final file = File(path);
      if (!file.existsSync() || file.lengthSync() < 57) return false;
      reader = file.openSync();
      const signature = [137, 80, 78, 71, 13, 10, 26, 10];
      if (!listEquals(reader.readSync(8), signature)) return false;
      final fileLength = file.lengthSync();
      var hasHeader = false;
      var hasImageData = false;
      while (reader.positionSync() + 12 <= fileLength) {
        final chunk = reader.readSync(8);
        final chunkLength =
            (chunk[0] << 24) | (chunk[1] << 16) | (chunk[2] << 8) | chunk[3];
        final type = String.fromCharCodes(chunk.sublist(4, 8));
        final next = reader.positionSync() + chunkLength + 4;
        if (next > fileLength) return false;
        if (type == 'IHDR') hasHeader = chunkLength == 13;
        if (type == 'IDAT' && chunkLength > 0) hasImageData = true;
        if (type == 'IEND') return hasHeader && hasImageData;
        reader.setPositionSync(next);
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      reader?.closeSync();
    }
  }

  /// Renders a specific PDF page to PNG on Android.
  static Future<String> renderPageToImage({
    required String pdfPath,
    required int pageIndex,
    required String outputPath,
    double scale = 2.0,
  }) async {
    final outputFile = File(outputPath);
    if (hasRenderedPage(outputPath)) {
      return outputPath;
    }
    if (outputFile.existsSync()) await outputFile.delete();

    // Ensure parent directory exists
    final parentDir = outputFile.parent;
    if (!parentDir.existsSync()) {
      await parentDir.create(recursive: true);
    }

    if (!Platform.isAndroid) {
      throw UnsupportedError('Render halaman GeoPDF hanya tersedia di Android.');
    }

    try {
      final result = await _channel.invokeMethod<bool>('renderPdfPage', {
        'pdfPath': pdfPath,
        'pageIndex': pageIndex,
        'outputPath': outputPath,
        'scale': scale,
      });
      if (result == true && hasRenderedPage(outputPath)) return outputPath;
      throw const FormatException('Gambar halaman PDF tidak berhasil dibuat.');
    } catch (e) {
      debugPrint('[GeoPdfService] Gagal merender GeoPDF: $e');
      if (outputFile.existsSync()) await outputFile.delete();
      throw FormatException('Halaman GeoPDF gagal dirender: $e');
    }
  }

  /// Transforms a PDF local point (x, y) on the page to a geographic WGS84 LatLng.
  static LatLng pdfPointToLatLng(ui.Offset point, GeoPdfGeoreference georef) {
    if (georef.lpts.length >= 2 && georef.gpts.length >= 2) {
      // Bilinear interpolation across page dimensions
      final u = (point.dx / georef.pageWidth).clamp(0.0, 1.0);
      final v = (point.dy / georef.pageHeight).clamp(0.0, 1.0);

      final minLat = georef.bounds.southWest.latitude;
      final maxLat = georef.bounds.northEast.latitude;
      final minLon = georef.bounds.southWest.longitude;
      final maxLon = georef.bounds.northEast.longitude;

      final lat = minLat + (1.0 - v) * (maxLat - minLat);
      final lon = minLon + u * (maxLon - minLon);

      return LatLng(lat, lon);
    }

    // Standard bounding box projection fallback
    final u = (point.dx / georef.pageWidth).clamp(0.0, 1.0);
    final v = (point.dy / georef.pageHeight).clamp(0.0, 1.0);
    final minLat = georef.bounds.southWest.latitude;
    final maxLat = georef.bounds.northEast.latitude;
    final minLon = georef.bounds.southWest.longitude;
    final maxLon = georef.bounds.northEast.longitude;

    return LatLng(minLat + (1.0 - v) * (maxLat - minLat), minLon + u * (maxLon - minLon));
  }

  /// Transforms a geographic WGS84 LatLng to a PDF local point (x, y).
  static ui.Offset latLngToPdfPoint(LatLng latLng, GeoPdfGeoreference georef) {
    final minLat = georef.bounds.southWest.latitude;
    final maxLat = georef.bounds.northEast.latitude;
    final minLon = georef.bounds.southWest.longitude;
    final maxLon = georef.bounds.northEast.longitude;

    final latSpan = maxLat - minLat;
    final lonSpan = maxLon - minLon;

    final u = lonSpan != 0.0 ? (latLng.longitude - minLon) / lonSpan : 0.5;
    final v = latSpan != 0.0 ? 1.0 - ((latLng.latitude - minLat) / latSpan) : 0.5;

    return ui.Offset(u * georef.pageWidth, v * georef.pageHeight);
  }
}
