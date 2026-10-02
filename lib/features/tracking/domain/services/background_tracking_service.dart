import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/track_database.dart';
import '../models/track.dart';
import '../engine/adaptive_gps_engine.dart';
import '../engine/tracking_profile.dart';
import '../../../projects/domain/models/project.dart';

@pragma('vm:entry-point')
class BackgroundTrackingService {
  static const String channelId = 'geotrack_tracking';
  static const String channelName = 'DigiMapper Tracking';

  static Future<void> initialize() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;

    final service = FlutterBackgroundService();

    // Create notification channel for Android
    if (Platform.isAndroid) {
      final flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
      const AndroidNotificationChannel channel = AndroidNotificationChannel(
        channelId,
        channelName,
        description: 'Used for background GPS tracking',
        importance: Importance.low,
      );

      await flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(channel);
    }

    await service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onStart,
        autoStart: false,
        isForegroundMode: true,
        notificationChannelId: channelId,
        initialNotificationTitle: 'DigiMapper Tracking',
        initialNotificationContent: 'Ready to start tracking',
        foregroundServiceTypes: [AndroidForegroundType.location],
      ),
      iosConfiguration: IosConfiguration(
        autoStart: false,
        onForeground: onStart,
        onBackground: onIosBackground,
      ),
    );
  }

  static Future<bool> startTrack({required String name, String? projectId}) async {
    final service = FlutterBackgroundService();
    bool isRunning = await service.isRunning();
    if (!isRunning) {
      isRunning = await service.startService();
      // Ensure background isolate has initialized and bound listeners
      await Future.delayed(const Duration(milliseconds: 350));
    }
    if (isRunning) {
      service.invoke('start_track', {'name': name, 'project_id': projectId});
    }
    return isRunning;
  }

  static void pauseTrack() {
    FlutterBackgroundService().invoke('pause_track');
  }

  static void resumeTrack() {
    FlutterBackgroundService().invoke('resume_track');
  }

  static void stopTrack() {
    FlutterBackgroundService().invoke('stop_track');
  }

  static void getStatus() {
    FlutterBackgroundService().invoke('get_status');
  }

  static Future<void> requestFlush() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      final service = FlutterBackgroundService();
      if (await service.isRunning()) {
        service.invoke('flush_buffer');
      }
    } catch (_) {}
  }
}

@pragma('vm:entry-point')
Future<bool> onIosBackground(ServiceInstance service) async {
  return true;
}

