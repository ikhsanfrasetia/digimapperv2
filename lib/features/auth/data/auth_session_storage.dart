import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/models/auth_session.dart';

/// Persists Central Backend JWT tokens and user identity in platform secure storage.
class AuthSessionStorage {
  static const String _sessionKey = 'digimapper_central_auth_session_v1';
  static const String _pendingEmailKey = 'digimapper_pending_verification_email';

  final FlutterSecureStorage _secureStorage;
  final SharedPreferences? _customPrefs;
  AuthSession? _memoryCache;

  AuthSessionStorage({
    FlutterSecureStorage? secureStorage,
    SharedPreferences? customPrefs,
  }) : _secureStorage = secureStorage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock,
              ),
            ),
       _customPrefs = customPrefs;

  Future<AuthSession?> readSession() async {
    if (_memoryCache != null) return _memoryCache;
    try {
      final raw = await _secureStorage.read(key: _sessionKey);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final session = AuthSession.fromStorageJson(decoded);
        if (session.accessToken.isNotEmpty && session.user.id.isNotEmpty) {
          _memoryCache = session;
          return session;
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AuthSessionStorage] Error reading session: $e');
      }
    }
    return null;
  }

  Future<void> saveSession(AuthSession session) async {
    _memoryCache = session;
    await _secureStorage.write(
      key: _sessionKey,
      value: jsonEncode(session.toStorageJson()),
    );
  }

  Future<void> clearSession() async {
    _memoryCache = null;
    try {
      await _secureStorage.delete(key: _sessionKey);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AuthSessionStorage] Error clearing session: $e');
      }
    }
  }

  Future<void> savePendingVerificationEmail(String? email) async {
    final prefs = _customPrefs ?? await SharedPreferences.getInstance();
    final trimmed = email?.trim() ?? '';
    if (trimmed.isEmpty) {
      await prefs.remove(_pendingEmailKey);
    } else {
      await prefs.setString(_pendingEmailKey, trimmed);
    }
  }

  Future<String?> readPendingVerificationEmail() async {
    final prefs = _customPrefs ?? await SharedPreferences.getInstance();
    return prefs.getString(_pendingEmailKey);
  }
}
