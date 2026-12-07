import 'dart:math' as math;

import '../models/track.dart';
import 'track_quality_engine.dart';
import 'track_segmenter.dart';

/// One sample of the elevation profile: distance from the start (km) and the
/// smoothed GPS elevation (m) at that spot.
class ElevationSample {
  final double distanceKm;
  final double elevation;
  const ElevationSample(this.distanceKm, this.elevation);
}

/// Field-friendly summary of a recorded track.
///
/// Everything is derived from the stored points, so it also works for tracks
/// recorded by older versions of the app.
class TrackStatistics {
  /// Segment speed (m/s) below which the officer is considered stopped.
  static const double movingSpeedThreshold = 0.5;

  /// A time gap between two points longer than this is a GPS signal loss.
  static const Duration gapThreshold = Duration(seconds: 120);

  /// A stop shorter than this is not counted as a stop.
  static const Duration minStopDuration = Duration(seconds: 60);

  /// Elevation changes smaller than this are treated as GPS noise.
  static const double elevationHysteresis = 3.0;

  /// Speeds above this (m/s, 180 km/h) are GPS glitches.
  static const double maxPlausibleSpeed = 50.0;

  final double distanceMeters;
  final Duration totalDuration;
  final Duration movingTime;
  final Duration stoppedTime;
  final Duration gapTime;
  final double avgMovingSpeed; // m/s
  final double maxSpeed; // m/s
  final double? elevationGain;
  final double? elevationLoss;
  final double? minElevation;
  final double? maxElevation;
  final double? singlePointElevation;
  final int pointCount;
  final int stopCount;
  final int signalGapCount;
  /// Jeda (pause) count and total time between Jeda and Lanjut.
  final int pauseCount;
  final Duration pauseTime;
  /// Each Jeda (for the list in the detail sheet).
  final List<PauseInterval> pauses;
  /// Points with GPS accuracy worse than [TrackPoint.lowQualityAccuracy].
  final int lowQualityCount;
  final double? avgAccuracy;
  final DateTime? startTime;
  final DateTime? finishTime;
  final List<ElevationSample> profile;

  const TrackStatistics({
    required this.distanceMeters,
    required this.totalDuration,
    required this.movingTime,
    required this.stoppedTime,
    required this.gapTime,
    required this.avgMovingSpeed,
    required this.maxSpeed,
    required this.elevationGain,
    required this.elevationLoss,
    required this.minElevation,
    required this.maxElevation,
    this.singlePointElevation,
    required this.pointCount,
    required this.stopCount,
    required this.signalGapCount,
    this.pauseCount = 0,
    this.pauseTime = Duration.zero,
    this.pauses = const [],
    this.lowQualityCount = 0,
    required this.avgAccuracy,
    required this.startTime,
    required this.finishTime,
    required this.profile,
  });

  bool get hasElevation => profile.length >= 2 && minElevation != null;

  /// True when the track carries usable time metadata (from point timestamps,
  /// recorded [totalDuration], or [startTime]/[finishTime] range).
  bool get hasTime =>
      movingTime > Duration.zero ||
      stoppedTime > Duration.zero ||
      gapTime > Duration.zero ||
      totalDuration > Duration.zero ||
      (finishTime != null && startTime != null && finishTime!.isAfter(startTime!));

  static double haversine(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLon = (lon2 - lon1) * math.pi / 180;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  factory TrackStatistics.compute(Track track) {
    // Same cleaning as the line drawn on the map, so numbers match the line.
    // Imported files keep their own point order and skip the live-GPS
    // cleaning (they have no accuracy data and often no time).
    final pts = track.isImported
        ? track.points.where((p) => p.isValidCoordinate && !p.isHeartbeat).toList()
        : (TrackQualityEngine.instance
            .cleanPoints(track.points)
            .where((p) => p.isValidCoordinate && !p.isOutlier && !p.isHeartbeat)
            .toList()
          ..sort((a, b) => a.timestamp.compareTo(b.timestamp)));

    var pathDistance = 0.0;
    var movingDistance = 0.0;
    var movingMs = 0;
    var stoppedMs = 0;
    var gapMs = 0;
    var stopCount = 0;
    var gapCount = 0;
    var currentStopMs = 0;
    final speedSamples = <double>[];
    final cumulative = <double>[0];

    bool accuracyOk(TrackPoint p) => p.accuracy == null || p.accuracy! <= 30;

    final pauseIntervals = TrackSegmenter.pauseIntervals(track.events);

    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1];
      final b = pts[i];
      final d = haversine(a.latitude, a.longitude, b.latitude, b.longitude);
      pathDistance += d;
      cumulative.add(pathDistance);

      final dtMs = b.timestamp.difference(a.timestamp).inMilliseconds;
      if (dtMs <= 0) continue;

      // Time spent in Jeda is neither moving, stopped, nor a GPS gap.
      if (pauseIntervals.isNotEmpty && TrackSegmenter.pauseBetween(a, b, pauseIntervals) != null) {
        if (currentStopMs >= minStopDuration.inMilliseconds) stopCount++;
        currentStopMs = 0;
        continue;
      }

      // Same rule as the dashed "Sinyal GPS hilang" line on the map.
      if (dtMs > gapThreshold.inMilliseconds || TrackSegmenter.isGap(a, b, hasTime: true, meters: d)) {
        gapMs += dtMs;
        gapCount++;
        if (currentStopMs >= minStopDuration.inMilliseconds) stopCount++;
        currentStopMs = 0;
        continue;
      }

      final segSpeed = d / (dtMs / 1000);
      if (segSpeed >= movingSpeedThreshold && segSpeed <= maxPlausibleSpeed) {
        movingMs += dtMs;
        movingDistance += d;
        if (currentStopMs >= minStopDuration.inMilliseconds) stopCount++;
        currentStopMs = 0;
        if (dtMs >= 2000 && accuracyOk(a) && accuracyOk(b)) {
          speedSamples.add(segSpeed);
        }
      } else if (segSpeed < movingSpeedThreshold) {
        stoppedMs += dtMs;
        currentStopMs += dtMs;
      }
    }
    if (currentStopMs >= minStopDuration.inMilliseconds) stopCount++;

