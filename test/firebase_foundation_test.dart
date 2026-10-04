import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/core/services/firebase_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Firebase Foundation & Safe Initialization Tests', () {
    setUp(() {
      FirebaseService.resetForTesting();
    });

    tearDown(() {
      FirebaseService.resetForTesting();
    });

    test('1. FirebaseService starts with uninitialized state and null error', () {
      expect(FirebaseService.isInitialized, isFalse);
      expect(FirebaseService.initError, isNull);
    });

    test('2. FirebaseService.initialize catches exceptions safely without throwing', () async {
      // Calling initialize in unit test environment where native platform channel may be unavailable
      // should return false gracefully instead of crashing the process.
      final result = await FirebaseService.initialize();
      
      // Result is boolean (true on platforms configured, false gracefully if native binding is absent in test)
      expect(result, isA<bool>());
      if (!result) {
        expect(FirebaseService.initError, isNotNull);
        expect(FirebaseService.isInitialized, isFalse);
      }
    });

    test('3. FirebaseService.resetForTesting allows mock state injection', () {
      FirebaseService.resetForTesting(isInitialized: true, initError: null);
      expect(FirebaseService.isInitialized, isTrue);
      expect(FirebaseService.initError, isNull);

      FirebaseService.resetForTesting(isInitialized: false, initError: 'Simulated Network Failure');
      expect(FirebaseService.isInitialized, isFalse);
      expect(FirebaseService.initError, equals('Simulated Network Failure'));
    });

    test('4. FirebaseService handles multiple consecutive initialize calls idempotently', () async {
      FirebaseService.resetForTesting(isInitialized: true);
      final first = await FirebaseService.initialize();
      expect(first, isTrue);
      expect(FirebaseService.isInitialized, isTrue);

      final second = await FirebaseService.initialize();
      expect(second, isTrue);
    });
  });
}
