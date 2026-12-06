import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geotrack/core/network/central_api_client.dart';
import 'package:geotrack/features/auth/data/auth_repository.dart';
import 'package:geotrack/features/auth/data/trial_request_repository.dart';
import 'package:geotrack/features/auth/data/workspace_repository.dart';
import 'package:geotrack/features/auth/domain/models/auth_session.dart';
import 'package:geotrack/features/auth/domain/models/customer_workspace.dart';
import 'package:geotrack/features/auth/domain/models/license_model.dart';
import 'package:geotrack/features/auth/domain/models/trial_request.dart';
import 'package:geotrack/features/auth/domain/providers/auth_providers.dart';
import 'package:geotrack/features/auth/domain/services/offline_entitlement_service.dart';
import 'package:geotrack/features/auth/presentation/screens/app_gate_screen.dart';
import 'package:geotrack/features/auth/presentation/widgets/trial_access_boundary.dart';

AuthUser sessionUser(String uid) => AuthUser(
      id: uid,
      email: '$uid@example.com',
      displayName: 'Test $uid',
      emailVerified: true,
    );

class SessionAuth extends Fake implements AuthRepository {
  AuthUser? current = sessionUser('user-a');
  final events = StreamController<AuthUser?>.broadcast();

  @override
  Stream<AuthUser?> get authStateChanges => Stream<AuthUser?>.multi((output) {
        output.add(current);
        final subscription = events.stream.listen(output.add);
        output.onCancel = subscription.cancel;
      });

  void emit(AuthUser? user) {
    current = user;
    events.add(user);
  }

  @override
  Future<void> signOut() async {
    emit(null);
  }

  @override
  Future<void> dispose() async {}
}

class SessionWorkspaces extends Fake implements WorkspaceRepository {
  bool fail = false;
  int calls = 0;

  @override
  Future<CustomerWorkspace?> fetchWorkspace() async {
    calls++;
    if (fail) {
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'offline',
      );
    }
    return CustomerWorkspace(
      organizationId: 'org-1',
      customerName: 'Kebun Demo',
      status: 'ACTIVE',
      licenseId: 'license-1',
      licenseStatus: 'ACTIVE',
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );
  }
}

class SessionTrials extends Fake implements TrialRequestRepository {
  @override
  Future<TrialRequest?> fetchCurrentTrialRequest() async => null;
}

LicenseModel activeLicense(String uid) => LicenseModel(
      licenseId: 'license-$uid',
      licenseKey: 'test',
      customerId: 'customer',
      userId: uid,
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test(
    'workspace re-fetches on relogin and user switch updates license userId',
    () async {
      final auth = SessionAuth();
      final workspaces = SessionWorkspaces();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          workspaceRepositoryProvider.overrideWithValue(workspaces),
          trialRequestRepositoryProvider.overrideWithValue(SessionTrials()),
          installationIdProvider.overrideWith(
            (ref) async => '11111111-2222-4333-8444-555555555555',
          ),
          offlineEntitlementVerificationProvider.overrideWith(
            (ref) async => EntitlementVerificationResult.noCache,
          ),
        ],
      );
      container.listen(appGateStatusProvider, (_, _) {});
      try {
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.licenseActive,
        );
        expect(
          container.read(currentLicenseProvider).valueOrNull!.userId,
          'user-a',
        );
        final firstCalls = workspaces.calls;

        auth.emit(null);
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.unauthenticated,
        );

        auth.emit(sessionUser('user-b'));
        await settle();
        expect(workspaces.calls, greaterThan(firstCalls));
        expect(
          container.read(currentLicenseProvider).valueOrNull!.userId,
          'user-b',
        );
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.licenseActive,
        );

        // Network error with no offline cache blocks access cleanly.
        workspaces.fail = true;
        container.invalidate(currentWorkspaceProvider);
        await settle();
        expect(container.read(appGateStatusProvider), AppGateStatus.noLicense);
      } finally {
        container.dispose();
        await auth.events.close();
      }
    },
  );

  testWidgets(
    'offline valid license survives workspace network error at the root boundary',
    (tester) async {
      final saved = activeLicense('user-a');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(
              (ref) => Stream.value(sessionUser('user-a')),
            ),
            currentWorkspaceProvider.overrideWith(
              (ref) => Future.error(
                const ApiException(code: 'NETWORK_ERROR', message: 'offline'),
              ),
            ),
            offlineEntitlementVerificationProvider.overrideWith(
              (ref) async => EntitlementVerificationResult(
                isValid: true,
                status: EntitlementStatus.valid,
                message: 'Valid',
                license: saved,
                effectiveValidUntil: saved.expiresAt,
              ),
            ),
          ],
          child: MaterialApp(
            builder: (_, child) => TrialAccessBoundary(child: child!),
            home: const Scaffold(body: Text('Session ready')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.text('Session ready'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a pending access check offers recovery after 15 seconds without unlocking',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appGateStatusProvider.overrideWith((ref) => AppGateStatus.loading),
          ],
          child: const MaterialApp(home: AppGateScreen()),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pump();
      await tester.pump(const Duration(seconds: 16));
      expect(find.text('Coba lagi'), findsOneWidget);
      expect(find.text('Keluar akun'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.tap(find.text('Coba lagi'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Session ready'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
