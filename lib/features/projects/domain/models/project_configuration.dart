import 'dart:convert';

/// High-level domain classification for a project.
///
/// Determines which feature sets are activated and which
/// preset catalogs are available in the project context.
enum ProjectDomain {
  /// Standard GIS field survey project (tracking, digitization, waypoints).
  general,

  /// Plantation management project (Estate → Afdeling → Block hierarchy).
  plantation,
}

/// Crop types supported within a Plantation domain project.
///
/// Each crop type may carry different spacing defaults, attribute presets,
/// and infrastructure configurations.
enum PlantationCropType {
  oilPalm,
  rubber,
  tea,
  cocoa,
  other,
}

/// Derived capability flags that drive conditional UI and domain logic.
///
/// Instead of scattering `if (project.domain == plantation)` conditionals
/// throughout the UI, widgets query [ProjectCapabilities] to determine
/// which features to render. This keeps domain knowledge encapsulated
/// and avoids tight coupling between UI widgets and project metadata.
class ProjectCapabilities {
  /// Enable Estate → Afdeling → Block hierarchy management.
  final bool enablePlantationHierarchy;

  /// Enable infrastructure preset categories (Roads, Bridges, Drains, TPB).
  final bool enableInfrastructurePresets;

  /// Enable AI tree census / palm counting capability.
  final bool enableTreeCensus;

  /// Enable vertex & edge snapping in geometry editor.
  final bool enableSnapping;

  const ProjectCapabilities({
    this.enablePlantationHierarchy = false,
    this.enableInfrastructurePresets = false,
    this.enableTreeCensus = false,
    this.enableSnapping = true,
  });

  /// Default capabilities for a standard GIS project.
  factory ProjectCapabilities.general() {
    return const ProjectCapabilities(
      enablePlantationHierarchy: false,
      enableInfrastructurePresets: false,
      enableTreeCensus: false,
      enableSnapping: true,
    );
  }

  /// Full plantation capabilities for oil palm, rubber, etc.
  factory ProjectCapabilities.plantation({PlantationCropType? cropType}) {
    return const ProjectCapabilities(
      enablePlantationHierarchy: true,
      enableInfrastructurePresets: true,
      enableTreeCensus: true,
      enableSnapping: true,
    );
  }

  /// Whether any plantation-specific features are active.
  bool get isPlantation => enablePlantationHierarchy;
}

/// Serializable project template that stores domain configuration
/// inside [Project.metadataJson].
///
/// This is the structured representation of a project's domain
/// configuration. It is serialized to JSON and stored in the
/// existing `metadata_json` column of the `projects` table,
/// requiring zero schema changes.
class ProjectConfiguration {
  /// The high-level domain classification.
  final ProjectDomain domain;

  /// The plantation crop type (only relevant when domain == plantation).
  final PlantationCropType? cropType;

  /// Optional arbitrary configuration key-value pairs.
  final Map<String, dynamic> config;

  const ProjectConfiguration({
    this.domain = ProjectDomain.general,
    this.cropType,
    this.config = const {},
  });

  /// Creates a general project configuration.
  factory ProjectConfiguration.general() {
    return const ProjectConfiguration(domain: ProjectDomain.general);
  }

  /// Creates a plantation project configuration with a specific crop type.
  factory ProjectConfiguration.plantation({
    PlantationCropType cropType = PlantationCropType.oilPalm,
    Map<String, dynamic>? config,
  }) {
    return ProjectConfiguration(
      domain: ProjectDomain.plantation,
      cropType: cropType,
      config: config ?? const {},
    );
  }

  /// Derives [ProjectCapabilities] from this configuration.
  ProjectCapabilities toCapabilities() {
    switch (domain) {
      case ProjectDomain.plantation:
        return ProjectCapabilities.plantation(cropType: cropType);
      case ProjectDomain.general:
        return ProjectCapabilities.general();
    }
  }

  /// Serializes to a JSON string for storage in `Project.metadataJson`.
  String toJsonString() {
    return jsonEncode(toMap());
  }

  /// Serializes to a Map.
  Map<String, dynamic> toMap() {
    return {
      'domain': domain.name,
      if (cropType != null) 'crop_type': cropType!.name,
      if (config.isNotEmpty) 'config': config,
    };
  }

  /// Deserializes from a Map.
  factory ProjectConfiguration.fromMap(Map<String, dynamic> map) {
    final domainStr = map['domain'] as String?;
    final cropStr = map['crop_type'] as String?;

    return ProjectConfiguration(
      domain: ProjectDomain.values.firstWhere(
        (e) => e.name == domainStr,
        orElse: () => ProjectDomain.general,
      ),
      cropType: cropStr != null
          ? PlantationCropType.values.firstWhere(
              (e) => e.name == cropStr,
              orElse: () => PlantationCropType.other,
            )
          : null,
      config: map['config'] != null
          ? Map<String, dynamic>.from(map['config'] as Map)
          : const {},
    );
  }

  /// Deserializes from a JSON string (as stored in `metadata_json`).
  ///
  /// Returns [ProjectConfiguration.general()] if the JSON is null, empty,
  /// or does not contain a valid 'domain' key.
  factory ProjectConfiguration.fromJsonString(String? jsonString) {
    if (jsonString == null || jsonString.trim().isEmpty) {
      return ProjectConfiguration.general();
    }
    try {
      final map = jsonDecode(jsonString);
      if (map is Map<String, dynamic>) {
        return ProjectConfiguration.fromMap(map);
      }
      return ProjectConfiguration.general();
    } catch (_) {
      return ProjectConfiguration.general();
    }
  }

  @override
  String toString() =>
      'ProjectConfiguration(domain: ${domain.name}, cropType: ${cropType?.name})';
}
