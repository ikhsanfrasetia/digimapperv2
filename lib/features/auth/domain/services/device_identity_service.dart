import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Service for generating and persisting a stable, cryptographically secure
/// UUID v4 installation identifier for device registration in DigiMapper.
///
/// Complies strictly with DigiMapper Security Rules v2:
/// - UUID v4 format: `xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx`
/// - No hardware fingerprint, IMEI, or Android hardware identifiers used.
class DeviceIdentityService {
  static const String prefKey = 'digimapper_installation_id';
  static const Duration timeoutDuration = Duration(seconds: 4);

  static String? _cachedInstallationId;
  static SharedPreferences? _cachedPrefs;

  /// Diagnostic getter to check if cached ID exists (for debugging only).
  static bool get hasCachedId => _cachedInstallationId != null;

  /// Optionally pre-initializes and caches the SharedPreferences instance safely.
  static Future<void> initialize({SharedPreferences? customPrefs}) async {
    if (_cachedPrefs != null) return;
    try {
      _cachedPrefs = customPrefs ?? await SharedPreferences.getInstance().timeout(timeoutDuration);
      if (_cachedInstallationId == null && _cachedPrefs != null) {
        final storedId = _cachedPrefs!.getString(prefKey);
        if (storedId != null && isValidUuidV4(storedId)) {
          _cachedInstallationId = storedId;
        }
      }
    } catch (e) {
      debugPrint('[DEVICE_ID] SharedPreferences pre-init error: $e');
    }
  }

  /// Retrieves or creates the persistent UUID v4 installation ID.
  /// Throws a clear user-facing exception if storage fails or times out.
  static Future<String> getInstallationId({SharedPreferences? customPrefs}) async {
    debugPrint('[TRIAL_DEBUG] DeviceIdentityService.getInstallationId start');
    if (_cachedInstallationId != null) {
      debugPrint('[TRIAL_DEBUG] DeviceIdentityService using in-memory cache: $_cachedInstallationId');
      return _cachedInstallationId!;
    }

    SharedPreferences prefs;
    try {
      debugPrint('[TRIAL_DEBUG] DeviceIdentityService getting SharedPreferences...');
      if (customPrefs != null) {
        prefs = customPrefs;
      } else if (_cachedPrefs != null) {
        prefs = _cachedPrefs!;
      } else {
        prefs = await SharedPreferences.getInstance().timeout(timeoutDuration);
        _cachedPrefs = prefs;
      }
      debugPrint('[TRIAL_DEBUG] DeviceIdentityService SharedPreferences resolved');
    } on TimeoutException {
      debugPrint('[TRIAL_DEBUG] DeviceIdentityService SharedPreferences timeout');
      throw Exception('Penyimpanan identitas perangkat tidak tersedia (timeout). Silakan restart aplikasi dan coba lagi.');
    } catch (e) {
      debugPrint('[TRIAL_DEBUG] DeviceIdentityService SharedPreferences error: $e');
      throw Exception('Penyimpanan identitas perangkat tidak tersedia. Silakan restart aplikasi dan coba lagi.');
    }

    String? storedId = prefs.getString(prefKey);
    debugPrint('[TRIAL_DEBUG] DeviceIdentityService storedId in prefs: $storedId');

    if (storedId != null && isValidUuidV4(storedId)) {
      _cachedInstallationId = storedId;
      debugPrint('[TRIAL_DEBUG] DeviceIdentityService valid storedId: $storedId');
      return storedId;
    }

    debugPrint('[TRIAL_DEBUG] DeviceIdentityService generating fresh UUID v4...');
    final newId = generateUuidV4();
    debugPrint('[TRIAL_DEBUG] DeviceIdentityService generated newId: $newId');

    try {
      final success = await prefs.setString(prefKey, newId).timeout(timeoutDuration);
      if (!success) {
        throw Exception('Gagal menyimpan identitas perangkat ke penyimpanan lokal.');
      }
      debugPrint('[TRIAL_DEBUG] DeviceIdentityService saved newId to prefs');
    } on TimeoutException {
      debugPrint('[TRIAL_DEBUG] DeviceIdentityService setString timeout');
      throw Exception('Penyimpanan identitas perangkat tidak tersedia (timeout). Silakan restart aplikasi dan coba lagi.');
    } catch (e) {
      debugPrint('[TRIAL_DEBUG] DeviceIdentityService setString error: $e');
      throw Exception('Penyimpanan identitas perangkat tidak tersedia. Silakan restart aplikasi dan coba lagi.');
    }

    _cachedInstallationId = newId;
    return newId;
  }

  /// Generates a cryptographically secure UUID v4 string.
  static String generateUuidV4({Random? customRandom}) {
    final rnd = customRandom ?? Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));

    // Set UUID version to 4 (0100 in bits 4-7 of byte 6)
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    // Set UUID variant to IETF RFC 4122 (10xx in bits 6-7 of byte 8)
    bytes[8] = (bytes[8] & 0x3F) | 0x80;

    String hex(int val) => val.toRadixString(16).padLeft(2, '0');

    final hexList = bytes.map(hex).toList();
    return '${hexList.sublist(0, 4).join()}-'
        '${hexList.sublist(4, 6).join()}-'
        '${hexList.sublist(6, 8).join()}-'
        '${hexList.sublist(8, 10).join()}-'
        '${hexList.sublist(10, 16).join()}';
  }

  /// Validates whether the given string is a valid UUID v4 format.
  static bool isValidUuidV4(String input) {
    final regex = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      caseSensitive: false,
    );
    return regex.hasMatch(input.trim());
  }

  /// Clears in-memory cache (strictly for testing).
  @visibleForTesting
  static void resetForTesting() {
    _cachedInstallationId = null;
    _cachedPrefs = null;
  }
}

