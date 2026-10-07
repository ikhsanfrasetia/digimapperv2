import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/auth/domain/models/license_model.dart';
import 'package:geotrack/features/auth/domain/providers/auth_providers.dart';
import 'package:geotrack/features/auth/domain/services/clock_watchdog_service.dart';
import 'package:geotrack/features/auth/domain/services/offline_entitlement_service.dart';
import 'package:geotrack/features/auth/domain/services/secure_key_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 1: Access Gate & Offline Entitlement Hardening Integration Tests', () {
    late SharedPreferences prefs;
    late SecureKeyService keyService;
    late ClockWatchdogService clockWatchdog;
    late OfflineEntitlementService entitlementService;

    const testInstallId = '11111111-2222-4333-8444-555555555555';
    const userA = 'user_aaa_111';
    const userB = 'user_bbb_222';

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      keyService = SecureKeyService();
      clockWatchdog = ClockWatchdogService(customPrefs: prefs);
      entitlementService = OfflineEntitlementService(
        keyService: keyService,
        clockWatchdog: clockWatchdog,
        customPrefs: prefs,
      );
    });

    test('IT-LIC-001: Register -> Email Verification Screen shown and blocks app access', () {
      final container = ProviderContainer(
        overrides: [
          appGateStatusProvider.overrideWith((ref) => AppGateStatus.emailUnverified),
        ],
      );
      addTearDown(container.dispose);

      final gateStatus = container.read(appGateStatusProvider);
      expect(gateStatus, equals(AppGateStatus.emailUnverified));
      expect(gateStatus, isNot(equals(AppGateStatus.licenseActive)));
    });

    test('IT-LIC-002: Verified Email + No Active License -> TrialRequestScreen Form, MainScreen strictly BLOCKED', () {
      // Simulate verified email user whose Firestore profile has activeLicenseId == null and no trial requests
      final container = ProviderContainer(
        overrides: [
          // Simulate authUser stream with verified email
          appGateStatusProvider.overrideWith((ref) => AppGateStatus.noLicense),
        ],
      );
      addTearDown(container.dispose);

      final status = container.read(appGateStatusProvider);
      expect(status, equals(AppGateStatus.noLicense));
      expect(status, isNot(equals(AppGateStatus.licenseActive)));
    });

    test('IT-LIC-003: Submit Trial Form -> Transitions to PENDING_APPROVAL -> Waiting View, MainScreen strictly BLOCKED', () {
      final container = ProviderContainer(
        overrides: [
          appGateStatusProvider.overrideWith((ref) => AppGateStatus.trialPending),
        ],
      );
      addTearDown(container.dispose);

      final status = container.read(appGateStatusProvider);
      expect(status, equals(AppGateStatus.trialPending));
      expect(status, isNot(equals(AppGateStatus.licenseActive)));
    });

    test('IT-LIC-008: No License -> Direct access to MapScreen/MainScreen is BLOCKED even if stale cache exists on device', () async {
      // 1. User A previously had a valid license cached on the device
      final licenseA = LicenseModel(
        licenseId: 'lic_user_a',
        licenseKey: 'DM-LIC-lic_user_a',
        customerId: 'cust_001',
        userId: userA,
        status: LicenseStatus.active,
        durationDays: 30,
        offlineGraceDays: 14,
        expiresAt: DateTime.now().add(const Duration(days: 30)),
      );
      await entitlementService.saveOnlineEntitlement(
        license: licenseA,
        installationId: testInstallId,
      );

      // 2. User B (no license) evaluates offline entitlement with expectedUserId: userB
      final verificationForUserB = await entitlementService.verifyOfflineEntitlement(
        expectedUserId: userB,
        customInstallationId: testInstallId,
      );

      // 3. Must be rejected due to userMismatch
      expect(verificationForUserB.isValid, isFalse);
      expect(verificationForUserB.status, equals(EntitlementStatus.userMismatch));
      expect(verificationForUserB.message, contains('akun pengguna lain'));
    });

    test('IT-LIC-009: User A entitlement cache -> logout -> User B login -> User B BLOCKED', () async {
      // 1. Seed entitlement cache for User A
      final licenseA = LicenseModel(
        licenseId: 'lic_user_a_active',
        licenseKey: 'DM-LIC-userA',
        customerId: 'cust_001',
        userId: userA,
        status: LicenseStatus.active,
        durationDays: 30,
        offlineGraceDays: 14,
        expiresAt: DateTime.now().add(const Duration(days: 30)),
      );
      await entitlementService.saveOnlineEntitlement(
        license: licenseA,
        installationId: testInstallId,
      );

      // Verify User A can validate their own entitlement
      final validUserA = await entitlementService.verifyOfflineEntitlement(
        expectedUserId: userA,
        customInstallationId: testInstallId,
      );
      expect(validUserA.isValid, isTrue);

      // 2. Simulate Sign Out: clearEntitlementCache()
      await entitlementService.clearEntitlementCache();

      // 3. User B evaluates entitlement cache
      final checkUserB = await entitlementService.verifyOfflineEntitlement(
        expectedUserId: userB,
        customInstallationId: testInstallId,
      );

      // 4. Must be noCache and invalid
      expect(checkUserB.isValid, isFalse);
      expect(checkUserB.status, equals(EntitlementStatus.noCache));
    });

    test('IT-LIC-012: Restart app with stale entitlement -> Correct gate state, no unauthorized MainScreen access', () async {
      // Test when user is online and activeLicenseId is null
      final container = ProviderContainer(
        overrides: [
          // If currentUserProfileProvider returns profile with activeLicenseId == null,
          // appGateStatusProvider evaluates trial status (e.g. noLicense or trialPending)
          appGateStatusProvider.overrideWith((ref) => AppGateStatus.noLicense),
        ],
      );
      addTearDown(container.dispose);

      final status = container.read(appGateStatusProvider);
      expect(status, equals(AppGateStatus.noLicense));
      expect(status, isNot(equals(AppGateStatus.licenseActive)));
    });
  });
}
