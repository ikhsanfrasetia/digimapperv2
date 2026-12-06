import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../../features/auth/data/auth_session_storage.dart';
import '../../features/auth/domain/models/auth_session.dart';
import '../../features/auth/domain/services/device_identity_service.dart';
import '../../features/auth/domain/services/device_metadata_service.dart';
import 'api_config.dart';

class ApiHttpRequest {
  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String? body;

  const ApiHttpRequest({
    required this.method,
    required this.uri,
    required this.headers,
    this.body,
  });
}

class ApiHttpResponse {
  final int statusCode;
  final String body;
  final Map<String, String> headers;

  const ApiHttpResponse({
    required this.statusCode,
    required this.body,
    this.headers = const {},
  });
}

typedef ApiTransport = Future<ApiHttpResponse> Function(ApiHttpRequest request);

class ApiException implements Exception {
  final int? statusCode;
  final String? code;
  final String message;
  final Map<String, dynamic>? payload;

  const ApiException({
    this.statusCode,
    this.code,
    required this.message,
    this.payload,
  });

  bool get isUnauthorized => statusCode == 401;
  bool get isNotFound => statusCode == 404;
  bool get isNetworkError => statusCode == null;
  bool get isEmailUnverified =>
      code == 'EMAIL_NOT_VERIFIED' ||
      code == 'EMAIL_UNVERIFIED' ||
      (statusCode == 403 &&
          message.toLowerCase().contains('verif'));

  @override
  String toString() => message;
}

/// HTTP client for DigiMapper Central Backend API (`/api/v1`).
///
/// Automatically injects:
/// - `Content-Type: application/json` & `Accept: application/json`
/// - `X-Device-Installation-Id` (UUID v4)
/// - `Authorization: Bearer <accessToken>` when `authenticated` is true
///
/// Handles single-flight token refresh via `POST /auth/refresh` on `401`.
class CentralApiClient {
  final ApiConfig Function() _configReader;
  final AuthSessionStorage _sessionStorage;
  final Future<String> Function() _installationIdReader;
  final Future<DeviceMetadata> Function({String? installationId})
  _deviceMetadataReader;
  final ApiTransport _transport;
  final VoidCallback? _initialOnUnauthorizedSession;
  VoidCallback? _onUnauthorizedSession;

  Future<AuthSession?>? _refreshInFlight;

  CentralApiClient({
    required ApiConfig Function() configReader,
    required AuthSessionStorage sessionStorage,
    Future<String> Function()? installationIdReader,
    Future<DeviceMetadata> Function({String? installationId})?
    deviceMetadataReader,
    ApiTransport? transport,
    VoidCallback? onUnauthorizedSession,
  }) : _configReader = configReader,
       _sessionStorage = sessionStorage,
       _installationIdReader =
           installationIdReader ?? DeviceIdentityService.getInstallationId,
       _deviceMetadataReader =
           deviceMetadataReader ?? DeviceMetadataService.getDeviceMetadata,
       _transport = transport ?? _defaultTransport,
       _initialOnUnauthorizedSession = onUnauthorizedSession,
       _onUnauthorizedSession = onUnauthorizedSession;

  void setUnauthorizedHandler(VoidCallback? handler) {
    _onUnauthorizedSession = handler ?? _initialOnUnauthorizedSession;
  }

