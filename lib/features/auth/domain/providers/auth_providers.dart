import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_config.dart';
import '../../../../core/network/central_api_client.dart';
import '../../data/auth_repository.dart';
import '../../data/auth_session_storage.dart';
import '../../data/trial_request_repository.dart';
import '../../data/workspace_repository.dart';
import '../models/auth_session.dart';
import '../models/customer_workspace.dart';
import '../models/license_model.dart';
import '../models/trial_request.dart';
import '../services/device_identity_service.dart';
import '../services/offline_entitlement_service.dart';
import '../services/secure_key_service.dart';

class ApiConfigNotifier extends StateNotifier<ApiConfig> {
  ApiConfigNotifier() : super(ApiConfig(baseUrl: ApiConfig.defaultBaseUrl)) {
    _load();
  }

  Future<void> _load() async {
    final loaded = await ApiConfig.load();
    if (mounted && loaded.baseUrl != state.baseUrl) {
      state = loaded;
    }
  }

  Future<void> setBaseUrl(String url) async {
    final saved = await ApiConfig.saveBaseUrl(url);
    if (mounted) state = saved;
  }

  Future<void> reset() async {
    final resetCfg = await ApiConfig.resetBaseUrl();
    if (mounted) state = resetCfg;
  }
}

final apiConfigProvider = StateNotifierProvider<ApiConfigNotifier, ApiConfig>((
  ref,
) {
  return ApiConfigNotifier();
});

final authSessionStorageProvider = Provider<AuthSessionStorage>((ref) {
  return AuthSessionStorage();
});

final secureKeyServiceProvider = Provider<SecureKeyService>((ref) {
  return SecureKeyService();
});

final offlineEntitlementServiceProvider = Provider<OfflineEntitlementService>((
  ref,
) {
  final keyService = ref.watch(secureKeyServiceProvider);
  return OfflineEntitlementService(keyService: keyService);
});

final installationIdProvider = FutureProvider<String>((ref) async {
  return await DeviceIdentityService.getInstallationId();
});

final centralApiClientProvider = Provider<CentralApiClient>((ref) {
  final storage = ref.watch(authSessionStorageProvider);
  return CentralApiClient(
    configReader: () => ref.read(apiConfigProvider),
    sessionStorage: storage,
    installationIdReader: () => ref.read(installationIdProvider.future),
  );
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final apiClient = ref.watch(centralApiClientProvider);
  final repo = AuthRepository(
    apiClient: apiClient,
    sessionStorage: ref.watch(authSessionStorageProvider),
    entitlementService: ref.watch(offlineEntitlementServiceProvider),
  );
  apiClient.setUnauthorizedHandler(() {
    unawaited(repo.signOut());
  });
  ref.onDispose(() {
    apiClient.setUnauthorizedHandler(null);
    unawaited(repo.dispose());
  });
  return repo;
});

final workspaceRepositoryProvider = Provider<WorkspaceRepository>((ref) {
  return WorkspaceRepository(apiClient: ref.watch(centralApiClientProvider));
});

final trialRequestRepositoryProvider = Provider<TrialRequestRepository>((ref) {
  return TrialRequestRepository(
    apiClient: ref.watch(centralApiClientProvider),
  );
});

/// Email address awaiting verification after registration or unverified login.
final pendingVerificationEmailProvider = StateProvider<String?>((ref) => null);

/// Authenticated user stream from Central Backend JWT session.
final authStateProvider = StreamProvider<AuthUser?>((ref) {
  final repo = ref.watch(authRepositoryProvider);
  return repo.authStateChanges;
});

/// Active workspace & license/subscription fetched from `GET /api/v1/customer/workspace`.
final currentWorkspaceProvider = FutureProvider<CustomerWorkspace?>((
  ref,
) async {
  ref.watch(apiConfigProvider);
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null || !user.emailVerified) return null;

  final repo = ref.watch(workspaceRepositoryProvider);
  final workspace = await repo.fetchWorkspace();

  final entitlementService = ref.read(offlineEntitlementServiceProvider);
  if (workspace != null && workspace.isActive) {
    final installId = await ref.read(installationIdProvider.future);
    final license = workspace.toLicenseModel(userId: user.id);
    await entitlementService.clearEntitlementCache();
    await entitlementService.saveOnlineEntitlement(
      license: license,
      installationId: installId,
    );
    ref.invalidate(offlineEntitlementVerificationProvider);
  } else if (workspace != null && !workspace.isActive) {
    await entitlementService.clearEntitlementCache();
    ref.invalidate(offlineEntitlementVerificationProvider);
  }
  return workspace;
});

/// Current user's latest trial request fetched from `GET /api/v1/trial-requests/current`.
final currentTrialRequestProvider = FutureProvider<TrialRequest?>((ref) async {
  ref.watch(apiConfigProvider);
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null || !user.emailVerified) return null;

  final repo = ref.watch(trialRequestRepositoryProvider);
  return await repo.fetchCurrentTrialRequest();
});

class TrialPackagesResult {
  final List<TrialPackageOption> packages;
  final bool isFallback;
  final String? errorMessage;

  const TrialPackagesResult({
    required this.packages,
    this.isFallback = false,
    this.errorMessage,
  });
}

