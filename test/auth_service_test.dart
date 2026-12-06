import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/core/network/api_config.dart';
import 'package:geotrack/core/network/central_api_client.dart';
import 'package:geotrack/features/auth/data/auth_repository.dart';
import 'package:geotrack/features/auth/data/auth_session_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuthRepository Unit Tests', () {
    test('1. AuthRepository instantiates properly with CentralApiClient and AuthSessionStorage', () {
      final storage = AuthSessionStorage();
      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'http://localhost:3000/api/v1'),
        sessionStorage: storage,
      );
      final repo = AuthRepository(apiClient: client, sessionStorage: storage);
      expect(repo, isNotNull);
    });
  });
}
