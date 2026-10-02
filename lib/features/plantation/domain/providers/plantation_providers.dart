import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../projects/domain/models/project_configuration.dart';
import '../../../projects/domain/providers/project_providers.dart';
import '../../data/plantation_repository.dart';
import '../models/estate.dart';
import '../models/afdeling.dart';
import '../models/block.dart';

// ==================== REPOSITORY PROVIDER ====================

/// Singleton provider for the PlantationRepository.
final plantationRepositoryProvider = Provider<PlantationRepository>((ref) {
  return PlantationRepository();
});

// ==================== CONFIGURATION & CAPABILITIES ====================

/// Derives [ProjectConfiguration] from the active project's metadataJson.
///
/// This provider reads and parses the stored configuration without
/// requiring any database schema changes — it uses the existing
/// `metadata_json` column in the `projects` table.
final projectConfigurationProvider = Provider<ProjectConfiguration>((ref) {
  final project = ref.watch(activeProjectProvider).valueOrNull;
  if (project == null) return ProjectConfiguration.general();
  return ProjectConfiguration.fromJsonString(project.metadataJson);
});

/// Derives [ProjectCapabilities] from the active project's configuration.
///
/// UI widgets should watch this provider to conditionally render
/// plantation-specific features, instead of checking project metadata directly.
///
/// Example:
/// ```dart
/// final caps = ref.watch(projectCapabilitiesProvider);
/// if (caps.enablePlantationHierarchy) {
///   // Show plantation tree view
/// }
/// ```
final projectCapabilitiesProvider = Provider<ProjectCapabilities>((ref) {
  final config = ref.watch(projectConfigurationProvider);
  return config.toCapabilities();
});

// ==================== ESTATE PROVIDERS ====================

/// Fetches all estates for the currently active project.
///
/// Automatically invalidated when the active project changes.
final estatesProvider = FutureProvider<List<Estate>>((ref) async {
  final projectId = ref.watch(activeProjectIdProvider);
  final repository = ref.watch(plantationRepositoryProvider);
  return await repository.getEstatesByProject(projectId);
});

// ==================== AFDELING PROVIDERS ====================

/// Fetches afdelings for a specific estate.
///
/// Usage: `ref.watch(afdelingsByEstateProvider(estateId))`
final afdelingsByEstateProvider =
    FutureProvider.family<List<Afdeling>, String>((ref, estateId) async {
  final repository = ref.watch(plantationRepositoryProvider);
  return await repository.getAfdelingsByEstate(estateId);
});

/// Fetches all afdelings for the active project (flat list).
final afdelingsByProjectProvider = FutureProvider<List<Afdeling>>((ref) async {
  final projectId = ref.watch(activeProjectIdProvider);
  final repository = ref.watch(plantationRepositoryProvider);
  return await repository.getAfdelingsByProject(projectId);
});

// ==================== BLOCK PROVIDERS ====================

/// Fetches blocks for a specific afdeling.
///
/// Usage: `ref.watch(blocksByAfdelingProvider(afdelingId))`
final blocksByAfdelingProvider =
    FutureProvider.family<List<Block>, String>((ref, afdelingId) async {
  final repository = ref.watch(plantationRepositoryProvider);
  return await repository.getBlocksByAfdeling(afdelingId);
});

/// Fetches all blocks for the active project (flat list).
final blocksByProjectProvider = FutureProvider<List<Block>>((ref) async {
  final projectId = ref.watch(activeProjectIdProvider);
  final repository = ref.watch(plantationRepositoryProvider);
  return await repository.getBlocksByProject(projectId);
});

// ==================== HIERARCHY TREE PROVIDER ====================

/// Fetches the complete plantation hierarchy for the active project.
///
/// Returns a list of [EstateWithChildren], each containing
/// [AfdelingWithBlocks], enabling full tree-view rendering
/// with only 3 database queries.
final plantationHierarchyProvider =
    FutureProvider<List<EstateWithChildren>>((ref) async {
  final projectId = ref.watch(activeProjectIdProvider);
  final repository = ref.watch(plantationRepositoryProvider);
  return await repository.getHierarchyByProject(projectId);
});
