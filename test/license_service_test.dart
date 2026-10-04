import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/domain/models/license_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LicenseModel & Status Evaluation Tests', () {
    test('1. LicenseStatus enum correctly serializes and deserializes', () {
      expect(LicenseStatus.fromString('ACTIVE'), equals(LicenseStatus.active));
      expect(LicenseStatus.fromString('EXPIRED'), equals(LicenseStatus.expired));
      expect(LicenseStatus.fromString('SUSPENDED'), equals(LicenseStatus.suspended));
      expect(LicenseStatus.fromString('REVOKED'), equals(LicenseStatus.revoked));
      expect(LicenseStatus.fromString('OTHER'), equals(LicenseStatus.unknown));

      expect(LicenseStatus.active.toDbString(), equals('ACTIVE'));
      expect(LicenseStatus.expired.toDbString(), equals('EXPIRED'));
      expect(LicenseStatus.suspended.toDbString(), equals('SUSPENDED'));
      expect(LicenseStatus.revoked.toDbString(), equals('REVOKED'));
    });

    test('2. isValid returns true for ACTIVE non-expired license', () {
      final activeLicense = LicenseModel(
        licenseId: 'lic_001',
        licenseKey: 'DM-TR-1234-5678-90AB',
        customerId: 'cust_001',
        userId: 'usr_001',
        status: LicenseStatus.active,
        durationDays: 30,
        expiresAt: DateTime.now().add(const Duration(days: 15)),
      );

      expect(activeLicense.isValid, isTrue);
      expect(activeLicense.remainingDays, inInclusiveRange(14, 15));
    });

    test('3. isValid returns false for expired or non-active license', () {
      final expiredLicense = LicenseModel(
        licenseId: 'lic_002',
        licenseKey: 'DM-TR-1234-5678-90AC',
        customerId: 'cust_001',
        userId: 'usr_001',
        status: LicenseStatus.active,
        durationDays: 30,
        expiresAt: DateTime.now().subtract(const Duration(days: 1)),
      );
      expect(expiredLicense.isValid, isFalse);
      expect(expiredLicense.remainingDays, equals(0));

      final revokedLicense = LicenseModel(
        licenseId: 'lic_003',
        licenseKey: 'DM-TR-1234-5678-90AD',
        customerId: 'cust_001',
        userId: 'usr_001',
        status: LicenseStatus.revoked,
        expiresAt: DateTime.now().add(const Duration(days: 10)),
      );
      expect(revokedLicense.isValid, isFalse);
    });

    test('4. fromMap deserializes all license fields accurately', () {
      final now = DateTime.now();
      final map = {
        'licenseId': 'lic_888',
        'licenseKey': 'DM-TR-AAAA-BBBB-CCCC',
        'customerId': 'cust_999',
        'userId': 'usr_777',
        'type': 'TRIAL',
        'status': 'ACTIVE',
        'durationDays': 45,
        'offlineGraceDays': 14,
        'features': ['FEATURE_MAP_VIEW', 'FEATURE_POINT_SURVEY'],
        'issuedAt': now.toIso8601String(),
        'startsAt': now.toIso8601String(),
        'expiresAt': now.add(const Duration(days: 45)).toIso8601String(),
      };

      final license = LicenseModel.fromMap('lic_888', map);
      expect(license.licenseId, equals('lic_888'));
      expect(license.licenseKey, equals('DM-TR-AAAA-BBBB-CCCC'));
      expect(license.status, equals(LicenseStatus.active));
      expect(license.durationDays, equals(45));
      expect(license.offlineGraceDays, equals(14));
      expect(license.features, contains('FEATURE_MAP_VIEW'));
    });
  });
}
