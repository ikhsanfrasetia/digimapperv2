import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/providers/auth_providers.dart';
import 'login_screen.dart';
import 'email_verification_screen.dart';
import 'trial_request_screen.dart';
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
    final gateStatus = ref.watch(appGateStatusProvider);

    switch (gateStatus) {
      case AppGateStatus.loading:
        return const AnnotatedRegion<SystemUiOverlayStyle>(
          // Dark status bar icons on the white loading screen.
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
          ),
          child: Scaffold(
            backgroundColor: Color(0xFFFFFFFF),
            body: Center(
              child: CircularProgressIndicator(
                color: Color(0xFF10B981),
              ),
            ),
          ),
        );

      case AppGateStatus.unauthenticated:
        return const LoginScreen();

      case AppGateStatus.emailUnverified:
        return const EmailVerificationScreen();

      case AppGateStatus.noLicense:
      case AppGateStatus.deviceUnregistered:
      case AppGateStatus.trialPending:
      case AppGateStatus.trialRejected:
        return const TrialRequestScreen();

      case AppGateStatus.licenseActive:
        return const MainScreen();
    }
  }
}
