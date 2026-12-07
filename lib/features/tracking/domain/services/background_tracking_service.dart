import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_activity_recognition/flutter_activity_recognition.dart' as ar;
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/track_database.dart';
import '../../../../core/services/user_storage.dart';
import '../models/track.dart';
import '../engine/adaptive_gps_engine.dart';
import '../engine/telematics_state_machine.dart';
import '../engine/tracking_profile.dart';
import '../../../projects/domain/models/project.dart';

enum GpsPowerMode { moving, stationary }

/// Location request for the tracking service's GPS stream.
///
/// The stream is a plain Geolocator subscription inside the service isolate.
/// It deliberately has NO `foregroundNotificationConfig`: with that option
/// Geolocator runs a second foreground service of its own and ties the wake
/// lock to the stream, so every stream restart (power-mode switch, watchdog
/// recovery) tears both down and has to re-enter foreground mode while the
/// app is in the background, which Android may refuse. The tracking
/// foreground service started by [BackgroundTrackingService.startTrack]
/// already owns the notification and a partial wake lock for the whole
/// session, so the stream can be restarted freely underneath it.
LocationSettings trackingLocationSettings({
  required Duration interval,
  required int distanceFilter,
  bool forceLocationManager = false,
}) {
  if (Platform.isAndroid) {
    return AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: distanceFilter,
      intervalDuration: interval,
      forceLocationManager: forceLocationManager,
    );
  }
  if (Platform.isIOS || Platform.isMacOS) {
    return AppleSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      activityType: ActivityType.fitness,
      distanceFilter: distanceFilter,
      pauseLocationUpdatesAutomatically: false,
      showBackgroundLocationIndicator: true,
      allowBackgroundLocationUpdates: true,
    );
  }
  return LocationSettings(
    accuracy: LocationAccuracy.bestForNavigation,
    distanceFilter: distanceFilter,
  );
}

@pragma('vm:entry-point')
class BackgroundTrackingService {
  static const String channelId = 'geotrack_tracking';
  static const String channelName = 'DigiMapper Tracking';
  static const String checkpointKey = 'active_tracking_session_checkpoint';
  static const String trialDeadlineKey = 'trial_tracking_deadline_ms';
  static const String hasActivityPermissionKey = 'tracking_has_activity_permission';

