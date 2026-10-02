/// Domain model for a Plantation Afdeling (Division).
///
/// An Afdeling is the mid-level hierarchical entity in the Plantation domain.
/// It belongs to an [Estate] and contains one or more [Block]s.
///
/// Hierarchy: Project → Estate → Afdeling → Block
class Afdeling {
  /// Unique identifier (UUID string).
  final String id;

  /// The estate that owns this afdeling.
  final String estateId;

  /// Denormalized project ID for efficient project-scoped queries.
  final String projectId;

  /// Short alphanumeric code for the afdeling (e.g., "AFD-I").
  final String code;

  /// Human-readable name of the afdeling (e.g., "Afdeling Utara").
  final String name;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Last modification timestamp.
  final DateTime updatedAt;

  const Afdeling({
    required this.id,
    required this.estateId,
    required this.projectId,
    required this.code,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Converts this Afdeling to a database-compatible Map.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'estate_id': estateId,
      'project_id': projectId,
      'code': code,
      'name': name,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  /// Creates an Afdeling from a database row Map.
  factory Afdeling.fromMap(Map<String, dynamic> map) {
    return Afdeling(
      id: map['id'] as String,
      estateId: map['estate_id'] as String,
      projectId: map['project_id'] as String,
      code: map['code'] as String,
      name: map['name'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  /// Creates a copy of this Afdeling with the specified fields replaced.
  Afdeling copyWith({
    String? id,
    String? estateId,
    String? projectId,
    String? code,
    String? name,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Afdeling(
      id: id ?? this.id,
      estateId: estateId ?? this.estateId,
      projectId: projectId ?? this.projectId,
      code: code ?? this.code,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  String toString() => 'Afdeling(id: $id, code: $code, name: $name)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Afdeling &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}
