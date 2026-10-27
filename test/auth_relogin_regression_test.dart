import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geotrack/features/auth/data/auth_repository.dart';
import 'package:geotrack/features/auth/data/device_repository.dart';
import 'package:geotrack/features/auth/data/license_repository.dart';
import 'package:geotrack/features/auth/data/trial_request_repository.dart';
import 'package:geotrack/features/auth/data/user_profile_repository.dart';
import 'package:geotrack/features/auth/domain/models/device_model.dart';
import 'package:geotrack/features/auth/domain/models/license_model.dart';
import 'package:geotrack/features/auth/domain/models/trial_request.dart';
import 'package:geotrack/features/auth/domain/models/user_profile.dart';
import 'package:geotrack/features/auth/domain/providers/auth_providers.dart';
import 'package:geotrack/features/auth/domain/services/offline_entitlement_service.dart';
import 'package:geotrack/features/auth/presentation/screens/app_gate_screen.dart';
import 'package:geotrack/features/auth/presentation/widgets/trial_access_boundary.dart';

class SessionUser extends Fake implements User {
  @override
  final String uid;
  SessionUser(this.uid);
  @override
  bool get emailVerified => true;
}

class SessionAuth extends Fake implements AuthRepository {
  User? current = SessionUser('user-a');
  final events = StreamController<User?>.broadcast();
  @override
  Stream<User?> get authStateChanges => Stream<User?>.multi((output) {
    output.add(current);
    final subscription = events.stream.listen(output.add);
    output.onCancel = subscription.cancel;
  });
  void emit(User? user) {
    current = user;
    events.add(user);
  }
}

class SessionProfiles extends Fake implements UserProfileRepository {
  bool fail = false;
  @override
  Stream<UserProfile?> watchUserProfile(String uid) => fail
      ? Stream.error(StateError('permission-denied'))
      : Stream.value(
          UserProfile(
            userId: uid,
            email: 'test@example.com',
            displayName: 'Test',
            contactPhone: '',
            activeLicenseId: 'license-$uid',
          ),
        );
}

LicenseModel activeLicense(String uid) => LicenseModel(
  licenseId: 'license-$uid',
  licenseKey: 'test',
  customerId: 'customer',
  userId: uid,
  expiresAt: DateTime.now().add(const Duration(days: 1)),
);

class SessionLicenses extends Fake implements LicenseRepository {
  @override
  Stream<LicenseModel?> watchLicense(String id) =>
      Stream.value(activeLicense(id.substring('license-'.length)));
}

class SessionTrials extends Fake implements TrialRequestRepository {
  @override
  Stream<List<TrialRequest>> watchUserTrialRequests(String uid) =>
      Stream.value([]);
}

class SessionDevices extends Fake implements DeviceRepository {
  int subscriptions = 0;
  bool fail = true;
  @override
  Stream<DeviceModel?> watchDevice(String installationId) {
    subscriptions++;
    return fail
        ? Stream.error(StateError('permission-denied'))
        : Stream.value(null);
  }
}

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
    'device permission error does not throw; listener restarts after same-user login',
    () async {
      final auth = SessionAuth();
      final devices = SessionDevices();
      final profiles = SessionProfiles();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          userProfileRepositoryProvider.overrideWithValue(profiles),
          licenseRepositoryProvider.overrideWithValue(SessionLicenses()),
          trialRequestRepositoryProvider.overrideWithValue(SessionTrials()),
          deviceRepositoryProvider.overrideWithValue(devices),
          installationIdProvider.overrideWith(
            (ref) async => 'test-installation',
          ),
          // This scenario exercises auth/Firestore subscriptions, not secure storage.
          offlineEntitlementVerificationProvider.overrideWith(
            (ref) async => EntitlementVerificationResult.noCache,
          ),
        ],
      );
      container.listen(appGateStatusProvider, (_, _) {});
      try {
        await settle();
        expect(container.read(currentDeviceProvider).hasError, isTrue);
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.licenseActive,
        );
        final subscriptions = devices.subscriptions;
        auth.emit(null);
        await settle();
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.unauthenticated,
        );
        devices.fail = false;
        auth.emit(SessionUser('user-a'));
        await settle();
        expect(devices.subscriptions, greaterThan(subscriptions));
        expect(container.read(currentDeviceProvider).hasError, isFalse);
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.licenseActive,
        );
        auth.emit(null);
        await settle();
        auth.emit(SessionUser('user-b'));
        await settle();
        expect(
          container.read(currentLicenseProvider).valueOrNull!.userId,
          'user-b',
        );
        expect(
          container.read(appGateStatusProvider),
          AppGateStatus.licenseActive,
        );
        profiles.fail = true;
        container.invalidate(currentUserProfileProvider);
        await settle();
        expect(container.read(appGateStatusProvider), AppGateStatus.noLicense);
      } finally {
        container.dispose();
        await auth.events.close();
      }
    },
  );

  testWidgets(
    'offline valid license survives license stream error at the root boundary',
    (tester) async {
      final saved = activeLicense('user-a');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(
              (ref) => Stream.value(SessionUser('user-a')),
            ),
            currentUserProfileProvider.overrideWith(
              (ref) => Stream.value(
                const UserProfile(
                  userId: 'user-a',
                  email: 'test@example.com',
                  displayName: 'Test',
                  contactPhone: '',
                  activeLicenseId: 'license-user-a',
                ),
              ),
            ),
            currentLicenseProvider.overrideWith(
              (ref) => Stream.error(StateError('network error')),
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
