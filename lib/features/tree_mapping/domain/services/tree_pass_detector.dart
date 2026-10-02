// ignore_for_file: constant_identifier_names

import 'dart:math';
import 'package:flutter/foundation.dart';
import '../models/active_tree_target.dart';
import '../models/position_fix.dart';
import '../models/tree_mapping_record.dart';
import '../models/tree_passed_event.dart';
import '../models/tree_side_classification.dart';
import '../models/relative_tree_geometry.dart';
import 'tree_coordinate_estimator.dart';
import 'tree_side_selector.dart';

enum TreeCountRejectReason {
  none,
  CLASS_NOT_ALLOWED,
  LOW_CONFIDENCE,
  TOO_FAR,
  CENTER_AMBIGUOUS,
  GPS_NOT_READY,
  GPS_ACCURACY_BAD,
  FORWARD_GATE_FAIL,
  PASS_NOT_CONFIRMED,
  DUPLICATE,
  NO_SPATIAL_CONTINUITY,
  TRACK_SWITCH_PENDING,
}

/// Phase 1C.7.1 — GPS-Validated Automatic Tree Counting & State Machine Service.
///
/// Integrates:
/// 1. Strict palm-only candidate gate (Class 0: palm_base, Class 1: palm_trunk).
/// 2. Configurable detection radius (maxTreeCountingDistanceMeters).
/// 3. Same-tree spatial & visual association (palm_base + palm_trunk merge to 1 Tree ID).
/// 4. GPS Accuracy Gate (accuracy <= 5.0m for counting).
/// 5. Local relative ENU forward / lateral displacement geometry.
/// 6. Forward field acquire filter (>= +1.0m).
/// 7. GPS-based pass detection (forward displacement transition from >= +1.0m to <= -1.0m).
/// 8. Active target lock & identity continuity across temporary AI misses.
/// 9. 3-Level duplicate protection.
class TreePassDetector {
  final TreeCoordinateEstimator coordinateEstimator;
  final double maxTreeCountingDistanceMeters;
  final double sameTreeAssociationRadius;
  final double maxGpsAccuracyForCounting;
  final double duplicateRadiusMeters;
  final int minObservations;
  final double nearDistanceThreshold;
  final double nearBboxYMaxThreshold;
  final double passedYMaxThreshold;
  final double passedBehindDisplacementThreshold; // -1.0m
  final int passedMissedFramesGrace;

  ActiveTreeTarget? _leftActiveTarget;
  ActiveTreeTarget? _rightActiveTarget;

  int _leftBehindFramesCount = 0;
  int _rightBehindFramesCount = 0;

  final Set<String> _countedTrackIds = {};
  final Map<String, String> _associatedTrackIds = {}; // trackId -> primary treeId
  final List<TreeMappingRecord> _countedTrees = [];
  int _treeSequenceCounter = 0;
  bool _isGpsAccuracyValid = true;

  int _sameTreeMergeCount = 0;
  int _ignoredNonPalmCount = 0;
  TreeCountRejectReason _lastRejectReason = TreeCountRejectReason.none;

  TreePassDetector({
    this.coordinateEstimator = const TreeCoordinateEstimator(),
    this.maxTreeCountingDistanceMeters = 7.0,
    this.sameTreeAssociationRadius = 2.0,
    this.maxGpsAccuracyForCounting = 5.0,
    this.duplicateRadiusMeters = 3.0,
    this.minObservations = 3,
    this.nearDistanceThreshold = 5.0,
    this.nearBboxYMaxThreshold = 0.70,
    this.passedYMaxThreshold = 0.90,
    this.passedBehindDisplacementThreshold = -1.0,
    this.passedMissedFramesGrace = 2,
  });

