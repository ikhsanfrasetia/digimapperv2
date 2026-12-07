import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geotrack/features/tracking/domain/engine/tracking_profile.dart';
import 'package:geotrack/features/tracking/domain/engine/gps_quality_filter.dart';
import 'package:geotrack/features/tracking/domain/engine/outlier_detector.dart';
import 'package:geotrack/features/tracking/domain/engine/kalman_filter.dart';
import 'package:geotrack/features/tracking/domain/engine/turn_detector.dart';
import 'package:geotrack/features/tracking/domain/engine/adaptive_gps_engine.dart';

Position createPos({
  required double latitude,
  required double longitude,
  double accuracy = 5.0,
  double altitude = 100.0,
  double speed = 1.4,
  double heading = 0.0,
  DateTime? timestamp,
}) {
  return Position(
    latitude: latitude,
    longitude: longitude,
    timestamp: timestamp ?? DateTime.now(),
    accuracy: accuracy,
    altitude: altitude,
    altitudeAccuracy: 1.0,
    heading: heading,
    headingAccuracy: 1.0,
    speed: speed,
    speedAccuracy: 0.5,
  );
}

void main() {
  group('PHASE 4 — Test A: GPS Quality Filter Validation', () {
    final filter = GpsQualityFilter(profile: const TrackingProfile());

    test('Accepts clean and valid GPS fix', () {
      final pos = createPos(latitude: 3.5951, longitude: 98.6722, accuracy: 4.5, speed: 1.2);
      final result = filter.validate(pos);
      expect(result.isValid, isTrue);
      expect(result.rejectionReason, isNull);
    });

    test('Rejects NaN and Infinite coordinates', () {
      final nanLat = createPos(latitude: double.nan, longitude: 98.67);
      expect(filter.validate(nanLat).isValid, isFalse);

      final infLng = createPos(latitude: 3.59, longitude: double.infinity);
      expect(filter.validate(infLng).isValid, isFalse);
    });

    test('Rejects out-of-bound coordinates', () {
      final outLat = createPos(latitude: 95.0, longitude: 98.67);
      expect(filter.validate(outLat).isValid, isFalse);

      final outLng = createPos(latitude: 3.59, longitude: 185.0);
      expect(filter.validate(outLng).isValid, isFalse);
    });

    test('Rejects poor accuracy above threshold', () {
      final poorAcc = createPos(latitude: 3.59, longitude: 98.67, accuracy: 80.0);
      expect(filter.validate(poorAcc).isValid, isFalse);
    });

    test('Rejects future timestamp', () {
      final futurePos = createPos(
        latitude: 3.59,
        longitude: 98.67,
        timestamp: DateTime.now().add(const Duration(hours: 2)),
      );
      expect(filter.validate(futurePos).isValid, isFalse);
    });

    test('Rejects impossible speed', () {
      final supersonic = createPos(latitude: 3.59, longitude: 98.67, speed: 200.0); // 720 km/h
      expect(filter.validate(supersonic).isValid, isFalse);
    });

    test('Rejects stale GPS fix older than 10 seconds', () {
      final now = DateTime(2026, 9, 24, 10, 0, 20);
      final stalePos = createPos(
        latitude: 3.59,
        longitude: 98.67,
        accuracy: 5.0,
        timestamp: now.subtract(const Duration(seconds: 11)),
      );
      final result = filter.validate(stalePos, now: now);
      expect(result.isValid, isFalse);
      expect(result.rejectionReason, contains('Stale GPS fix'));
    });

    test('Relaxes accuracy limit to 45m after 15s without valid fix even at speed 0', () {
      final localFilter = GpsQualityFilter(profile: const TrackingProfile());
      final t0 = DateTime(2026, 9, 24, 10, 0, 0);

      final initialValid = createPos(
        latitude: 3.59,
        longitude: 98.67,
        accuracy: 10.0,
        speed: 0.0,
        timestamp: t0,
      );
      expect(localFilter.validate(initialValid, now: t0).isValid, isTrue);

      // At +10s (< 15s), 40m accuracy is still rejected against 30m hard limit.
      final t10 = t0.add(const Duration(seconds: 10));
      expect(
        localFilter.validate(
          createPos(latitude: 3.59, longitude: 98.67, accuracy: 40.0, speed: 0.0, timestamp: t10),
          now: t10,
        ).isValid,
        isFalse,
      );

      // At +15s with speed == 0.0 (not confirmed stationary), canopy grace (45m) allows 40m fix.
      final t15 = t0.add(const Duration(seconds: 15));
      expect(
        localFilter.validate(
          createPos(latitude: 3.59, longitude: 98.67, accuracy: 40.0, speed: 0.0, timestamp: t15),
          now: t15,
        ).isValid,
        isTrue,
      );

      // Immediately after a fix passes, hard limit resets to 30m.
      final t16 = t0.add(const Duration(seconds: 16));
      expect(
        localFilter.validate(
          createPos(latitude: 3.59, longitude: 98.67, accuracy: 40.0, speed: 0.0, timestamp: t16),
          now: t16,
        ).isValid,
        isFalse,
      );
    });
  });

  group('PHASE 4 — Test B: Outlier & Suspicious Jump Detection', () {
    final detector = GpsOutlierDetector(profile: const TrackingProfile());

    test('Detects and flags impossible 500m jump in 1s while moving slowly', () {
      final t0 = DateTime(2026, 9, 24, 10, 0, 0);

      // Point A: Base fix
      final pA = createPos(latitude: 3.5900, longitude: 98.6700, timestamp: t0);
      expect(detector.checkOutlier(pA).isOutlier, isFalse);

      // Point B: 5m away, 1s later
      final pB = createPos(latitude: 3.590045, longitude: 98.6700, timestamp: t0.add(const Duration(seconds: 1)));
      expect(detector.checkOutlier(pB).isOutlier, isFalse);

      // Point C: 500m teleport jump in 1s!
      final pC = createPos(latitude: 3.594500, longitude: 98.6700, timestamp: t0.add(const Duration(seconds: 2)));
      final resultC = detector.checkOutlier(pC);
      expect(resultC.isOutlier, isTrue);
      expect(resultC.reason, contains('Massive position jump'));
    });
  });

  group('PHASE 4 — Test C & D: Kalman Filter Jitter Smoothing on Straight Line', () {
    test('Kalman filter reduces lateral noise variance along straight line', () {
      final kalman = GpsKalmanFilter();
      final t0 = DateTime(2026, 9, 24, 10, 0, 0);

      const trueLng = 98.670000;
      final rawLatPoints = <double>[];
      final rawLngPoints = <double>[];
      final filteredLatPoints = <double>[];
      final filteredLngPoints = <double>[];

      // Simulate walking North along constant Longitude 98.6700 with ±0.00005 deg lateral noise (~5.5m noise)
      final random = Random(42);
      for (int i = 0; i < 20; i++) {
        final trueLat = 3.590000 + (i * 0.00005);
        final noiseLng = trueLng + ((random.nextDouble() - 0.5) * 0.00008);

        rawLatPoints.add(trueLat);
        rawLngPoints.add(noiseLng);

        final result = kalman.process(
          rawLat: trueLat,
          rawLng: noiseLng,
          accuracy: 6.0,
          timestamp: t0.add(Duration(seconds: i)),
          speed: 1.4,
        );

        filteredLatPoints.add(result.latitude);
        filteredLngPoints.add(result.longitude);
      }

      // Calculate Longitude Variance of Raw vs Filtered
      double rawLngVar = 0.0;
      double filteredLngVar = 0.0;

      for (int i = 0; i < 20; i++) {
        rawLngVar += pow(rawLngPoints[i] - trueLng, 2);
        filteredLngVar += pow(filteredLngPoints[i] - trueLng, 2);
      }

      // Filtered lateral jitter must be lower than raw jitter
      expect(filteredLngVar, lessThan(rawLngVar));
    });
  });

  group('PHASE 4 — Test E & F: Turn & U-Turn Detection and Preservation', () {
    test('Detects 90-degree turn accurately', () {
      final detector = TurnDetector(profile: const TrackingProfile());

      // Walk North: Bearing 0
      detector.processPoint(lat: 3.5900, lng: 98.6700, speed: 1.4, heading: 0.0);
      detector.processPoint(lat: 3.5901, lng: 98.6700, speed: 1.4, heading: 0.0);

      // Turn East: Bearing 90
      final isTurn = detector.processPoint(lat: 3.5901, lng: 98.6701, speed: 1.4, heading: 90.0);
      expect(isTurn, isTrue);
    });

    test('Detects 180-degree U-turn accurately', () {
      final detector = TurnDetector(profile: const TrackingProfile());

      // Heading North: 0°
      detector.processPoint(lat: 3.5900, lng: 98.6700, speed: 1.4, heading: 0.0);
      // Turn South: 180°
      final isTurn = detector.processPoint(lat: 3.5899, lng: 98.6700, speed: 1.4, heading: 180.0);
      expect(isTurn, isTrue);
    });
  });

  group('PHASE 4 — Test G & H: Adaptive Engine Decimation & Profile Switching', () {
    test('Stationary mode suppresses duplicate jitter points while tracking is active', () {
      final engine = AdaptiveGpsEngine();
      final t0 = DateTime(2026, 9, 24, 10, 0, 0);

      // Point 1: First point is recorded
      final r1 = engine.processPosition(
        createPos(
          latitude: 3.590000,
          longitude: 98.670000,
          speed: 0.0,
          timestamp: t0,
        ),
        now: t0,
      );
      expect(r1.shouldRecordPoint, isTrue);
      expect(r1.mode, SamplingMode.stationary);

      // Feed 4 consecutive stationary points within 1 second each with 0.3m noise
      int recordedCount = 0;
      for (int i = 1; i <= 4; i++) {
        final ti = t0.add(Duration(seconds: i));
        final r = engine.processPosition(
          createPos(
            latitude: 3.590000 + (i * 0.000001), // ~0.1m displacement
            longitude: 98.670000,
            speed: 0.0,
            timestamp: ti,
          ),
          now: ti,
        );
        expect(r.mode, SamplingMode.stationary);
        if (r.shouldRecordPoint) recordedCount++;
      }

      // Minor stationary jitter points are suppressed to save battery & DB writes
      expect(recordedCount, 0);
    });

    test('Mode changes dynamically with speed and turn', () {
      final engine = AdaptiveGpsEngine();
      final t0 = DateTime(2026, 9, 24, 10, 0, 0);

      // 1. Slow walk (1.0 m/s)
      final rSlow = engine.processPosition(
        createPos(
          latitude: 3.5900,
          longitude: 98.6700,
          speed: 1.0,
          timestamp: t0,
        ),
        now: t0,
      );
      expect(rSlow.mode, SamplingMode.slowMovement);

      // 2. High speed vehicle (15 m/s = 54 km/h)
      final tHigh = t0.add(const Duration(seconds: 3));
      final rHigh = engine.processPosition(
        createPos(
          latitude: 3.5910,
          longitude: 98.6700,
          speed: 15.0,
          timestamp: tHigh,
        ),
        now: tHigh,
      );
      expect(rHigh.mode, SamplingMode.highSpeed);
    });
  });

  group('PHASE 4 — Test I: Pause and Resume State Reset', () {
    test('Pause and Resume avoids coordinate jumps', () {
      final engine = AdaptiveGpsEngine();
      final t0 = DateTime(2026, 9, 24, 10, 0, 0);

      // Record Point 1
      engine.processPosition(
        createPos(latitude: 3.5900, longitude: 98.6700, speed: 1.2, timestamp: t0),
        now: t0,
      );

      // Pause for 15 minutes
      engine.onPause();

      // Resume at 10:15:00
      engine.onResume();
      final t1 = t0.add(const Duration(minutes: 15));

      // First point after resume
      final rResume = engine.processPosition(
        createPos(
          latitude: 3.5905,
          longitude: 98.6700,
          speed: 1.2,
          timestamp: t1,
        ),
        now: t1,
      );

      expect(rResume.isAccepted, isTrue);
      expect(rResume.isOutlier, isFalse);
    });
  });
}
