import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/domain/services/secure_key_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SecureKeyService Tests', () {
    late SecureKeyService service;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      service = SecureKeyService();
    });

    test('1. Returns null when secret has not been initialized', () async {
      final secret = await service.getDeviceSecret();
      expect(secret, isNull);
    });

    test('2. Generates and persists 32-byte (256-bit) device secret', () async {
      final generated = await service.generateAndPersistFreshSecret();
      expect(generated.length, equals(32));

      final retrieved = await service.getDeviceSecret();
      expect(retrieved, isNotNull);
      expect(retrieved, equals(generated));
    });

    test('3. Clears secret cleanly from cache and secure storage', () async {
      await service.generateAndPersistFreshSecret();
      expect(await service.getDeviceSecret(), isNotNull);

      await service.clearSecretForTesting();
      expect(await service.getDeviceSecret(), isNull);
    });
  });
}
