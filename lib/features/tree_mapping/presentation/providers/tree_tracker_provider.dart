import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/tracked_tree_object.dart';
import '../../domain/models/tree_tracker_config.dart';
import '../../domain/services/object_tracker_service.dart';

final treeTrackerConfigProvider = StateProvider<TreeDetectorConfig>((ref) {
  return const TreeDetectorConfig();
});

final objectTrackerServiceProvider = Provider<ObjectTrackerService>((ref) {
  final config = ref.watch(treeTrackerConfigProvider);
  return ObjectTrackerService(config: config);
});

final trackedTreesProvider = StateProvider<List<TrackedTreeObject>>((ref) {
  return const [];
});
