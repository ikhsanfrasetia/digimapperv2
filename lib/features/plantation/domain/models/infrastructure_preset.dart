import 'package:flutter/material.dart';
import '../../../gis/domain/models/gis_feature.dart';

/// Supported plantation infrastructure classifications.
enum InfrastructureType {
  roadMain(
    id: 'road_main',
    label: 'Jalan Utama',
    description: 'Akses jalan poros utama kebun untuk transportasi berat dan logistik',
    geometryType: GisGeometryType.lineString,
    icon: Icons.alt_route,
    colorValue: 0xFFE65100, // Deep Orange
    strokeWidth: 4.5,
  ),
  roadCollection(
    id: 'road_collection',
    label: 'Jalan Koleksi',
    description: 'Jalan antar blok / afdeling untuk pengumpulan hasil panen',
    geometryType: GisGeometryType.lineString,
    icon: Icons.route,
    colorValue: 0xFFFF9800, // Orange
    strokeWidth: 3.0,
  ),
  bridge(
    id: 'bridge',
    label: 'Jembatan',
    description: 'Konstruksi penyeberangan sungai / parit primer antar divisi',
    geometryType: GisGeometryType.point,
    icon: Icons.straighten,
    colorValue: 0xFF607D8B, // Blue Grey
    strokeWidth: 2.5,
  ),
  culvert(
    id: 'culvert',
    label: 'Gorong-gorong',
    description: 'Saluran air bawah jalan penghubung aliran parit',
    geometryType: GisGeometryType.point,
    icon: Icons.radio_button_checked,
    colorValue: 0xFF795548, // Brown
    strokeWidth: 2.0,
  ),
  drainPrimary(
    id: 'drain_primary',
    label: 'Parit Primer',
    description: 'Saluran drainase utama outlet pembuangan air kebun',
    geometryType: GisGeometryType.lineString,
    icon: Icons.water,
    colorValue: 0xFF00BCD4, // Cyan
    strokeWidth: 3.5,
  ),
  drainSecondary(
    id: 'drain_secondary',
    label: 'Parit Sekunder',
    description: 'Saluran drainase cabang di dalam blok kebun',
    geometryType: GisGeometryType.lineString,
    icon: Icons.water_drop,
    colorValue: 0xFF4DD0E1, // Light Cyan
    strokeWidth: 2.5,
  ),
  tpb(
    id: 'tpb',
    label: 'TPB',
    description: 'Tempat Pengumpulan Buah / Pos Hasil Panen TBS',
    geometryType: GisGeometryType.point,
    icon: Icons.inventory_2,
    colorValue: 0xFFFFC107, // Amber
    strokeWidth: 2.0,
  );

  final String id;
  final String label;
  final String description;
  final GisGeometryType geometryType;
  final IconData icon;
  final int colorValue;
  final double strokeWidth;

  const InfrastructureType({
    required this.id,
    required this.label,
    required this.description,
    required this.geometryType,
    required this.icon,
    required this.colorValue,
    required this.strokeWidth,
  });

  Color get color => Color(colorValue);

  static InfrastructureType? fromId(String? id) {
    if (id == null) return null;
    return InfrastructureType.values.firstWhere(
      (e) => e.id == id || e.name == id,
      orElse: () => InfrastructureType.roadMain,
    );
  }
}

/// Data types supported for preset field definitions.
enum PresetFieldType {
  text,
  integer,
  decimal,
  boolean,
  dropdown,
  date,
}

/// Metadata definition for an attribute field inside an infrastructure preset.
class PresetFieldDefinition {
  final String key;
  final String label;
  final PresetFieldType type;
  final dynamic defaultValue;
  final List<String>? dropdownOptions;
  final bool isRequired;
  final String? unit;
  final String? hint;

  const PresetFieldDefinition({
    required this.key,
    required this.label,
    required this.type,
    this.defaultValue,
    this.dropdownOptions,
    this.isRequired = false,
    this.unit,
    this.hint,
  });
}

/// Complete preset specification combining category metadata with attribute schema.
class InfrastructurePreset {
  final InfrastructureType type;
  final List<PresetFieldDefinition> fields;

  const InfrastructurePreset({
    required this.type,
    required this.fields,
  });

