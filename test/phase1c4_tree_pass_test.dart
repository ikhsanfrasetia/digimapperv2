import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/tree_mapping/domain/models/active_tree_target.dart';
import 'package:geotrack/features/tree_mapping/domain/models/detected_tree_box.dart';
import 'package:geotrack/features/tree_mapping/domain/models/position_fix.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tracked_tree_object.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_record.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_side_classification.dart';
import 'package:geotrack/features/tree_mapping/domain/services/tree_pass_detector.dart';
import 'package:geotrack/features/tree_mapping/domain/services/tree_side_selector.dart';

void main() {
  group('PHASE 1C.4 — Automatic Tree Mapping, Pass Counting & State Machine', () {
    late TreeSideSelector selector;
    late TreePassDetector passDetector;

    setUp(() {
      selector = const TreeSideSelector();
      passDetector = TreePassDetector();
    });

    test('TreeSideSelector selects physically nearest tree on each side prioritizing palm_base', () {
      final now = DateTime.now();
      final tracks = [
        // Left far tree (trunk)
        TrackedTreeObject(
          trackId: 'L-FAR-01',
          classId: 1,
          className: 'palm_trunk',
          confidence: 0.85,
          currentBox: const NormalizedBoundingBox(xmin: 0.1, ymin: 0.2, xmax: 0.3, ymax: 0.4), // height = 0.2
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        // Left near tree (palm_base) - should be selected for LEFT
        TrackedTreeObject(
          trackId: 'L-NEAR-01',
          classId: 0,
          className: 'palm_base',
          confidence: 0.75,
          currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.4, xmax: 0.40, ymax: 0.75), // height = 0.35
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        // Center tree (in dead zone 0.45..0.55) - should be ignored
        TrackedTreeObject(
          trackId: 'C-01',
          classId: 0,
          className: 'palm_base',
          confidence: 0.99,
          currentBox: const NormalizedBoundingBox(xmin: 0.46, ymin: 0.3, xmax: 0.54, ymax: 0.6),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        // Right near tree (palm_base) - should be selected for RIGHT
        TrackedTreeObject(
          trackId: 'R-NEAR-01',
          classId: 0,
          className: 'palm_base',
          confidence: 0.80,
          currentBox: const NormalizedBoundingBox(xmin: 0.65, ymin: 0.35, xmax: 0.90, ymax: 0.70),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
      ];

      final sides = selector.selectTrees(tracks);

      expect(sides.left, isNotNull);
      expect(sides.left!.track.trackId, equals('L-NEAR-01'));
      expect(sides.left!.side, equals(TreeSide.left));

      expect(sides.right, isNotNull);
      expect(sides.right!.track.trackId, equals('R-NEAR-01'));
      expect(sides.right!.side, equals(TreeSide.right));
    });

    test('TreePassDetector transitions through state machine and counts automatically when passed', () {
      final now = DateTime.now();
      final pos = PositionFix(
        latitude: 3.123456,
        longitude: 99.123456,
        accuracy: 2.5,
        heading: 90.0,
        timestamp: now,
      );

      // Frame 1: Newly detected candidate (NEW)
      SideCandidate leftCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-LEFT-101',
          classId: 0,
          className: 'palm_base',
          confidence: 0.85,
          currentBox: const NormalizedBoundingBox(xmin: 0.1, ymin: 0.2, xmax: 0.35, ymax: 0.45),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 15.0,
        estimatedDistance: 6.0,
      );

      var events = passDetector.updateTargets(
        leftCandidate: leftCandidate,
        rightCandidate: null,
        devicePosition: pos,
        sessionId: 'S-01',
      );
      expect(events, isEmpty);
      expect(passDetector.leftActiveTarget, isNotNull);
      expect(passDetector.leftActiveTarget!.state, equals(ActiveTreeState.newCandidate));

      // Frames 2-3: Consistent observations -> TRACKING / APPROACHING
      for (int f = 2; f <= 3; f++) {
        events = passDetector.updateTargets(
          leftCandidate: leftCandidate,
          rightCandidate: null,
          devicePosition: pos,
          sessionId: 'S-01',
        );
      }
      expect(passDetector.leftActiveTarget!.state, equals(ActiveTreeState.approaching));

      // Frame 4: User approaches, tree enters NEAR zone (distance = 4.0m, ymax = 0.72)
      leftCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-LEFT-101',
          classId: 0,
          className: 'palm_base',
          confidence: 0.88,
          currentBox: const NormalizedBoundingBox(xmin: 0.05, ymin: 0.3, xmax: 0.40, ymax: 0.75),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 4,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 20.0,
        estimatedDistance: 4.0,
      );

      events = passDetector.updateTargets(
        leftCandidate: leftCandidate,
        rightCandidate: null,
        devicePosition: pos,
        sessionId: 'S-01',
      );
      expect(passDetector.leftActiveTarget!.state, equals(ActiveTreeState.near));

      // Frame 5: Tree reaches closest point (distance = 3.2m)
      leftCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-LEFT-101',
          classId: 0,
          className: 'palm_base',
          confidence: 0.90,
          currentBox: const NormalizedBoundingBox(xmin: 0.02, ymin: 0.35, xmax: 0.42, ymax: 0.85),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 5,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 22.0,
        estimatedDistance: 3.2,
      );
      events = passDetector.updateTargets(
        leftCandidate: leftCandidate,
        rightCandidate: null,
        devicePosition: pos,
        sessionId: 'S-01',
      );
      expect(passDetector.leftActiveTarget!.state, equals(ActiveTreeState.near));

      // Frame 6: User walks past tree -> tree moves past bottom of screen (ymax >= 0.90) -> AUTOMATIC COUNT!
      leftCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-LEFT-101',
          classId: 0,
          className: 'palm_base',
          confidence: 0.90,
          currentBox: const NormalizedBoundingBox(xmin: 0.01, ymin: 0.45, xmax: 0.45, ymax: 0.94),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 6,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 22.0,
        estimatedDistance: 3.5,
      );

      events = passDetector.updateTargets(
        leftCandidate: leftCandidate,
        rightCandidate: null,
        devicePosition: pos,
        sessionId: 'S-01',
      );
      // Second consecutive observation past tree (Section 14 requirement)
      events = passDetector.updateTargets(
        leftCandidate: leftCandidate,
        rightCandidate: null,
        devicePosition: pos,
        sessionId: 'S-01',
      );

      // Verification of Automatic Count
      expect(events.length, equals(1));
      expect(events.first.trackId, equals('T-LEFT-101'));
      expect(events.first.side, equals(TreeSide.left));
      expect(passDetector.countedCount, equals(1));
      expect(passDetector.leftCount, equals(1));
      expect(passDetector.rightCount, equals(0));

      // Active target is cleared immediately so next tree can be selected
      expect(passDetector.leftActiveTarget, isNull);
    });

    test('TreePassDetector enforces spatial and trackId duplicate protection', () {
      final now = DateTime.now();
      final pos = PositionFix(
        latitude: 3.500000,
        longitude: 99.500000,
        accuracy: 2.0,
        heading: 0.0,
        timestamp: now,
      );

      // Preload already counted tree
      passDetector.loadExistingTrees([
        TreeMappingRecord(
          sessionId: 'OLD-SESSION',
          trackId: 'OLD-T001',
          side: TreeSide.left,
          latitude: 3.500020, // ~2.2 meters away
          longitude: 99.500000,
          accuracy: 2.0,
          deviceLatitude: 3.500000,
          deviceLongitude: 99.500000,
          confidence: 0.9,
          detectionClass: 'palm_base',
          createdAt: now,
          updatedAt: now,
          status: TreeRecordStatus.confirmed,
        ),
      ]);

      expect(passDetector.countedCount, equals(1));

      // Candidate at exact same spot within duplicate radius (3.0m)
      final duplicateCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'NEW-TRACK-DUPE',
          classId: 0,
          className: 'palm_base',
          confidence: 0.85,
          currentBox: const NormalizedBoundingBox(xmin: 0.1, ymin: 0.5, xmax: 0.35, ymax: 0.8),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 15.0,
        estimatedDistance: 2.2,
      );

      final events = passDetector.updateTargets(
        leftCandidate: duplicateCandidate,
        rightCandidate: null,
        devicePosition: pos,
        sessionId: 'S-02',
      );

      expect(events, isEmpty);
      // Total count remains 1, no duplicate added
      expect(passDetector.countedCount, equals(1));
    });
  });
}
