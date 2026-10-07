import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/license_model.dart';
import '../models/server_attestation.dart';
import 'canonical_serializer.dart';
import 'clock_watchdog_service.dart';
import 'device_identity_service.dart';
import 'secure_key_service.dart';

enum EntitlementStatus {
  valid,
  noCache,
  keyMissing,
  corrupted,
  deviceMismatch,
  userMismatch,
  tampered,
  clockRollback,
  statusNotActive,
  hardExpired,
  graceExpired,
}

class EntitlementVerificationResult {
  final bool isValid;
  final EntitlementStatus status;
  final String message;
  final LicenseModel? license;
  final DateTime? effectiveValidUntil;

  const EntitlementVerificationResult({
    required this.isValid,
    required this.status,
    required this.message,
    this.license,
    this.effectiveValidUntil,
  });

  static const EntitlementVerificationResult noCache = EntitlementVerificationResult(
    isValid: false,
    status: EntitlementStatus.noCache,
    message: 'Belum ada lisensi tersimpan di perangkat.',
  );
}

/// Core service for securing, signing, and verifying offline entitlements.
class OfflineEntitlementService {
  static const String prefKeyPayload = 'digimapper_entitlement_payload_v2';
  static const String prefKeySignature = 'digimapper_entitlement_signature_v2';

  final SecureKeyService _keyService;
  final ClockWatchdogService _clockWatchdog;
  final SharedPreferences? _customPrefs;

  OfflineEntitlementService({
    SecureKeyService? keyService,
    ClockWatchdogService? clockWatchdog,
    SharedPreferences? customPrefs,
  })  : _keyService = keyService ?? SecureKeyService(),
        _clockWatchdog = clockWatchdog ?? ClockWatchdogService(customPrefs: customPrefs),
        _customPrefs = customPrefs;

  /// Saves and signs fresh entitlement record after successful online server attestation.
  Future<void> saveOnlineEntitlement({
    required LicenseModel license,
    required String installationId,
    ServerAttestation? attestation,
    int? customLastValidatedAtMs,
  }) async {
    final nowMs = attestation?.serverTimeMs ?? customLastValidatedAtMs ?? DateTime.now().millisecondsSinceEpoch;
    final expiresAtMs = attestation?.expiresAtMs ?? license.expiresAt?.millisecondsSinceEpoch ?? (nowMs + 30 * 24 * 3600 * 1000);
    final graceDays = attestation?.offlineGraceDays ?? (license.offlineGraceDays > 0 ? license.offlineGraceDays : 14);
    final features = attestation?.features ?? license.features;
    final statusStr = attestation?.status ?? license.status.toDbString();

    // 1. Ensure device secret exists in Keystore (generate fresh if missing)
    var deviceSecret = await _keyService.getDeviceSecret();
    deviceSecret ??= await _keyService.generateAndPersistFreshSecret();

    // 2. Build canonical map and byte stream
    final canonicalBytes = CanonicalJsonSerializer.serialize(
      licenseId: license.licenseId,
      userId: license.userId,
      customerId: license.customerId,
      installationId: installationId.trim().toLowerCase(),
      status: statusStr,
      expiresAtMs: expiresAtMs,
      lastValidatedAtMs: nowMs,
      offlineGraceDays: graceDays,
      features: features,
    );

    // 3. Compute HMAC-SHA256 signature using Keystore secret
    final hmacSha256 = Hmac(sha256, deviceSecret);
    final digest = hmacSha256.convert(canonicalBytes);
    final signatureHex = digest.toString();

    // 4. Persist to storage
    final prefs = _customPrefs ?? await SharedPreferences.getInstance();
    await prefs.setString(prefKeyPayload, utf8.decode(canonicalBytes));
    await prefs.setString(prefKeySignature, signatureHex);

    // 5. Update local clock high-water mark
    await _clockWatchdog.updateHighWaterMark(customTimeMs: nowMs);
  }

