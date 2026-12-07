import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../auth/domain/providers/auth_providers.dart';
import '../../domain/providers/tracking_providers.dart';
import 'tracking_start_feedback.dart';

/// Snapshot of runtime permission states required or recommended for reliable
/// background GPS tracking.
class TrackingPermissionSnapshot {
  final bool locationWhenInUse;
  final bool locationWhenInUsePermanentlyDenied;
  final bool locationAlways;
  final bool locationAlwaysPermanentlyDenied;
  final bool notification;
  final bool notificationPermanentlyDenied;
  final bool ignoreBatteryOptimizations;
  final bool ignoreBatteryPermanentlyDenied;
  final bool activityRecognition;
  final bool activityRecognitionPermanentlyDenied;

  const TrackingPermissionSnapshot({
    required this.locationWhenInUse,
    this.locationWhenInUsePermanentlyDenied = false,
    required this.locationAlways,
    this.locationAlwaysPermanentlyDenied = false,
    required this.notification,
    this.notificationPermanentlyDenied = false,
    required this.ignoreBatteryOptimizations,
    this.ignoreBatteryPermanentlyDenied = false,
    required this.activityRecognition,
    this.activityRecognitionPermanentlyDenied = false,
  });

  /// Both mandatory prerequisites (`locationAlways` + `notification`).
  bool get mandatoryGranted => locationAlways && notification;

  /// Both strongly recommended optimizations (battery + physical activity).
  bool get recommendedGranted =>
      ignoreBatteryOptimizations && activityRecognition;

  bool get isFullyReady => mandatoryGranted && recommendedGranted;
}

/// Result returned when closing [TrackingPermissionChecklistSheet].
class TrackingChecklistOutcome {
  final bool proceed;
  final TrackingPermissionSnapshot? snapshot;

  const TrackingChecklistOutcome({
    required this.proceed,
    this.snapshot,
  });
}

/// Abstraction over `permission_handler` & `geolocator` so the checklist and
/// pre-tracking gatekeeper can be verified in widget tests.
abstract class TrackingPermissionAdapter {
  Future<bool> isLocationServiceEnabled();
  Future<TrackingPermissionSnapshot> checkSnapshot();
  Future<PermissionStatus> requestLocationWhenInUse();
  Future<PermissionStatus> requestLocationAlways();
  Future<PermissionStatus> requestNotification();
  Future<PermissionStatus> requestIgnoreBatteryOptimizations();
  Future<PermissionStatus> requestActivityRecognition();
  Future<bool> openSystemAppSettings();
}

class DeviceTrackingPermissionAdapter implements TrackingPermissionAdapter {
  const DeviceTrackingPermissionAdapter();

  @override
  Future<bool> isLocationServiceEnabled() {
    if (!Platform.isAndroid && !Platform.isIOS) return Future.value(true);
    return Geolocator.isLocationServiceEnabled();
  }

  @override
  Future<TrackingPermissionSnapshot> checkSnapshot() async {
    if (!Platform.isAndroid) {
      if (Platform.isIOS) {
        final fg = await Permission.locationWhenInUse.status;
        final bg = await Permission.locationAlways.status;
        return TrackingPermissionSnapshot(
          locationWhenInUse: fg.isGranted,
          locationWhenInUsePermanentlyDenied: fg.isPermanentlyDenied,
          locationAlways: bg.isGranted,
          locationAlwaysPermanentlyDenied: bg.isPermanentlyDenied,
          notification: true,
          ignoreBatteryOptimizations: true,
          activityRecognition: true,
        );
      }
      return const TrackingPermissionSnapshot(
        locationWhenInUse: true,
        locationAlways: true,
        notification: true,
        ignoreBatteryOptimizations: true,
        activityRecognition: true,
      );
    }

    final fg = await Permission.locationWhenInUse.status;
    final bg = await Permission.locationAlways.status;
    final notif = await Permission.notification.status;
    final battery = await Permission.ignoreBatteryOptimizations.status;
    final activity = await Permission.activityRecognition.status;

    return TrackingPermissionSnapshot(
      locationWhenInUse: fg.isGranted,
      locationWhenInUsePermanentlyDenied: fg.isPermanentlyDenied,
      locationAlways: bg.isGranted,
      locationAlwaysPermanentlyDenied: bg.isPermanentlyDenied,
      notification: notif.isGranted,
      notificationPermanentlyDenied: notif.isPermanentlyDenied,
      ignoreBatteryOptimizations: battery.isGranted,
      ignoreBatteryPermanentlyDenied: battery.isPermanentlyDenied,
      activityRecognition: activity.isGranted,
      activityRecognitionPermanentlyDenied: activity.isPermanentlyDenied,
    );
  }

