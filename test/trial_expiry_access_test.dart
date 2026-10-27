import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/material.dart';
import 'package:geotrack/features/auth/presentation/screens/trial_request_screen.dart';
import 'package:geotrack/features/auth/presentation/widgets/trial_access_boundary.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/auth/data/license_repository.dart';
import 'package:geotrack/features/auth/data/trial_request_repository.dart';
import 'package:geotrack/features/auth/domain/models/device_model.dart';
import 'package:geotrack/features/auth/domain/models/license_model.dart';
import 'package:geotrack/features/auth/domain/models/trial_request.dart';
import 'package:geotrack/features/auth/domain/models/user_profile.dart';
import 'package:geotrack/features/auth/domain/providers/auth_providers.dart';
import 'package:geotrack/features/auth/domain/services/offline_entitlement_service.dart';
import 'package:geotrack/features/auth/domain/services/device_identity_service.dart';

class VerifiedUser extends Fake implements User {
  @override
  String get uid => 'user1';
  @override
  bool get emailVerified => true;
  @override
  String get email => 'user@example.com';
}

class LicenseFeed extends Fake implements LicenseRepository {
  final feeds = <String, StreamController<LicenseModel?>>{};
  @override
  Stream<LicenseModel?> watchLicense(String id) => feeds
      .putIfAbsent(id, () => StreamController<LicenseModel?>.broadcast())
      .stream;
}

final expiry = DateTime.utc(2026, 10, 27, 12);

LicenseModel license({
  String id = 'old',
  DateTime? end,
  String user = 'user1',
}) => LicenseModel(
  licenseId: id,
  licenseKey: 'key',
  customerId: 'customer1',
  userId: user,
  expiresAt: end ?? expiry,
);

