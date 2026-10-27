import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/auth_repository.dart';
import '../../data/device_repository.dart';
import '../../data/license_repository.dart';
import '../../data/trial_request_repository.dart';
import '../../data/user_profile_repository.dart';
import '../models/device_model.dart';
import '../models/license_model.dart';
import '../models/trial_request.dart';
import '../models/user_profile.dart';
import '../services/device_identity_service.dart';
import '../services/offline_entitlement_service.dart';
import '../services/seat_attestation_service.dart';
import '../services/secure_key_service.dart';

// Repository Providers
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository();
});

final userProfileRepositoryProvider = Provider<UserProfileRepository>((ref) {
  return UserProfileRepository();
});

final trialRequestRepositoryProvider = Provider<TrialRequestRepository>((ref) {
  return TrialRequestRepository();
});

final licenseRepositoryProvider = Provider<LicenseRepository>((ref) {
  return LicenseRepository();
});

final deviceRepositoryProvider = Provider<DeviceRepository>((ref) {
  return DeviceRepository();
});

// Secure Key, Seat Attestation & Offline Entitlement Providers
final secureKeyServiceProvider = Provider<SecureKeyService>((ref) {
  return SecureKeyService();
});

final seatAttestationServiceProvider = Provider<SeatAttestationService>((ref) {
  return SeatAttestationService();
});

final offlineEntitlementServiceProvider = Provider<OfflineEntitlementService>((
  ref,
) {
  final keyService = ref.watch(secureKeyServiceProvider);
  return OfflineEntitlementService(keyService: keyService);
});

// Device Identity Provider
final installationIdProvider = FutureProvider<String>((ref) async {
  return await DeviceIdentityService.getInstallationId();
});

// Current Device Binding Provider (Option A Fast-Path Watcher)
final currentDeviceProvider = StreamProvider<DeviceModel?>((ref) {
  // Firestore listeners can terminate with permission-denied on sign-out.
  // Recreate this listener for each auth session, not only installation changes.
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(null);
  final installIdAsync = ref.watch(installationIdProvider);
  final installId = installIdAsync.valueOrNull;
  if (installId == null || installId.isEmpty) {
    return Stream.value(null);
  }

  final deviceRepo = ref.watch(deviceRepositoryProvider);
  return deviceRepo.watchDevice(installId);
});

// Auth State Provider
final authStateProvider = StreamProvider<User?>((ref) {
  final repo = ref.watch(authRepositoryProvider);
  return repo.authStateChanges;
});

// Current User Profile Provider
final currentUserProfileProvider = StreamProvider<UserProfile?>((ref) {
  final authUserAsync = ref.watch(authStateProvider);
  final user = authUserAsync.valueOrNull;
  if (user == null) {
    return Stream.value(null);
  }

  final userRepo = ref.watch(userProfileRepositoryProvider);
  return userRepo.watchUserProfile(user.uid);
});

// Current User's Active License Provider (Online with Offline Cache Fallback & Seat Attestation)
final currentLicenseProvider = StreamProvider<LicenseModel?>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(null);
  final userProfileAsync = ref.watch(currentUserProfileProvider);
  final profile = userProfileAsync.valueOrNull;
  var activeLicenseId = profile?.activeLicenseId;
  if (activeLicenseId == null || activeLicenseId.isEmpty) {
    final trial = ref.watch(currentTrialRequestProvider).valueOrNull;
    if (trial?.status == 'APPROVED') activeLicenseId = trial?.licenseId;
  }

  if (activeLicenseId == null || activeLicenseId.isEmpty) {
    return Stream.value(null);
  }

  final licenseRepo = ref.watch(licenseRepositoryProvider);
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
  });
  return licenseRepo.watchLicense(activeLicenseId).map((license) {
    if (license != null && license.isValid) {
      // Background async persistence to offline entitlement store
      final entitlementService = ref.read(offlineEntitlementServiceProvider);
      unawaited(
        ref
            .read(installationIdProvider.future)
            .then((installId) async {
              if (disposed ||
                  ref.read(authStateProvider).valueOrNull?.uid != user.uid) {
                return;
              }
              await entitlementService.saveOnlineEntitlement(
                license: license,
                installationId: installId,
              );
              // The deadline watcher may have loaded the cache before this
              // write. Refresh verification so a later network error uses it.
              if (!disposed) {
                ref.invalidate(offlineEntitlementVerificationProvider);
              }
            })
            .catchError((Object error) {
              // A cache write failure must not become an unhandled async error.
            }),
      );
    }
    return license;
  });
});

// Verified Offline Entitlement State Provider
final offlineEntitlementVerificationProvider =
    FutureProvider<EntitlementVerificationResult>((ref) async {
      final authUserAsync = ref.watch(authStateProvider);
      final user = authUserAsync.valueOrNull;
      final entitlementService = ref.watch(offlineEntitlementServiceProvider);
      return await entitlementService.verifyOfflineEntitlement(
        expectedUserId: user?.uid,
      );
    });

