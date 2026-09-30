import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import '../models/track.dart';
import '../services/background_tracking_service.dart';
import '../../../projects/domain/providers/project_providers.dart';

class TrackingStats {
  final TrackingStatus status;
  final int? trackId;
  final String trackName;
  final double distance; // meters
  final Duration duration;
  final Duration movingTime;
  final double currentSpeed; // km/h
  final double avgSpeed; // km/h
  final double currentAccuracy; // meters
  final int pointCount;
  final List<TrackPoint> points;

  TrackingStats({
    this.status = TrackingStatus.idle,
    this.trackId,
    this.trackName = 'My Track',
    this.distance = 0.0,
    this.duration = Duration.zero,
    this.movingTime = Duration.zero,
    this.currentSpeed = 0.0,
    this.avgSpeed = 0.0,
    this.currentAccuracy = 0.0,
    this.pointCount = 0,
    this.points = const [],
  });

  TrackingStats.empty()
      : status = TrackingStatus.idle,
        trackId = null,
        trackName = 'My Track',
        distance = 0.0,
        duration = Duration.zero,
        movingTime = Duration.zero,
        currentSpeed = 0.0,
        avgSpeed = 0.0,
        currentAccuracy = 0.0,
        pointCount = 0,
        points = const [];

  bool get isRecording => status == TrackingStatus.recording;
  bool get isPaused => status == TrackingStatus.paused;
  bool get isIdle => status == TrackingStatus.idle;
}

final trackingStatsProvider = StateNotifierProvider<TrackingStatsNotifier, TrackingStats>((ref) {
  return TrackingStatsNotifier(ref: ref);
});

final selectedTrackProvider = StateProvider<Track?>((ref) => null);

class TrackingStatsNotifier extends StateNotifier<TrackingStats> {
  final Ref? ref;
  StreamSubscription<Map<String, dynamic>?>? _updateSubscription;
  StreamSubscription<Map<String, dynamic>?>? _stopSubscription;
  StreamSubscription<Map<String, dynamic>?>? _startSubscription;

  TrackingStatsNotifier({this.ref, bool initListeners = true}) : super(TrackingStats.empty()) {
    if (initListeners) {
      _initServiceListeners();
    }
  }

  void _initServiceListeners() {
    if (!Platform.isAndroid && !Platform.isIOS) return;

    final service = FlutterBackgroundService();

    _updateSubscription = service.on('update').listen((event) {
      if (event == null) return;

      final statusStr = event['status'] as String? ?? 'idle';
      final status = TrackingStatus.values.firstWhere(
        (e) => e.name == statusStr,
        orElse: () => TrackingStatus.idle,
      );

      final distance = (event['distance'] as num?)?.toDouble() ?? state.distance;
      final durationSeconds = event['duration_seconds'] as int? ?? state.duration.inSeconds;
      final movingTimeSeconds = event['moving_time_seconds'] as int? ?? state.movingTime.inSeconds;
      final currentSpeed = (event['speed_kmh'] as num?)?.toDouble() ?? 0.0;
      final avgSpeed = (event['avg_speed_kmh'] as num?)?.toDouble() ?? 0.0;
      final accuracy = (event['accuracy'] as num?)?.toDouble() ?? 0.0;
      final pointCount = event['points_count'] as int? ?? state.pointCount;
      final trackId = event['track_id'] as int? ?? state.trackId;
      final trackName = event['track_name'] as String? ?? state.trackName;

      List<TrackPoint> updatedPoints = state.points;
      if (event['new_point'] != null) {
        try {
          final newPt = TrackPoint.fromMap(Map<String, dynamic>.from(event['new_point']));
          updatedPoints = [...state.points, newPt];
          debugPrint('[SERVICE EVENT] update: trackId=$trackId, newPoint=(${newPt.latitude}, ${newPt.longitude}), pointCount=$pointCount, totalPoints=${updatedPoints.length}, distance=${distance.toStringAsFixed(1)}m');
        } catch (e) {
          debugPrint('Error parsing point from service: $e');
        }
      }

      state = TrackingStats(
        status: status,
        trackId: trackId,
        trackName: trackName,
        distance: distance,
        duration: Duration(seconds: durationSeconds),
        movingTime: Duration(seconds: movingTimeSeconds),
        currentSpeed: currentSpeed,
        avgSpeed: avgSpeed,
        currentAccuracy: accuracy,
        pointCount: pointCount,
        points: updatedPoints,
      );
    });

    _startSubscription = service.on('track_started').listen((event) {
      if (event == null) return;
      state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: event['id'] as int?,
        trackName: event['name'] as String? ?? 'New Track',
        distance: 0.0,
        duration: Duration.zero,
        movingTime: Duration.zero,
        currentSpeed: 0.0,
        avgSpeed: 0.0,
        currentAccuracy: 0.0,
        pointCount: 0,
        points: const [],
      );
    });

    _stopSubscription = service.on('track_stopped').listen((event) {
      state = TrackingStats.empty();
    });

    // Request initial state from background service if already running
    BackgroundTrackingService.getStatus();
  }

  Future<void> start(String trackName, {String? projectId}) async {
    final effectiveProjectId = projectId ?? ref?.read(activeProjectIdProvider);
    state = TrackingStats(
      status: TrackingStatus.recording,
      trackName: trackName,
      points: const [],
    );
    await BackgroundTrackingService.startTrack(
      name: trackName,
      projectId: effectiveProjectId,
    );
  }

  void pause() {
    BackgroundTrackingService.pauseTrack();
    state = TrackingStats(
      status: TrackingStatus.paused,
      trackId: state.trackId,
      trackName: state.trackName,
      distance: state.distance,
      duration: state.duration,
      movingTime: state.movingTime,
      currentSpeed: 0.0,
      avgSpeed: state.avgSpeed,
      currentAccuracy: state.currentAccuracy,
      pointCount: state.pointCount,
      points: state.points,
    );
  }

  void resume() {
    BackgroundTrackingService.resumeTrack();
    state = TrackingStats(
      status: TrackingStatus.recording,
      trackId: state.trackId,
      trackName: state.trackName,
      distance: state.distance,
      duration: state.duration,
      movingTime: state.movingTime,
      currentSpeed: state.currentSpeed,
      avgSpeed: state.avgSpeed,
      currentAccuracy: state.currentAccuracy,
      pointCount: state.pointCount,
      points: state.points,
    );
  }

  void stop() {
    BackgroundTrackingService.stopTrack();
    state = TrackingStats.empty();
  }

  @override
  void dispose() {
    _updateSubscription?.cancel();
    _startSubscription?.cancel();
    _stopSubscription?.cancel();
    super.dispose();
  }
}
