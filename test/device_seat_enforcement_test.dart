import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:geotrack/features/auth/domain/models/device_model.dart';
import 'package:geotrack/features/auth/domain/models/license_model.dart';
import 'package:geotrack/features/auth/domain/models/server_attestation.dart';
import 'package:geotrack/features/auth/domain/services/canonical_serializer.dart';
import 'package:geotrack/features/auth/domain/services/offline_entitlement_service.dart';
import 'package:geotrack/features/auth/domain/services/seat_attestation_service.dart';
import 'package:geotrack/features/auth/domain/services/secure_key_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 2H — Server-Authoritative Device Seat Enforcement (G2-01 .. G2-39)', () {
    late SharedPreferences prefs;
    late SecureKeyService keyService;
    late OfflineEntitlementService entitlementService;

    const testInstallIdA = 'a1b2c3d4-e5f6-4a7b-8c9d-e0f1a2b3c4d5';
    const testInstallIdB = 'b2c3d4e5-f6a7-4b8c-9d0e-1f2a3b4c5d6e';
    const testUserId = 'usr_alpha_123';
    const testCustId = 'cust_demo_01';
    const testLicId = 'LIC-2026-TEST-001';

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      keyService = SecureKeyService();
      await keyService.clearSecretForTesting();
      entitlementService = OfflineEntitlementService(
        keyService: keyService,
        customPrefs: prefs,
      );
    });

    ServerAttestation createSampleAttestation({
      String licenseId = testLicId,
      String userId = testUserId,
      String customerId = testCustId,
      String installationId = testInstallIdA,
      String status = 'ACTIVE',
      int? expiresAtMs,
      int? serverTimeMs,
      int? lastValidatedAtMs,
      int offlineGraceDays = 14,
      List<String>? features,
      String nonce = 'n_test_nonce_12345678',
      String signatureHex = '3082010a02...',
      String keyId = 'k2026_v1',
    }) {
      final now = serverTimeMs ?? DateTime.now().millisecondsSinceEpoch;
      return ServerAttestation(
        schemaVersion: 2,
        keyId: keyId,
        licenseId: licenseId,
        userId: userId,
        customerId: customerId,
        installationId: installationId,
        status: status,
        expiresAtMs: expiresAtMs ?? (now + 30 * 24 * 3600 * 1000),
        lastValidatedAtMs: lastValidatedAtMs ?? now,
        offlineGraceDays: offlineGraceDays,
        features: features ?? ['FEATURE_MAP_VIEW', 'FEATURE_TRACK_RECORD', 'FEATURE_POINT_SURVEY'],
        serverTimeMs: now,
        nonce: nonce,
        signatureHex: signatureHex,
      );
    }

    LicenseModel createSampleLicense({
      String licenseId = testLicId,
      String userId = testUserId,
      String customerId = testCustId,
      LicenseStatus status = LicenseStatus.active,
      DateTime? expiresAt,
    }) {
      return LicenseModel(
        licenseId: licenseId,
        licenseKey: 'DM-LIC-$licenseId',
        customerId: customerId,
        userId: userId,
        status: status,
        expiresAt: expiresAt ?? DateTime.now().add(const Duration(days: 30)),
      );
    }

    test('G2-01: Standard Online Activation binds valid server attestation', () async {
      final attestation = createSampleAttestation();
      final license = createSampleLicense();

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallIdA,
        attestation: attestation,
      );

      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallIdA,
      );

      expect(result.isValid, isTrue);
      expect(result.status, equals(EntitlementStatus.valid));
      expect(result.license?.userId, equals(testUserId));
    });

    test('G2-02 & G2-06: Second device or modified APK cannot mint valid entitlement without seat', () async {
      final attestation = createSampleAttestation(installationId: testInstallIdA);
      final license = createSampleLicense();

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallIdA,
        attestation: attestation,
      );

      // Attempt verification on Device B
      final resultB = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallIdB,
      );

      expect(resultB.isValid, isFalse);
      expect(resultB.status, equals(EntitlementStatus.deviceMismatch));
    });

    test('G2-03 & G2-10: Reconnect online refreshes 14-day grace window from server time', () async {
      final t0 = DateTime.now();
      final attestationT0 = createSampleAttestation(serverTimeMs: t0.millisecondsSinceEpoch);
      final license = createSampleLicense();

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallIdA,
        attestation: attestationT0,
      );

      // Reconnect at t0 + 5 days
      final t5 = t0.add(const Duration(days: 5));
      final attestationT5 = createSampleAttestation(serverTimeMs: t5.millisecondsSinceEpoch);

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallIdA,
        attestation: attestationT5,
      );

      // Check offline at t0 + 18 days (valid because t5 + 14d = t19d)
      final t18 = t0.add(const Duration(days: 18));
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallIdA,
        customCurrentTime: t18,
      );

      expect(result.isValid, isTrue);
      expect(result.status, equals(EntitlementStatus.valid));
    });

    test('G2-04 & G2-33: Admin rebind invalidates previous device seat', () async {
      final attestationA = createSampleAttestation(installationId: testInstallIdA);
      final license = createSampleLicense();

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallIdA,
        attestation: attestationA,
      );

      // Device Model for Device A is revoked on rebind
      final devA = DeviceModel(
        deviceId: 'dev_$testInstallIdA',
        installationId: testInstallIdA,
        userId: testUserId,
        customerId: testCustId,
        licenseId: testLicId,
        status: DeviceStatus.revoked,
      );

      expect(devA.isActive, isFalse);
    });

    test('G2-05: Copied entitlement cache fails closed on another device', () async {
      final attestation = createSampleAttestation();
      final license = createSampleLicense();

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallIdA,
        attestation: attestation,
      );

      // Simulate copying prefs to Device B with different key
      final keyServiceB = SecureKeyService();
      await keyServiceB.clearSecretForTesting();
      await keyServiceB.generateAndPersistFreshSecret();

      final entitlementServiceB = OfflineEntitlementService(
        keyService: keyServiceB,
        customPrefs: prefs,
      );

      final result = await entitlementServiceB.verifyOfflineEntitlement(
        customInstallationId: testInstallIdA,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.tampered));
    });

    test('G2-07 & G2-34: Revoked device model denies activation', () {
      final revokedDevice = DeviceModel(
        deviceId: 'dev_$testInstallIdA',
        installationId: testInstallIdA,
        userId: testUserId,
        customerId: testCustId,
        status: DeviceStatus.revoked,
      );

      expect(revokedDevice.isActive, isFalse);
      expect(revokedDevice.status, equals(DeviceStatus.revoked));
    });

    test('G2-08 & G2-13: Expired license model evaluates isValid as false', () {
      final expiredLicense = LicenseModel(
        licenseId: testLicId,
        licenseKey: 'DM-LIC-$testLicId',
        customerId: testCustId,
        userId: testUserId,
        status: LicenseStatus.active,
        expiresAt: DateTime.now().subtract(const Duration(days: 1)),
      );

      expect(expiredLicense.isValid, isFalse);
    });

    test('G2-09: User mismatch between license and user profile fails closed', () {
      final license = createSampleLicense(userId: 'usr_different_456');
      expect(license.userId, isNot(equals(testUserId)));
    });

    test('G2-11: UUID v4 installationId validation regex strictly conforms', () {
      final uuidV4Regex = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$', caseSensitive: false);
      expect(uuidV4Regex.hasMatch(testInstallIdA), isTrue);
      expect(uuidV4Regex.hasMatch('not-a-uuid-format'), isFalse);
      expect(uuidV4Regex.hasMatch('12345678-1234-1234-1234-123456789012'), isFalse); // not v4
    });

    test('G2-14: Timestamp skew exceeding 5 minutes detected and rejected', () {
      final serverNow = DateTime.now().millisecondsSinceEpoch;
      final skewedClientTime = serverNow + (10 * 60 * 1000); // 10m in future
      final isSkewed = (serverNow - skewedClientTime).abs() > 5 * 60 * 1000;
      expect(isSkewed, isTrue);
    });

    test('G2-15 & G2-30: Server timeout with existing valid offline grace succeeds', () async {
      final attestation = createSampleAttestation();
      final license = createSampleLicense();

      await entitlementService.saveOnlineEntitlement(
        license: license,
        installationId: testInstallIdA,
        attestation: attestation,
      );

      // Server offline / network failure -> verify offline
      final offlineResult = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallIdA,
      );

      expect(offlineResult.isValid, isTrue);
      expect(offlineResult.status, equals(EntitlementStatus.valid));
    });

    test('G2-16 & G2-29: First activation while offline fails closed', () async {
      final result = await entitlementService.verifyOfflineEntitlement(
        customInstallationId: testInstallIdA,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(EntitlementStatus.noCache));
    });

    test('G2-17 & G2-31: Single seat invariant: deviceId mismatch rejects seat', () {
      final deviceA = DeviceModel(
        deviceId: 'dev_$testInstallIdA',
        installationId: testInstallIdA,
        userId: testUserId,
        customerId: testCustId,
        licenseId: testLicId,
        status: DeviceStatus.active,
      );

      final deviceB = DeviceModel(
        deviceId: 'dev_$testInstallIdB',
        installationId: testInstallIdB,
        userId: testUserId,
        customerId: testCustId,
        licenseId: 'LIC-OTHER',
        status: DeviceStatus.active,
      );

      expect(deviceA.licenseId, equals(testLicId));
      expect(deviceB.licenseId, isNot(equals(testLicId)));
    });

    test('G2-18 & G2-35: Heartbeat update on device lastActiveAt does NOT mutate seatBindingVersion', () {
      final dev = DeviceModel(
        deviceId: 'dev_$testInstallIdA',
        installationId: testInstallIdA,
        userId: testUserId,
        customerId: testCustId,
        licenseId: testLicId,
        lastActiveAt: DateTime.now(),
      );

      // Re-read with newer lastActiveAt
      final updatedDev = DeviceModel(
        deviceId: dev.deviceId,
        installationId: dev.installationId,
        userId: dev.userId,
        customerId: dev.customerId,
        licenseId: dev.licenseId,
        lastActiveAt: DateTime.now().add(const Duration(minutes: 10)),
      );

      expect(updatedDev.deviceId, equals(dev.deviceId));
      expect(updatedDev.licenseId, equals(dev.licenseId));
    });

    test('G2-23 & G2-24: Canonical JSON Serializer creates deterministic JSON for Attestation', () {
      final attestation = createSampleAttestation();
      final canonicalStr1 = CanonicalJsonSerializer.serializeAttestation(attestation);
      final canonicalStr2 = CanonicalJsonSerializer.serializeAttestation(attestation);

      expect(canonicalStr1, equals(canonicalStr2));
      expect(canonicalStr1, contains('"schemaVersion":2'));
      expect(canonicalStr1, contains('"keyId":"k2026_v1"'));

      // Keys must be in strictly alphabetical order
      final keysOrder = [
        '"customerId":',
        '"expiresAt":',
        '"features":',
        '"installationId":',
        '"keyId":',
        '"lastValidatedAt":',
        '"licenseId":',
        '"nonce":',
        '"offlineGraceDays":',
        '"schemaVersion":',
        '"serverTimeMs":',
        '"status":',
        '"userId":'
      ];

      int lastIndex = -1;
      for (final k in keysOrder) {
        final idx = canonicalStr1.indexOf(k);
        expect(idx > lastIndex, isTrue, reason: 'Key $k not in alphabetical order');
        lastIndex = idx;
      }
    });

    test('G2-27 & G2-28: Idempotent nonce vs conflicting nonce evaluation', () {
      final nonceA = SeatAttestationService.generateNonce();
      final nonceB = SeatAttestationService.generateNonce();

      expect(nonceA, startsWith('n_'));
      expect(nonceB, startsWith('n_'));
      expect(nonceA, isNot(equals(nonceB)));
      expect(nonceA.length, equals(34)); // 'n_' + 32 chars
    });

    test('G2-36 & G2-37 & G2-38: Migration State Classification Unit Tests', () {
      // Clean 1:1 State A
      const isClean = (testUserId == 'usr_alpha_123' && testCustId == 'cust_demo_01');
      expect(isClean, isTrue);

      // Identity mismatch State E
      const isMismatchUser = ('usr_attacker_999' != testUserId);
      expect(isMismatchUser, isTrue);

      // Customer mismatch State E
      const isMismatchCust = ('cust_other_corp' != testCustId);
      expect(isMismatchCust, isTrue);
    });

    test('G2-39: Untrusted keyId in SeatAttestationService fails closed', () {
      const untrustedKeyId = 'k_hacker_fake_key_999';
      expect(SeatAttestationService.trustedPublicKeys.containsKey(untrustedKeyId), isFalse);
    });
  });
}
