import 'detected_tree_box.dart';

enum TrackState {
  active,
  lost,
  expired,
}

/// Represents an object tracked across multiple video frames with a session-scoped temporary ID.
class TrackedTreeObject {
  final String trackId; // e.g. T001, T002
  final int classId;
  final String className;
  final double confidence;
  final NormalizedBoundingBox currentBox;
  final TrackState state;
  final int firstSeenFrame;
  final int lastSeenFrame;
  final DateTime firstSeenTimestamp;
  final DateTime lastSeenTimestamp;
  final int missedFrames;
  final int hitStreak;

  const TrackedTreeObject({
    required this.trackId,
    required this.classId,
    required this.className,
    required this.confidence,
    required this.currentBox,
    required this.state,
    required this.firstSeenFrame,
    required this.lastSeenFrame,
    required this.firstSeenTimestamp,
    required this.lastSeenTimestamp,
    this.missedFrames = 0,
    this.hitStreak = 1,
  });

  TrackedTreeObject copyWith({
    String? trackId,
    int? classId,
    String? className,
    double? confidence,
    NormalizedBoundingBox? currentBox,
    TrackState? state,
    int? firstSeenFrame,
    int? lastSeenFrame,
    DateTime? firstSeenTimestamp,
    DateTime? lastSeenTimestamp,
    int? missedFrames,
    int? hitStreak,
  }) {
    return TrackedTreeObject(
      trackId: trackId ?? this.trackId,
      classId: classId ?? this.classId,
      className: className ?? this.className,
      confidence: confidence ?? this.confidence,
      currentBox: currentBox ?? this.currentBox,
      state: state ?? this.state,
      firstSeenFrame: firstSeenFrame ?? this.firstSeenFrame,
      lastSeenFrame: lastSeenFrame ?? this.lastSeenFrame,
      firstSeenTimestamp: firstSeenTimestamp ?? this.firstSeenTimestamp,
      lastSeenTimestamp: lastSeenTimestamp ?? this.lastSeenTimestamp,
      missedFrames: missedFrames ?? this.missedFrames,
      hitStreak: hitStreak ?? this.hitStreak,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'trackId': trackId,
      'classId': classId,
      'className': className,
      'confidence': confidence,
      'currentBox': currentBox.toMap(),
      'state': state.name,
      'firstSeenFrame': firstSeenFrame,
      'lastSeenFrame': lastSeenFrame,
      'firstSeenTimestamp': firstSeenTimestamp.toIso8601String(),
      'lastSeenTimestamp': lastSeenTimestamp.toIso8601String(),
      'missedFrames': missedFrames,
      'hitStreak': hitStreak,
    };
  }

  @override
  String toString() =>
      'TrackedTreeObject($trackId, $className, ${(confidence * 100).toStringAsFixed(1)}%, state: ${state.name})';
}
