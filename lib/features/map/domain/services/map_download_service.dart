import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../models/offline_download_job.dart';
import '../models/offline_basemap_meta.dart';
import '../../data/mbtiles_builder.dart';
import 'tile_math_service.dart';
import 'offline_basemap_registry.dart';

typedef ProgressCallback = void Function(OfflineDownloadJob job);

class MapDownloadService {
  final int maxConcurrency;
  final Duration requestDelay;
  final int maxRetries;
  final String? baseDirectoryPath;
  final HttpClient? _customHttpClient;

  bool _isPaused = false;
  bool _isCancelled = false;
  MBTilesBuilder? _activeBuilder;

  MapDownloadService({
    this.maxConcurrency = 4,
    this.requestDelay = const Duration(milliseconds: 25),
    this.maxRetries = 3,
    this.baseDirectoryPath,
    HttpClient? customHttpClient,
  }) : _customHttpClient = customHttpClient;

  bool get isPaused => _isPaused;
  bool get isCancelled => _isCancelled;

  void pause() {
    _isPaused = true;
  }

  void resume() {
    _isPaused = false;
  }

  void cancel() {
    _isCancelled = true;
    _isPaused = false;
    _activeBuilder?.cancelAndCleanup();
  }

  /// Executes an offline map download job, generates SQLite MBTiles, and registers metadata.
  Future<OfflineBasemapMeta?> executeJob(
    OfflineDownloadJob initialJob, {
    ProgressCallback? onProgress,
    Future<void> Function()? validateProject,
  }) async {
    _isPaused = false;
    _isCancelled = false;

    var currentJob = initialJob.copyWith(
      status: DownloadStatus.calculating,
      clearError: true,
    );
    onProgress?.call(currentJob);

    // 0. Pre-validate provider credentials and configuration
    final configError = currentJob.source.validateConfiguration();
    if (configError != null) {
      currentJob = currentJob.copyWith(
        status: DownloadStatus.failed,
        errorMessage: configError,
      );
      onProgress?.call(currentJob);
      return null;
    }

    // 1. Calculate tile coordinates
    final tileCoords = TileMathService.calculateTileCoords(
      bounds: currentJob.bounds,
      minZoom: currentJob.minZoom,
      maxZoom: currentJob.maxZoom,
    );

    if (tileCoords.isEmpty) {
      currentJob = currentJob.copyWith(
        status: DownloadStatus.failed,
        errorMessage: 'Tidak ada tile pada rentang area & zoom yang dipilih.',
      );
      onProgress?.call(currentJob);
      return null;
    }

    // 2. Prepare target file path in /basemaps/
    Directory basemapsDir;
    if (baseDirectoryPath != null) {
      basemapsDir = Directory(baseDirectoryPath!);
    } else {
      final appDir = await getApplicationDocumentsDirectory();
      basemapsDir = Directory(p.join(appDir.path, 'basemaps'));
    }
    if (!basemapsDir.existsSync()) {
      basemapsDir.createSync(recursive: true);
    }

    final safeName =
        '${currentJob.projectId}_${DateTime.now().millisecondsSinceEpoch}_${currentJob.name.replaceAll(RegExp(r'[^\w\.\-]'), '_')}.mbtiles';
    final targetPath = p.join(basemapsDir.path, safeName);

    // 3. Initialize MBTilesBuilder
    final builder = MBTilesBuilder(
      targetPath: targetPath,
      name: currentJob.name,
      format: currentJob.source.format,
      minZoom: currentJob.minZoom,
      maxZoom: currentJob.maxZoom,
      bounds: currentJob.bounds,
      attribution: currentJob.source.attribution,
    );
    _activeBuilder = builder;

    try {
      await builder.initialize();
    } catch (e) {
      currentJob = currentJob.copyWith(
        status: DownloadStatus.failed,
        errorMessage: 'Gagal menginisialisasi file MBTiles: $e',
      );
      onProgress?.call(currentJob);
      await builder.cancelAndCleanup();
      return null;
    }

    currentJob = currentJob.copyWith(
      status: DownloadStatus.downloading,
      totalTiles: tileCoords.length,
      downloadedTiles: 0,
      failedTiles: 0,
      bytesWritten: 0,
      outputFilePath: targetPath,
    );
    onProgress?.call(currentJob);

    final client = _customHttpClient ?? HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);

    int downloadedCount = 0;
    int failedCount = 0;
    int totalBytes = 0;

    int currentIndex = 0;
    final batchBuffer = <MapEntry<TileCoord, Uint8List>>[];
    const int batchSize = 25;

