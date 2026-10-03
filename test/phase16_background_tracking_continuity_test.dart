import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TrackDatabase db;

  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('phase16_background_tracking');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  setUp(() async {
    db = TrackDatabase.instance;
  });

  group('Phase 16 — Background Tracking Continuity & Polyline Reconstruction Tests', () {
    test('01. Tracking state initializes correctly', () {
      final notifier = TrackingStatsNotifier(initListeners: false);
      expect(notifier.state.status, equals(TrackingStatus.idle));
      expect(notifier.state.trackId, isNull);
      expect(notifier.state.points, isEmpty);
      expect(notifier.state.pointCount, equals(0));
      expect(notifier.state.distance, equals(0.0));
      notifier.dispose();
    });

    test('02. Live point append works while screen active', () {
      final notifier = TrackingStatsNotifier(initListeners: false);
      final t0 = DateTime.now();

      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: 101,
        trackName: 'Live Survey',
        points: [
          TrackPoint(
            latitude: 3.5950,
            longitude: 98.6720,
            accuracy: 2.0,
            speed: 1.2,
            timestamp: t0,
          ),
        ],
        pointCount: 1,
      );

      final p2 = TrackPoint(
        latitude: 3.5952,
        longitude: 98.6722,
        accuracy: 2.1,
        speed: 1.4,
        timestamp: t0.add(const Duration(seconds: 1)),
      );

      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: 101,
        trackName: 'Live Survey',
        points: [...notifier.state.points, p2],
        pointCount: 2,
      );

      expect(notifier.state.points.length, equals(2));
      expect(notifier.state.points.first.latitude, equals(3.5950));
      expect(notifier.state.points.last.latitude, equals(3.5952));
      notifier.dispose();
    });

    test('03. Background points persisted to SQLite', () async {
      final now = DateTime.now();
      final track = Track(
        projectId: Project.defaultProjectId,
        name: 'Background Track Test',
        startTime: now,
        distance: 150.0,
        duration: const Duration(minutes: 5),
      );
      final trackId = await db.insertTrack(track);

      final points = List.generate(10, (i) {
        return TrackPoint(
          trackId: trackId,
          latitude: 3.5950 + (i * 0.0001),
          longitude: 98.6720 + (i * 0.0001),
          accuracy: 2.5,
          speed: 1.5,
          timestamp: now.add(Duration(seconds: i * 2)),
        );
      });

      await db.insertPointsBatch(points, trackId);

      final savedPoints = await db.getPointsForTrack(trackId);
      expect(savedPoints.length, equals(10));
      expect(savedPoints.first.latitude, equals(3.5950));
      expect(savedPoints.last.latitude, closeTo(3.5959, 0.00001));
    });

    test('04. UI state simulates losing IPC points during device sleep', () {
      final t0 = DateTime.now();
      final notifier = TrackingStatsNotifier(initListeners: false);

      // Only P1..P5 received before sleep
      final preSleepPoints = List.generate(5, (i) {
        return TrackPoint(
          latitude: 3.5950 + (i * 0.0001),
          longitude: 98.6720,
          timestamp: t0.add(Duration(seconds: i)),
        );
      });

      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: 202,
        trackName: 'Sleep Test',
        points: preSleepPoints,
        pointCount: 5,
      );

      expect(notifier.state.points.length, equals(5));
      notifier.dispose();
    });

    test('05. SQLite contains intermediate points recorded during sleep', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Sleep Gap Track',
        startTime: t0,
      ));

      // 50 points recorded into SQLite (P1..P50)
      final allRecordedPoints = List.generate(50, (i) {
        return TrackPoint(
          trackId: trackId,
          latitude: 3.5950 + (i * 0.00005),
          longitude: 98.6720 + ((i % 10) * 0.00005),
          accuracy: 2.0,
          speed: 1.2,
          timestamp: t0.add(Duration(seconds: i)),
        );
      });

      await db.insertPointsBatch(allRecordedPoints, trackId);

      final dbPoints = await db.getPointsForTrack(trackId);
      expect(dbPoints.length, equals(50));
    });

    test('06. resyncPointsFromDatabase restores all missing points', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Resync Track',
        startTime: t0,
      ));

      final allPoints = List.generate(30, (i) {
        return TrackPoint(
          trackId: trackId,
          latitude: 3.5950 + (i * 0.0001),
          longitude: 98.6720,
          timestamp: t0.add(Duration(seconds: i)),
        );
      });
      await db.insertPointsBatch(allPoints, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      // UI only had P1..P3 in memory
      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: trackId,
        trackName: 'Resync Track',
        points: allPoints.sublist(0, 3),
        pointCount: 3,
      );

      expect(notifier.state.points.length, equals(3));

      // Execute Resync
      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.points.length, equals(30));
      expect(notifier.state.points.first.timestamp, equals(allPoints.first.timestamp));
      expect(notifier.state.points.last.timestamp, equals(allPoints.last.timestamp));
      notifier.dispose();
    });

    test('07. No duplicate points after resync', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Dedup Track',
        startTime: t0,
      ));

      final points = List.generate(10, (i) {
        return TrackPoint(
          trackId: trackId,
          latitude: 3.5950 + (i * 0.0001),
          longitude: 98.6720,
          timestamp: t0.add(Duration(seconds: i)),
        );
      });
      await db.insertPointsBatch(points, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      // In-memory has P1..P5
      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: trackId,
        points: points.sublist(0, 5),
        pointCount: 5,
      );

      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.points.length, equals(10));
      final uniqueTimestamps = notifier.state.points.map((p) => p.timestamp.millisecondsSinceEpoch).toSet();
      expect(uniqueTimestamps.length, equals(10));
      notifier.dispose();
    });

    test('08. Point order preserved strictly by timestamp', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Timestamp Order Track',
        startTime: t0,
      ));

      final points = [
        TrackPoint(trackId: trackId, latitude: 3.1, longitude: 98.1, timestamp: t0.add(const Duration(seconds: 10))),
        TrackPoint(trackId: trackId, latitude: 3.2, longitude: 98.2, timestamp: t0.add(const Duration(seconds: 20))),
        TrackPoint(trackId: trackId, latitude: 3.3, longitude: 98.3, timestamp: t0.add(const Duration(seconds: 30))),
      ];
      await db.insertPointsBatch(points, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);

      await notifier.resyncPointsFromDatabase(trackId);

      for (int i = 0; i < notifier.state.points.length - 1; i++) {
        expect(
          notifier.state.points[i].timestamp.isBefore(notifier.state.points[i + 1].timestamp) ||
          notifier.state.points[i].timestamp.isAtSameMomentAs(notifier.state.points[i + 1].timestamp),
          isTrue,
        );
      }
      notifier.dispose();
    });

    test('09. Track identity preserved during resync', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: 'project-xyz',
        name: 'Identity Track',
        startTime: t0,
      ));

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: trackId,
        trackName: 'Identity Track',
        distance: 1234.5,
        duration: const Duration(minutes: 12),
      );

      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.trackId, equals(trackId));
      expect(notifier.state.trackName, equals('Identity Track'));
      expect(notifier.state.distance, equals(1234.5));
      expect(notifier.state.duration, equals(const Duration(minutes: 12)));
      notifier.dispose();
    });

    test('10. Project identity preserved across tracks', () async {
      final t0 = DateTime.now();
      final trackIdA = await db.insertTrack(Track(
        projectId: 'project-A',
        name: 'Track A',
        startTime: t0,
      ));
      final trackIdB = await db.insertTrack(Track(
        projectId: 'project-B',
        name: 'Track B',
        startTime: t0,
      ));

      await db.insertPoint(TrackPoint(trackId: trackIdA, latitude: 1.0, longitude: 1.0, timestamp: t0), trackIdA);
      await db.insertPoint(TrackPoint(trackId: trackIdB, latitude: 2.0, longitude: 2.0, timestamp: t0), trackIdB);

      final pointsA = await db.getPointsForTrack(trackIdA);
      final pointsB = await db.getPointsForTrack(trackIdB);

      expect(pointsA.length, equals(1));
      expect(pointsA.first.latitude, equals(1.0));
      expect(pointsB.length, equals(1));
      expect(pointsB.first.latitude, equals(2.0));
    });

    test('11. Resume triggers resync safely', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Lifecycle Track',
        startTime: t0,
      ));

      await db.insertPointsBatch(
        List.generate(15, (i) => TrackPoint(trackId: trackId, latitude: 3.5 + (i * 0.001), longitude: 98.5, timestamp: t0.add(Duration(seconds: i)))),
        trackId,
      );

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId, points: const []);

      // Simulating resume trigger
      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.points.length, equals(15));
      notifier.dispose();
    });

    test('12. Duplicate concurrent resync calls are merged without race condition', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Concurrent Track',
        startTime: t0,
      ));

      await db.insertPointsBatch(
        List.generate(25, (i) => TrackPoint(trackId: trackId, latitude: 3.5 + (i * 0.001), longitude: 98.5, timestamp: t0.add(Duration(seconds: i)))),
        trackId,
      );

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);

      // Launch multiple concurrent resync calls
      await Future.wait([
        notifier.resyncPointsFromDatabase(trackId),
        notifier.resyncPointsFromDatabase(trackId),
        notifier.resyncPointsFromDatabase(trackId),
      ]);

      expect(notifier.state.points.length, equals(25));
      notifier.dispose();
    });

    test('13. New point arriving during resync is not lost', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Interleaving Track',
        startTime: t0,
      ));

      await db.insertPointsBatch(
        List.generate(10, (i) => TrackPoint(trackId: trackId, latitude: 3.5 + (i * 0.001), longitude: 98.5, timestamp: t0.add(Duration(seconds: i)))),
        trackId,
      );

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);

      // Add a live stream point before resync resolves
      final livePoint = TrackPoint(
        trackId: trackId,
        latitude: 3.515,
        longitude: 98.5,
        timestamp: t0.add(const Duration(seconds: 15)),
      );
      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: trackId,
        points: [livePoint],
      );

      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.points.length, equals(11));
      expect(notifier.state.points.last.latitude, equals(3.515));
      notifier.dispose();
    });

    test('14. Active polyline contains all restored points', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Polyline Check Track',
        startTime: t0,
      ));

      final points = List.generate(20, (i) {
        return TrackPoint(
          trackId: trackId,
          latitude: 3.5950 + (i * 0.0001),
          longitude: 98.6720 + (i * 0.0001),
          timestamp: t0.add(Duration(seconds: i)),
        );
      });
      await db.insertPointsBatch(points, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);
      await notifier.resyncPointsFromDatabase(trackId);

      final List<LatLng> polylinePoints = notifier.state.points.map((p) => LatLng(p.latitude, p.longitude)).toList();

      expect(polylinePoints.length, equals(20));
      expect(polylinePoints[0].latitude, equals(3.5950));
      expect(polylinePoints[19].latitude, closeTo(3.5969, 0.00001));
      notifier.dispose();
    });

    test('15. Historical track contains identical point sequence as active track', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Historical Consistency Track',
        startTime: t0,
      ));

      final points = List.generate(15, (i) {
        return TrackPoint(
          trackId: trackId,
          latitude: 3.5950 + (i * 0.0002),
          longitude: 98.6720 + (i * 0.0001),
          timestamp: t0.add(Duration(seconds: i)),
        );
      });
      await db.insertPointsBatch(points, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);
      await notifier.resyncPointsFromDatabase(trackId);

      final activePoints = notifier.state.points;
      final historicalPoints = await db.getPointsForTrack(trackId);

      expect(activePoints.length, equals(historicalPoints.length));
      for (int i = 0; i < activePoints.length; i++) {
        expect(activePoints[i].latitude, equals(historicalPoints[i].latitude));
        expect(activePoints[i].longitude, equals(historicalPoints[i].longitude));
        expect(activePoints[i].timestamp, equals(historicalPoints[i].timestamp));
      }
      notifier.dispose();
    });

    test('16. Screen OFF -> ON scenario reproduces curved path without straight chord', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Curve Route Test',
        startTime: t0,
      ));

      // Route with 3 distinct turns during sleep
      final fullRoute = <TrackPoint>[
        // Pre-sleep
        TrackPoint(trackId: trackId, latitude: 3.000, longitude: 98.000, timestamp: t0),
        TrackPoint(trackId: trackId, latitude: 3.001, longitude: 98.000, timestamp: t0.add(const Duration(seconds: 1))),
        // Turn 1 (East)
        TrackPoint(trackId: trackId, latitude: 3.001, longitude: 98.001, timestamp: t0.add(const Duration(seconds: 2))),
        TrackPoint(trackId: trackId, latitude: 3.001, longitude: 98.002, timestamp: t0.add(const Duration(seconds: 3))),
        // Turn 2 (North)
        TrackPoint(trackId: trackId, latitude: 3.002, longitude: 98.002, timestamp: t0.add(const Duration(seconds: 4))),
        TrackPoint(trackId: trackId, latitude: 3.003, longitude: 98.002, timestamp: t0.add(const Duration(seconds: 5))),
        // Turn 3 (West)
        TrackPoint(trackId: trackId, latitude: 3.003, longitude: 98.001, timestamp: t0.add(const Duration(seconds: 6))),
        // Post-wake
        TrackPoint(trackId: trackId, latitude: 3.004, longitude: 98.001, timestamp: t0.add(const Duration(seconds: 7))),
      ];

      await db.insertPointsBatch(fullRoute, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      // Simulate UI only knowing P0 before sleep and P7 after wake
      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: trackId,
        points: [fullRoute[0], fullRoute[7]],
      );

      // Execute Resync on Wake
      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.points.length, equals(8));
      // Verify turn 1 point is present
      expect(notifier.state.points[2].latitude, equals(3.001));
      expect(notifier.state.points[2].longitude, equals(98.001));
      // Verify turn 2 point is present
      expect(notifier.state.points[4].latitude, equals(3.002));
      expect(notifier.state.points[4].longitude, equals(98.002));
      notifier.dispose();
    });

    test('17. If database has complete points: active polyline reconstructs complete route', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Complete Route Test',
        startTime: t0,
      ));

      final points = List.generate(40, (i) => TrackPoint(
        trackId: trackId,
        latitude: 3.0 + (i * 0.0005),
        longitude: 98.0 + (i * 0.0002),
        timestamp: t0.add(Duration(seconds: i)),
      ));
      await db.insertPointsBatch(points, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);

      await notifier.resyncPointsFromDatabase(trackId);

      final latLngs = notifier.state.points.map((p) => LatLng(p.latitude, p.longitude)).toList();
      expect(latLngs.length, equals(40));
      notifier.dispose();
    });

    test('18. If no active track: resync exits safely', () async {
      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats.empty();

      await notifier.resyncPointsFromDatabase();

      expect(notifier.state.points, isEmpty);
      expect(notifier.state.trackId, isNull);
      notifier.dispose();
    });

    test('19. If SQLite query fails or returns empty: retain existing safe state', () async {
      final notifier = TrackingStatsNotifier(initListeners: false);
      final t0 = DateTime.now();
      final safePoint = TrackPoint(latitude: 3.5, longitude: 98.5, timestamp: t0);

      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: 999999, // Non-existent track ID
        points: [safePoint],
        pointCount: 1,
      );

      await notifier.resyncPointsFromDatabase(999999);

      expect(notifier.state.points.length, equals(1));
      expect(notifier.state.points.first.latitude, equals(3.5));
      notifier.dispose();
    });

    test('20. Background service unavailable: use last committed database state safely', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Offline Service Track',
        startTime: t0,
      ));

      await db.insertPoint(TrackPoint(trackId: trackId, latitude: 3.123, longitude: 98.123, timestamp: t0), trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: trackId,
      );

      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.points.length, equals(1));
      expect(notifier.state.points.first.latitude, equals(3.123));
      notifier.dispose();
    });
  });
}
