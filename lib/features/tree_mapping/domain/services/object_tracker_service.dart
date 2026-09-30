import '../models/detected_tree_box.dart';
import '../models/tracked_tree_object.dart';
import '../models/tree_tracker_config.dart';

/// Manages session-scoped Temporary Track IDs (e.g. T001, T002) with:
/// 1. Exponential Moving Average (EMA) bounding box smoothing (reduces jitter/jumping).
/// 2. Confidence smoothing & hysteresis (prevents flickering).
/// 3. Temporal box retention window (500-1000ms grace period on missed frames).
/// 4. Area / ROI sanity filtering (rejects tiny noise & malformed boxes).
/// 5. Full rejection telemetry (rejected by confidence, geometry, class).
class ObjectTrackerService {
  TreeDetectorConfig config;
  final double smoothingAlpha; // Weight for new detection (0.35 - 0.50)
  final double acquireThreshold; // A/B test default 0.50 (0.50 - 0.60)
  final double retainThreshold;  // A/B test default 0.35 (0.30 - 0.40)
  final int maxRetentionMs;

  int _nextTrackNumber = 1;
  int _currentFrameIndex = 0;
  final List<TrackedTreeObject> _activeTracks = [];

  // Telemetry counters
  int _lastRawCount = 0;
  int _lastPalmCount = 0;
  int _lastAcceptedCount = 0;
  int _lastRejectedByConfidence = 0;
  int _lastRejectedByGeometry = 0;
  int _lastRejectedByClass = 0;
  double _lastMaxScore = 0.0;

  ObjectTrackerService({
    this.config = const TreeDetectorConfig(),
    this.smoothingAlpha = 0.40,
    this.acquireThreshold = 0.50,
    this.retainThreshold = 0.35,
    this.maxRetentionMs = 900,
  });

  List<TrackedTreeObject> get activeTracks => List.unmodifiable(_activeTracks);
  int get currentFrameIndex => _currentFrameIndex;

  int get lastRawCount => _lastRawCount;
  int get lastPalmCount => _lastPalmCount;
  int get lastAcceptedCount => _lastAcceptedCount;
  int get lastRejectedByConfidence => _lastRejectedByConfidence;
  int get lastRejectedByGeometry => _lastRejectedByGeometry;
  int get lastRejectedByClass => _lastRejectedByClass;
  double get lastMaxScore => _lastMaxScore;

  /// Resets the tracker session and clears all temporary IDs.
  void reset() {
    _nextTrackNumber = 1;
    _currentFrameIndex = 0;
    _activeTracks.clear();
    _lastRawCount = 0;
    _lastPalmCount = 0;
    _lastAcceptedCount = 0;
    _lastRejectedByConfidence = 0;
    _lastRejectedByGeometry = 0;
    _lastRejectedByClass = 0;
    _lastMaxScore = 0.0;
  }

