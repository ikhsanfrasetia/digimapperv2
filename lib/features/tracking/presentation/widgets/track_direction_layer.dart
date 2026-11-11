import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Draws direction arrows along a track line plus start / finish markers.
///
/// Must be placed as a child of [FlutterMap], after the track's
/// [PolylineLayer]. Arrows are re-spaced on every zoom so they stay about
/// [spacingPx] apart on screen.
class TrackDirectionLayer extends StatelessWidget {
  /// One or more lines. Each line gets its own arrows (and start/finish).
  final List<List<LatLng>> lines;
  final Color color;
  final bool showStart;
  final bool showFinish;
  final double spacingPx;

  /// Total arrow budget across all lines.
  final int maxArrows;

  /// Start/finish badges are only drawn when there are at most this many
  /// lines, so a file full of roads/boundaries doesn't get covered in flags.
  final int maxEndpointLines;

  /// All [lines] are parts of one track (split where GPS was lost): arrows on
  /// every part, but only one start (first part) and one finish (last part).
  final bool singleTrack;

  /// Single track (recorded / viewed).
  TrackDirectionLayer({
    super.key,
    required List<LatLng> points,
    required this.color,
    this.showStart = true,
    this.showFinish = true,
    this.spacingPx = 90,
    this.maxArrows = 300,
  })  : lines = [points],
        maxEndpointLines = 1,
        singleTrack = true;

  /// One track split into parts at GPS gaps.
  const TrackDirectionLayer.segmented({
    super.key,
    required List<List<LatLng>> segments,
    required this.color,
    this.showStart = true,
    this.showFinish = true,
    this.spacingPx = 90,
    this.maxArrows = 300,
  })  : lines = segments,
        maxEndpointLines = 1,
        singleTrack = true;

  /// Several lines at once, e.g. the line features of an imported GPX/KML/
  /// GeoJSON/Shapefile layer.
  const TrackDirectionLayer.multi({
    super.key,
    required this.lines,
    required this.color,
    this.showStart = true,
    this.showFinish = true,
    this.spacingPx = 90,
    this.maxArrows = 300,
    this.maxEndpointLines = 10,
  }) : singleTrack = false;

  // Web Mercator world pixel coordinates at [zoom] (256 px tiles).
  static ({double x, double y}) _project(LatLng p, double zoom) {
    final scale = 256.0 * math.pow(2, zoom);
    final x = (p.longitude + 180.0) / 360.0 * scale;
    final lat = p.latitude.clamp(-85.05112878, 85.05112878) * math.pi / 180.0;
    final y = (1 - math.log(math.tan(lat) + 1 / math.cos(lat)) / math.pi) / 2 * scale;
    return (x: x, y: y);
  }

  bool _inside(LatLng p, double s, double w, double n, double e) =>
      p.latitude >= s && p.latitude <= n && p.longitude >= w && p.longitude <= e;

  void _arrowMarkers(MapCamera camera, List<LatLng> points, List<Marker> markers) {
    if (points.length < 2 || markers.length >= maxArrows) return;
    final zoom = camera.zoom;
    final b = camera.visibleBounds;
    // Expand the view a little so arrows don't pop in at the edges.
    final padLat = (b.north - b.south) * 0.2;
    final padLng = (b.east - b.west) * 0.2;
    final s = b.south - padLat, n = b.north + padLat;
    final w = b.west - padLng, e = b.east + padLng;

    var nextAt = spacingPx / 2; // first arrow half a spacing from the start
    var travelled = 0.0;
    var prev = _project(points.first, zoom);

    for (var i = 1; i < points.length; i++) {
      final cur = _project(points[i], zoom);
      final dx = cur.x - prev.x;
      final dy = cur.y - prev.y;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len == 0) {
        prev = cur;
        continue;
      }

      final visible = _inside(points[i - 1], s, w, n, e) ||
          _inside(points[i], s, w, n, e);

      if (!visible) {
        travelled += len;
        while (nextAt <= travelled) {
          nextAt += spacingPx;
        }
        prev = cur;
        continue;
      }

      final angle = math.atan2(dy, dx);
      while (nextAt <= travelled + len) {
        final t = (nextAt - travelled) / len;
        final lat = points[i - 1].latitude + (points[i].latitude - points[i - 1].latitude) * t;
        final lng = points[i - 1].longitude + (points[i].longitude - points[i - 1].longitude) * t;
        final at = LatLng(lat, lng);
        if (_inside(at, s, w, n, e)) {
          markers.add(Marker(
            point: at,
            width: 18,
            height: 18,
            child: _Arrow(angle: angle, color: color),
          ));
          if (markers.length >= maxArrows) return;
        }
        nextAt += spacingPx;
      }
      travelled += len;
      prev = cur;
    }
  }

  @override
  Widget build(BuildContext context) {
    final drawable = lines.where((l) => l.isNotEmpty).toList();
    if (drawable.isEmpty) return const SizedBox.shrink();
    final camera = MapCamera.of(context);

    final arrows = <Marker>[];
    for (final line in drawable) {
      _arrowMarkers(camera, line, arrows);
    }

    final endpoints = <Marker>[];
    final totalPoints = drawable.fold<int>(0, (n, l) => n + l.length);
    final endpointLines = singleTrack
        ? [
            totalPoints >= 2 ? [drawable.first.first, drawable.last.last] : [drawable.first.first],
          ]
        : drawable;
    if (endpointLines.length <= maxEndpointLines) {
      for (final line in endpointLines) {
        final start = line.first;
        final finish = line.last;
        // When start and finish are almost on top of each other (a loop),
        // nudge the finish flag so both stay visible.
        final startPx = _project(start, camera.zoom);
        final finishPx = _project(finish, camera.zoom);
        final overlap = (startPx.x - finishPx.x).abs() < 20 && (startPx.y - finishPx.y).abs() < 20;
        if (showStart) {
          endpoints.add(Marker(
            point: start,
            width: 26,
            height: 26,
            rotate: true,
            child: const _EndpointBadge(
              background: Color(0xFF16A34A),
              icon: Icons.play_arrow_rounded,
              iconColor: Colors.white,
            ),
          ));
        }
        if (showFinish && line.length >= 2) {
          endpoints.add(Marker(
            point: finish,
            width: 26,
            height: 26,
            rotate: true,
            alignment: overlap ? const Alignment(0, -2.2) : Alignment.center,
            child: const _EndpointBadge(
              background: Colors.white,
              icon: Icons.sports_score,
              iconColor: Color(0xFF111827),
            ),
          ));
        }
      }
    }

    return MarkerLayer(markers: [...arrows, ...endpoints]);
  }
}

class _Arrow extends StatelessWidget {
  final double angle;
  final Color color;
  const _Arrow({required this.angle, required this.color});

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: angle,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: color, width: 1.2),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2)],
        ),
        child: Icon(Icons.arrow_forward_rounded, size: 13, color: color),
      ),
    );
  }
}

class _EndpointBadge extends StatelessWidget {
  final Color background;
  final IconData icon;
  final Color iconColor;
  const _EndpointBadge({
    required this.background,
    required this.icon,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: background,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF111827), width: 1.5),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 3)],
      ),
      child: Icon(icon, size: 17, color: iconColor),
    );
  }
}