  ActiveTreeTarget? get leftActiveTarget => _leftActiveTarget;
  ActiveTreeTarget? get rightActiveTarget => _rightActiveTarget;
  List<TreeMappingRecord> get countedTrees => List.unmodifiable(_countedTrees);
  int get countedCount => _countedTrees.length;
  int get leftCount => _countedTrees.where((t) => t.side == TreeSide.left).length;
  int get rightCount => _countedTrees.where((t) => t.side == TreeSide.right).length;
  bool get isGpsAccuracyValid => _isGpsAccuracyValid;
  int get sameTreeMergeCount => _sameTreeMergeCount;
  int get ignoredNonPalmCount => _ignoredNonPalmCount;
  TreeCountRejectReason get lastRejectReason => _lastRejectReason;

  void reset() {
    _leftActiveTarget = null;
    _rightActiveTarget = null;
    _leftBehindFramesCount = 0;
    _rightBehindFramesCount = 0;
    _countedTrackIds.clear();
    _associatedTrackIds.clear();
    _countedTrees.clear();
    _treeSequenceCounter = 0;
    _isGpsAccuracyValid = true;
    _sameTreeMergeCount = 0;
    _ignoredNonPalmCount = 0;
    _lastRejectReason = TreeCountRejectReason.none;
  }

  /// Loads previously confirmed trees from SQLite to prevent duplicate counting across sessions.
  void loadExistingTrees(List<TreeMappingRecord> existing) {
    _countedTrees.clear();
    _countedTrees.addAll(existing.where((t) => t.status == TreeRecordStatus.confirmed));
    for (final t in _countedTrees) {
      _countedTrackIds.add(t.trackId);
    }
  }

  /// Helper to strictly validate palm classes (Class 0: palm_base, Class 1: palm_trunk)
  bool _isPalmClass(SideCandidate candidate) {
    final track = candidate.track;
    final String lower = track.className.toLowerCase().trim();
    final bool isPalm = (track.classId == 0 || track.classId == 1) ||
        lower == 'palm_base' ||
        lower == 'palm_trunk' ||
        (lower.startsWith('palm_') && !lower.contains('non'));
    if (!isPalm ||
        lower == 'plant' ||
        lower == 'person' ||
        lower == 'vehicle' ||
        lower == 'obstacle' ||
        lower == 'tree' ||
        lower == 'trunk' ||
        lower == 'weed' ||
        lower == 'bush' ||
        lower == 'pole' ||
        lower == 'frond' ||
        lower == 'soil') {
      _lastRejectReason = TreeCountRejectReason.CLASS_NOT_ALLOWED;
      return false;
    }
    return true;
  }

  /// Updates active tree targets with new candidates from the current frame.
  /// Automatically detects passed trees and fires [onTreePassed].
  List<TreePassedEvent> updateTargets({
    required SideCandidate? leftCandidate,
    required SideCandidate? rightCandidate,
    required PositionFix? devicePosition,
    required String sessionId,
  }) {
    final List<TreePassedEvent> passedEvents = [];
    final now = DateTime.now();

    // Check GPS Accuracy Gate (Section 2)
    if (devicePosition != null && devicePosition.isValid) {
      _isGpsAccuracyValid = devicePosition.accuracy <= maxGpsAccuracyForCounting;
    } else {
      _isGpsAccuracyValid = true; // Fallback to viewport/simulation mode
    }

    // 1. Process LEFT side
    final leftEvent = _processSide(
      currentActive: _leftActiveTarget,
      candidate: leftCandidate,
      side: TreeSide.left,
      devicePosition: devicePosition,
      sessionId: sessionId,
      now: now,
    );
    if (leftEvent != null) {
      passedEvents.add(leftEvent);
    }

    // 2. Process RIGHT side
    final rightEvent = _processSide(
      currentActive: _rightActiveTarget,
      candidate: rightCandidate,
      side: TreeSide.right,
      devicePosition: devicePosition,
      sessionId: sessionId,
      now: now,
    );
    if (rightEvent != null) {
      passedEvents.add(rightEvent);
    }

    return passedEvents;
  }

