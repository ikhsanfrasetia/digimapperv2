import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'helpers/test_db_helper.dart';

void main() {
  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('tracking_phase1');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  group('Track & TrackPoint Model Validation', () {
    test('TrackPoint validates valid coordinates correctly', () {
      final validPoint = TrackPoint(
        latitude: -6.1754,
        longitude: 106.8272,
        timestamp: DateTime.now(),
      );
      expect(validPoint.isValidCoordinate, isTrue);
    });

    test('TrackPoint rejects NaN and out-of-bound coordinates', () {
      final nanLat = TrackPoint(
        latitude: double.nan,
        longitude: 106.8272,
        timestamp: DateTime.now(),
      );
      expect(nanLat.isValidCoordinate, isFalse);

      final outOfBoundLat = TrackPoint(
        latitude: 95.0,
        longitude: 106.8272,
        timestamp: DateTime.now(),
      );
      expect(outOfBoundLat.isValidCoordinate, isFalse);

      final outOfBoundLng = TrackPoint(
        latitude: -6.1754,
        longitude: 190.0,
        timestamp: DateTime.now(),
      );
      expect(outOfBoundLng.isValidCoordinate, isFalse);
    });

    test('TrackingStats state helpers return correct status', () {
      final idleStats = TrackingStats(status: TrackingStatus.idle);
      expect(idleStats.isIdle, isTrue);
      expect(idleStats.isRecording, isFalse);
      expect(idleStats.isPaused, isFalse);

      final recStats = TrackingStats(status: TrackingStatus.recording);
      expect(recStats.isRecording, isTrue);
      expect(recStats.isIdle, isFalse);
      expect(recStats.isPaused, isFalse);

      final pausedStats = TrackingStats(status: TrackingStatus.paused);
      expect(pausedStats.isPaused, isTrue);
      expect(pausedStats.isRecording, isFalse);
      expect(pausedStats.isIdle, isFalse);
    });
  });

  group('Database Single Source of Truth & Batching Test', () {
    test('TrackDatabase inserts track, batch points, updates track on stop', () async {
      final db = TrackDatabase.instance;
      
      // 1. Start session -> Insert single track header
      final track = Track(
        name: 'Phase 1 Test Session',
        startTime: DateTime.now(),
        distance: 0,
        duration: Duration.zero,
      );
      final trackId = await db.insertTrack(track);
      expect(trackId, isPositive);

      // 2. Batch write points (simulating 25 points received with MAX_BUFFER_POINTS = 20)
      final batchPoints1 = List.generate(
        20,
        (i) => TrackPoint(
          trackId: trackId,
          latitude: -6.1750 + (i * 0.0001),
          longitude: 106.8270 + (i * 0.0001),
          accuracy: 3.5,
          speed: 1.4,
          timestamp: DateTime.now().add(Duration(seconds: i)),
        ),
      );
      await db.insertPointsBatch(batchPoints1, trackId);

      final batchPoints2 = List.generate(
        5,
        (i) => TrackPoint(
          trackId: trackId,
          latitude: -6.1770 + (i * 0.0001),
          longitude: 106.8290 + (i * 0.0001),
          accuracy: 2.8,
          speed: 1.2,
          timestamp: DateTime.now().add(Duration(seconds: 20 + i)),
        ),
      );
      // Flush on Stop
      await db.insertPointsBatch(batchPoints2, trackId);

      // 3. Stop session -> Update track header with final stats
      final updatedTrack = Track(
        id: trackId,
        name: 'Phase 1 Test Session',
        startTime: track.startTime,
        endTime: DateTime.now().add(const Duration(seconds: 25)),
        distance: 350.5,
        duration: const Duration(seconds: 25),
      );
      final rowsUpdated = await db.updateTrack(updatedTrack);
      expect(rowsUpdated, 1);

      // 4. Verify Data Integrity: Exactly 1 track with 25 points, all referencing trackId
      final allTracks = await db.getAllTracks();
      final savedTrack = allTracks.firstWhere((t) => t.id == trackId);
      expect(savedTrack.distance, 350.5);
      expect(savedTrack.duration.inSeconds, 25);
      expect(savedTrack.endTime, isNotNull);

      final points = await db.getPointsForTrack(trackId);
      expect(points.length, 25);
      for (final pt in points) {
        expect(pt.trackId, trackId);
      }

      // Cleanup
      await db.deleteTrack(trackId);
    });
  });
}
