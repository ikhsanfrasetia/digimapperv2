enum ProjectStatus { active, archived, completed }

/// Conceptual Project entity representing a distinct field survey workspace.
class Project {
  static const String defaultProjectId = '00000000-0000-0000-0000-000000000001';
  static const String defaultProjectName = 'Proyek Default';

  final String id;
  final String name;
  final String? description;
  final String? locationDescription;
  final DateTime createdAt;
  final DateTime updatedAt;
  final ProjectStatus status;
  final double? lastCameraLat;
  final double? lastCameraLon;
  final double? lastCameraZoom;
  final String? metadataJson;

  const Project({
    required this.id,
    required this.name,
    this.description,
    this.locationDescription,
    required this.createdAt,
    required this.updatedAt,
    this.status = ProjectStatus.active,
    this.lastCameraLat,
    this.lastCameraLon,
    this.lastCameraZoom,
    this.metadataJson,
  });

  bool get isDefault => id == defaultProjectId;

  Project copyWith({
    String? id,
    String? name,
    String? description,
    String? locationDescription,
    DateTime? createdAt,
    DateTime? updatedAt,
    ProjectStatus? status,
    double? lastCameraLat,
    double? lastCameraLon,
    double? lastCameraZoom,
    String? metadataJson,
  }) {
    return Project(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      locationDescription: locationDescription ?? this.locationDescription,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      status: status ?? this.status,
      lastCameraLat: lastCameraLat ?? this.lastCameraLat,
      lastCameraLon: lastCameraLon ?? this.lastCameraLon,
      lastCameraZoom: lastCameraZoom ?? this.lastCameraZoom,
      metadataJson: metadataJson ?? this.metadataJson,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'location_description': locationDescription,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'status': status.name,
      'last_camera_lat': lastCameraLat,
      'last_camera_lon': lastCameraLon,
      'last_camera_zoom': lastCameraZoom,
      'metadata_json': metadataJson,
    };
  }

  factory Project.fromMap(Map<String, dynamic> map) {
    return Project(
      id: map['id'] as String,
      name: map['name'] as String,
      description: map['description'] as String?,
      locationDescription: map['location_description'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      status: ProjectStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => ProjectStatus.active,
      ),
      lastCameraLat: (map['last_camera_lat'] as num?)?.toDouble(),
      lastCameraLon: (map['last_camera_lon'] as num?)?.toDouble(),
      lastCameraZoom: (map['last_camera_zoom'] as num?)?.toDouble(),
      metadataJson: map['metadata_json'] as String?,
    );
  }

  factory Project.createDefault() {
    final now = DateTime.now();
    return Project(
      id: defaultProjectId,
      name: defaultProjectName,
      description: 'Proyek utama berisi data survei sebelum migrasi workspace.',
      locationDescription: 'Default Workspace',
      createdAt: now,
      updatedAt: now,
      status: ProjectStatus.active,
    );
  }
}
