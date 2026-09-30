import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/tree_mapping/domain/models/detected_tree_box.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tracked_tree_object.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_tracker_config.dart';
import 'package:geotrack/features/tree_mapping/domain/services/object_tracker_service.dart';

void main() {
  group('Phase 1C.6 — Realtime AI Optimization & Temporal Smoothing Tests', () {
    test('1. Exponential Moving Average (EMA) Bounding Box Smoothing reduces box jumping', () {
      final tracker = ObjectTrackerService(
        config: const TreeDetectorConfig(iouThreshold: 0.20, maxCentroidDistance: 0.30),
        smoothingAlpha: 0.40,
        acquireThreshold: 0.30,
      );

      final now = DateTime.now();

      // Frame 1: Initial detection at xmin=0.20, ymin=0.30, xmax=0.40, ymax=0.60
      final det1 = [
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.80,
          boundingBox: const NormalizedBoundingBox(
            xmin: 0.20,
            ymin: 0.30,
            xmax: 0.40,
            ymax: 0.60,
          ),
          timestamp: now,
        ),
      ];

      final tracks1 = tracker.updateTracks(det1, now);
      expect(tracks1.length, equals(1));
      final track1 = tracks1.first;
      expect(track1.currentBox.xmin, closeTo(0.20, 0.001));
      expect(track1.currentBox.ymin, closeTo(0.30, 0.001));

      // Frame 2: Jittery detection jumping to xmin=0.25, ymin=0.35, xmax=0.45, ymax=0.65
      final det2 = [
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.85,
          boundingBox: const NormalizedBoundingBox(
            xmin: 0.25,
            ymin: 0.35,
            xmax: 0.45,
            ymax: 0.65,
          ),
          timestamp: now.add(const Duration(milliseconds: 250)),
        ),
      ];

      final tracks2 = tracker.updateTracks(det2, now.add(const Duration(milliseconds: 250)));
      expect(tracks2.length, equals(1));
      final track2 = tracks2.first;

      // Smoothed box should be: 0.40 * 0.25 + 0.60 * 0.20 = 0.10 + 0.12 = 0.22 (NOT jumping to 0.25!)
      expect(track2.currentBox.xmin, closeTo(0.22, 0.005));
      // Smoothed ymin: 0.40 * 0.35 + 0.60 * 0.30 = 0.14 + 0.18 = 0.32
      expect(track2.currentBox.ymin, closeTo(0.32, 0.005));
    });

    test('2. Temporal box retention keeps missed tracks visible during grace period', () {
      final tracker = ObjectTrackerService(
        config: const TreeDetectorConfig(maxLostFrames: 3),
        maxRetentionMs: 1000,
        acquireThreshold: 0.30,
      );

      final now = DateTime.now();

      // Frame 1: Detected
      final det1 = [
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.80,
          boundingBox: const NormalizedBoundingBox(
            xmin: 0.20,
            ymin: 0.40,
            xmax: 0.35,
            ymax: 0.70,
          ),
          timestamp: now,
        ),
      ];
      final tracks1 = tracker.updateTracks(det1, now);
      expect(tracks1.length, equals(1));
      expect(tracks1.first.state, equals(TrackState.active));

      // Frame 2: Missed detection (e.g. AI inference gap or motion blur after 250ms)
      final tracks2 = tracker.updateTracks([], now.add(const Duration(milliseconds: 250)));
      expect(tracks2.length, equals(1));
      expect(tracks2.first.state, equals(TrackState.lost));
      expect(tracks2.first.currentBox.xmin, closeTo(0.20, 0.001)); // Box retained!

      // Frame 3: Still missed (500ms total)
      final tracks3 = tracker.updateTracks([], now.add(const Duration(milliseconds: 500)));
      expect(tracks3.length, equals(1));
      expect(tracks3.first.state, equals(TrackState.lost));

      // Frame 4: Re-acquired on frame 4
      final tracks4 = tracker.updateTracks(det1, now.add(const Duration(milliseconds: 750)));
      expect(tracks4.length, equals(1));
      expect(tracks4.first.state, equals(TrackState.active)); // Restored to active!
    });

    test('3. Area and ROI filtering rejects tiny noise and malformed aspect ratios', () {
      final tracker = ObjectTrackerService(
        acquireThreshold: 0.30,
      );
      final now = DateTime.now();

      final invalidDetections = [
        // Tiny noise box (width 0.01, height 0.01)
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.90,
          boundingBox: const NormalizedBoundingBox(xmin: 0.10, ymin: 0.10, xmax: 0.11, ymax: 0.11),
          timestamp: now,
        ),
        // Screen-filling artifact (width 0.95, height 0.95, area > 0.85)
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.95,
          boundingBox: const NormalizedBoundingBox(xmin: 0.02, ymin: 0.02, xmax: 0.98, ymax: 0.98),
          timestamp: now,
        ),
        // Valid palm base box
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.75,
          boundingBox: const NormalizedBoundingBox(xmin: 0.15, ymin: 0.35, xmax: 0.38, ymax: 0.75),
          timestamp: now,
        ),
      ];

      final tracks = tracker.updateTracks(invalidDetections, now);
      // Only the valid palm base box should be tracked!
      expect(tracks.length, equals(1));
      expect(tracks.first.currentBox.xmin, closeTo(0.15, 0.001));
    });

    test('4. Acquisition threshold vs Retention threshold works cleanly', () {
      final tracker = ObjectTrackerService(
        acquireThreshold: 0.40,
        retainThreshold: 0.20,
      );
      final now = DateTime.now();

      // Low confidence detection (< 0.40) should NOT spawn a new track
      final lowConfDet = [
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.32,
          boundingBox: const NormalizedBoundingBox(xmin: 0.20, ymin: 0.30, xmax: 0.40, ymax: 0.60),
          timestamp: now,
        ),
      ];
      final tracks1 = tracker.updateTracks(lowConfDet, now);
      expect(tracks1.isEmpty, isTrue);

      // High confidence detection (>= 0.40) DOES spawn a track
      final highConfDet = [
        DetectedTreeBox(
          classId: 0,
          className: 'palm_base',
          confidence: 0.78,
          boundingBox: const NormalizedBoundingBox(xmin: 0.20, ymin: 0.30, xmax: 0.40, ymax: 0.60),
          timestamp: now,
        ),
      ];
      final tracks2 = tracker.updateTracks(highConfDet, now);
      expect(tracks2.length, equals(1));
      expect(tracks2.first.confidence, equals(0.78));
    });
  });
}