  /// Updates tracks with newly detected boxes for the current video frame.
  List<TrackedTreeObject> updateTracks(List<DetectedTreeBox> rawDetections, DateTime timestamp) {
    _currentFrameIndex++;

    _lastRawCount = rawDetections.length;
    int palmCount = 0;
    int rejConfidence = 0;
    int rejGeometry = 0;
    int rejClass = 0;
    double maxScoreSeen = 0.0;

    // 0. Filter detections by Class, Geometry, and Confidence
    final List<DetectedTreeBox> candidateDetections = [];
    for (final det in rawDetections) {
      if (det.confidence > maxScoreSeen) {
        maxScoreSeen = det.confidence;
      }

      // Check 1: Strict Palm class filter (Class 0: palm_base, Class 1: palm_trunk)
      final String className = det.className.toLowerCase().trim();
      final bool isPalm = (det.classId == 0 || det.classId == 1) ||
          className == 'palm_base' ||
          className == 'palm_trunk' ||
          (className.startsWith('palm_') && !className.contains('non'));

      // Reject non-palm classes (plant, person, vehicle, obstacle, tree, generic trunk, weed, etc.)
      if (!isPalm ||
          className == 'plant' ||
          className == 'person' ||
          className == 'vehicle' ||
          className == 'obstacle' ||
          className == 'tree' ||
          className == 'trunk' ||
          className == 'weed' ||
          className == 'bush' ||
          className == 'pole' ||
          className == 'frond' ||
          className == 'soil') {
        rejClass++;
        continue;
      }
      palmCount++;

      // Check 2: Geometric sanity filter
      final box = det.boundingBox;
      final double w = box.width;
      final double h = box.height;
      if (w < 0.03 || h < 0.03 || (w * h) > 0.85) {
        rejGeometry++;
        continue;
      }
      final double ar = w / (h > 0 ? h : 0.001);
      if (ar > 5.0 || ar < 0.15) {
        rejGeometry++;
        continue;
      }

      // Check 3: Minimum retain threshold
      if (det.confidence < retainThreshold) {
        rejConfidence++;
        continue;
      }

      candidateDetections.add(det);
    }

    final List<bool> detectionMatched = List.filled(candidateDetections.length, false);
    final List<TrackedTreeObject> updatedTracks = [];

    // 1. Match existing active / lost tracks against new detections
    for (final track in _activeTracks) {
      int bestDetectionIdx = -1;
      double bestScore = -1.0;

      for (int i = 0; i < candidateDetections.length; i++) {
        if (detectionMatched[i]) continue;
        final det = candidateDetections[i];

        // Must match class
        if (det.classId != track.classId) continue;

        final iou = track.currentBox.computeIoU(det.boundingBox);
        final distanceSq = track.currentBox.distanceTo(det.boundingBox);

        // Combined IoU and proximity metric
        if (iou >= config.iouThreshold || distanceSq <= (config.maxCentroidDistance * config.maxCentroidDistance)) {
          final score = iou + (1.0 - distanceSq.clamp(0.0, 1.0));
          if (score > bestScore) {
            bestScore = score;
            bestDetectionIdx = i;
          }
        }
      }

      if (bestDetectionIdx != -1) {
        // Matched!
        final matchedDet = candidateDetections[bestDetectionIdx];
        detectionMatched[bestDetectionIdx] = true;

        // Apply Exponential Moving Average (EMA) Bounding Box Smoothing
        final oldBox = track.currentBox;
        final newBox = matchedDet.boundingBox;
        final smoothedBox = NormalizedBoundingBox(
          ymin: (smoothingAlpha * newBox.ymin + (1.0 - smoothingAlpha) * oldBox.ymin).clamp(0.0, 1.0),
          xmin: (smoothingAlpha * newBox.xmin + (1.0 - smoothingAlpha) * oldBox.xmin).clamp(0.0, 1.0),
          ymax: (smoothingAlpha * newBox.ymax + (1.0 - smoothingAlpha) * oldBox.ymax).clamp(0.0, 1.0),
          xmax: (smoothingAlpha * newBox.xmax + (1.0 - smoothingAlpha) * oldBox.xmax).clamp(0.0, 1.0),
        );

        // Smooth confidence
        final smoothedConfidence = (0.40 * matchedDet.confidence + 0.60 * track.confidence).clamp(0.0, 1.0);

        updatedTracks.add(
          track.copyWith(
            currentBox: smoothedBox,
            confidence: smoothedConfidence,
            state: TrackState.active,
            lastSeenFrame: _currentFrameIndex,
            lastSeenTimestamp: timestamp,
            missedFrames: 0,
            hitStreak: track.hitStreak + 1,
          ),
        );
      } else {
        // Not matched in current frame -> Check temporal retention window
        final int timeSinceLastSeenMs = timestamp.difference(track.lastSeenTimestamp).inMilliseconds;
        final newMissed = track.missedFrames + 1;

        if (newMissed <= config.maxLostFrames && timeSinceLastSeenMs <= maxRetentionMs) {
          // Retain previous smoothed box during grace period
          updatedTracks.add(
            track.copyWith(
              state: TrackState.lost,
              missedFrames: newMissed,
              hitStreak: 0,
            ),
          );
        }
      }
    }

    // 2. Spawn new tracks for unmatched detections that meet acquisition threshold
    for (int i = 0; i < candidateDetections.length; i++) {
      if (detectionMatched[i]) continue;
      final det = candidateDetections[i];

      // Use acquisition threshold for new tracks
      if (det.confidence < acquireThreshold) {
        rejConfidence++;
        continue;
      }

      final trackId = _generateTrackId(_nextTrackNumber++);
      updatedTracks.add(
        TrackedTreeObject(
          trackId: trackId,
          classId: det.classId,
          className: det.className,
          confidence: det.confidence,
          currentBox: det.boundingBox,
          state: TrackState.active,
          firstSeenFrame: _currentFrameIndex,
          lastSeenFrame: _currentFrameIndex,
          firstSeenTimestamp: timestamp,
          lastSeenTimestamp: timestamp,
          missedFrames: 0,
          hitStreak: 1,
        ),
      );
    }

    _activeTracks
      ..clear()
      ..addAll(updatedTracks);

    _lastPalmCount = palmCount;
    _lastAcceptedCount = _activeTracks.length;
    _lastRejectedByConfidence = rejConfidence;
    _lastRejectedByGeometry = rejGeometry;
    _lastRejectedByClass = rejClass;
    _lastMaxScore = maxScoreSeen;

    return List.unmodifiable(_activeTracks);
  }

  String _generateTrackId(int num) {
    return 'T${num.toString().padLeft(3, '0')}';
  }
}
