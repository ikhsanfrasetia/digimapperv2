import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_activity_recognition/flutter_activity_recognition.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' hide ActivityType;
import 'package:geotrack/core/network/api_config.dart';
import 'package:geotrack/core/network/central_api_client.dart';
import 'package:geotrack/features/auth/data/auth_session_storage.dart';
import 'package:geotrack/features/auth/domain/models/auth_session.dart';
import 'package:geotrack/features/auth/domain/services/device_metadata_service.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/sync/data/central_sync_engine.dart';
import 'package:geotrack/features/sync/data/media_upload_service.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/data/track_database_v14_migration.dart';
import 'package:geotrack/features/tracking/domain/engine/adaptive_gps_engine.dart';
import 'package:geotrack/features/tracking/domain/engine/telematics_state_machine.dart';
import 'package:geotrack/features/tracking/domain/engine/tracking_profile.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/tracking/domain/services/track_quality_engine.dart';
import 'package:geotrack/features/tracking/domain/services/track_statistics.dart';
import 'package:geotrack/features/tracking/presentation/widgets/track_detail_sheet.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers/test_db_helper.dart';

Position _pos({
  required double lat,
  required double lng,
  double accuracy = 5.0,
  double speed = 0.0,
  double heading = 90.0,
  required DateTime timestamp,
}) {
  return Position(
    latitude: lat,
    longitude: lng,
    timestamp: timestamp,
    accuracy: accuracy,
    altitude: 10.0,
    altitudeAccuracy: 1.0,
    heading: heading,
    headingAccuracy: 1.0,
    speed: speed,
    speedAccuracy: 0.5,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 2 — Telematics State Machine (IGN_ON, FRI, HBD)', () {
    test('Enters fast confirmed stationary in 6s on STILL (HIGH) & speed < 0.3 and pins position', () {
      final sm = TelematicsStateMachine(hasActivityPermission: true);
      final t0 = DateTime(2026, 12, 7, 10, 0, 0);
      final lastPt = TrackPoint(
        trackId: 1,
        latitude: -6.200000,
        longitude: 106.816660,
        rawLatitude: -6.200010,
        rawLongitude: 106.816670,
        heading: 45.0,
        accuracy: 4.5,
        timestamp: t0,
      );

      // Initial STILL (HIGH) event at t0: not yet 6s.
      final tr0 = sm.onActivity(
        const Activity(ActivityType.STILL, ActivityConfidence.HIGH),
        lastSpeedMps: 0.2,
        lastRecordedPoint: lastPt,
        now: t0,
      );
      expect(tr0.enteredStationary, isFalse);
      expect(sm.isConfirmedStationary, isFalse);

      // At t0 + 5s: still under 6s threshold.
      expect(
        sm.checkStillHoldElapsed(
          lastSpeedMps: 0.2,
          lastRecordedPoint: lastPt,
          now: t0.add(const Duration(seconds: 5)),
        ),
        isFalse,
      );

      // At t0 + 6s: confirmed stationary & pinned via fast lock.
      expect(
        sm.checkStillHoldElapsed(
          lastSpeedMps: 0.2,
          lastRecordedPoint: lastPt,
          now: t0.add(const Duration(seconds: 6)),
        ),
        isTrue,
      );
      expect(sm.isConfirmedStationary, isTrue);
      expect(sm.pinnedPosition?.latitude, equals(lastPt.latitude));
      expect(sm.pinnedPosition?.longitude, equals(lastPt.longitude));

      final hbd = sm.buildHeartbeatPoint(
        trackId: 1,
        now: t0.add(const Duration(minutes: 5)),
      );
      expect(hbd, isNotNull);
      expect(hbd!.eventType, equals('HBD'));
      expect(hbd.latitude, equals(lastPt.latitude));
      expect(hbd.longitude, equals(lastPt.longitude));
    });

    test('Uses 12s stationary confirmation for STILL (MEDIUM) confidence', () {
      final sm = TelematicsStateMachine(hasActivityPermission: true);
      final t0 = DateTime(2026, 12, 7, 10, 0, 0);
      final lastPt = TrackPoint(
        trackId: 1,
        latitude: -6.200000,
        longitude: 106.816660,
        timestamp: t0,
      );

      sm.onActivity(
        const Activity(ActivityType.STILL, ActivityConfidence.MEDIUM),
        lastSpeedMps: 0.1,
        lastRecordedPoint: lastPt,
        now: t0,
      );

      // At 6s & 11s: MEDIUM confidence must wait until 12s.
      expect(
        sm.checkStillHoldElapsed(
          lastSpeedMps: 0.1,
          lastRecordedPoint: lastPt,
          now: t0.add(const Duration(seconds: 6)),
        ),
        isFalse,
      );
      expect(
        sm.checkStillHoldElapsed(
          lastSpeedMps: 0.1,
          lastRecordedPoint: lastPt,
          now: t0.add(const Duration(seconds: 11)),
        ),
        isFalse,
      );
      expect(
        sm.checkStillHoldElapsed(
          lastSpeedMps: 0.1,
          lastRecordedPoint: lastPt,
          now: t0.add(const Duration(seconds: 12)),
        ),
        isTrue,
      );
      expect(sm.isConfirmedStationary, isTrue);
    });

    test('Wakes up via Activity OR-logic (WALKING) and labels first point IGN_ON then FRI', () {
      final sm = TelematicsStateMachine(hasActivityPermission: true);
      final t0 = DateTime(2026, 12, 7, 10, 0, 0);
      final lastPt = TrackPoint(
        trackId: 1,
        latitude: -6.200000,
        longitude: 106.816660,
        timestamp: t0,
      );

      sm.onActivity(
        const Activity(ActivityType.STILL, ActivityConfidence.MEDIUM),
        lastSpeedMps: 0.0,
        lastRecordedPoint: lastPt,
        now: t0,
      );
      sm.onActivity(
        const Activity(ActivityType.STILL, ActivityConfidence.HIGH),
        lastSpeedMps: 0.0,
        lastRecordedPoint: lastPt,
        now: t0.add(const Duration(seconds: 6)),
      );
      expect(sm.isConfirmedStationary, isTrue);

      final wake = sm.onActivity(
        const Activity(ActivityType.WALKING, ActivityConfidence.MEDIUM),
        lastSpeedMps: 0.0,
        lastRecordedPoint: lastPt,
        now: t0.add(const Duration(seconds: 40)),
      );
      expect(wake.exitedStationary, isTrue);
      expect(sm.isConfirmedStationary, isFalse);
      expect(sm.hasPendingIgnOn, isTrue);

      expect(sm.consumeRouteEventType(), equals('IGN_ON'));
      expect(sm.consumeRouteEventType(), equals('FRI'));
      expect(sm.consumeRouteEventType(), equals('FRI'));
    });

    test('Indoor multipath 15-20m drift (acc 10m) stays locked on STILL (HIGH); wakes only on 2 consistent >50m fixes', () {
      final sm = TelematicsStateMachine(hasActivityPermission: true);
      final t0 = DateTime(2026, 12, 7, 10, 0, 0);
      final pin = TrackPoint(
        trackId: 1,
        latitude: -6.200000,
        longitude: 106.816660,
        timestamp: t0,
      );

      sm.onActivity(
        const Activity(ActivityType.STILL, ActivityConfidence.HIGH),
        lastSpeedMps: 0.0,
        lastRecordedPoint: pin,
        now: t0,
      );
      sm.checkStillHoldElapsed(
        lastSpeedMps: 0.0,
        lastRecordedPoint: pin,
        now: t0.add(const Duration(seconds: 6)),
      );
      expect(sm.isConfirmedStationary, isTrue);

      // Indoor multipath jumps ~17m and ~20m with accuracy 10m while STILL: must stay locked!
      expect(
        sm.evaluateGpsWakeUp(
          _pos(lat: -6.200155, lng: 106.816660, accuracy: 10.0, timestamp: t0.add(const Duration(seconds: 20))),
          isValidAndNotOutlier: true,
        ),
        isFalse,
      );
      expect(sm.isConfirmedStationary, isTrue);
      expect(sm.pinnedPosition?.latitude, equals(pin.latitude));

      expect(
        sm.evaluateGpsWakeUp(
          _pos(lat: -6.200180, lng: 106.816660, accuracy: 10.0, timestamp: t0.add(const Duration(seconds: 30))),
          isValidAndNotOutlier: true,
        ),
        isFalse,
      );
      expect(sm.isConfirmedStationary, isTrue);

      // Single fix > 50m (~55m): must wait for second consecutive fix.
      expect(
        sm.evaluateGpsWakeUp(
          _pos(lat: -6.200500, lng: 106.816660, accuracy: 10.0, timestamp: t0.add(const Duration(seconds: 40))),
          isValidAndNotOutlier: true,
        ),
        isFalse,
      );
      expect(sm.isConfirmedStationary, isTrue);

      // Second fix > 50m (~57m) but step distance <= 5m (~2m): must NOT wake up.
      expect(
        sm.evaluateGpsWakeUp(
          _pos(lat: -6.200518, lng: 106.816660, accuracy: 10.0, timestamp: t0.add(const Duration(seconds: 45))),
          isValidAndNotOutlier: true,
        ),
        isFalse,
      );
      expect(sm.isConfirmedStationary, isTrue);

      // Consecutive fix > 50m (~70m) with step > 5m and accuracy <= 15m: wakes up to IGN_ON!
      expect(
        sm.evaluateGpsWakeUp(
          _pos(lat: -6.200630, lng: 106.816660, accuracy: 12.0, timestamp: t0.add(const Duration(seconds: 50))),
          isValidAndNotOutlier: true,
        ),
        isTrue,
      );
      expect(sm.isConfirmedStationary, isFalse);
      expect(sm.pinnedPosition, isNull);
      expect(sm.consumeRouteEventType(), equals('IGN_ON'));
    });

    test('Without activity permission, GPS fallback wake-up requires > 25m and accuracy <= 15m', () {
      final sm = TelematicsStateMachine(hasActivityPermission: false);
      final t0 = DateTime(2026, 12, 7, 10, 0, 0);
      final pin = TrackPoint(
        trackId: 1,
        latitude: -6.200000,
        longitude: 106.816660,
        timestamp: t0,
      );
      sm.isConfirmedStationary = true;
      sm.pinnedPosition = pin;

      // ~20m indoor drift (<= 25m) stays pinned.
      expect(
        sm.evaluateGpsWakeUp(
          _pos(lat: -6.200180, lng: 106.816660, accuracy: 10.0, timestamp: t0.add(const Duration(seconds: 20))),
          isValidAndNotOutlier: true,
        ),
        isFalse,
      );
      expect(sm.isConfirmedStationary, isTrue);

      // > 25m (~33m) but accuracy > 15m (18m) stays pinned.
      expect(
        sm.evaluateGpsWakeUp(
          _pos(lat: -6.200300, lng: 106.816660, accuracy: 18.0, timestamp: t0.add(const Duration(seconds: 30))),
          isValidAndNotOutlier: true,
        ),
        isFalse,
      );
      expect(sm.isConfirmedStationary, isTrue);

      // > 25m (~33m) with accuracy <= 15m (12m): wakes up with IGN_ON.
      expect(
        sm.evaluateGpsWakeUp(
          _pos(lat: -6.200300, lng: 106.816660, accuracy: 12.0, timestamp: t0.add(const Duration(seconds: 40))),
          isValidAndNotOutlier: true,
        ),
        isTrue,
      );
      expect(sm.isConfirmedStationary, isFalse);
      expect(sm.consumeRouteEventType(), equals('IGN_ON'));
    });

    test('AdaptiveGpsEngine suppresses distance & recording while isConfirmedStationary == true', () {
      final engine = AdaptiveGpsEngine();
      final t0 = DateTime(2026, 12, 7, 10, 0, 0);

      final r1 = engine.processPosition(
        _pos(lat: -6.200000, lng: 106.816660, speed: 1.5, timestamp: t0),
        now: t0,
      );
      expect(r1.shouldRecordPoint, isTrue);
      final distBeforePin = engine.totalDistance;

      // Feed 5m drift while confirmed stationary -> must NOT record or add distance.
      final t1 = t0.add(const Duration(seconds: 15));
      final rPinned = engine.processPosition(
        _pos(lat: -6.200045, lng: 106.816660, speed: 0.0, timestamp: t1),
        now: t1,
        isConfirmedStationary: true,
      );
      expect(rPinned.isAccepted, isTrue);
      expect(rPinned.shouldRecordPoint, isFalse);
      expect(rPinned.mode, equals(SamplingMode.stationary));
      expect(engine.totalDistance, equals(distBeforePin));
    });
  });

  group('Phase 2 — SQLite v16 Migration, HBD Anti-Bloat & Sync Payload', () {
    late Directory tempDir;

    setUp(() async {
      TestDbHelper.initTestSqflite();
      tempDir = await Directory.systemTemp.createTemp('digimapper_v16_test_');
    });

    tearDown(() async {
      await TestDbHelper.cleanupIsolatedTrackDatabase();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('Upgrades v15 database to v16 adding event_type, heading, is_outlier, raw_latitude, raw_longitude', () async {
      final dbPath = p.join(tempDir.path, 'legacy_v15.db');
      final legacy = await openDatabase(
        dbPath,
        version: 15,
        onCreate: (db, v) async {
          await db.execute('''
            CREATE TABLE projects (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              status TEXT NOT NULL DEFAULT 'active'
            )
          ''');
          await db.execute('''
            CREATE TABLE tracks (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              project_id TEXT NOT NULL DEFAULT '${Project.defaultProjectId}',
              name TEXT NOT NULL,
              start_time TEXT NOT NULL,
              end_time TEXT,
              distance REAL NOT NULL,
              duration_seconds INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE track_points (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              track_id INTEGER NOT NULL,
              latitude REAL NOT NULL,
              longitude REAL NOT NULL,
              altitude REAL,
              accuracy REAL,
              speed REAL,
              timestamp TEXT NOT NULL,
              FOREIGN KEY (track_id) REFERENCES tracks (id) ON DELETE CASCADE
            )
          ''');
          await db.execute('''
            CREATE TABLE track_events (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              track_id INTEGER NOT NULL,
              type TEXT NOT NULL,
              timestamp TEXT NOT NULL,
              latitude REAL,
              longitude REAL
            )
          ''');
          await TrackDatabaseV14Migration.apply(db);
          final tid = await db.insert('tracks', {
            'uuid': 'track-uuid-1',
            'project_id': Project.defaultProjectId,
            'name': 'V15 Track',
            'start_time': '2026-12-07T09:00:00.000',
            'distance': 10.0,
            'duration_seconds': 60,
          });
          await db.insert('track_points', {
            'uuid': 'pt-uuid-1',
            'track_id': tid,
            'track_uuid': 'track-uuid-1',
            'latitude': -6.2,
            'longitude': 106.8,
            'timestamp': '2026-12-07T09:00:00.000',
          });
        },
      );
      await legacy.close();

      await TrackDatabase.resetForTesting();
      TrackDatabase.testDatabasePath = dbPath;
      final upgradedDb = await TrackDatabase.instance.database;

      final ver = await upgradedDb.rawQuery('PRAGMA user_version');
      expect(ver.first.values.first, equals(16));

      final cols = (await upgradedDb.rawQuery('PRAGMA table_info(track_points)'))
          .map((r) => r['name']?.toString())
          .toSet();
      expect(
        cols,
        containsAll(['event_type', 'heading', 'is_outlier', 'raw_latitude', 'raw_longitude']),
      );

      final pts = await TrackDatabase.instance.getPointsForTrack(1);
      expect(pts.length, equals(1));
      expect(pts.first.eventType, equals('FRI'));
      expect(pts.first.isOutlier, isFalse);
    });

    test('Anti-bloat HBD updates last unsynced HBD row in-place instead of inserting duplicate rows', () async {
      final db = await TestDbHelper.setupIsolatedTrackDatabase('hbd_anti_bloat');
      final t0 = DateTime(2026, 12, 7, 10, 0, 0);
      final trackId = await db.insertTrack(
        Track(name: 'HBD Track', startTime: t0),
      );

      // 1. Insert initial FRI point
      await db.insertPoint(
        TrackPoint(
          trackId: trackId,
          latitude: -6.2000,
          longitude: 106.8166,
          rawLatitude: -6.2001,
          rawLongitude: 106.8167,
          heading: 120.0,
          eventType: 'FRI',
          timestamp: t0,
        ),
        trackId,
      );

      // 2. First HBD: last row is FRI -> INSERT new HBD row
      final inserted1 = await db.recordHeartbeatPoint(
        TrackPoint(
          trackId: trackId,
          latitude: -6.2000,
          longitude: 106.8166,
          eventType: 'HBD',
          timestamp: t0.add(const Duration(minutes: 5)),
        ),
        trackId,
      );
      expect(inserted1, isTrue);
      var points = await db.getPointsForTrack(trackId);
      expect(points.length, equals(2));
      expect(points.last.eventType, equals('HBD'));

      // 3. Second & third HBD while unsynced -> UPDATE timestamp in-place (still 2 rows!)
      final tHbd2 = t0.add(const Duration(minutes: 10));
      final inserted2 = await db.recordHeartbeatPoint(
        TrackPoint(
          trackId: trackId,
          latitude: -6.2000,
          longitude: 106.8166,
          eventType: 'HBD',
          timestamp: tHbd2,
        ),
        trackId,
      );
      expect(inserted2, isFalse);

      final tHbd3 = t0.add(const Duration(minutes: 15));
      final inserted3 = await db.recordHeartbeatPoint(
        TrackPoint(
          trackId: trackId,
          latitude: -6.2000,
          longitude: 106.8166,
          eventType: 'HBD',
          timestamp: tHbd3,
        ),
        trackId,
      );
      expect(inserted3, isFalse);

      points = await db.getPointsForTrack(trackId);
      expect(points.length, equals(2));
      expect(points.last.eventType, equals('HBD'));
      expect(points.last.timestamp, equals(tHbd3));
    });

    test('TrackQualityEngine & TrackStatistics ignore HBD for distance/polyline while exposing heartbeatPoints', () {
      final t0 = DateTime(2026, 12, 7, 10, 0, 0);
      final pts = [
        TrackPoint(latitude: -6.2000, longitude: 106.8166, eventType: 'IGN_ON', timestamp: t0),
        TrackPoint(latitude: -6.2005, longitude: 106.8166, eventType: 'FRI', timestamp: t0.add(const Duration(seconds: 20))),
        TrackPoint(latitude: -6.2050, longitude: 106.8200, eventType: 'HBD', timestamp: t0.add(const Duration(minutes: 5))),
        TrackPoint(latitude: -6.2010, longitude: 106.8166, eventType: 'FRI', timestamp: t0.add(const Duration(minutes: 6))),
      ];

      final cleaned = TrackQualityEngine.instance.cleanPoints(pts);
      expect(cleaned.length, equals(3));
      expect(cleaned.any((p) => p.isHeartbeat), isFalse);

      final hbds = TrackQualityEngine.instance.heartbeatPoints(pts);
      expect(hbds.length, equals(1));
      expect(hbds.first.eventType, equals('HBD'));

      final stats = TrackStatistics.compute(
        Track(name: 'Stats', startTime: t0, endTime: t0.add(const Duration(minutes: 6)), points: pts),
      );
      // Distance from -6.2000 -> -6.2010 is ~111m (not distorted by the HBD coordinate at -6.2050)
      expect(stats.distanceMeters, lessThan(150.0));
    });

    test('CentralSyncEngine TRACK push payload includes event_type and heading metadata', () async {
      final db = await TestDbHelper.setupIsolatedTrackDatabase('sync_v16_payload');
      final trackId = await db.insertTrack(
        Track(
          name: 'Telematics Sync Track',
          startTime: DateTime.utc(2026, 12, 7, 8, 0),
          endTime: DateTime.utc(2026, 12, 7, 8, 10),
          distance: 55.0,
          duration: const Duration(minutes: 10),
        ),
      );
      await db.insertPointsBatch([
        TrackPoint(
          trackId: trackId,
          latitude: -6.2000,
          longitude: 106.8166,
          rawLatitude: -6.2001,
          rawLongitude: 106.8167,
          heading: 180.5,
          eventType: 'IGN_ON',
          timestamp: DateTime.utc(2026, 12, 7, 8, 0),
        ),
        TrackPoint(
          trackId: trackId,
          latitude: -6.2005,
          longitude: 106.8166,
          heading: 175.0,
          eventType: 'FRI',
          timestamp: DateTime.utc(2026, 12, 7, 8, 1),
        ),
      ], trackId);

      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      DeviceMetadataService.setTestMetadata(
        const DeviceMetadata(
          platform: 'ANDROID',
          brand: 'Test',
          model: 'TestModel',
          osVersion: 'Android 14',
          appVersion: '1.0.2+3',
          serialNumber: 'TEST-01',
        ),
      );
      Map<String, dynamic>? pushBody;
      final sessionStorage = AuthSessionStorage();
      await sessionStorage.saveSession(
        AuthSession(
          accessToken: 'test-token',
          refreshToken: 'test-refresh',
          user: const AuthUser(
            id: 'user-1',
            email: 'field@example.com',
            displayName: 'Field User',
            emailVerified: true,
            organizationId: 'org-1',
          ),
        ),
      );
      final apiClient = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: ApiConfig.productionBaseUrl),
        sessionStorage: sessionStorage,
        installationIdReader: () async => 'install-1',
        transport: (req) async {
          if (req.uri.path.endsWith('/sync/push')) {
            pushBody = jsonDecode(req.body!) as Map<String, dynamic>;
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({'ok': true, 'applied_count': 1}),
            );
          }
          return ApiHttpResponse(
            statusCode: 200,
            body: jsonEncode({'items': []}),
          );
        },
      );

      final engine = CentralSyncEngine(
        apiClient: apiClient,
        mediaUploadService: MediaUploadService(apiClient: apiClient, db: db),
        installationIdResolver: () async => 'install-1',
        db: db,
      );

      await engine.syncNow();
      expect(pushBody, isNotNull);
      final items = pushBody!['items'] as List<dynamic>;
      expect(items.length, equals(1));
      final attrs = (items.first as Map<String, dynamic>)['attributes_json'] as Map<String, dynamic>;
      final meta = attrs['points_metadata'] as List<dynamic>;
      expect(meta.length, equals(2));
      expect((meta[0] as Map<String, dynamic>)['event_type'], equals('IGN_ON'));
      expect((meta[0] as Map<String, dynamic>)['heading'], equals(180.5));
      expect((meta[1] as Map<String, dynamic>)['event_type'], equals('FRI'));
      expect((meta[1] as Map<String, dynamic>)['heading'], equals(175.0));
    });

    test('tracksProvider refreshes immediately when handleTrackStopped is invoked', () async {
      final db = await TestDbHelper.setupIsolatedTrackDatabase('track_stop_refresh');
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Keep tracksProvider subscribed (simulating DataHubScreen inside IndexedStack)
      final sub = container.listen(tracksProvider, (_, _) {});
      addTearDown(sub.close);

      final initial = await container.read(tracksProvider.future);
      expect(initial, isEmpty);

      // Simulate background isolate saving a completed track
      final t0 = DateTime.now();
      await db.insertTrack(
        Track(
          name: 'Newly Stopped Track',
          startTime: t0.subtract(const Duration(minutes: 5)),
          endTime: t0,
          distance: 320.0,
          duration: const Duration(minutes: 5),
        ),
      );

      // Simulate UI receiving track_stopped from BackgroundTrackingService
      final notifier = TrackingStatsNotifier(
        ref: container.read(Provider((ref) => ref)),
        initListeners: false,
      );
      addTearDown(notifier.dispose);
      notifier.handleTrackStopped();

      final refreshed = await container.read(tracksProvider.future);
      expect(refreshed.length, equals(1));
      expect(refreshed.first.name, equals('Newly Stopped Track'));
    });
  });

  group('Phase 5 — TrackDetailSheet Stationary 1-Point Session', () {
    testWidgets('Stationary 1-point track with 5m duration renders 00:05:00, 0.0 km/j, and altitude info without time warning', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final t0 = DateTime(2026, 12, 8, 9, 0, 0);
      final stationaryTrack = Track(
        id: 77,
        name: 'Standby Indoor 5 Menit',
        startTime: t0,
        endTime: t0.add(const Duration(minutes: 5)),
        distance: 0.0,
        duration: const Duration(minutes: 5),
        points: [
          TrackPoint(
            trackId: 77,
            latitude: -6.200000,
            longitude: 106.816660,
            altitude: 120.4,
            accuracy: 6.0,
            timestamp: t0,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrackDetailSheet(track: stationaryTrack),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('00:05:00'), findsAtLeastNWidgets(1));
      expect(find.text('0.0 km/j'), findsAtLeastNWidgets(1));
      expect(
        find.text('File ini tidak menyimpan waktu, jadi durasi dan kecepatan tidak bisa dihitung.'),
        findsNothing,
      );

      // Scroll down to elevation section
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();

      expect(
        find.text('Ketinggian tercatat: 120 mdpl (grafik profil membutuhkan minimal 2 titik pergerakan).'),
        findsOneWidget,
      );
      expect(find.text('Track ini tidak memiliki data ketinggian.'), findsNothing);
    });

    testWidgets('Imported track without timestamps still displays missing-time warning', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fallback = DateTime(2026, 12, 8, 9, 0, 0);
      final importedNoTime = Track(
        name: 'Rute Impor KML',
        startTime: fallback,
        endTime: null,
        duration: Duration.zero,
        isImported: true,
        points: [
          TrackPoint(latitude: -6.200000, longitude: 106.816660, timestamp: fallback),
          TrackPoint(latitude: -6.201000, longitude: 106.817660, timestamp: fallback),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrackDetailSheet(track: importedNoTime),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('File ini tidak menyimpan waktu, jadi durasi dan kecepatan tidak bisa dihitung.'),
        findsOneWidget,
      );
    });
  });
}
