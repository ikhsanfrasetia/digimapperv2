import 'dart:math' as math;
import 'package:latlong2/latlong.dart';

/// Coordinate Transformation Engine for Geographic, Web Mercator, and UTM Projections.
/// Provides high-precision Transverse Mercator (WGS84 ellipsoid) transformations.
class CoordinateSystems {
  // WGS84 Ellipsoid constants
  static const double a = 6378137.0; // Semi-major axis in meters
  static const double f = 1.0 / 298.257223563; // Flattening
  static const double b = a * (1.0 - f); // Semi-minor axis (~6356752.3142 m)
  static const double e2 = (2.0 * f) - (f * f); // First eccentricity squared (~0.00669437999014)
  static const double ePrime2 = e2 / (1.0 - e2); // Second eccentricity squared (~0.00673949674228)

  /// Converts Web Mercator (EPSG:3857) meters to WGS84 (EPSG:4326) LatLng.
  static LatLng epsg3857ToLatLng(double easting, double northing) {
    final lon = (easting / a) * (180.0 / math.pi);
    final latRad = (math.pi / 2.0) - (2.0 * math.atan(math.exp(-northing / a)));
    final lat = latRad * (180.0 / math.pi);
    return LatLng(lat.clamp(-85.05112878, 85.05112878), ((lon + 180.0) % 360.0) - 180.0);
  }

  /// Converts WGS84 LatLng to Web Mercator (EPSG:3857) meters.
  static ({double easting, double northing}) latLngToEpsg3857(LatLng point) {
    final lonRad = point.longitude * (math.pi / 180.0);
    final latRad = point.latitude.clamp(-85.05112878, 85.05112878) * (math.pi / 180.0);
    final easting = a * lonRad;
    final northing = a * math.log(math.tan((math.pi / 4.0) + (latRad / 2.0)));
    return (easting: easting, northing: northing);
  }

  /// Converts Universal Transverse Mercator (UTM) coordinates to WGS84 LatLng.
  /// [easting]: Easting in meters (standard false easting = 500,000m)
  /// [northing]: Northing in meters (false northing = 10,000,000m in Southern hemisphere)
  /// [zone]: UTM Zone (1 to 60)
  /// [isNorthern]: true for Northern Hemisphere ('N'), false for Southern ('S')
  static LatLng utmToLatLng({
    required double easting,
    required double northing,
    required int zone,
    required bool isNorthern,
  }) {
    final k0 = 0.9996; // UTM scale factor along central meridian
    final falseEasting = 500000.0;
    final falseNorthing = isNorthern ? 0.0 : 10000000.0;

    final x = easting - falseEasting;
    final y = northing - falseNorthing;

    // Central meridian for the UTM zone
    final lambda0 = ((zone - 1) * 6.0 - 180.0 + 3.0) * (math.pi / 180.0);

    // Footpoint latitude M calculation
    final m = y / k0;
    final mu = m / (a * (1.0 - (e2 / 4.0) - (3.0 * e2 * e2 / 64.0) - (5.0 * e2 * e2 * e2 / 256.0)));

    final e1 = (1.0 - math.sqrt(1.0 - e2)) / (1.0 + math.sqrt(1.0 - e2));

    final phi1 = mu +
        ((3.0 * e1 / 2.0) - (27.0 * math.pow(e1, 3) / 32.0)) * math.sin(2.0 * mu) +
        ((21.0 * e1 * e1 / 16.0) - (55.0 * math.pow(e1, 4) / 32.0)) * math.sin(4.0 * mu) +
        (151.0 * math.pow(e1, 3) / 96.0) * math.sin(6.0 * mu) +
        (1097.0 * math.pow(e1, 4) / 512.0) * math.sin(8.0 * mu);

    final sinPhi1 = math.sin(phi1);
    final cosPhi1 = math.cos(phi1);
    final tanPhi1 = math.tan(phi1);

    final n1 = a / math.sqrt(1.0 - e2 * sinPhi1 * sinPhi1);
    final t1 = tanPhi1 * tanPhi1;
    final c1 = ePrime2 * cosPhi1 * cosPhi1;
    final r1 = a * (1.0 - e2) / math.pow(1.0 - e2 * sinPhi1 * sinPhi1, 1.5);
    final d = x / (n1 * k0);

    final latRad = phi1 -
        (n1 * tanPhi1 / r1) *
            ((d * d / 2.0) -
                (5.0 + 3.0 * t1 + 10.0 * c1 - 4.0 * c1 * c1 - 9.0 * ePrime2) * math.pow(d, 4) / 24.0 +
                (61.0 + 90.0 * t1 + 298.0 * c1 + 45.0 * t1 * t1 - 252.0 * ePrime2 - 3.0 * c1 * c1) *
                    math.pow(d, 6) /
                    720.0);

    final lonRad = lambda0 +
        (d -
                (1.0 + 2.0 * t1 + c1) * math.pow(d, 3) / 6.0 +
                (5.0 - 2.0 * c1 + 28.0 * t1 - 3.0 * c1 * c1 + 8.0 * ePrime2 + 24.0 * t1 * t1) *
                    math.pow(d, 5) /
                    120.0) /
            cosPhi1;

    final latDeg = latRad * (180.0 / math.pi);
    final lonDeg = lonRad * (180.0 / math.pi);

    return LatLng(latDeg, lonDeg);
  }

