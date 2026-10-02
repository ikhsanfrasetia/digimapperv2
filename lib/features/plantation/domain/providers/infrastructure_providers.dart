import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/infrastructure_preset.dart';
import 'plantation_providers.dart';

/// Provider exposing the list of all standard plantation infrastructure presets.
final plantationInfrastructureCatalogProvider =
    Provider<List<InfrastructurePreset>>((ref) {
  return PlantationInfrastructureCatalog.presets;
});

/// Family provider to retrieve an infrastructure preset by its [InfrastructureType].
final infrastructurePresetByTypeProvider =
    Provider.family<InfrastructurePreset?, InfrastructureType>((ref, type) {
  return PlantationInfrastructureCatalog.getPreset(type);
});

/// Family provider to retrieve an infrastructure preset by its string id (e.g. 'road_main').
final infrastructurePresetByIdProvider =
    Provider.family<InfrastructurePreset?, String?>((ref, id) {
  return PlantationInfrastructureCatalog.getPresetById(id);
});

/// Whether the currently active project allows plantation infrastructure creation.
///
/// Returns true when the active project domain is `plantation` and
/// `enableInfrastructurePresets` capability is active.
final isInfrastructurePresetAvailableProvider = Provider<bool>((ref) {
  final caps = ref.watch(projectCapabilitiesProvider);
  return caps.enableInfrastructurePresets;
});
