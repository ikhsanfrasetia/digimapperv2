import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import '../models/offline_download_job.dart';
import '../models/offline_basemap_meta.dart';
import '../models/tile_source_config.dart';
import '../services/map_download_service.dart';
import 'basemap_provider.dart';
import '../../../projects/domain/providers/project_providers.dart';
import '../../../projects/domain/models/project.dart';

class MapDownloadNotifier extends StateNotifier<OfflineDownloadJob?> {
  final Ref _ref;
  MapDownloadService? _activeService;

  MapDownloadNotifier(this._ref) : super(null);

  /// Starts an offline map download job.
  Future<OfflineBasemapMeta?> startDownload({
    required String name,
    required DownloadableTileSource source,
    required LatLngBounds bounds,
    required int minZoom,
    required int maxZoom,
    bool autoActivateOnComplete = true,
  }) async {
    final active = _ref.read(activeProjectProvider);
    final project = active.valueOrNull;
    if (active.isLoading ||
        active.hasError ||
        project == null ||
        project.status == ProjectStatus.archived) {
      throw StateError(
        'Tunggu proyek aktif selesai dimuat sebelum mengunduh peta.',
      );
    }
    final projectId = project.id;
    final repository = _ref.read(projectRepositoryProvider);
    final jobId = 'dl_${DateTime.now().millisecondsSinceEpoch}';

    final job = OfflineDownloadJob(
      id: jobId,
      projectId: projectId,
      name: name,
      source: source,
      bounds: bounds,
      minZoom: minZoom,
      maxZoom: maxZoom,
      status: DownloadStatus.calculating,
    );

    state = job;

    final service = MapDownloadService();
    _activeService = service;

    final resultMeta = await service.executeJob(
      job,
      validateProject: () async {
        final current = await repository.getProjectById(projectId);
        if (current == null || current.status == ProjectStatus.archived) {
          throw StateError(
            'Proyek tujuan unduhan sudah dihapus atau diarsipkan.',
          );
        }
      },
      onProgress: (updatedJob) {
        if (mounted) state = updatedJob;
      },
    );

    if (resultMeta != null &&
        autoActivateOnComplete &&
        _ref.read(activeProjectProvider).valueOrNull?.id == job.projectId) {
      // Register with BasemapProvider and activate
      await _ref
          .read(basemapProvider.notifier)
          .selectOfflineBasemap(resultMeta);
    }

    return resultMeta;
  }

  void pauseDownload() {
    _activeService?.pause();
    if (state != null) {
      state = state!.copyWith(status: DownloadStatus.paused);
    }
  }

  void resumeDownload() {
    _activeService?.resume();
    if (state != null) {
      state = state!.copyWith(status: DownloadStatus.downloading);
    }
  }

  void cancelDownload() {
    _activeService?.cancel();
    if (state != null) {
      state = state!.copyWith(
        status: DownloadStatus.cancelled,
        errorMessage: 'Proses unduhan dibatalkan.',
      );
    }
  }

  void clearJob() {
    _activeService?.cancel();
    _activeService = null;
    state = null;
  }
}

final mapDownloadProvider =
    StateNotifierProvider<MapDownloadNotifier, OfflineDownloadJob?>((ref) {
      return MapDownloadNotifier(ref);
    });
