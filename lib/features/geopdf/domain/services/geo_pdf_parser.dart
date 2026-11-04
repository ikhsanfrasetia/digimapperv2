import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../models/geo_pdf_georeference.dart';
import 'coordinate_systems.dart';

/// Robust parser for ISO 32000 (Adobe Geospatial) and OGC/TerraGo GeoPDF files.
class GeoPdfParser {
  /// Parses a GeoPDF file from path for the given [pageIndex] (0-based).
  static Future<GeoPdfGeoreference> parseFile(String filePath, {int pageIndex = 0}) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw const FileSystemException('Source file PDF tidak ditemukan');
    }

    final bytes = await file.readAsBytes();
    return parseBytes(bytes, pageIndex: pageIndex);
  }

  /// Parses raw PDF bytes.
  static GeoPdfGeoreference parseBytes(Uint8List bytes, {int pageIndex = 0}) {
    if (bytes.length < 10) {
      throw const FormatException('File PDF rusak atau kosong');
    }

    // 1. Verify PDF header (%PDF-1.x)
    final headerStr = String.fromCharCodes(bytes.take(20));
    if (!headerStr.contains('%PDF-')) {
      throw const FormatException('File bukan format PDF yang valid');
    }

    // Convert raw bytes to ascii/latin1 string for structured dictionary searching
    final rawText = latin1.decode(bytes, allowInvalid: true);

    // 2. Extract page dimensions (MediaBox / CropBox)
    final pageBoxes = _extractPageBoxes(rawText, bytes);
    final selectedBox = pageIndex < pageBoxes.length ? pageBoxes[pageIndex] : pageBoxes.firstOrNull ?? [0.0, 0.0, 612.0, 792.0];
    final pageWidth = (selectedBox[2] - selectedBox[0]).abs();
    final pageHeight = (selectedBox[3] - selectedBox[1]).abs();

    // 3. Attempt ISO 32000 Geospatial Parsing
    final isoGeoref = _parseIso32000(rawText, pageIndex, pageWidth, pageHeight, selectedBox);
    if (isoGeoref != null) {
      return isoGeoref;
    }

    // 4. Attempt OGC / TerraGo Parsing
    final ogcGeoref = _parseOgcTerraGo(rawText, pageIndex, pageWidth, pageHeight, selectedBox);
    if (ogcGeoref != null) {
      return ogcGeoref;
    }

    // 5. Attempt General/WKT Geospatial Dictionary fallback
    final genericGeoref = _parseGenericGeoPdf(rawText, pageIndex, pageWidth, pageHeight, selectedBox);
    if (genericGeoref != null) {
      return genericGeoref;
    }

    // No valid georegistration found
    throw const FormatException(
      'File PDF tidak memiliki informasi georeferensi yang kompatibel dengan GeoTrack.',
    );
  }

  /// Inspects the PDF and returns all georeferenced page indices & georeference info.
  static List<GeoPdfGeoreference> inspectAllPages(Uint8List bytes) {
    final rawText = latin1.decode(bytes, allowInvalid: true);
    final pageBoxes = _extractPageBoxes(rawText, bytes);
    final results = <GeoPdfGeoreference>[];

    final count = pageBoxes.isNotEmpty ? pageBoxes.length : 1;
    for (int i = 0; i < count; i++) {
      try {
        final box = i < pageBoxes.length ? pageBoxes[i] : [0.0, 0.0, 612.0, 792.0];
        final w = (box[2] - box[0]).abs();
        final h = (box[3] - box[1]).abs();

        final iso = _parseIso32000(rawText, i, w, h, box);
        if (iso != null) {
          results.add(iso);
          continue;
        }

        final ogc = _parseOgcTerraGo(rawText, i, w, h, box);
        if (ogc != null) {
          results.add(ogc);
          continue;
        }

        final gen = _parseGenericGeoPdf(rawText, i, w, h, box);
        if (gen != null) {
          results.add(gen);
        }
      } catch (_) {}
    }

    return results;
  }

  // ==================== ISO 32000 PARSER ====================

  static GeoPdfGeoreference? _parseIso32000(
    String text,
    int pageIndex,
    double width,
    double height,
    List<double> mediaBox,
  ) {
    // Check if ISO 32000 Viewport & Measure GEO exist
    if (!text.contains('/VP') && !text.contains('/Measure') && !text.contains('/GPTS')) {
      return null;
    }

    // 1. Extract GPTS (Ground Points) [lat1 lon1 lat2 lon2 ...] or [e1 n1 e2 n2 ...]
    final gptsMatch = RegExp(r'/GPTS\s*\[([^\]]+)\]').firstMatch(text);
    if (gptsMatch == null) return null;
    final gptsNums = _extractNumbers(gptsMatch.group(1)!);
    if (gptsNums.length < 4) return null;

    // 2. Extract LPTS (Local Points) [x1 y1 x2 y2 ...] (normalized 0..1 or points)
    final lptsMatch = RegExp(r'/LPTS\s*\[([^\]]+)\]').firstMatch(text) ??
        RegExp(r'/Bounds\s*\[([^\]]+)\]').firstMatch(text);
    final lptsNums = lptsMatch != null ? _extractNumbers(lptsMatch.group(1)!) : <double>[];

    // 3. Extract CRS / GCS / WKT / EPSG
    var crsStr = 'EPSG:4326';
    final epsgMatch = RegExp(r'/EPSG\s*(\d+)').firstMatch(text);
    final gcsMatch = RegExp(r'/GCS\s*<<([^>]+)>>').firstMatch(text);
    final wktMatch = RegExp(r'/WKT\s*\(([^)]+)\)').firstMatch(text);

    if (epsgMatch != null) {
      crsStr = 'EPSG:${epsgMatch.group(1)}';
    } else if (wktMatch != null) {
      crsStr = wktMatch.group(1)!;
    } else if (gcsMatch != null) {
      crsStr = gcsMatch.group(1)!;
    }

    // ISO GPTS values are geographic, even if GCS contains projected WKT.
    // ArcMap exports latitude/longitude GPTS with a UTM GCS, so applying the
    // projection again would place the page near (0, 0).
    final gptsAreGeographic = List.generate(gptsNums.length ~/ 2, (i) => i * 2)
        .every((i) {
          final a = gptsNums[i];
          final b = gptsNums[i + 1];
          return (a.abs() <= 90 && b.abs() <= 180) ||
              (b.abs() <= 90 && a.abs() <= 180);
        });

    // 4. Convert GPTS to WGS84 LatLngs
    final gpts = <LatLng>[];
    for (int i = 0; i + 1 < gptsNums.length; i += 2) {
      final p1 = gptsNums[i];
      final p2 = gptsNums[i + 1];
      try {
        final latLng = CoordinateSystems.toWgs84LatLng(
          x: p1, y: p2, crs: gptsAreGeographic ? 'EPSG:4326' : crsStr,
        );
        gpts.add(latLng);
      } catch (e) {
        // If CRS parsing failed, try reversed or throw
        debugPrint('[GeoPdfParser] ISO 32000 point transform warning: $e');
      }
    }

    if (gpts.isEmpty) {
      throw FormatException('CRS GeoPDF tidak didukung oleh GeoTrack: $crsStr');
    }

    // 5. Convert LPTS to Offsets
    final lpts = <Offset>[];
    for (int i = 0; i + 1 < lptsNums.length; i += 2) {
      var lx = lptsNums[i];
      var ly = lptsNums[i + 1];
      // If normalized (0..1), scale by page dimensions
      if (lx <= 1.0 && ly <= 1.0 && width > 1.0) {
        lx *= width;
        ly *= height;
      }
      lpts.add(Offset(lx, ly));
    }

    // 6. Compute geographic bounding box from GPTS
    final lats = gpts.map((p) => p.latitude).toList();
    final lons = gpts.map((p) => p.longitude).toList();
    final bounds = LatLngBounds(
      LatLng(lats.reduce((a, b) => a < b ? a : b), lons.reduce((a, b) => a < b ? a : b)),
      LatLng(lats.reduce((a, b) => a > b ? a : b), lons.reduce((a, b) => a > b ? a : b)),
    );

    return GeoPdfGeoreference(
      pageIndex: pageIndex,
      pageWidth: width,
      pageHeight: height,
      mediaBox: mediaBox,
      crs: crsStr,
      sourceEncoding: GeoPdfEncoding.iso32000,
      bounds: bounds,
      lpts: lpts,
      gpts: gpts,
      units: crsStr.toUpperCase().contains('UTM') ? 'Meters' : 'Degrees',
      isValid: true,
    );
  }

  // ==================== OGC / TERRAGO PARSER ====================

  static GeoPdfGeoreference? _parseOgcTerraGo(
    String text,
    int pageIndex,
    double width,
    double height,
    List<double> mediaBox,
  ) {
    if (!text.contains('/LGIDict') &&
        !text.contains('/GeoRegister') &&
        !text.contains('/DefGeoRegistration') &&
        !text.contains('/Projection')) {
      return null;
    }

    // 1. Extract Registration array [x1 y1 lon1 lat1 x2 y2 lon2 lat2 ...]
    final regMatch = RegExp(r'/Registration\s*\[([^\]]+)\]').firstMatch(text) ??
        RegExp(r'/GeoRegister\s*<<[^>]*?/Registration\s*\[([^\]]+)\]', dotAll: true).firstMatch(text);

    // 2. Extract Projection dictionary / UTM info
    var crsStr = 'WGS84';
    final utmMatch = RegExp(r'/ProjectionType\s*\(UTM\)[^>]*?/Zone\s*(\d+)', dotAll: true).firstMatch(text) ??
        RegExp(r'/Zone\s*(\d+)[^>]*?/ProjectionType\s*\(UTM\)', dotAll: true).firstMatch(text) ??
        RegExp(r'/Zone\s*(\d+)', dotAll: true).firstMatch(text);

    final hemisphereMatch = RegExp(r'/Hemisphere\s*\(([NSns])\)').firstMatch(text);
    final isNorth = hemisphereMatch == null || hemisphereMatch.group(1)!.toUpperCase() == 'N';

    if (utmMatch != null) {
      final z = utmMatch.group(1)!;
      crsStr = 'UTM Zone $z${isNorth ? "N" : "S"}';
    } else {
      final epsgMatch = RegExp(r'/EPSG\s*(\d+)').firstMatch(text);
      if (epsgMatch != null) {
        crsStr = 'EPSG:${epsgMatch.group(1)}';
      }
    }

    final gpts = <LatLng>[];
    final lpts = <Offset>[];

    if (regMatch != null) {
      final regNums = _extractNumbers(regMatch.group(1)!);
      // Typically groups of 4: [x, y, lon/east, lat/north] or [x, y, lat, lon]
      if (regNums.length >= 4) {
        final step = regNums.length % 4 == 0 ? 4 : 2;
        if (step == 4) {
          for (int i = 0; i + 3 < regNums.length; i += 4) {
            final px = regNums[i];
            final py = regNums[i + 1];
            final g1 = regNums[i + 2];
            final g2 = regNums[i + 3];

            lpts.add(Offset(px, py));
            final latLng = CoordinateSystems.toWgs84LatLng(x: g1, y: g2, crs: crsStr);
            gpts.add(latLng);
          }
        } else {
          for (int i = 0; i + 1 < regNums.length; i += 2) {
            final g1 = regNums[i];
            final g2 = regNums[i + 1];
            final latLng = CoordinateSystems.toWgs84LatLng(x: g1, y: g2, crs: crsStr);
            gpts.add(latLng);
          }
        }
      }
    }

    // Check for Neatline [x1 y1 x2 y2 ...]
    final neatline = <LatLng>[];
    final neatlineMatch = RegExp(r'/Neatline\s*\[([^\]]+)\]').firstMatch(text);
    if (neatlineMatch != null) {
      final nNums = _extractNumbers(neatlineMatch.group(1)!);
      for (int i = 0; i + 1 < nNums.length; i += 2) {
        try {
          final p = CoordinateSystems.toWgs84LatLng(x: nNums[i], y: nNums[i + 1], crs: crsStr);
          neatline.add(p);
        } catch (_) {}
      }
    }

    // Check MapBounds if available [minLon minLat maxLon maxLat] or [minX minY maxX maxY]
    final mapBoundsMatch = RegExp(r'/MapBounds\s*\[([^\]]+)\]').firstMatch(text);
    if (mapBoundsMatch != null && gpts.isEmpty) {
      final bNums = _extractNumbers(mapBoundsMatch.group(1)!);
      if (bNums.length >= 4) {
        final p1 = CoordinateSystems.toWgs84LatLng(x: bNums[0], y: bNums[1], crs: crsStr);
        final p2 = CoordinateSystems.toWgs84LatLng(x: bNums[2], y: bNums[3], crs: crsStr);
        gpts.add(p1);
        gpts.add(p2);
      }
    }

    if (gpts.isEmpty) return null;

    final lats = gpts.map((p) => p.latitude).toList();
    final lons = gpts.map((p) => p.longitude).toList();
    final bounds = LatLngBounds(
      LatLng(lats.reduce((a, b) => a < b ? a : b), lons.reduce((a, b) => a < b ? a : b)),
      LatLng(lats.reduce((a, b) => a > b ? a : b), lons.reduce((a, b) => a > b ? a : b)),
    );

    return GeoPdfGeoreference(
      pageIndex: pageIndex,
      pageWidth: width,
      pageHeight: height,
      mediaBox: mediaBox,
      crs: crsStr,
      sourceEncoding: GeoPdfEncoding.ogcTerraGo,
      bounds: bounds,
      lpts: lpts,
      gpts: gpts,
      neatline: neatline.isNotEmpty ? neatline : null,
      units: crsStr.contains('UTM') ? 'Meters' : 'Degrees',
      isValid: true,
    );
  }

  // ==================== GENERIC GEOPDF PARSER ====================

  static GeoPdfGeoreference? _parseGenericGeoPdf(
    String text,
    int pageIndex,
    double width,
    double height,
    List<double> mediaBox,
  ) {
    // Check for explicit BBox/Bounds with geographic coordinates
    final geoBboxMatch = RegExp(r'/GeoBBox\s*\[([^\]]+)\]').firstMatch(text) ??
        RegExp(r'/GeoBounds\s*\[([^\]]+)\]').firstMatch(text);

    if (geoBboxMatch != null) {
      final nums = _extractNumbers(geoBboxMatch.group(1)!);
      if (nums.length >= 4) {
        final crs = text.contains('UTM') ? 'UTM' : 'EPSG:4326';
        final p1 = CoordinateSystems.toWgs84LatLng(x: nums[0], y: nums[1], crs: crs);
        final p2 = CoordinateSystems.toWgs84LatLng(x: nums[2], y: nums[3], crs: crs);
        final bounds = LatLngBounds(
          LatLng(math.min(p1.latitude, p2.latitude), math.min(p1.longitude, p2.longitude)),
          LatLng(math.max(p1.latitude, p2.latitude), math.max(p1.longitude, p2.longitude)),
        );

        return GeoPdfGeoreference(
          pageIndex: pageIndex,
          pageWidth: width,
          pageHeight: height,
          mediaBox: mediaBox,
          crs: crs,
          sourceEncoding: GeoPdfEncoding.unknown,
          bounds: bounds,
          lpts: const [],
          gpts: [p1, p2],
          units: 'Degrees',
          isValid: true,
        );
      }
    }

    return null;
  }

  // ==================== HELPER METHODS ====================

  static List<List<double>> _extractPageBoxes(String text, Uint8List bytes) {
    final boxes = <List<double>>[];
    final matches = RegExp(r'/MediaBox\s*\[([^\]]+)\]').allMatches(text);
    for (final m in matches) {
      final nums = _extractNumbers(m.group(1)!);
      if (nums.length >= 4) {
        boxes.add(nums.sublist(0, 4));
      }
    }
    if (boxes.isEmpty) {
      // Default letter size in points
      boxes.add([0.0, 0.0, 612.0, 792.0]);
    }
    return boxes;
  }

  static List<double> _extractNumbers(String str) {
    final matches = RegExp(r'[-+]?[0-9]*\.?[0-9]+(?:[eE][-+]?[0-9]+)?').allMatches(str);
    final list = <double>[];
    for (final m in matches) {
      final val = double.tryParse(m.group(0)!);
      if (val != null) list.add(val);
    }
    return list;
  }
}
