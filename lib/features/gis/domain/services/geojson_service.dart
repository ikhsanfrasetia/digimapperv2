import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../models/line_feature.dart';
import '../models/polygon_feature.dart';
import '../../../markers/domain/models/waypoint.dart';
import '../../../markers/domain/models/field_marking.dart';
import '../../../tracking/domain/models/track.dart';
import '../../../map/domain/models/map_vector_features.dart';

class GeoJsonImportResult {
  final List<Marker> markers;
  final List<Polyline> polylines;
  final List<Polygon> polygons;
  final List<Marker> labels;
  final List<MapVectorPolygon> polygonItems;
  final List<LineFeature> lineFeatures;
  final List<PolygonFeature> polygonFeatures;

  const GeoJsonImportResult({
    this.markers = const [],
    this.polylines = const [],
    this.polygons = const [],
    this.labels = const [],
    this.polygonItems = const [],
    this.lineFeatures = const [],
    this.polygonFeatures = const [],
  });
}

class GeoJsonService {
  /// Parses standard GeoJSON string into flutter_map visual features and structured GIS features
  static GeoJsonImportResult parseGeoJson(String geoJsonString) {
    final dynamic decoded = jsonDecode(geoJsonString);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid GeoJSON: Root must be a JSON object');
    }

    final markers = <Marker>[];
    final polylines = <Polyline>[];
    final polygons = <Polygon>[];
    final labels = <Marker>[];
    final polygonItems = <MapVectorPolygon>[];
    final lineFeatures = <LineFeature>[];
    final polygonFeatures = <PolygonFeature>[];

    final type = decoded['type'] as String?;

    if (type == 'FeatureCollection') {
      final features = decoded['features'] as List<dynamic>? ?? [];
      for (final f in features) {
        if (f is Map<String, dynamic>) {
          _processFeature(f, markers, polylines, polygons, labels, polygonItems, lineFeatures, polygonFeatures);
        }
      }
    } else if (type == 'Feature') {
      _processFeature(decoded, markers, polylines, polygons, labels, polygonItems, lineFeatures, polygonFeatures);
    } else if (type == 'GeometryCollection') {
      final geometries = decoded['geometries'] as List<dynamic>? ?? [];
      for (final g in geometries) {
        if (g is Map<String, dynamic>) {
          _processGeometry(g['type'] as String? ?? '', g['coordinates'], {}, markers, polylines, polygons, labels, polygonItems, lineFeatures, polygonFeatures);
        }
      }
    } else if (type != null) {
      // Direct geometry root
      _processGeometry(type, decoded['coordinates'], {}, markers, polylines, polygons, labels, polygonItems, lineFeatures, polygonFeatures);
    }