  @override
  Future<PermissionStatus> requestLocationWhenInUse() =>
      Permission.locationWhenInUse.request();

  @override
  Future<PermissionStatus> requestLocationAlways() =>
      Permission.locationAlways.request();

  @override
  Future<PermissionStatus> requestNotification() =>
      Permission.notification.request();

  @override
  Future<PermissionStatus> requestIgnoreBatteryOptimizations() =>
      Permission.ignoreBatteryOptimizations.request();

  @override
  Future<PermissionStatus> requestActivityRecognition() =>
      Permission.activityRecognition.request();

  @override
  Future<bool> openSystemAppSettings() => openAppSettings();
}

/// Modal bottom sheet displaying readiness status of the 4 permissions needed
/// for uninterrupted background GPS tracking.
class TrackingPermissionChecklistSheet extends StatefulWidget {
  final bool isStartFlow;
  final TrackingPermissionAdapter adapter;

  const TrackingPermissionChecklistSheet({
    super.key,
    this.isStartFlow = false,
    this.adapter = const DeviceTrackingPermissionAdapter(),
  });

  static Future<TrackingChecklistOutcome> show(
    BuildContext context, {
    bool isStartFlow = false,
    TrackingPermissionAdapter adapter = const DeviceTrackingPermissionAdapter(),
  }) async {
    final result = await showModalBottomSheet<TrackingChecklistOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => TrackingPermissionChecklistSheet(
        isStartFlow: isStartFlow,
        adapter: adapter,
      ),
    );
    return result ?? const TrackingChecklistOutcome(proceed: false);
  }

  @override
  State<TrackingPermissionChecklistSheet> createState() =>
      _TrackingPermissionChecklistSheetState();
}

