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
    if (!text.contains('/GPTS')) return null;

    // 1. Find the map viewport(s): a /VP entry has a /BBox (the map frame on the
    //    page, in PDF points) and a /Measure with GPTS/LPTS. LPTS are relative
    //    to that BBox, NOT to the whole page. Using the page instead is what put
    //    the map in the wrong place when the PDF has a title/legend margin.
    final viewports = _findIsoViewports(text);
    _IsoViewport? vp;
    for (final v in viewports) {
      if (vp == null || v.area > vp.area) vp = v;
    }

    final measureText = vp?.measure ?? text;
    final gptsMatch = RegExp(r'/GPTS\s*\[([^\]]+)\]').firstMatch(measureText);
    if (gptsMatch == null) return null;
    final gptsNums = _extractNumbers(gptsMatch.group(1)!);
    if (gptsNums.length < 4) return null;

    // 2. LPTS (unit square of the viewport BBox). Default per ISO 32000 is the
    //    unit square corners when absent.
    final lptsMatch = RegExp(r'/LPTS\s*\[([^\]]+)\]').firstMatch(measureText) ??
        RegExp(r'/Bounds\s*\[([^\]]+)\]').firstMatch(measureText);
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

    // ISO GPTS values are geographic (latitude, longitude pairs), even if GCS
    // contains a projected WKT. ArcMap exports lat/lon GPTS with a UTM GCS, so
    // applying the projection again would place the page near (0, 0).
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
        if (gptsAreGeographic) {
          // ISO 32000: latitude first, longitude second.
          gpts.add(p1.abs() <= 90 ? LatLng(p1, p2) : LatLng(p2, p1));
        } else {
          gpts.add(CoordinateSystems.toWgs84LatLng(x: p1, y: p2, crs: crsStr));
        }
      } catch (e) {
        debugPrint('[GeoPdfParser] ISO 32000 point transform warning: $e');
      }
    }

    if (gpts.isEmpty) {
      throw FormatException('CRS GeoPDF tidak didukung oleh GeoTrack: $crsStr');
    }

    // 5. LPTS -> PDF page points (origin bottom-left, y up) inside the viewport.
    final bbox = vp?.bbox ?? [mediaBox[0], mediaBox[1], mediaBox[2], mediaBox[3]];
    final bx0 = math.min(bbox[0], bbox[2]), bx1 = math.max(bbox[0], bbox[2]);
    final by0 = math.min(bbox[1], bbox[3]), by1 = math.max(bbox[1], bbox[3]);
    final lpts = <Offset>[];
    for (int i = 0; i + 1 < lptsNums.length; i += 2) {
      lpts.add(Offset(
        bx0 + lptsNums[i] * (bx1 - bx0),
        by0 + lptsNums[i + 1] * (by1 - by0),
      ));
    }

    // 6. Where do the corners of the rendered page image land on the earth?
    final corners = lpts.length == gpts.length
        ? _pageCornersFromControlPoints(lpts, gpts, mediaBox)
        : null;

    final bounds = _boundsOf(corners ?? gpts);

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
      pageCorners: corners,
      units: crsStr.toUpperCase().contains('UTM') ? 'Meters' : 'Degrees',
      isValid: true,
    );
  }

  /// Finds every ISO 32000 viewport (dictionary with /BBox and /Measure).
  static List<_IsoViewport> _findIsoViewports(String text) {
    final result = <_IsoViewport>[];
    final seen = <int>{};
    for (final m in RegExp(r'/Measure\s*(?:(\d+)\s+(\d+)\s+R|<<)').allMatches(text)) {
      final dictStart = _enclosingDictStart(text, m.start);
      if (dictStart == null || !seen.add(dictStart)) continue;
      final dict = _dictAt(text, dictStart);
      if (dict == null) continue;
      final bboxMatch = RegExp(r'/BBox\s*\[([^\]]+)\]').firstMatch(dict);
      if (bboxMatch == null) continue;
      final bbox = _extractNumbers(bboxMatch.group(1)!);
      if (bbox.length < 4) continue;

      String? measure;
      if (m.group(1) != null) {
        final objMatch = RegExp('(?:^|[^0-9])${m.group(1)}\\s+${m.group(2)}\\s+obj')
            .firstMatch(text);
        if (objMatch != null) {
          final open = text.indexOf('<<', objMatch.end);
          if (open >= 0) measure = _dictAt(text, open);
        }
      } else {
        measure = _dictAt(text, m.end - 2);
      }
      if (measure == null || !measure.contains('/GPTS')) continue;
      result.add(_IsoViewport(bbox.sublist(0, 4), measure));
    }
    return result;
  }

  /// Index of the `<<` that opens the dictionary containing [pos].
  static int? _enclosingDictStart(String text, int pos) {
    var depth = 0;
    for (var i = pos - 1; i > 0 && pos - i < 20000; i--) {
      if (text.codeUnitAt(i) == 0x3E && text.codeUnitAt(i - 1) == 0x3E) {
        depth++;
        i--;
      } else if (text.codeUnitAt(i) == 0x3C && text.codeUnitAt(i - 1) == 0x3C) {
        if (depth == 0) return i - 1;
        depth--;
        i--;
      }
    }
    return null;
  }

  /// The balanced `<< ... >>` dictionary text starting at [start].
  static String? _dictAt(String text, int start) {
    var depth = 0;
    for (var i = start; i + 1 < text.length && i - start < 200000; i++) {
      if (text.codeUnitAt(i) == 0x3C && text.codeUnitAt(i + 1) == 0x3C) {
        depth++;
        i++;
      } else if (text.codeUnitAt(i) == 0x3E && text.codeUnitAt(i + 1) == 0x3E) {
        depth--;
        i++;
        if (depth == 0) return text.substring(start, i + 1);
      }
    }
    return null;
  }

  static LatLngBounds _boundsOf(List<LatLng> pts) {
    final lats = pts.map((p) => p.latitude).toList();
    final lons = pts.map((p) => p.longitude).toList();
    return LatLngBounds(
      LatLng(lats.reduce(math.min), lons.reduce(math.min)),
      LatLng(lats.reduce(math.max), lons.reduce(math.max)),
    );
  }

  /// Fits page point -> Web Mercator affine through the control points and
  /// returns the WGS84 position of the page image corners
  /// [topLeft, topRight, bottomRight, bottomLeft].
  ///
  /// Web Mercator is the projection the map is drawn in, so an affine image
  /// placement there matches the base map exactly (for map-sized areas).
  static List<LatLng>? _pageCornersFromControlPoints(
    List<Offset> pagePts,
    List<LatLng> groundPts,
    List<double> pageBox,
  ) {
    if (pagePts.length < 3 || pagePts.length != groundPts.length) return null;
    final xs = <double>[], ys = <double>[];
    for (final g in groundPts) {
      final m = CoordinateSystems.latLngToEpsg3857(g);
      xs.add(m.easting);
      ys.add(m.northing);
    }
    final cx = _fitAffine(pagePts, xs);
    final cy = _fitAffine(pagePts, ys);
    if (cx == null || cy == null) return null;
    return _cornersFromAffine(pageBox, (x, y) {
      return CoordinateSystems.epsg3857ToLatLng(
        cx[0] * x + cx[1] * y + cx[2],
        cy[0] * x + cy[1] * y + cy[2],
      );
    });
  }

  static List<LatLng> _cornersFromAffine(
    List<double> pageBox,
    LatLng Function(double x, double y) toLatLng,
  ) {
    final x0 = math.min(pageBox[0], pageBox[2]), x1 = math.max(pageBox[0], pageBox[2]);
    final y0 = math.min(pageBox[1], pageBox[3]), y1 = math.max(pageBox[1], pageBox[3]);
    // PDF y grows upwards, so the image's top edge is y1.
    return [toLatLng(x0, y1), toLatLng(x1, y1), toLatLng(x1, y0), toLatLng(x0, y0)];
  }

  /// Least-squares fit of v = a*x + b*y + c. Returns [a, b, c].
  static List<double>? _fitAffine(List<Offset> pts, List<double> v) {
    // Normal equations (3x3).
    var sxx = 0.0, sxy = 0.0, sx = 0.0, syy = 0.0, sy = 0.0, n = 0.0;
    var sxv = 0.0, syv = 0.0, sv = 0.0;
    for (var i = 0; i < pts.length; i++) {
      final x = pts[i].dx, y = pts[i].dy;
      sxx += x * x; sxy += x * y; sx += x;
      syy += y * y; sy += y; n += 1;
      sxv += x * v[i]; syv += y * v[i]; sv += v[i];
    }
    final m = [
      [sxx, sxy, sx, sxv],
      [sxy, syy, sy, syv],
      [sx, sy, n, sv],
    ];
    // Gaussian elimination with partial pivoting.
    for (var c = 0; c < 3; c++) {
      var p = c;
      for (var r = c + 1; r < 3; r++) {
        if (m[r][c].abs() > m[p][c].abs()) p = r;
      }
      if (m[p][c].abs() < 1e-12) return null;
      final tmp = m[c]; m[c] = m[p]; m[p] = tmp;
      for (var r = 0; r < 3; r++) {
        if (r == c) continue;
        final k = m[r][c] / m[c][c];
        for (var k2 = c; k2 < 4; k2++) {
          m[r][k2] -= k * m[c][k2];
        }
      }
    }
    return [m[0][3] / m[0][0], m[1][3] / m[1][1], m[2][3] / m[2][2]];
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

    // /CTM [a b c d e f] maps page points to projected ground coordinates:
    // X = a*x + c*y + e, Y = b*x + d*y + f (OGC best practice, GDAL, TerraGo).
    final ctmMatch = RegExp(r'/CTM\s*\[([^\]]+)\]').firstMatch(text);
    final ctm = ctmMatch != null ? _extractNumbers(ctmMatch.group(1)!) : const <double>[];
    LatLng? ctmToLatLng(double x, double y) {
      if (ctm.length < 6) return null;
      try {
        return CoordinateSystems.toWgs84LatLng(
          x: ctm[0] * x + ctm[2] * y + ctm[4],
          y: ctm[1] * x + ctm[3] * y + ctm[5],
          crs: crsStr,
        );
      } catch (_) {
        return null;
      }
    }

    // Neatline [x1 y1 x2 y2 ...] is in page points.
    final neatline = <LatLng>[];
    final neatlineMatch = RegExp(r'/Neatline\s*\[([^\]]+)\]').firstMatch(text);
    if (neatlineMatch != null && ctm.length >= 6) {
      final nNums = _extractNumbers(neatlineMatch.group(1)!);
      for (int i = 0; i + 1 < nNums.length; i += 2) {
        final p = ctmToLatLng(nNums[i], nNums[i + 1]);
        if (p != null) neatline.add(p);
      }
    }

    List<LatLng>? corners;
    if (ctm.length >= 6) {
      final c = _cornersFromAffine(mediaBox, (x, y) => ctmToLatLng(x, y) ?? const LatLng(0, 0));
      if (!c.any((p) => p.latitude == 0 && p.longitude == 0)) {
        corners = c;
        if (gpts.isEmpty) gpts.addAll(neatline.isNotEmpty ? neatline : c);
      }
    } else if (lpts.length >= 3 && lpts.length == gpts.length) {
      corners = _pageCornersFromControlPoints(lpts, gpts, mediaBox);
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

    final bounds = _boundsOf(corners ?? gpts);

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
      pageCorners: corners,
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
      var nums = _extractNumbers(m.group(1)!);
      // The page image is rendered from the CropBox when the page has one.
      final start = _enclosingDictStart(text, m.start);
      final dict = start != null ? _dictAt(text, start) : null;
      if (dict != null && !dict.contains('/Type /Pages') && !dict.contains('/Type/Pages')) {
        final crop = RegExp(r'/CropBox\s*\[([^\]]+)\]').firstMatch(dict);
        final cropNums = crop != null ? _extractNumbers(crop.group(1)!) : const <double>[];
        if (cropNums.length >= 4) nums = cropNums;
      }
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

class _IsoViewport {
  final List<double> bbox;
  final String measure;
  _IsoViewport(this.bbox, this.measure);
  double get area => ((bbox[2] - bbox[0]) * (bbox[3] - bbox[1])).abs();
}
