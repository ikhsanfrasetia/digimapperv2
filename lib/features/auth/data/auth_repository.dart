import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../core/network/central_api_client.dart';
import '../domain/models/auth_session.dart';
import '../domain/services/offline_entitlement_service.dart';
import 'auth_session_storage.dart';

/// Repository handling Central Backend API authentication, email verification,
/// password recovery, and secure JWT session persistence.
class AuthRepository {
  final CentralApiClient _apiClient;
  final AuthSessionStorage _sessionStorage;
  final OfflineEntitlementService _entitlementService;

  final StreamController<AuthUser?> _authController =
      StreamController<AuthUser?>.broadcast();
  AuthUser? _currentUser;
  bool _initialized = false;

  AuthRepository({
    required CentralApiClient apiClient,
    required AuthSessionStorage sessionStorage,
    OfflineEntitlementService? entitlementService,
  }) : _apiClient = apiClient,
       _sessionStorage = sessionStorage,
       _entitlementService = entitlementService ?? OfflineEntitlementService();

  /// Stream of authenticated user changes, emitting the persisted user on subscribe.
  Stream<AuthUser?> get authStateChanges {
    return Stream<AuthUser?>.multi((controller) async {
      if (!_initialized) {
        await initialize();
      }
      controller.add(_currentUser);
      final sub = _authController.stream.listen(
        controller.add,
        onError: controller.addError,
      );
      controller.onCancel = sub.cancel;
    });
  }

  AuthUser? get currentUser => _currentUser;

  Future<AuthUser?> initialize() async {
    final session = await _sessionStorage.readSession();
    _currentUser = session?.user;
    _initialized = true;
    return _currentUser;
  }

  void _emitUser(AuthUser? user) {
    _currentUser = user;
    _initialized = true;
    if (!_authController.isClosed) {
      _authController.add(user);
    }
  }

  /// Registers a new account via `POST /api/v1/auth/register`.
  Future<void> register({
    required String email,
    required String password,
    required String displayName,
    required String accountType,
  }) async {
    final normalizedEmail = email.trim();
    await _apiClient.postJson(
      '/auth/register',
      authenticated: false,
      body: {
        'email': normalizedEmail,
        'password': password,
        'display_name': displayName.trim(),
        'account_type': accountType.toUpperCase(),
      },
    );
    await _sessionStorage.savePendingVerificationEmail(normalizedEmail);
  }

  /// Resends verification email via `POST /api/v1/auth/resend-verification`.
  Future<void> resendVerification({required String email}) async {
    await _apiClient.postJson(
      '/auth/resend-verification',
      authenticated: false,
      body: {'email': email.trim()},
    );
  }

  /// Verifies email token via `POST /api/v1/auth/verify-email`.
  Future<void> verifyEmail({required String token}) async {
    await _apiClient.postJson(
      '/auth/verify-email',
      authenticated: false,
      body: {'token': token.trim()},
    );
    await _sessionStorage.savePendingVerificationEmail(null);

    // If a session already exists in memory (e.g. unverified login), mark verified.
    final session = await _sessionStorage.readSession();
    if (session != null && !session.user.emailVerified) {
      final updated = AuthSession(
        accessToken: session.accessToken,
        refreshToken: session.refreshToken,
        user: session.user.copyWith(emailVerified: true),
      );
      await _sessionStorage.saveSession(updated);
      _emitUser(updated.user);
    }
  }

  /// Requests password reset email via `POST /api/v1/auth/forgot-password`.
  Future<void> forgotPassword({required String email}) async {
    await _apiClient.postJson(
      '/auth/forgot-password',
      authenticated: false,
      body: {'email': email.trim()},
    );
  }

  /// Resets password using token via `POST /api/v1/auth/reset-password`.
  Future<void> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    await _apiClient.postJson(
      '/auth/reset-password',
      authenticated: false,
      body: {
        'token': token.trim(),
        'new_password': newPassword,
      },
    );
  }

  /// Signs in via `POST /api/v1/auth/login` with `client_type: "MOBILE"`.
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim();
    final deviceMeta = await _apiClient.readDeviceMetadata();
    try {
      final response = await _apiClient.postJson(
        '/auth/login',
        authenticated: false,
        body: {
          'email': normalizedEmail,
          'password': password,
          'client_type': 'MOBILE',
          if (deviceMeta != null) 'device_info': deviceMeta.toBodyMap(),
        },
      );

      final session = AuthSession.fromLoginPayload(
        response,
        fallbackEmail: normalizedEmail,
      );
      if (session.accessToken.isEmpty) {
        throw const ApiException(
          message: 'Respons login server tidak menyertakan access token.',
        );
      }

      // Purge any stale/expired offline entitlement cache before activating the new session.
      try {
        await _entitlementService.clearEntitlementCache();
      } catch (_) {}

      await _sessionStorage.saveSession(session);
      if (session.user.emailVerified) {
        await _sessionStorage.savePendingVerificationEmail(null);
      } else {
        await _sessionStorage.savePendingVerificationEmail(session.user.email);
      }
      _emitUser(session.user);
      return session;
    } on ApiException catch (e) {
      if (e.isEmailUnverified) {
        await _sessionStorage.savePendingVerificationEmail(normalizedEmail);
      }
      rethrow;
    }
  }

  /// Refreshes access & refresh tokens via `POST /api/v1/auth/refresh`
  /// so the session receives updated `organizationId` and `permissions`.
  Future<AuthSession?> refreshSession() async {
    final refreshed = await _apiClient.refreshAccessToken();
    if (refreshed != null) {
      _emitUser(refreshed.user);
    }
    return refreshed;
  }

  /// Signs out and purges local JWT session & offline entitlement cache.
  Future<void> signOut() async {
    try {
      await _entitlementService.clearEntitlementCache();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AuthRepository] Failed to clear entitlement cache: $e');
      }
    }
    await _sessionStorage.clearSession();
    await _sessionStorage.savePendingVerificationEmail(null);
    _emitUser(null);
  }

  Future<void> dispose() async {
    await _authController.close();
  }
}
