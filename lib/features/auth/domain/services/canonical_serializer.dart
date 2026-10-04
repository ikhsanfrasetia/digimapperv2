import 'dart:convert';
import 'package:flutter/foundation.dart';

/// Deterministic Canonical JSON serializer for DigiMapper Offline Entitlements.
///
/// Ensures exact byte-for-byte serialization across platforms:
/// 1. Lexicographically sorted map keys.
/// 2. Alphabetically sorted, deduplicated features list.
/// 3. Standardized integer epoch milliseconds for timestamps.
/// 4. Deterministic UTF-8 byte encoding.
class CanonicalJsonSerializer {
  static const String currentSchemaVersion = '2.0';

  /// Converts an entitlement record into a canonical byte array.
  static List<int> serialize({
    required String licenseId,
    required String userId,
    required String customerId,
    required String installationId,
    required String status,
    required int expiresAtMs,
    required int lastValidatedAtMs,
    required int offlineGraceDays,
    required List<String> features,
    String schemaVersion = currentSchemaVersion,
  }) {
    final canonicalMap = toCanonicalMap(
      licenseId: licenseId,
      userId: userId,
      customerId: customerId,
      installationId: installationId,
      status: status,
      expiresAtMs: expiresAtMs,
      lastValidatedAtMs: lastValidatedAtMs,
      offlineGraceDays: offlineGraceDays,
      features: features,
      schemaVersion: schemaVersion,
    );

    final jsonString = jsonEncode(canonicalMap);
    return utf8.encode(jsonString);
  }

  /// Builds a deterministic map with sorted keys.
  static Map<String, dynamic> toCanonicalMap({
    required String licenseId,
    required String userId,
    required String customerId,
    required String installationId,
    required String status,
    required int expiresAtMs,
    required int lastValidatedAtMs,
    required int offlineGraceDays,
    required List<String> features,
    String schemaVersion = currentSchemaVersion,
  }) {
    // Sort and deduplicate features
    final sortedFeatures = features.toSet().toList()..sort();

    // Map definition in strictly alphabetical order of keys:
    // customerId, expiresAt, features, installationId, lastValidatedAt, licenseId, offlineGraceDays, schemaVersion, status, userId
    final sortedMap = <String, dynamic>{
      'customerId': customerId.trim(),
      'expiresAt': expiresAtMs,
      'features': sortedFeatures,
      'installationId': installationId.trim(),
      'lastValidatedAt': lastValidatedAtMs,
      'licenseId': licenseId.trim(),
      'offlineGraceDays': offlineGraceDays,
      'schemaVersion': schemaVersion,
      'status': status.trim().toUpperCase(),
      'userId': userId.trim(),
    };

    return sortedMap;
  }

  /// Serializes a ServerAttestation into deterministic canonical JSON string.
  static String serializeAttestation(dynamic attestation) {
    if (attestation is Map<String, dynamic>) {
      return serializeAttestationMap(attestation);
    }
    // Assume ServerAttestation model
    return serializeAttestationMap(attestation.toCanonicalMap());
  }

  /// Serializes an attestation map into deterministic canonical JSON string.
  static String serializeAttestationMap(Map<String, dynamic> map) {
    final rawFeatures = map['features'];
    final featuresList = <String>[];
    if (rawFeatures is List) {
      for (final f in rawFeatures) {
        if (f != null) featuresList.add(f.toString().trim());
      }
    }
    final sortedFeatures = featuresList.toSet().toList()..sort();

    final canonicalMap = {
      'customerId': (map['customerId'] ?? '').toString(),
      'expiresAt': (map['expiresAt'] as num?)?.toInt() ?? 0,
      'features': sortedFeatures,
      'installationId': (map['installationId'] ?? '').toString().toLowerCase(),
      'keyId': (map['keyId'] ?? 'k2026_v1').toString(),
      'lastValidatedAt': (map['lastValidatedAt'] as num?)?.toInt() ?? 0,
      'licenseId': (map['licenseId'] ?? '').toString(),
      'nonce': (map['nonce'] ?? '').toString(),
      'offlineGraceDays': (map['offlineGraceDays'] as num?)?.toInt() ?? 14,
      'schemaVersion': (map['schemaVersion'] as num?)?.toInt() ?? 2,
      'serverTimeMs': (map['serverTimeMs'] as num?)?.toInt() ?? 0,
      'status': (map['status'] ?? 'ACTIVE').toString().toUpperCase(),
      'userId': (map['userId'] ?? '').toString(),
    };

    final sortedKeys = canonicalMap.keys.toList()..sort();
    final parts = <String>[];
    for (final k in sortedKeys) {
      parts.add('${jsonEncode(k)}:${jsonEncode(canonicalMap[k])}');
    }
    return '{${parts.join(',')}}';
  }

  /// Deserializes a canonical JSON string or map with validation.
  static Map<String, dynamic>? deserialize(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;

      // Validate mandatory fields
      const requiredKeys = [
        'customerId',
        'expiresAt',
        'features',
        'installationId',
        'lastValidatedAt',
        'licenseId',
        'offlineGraceDays',
        'schemaVersion',
        'status',
        'userId',
      ];

      for (final key in requiredKeys) {
        if (!decoded.containsKey(key)) return null;
      }

      final schema = decoded['schemaVersion'];
      if (schema != currentSchemaVersion && schema != 2 && schema != '2.0') {
        if (kDebugMode) {
          debugPrint('[CanonicalJsonSerializer] Unsupported schemaVersion: $schema');
        }
        return null;
      }

      return decoded;
    } catch (_) {
      return null;
    }
  }
}

