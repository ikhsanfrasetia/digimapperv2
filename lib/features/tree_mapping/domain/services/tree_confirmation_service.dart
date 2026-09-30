import 'dart:math';
import '../models/position_fix.dart';
import '../models/tree_mapping_record.dart';
import '../models/tree_side_classification.dart';
import 'tree_coordinate_estimator.dart';
import 'tree_side_selector.dart';

/// Configuration for tree confirmation thresholds.
class TreeConfirmationConfig {
  /// Minimum consecutive consistent observations to promote CANDIDATE → CONFIRMED.
  final int minObservations;

  /// Minimum confidence to accept a detection for confirmation.
  final double minConfidence;

  /// Spatial duplicate radius in meters.
  final double duplicateRadiusMeters;

  const TreeConfirmationConfig({
    this.minObservations = 3,
    this.minConfidence = 0.20,
    this.duplicateRadiusMeters = 3.0,
  });
}

/// Manages multi-frame tree consolidation, confirmation, and duplicate detection.
///
/// Maintains a running set of candidate trees. When a tree is observed
/// consistently across [minObservations] frames, it is promoted to CONFIRMED.
class TreeConfirmationService {
  final TreeConfirmationConfig config;
  final TreeCoordinateEstimator coordinateEstimator;

  /// In-memory candidate records indexed by trackId.
  final Map<String, _CandidateState> _candidates = {};

  /// Confirmed trees stored for spatial duplicate checks.
  final List<TreeMappingRecord> _confirmedTrees = [];

  TreeConfirmationService({
    this.config = const TreeConfirmationConfig(),
    this.coordinateEstimator = const TreeCoordinateEstimator(),
  });

  List<TreeMappingRecord> get confirmedTrees => List.unmodifiable(_confirmedTrees);
  int get confirmedCount => _confirmedTrees.length;

  /// Processes a side candidate from the current frame.
  ///
  /// Returns a newly confirmed [TreeMappingRecord] if the tree reaches
  /// the observation threshold, or null if still accumulating observations.
  TreeMappingRecord? processSideCandidate({
    required SideCandidate candidate,
    required PositionFix devicePosition,
    required String sessionId,
  }) {
    if (candidate.track.confidence < config.minConfidence) return null;
    if (!devicePosition.isValid) return null;

    final trackId = candidate.track.trackId;
    final now = DateTime.now();

    // Estimate tree coordinates
    final coordEstimate = coordinateEstimator.estimate(
      devicePosition: devicePosition,
      bbox: candidate.track.currentBox,
    );

    if (coordEstimate == null) return null;

    // Check if this trackId already has a candidate
    final existing = _candidates[trackId];
    if (existing != null) {
      // Update running weighted average of coordinates
      final n = existing.observationCount + 1;
      final avgLat =
          (existing.accumulatedLat + coordEstimate.latitude) / n;
      final avgLon =
          (existing.accumulatedLon + coordEstimate.longitude) / n;
      final avgDist =
          (existing.accumulatedDist + coordEstimate.estimatedDistance) / n;
      final maxConf =
          candidate.track.confidence > existing.maxConfidence
              ? candidate.track.confidence
              : existing.maxConfidence;

      _candidates[trackId] = _CandidateState(
        trackId: trackId,
        side: candidate.side,
        classId: candidate.track.classId,
        className: candidate.track.className,
        observationCount: n,
        accumulatedLat: existing.accumulatedLat + coordEstimate.latitude,
        accumulatedLon: existing.accumulatedLon + coordEstimate.longitude,
        accumulatedDist: existing.accumulatedDist + coordEstimate.estimatedDistance,
        maxConfidence: maxConf,
        lastBearing: coordEstimate.estimatedBearing,
        lastAccuracy: coordEstimate.accuracyEstimate,
        deviceLat: devicePosition.latitude,
        deviceLon: devicePosition.longitude,
        deviceHeading: devicePosition.heading,
        positionSource: devicePosition.sourceLabel,
        fixQuality: devicePosition.fixQualityLabel,
        firstSeen: existing.firstSeen,
      );

      // Check if ready for confirmation
      if (n >= config.minObservations) {
        final record = TreeMappingRecord(
          sessionId: sessionId,
          trackId: trackId,
          side: candidate.side,
          latitude: avgLat,
          longitude: avgLon,
          altitude: devicePosition.altitude,
          accuracy: coordEstimate.accuracyEstimate,
          deviceLatitude: devicePosition.latitude,
          deviceLongitude: devicePosition.longitude,
          deviceHeading: devicePosition.heading,
          estimatedDistance: avgDist,
          estimatedBearing: coordEstimate.estimatedBearing,
          confidence: maxConf,
          detectionClass: candidate.track.className,
          createdAt: existing.firstSeen,
          updatedAt: now,
          status: TreeRecordStatus.confirmed,
          positionSource: devicePosition.sourceLabel,
          fixQuality: devicePosition.fixQualityLabel,
          detectionCount: n,
        );

        // Check for spatial duplicates
        final duplicateCheck = _checkSpatialDuplicate(record);

        _candidates.remove(trackId);

        if (duplicateCheck != null) {
          // Mark as duplicate
          final dupRecord = record.copyWith(
            status: TreeRecordStatus.duplicate,
            duplicateOfTreeId: duplicateCheck.trackId,
          );
          return dupRecord;
        }

        _confirmedTrees.add(record);
        return record;
      }

      return null;
    } else {
      // New candidate
      _candidates[trackId] = _CandidateState(
        trackId: trackId,
        side: candidate.side,
        classId: candidate.track.classId,
        className: candidate.track.className,
        observationCount: 1,
        accumulatedLat: coordEstimate.latitude,
        accumulatedLon: coordEstimate.longitude,
        accumulatedDist: coordEstimate.estimatedDistance,
        maxConfidence: candidate.track.confidence,
        lastBearing: coordEstimate.estimatedBearing,
        lastAccuracy: coordEstimate.accuracyEstimate,
        deviceLat: devicePosition.latitude,
        deviceLon: devicePosition.longitude,
        deviceHeading: devicePosition.heading,
        positionSource: devicePosition.sourceLabel,
        fixQuality: devicePosition.fixQualityLabel,
        firstSeen: now,
      );
      return null;
    }
  }

