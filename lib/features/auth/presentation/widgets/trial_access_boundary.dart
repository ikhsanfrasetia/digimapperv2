import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/providers/auth_providers.dart';
import '../../../tracking/domain/services/background_tracking_service.dart';
import '../screens/app_gate_screen.dart';

/// Covers the entire Navigator, including routes/dialogs opened before expiry.
class TrialAccessBoundary extends ConsumerStatefulWidget {
  final Widget child;
  const TrialAccessBoundary({super.key, required this.child});

  @override
  ConsumerState<TrialAccessBoundary> createState() =>
      _TrialAccessBoundaryState();
}

class _TrialAccessBoundaryState extends ConsumerState<TrialAccessBoundary>
    with WidgetsBindingObserver {
  bool _hadAccess = false;
  String? _lastGrant;
  final _blockedNavigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(licenseAccessTimeProvider);
      ref.invalidate(offlineEntitlementVerificationProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(appGateStatusProvider);
    if (status == AppGateStatus.licenseActive) {
      _hadAccess = true;
      final license =
          ref.watch(currentLicenseProvider).valueOrNull ??
          ref
              .watch(offlineEntitlementVerificationProvider)
              .valueOrNull
              ?.license;
      final deadline = license?.isTrial == true ? license?.expiresAt : null;
      final grant = '${license?.licenseId}:${deadline?.millisecondsSinceEpoch}';
      if (_lastGrant != grant) {
        _lastGrant = grant;
        unawaited(BackgroundTrackingService.setTrialDeadline(deadline));
      }
    }
    final blocked = _hadAccess && status != AppGateStatus.licenseActive;
    // Keep routes mounted while covered so a background navigation cannot
    // expose a previously opened map, export page, or dialog.
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(offstage: blocked, child: widget.child),
        if (blocked)
          HeroControllerScope.none(
            child: Navigator(
              key: _blockedNavigatorKey,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => const AppGateScreen(),
              ),
            ),
          ),
      ],
    );
  }
}
