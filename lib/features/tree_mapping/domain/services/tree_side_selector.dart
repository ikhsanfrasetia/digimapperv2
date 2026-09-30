import '../models/position_fix.dart';
import '../models/tracked_tree_object.dart';
import '../models/tree_side_classification.dart';
import '../models/relative_tree_geometry.dart';
import 'tree_coordinate_estimator.dart';

/// Candidate tree selected for a specific side (left or right).
class SideCandidate {
  final TrackedTreeObject track;
  final TreeSide side;
  final double score;
  final double estimatedDistance; // meters
  final RelativeTreeGeometry? relativeGeometry;

  const SideCandidate({
    required this.track,
    required this.side,
    required this.score,
    this.estimatedDistance = 5.0,
    this.relativeGeometry,
  });

  SideCandidate copyWith({
    TrackedTreeObject? track,
    TreeSide? side,
    double? score,
    double? estimatedDistance,
    RelativeTreeGeometry? relativeGeometry,
  }) {
    return SideCandidate(
      track: track ?? this.track,
      side: side ?? this.side,
      score: score ?? this.score,
      estimatedDistance: estimatedDistance ?? this.estimatedDistance,
      relativeGeometry: relativeGeometry ?? this.relativeGeometry,
    );
  }
}

/// Selects at most 1 NEAREST LEFT and 1 NEAREST RIGHT tree from tracked objects.
///
/// Implements Phase 1C.7 requirements:
/// 1. Hard 7-meter candidate gate (distance <= 7.0m).
/// 2. Forward field filter (forward displacement >= +1.0m for new candidates).
/// 3. Lateral displacement classification with 0.75m center deadband.
/// 4. Class priority: palm_base (classId=0) preferred over palm_trunk (classId=1).
/// 5. Proximity priority: physically NEAREST tree.
class TreeSideSelector {
  final TreeSideConfig config;
  final TreeCoordinateEstimator coordinateEstimator;
  final double maxCountingDistanceMeters;
  final double minForwardDisplacementForAcquire;
  final double centerDeadbandMeters;

  const TreeSideSelector({
    this.config = const TreeSideConfig(),
    this.coordinateEstimator = const TreeCoordinateEstimator(),
    this.maxCountingDistanceMeters = 7.0,
    this.minForwardDisplacementForAcquire = 1.0,
    this.centerDeadbandMeters = 0.75,
  });

