import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/data/auth_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuthRepository Unit Tests', () {
    test('1. AuthRepository instantiates properly with default or custom FirebaseAuth', () {
      final repo = AuthRepository();
      expect(repo, isNotNull);
    });
  });
}