  /// Converts WGS84 LatLng to Universal Transverse Mercator (UTM) coordinates.
  static ({double easting, double northing, int zone, bool isNorthern}) latLngToUtm(LatLng point) {
    var lon = point.longitude;
    var lat = point.latitude;

    // Determine zone (1 to 60)
    var zone = ((lon + 180.0) / 6.0).floor() + 1;
    if (zone > 60) zone = 60;
    if (zone < 1) zone = 1;

    final isNorthern = lat >= 0;
    final k0 = 0.9996;
    final falseEasting = 500000.0;
    final falseNorthing = isNorthern ? 0.0 : 10000000.0;

    final latRad = lat * (math.pi / 180.0);
    final lonRad = lon * (math.pi / 180.0);
    final lambda0 = ((zone - 1) * 6.0 - 180.0 + 3.0) * (math.pi / 180.0);

    final sinLat = math.sin(latRad);
    final cosLat = math.cos(latRad);
    final tanLat = math.tan(latRad);

    final n = a / math.sqrt(1.0 - e2 * sinLat * sinLat);
    final t = tanLat * tanLat;
    final c = ePrime2 * cosLat * cosLat;
    final deltaLon = lonRad - lambda0;
    final aCoeff = cosLat * deltaLon;

    final m = a *
        ((1.0 - (e2 / 4.0) - (3.0 * e2 * e2 / 64.0) - (5.0 * e2 * e2 * e2 / 256.0)) * latRad -
            ((3.0 * e2 / 8.0) + (3.0 * e2 * e2 / 32.0) + (45.0 * e2 * e2 * e2 / 1024.0)) * math.sin(2.0 * latRad) +
            ((15.0 * e2 * e2 / 256.0) + (45.0 * e2 * e2 * e2 / 1024.0)) * math.sin(4.0 * latRad) -
            (35.0 * e2 * e2 * e2 / 3072.0) * math.sin(6.0 * latRad));

    final easting = falseEasting +
        k0 *
            n *
            (aCoeff +
                (1.0 - t + c) * math.pow(aCoeff, 3) / 6.0 +
                (5.0 - 18.0 * t + t * t + 72.0 * c - 58.0 * ePrime2) * math.pow(aCoeff, 5) / 120.0);

    final northing = falseNorthing +
        k0 *
            (m +
                n *
                    tanLat *
                    (aCoeff * aCoeff / 2.0 +
                        (5.0 - t + 9.0 * c + 4.0 * c * c) * math.pow(aCoeff, 4) / 24.0 +
                        (61.0 - 58.0 * t + t * t + 600.0 * c - 330.0 * ePrime2) * math.pow(aCoeff, 6) / 720.0));

    return (easting: easting, northing: northing, zone: zone, isNorthern: isNorthern);
  }