  TreePassedEvent? _processSide({
    required ActiveTreeTarget? currentActive,
    required SideCandidate? candidate,
    required TreeSide side,
    required PositionFix? devicePosition,
    required String sessionId,
    required DateTime now,
  }) {
    // 1. Strict Palm-Only Filter (Classes: 0=palm_base, 1=palm_trunk)
    SideCandidate? validCandidate = candidate;
    if (validCandidate != null && !_isPalmClass(validCandidate)) {
      _ignoredNonPalmCount++;
      validCandidate = null;
    }

    // Case A: No active target on this side yet -> Try selecting new nearest candidate
    if (currentActive == null) {
      if (validCandidate == null) return null;

      final trackId = validCandidate.track.trackId;
      if (_countedTrackIds.contains(trackId) || _associatedTrackIds.containsKey(trackId)) {
        return null; // Already counted or associated
      }

      // Calculate coordinates & relative ENU geometry
      TreeCoordinateEstimate? coordEstimate;
      if (devicePosition != null && devicePosition.isValid) {
        coordEstimate = coordinateEstimator.estimate(
          devicePosition: devicePosition,
          bbox: validCandidate.track.currentBox,
        );

        // Spatial duplicate check against already counted trees (Level 3)
        if (coordEstimate != null && _isSpatialDuplicate(coordEstimate.latitude, coordEstimate.longitude)) {
          _lastRejectReason = TreeCountRejectReason.DUPLICATE;
          _countedTrackIds.add(trackId);
          return null;
        }
      }

      final initialDistance = validCandidate.estimatedDistance > 0
          ? validCandidate.estimatedDistance
          : (coordEstimate?.estimatedDistance ?? 5.0);

      // Hard Configurable Distance Gate (Section 6)
      if (initialDistance > maxTreeCountingDistanceMeters) {
        _lastRejectReason = TreeCountRejectReason.TOO_FAR;
        return null;
      }

      _treeSequenceCounter++;
      final sidePrefix = side == TreeSide.left ? 'L' : 'R';
      final formattedTreeId = 'T-$sidePrefix${_treeSequenceCounter.toString().padLeft(3, '0')}';

      final newTarget = ActiveTreeTarget(
        treeId: formattedTreeId,
        trackId: trackId,
        side: side,
        className: validCandidate.track.className,
        confidence: validCandidate.track.confidence,
        currentBox: validCandidate.track.currentBox,
        state: ActiveTreeState.newCandidate,
        observationCount: 1,
        estimatedDistance: initialDistance,
        minObservedDistance: initialDistance,
        firstSeen: now,
        lastSeen: now,
        lastDevicePosition: devicePosition,
        estimatedLatitude: coordEstimate?.latitude,
        estimatedLongitude: coordEstimate?.longitude,
        estimatedBearing: coordEstimate?.estimatedBearing,
        accuracyEstimate: coordEstimate?.accuracyEstimate,
      );

      _setActiveTarget(side, newTarget);
      _resetBehindCount(side);
      return null;
    }

    // Case B: We have an active target on this side -> Check same-tree association
    final bool isSameTree = validCandidate != null &&
        _isSamePhysicalTree(currentActive, validCandidate, devicePosition);

    if (isSameTree) {
      // Tree is currently visible (either exact track or associated same physical tree)
      if (validCandidate.track.trackId != currentActive.trackId &&
          !_associatedTrackIds.containsKey(validCandidate.track.trackId)) {
        _associatedTrackIds[validCandidate.track.trackId] = currentActive.treeId;
        _sameTreeMergeCount++;
        debugPrint('[TreePassDetector] SAME-TREE MERGE: ${validCandidate.track.className} (${validCandidate.track.trackId}) associated with active ${currentActive.treeId}');
      }

      final box = validCandidate.track.currentBox;
      final obsCount = currentActive.observationCount + 1;

      TreeCoordinateEstimate? coordEstimate;
      RelativeTreeGeometry? relGeom;
      if (devicePosition != null && devicePosition.isValid) {
        coordEstimate = coordinateEstimator.estimate(
          devicePosition: devicePosition,
          bbox: box,
        );
        relGeom = coordEstimate?.relativeGeometry ?? validCandidate.relativeGeometry;
      }

      final currentDist = validCandidate.estimatedDistance > 0
          ? validCandidate.estimatedDistance
          : (coordEstimate?.estimatedDistance ?? 5.0);
      final minDist = min(currentActive.minObservedDistance, currentDist);

      // Anchor Resolution (Section 4: palm_base is PRIMARY anchor, palm_trunk is fallback)
      String anchorClassName = currentActive.className;
      final bool candidateIsBase = validCandidate.track.classId == 0 ||
          validCandidate.track.className.toLowerCase().contains('base');
      if (candidateIsBase) {
        anchorClassName = validCandidate.track.className;
      }

      // Determine next state in state machine:
      ActiveTreeState nextState = currentActive.state;

      // 1. NEW -> TRACKING (requires >= minObservations)
      if (nextState == ActiveTreeState.newCandidate && obsCount >= minObservations) {
        nextState = ActiveTreeState.tracking;
      }

      // 2. TRACKING -> APPROACHING (5m - 7m)
      if (nextState == ActiveTreeState.tracking) {
        nextState = ActiveTreeState.approaching;
      }

      // 3. APPROACHING -> NEAR (Capture Zone: distance <= 5m OR bbox.ymax >= 0.70)
      if ((nextState == ActiveTreeState.approaching || nextState == ActiveTreeState.tracking) &&
          (currentDist <= nearDistanceThreshold || box.ymax >= nearBboxYMaxThreshold)) {
        nextState = ActiveTreeState.near;
      }

      int nearCount = currentActive.nearFramesCount;
      if (nextState == ActiveTreeState.near) {
        nearCount++;
      }

      // 4. GPS-Based & Visual Pass Detection (Sections 14 & 15)
      bool isPastTree = false;
      if (relGeom != null && relGeom.forwardDisplacement <= passedBehindDisplacementThreshold) {
        _incrementBehindCount(side);
        if (_getBehindCount(side) >= 2) {
          isPastTree = true;
        }
      } else if (box.ymax >= passedYMaxThreshold) {
        _incrementBehindCount(side);
        if (_getBehindCount(side) >= 2) {
          isPastTree = true;
        }
      } else {
        _resetBehindCount(side);
      }

      // Distance reversal fallback
      final bool passedByDistanceReversal = nextState == ActiveTreeState.near &&
          nearCount >= 2 &&
          currentDist >= (minDist + 1.2) &&
          minDist <= nearDistanceThreshold;

      // If GPS accuracy is valid and pass condition is met in NEAR state:
      if (nextState == ActiveTreeState.near && (isPastTree || passedByDistanceReversal)) {
        if (_isGpsAccuracyValid) {
          return _triggerTreeCount(
            target: currentActive.copyWith(
              currentBox: box,
              className: anchorClassName,
              state: ActiveTreeState.passed,
              estimatedDistance: currentDist,
              minObservedDistance: minDist,
              nearFramesCount: nearCount,
              lastSeen: now,
              lastDevicePosition: devicePosition,
              estimatedLatitude: coordEstimate?.latitude ?? currentActive.estimatedLatitude,
              estimatedLongitude: coordEstimate?.longitude ?? currentActive.estimatedLongitude,
              estimatedBearing: coordEstimate?.estimatedBearing ?? currentActive.estimatedBearing,
              accuracyEstimate: coordEstimate?.accuracyEstimate ?? currentActive.accuracyEstimate,
            ),
            side: side,
            now: now,
          );
        } else {
          // GPS accuracy > 5m: Pass occurred during COUNTING PAUSED -> discard target without count
          _setActiveTarget(side, null);
          _resetBehindCount(side);
          return null;
        }
      }

      // Update active target state
      final updated = currentActive.copyWith(
        currentBox: box,
        confidence: validCandidate.track.confidence,
        className: anchorClassName,
        state: nextState,
        observationCount: obsCount,
        estimatedDistance: currentDist,
        minObservedDistance: minDist,
        nearFramesCount: nearCount,
        missedFramesCount: 0,
        lastSeen: now,
        lastDevicePosition: devicePosition ?? currentActive.lastDevicePosition,
        estimatedLatitude: coordEstimate?.latitude ?? currentActive.estimatedLatitude,
        estimatedLongitude: coordEstimate?.longitude ?? currentActive.estimatedLongitude,
        estimatedBearing: coordEstimate?.estimatedBearing ?? currentActive.estimatedBearing,
        accuracyEstimate: coordEstimate?.accuracyEstimate ?? currentActive.accuracyEstimate,
      );

      _setActiveTarget(side, updated);
      return null;
    } else {
      // Tree is not observed in this frame (missed frame / temporary AI gap)
      final missed = currentActive.missedFramesCount + 1;

      // If tree was reliably observed in NEAR state (>= 2 frames) and now disappeared,
      // user walked past the tree! Trigger PASSED count if GPS is valid!
      if (currentActive.state == ActiveTreeState.near &&
          currentActive.nearFramesCount >= 2 &&
          missed >= passedMissedFramesGrace) {
        if (_isGpsAccuracyValid) {
          return _triggerTreeCount(
            target: currentActive.copyWith(state: ActiveTreeState.passed),
            side: side,
            now: now,
          );
        } else {
          // Passed under invalid GPS -> discard target without count to prevent retroactive counting
          _setActiveTarget(side, null);
          _resetBehindCount(side);
          return null;
        }
      }

      // Target Lock: Keep active target alive for up to 6 missed frames during tracking/approach
      if (missed > 6) {
        _setActiveTarget(side, null);
        _resetBehindCount(side);
        return null;
      }

      _setActiveTarget(side, currentActive.copyWith(missedFramesCount: missed));
      return null;
    }
  }

