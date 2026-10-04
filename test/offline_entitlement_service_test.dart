import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/domain/models/license_model.dart';
import 'package:geotrack/features/auth/domain/services/clock_watchdog_service.dart';
import 'package:geotrack/features/auth/domain/services/offline_entitlement_service.dart';
import 'package:geotrack/features/auth/domain/services/secure_key_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OfflineEntitlementService TC-01..TC-25 Matrix Tests', () {
    late SharedPreferences prefs;
    late SecureKeyService keyService;
    late ClockWatchdogService clockWatchdog;
    late OfflineEntitlementService entitlementService;

    const testInstallId = 'a1b2c3d4-e5f6-4a7b-8c9d-e0f1a2b3c4d5';
    const otherInstallId = 'b2c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d6e';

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

    LicenseModel createTestLicense({
      String id = 'lic_001',
      LicenseStatus status = LicenseStatus.active,
      int durationDays = 30,
      int graceDays = 14,
      DateTime? expiresAt,
    }) {
      return LicenseModel(
        licenseId: id,
        licenseKey: 'DM-LIC-$id',
        customerId: 'cust_001',
        userId: 'usr_test_001',
        status: status,
        durationDays: durationDays,
        offlineGraceDays: graceDays,
        expiresAt: expiresAt ?? DateTime.now().add(Duration(days: durationDays)),
      );
    }

    test('TC-01: Valid Online License signed and saved properly', () async {
      final license = createTestLicense();
      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
      );

      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
      );

      expect(result.isValid, isTrue);
      expect(result.status, equals(EntitlementStatus.valid));
      expect(result.license?.licenseId, equals('lic_001'));
    });

    test('TC-02: Valid Offline License within 14-day grace period', () async {
      final now = DateTime.now();
      final license = createTestLicense(durationDays: 30, graceDays: 14);

      // Saved 5 days ago
      final savedTime = now.subtract(const Duration(days: 5));
      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: savedTime.millisecondsSinceEpoch,
      );

      // Evaluated today (5 days offline <= 14 days grace)
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
        customCurrentTime: now,
      );

      expect(result.isValid, isTrue);
      expect(result.status, equals(EntitlementStatus.valid));
    });

    test('TC-03: Offline Grace Exceeded (>14 days without server check-in)', () async {
      final now = DateTime.now();
      final license = createTestLicense(durationDays: 60, graceDays: 14);

      // Saved 15 days ago
      final savedTime = now.subtract(const Duration(days: 15));
      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: savedTime.millisecondsSinceEpoch,
      );

      // Evaluated today (15 days offline > 14 days grace)
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
        customCurrentTime: now,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.graceExpired));
    });

    test('TC-04: Hard Expiry Reached (now >= expiresAt)', () async {
      final now = DateTime.now();
      // License expired yesterday
      final license = createTestLicense(
        expiresAt: now.subtract(const Duration(days: 1)),
      );

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: now.subtract(const Duration(days: 2)).millisecondsSinceEpoch,
      );

      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
        customCurrentTime: now,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.hardExpired));
    });

    test('TC-05 & TC-06: Suspended or Revoked License denied', () async {
      final suspendedLicense = createTestLicense(status: LicenseStatus.suspended);
      await entitlementService.saveOnlineEntitlement(
        license: suspendedLicense,
        installationId: testInstallId,
      );

      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.statusNotActive));
    });

    test('TC-07 & TC-08: Clock Rollback detected and denied', () async {
      final now = DateTime.now();
      final license = createTestLicense();

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: now.millisecondsSinceEpoch,
      );

      // Simulate system clock set back by 1 day
      final rolledBackTime = now.subtract(const Duration(days: 1));
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
        customCurrentTime: rolledBackTime,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.clockRollback));
    });

    test('TC-09 & TC-10 & TC-21: Installation ID mismatch denied', () async {
      final license = createTestLicense();
      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
      );

      // Attempt verification on different device installationId
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: otherInstallId,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.deviceMismatch));
    });

    test('TC-11: Offline Grace to Reconnect Online resets grace window', () async {
      final now = DateTime.now();
      final license = createTestLicense(durationDays: 30, graceDays: 14);

      // 1. Initially saved 10 days ago
      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: now.subtract(const Duration(days: 10)).millisecondsSinceEpoch,
      );

      // 2. Reconnect online today: re-save entitlement
      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: now.millisecondsSinceEpoch,
      );

      // 3. Grace is reset to full 14 days from today
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
        customCurrentTime: now.add(const Duration(days: 5)),
      );

      expect(result.isValid, isTrue);
      expect(result.status, equals(EntitlementStatus.valid));
    });

    test('TC-12: Missing entitlement cache returns noCache', () async {
      await entitlementService.clearEntitlementCache();
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.noCache));
    });

    test('TC-13 & TC-22: Missing Keystore secret returns keyMissing and fails closed', () async {
      final license = createTestLicense();
      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
      );

      // Simulate Keystore wipe / key loss
      await keyService.clearSecretForTesting(clearStorage: true);

      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.keyMissing));
    });

    test('TC-14: Corrupt entitlement payload in storage rejected', () async {
      final license = createTestLicense();
      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
      );

      // Corrupt payload in prefs
      await prefs.setString(OfflineEntitlementService.prefKeyPayload, '{bad_json: true');

      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.corrupted));
    });

    test('TC-15: Modified payload triggers HMAC mismatch', () async {
      final license = createTestLicense();
      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
      );

      // Tamper: modify payload string (e.g. extending duration)
      final raw = prefs.getString(OfflineEntitlementService.prefKeyPayload)!;
      final tampered = raw.replaceAll('ACTIVE', 'EXPIRED');
      await prefs.setString(OfflineEntitlementService.prefKeyPayload, tampered);

      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.tampered));
    });

    test('TC-16: Temporary server failure retains previous valid offline grace', () async {
      final now = DateTime.now();
      final license = createTestLicense(durationDays: 30, graceDays: 14);

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: now.subtract(const Duration(days: 3)).millisecondsSinceEpoch,
      );

      // When network fails, verifying offline cache remains valid
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
        customCurrentTime: now,
      );

      expect(result.isValid, isTrue);
      expect(result.status, equals(EntitlementStatus.valid));
    });

    test('TC-17 & TC-18: Revoke / Suspend on reconnect overwrites cache', () async {
      final now = DateTime.now();
      final activeLicense = createTestLicense(status: LicenseStatus.active);

      await entitlementService.saveOnlineEntitlement(
        license: activeLicense,
        installationId: testInstallId,
        customLastValidatedAtMs: now.millisecondsSinceEpoch,
      );

      // Admin revokes license on server; online reconnect writes revoked status
      final revokedLicense = createTestLicense(status: LicenseStatus.revoked);
      await entitlementService.saveOnlineEntitlement(
        license: revokedLicense,
        installationId: testInstallId,
        customLastValidatedAtMs: now.millisecondsSinceEpoch,
      );

      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.statusNotActive));
    });

    test('TC-19: License expires while offline even if grace window remains', () async {
      final now = DateTime.now();
      // License valid for only 2 days, grace is 14 days
      final license = createTestLicense(
        expiresAt: now.add(const Duration(days: 2)),
        graceDays: 14,
      );

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: now.millisecondsSinceEpoch,
      );

      // Day 3 (Within 14d grace, but passed expiresAt)
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
        customCurrentTime: now.add(const Duration(days: 3)),
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.hardExpired));
    });

    test('TC-20: expiresAt sooner than 14-day grace caps effective validity', () async {
      final now = DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch);
      final threeDaysFromNow = now.add(const Duration(days: 3));
      final license = createTestLicense(
        expiresAt: threeDaysFromNow,
        graceDays: 14,
      );

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: now.millisecondsSinceEpoch,
      );

      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
        customCurrentTime: now,
      );

      expect(result.isValid, isTrue);
      expect(result.effectiveValidUntil, equals(threeDaysFromNow));
    });

    test('TC-23: Clock rollback with untampered payload still fails closed', () async {
      final now = DateTime.now();
      final license = createTestLicense();

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: now.millisecondsSinceEpoch,
      );

      // Set clock back 10 days
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
        customCurrentTime: now.subtract(const Duration(days: 10)),
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.clockRollback));
    });

    test('TC-24: Clock rollback + modified entitlement dual defense triggered', () async {
      final now = DateTime.now();
      final license = createTestLicense();

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: now.millisecondsSinceEpoch,
      );

      // Modify payload
      final raw = prefs.getString(OfflineEntitlementService.prefKeyPayload)!;
      final tampered = raw.replaceAll('cust_001', 'cust_hacked');
      await prefs.setString(OfflineEntitlementService.prefKeyPayload, tampered);

      // Also set clock back
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
        customCurrentTime: now.subtract(const Duration(days: 5)),
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.tampered));
    });

    test('TC-25: Keystore key loss recovery protocol', () async {
      final now = DateTime.now();
      final license = createTestLicense();

      // 1. Initial online sign
      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: now.millisecondsSinceEpoch,
      );

      // 2. Keystore key is wiped / lost
      await keyService.clearSecretForTesting(clearStorage: true);

      // 3. Offline access is immediately DENIED (old cache UNTRUSTED)
      var offlineCheck = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
      );
      expect(offlineCheck.isValid, isFalse);
      expect(offlineCheck.status, equals(EntitlementStatus.keyMissing));

      // 4. User reconnects online and Firestore validates license
      // Fresh key is generated and fresh entitlement signed ONLY AFTER server attestation
      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallId,
        customLastValidatedAtMs: now.millisecondsSinceEpoch,
      );

      // 5. Entitlement is recovered and valid
      final recoveredCheck = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallId,
      );
      expect(recoveredCheck.isValid, isTrue);
      expect(recoveredCheck.status, equals(EntitlementStatus.valid));
    });
  });
}
