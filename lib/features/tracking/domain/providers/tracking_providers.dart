import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/track.dart';
import '../services/background_tracking_service.dart';
import '../../data/track_database.dart';
import '../../../projects/domain/providers/project_providers.dart';
import '../services/track_quality_engine.dart';
import '../../../auth/domain/providers/auth_providers.dart';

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
  final List<TrackPoint>? _cleanPointsCached;
  final List<LatLng>? _cleanPolylineCached;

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
    List<TrackPoint>? cleanPoints,
    List<LatLng>? cleanPolyline,
  }) : _cleanPointsCached = cleanPoints,
       _cleanPolylineCached = cleanPolyline;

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
      points = const [],
      _cleanPointsCached = const [],
      _cleanPolylineCached = const [];

  bool get isRecording => status == TrackingStatus.recording;
  bool get isPaused => status == TrackingStatus.paused;
  bool get isIdle => status == TrackingStatus.idle;

  /// Derived high-quality track points with spikes & anomalies filtered out.
  /// Uses cached derived list when available to prevent repeated O(N) calculations.
  /// RAW points remain completely intact in [points].
  List<TrackPoint> get cleanPoints =>
      _cleanPointsCached ?? TrackQualityEngine.instance.cleanPoints(points);

  /// Derived continuous polyline coordinates for map canvas rendering.
  /// Uses cached coordinates when available for zero-allocation frame rendering.
  List<LatLng> get cleanPolyline =>
      _cleanPolylineCached ??
      cleanPoints.map((p) => LatLng(p.latitude, p.longitude)).toList();
}

/// Why a tracking session could not be started.
enum TrackingStartFailure {
  trialAccessDenied,
  locationServiceDisabled,
  locationPermissionDenied,
  notificationPermissionDenied,
  backgroundLocationDenied,
  serviceStartFailed,
}

/// Outcome of [TrackingStatsNotifier.start].
class TrackingStartResult {
  final TrackingStartFailure? failure;

  const TrackingStartResult.started() : failure = null;
  const TrackingStartResult.failed(TrackingStartFailure reason)
    : failure = reason;

  bool get isStarted => failure == null;

  /// User-facing explanation, or null when tracking started.
  String? get message {
    switch (failure) {
      case null:
        return null;
      case TrackingStartFailure.trialAccessDenied:
        return 'Lisensi trial tidak aktif. Ajukan permohonan trial baru untuk merekam jejak.';
      case TrackingStartFailure.locationServiceDisabled:
        return 'GPS/Lokasi belum aktif. Aktifkan lokasi dengan mode akurasi tinggi sebelum memulai perekaman.';
      case TrackingStartFailure.locationPermissionDenied:
        return 'Izin lokasi diperlukan untuk merekam jejak.';
      case TrackingStartFailure.notificationPermissionDenied:
        return 'Izin notifikasi diperlukan agar perekaman tetap berjalan di background.';
      case TrackingStartFailure.backgroundLocationDenied:
        return 'Pilih izin lokasi "Izinkan sepanjang waktu" agar jejak tidak terputus saat layar mati.';
      case TrackingStartFailure.serviceStartFailed:
        return 'Layanan perekaman gagal dijalankan. Coba lagi.';
    }
  }
}

final hasShownStartupChecklistProvider = StateProvider<bool>((ref) => false);
final hasSkippedRecommendedPermissionsProvider = StateProvider<bool>((ref) => false);

final tracksProvider = FutureProvider.autoDispose<List<Track>>((ref) async {
  final activeProjectId = ref.watch(activeProjectIdProvider);
  return await TrackDatabase.instance.getTracksByProject(activeProjectId);
});

class TrackGeometryData {
  final Track track;
  final List<TrackPoint> points;
  final List<TrackEvent> events;

  const TrackGeometryData({
    required this.track,
    required this.points,
    required this.events,
  });

  Track toPopulatedTrack() => Track(
        id: track.id,
        projectId: track.projectId,
        name: track.name,
        startTime: track.startTime,
        endTime: track.endTime,
        distance: track.distance,
        duration: track.duration,
        points: points,
        events: events,
        uuid: track.uuid,
        version: track.version,
        updatedAt: track.updatedAt,
        deletedAt: track.deletedAt,
        syncStatus: track.syncStatus,
        syncedAt: track.syncedAt,
      );
}