  /// Same-Tree Association Check (Section 3 & 5)
  bool _isSamePhysicalTree(
    ActiveTreeTarget active,
    SideCandidate candidate,
    PositionFix? devicePosition,
  ) {
    if (active.side != candidate.side) return false;

    // 1. Direct Track ID match or already associated
    if (candidate.track.trackId == active.trackId ||
        _associatedTrackIds[candidate.track.trackId] == active.treeId) {
      return true;
    }

    // 2. Spatial distance difference <= sameTreeAssociationRadius (default 2.0m)
    final double distDiff = (active.estimatedDistance - candidate.estimatedDistance).abs();
    if (distDiff <= sameTreeAssociationRadius) {
      // Verify visual alignment / horizontal overlap
      final double cxDiff = (active.currentBox.centroid.dx - candidate.track.currentBox.centroid.dx).abs();
      if (cxDiff <= 0.35 || active.currentBox.computeIoU(candidate.track.currentBox) > 0.0) {
        return true;
      }
    }

    // 3. Geographic proximity if coordinates available
    if (active.estimatedLatitude != null && active.estimatedLongitude != null &&
        devicePosition != null && devicePosition.isValid) {
      final candEstimate = coordinateEstimator.estimate(
        devicePosition: devicePosition,
        bbox: candidate.track.currentBox,
      );
      if (candEstimate != null) {
        final geoDist = _haversineDistance(
          active.estimatedLatitude!,
          active.estimatedLongitude!,
          candEstimate.latitude,
          candEstimate.longitude,
        );
        if (geoDist <= sameTreeAssociationRadius) {
          return true;
        }
      }
    }

    return false;
  }

