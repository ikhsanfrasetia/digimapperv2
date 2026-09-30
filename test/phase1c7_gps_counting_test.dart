import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/tree_mapping/domain/models/detected_tree_box.dart';
import 'package:geotrack/features/tree_mapping/domain/models/position_fix.dart';
import 'package:geotrack/features/tree_mapping/domain/models/relative_tree_geometry.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tracked_tree_object.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_side_classification.dart';
import 'package:geotrack/features/tree_mapping/domain/services/tree_side_selector.dart';
import 'package:geotrack/features/tree_mapping/domain/services/tree_pass_detector.dart';

void main() {
  group('PHASE 1C.7 — GPS-Validated Automatic Tree Counting Tests', () {
    test('1. Hard 7-meter candidate gate rejects trees beyond 7.0m', () {
      const selector = TreeSideSelector(maxCountingDistanceMeters: 7.0);

      // Track 1: Far palm base at 9.0m (bbox height small = 0.25 -> ~10m)
      final farTrack = TrackedTreeObject(
        trackId: 'T-FAR',
        classId: 0,
        className: 'palm_base',
        confidence: 0.85,
        currentBox: const NormalizedBoundingBox(xmin: 0.10, ymin: 0.20, xmax: 0.30, ymax: 0.40), // height 0.20 -> dist 12.5m
        state: TrackState.active,
        firstSeenFrame: 1,
        lastSeenFrame: 1,
        firstSeenTimestamp: DateTime.now(),
        lastSeenTimestamp: DateTime.now(),
      );

      // Track 2: Close palm base at 4.5m (bbox height 0.55 -> ~4.5m)
      final closeTrack = TrackedTreeObject(
        trackId: 'T-CLOSE',
        classId: 0,
        className: 'palm_base',
        confidence: 0.80,
        currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.30, xmax: 0.40, ymax: 0.85), // height 0.55 -> dist 4.5m
        state: TrackState.active,
        firstSeenFrame: 1,
        lastSeenFrame: 1,
        firstSeenTimestamp: DateTime.now(),
        lastSeenTimestamp: DateTime.now(),
      );

      final result = selector.selectTrees([farTrack, closeTrack]);
      expect(result.left, isNotNull);
      expect(result.left!.track.trackId, equals('T-CLOSE'));
      expect(result.left!.estimatedDistance, lessThanOrEqualTo(7.0));
    });

    test('2. Local Relative ENU Geometry calculates forward and lateral displacements correctly', () {
      // User heading 0° (North), tree at 5m bearing 330° (30° to the left)
      final geomLeft = RelativeTreeGeometry.fromDistanceAndBearing(
        distance: 5.0,
        treeBearing: 330.0,
        deviceHeading: 0.0,
      );

      expect(geomLeft.relativeBearing, closeTo(-30.0, 0.1));
      expect(geomLeft.forwardDisplacement, greaterThan(4.0)); // ahead
      expect(geomLeft.lateralDisplacement, lessThan(-2.0)); // left

      // Tree directly behind user (bearing 180°, heading 0°)
      final geomBehind = RelativeTreeGeometry.fromDistanceAndBearing(
        distance: 4.0,
        treeBearing: 180.0,
        deviceHeading: 0.0,
      );

      expect(geomBehind.forwardDisplacement, closeTo(-4.0, 0.1)); // behind
    });

    test('3. GPS Accuracy Gate pauses count event generation when accuracy > 5.0m', () {
      final detector = TreePassDetector(
        maxGpsAccuracyForCounting: 5.0,
        minObservations: 1,
      );
      final now = DateTime.now();

      final candidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-001',
          classId: 0,
          className: 'palm_base',
          confidence: 0.85,
          currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.35, xmax: 0.40, ymax: 0.75),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 15.0,
        estimatedDistance: 3.5, // NEAR
      );

      // Frame 1: Acquired with Good GPS (accuracy 2.1m)
      final fixGood = PositionFix(
        latitude: 3.5950,
        longitude: 98.6720,
        accuracy: 2.1,
        heading: 0.0,
        timestamp: now,
        source: PositionSource.gnss,
      );

      detector.updateTargets(
        leftCandidate: candidate,
        rightCandidate: null,
        devicePosition: fixGood,
        sessionId: 'TEST-SESSION',
      );
      expect(detector.leftActiveTarget, isNotNull);
      expect(detector.isGpsAccuracyValid, isTrue);

      // Frame 2: Tree passes behind user, BUT GPS degrades to 8.5m (> 5.0m gate)
      final fixPoor = PositionFix(
        latitude: 3.5951,
        longitude: 98.6720,
        accuracy: 8.5,
        heading: 0.0,
        timestamp: now.add(const Duration(milliseconds: 500)),
        source: PositionSource.gnss,
      );

      final passedCandidate = SideCandidate(
        track: candidate.track.copyWith(
          currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.80, xmax: 0.40, ymax: 0.95), // past bottom edge
        ),
        side: TreeSide.left,
        score: 15.0,
        estimatedDistance: 4.8,
        relativeGeometry: RelativeTreeGeometry.fromDistanceAndBearing(
          distance: 4.8,
          treeBearing: 180.0, // Behind
          deviceHeading: 0.0,
        ),
      );

      final events1 = detector.updateTargets(
        leftCandidate: passedCandidate,
        rightCandidate: null,
        devicePosition: fixPoor,
        sessionId: 'TEST-SESSION',
      );

      // Counting MUST be paused because GPS accuracy > 5.0m!
      expect(detector.isGpsAccuracyValid, isFalse);
      expect(events1.isEmpty, isTrue);
      expect(detector.countedCount, equals(0));

      // Frame 3: GPS accuracy recovers to 2.8m (<= 5.0m)
      final fixRecovered = PositionFix(
        latitude: 3.5952,
        longitude: 98.6720,
        accuracy: 2.8,
        heading: 0.0,
        timestamp: now.add(const Duration(milliseconds: 1000)),
        source: PositionSource.gnss,
      );

      final events2 = detector.updateTargets(
        leftCandidate: passedCandidate,
        rightCandidate: null,
        devicePosition: fixRecovered,
        sessionId: 'TEST-SESSION',
      );

      // Now pass event fires cleanly!
      expect(detector.isGpsAccuracyValid, isTrue);
      expect(events2.length, equals(1));
      expect(detector.countedCount, equals(1));
    });

    test('4. 3-Level Duplicate Protection prevents double counting physical trees within 3.0m', () {
      final detector = TreePassDetector(
        duplicateRadiusMeters: 3.0,
        minObservations: 1,
      );
      final now = DateTime.now();

      final fix = PositionFix(
        latitude: 3.595000,
        longitude: 98.672000,
        accuracy: 2.0,
        heading: 0.0,
        timestamp: now,
        source: PositionSource.gnss,
      );

      // Pass tree 1 at (3.595010, 98.672010)
      final candidate1 = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-001',
          classId: 0,
          className: 'palm_base',
          confidence: 0.85,
          currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.85, xmax: 0.40, ymax: 0.95),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 15.0,
        estimatedDistance: 3.0,
      );

      // Step 1: Count Tree 1 (Acquire -> Near -> Pass)
      detector.updateTargets(
        leftCandidate: candidate1.copyWith(estimatedDistance: 4.0),
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'TEST',
      );
      // Move past (requires 2 consecutive observations past tree)
      detector.updateTargets(
        leftCandidate: candidate1,
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'TEST',
      );
      final passEvents = detector.updateTargets(
        leftCandidate: candidate1,
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'TEST',
      );
      expect(passEvents.length, equals(1));
      expect(detector.countedCount, equals(1));

      // Step 2: Inject a new track ID 'T-002' but at the exact same location (<= 3.0m away)
      final duplicateCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-002', // New track ID
          classId: 0,
          className: 'palm_base',
          confidence: 0.90,
          currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.50, xmax: 0.40, ymax: 0.80),
          state: TrackState.active,
          firstSeenFrame: 2,
          lastSeenFrame: 2,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 15.0,
        estimatedDistance: 3.5,
      );

      detector.updateTargets(
        leftCandidate: duplicateCandidate,
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'TEST',
      );

      // Total count MUST remain 1 because it is a spatial duplicate!
      expect(detector.countedCount, equals(1));
    });
  });
}
