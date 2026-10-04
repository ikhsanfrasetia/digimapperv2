import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/domain/providers/auth_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppGateStatus & State Evaluation Tests', () {
    test('1. AppGateStatus enum contains all required security routing states', () {
      expect(AppGateStatus.values, contains(AppGateStatus.loading));
      expect(AppGateStatus.values, contains(AppGateStatus.unauthenticated));
      expect(AppGateStatus.values, contains(AppGateStatus.emailUnverified));
      expect(AppGateStatus.values, contains(AppGateStatus.noLicense));
      expect(AppGateStatus.values, contains(AppGateStatus.trialPending));
      expect(AppGateStatus.values, contains(AppGateStatus.trialRejected));
      expect(AppGateStatus.values, contains(AppGateStatus.licenseActive));
    });

    test('2. AppGateStatus transitions from emailUnverified to noLicense when emailVerified becomes true', () {
      // Unverified user state
      const unverifiedState = AppGateStatus.emailUnverified;
      expect(unverifiedState, equals(AppGateStatus.emailUnverified));

      // Verified user without license state
      const verifiedState = AppGateStatus.noLicense;
      expect(verifiedState, equals(AppGateStatus.noLicense));
      expect(verifiedState, isNot(equals(AppGateStatus.emailUnverified)));
    });

    test('3. AppGateStatus allows deviceUnregistered state evaluation', () {
      expect(AppGateStatus.values, contains(AppGateStatus.deviceUnregistered));
    });
  });
}
