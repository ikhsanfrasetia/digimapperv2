import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/tree_mapping/domain/models/position_fix.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_side_classification.dart';
import 'package:geotrack/features/tree_mapping/domain/models/detected_tree_box.dart';
import 'package:geotrack/features/tree_mapping/domain/services/simulated_position_fix_provider.dart';
import 'package:geotrack/features/tree_mapping/domain/services/simulated_tree_detector_adapter.dart';
import 'package:geotrack/features/tree_mapping/domain/services/tree_side_selector.dart';
import 'package:geotrack/features/tree_mapping/domain/services/tree_confirmation_service.dart';
import 'package:geotrack/features/tree_mapping/data/tree_mapping_database.dart';
import 'package:geotrack/features/tree_mapping/data/tree_mapping_repository.dart';
import 'package:geotrack/features/tree_mapping/data/tree_mapping_sync_service.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_session.dart';
import 'package:geotrack/features/tree_mapping/domain/services/object_tracker_service.dart';
import 'package:geotrack/features/tree_mapping/domain/services/image_preprocessor.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_record.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tracked_tree_object.dart';
import 'dart:typed_data';
import 'helpers/test_db_helper.dart';

void main() {
  group('PHASE 1C.1 — Tree Mapping Simulator & Full MVP Flow', () {
    late TreeMappingDatabase db;
    late TreeMappingRepository repo;
    late TreeMappingSyncService syncService;
    late TreeConfirmationService confirmationService;
    late SimulatedPositionFixProvider positionProvider;
    late SimulatedTreeDetectorAdapter detectorAdapter;
    late TreeSideSelector sideSelector;
    late ObjectTrackerService trackerService;

    setUpAll(() async {
      TestDbHelper.initTestSqflite();
      await TestDbHelper.setupIsolatedTreeMappingDatabase('tree_mapping_phase1c1');
      db = TreeMappingDatabase.instance;
      repo = TreeMappingRepository(db: db);
      syncService = TreeMappingSyncService(db: db);
      confirmationService = TreeConfirmationService();
      positionProvider = SimulatedPositionFixProvider(updateIntervalMs: 100);
      detectorAdapter = SimulatedTreeDetectorAdapter();
      sideSelector = const TreeSideSelector();
      trackerService = ObjectTrackerService();
    });

    tearDownAll(() async {
      await TestDbHelper.cleanupIsolatedTreeMappingDatabase();
    });

    setUp(() async {
      try {
        await repo.deleteSession('SIM-SESSION-001');
      } catch (_) {}
    });

    test('Simulator mode creates complete mapping pipeline locally', () async {
      // 1. Session Setup
      final session = TreeMappingSession(
        id: 'SIM-SESSION-001',
        startedAt: DateTime.now(),
        createdAt: DateTime.now(),
      );
      await repo.saveSession(session);

      final fetchedSession = await repo.getSession(session.id);
      expect(fetchedSession, isNotNull);
      expect(fetchedSession!.status, equals(MappingSessionStatus.active));

      // 2. Initialize simulation services
      await positionProvider.start();
      await detectorAdapter.initialize();
      trackerService.reset();
      confirmationService.reset();

      // Ensure mock buffer
      final buffer = TensorImageBuffer(
        rgbBytes: Uint8List(320 * 320 * 3),
        width: 320,
        height: 320,
      );

      // Simulate 50 frames
      for (int frame = 0; frame < 50; frame++) {
        // Position tick
        final fix = positionProvider.lastFix;
        if (fix == null) {
          await Future.delayed(const Duration(milliseconds: 50));
          continue;
        }

        // Detect
        final detections = await detectorAdapter.detectObjects(buffer);
        
        // Track
        final tracked = trackerService.updateTracks(detections, DateTime.now());
        
        // Select sides
        final sides = sideSelector.selectTrees(tracked);

        // Confirm
        for (final candidate in [sides.left, sides.right]) {
          if (candidate != null) {
            final record = confirmationService.processSideCandidate(
              candidate: candidate,
              devicePosition: fix,
              sessionId: session.id,
            );

            if (record != null && record.status == TreeRecordStatus.confirmed) {
              await repo.saveConfirmedTree(record);
            }
          }
        }
        
        // Wait a bit to let simulated position move
        await Future.delayed(const Duration(milliseconds: 20));
      }

      positionProvider.stop();

      // 3. Verify SQLite records
      final records = await repo.getSessionRecords(session.id);
      // It spawned a tree at frame 15 and 18, they take 3 frames to confirm.
      // We should have at least 1 or 2 confirmed trees.
      expect(records.isNotEmpty, true, reason: 'Should have confirmed trees');

      // 4. Verify Sync Queue
      final stats = await syncService.getStats();
      expect(stats.pending, greaterThanOrEqualTo(records.length));

      // 5. Verify duplicates logic manually
      // Add a confirmed tree
      final firstRecord = records.first;
      
      // Inject duplicate candidate (same exact position and trackId)
      // The trackId must be different to be treated as a new tree by the service,
      // but spatially it will be a duplicate.
      // Force 3 observations of duplicate within 3.0m radius
      final dupFix = PositionFix(
        latitude: firstRecord.deviceLatitude,
        longitude: firstRecord.deviceLongitude,
        accuracy: 1.0,
        heading: firstRecord.deviceHeading,
        timestamp: DateTime.now(),
        source: PositionSource.gnss,
        fixQuality: FixQuality.gps,
      );
      final duplicateCandidate = SideCandidate(
        track: TrackedTreeObject(
          trackId: 'DUPLICATE-001',
          classId: 0,
          className: 'palm_base',
          confidence: 0.9,
          currentBox: firstRecord.side == TreeSide.left
              ? const NormalizedBoundingBox(xmin: 0.1, ymin: 0.5, xmax: 0.3, ymax: 0.7)
              : const NormalizedBoundingBox(xmin: 0.7, ymin: 0.5, xmax: 0.9, ymax: 0.7),
          state: TrackState.active,
          firstSeenFrame: 100,
          lastSeenFrame: 100,
          firstSeenTimestamp: DateTime.now(),
          lastSeenTimestamp: DateTime.now(),
        ),
        side: firstRecord.side,
        score: 0.9,
      );

      final dupConfirmationService = TreeConfirmationService(
        config: const TreeConfirmationConfig(duplicateRadiusMeters: 10.0),
      );
      dupConfirmationService.loadExistingTrees(records);

      for (int i=0; i<3; i++) {
        final result = dupConfirmationService.processSideCandidate(
          candidate: duplicateCandidate,
          devicePosition: dupFix,
          sessionId: session.id,
        );
        if (i == 2) {
          expect(result, isNotNull);
          expect(result!.status, equals(TreeRecordStatus.duplicate));
          expect(result.duplicateOfTreeId, equals(firstRecord.trackId));
        }
      }

    });
  });
}