/// Cached per-track geometry loader (points + pause/resume events) for
/// multi-track rendering & combined bounds calculation without repeated SQLite
/// queries across frame rebuilds.
final trackGeometryProvider =
    FutureProvider.family<TrackGeometryData?, int>((ref, trackId) async {
  final tracks = await ref.watch(tracksProvider.future);
  Track? match;
  for (final t in tracks) {
    if (t.id == trackId) {
      match = t;
      break;
    }
  }
  if (match == null) return null;
  final points = await TrackDatabase.instance.getPointsForTrack(trackId);
  final events = await TrackDatabase.instance.getEventsForTrack(trackId);
  return TrackGeometryData(track: match, points: points, events: events);
});

final trackingStatsProvider =
    StateNotifierProvider<TrackingStatsNotifier, TrackingStats>((ref) {
      return TrackingStatsNotifier(ref: ref);
    });

final selectedTrackProvider = StateProvider<Track?>((ref) => null);

/// Jeda / Lanjut moments of the track being recorded, so the live line can
/// show them too. The background service writes them; reloaded whenever the
/// recording state changes (short delay so the service has saved the event).
final activeTrackEventsProvider = FutureProvider.autoDispose<List<TrackEvent>>((ref) async {
  final key = ref.watch(trackingStatsProvider.select((s) => (s.trackId, s.status)));
  final trackId = key.$1;
  if (trackId == null) return const [];
  await Future.delayed(const Duration(milliseconds: 700));
  try {
    return await TrackDatabase.instance.getEventsForTrack(trackId);
  } catch (_) {
    return const [];
  }
});

class TrackingStatsNotifier extends StateNotifier<TrackingStats> {
  final Ref? ref;
  StreamSubscription<Map<String, dynamic>?>? _updateSubscription;
  StreamSubscription<Map<String, dynamic>?>? _stopSubscription;
  StreamSubscription<Map<String, dynamic>?>? _startSubscription;
  bool _isResyncing = false;
  Future<void>? _activeResyncFuture;