/// Active published trial packages fetched from `GET /api/v1/public/trial-packages`.
/// Falls back to default duration list only when the request fails or device is offline.
final publicTrialPackagesProvider = FutureProvider<TrialPackagesResult>((
  ref,
) async {
  final apiConfig = ref.watch(apiConfigProvider);
  final repo = ref.watch(trialRequestRepositoryProvider);
  try {
    final packages = await repo.fetchPublicTrialPackages();
    return TrialPackagesResult(packages: packages, isFallback: false);
  } catch (e) {
    return TrialPackagesResult(
      packages: TrialPackageOption.defaultFallbackPackages,
      isFallback: true,
      errorMessage: kDebugMode
          ? '${e.toString().replaceAll('Exception: ', '')} (${apiConfig.resolve('/public/trial-packages')})'
          : e.toString().replaceAll('Exception: ', ''),
    );
  }
});

/// Current license derived from workspace (online) or offline entitlement cache.
final currentLicenseProvider = Provider<AsyncValue<LicenseModel?>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return const AsyncValue.data(null);

  final wsAsync = ref.watch(currentWorkspaceProvider);
  return wsAsync.when(
    loading: () {
      final offline =
          ref.watch(offlineEntitlementVerificationProvider).valueOrNull;
      if (offline != null && offline.isValid && offline.license != null) {
        return AsyncValue.data(offline.license);
      }
      return const AsyncValue.loading();
    },
    error: (err, st) {
      if (err is ApiException && err.isNetworkError) {
        final offline =
            ref.watch(offlineEntitlementVerificationProvider).valueOrNull;
        return AsyncValue.data(offline?.isValid == true ? offline?.license : null);
      }
      return const AsyncValue.data(null);
    },
    data: (workspace) {
      if (workspace == null) return const AsyncValue.data(null);
      return AsyncValue.data(workspace.toLicenseModel(userId: user.id));
    },
  );
});

/// Verified Offline Entitlement State Provider.
final offlineEntitlementVerificationProvider =
    FutureProvider<EntitlementVerificationResult>((ref) async {
      final user = ref.watch(authStateProvider).valueOrNull;
      final entitlementService = ref.watch(offlineEntitlementServiceProvider);
      return await entitlementService.verifyOfflineEntitlement(
        expectedUserId: user?.id,
      );
    });

/// Recomputed at license deadline and explicitly invalidated on app resume.
final licenseAccessTimeProvider = Provider<DateTime>((ref) {
  final now = DateTime.now();
  final license = ref.watch(currentLicenseProvider).valueOrNull;
  final offline = ref.watch(offlineEntitlementVerificationProvider).valueOrNull;
  final deadlines = <DateTime>[
    if (license?.expiresAt != null) license!.expiresAt!,
    if (offline?.effectiveValidUntil != null) offline!.effectiveValidUntil!,
  ].where((date) => date.isAfter(now)).toList()..sort();

  var delay = const Duration(seconds: 30);
  if (deadlines.isNotEmpty && deadlines.first.difference(now) < delay) {
    delay = deadlines.first.difference(now);
  }
  final timer = Timer(delay, ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return now;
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

/// App Access Gate State Evaluator (Central Backend Online + Offline Entitlement Fallback).
final appGateStatusProvider = Provider<AppGateStatus>((ref) {
  final auth = ref.watch(authStateProvider);
  final pendingEmail = ref.watch(pendingVerificationEmailProvider);
  final now = ref.watch(licenseAccessTimeProvider);

  AppGateStatus pendingOrExpired() {
    final trial = ref.watch(currentTrialRequestProvider);
    return trial.when(
      loading: () => AppGateStatus.loading,
      error: (_, _) => AppGateStatus.trialExpired,
      data: (request) => switch (request?.status.toUpperCase()) {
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
          error: (_, _) => AppGateStatus.noLicense,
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

  return auth.when(
    loading: () => AppGateStatus.loading,
    error: (_, _) => AppGateStatus.unauthenticated,
    data: (user) {
      if (user == null) {
        if (pendingEmail != null && pendingEmail.trim().isNotEmpty) {
          return AppGateStatus.emailUnverified;
        }
        return AppGateStatus.unauthenticated;
      }
      if (!user.emailVerified) {
        return AppGateStatus.emailUnverified;
      }

      return ref
          .watch(currentWorkspaceProvider)
          .when(
            loading: () => AppGateStatus.loading,
            error: (err, _) {
              if (err is ApiException && err.isUnauthorized) {
                return AppGateStatus.unauthenticated;
              }
              return offlineAccess();
            },
            data: (workspace) {
              if (workspace != null) {
                final license = workspace.toLicenseModel(userId: user.id);
                if (license.isTrial && license.isExpiredAt(now)) {
                  return pendingOrExpired();
                }
                if (workspace.isActiveAt(now) && license.isValidAt(now)) {
                  return AppGateStatus.licenseActive;
                }
                if (!license.isValidAt(now)) {
                  return pendingOrExpired();
                }
              }

              return ref
                  .watch(currentTrialRequestProvider)
                  .when(
                    loading: () => AppGateStatus.loading,
                    error: (err, _) {
                      if (err is ApiException && err.isNetworkError) {
                        return offlineAccess();
                      }
                      return AppGateStatus.noLicense;
                    },
                    data: (trial) {
                      if (trial == null) return AppGateStatus.noLicense;
                      switch (trial.status.toUpperCase()) {
                        case 'PENDING_APPROVAL':
                          return AppGateStatus.trialPending;
                        case 'REJECTED':
                          return AppGateStatus.trialRejected;
                        case 'APPROVED':
                          // Approved trial awaiting token refresh + workspace activation.
                          return AppGateStatus.trialPending;
                        default:
                          return AppGateStatus.noLicense;
                      }
                    },
                  );
            },
          );
    },
  );
});
