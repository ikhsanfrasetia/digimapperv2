import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/field_marking_photo.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';

final waypointsProvider = FutureProvider.autoDispose<List<Waypoint>>((ref) async {
  final activeProjectId = ref.watch(activeProjectIdProvider);
  return await TrackDatabase.instance.getWaypointsByProject(activeProjectId);
});

final fieldMarkingsProvider = FutureProvider.autoDispose<List<FieldMarking>>((ref) async {
  final activeProjectId = ref.watch(activeProjectIdProvider);
  return await TrackDatabase.instance.getFieldMarkingsByProject(activeProjectId);
});

final markingPhotosProvider = FutureProvider.autoDispose.family<List<FieldMarkingPhoto>, int>((ref, markingId) async {
  return await TrackDatabase.instance.getPhotosForMarking(markingId);
});

final markerFilterCategoryProvider = StateProvider<String?>((ref) => null);
final markerSearchQueryProvider = StateProvider<String>((ref) => '');

final filteredWaypointsProvider = Provider.autoDispose<AsyncValue<List<Waypoint>>>((ref) {
  final waypointsAsync = ref.watch(waypointsProvider);
  final category = ref.watch(markerFilterCategoryProvider);
  final query = ref.watch(markerSearchQueryProvider).toLowerCase().trim();

  return waypointsAsync.whenData((list) {
    return list.where((w) {
      final matchesCategory = category == null || w.category.toLowerCase() == category.toLowerCase();
      final matchesQuery = query.isEmpty ||
          w.name.toLowerCase().contains(query) ||
          (w.description?.toLowerCase().contains(query) ?? false) ||
          w.category.toLowerCase().contains(query);
      return matchesCategory && matchesQuery;
    }).toList();
  });
});

final filteredFieldMarkingsProvider = Provider.autoDispose<AsyncValue<List<FieldMarking>>>((ref) {
  final markingsAsync = ref.watch(fieldMarkingsProvider);
  final category = ref.watch(markerFilterCategoryProvider);
  final query = ref.watch(markerSearchQueryProvider).toLowerCase().trim();

  return markingsAsync.whenData((list) {
    return list.where((m) {
      final matchesCategory = category == null || m.category.toLowerCase() == category.toLowerCase();
      final matchesQuery = query.isEmpty ||
          m.title.toLowerCase().contains(query) ||
          (m.note?.toLowerCase().contains(query) ?? false) ||
          m.category.toLowerCase().contains(query);
      return matchesCategory && matchesQuery;
    }).toList();
  });
});
