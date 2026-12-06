import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/domain/models/trial_request.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TrialRequest Model & Central API Schema Tests', () {
    test('1. toApiCreatePayload matches Central Backend POST /trial-requests schema', () {
      const request = TrialRequest(
        accountType: 'enterprise',
        customerName: 'PT Sawit Makmur',
        estateName: 'Estate Bangun',
        contactPerson: 'Budi Santoso',
        contactPhone: '+628123456789',
        purpose: 'Pemetaan blok batas kebun',
        requestedDurationDays: 14,
      );

      final map = request.toApiCreatePayload();

      expect(
        map.keys.toSet(),
        equals({
          'account_type',
          'customer_name',
          'estate_name',
          'contact_person',
          'contact_phone',
          'purpose',
          'requested_duration_days',
        }),
      );
      expect(map['account_type'], equals('ENTERPRISE'));
      expect(map['customer_name'], equals('PT Sawit Makmur'));
      expect(map['estate_name'], equals('Estate Bangun'));
      expect(map['contact_person'], equals('Budi Santoso'));
      expect(map['contact_phone'], equals('+628123456789'));
      expect(map['purpose'], equals('Pemetaan blok batas kebun'));
      expect(map['requested_duration_days'], equals(14));
    });

    test('2. fromApiJson correctly deserializes trial request status, decision_reason, and timestamps', () {
      final now = DateTime.utc(2026, 12, 5, 10, 0);
      final map = {
        'data': {
          'id': 'req_777',
          'user_id': 'usr_777',
          'contact_email': 'test@corp.com',
          'account_type': 'ENTERPRISE',
          'customer_name': 'PT Kebun Indah',
          'estate_name': 'Estate Barat',
          'contact_person': 'Agus',
          'contact_phone': '+62899112233',
          'purpose': 'Sensus dan batas',
          'requested_duration_days': 60,
          'created_at': now.toIso8601String(),
          'status': 'REJECTED',
          'decision_reason': 'Dokumen perusahaan kurang lengkap',
          'organization_id': 'org_111',
          'license_id': 'lic_222',
        },
      };

      final req = TrialRequest.fromApiJson(map);
      expect(req.requestId, equals('req_777'));
      expect(req.accountType, equals('ENTERPRISE'));
      expect(req.status, equals('REJECTED'));
      expect(req.isRejected, isTrue);
      expect(req.decisionReason, equals('Dokumen perusahaan kurang lengkap'));
      expect(req.rejectionReason, equals('Dokumen perusahaan kurang lengkap'));
      expect(req.organizationId, equals('org_111'));
      expect(req.licenseId, equals('lic_222'));
      expect(req.requestedDurationDays, equals(60));
    });
  });
}
