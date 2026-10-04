import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Service managing device-bound 256-bit cryptographic secrets.
///
/// Security constraints:
/// - Stored in platform-protected secure storage (Android Keystore / iOS Keychain).
/// - Zero hardcoded secret in source code.
/// - Never saved in standard SharedPreferences.
/// - Never saved in Firestore or transmitted across the network.
/// - installationId is an identifier/binding, NOT the secret.
class SecureKeyService {
  static const String _keyName = 'digimapper_device_secret_256';

  final FlutterSecureStorage _storage;
  String? _cachedSecret;

  SecureKeyService({FlutterSecureStorage? customStorage})
      : _storage = customStorage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                encryptedSharedPreferences: true,
              ),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock,
              ),
            );

  /// Retrieves the existing 256-bit device secret or null if missing.
  Future<List<int>?> getDeviceSecret() async {
    if (_cachedSecret != null) {
      return base64Decode(_cachedSecret!);
    }

    try {
      final storedBase64 = await _storage.read(key: _keyName);
      if (storedBase64 != null && storedBase64.isNotEmpty) {
        final bytes = base64Decode(storedBase64);
        if (bytes.length == 32) {
          _cachedSecret = storedBase64;
          return bytes;
        }
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SecureKeyService] Error reading device secret from keystore: $e');
      }
      return null;
    }
  }

  /// Generates and persists a fresh 256-bit device secret.
  ///
  /// ZERO-TRUST RECOVERY RULE:
  /// This MUST only be called after successful server-side license verification.
  Future<List<int>> generateAndPersistFreshSecret({Random? customRandom}) async {
    final rnd = customRandom ?? Random.secure();
    final bytes = List<int>.generate(32, (_) => rnd.nextInt(256));
    final encoded = base64Encode(bytes);

    await _storage.write(key: _keyName, value: encoded);
    _cachedSecret = encoded;
    return bytes;
  }

  /// Clears in-memory cache and/or platform secure storage (for testing / key loss simulations).
  Future<void> clearSecretForTesting({bool clearStorage = true}) async {
    _cachedSecret = null;
    if (clearStorage) {
      try {
        await _storage.delete(key: _keyName);
      } catch (_) {}
    }
  }
}
