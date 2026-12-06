import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geotrack/core/network/api_config.dart';
import 'package:geotrack/core/network/central_api_client.dart';
import 'package:geotrack/features/auth/data/auth_repository.dart';
import 'package:geotrack/features/auth/data/auth_session_storage.dart';
import 'package:geotrack/features/auth/data/trial_request_repository.dart';
import 'package:geotrack/features/auth/data/workspace_repository.dart';
import 'package:geotrack/features/auth/domain/models/auth_session.dart';
import 'package:geotrack/features/auth/domain/models/license_model.dart';
import 'package:geotrack/features/auth/domain/models/trial_request.dart';
import 'package:geotrack/features/auth/domain/providers/auth_providers.dart';
import 'package:geotrack/features/auth/domain/services/device_identity_service.dart';
import 'package:geotrack/features/auth/domain/services/device_metadata_service.dart';
import 'package:geotrack/features/auth/domain/services/offline_entitlement_service.dart';
import 'package:geotrack/features/auth/presentation/screens/email_verification_screen.dart';
import 'package:geotrack/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:geotrack/features/auth/presentation/screens/login_screen.dart';
import 'package:geotrack/features/auth/presentation/screens/register_screen.dart';
import 'package:geotrack/features/auth/presentation/screens/trial_request_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const installId = '11111111-2222-4333-8444-555555555555';

  setUp(() {
    DeviceIdentityService.resetForTesting();
    DeviceMetadataService.resetForTesting();
    SharedPreferences.setMockInitialValues({
      DeviceIdentityService.prefKey: installId,
    });
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('CentralApiClient & Auth/Trial/Workspace Repositories', () {
    test('injects X-Device-Installation-Id, handles register/verify/forgot/reset/login/refresh', () async {
      final recorded = <ApiHttpRequest>[];
      var refreshCount = 0;

      final storage = AuthSessionStorage();
      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'http://server.local:3000/api/v1'),
        sessionStorage: storage,
        installationIdReader: () async => installId,
        transport: (req) async {
          recorded.add(req);
          final path = req.uri.path;
          if (path.endsWith('/auth/register')) {
            return const ApiHttpResponse(statusCode: 201, body: '{"ok":true}');
          }
          if (path.endsWith('/auth/resend-verification')) {
            return const ApiHttpResponse(statusCode: 200, body: '{"ok":true}');
          }
          if (path.endsWith('/auth/verify-email')) {
            return const ApiHttpResponse(statusCode: 200, body: '{"ok":true}');
          }
          if (path.endsWith('/auth/forgot-password')) {
            return const ApiHttpResponse(statusCode: 200, body: '{"ok":true}');
          }
          if (path.endsWith('/auth/reset-password')) {
            return const ApiHttpResponse(statusCode: 200, body: '{"ok":true}');
          }
          if (path.endsWith('/auth/login')) {
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'access_token': 'access-1',
                'refresh_token': 'refresh-1',
                'user': {
                  'id': 'usr-1',
                  'email': 'budi@sawit.co.id',
                  'display_name': 'Budi',
                  'account_type': 'ENTERPRISE',
                  'email_verified': true,
                },
              }),
            );
          }
          if (path.endsWith('/auth/refresh')) {
            refreshCount++;
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'access_token': 'access-2',
                'refresh_token': 'refresh-2',
                'user': {
                  'id': 'usr-1',
                  'email': 'budi@sawit.co.id',
                  'display_name': 'Budi',
                  'account_type': 'ENTERPRISE',
                  'email_verified': true,
                  'organization_id': 'org-99',
                  'permissions': ['SYNC_PUSH', 'SYNC_PULL'],
                },
              }),
            );
          }
          if (path.endsWith('/customer/workspace')) {
            // Simulate first call 401 -> auto refresh -> second call 200
            if (req.headers['Authorization'] == 'Bearer access-1') {
              return const ApiHttpResponse(statusCode: 401, body: '{"message":"expired"}');
            }
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'organization': {
                  'id': 'org-99',
                  'name': 'PT Sawit Makmur',
                  'account_type': 'ENTERPRISE',
                  'status': 'ACTIVE',
                },
                'subscription': {
                  'id': 'lic-99',
                  'type': 'TRIAL',
                  'status': 'ACTIVE',
                  'expires_at': DateTime.now().add(const Duration(days: 14)).toIso8601String(),
                  'offline_grace_days': 14,
                },
              }),
            );
          }
          if (path.endsWith('/trial-requests') && req.method == 'POST') {
            return ApiHttpResponse(
              statusCode: 201,
              body: jsonEncode({
                'id': 'req-123',
                'status': 'PENDING_APPROVAL',
                'account_type': 'ENTERPRISE',
                'customer_name': 'PT Sawit Makmur',
                'estate_name': 'Estate Utara',
                'contact_person': 'Budi',
                'contact_phone': '+628123456789',
                'purpose': 'Pemetaan blok',
                'requested_duration_days': 14,
              }),
            );
          }
          if (path.endsWith('/trial-requests/current')) {
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'id': 'req-123',
                'status': 'APPROVED',
                'account_type': 'ENTERPRISE',
                'customer_name': 'PT Sawit Makmur',
                'estate_name': 'Estate Utara',
                'contact_person': 'Budi',
                'contact_phone': '+628123456789',
                'purpose': 'Pemetaan blok',
                'requested_duration_days': 14,
                'organization_id': 'org-99',
              }),
            );
          }
          return const ApiHttpResponse(statusCode: 404, body: '{}');
        },
      );

      final authRepo = AuthRepository(apiClient: client, sessionStorage: storage);
      final wsRepo = WorkspaceRepository(apiClient: client);
      final trialRepo = TrialRequestRepository(apiClient: client);

      await authRepo.register(
        email: 'budi@sawit.co.id',
        password: 'SuperSecretPassword123',
        displayName: 'Budi',
        accountType: 'ENTERPRISE',
      );
      final regBody = jsonDecode(recorded.last.body!) as Map<String, dynamic>;
      expect(regBody['account_type'], equals('ENTERPRISE'));
      expect(regBody['display_name'], equals('Budi'));
      expect(recorded.last.headers['X-Device-Installation-Id'], equals(installId));

      await authRepo.resendVerification(email: 'budi@sawit.co.id');
      await authRepo.verifyEmail(token: 'verify-tok-1');
      await authRepo.forgotPassword(email: 'budi@sawit.co.id');
      await authRepo.resetPassword(token: 'reset-tok-1', newPassword: 'NewSuperPassword123');

      final session = await authRepo.signIn(
        email: 'budi@sawit.co.id',
        password: 'NewSuperPassword123',
      );
      final loginReq = recorded.firstWhere((r) => r.uri.path.endsWith('/auth/login'));
      expect((jsonDecode(loginReq.body!) as Map)['client_type'], equals('MOBILE'));
      expect(loginReq.headers['X-Device-Installation-Id'], equals(installId));
      expect(session.user.id, equals('usr-1'));

      // Workspace fetch hits 401 on access-1 -> auto refreshes -> succeeds with access-2
      final workspace = await wsRepo.fetchWorkspace();
      expect(refreshCount, equals(1));
      expect(workspace, isNotNull);
      expect(workspace!.organizationId, equals('org-99'));
      expect(workspace.isActive, isTrue);

      final createdTrial = await trialRepo.submitTrialRequest(
        const TrialRequest(
          accountType: 'ENTERPRISE',
          customerName: 'PT Sawit Makmur',
          estateName: 'Estate Utara',
          contactPerson: 'Budi',
          contactPhone: '+628123456789',
          purpose: 'Pemetaan blok',
          requestedDurationDays: 14,
        ),
      );
      expect(createdTrial.requestId, equals('req-123'));
      expect(createdTrial.isPending, isTrue);

      final currentTrial = await trialRepo.fetchCurrentTrialRequest();
      expect(currentTrial, isNotNull);
      expect(currentTrial!.isApproved, isTrue);
      expect(currentTrial.organizationId, equals('org-99'));

      await authRepo.signOut();
      expect(await storage.readSession(), isNull);
    });
  });

  group('Onboarding & Trial Widget Flows', () {
    testWidgets('RegisterScreen enforces 12-char password and sends PERSONAL/ENTERPRISE', (tester) async {
      final requests = <ApiHttpRequest>[];
      final storage = AuthSessionStorage();
      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'http://localhost:3000/api/v1'),
        sessionStorage: storage,
        installationIdReader: () async => installId,
        transport: (req) async {
          requests.add(req);
          return const ApiHttpResponse(statusCode: 201, body: '{"ok":true}');
        },
      );
      final authRepo = AuthRepository(apiClient: client, sessionStorage: storage);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
          ],
          child: const MaterialApp(home: RegisterScreen()),
        ),
      );

      await tester.tap(find.text('Enterprise'));
      await tester.enterText(find.widgetWithText(TextFormField, 'Nama Lengkap Anda'), 'Andi');
      await tester.enterText(find.widgetWithText(TextFormField, 'nama@perusahaan.com'), 'andi@kebun.id');
      await tester.enterText(find.widgetWithText(TextFormField, 'Minimal 12 karakter'), 'short');
      await tester.enterText(find.widgetWithText(TextFormField, 'Ulangi kata sandi'), 'short');
      await tester.ensureVisible(find.text('Daftar Sekarang'));
      await tester.tap(find.text('Daftar Sekarang'));
      await tester.pump();

      expect(find.text('Kata sandi minimal 12 karakter'), findsOneWidget);
      expect(requests, isEmpty);

      await tester.enterText(find.widgetWithText(TextFormField, 'Minimal 12 karakter'), 'ValidPass12345');
      await tester.enterText(find.widgetWithText(TextFormField, 'Ulangi kata sandi'), 'ValidPass12345');
      await tester.tap(find.text('Daftar Sekarang'));
      await tester.pumpAndSettle();

      expect(requests.length, equals(1));
      final body = jsonDecode(requests.first.body!) as Map<String, dynamic>;
      expect(body['account_type'], equals('ENTERPRISE'));
      expect(body['display_name'], equals('Andi'));
      expect(body['email'], equals('andi@kebun.id'));
    });

    testWidgets('EmailVerificationScreen verifies token and resends email', (tester) async {
      final paths = <String>[];
      final storage = AuthSessionStorage();
      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'http://localhost:3000/api/v1'),
        sessionStorage: storage,
        installationIdReader: () async => installId,
        transport: (req) async {
          paths.add(req.uri.path);
          return const ApiHttpResponse(statusCode: 200, body: '{"ok":true}');
        },
      );
      final authRepo = AuthRepository(apiClient: client, sessionStorage: storage);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
            pendingVerificationEmailProvider.overrideWith((ref) => 'andi@kebun.id'),
          ],
          child: const MaterialApp(home: EmailVerificationScreen()),
        ),
      );

      await tester.tap(find.text('Kirim Ulang Email Verifikasi'));
      await tester.pumpAndSettle();
      expect(paths, contains('/api/v1/auth/resend-verification'));

      await tester.enterText(find.byType(TextField), 'email-token-abc');
      await tester.tap(find.text('Verifikasi Token Email'));
      await tester.pumpAndSettle();
      expect(paths, contains('/api/v1/auth/verify-email'));
    });

    testWidgets('LoginScreen opens ForgotPasswordScreen and ForgotPasswordScreen calls both endpoints', (tester) async {
      final paths = <String>[];
      final storage = AuthSessionStorage();
      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'http://localhost:3000/api/v1'),
        sessionStorage: storage,
        installationIdReader: () async => installId,
        transport: (req) async {
          paths.add(req.uri.path);
          return const ApiHttpResponse(statusCode: 200, body: '{"ok":true}');
        },
      );
      final authRepo = AuthRepository(apiClient: client, sessionStorage: storage);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
          ],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );

      await tester.tap(find.text('Lupa Password?'));
      await tester.pumpAndSettle();
      expect(find.byType(ForgotPasswordScreen), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, 'nama@perusahaan.com'), 'andi@kebun.id');
      await tester.tap(find.text('Kirim Permintaan Reset'));
      await tester.pumpAndSettle();
      expect(paths, contains('/api/v1/auth/forgot-password'));

      // Switched automatically to step 2
      await tester.enterText(find.widgetWithText(TextFormField, 'Tempel token dari email Anda'), 'reset-tok');
      await tester.enterText(find.widgetWithText(TextFormField, 'Minimal 12 karakter'), 'NewPassword1234');
      await tester.enterText(find.widgetWithText(TextFormField, 'Ulangi kata sandi baru'), 'NewPassword1234');
      await tester.ensureVisible(find.text('Simpan Kata Sandi Baru'));
      await tester.tap(find.text('Simpan Kata Sandi Baru'));
      await tester.pumpAndSettle();
      expect(paths, contains('/api/v1/auth/reset-password'));
    });

    testWidgets('TrialRequestScreen pending view Cek Status Persetujuan refreshes token + workspace on APPROVED', (tester) async {
      final paths = <String>[];
      final storage = AuthSessionStorage();
      await storage.saveSession(
        const AuthSession(
          accessToken: 'access-old',
          refreshToken: 'refresh-old',
          user: AuthUser(
            id: 'usr-1',
            email: 'andi@kebun.id',
            displayName: 'Andi',
            accountType: 'ENTERPRISE',
            emailVerified: true,
          ),
        ),
      );

      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'http://localhost:3000/api/v1'),
        sessionStorage: storage,
        installationIdReader: () async => installId,
        transport: (req) async {
          paths.add(req.uri.path);
          if (req.uri.path.endsWith('/trial-requests/current')) {
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'id': 'req-1',
                'status': 'APPROVED',
                'account_type': 'ENTERPRISE',
                'customer_name': 'PT Sawit',
                'estate_name': 'Estate 1',
                'contact_person': 'Andi',
                'contact_phone': '+62812345678',
                'purpose': 'Pemetaan kebun',
                'requested_duration_days': 14,
              }),
            );
          }
          if (req.uri.path.endsWith('/auth/refresh')) {
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'access_token': 'access-new',
                'refresh_token': 'refresh-new',
                'user': {
                  'id': 'usr-1',
                  'email': 'andi@kebun.id',
                  'display_name': 'Andi',
                  'account_type': 'ENTERPRISE',
                  'email_verified': true,
                  'organization_id': 'org-1',
                },
              }),
            );
          }
          if (req.uri.path.endsWith('/customer/workspace')) {
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'organization': {
                  'id': 'org-1',
                  'name': 'PT Sawit',
                  'account_type': 'ENTERPRISE',
                  'status': 'ACTIVE',
                },
                'subscription': {
                  'id': 'lic-1',
                  'type': 'TRIAL',
                  'status': 'ACTIVE',
                  'expires_at': DateTime.now().add(const Duration(days: 14)).toIso8601String(),
                  'offline_grace_days': 14,
                },
              }),
            );
          }
          return const ApiHttpResponse(statusCode: 404, body: '{}');
        },
      );

      final authRepo = AuthRepository(apiClient: client, sessionStorage: storage);
      final trialRepo = TrialRequestRepository(apiClient: client);
      final wsRepo = WorkspaceRepository(apiClient: client);

      // Start with PENDING_APPROVAL in provider, then tap button which hits server returning APPROVED.
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          trialRequestRepositoryProvider.overrideWithValue(trialRepo),
          workspaceRepositoryProvider.overrideWithValue(wsRepo),
          installationIdProvider.overrideWith((ref) async => installId),
          currentTrialRequestProvider.overrideWith(
            (ref) async => const TrialRequest(
              requestId: 'req-1',
              accountType: 'ENTERPRISE',
              customerName: 'PT Sawit',
              estateName: 'Estate 1',
              contactPerson: 'Andi',
              contactPhone: '+62812345678',
              purpose: 'Pemetaan kebun',
              requestedDurationDays: 14,
              status: 'PENDING_APPROVAL',
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: TrialRequestScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cek Status Persetujuan'), findsOneWidget);
      await tester.ensureVisible(find.text('Cek Status Persetujuan'));
      await tester.tap(find.text('Cek Status Persetujuan'));
      await tester.pumpAndSettle();

      expect(paths, contains('/api/v1/trial-requests/current'));
      expect(paths, contains('/api/v1/auth/refresh'));
      expect(paths, contains('/api/v1/customer/workspace'));

      final offlineResult =
          await OfflineEntitlementService().verifyOfflineEntitlement(expectedUserId: 'usr-1');
      expect(offlineResult.isValid, isTrue);
      expect(offlineResult.license?.customerId, equals('org-1'));

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });

    test('TrialRequestRepository fetches PUBLISHED trial packages from GET /public/trial-packages', () async {
      final requests = <ApiHttpRequest>[];
      final storage = AuthSessionStorage();
      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'http://server.local:3000/api/v1'),
        sessionStorage: storage,
        installationIdReader: () async => installId,
        transport: (req) async {
          requests.add(req);
          if (req.uri.path.endsWith('/public/trial-packages')) {
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'data': [
                  {
                    'id': 'pkg-1',
                    'name': 'Starter Kebun',
                    'is_default': false,
                    'status': 'PUBLISHED',
                    'versions': [
                      {'duration_days': 10, 'max_seats': 3, 'status': 'PUBLISHED'},
                      {'duration_days': 99, 'max_seats': 5, 'status': 'DRAFT'},
                    ],
                  },
                  {
                    'id': 'pkg-2',
                    'name': 'Trial Standar',
                    'is_default': true,
                    'status': 'PUBLISHED',
                    'versions': [
                      {'duration_days': 21, 'max_seats': 10, 'status': 'PUBLISHED'},
                    ],
                  },
                  {
                    'id': 'pkg-draft',
                    'name': 'Draft Package',
                    'is_default': false,
                    'status': 'DRAFT',
                    'versions': [
                      {'duration_days': 45, 'max_seats': 20, 'status': 'PUBLISHED'},
                    ],
                  },
                ],
              }),
            );
          }
          return const ApiHttpResponse(statusCode: 404, body: '{}');
        },
      );

      final repo = TrialRequestRepository(apiClient: client);
      final packages = await repo.fetchPublicTrialPackages();

      expect(requests.single.uri.path, '/api/v1/public/trial-packages');
      expect(requests.single.headers.containsKey('Authorization'), isFalse);
      expect(packages.length, 2);
      expect(packages[0].dropdownLabel, 'Starter Kebun (10 Hari)');
      expect(packages[0].durationDays, 10);
      expect(packages[0].maxSeats, 3);
      expect(packages[0].isDefault, isFalse);
      expect(packages[1].dropdownLabel, 'Trial Standar (21 Hari)');
      expect(packages[1].durationDays, 21);
      expect(packages[1].isDefault, isTrue);
    });

    testWidgets('TrialRequestScreen populates dropdown dynamically, auto-selects is_default, and falls back only on failure', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Map<String, dynamic>? submittedPayload;
      final storage = AuthSessionStorage();
      await storage.saveSession(
        const AuthSession(
          accessToken: 'access-valid',
          refreshToken: 'refresh-valid',
          user: AuthUser(
            id: 'usr-1',
            email: 'tester@kebun.id',
            displayName: 'Tester',
            emailVerified: true,
            accountType: 'PERSONAL',
          ),
        ),
      );

      var failPackages = false;
      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'http://server.local:3000/api/v1'),
        sessionStorage: storage,
        installationIdReader: () async => installId,
        transport: (req) async {
          if (req.uri.path.endsWith('/public/trial-packages')) {
            if (failPackages) {
              return const ApiHttpResponse(
                statusCode: 503,
                body: '{"message":"Service unavailable"}',
              );
            }
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'data': [
                  {
                    'id': 'pkg-a',
                    'name': 'Kilat Lapangan',
                    'is_default': false,
                    'status': 'PUBLISHED',
                    'versions': [
                      {'duration_days': 5, 'max_seats': 2, 'status': 'PUBLISHED'},
                    ],
                  },
                  {
                    'id': 'pkg-b',
                    'name': 'Paket Reguler',
                    'is_default': true,
                    'status': 'PUBLISHED',
                    'versions': [
                      {'duration_days': 21, 'max_seats': 8, 'status': 'PUBLISHED'},
                    ],
                  },
                ],
              }),
            );
          }
          if (req.uri.path.endsWith('/trial-requests') && req.method == 'POST') {
            submittedPayload = jsonDecode(req.body!) as Map<String, dynamic>;
            return ApiHttpResponse(
              statusCode: 201,
              body: jsonEncode({
                'id': 'req-dyn-1',
                'status': 'PENDING_APPROVAL',
                ...submittedPayload!,
              }),
            );
          }
          return const ApiHttpResponse(statusCode: 404, body: '{}');
        },
      );

      final authRepo = AuthRepository(apiClient: client, sessionStorage: storage);
      final trialRepo = TrialRequestRepository(apiClient: client);

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          trialRequestRepositoryProvider.overrideWithValue(trialRepo),
          installationIdProvider.overrideWith((ref) async => installId),
          currentTrialRequestProvider.overrideWith((ref) async => null),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: TrialRequestScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Default package (`is_default == true`) is auto-selected in dropdown
      expect(find.text('Paket Reguler (21 Hari)'), findsOneWidget);
      expect(find.text('14 Hari (Default Trial)'), findsNothing);
      expect(find.textContaining('Menggunakan daftar fallback'), findsNothing);

      // Switch to other dynamic package (`Kilat Lapangan (5 Hari)`) and submit
      await tester.ensureVisible(find.text('Paket Reguler (21 Hari)'));
      await tester.tap(find.text('Paket Reguler (21 Hari)'));
      await tester.pumpAndSettle();
      expect(find.text('Kilat Lapangan (5 Hari)'), findsWidgets);
      await tester.tap(find.text('Kilat Lapangan (5 Hari)').last);
      await tester.pumpAndSettle();

      // Fill required fields
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'PT Kebun Nusantara');
      await tester.enterText(fields.at(1), 'Kebun Barat');
      await tester.enterText(fields.at(2), 'Budi Santoso');
      await tester.enterText(fields.at(3), '+628123456789');
      await tester.enterText(fields.at(4), 'Survei pemetaan blok');

      await tester.ensureVisible(find.text('Kirim Permohonan Trial'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kirim Permohonan Trial'));
      await tester.pumpAndSettle();

      expect(submittedPayload, isNotNull);
      expect(submittedPayload!['requested_duration_days'], 5);

      // Verify fallback activates ONLY when `/public/trial-packages` fails
      failPackages = true;
      container.invalidate(publicTrialPackagesProvider);
      final fallbackRes = await container.read(publicTrialPackagesProvider.future);
      expect(fallbackRes.isFallback, isTrue);
      expect(fallbackRes.packages.map((p) => p.durationDays).toList(), [7, 14, 30, 60, 90]);

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });

    test('Re-login with subscription_status=ACTIVE and ends_at resets stale expired cache and unlocks AppGateStatus.licenseActive', () async {
      // Seed an old EXPIRED offline entitlement cache first
      final entitlement = OfflineEntitlementService();
      await entitlement.saveOnlineEntitlement(
        license: LicenseModel(
          licenseId: 'lic-old-expired',
          licenseKey: 'DM-OLD',
          customerId: 'org-1',
          userId: 'usr-approved',
          type: 'TRIAL',
          status: LicenseStatus.expired,
          expiresAt: DateTime.utc(2025, 1, 1),
        ),
        installationId: installId,
      );
      final stale = await entitlement.verifyOfflineEntitlement(
        expectedUserId: 'usr-approved',
      );
      expect(stale.isValid, isFalse);

      final storage = AuthSessionStorage();
      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'http://server.local:3000/api/v1'),
        sessionStorage: storage,
        installationIdReader: () async => installId,
        transport: (req) async {
          if (req.uri.path.endsWith('/auth/login')) {
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'access_token': 'access-approved',
                'refresh_token': 'refresh-approved',
                'user': {
                  'id': 'usr-approved',
                  'email': 'approved@kebun.id',
                  'display_name': 'Approved User',
                  'email_verified': true,
                  'organization_id': 'org-1',
                },
              }),
            );
          }
          if (req.uri.path.endsWith('/customer/workspace')) {
            // Exact shape reported from backend: subscription_status + ends_at
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'data': {
                  'organization_id': 'org-1',
                  'customer_name': 'Kebun Jaya',
                  'subscription_status': 'ACTIVE',
                  'ends_at': '2027-02-03T17:41:47.373Z',
                },
              }),
            );
          }
          if (req.uri.path.endsWith('/trial-requests/current')) {
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'id': 'req-approved',
                'status': 'APPROVED',
                'customer_name': 'Kebun Jaya',
                'estate_name': 'Estate 1',
                'contact_person': 'Budi',
                'contact_phone': '+62812',
                'purpose': 'Survey',
                'requested_duration_days': 60,
              }),
            );
          }
          return const ApiHttpResponse(statusCode: 404, body: '{}');
        },
      );

      final authRepo = AuthRepository(
        apiClient: client,
        sessionStorage: storage,
        entitlementService: entitlement,
      );
      final wsRepo = WorkspaceRepository(apiClient: client);
      final trialRepo = TrialRequestRepository(apiClient: client);

      await authRepo.signIn(
        email: 'approved@kebun.id',
        password: 'password-123456',
      );

      // Verify CustomerWorkspace parses subscription_status + ends_at
      final parsedWs = await wsRepo.fetchWorkspace();
      expect(parsedWs, isNotNull);
      expect(parsedWs!.licenseStatus, 'ACTIVE');
      expect(parsedWs.expiresAt, DateTime.utc(2027, 2, 3, 17, 41, 47, 373));
      expect(parsedWs.isActiveAt(DateTime.utc(2026, 12, 6)), isTrue);

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          workspaceRepositoryProvider.overrideWithValue(wsRepo),
          trialRequestRepositoryProvider.overrideWithValue(trialRepo),
          offlineEntitlementServiceProvider.overrideWithValue(entitlement),
          installationIdProvider.overrideWith((ref) async => installId),
        ],
      );
      addTearDown(container.dispose);
      container.listen(appGateStatusProvider, (_, _) {});

      await container.read(currentWorkspaceProvider.future);
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }

      expect(
        container.read(appGateStatusProvider),
        AppGateStatus.licenseActive,
      );

      // Offline cache was overwritten with the new active expiry
      final refreshedOffline = await entitlement.verifyOfflineEntitlement(
        expectedUserId: 'usr-approved',
      );
      expect(refreshedOffline.isValid, isTrue);
      expect(
        refreshedOffline.license?.expiresAt?.toUtc(),
        DateTime.utc(2027, 2, 3, 17, 41, 47, 373),
      );
    });

    testWidgets('TrialRequestScreen fallback displays actual error diagnostic when /public/trial-packages fails and parses numeric strings', (tester) async {
      // Check numeric string coercion in TrialPackageOption
      final parsedStrings = TrialPackageOption.parseListFromApi({
        'data': [
          {
            'id': 'pkg-str',
            'name': 'Paket String',
            'is_default': 'true',
            'status': 'ACTIVE',
            'versions': [
              {'duration_days': '45', 'max_seats': '12', 'status': 'PUBLISHED'},
            ],
          },
        ],
      });
      expect(parsedStrings.length, 1);
      expect(parsedStrings.single.durationDays, 45);
      expect(parsedStrings.single.maxSeats, 12);
      expect(parsedStrings.single.isDefault, isTrue);
      expect(parsedStrings.single.dropdownLabel, 'Paket String (45 Hari)');

      final storage = AuthSessionStorage();
      await storage.saveSession(
        const AuthSession(
          accessToken: 'access-valid',
          refreshToken: 'refresh-valid',
          user: AuthUser(
            id: 'usr-diag',
            email: 'diag@kebun.id',
            displayName: 'Diag',
            emailVerified: true,
          ),
        ),
      );

      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'http://server.local:3000/api/v1'),
        sessionStorage: storage,
        installationIdReader: () async => installId,
        transport: (req) async {
          if (req.uri.path.endsWith('/public/trial-packages')) {
            return const ApiHttpResponse(
              statusCode: 502,
              body: '{"message":"Bad Gateway from proxy"}',
            );
          }
          return const ApiHttpResponse(statusCode: 404, body: '{}');
        },
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            AuthRepository(apiClient: client, sessionStorage: storage),
          ),
          trialRequestRepositoryProvider.overrideWithValue(
            TrialRequestRepository(apiClient: client),
          ),
          installationIdProvider.overrideWith((ref) async => installId),
          currentTrialRequestProvider.overrideWith((ref) async => null),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: TrialRequestScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Shows fallback + the exact server error diagnostic
      expect(find.textContaining('Bad Gateway from proxy'), findsOneWidget);
      expect(find.text('Default Trial (14 Hari)'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });

    test('DeviceMetadataService builds Android/iOS payloads cleanly, avoids "unknown" serial, and injects X-Device-* headers on login/refresh', () async {
      // Android with valid serial
      final androidDirect = DeviceMetadataService.buildFromAndroid(
        manufacturer: 'Samsung',
        brand: 'samsung',
        model: 'SM-A546E',
        osRelease: '14',
        sdkInt: 34,
        serialNumber: 'R58T1234567',
        androidId: 'abc123androidid',
        fingerprint: 'samsung/a54x/a54x:14/...',
        buildId: 'UP1A.231005.007',
        hardware: 's5e8835',
        appVersion: '1.0.2+3',
        installationId: installId,
      );
      expect(androidDirect.platform, 'ANDROID');
      expect(androidDirect.brand, 'Samsung');
      expect(androidDirect.model, 'SM-A546E');
      expect(androidDirect.osVersion, 'Android 14 (API 34)');
      expect(androidDirect.appVersion, '1.0.2+3');
      expect(androidDirect.serialNumber, 'R58T1234567');

      // Android 10+ restricted serial ("unknown") -> falls back to androidId, never "unknown"
      final androidFallbackId = DeviceMetadataService.buildFromAndroid(
        manufacturer: 'google',
        brand: 'google',
        model: 'sdk_gphone64_x86_64',
        osRelease: '14',
        sdkInt: 34,
        serialNumber: 'unknown',
        androidId: 'f47ac10b58cc4372',
        fingerprint: 'google/sdk_gphone64_x86_64/emu64x:14',
        buildId: 'UE1A.230829',
        hardware: 'ranchu',
        appVersion: '1.0.2+3',
        installationId: installId,
      );
      expect(androidFallbackId.brand, 'Google');
      expect(androidFallbackId.serialNumber, 'f47ac10b58cc4372');

      // Android with both serial="unknown" and androidId=null -> falls back to fingerprint
      final androidFingerprint = DeviceMetadataService.buildFromAndroid(
        manufacturer: 'Xiaomi',
        brand: 'Redmi',
        model: '23076RN8DY',
        osRelease: '13',
        sdkInt: 33,
        serialNumber: 'unknown',
        androidId: null,
        fingerprint: 'Redmi/sky/sky:13/TKQ1',
        buildId: 'TKQ1',
        hardware: 'qcom',
        appVersion: '1.0.2+3',
        installationId: installId,
      );
      expect(androidFingerprint.serialNumber, 'Redmi/sky/sky:13/TKQ1');

      // iOS device metadata
      final iosMeta = DeviceMetadataService.buildFromIos(
        model: 'iPhone',
        utsnameMachine: 'iPhone15,2',
        systemVersion: '17.4',
        identifierForVendor: 'A1B2C3D4-E5F6-7890-ABCD-1234567890AB',
        appVersion: '1.0.2+3',
        installationId: installId,
      );
      expect(iosMeta.platform, 'IOS');
      expect(iosMeta.brand, 'Apple');
      expect(iosMeta.model, 'iPhone15,2');
      expect(iosMeta.osVersion, 'iOS 17.4');
      expect(iosMeta.serialNumber, 'A1B2C3D4-E5F6-7890-ABCD-1234567890AB');

      // Verify all X-Device-* headers & body device_info sent on /auth/login & /auth/refresh
      DeviceMetadataService.setTestMetadata(androidDirect);
      final recorded = <ApiHttpRequest>[];
      final storage = AuthSessionStorage();
      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'http://server.local:3000/api/v1'),
        sessionStorage: storage,
        installationIdReader: () async => installId,
        transport: (req) async {
          recorded.add(req);
          if (req.uri.path.endsWith('/auth/login')) {
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'access_token': 'acc-dev-1',
                'refresh_token': 'ref-dev-1',
                'user': {
                  'id': 'usr-dev',
                  'email': 'dev@kebun.id',
                  'display_name': 'Dev',
                  'email_verified': true,
                },
              }),
            );
          }
          if (req.uri.path.endsWith('/auth/refresh')) {
            return ApiHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'access_token': 'acc-dev-2',
                'refresh_token': 'ref-dev-2',
              }),
            );
          }
          return const ApiHttpResponse(statusCode: 404, body: '{}');
        },
      );

      final authRepo = AuthRepository(apiClient: client, sessionStorage: storage);
      await authRepo.signIn(email: 'dev@kebun.id', password: 'Password12345');
      await client.refreshAccessToken();

      final loginReq = recorded.firstWhere((r) => r.uri.path.endsWith('/auth/login'));
      final refreshReq = recorded.firstWhere((r) => r.uri.path.endsWith('/auth/refresh'));

      for (final req in [loginReq, refreshReq]) {
        expect(req.headers['X-Device-Installation-Id'], installId);
        expect(req.headers['X-Device-Platform'], 'ANDROID');
        expect(req.headers['X-Device-Brand'], 'Samsung');
        expect(req.headers['X-Device-Model'], 'SM-A546E');
        expect(req.headers['X-Device-Os-Version'], 'Android 14 (API 34)');
        expect(req.headers['X-Device-App-Version'], '1.0.2+3');
        expect(req.headers['X-Device-Serial'], 'R58T1234567');

        final body = jsonDecode(req.body!) as Map<String, dynamic>;
        expect(body['device_info'], isA<Map<String, dynamic>>());
        expect((body['device_info'] as Map)['serial_number'], 'R58T1234567');
      }
    });

    testWidgets('LoginScreen shows server URL pill only in debug mode and hides it in release mode', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: LoginScreen())),
      );
      await tester.pumpAndSettle();
      expect(find.text('https://api.digimapper.my.id/api/v1'), findsOneWidget);

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: LoginScreen(showServerUrlOverride: false)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('/api/v1'), findsNothing);
      expect(find.text('Masuk'), findsOneWidget);
    });

    test('ApiConfig defaults to production baseUrl https://api.digimapper.my.id/api/v1', () async {
      expect(ApiConfig.productionBaseUrl, 'https://api.digimapper.my.id/api/v1');
      expect(ApiConfig.defaultBaseUrl, 'https://api.digimapper.my.id/api/v1');
      expect(
        ApiConfig.normalizeBaseUrl('https://api.digimapper.my.id/'),
        'https://api.digimapper.my.id/api/v1',
      );
      final loaded = await ApiConfig.load();
      expect(loaded.baseUrl, 'https://api.digimapper.my.id/api/v1');
    });

    testWidgets('LoginScreen clear email button and password visibility toggle work cleanly', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: LoginScreen())),
      );
      await tester.pumpAndSettle();

      // Clear icon only appears when email is non-empty.
      expect(find.byIcon(Icons.clear_rounded), findsNothing);
      final emailField = find.byType(TextFormField).first;
      await tester.enterText(emailField, 'surveyor@kebun.id');
      await tester.pump();
      expect(find.byIcon(Icons.clear_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.clear_rounded));
      await tester.pump();
      expect(find.text('surveyor@kebun.id'), findsNothing);
      expect(find.byIcon(Icons.clear_rounded), findsNothing);

      // Password visibility toggle flips obscureText while keeping input text.
      final passwordField = find.byType(TextFormField).last;
      await tester.enterText(passwordField, 'Rahasia123456');
      await tester.pump();

      EditableText passwordEditable() => tester.widget<EditableText>(
        find.descendant(of: passwordField, matching: find.byType(EditableText)),
      );
      expect(passwordEditable().obscureText, isTrue);
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);

      await tester.tap(find.byIcon(Icons.visibility_off_outlined));
      await tester.pump();
      expect(passwordEditable().obscureText, isFalse);
      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
      expect(passwordEditable().controller.text, 'Rahasia123456');

      await tester.tap(find.byIcon(Icons.visibility_outlined));
      await tester.pump();
      expect(passwordEditable().obscureText, isTrue);
    });

    testWidgets('LoginScreen handles validation, wrong credentials, unverified email, loading guards, keyboard submit, and login success', (tester) async {
      var mode = 'error_401';
      var loginCalls = 0;
      Map<String, dynamic>? lastLoginBody;
      Completer<ApiHttpResponse>? pendingCompleter;

      final storage = AuthSessionStorage();
      final client = CentralApiClient(
        configReader: () => const ApiConfig(baseUrl: 'https://api.digimapper.my.id/api/v1'),
        sessionStorage: storage,
        installationIdReader: () async => installId,
        transport: (req) async {
          if (req.uri.path.endsWith('/auth/login')) {
            loginCalls++;
            lastLoginBody = jsonDecode(req.body!) as Map<String, dynamic>;
            if (mode == 'error_401') {
              return ApiHttpResponse(
                statusCode: 401,
                body: jsonEncode({'message': 'Email atau kata sandi salah'}),
              );
            }
            if (mode == 'unverified') {
              return ApiHttpResponse(
                statusCode: 403,
                body: jsonEncode({
                  'code': 'EMAIL_NOT_VERIFIED',
                  'message': 'Email belum diverifikasi',
                }),
              );
            }
            if (mode == 'delayed_success') {
              return pendingCompleter!.future;
            }
          }
          return const ApiHttpResponse(statusCode: 404, body: '{}');
        },
      );

      final authRepo = AuthRepository(apiClient: client, sessionStorage: storage);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          installationIdProvider.overrideWith((ref) async => installId),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final emailField = find.byType(TextFormField).first;
      final passwordField = find.byType(TextFormField).last;
      final masukBtn = find.widgetWithText(ElevatedButton, 'Masuk');

      // 1. Empty form validation
      await tester.ensureVisible(masukBtn);
      await tester.tap(masukBtn);
      await tester.pump();
      expect(find.text('Email wajib diisi'), findsOneWidget);
      expect(find.text('Kata sandi wajib diisi'), findsOneWidget);
      expect(loginCalls, 0);

      // 2. Invalid email format validation
      await tester.enterText(emailField, 'bukan-email');
      await tester.enterText(passwordField, 'Password12345');
      await tester.tap(masukBtn);
      await tester.pump();
      expect(find.text('Format email tidak valid'), findsOneWidget);
      expect(loginCalls, 0);

      // 3. Wrong credentials error box
      mode = 'error_401';
      await tester.enterText(emailField, 'salah@kebun.id');
      await tester.enterText(passwordField, 'WrongPass12345');
      await tester.ensureVisible(masukBtn);
      await tester.tap(masukBtn);
      await tester.pumpAndSettle();
      expect(loginCalls, 1);
      expect(find.text('Email atau kata sandi salah'), findsOneWidget);

      // 4. Unverified email via keyboard submit (TextInputAction.done)
      mode = 'unverified';
      await tester.enterText(emailField, 'pending@kebun.id');
      await tester.enterText(passwordField, 'Pass123456789');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(loginCalls, 2);
      expect(container.read(pendingVerificationEmailProvider), 'pending@kebun.id');
      expect(find.text('Email atau kata sandi salah'), findsNothing);

      // 5. Loading guards + successful login
      mode = 'delayed_success';
      pendingCompleter = Completer<ApiHttpResponse>();
      await tester.enterText(emailField, 'valid@kebun.id');
      await tester.enterText(passwordField, 'ValidPass12345');
      await tester.ensureVisible(masukBtn);
      await tester.tap(masukBtn);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(loginCalls, 3);

      // Guard checks while loading: Register, Lupa Password, and duplicate keyboard submit are blocked
      await tester.ensureVisible(find.text('Daftar Akun Baru'));
      await tester.tap(find.text('Daftar Akun Baru'));
      await tester.pump();
      expect(find.byType(RegisterScreen), findsNothing);

      await tester.ensureVisible(find.text('Lupa Password?'));
      await tester.tap(find.text('Lupa Password?'));
      await tester.pump();
      expect(find.byType(ForgotPasswordScreen), findsNothing);

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(loginCalls, 3);

      // Complete login response
      pendingCompleter.complete(
        ApiHttpResponse(
          statusCode: 200,
          body: jsonEncode({
            'access_token': 'acc-login-ok',
            'refresh_token': 'ref-login-ok',
            'user': {
              'id': 'usr-ok',
              'email': 'valid@kebun.id',
              'display_name': 'Valid User',
              'account_type': 'PERSONAL',
              'email_verified': true,
            },
          }),
        ),
      );
      await tester.pumpAndSettle();

      expect(lastLoginBody?['client_type'], 'MOBILE');
      expect(container.read(pendingVerificationEmailProvider), isNull);
      expect(authRepo.currentUser?.email, 'valid@kebun.id');

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });

    testWidgets('LoginScreen opens ForgotPasswordScreen with prefilled email and RegisterScreen', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: LoginScreen())),
      );
      await tester.pumpAndSettle();

      final emailField = find.byType(TextFormField).first;
      await tester.enterText(emailField, 'lapangan@kebun.id');
      await tester.pump();

      await tester.ensureVisible(find.text('Lupa Password?'));
      await tester.tap(find.text('Lupa Password?'));
      await tester.pumpAndSettle();

      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
      final forgotEmail = tester.widget<EditableText>(
        find.descendant(
          of: find.byType(TextFormField).first,
          matching: find.byType(EditableText),
        ),
      );
      expect(forgotEmail.controller.text, 'lapangan@kebun.id');

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      await tester.ensureVisible(find.text('Daftar Akun Baru'));
      await tester.tap(find.text('Daftar Akun Baru'));
      await tester.pumpAndSettle();
      expect(find.byType(RegisterScreen), findsOneWidget);
      expect(find.text('Buat Akun DigiMapper'), findsOneWidget);
    });

    testWidgets('LoginScreen debug server URL dialog supports Batal, Simpan, and Reset Default', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: LoginScreen())),
      );
      await tester.pumpAndSettle();

      expect(find.text('https://api.digimapper.my.id/api/v1'), findsOneWidget);

      // 1. Open dialog & tap Batal
      await tester.ensureVisible(find.text('https://api.digimapper.my.id/api/v1'));
      await tester.tap(find.text('https://api.digimapper.my.id/api/v1'));
      await tester.pumpAndSettle();
      expect(find.text('URL Central Backend API'), findsOneWidget);

      final dialogField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogField, 'http://192.168.1.50:3000');
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(find.text('https://api.digimapper.my.id/api/v1'), findsOneWidget);

      // 2. Open dialog & tap Simpan
      await tester.tap(find.text('https://api.digimapper.my.id/api/v1'));
      await tester.pumpAndSettle();
      await tester.enterText(dialogField, 'http://192.168.1.50:3000');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(find.text('http://192.168.1.50:3000/api/v1'), findsOneWidget);

      // 3. Open dialog & tap Reset Default
      await tester.tap(find.text('http://192.168.1.50:3000/api/v1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset Default'));
      await tester.pumpAndSettle();
      expect(find.text('https://api.digimapper.my.id/api/v1'), findsOneWidget);
    });
  });
}
