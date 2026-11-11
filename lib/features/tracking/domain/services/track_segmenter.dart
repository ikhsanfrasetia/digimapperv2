import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/track.dart';

/// A stretch where no GPS points were recorded (signal lost, filtered out,
/// or the service was stopped by Android).
class TrackGap {
  final TrackPoint from;
  final TrackPoint to;
  final double distanceMeters;

  const TrackGap(this.from, this.to, this.distanceMeters);

  Duration get duration => to.timestamp.difference(from.timestamp);
  List<LatLng> get line => [LatLng(from.latitude, from.longitude), LatLng(to.latitude, to.longitude)];
}

class TrackSegments {
  /// Continuous parts of the track (each has at least one point).
  final List<List<TrackPoint>> segments;

  /// Holes between consecutive segments; gaps[i] is between segments[i] and [i+1].
  final List<TrackGap> gaps;

  const TrackSegments(this.segments, this.gaps);

  List<List<LatLng>> get lines => [
        for (final s in segments) [for (final p in s) LatLng(p.latitude, p.longitude)],
      ];

  /// Lines with at least two points (drawable / exportable as LineString).
  List<List<LatLng>> get drawableLines => lines.where((l) => l.length >= 2).toList();

  Duration get totalGapDuration =>
      gaps.fold(Duration.zero, (sum, g) => g.duration.isNegative ? sum : sum + g.duration);
}

/// Splits a track where recording had a hole, so the hole is not drawn or
/// exported as a fake straight line.
class TrackSegmenter {
  /// No fix for this long while the position changed => gap.
  static const Duration maxSilence = Duration(seconds: 60);
  static const double minSilenceDistance = 30.0;

  /// Jump this far with at least [jumpMinTime] between fixes => gap
  /// (fixes are 1–5 s apart; at 100 km/h 5 s is ~140 m).
  static const double jumpDistance = 150.0;
  static const Duration jumpMinTime = Duration(seconds: 5);

  /// Files without time (imported KML/GeoJSON): jump this far => gap.
  static const double jumpDistanceNoTime = 300.0;

  static double distance(TrackPoint a, TrackPoint b) {
    const r = 6371000.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180;
    final dLon = (b.longitude - a.longitude) * math.pi / 180;
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(a.latitude * math.pi / 180) *
            math.cos(b.latitude * math.pi / 180) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return 2 * r * math.atan2(math.sqrt(h), math.sqrt(1 - h));
  }

  static bool isGap(TrackPoint a, TrackPoint b, {required bool hasTime, double? meters}) {
    final d = meters ?? distance(a, b);
    if (!hasTime) return d > jumpDistanceNoTime;
    final dt = b.timestamp.difference(a.timestamp);
    if (dt > maxSilence && d > minSilenceDistance) return true;
    return d > jumpDistance && dt >= jumpMinTime;
  }

  static bool pointsHaveTime(List<TrackPoint> points) =>
      points.length >= 2 && points.any((p) => p.timestamp != points.first.timestamp);

  /// Splits one continuous segment into runs of good / low-quality fixes
  /// (see [TrackPoint.isLowQuality]). Neighbouring runs share their boundary
  /// point so the drawn line stays connected.
  static List<({bool lowQuality, List<LatLng> points})> qualityRuns(List<TrackPoint> segment) {
    final runs = <({bool lowQuality, List<LatLng> points})>[];
    if (segment.isEmpty) return runs;
    // A stretch counts as low quality when either end is a low-quality fix.
    bool lowAt(int i) => segment[i].isLowQuality || segment[i + 1].isLowQuality;
    if (segment.length == 1) {
      return [
        (lowQuality: segment.first.isLowQuality, points: [LatLng(segment.first.latitude, segment.first.longitude)]),
      ];
    }
    var currentLow = lowAt(0);
    var current = <LatLng>[LatLng(segment[0].latitude, segment[0].longitude)];
    for (var i = 0; i < segment.length - 1; i++) {
      final low = lowAt(i);
      final next = LatLng(segment[i + 1].latitude, segment[i + 1].longitude);
      if (low != currentLow) {
        runs.add((lowQuality: currentLow, points: current));
        current = <LatLng>[current.last];
        currentLow = low;
      }
      current.add(next);
    }
    runs.add((lowQuality: currentLow, points: current));
    return runs;
  }

  static TrackSegments split(List<TrackPoint> points) {
    if (points.isEmpty) return const TrackSegments([], []);
    final hasTime = pointsHaveTime(points);
    final segments = <List<TrackPoint>>[<TrackPoint>[points.first]];
    final gaps = <TrackGap>[];
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      final d = distance(a, b);
      if (isGap(a, b, hasTime: hasTime, meters: d)) {
        gaps.add(TrackGap(a, b, d));
        segments.add(<TrackPoint>[b]);
      } else {
        segments.last.add(b);
      }
    }
    return TrackSegments(segments, gaps);
  }
}
