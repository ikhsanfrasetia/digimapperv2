import 'dart:convert';

/// Domain model for a Plantation Block.
///
/// A Block is the leaf-level hierarchical entity in the Plantation domain.
/// It belongs to an [Afdeling] and references a polygon geometry
/// in the existing `areas` table via [areaFeatureId].
///
/// Hierarchy: Project → Estate → Afdeling → Block
///
/// A Block is the primary spatial unit in plantation management. It represents
/// a contiguous planting area with uniform crop type, planting year, and
/// stand-per-hectare (SPH) targets.
class Block {
  /// Unique identifier (UUID string).
  final String id;

  /// The afdeling that owns this block.
  final String afdelingId;

  /// Denormalized project ID for efficient project-scoped queries.
  final String projectId;

  /// Short alphanumeric code for the block (e.g., "B-01", "AA-12").
  final String code;

  /// Year the block was planted (null for unplanted / nursery blocks).
  final int? plantingYear;

  /// The crop type planted in this block (e.g., "oilPalm", "rubber").
  final String? cropType;

  /// FK to the existing `areas` table for polygon geometry.
  ///
  /// When set, the block's boundary is rendered using the linked
  /// [PolygonFeature] row. This reuses the existing geometry engine
  /// without creating a separate geometry table.
  final int? areaFeatureId;

  /// Calculated area in hectares.
  final double? areaHa;

  /// Target Stand Per Hectare (trees per hectare).
  final int? sphTarget;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Last modification timestamp.
  final DateTime updatedAt;

  /// Dynamic attributes stored as JSON (e.g., soil type, topology).
  final String? attributesJson;

  const Block({
    required this.id,
    required this.afdelingId,
    required this.projectId,
    required this.code,
    this.plantingYear,
    this.cropType,
    this.areaFeatureId,
    this.areaHa,
    this.sphTarget,
    required this.createdAt,
    required this.updatedAt,
    this.attributesJson,
  });

  /// Parses dynamic attributes JSON into a Map.
  Map<String, dynamic> get parsedAttributes {
    if (attributesJson == null || attributesJson!.trim().isEmpty) {
      return {};
    }
    try {
      final decoded = jsonDecode(attributesJson!);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return {};
    } catch (_) {
      return {};
    }
  }

  /// Converts this Block to a database-compatible Map.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'afdeling_id': afdelingId,
      'project_id': projectId,
      'code': code,
      'planting_year': plantingYear,
      'crop_type': cropType,
      'area_feature_id': areaFeatureId,
      'area_ha': areaHa,
      'sph_target': sphTarget,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'attributes_json': attributesJson,
    };
  }

  /// Creates a Block from a database row Map.
  factory Block.fromMap(Map<String, dynamic> map) {
    return Block(
      id: map['id'] as String,
      afdelingId: map['afdeling_id'] as String,
      projectId: map['project_id'] as String,
      code: map['code'] as String,
      plantingYear: map['planting_year'] as int?,
      cropType: map['crop_type'] as String?,
      areaFeatureId: map['area_feature_id'] as int?,
      areaHa: (map['area_ha'] as num?)?.toDouble(),
      sphTarget: map['sph_target'] as int?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      attributesJson: map['attributes_json'] as String?,
    );
  }

  /// Creates a copy of this Block with the specified fields replaced.
  Block copyWith({
    String? id,
    String? afdelingId,
    String? projectId,
    String? code,
    int? plantingYear,
    String? cropType,
    int? areaFeatureId,
    double? areaHa,
    int? sphTarget,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? attributesJson,
  }) {
    return Block(
      id: id ?? this.id,
      afdelingId: afdelingId ?? this.afdelingId,
      projectId: projectId ?? this.projectId,
      code: code ?? this.code,
      plantingYear: plantingYear ?? this.plantingYear,
      cropType: cropType ?? this.cropType,
      areaFeatureId: areaFeatureId ?? this.areaFeatureId,
      areaHa: areaHa ?? this.areaHa,
      sphTarget: sphTarget ?? this.sphTarget,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      attributesJson: attributesJson ?? this.attributesJson,
    );
  }

  @override
  String toString() =>
      'Block(id: $id, code: $code, plantingYear: $plantingYear, areaHa: $areaHa)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Block &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}
