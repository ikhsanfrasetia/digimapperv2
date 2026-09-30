import 'detected_tree_box.dart';
import 'position_fix.dart';
import 'tree_side_classification.dart';

/// Lifecycle states of an active palm tree target.
enum ActiveTreeState {
  newCandidate,
  tracking,
  approaching,
  near,
  passed,
  counted,
  duplicate,
}

/// Represents the single active palm tree target on one side (LEFT or RIGHT).
class ActiveTreeTarget {
  final String treeId;
  final String trackId;
  final TreeSide side;
  final String className;
  final double confidence;
  final NormalizedBoundingBox currentBox;
  final ActiveTreeState state;
  final int observationCount;
  final double estimatedDistance;
  final double minObservedDistance;
  final int nearFramesCount;
  final int missedFramesCount;
  final DateTime firstSeen;
  final DateTime lastSeen;
  final PositionFix? lastDevicePosition;
  final double? estimatedLatitude;
  final double? estimatedLongitude;
  final double? estimatedBearing;
  final double? accuracyEstimate;

  const ActiveTreeTarget({
    required this.treeId,
    required this.trackId,
    required this.side,
    required this.className,
    required this.confidence,
    required this.currentBox,
    required this.state,
    this.observationCount = 1,
    required this.estimatedDistance,
    required this.minObservedDistance,
    this.nearFramesCount = 0,
    this.missedFramesCount = 0,
    required this.firstSeen,
    required this.lastSeen,
    this.lastDevicePosition,
    this.estimatedLatitude,
    this.estimatedLongitude,
    this.estimatedBearing,
    this.accuracyEstimate,
  });

  ActiveTreeTarget copyWith({
    String? treeId,
    String? trackId,
    TreeSide? side,
    String? className,
    double? confidence,
    NormalizedBoundingBox? currentBox,
    ActiveTreeState? state,
    int? observationCount,
    double? estimatedDistance,
    double? minObservedDistance,
    int? nearFramesCount,
    int? missedFramesCount,
    DateTime? firstSeen,
    DateTime? lastSeen,
    PositionFix? lastDevicePosition,
    double? estimatedLatitude,
    double? estimatedLongitude,
    double? estimatedBearing,
    double? accuracyEstimate,
  }) {
    return ActiveTreeTarget(
      treeId: treeId ?? this.treeId,
      trackId: trackId ?? this.trackId,
      side: side ?? this.side,
      className: className ?? this.className,
      confidence: confidence ?? this.confidence,
      currentBox: currentBox ?? this.currentBox,
      state: state ?? this.state,
      observationCount: observationCount ?? this.observationCount,
      estimatedDistance: estimatedDistance ?? this.estimatedDistance,
      minObservedDistance: minObservedDistance ?? this.minObservedDistance,
      nearFramesCount: nearFramesCount ?? this.nearFramesCount,
      missedFramesCount: missedFramesCount ?? this.missedFramesCount,
      firstSeen: firstSeen ?? this.firstSeen,
      lastSeen: lastSeen ?? this.lastSeen,
      lastDevicePosition: lastDevicePosition ?? this.lastDevicePosition,
      estimatedLatitude: estimatedLatitude ?? this.estimatedLatitude,
      estimatedLongitude: estimatedLongitude ?? this.estimatedLongitude,
      estimatedBearing: estimatedBearing ?? this.estimatedBearing,
      accuracyEstimate: accuracyEstimate ?? this.accuracyEstimate,
    );
  }

  String get stateLabel {
    switch (state) {
      case ActiveTreeState.newCandidate:
        return 'NEW';
      case ActiveTreeState.tracking:
        return 'TRACKING';
      case ActiveTreeState.approaching:
        return 'APPROACHING';
      case ActiveTreeState.near:
        return 'NEAR';
      case ActiveTreeState.passed:
        return 'PASSED';
      case ActiveTreeState.counted:
        return 'COUNTED';
      case ActiveTreeState.duplicate:
        return 'DUPLICATE';
    }
  }
}
