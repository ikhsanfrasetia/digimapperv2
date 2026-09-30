import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:xml/xml.dart';
import '../models/map_vector_features.dart';
import '../../../gis/domain/services/geojson_service.dart';

class VectorImportService {
  /// Universal vector file import & parsing method.
  static Future<MapVectorFeatures> importVectorFile(String path, {String? fileType}) async {
    final file = File(path);
    if (!file.existsSync()) {
      throw const FileSystemException('Source file layer tidak ditemukan');
    }

    final ext = (fileType != null && fileType.isNotEmpty
            ? fileType.toLowerCase()
            : path.split('.').last.toLowerCase())
        .replaceAll('.', '');

    if (ext == 'kml') {
      return await importKml(path);
    } else if (ext == 'kmz') {
      return await importKmz(path);
    } else if (ext == 'geojson' || ext == 'json') {
      return await importGeoJson(path);
    } else if (ext == 'zip' || ext == 'shp') {
      return await importShapefileZip(path);
    } else {
      throw FormatException('Format belum didukung: .$ext');
    }
  }

  /// Imports and parses a .kml file from disk.
  static Future<MapVectorFeatures> importKml(String path) async {
    final file = File(path);
    if (!file.existsSync()) {
      throw const FileSystemException('Source file layer tidak ditemukan');
    }
    try {
      final content = await file.readAsString();
      return parseKmlContent(content);
    } on XmlException {
      throw const FormatException('File KML tidak valid');
    } catch (e) {
      if (e is FormatException || e is FileSystemException) rethrow;
      throw FormatException('File KML tidak valid: $e');
    }
  }

  /// Imports and parses a .kmz archive from disk (extracts all KML files inside).
  static Future<MapVectorFeatures> importKmz(String path) async {
    final file = File(path);
    if (!file.existsSync()) {
      throw const FileSystemException('Source file layer tidak ditemukan');
    }

    final List<int> bytes;
    final Archive archive;
    try {
      bytes = await file.readAsBytes();
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw FormatException('File KMZ tidak valid atau rusak: $e');
    }

    final markers = <Marker>[];
    final polylines = <Polyline>[];
    final polygons = <Polygon>[];
    final labels = <Marker>[];
    final polygonItems = <MapVectorPolygon>[];

    bool foundAnyKml = false;

    for (final file in archive) {
      if (file.isFile && file.name.toLowerCase().endsWith('.kml')) {
        foundAnyKml = true;
        try {
          final content = utf8.decode(file.content as List<int>, allowMalformed: true);
          final parsed = parseKmlContent(content);
          markers.addAll(parsed.markers);
          polylines.addAll(parsed.polylines);
          polygons.addAll(parsed.polygons);
          labels.addAll(parsed.labels);
          polygonItems.addAll(parsed.polygonItems);
        } catch (e) {
          debugPrint('[VectorImportService] Error parsing KML inside KMZ (${file.name}): $e');
        }
      }
    }

    if (!foundAnyKml) {
      throw const FormatException('File KMZ tidak memiliki KML');
    }

    return MapVectorFeatures(
      markers: markers,
      polylines: polylines,
      polygons: polygons,
      labels: labels,
      polygonItems: polygonItems,
    );
  }

  /// Imports and parses a .geojson file.
  static Future<MapVectorFeatures> importGeoJson(String path) async {
    final file = File(path);
    if (!file.existsSync()) {
      throw const FileSystemException('Source file layer tidak ditemukan');
    }
    try {
      final content = await file.readAsString();
      return parseGeoJsonContent(content);
    } catch (e) {
      if (e is FormatException) rethrow;
      throw FormatException('GeoJSON tidak valid: $e');
    }
  }

  /// Parses GeoJSON string content.
  static MapVectorFeatures parseGeoJsonContent(String content) {
    final result = GeoJsonService.parseGeoJson(content);
    return MapVectorFeatures(
      markers: result.markers,
      polylines: result.polylines,
      polygons: result.polygons,
      labels: result.labels,
      polygonItems: result.polygonItems,
    );
  }

  /// Extracts Shapefile zip package.
  static Future<MapVectorFeatures> importShapefileZip(String path) async {
    final bytes = await File(path).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    final tempDir = await Directory.systemTemp.createTemp('geotrack_shp');
    String? shpPath;

    for (final file in archive) {
      if (file.isFile) {
        final outFile = File('${tempDir.path}/${file.name}');
        await outFile.create(recursive: true);
        await outFile.writeAsBytes(file.content as List<int>);
        if (file.name.endsWith('.shp')) shpPath = outFile.path;
      }
    }

    if (shpPath == null) throw Exception('No .shp file found in ZIP');

    return const MapVectorFeatures.empty();
  }

