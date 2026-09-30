import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/tree_mapping/domain/models/detected_tree_box.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tracked_tree_object.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_tracker_config.dart';
import 'package:geotrack/features/tree_mapping/domain/models/ai_performance_metric.dart';
import 'package:geotrack/features/tree_mapping/domain/services/image_preprocessor.dart';
import 'package:geotrack/features/tree_mapping/domain/services/tree_detector_service.dart';
import 'package:geotrack/features/tree_mapping/domain/services/object_tracker_service.dart';
import 'package:geotrack/features/tree_mapping/presentation/widgets/ai_stats_hud_widget.dart';
import 'package:geotrack/features/tree_mapping/presentation/widgets/detection_overlay_painter.dart';
import 'package:geotrack/features/tree_mapping/presentation/screens/live_tree_detection_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PHASE 1A — Domain Models & Calculations', () {
    test('NormalizedBoundingBox calculates width, height, centroid and IoU correctly', () {
      const boxA = NormalizedBoundingBox(
        xmin: 0.10,
        ymin: 0.20,
        xmax: 0.50,
        ymax: 0.80,
      );

      expect(boxA.width, closeTo(0.40, 0.001));
      expect(boxA.height, closeTo(0.60, 0.001));
      expect(boxA.area, closeTo(0.24, 0.001));
      expect(boxA.centroid.dx, closeTo(0.30, 0.001));
      expect(boxA.centroid.dy, closeTo(0.50, 0.001));

      // Test IoU with overlapping box
      const boxB = NormalizedBoundingBox(
        xmin: 0.30,
        ymin: 0.20,
        xmax: 0.70,
        ymax: 0.80,
      );

      final iou = boxA.computeIoU(boxB);
      // Intersection: x [0.3, 0.5] -> 0.2, y [0.2, 0.8] -> 0.6 => area = 0.12
      // Union: 0.24 + 0.24 - 0.12 = 0.36 => IoU = 0.12 / 0.36 = 0.3333
      expect(iou, closeTo(0.333, 0.01));

      // Test IoU with identical box
      expect(boxA.computeIoU(boxA), closeTo(1.0, 0.001));

      // Test IoU with disjoint box
      const boxC = NormalizedBoundingBox(
        xmin: 0.60,
        ymin: 0.20,
        xmax: 0.90,
        ymax: 0.80,
      );
      expect(boxA.computeIoU(boxC), closeTo(0.0, 0.001));
    });

    test('DetectedTreeBox model serializes and formats correctly', () {
      final now = DateTime.now();
      final box = DetectedTreeBox(
        classId: 0,
        className: 'tree',
        confidence: 0.88,
        boundingBox: const NormalizedBoundingBox(
          xmin: 0.2,
          ymin: 0.3,
          xmax: 0.6,
          ymax: 0.7,
        ),
        timestamp: now,
      );

      final map = box.toMap();
      expect(map['classId'], 0);
      expect(map['className'], 'tree');
      expect(map['confidence'], 0.88);
      expect(map['boundingBox']['xmin'], 0.2);
    });

    test('TreeDetectorConfig provides customizable thresholds', () {
      const config = TreeDetectorConfig();
      expect(config.confidenceThreshold, 0.50);
      expect(config.iouThreshold, 0.30);
      expect(config.maxLostFrames, 5);

      final updated = config.copyWith(
        confidenceThreshold: 0.65,
        isEcoMode: true,
      );
      expect(updated.confidenceThreshold, 0.65);
      expect(updated.isEcoMode, isTrue);
    });
  });

  group('PHASE 1A — Object Tracker & Temporal ID Assignment', () {
    test('Tracker assigns sequential temporary IDs (T001, T002) and tracks across frames', () {
      final tracker = ObjectTrackerService();
      final t0 = DateTime.now();

      // Frame 1: 2 palm objects detected
      final detectionsF1 = [
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.85,
          boundingBox: const NormalizedBoundingBox(xmin: 0.2, ymin: 0.2, xmax: 0.4, ymax: 0.8),
          timestamp: t0,
        ),
        DetectedTreeBox(
          classId: 1,
          className: 'palm_trunk',
          confidence: 0.90,
          boundingBox: const NormalizedBoundingBox(xmin: 0.6, ymin: 0.2, xmax: 0.8, ymax: 0.8),
          timestamp: t0,
        ),
      ];

      final tracksF1 = tracker.updateTracks(detectionsF1, t0);
      expect(tracksF1.length, 2);
      expect(tracksF1[0].trackId, 'T001');
      expect(tracksF1[1].trackId, 'T002');
      expect(tracksF1[0].state, TrackState.active);
      expect(tracksF1[0].hitStreak, 1);

      // Frame 2: Same objects slightly moved
      final t1 = t0.add(const Duration(milliseconds: 100));
      final detectionsF2 = [
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.87,
          boundingBox: const NormalizedBoundingBox(xmin: 0.21, ymin: 0.21, xmax: 0.41, ymax: 0.81),
          timestamp: t1,
        ),
        DetectedTreeBox(
          classId: 1,
          className: 'palm_trunk',
          confidence: 0.91,
          boundingBox: const NormalizedBoundingBox(xmin: 0.61, ymin: 0.21, xmax: 0.81, ymax: 0.81),
          timestamp: t1,
        ),
      ];

      final tracksF2 = tracker.updateTracks(detectionsF2, t1);
      expect(tracksF2.length, 2);
      expect(tracksF2[0].trackId, 'T001'); // Preserved ID!
      expect(tracksF2[1].trackId, 'T002'); // Preserved ID!
      expect(tracksF2[0].hitStreak, 2);
      expect(tracksF2[0].missedFrames, 0);

      // Frame 3: Object 1 temporarily lost (e.g. occlusion)
      final t2 = t1.add(const Duration(milliseconds: 100));
      final detectionsF3 = [
        DetectedTreeBox(
          classId: 1,
          className: 'palm_trunk',
          confidence: 0.92,
          boundingBox: const NormalizedBoundingBox(xmin: 0.61, ymin: 0.21, xmax: 0.81, ymax: 0.81),
          timestamp: t2,
        ),
      ];

      final tracksF3 = tracker.updateTracks(detectionsF3, t2);
      expect(tracksF3.length, 2);
      final lostTrack = tracksF3.firstWhere((t) => t.trackId == 'T001');
      expect(lostTrack.state, TrackState.lost);
      expect(lostTrack.missedFrames, 1);

      // Frame 4 to 9: Object 1 remains missing past maxLostFrames (5)
      for (int f = 4; f <= 9; f++) {
        tracker.updateTracks(detectionsF3, t2.add(Duration(milliseconds: 100 * f)));
      }

      // After timeout, T001 is dropped from active tracks
      final activeNow = tracker.activeTracks;
      expect(activeNow.any((t) => t.trackId == 'T001'), isFalse);
      expect(activeNow.any((t) => t.trackId == 'T002'), isTrue);
    });

    test('Tracker session reset clears all IDs and starts fresh from T001', () {
      final tracker = ObjectTrackerService();
      final t0 = DateTime.now();

      tracker.updateTracks([
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.8,
          boundingBox: const NormalizedBoundingBox(xmin: 0.1, ymin: 0.1, xmax: 0.3, ymax: 0.3),
          timestamp: t0,
        ),
      ], t0);

      expect(tracker.activeTracks.first.trackId, 'T001');

      tracker.reset();
      expect(tracker.activeTracks.isEmpty, isTrue);

      final nextTracks = tracker.updateTracks([
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.8,
          boundingBox: const NormalizedBoundingBox(xmin: 0.1, ymin: 0.1, xmax: 0.3, ymax: 0.3),
          timestamp: t0,
        ),
      ], t0);

      expect(nextTracks.first.trackId, 'T001');
    });
  });

  group('PHASE 1A — AI Detector & Preprocessing Services', () {
    test('GenericTreeDetectorService initializes and produces detection candidates', () async {
      final detector = GenericTreeDetectorService();
      await detector.initialize();
      expect(detector.isReady, isTrue);
      expect(detector.labels, isNotEmpty);

      // Create dummy 300x300 RGB tensor image buffer
      final buffer = TensorImageBuffer(
        rgbBytes: Uint8List(300 * 300 * 3)..fillRange(0, 300 * 300 * 3, 120),
        width: 300,
        height: 300,
      );

      final detections = await detector.detectObjects(buffer);
      expect(detections, isA<List<DetectedTreeBox>>());
      for (final d in detections) {
        expect(d.confidence, greaterThanOrEqualTo(0.50));
        expect(d.boundingBox.xmin, inInclusiveRange(0.0, 1.0));
        expect(d.boundingBox.xmax, inInclusiveRange(0.0, 1.0));
      }
    });

    test('AiPerformanceMetric copies and serializes properly', () {
      final metric = AiPerformanceMetric(
        cameraFps: 29.8,
        aiFps: 10.4,
        inferenceTimeMs: 85,
        preprocessTimeMs: 12,
        capturedFrames: 300,
        processedFrames: 100,
        droppedFrames: 200,
        engineStatus: 'RUNNING',
        lastUpdated: DateTime.now(),
      );

      final map = metric.toMap();
      expect(map['cameraFps'], 29.8);
      expect(map['aiFps'], 10.4);
      expect(map['inferenceTimeMs'], 85);
      expect(map['engineStatus'], 'RUNNING');
    });
  });

  group('PHASE 1A — Presentation Widgets & HUD UI', () {
    testWidgets('AiStatsHudWidget renders diagnostic labels and stats accurately', (tester) async {
      final metric = AiPerformanceMetric(
        cameraFps: 30.1,
        aiFps: 11.2,
        inferenceTimeMs: 82,
        preprocessTimeMs: 10,
        capturedFrames: 150,
        processedFrames: 55,
        droppedFrames: 95,
        engineStatus: 'RUNNING',
        lastUpdated: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AiStatsHudWidget(
              metric: metric,
              activeTrackCount: 3,
              isEcoMode: false,
            ),
          ),
        ),
      );

      expect(find.text('● AI RUNNING'), findsOneWidget);
      expect(find.text('PREV 30 FPS'), findsOneWidget);
      expect(find.text('AI 11.2 FPS'), findsOneWidget);
      expect(find.text('82 ms'), findsOneWidget);
      expect(find.text('3 OBJ'), findsOneWidget);
      expect(find.text('DEBUG'), findsOneWidget);
    });

    testWidgets('DetectionOverlayPainter paints canvas without error', (tester) async {
      final tracked = [
        TrackedTreeObject(
          trackId: 'T001',
          classId: 0,
          className: 'tree',
          confidence: 0.94,
          currentBox: const NormalizedBoundingBox(xmin: 0.2, ymin: 0.2, xmax: 0.5, ymax: 0.7),
          state: TrackState.active,
          firstSeenFrame: 1,
          lastSeenFrame: 1,
          firstSeenTimestamp: DateTime.now(),
          lastSeenTimestamp: DateTime.now(),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomPaint(
              size: const Size(400, 800),
              painter: DetectionOverlayPainter(
                trackedObjects: tracked,
                previewSize: const Size(400, 800),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('LiveTreeDetectionScreen renders header and HUD', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: LiveTreeDetectionScreen(),
          ),
        ),
      );

      expect(find.textContaining('AI TREE DETECTOR'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      expect(find.byIcon(Icons.bug_report), findsOneWidget);
    });
  });
}
