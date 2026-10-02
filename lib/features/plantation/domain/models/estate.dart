/// Domain model for a Plantation Estate.
///
/// An Estate is the top-level hierarchical entity in the Plantation domain.
/// It belongs to a [Project] and contains one or more [Afdeling]s.
///
/// Hierarchy: Project → Estate → Afdeling → Block
class Estate {
  /// Unique identifier (UUID string).
  final String id;

  /// The project that owns this estate.
  final String projectId;

  /// Short alphanumeric code for the estate (e.g., "EST-01").
  final String code;

  /// Human-readable name of the estate (e.g., "Kebun Sei Mangkei").
  final String name;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Last modification timestamp.
  final DateTime updatedAt;

  /// Optional arbitrary metadata stored as JSON string.
  final String? metadataJson;

  const Estate({
    required this.id,
    required this.projectId,
    required this.code,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.metadataJson,
  });

  /// Converts this Estate to a database-compatible Map.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'project_id': projectId,
      'code': code,
      'name': name,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'metadata_json': metadataJson,
    };
  }

  /// Creates an Estate from a database row Map.
  factory Estate.fromMap(Map<String, dynamic> map) {
    return Estate(
      id: map['id'] as String,
      projectId: map['project_id'] as String,
      code: map['code'] as String,
      name: map['name'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      metadataJson: map['metadata_json'] as String?,
    );
  }

  /// Creates a copy of this Estate with the specified fields replaced.
  Estate copyWith({
    String? id,
    String? projectId,
    String? code,
    String? name,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? metadataJson,
  }) {
    return Estate(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      code: code ?? this.code,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      metadataJson: metadataJson ?? this.metadataJson,
    );
  }

  @override
  String toString() => 'Estate(id: $id, code: $code, name: $name)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Estate &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}