TrialRequest request(
  String id,
  String status, {
  String? licenseId,
  DateTime? at,
}) => TrialRequest(
  requestId: id,
  userId: 'user1',
  contactEmail: 'user@example.com',
  customerName: 'Customer',
  estateName: 'Estate',
  contactPerson: 'User',
  contactPhone: '1',
  purpose: 'Survey',
  requestedDurationDays: 1,
  deviceInfo: const {},
  status: status,
  licenseId: licenseId,
  requestedAt: at,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'trial is invalid exactly at its expiry; commercial no-end remains valid',
    () {
      expect(
        license().isValidAt(expiry.subtract(const Duration(microseconds: 1))),
        isTrue,
      );
      expect(license().isValidAt(expiry), isFalse);
      expect(
        license().isValidAt(expiry.add(const Duration(seconds: 1))),
        isFalse,
      );
      expect(
        const LicenseModel(
          licenseId: 'c',
          licenseKey: '',
          customerId: '',
          userId: 'user1',
          type: 'COMMERCIAL',
        ).isValidAt(expiry),
        isTrue,
      );
    },
  );

  test(
    'latest request is selected beyond the former arbitrary five-item limit',
    () {
      final requests = List.generate(
        9,
        (i) => request(
          'req_${1000 + i}_user',
          i == 8 ? 'PENDING_APPROVAL' : 'APPROVED',
          at: DateTime.fromMillisecondsSinceEpoch(1000 + i),
        ),
      );
      expect(
        TrialRequestRepository.newestFirst(requests.reversed).first.status,
        'PENDING_APPROVAL',
      );
      // Pending server timestamp uses the existing client-generated request ID.
      requests.add(request('req_2000_user', 'PENDING_APPROVAL'));
      expect(
        TrialRequestRepository.newestFirst(requests).first.requestId,
        'req_2000_user',
      );
    },
  );

  test(
    'deadline automatically blocks without another Firestore update',
    () async {
      final end = DateTime.now().add(const Duration(milliseconds: 300));
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(VerifiedUser())),
          currentUserProfileProvider.overrideWith(
            (ref) => Stream.value(
              const UserProfile(
                userId: 'user1',
                email: 'user@example.com',
                displayName: 'User',
                contactPhone: '',
                activeLicenseId: 'old',
              ),
            ),
          ),
          currentLicenseProvider.overrideWith(
            (ref) => Stream.value(license(end: end)),
          ),
          currentTrialRequestProvider.overrideWith((ref) => Stream.value(null)),
          currentDeviceProvider.overrideWith((ref) => Stream.value(null)),
          offlineEntitlementVerificationProvider.overrideWith(
            (ref) async => EntitlementVerificationResult.noCache,
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(appGateStatusProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        container.read(appGateStatusProvider),
        AppGateStatus.licenseActive,
      );
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(container.read(appGateStatusProvider), AppGateStatus.trialExpired);
    },
  );

  testWidgets('rejected renewal can actually open a new request form', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appGateStatusProvider.overrideWith(
            (ref) => AppGateStatus.trialRejected,
          ),
          authStateProvider.overrideWith((ref) => Stream.value(VerifiedUser())),
          currentTrialRequestProvider.overrideWith(
            (ref) => Stream.value(request('req_1_user', 'REJECTED')),
          ),
        ],
        child: const MaterialApp(home: TrialRequestScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajukan Permohonan Baru'));
    await tester.pumpAndSettle();
    expect(find.byType(Form), findsOneWidget);
    expect(find.text('Permohonan Ditolak'), findsNothing);
  });

  testWidgets('expiry covers a route opened above the main screen', (
    tester,
  ) async {
    final access = StateProvider<AppGateStatus>(
      (ref) => AppGateStatus.licenseActive,
    );
    final container = ProviderContainer(
      overrides: [
        appGateStatusProvider.overrideWith((ref) => ref.watch(access)),
        authStateProvider.overrideWith((ref) => Stream.value(VerifiedUser())),
        currentLicenseProvider.overrideWith((ref) => Stream.value(license())),
        currentTrialRequestProvider.overrideWith(
          (ref) =>
              Stream.value(request('req_1_user', 'APPROVED', licenseId: 'old')),
        ),
        offlineEntitlementVerificationProvider.overrideWith(
          (ref) async => EntitlementVerificationResult.noCache,
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (_, child) => TrialAccessBoundary(child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const Scaffold(body: Text('Sensitive export page')),
                  ),
                ),
                child: const Text('Open data'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open data'));
    await tester.pumpAndSettle();
    expect(find.text('Sensitive export page'), findsOneWidget);
    container.read(access.notifier).state = AppGateStatus.trialExpired;
    await tester.pumpAndSettle();
    expect(find.text('Sensitive export page'), findsNothing);
    expect(find.textContaining('Masa trial telah berakhir'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'new online cache is used when the license stream later fails',
    () async {
      DeviceIdentityService.resetForTesting();
      SharedPreferences.setMockInitialValues({
        DeviceIdentityService.prefKey: '11111111-2222-4333-8444-555555555555',
      });
      FlutterSecureStorage.setMockInitialValues({});
      final feed = LicenseFeed();
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(VerifiedUser())),
          currentUserProfileProvider.overrideWith(
            (ref) => Stream.value(
              const UserProfile(
                userId: 'user1',
                email: 'user@example.com',
                displayName: 'User',
                contactPhone: '',
                activeLicenseId: 'old',
              ),
            ),
          ),
          currentTrialRequestProvider.overrideWith((ref) => Stream.value(null)),
          currentDeviceProvider.overrideWith((ref) => Stream.value(null)),
          licenseRepositoryProvider.overrideWithValue(feed),
          installationIdProvider.overrideWith(
            (ref) async => '11111111-2222-4333-8444-555555555555',
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        for (final controller in feed.feeds.values) {
          await controller.close();
        }
      });
      container.listen(appGateStatusProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 10));
      feed.feeds['old']!.add(
        license(end: DateTime.now().add(const Duration(days: 1))),
      );
      for (var attempt = 0; attempt < 80; attempt++) {
        if (container
                .read(offlineEntitlementVerificationProvider)
                .value
                ?.isValid ==
            true) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(
        container.read(offlineEntitlementVerificationProvider).value?.isValid,
        isTrue,
      );
      feed.feeds['old']!.addError(StateError('network disconnected'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        container.read(appGateStatusProvider),
        AppGateStatus.licenseActive,
      );
    },
  );

  group('real app gate decisions', () {
    final profileInput = StateProvider<UserProfile?>((ref) => null);
    final trialInput = StateProvider<TrialRequest?>((ref) => null);
    late LicenseFeed feed;
    late ProviderContainer container;
    late DateTime now;

    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    UserProfile profile(String? id) => UserProfile(
      userId: 'user1',
      email: 'user@example.com',
      displayName: 'User',
      contactPhone: '',
      activeLicenseId: id,
    );

    setUp(() async {
      now = expiry.subtract(const Duration(hours: 1));
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});

      feed = LicenseFeed();
      container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(VerifiedUser())),
          currentUserProfileProvider.overrideWith(
            (ref) => Stream.value(ref.watch(profileInput)),
          ),
          currentTrialRequestProvider.overrideWith(
            (ref) => Stream.value(ref.watch(trialInput)),
          ),
          licenseRepositoryProvider.overrideWithValue(feed),
          installationIdProvider.overrideWith(
            (ref) async => '11111111-2222-4333-8444-555555555555',
          ),
          currentDeviceProvider.overrideWith(
            (ref) => Stream<DeviceModel?>.value(null),
          ),
          offlineEntitlementVerificationProvider.overrideWith(
            (ref) async => EntitlementVerificationResult.noCache,
          ),
          licenseAccessTimeProvider.overrideWith((ref) => now),
        ],
      );
      container.listen(appGateStatusProvider, (_, _) {});
      await settle();
    });

    tearDown(() async {
      container.dispose();

      for (final controller in feed.feeds.values) {
        await controller.close();
      }
    });

    test(
      'APPROVED waits for an actual valid license, missing/error never unlock',
      () async {
        container.read(profileInput.notifier).state = profile(null);
        container.read(trialInput.notifier).state = request(
          'req_1_user',
          'APPROVED',
          licenseId: 'old',
        );
        await settle();
        expect(container.read(appGateStatusProvider), AppGateStatus.loading);
        feed.feeds['old']!.add(null);
        await settle();
        expect(container.read(appGateStatusProvider), AppGateStatus.noLicense);
        feed.feeds['old']!.addError(StateError('unavailable'));
        await settle();
        expect(container.read(appGateStatusProvider), AppGateStatus.noLicense);
        feed.feeds['old']!.add(license());
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.licenseActive,
        );
      },
    );

    test(
      'expiry -> renewal pending -> rejected -> new approval restores access',
      () async {
        container.read(profileInput.notifier).state = profile('old');
        container.read(trialInput.notifier).state = request(
          'req_1_user',
          'APPROVED',
          licenseId: 'old',
        );
        await settle();
        feed.feeds['old']!.add(license());
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.licenseActive,
        );
        now = expiry;
        container.invalidate(licenseAccessTimeProvider);
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.trialExpired,
        );
        container.read(trialInput.notifier).state = request(
          'req_2_user',
          'PENDING_APPROVAL',
        );
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.trialPending,
        );
        container.read(trialInput.notifier).state = request(
          'req_2_user',
          'REJECTED',
        );
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.trialRejected,
        );
        container.read(trialInput.notifier).state = request(
          'req_3_user',
          'APPROVED',
          licenseId: 'new',
        );
        container.read(profileInput.notifier).state = profile('new');
        await settle();
        expect(
          container.read(appGateStatusProvider),
          isNot(AppGateStatus.licenseActive),
        );
        feed.feeds['new']!.add(
          license(id: 'new', end: expiry.add(const Duration(days: 1))),
        );
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.licenseActive,
        );
      },
    );

    test(
      'APPROVED expired license and another user license cannot unlock',
      () async {
        now = expiry;
        container.invalidate(licenseAccessTimeProvider);
        container.read(profileInput.notifier).state = profile(null);
        container.read(trialInput.notifier).state = request(
          'req_1_user',
          'APPROVED',
          licenseId: 'old',
        );
        await settle();
        feed.feeds['old']!.add(license());
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.trialExpired,
        );
        feed.feeds['old']!.add(
          license(user: 'other', end: expiry.add(const Duration(days: 1))),
        );
        await settle();
        expect(container.read(appGateStatusProvider), AppGateStatus.noLicense);
      },
    );
  });
}
