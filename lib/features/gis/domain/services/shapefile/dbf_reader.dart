import 'dart:convert';
import 'dart:typed_data';

/// Represents a dBASE III / IV column field descriptor.
class DbfField {
  final String name;
  final String type; // 'C'=Character, 'N'=Numeric, 'F'=Float, 'L'=Logical, 'D'=Date, 'M'=Memo
  final int length;
  final int decimalCount;

  const DbfField({
    required this.name,
    required this.type,
    required this.length,
    required this.decimalCount,
  });

  @override
  String toString() => 'DbfField(name: $name, type: $type, len: $length, dec: $decimalCount)';
}

/// Binary parser for dBASE III / IV (.dbf) attribute tables.
class DbfReader {
  /// Parses raw DBF bytes into a list of attribute key-value records.
  static List<Map<String, dynamic>> parse(Uint8List bytes, {Encoding encoding = utf8}) {
    if (bytes.length < 32) {
      throw const FormatException('File DBF terlalu kecil atau rusak');
    }

    final byteData = ByteData.sublistView(bytes);

    // Byte 0: Version/Type (0x03 = dBASE III, 0x30 = Visual FoxPro, etc.)
    // Bytes 4-7: Number of records (Little-Endian 32-bit uint)
    final recordCount = byteData.getUint32(4, Endian.little);

    // Bytes 8-9: Header length in bytes (Little-Endian 16-bit uint)
    final headerLength = byteData.getUint16(8, Endian.little);

    // Bytes 10-11: Length of each record in bytes (Little-Endian 16-bit uint)
    final recordLength = byteData.getUint16(10, Endian.little);

    final fields = <DbfField>[];

    // Read 32-byte field descriptors starting at offset 32 until 0x0D terminator
    int offset = 32;
    while (offset < headerLength && bytes[offset] != 0x0D && offset + 32 <= bytes.length) {
      // 0-10: Field name (null-terminated or space-padded ASCII)
      final nameBytes = bytes.sublist(offset, offset + 11);
      final nullIdx = nameBytes.indexOf(0);
      final rawName = _decodeString(
        nullIdx != -1 ? nameBytes.sublist(0, nullIdx) : nameBytes,
        encoding,
      ).trim();

      // Byte 11: Field type
      final typeChar = String.fromCharCode(bytes[offset + 11]).toUpperCase();

      // Byte 16: Field length
      final fieldLen = bytes[offset + 16];

      // Byte 17: Decimal count
      final decCount = bytes[offset + 17];

      if (rawName.isNotEmpty) {
        fields.add(DbfField(
          name: rawName,
          type: typeChar,
          length: fieldLen,
          decimalCount: decCount,
        ));
      }

      offset += 32;
    }

    // Read record rows
    final records = <Map<String, dynamic>>[];
    int recordOffset = headerLength;

    for (int r = 0; r < recordCount && recordOffset + recordLength <= bytes.length; r++) {
      // Byte 0 of record is deletion flag (0x20 = valid/active, 0x2A = deleted)
      final isDeleted = bytes[recordOffset] == 0x2A;
      int fieldOffset = recordOffset + 1;

      final row = <String, dynamic>{};

      for (final field in fields) {
        if (fieldOffset + field.length <= bytes.length) {
          final rawFieldBytes = bytes.sublist(fieldOffset, fieldOffset + field.length);
          final strValue = _decodeString(rawFieldBytes, encoding).trim();

          dynamic parsedVal;
          if (strValue.isEmpty) {
            parsedVal = null;
          } else {
            switch (field.type) {
              case 'N': // Numeric (int or float)
                if (field.decimalCount > 0) {
                  parsedVal = double.tryParse(strValue);
                } else {
                  parsedVal = int.tryParse(strValue);
                }
                break;
              case 'F': // Float
                parsedVal = double.tryParse(strValue);
                break;
              case 'L': // Logical / Boolean (T/t/Y/y = true, F/f/N/n = false)
                final upper = strValue.toUpperCase();
                if (upper == 'T' || upper == 'Y') {
                  parsedVal = true;
                } else if (upper == 'F' || upper == 'N') {
                  parsedVal = false;
                } else {
                  parsedVal = null;
                }
                break;
              case 'D': // Date (YYYYMMDD)
                if (strValue.length == 8) {
                  final y = int.tryParse(strValue.substring(0, 4));
                  final m = int.tryParse(strValue.substring(4, 6));
                  final d = int.tryParse(strValue.substring(6, 8));
                  if (y != null && m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
                    parsedVal = DateTime(y, m, d).toIso8601String();
                  } else {
                    parsedVal = strValue;
                  }
                } else {
                  parsedVal = strValue;
                }
                break;
              case 'C': // Character / Text
              default:
                parsedVal = strValue;
                break;
            }
          }

          row[field.name] = parsedVal;
          fieldOffset += field.length;
        }
      }

      if (!isDeleted) {
        records.add(row);
      }

      recordOffset += recordLength;
    }

    return records;
  }

  static String _decodeString(List<int> bytes, Encoding encoding) {
    if (encoding is Utf8Codec) {
      return utf8.decode(bytes, allowMalformed: true);
    }
    return encoding.decode(bytes);
  }
}