  /// Checks if a tree record is within [duplicateRadiusMeters] of any confirmed tree.
  TreeMappingRecord? _checkSpatialDuplicate(TreeMappingRecord record) {
    for (final confirmed in _confirmedTrees) {
      final dist = _haversineDistance(
        record.latitude,
        record.longitude,
        confirmed.latitude,
        confirmed.longitude,
      );
      if (dist <= config.duplicateRadiusMeters) {
        return confirmed;
      }
    }
    return null;
  }

  /// Haversine distance in meters between two geographic points.
  double _haversineDistance(double lat1, double lon1, double lat2, double lon2) {
    const double earthRadius = 6378137.0;
    final dLat = (lat2 - lat1) * pi / 180.0;
    final dLon = (lon2 - lon1) * pi / 180.0;
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * pi / 180.0) *
            cos(lat2 * pi / 180.0) *
            sin(dLon / 2) *
            sin(dLon / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadius * c;
  }

  /// Resets state for a new session.
  void reset() {
    _candidates.clear();
    _confirmedTrees.clear();
  }

  /// Loads previously confirmed trees from database for duplicate checking.
  void loadExistingTrees(List<TreeMappingRecord> trees) {
    _confirmedTrees.addAll(
      trees.where((t) => t.status == TreeRecordStatus.confirmed),
    );
  }
}

class _CandidateState {
  final String trackId;
  final TreeSide side;
  final int classId;
  final String className;
  final int observationCount;
  final double accumulatedLat;
  final double accumulatedLon;
  final double accumulatedDist;
  final double maxConfidence;
  final double lastBearing;
  final double lastAccuracy;
  final double deviceLat;
  final double deviceLon;
  final double? deviceHeading;
  final String positionSource;
  final String fixQuality;
  final DateTime firstSeen;

  const _CandidateState({
    required this.trackId,
    required this.side,
    required this.classId,
    required this.className,
    required this.observationCount,
    required this.accumulatedLat,
    required this.accumulatedLon,
    required this.accumulatedDist,
    required this.maxConfidence,
    required this.lastBearing,
    required this.lastAccuracy,
    required this.deviceLat,
    required this.deviceLon,
    this.deviceHeading,
    required this.positionSource,
    required this.fixQuality,
    required this.firstSeen,
  });
}
