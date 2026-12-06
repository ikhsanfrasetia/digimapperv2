import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/core/network/central_api_client.dart';
import 'package:geotrack/features/auth/data/trial_request_repository.dart';
import 'package:geotrack/features/auth/data/workspace_repository.dart';
import 'package:geotrack/features/auth/domain/models/auth_session.dart';
import 'package:geotrack/features/auth/domain/models/customer_workspace.dart';
import 'package:geotrack/features/auth/domain/models/license_model.dart';
import 'package:geotrack/features/auth/domain/models/trial_request.dart';
import 'package:geotrack/features/auth/domain/providers/auth_providers.dart';
import 'package:geotrack/features/auth/domain/services/device_identity_service.dart';
import 'package:geotrack/features/auth/domain/services/offline_entitlement_service.dart';
import 'package:geotrack/features/auth/presentation/screens/trial_request_screen.dart';
import 'package:geotrack/features/auth/presentation/widgets/trial_access_boundary.dart';

AuthUser verifiedUser() => const AuthUser(
      id: 'user1',
      email: 'user@example.com',
      displayName: 'User',
      accountType: 'PERSONAL',
      emailVerified: true,
    );

final expiry = DateTime.utc(2026, 10, 27, 12);

LicenseModel license({
  String id = 'old',
  DateTime? end,
  String user = 'user1',
}) =>
    LicenseModel(
      licenseId: id,
      licenseKey: 'key',
      customerId: 'customer1',
      userId: user,
      expiresAt: end ?? expiry,
    );

CustomerWorkspace workspace({
  String id = 'org1',
  String licenseId = 'old',
  String status = 'ACTIVE',
  String licenseStatus = 'ACTIVE',
  DateTime? end,
}) =>
    CustomerWorkspace(
      organizationId: id,
      customerName: 'PT Kebun Demo',
      status: status,
      licenseId: licenseId,
      licenseType: 'TRIAL',
      licenseStatus: licenseStatus,
      expiresAt: end ?? expiry,
    );

TrialRequest request(
  String id,
  String status, {
  String? licenseId,
  String? decisionReason,
  DateTime? at,
}) =>
    TrialRequest(
      requestId: id,
      userId: 'user1',
      contactEmail: 'user@example.com',
      customerName: 'Customer',
      estateName: 'Estate',
      contactPerson: 'User',
      contactPhone: '+62812345678',
      purpose: 'Survey',
      requestedDurationDays: 14,
      status: status,
      licenseId: licenseId,
      decisionReason: decisionReason,
      requestedAt: at,
    );

class FakeWorkspaceRepository extends Fake implements WorkspaceRepository {
  Future<CustomerWorkspace?> Function()? handler;

  @override
  Future<CustomerWorkspace?> fetchWorkspace() async {
    return handler != null ? await handler!() : null;
  }
}

class FakeTrialRequestRepository extends Fake implements TrialRequestRepository {
  Future<TrialRequest?> Function()? currentHandler;

  @override
  Future<TrialRequest?> fetchCurrentTrialRequest() async {
    return currentHandler != null ? await currentHandler!() : null;
  }
}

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
    'deadline automatically blocks without another backend call',
    () async {
      final end = DateTime.now().add(const Duration(milliseconds: 300));
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(verifiedUser())),
          currentWorkspaceProvider.overrideWith(
            (ref) async => workspace(end: end),
          ),
          currentTrialRequestProvider.overrideWith((ref) async => null),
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
          authStateProvider.overrideWith((ref) => Stream.value(verifiedUser())),
          currentTrialRequestProvider.overrideWith(
            (ref) async => request(
              'req_1_user',
              'REJECTED',
              decisionReason: 'Dokumen kurang',
            ),
          ),
        ],
        child: const MaterialApp(home: TrialRequestScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Dokumen kurang'), findsOneWidget);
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
        authStateProvider.overrideWith((ref) => Stream.value(verifiedUser())),
        currentWorkspaceProvider.overrideWith((ref) async => workspace()),
        currentTrialRequestProvider.overrideWith(
          (ref) async => request('req_1_user', 'APPROVED', licenseId: 'old'),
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
    'new online cache is used when workspace fetch later fails offline',
    () async {
      DeviceIdentityService.resetForTesting();
      SharedPreferences.setMockInitialValues({
        DeviceIdentityService.prefKey: '11111111-2222-4333-8444-555555555555',
      });
      FlutterSecureStorage.setMockInitialValues({});

      final wsRepo = FakeWorkspaceRepository();
      var online = true;
      wsRepo.handler = () async {
        if (!online) {
          throw const ApiException(code: 'NETWORK_ERROR', message: 'offline');
        }
        return workspace(end: DateTime.now().add(const Duration(days: 1)));
      };

      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(verifiedUser())),
          workspaceRepositoryProvider.overrideWithValue(wsRepo),
          trialRequestRepositoryProvider.overrideWithValue(
            FakeTrialRequestRepository(),
          ),
          installationIdProvider.overrideWith(
            (ref) async => '11111111-2222-4333-8444-555555555555',
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(appGateStatusProvider, (_, _) {});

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
      expect(
        container.read(appGateStatusProvider),
        AppGateStatus.licenseActive,
      );

      online = false;
      container.invalidate(currentWorkspaceProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        container.read(appGateStatusProvider),
        AppGateStatus.licenseActive,
      );
    },
  );

  group('real app gate decisions', () {
    final workspaceInput = StateProvider<CustomerWorkspace?>((ref) => null);
    final trialInput = StateProvider<TrialRequest?>((ref) => null);
    late ProviderContainer container;
    late DateTime now;

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    setUp(() async {
      now = expiry.subtract(const Duration(hours: 1));
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});

      container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(verifiedUser())),
          currentWorkspaceProvider.overrideWith(
            (ref) async => ref.watch(workspaceInput),
          ),
          currentTrialRequestProvider.overrideWith(
            (ref) async => ref.watch(trialInput),
          ),
          installationIdProvider.overrideWith(
            (ref) async => '11111111-2222-4333-8444-555555555555',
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

    tearDown(() {
      container.dispose();
    });

    test(
      'no workspace + no trial -> noLicense; active workspace unlocks',
      () async {
        expect(container.read(appGateStatusProvider), AppGateStatus.noLicense);
        container.read(workspaceInput.notifier).state = workspace();
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.licenseActive,
        );
      },
    );

    test(
      'expiry -> renewal pending -> rejected -> new active workspace restores access',
      () async {
        container.read(workspaceInput.notifier).state = workspace();
        container.read(trialInput.notifier).state = request(
          'req_1_user',
          'APPROVED',
          licenseId: 'old',
        );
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
          decisionReason: 'Perlu verifikasi tambahan',
        );
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.trialRejected,
        );

        container.read(workspaceInput.notifier).state = workspace(
          licenseId: 'new',
          end: expiry.add(const Duration(days: 1)),
        );
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.licenseActive,
        );
      },
    );
  });
}
