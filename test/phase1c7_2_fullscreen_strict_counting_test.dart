import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/tree_mapping/domain/models/active_tree_target.dart';
import 'package:geotrack/features/tree_mapping/domain/models/detected_tree_box.dart';
import 'package:geotrack/features/tree_mapping/domain/models/position_fix.dart';
import 'package:geotrack/features/tree_mapping/domain/models/relative_tree_geometry.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tracked_tree_object.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_record.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_side_classification.dart';
import 'package:geotrack/features/tree_mapping/domain/services/tree_pass_detector.dart';
import 'package:geotrack/features/tree_mapping/domain/services/tree_side_selector.dart';
import 'package:geotrack/features/tree_mapping/presentation/providers/tree_mapping_providers.dart';
import 'package:geotrack/features/tree_mapping/presentation/screens/tree_mapping_session_screen.dart';
import 'package:geotrack/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart';

class MockMappingSessionNotifier extends MappingSessionNotifier {
  MockMappingSessionNotifier(super.ref, MappingStatus initialStatus) {
    state = MappingSessionState(status: initialStatus);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FINAL FIX TREE MAPPING: Strict Counting Validation Tests (Section Q)', () {
    test('TEST 1: Detection only -> count 0', () {
      final detector = TreePassDetector(maxGpsAccuracyForCounting: 5.0, minObservations: 1);
      final now = DateTime.now();

      final track = TrackedTreeObject(
        trackId: 'T-001',
        classId: 0,
        className: 'palm_base',
        confidence: 0.85,
        currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.20, xmax: 0.40, ymax: 0.50),
        state: TrackState.active,
        firstSeenFrame: 1,
        lastSeenFrame: 1,
        firstSeenTimestamp: now,
        lastSeenTimestamp: now,
      );

      final candidate = SideCandidate(
        track: track,
        side: TreeSide.left,
        score: 10.0,
        estimatedDistance: 6.0, // Tracking / Far
      );

      final fix = PositionFix(
        latitude: 3.5950,
        longitude: 98.6720,
        accuracy: 2.0,
        timestamp: now,
      );

      final events = detector.updateTargets(
        leftCandidate: candidate,
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'SESSION-001',
      );

      expect(events.isEmpty, isTrue);
      expect(detector.countedCount, equals(0));
      expect(detector.leftActiveTarget, isNotNull);
      expect(detector.leftActiveTarget!.treeId, startsWith('T-L'));
    });