  static Future<ApiHttpResponse> _defaultTransport(ApiHttpRequest req) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.openUrl(req.method, req.uri);
      req.headers.forEach((k, v) => request.headers.set(k, v));
      if (req.body != null) {
        final bytes = utf8.encode(req.body!);
        request.headers.contentLength = bytes.length;
        request.add(bytes);
      }
      final response = await request.close().timeout(const Duration(seconds: 20));
      final respBody = await response.transform(utf8.decoder).join();
      final respHeaders = <String, String>{};
      response.headers.forEach((name, values) {
        if (values.isNotEmpty) {
          respHeaders[name.toLowerCase()] = values.join(', ');
        }
      });
      return ApiHttpResponse(
        statusCode: response.statusCode,
        body: respBody,
        headers: respHeaders,
      );
    } finally {
      client.close();
    }
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, String>? queryParameters,
    Map<String, String>? extraHeaders,
    bool authenticated = true,
  }) {
    return _sendJson(
      method: 'GET',
      path: path,
      queryParameters: queryParameters,
      extraHeaders: extraHeaders,
      authenticated: authenticated,
    );
  }

  Future<Map<String, dynamic>> postJson(
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? extraHeaders,
    bool authenticated = true,
    bool allowRefresh = true,
  }) {
    return _sendJson(
      method: 'POST',
      path: path,
      body: body,
      extraHeaders: extraHeaders,
      authenticated: authenticated,
      allowRefresh: allowRefresh,
    );
  }

  Future<Map<String, dynamic>> _sendJson({
    required String method,
    required String path,
    Map<String, String>? queryParameters,
    Map<String, dynamic>? body,
    Map<String, String>? extraHeaders,
    required bool authenticated,
    bool allowRefresh = true,
  }) async {
    final uri = _configReader().resolve(path, queryParameters);
    final installationId = await _safeInstallationId();
    final deviceMeta = await _safeDeviceMetadata(installationId);

    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      ...?deviceMeta?.toHeaders(installationId: installationId),
      if (deviceMeta == null &&
          installationId != null &&
          installationId.isNotEmpty)
        'X-Device-Installation-Id': installationId,
      if (extraHeaders != null) ...extraHeaders,
    };

    AuthSession? session;
    if (authenticated) {
      session = await _sessionStorage.readSession();
      if (session == null || session.accessToken.isEmpty) {
        throw const ApiException(
          statusCode: 401,
          code: 'NO_SESSION',
          message: 'Sesi login tidak ditemukan. Silakan masuk kembali.',
        );
      }
      headers['Authorization'] = 'Bearer ${session.accessToken}';
    }

    ApiHttpResponse response;
    try {
      response = await _transport(
        ApiHttpRequest(
          method: method,
          uri: uri,
          headers: headers,
          body: body != null ? jsonEncode(body) : null,
        ),
      );
    } on SocketException {
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'Tidak dapat terhubung ke server DigiMapper. Periksa koneksi jaringan atau URL server.',
      );
    } on TimeoutException {
      throw const ApiException(
        code: 'TIMEOUT',
        message: 'Koneksi ke server DigiMapper kehabisan waktu. Silakan coba lagi.',
      );
    } catch (e) {
      throw ApiException(
        code: 'NETWORK_ERROR',
        message: 'Kesalahan jaringan: $e',
      );
    }

    if (response.statusCode == 401 && authenticated && allowRefresh) {
      final refreshed = await refreshAccessToken();
      if (refreshed != null) {
        return _sendJson(
          method: method,
          path: path,
          queryParameters: queryParameters,
          body: body,
          extraHeaders: extraHeaders,
          authenticated: authenticated,
          allowRefresh: false,
        );
      }
      _onUnauthorizedSession?.call();
    }

    return _decodeOrThrow(response);
  }

  /// Refreshes the current JWT session via `POST /api/v1/auth/refresh`.
  /// Uses single-flight locking so concurrent 401s share one refresh call.
  Future<AuthSession?> refreshAccessToken() async {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;

    final future = _performRefresh();
    _refreshInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
      }
    }
  }

  Future<AuthSession?> _performRefresh() async {
    final current = await _sessionStorage.readSession();
    if (current == null || current.refreshToken.isEmpty) {
      return null;
    }

    final uri = _configReader().resolve('/auth/refresh');
    final installationId = await _safeInstallationId();
    final deviceMeta = await _safeDeviceMetadata(installationId);

    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      ...?deviceMeta?.toHeaders(installationId: installationId),
      if (deviceMeta == null &&
          installationId != null &&
          installationId.isNotEmpty)
        'X-Device-Installation-Id': installationId,
    };

    try {
      final response = await _transport(
        ApiHttpRequest(
          method: 'POST',
          uri: uri,
          headers: headers,
          body: jsonEncode({
            'refresh_token': current.refreshToken,
            if (deviceMeta != null) 'device_info': deviceMeta.toBodyMap(),
          }),
        ),
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.statusCode == 401 || response.statusCode == 403) {
          await _sessionStorage.clearSession();
        }
        return null;
      }

      final payload = _decodeOrThrow(response);
      final updated = AuthSession.fromRefreshPayload(payload, fallback: current);
      await _sessionStorage.saveSession(updated);
      return updated;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[CentralApiClient] Token refresh failed: $e');
      }
      return null;
    }
  }

  Future<String?> _safeInstallationId() async {
    try {
      return await _installationIdReader();
    } catch (_) {
      return null;
    }
  }

  Future<DeviceMetadata?> _safeDeviceMetadata(String? installationId) async {
    try {
      return await _deviceMetadataReader(installationId: installationId);
    } catch (_) {
      return null;
    }
  }

  /// Exposes resolved device metadata for callers attaching optional `device_info`.
  Future<DeviceMetadata?> readDeviceMetadata() async {
    final installationId = await _safeInstallationId();
    return _safeDeviceMetadata(installationId);
  }

  Map<String, dynamic> _decodeOrThrow(ApiHttpResponse response) {
    Map<String, dynamic> decoded = {};
    if (response.body.trim().isNotEmpty) {
      try {
        final raw = jsonDecode(response.body);
        if (raw is Map<String, dynamic>) {
          decoded = raw;
        } else if (raw is Map) {
          decoded = Map<String, dynamic>.from(raw);
        } else if (raw is List) {
          decoded = {'data': raw};
        }
      } catch (_) {
        // Non-JSON response handled below via status code.
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    final errorObj = decoded['error'];
    String? code = decoded['code']?.toString();
    String? msg;

    if (errorObj is Map) {
      code ??= errorObj['code']?.toString();
      msg = errorObj['message']?.toString();
    } else if (errorObj is String) {
      msg = errorObj;
    }

    final rawMessage = decoded['message'];
    if (msg == null || msg.isEmpty) {
      if (rawMessage is List) {
        msg = rawMessage.map((e) => e.toString()).join(', ');
      } else if (rawMessage != null) {
        msg = rawMessage.toString();
      }
    }

    throw ApiException(
      statusCode: response.statusCode,
      code: code,
      message: msg != null && msg.isNotEmpty
          ? msg
          : 'Permintaan gagal dengan status HTTP ${response.statusCode}.',
      payload: decoded,
    );
  }
}