@pragma('vm:entry-point')
void onStart(ServiceInstance service) async {
    DartPluginRegistrant.ensureInitialized();

    if (service is AndroidServiceInstance) {
      service.on('setAsForeground').listen((event) {
        service.setAsForegroundService();
      });
      service.on('setAsBackground').listen((event) {
        service.setAsBackgroundService();
      });
    }

    TrackingStatus status = TrackingStatus.idle;
    int? currentTrackId;
    String currentTrackProjectId = Project.defaultProjectId;
    String currentTrackName = 'New Track';
    DateTime? trackStartTime;
    DateTime? lastResumeTime;
    Duration accumulatedDuration = Duration.zero;
    Duration accumulatedMovingTime = Duration.zero;
    double totalDistance = 0.0;
    DateTime? lastPositionTime;
    double lastAccuracy = 0.0;
    double lastSpeed = 0.0;
    int totalPointsCount = 0;

    final AdaptiveGpsEngine adaptiveEngine = AdaptiveGpsEngine(
      profile: const TrackingProfile(),
    );

    final List<TrackPoint> pointBuffer = [];
    const int maxBufferPoints = 20;

    StreamSubscription<Position>? positionSubscription;
    Timer? tickerTimer;

    // Helper to flush points to SQLite
    Future<void> flushBuffer() async {
      if (pointBuffer.isEmpty || currentTrackId == null) return;
      final pointsToFlush = List<TrackPoint>.from(pointBuffer);
      pointBuffer.clear();
      try {
        await TrackDatabase.instance.insertPointsBatch(pointsToFlush, currentTrackId!);
      } catch (e) {
        debugPrint('Error flushing points buffer: $e');
      }
    }

    // Helper to broadcast stats to UI
    void broadcastStats({TrackPoint? newPoint, SamplingMode? mode}) {
      Duration currentDuration = accumulatedDuration;
      if (status == TrackingStatus.recording && lastResumeTime != null) {
        currentDuration += DateTime.now().difference(lastResumeTime!);
      }
      final double durationHours = currentDuration.inSeconds / 3600.0;
      final double avgSpeedKmh = durationHours > 0 ? (totalDistance / 1000.0) / durationHours : 0.0;

      service.invoke('update', {
        'status': status.name,
        'track_id': currentTrackId,
        'track_name': currentTrackName,
        'distance': totalDistance,
        'duration_seconds': currentDuration.inSeconds,
        'moving_time_seconds': accumulatedMovingTime.inSeconds,
        'speed': lastSpeed,
        'speed_kmh': lastSpeed * 3.6,
        'avg_speed_kmh': avgSpeedKmh,
        'accuracy': lastAccuracy,
        'points_count': totalPointsCount,
        'sampling_mode': mode?.name,
        if (newPoint != null) 'new_point': newPoint.toMap(currentTrackId ?? 0),
      });

      if (service is AndroidServiceInstance) {
        String notifTitle = "DigiMapper Recording";
        String notifContent = "Distance: ${(totalDistance / 1000).toStringAsFixed(2)} km";
        if (status == TrackingStatus.paused) {
          notifTitle = "DigiMapper Paused";
          notifContent = "Tracking paused • ${(totalDistance / 1000).toStringAsFixed(2)} km";
        }
        service.setForegroundNotificationInfo(
          title: notifTitle,
          content: notifContent,
        );
      }
    }

    service.on('start_track').listen((event) async {
      if (status == TrackingStatus.recording) return;

      final prefs = await SharedPreferences.getInstance();
      final distanceFilter = prefs.getInt('distance_filter') ?? 0;
      final activeProjectId = event?['project_id'] as String? ??
          prefs.getString('active_project_id') ??
          Project.defaultProjectId;

      currentTrackProjectId = activeProjectId;
      currentTrackName = event?['name'] ?? 'New Track';
      trackStartTime = DateTime.now();
      lastResumeTime = DateTime.now();
      lastPositionTime = null;
      accumulatedDuration = Duration.zero;
      accumulatedMovingTime = Duration.zero;
      totalDistance = 0.0;
      lastAccuracy = 0.0;
      lastSpeed = 0.0;
      totalPointsCount = 0;
      pointBuffer.clear();
      adaptiveEngine.reset();
      status = TrackingStatus.recording;

      // 1. Insert track header into SQLite
      try {
        final track = Track(
          projectId: currentTrackProjectId,
          name: currentTrackName,
          startTime: trackStartTime!,
          distance: 0,
          duration: Duration.zero,
        );
        currentTrackId = await TrackDatabase.instance.insertTrack(track);
      } catch (e) {
        debugPrint('Error inserting track header: $e');
      }

      debugPrint('[TRACK] start_track received');
      debugPrint('[TRACK] state = RECORDING');
      debugPrint('[TRACK] trackId = $currentTrackId');

      service.invoke('track_started', {'id': currentTrackId, 'name': currentTrackName});

      // 2. Start GPS Stream with high frequency (engine handles adaptive decimation)
      debugPrint('[GPS] stream started');
      positionSubscription?.cancel();
      positionSubscription = Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: distanceFilter,
          intervalDuration: const Duration(seconds: 1),
        ),
      ).listen((Position position) async {
        if (status != TrackingStatus.recording || currentTrackId == null) return;

        debugPrint('[GPS] lat: ${position.latitude}, lon: ${position.longitude}, acc: ${position.accuracy}, spd: ${position.speed}, time: ${position.timestamp}');

        // Process through Phase 4 High Accuracy GNSS & Adaptive Engine
        final result = adaptiveEngine.processPosition(position);

        if (!result.isAccepted) {
          debugPrint('[GPS] rejected: ${result.rejectionReason}');
          return;
        }

        totalDistance = adaptiveEngine.totalDistance;
        lastAccuracy = result.accuracy;
        lastSpeed = result.speed;

        if (result.speed > 0.5 || result.distanceDelta > 1.0) {
          if (lastPositionTime != null) {
            accumulatedMovingTime += DateTime.now().difference(lastPositionTime!);
          }
          lastPositionTime = DateTime.now();
        }

        if (result.shouldRecordPoint) {
          final point = TrackPoint(
            trackId: currentTrackId,
            latitude: result.filteredLatitude,
            longitude: result.filteredLongitude,
            rawLatitude: result.rawLatitude,
            rawLongitude: result.rawLongitude,
            altitude: result.altitude,
            accuracy: result.accuracy,
            speed: result.speed,
            heading: result.heading,
            isFiltered: true,
            isOutlier: false,
            timestamp: result.timestamp,
          );

          pointBuffer.add(point);
          totalPointsCount++;

          debugPrint('[TRACKPOINT] trackId: $currentTrackId, lat: ${result.filteredLatitude}, lon: ${result.filteredLongitude}, acc: ${result.accuracy}, recorded: true, pointCount: $totalPointsCount');

          if (pointBuffer.length >= maxBufferPoints) {
            await flushBuffer();
          }

          broadcastStats(newPoint: point, mode: result.mode);
        } else {
          // Decimated / stationary point: broadcast stats without bloating DB
          broadcastStats(mode: result.mode);
        }
      }, onError: (err) {
        debugPrint('GPS stream error in BackgroundTrackingService: $err');
      });

      // 3. Start 1-sec ticker timer for duration updates
      tickerTimer?.cancel();
      tickerTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (status == TrackingStatus.recording) {
          broadcastStats();
        }
      });
    });

    service.on('pause_track').listen((event) async {
      if (status != TrackingStatus.recording) return;

      if (lastResumeTime != null) {
        accumulatedDuration += DateTime.now().difference(lastResumeTime!);
      }
      status = TrackingStatus.paused;
      adaptiveEngine.onPause();

      await flushBuffer();

      if (currentTrackId != null) {
        try {
          final currentTrack = Track(
            id: currentTrackId,
            projectId: currentTrackProjectId,
            name: currentTrackName,
            startTime: trackStartTime ?? DateTime.now(),
            distance: totalDistance,
            duration: accumulatedDuration,
          );
          await TrackDatabase.instance.updateTrack(currentTrack);
        } catch (e) {
          debugPrint('Error updating track on pause: $e');
        }
      }

      broadcastStats();
    });

    service.on('resume_track').listen((event) {
      if (status != TrackingStatus.paused) return;

      lastResumeTime = DateTime.now();
      lastPositionTime = DateTime.now();
      adaptiveEngine.onResume();
      status = TrackingStatus.recording;

      broadcastStats();
    });

    service.on('stop_track').listen((event) async {
      if (status == TrackingStatus.idle && currentTrackId == null) {
        service.stopSelf();
        return;
      }

      if (status == TrackingStatus.recording && lastResumeTime != null) {
        accumulatedDuration += DateTime.now().difference(lastResumeTime!);
      }
      status = TrackingStatus.idle;
      adaptiveEngine.reset();

      positionSubscription?.cancel();
      positionSubscription = null;
      tickerTimer?.cancel();
      tickerTimer = null;

      await flushBuffer();

      if (currentTrackId != null) {
        try {
          final finalTrack = Track(
            id: currentTrackId,
            projectId: currentTrackProjectId,
            name: currentTrackName,
            startTime: trackStartTime ?? DateTime.now(),
            endTime: DateTime.now(),
            distance: totalDistance,
            duration: accumulatedDuration,
          );
          await TrackDatabase.instance.updateTrack(finalTrack);
        } catch (e) {
          debugPrint('Error updating track on stop: $e');
        }
      }

      debugPrint('[TRACK] stop_track received');
      debugPrint('[TRACK] state = IDLE');
      debugPrint('[TRACK] buffer flushed, track finalized: id=$currentTrackId, distance=$totalDistance, points=$totalPointsCount');

      service.invoke('track_stopped', {
        'track_id': currentTrackId,
        'distance': totalDistance,
        'duration_seconds': accumulatedDuration.inSeconds,
        'points_count': totalPointsCount,
      });

      currentTrackId = null;
      pointBuffer.clear();
      service.stopSelf();
    });

    service.on('get_status').listen((event) async {
      await flushBuffer();
      broadcastStats();
      service.invoke('buffer_flushed', {'track_id': currentTrackId});
    });

    service.on('flush_buffer').listen((event) async {
      await flushBuffer();
      broadcastStats();
      service.invoke('buffer_flushed', {'track_id': currentTrackId});
    });

    service.on('resync_request').listen((event) async {
      await flushBuffer();
      broadcastStats();
      service.invoke('buffer_flushed', {'track_id': currentTrackId});
    });
  }

