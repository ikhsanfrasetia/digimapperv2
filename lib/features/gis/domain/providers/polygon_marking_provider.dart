import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../models/polygon_marking_state.dart';

class PolygonMarkingNotifier extends StateNotifier<PolygonMarkingState> {
  final List<List<PolygonCheckpoint>> _history = [];

  PolygonMarkingNotifier() : super(const PolygonMarkingState());

  void startMarking() {
    _history.clear();
    state = PolygonMarkingState.start();
  }

  void addPoint(
    LatLng point, {
    double? accuracy,
    double? altitude,
    double? heading,
  }) {
    if (!state.isActive) return;
    _history.add(List<PolygonCheckpoint>.from(state.checkpoints));
    state = state.addCheckpoint(
      point,
      accuracy: accuracy,
      altitude: altitude,
      heading: heading,
    );
  }

  /// Begins a drag session on a checkpoint (index > 0, non-start).
  /// Captures the pre-drag snapshot as exactly one undo history entry.
  void startDraggingCheckpoint(int index) {
    if (!state.isActive || index < 0 || index >= state.checkpoints.length) return;
    if (state.checkpoints[index].type == CheckpointType.start) return;

    _history.add(List<PolygonCheckpoint>.from(state.checkpoints));
    state = state.copyWith(draggingIndex: index);
  }

  /// Realtime movement update during active drag
  void updateDraggingCheckpoint(LatLng newLatLng) {
    if (!state.isActive || state.draggingIndex == null) return;
    state = state.moveCheckpoint(state.draggingIndex!, newLatLng);
  }

  /// Commits the dragged checkpoint coordinate and exits drag mode
  void finishDraggingCheckpoint() {
    if (!state.isActive) return;
    state = state.copyWith(clearDragging: true);
  }

  void undoPoint() {
    if (!state.isActive) return;
    if (_history.isNotEmpty) {
      final prevCheckpoints = _history.removeLast();
      state = PolygonMarkingState.recalculate(prevCheckpoints, isClosed: false);
    } else {
      state = state.undo();
    }
  }

  bool endAndClosePolygon() {
    if (!state.isActive) return false;
    _history.add(List<PolygonCheckpoint>.from(state.checkpoints));
    state = state.closeAndEnd();
    return state.isClosed;
  }

  void clearAll() {
    if (!state.isActive) return;
    _history.clear();
    state = PolygonMarkingState.start();
  }

  void cancel() {
    _history.clear();
    state = state.reset();
  }
}

final polygonMarkingProvider =
    StateNotifierProvider<PolygonMarkingNotifier, PolygonMarkingState>((ref) {
  return PolygonMarkingNotifier();
});