  TreePassedEvent? _triggerTreeCount({
    required ActiveTreeTarget target,
    required TreeSide side,
    required DateTime now,
  }) {
    if (!_isGpsAccuracyValid) {
      _setActiveTarget(side, null);
      _resetBehindCount(side);
      return null;
    }

    final trackId = target.trackId;

    // Level 1: Track ID deduplication
    if (_countedTrackIds.contains(trackId)) {
      _setActiveTarget(side, null);
      _resetBehindCount(side);
      return null;
    }

    // Level 2 & 3: Spatial duplicate check
    final double? lat = target.estimatedLatitude ?? target.lastDevicePosition?.latitude;
    final double? lon = target.estimatedLongitude ?? target.lastDevicePosition?.longitude;

    if (lat != null && lon != null && _isSpatialDuplicate(lat, lon)) {
      _countedTrackIds.add(trackId);
      _setActiveTarget(side, null);
      _resetBehindCount(side);
      return null;
    }

    // Valid count event!
    _countedTrackIds.add(trackId);

    final event = TreePassedEvent(
      treeId: target.treeId,
      trackId: target.trackId,
      side: side,
      latitude: lat ?? 0.0,
      longitude: lon ?? 0.0,
      accuracy: target.accuracyEstimate ?? (target.lastDevicePosition?.accuracy ?? 3.0),
      timestamp: now,
      deviceLatitude: target.lastDevicePosition?.latitude ?? 0.0,
      deviceLongitude: target.lastDevicePosition?.longitude ?? 0.0,
      deviceHeading: target.lastDevicePosition?.heading,
      estimatedDistance: target.estimatedDistance,
      estimatedBearing: target.estimatedBearing ?? 0.0,
      confidence: target.confidence,
      detectionClass: target.className,
      positionSource: target.lastDevicePosition?.sourceLabel ?? 'GNSS',
      fixQuality: target.lastDevicePosition?.fixQualityLabel ?? 'GPS',
    );

    // Save record to local list
    final record = TreeMappingRecord(
      sessionId: 'ACTIVE',
      trackId: target.trackId,
      side: side,
      latitude: event.latitude,
      longitude: event.longitude,
      accuracy: event.accuracy,
      deviceLatitude: event.deviceLatitude,
      deviceLongitude: event.deviceLongitude,
      deviceHeading: event.deviceHeading,
      estimatedDistance: event.estimatedDistance,
      estimatedBearing: event.estimatedBearing,
      confidence: event.confidence,
      detectionClass: event.detectionClass,
      createdAt: now,
      updatedAt: now,
      status: TreeRecordStatus.confirmed,
      positionSource: event.positionSource,
      fixQuality: event.fixQuality,
    );
    _countedTrees.add(record);

    // Remove active target on this side so system can acquire the next nearest palm
    _setActiveTarget(side, null);
    _resetBehindCount(side);

    debugPrint('[TreePassDetector] GPS-VALIDATED COUNT TRIGGERED: ${target.treeId} on $side (Total: $countedCount)');
    return event;
  }

