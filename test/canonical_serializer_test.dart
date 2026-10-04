import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/domain/services/canonical_serializer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CanonicalJsonSerializer Tests', () {
    test('1. Serializes to deterministic sorted keys canonical JSON', () {
      final bytes = CanonicalJsonSerializer.serialize(
        licenseId: 'lic_001',
        userId: 'usr_001',
        customerId: 'cust_001',
        installationId: 'a1b2c3d4-e5f6-4a7b-8c9d-e0f1a2b3c4d5',
        status: 'active',
        expiresAtMs: 1750000000000,
        lastValidatedAtMs: 1740000000000,
        offlineGraceDays: 14,
        features: ['FEATURE_POINT_SURVEY', 'FEATURE_MAP_VIEW', 'FEATURE_TRACK_RECORD', 'FEATURE_MAP_VIEW'],
      );

      final jsonStr = utf8.decode(bytes);

      // Verify key ordering: customerId, expiresAt, features, installationId, lastValidatedAt, licenseId, offlineGraceDays, schemaVersion, status, userId
      final expectedPrefix = '{"customerId":"cust_001","expiresAt":1750000000000,"features":["FEATURE_MAP_VIEW","FEATURE_POINT_SURVEY","FEATURE_TRACK_RECORD"],"installationId":"a1b2c3d4-e5f6-4a7b-8c9d-e0f1a2b3c4d5"';
      expect(jsonStr.startsWith(expectedPrefix), isTrue);

      // Verify uppercase status
      expect(jsonStr.contains('"status":"ACTIVE"'), isTrue);
    });

    test('2. Deserializes valid canonical JSON and rejects corrupt/unsupported schema', () {
      final validJson = jsonEncode({
        'customerId': 'cust_001',
        'expiresAt': 1750000000000,
        'features': ['FEATURE_MAP_VIEW'],
        'installationId': 'inst_1',
        'lastValidatedAt': 1740000000000,
        'licenseId': 'lic_1',
        'offlineGraceDays': 14,
        'schemaVersion': '2.0',
        'status': 'ACTIVE',
        'userId': 'usr_1',
      });

      final map = CanonicalJsonSerializer.deserialize(validJson);
      expect(map, isNotNull);
      expect(map!['licenseId'], equals('lic_1'));

      // Unsupported schema version
      final invalidSchemaJson = validJson.replaceAll('"schemaVersion":"2.0"', '"schemaVersion":"99.0"');
      expect(CanonicalJsonSerializer.deserialize(invalidSchemaJson), isNull);

      // Missing required key
      final missingKeyJson = jsonEncode({'licenseId': 'lic_1'});
      expect(CanonicalJsonSerializer.deserialize(missingKeyJson), isNull);

      // Non-json
      expect(CanonicalJsonSerializer.deserialize('not-json'), isNull);
    });
  });
}