/// Recomputed at a deadline and explicitly invalidated on app resume.
/// Only the clock depends on the license; the license stream never depends on it.
final licenseAccessTimeProvider = Provider<DateTime>((ref) {
  final now = DateTime.now();
  final license = ref.watch(currentLicenseProvider).valueOrNull;
  final offline = ref.watch(offlineEntitlementVerificationProvider).valueOrNull;
  final deadlines = <DateTime>[
    if (license?.expiresAt != null) license!.expiresAt!,
    if (offline?.effectiveValidUntil != null) offline!.effectiveValidUntil!,
  ].where((date) => date.isAfter(now)).toList()..sort();
  // A short upper bound also detects device clock changes while foregrounded.
  var delay = const Duration(seconds: 30);
  if (deadlines.isNotEmpty && deadlines.first.difference(now) < delay) {
    delay = deadlines.first.difference(now);
  }
  final timer = Timer(delay, ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return now;
});

// Current User's Latest Trial Request Provider
final currentTrialRequestProvider = StreamProvider<TrialRequest?>((ref) {
  final authUserAsync = ref.watch(authStateProvider);
  final user = authUserAsync.valueOrNull;
  if (user == null) {
    return Stream.value(null);
  }

  final trialRepo = ref.watch(trialRequestRepositoryProvider);
  return trialRepo.watchUserTrialRequests(user.uid).map((list) {
    if (list.isEmpty) return null;
    return list.first; // Latest trial request
  });
});

enum AppGateStatus {
  loading,
  unauthenticated,
  emailUnverified,
  noLicense,
  deviceUnregistered,
  trialPending,
  trialRejected,
  trialExpired,
  licenseActive,
}

// App Access Gate State Evaluator (Online & Offline Entitlement Gating)
final appGateStatusProvider = Provider<AppGateStatus>((ref) {
  final auth = ref.watch(authStateProvider);
  final now = ref.watch(licenseAccessTimeProvider);

  AppGateStatus pendingOrExpired() {
    final trial = ref.watch(currentTrialRequestProvider);
    return trial.when(
      loading: () => AppGateStatus.loading,
      error: (error, stack) => AppGateStatus.trialExpired,
      data: (request) => switch (request?.status) {
        'PENDING_APPROVAL' => AppGateStatus.trialPending,
        'REJECTED' => AppGateStatus.trialRejected,
        _ => AppGateStatus.trialExpired,
      },
    );
  }

  AppGateStatus offlineAccess() {
    return ref
        .watch(offlineEntitlementVerificationProvider)
        .when(
          loading: () => AppGateStatus.loading,
          error: (error, stack) => AppGateStatus.noLicense,
          data: (result) {
            if (result.status == EntitlementStatus.hardExpired) {
              return pendingOrExpired();
            }
            final license = result.license;
            if (!result.isValid || license == null) {
              return AppGateStatus.noLicense;
            }
            if (license.isTrial && license.isExpiredAt(now)) {
              return pendingOrExpired();
            }
            final deadline = result.effectiveValidUntil;
            if (deadline != null && !now.isBefore(deadline)) {
              return AppGateStatus.noLicense;
            }
            return license.isValidAt(now)
                ? AppGateStatus.licenseActive
                : AppGateStatus.noLicense;
          },
        );
  }

  AppGateStatus evaluateLicense(String userId) {
    return ref
        .watch(currentLicenseProvider)
        .when(
          loading: () => AppGateStatus.loading,
          error: (error, stack) => offlineAccess(),
          data: (license) {
            if (license == null || license.userId != userId) {
              return AppGateStatus.noLicense;
            }
            if (license.isTrial && license.isExpiredAt(now)) {
              return pendingOrExpired();
            }
            if (!license.isValidAt(now)) return AppGateStatus.noLicense;
            // Keep the existing device-binding policy; no attestation changes here.
            // Preserve the pre-existing optional device-read policy. AsyncError
            // must never throw through the access gate; license validity above
            // remains mandatory, and readable inactive/mismatched seats deny.
            final device = ref.watch(currentDeviceProvider).valueOrNull;
            if (device != null &&
                ((!device.isActive) ||
                    (device.licenseId != null &&
                        device.licenseId != license.licenseId))) {
              return AppGateStatus.deviceUnregistered;
            }
            return AppGateStatus.licenseActive;
          },
        );
  }

  return auth.when(
    loading: () => AppGateStatus.loading,
    error: (error, stack) => AppGateStatus.unauthenticated,
    data: (user) {
      if (user == null) return AppGateStatus.unauthenticated;
      if (!user.emailVerified) return AppGateStatus.emailUnverified;
      return ref
          .watch(currentUserProfileProvider)
          .when(
            loading: () => AppGateStatus.loading,
            error: (error, stack) => offlineAccess(),
            data: (profile) {
              if (profile?.activeLicenseId?.isNotEmpty == true) {
                return evaluateLicense(user.uid);
              }
              return ref
                  .watch(currentTrialRequestProvider)
                  .when(
                    loading: () => AppGateStatus.loading,
                    error: (error, stack) => AppGateStatus.noLicense,
                    data: (trial) {
                      if (trial?.status == 'PENDING_APPROVAL') {
                        return AppGateStatus.trialPending;
                      }
                      if (trial?.status == 'REJECTED') {
                        return AppGateStatus.trialRejected;
                      }
                      if (trial?.status == 'APPROVED' &&
                          trial?.licenseId?.isNotEmpty == true) {
                        return evaluateLicense(user.uid);
                      }
                      return AppGateStatus.noLicense;
                    },
                  );
            },
          );
    },
  );
});
