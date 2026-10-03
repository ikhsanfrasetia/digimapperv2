import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/tracking/domain/services/track_quality_engine.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TrackDatabase db;
  const qualityEngine = TrackQualityEngine.instance;

  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('phase17_tracking_continuity');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  setUp(() async {
    db = TrackDatabase.instance;
  });

  group('Phase 17 — Tracking Continuity & Track Line Quality Tests', () {
    // ==================== CONTINUITY TESTS (1..8) ====================

    test('01. Background points persist into SQLite correctly', () async {
      final now = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Persistence Track',
        startTime: now,
      ));

      final rawPoints = List.generate(15, (i) {
        return TrackPoint(
          trackId: trackId,
          latitude: 3.5950 + (i * 0.0001),
          longitude: 98.6720 + (i * 0.0001),
          accuracy: 2.0,
          speed: 1.2,
          timestamp: now.add(Duration(seconds: i)),
        );
      });

      await db.insertPointsBatch(rawPoints, trackId);
      final persisted = await db.getPointsForTrack(trackId);

      expect(persisted.length, equals(15));
      expect(persisted.first.latitude, equals(3.5950));
      expect(persisted.last.latitude, closeTo(3.5964, 0.00001));
    });

    test('02. IPC gap simulated during sleep', () {
      final t0 = DateTime.now();
      final notifier = TrackingStatsNotifier(initListeners: false);

      // UI only received P0..P4 before sleep
      final preSleepPoints = List.generate(5, (i) => TrackPoint(
        latitude: 3.5950 + (i * 0.0001),
        longitude: 98.6720,
        timestamp: t0.add(Duration(seconds: i)),
      ));

      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: 301,
        points: preSleepPoints,
        pointCount: 5,
      );

      expect(notifier.state.points.length, equals(5));
      expect(notifier.state.cleanPolyline.length, equals(5));
      notifier.dispose();
    });

    test('03. Resume resync restores all intermediate points from SQLite', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Resume Sync Track',
        startTime: t0,
      ));

      final allPoints = List.generate(25, (i) => TrackPoint(
        trackId: trackId,
        latitude: 3.5950 + (i * 0.0001),
        longitude: 98.6720,
        accuracy: 2.0,
        speed: 1.3,
        timestamp: t0.add(Duration(seconds: i)),
      ));
      await db.insertPointsBatch(allPoints, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: trackId,
        points: allPoints.sublist(0, 3), // Only 3 in RAM
      );

      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.points.length, equals(25));
      expect(notifier.state.cleanPolyline.length, equals(25));
      notifier.dispose();
    });

    test('04. No intermediate point loss during background tracking session', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Continuous Track',
        startTime: t0,
      ));

      final points = List.generate(50, (i) => TrackPoint(
        trackId: trackId,
        latitude: 3.5950 + (i * 0.00005),
        longitude: 98.6720 + (i * 0.00005),
        timestamp: t0.add(Duration(seconds: i)),
      ));
      await db.insertPointsBatch(points, trackId);

      final retrieved = await db.getPointsForTrack(trackId);
      expect(retrieved.length, equals(50));
    });

    test('05. No duplicate points created after resync', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Dedup Check',
        startTime: t0,
      ));

      final points = List.generate(12, (i) => TrackPoint(
        trackId: trackId,
        latitude: 3.5950 + (i * 0.0001),
        longitude: 98.6720,
        timestamp: t0.add(Duration(seconds: i)),
      ));
      await db.insertPointsBatch(points, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: trackId,
        points: points.sublist(0, 6),
      );

      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.points.length, equals(12));
      final uniqueCount = notifier.state.points.map((p) => p.timestamp.millisecondsSinceEpoch).toSet().length;
      expect(uniqueCount, equals(12));
      notifier.dispose();
    });

    test('06. Correct timestamp order maintained after reconciliation', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Time Order Check',
        startTime: t0,
      ));

      final points = [
        TrackPoint(trackId: trackId, latitude: 3.1, longitude: 98.1, timestamp: t0.add(const Duration(seconds: 1))),
        TrackPoint(trackId: trackId, latitude: 3.2, longitude: 98.2, timestamp: t0.add(const Duration(seconds: 5))),
        TrackPoint(trackId: trackId, latitude: 3.3, longitude: 98.3, timestamp: t0.add(const Duration(seconds: 10))),
      ];
      await db.insertPointsBatch(points, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);
      await notifier.resyncPointsFromDatabase(trackId);

      for (int i = 0; i < notifier.state.points.length - 1; i++) {
        expect(notifier.state.points[i].timestamp.isBefore(notifier.state.points[i + 1].timestamp), isTrue);
      }
      notifier.dispose();
    });

    test('07. Complete polyline reconstruction represents entire walked path', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Reconstruct Polyline Track',
        startTime: t0,
      ));

      final points = List.generate(35, (i) => TrackPoint(
        trackId: trackId,
        latitude: 3.5950 + (i * 0.0001),
        longitude: 98.6720 + ((i % 5) * 0.0001),
        timestamp: t0.add(Duration(seconds: i)),
      ));
      await db.insertPointsBatch(points, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);
      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.cleanPolyline.length, equals(35));
      notifier.dispose();
    });

    test('08. Historical / live polyline consistency guaranteed', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'History Live Match',
        startTime: t0,
      ));

      final rawPoints = List.generate(20, (i) => TrackPoint(
        trackId: trackId,
        latitude: 3.5950 + (i * 0.0001),
        longitude: 98.6720,
        timestamp: t0.add(Duration(seconds: i)),
      ));
      await db.insertPointsBatch(rawPoints, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);
      await notifier.resyncPointsFromDatabase(trackId);

      final activeCleanPolyline = notifier.state.cleanPolyline;
      final historicalCleanPolyline = qualityEngine.cleanPolyline(await db.getPointsForTrack(trackId));

      expect(activeCleanPolyline.length, equals(historicalCleanPolyline.length));
      for (int i = 0; i < activeCleanPolyline.length; i++) {
        expect(activeCleanPolyline[i].latitude, equals(historicalCleanPolyline[i].latitude));
        expect(activeCleanPolyline[i].longitude, equals(historicalCleanPolyline[i].longitude));
      }
      notifier.dispose();
    });

    // ==================== TRACK QUALITY TESTS (9..19) ====================

    test('09. Normal survey points remain completely valid', () {
      final t0 = DateTime.now();
      final rawPoints = List.generate(10, (i) {
        return TrackPoint(
          latitude: 3.5950 + (i * 0.0001),
          longitude: 98.6720,
          accuracy: 2.5,
          speed: 1.4,
          timestamp: t0.add(Duration(seconds: i * 2)),
        );
      });

      final cleaned = qualityEngine.cleanPoints(rawPoints);
      expect(cleaned.length, equals(10));
    });

    test('10. Isolated GPS spike is detected and excluded from clean polyline', () {
      final t0 = DateTime.now();
      final rawPoints = [
        TrackPoint(latitude: 3.5950, longitude: 98.6720, accuracy: 2.0, timestamp: t0),
        TrackPoint(latitude: 3.5951, longitude: 98.6720, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 1))),
        // Outlier spike bouncing 80 meters away and returning immediately
        TrackPoint(latitude: 3.5958, longitude: 98.6728, accuracy: 45.0, timestamp: t0.add(const Duration(seconds: 2))),
        TrackPoint(latitude: 3.5952, longitude: 98.6720, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 3))),
        TrackPoint(latitude: 3.5953, longitude: 98.6720, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 4))),
      ];

      final cleaned = qualityEngine.cleanPoints(rawPoints);
      expect(cleaned.length, equals(4));
      // Verify the spike coordinate is NOT in cleaned list
      expect(cleaned.any((p) => p.latitude == 3.5958), isFalse);
    });

    test('11. Unreasonable jump is detected and filtered', () {
      final t0 = DateTime.now();
      final rawPoints = [
        TrackPoint(latitude: 3.5950, longitude: 98.6720, timestamp: t0),
        TrackPoint(latitude: 3.5951, longitude: 98.6720, timestamp: t0.add(const Duration(seconds: 1))),
        // Jump 300 meters in 1 second
        TrackPoint(latitude: 3.5978, longitude: 98.6720, timestamp: t0.add(const Duration(seconds: 2))),
      ];

      final cleaned = qualityEngine.cleanPoints(rawPoints);
      expect(cleaned.length, equals(2));
      expect(cleaned.last.latitude, equals(3.5951));
    });

    test('12. Abnormal impossible speed is rejected', () {
      final t0 = DateTime.now();
      final p1 = TrackPoint(latitude: 3.5950, longitude: 98.6720, timestamp: t0);
      // Distance ~110m in 1 second = 110 m/s (396 km/h) -> abnormal
      final p2 = TrackPoint(latitude: 3.5960, longitude: 98.6720, timestamp: t0.add(const Duration(seconds: 1)));

      final cleaned = qualityEngine.cleanPoints([p1, p2]);
      expect(cleaned.length, equals(1));
      expect(cleaned.first.latitude, equals(3.5950));
    });

    test('13. Accuracy degradation above maxAcceptedAccuracy is handled', () {
      final t0 = DateTime.now();
      final rawPoints = [
        TrackPoint(latitude: 3.5950, longitude: 98.6720, accuracy: 3.0, timestamp: t0),
        TrackPoint(latitude: 3.5951, longitude: 98.6720, accuracy: 85.0, timestamp: t0.add(const Duration(seconds: 1))), // Degraded accuracy
        TrackPoint(latitude: 3.5952, longitude: 98.6720, accuracy: 4.0, timestamp: t0.add(const Duration(seconds: 2))),
      ];

      final cleaned = qualityEngine.cleanPoints(rawPoints);
      expect(cleaned.length, equals(2));
      expect(cleaned.any((p) => p.accuracy == 85.0), isFalse);
    });

    test('14. Normal turning movement is NOT rejected', () {
      final t0 = DateTime.now();
      // Right angle 90-degree turn at normal walking pace
      final turnPoints = [
        TrackPoint(latitude: 3.0000, longitude: 98.0000, accuracy: 2.0, speed: 1.2, timestamp: t0),
        TrackPoint(latitude: 3.0001, longitude: 98.0000, accuracy: 2.0, speed: 1.2, timestamp: t0.add(const Duration(seconds: 2))),
        TrackPoint(latitude: 3.0002, longitude: 98.0000, accuracy: 2.0, speed: 1.2, timestamp: t0.add(const Duration(seconds: 4))),
        // Turn East
        TrackPoint(latitude: 3.0002, longitude: 98.0001, accuracy: 2.0, speed: 1.2, timestamp: t0.add(const Duration(seconds: 6))),
        TrackPoint(latitude: 3.0002, longitude: 98.0002, accuracy: 2.0, speed: 1.2, timestamp: t0.add(const Duration(seconds: 8))),
      ];

      final cleaned = qualityEngine.cleanPoints(turnPoints);
      expect(cleaned.length, equals(5)); // All 5 points in turn preserved
    });

    test('15. Short legitimate movement (1m to 5m) is NOT rejected', () {
      final t0 = DateTime.now();
      final shortMoves = [
        TrackPoint(latitude: 3.595000, longitude: 98.672000, accuracy: 1.5, timestamp: t0),
        TrackPoint(latitude: 3.595015, longitude: 98.672000, accuracy: 1.5, timestamp: t0.add(const Duration(seconds: 2))), // ~1.6m move
        TrackPoint(latitude: 3.595030, longitude: 98.672000, accuracy: 1.5, timestamp: t0.add(const Duration(seconds: 4))), // ~1.6m move
      ];

      final cleaned = qualityEngine.cleanPoints(shortMoves);
      expect(cleaned.length, equals(3));
    });

    test('16. Consecutive valid points remain continuous', () {
      final t0 = DateTime.now();
      final points = List.generate(20, (i) => TrackPoint(
        latitude: 3.0 + (i * 0.00005),
        longitude: 98.0 + (i * 0.00005),
        accuracy: 2.0,
        timestamp: t0.add(Duration(seconds: i)),
      ));

      final cleaned = qualityEngine.cleanPoints(points);
      expect(cleaned.length, equals(20));
    });

    test('17. Raw track in SQLite remains strictly unchanged after quality filtering', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Raw Preservation Track',
        startTime: t0,
      ));

      final rawWithAnomaly = [
        TrackPoint(trackId: trackId, latitude: 3.0, longitude: 98.0, accuracy: 2.0, timestamp: t0),
        TrackPoint(trackId: trackId, latitude: 3.5, longitude: 98.5, accuracy: 90.0, timestamp: t0.add(const Duration(seconds: 1))), // Anomaly
        TrackPoint(trackId: trackId, latitude: 3.0001, longitude: 98.0001, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 2))),
      ];
      await db.insertPointsBatch(rawWithAnomaly, trackId);

      // Raw points in DB
      final dbRaw = await db.getPointsForTrack(trackId);
      expect(dbRaw.length, equals(3));
      expect(dbRaw[1].accuracy, equals(90.0)); // Stored raw without mutation

      // Derived clean polyline filters the anomaly
      final cleanPoly = qualityEngine.cleanPolyline(dbRaw);
      expect(cleanPoly.length, equals(2));

      // Re-verify DB raw points were untouched
      final dbRawAfter = await db.getPointsForTrack(trackId);
      expect(dbRawAfter.length, equals(3));
    });

    test('18. Clean track differs from raw only where quality rules require', () {
      final t0 = DateTime.now();
      final raw = [
        TrackPoint(latitude: 3.0, longitude: 98.0, accuracy: 2.0, timestamp: t0),
        TrackPoint(latitude: 3.0001, longitude: 98.0, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 1))),
        TrackPoint(latitude: 3.0002, longitude: 98.0, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 2))),
      ];

      final clean = qualityEngine.cleanPoints(raw);
      expect(clean.length, equals(raw.length));
    });

    test('19. Source data can regenerate clean track reproducibly at any time', () {
      final t0 = DateTime.now();
      final raw = [
        TrackPoint(latitude: 3.0, longitude: 98.0, accuracy: 2.0, timestamp: t0),
        TrackPoint(latitude: 3.08, longitude: 98.08, accuracy: 70.0, timestamp: t0.add(const Duration(seconds: 1))), // Spike
        TrackPoint(latitude: 3.0001, longitude: 98.0, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 2))),
      ];

      final clean1 = qualityEngine.cleanPoints(raw);
      final clean2 = qualityEngine.cleanPoints(raw);

      expect(clean1.length, equals(clean2.length));
      expect(clean1.first.latitude, equals(clean2.first.latitude));
      expect(clean1.last.latitude, equals(clean2.last.latitude));
    });

    // ==================== COMBINED TESTS (20..23) ====================

    test('20. Background track with turns + resume restores complete curve', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Turned Sleep Track',
        startTime: t0,
      ));

      final routeWithTurns = [
        TrackPoint(trackId: trackId, latitude: 3.00000, longitude: 98.00000, accuracy: 2.0, timestamp: t0),
        TrackPoint(trackId: trackId, latitude: 3.00005, longitude: 98.00000, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 2))),
        // Turn 1 East
        TrackPoint(trackId: trackId, latitude: 3.00005, longitude: 98.00005, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 4))),
        // Turn 2 North
        TrackPoint(trackId: trackId, latitude: 3.00010, longitude: 98.00005, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 6))),
        // Turn 3 West
        TrackPoint(trackId: trackId, latitude: 3.00010, longitude: 98.00000, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 8))),
        TrackPoint(trackId: trackId, latitude: 3.00015, longitude: 98.00000, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 10))),
      ];
      await db.insertPointsBatch(routeWithTurns, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: trackId,
        points: [routeWithTurns.first, routeWithTurns.last], // In-memory gap
      );

      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.cleanPolyline.length, equals(6));
      expect(notifier.state.cleanPolyline[2].longitude, equals(98.00005)); // Turn 1 present
      expect(notifier.state.cleanPolyline[3].latitude, equals(3.00010)); // Turn 2 present
      notifier.dispose();
    });

    test('21. Background track with GPS anomaly is cleaned upon resume', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Background Anomaly Track',
        startTime: t0,
      ));

      final rawWithSpike = [
        TrackPoint(trackId: trackId, latitude: 3.00000, longitude: 98.00000, accuracy: 2.0, timestamp: t0),
        TrackPoint(trackId: trackId, latitude: 3.00005, longitude: 98.00000, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 2))),
        // Spike recorded during sleep
        TrackPoint(trackId: trackId, latitude: 3.00500, longitude: 98.00500, accuracy: 65.0, timestamp: t0.add(const Duration(seconds: 3))),
        TrackPoint(trackId: trackId, latitude: 3.00010, longitude: 98.00000, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 4))),
      ];
      await db.insertPointsBatch(rawWithSpike, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);
      await notifier.resyncPointsFromDatabase(trackId);

      // Raw points contains 4 points
      expect(notifier.state.points.length, equals(4));
      // Clean polyline has filtered the spike
      expect(notifier.state.cleanPolyline.length, equals(3));
      notifier.dispose();
    });

    test('22. Resume + anomaly cleanup produces seamless clean track', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Seamless Cleanup Track',
        startTime: t0,
      ));

      final points = [
        TrackPoint(trackId: trackId, latitude: 3.00000, longitude: 98.00000, accuracy: 2.0, timestamp: t0),
        TrackPoint(trackId: trackId, latitude: 3.00005, longitude: 98.00000, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 2))),
        TrackPoint(trackId: trackId, latitude: 3.00010, longitude: 98.00000, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 4))),
        TrackPoint(trackId: trackId, latitude: 3.00015, longitude: 98.00000, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 6))),
      ];
      await db.insertPointsBatch(points, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);
      await notifier.resyncPointsFromDatabase(trackId);

      expect(notifier.state.cleanPolyline.length, equals(4));
      notifier.dispose();
    });

    test('23. Historical rendering equals live clean rendering identically', () async {
      final t0 = DateTime.now();
      final trackId = await db.insertTrack(Track(
        projectId: Project.defaultProjectId,
        name: 'Historical Equality Track',
        startTime: t0,
      ));

      final points = [
        TrackPoint(trackId: trackId, latitude: 3.00000, longitude: 98.00000, accuracy: 2.0, timestamp: t0),
        TrackPoint(trackId: trackId, latitude: 3.00005, longitude: 98.00000, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 2))),
        TrackPoint(trackId: trackId, latitude: 3.00010, longitude: 98.00000, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 4))),
        TrackPoint(trackId: trackId, latitude: 3.00500, longitude: 98.00500, accuracy: 70.0, timestamp: t0.add(const Duration(seconds: 5))), // Spike
        TrackPoint(trackId: trackId, latitude: 3.00015, longitude: 98.00000, accuracy: 2.0, timestamp: t0.add(const Duration(seconds: 6))),
      ];
      await db.insertPointsBatch(points, trackId);

      final notifier = TrackingStatsNotifier(initListeners: false);
      notifier.state = TrackingStats(status: TrackingStatus.recording, trackId: trackId);
      await notifier.resyncPointsFromDatabase(trackId);

      final liveCleanPoly = notifier.state.cleanPolyline;
      final historyCleanPoly = qualityEngine.cleanPolyline(await db.getPointsForTrack(trackId));

      expect(liveCleanPoly.length, equals(historyCleanPoly.length));
      for (int i = 0; i < liveCleanPoly.length; i++) {
        expect(liveCleanPoly[i].latitude, equals(historyCleanPoly[i].latitude));
        expect(liveCleanPoly[i].longitude, equals(historyCleanPoly[i].longitude));
      }
      notifier.dispose();
    });
  });
}
