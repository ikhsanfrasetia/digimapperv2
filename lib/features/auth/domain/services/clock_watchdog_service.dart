import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ClockValidationStatus {
  valid,
  serverAnchorRollback,
  highWaterRollback,
  monotonicDrift,
  gnssDrift,
}

class ClockValidationResult {
  final bool isValid;
  final ClockValidationStatus status;
  final String message;

  const ClockValidationResult({
    required this.isValid,
    required this.status,
    required this.message,
  });

  static const ClockValidationResult valid = ClockValidationResult(
    isValid: true,
    status: ClockValidationStatus.valid,
    message: 'Jam sistem terverifikasi valid.',
  );
}

/// Multi-tiered Clock Defense Service for offline GIS tamper prevention.
///
/// Tiers:
/// 1. Server Anchor (current time >= lastValidatedAt - 5m)
/// 2. Local High-Water Mark (current time >= lastKnownDeviceTime - 5m)
/// 3. Monotonic Session Clock (internal Stopwatch check)
/// 4. Optional GNSS Hardware Atomic Time
class ClockWatchdogService {
  static const String prefKeyHighWater = 'digimapper_clock_high_water_ms';
  static const int toleranceMs = 5 * 60 * 1000; // 5 minutes tolerance

  final SharedPreferences? _customPrefs;
  final Stopwatch _sessionStopwatch = Stopwatch();
  int _sessionStartEpochMs = 0;

  ClockWatchdogService({SharedPreferences? customPrefs})
      : _customPrefs = customPrefs {
    _initSessionMonotonic();
  }

  void _initSessionMonotonic() {
    _sessionStopwatch.start();
    _sessionStartEpochMs = DateTime.now().millisecondsSinceEpoch;
  }

  /// Records/updates the high-water mark timestamp.
  Future<void> updateHighWaterMark({int? customTimeMs}) async {
    final nowMs = customTimeMs ?? DateTime.now().millisecondsSinceEpoch;
    final prefs = _customPrefs ?? await SharedPreferences.getInstance();
    final currentHighWater = prefs.getInt(prefKeyHighWater) ?? 0;

    if (nowMs > currentHighWater) {
      await prefs.setInt(prefKeyHighWater, nowMs);
    }
  }

  /// Retrieves the persisted high-water mark.
  Future<int> getHighWaterMark() async {
    final prefs = _customPrefs ?? await SharedPreferences.getInstance();
    return prefs.getInt(prefKeyHighWater) ?? 0;
  }

  /// Validates system time across all 4 defense tiers.
  Future<ClockValidationResult> validateSystemTime({
    required int lastValidatedAtMs,
    DateTime? customCurrentTime,
    DateTime? gnssUtcTime,
  }) async {
    final now = customCurrentTime ?? DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;

    // TIER 1: Server Anchor Validation
    if (lastValidatedAtMs > 0 && nowMs < (lastValidatedAtMs - toleranceMs)) {
      if (kDebugMode) {
        debugPrint('[ClockWatchdog] Tier 1 Triggered: System time ($nowMs) is before server anchor ($lastValidatedAtMs)');
      }
      return ClockValidationResult(
        isValid: false,
        status: ClockValidationStatus.serverAnchorRollback,
        message: 'Manipulasi waktu terdeteksi (Waktu sistem lebih lampau dari verifikasi server).',
      );
    }

    // TIER 2: Local High-Water Mark Validation
    final highWaterMs = await getHighWaterMark();
    if (highWaterMs > 0 && nowMs < (highWaterMs - toleranceMs)) {
      if (kDebugMode) {
        debugPrint('[ClockWatchdog] Tier 2 Triggered: System time ($nowMs) is before high-water mark ($highWaterMs)');
      }
      return ClockValidationResult(
        isValid: false,
        status: ClockValidationStatus.highWaterRollback,
        message: 'Manipulasi waktu terdeteksi (Jam sistem dimundurkan).',
      );
    }

    // TIER 3: Session Monotonic Watchdog Validation
    if (_sessionStopwatch.isRunning && _sessionStartEpochMs > 0) {
      final elapsedMs = _sessionStopwatch.elapsedMilliseconds;
      final expectedMinNowMs = _sessionStartEpochMs + elapsedMs - toleranceMs;
      if (nowMs < expectedMinNowMs) {
        if (kDebugMode) {
          debugPrint('[ClockWatchdog] Tier 3 Triggered: Session monotonic drift detected');
        }
        return ClockValidationResult(
          isValid: false,
          status: ClockValidationStatus.monotonicDrift,
          message: 'Pergeseran jam runtime terdeteksi selama sesi aktif.',
        );
      }
    }

    // TIER 4: Optional GNSS Atomic Time Validation (Non-blocking fallback)
    if (gnssUtcTime != null) {
      final gnssMs = gnssUtcTime.millisecondsSinceEpoch;
      final gnssToleranceMs = 15 * 60 * 1000; // 15 minutes GNSS tolerance
      if ((nowMs - gnssMs).abs() > gnssToleranceMs) {
        if (kDebugMode) {
          debugPrint('[ClockWatchdog] Tier 4 Triggered: GNSS UTC ($gnssMs) deviates from System Time ($nowMs)');
        }
        return ClockValidationResult(
          isValid: false,
          status: ClockValidationStatus.gnssDrift,
          message: 'Waktu sistem tidak selaras dengan waktu satelit GNSS.',
        );
      }
    }

    // If all checks pass, safely advance the high-water mark
    await updateHighWaterMark(customTimeMs: nowMs);

    return ClockValidationResult.valid;
  }

  /// Resets session monotonic baseline (strictly for testing).
  @visibleForTesting
  void resetSessionForTesting({int? newSessionStartMs}) {
    _sessionStopwatch.reset();
    _sessionStopwatch.start();
    _sessionStartEpochMs = newSessionStartMs ?? DateTime.now().millisecondsSinceEpoch;
  }
}
