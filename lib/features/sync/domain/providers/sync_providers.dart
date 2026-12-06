import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/central_api_client.dart';
import '../../../auth/domain/providers/auth_providers.dart';
import '../../../auth/domain/services/device_identity_service.dart';
import '../../../gis/domain/providers/gis_providers.dart';
import '../../../map/domain/providers/basemap_provider.dart';
import '../../../map/domain/providers/imported_layers_provider.dart';
import '../../../markers/domain/providers/markers_providers.dart';
import '../../../projects/domain/providers/project_providers.dart';
import '../../../tracking/presentation/screens/track_list_screen.dart';
import '../../data/central_sync_engine.dart';
import '../../data/media_upload_service.dart';
import '../../data/mobile_package_service.dart';
import '../models/sync_models.dart';

final mediaUploadServiceProvider = Provider<MediaUploadService>((ref) {
  final apiClient = ref.watch(centralApiClientProvider);
  return MediaUploadService(apiClient: apiClient);
});

final mobilePackageServiceProvider = Provider<MobilePackageService>((ref) {
  final apiClient = ref.watch(centralApiClientProvider);
  return MobilePackageService(apiClient: apiClient);
});

final centralSyncEngineProvider = Provider<CentralSyncEngine>((ref) {
  final apiClient = ref.watch(centralApiClientProvider);
  final mediaService = ref.watch(mediaUploadServiceProvider);
  return CentralSyncEngine(
    apiClient: apiClient,
    mediaUploadService: mediaService,
    installationIdResolver: () => DeviceIdentityService.getInstallationId(),
  );
});

class SyncSummaryNotifier extends StateNotifier<SyncSummary> {
  final Ref _ref;

  SyncSummaryNotifier(this._ref) : super(const SyncSummary()) {
    refreshCounts();
  }

  Future<void> refreshCounts() async {
    try {
      final engine = _ref.read(centralSyncEngineProvider);
      final latest = await engine.getSummary(
        isSyncing: state.isSyncing,
        lastError: state.lastError,
      );
      if (mounted) state = latest;
    } catch (_) {}
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  Future<SyncExecutionResult?> syncNow() async {
    if (state.isSyncing) return null;
    state = state.copyWith(isSyncing: true, clearError: true);
    try {
      final engine = _ref.read(centralSyncEngineProvider);
      final result = await engine.syncNow();
      final updated = await engine.getSummary(isSyncing: false);
      if (mounted) state = updated;
      _invalidateSurveyProviders();
      return result;
    } on ApiException catch (e) {
      final refreshed = await _safeSummary(lastError: e.message);
      if (mounted) state = refreshed;
      return null;
    } catch (e) {
      final refreshed = await _safeSummary(lastError: 'Sinkronisasi gagal: $e');
      if (mounted) state = refreshed;
      return null;
    }
  }

  Future<SyncSummary> _safeSummary({String? lastError}) async {
    try {
      return await _ref
          .read(centralSyncEngineProvider)
          .getSummary(isSyncing: false, lastError: lastError);
    } catch (_) {
      return state.copyWith(isSyncing: false, lastError: lastError);
    }
  }

  void _invalidateSurveyProviders() {
    _ref.invalidate(tracksProvider);
    _ref.invalidate(waypointsProvider);
    _ref.invalidate(fieldMarkingsProvider);
    _ref.invalidate(markingPhotosProvider);
    _ref.invalidate(linesProvider);
    _ref.invalidate(areasProvider);
    _ref.invalidate(projectsListProvider);
    _ref.invalidate(activeProjectProvider);
    _ref.invalidate(openConflictsProvider);
  }
}

final syncSummaryProvider =
    StateNotifierProvider<SyncSummaryNotifier, SyncSummary>((ref) {
      return SyncSummaryNotifier(ref);
    });

class OpenConflictsNotifier
    extends StateNotifier<AsyncValue<List<SyncConflict>>> {
  final Ref _ref;

  OpenConflictsNotifier(this._ref) : super(const AsyncValue.loading()) {
    refresh(fetchRemote: false);
  }

  Future<void> refresh({bool fetchRemote = true}) async {
    state = const AsyncValue.loading();
    try {
      final engine = _ref.read(centralSyncEngineProvider);
      final list = fetchRemote
          ? await engine.fetchConflicts()
          : await engine.getCachedOpenConflicts();
      if (mounted) state = AsyncValue.data(list);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  Future<bool> resolveConflict(
    SyncConflict conflict,
    String resolution,
  ) async {
    try {
      final engine = _ref.read(centralSyncEngineProvider);
      await engine.resolveConflict(conflict, resolution);
      await refresh(fetchRemote: false);
      await _ref.read(syncSummaryProvider.notifier).refreshCounts();
      _ref.invalidate(tracksProvider);
      _ref.invalidate(waypointsProvider);
      _ref.invalidate(fieldMarkingsProvider);
      _ref.invalidate(markingPhotosProvider);
      _ref.invalidate(linesProvider);
      _ref.invalidate(areasProvider);
      return true;
    } catch (_) {
      return false;
    }
  }
}

final openConflictsProvider =
    StateNotifierProvider<OpenConflictsNotifier, AsyncValue<List<SyncConflict>>>(
      (ref) => OpenConflictsNotifier(ref),
    );

final packageDownloadProgressProvider =
    StateProvider.family<double?, String>((ref, packageId) => null);

class MobilePackagesNotifier
    extends StateNotifier<AsyncValue<List<MobilePackage>>> {
  final Ref _ref;

  MobilePackagesNotifier(this._ref) : super(const AsyncValue.loading()) {
    loadCachedThenFetch();
  }

  Future<void> loadCachedThenFetch() async {
    try {
      final service = _ref.read(mobilePackageServiceProvider);
      final cached = await service.getCachedPackages();
      if (mounted) state = AsyncValue.data(cached);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  Future<void> refreshRemote() async {
    try {
      final service = _ref.read(mobilePackageServiceProvider);
      final list = await service.fetchAvailablePackages();
      if (mounted) state = AsyncValue.data(list);
    } catch (e, st) {
      final previous = state.valueOrNull;
      if (previous == null && mounted) {
        state = AsyncValue.error(e, st);
      } else {
        rethrow;
      }
    }
  }

  Future<MobilePackage> downloadAndInstall(
    MobilePackage pkg, {
    String? fallbackProjectId,
  }) async {
    final service = _ref.read(mobilePackageServiceProvider);
    _ref.read(packageDownloadProgressProvider(pkg.id).notifier).state = 0.0;
    try {
      final installed = await service.downloadAndInstallPackage(
        pkg,
        fallbackProjectId:
            fallbackProjectId ?? _ref.read(activeProjectIdProvider),
        onProgress: (received, total) {
          final progress = total > 0 ? (received / total).clamp(0.0, 1.0) : null;
          _ref.read(packageDownloadProgressProvider(pkg.id).notifier).state =
              progress;
        },
      );
      final updatedList = await service.getCachedPackages();
      if (mounted) state = AsyncValue.data(updatedList);
      _ref.invalidate(basemapProvider);
      _ref.invalidate(importedLayersProvider);
      return installed;
    } finally {
      _ref.read(packageDownloadProgressProvider(pkg.id).notifier).state = null;
    }
  }
}

final mobilePackagesProvider =
    StateNotifierProvider<MobilePackagesNotifier, AsyncValue<List<MobilePackage>>>(
      (ref) => MobilePackagesNotifier(ref),
    );