  /// Returns selected nearest candidate: at most one LEFT and one RIGHT.
  ({SideCandidate? left, SideCandidate? right}) selectTrees(
    List<TrackedTreeObject> tracks, {
    PositionFix? devicePosition,
  }) {
    final List<_ScoredTrack> leftCandidates = [];
    final List<_ScoredTrack> rightCandidates = [];

    for (final track in tracks) {
      if (track.state == TrackState.expired) continue;

      // Rule 1: Strict Palm-Only Filter (Classes: 0=palm_base, 1=palm_trunk)
      final String lowerName = track.className.toLowerCase().trim();
      final bool isPalm = (track.classId == 0 || track.classId == 1) ||
          lowerName == 'palm_base' ||
          lowerName == 'palm_trunk' ||
          (lowerName.startsWith('palm_') && !lowerName.contains('non'));
      if (!isPalm ||
          lowerName == 'plant' ||
          lowerName == 'person' ||
          lowerName == 'vehicle' ||
          lowerName == 'obstacle' ||
          lowerName == 'tree' ||
          lowerName == 'trunk' ||
          lowerName == 'weed' ||
          lowerName == 'bush' ||
          lowerName == 'pole' ||
          lowerName == 'frond' ||
          lowerName == 'soil') {
        continue; // Strictly ignore non-palm detections
      }

      final box = track.currentBox;

      // 1. Calculate physical distance estimate
      double estimatedDist;
      RelativeTreeGeometry? relGeom;

      if (devicePosition != null && devicePosition.isValid) {
        final estimate = coordinateEstimator.estimate(
          devicePosition: devicePosition,
          bbox: box,
        );
        if (estimate != null) {
          estimatedDist = estimate.estimatedDistance;
          relGeom = estimate.relativeGeometry;
        } else {
          estimatedDist = _estimateDistFromBox(box.height);
        }
      } else {
        estimatedDist = _estimateDistFromBox(box.height);
      }

      // Hard 7-Meter Gate (Section 1): Reject trees > 7.0m BEFORE side selection
      if (estimatedDist > maxCountingDistanceMeters) {
        continue;
      }

      // Forward Field Filter (Section 6): Reject candidates already behind the user
      if (relGeom != null) {
        if (relGeom.forwardDisplacement < minForwardDisplacementForAcquire) {
          // Candidate is not sufficiently ahead to be acquired as a new target
          continue;
        }
      } else {
        // Viewport fallback: reject if bottom edge is already too low (behind user)
        if (box.ymax > 0.88) {
          continue;
        }
      }

      // Left / Right Classification (Section 5):
      TreeSide side;
      if (relGeom != null) {
        if (relGeom.lateralDisplacement <= -centerDeadbandMeters) {
          side = TreeSide.left;
        } else if (relGeom.lateralDisplacement >= centerDeadbandMeters) {
          side = TreeSide.right;
        } else {
          side = TreeSide.center; // Center deadband
        }
      } else {
        // Fallback to normalized camera viewport centerX
        final centerX = box.centroid.dx;
        side = classifyTreeSide(centerX, config);
      }

      if (side == TreeSide.center) continue; // Dead zone (-0.75m..+0.75m or 0.45..0.55)

      // Priority Scoring:
      // 1. palm_base priority (+10.0 bonus)
      double score = 0.0;
      final bool isPalmBase = track.classId == 0 || track.className.toLowerCase().contains('base');
      if (isPalmBase) {
        score += 10.0;
      }

      // 2. Physical distance proximity (closer tree gets higher score, range +0 to +10.0)
      score += (maxCountingDistanceMeters - estimatedDist).clamp(0.0, 10.0);

      // 3. Visual vertical position
      score += (box.ymax * 3.0);

      // 4. Supporting confidence (0.0 .. 1.0)
      score += track.confidence;

      final scored = _ScoredTrack(
        track: track,
        side: side,
        score: score,
        estimatedDistance: estimatedDist,
        relativeGeometry: relGeom,
      );

      if (side == TreeSide.left) {
        leftCandidates.add(scored);
      } else {
        rightCandidates.add(scored);
      }
    }

    // Sort by score descending (highest score = nearest eligible palm_base target)
    leftCandidates.sort((a, b) => b.score.compareTo(a.score));
    rightCandidates.sort((a, b) => b.score.compareTo(a.score));

    final SideCandidate? left = leftCandidates.isNotEmpty
        ? SideCandidate(
            track: leftCandidates.first.track,
            side: TreeSide.left,
            score: leftCandidates.first.score,
            estimatedDistance: leftCandidates.first.estimatedDistance,
            relativeGeometry: leftCandidates.first.relativeGeometry,
          )
        : null;

    final SideCandidate? right = rightCandidates.isNotEmpty
        ? SideCandidate(
            track: rightCandidates.first.track,
            side: TreeSide.right,
            score: rightCandidates.first.score,
            estimatedDistance: rightCandidates.first.estimatedDistance,
            relativeGeometry: rightCandidates.first.relativeGeometry,
          )
        : null;

    return (left: left, right: right);
  }

  double _estimateDistFromBox(double bboxHeight) {
    if (bboxHeight > 0.05) {
      return (1.8 / bboxHeight).clamp(1.0, 15.0);
    }
    return 5.0;
  }
}

class _ScoredTrack {
  final TrackedTreeObject track;
  final TreeSide side;
  final double score;
  final double estimatedDistance;
  final RelativeTreeGeometry? relativeGeometry;

  const _ScoredTrack({
    required this.track,
    required this.side,
    required this.score,
    required this.estimatedDistance,
    this.relativeGeometry,
  });
}