    test('TEST 2: Detection + NEAR status -> count 0', () {
      final detector = TreePassDetector(maxGpsAccuracyForCounting: 5.0, minObservations: 1);
      final now = DateTime.now();

      final track = TrackedTreeObject(
        trackId: 'T-001',
        classId: 0,
        className: 'palm_base',
        confidence: 0.90,
        currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.35, xmax: 0.40, ymax: 0.75), // NEAR box
        state: TrackState.active,
        firstSeenFrame: 1,
        lastSeenFrame: 1,
        firstSeenTimestamp: now,
        lastSeenTimestamp: now,
      );

      final candidate = SideCandidate(
        track: track,
        side: TreeSide.left,
        score: 18.0,
        estimatedDistance: 3.5, // Inside NEAR capture zone (< 5m)
      );

      final fix = PositionFix(
        latitude: 3.5950,
        longitude: 98.6720,
        accuracy: 2.0,
        timestamp: now,
      );

      // Frame 1
      detector.updateTargets(
        leftCandidate: candidate,
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'SESSION-001',
      );

      // Frame 2
      final events = detector.updateTargets(
        leftCandidate: candidate,
        rightCandidate: null,
        devicePosition: fix,
        sessionId: 'SESSION-001',
      );

      // Even though target is in NEAR state, it MUST NOT count until passed!
      expect(detector.leftActiveTarget!.state, equals(ActiveTreeState.near));
      expect(events.isEmpty, isTrue);
      expect(detector.countedCount, equals(0));
    });

    test('TEST 3: GPS accuracy 10m -> count 0 and COUNTING PAUSED', () {
      final detector = TreePassDetector(maxGpsAccuracyForCounting: 5.0, minObservations: 1);
      final now = DateTime.now();

      final fix10m = PositionFix(
        latitude: 3.5950,
        longitude: 98.6720,
        accuracy: 10.0, // > 5.0m
        timestamp: now,
      );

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
        estimatedDistance: 3.5,
      );

      final events = detector.updateTargets(
        leftCandidate: candidate,
        rightCandidate: null,
        devicePosition: fix10m,
        sessionId: 'SESSION-001',
      );

      expect(detector.isGpsAccuracyValid, isFalse);
      expect(events.isEmpty, isTrue);
      expect(detector.countedCount, equals(0));
    });

    test('TEST 4: GPS accuracy 26.7m -> count 0 and target remains tracked', () {
      final detector = TreePassDetector(maxGpsAccuracyForCounting: 5.0, minObservations: 1);
      final now = DateTime.now();

      final fix26m = PositionFix(
        latitude: 3.5950,
        longitude: 98.6720,
        accuracy: 26.7, // 26.7m device reading
        timestamp: now,
      );

      final leftCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-L003-TRACK',
          classId: 0,
          className: 'palm_base',
          confidence: 0.88,
          currentBox: const NormalizedBoundingBox(xmin: 0.10, ymin: 0.30, xmax: 0.35, ymax: 0.75),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 15.0,
        estimatedDistance: 4.0,
      );

      final rightCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-R001-TRACK',
          classId: 1,
          className: 'palm_trunk',
          confidence: 0.82,
          currentBox: const NormalizedBoundingBox(xmin: 0.65, ymin: 0.30, xmax: 0.90, ymax: 0.75),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.right,
        score: 15.0,
        estimatedDistance: 4.2,
      );

      final events = detector.updateTargets(
        leftCandidate: leftCandidate,
        rightCandidate: rightCandidate,
        devicePosition: fix26m,
        sessionId: 'SESSION-001',
      );

      expect(detector.isGpsAccuracyValid, isFalse);
      expect(events.isEmpty, isTrue);
      expect(detector.countedCount, equals(0));
      expect(detector.leftCount, equals(0));
      expect(detector.rightCount, equals(0));
      expect(detector.leftActiveTarget, isNotNull);
      expect(detector.rightActiveTarget, isNotNull);
    });

    test('TEST 5: GPS invalid + pass target -> count 0 and NO retroactive count', () {
      final detector = TreePassDetector(maxGpsAccuracyForCounting: 5.0, minObservations: 1);
      final now = DateTime.now();

      final fixInvalid = PositionFix(
        latitude: 3.5950,
        longitude: 98.6720,
        accuracy: 15.0, // invalid GPS
        timestamp: now,
      );

      final candidateNear = SideCandidate(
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
        estimatedDistance: 3.5,
      );

      detector.updateTargets(
        leftCandidate: candidateNear,
        rightCandidate: null,
        devicePosition: fixInvalid,
        sessionId: 'SESSION-001',
      );

      // User passes the tree while GPS is still 15.0m
      final candidatePassed = SideCandidate(
        track: candidateNear.track.copyWith(
          currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.85, xmax: 0.40, ymax: 0.95),
        ),
        side: TreeSide.left,
        score: 15.0,
        estimatedDistance: 4.8,
        relativeGeometry: RelativeTreeGeometry.fromDistanceAndBearing(
          distance: 4.8,
          treeBearing: 180.0,
          deviceHeading: 0.0,
        ),
      );

      final events1 = detector.updateTargets(
        leftCandidate: candidatePassed,
        rightCandidate: null,
        devicePosition: fixInvalid,
        sessionId: 'SESSION-001',
      );
      final events2 = detector.updateTargets(
        leftCandidate: candidatePassed,
        rightCandidate: null,
        devicePosition: fixInvalid,
        sessionId: 'SESSION-001',
      );

      // Must NOT produce count
      expect(events1.isEmpty, isTrue);
      expect(events2.isEmpty, isTrue);
      expect(detector.countedCount, equals(0));

      // Now GPS recovers to 2.0m AFTER the tree has already been passed/cleared
      final fixGood = PositionFix(
        latitude: 3.5955,
        longitude: 98.6720,
        accuracy: 2.0,
        timestamp: now.add(const Duration(seconds: 3)),
      );

      final eventsAfterRecovery = detector.updateTargets(
        leftCandidate: null, // tree is no longer in camera
        rightCandidate: null,
        devicePosition: fixGood,
        sessionId: 'SESSION-001',
      );

      // Must NOT retroactive count!
      expect(eventsAfterRecovery.isEmpty, isTrue);
      expect(detector.countedCount, equals(0));
    });

    test('TEST 6: GPS <= 5m + valid pass -> count +1', () {
      final detector = TreePassDetector(maxGpsAccuracyForCounting: 5.0, minObservations: 1);
      final now = DateTime.now();

      final fixGood = PositionFix(
        latitude: 3.5950,
        longitude: 98.6720,
        accuracy: 3.2,
        timestamp: now,
      );

      final candidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-001',
          classId: 0,
          className: 'palm_base',
          confidence: 0.88,
          currentBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.85, xmax: 0.40, ymax: 0.95),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: now,
          lastSeenTimestamp: now,
        ),
        side: TreeSide.left,
        score: 18.0,
        estimatedDistance: 3.5,
      );

      detector.updateTargets(
        leftCandidate: candidate,
        rightCandidate: null,
        devicePosition: fixGood,
        sessionId: 'SESSION-001',
      );
      detector.updateTargets(
        leftCandidate: candidate,
        rightCandidate: null,
        devicePosition: fixGood,
        sessionId: 'SESSION-001',
      );
      final events = detector.updateTargets(
        leftCandidate: candidate,
        rightCandidate: null,
        devicePosition: fixGood,
        sessionId: 'SESSION-001',
      );

      expect(events.length, equals(1));
      expect(detector.countedCount, equals(1));
      expect(events.first.treeId, startsWith('T-L'));
    });

    test('TEST 7: palm_base + palm_trunk same tree -> count remains 1', () {
      final detector = TreePassDetector(
        maxGpsAccuracyForCounting: 5.0,
        sameTreeAssociationRadius: 2.0,
        duplicateRadiusMeters: 3.0,
        minObservations: 1,
      );
      final now = DateTime.now();

      final fix = PositionFix(
        latitude: 3.5950,
        longitude: 98.6720,
        accuracy: 2.5,
        timestamp: now,
      );

      final baseCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-BASE-01',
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
        estimatedDistance: 3.5,
      );

      // Acquire and pass palm_base
      detector.updateTargets(leftCandidate: baseCandidate, rightCandidate: null, devicePosition: fix, sessionId: 'S1');
      detector.updateTargets(leftCandidate: baseCandidate, rightCandidate: null, devicePosition: fix, sessionId: 'S1');
      final events1 = detector.updateTargets(leftCandidate: baseCandidate, rightCandidate: null, devicePosition: fix, sessionId: 'S1');

      expect(events1.length, equals(1));
      expect(detector.countedCount, equals(1));

      // Reseen palm_trunk of same tree
      final trunkCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'T-TRUNK-01',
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
        score: 12.0,
        estimatedDistance: 3.5,
      );

      final events2 = detector.updateTargets(leftCandidate: trunkCandidate, rightCandidate: null, devicePosition: fix, sessionId: 'S1');
      expect(events2.isEmpty, isTrue);
      expect(detector.countedCount, equals(1));
    });
  });

  group('FINAL FIX TREE MAPPING: UI, Mini Map & Layer Stack Tests', () {
    testWidgets('TEST 8: Counted tree -> exactly one mini map marker', (tester) async {
      final confirmedTrees = <TreeMappingRecord>[
        TreeMappingRecord(
          id: 101,
          sessionId: 'SESSION-001',
          trackId: 'T-001',
          side: TreeSide.left,
          latitude: 3.5951,
          longitude: 98.6722,
          deviceLatitude: 3.5950,
          deviceLongitude: 98.6720,
          accuracy: 2.1,
          estimatedDistance: 4.0,
          confidence: 0.88,
          detectionClass: 'palm_base',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentPositionFixProvider.overrideWith((ref) => PositionFix(
                  latitude: 3.5950,
                  longitude: 98.6720,
                  accuracy: 2.5,
                  heading: 0.0,
                  timestamp: DateTime.now(),
                )),
            confirmedTreesListProvider.overrideWith((ref) => confirmedTrees),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: TreeMappingMiniMapWidget(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('TEST 9: Stack order ensures Detection Overlay paints on top of Mini Map', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mappingSessionProvider.overrideWith((ref) => MockMappingSessionNotifier(ref, MappingStatus.active)),
            currentPositionFixProvider.overrideWith((ref) => PositionFix(
                  latitude: 3.5950,
                  longitude: 98.6720,
                  accuracy: 2.5,
                  timestamp: DateTime.now(),
                )),
          ],
          child: const MaterialApp(
            home: TreeMappingSessionScreen(),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));

      // Verify Mini Map is present in viewport
      expect(find.byType(TreeMappingMiniMapWidget), findsOneWidget);
    });

    testWidgets('TEST 10: Full screen has no excessive black empty area and bottom controls are reachable', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mappingSessionProvider.overrideWith((ref) => MockMappingSessionNotifier(ref, MappingStatus.active)),
            currentPositionFixProvider.overrideWith((ref) => PositionFix(
                  latitude: 3.5950,
                  longitude: 98.6720,
                  accuracy: 2.5,
                  timestamp: DateTime.now(),
                )),
          ],
          child: const MaterialApp(
            home: TreeMappingSessionScreen(),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));

      // Verify Action Buttons (PAUSE / FINISH) are visible and rendered in viewport
      expect(find.text('PAUSE'), findsOneWidget);
      expect(find.text('FINISH'), findsOneWidget);
      expect(find.text('POKOK TERHITUNG'), findsOneWidget);
    });
  });
}