    // Worker pool loop
    Future<void> runWorker() async {
      while (currentIndex < tileCoords.length && !_isCancelled) {
        if (_isPaused) {
          await Future.delayed(const Duration(milliseconds: 200));
          continue;
        }

        final index = currentIndex++;
        if (index >= tileCoords.length) break;

        final coord = tileCoords[index];
        final url = currentJob.source.getTileUrl(coord.z, coord.x, coord.y);

        Uint8List? tileBytes;
        int attempt = 0;

        while (attempt < maxRetries && tileBytes == null && !_isCancelled) {
          attempt++;
          try {
            if (requestDelay.inMilliseconds > 0) {
              await Future.delayed(requestDelay);
            }

            final request = await client.getUrl(Uri.parse(url));
            currentJob.source.headers.forEach((k, v) {
              request.headers.set(k, v);
            });

            final response = await request.close().timeout(
              const Duration(seconds: 12),
            );

            if (response.statusCode == 200) {
              final bytesBuilder = BytesBuilder();
              await for (final chunk in response) {
                bytesBuilder.add(chunk);
              }
              final data = bytesBuilder.takeBytes();
              if (data.isNotEmpty) {
                tileBytes = data;
              }
            } else if (response.statusCode == 401 ||
                response.statusCode == 403 ||
                response.statusCode == 404) {
              // Tile blocked, unauthorized, or does not exist -> drain and do not retry
              await response.drain<void>();
              break;
            } else if (response.statusCode == 429 ||
                response.statusCode >= 500) {
              // Rate limited or server error -> drain and backoff retry
              await response.drain<void>();
              await Future.delayed(Duration(milliseconds: 500 * attempt));
            } else {
              await response.drain<void>();
            }
          } catch (_) {
            if (attempt < maxRetries) {
              await Future.delayed(Duration(milliseconds: 400 * attempt));
            }
          }
        }

        if (_isCancelled) break;

        if (tileBytes != null) {
          downloadedCount++;
          totalBytes += tileBytes.length;
          batchBuffer.add(MapEntry(coord, tileBytes));

          if (batchBuffer.length >= batchSize) {
            final batchToInsert = List<MapEntry<TileCoord, Uint8List>>.from(
              batchBuffer,
            );
            batchBuffer.clear();
            await builder.insertTilesBatch(batchToInsert);
          }
        } else {
          failedCount++;
        }

        // Notify progress periodically
        if (downloadedCount % 10 == 0 ||
            (downloadedCount + failedCount) == tileCoords.length) {
          currentJob = currentJob.copyWith(
            downloadedTiles: downloadedCount,
            failedTiles: failedCount,
            bytesWritten: totalBytes,
          );
          onProgress?.call(currentJob);
        }
      }
    }

    // Run parallel workers
    final workers = List.generate(maxConcurrency, (_) => runWorker());
    await Future.wait(workers);

    // Flush remaining buffer
    if (batchBuffer.isNotEmpty && !_isCancelled) {
      await builder.insertTilesBatch(batchBuffer);
      batchBuffer.clear();
    }

    if (_isCancelled) {
      await builder.cancelAndCleanup();
      currentJob = currentJob.copyWith(
        status: DownloadStatus.cancelled,
        errorMessage: 'Proses unduhan dibatalkan oleh pengguna.',
      );
      onProgress?.call(currentJob);
      if (_customHttpClient == null) client.close(force: true);
      return null;
    }

    // Fail-fast: If 0 tiles were successfully downloaded, do NOT finalize or register an empty MBTiles package
    if (downloadedCount == 0) {
      await builder.cancelAndCleanup();
      currentJob = currentJob.copyWith(
        status: DownloadStatus.failed,
        downloadedTiles: 0,
        failedTiles: failedCount,
        bytesWritten: 0,
        errorMessage:
            'Unduhan gagal: 0 tile berhasil diunduh. Periksa koneksi internet atau kredensial provider.',
      );
      onProgress?.call(currentJob);
      if (_customHttpClient == null) client.close(force: true);
      return null;
    }

    // 4. Finalize MBTiles file
    File? committedFile;
    bool metadataSaved = false;
    try {
      await validateProject?.call();
      final finalFile = await builder.finalizeAndCommit();
      committedFile = finalFile;
      final fileSize = finalFile.lengthSync();

      final meta = OfflineBasemapMeta(
        id: currentJob.id,
        projectId: currentJob.projectId,
        name: currentJob.name,
        source: currentJob.source.name,
        filePath: finalFile.path,
        bounds: currentJob.bounds,
        minZoom: currentJob.minZoom,
        maxZoom: currentJob.maxZoom,
        tileCount: downloadedCount,
        fileSize: fileSize,
        format: currentJob.source.format,
        createdAt: DateTime.now(),
      );

      // Save to offline registry index
      final registry = baseDirectoryPath != null
          ? OfflineBasemapRegistry(baseDirectoryPath: baseDirectoryPath)
          : OfflineBasemapRegistry.instance;
      await registry.save(meta);
      metadataSaved = true;
      try {
        await validateProject?.call();
      } catch (_) {
        await registry.delete(
          meta.id,
          projectId: meta.projectId,
          deleteFile: false,
        );
        metadataSaved = false;
        rethrow;
      }

      currentJob = currentJob.copyWith(
        status: DownloadStatus.completed,
        downloadedTiles: downloadedCount,
        failedTiles: failedCount,
        bytesWritten: fileSize,
        outputFilePath: finalFile.path,
      );
      onProgress?.call(currentJob);

      if (_customHttpClient == null) client.close(force: true);
      return meta;
    } catch (e) {
      await builder.cancelAndCleanup();
      if (!metadataSaved && committedFile != null) {
        try {
          if (await committedFile.exists()) await committedFile.delete();
        } catch (_) {}
      }
      currentJob = currentJob.copyWith(
        status: DownloadStatus.failed,
        errorMessage: 'Gagal menyelesaikan file MBTiles: $e',
      );
      onProgress?.call(currentJob);
      if (_customHttpClient == null) client.close(force: true);
      return null;
    }
  }
}
