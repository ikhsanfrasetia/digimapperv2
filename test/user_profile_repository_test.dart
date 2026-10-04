import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/domain/models/user_profile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UserProfile Model & Schema Tests', () {
    test('1. toInitialCreateMap strictly conforms to Security Rules v2 allowlist', () {
      const profile = UserProfile(
        userId: 'usr_test_123',
        email: 'surveyor@sawitmakmur.co.id',
        displayName: 'John Surveyor',
        contactPhone: '+62811223344',
      );

      final map = profile.toInitialCreateMap();

      // Rule: request.resource.data.keys().hasOnly(['userId', 'email', 'displayName', 'contactPhone', 'role', 'customerId', 'activeLicenseId', 'createdAt'])
      final expectedKeys = {
        'userId',
        'email',
        'displayName',
        'contactPhone',
        'role',
        'customerId',
        'activeLicenseId',
        'createdAt',
      };

      expect(map.keys.toSet(), equals(expectedKeys));
      expect(map['userId'], equals('usr_test_123'));
      expect(map['email'], equals('surveyor@sawitmakmur.co.id'));
      expect(map['displayName'], equals('John Surveyor'));
      expect(map['contactPhone'], equals('+62811223344'));
      expect(map['role'], equals('USER'));
      expect(map['customerId'], isNull);
      expect(map['activeLicenseId'], isNull);
      expect(map['createdAt'], isNotNull);
    });

    test('2. toUpdateMap contains only displayName and contactPhone', () {
      const profile = UserProfile(
        userId: 'usr_test_123',
        email: 'surveyor@sawitmakmur.co.id',
        displayName: 'John Updated',
        contactPhone: '+62899887766',
      );

      final updateMap = profile.toUpdateMap();
      expect(updateMap.keys.toSet(), equals({'displayName', 'contactPhone'}));
      expect(updateMap['displayName'], equals('John Updated'));
      expect(updateMap['contactPhone'], equals('+62899887766'));
    });

    test('3. fromMap deserializes all user fields properly', () {
      final now = DateTime.now();
      final map = {
        'userId': 'usr_test_456',
        'email': 'lead@company.com',
        'displayName': 'Lead GIS',
        'contactPhone': '+62812345678',
        'role': 'USER',
        'customerId': 'cust_001',
        'activeLicenseId': 'lic_999',
        'createdAt': now.toIso8601String(),
        'updatedAt': now.toIso8601String(),
      };

      final profile = UserProfile.fromMap('usr_test_456', map);
      expect(profile.userId, equals('usr_test_456'));
      expect(profile.email, equals('lead@company.com'));
      expect(profile.customerId, equals('cust_001'));
      expect(profile.activeLicenseId, equals('lic_999'));
      expect(profile.role, equals('USER'));
    });
  });
}
