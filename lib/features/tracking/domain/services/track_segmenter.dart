import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/track.dart';

/// Why a track has a break between two points.
enum TrackGapKind {
  /// The user pressed Jeda and later Lanjut.
  pause,

  /// No GPS points although recording was running (signal lost, filtered
  /// out, or the service was stopped by Android).
  signalLost,
}

/// Time between a Jeda and the following Lanjut (end is null while still
/// paused or when the track was finished during the pause).
class PauseInterval {
  final DateTime start;
  final DateTime? end;
  const PauseInterval(this.start, this.end);

  Duration? get duration => end?.difference(start);
}

/// A stretch where no GPS points were recorded.
class TrackGap {
  final TrackPoint from;
  final TrackPoint to;
  final double distanceMeters;
  final TrackGapKind kind;

  /// Set for [TrackGapKind.pause].
  final PauseInterval? pause;

  const TrackGap(this.from, this.to, this.distanceMeters, {this.kind = TrackGapKind.signalLost, this.pause});

  bool get isPause => kind == TrackGapKind.pause;

  Duration get duration => to.timestamp.difference(from.timestamp);

  /// Length of the Jeda itself (pressed Jeda -> pressed Lanjut) when known.
  Duration get pauseDuration => pause?.duration ?? duration;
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

  /// Breaks caused by lost GPS (not by Jeda).
  List<TrackGap> get signalGaps => gaps.where((g) => !g.isPause).toList();

  /// Breaks caused by Jeda / Lanjut.
  List<TrackGap> get pauses => gaps.where((g) => g.isPause).toList();

  /// Total time of GPS-lost breaks (Jeda not included).
  Duration get totalGapDuration =>
      signalGaps.fold(Duration.zero, (sum, g) => g.duration.isNegative ? sum : sum + g.duration);

  Duration get totalPauseDuration => pauses.fold(Duration.zero, (sum, g) {
        final d = g.pauseDuration;
        return d.isNegative ? sum : sum + d;
      });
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

  /// Pairs every Jeda with the Lanjut that follows it.
  static List<PauseInterval> pauseIntervals(List<TrackEvent> events) {
    final sorted = [...events]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final out = <PauseInterval>[];
    DateTime? open;
    for (final e in sorted) {
      if (e.type == TrackEventType.pause) {
        if (open != null) out.add(PauseInterval(open, e.timestamp));
        open = e.timestamp;
      } else if (open != null) {
        out.add(PauseInterval(open, e.timestamp));
        open = null;
      }
    }
    if (open != null) out.add(PauseInterval(open, null));
    return out;
  }

  /// The Jeda that happened between points [a] and [b], if any.
  static PauseInterval? pauseBetween(TrackPoint a, TrackPoint b, List<PauseInterval> intervals) {
    // GPS timestamps can trail the button press by a moment.
    final from = a.timestamp.subtract(const Duration(seconds: 3));
    for (final iv in intervals) {
      if (!iv.start.isBefore(from) && iv.start.isBefore(b.timestamp)) return iv;
    }
    return null;
  }

  /// Splits [points] where recording had a break. Breaks that match a
  /// Jeda/Lanjut in [events] are marked as [TrackGapKind.pause] (always
  /// split); others follow the GPS-lost rule in [isGap].
  static TrackSegments split(List<TrackPoint> points, {List<TrackEvent> events = const []}) {
    if (points.isEmpty) return const TrackSegments([], []);
    final hasTime = pointsHaveTime(points);
    final intervals = hasTime ? pauseIntervals(events) : const <PauseInterval>[];
    final segments = <List<TrackPoint>>[<TrackPoint>[points.first]];
    final gaps = <TrackGap>[];
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      final d = distance(a, b);
      final pause = intervals.isEmpty ? null : pauseBetween(a, b, intervals);
      if (pause != null) {
        gaps.add(TrackGap(a, b, d, kind: TrackGapKind.pause, pause: pause));
        segments.add(<TrackPoint>[b]);
      } else if (isGap(a, b, hasTime: hasTime, meters: d)) {
        gaps.add(TrackGap(a, b, d));
        segments.add(<TrackPoint>[b]);
      } else {
        segments.last.add(b);
      }
    }
    return TrackSegments(segments, gaps);
  }
}
