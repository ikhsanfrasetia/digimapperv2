import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Represents a parsed polygon vector item with its centroid, label, source style, and properties.
class MapVectorPolygon {
  final Polygon polygon;
  final LatLng centroid;
  final String? label;
  final Map<String, dynamic> properties;
  final Color? sourceFillColor;
  final Color? sourceBorderColor;
  final double? sourceBorderWidth;

  final String geometryType;

  const MapVectorPolygon({
    required this.polygon,
    required this.centroid,
    this.label,
    this.properties = const {},
    this.sourceFillColor,
    this.sourceBorderColor,
    this.sourceBorderWidth,
    this.geometryType = 'Polygon',
  });

  bool get hasAttributes => properties.isNotEmpty;
  int get attributeCount => properties.length;
}

/// Represents a collection of visual vector features parsed from KML, KMZ, GeoJSON, etc.
class MapVectorFeatures {
  final List<Marker> markers;
  final List<Polyline> polylines;
  final List<Polygon> polygons;
  final List<Marker> labels;
  final List<MapVectorPolygon> polygonItems;

  const MapVectorFeatures({
    this.markers = const [],
    this.polylines = const [],
    this.polygons = const [],
    this.labels = const [],
    this.polygonItems = const [],
  });

  const MapVectorFeatures.empty()
      : markers = const [],
        polylines = const [],
        polygons = const [],
        labels = const [],
        polygonItems = const [];

  bool get isEmpty =>
      markers.isEmpty && polylines.isEmpty && polygons.isEmpty && labels.isEmpty && polygonItems.isEmpty;
  bool get isNotEmpty => !isEmpty;
}
