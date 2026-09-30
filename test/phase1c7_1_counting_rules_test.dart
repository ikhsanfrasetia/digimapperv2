import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geotrack/features/settings/domain/providers/settings_provider.dart';
import 'package:geotrack/features/tree_mapping/domain/models/detected_tree_box.dart';
import 'package:geotrack/features/tree_mapping/domain/models/position_fix.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tracked_tree_object.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_side_classification.dart';
import 'package:geotrack/features/tree_mapping/domain/services/tree_side_selector.dart';
import 'package:geotrack/features/tree_mapping/domain/services/tree_pass_detector.dart';

void main() {
  group('PHASE 1C.7.1 — Tree Counting Rules Refinement Tests', () {
    test('A. Non-palm classes (e.g. weed, person, tractor) are strictly ignored', () {
      const selector = TreeSideSelector(maxCountingDistanceMeters: 7.0);
      final detector = TreePassDetector(maxTreeCountingDistanceMeters: 7.0, minObservations: 1);
      final now = DateTime.now();

      // Track 1: Non-palm class (e.g. weed / tractor / person)
      final nonPalmTrack = TrackedTreeObject(
        trackId: 'NON-PALM-01',
        classId: 5,
        className: 'weed',
        confidence: 0.95,
        currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.35, xmax: 0.40, ymax: 0.75),
        state: TrackState.active,
        firstSeenFrame: 1,
        lastSeenFrame: 1,
        firstSeenTimestamp: now,
        lastSeenTimestamp: now,
      );

      // Track 2: Valid palm_base
      final palmBaseTrack = TrackedTreeObject(
        trackId: 'PALM-BASE-01',
        classId: 0,
        className: 'palm_base',
        confidence: 0.85,
        currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.35, xmax: 0.40, ymax: 0.75),
        state: TrackState.active,
        firstSeenFrame: 1,
        lastSeenFrame: 1,
        firstSeenTimestamp: now,
        lastSeenTimestamp: now,
      );

      final result = selector.selectTrees([nonPalmTrack, palmBaseTrack]);
      expect(result.left, isNotNull);
      expect(result.left!.track.trackId, equals('PALM-BASE-01'));
      expect(result.left!.track.className, equals('palm_base'));

      // If a non-palm candidate is fed directly to TreePassDetector, it is strictly ignored
      final nonPalmCandidate = SideCandidate(
        track: nonPalmTrack,
        side: TreeSide.left,
        score: 15.0,
        estimatedDistance: 4.0,
      );

      detector.updateTargets(
        leftCandidate: nonPalmCandidate,
        rightCandidate: null,
        devicePosition: null,
        sessionId: 'TEST',
      );
      expect(detector.leftActiveTarget, isNull);
      expect(detector.ignoredNonPalmCount, equals(1));
    });

    test('B. Radius 7.0m Gate: 6.9m and 7.0m eligible, 7.1m rejected', () {
      const selector7m = TreeSideSelector(maxCountingDistanceMeters: 7.0);

      // 1. Tree at ~6.9m (box height 0.26 -> 1.8 / 0.26 = 6.92m)
      final track69m = TrackedTreeObject(
        trackId: 'T-6.9M',
        classId: 0,
        className: 'palm_base',
        confidence: 0.80,
        currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.30, xmax: 0.40, ymax: 0.56), // height 0.26
        state: TrackState.active,
        firstSeenFrame: 1,
        lastSeenFrame: 1,
        firstSeenTimestamp: DateTime.now(),
        lastSeenTimestamp: DateTime.now(),
      );

      // 2. Tree at ~7.1m (box height 0.25 -> 1.8 / 0.25 = 7.20m)
      final track71m = TrackedTreeObject(
        trackId: 'T-7.1M',
        classId: 0,
        className: 'palm_base',
        confidence: 0.80,
        currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.30, xmax: 0.40, ymax: 0.55), // height 0.25
        state: TrackState.active,
        firstSeenFrame: 1,
        lastSeenFrame: 1,
        firstSeenTimestamp: DateTime.now(),
        lastSeenTimestamp: DateTime.now(),
      );

      final res69 = selector7m.selectTrees([track69m]);
      expect(res69.left, isNotNull);
      expect(res69.left!.track.trackId, equals('T-6.9M'));

      final res71 = selector7m.selectTrees([track71m]);
      expect(res71.left, isNull); // Rejected by 7.0m radius gate
    });

    test('C. Configurable Radius changed to 5.0m: 4.9m eligible, 5.1m rejected', () {
      const selector5m = TreeSideSelector(maxCountingDistanceMeters: 5.0);

      // 1. Tree at ~4.86m (box height 0.37 -> 1.8 / 0.37 = 4.86m)
      final track49m = TrackedTreeObject(
        trackId: 'T-4.9M',
        classId: 0,
        className: 'palm_base',
        confidence: 0.80,
        currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.30, xmax: 0.40, ymax: 0.67), // height 0.37
        state: TrackState.active,
        firstSeenFrame: 1,
        lastSeenFrame: 1,
        firstSeenTimestamp: DateTime.now(),
        lastSeenTimestamp: DateTime.now(),
      );

      // 2. Tree at ~5.14m (box height 0.35 -> 1.8 / 0.35 = 5.14m)
      final track51m = TrackedTreeObject(
        trackId: 'T-5.1M',
        classId: 0,
        className: 'palm_base',
        confidence: 0.80,
        currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.30, xmax: 0.40, ymax: 0.65), // height 0.35
        state: TrackState.active,
        firstSeenFrame: 1,
        lastSeenFrame: 1,
        firstSeenTimestamp: DateTime.now(),
        lastSeenTimestamp: DateTime.now(),
      );

      final res49 = selector5m.selectTrees([track49m]);
      expect(res49.left, isNotNull);
      expect(res49.left!.track.trackId, equals('T-4.9M'));

      final res51 = selector5m.selectTrees([track51m]);
      expect(res51.left, isNull); // 5.14m is > 5.0m, rejected
    });

    test('D. Single Physical Palm: palm_trunk + palm_base merge into ONE Tree ID', () {
      final detector = TreePassDetector(
        maxTreeCountingDistanceMeters: 7.0,
        sameTreeAssociationRadius: 2.0,
        minObservations: 1,
      );
      final now = DateTime.now();

      final fix = PositionFix(
        latitude: 3.5950,
        longitude: 98.6720,
        accuracy: 2.0,
        heading: 0.0,
        timestamp: now,
      );

      // Frame 1: palm_trunk detected first at 4.8m
      final trunkCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'TRACK-TRUNK-01',
          classId: 1,
          className: 'palm_trunk',
          confidence: 0.78,
          currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.20, xmax: 0.40, ymax: 0.60),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 12.0,
        estimatedDistance: 4.8,
      );

      detector.updateTargets(
        leftCandidate: trunkCandidate,
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'TEST',
      );

      expect(detector.leftActiveTarget, isNotNull);
      final assignedTreeId = detector.leftActiveTarget!.treeId; // e.g. T-L001
      expect(assignedTreeId, startsWith('T-L'));
      expect(detector.leftActiveTarget!.className, equals('palm_trunk'));

      // Frame 2: palm_base of SAME physical tree detected (with different track ID from detector, at 4.5m)
      final baseCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'TRACK-BASE-01', // Different raw track ID
          classId: 0,
          className: 'palm_base',
          confidence: 0.88,
          currentBox: const NormalizedBoundingBox(xmin: 0.16, ymin: 0.35, xmax: 0.41, ymax: 0.75),
          state: TrackState.active,
          firstSeenFrame: 2,
          lastSeenFrame: 2,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 22.0,
        estimatedDistance: 4.5, // Proximity < 2.0m from trunk
      );

      detector.updateTargets(
        leftCandidate: baseCandidate,
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'TEST',
      );

      // MUST retain SAME Tree ID (no new tree sequence increment)
      expect(detector.leftActiveTarget, isNotNull);
      expect(detector.leftActiveTarget!.treeId, equals(assignedTreeId));
      // Anchor upgraded to palm_base (primary anchor)
      expect(detector.leftActiveTarget!.className, equals('palm_base'));
      expect(detector.sameTreeMergeCount, equals(1));
    });

    test('E. Same tree counted only once and subsequent detections do not double count', () {
      final detector = TreePassDetector(
        maxTreeCountingDistanceMeters: 7.0,
        sameTreeAssociationRadius: 2.0,
        duplicateRadiusMeters: 3.0,
        minObservations: 1,
      );
      final now = DateTime.now();

      final fix = PositionFix(
        latitude: 3.5950,
        longitude: 98.6720,
        accuracy: 2.0,
        heading: 0.0,
        timestamp: now,
      );

      final candidate = SideCandidate(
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

      // Acquire and pass tree
      detector.updateTargets(
        leftCandidate: candidate.copyWith(estimatedDistance: 4.0),
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'TEST',
      );
      detector.updateTargets(
        leftCandidate: candidate,
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'TEST',
      );
      final events = detector.updateTargets(
        leftCandidate: candidate,
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'TEST',
      );

      expect(events.length, equals(1));
      expect(detector.countedCount, equals(1));

      // Re-detect palm_trunk of the same physical tree later
      final reseenTrunk = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-002-TRUNK',
          classId: 1,
          className: 'palm_trunk',
          confidence: 0.80,
          currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.50, xmax: 0.40, ymax: 0.80),
          state: TrackState.active,
          firstSeenFrame: 4,
          lastSeenFrame: 4,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 15.0,
        estimatedDistance: 3.2,
      );

      detector.updateTargets(
        leftCandidate: reseenTrunk,
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'TEST',
      );

      // Total count MUST remain 1
      expect(detector.countedCount, equals(1));
    });

    test('F. Configurable tree detection radius persists across app restart via SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({
        'max_tree_counting_distance': 6.5,
        'same_tree_association_radius': 2.5,
      });

      final notifier = SettingsNotifier();
      // Allow async loadSettings to complete
      await Future.delayed(const Duration(milliseconds: 100));

      expect(notifier.state.maxTreeCountingDistanceMeters, equals(6.5));
      expect(notifier.state.sameTreeAssociationRadius, equals(2.5));

      // Update to 8.0m and verify persistence
      await notifier.setMaxTreeCountingDistance(8.0);
      expect(notifier.state.maxTreeCountingDistanceMeters, equals(8.0));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('max_tree_counting_distance'), equals(8.0));
    });
  });
}
