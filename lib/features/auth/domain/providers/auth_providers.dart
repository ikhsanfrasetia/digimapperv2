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

final offlineEntitlementServiceProvider = Provider<OfflineEntitlementService>((ref) {
  final keyService = ref.watch(secureKeyServiceProvider);
  return OfflineEntitlementService(keyService: keyService);
});

// Device Identity Provider
final installationIdProvider = FutureProvider<String>((ref) async {
  return await DeviceIdentityService.getInstallationId();
});

// Current Device Binding Provider (Option A Fast-Path Watcher)
final currentDeviceProvider = StreamProvider<DeviceModel?>((ref) {
  final installIdAsync = ref.watch(installationIdProvider);
  final installId = installIdAsync.value;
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
  final user = authUserAsync.value;
  if (user == null) {
    return Stream.value(null);
  }

  final userRepo = ref.watch(userProfileRepositoryProvider);
  return userRepo.watchUserProfile(user.uid);
});

// Current User's Active License Provider (Online with Offline Cache Fallback & Seat Attestation)
final currentLicenseProvider = StreamProvider<LicenseModel?>((ref) {
  final userProfileAsync = ref.watch(currentUserProfileProvider);
  final profile = userProfileAsync.value;
  final activeLicenseId = profile?.activeLicenseId;

  if (activeLicenseId == null || activeLicenseId.isEmpty) {
    return Stream.value(null);
  }

  final licenseRepo = ref.watch(licenseRepositoryProvider);
  return licenseRepo.watchLicense(activeLicenseId).map((license) {
    if (license != null && license.isValid) {
      // Background async persistence to offline entitlement store
      ref.read(installationIdProvider.future).then((installId) {
        ref.read(offlineEntitlementServiceProvider).saveOnlineEntitlement(
              license: license,
              installationId: installId,
            );
      });
    }
    return license;
  });
});

// Verified Offline Entitlement State Provider
final offlineEntitlementVerificationProvider = FutureProvider<EntitlementVerificationResult>((ref) async {
  final authUserAsync = ref.watch(authStateProvider);
  final user = authUserAsync.value;
  final entitlementService = ref.watch(offlineEntitlementServiceProvider);
  return await entitlementService.verifyOfflineEntitlement(
    expectedUserId: user?.uid,
  );
});

// Current User's Latest Trial Request Provider
final currentTrialRequestProvider = StreamProvider<TrialRequest?>((ref) {
  final authUserAsync = ref.watch(authStateProvider);
  final user = authUserAsync.value;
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
  licenseActive,
}

// App Access Gate State Evaluator (Online & Offline Entitlement Gating)
final appGateStatusProvider = Provider<AppGateStatus>((ref) {
  final authState = ref.watch(authStateProvider);

  return authState.when(
    loading: () => AppGateStatus.loading,
    error: (err, stack) => AppGateStatus.unauthenticated,
    data: (user) {
      if (user == null) {
        return AppGateStatus.unauthenticated;
      }

      if (!user.emailVerified) {
        return AppGateStatus.emailUnverified;
      }

      final profileAsync = ref.watch(currentUserProfileProvider);
      return profileAsync.when(
        loading: () => AppGateStatus.loading,
        error: (err, stack) {
          // Offline fallback: Evaluate verified offline entitlement for this user
          final offlineAsync = ref.watch(offlineEntitlementVerificationProvider);
          return offlineAsync.when(
            loading: () => AppGateStatus.loading,
            error: (e, s) => AppGateStatus.noLicense,
            data: (result) {
              if (result.isValid && result.license != null) {
                return AppGateStatus.licenseActive;
              }
              return AppGateStatus.noLicense;
            },
          );
        },
        data: (profile) {
          // If profile has an active license, evaluate license and device binding
          if (profile?.activeLicenseId != null && profile!.activeLicenseId!.isNotEmpty) {
            final licenseAsync = ref.watch(currentLicenseProvider);
            return licenseAsync.when(
              loading: () => AppGateStatus.loading,
              error: (err, stack) {
                // Offline fallback when license query errors
                final offlineAsync = ref.watch(offlineEntitlementVerificationProvider);
                return offlineAsync.when(
                  loading: () => AppGateStatus.loading,
                  error: (e, s) => AppGateStatus.noLicense,
                  data: (result) {
                    if (result.isValid && result.license != null) {
                      return AppGateStatus.licenseActive;
                    }
                    return AppGateStatus.noLicense;
                  },
                );
              },
              data: (license) {
                if (license != null && license.isValid) {
                  // Option A Fast-Path Device Seat Binding Check
                  final deviceAsync = ref.watch(currentDeviceProvider);
                  if (deviceAsync.hasValue) {
                    final dev = deviceAsync.value;
                    if (dev != null && dev.licenseId != null && dev.licenseId != license.licenseId) {
                      return AppGateStatus.deviceUnregistered;
                    }
                    if (dev != null && !dev.isActive) {
                      return AppGateStatus.deviceUnregistered;
                    }
                  }
                  return AppGateStatus.licenseActive;
                }
                return AppGateStatus.noLicense;
              },
            );
          }

          // When profile is loaded ONLINE and activeLicenseId == null,
          // online Firestore is the source of truth (user has no active license).
          // Evaluate latest trial request status:
          final trialAsync = ref.watch(currentTrialRequestProvider);
          return trialAsync.when(
            loading: () => AppGateStatus.loading,
            error: (err, stack) => AppGateStatus.noLicense,
            data: (trial) {
              if (trial == null) {
                return AppGateStatus.noLicense;
              }
              if (trial.status == 'PENDING_APPROVAL') {
                return AppGateStatus.trialPending;
              }
              if (trial.status == 'REJECTED') {
                return AppGateStatus.trialRejected;
              }
              if (trial.status == 'APPROVED' && trial.licenseId != null) {
                return AppGateStatus.licenseActive;
              }
              return AppGateStatus.noLicense;
            },
          );
        },
      );
    },
  );
});