  TrackingStatsNotifier({this.ref, bool initListeners = true})
    : super(TrackingStats.empty()) {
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

      final distance =
          (event['distance'] as num?)?.toDouble() ?? state.distance;
      final durationSeconds =
          event['duration_seconds'] as int? ?? state.duration.inSeconds;
      final movingTimeSeconds =
          event['moving_time_seconds'] as int? ?? state.movingTime.inSeconds;
      final currentSpeed = (event['speed_kmh'] as num?)?.toDouble() ?? 0.0;
      final avgSpeed = (event['avg_speed_kmh'] as num?)?.toDouble() ?? 0.0;
      final accuracy = (event['accuracy'] as num?)?.toDouble() ?? 0.0;
      final pointCount = event['points_count'] as int? ?? state.pointCount;
      final trackId = event['track_id'] as int? ?? state.trackId;
      final trackName = event['track_name'] as String? ?? state.trackName;

      List<TrackPoint> updatedPoints = state.points;
      List<TrackPoint>? updatedCleanPoints = state._cleanPointsCached;
      List<LatLng>? updatedCleanPolyline = state._cleanPolylineCached;
      bool hasGap = false;

      // 1. Detect missing intermediate points gap (e.g. after screen sleep or process resume)
      if (trackId != null && status != TrackingStatus.idle) {
        if (state.trackId == null || state.trackId != trackId) {
          hasGap = true;
        } else if (state.points.isEmpty && pointCount > 0) {
          hasGap = true;
        } else if (pointCount > state.points.length + 1) {
          hasGap = true;
        }
      }

      if (hasGap && trackId != null) {
        // Trigger non-blocking SQLite resynchronization to restore missing points
        resyncPointsFromDatabase(trackId);
      } else if (event['new_point'] != null) {
        try {
          final newPt = TrackPoint.fromMap(
            Map<String, dynamic>.from(event['new_point']),
          );
          final bool isDuplicate =
              updatedPoints.isNotEmpty &&
              ((updatedPoints.last.id != null &&
                      newPt.id != null &&
                      updatedPoints.last.id == newPt.id) ||
                  (updatedPoints.last.latitude == newPt.latitude &&
                      updatedPoints.last.longitude == newPt.longitude &&
                      updatedPoints.last.timestamp == newPt.timestamp));

          if (!isDuplicate) {
            updatedPoints = [...state.points, newPt];
            // Compute clean points & polyline once outside of widget build phase
            updatedCleanPoints = TrackQualityEngine.instance.cleanPoints(
              updatedPoints,
            );
            updatedCleanPolyline = updatedCleanPoints
                .map((p) => LatLng(p.latitude, p.longitude))
                .toList();
          }
          debugPrint(
            '[SERVICE EVENT] update: trackId=$trackId, newPoint=(${newPt.latitude}, ${newPt.longitude}), pointCount=$pointCount, totalPoints=${updatedPoints.length}, distance=${distance.toStringAsFixed(1)}m',
          );
        } catch (e) {
          debugPrint('Error parsing point from service: $e');
        }
      }

      // LEVEL 1 OPTIMIZATION: If no new point arrived, reuse previous cleanPoints & cleanPolyline cache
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
        pointCount: max(pointCount, updatedPoints.length),
        points: updatedPoints,
        cleanPoints: updatedCleanPoints ?? state.cleanPoints,
        cleanPolyline: updatedCleanPolyline ?? state.cleanPolyline,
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
        cleanPoints: const [],
        cleanPolyline: const [],
      );
      ref?.invalidate(tracksProvider);
    });

    _stopSubscription = service.on('track_stopped').listen((event) {
      handleTrackStopped();
    });

    // Request initial state from background service if already running
    BackgroundTrackingService.getStatus();
  }

  /// Resets live recording state and refreshes [tracksProvider] so saved tracks
  /// appear immediately in Data > Track without restarting the app.
  @visibleForTesting
  void handleTrackStopped() {
    state = TrackingStats.empty();
    ref?.invalidate(tracksProvider);
  }

  /// Reconciles and hydrates active track points from the SQLite database.
  /// Used upon app resume, screen on, or whenever a desync gap is detected.
  Future<void> resyncPointsFromDatabase([int? targetTrackId]) async {
    final int? trackId = targetTrackId ?? state.trackId;
    if (trackId == null) return;
    if (_isResyncing) {
      return _activeResyncFuture;
    }

    _isResyncing = true;
    final completer = Completer<void>();
    _activeResyncFuture = completer.future;

    try {
      // 1. Request background service to flush pending buffer points to SQLite
      await BackgroundTrackingService.requestFlush();

      // 2. Query complete persisted points from SQLite
      final persistedPoints = await TrackDatabase.instance.getPointsForTrack(
        trackId,
      );

      // 3. Merge with state.points to safeguard against points arriving via stream during query
      final Set<String> seenKeys = {};
      final List<TrackPoint> merged = [];

      for (final p in persistedPoints) {
        final key =
            '${p.latitude.toStringAsFixed(7)}_${p.longitude.toStringAsFixed(7)}_${p.timestamp.millisecondsSinceEpoch}';
        if (seenKeys.add(key)) {
          merged.add(p);
        }
      }

      for (final p in state.points) {
        final key =
            '${p.latitude.toStringAsFixed(7)}_${p.longitude.toStringAsFixed(7)}_${p.timestamp.millisecondsSinceEpoch}';
        if (seenKeys.add(key)) {
          merged.add(p);
        }
      }

      merged.sort((a, b) => a.timestamp.compareTo(b.timestamp));

      final int resolvedCount = max(state.pointCount, merged.length);

      // Compute clean points and clean polyline once during hydration
      final clean = TrackQualityEngine.instance.cleanPoints(merged);
      final poly = clean.map((p) => LatLng(p.latitude, p.longitude)).toList();

      state = TrackingStats(
        status: state.status,
        trackId: trackId,
        trackName: state.trackName,
        distance: state.distance,
        duration: state.duration,
        movingTime: state.movingTime,
        currentSpeed: state.currentSpeed,
        avgSpeed: state.avgSpeed,
        currentAccuracy: state.currentAccuracy,
        pointCount: resolvedCount,
        points: merged,
        cleanPoints: clean,
        cleanPolyline: poly,
      );

      debugPrint(
        '[TRACK RESYNC] Completed for trackId=$trackId: hydrated ${merged.length} points from SQLite.',
      );
    } catch (e) {
      debugPrint(
        '[TRACK RESYNC] Error resyncing points for trackId=$trackId: $e',
      );
    } finally {
      _isResyncing = false;
      _activeResyncFuture = null;
      completer.complete();
    }
  }

  /// Everything background tracking needs must be in place BEFORE the
  /// foreground service starts. Without "allow all the time" location access
  /// Android gives no fixes to a tracking service that is restarted while the
  /// app is in the background (after the system killed it, for example), which
  /// shows up as a cut track. So a missing prerequisite blocks the start
  /// instead of being silently skipped.
  Future<({TrackingStartFailure? failure, bool hasActivityPermission})>
      _checkBackgroundTrackingReady({bool promptOptionalActivity = true}) async {
    var hasActivityPermission = false;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return (
          failure: TrackingStartFailure.locationServiceDisabled,
          hasActivityPermission: false,
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return (
          failure: TrackingStartFailure.locationPermissionDenied,
          hasActivityPermission: false,
        );
      }

      if (Platform.isAndroid) {
        final notificationStatus = await Permission.notification.request();
        if (!notificationStatus.isGranted) {
          return (
            failure: TrackingStartFailure.notificationPermissionDenied,
            hasActivityPermission: false,
          );
        }

        // Requested after foreground location on purpose: Android only offers
        // "allow all the time" once foreground location has been granted.
        final backgroundStatus = await Permission.locationAlways.request();
        if (!backgroundStatus.isGranted) {
          return (
            failure: TrackingStartFailure.backgroundLocationDenied,
            hasActivityPermission: false,
          );
        }

        // Activity Recognition is optional: denial never crashes or blocks
        // tracking; the service falls back to GPS-based movement detection.
        try {
          final activityStatus = promptOptionalActivity
              ? await Permission.activityRecognition.request()
              : await Permission.activityRecognition.status;
          hasActivityPermission = activityStatus.isGranted;
        } catch (e) {
          debugPrint(
            '[TRACKING PERMISSION] Activity recognition permission check failed: $e',
          );
          hasActivityPermission = false;
        }

        // Battery optimization exemption is optional: the user can turn it
        // on in Pengaturan ("Perekaman di latar belakang tanpa batasan
        // baterai"). It is never requested automatically.
      }
    } catch (e) {
      debugPrint(
        '[TRACKING PERMISSION] Error verifying background permissions: $e',
      );
      return (
        failure: TrackingStartFailure.locationPermissionDenied,
        hasActivityPermission: false,
      );
    }
    return (failure: null, hasActivityPermission: hasActivityPermission);
  }


  Future<TrackingStartResult> start(
    String trackName, {
    String? projectId,
    bool promptOptionalActivity = true,
  }) async {
    if (ref != null) {
      ref!.invalidate(licenseAccessTimeProvider);
      if (ref!.read(appGateStatusProvider) != AppGateStatus.licenseActive) {
        return const TrackingStartResult.failed(
          TrackingStartFailure.trialAccessDenied,
        );
      }
      final license =
          ref!.read(currentLicenseProvider).valueOrNull ??
          ref!.read(offlineEntitlementVerificationProvider).valueOrNull?.license;
      await BackgroundTrackingService.setTrialDeadline(
        license?.isTrial == true ? license?.expiresAt : null,
      );
    }
    // 1. Verify required background tracking permissions
    var hasActivityPermission = false;
    if (Platform.isAndroid || Platform.isIOS) {
      final readiness = await _checkBackgroundTrackingReady(
        promptOptionalActivity: promptOptionalActivity,
      );
      if (readiness.failure != null) {
        return TrackingStartResult.failed(readiness.failure!);
      }
      hasActivityPermission = readiness.hasActivityPermission;
    }

    // 2. Set recording state and launch background tracking service
    final effectiveProjectId = projectId ?? ref?.read(activeProjectIdProvider);
    state = TrackingStats(
      status: TrackingStatus.recording,
      trackName: trackName,
      points: const [],
      cleanPoints: const [],
      cleanPolyline: const [],
    );
    final started = await BackgroundTrackingService.startTrack(
      name: trackName,
      projectId: effectiveProjectId,
      hasActivityPermission: hasActivityPermission,
    );
    if (!started) {
      // Nothing is recording: do not leave the UI in a fake "recording" state.
      state = TrackingStats.empty();
      return const TrackingStartResult.failed(
        TrackingStartFailure.serviceStartFailed,
      );
    }
    return const TrackingStartResult.started();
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
      cleanPoints: state.cleanPoints,
      cleanPolyline: state.cleanPolyline,
    );
  }

  void resume() {
    if (ref != null) {
      ref!.invalidate(licenseAccessTimeProvider);
      if (ref!.read(appGateStatusProvider) != AppGateStatus.licenseActive) {
        return;
      }
    }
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
      cleanPoints: state.cleanPoints,
      cleanPolyline: state.cleanPolyline,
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
