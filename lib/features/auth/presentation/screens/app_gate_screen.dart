import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/providers/auth_providers.dart';
import 'login_screen.dart';
import 'email_verification_screen.dart';
import 'trial_request_screen.dart';
import 'storage_gate.dart';
import '../../../../main.dart';

/// AppGate acts as the central router and access gate of DigiMapper.
///
/// Gates application access safely according to:
/// 1. Authentication state (Signed in vs Anonymous)
/// 2. Email verification (Verified vs Unverified)
/// 3. License state (Active license vs Trial Request vs Unlicensed)
class AppGateScreen extends ConsumerWidget {
  const AppGateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Storage permission is required before anything else: the user's data
    // lives in Download/DigiMapper so it survives uninstalling the app.
    return StoragePermissionGate(child: _gate(ref));
  }

  Widget _gate(WidgetRef ref) {
    final gateStatus = ref.watch(appGateStatusProvider);

    switch (gateStatus) {
      case AppGateStatus.loading:
        return const _AccessLoadingScreen();

      case AppGateStatus.unauthenticated:
        return const LoginScreen();

      case AppGateStatus.emailUnverified:
        return const EmailVerificationScreen();

      case AppGateStatus.noLicense:
      case AppGateStatus.deviceUnregistered:
      case AppGateStatus.trialPending:
      case AppGateStatus.trialRejected:
      case AppGateStatus.trialExpired:
        return const TrialRequestScreen();

      case AppGateStatus.licenseActive:
        final uid = ref.watch(authStateProvider).valueOrNull?.uid;
        if (uid == null) return const _AccessLoadingScreen();
        // Each account works in its own folder: Download/DigiMapper/users/<uid>.
        return UserWorkspaceGate(
          key: ValueKey('workspace_$uid'),
          uid: uid,
          child: const MainScreen(),
        );
    }
  }
}

class _AccessLoadingScreen extends ConsumerStatefulWidget {
  const _AccessLoadingScreen();
  @override
  ConsumerState<_AccessLoadingScreen> createState() =>
      _AccessLoadingScreenState();
}

class _AccessLoadingScreenState extends ConsumerState<_AccessLoadingScreen> {
  Timer? _timer;
  bool _timedOut = false;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => _timedOut = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _retry() {
    setState(() => _timedOut = false);
    _startTimer();
    ref.invalidate(authStateProvider);
    ref.invalidate(currentUserProfileProvider);
    ref.invalidate(currentLicenseProvider);
    ref.invalidate(currentTrialRequestProvider);
    ref.invalidate(currentDeviceProvider);
    ref.invalidate(offlineEntitlementVerificationProvider);
    ref.invalidate(licenseAccessTimeProvider);
  }

  Future<void> _signOut() async {
    final repository = ref.read(authRepositoryProvider);
    try {
      await repository.signOut();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal keluar. Silakan coba lagi.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_timedOut)
                    const CircularProgressIndicator(color: Color(0xFF10B981))
                  else ...[
                    const Icon(
                      Icons.cloud_off_outlined,
                      size: 40,
                      color: Color(0xFF64748B),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Pemeriksaan akses belum selesai',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Periksa koneksi internet, lalu coba lagi. Akses tetap menunggu verifikasi akun dan lisensi.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF64748B)),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _retry,
                      child: const Text('Coba lagi'),
                    ),
                    TextButton(
                      onPressed: _signOut,
                      child: const Text('Keluar akun'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