    return GeoJsonImportResult(
      markers: markers,
      polylines: polylines,
      polygons: polygons,
      labels: labels,
      polygonItems: polygonItems,
      lineFeatures: lineFeatures,
      polygonFeatures: polygonFeatures,
    );
  }

  static void _processFeature(
    Map<String, dynamic> feature,
    List<Marker> markers,
    List<Polyline> polylines,
    List<Polygon> polygons,
    List<Marker> labels,
    List<MapVectorPolygon> polygonItems,
    List<LineFeature> lineFeatures,
    List<PolygonFeature> polygonFeatures,
  ) {
    final geometry = feature['geometry'] as Map<String, dynamic>?;
    if (geometry == null) return;

    final type = geometry['type'] as String?;
    final coordinates = geometry['coordinates'];
    final properties = (feature['properties'] as Map<String, dynamic>?) ?? {};

    if (type == 'GeometryCollection') {
      final geometries = geometry['geometries'] as List<dynamic>? ?? [];
      for (final g in geometries) {
        if (g is Map<String, dynamic>) {
          _processGeometry(g['type'] as String? ?? '', g['coordinates'], properties, markers, polylines, polygons, labels, polygonItems, lineFeatures, polygonFeatures);
        }
      }
    } else if (type != null && coordinates != null) {
      _processGeometry(type, coordinates, properties, markers, polylines, polygons, labels, polygonItems, lineFeatures, polygonFeatures);
    }
  }

  static void _processGeometry(
    String type,
    dynamic coordinates,
    Map<String, dynamic> props,
    List<Marker> markers,
    List<Polyline> polylines,
    List<Polygon> polygons,
    List<Marker> labels,
    List<MapVectorPolygon> polygonItems,
    List<LineFeature> lineFeatures,
    List<PolygonFeature> polygonFeatures,
  ) {
    // Intelligent name resolution from common GIS properties
    final blockLabel = extractBlockLabel(props);
    final name = blockLabel ??
        props['name']?.toString() ??
        props['title']?.toString() ??
        props['BLOCK']?.toString() ??
        props['BLOCK_NAME']?.toString() ??
        props['ESTATE']?.toString() ??
        props['LABEL']?.toString() ??
        'Feature';
    final category = props['category']?.toString() ?? props['type']?.toString() ?? 'General';
    final description = props['description']?.toString() ?? props['note']?.toString();

    // Style parsing from properties
    final strokeColor = _parseColor(props['stroke'] ?? props['color'] ?? props['borderColor']) ?? Colors.blueAccent;
    final fillColor = _parseColor(props['fill'] ?? props['fillColor']) ?? Colors.green.withValues(alpha: 0.25);
    final strokeWidth = (props['stroke-width'] ?? props['strokeWidth'] as num?)?.toDouble() ?? 2.5;

    switch (type) {
      case 'Point':
        if (coordinates is List && coordinates.length >= 2) {
          final lon = (coordinates[0] as num).toDouble();
          final lat = (coordinates[1] as num).toDouble();
          final point = LatLng(lat, lon);
          final markerCol = _parseColor(props['marker-color'] ?? props['color']) ?? Colors.deepOrangeAccent;
          markers.add(
            Marker(
              point: point,
              width: 32,
              height: 32,
              child: Tooltip(
                message: '$name\n$category',
                child: Icon(Icons.location_on, color: markerCol, size: 28),
              ),
            ),
          );
        }
        break;

      case 'MultiPoint':
        if (coordinates is List) {
          for (final coord in coordinates) {
            if (coord is List && coord.length >= 2) {
              final lon = (coord[0] as num).toDouble();
              final lat = (coord[1] as num).toDouble();
              final markerCol = _parseColor(props['marker-color'] ?? props['color']) ?? Colors.deepOrangeAccent;
              markers.add(
                Marker(
                  point: LatLng(lat, lon),
                  width: 28,
                  height: 28,
                  child: Tooltip(
                    message: '$name\n$category',
                    child: Icon(Icons.location_on, color: markerCol, size: 24),
                  ),
                ),
              );
            }
          }
        }
        break;

      case 'LineString':
        if (coordinates is List) {
          final pts = _parseCoordList(coordinates);
          if (pts.length >= 2) {
            final line = LineFeature.fromPoints(
              name: name,
              category: category,
              description: description,
              points: pts,
            );
            lineFeatures.add(line);
            polylines.add(
              Polyline(
                points: pts,
                color: strokeColor,
                strokeWidth: strokeWidth,
              ),
            );
          }
        }
        break;

      case 'MultiLineString':
        if (coordinates is List) {
          for (final lineCoords in coordinates) {
            if (lineCoords is List) {
              final pts = _parseCoordList(lineCoords);
              if (pts.length >= 2) {
                lineFeatures.add(
                  LineFeature.fromPoints(
                    name: name,
                    category: category,
                    description: description,
                    points: pts,
                  ),
                );
                polylines.add(
                  Polyline(
                    points: pts,
                    color: strokeColor,
                    strokeWidth: strokeWidth,
                  ),
                );
              }
            }
          }
        }
        break;

      case 'Polygon':
        if (coordinates is List && coordinates.isNotEmpty) {
          final exteriorCoords = coordinates[0];
          if (exteriorCoords is List) {
            final pts = _parseCoordList(exteriorCoords);
            if (pts.length >= 3) {
              final holePointsList = <List<LatLng>>[];
              if (coordinates.length > 1) {
                for (int i = 1; i < coordinates.length; i++) {
                  final holeCoords = coordinates[i];
                  if (holeCoords is List) {
                    final holePts = _parseCoordList(holeCoords);
                    if (holePts.length >= 3) {
                      holePointsList.add(holePts);
                    }
                  }
                }
              }

              final poly = PolygonFeature.fromPoints(
                name: name,
                category: category,
                description: description,
                points: pts,
              );
              polygonFeatures.add(poly);

              final flutterPoly = Polygon(
                points: pts,
                holePointsList: holePointsList.isNotEmpty ? holePointsList : null,
                color: fillColor,
                borderColor: strokeColor != Colors.blueAccent ? strokeColor : Colors.greenAccent,
                borderStrokeWidth: strokeWidth,
              );
              polygons.add(flutterPoly);

              final centroid = computeCentroid(pts);
              polygonItems.add(MapVectorPolygon(
                polygon: flutterPoly,
                centroid: centroid,
                label: blockLabel,
                properties: props,
                sourceFillColor: fillColor,
                sourceBorderColor: strokeColor != Colors.blueAccent ? strokeColor : Colors.greenAccent,
                sourceBorderWidth: strokeWidth,
              ));

              if (blockLabel != null && blockLabel.isNotEmpty) {
                labels.add(_buildCentroidLabelMarker(centroid, blockLabel));
              }
            }
          }
        }
        break;

      case 'MultiPolygon':
        if (coordinates is List) {
          for (final polyCoords in coordinates) {
            if (polyCoords is List && polyCoords.isNotEmpty) {
              final exterior = polyCoords[0];
              if (exterior is List) {
                final pts = _parseCoordList(exterior);
                if (pts.length >= 3) {
                  final holePointsList = <List<LatLng>>[];
                  if (polyCoords.length > 1) {
                    for (int i = 1; i < polyCoords.length; i++) {
                      final holeCoords = polyCoords[i];
                      if (holeCoords is List) {
                        final holePts = _parseCoordList(holeCoords);
                        if (holePts.length >= 3) {
                          holePointsList.add(holePts);
                        }
                      }
                    }
                  }

                  polygonFeatures.add(
                    PolygonFeature.fromPoints(
                      name: name,
                      category: category,
                      description: description,
                      points: pts,
                    ),
                  );

                  final flutterPoly = Polygon(
                    points: pts,
                    holePointsList: holePointsList.isNotEmpty ? holePointsList : null,
                    color: fillColor,
                    borderColor: strokeColor != Colors.blueAccent ? strokeColor : Colors.greenAccent,
                    borderStrokeWidth: strokeWidth,
                  );
                  polygons.add(flutterPoly);

                  final centroid = computeCentroid(pts);
                  polygonItems.add(MapVectorPolygon(
                    polygon: flutterPoly,
                    centroid: centroid,
                    label: blockLabel,
                    properties: props,
                    sourceFillColor: fillColor,
                    sourceBorderColor: strokeColor != Colors.blueAccent ? strokeColor : Colors.greenAccent,
                    sourceBorderWidth: strokeWidth,
                  ));

                  if (blockLabel != null && blockLabel.isNotEmpty) {
                    labels.add(_buildCentroidLabelMarker(centroid, blockLabel));
                  }
                }
              }
            }
          }
        }
        break;
    }
  }

  /// Extracts the primary block identifier, giving priority to ID_BLOCKHA.
  /// Returns null if missing, empty, or placeholder like "-".
  static String? extractBlockLabel(Map<String, dynamic> props) {
    if (props.isEmpty) return null;

    final candidateKeys = [
      'ID_BLOCKHA',
      'id_blockha',
      'ID_BLOCK',
      'id_block',
      'NO_BLOCK',
      'no_block',
      'BLOCK',
      'block',
      'BLOK',
      'blok',
      'NAME',
      'name',
    ];

    for (final key in candidateKeys) {
      if (props.containsKey(key) && props[key] != null) {
        final val = props[key].toString().trim();
        if (val.isNotEmpty && val != '-' && val.toLowerCase() != 'null' && val.toLowerCase() != 'none') {
          return val;
        }
      }
    }

    // Fallback search case-insensitive for any key containing 'block' or 'blok'
    for (final entry in props.entries) {
      final k = entry.key.toUpperCase();
      if (k.contains('BLOCK') || k.contains('BLOK')) {
        final val = entry.value?.toString().trim();
        if (val != null && val.isNotEmpty && val != '-' && val.toLowerCase() != 'null') {
          return val;
        }
      }
    }

    return null;
  }

  /// Computes the arithmetic centroid (geometric center) of polygon vertices.
  static LatLng computeCentroid(List<LatLng> pts) {
    if (pts.isEmpty) return const LatLng(0, 0);
    if (pts.length == 1) return pts.first;

    // Discard closing duplicate point if present
    final isClosed = pts.length > 3 &&
        pts.first.latitude == pts.last.latitude &&
        pts.first.longitude == pts.last.longitude;
    final count = isClosed ? pts.length - 1 : pts.length;

    double sumLat = 0.0;
    double sumLng = 0.0;
    for (int i = 0; i < count; i++) {
      sumLat += pts[i].latitude;
      sumLng += pts[i].longitude;
    }

    return LatLng(sumLat / count, sumLng / count);
  }

  static Marker _buildCentroidLabelMarker(LatLng centroid, String label) {
    return Marker(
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
            label,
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
    );
  }

  static Color? _parseColor(dynamic colorVal) {
    if (colorVal == null) return null;
    if (colorVal is int) return Color(colorVal);
    if (colorVal is String) {
      final clean = colorVal.replaceAll('#', '').trim();
      if (clean.length == 6) {
        final parsed = int.tryParse('FF$clean', radix: 16);
        if (parsed != null) return Color(parsed);
      } else if (clean.length == 8) {
        final parsed = int.tryParse(clean, radix: 16);
        if (parsed != null) return Color(parsed);
      }
    }
    return null;
  }

  static List<LatLng> _parseCoordList(List<dynamic> coords) {
    final list = <LatLng>[];
    for (final c in coords) {
      if (c is List && c.length >= 2) {
        final lon = (c[0] as num).toDouble();
        final lat = (c[1] as num).toDouble();
        list.add(LatLng(lat, lon));
      }
    }
    return list;
  }

  /// Exports multiple GIS feature types to standardized GeoJSON FeatureCollection
  static String exportToGeoJson({
    List<Track> tracks = const [],
    Map<int, List<TrackPoint>> trackPointsMap = const {},
    List<Waypoint> waypoints = const [],
    List<FieldMarking> fieldMarkings = const [],
    List<LineFeature> lines = const [],
    List<PolygonFeature> polygons = const [],
  }) {
    final features = <Map<String, dynamic>>[];

    // 1. Waypoints
    for (final wp in waypoints) {
      features.add({
        'type': 'Feature',
        'id': 'waypoint_${wp.id}',
        'properties': {
          'feature_type': 'Waypoint',
          'name': wp.name,
          'category': wp.category,
          'description': wp.description,
          'created_at': wp.createdAt.toIso8601String(),
          'altitude': wp.altitude,
          'accuracy': wp.accuracy,
        },
        'geometry': {
          'type': 'Point',
          'coordinates': [wp.longitude, wp.latitude, if (wp.altitude != null) wp.altitude!],
        },
      });
    }

    // 2. Field Markings
    for (final fm in fieldMarkings) {
      features.add({
        'type': 'Feature',
        'id': 'field_marking_${fm.id}',
        'properties': {
          'feature_type': 'FieldMarking',
          'name': fm.title,
          'category': fm.category,
          'note': fm.note,
          'track_id': fm.trackId,
          'created_at': fm.createdAt.toIso8601String(),
          'altitude': fm.altitude,
          'accuracy': fm.accuracy,
          'heading': fm.heading,
        },
        'geometry': {
          'type': 'Point',
          'coordinates': [fm.longitude, fm.latitude, if (fm.altitude != null) fm.altitude!],
        },
      });
    }

    // 3. Lines
    for (final line in lines) {
      features.add(line.toGeoJsonFeature());
    }

    // 4. Polygons
    for (final poly in polygons) {
      features.add(poly.toGeoJsonFeature());
    }

    // 5. Tracks
    for (final track in tracks) {
      if (track.id == null) continue;
      final points = trackPointsMap[track.id!] ?? [];
      if (points.length < 2) continue;

      features.add({
        'type': 'Feature',
        'id': 'track_${track.id}',
        'properties': {
          'feature_type': 'Track',
          'name': track.name,
          'start_time': track.startTime.toIso8601String(),
          'end_time': track.endTime?.toIso8601String(),
          'distance_m': track.distance,
          'duration_s': track.duration.inSeconds,
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': points.map((p) => [p.longitude, p.latitude, p.altitude ?? 0.0]).toList(),
        },
      });
    }

    final collection = {
      'type': 'FeatureCollection',
      'generator': 'DigiMapper Offline GIS',
      'timestamp': DateTime.now().toIso8601String(),
      'features': features,
    };

    return const JsonEncoder.withIndent('  ').convert(collection);
  }
}