  static Future<void> setTrialDeadline(DateTime? deadline) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    final prefs = await SharedPreferences.getInstance();
    if (deadline == null) {
      await prefs.remove(trialDeadlineKey);
    } else {
      await prefs.setInt(trialDeadlineKey, deadline.millisecondsSinceEpoch);
    }
    FlutterBackgroundService().invoke('trial_deadline', {
      'deadline_ms': deadline?.millisecondsSinceEpoch,
    });
  }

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
            AndroidFlutterLocalNotificationsPlugin
          >()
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

  static Future<bool> startTrack({
    required String name,
    String? projectId,
    bool hasActivityPermission = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await prefs.setBool(hasActivityPermissionKey, hasActivityPermission);
    final deadline = prefs.getInt(trialDeadlineKey);
    if (deadline != null && DateTime.now().millisecondsSinceEpoch >= deadline) {
      return false;
    }
    final service = FlutterBackgroundService();
    bool isRunning = await service.isRunning();
    if (!isRunning) {
      // The service isolate announces 'service_ready' once session recovery is
      // done and every command listener is bound. Waiting for that (instead of
      // a fixed delay) keeps 'start_track' from being dropped on a slow start.
      final ready = Completer<void>();
      final readySubscription = service.on('service_ready').listen((_) {
        if (!ready.isCompleted) ready.complete();
      });
      try {
        isRunning = await service.startService();
        if (isRunning) {
          await ready.future.timeout(
            const Duration(seconds: 8),
            onTimeout: () {},
          );
        }
      } finally {
        await readySubscription.cancel();
      }
    }
    if (isRunning) {
      service.invoke('start_track', {
        'name': name,
        'project_id': projectId,
        'trial_deadline_ms': deadline,
        'has_activity_permission': hasActivityPermission,
      });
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

  /// Asks the service to write its pending points to SQLite and waits (up to
  /// [timeout]) for its 'buffer_flushed' confirmation, so a caller that reads
  /// the track right afterwards sees the newest points.
  static Future<void> requestFlush({
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      final service = FlutterBackgroundService();
      if (!await service.isRunning()) return;

      final flushed = Completer<void>();
      final flushedSubscription = service.on('buffer_flushed').listen((_) {
        if (!flushed.isCompleted) flushed.complete();
      });
      try {
        service.invoke('flush_buffer');
        await flushed.future.timeout(timeout, onTimeout: () {});
      } finally {
        await flushedSubscription.cancel();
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
  // Last point written to the track, used as the location of a Jeda.
  TrackPoint? lastRecordedPoint;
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
  final TelematicsStateMachine telematics = TelematicsStateMachine();

  final List<TrackPoint> pointBuffer = [];
  const int maxBufferPoints = 20;
  bool isFlushing = false;
  Future<void>? flushInFlight;
  Future<bool>? stopInFlight;
  DateTime? trialDeadline;
  bool finalizationPending = false;
  bool recoveringSession = true;
  Timer? trialTimer;
  late final Future<bool> Function() finishTrack;

  bool trialExpired() =>
      trialDeadline != null && !DateTime.now().isBefore(trialDeadline!);

  void checkTrialExpiry() {
    if (recoveringSession) return;
    if ((trialExpired() || finalizationPending) && currentTrackId != null) {
      unawaited(finishTrack());
    }
  }

  StreamSubscription<Position>? positionSubscription;
  StreamSubscription<ar.Activity>? activitySubscription;
  Timer? tickerTimer;
  Timer? hbdTimer;

  int currentDistanceFilter = 0;
  GpsPowerMode currentPowerMode = GpsPowerMode.moving;
  DateTime? stationaryStartTime;
  const Duration stationaryHoldThreshold = Duration(seconds: 15);

  DateTime? lastFixReceivedTime;
  Timer? watchdogTimer;
  DateTime? lastRestartAttemptTime;
  const Duration watchdogCheckInterval = Duration(seconds: 5);
  const Duration watchdogTimeout = Duration(seconds: 20);
  const Duration stationaryWatchdogTimeout = Duration(seconds: 45);
  const Duration minRestartInterval = Duration(seconds: 5);

  // Fallback location source: when two stream restarts in a row bring no fix,
  // switch between the fused provider and Android's LocationManager.
  bool useLocationManager = false;
  int stalledRecoveries = 0;

  late final void Function() startGpsStream;
  late final void Function(String reason) recoverGpsStream;
  late final void Function(GpsPowerMode newMode) setGpsPowerMode;
  late final void Function() startHbdTimer;
  late final void Function() stopHbdTimer;
  late final void Function() enterConfirmedStationary;
  late final void Function() exitConfirmedStationary;
  late final void Function() startActivityStream;
  late final void Function() stopActivityStream;

  // Helper: Serialize TrackPoint for checkpoint JSON
  Map<String, dynamic> pointToCheckpointMap(TrackPoint p, int trackId) {
    return {
      'track_id': trackId,
      'latitude': p.latitude,
      'longitude': p.longitude,
      'raw_latitude': p.rawLatitude,
      'raw_longitude': p.rawLongitude,
      'altitude': p.altitude,
      'accuracy': p.accuracy,
      'speed': p.speed,
      'heading': p.heading,
      'is_filtered': p.isFiltered ? 1 : 0,
      'is_outlier': p.isOutlier ? 1 : 0,
      'event_type': p.eventType,
      'timestamp': p.timestamp.toIso8601String(),
    };
  }

  // Helper: Deserialize TrackPoint from checkpoint JSON
  TrackPoint pointFromCheckpointMap(
    Map<String, dynamic> m,
    int defaultTrackId,
  ) {
    return TrackPoint(
      trackId: m['track_id'] as int? ?? defaultTrackId,
      latitude: (m['latitude'] as num).toDouble(),
      longitude: (m['longitude'] as num).toDouble(),
      rawLatitude: (m['raw_latitude'] as num?)?.toDouble(),
      rawLongitude: (m['raw_longitude'] as num?)?.toDouble(),
      altitude: (m['altitude'] as num?)?.toDouble(),
      accuracy: (m['accuracy'] as num?)?.toDouble(),
      speed: (m['speed'] as num?)?.toDouble(),
      heading: (m['heading'] as num?)?.toDouble(),
      isFiltered: m['is_filtered'] == null || m['is_filtered'] == 1,
      isOutlier: (m['is_outlier'] ?? 0) == 1,
      eventType: (m['event_type'] as String?) ?? 'FRI',
      timestamp: DateTime.parse(m['timestamp'] as String),
    );
  }

  // Helper: Save active session metadata & durable pending points to SharedPreferences
  Future<void> saveCheckpoint({List<TrackPoint>? pendingSnapshot}) async {
    if (currentTrackId == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final pointsList = (pendingSnapshot ?? pointBuffer)
          .map((p) => pointToCheckpointMap(p, currentTrackId!))
          .toList();

      final checkpointData = {
        'version': 1,
        'track_id': currentTrackId,
        'project_id': currentTrackProjectId,
        'track_name': currentTrackName,
        'status': status.name,
        'trial_deadline_ms': trialDeadline?.millisecondsSinceEpoch,
        'finalization_pending': finalizationPending,
        'start_time': trackStartTime?.toIso8601String(),
        'last_resume_time': lastResumeTime?.toIso8601String(),
        'accumulated_duration_ms': accumulatedDuration.inMilliseconds,
        'accumulated_moving_time_ms': accumulatedMovingTime.inMilliseconds,
        'total_distance': totalDistance,
        'total_points_count': totalPointsCount,
        'power_mode': currentPowerMode.name,
        'has_activity_permission': telematics.hasActivityPermission,
        'updated_at': DateTime.now().toIso8601String(),
        'pending_points': pointsList,
      };

      await prefs.setString(
        BackgroundTrackingService.checkpointKey,
        jsonEncode(checkpointData),
      );
    } catch (e) {
      debugPrint('[CHECKPOINT] Error saving checkpoint: $e');
    }
  }

  // Helper: Clear active session checkpoint upon normal stop
  Future<void> clearCheckpoint() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(BackgroundTrackingService.checkpointKey);
      debugPrint('[CHECKPOINT] Cleared active tracking session checkpoint.');
    } catch (e) {
      debugPrint('[CHECKPOINT] Error clearing checkpoint: $e');
    }
  }

  // Helper to flush points to SQLite with Safe Buffer Retention & Retry
  Future<void> flushBuffer() async {
    if (isFlushing) {
      await flushInFlight;
      return;
    }
    if (pointBuffer.isEmpty || currentTrackId == null) return;
    isFlushing = true;
    final completion = Completer<void>();
    flushInFlight = completion.future;
    final int countToFlush = pointBuffer.length;
    final List<TrackPoint> pointsToFlush = pointBuffer.sublist(0, countToFlush);

    try {
      await TrackDatabase.instance.insertPointsBatch(
        pointsToFlush,
        currentTrackId!,
      );

      // SAFE BUFFER RETENTION: Only remove the exact slice that was successfully inserted
      if (pointBuffer.length >= countToFlush) {
        pointBuffer.removeRange(0, countToFlush);
      } else {
        pointBuffer.clear();
      }
      debugPrint(
        '[FLUSH SUCCESS] Persisted $countToFlush points to SQLite. Remaining in buffer: ${pointBuffer.length}',
      );

      // Update checkpoint: remove persisted points from pending_points
      await saveCheckpoint();
    } catch (e) {
      debugPrint(
        '[FLUSH FAILED] Error flushing points buffer: $e. Retaining $countToFlush points in buffer for next retry.',
      );
      // Do NOT remove anything from pointBuffer. It will be retried on next flush.
    } finally {
      isFlushing = false;
      completion.complete();
      flushInFlight = null;
    }
  }

  // Helper to broadcast stats to UI
  void broadcastStats({TrackPoint? newPoint, SamplingMode? mode}) {
    Duration currentDuration = accumulatedDuration;
    if (status == TrackingStatus.recording && lastResumeTime != null) {
      currentDuration += DateTime.now().difference(lastResumeTime!);
    }
    final double durationHours = currentDuration.inSeconds / 3600.0;
    final double avgSpeedKmh = durationHours > 0
        ? (totalDistance / 1000.0) / durationHours
        : 0.0;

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
      String notifContent =
          "Distance: ${(totalDistance / 1000).toStringAsFixed(2)} km";
      if (status == TrackingStatus.paused) {
        notifTitle = "DigiMapper Paused";
        notifContent =
            "Tracking paused • ${(totalDistance / 1000).toStringAsFixed(2)} km";
      }
      service.setForegroundNotificationInfo(
        title: notifTitle,
        content: notifContent,
      );
    }
  }

  void startWatchdog() {
    watchdogTimer?.cancel();
    lastFixReceivedTime = DateTime.now();
    watchdogTimer = Timer.periodic(watchdogCheckInterval, (_) {
      if (status != TrackingStatus.recording || currentTrackId == null) return;
      if (lastFixReceivedTime != null) {
        final effectiveTimeout = currentPowerMode == GpsPowerMode.stationary
            ? stationaryWatchdogTimeout
            : watchdogTimeout;
        final timeSinceLastFix = DateTime.now().difference(
          lastFixReceivedTime!,
        );
        if (timeSinceLastFix >= effectiveTimeout) {
          debugPrint(
            '[GPS WATCHDOG] Stalled: no GPS fix for ${timeSinceLastFix.inSeconds}s (>= ${effectiveTimeout.inSeconds}s). Triggering recovery...',
          );
          stalledRecoveries++;
          if (stalledRecoveries >= 2) {
            useLocationManager = !useLocationManager;
            stalledRecoveries = 0;
            debugPrint(
              '[GPS WATCHDOG] Still no fix after restart. Switching location source to ${useLocationManager ? "LocationManager" : "fused provider"}.',
            );
          }
          recoverGpsStream(
            'Watchdog timeout (${timeSinceLastFix.inSeconds}s without fix)',
          );
        }
      }
    });
  }

  void stopWatchdog() {
    watchdogTimer?.cancel();
    watchdogTimer = null;
    lastFixReceivedTime = null;
  }

  stopHbdTimer = () {
    hbdTimer?.cancel();
    hbdTimer = null;
  };

  startHbdTimer = () {
    stopHbdTimer();
    hbdTimer = Timer.periodic(TelematicsStateMachine.heartbeatInterval, (_) async {
      if (status != TrackingStatus.recording ||
          currentTrackId == null ||
          !telematics.isConfirmedStationary) {
        return;
      }
      final hbdPoint = telematics.buildHeartbeatPoint(trackId: currentTrackId!);
      if (hbdPoint == null) return;
      try {
        await flushBuffer();
        final inserted = await TrackDatabase.instance.recordHeartbeatPoint(
          hbdPoint,
          currentTrackId!,
        );
        if (inserted) {
          totalPointsCount++;
        }
        await saveCheckpoint();
        broadcastStats(mode: SamplingMode.stationary);
      } catch (e) {
        debugPrint('[HBD] Failed recording heartbeat point: $e');
      }
    });
  };

  enterConfirmedStationary = () {
    if (status != TrackingStatus.recording || currentTrackId == null) return;
    adaptiveEngine.resetVelocity();
    lastSpeed = 0.0;
    stationaryStartTime = DateTime.now();
    setGpsPowerMode(GpsPowerMode.stationary);
    startHbdTimer();
    broadcastStats(mode: SamplingMode.stationary);
  };

  exitConfirmedStationary = () {
    stopHbdTimer();
    stationaryStartTime = null;
    if (status == TrackingStatus.recording && currentTrackId != null) {
      setGpsPowerMode(GpsPowerMode.moving);
    }
  };

  stopActivityStream = () {
    try {
      activitySubscription?.cancel();
    } catch (_) {}
    activitySubscription = null;
  };

  startActivityStream = () {
    stopActivityStream();
    if (!telematics.hasActivityPermission) {
      debugPrint(
        '[ACTIVITY] Permission not granted; using GPS-based fallback detection.',
      );
      return;
    }
    try {
      activitySubscription = ar.FlutterActivityRecognition.instance.activityStream
          .listen(
            (ar.Activity activity) {
              if (status != TrackingStatus.recording || currentTrackId == null) {
                return;
              }
              final transition = telematics.onActivity(
                activity,
                lastSpeedMps: lastSpeed,
                lastRecordedPoint: lastRecordedPoint,
              );
              if (transition.enteredStationary) {
                debugPrint(
                  '[TELEMATICS] Confirmed STILL >= 15s -> entering Location Pinning & HBD mode.',
                );
                enterConfirmedStationary();
              } else if (transition.exitedStationary) {
                debugPrint(
                  '[TELEMATICS] Activity ${activity.type.name} detected -> waking to IGN_ON / MOVING mode.',
                );
                exitConfirmedStationary();
              }
            },
            onError: (err) {
              debugPrint(
                '[ACTIVITY] Stream error ($err). Falling back to GPS-based detection.',
              );
              telematics.hasActivityPermission = false;
              telematics.reset(hasActivityPermission: false);
              stopHbdTimer();
              stopActivityStream();
            },
          );
    } catch (e) {
      debugPrint(
        '[ACTIVITY] Failed to start activity stream ($e). Using GPS-based fallback.',
      );
      telematics.hasActivityPermission = false;
      stopActivityStream();
    }
  };

  setGpsPowerMode = (GpsPowerMode newMode) {
    if (currentPowerMode == newMode) return;
    if (status != TrackingStatus.recording || currentTrackId == null) return;

    currentPowerMode = newMode;
    debugPrint(
      '[GPS POWER MODE] Switched to: ${newMode == GpsPowerMode.moving ? "MOVING (1s)" : "STATIONARY (15s)"}',
    );

    // Recreate GPS stream with new intervalDuration
    startGpsStream();
  };

  recoverGpsStream = (String reason) {
    if (status != TrackingStatus.recording || currentTrackId == null) return;
    final now = DateTime.now();
    if (lastRestartAttemptTime != null &&
        now.difference(lastRestartAttemptTime!) < minRestartInterval) {
      debugPrint(
        '[GPS RECOVERY] Throttled: restart requested ($reason) but minimum debounce interval (5s) not elapsed.',
      );
      return;
    }
    lastRestartAttemptTime = now;
    lastFixReceivedTime = now;
    currentPowerMode = GpsPowerMode.moving;
    stationaryStartTime = null;

    debugPrint(
      '[GPS RECOVERY] Executing self-healing stream recreation. Reason: $reason',
    );
    try {
      positionSubscription?.cancel();
    } catch (e) {
      debugPrint('[GPS RECOVERY] Error cancelling existing subscription: $e');
    }
    positionSubscription = null;

    // Reset temporal deltas in adaptive engine to avoid false jumps upon stream reconnection
    adaptiveEngine.onResume();

    startGpsStream();
  };

  startGpsStream = () {
    positionSubscription?.cancel();
    final Duration activeInterval = (currentPowerMode == GpsPowerMode.moving)
        ? const Duration(seconds: 1)
        : const Duration(seconds: 15);

    debugPrint(
      '[GPS] stream started (Mode: ${currentPowerMode.name.toUpperCase()}, Interval: ${activeInterval.inSeconds}s, Source: ${useLocationManager ? "LocationManager" : "fused"}, distanceFilter: $currentDistanceFilter)',
    );
    positionSubscription =
        Geolocator.getPositionStream(
          locationSettings: trackingLocationSettings(
            interval: activeInterval,
            distanceFilter: currentDistanceFilter,
            forceLocationManager: useLocationManager,
          ),
        ).listen(
          (Position position) async {
            if (trialExpired() || finalizationPending) {
              checkTrialExpiry();
              return;
            }
            lastFixReceivedTime = DateTime.now();
            stalledRecoveries = 0;
            if (status != TrackingStatus.recording || currentTrackId == null) {
              return;
            }

            debugPrint(
              '[GPS] lat: ${position.latitude}, lon: ${position.longitude}, acc: ${position.accuracy}, spd: ${position.speed}, time: ${position.timestamp}',
            );

            // If confirmed stationary (Location Pinning), check GPS OR-wake condition first.
            if (telematics.isConfirmedStationary) {
              final pinnedCheck = adaptiveEngine.processPosition(
                position,
                isConfirmedStationary: true,
              );
              if (!pinnedCheck.isAccepted) {
                debugPrint('[GPS] rejected while pinned: ${pinnedCheck.rejectionReason}');
                return;
              }
              final wokeByGps = telematics.evaluateGpsWakeUp(
                position,
                isValidAndNotOutlier: true,
              );
              if (!wokeByGps) {
                adaptiveEngine.resetVelocity();
                lastAccuracy = pinnedCheck.accuracy;
                lastSpeed = 0.0;
                broadcastStats(mode: SamplingMode.stationary);
                return;
              }
              debugPrint(
                '[TELEMATICS] GPS moved > 12m (acc <= 20m) from pinned point -> waking to IGN_ON / MOVING mode.',
              );
              exitConfirmedStationary();
            }

            // Process through Phase 4 High Accuracy GNSS & Adaptive Engine
            final forceIgnOn = telematics.hasPendingIgnOn;
            final result = adaptiveEngine.processPosition(
              position,
              isConfirmedStationary: false,
              forceRecord: forceIgnOn,
            );

            if (!result.isAccepted) {
              debugPrint('[GPS] rejected: ${result.rejectionReason}');
              return;
            }

            totalDistance = adaptiveEngine.totalDistance;
            lastAccuracy = result.accuracy;
            lastSpeed = result.speed;

            if (result.speed > 0.5 || result.distanceDelta > 1.0) {
              if (lastPositionTime != null) {
                accumulatedMovingTime += DateTime.now().difference(
                  lastPositionTime!,
                );
              }
              lastPositionTime = DateTime.now();
            }

            if (result.shouldRecordPoint) {
              final eventType = telematics.consumeRouteEventType();
              final point = TrackPoint(
                trackId: currentTrackId,
                latitude: result.filteredLatitude,
                longitude: result.filteredLongitude,
                rawLatitude: result.rawLatitude,
                rawLongitude: result.rawLongitude,
                altitude: result.altitude,
                // GPS-reported accuracy: lets the map and exports mark
                // low-quality stretches (e.g. under canopy).
                accuracy: result.rawAccuracy ?? result.accuracy,
                speed: result.speed,
                heading: result.heading,
                isFiltered: true,
                isOutlier: false,
                eventType: eventType,
                timestamp: result.timestamp,
              );

              pointBuffer.add(point);
              lastRecordedPoint = point;
              totalPointsCount++;

              debugPrint(
                '[TRACKPOINT] trackId: $currentTrackId, event: $eventType, lat: ${result.filteredLatitude}, lon: ${result.filteredLongitude}, acc: ${result.accuracy}, recorded: true, pointCount: $totalPointsCount',
              );

              // Immediately update durable checkpoint with new pending point
              await saveCheckpoint();

              if (finalizationPending) return;

              if (pointBuffer.length >= maxBufferPoints) {
                await flushBuffer();
              }

              broadcastStats(newPoint: point, mode: result.mode);
            } else {
              // Decimated / stationary point: broadcast stats without bloating DB
              broadcastStats(mode: result.mode);
            }

            // Check if activity STILL window reached 15s (or fallback GPS stationary).
            if (telematics.checkStillHoldElapsed(
              lastSpeedMps: result.speed,
              lastRecordedPoint: lastRecordedPoint,
            )) {
              debugPrint(
                '[TELEMATICS] STILL hold >= 15s elapsed -> entering Location Pinning & HBD mode.',
              );
              enterConfirmedStationary();
            } else if (!telematics.hasActivityPermission) {
              final bool isStationaryCondition =
                  result.mode == SamplingMode.stationary ||
                  (result.speed < 0.5 && result.distanceDelta < 1.0);

              if (isStationaryCondition) {
                stationaryStartTime ??= DateTime.now();
                if (currentPowerMode == GpsPowerMode.moving &&
                    DateTime.now().difference(stationaryStartTime!) >=
                        stationaryHoldThreshold) {
                  setGpsPowerMode(GpsPowerMode.stationary);
                }
              } else {
                stationaryStartTime = null;
                if (currentPowerMode == GpsPowerMode.stationary) {
                  setGpsPowerMode(GpsPowerMode.moving);
                }
              }
            }
          },
          onError: (err) {
            debugPrint(
              '[GPS ERROR] Stream error in BackgroundTrackingService: $err. Triggering self-healing recovery...',
            );
            recoverGpsStream('Stream onError: $err');
          },
        );
  };

  // Helper: Fallback recovery from unclosed SQLite track when checkpoint is corrupt
  Future<void> fallbackSqliteRecovery() async {
    try {
      final db = await TrackDatabase.instance.database;
      final unclosed = await db.query(
        'tracks',
        where: 'end_time IS NULL',
        orderBy: 'id DESC',
        limit: 1,
      );
      if (unclosed.isNotEmpty) {
        final track = Track.fromMap(unclosed.first);
        currentTrackId = track.id;
        currentTrackProjectId = track.projectId;
        currentTrackName = track.name;
        trackStartTime = track.startTime;
        totalDistance = track.distance;
        adaptiveEngine.restoreTotalDistance(totalDistance);
        accumulatedDuration = track.duration;
        status = TrackingStatus.paused; // Default to paused for safety
        await saveCheckpoint();
        debugPrint(
          '[SESSION RECOVERY] Fallback recovered unclosed track ${track.id} from SQLite.',
        );
      } else {
        await clearCheckpoint();
      }
    } catch (e) {
      debugPrint('[SESSION RECOVERY] Fallback recovery error: $e');
    }
  }

  // Helper: Check and restore interrupted active tracking session on service start
  Future<void> checkAndRecoverInterruptedSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? checkpointJson = prefs.getString(
        BackgroundTrackingService.checkpointKey,
      );
      if (checkpointJson == null || checkpointJson.isEmpty) {
        debugPrint('[SESSION RECOVERY] No active checkpoint found.');
        return;
      }

      final Map<String, dynamic> cp;
      try {
        cp = jsonDecode(checkpointJson) as Map<String, dynamic>;
      } catch (parseErr) {
        debugPrint(
          '[SESSION RECOVERY] Corrupt checkpoint JSON: $parseErr. Checking SQLite fallback...',
        );
        await fallbackSqliteRecovery();
        return;
      }

      final int? trackId = cp['track_id'] as int?;
      final String? statusStr = cp['status'] as String?;
      if (trackId == null || statusStr == null) {
        debugPrint('[SESSION RECOVERY] Invalid checkpoint structure.');
        await clearCheckpoint();
        return;
      }

      // Verify if track exists in SQLite
      final existingTrack = await TrackDatabase.instance.getTrackById(trackId);
      if (existingTrack == null) {
        debugPrint(
          '[SESSION RECOVERY] Track $trackId not found in SQLite. Clearing stale checkpoint.',
        );
        await clearCheckpoint();
        return;
      }

      // If track is already ended in SQLite, it was finalized
      if (existingTrack.endTime != null) {
        debugPrint(
          '[SESSION RECOVERY] Track $trackId is already finalized in SQLite. Clearing stale checkpoint.',
        );
        await clearCheckpoint();
        return;
      }

      // Restore metadata
      currentTrackId = trackId;
      currentTrackProjectId =
          cp['project_id'] as String? ?? existingTrack.projectId;
      currentTrackName = cp['track_name'] as String? ?? existingTrack.name;
      trackStartTime = cp['start_time'] != null
          ? DateTime.tryParse(cp['start_time']) ?? existingTrack.startTime
          : existingTrack.startTime;
      lastResumeTime = cp['last_resume_time'] != null
          ? DateTime.tryParse(cp['last_resume_time'])
          : null;
      accumulatedDuration = Duration(
        milliseconds:
            cp['accumulated_duration_ms'] as int? ??
            (existingTrack.duration.inSeconds * 1000),
      );
      accumulatedMovingTime = Duration(
        milliseconds: cp['accumulated_moving_time_ms'] as int? ?? 0,
      );
      totalDistance =
          (cp['total_distance'] as num?)?.toDouble() ?? existingTrack.distance;
      adaptiveEngine.restoreTotalDistance(totalDistance);
      totalPointsCount = cp['total_points_count'] as int? ?? 0;
      final checkpointDeadline = cp['trial_deadline_ms'] as int?;
      if (checkpointDeadline != null) {
        trialDeadline = DateTime.fromMillisecondsSinceEpoch(checkpointDeadline);
      }
      finalizationPending = cp['finalization_pending'] == true;
      pointBuffer.clear();

      currentPowerMode =
          GpsPowerMode.moving; // Phase 2: initial mode on recovery = MOVING
      stationaryStartTime = null;
      final bool recoveredActivityPerm =
          cp['has_activity_permission'] == true ||
          prefs.getBool(BackgroundTrackingService.hasActivityPermissionKey) == true;
      telematics.reset(hasActivityPermission: recoveredActivityPerm);

      final TrackingStatus savedStatus =
          statusStr == TrackingStatus.recording.name
          ? TrackingStatus.recording
          : (statusStr == TrackingStatus.paused.name
                ? TrackingStatus.paused
                : TrackingStatus.idle);

      if (savedStatus == TrackingStatus.idle) {
        debugPrint(
          '[SESSION RECOVERY] Checkpoint status was idle. Clearing checkpoint.',
        );
        await clearCheckpoint();
        return;
      }

      // Recover pending points with duplicate protection against SQLite
      final List<dynamic>? rawPendingList =
          cp['pending_points'] as List<dynamic>?;
      if (rawPendingList != null && rawPendingList.isNotEmpty) {
        debugPrint(
          '[SESSION RECOVERY] Recovering ${rawPendingList.length} pending points for track $trackId...',
        );
        final List<TrackPoint> pendingPoints = [];
        for (final item in rawPendingList) {
          if (item is Map<String, dynamic>) {
            pendingPoints.add(pointFromCheckpointMap(item, trackId));
          }
        }

        if (pendingPoints.isNotEmpty) {
          // Query existing points in SQLite to prevent duplicates
          final existingDbPoints = await TrackDatabase.instance
              .getPointsForTrack(trackId);
          final Set<String> existingKeys = existingDbPoints
              .map((p) => '${p.trackId}_${p.timestamp.toIso8601String()}')
              .toSet();

          final List<TrackPoint> pointsToInsert = [];
          for (final p in pendingPoints) {
            final key =
                '${p.trackId ?? trackId}_${p.timestamp.toIso8601String()}';
            if (!existingKeys.contains(key)) {
              pointsToInsert.add(p);
              existingKeys.add(key);
            }
          }

          if (pointsToInsert.isNotEmpty) {
            try {
              await TrackDatabase.instance.insertPointsBatch(
                pointsToInsert,
                trackId,
              );
              debugPrint(
                '[SESSION RECOVERY] Successfully inserted ${pointsToInsert.length} pending points to SQLite.',
              );
            } catch (insertErr) {
              debugPrint(
                '[SESSION RECOVERY] Error inserting pending points: $insertErr',
              );
              pointBuffer.addAll(pointsToInsert);
            }
          }
        }
      }

      status = savedStatus;

      if (trialExpired() || finalizationPending) {
        await finishTrack();
        return;
      }

      if (status == TrackingStatus.recording) {
        lastResumeTime ??= DateTime.now();
        if (lastRecordedPoint == null && currentTrackId != null) {
          final dbPoints = await TrackDatabase.instance.getPointsForTrack(currentTrackId!);
          if (dbPoints.isNotEmpty) {
            lastRecordedPoint = dbPoints.last;
          }
        }
        await saveCheckpoint();

        debugPrint(
          '[SESSION RECOVERY] Restored active RECORDING session for track $trackId ($currentTrackName). Resuming GPS stream...',
        );

        // Start GPS Stream with high frequency (1s)
        startGpsStream();
        startActivityStream();

        // Start GPS Watchdog
        startWatchdog();

        // Start 1-sec ticker timer for duration updates, STILL check & periodic safety flush
        tickerTimer?.cancel();
        tickerTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
          if (status == TrackingStatus.recording) {
            if (telematics.checkStillHoldElapsed(
              lastSpeedMps: lastSpeed,
              lastRecordedPoint: lastRecordedPoint,
            )) {
              enterConfirmedStationary();
            }
            broadcastStats();
            if (pointBuffer.isNotEmpty && !isFlushing) {
              await flushBuffer();
            }
          }
        });
      } else if (status == TrackingStatus.paused) {
        await saveCheckpoint();
        debugPrint(
          '[SESSION RECOVERY] Restored active PAUSED session for track $trackId ($currentTrackName).',
        );
      }

      broadcastStats();
      service.invoke('track_started', {
        'id': currentTrackId,
        'name': currentTrackName,
      });
    } catch (e) {
      debugPrint(
        '[SESSION RECOVERY] Unexpected error during session recovery: $e',
      );
    }
  }

  Future<bool> finalizeTrack() async {
    if (currentTrackId == null) return true;
    finalizationPending = true;
    // Freeze collection synchronously, before any asynchronous database work.
    if (status == TrackingStatus.recording && lastResumeTime != null) {
      final now = DateTime.now();
      final end = trialDeadline != null && trialDeadline!.isBefore(now)
          ? trialDeadline!
          : now;
      if (end.isAfter(lastResumeTime!)) {
        accumulatedDuration += end.difference(lastResumeTime!);
      }
    }
    lastResumeTime = null;
    status = TrackingStatus.paused;
    await positionSubscription?.cancel();
    positionSubscription = null;
    stopActivityStream();
    stopHbdTimer();
    stopWatchdog();
    tickerTimer?.cancel();
    tickerTimer = null;
    telematics.reset();
    await saveCheckpoint();
    await flushBuffer();
    // Another flush might have been in flight when stop was requested.
    if (pointBuffer.isNotEmpty) await flushBuffer();
    try {
      if (pointBuffer.isNotEmpty) {
        throw StateError('Pending points could not be saved');
      }
      final now = DateTime.now();
      final end = trialDeadline != null && trialDeadline!.isBefore(now)
          ? trialDeadline!
          : now;
      final updated = await TrackDatabase.instance.updateTrack(
        Track(
          id: currentTrackId,
          projectId: currentTrackProjectId,
          name: currentTrackName,
          startTime: trackStartTime ?? end,
          endTime: end,
          distance: totalDistance,
          duration: accumulatedDuration,
        ),
      );
      if (updated == 0) throw StateError('Track not found during finalization');
      await clearCheckpoint();
      service.invoke('track_stopped', {
        'track_id': currentTrackId,
        'distance': totalDistance,
        'duration_seconds': accumulatedDuration.inSeconds,
        'points_count': totalPointsCount,
        'trial_expired': trialExpired(),
      });
      currentTrackId = null;
      pointBuffer.clear();
      status = TrackingStatus.idle;
      finalizationPending = false;
      trialTimer?.cancel();
      if (!recoveringSession) {
        // Give the platform channel a brief moment to dispatch `track_stopped`
        // to the UI isolate before tearing down the background engine.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        service.stopSelf();
      }
      return true;
    } catch (error) {
      // Keep the service paused and checkpoint intact; retry without collecting.
      await saveCheckpoint();
      broadcastStats();
      service.invoke('track_stop_failed', {
        'track_id': currentTrackId,
        'error': error.toString(),
      });
      return false;
    }
  }

  finishTrack = () {
    if (stopInFlight != null) return stopInFlight!;
    final operation = finalizeTrack();
    stopInFlight = operation;
    unawaited(
      operation.whenComplete(() {
        stopInFlight = null;
      }),
    );
    return operation;
  };

  final trialPrefs = await SharedPreferences.getInstance();
  await trialPrefs.reload();
  final savedDeadline = trialPrefs.getInt(
    BackgroundTrackingService.trialDeadlineKey,
  );
  trialDeadline = savedDeadline == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(savedDeadline);
  // This runs independently of the UI's lifecycle and remains active on pause.
  trialTimer = Timer.periodic(
    const Duration(seconds: 1),
    (_) => checkTrialExpiry(),
  );
  service.on('trial_deadline').listen((event) {
    // A session retains its original trial deadline; a new grant cannot silently
    // revive an old session that should already have been finalized.
    if (currentTrackId == null) {
      final millis = event?['deadline_ms'] as int?;
      trialDeadline = millis == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(millis);
    }
    checkTrialExpiry();
  });
  // Trigger interrupted session recovery check on service startup
  await checkAndRecoverInterruptedSession();
  recoveringSession = false;
  checkTrialExpiry();

  service.on('start_track').listen((event) async {
    if (currentTrackId != null || finalizationPending) return;
    // A different account may have signed in since this isolate opened its
    // database: write the new track into the current user's folder.
    if (await UserStorage.reloadActiveUid()) {
      await TrackDatabase.closeForUserSwitch();
    }
    final millis = event?['trial_deadline_ms'] as int?;
    trialDeadline = millis == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(millis);
    if (trialExpired()) {
      service.invoke('track_start_rejected', {'reason': 'TRIAL_EXPIRED'});
      return;
    }
    trialTimer?.cancel();
    trialTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => checkTrialExpiry(),
    );

    final prefs = await SharedPreferences.getInstance();
    final distanceFilter = prefs.getInt('distance_filter') ?? 0;
    final hasActivityPermission =
        event?['has_activity_permission'] as bool? ??
        prefs.getBool(BackgroundTrackingService.hasActivityPermissionKey) ??
        false;
    final activeProjectId =
        event?['project_id'] as String? ??
        prefs.getString('active_project_id') ??
        Project.defaultProjectId;

    currentDistanceFilter = distanceFilter;
    currentPowerMode = GpsPowerMode.moving;
    stationaryStartTime = null;
    useLocationManager = false;
    stalledRecoveries = 0;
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
    lastRecordedPoint = null;
    adaptiveEngine.reset();
    stopHbdTimer();
    telematics.reset(hasActivityPermission: hasActivityPermission);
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

    // 2. Persist initial active session checkpoint
    await saveCheckpoint();

    service.invoke('track_started', {
      'id': currentTrackId,
      'name': currentTrackName,
    });

    // 3. Start GPS Stream (1s) & physical activity recognition stream
    startGpsStream();
    startActivityStream();

    // 4. Start GPS Watchdog
    startWatchdog();

    // 5. Start 1-sec ticker timer for duration updates, STILL hold check & periodic safety flush
    tickerTimer?.cancel();
    tickerTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (status == TrackingStatus.recording) {
        if (telematics.checkStillHoldElapsed(
          lastSpeedMps: lastSpeed,
          lastRecordedPoint: lastRecordedPoint,
        )) {
          enterConfirmedStationary();
        }
        broadcastStats();
        if (pointBuffer.isNotEmpty && !isFlushing) {
          await flushBuffer();
        }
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
    telematics.onPause();
    stopHbdTimer();
    stopActivityStream();
    stationaryStartTime = null;
    await _recordTrackEvent(currentTrackId, TrackEventType.pause, lastRecordedPoint);

    // Cancel GPS stream to release the GPS sensor during pause
    positionSubscription?.cancel();
    positionSubscription = null;
    stopWatchdog();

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

    // Persist paused state in checkpoint (Checkpoint NOT cleared on pause)
    await saveCheckpoint();

    broadcastStats();
  });

  service.on('resume_track').listen((event) async {
    if (status != TrackingStatus.paused) return;
    if (trialExpired() || finalizationPending) {
      checkTrialExpiry();
      return;
    }

    lastResumeTime = DateTime.now();
    lastPositionTime = DateTime.now();
    await _recordTrackEvent(currentTrackId, TrackEventType.resume, null);
    adaptiveEngine.onResume();
    telematics.onResume();
    currentPowerMode = GpsPowerMode.moving;
    stationaryStartTime = null;
    status = TrackingStatus.recording;

    // Persist resume state in checkpoint
    await saveCheckpoint();

    // Restart GPS stream, Activity stream & Watchdog (Mode: MOVING 1s)
    startGpsStream();
    startActivityStream();
    startWatchdog();

    broadcastStats();
  });

  service.on('stop_track').listen((event) async {
    await finishTrack();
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

  // Session recovery is done and every command listener is bound: the UI may
  // now send 'start_track' without it being dropped.
  service.invoke('service_ready');
}

/// Stores a Jeda / Lanjut moment. Never throws: a failed write must not stop
/// pausing or resuming the recording.
Future<void> _recordTrackEvent(int? trackId, TrackEventType type, TrackPoint? at) async {
  if (trackId == null) return;
  try {
    await TrackDatabase.instance.insertTrackEvent(TrackEvent(
      trackId: trackId,
      type: type,
      timestamp: DateTime.now(),
      latitude: at?.latitude,
      longitude: at?.longitude,
    ));
  } catch (e) {
    debugPrint('[TRACK] failed to record ${type.name} event: $e');
  }
}