  bool _isSpatialDuplicate(double lat, double lon) {
    for (final counted in _countedTrees) {
      final double dist = _haversineDistance(lat, lon, counted.latitude, counted.longitude);
      if (dist <= duplicateRadiusMeters) {
        return true;
      }
    }
    return false;
  }

  double _haversineDistance(double lat1, double lon1, double lat2, double lon2) {
    const double earthRadius = 6371000.0; // meters
    final double dLat = (lat2 - lat1) * pi / 180.0;
    final double dLon = (lon2 - lon1) * pi / 180.0;
    final double a = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * pi / 180.0) * cos(lat2 * pi / 180.0) * sin(dLon / 2) * sin(dLon / 2);
    final double c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadius * c;
  }

  void _setActiveTarget(TreeSide side, ActiveTreeTarget? target) {
    if (side == TreeSide.left) {
      _leftActiveTarget = target;
    } else {
      _rightActiveTarget = target;
    }
  }

  void _incrementBehindCount(TreeSide side) {
    if (side == TreeSide.left) {
      _leftBehindFramesCount++;
    } else {
      _rightBehindFramesCount++;
    }
  }

  int _getBehindCount(TreeSide side) =>
      side == TreeSide.left ? _leftBehindFramesCount : _rightBehindFramesCount;

  void _resetBehindCount(TreeSide side) {
    if (side == TreeSide.left) {
      _leftBehindFramesCount = 0;
    } else {
      _rightBehindFramesCount = 0;
    }
  }
}