  /// Comprehensive KML Content Parser supporting Points, LineStrings, Polygons, and MultiGeometry.
  @visibleForTesting
  static MapVectorFeatures parseKmlContent(String content) {
    final document = XmlDocument.parse(content);
    final markers = <Marker>[];
    final polylines = <Polyline>[];
    final polygons = <Polygon>[];
    final labels = <Marker>[];
    final polygonItems = <MapVectorPolygon>[];

    // Build style map if any <Style id="..."> elements exist
    final styleMap = _parseStyles(document);

    final placemarks = document.findAllElements('Placemark');
    for (final placemark in placemarks) {
      final name = placemark.findElements('name').firstOrNull?.innerText.trim();
      final description = placemark.findElements('description').firstOrNull?.innerText.trim();
      final styleUrl = placemark.findElements('styleUrl').firstOrNull?.innerText.trim();
      final style = _resolveStyle(styleUrl, styleMap);

      // Extract extended properties if present
      final props = <String, dynamic>{};
      if (name != null && name.isNotEmpty) props['name'] = name;
      if (description != null && description.isNotEmpty) props['description'] = description;

      final extData = placemark.findElements('ExtendedData').firstOrNull;
      if (extData != null) {
        // 1. <Data name="KEY"><value>VAL</value></Data>
        for (final d in extData.findElements('Data')) {
          final k = d.getAttribute('name');
          final val = d.findElements('value').firstOrNull?.innerText.trim() ??
              d.findElements('Value').firstOrNull?.innerText.trim() ??
              d.innerText.trim();
          if (k != null && val.isNotEmpty) props[k] = val;
        }

        // 2. <SchemaData><SimpleData name="KEY">VAL</SimpleData></SchemaData>
        for (final schemaData in extData.findElements('SchemaData')) {
          for (final sd in schemaData.findElements('SimpleData')) {
            final k = sd.getAttribute('name');
            final val = sd.innerText.trim();
            if (k != null && val.isNotEmpty) props[k] = val;
          }
        }

        // 3. Fallback: <SimpleData name="KEY">VAL</SimpleData> directly under ExtendedData
        for (final sd in extData.findElements('SimpleData')) {
          final k = sd.getAttribute('name');
          final val = sd.innerText.trim();
          if (k != null && val.isNotEmpty && !props.containsKey(k)) props[k] = val;
        }
      }

      final blockLabel = GeoJsonService.extractBlockLabel(props) ??
          (name != null && name.isNotEmpty && name != '-' ? name : null);

      // 1. Process Points (both direct and inside MultiGeometry)
      final pointElements = placemark.findAllElements('Point');
      for (final point in pointElements) {
        final coordsStr = point.findElements('coordinates').firstOrNull?.innerText.trim();
        if (coordsStr != null) {
          final pts = _parseCoordinates(coordsStr);
          for (final pt in pts) {
            markers.add(Marker(
              point: pt,
              width: 36,
              height: 36,
              child: Tooltip(
                message: name ?? 'Point',
                child: Container(
                  decoration: BoxDecoration(
                    color: style?.lineColor ?? Colors.redAccent,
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
          }
        }
      }

      // 2. Process LineStrings (both direct and inside MultiGeometry)
      final lineElements = placemark.findAllElements('LineString');
      for (final line in lineElements) {
        final coordsStr = line.findElements('coordinates').firstOrNull?.innerText.trim();
        if (coordsStr != null) {
          final points = _parseCoordinates(coordsStr);
          if (points.length >= 2) {
            polylines.add(Polyline(
              points: points,
              color: style?.lineColor ?? const Color(0xFFE53935),
              strokeWidth: style?.lineWidth ?? 3.0,
            ));
          }
        }
      }

      // 3. Process Polygons (both direct and inside MultiGeometry)
      final polygonElements = placemark.findAllElements('Polygon');
      for (final poly in polygonElements) {
        // Outer boundary ring
        final outerCoordsStr = poly
            .findElements('outerBoundaryIs')
            .firstOrNull
            ?.findElements('LinearRing')
            .firstOrNull
            ?.findElements('coordinates')
            .firstOrNull
            ?.innerText
            .trim();

        // Fallback: search for LinearRing directly under Polygon if outerBoundaryIs omitted
        final ringStr = outerCoordsStr ??
            poly
                .findElements('LinearRing')
                .firstOrNull
                ?.findElements('coordinates')
                .firstOrNull
                ?.innerText
                .trim();

        if (ringStr != null) {
          final outerPoints = _parseCoordinates(ringStr);
          if (outerPoints.length >= 3) {
            // Check for hole points (innerBoundaryIs)
            final holePointsList = <List<LatLng>>[];
            final innerBoundaries = poly.findElements('innerBoundaryIs');
            for (final inner in innerBoundaries) {
              final innerCoordsStr = inner
                  .findElements('LinearRing')
                  .firstOrNull
                  ?.findElements('coordinates')
                  .firstOrNull
                  ?.innerText
                  .trim();
              if (innerCoordsStr != null) {
                final holePts = _parseCoordinates(innerCoordsStr);
                if (holePts.length >= 3) {
                  holePointsList.add(holePts);
                }
              }
            }

            final fillColor = style?.polyFillColor ?? const Color(0x3300BCD4);
            final strokeColor = style?.lineColor ?? const Color(0xFF00BCD4);
            final strokeWidth = style?.lineWidth ?? 2.5;

            final flutterPoly = Polygon(
              points: outerPoints,
              holePointsList: holePointsList.isNotEmpty ? holePointsList : null,
              color: fillColor,
              borderColor: strokeColor,
              borderStrokeWidth: strokeWidth,
            );
            polygons.add(flutterPoly);

            final centroid = GeoJsonService.computeCentroid(outerPoints);
            polygonItems.add(MapVectorPolygon(
              polygon: flutterPoly,
              centroid: centroid,
              label: blockLabel,
              properties: props,
              sourceFillColor: fillColor,
              sourceBorderColor: strokeColor,
              sourceBorderWidth: strokeWidth,
            ));

            if (blockLabel != null && blockLabel.isNotEmpty && blockLabel != '-') {
              labels.add(
                Marker(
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
                ),
              );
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
  }

  static List<LatLng> _parseCoordinates(String coordsStr) {
    final points = <LatLng>[];
    final coordStrings = coordsStr.split(RegExp(r'\s+'));
    for (final s in coordStrings) {
      final trimmed = s.trim();
      if (trimmed.isEmpty) continue;
      final parts = trimmed.split(',');
      if (parts.length >= 2) {
        final lng = double.tryParse(parts[0]);
        final lat = double.tryParse(parts[1]);
        if (lat != null && lng != null) {
          points.add(LatLng(lat, lng));
        }
      }
    }
    return points;
  }

  static Map<String, _KmlStyle> _parseStyles(XmlDocument doc) {
    final map = <String, _KmlStyle>{};
    final styles = doc.findAllElements('Style');
    for (final style in styles) {
      final id = style.getAttribute('id');
      if (id == null) continue;

      Color? lineCol;
      double? lineW;
      Color? polyFill;

      final lineStyle = style.findElements('LineStyle').firstOrNull;
      if (lineStyle != null) {
        final colStr = lineStyle.findElements('color').firstOrNull?.innerText.trim();
        if (colStr != null) lineCol = _parseKmlColor(colStr);
        final wStr = lineStyle.findElements('width').firstOrNull?.innerText.trim();
        if (wStr != null) lineW = double.tryParse(wStr);
      }

      final polyStyle = style.findElements('PolyStyle').firstOrNull;
      if (polyStyle != null) {
        final colStr = polyStyle.findElements('color').firstOrNull?.innerText.trim();
        if (colStr != null) polyFill = _parseKmlColor(colStr);
      }

      map['#$id'] = _KmlStyle(
        lineColor: lineCol,
        lineWidth: lineW,
        polyFillColor: polyFill,
      );
      map[id] = map['#$id']!;
    }
    return map;
  }

  static _KmlStyle? _resolveStyle(String? styleUrl, Map<String, _KmlStyle> map) {
    if (styleUrl == null) return null;
    return map[styleUrl] ?? map[styleUrl.replaceAll('#', '')];
  }

  /// Parses KML hex color format aabbggrr into Flutter Color (0xaarrggbb)
  static Color? _parseKmlColor(String kmlHex) {
    try {
      final clean = kmlHex.replaceAll('#', '').trim();
      if (clean.length == 8) {
        final a = clean.substring(0, 2);
        final b = clean.substring(2, 4);
        final g = clean.substring(4, 6);
        final r = clean.substring(6, 8);
        return Color(int.parse('$a$r$g$b', radix: 16));
      } else if (clean.length == 6) {
        final r = clean.substring(0, 2);
        final g = clean.substring(2, 4);
        final b = clean.substring(4, 6);
        return Color(int.parse('FF$r$g$b', radix: 16));
      }
    } catch (_) {}
    return null;
  }
}

class _KmlStyle {
  final Color? lineColor;
  final double? lineWidth;
  final Color? polyFillColor;

  const _KmlStyle({
    this.lineColor,
    this.lineWidth,
    this.polyFillColor,
  });
}
