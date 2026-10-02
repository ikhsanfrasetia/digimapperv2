import 'dart:convert';
import 'dart:typed_data';

/// Binary generator for dBASE III / IV (.dbf) attribute tables.
class DbfWriter {
  /// Builds a binary DBF file buffer from a list of records.
  static Uint8List write(List<Map<String, dynamic>> records, {Encoding encoding = utf8}) {
    // 1. Discover and sanitize fields from all records
    final fieldMap = <String, ({String sanitizedName, String type, int length, int decimals})>{};
    final usedSanitizedNames = <String>{};

    for (final rec in records) {
      for (final entry in rec.entries) {
        final rawKey = entry.key;
        if (!fieldMap.containsKey(rawKey)) {
          final sanitized = _sanitizeFieldName(rawKey, usedSanitizedNames);
          usedSanitizedNames.add(sanitized);

          final val = entry.value;
          final typeInfo = _inferType(val);
          fieldMap[rawKey] = (
            sanitizedName: sanitized,
            type: typeInfo.type,
            length: typeInfo.length,
            decimals: typeInfo.decimals,
          );
        } else {
          // Adjust length if needed
          final current = fieldMap[rawKey]!;
          final val = entry.value;
          final typeInfo = _inferType(val);
          if (typeInfo.length > current.length && current.type == 'C') {
            final newLen = typeInfo.length.clamp(1, 254);
            fieldMap[rawKey] = (
              sanitizedName: current.sanitizedName,
              type: current.type,
              length: newLen,
              decimals: current.decimals,
            );
          }
        }
      }
    }

    // Default 'NAME' field if no records or no fields
    if (fieldMap.isEmpty) {
      fieldMap['name'] = (
        sanitizedName: 'NAME',
        type: 'C',
        length: 50,
        decimals: 0,
      );
    }

    final fields = fieldMap.values.toList();
    final headerLength = 32 + (fields.length * 32) + 1; // +1 for 0x0D terminator
    final recordLength = 1 + fields.fold<int>(0, (sum, f) => sum + f.length); // +1 for 0x20 delete flag
    final totalSize = headerLength + (records.length * recordLength) + 1; // +1 for 0x1A EOF

    final buffer = Uint8List(totalSize);
    final byteData = ByteData.sublistView(buffer);

    final now = DateTime.now();

    // ── 1. MAIN HEADER (32 Bytes) ──────────────────────────────────
    buffer[0] = 0x03; // dBASE III without memo
    buffer[1] = (now.year - 1900) & 0xFF; // YY
    buffer[2] = now.month & 0xFF; // MM
    buffer[3] = now.day & 0xFF; // DD

    byteData.setUint32(4, records.length, Endian.little);
    byteData.setUint16(8, headerLength, Endian.little);
    byteData.setUint16(10, recordLength, Endian.little);

    // ── 2. FIELD DESCRIPTORS (32 Bytes each) ───────────────────────
    int offset = 32;
    for (final f in fields) {
      final nameBytes = encoding.encode(f.sanitizedName);
      for (int i = 0; i < 11; i++) {
        buffer[offset + i] = i < nameBytes.length ? nameBytes[i] : 0x00;
      }
      buffer[offset + 11] = f.type.codeUnitAt(0); // Type
      buffer[offset + 16] = f.length & 0xFF; // Length
      buffer[offset + 17] = f.decimals & 0xFF; // Decimals
      offset += 32;
    }

    buffer[offset] = 0x0D; // Header terminator
    offset++;

    // ── 3. DATA RECORDS ────────────────────────────────────────────
    final keys = fieldMap.keys.toList();
    for (final rec in records) {
      buffer[offset] = 0x20; // Active (non-deleted) record
      offset++;

      for (int i = 0; i < fields.length; i++) {
        final key = keys[i];
        final f = fields[i];
        final val = rec[key];

        final strValue = _formatValue(val, f.type, f.length, f.decimals);
        final valBytes = encoding.encode(strValue);

        for (int b = 0; b < f.length; b++) {
          buffer[offset + b] = b < valBytes.length ? valBytes[b] : 0x20; // Space padded
        }
        offset += f.length;
      }
    }

    buffer[offset] = 0x1A; // End-of-file marker

    return buffer;
  }

  static String _sanitizeFieldName(String rawName, Set<String> existing) {
    String clean = rawName
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9_]'), '_')
        .trim();

    if (clean.isEmpty || RegExp(r'^[0-9]').hasMatch(clean)) {
      clean = 'F_$clean';
    }

    if (clean.length > 10) {
      clean = clean.substring(0, 10);
    }

    String candidate = clean;
    int suffix = 1;
    while (existing.contains(candidate)) {
      final s = suffix.toString();
      final prefixLen = (10 - s.length).clamp(1, 9);
      candidate = '${clean.substring(0, prefixLen)}$s';
      suffix++;
    }

    return candidate;
  }

  static ({String type, int length, int decimals}) _inferType(dynamic val) {
    if (val is int) {
      return (type: 'N', length: 11, decimals: 0);
    } else if (val is double) {
      return (type: 'F', length: 18, decimals: 6);
    } else if (val is bool) {
      return (type: 'L', length: 1, decimals: 0);
    } else if (val is DateTime) {
      return (type: 'D', length: 8, decimals: 0);
    } else {
      final str = val?.toString() ?? '';
      return (type: 'C', length: (str.length + 10).clamp(20, 254), decimals: 0);
    }
  }

  static String _formatValue(dynamic val, String type, int length, int decimals) {
    if (val == null) return '';

    switch (type) {
      case 'N':
        if (val is num) {
          return val.toInt().toString().padLeft(length);
        }
        return val.toString().padLeft(length);
      case 'F':
        if (val is num) {
          return val.toDouble().toStringAsFixed(decimals).padLeft(length);
        }
        return val.toString().padLeft(length);
      case 'L':
        if (val is bool) return val ? 'T' : 'F';
        return 'F';
      case 'D':
        if (val is DateTime) {
          final y = val.year.toString().padLeft(4, '0');
          final m = val.month.toString().padLeft(2, '0');
          final d = val.day.toString().padLeft(2, '0');
          return '$y$m$d';
        }
        return val.toString().replaceAll(RegExp(r'[^0-9]'), '').padRight(8).substring(0, 8);
      case 'C':
      default:
        final s = val.toString();
        return s.length > length ? s.substring(0, length) : s;
    }
  }
}
