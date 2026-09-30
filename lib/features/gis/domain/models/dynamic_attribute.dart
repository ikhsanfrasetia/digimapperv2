import 'package:intl/intl.dart';

/// Supported types for dynamic feature attributes.
enum AttributeType {
  text,
  integer,
  decimal,
  boolean,
  date;

  String get displayName {
    switch (this) {
      case AttributeType.text:
        return 'Teks';
      case AttributeType.integer:
        return 'Bilangan Bulat';
      case AttributeType.decimal:
        return 'Desimal / Angka';
      case AttributeType.boolean:
        return 'Boolean (Ya / Tidak)';
      case AttributeType.date:
        return 'Tanggal (YYYY-MM-DD)';
    }
  }
}

/// Representation of a single dynamic key-value attribute.
class DynamicAttribute {
  final String key;
  final AttributeType type;
  final dynamic value;

  const DynamicAttribute({
    required this.key,
    required this.type,
    required this.value,
  });

  String get formattedValue => DynamicAttributeValidator.formatValue(value, type);

  DynamicAttribute copyWith({
    String? key,
    AttributeType? type,
    dynamic value,
  }) {
    return DynamicAttribute(
      key: key ?? this.key,
      type: type ?? this.type,
      value: value ?? this.value,
    );
  }
}

/// Validation rules and parsing utilities for dynamic attributes.
class DynamicAttributeValidator {
  /// System reserved keys that are read-only and cannot be overridden by user dynamic attributes.
  static const Set<String> reservedKeys = {
    'id',
    'project_id',
    'name',
    'category',
    'description',
    'created_at',
    'updated_at',
    'latitude',
    'longitude',
    'altitude',
    'accuracy',
    'length_meters',
    'area_m2',
    'area_sqm',
    'area_ha',
    'perimeter_m',
    'vertex_count',
    'photo_count',
    'heading',
    'speed',
  };

  /// Validates an attribute key.
  /// Returns null if valid, or a descriptive error message string.
  static String? validateKey(
    String rawKey, {
    Iterable<String>? existingKeys,
    String? originalKey,
  }) {
    final trimmed = rawKey.trim();
    if (trimmed.isEmpty) {
      return 'Nama atribut tidak boleh kosong';
    }

    final lower = trimmed.toLowerCase();
    if (reservedKeys.contains(lower)) {
      return 'Nama "$trimmed" adalah atribut sistem dan bersifat read-only';
    }

    // Must be valid identifier (alphanumeric, underscores, hyphens, spaces allowed)
    final validNameRegex = RegExp(r'^[a-zA-Z0-9_\-\s]+$');
    if (!validNameRegex.hasMatch(trimmed)) {
      return 'Nama atribut hanya boleh berisi huruf, angka, spasi, _, atau -';
    }

    // Check duplicate key
    if (existingKeys != null) {
      final isDuplicate = existingKeys.any(
        (k) => k.trim().toLowerCase() == lower && (originalKey == null || k.trim().toLowerCase() != originalKey.trim().toLowerCase()),
      );
      if (isDuplicate) {
        return 'Atribut dengan nama "$trimmed" sudah ada';
      }
    }

    return null;
  }

  /// Parses raw string input into a typed object based on [AttributeType].
  /// Returns null if value is invalid for the specified type.
  static dynamic parseValue(String rawInput, AttributeType type) {
    final trimmed = rawInput.trim();
    switch (type) {
      case AttributeType.text:
        return trimmed;

      case AttributeType.integer:
        return int.tryParse(trimmed);

      case AttributeType.decimal:
        return double.tryParse(trimmed);

      case AttributeType.boolean:
        final lower = trimmed.toLowerCase();
        if (lower == 'true' || lower == 'ya' || lower == '1' || lower == 'yes') {
          return true;
        }
        if (lower == 'false' || lower == 'tidak' || lower == '0' || lower == 'no') {
          return false;
        }
        return null;

      case AttributeType.date:
        if (trimmed.isEmpty) return null;
        try {
          final dt = DateTime.tryParse(trimmed);
          if (dt != null) {
            return DateFormat('yyyy-MM-dd').format(dt);
          }
        } catch (_) {}
        return null;
    }
  }

  /// Validates a raw string value against an [AttributeType].
  /// Returns null if valid, or a descriptive error message.
  static String? validateValue(String rawInput, AttributeType type) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      return 'Nilai atribut tidak boleh kosong';
    }

    final parsed = parseValue(trimmed, type);
    if (parsed == null) {
      switch (type) {
        case AttributeType.integer:
          return 'Nilai harus berupa bilangan bulat valid (misal: 42)';
        case AttributeType.decimal:
          return 'Nilai harus berupa angka/desimal valid (misal: 12.5)';
        case AttributeType.boolean:
          return 'Nilai harus berupa Ya/Tidak atau True/False';
        case AttributeType.date:
          return 'Format tanggal harus YYYY-MM-DD (misal: 2026-09-29)';
        case AttributeType.text:
          return null;
      }
    }
    return null;
  }

  /// Infers the [AttributeType] from an existing raw value.
  static AttributeType inferType(dynamic value) {
    if (value is bool) return AttributeType.boolean;
    if (value is int) return AttributeType.integer;
    if (value is double) return AttributeType.decimal;
    if (value is num) return AttributeType.decimal;
    if (value is String) {
      final trimmed = value.trim();
      if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(trimmed) && DateTime.tryParse(trimmed) != null) {
        return AttributeType.date;
      }
      final lower = trimmed.toLowerCase();
      if (lower == 'true' || lower == 'false' || lower == 'ya' || lower == 'tidak') {
        return AttributeType.boolean;
      }
      if (int.tryParse(trimmed) != null) {
        return AttributeType.integer;
      }
      if (double.tryParse(trimmed) != null) {
        return AttributeType.decimal;
      }
    }
    return AttributeType.text;
  }

  /// Formats value for UI display.
  static String formatValue(dynamic value, [AttributeType? type]) {
    if (value == null) return '-';
    final resolvedType = type ?? inferType(value);

    switch (resolvedType) {
      case AttributeType.boolean:
        if (value is bool) return value ? 'Ya' : 'Tidak';
        final str = value.toString().toLowerCase();
        return (str == 'true' || str == 'ya' || str == '1') ? 'Ya' : 'Tidak';

      case AttributeType.date:
        if (value is DateTime) {
          return DateFormat('dd MMM yyyy').format(value);
        }
        final parsed = DateTime.tryParse(value.toString());
        if (parsed != null) {
          return DateFormat('dd MMM yyyy').format(parsed);
        }
        return value.toString();

      case AttributeType.integer:
      case AttributeType.decimal:
      case AttributeType.text:
        return value.toString();
    }
  }
}