  String get id => type.id;
  String get label => type.label;
  String get description => type.description;
  GisGeometryType get geometryType => type.geometryType;
  IconData get icon => type.icon;
  Color get color => type.color;
  int get colorValue => type.colorValue;
  double get strokeWidth => type.strokeWidth;
  bool get isLine => geometryType == GisGeometryType.lineString;
  bool get isPoint => geometryType == GisGeometryType.point;
}

/// Canonical metadata constants for plantation infrastructure tagging.
class PlantationInfrastructureKeys {
  static const String featureCategoryKey = 'feature_category';
  static const String featureCategoryValue = 'plantation_infrastructure';
  static const String infrastructureTypeKey = 'infrastructure_type';

  // Common attribute keys
  static const String code = 'code';
  static const String name = 'name';
  static const String condition = 'condition';
  static const String status = 'status';
  static const String width = 'width_m';
  static const String depth = 'depth_m';
  static const String length = 'length_m';
  static const String surface = 'surface';
  static const String material = 'material';
  static const String diameter = 'diameter_cm';
  static const String culvertType = 'culvert_type';
  static const String capacity = 'capacity_tbs';
  static const String platformType = 'platform_type';
}

/// Centralized catalog containing all standard plantation infrastructure presets.
class PlantationInfrastructureCatalog {
  static const List<InfrastructurePreset> presets = [
    // 1. ROAD MAIN
    InfrastructurePreset(
      type: InfrastructureType.roadMain,
      fields: [
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.code,
          label: 'Kode Jalan *',
          type: PresetFieldType.text,
          isRequired: true,
          hint: 'Contoh: MR-01',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.name,
          label: 'Nama Ruas Jalan',
          type: PresetFieldType.text,
          hint: 'Contoh: Main Road Divisi Utara',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.surface,
          label: 'Jenis Permukaan *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Kerikil / Batu Pecah',
          dropdownOptions: [
            'Aspal / Hotmix',
            'Kerikil / Batu Pecah',
            'Tanah Keras / Laterit',
            'Tanah Alami / Gambut',
          ],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.width,
          label: 'Lebar Jalan (meter) *',
          type: PresetFieldType.decimal,
          isRequired: true,
          defaultValue: 6.0,
          unit: 'm',
          hint: '6.0',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.condition,
          label: 'Kondisi Fisik *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Baik',
          dropdownOptions: ['Baik', 'Sedang / Bergelombang', 'Rusak / Berlubang', 'Kritis / Tidak Dapat Dilalui'],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.status,
          label: 'Status Operasional',
          type: PresetFieldType.dropdown,
          defaultValue: 'Aktif',
          dropdownOptions: ['Aktif', 'Dalam Perawatan', 'Ditutup / Rusak'],
        ),
      ],
    ),