  /// Verifies offline entitlement cache against Keystore secret, HMAC, and clock defense.
  Future<EntitlementVerificationResult> verifyOfflineEntitlement({
    String? expectedUserId,
    String? customInstallationId,
    DateTime? customCurrentTime,
    DateTime? gnssUtcTime,
  }) async {
    final prefs = _customPrefs ?? await SharedPreferences.getInstance();
    final rawPayload = prefs.getString(prefKeyPayload);
    final storedSignature = prefs.getString(prefKeySignature);

    if (rawPayload == null || storedSignature == null || rawPayload.isEmpty || storedSignature.isEmpty) {
      return EntitlementVerificationResult.noCache;
    }

    // MANDATORY ZERO-TRUST CHECK: Keystore Key Presence
    final deviceSecret = await _keyService.getDeviceSecret();
    if (deviceSecret == null) {
      if (kDebugMode) {
        debugPrint('[OfflineEntitlement] Keystore device secret missing -> UNTRUSTED cache');
      }
      return const EntitlementVerificationResult(
        isValid: false,
        status: EntitlementStatus.keyMissing,
        message: 'Kunci keamanan perangkat tidak ditemukan. Diperlukan validasi online.',
      );
    }

    // Deserialize canonical payload
    final payloadMap = CanonicalJsonSerializer.deserialize(rawPayload);
    if (payloadMap == null) {
      return const EntitlementVerificationResult(
        isValid: false,
        status: EntitlementStatus.corrupted,
        message: 'Data lisensi lokal rusak atau skema tidak didukung.',
      );
    }

    // Verify User Identity Binding (userId)
    if (expectedUserId != null && expectedUserId.trim().isNotEmpty) {
      final payloadUserId = payloadMap['userId'] as String? ?? '';
      if (expectedUserId.trim() != payloadUserId.trim()) {
        if (kDebugMode) {
          debugPrint('[OfflineEntitlement] User ID mismatch: expected=$expectedUserId vs payload=$payloadUserId');
        }
        return const EntitlementVerificationResult(
          isValid: false,
          status: EntitlementStatus.userMismatch,
          message: 'Lisensi offline ini terikat pada akun pengguna lain.',
        );
      }
    }

    // Verify Device Binding (installationId)
    final localInstallId = customInstallationId ?? await DeviceIdentityService.getInstallationId(customPrefs: prefs);
    final payloadInstallId = payloadMap['installationId'] as String? ?? '';
    if (localInstallId.trim() != payloadInstallId.trim()) {
      if (kDebugMode) {
        debugPrint('[OfflineEntitlement] Installation ID mismatch: local=$localInstallId vs payload=$payloadInstallId');
      }
      return const EntitlementVerificationResult(
        isValid: false,
        status: EntitlementStatus.deviceMismatch,
        message: 'Lisensi ini terikat pada perangkat lain.',
      );
    }

    // Re-serialize canonical payload to exact bytes and verify HMAC
    final canonicalBytes = CanonicalJsonSerializer.serialize(
      licenseId: payloadMap['licenseId'],
      userId: payloadMap['userId'],
      customerId: payloadMap['customerId'],
      installationId: payloadMap['installationId'],
      status: payloadMap['status'],
      expiresAtMs: payloadMap['expiresAt'],
      lastValidatedAtMs: payloadMap['lastValidatedAt'],
      offlineGraceDays: payloadMap['offlineGraceDays'],
      features: (payloadMap['features'] as List).cast<String>(),
      schemaVersion: payloadMap['schemaVersion'],
    );

    final hmacSha256 = Hmac(sha256, deviceSecret);
    final computedDigest = hmacSha256.convert(canonicalBytes);
    final computedSignatureHex = computedDigest.toString();

    // Constant-time signature comparison
    if (!_constantTimeEquals(storedSignature, computedSignatureHex)) {
      if (kDebugMode) {
        debugPrint('[OfflineEntitlement] HMAC signature mismatch detected!');
      }
      return const EntitlementVerificationResult(
        isValid: false,
        status: EntitlementStatus.tampered,
        message: 'Integritas data lisensi tidak valid (Manipulasi terdeteksi).',
      );
    }

    // Multi-tiered Clock Defense Verification
    final lastValidatedAtMs = payloadMap['lastValidatedAt'] as int? ?? 0;
    final clockResult = await _clockWatchdog.validateSystemTime(
      lastValidatedAtMs: lastValidatedAtMs,
      customCurrentTime: customCurrentTime,
      gnssUtcTime: gnssUtcTime,
    );

    if (!clockResult.isValid) {
      return EntitlementVerificationResult(
        isValid: false,
        status: EntitlementStatus.clockRollback,
        message: clockResult.message,
      );
    }

    // Status check
    final statusStr = payloadMap['status'] as String? ?? '';
    final licenseStatus = LicenseStatus.fromString(statusStr);
    if (licenseStatus != LicenseStatus.active) {
      return EntitlementVerificationResult(
        isValid: false,
        status: EntitlementStatus.statusNotActive,
        message: 'Status lisensi: ${statusStr.toUpperCase()}. Akses ditolak.',
      );
    }

    // Offline Grace & Hard Expiry Mechanics
    final now = customCurrentTime ?? DateTime.now();
    final expiresAt = DateTime.fromMillisecondsSinceEpoch(payloadMap['expiresAt'] as int);
    final lastValidatedAt = DateTime.fromMillisecondsSinceEpoch(lastValidatedAtMs);
    final graceDays = (payloadMap['offlineGraceDays'] as num?)?.toInt() ?? 14;

    final graceDeadline = lastValidatedAt.add(Duration(days: graceDays));
    final effectiveValidUntil = expiresAt.isBefore(graceDeadline) ? expiresAt : graceDeadline;

    // Hard Expiry Check
    if (now.isAfter(expiresAt) || now.isAtSameMomentAs(expiresAt)) {
      return const EntitlementVerificationResult(
        isValid: false,
        status: EntitlementStatus.hardExpired,
        message: 'Masa berlaku lisensi telah habis (Kedaluwarsa).',
      );
    }

    // Grace Window Check
    if (now.isAfter(effectiveValidUntil)) {
      return const EntitlementVerificationResult(
        isValid: false,
        status: EntitlementStatus.graceExpired,
        message: 'Batas waktu validasi offline (14 hari) telah habis. Harap hubungkan perangkat ke internet.',
      );
    }

    // Build hydrated LicenseModel
    final license = LicenseModel(
      licenseId: payloadMap['licenseId'] as String,
      licenseKey: 'DM-LIC-${payloadMap['licenseId']}',
      customerId: payloadMap['customerId'] as String,
      userId: payloadMap['userId'] as String,
      status: licenseStatus,
      durationDays: (payloadMap['expiresAt'] - payloadMap['lastValidatedAt']) ~/ (24 * 3600 * 1000),
      offlineGraceDays: graceDays,
      features: (payloadMap['features'] as List).cast<String>(),
      expiresAt: expiresAt,
      lastVerifiedAt: lastValidatedAt,
    );

    return EntitlementVerificationResult(
      isValid: true,
      status: EntitlementStatus.valid,
      message: 'Lisensi offline terverifikasi valid.',
      license: license,
      effectiveValidUntil: effectiveValidUntil,
    );
  }

  /// Clears local cached entitlement.
  Future<void> clearEntitlementCache() async {
    final prefs = _customPrefs ?? await SharedPreferences.getInstance();
    await prefs.remove(prefKeyPayload);
    await prefs.remove(prefKeySignature);
  }

  /// Constant-time string comparison to prevent timing attacks.
  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    int result = 0;
    for (int i = 0; i < a.length; i++) {
      result |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return result == 0;
  }
}
