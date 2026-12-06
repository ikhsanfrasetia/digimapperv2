import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Holds the base URL configuration for DigiMapper Central Backend API (`/api/v1`).
///
/// Priority order:
/// 1. User/QA override persisted in SharedPreferences (`central_api_base_url`)
/// 2. Compile-time `--dart-define=API_BASE_URL=...`
/// 3. Platform default (`http://10.0.2.2:3000/api/v1` on Android emulator,
///    `http://localhost:3000/api/v1` on desktop/iOS).
class ApiConfig {
  static const String prefKeyBaseUrl = 'central_api_base_url';
  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');

  final String baseUrl;

  const ApiConfig({required this.baseUrl});

  static String get defaultBaseUrl {
    if (_envBaseUrl.trim().isNotEmpty) {
      return normalizeBaseUrl(_envBaseUrl);
    }
    if (!kIsWeb && Platform.isAndroid) {
      return 'http://10.0.2.2:3000/api/v1';
    }
    return 'http://localhost:3000/api/v1';
  }

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (!trimmed.endsWith('/api/v1')) {
      // Allow user to enter either `http://host:3000` or `http://host:3000/api/v1`.
      final uri = Uri.tryParse(trimmed);
      if (uri != null && (uri.path.isEmpty || uri.path == '/')) {
        trimmed = '$trimmed/api/v1';
      }
    }
    return trimmed;
  }

  static Future<ApiConfig> load({SharedPreferences? customPrefs}) async {
    final prefs = customPrefs ?? await SharedPreferences.getInstance();
    final stored = prefs.getString(prefKeyBaseUrl);
    if (stored != null && stored.trim().isNotEmpty) {
      return ApiConfig(baseUrl: normalizeBaseUrl(stored));
    }
    return ApiConfig(baseUrl: defaultBaseUrl);
  }

  static Future<ApiConfig> saveBaseUrl(
    String url, {
    SharedPreferences? customPrefs,
  }) async {
    final prefs = customPrefs ?? await SharedPreferences.getInstance();
    final normalized = normalizeBaseUrl(url);
    if (normalized.isEmpty) {
      await prefs.remove(prefKeyBaseUrl);
      return ApiConfig(baseUrl: defaultBaseUrl);
    }
    await prefs.setString(prefKeyBaseUrl, normalized);
    return ApiConfig(baseUrl: normalized);
  }

  static Future<ApiConfig> resetBaseUrl({
    SharedPreferences? customPrefs,
  }) async {
    final prefs = customPrefs ?? await SharedPreferences.getInstance();
    await prefs.remove(prefKeyBaseUrl);
    return ApiConfig(baseUrl: defaultBaseUrl);
  }

  Uri resolve(String path, [Map<String, String>? queryParameters]) {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$baseUrl$cleanPath');
    if (queryParameters == null || queryParameters.isEmpty) return uri;
    return uri.replace(
      queryParameters: {
        ...uri.queryParameters,
        ...queryParameters,
      },
    );
  }
}
