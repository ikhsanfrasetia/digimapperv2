import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/domain/services/device_identity_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceIdentityService & UUID v4 Tests', () {
    setUp(() {
      DeviceIdentityService.resetForTesting();
      SharedPreferences.setMockInitialValues({});
    });

    tearDown(() {
      DeviceIdentityService.resetForTesting();
    });

    test('1. Generates a valid UUID v4 compliant string', () {
      final uuid = DeviceIdentityService.generateUuidV4();
      expect(uuid.length, equals(36));
      expect(DeviceIdentityService.isValidUuidV4(uuid), isTrue);

      // Verify UUID v4 variant & version bits
      final parts = uuid.split('-');
      expect(parts.length, equals(5));
      expect(parts[2].startsWith('4'), isTrue, reason: 'Version must be 4');
      expect(RegExp(r'^[89ab]', caseSensitive: false).hasMatch(parts[3]), isTrue,
          reason: 'Variant must be 8, 9, a, or b');
    });

    test('2. Validates valid and rejects invalid UUID strings', () {
      expect(DeviceIdentityService.isValidUuidV4('a1b2c3d4-e5f6-4a7b-8c9d-e0f1a2b3c4d5'), isTrue);
      expect(DeviceIdentityService.isValidUuidV4('C9B2F6B3-6B82-4F32-8DF1-8E9A2B5C4D3E'), isTrue);

      // Rejections
      expect(DeviceIdentityService.isValidUuidV4('not-a-uuid'), isFalse);
      expect(DeviceIdentityService.isValidUuidV4(''), isFalse);
      expect(DeviceIdentityService.isValidUuidV4('a1b2c3d4-e5f6-3a7b-8c9d-e0f1a2b3c4d5'), isFalse,
          reason: 'Version 3 is invalid');
      expect(DeviceIdentityService.isValidUuidV4('a1b2c3d4-e5f6-4a7b-cc9d-e0f1a2b3c4d5'), isFalse,
          reason: 'Variant c is invalid');
      expect(DeviceIdentityService.isValidUuidV4('g1b2c3d4-e5f6-4a7b-8c9d-e0f1a2b3c4d5'), isFalse,
          reason: 'Non-hex letter g is invalid');
    });

    test('3. First generation saves UUID v4 and persists across repeated calls and restarts', () async {
      SharedPreferences.setMockInitialValues({});
      final firstId = await DeviceIdentityService.getInstallationId();
      expect(DeviceIdentityService.isValidUuidV4(firstId), isTrue);

      // Repeated call (in-memory cached)
      final repeatedId = await DeviceIdentityService.getInstallationId();
      expect(repeatedId, equals(firstId));

      // Reset in-memory cache to simulate app restart
      DeviceIdentityService.resetForTesting();

      final secondId = await DeviceIdentityService.getInstallationId();
      expect(secondId, equals(firstId));
    });

    test('4. Existing installation ID in storage is returned directly', () async {
      const existingId = 'e1a2b3c4-d5e6-4f7a-8b9c-0d1e2f3a4b5c';
      SharedPreferences.setMockInitialValues({
        DeviceIdentityService.prefKey: existingId,
      });

      final id = await DeviceIdentityService.getInstallationId();
      expect(id, equals(existingId));
    });

    test('5. Generates unique UUIDs with secure random source', () {
      final set = <String>{};
      for (int i = 0; i < 100; i++) {
        final id = DeviceIdentityService.generateUuidV4();
        expect(set.contains(id), isFalse);
        set.add(id);
      }
      expect(set.length, equals(100));
    });

    test('6. Safe pre-initialization caches existing installation ID', () async {
      const existingId = 'a1b2c3d4-e5f6-4a7b-8c9d-e0f1a2b3c4d5';
      SharedPreferences.setMockInitialValues({
        DeviceIdentityService.prefKey: existingId,
      });

      await DeviceIdentityService.initialize();
      final id = await DeviceIdentityService.getInstallationId();
      expect(id, equals(existingId));
    });
  });
}

