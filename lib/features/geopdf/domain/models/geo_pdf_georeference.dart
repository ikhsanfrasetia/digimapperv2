import 'dart:ui';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

enum GeoPdfEncoding {
  iso32000,
  ogcTerraGo,
  unknown,
}

/// Represents the geospatial registration metadata extracted from a GeoPDF page.
class GeoPdfGeoreference {
  final int pageIndex;
  final double pageWidth; // in PDF points (1/72 inch)
  final double pageHeight; // in PDF points (1/72 inch)
  final List<double> mediaBox; // [x0, y0, x1, y1]
  final List<double>? cropBox; // [x0, y0, x1, y1]
  final String crs; // Spatial Reference System / WKT / EPSG
  final GeoPdfEncoding sourceEncoding;
  final LatLngBounds bounds; // Calculated WGS84 geographic bounding box
  final List<Offset> lpts; // Local PDF point coordinates or normalized (0..1)
  final List<LatLng> gpts; // Ground WGS84 coordinates corresponding to lpts
  final List<LatLng>? neatline; // Map neatline boundary if available
  /// WGS84 position of the rendered page image corners
  /// [topLeft, topRight, bottomRight, bottomLeft]. Lets the map place the page
  /// exactly (map frame + margins, any rotation) instead of stretching the
  /// whole page into [bounds].
  final List<LatLng>? pageCorners;
  final List<double>? transformMatrix; // [a, b, c, d, tx, ty]
  final String units; // 'Meters', 'Degrees', 'Feet', etc.
  final bool isValid;
  final String? statusMessage;

  const GeoPdfGeoreference({
    required this.pageIndex,
    required this.pageWidth,
    required this.pageHeight,
    required this.mediaBox,
    this.cropBox,
    required this.crs,
    required this.sourceEncoding,
    required this.bounds,
    required this.lpts,
    required this.gpts,
    this.neatline,
    this.pageCorners,
    this.transformMatrix,
    this.units = 'Degrees',
    this.isValid = true,
    this.statusMessage,
  });

  /// 4 Corner WGS84 LatLngs (SouthWest, NorthWest, NorthEast, SouthEast)
  LatLng get southWest => bounds.southWest;
  LatLng get northEast => bounds.northEast;
  LatLng get northWest => LatLng(bounds.northEast.latitude, bounds.southWest.longitude);
  LatLng get southEast => LatLng(bounds.southWest.latitude, bounds.northEast.longitude);
  LatLng get center => bounds.center;

  Map<String, dynamic> toMap() {
    return {
      'page_index': pageIndex,
      'page_width': pageWidth,
      'page_height': pageHeight,
      'media_box': mediaBox,
      if (cropBox != null) 'crop_box': cropBox,
      'crs': crs,
      'source_encoding': sourceEncoding.name,
      'bounds_min_lat': bounds.southWest.latitude,
      'bounds_max_lat': bounds.northEast.latitude,
      'bounds_min_lon': bounds.southWest.longitude,
      'bounds_max_lon': bounds.northEast.longitude,
      'units': units,
      'is_valid': isValid ? 1 : 0,
      if (statusMessage != null) 'status_message': statusMessage,
    };
  }

  factory GeoPdfGeoreference.fromMap(Map<String, dynamic> map) {
    final minLat = (map['bounds_min_lat'] as num).toDouble();
    final maxLat = (map['bounds_max_lat'] as num).toDouble();
    final minLon = (map['bounds_min_lon'] as num).toDouble();
    final maxLon = (map['bounds_max_lon'] as num).toDouble();

    final encName = map['source_encoding']?.toString() ?? 'unknown';
    final enc = GeoPdfEncoding.values.firstWhere(
      (e) => e.name == encName,
      orElse: () => GeoPdfEncoding.unknown,
    );

    final mBox = (map['media_box'] as List?)?.map((e) => (e as num).toDouble()).toList() ??
        [0.0, 0.0, 612.0, 792.0];

    return GeoPdfGeoreference(
      pageIndex: map['page_index'] as int? ?? 0,
      pageWidth: (map['page_width'] as num?)?.toDouble() ?? 612.0,
      pageHeight: (map['page_height'] as num?)?.toDouble() ?? 792.0,
      mediaBox: mBox,
      crs: map['crs'] as String? ?? 'EPSG:4326',
      sourceEncoding: enc,
      bounds: LatLngBounds(LatLng(minLat, minLon), LatLng(maxLat, maxLon)),
      lpts: const [],
      gpts: const [],
      units: map['units'] as String? ?? 'Degrees',
      isValid: (map['is_valid'] as int? ?? 1) == 1,
      statusMessage: map['status_message'] as String?,
    );
  }
}