class _TrackingPermissionChecklistSheetState
    extends State<TrackingPermissionChecklistSheet> with WidgetsBindingObserver {
  static const _primary = Color(0xFF10B981);
  static const _ink = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);
  static const _border = Color(0xFFE2E8F0);
  static const _amber = Color(0xFFD97706);

  TrackingPermissionSnapshot? _snapshot;
  bool _busy = false;
  bool _batteryFallbackNeeded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    try {
      final snap = await widget.adapter.checkSnapshot();
      if (mounted) {
        setState(() {
          _snapshot = snap;
          if (snap.ignoreBatteryOptimizations) {
            _batteryFallbackNeeded = false;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _handleLocationAlways() async {
    final current = _snapshot;
    if (current == null || _busy) return;
    setState(() => _busy = true);
    try {
      // 1. Ensure foreground location (`locationWhenInUse`) is granted first.
      if (!current.locationWhenInUse) {
        if (current.locationWhenInUsePermanentlyDenied) {
          await widget.adapter.openSystemAppSettings();
          return;
        }
        final fgStatus = await widget.adapter.requestLocationWhenInUse();
        if (!fgStatus.isGranted) {
          if (fgStatus.isPermanentlyDenied) {
            await widget.adapter.openSystemAppSettings();
          }
          return;
        }
      }

      if (!mounted) return;
      final refreshed = await widget.adapter.checkSnapshot();
      if (refreshed.locationAlways) return;

      // 2. Show clear rationale dialog before launching Android settings / background prompt.
      if (!mounted) return;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text(
            'Pilih "Izinkan sepanjang waktu"',
            style: TextStyle(color: _ink, fontWeight: FontWeight.bold, fontSize: 16),
          ),
          content: const Text(
            'Pada halaman pengaturan izin lokasi Android berikutnya, pilih opsi '
            '"Izinkan sepanjang waktu" (Allow all the time) agar perekaman rute '
            'tidak terputus saat layar HP dikunci.',
            style: TextStyle(color: _muted, fontSize: 13, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal', style: TextStyle(color: _muted)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _primary),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Buka Izin Lokasi'),
            ),
          ],
        ),
      );
      if (proceed != true) return;

      if (refreshed.locationAlwaysPermanentlyDenied) {
        await widget.adapter.openSystemAppSettings();
      } else {
        final bgStatus = await widget.adapter.requestLocationAlways();
        if (bgStatus.isPermanentlyDenied) {
          await widget.adapter.openSystemAppSettings();
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _handleNotification() async {
    final current = _snapshot;
    if (current == null || _busy) return;
    setState(() => _busy = true);
    try {
      if (current.notificationPermanentlyDenied) {
        await widget.adapter.openSystemAppSettings();
      } else {
        final status = await widget.adapter.requestNotification();
        if (status.isPermanentlyDenied) {
          await widget.adapter.openSystemAppSettings();
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _handleBatteryOptimization() async {
    final current = _snapshot;
    if (current == null || _busy) return;
    setState(() => _busy = true);
    try {
      if (current.ignoreBatteryPermanentlyDenied || _batteryFallbackNeeded) {
        await widget.adapter.openSystemAppSettings();
      } else {
        final status = await widget.adapter.requestIgnoreBatteryOptimizations();
        if (!status.isGranted && mounted) {
          setState(() => _batteryFallbackNeeded = true);
        }
      }
    } catch (_) {
      await widget.adapter.openSystemAppSettings();
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _handleActivityRecognition() async {
    final current = _snapshot;
    if (current == null || _busy) return;
    setState(() => _busy = true);
    try {
      if (current.activityRecognitionPermanentlyDenied) {
        await widget.adapter.openSystemAppSettings();
      } else {
        final status = await widget.adapter.requestActivityRecognition();
        if (status.isPermanentlyDenied) {
          await widget.adapter.openSystemAppSettings();
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snapshot;
    final mandatoryOk = snap?.mandatoryGranted ?? false;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            16 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: _primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.verified_user_outlined,
                      color: _primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Kesiapan Perekaman GPS',
                          style: TextStyle(
                            color: _ink,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Lengkapi izin wajib agar rute tidak terputus saat layar mati.',
                          style: TextStyle(color: _muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: snap == null
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Center(
                            child: CircularProgressIndicator(color: _primary),
                          ),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _PermissionChecklistTile(
                              title: 'Lokasi Sepanjang Waktu',
                              badgeText: 'WAJIB',
                              badgeColor: const Color(0xFFDC2626),
                              description:
                                  'Agar perekaman rute tetap berjalan saat layar HP dikunci atau aplikasi diminimalkan.',
                              granted: snap.locationAlways,
                              permanentlyDenied:
                                  snap.locationAlwaysPermanentlyDenied,
                              busy: _busy,
                              onActivate: _handleLocationAlways,
                            ),
                            const SizedBox(height: 10),
                            _PermissionChecklistTile(
                              title: 'Notifikasi Layanan',
                              badgeText: 'WAJIB',
                              badgeColor: const Color(0xFFDC2626),
                              description:
                                  'Menampilkan status perekaman aktif agar sistem Android tidak menghentikan proses.',
                              granted: snap.notification,
                              permanentlyDenied:
                                  snap.notificationPermanentlyDenied,
                              busy: _busy,
                              onActivate: _handleNotification,
                            ),
                            const SizedBox(height: 10),
                            _PermissionChecklistTile(
                              title: 'Bebas Pembatasan Baterai',
                              badgeText: 'SANGAT DISARANKAN',
                              badgeColor: _amber,
                              description:
                                  'Mencegah HP (terutama Xiaomi, Oppo, Vivo, Realme, Samsung) mematikan GPS secara paksa setelah layar mati > 15 menit.',
                              granted: snap.ignoreBatteryOptimizations,
                              permanentlyDenied:
                                  snap.ignoreBatteryPermanentlyDenied,
                              busy: _busy,
                              onActivate: _handleBatteryOptimization,
                              fallbackAction:
                                  (!snap.ignoreBatteryOptimizations &&
                                          _batteryFallbackNeeded)
                                      ? TextButton.icon(
                                          onPressed: _busy
                                              ? null
                                              : () async {
                                                  await widget.adapter
                                                      .openSystemAppSettings();
                                                  await _refresh();
                                                },
                                          style: TextButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            minimumSize: Size.zero,
                                            tapTargetSize:
                                                MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          icon: const Icon(
                                            Icons.settings_outlined,
                                            size: 14,
                                          ),
                                          label: const Text(
                                            'Buka Pengaturan Baterai/Aplikasi',
                                            style: TextStyle(fontSize: 11.5),
                                          ),
                                        )
                                      : null,
                            ),
                            const SizedBox(height: 10),
                            _PermissionChecklistTile(
                              title: 'Deteksi Aktivitas Fisik',
                              badgeText: 'DIREKOMENDASIKAN',
                              badgeColor: const Color(0xFF0369A1),
                              description:
                                  'Menghemat baterai dan mengunci titik koordinat agar tidak loncat saat berhenti di tempat.',
                              granted: snap.activityRecognition,
                              permanentlyDenied:
                                  snap.activityRecognitionPermanentlyDenied,
                              busy: _busy,
                              onActivate: _handleActivityRecognition,
                            ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(
                        TrackingChecklistOutcome(
                          proceed: false,
                          snapshot: snap,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _muted,
                        side: const BorderSide(color: _border),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Tutup / Nanti',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: mandatoryOk
                          ? () => Navigator.of(context).pop(
                              TrackingChecklistOutcome(
                                proceed: true,
                                snapshot: snap,
                              ),
                            )
                          : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: _primary,
                        disabledBackgroundColor: const Color(0xFFCBD5E1),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Lanjutkan Tracking',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionChecklistTile extends StatelessWidget {
  final String title;
  final String badgeText;
  final Color badgeColor;
  final String description;
  final bool granted;
  final bool permanentlyDenied;
  final bool busy;
  final VoidCallback onActivate;
  final Widget? fallbackAction;

  const _PermissionChecklistTile({
    required this.title,
    required this.badgeText,
    required this.badgeColor,
    required this.description,
    required this.granted,
    required this.permanentlyDenied,
    required this.busy,
    required this.onActivate,
    this.fallbackAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: granted ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: granted
              ? const Color(0xFF10B981).withValues(alpha: 0.4)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              granted ? Icons.check_circle : Icons.radio_button_unchecked,
              color: granted ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badgeText,
                        style: TextStyle(
                          color: badgeColor,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
                if (fallbackAction != null) ...[
                  const SizedBox(height: 6),
                  fallbackAction!,
                ],
              ],
            ),
          ),
          if (!granted) ...[
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: busy ? null : onActivate,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFECFDF5),
                foregroundColor: const Color(0xFF047857),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                permanentlyDenied ? 'Pengaturan' : 'Aktifkan',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Pre-tracking gatekeeper used by UI Start Tracking triggers.
///
/// If mandatory (`locationAlways` & `notification`) are granted and either
/// recommended permissions (`ignoreBatteryOptimizations` & `activityRecognition`)
/// are granted or the user already skipped them in this session, tracking starts
/// immediately without showing a dialog. Otherwise presents
/// [TrackingPermissionChecklistSheet] and automatically starts tracking as soon
/// as the user taps "Lanjutkan Tracking".
Future<TrackingStartResult?> startTrackingWithPermissionGate(
  BuildContext context,
  WidgetRef ref, {
  required String trackName,
  String? projectId,
  TrackingPermissionAdapter adapter = const DeviceTrackingPermissionAdapter(),
  @visibleForTesting bool bypassPlatformCheck = false,
}) async {
  ref.invalidate(licenseAccessTimeProvider);
  if (ref.read(appGateStatusProvider) != AppGateStatus.licenseActive) {
    const denied = TrackingStartResult.failed(
      TrackingStartFailure.trialAccessDenied,
    );
    if (context.mounted) showTrackingStartFailure(context, denied);
    return denied;
  }

  if (bypassPlatformCheck || Platform.isAndroid || Platform.isIOS) {
    final gpsOn = await adapter.isLocationServiceEnabled();
    if (!gpsOn) {
      const disabled = TrackingStartResult.failed(
        TrackingStartFailure.locationServiceDisabled,
      );
      if (context.mounted) showTrackingStartFailure(context, disabled);
      return disabled;
    }

    final snapshot = await adapter.checkSnapshot();
    final skippedRecommended = ref.read(hasSkippedRecommendedPermissionsProvider);
    final needsChecklist =
        !snapshot.mandatoryGranted ||
        (!snapshot.recommendedGranted && !skippedRecommended);

    if (needsChecklist) {
      if (!context.mounted) return null;
      final outcome = await TrackingPermissionChecklistSheet.show(
        context,
        isStartFlow: true,
        adapter: adapter,
      );
      if (outcome.proceed &&
          outcome.snapshot != null &&
          !outcome.snapshot!.recommendedGranted) {
        ref.read(hasSkippedRecommendedPermissionsProvider.notifier).state = true;
      }
      if (!outcome.proceed) {
        return null;
      }
    }
  }

  final result = await ref.read(trackingStatsProvider.notifier).start(
        trackName,
        projectId: projectId,
        promptOptionalActivity: false,
      );
  if (!result.isStarted && context.mounted) {
    showTrackingStartFailure(context, result);
  }
  return result;
}
