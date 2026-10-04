import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/domain/models/trial_request.dart';
import 'package:geotrack/features/auth/domain/services/device_identity_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TrialRequest Model & Schema Validation Tests', () {
    test('1. toInitialCreateMap strictly conforms to Security Rules v2 exact schema', () {
      final validUuid = DeviceIdentityService.generateUuidV4();
      final request = TrialRequest(
        requestId: 'req_001',
        userId: 'usr_abc',
        contactEmail: 'surveyor@sawitmakmur.co.id',
        customerName: 'PT Sawit Makmur',
        estateName: 'Estate Bangun',
        contactPerson: 'Budi Santoso',
        contactPhone: '+628123456789',
        purpose: 'Pemetaan blok batas kebun',
        requestedDurationDays: 30,
        deviceInfo: {
          'deviceModel': 'Galaxy Tab Active',
          'osVersion': 'Android 14',
          'appVersion': '1.0.0+1',
          'installationId': validUuid,
        },
      );

      final map = request.toInitialCreateMap();

      final expectedKeys = {
        'requestId',
        'userId',
        'contactEmail',
        'customerName',
        'estateName',
        'contactPerson',
        'contactPhone',
        'purpose',
        'requestedDurationDays',
        'requestedAt',
        'deviceInfo',
        'status',
        'notificationStatus',
        'notificationAttemptCount',
        'notificationTokenId',
        'customerId',
        'licenseId',
      };

      expect(map.keys.toSet(), equals(expectedKeys));
      expect(map['requestId'], equals('req_001'));
      expect(map['userId'], equals('usr_abc'));
      expect(map['status'], equals('PENDING_APPROVAL'));
      expect(map['notificationStatus'], equals('PENDING'));
      expect(map['notificationAttemptCount'], equals(0));
      expect(map['notificationTokenId'], isNull);
      expect(map['customerId'], isNull);
      expect(map['licenseId'], isNull);

      final devInfo = map['deviceInfo'] as Map<String, dynamic>;
      expect(devInfo.keys.toSet(), equals({'deviceModel', 'osVersion', 'appVersion', 'installationId'}));
      expect(devInfo['installationId'], equals(validUuid));
    });

    test('2. fromMap correctly deserializes trial request state and timestamps', () {
      final now = DateTime.now();
      final map = {
        'requestId': 'req_777',
        'userId': 'usr_777',
        'contactEmail': 'test@corp.com',
        'customerName': 'PT Kebun Indah',
        'estateName': 'Estate Barat',
        'contactPerson': 'Agus',
        'contactPhone': '+62899112233',
        'purpose': 'Sensus dan batas',
        'requestedDurationDays': 60,
        'requestedAt': now.toIso8601String(),
        'status': 'APPROVED',
        'notificationStatus': 'SENT',
        'notificationAttemptCount': 1,
        'notificationTokenId': 'tok_abc123',
        'customerId': 'cust_111',
        'licenseId': 'lic_222',
        'deviceInfo': {
          'deviceModel': 'Pixel 8',
          'osVersion': 'Android 14',
          'appVersion': '1.0.0+1',
          'installationId': 'a1b2c3d4-e5f6-4a7b-8c9d-e0f1a2b3c4d5',
        },
      };

      final req = TrialRequest.fromMap('req_777', map);
      expect(req.requestId, equals('req_777'));
      expect(req.status, equals('APPROVED'));
      expect(req.notificationStatus, equals('SENT'));
      expect(req.licenseId, equals('lic_222'));
      expect(req.customerId, equals('cust_111'));
      expect(req.deviceInfo['installationId'], equals('a1b2c3d4-e5f6-4a7b-8c9d-e0f1a2b3c4d5'));
    });
  });
}