    for (final p in pts) {
      final s = p.speed;
      if (s != null && s > 0 && s <= maxPlausibleSpeed && accuracyOk(p)) {
        speedSamples.add(s);
      }
    }

    // Max speed: a high percentile instead of the absolute max, so one GPS
    // jump does not show up as 150 km/h.
    var maxSpeed = 0.0;
    if (speedSamples.isNotEmpty) {
      speedSamples.sort();
      if (speedSamples.length >= 20) {
        final idx = ((speedSamples.length - 1) * 0.98).round();
        maxSpeed = speedSamples[idx];
      } else {
        maxSpeed = speedSamples.last;
      }
    }

    final avgMoving = movingMs > 0 ? movingDistance / (movingMs / 1000) : 0.0;

    // ---- Elevation -------------------------------------------------------
    final altIdx = <int>[];
    for (var i = 0; i < pts.length; i++) {
      final alt = pts[i].altitude;
      if (alt != null && !alt.isNaN) altIdx.add(i);
    }
    // Some devices report 0 for "no altitude"; treat an all-zero series as none.
    final allZero = altIdx.every((i) => pts[i].altitude == 0);

    double? gain, loss, minEle, maxEle, singlePointEle;
    final profile = <ElevationSample>[];
    if (pts.length == 1 && altIdx.length == 1 && !allZero) {
      singlePointEle = pts[altIdx.first].altitude;
    } else if (altIdx.length >= 2 && !allZero) {
      const half = 4; // 9-point centred moving average
      final raw = altIdx.map((i) => pts[i].altitude!).toList();
      final smooth = List<double>.filled(raw.length, 0);
      for (var i = 0; i < raw.length; i++) {
        final from = math.max(0, i - half);
        final to = math.min(raw.length - 1, i + half);
        var sum = 0.0;
        for (var j = from; j <= to; j++) {
          sum += raw[j];
        }
        smooth[i] = sum / (to - from + 1);
      }

      var g = 0.0, l = 0.0;
      var ref = smooth.first;
      minEle = smooth.first;
      maxEle = smooth.first;
      for (final v in smooth) {
        if (v < minEle!) minEle = v;
        if (v > maxEle!) maxEle = v;
        if (v - ref >= elevationHysteresis) {
          g += v - ref;
          ref = v;
        } else if (ref - v >= elevationHysteresis) {
          l += ref - v;
          ref = v;
        }
      }
      gain = g;
      loss = l;

      final step = math.max(1, (smooth.length / 400).ceil());
      for (var k = 0; k < smooth.length; k += step) {
        profile.add(ElevationSample(cumulative[altIdx[k]] / 1000, smooth[k]));
      }
      if ((smooth.length - 1) % step != 0) {
        profile.add(ElevationSample(cumulative[altIdx.last] / 1000, smooth.last));
      }
    }

    final accs = pts.map((p) => p.accuracy).whereType<double>().where((a) => a > 0);
    final avgAcc = accs.isEmpty ? null : accs.reduce((a, b) => a + b) / accs.length;

    final start = pts.isNotEmpty ? pts.first.timestamp : track.startTime;
    final DateTime? finish;
    if (track.endTime != null && (pts.length <= 1 || track.endTime!.isAfter(pts.last.timestamp))) {
      finish = track.endTime;
    } else if (pts.isNotEmpty) {
      finish = pts.last.timestamp;
    } else {
      finish = track.endTime;
    }

    var total = track.duration;
    if (total <= Duration.zero && finish != null && finish.isAfter(start)) {
      total = finish.difference(start);
    }

    final pauseDuration = pauseIntervals.fold<Duration>(
      Duration.zero,
      (sum, iv) => sum + ((iv.end ?? track.endTime ?? iv.start).difference(iv.start)),
    );
    if (!track.isImported &&
        pts.length <= 1 &&
        total > Duration.zero &&
        movingMs == 0 &&
        stoppedMs == 0 &&
        gapMs == 0) {
      final netStopped = total - pauseDuration;
      stoppedMs = netStopped.isNegative ? 0 : netStopped.inMilliseconds;
    }

    return TrackStatistics(
      distanceMeters: track.distance > 0 ? track.distance : pathDistance,
      totalDuration: total,
      movingTime: Duration(milliseconds: movingMs),
      stoppedTime: Duration(milliseconds: stoppedMs),
      gapTime: Duration(milliseconds: gapMs),
      avgMovingSpeed: avgMoving,
      maxSpeed: maxSpeed,
      elevationGain: gain,
      elevationLoss: loss,
      minElevation: minEle,
      maxElevation: maxEle,
      singlePointElevation: singlePointEle,
      pointCount: track.points.length,
      stopCount: stopCount,
      signalGapCount: gapCount,
      pauseCount: pauseIntervals.length,
      pauseTime: pauseDuration,
      pauses: pauseIntervals,
      lowQualityCount: pts.where((p) => p.isLowQuality).length,
      avgAccuracy: avgAcc,
      startTime: start,
      finishTime: finish,
      profile: profile,
    );
  }
}