  /// Parses standard EPSG code / WKT string / GeoPDF CRS string to identify coordinate system.
  static ({String crsType, int? epsg, int? utmZone, bool? utmIsNorth}) parseCrsString(String crs) {
    final upper = crs.toUpperCase().trim();

    // 1. EPSG Code pattern (e.g., EPSG:4326, EPSG:3857, EPSG:32648, EPSG:32748)
    final epsgMatch = RegExp(r'EPSG[:\s]*(\d+)').firstMatch(upper);
    if (epsgMatch != null) {
      final code = int.tryParse(epsgMatch.group(1)!);
      if (code == 4326) {
        return (crsType: 'WGS84', epsg: 4326, utmZone: null, utmIsNorth: null);
      } else if (code == 3857 || code == 900913) {
        return (crsType: 'EPSG:3857', epsg: 3857, utmZone: null, utmIsNorth: null);
      } else if (code != null && code >= 32601 && code <= 32660) {
        // UTM North (Zone 1 to 60)
        return (crsType: 'UTM', epsg: code, utmZone: code - 32600, utmIsNorth: true);
      } else if (code != null && code >= 32701 && code <= 32760) {
        // UTM South (Zone 1 to 60)
        return (crsType: 'UTM', epsg: code, utmZone: code - 32700, utmIsNorth: false);
      }
    }

    // 2. UTM keyword detection in WKT or description (e.g. "UTM ZONE 48N", "WGS 84 / UTM ZONE 48S")
    final utmMatch = RegExp(r'UTM[\s_]*(?:ZONE[\s_]*)?(\d+)\s*([NS])?').firstMatch(upper);
    if (utmMatch != null) {
      final zone = int.tryParse(utmMatch.group(1)!);
      final hemi = utmMatch.group(2);
      final isNorth = hemi == null ? true : hemi == 'N';
      if (zone != null && zone >= 1 && zone <= 60) {
        final epsgCode = isNorth ? 32600 + zone : 32700 + zone;
        return (crsType: 'UTM', epsg: epsgCode, utmZone: zone, utmIsNorth: isNorth);
      }
    }

    // 3. WGS84 Geographic / LatLong check
    if (upper.contains('WGS84') || upper.contains('WGS 84') || upper.contains('4326') || upper.contains('GEOGRAPHIC') || upper.contains('LATLONG') || upper.contains('LAT/LONG')) {
      return (crsType: 'WGS84', epsg: 4326, utmZone: null, utmIsNorth: null);
    }

    // 4. Mercator check
    if (upper.contains('PSEUDO-MERCATOR') ||
        (upper.contains('MERCATOR') && !upper.contains('TRANSVERSE'))) {
      return (crsType: 'EPSG:3857', epsg: 3857, utmZone: null, utmIsNorth: null);
    }

    return (crsType: 'UNKNOWN', epsg: null, utmZone: null, utmIsNorth: null);
  }

  /// Transforms ground coordinate $(X, Y)$ or $(East, North)$ or $(Lon, Lat)$ to WGS84 LatLng
  /// based on resolved CRS.
  static LatLng toWgs84LatLng({
    required double x,
    required double y,
    required String crs,
  }) {
    final parsed = parseCrsString(crs);
    if (parsed.crsType == 'WGS84') {
      // If numbers look like [lat, lon] or [lon, lat], normalize safely
      if (x.abs() <= 90.0 && y.abs() <= 180.0 && (x.abs() < y.abs() || (x >= -90 && x <= 90 && (y < -90 || y > 90)))) {
        // x = lat, y = lon
        return LatLng(x, y);
      } else if (y.abs() <= 90.0 && x.abs() <= 180.0) {
        // x = lon, y = lat
        return LatLng(y, x);
      }
      return LatLng(x.clamp(-90.0, 90.0), y.clamp(-180.0, 180.0));
    } else if (parsed.crsType == 'EPSG:3857') {
      return epsg3857ToLatLng(x, y);
    } else if (parsed.crsType == 'UTM' && parsed.utmZone != null) {
      return utmToLatLng(
        easting: x,
        northing: y,
        zone: parsed.utmZone!,
        isNorthern: parsed.utmIsNorth ?? true,
      );
    }

    // If within standard geographic lat/lon bounds, assume WGS84 fallback
    if (x >= -180.0 && x <= 180.0 && y >= -90.0 && y <= 90.0) {
      return LatLng(y, x);
    } else if (y >= -180.0 && y <= 180.0 && x >= -90.0 && x <= 90.0) {
      return LatLng(x, y);
    }

    throw FormatException('CRS GeoPDF tidak didukung oleh GeoTrack: $crs');
  }
}