    // 2. ROAD COLLECTION
    InfrastructurePreset(
      type: InfrastructureType.roadCollection,
      fields: [
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.code,
          label: 'Kode Jalan Koleksi *',
          type: PresetFieldType.text,
          isRequired: true,
          hint: 'Contoh: CR-08',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.name,
          label: 'Nama Jalan Koleksi',
          type: PresetFieldType.text,
          hint: 'Contoh: Jalan Koleksi Blok B',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.surface,
          label: 'Jenis Permukaan *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Tanah Keras / Laterit',
          dropdownOptions: [
            'Kerikil / Batu Pecah',
            'Tanah Keras / Laterit',
            'Tanah Alami / Gambut',
          ],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.width,
          label: 'Lebar Jalan (meter) *',
          type: PresetFieldType.decimal,
          isRequired: true,
          defaultValue: 4.0,
          unit: 'm',
          hint: '4.0',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.condition,
          label: 'Kondisi Fisik *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Baik',
          dropdownOptions: ['Baik', 'Sedang / Bergelombang', 'Rusak / Berlubang', 'Kritis / Tidak Dapat Dilalui'],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.status,
          label: 'Status Operasional',
          type: PresetFieldType.dropdown,
          defaultValue: 'Aktif',
          dropdownOptions: ['Aktif', 'Dalam Perawatan', 'Ditutup'],
        ),
      ],
    ),

    // 3. BRIDGE
    InfrastructurePreset(
      type: InfrastructureType.bridge,
      fields: [
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.code,
          label: 'Kode Jembatan *',
          type: PresetFieldType.text,
          isRequired: true,
          hint: 'Contoh: JMB-03',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.name,
          label: 'Nama Jembatan',
          type: PresetFieldType.text,
          hint: 'Contoh: Jembatan Sei Merah',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.material,
          label: 'Material Konstruksi *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Beton Bertulang',
          dropdownOptions: ['Beton Bertulang', 'Gelagar Baja', 'Kayu Bulat / Ulin', 'Komposit'],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.length,
          label: 'Bentang Panjang (meter)',
          type: PresetFieldType.decimal,
          defaultValue: 8.0,
          unit: 'm',
          hint: '8.0',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.condition,
          label: 'Kondisi Jembatan *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Baik / Kuat',
          dropdownOptions: ['Baik / Kuat', 'Kerusakan Ringan', 'Kritis / Perlu Rehabilitasi'],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.status,
          label: 'Status Jembatan',
          type: PresetFieldType.dropdown,
          defaultValue: 'Dapat Dilalui Truk',
          dropdownOptions: ['Dapat Dilalui Truk', 'Khusus Traktor / Motor', 'Ditutup / Rusak'],
        ),
      ],
    ),

    // 4. CULVERT
    InfrastructurePreset(
      type: InfrastructureType.culvert,
      fields: [
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.code,
          label: 'Kode Gorong-gorong *',
          type: PresetFieldType.text,
          isRequired: true,
          hint: 'Contoh: GRG-12',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.culvertType,
          label: 'Tipe Gorong-gorong *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Pipa Beton (RCP)',
          dropdownOptions: ['Pipa Beton (RCP)', 'Box Culvert', 'Baja Bergelombang (Armco)', 'Pipa PVC / HDPE'],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.diameter,
          label: 'Diameter (cm) *',
          type: PresetFieldType.integer,
          isRequired: true,
          defaultValue: 80,
          unit: 'cm',
          hint: '80',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.condition,
          label: 'Kondisi Aliran *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Lancar / Bersih',
          dropdownOptions: ['Lancar / Bersih', 'Tersumbat Sebagian (< 50%)', 'Tersumbat Total / Rusak'],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.status,
          label: 'Status Fisik',
          type: PresetFieldType.dropdown,
          defaultValue: 'Baik',
          dropdownOptions: ['Baik', 'Amblas / Retak', 'Perlu Pembersihan'],
        ),
      ],
    ),

    // 5. DRAIN PRIMARY
    InfrastructurePreset(
      type: InfrastructureType.drainPrimary,
      fields: [
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.code,
          label: 'Kode Parit Primer *',
          type: PresetFieldType.text,
          isRequired: true,
          hint: 'Contoh: DP-01',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.name,
          label: 'Nama Parit / Outlet',
          type: PresetFieldType.text,
          hint: 'Contoh: Parit Outlet Utama Blok A',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.width,
          label: 'Lebar Atas Parit (meter) *',
          type: PresetFieldType.decimal,
          isRequired: true,
          defaultValue: 3.5,
          unit: 'm',
          hint: '3.5',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.depth,
          label: 'Kedalaman Parit (meter) *',
          type: PresetFieldType.decimal,
          isRequired: true,
          defaultValue: 2.0,
          unit: 'm',
          hint: '2.0',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.condition,
          label: 'Kondisi Aliran Air *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Mengalir Lancar',
          dropdownOptions: ['Mengalir Lancar', 'Mengalir Lambat / Gulma', 'Dangkal / Pendangkalan', 'Banjir / Meluap'],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.status,
          label: 'Status Perawatan',
          type: PresetFieldType.dropdown,
          defaultValue: 'Normal',
          dropdownOptions: ['Normal', 'Perlu Cuci Parit', 'Tebing Runtuh / Kritis'],
        ),
      ],
    ),

    // 6. DRAIN SECONDARY
    InfrastructurePreset(
      type: InfrastructureType.drainSecondary,
      fields: [
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.code,
          label: 'Kode Parit Sekunder *',
          type: PresetFieldType.text,
          isRequired: true,
          hint: 'Contoh: DS-14',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.name,
          label: 'Nama Parit Sekunder',
          type: PresetFieldType.text,
          hint: 'Contoh: Parit Antar Blok 14-15',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.width,
          label: 'Lebar Atas Parit (meter) *',
          type: PresetFieldType.decimal,
          isRequired: true,
          defaultValue: 2.0,
          unit: 'm',
          hint: '2.0',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.depth,
          label: 'Kedalaman Parit (meter) *',
          type: PresetFieldType.decimal,
          isRequired: true,
          defaultValue: 1.2,
          unit: 'm',
          hint: '1.2',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.condition,
          label: 'Kondisi Parit *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Bersih',
          dropdownOptions: ['Bersih', 'Bersemak / Gulma', 'Dangkal / Tersumbat'],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.status,
          label: 'Status Perawatan',
          type: PresetFieldType.dropdown,
          defaultValue: 'Normal',
          dropdownOptions: ['Normal', 'Perlu Cuci Parit'],
        ),
      ],
    ),

    // 7. TPB (TEMPAT PENGUMPULAN BUAH)
    InfrastructurePreset(
      type: InfrastructureType.tpb,
      fields: [
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.code,
          label: 'Nomor TPB *',
          type: PresetFieldType.text,
          isRequired: true,
          hint: 'Contoh: TPB-08',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.name,
          label: 'Nama / Keterangan TPB',
          type: PresetFieldType.text,
          hint: 'Contoh: TPB Titik Muat Blok B2',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.capacity,
          label: 'Kapasitas Tampung (Janjang TBS) *',
          type: PresetFieldType.integer,
          isRequired: true,
          defaultValue: 500,
          unit: 'Janjang',
          hint: '500',
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.platformType,
          label: 'Jenis Landasan TPB *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Lantai Beton Panggung',
          dropdownOptions: ['Lantai Beton Panggung', 'Gelondong Kayu', 'Tanah Diratakan'],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.condition,
          label: 'Kondisi TPB *',
          type: PresetFieldType.dropdown,
          isRequired: true,
          defaultValue: 'Baik / Bersih',
          dropdownOptions: ['Baik / Bersih', 'Lantai Rusak', 'Papan Nama Hilang', 'Perlu Perbaikan Total'],
        ),
        PresetFieldDefinition(
          key: PlantationInfrastructureKeys.status,
          label: 'Status Penggunaan',
          type: PresetFieldType.dropdown,
          defaultValue: 'Aktif Digunakan',
          dropdownOptions: ['Aktif Digunakan', 'Nonaktif / Relokasi'],
        ),
      ],
    ),
  ];

  /// Finds an [InfrastructurePreset] by its [InfrastructureType].
  static InfrastructurePreset getPreset(InfrastructureType type) {
    return presets.firstWhere((p) => p.type == type);
  }

  /// Finds an [InfrastructurePreset] by its type string id (e.g. 'road_main').
  static InfrastructurePreset? getPresetById(String? id) {
    if (id == null) return null;
    try {
      return presets.firstWhere((p) => p.id == id || p.type.name == id);
    } catch (_) {
      return null;
    }
  }

  /// Checks if a custom attributes map represents a plantation infrastructure feature.
  static bool isPlantationInfrastructure(Map<String, dynamic> attributes) {
    return attributes[PlantationInfrastructureKeys.featureCategoryKey] ==
        PlantationInfrastructureKeys.featureCategoryValue;
  }

  /// Gets the [InfrastructureType] from a feature's custom attributes map.
  static InfrastructureType? getTypeFromAttributes(Map<String, dynamic> attributes) {
    final rawType = attributes[PlantationInfrastructureKeys.infrastructureTypeKey]?.toString();
    return InfrastructureType.fromId(rawType);
  }

  /// Injects standard infrastructure tags into an attributes map.
  static Map<String, dynamic> buildTaggedAttributes({
    required InfrastructureType type,
    required Map<String, dynamic> fieldValues,
  }) {
    return {
      PlantationInfrastructureKeys.featureCategoryKey:
          PlantationInfrastructureKeys.featureCategoryValue,
      PlantationInfrastructureKeys.infrastructureTypeKey: type.id,
      ...fieldValues,
    };
  }
}
