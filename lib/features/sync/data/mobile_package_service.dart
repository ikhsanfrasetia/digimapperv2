import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../../core/network/central_api_client.dart';
import '../../../core/services/user_storage.dart';
import '../../geopdf/domain/services/geo_pdf_service.dart';
import '../../map/data/mbtiles_reader.dart';
import '../../map/domain/models/imported_map_layer.dart';
import '../../map/domain/models/offline_basemap_meta.dart';
import '../../map/domain/services/offline_basemap_registry.dart';
import '../../map/domain/services/vector_import_service.dart';
import '../../projects/domain/models/project.dart';
import '../../tracking/data/track_database.dart';
import '../domain/models/sync_models.dart';

typedef PackageDownloadTransport = Future<void> Function({
  required Uri downloadUrl,
  required File targetFile,
  void Function(int receivedBytes, int totalBytes)? onProgress,
});

/// Service for listing, downloading, verifying, and extracting published
/// offline GIS packages from Central Backend (`/api/v1/mobile-packages`).
class MobilePackageService {
  final CentralApiClient _apiClient;
  final TrackDatabase _db;
  final OfflineBasemapRegistry _basemapRegistry;
  final PackageDownloadTransport _downloadTransport;
  final Future<String> Function(String subDir)? _subDirResolver;

  MobilePackageService({
    required CentralApiClient apiClient,
    TrackDatabase? db,
    OfflineBasemapRegistry? basemapRegistry,
    PackageDownloadTransport? downloadTransport,
    Future<String> Function(String subDir)? subDirResolver,
  }) : _apiClient = apiClient,
       _db = db ?? TrackDatabase.instance,
       _basemapRegistry = basemapRegistry ?? OfflineBasemapRegistry.instance,
       _downloadTransport = downloadTransport ?? _defaultStreamDownload,
       _subDirResolver = subDirResolver;

  Future<String> _resolveSubDir(String name) async {
    final path = _subDirResolver != null
        ? await _subDirResolver(name)
        : await UserStorage.subDirectory(name);
    final dir = Directory(path);
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return path;
  }

  static Future<void> _defaultStreamDownload({
    required Uri downloadUrl,
    required File targetFile,
    void Function(int receivedBytes, int totalBytes)? onProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    IOSink? sink;
    try {
      final request = await client.getUrl(downloadUrl);
      final response = await request.close().timeout(const Duration(minutes: 5));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          statusCode: response.statusCode,
          message: 'Gagal mengunduh paket peta (HTTP ${response.statusCode}).',
        );
      }
      final total = response.contentLength;
      var received = 0;
      sink = targetFile.openWrite();
      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
    } finally {
      await sink?.close();
      client.close();
    }
  }

  /// Fetches published packages via `GET /api/v1/mobile-packages` and updates local cache.
  Future<List<MobilePackage>> fetchAvailablePackages() async {
    final json = await _apiClient.getJson('/mobile-packages');
    final rawList = json['items'] ?? json['packages'] ?? json['data'];
    final packages = <MobilePackage>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is Map) {
          final pkg = MobilePackage.fromApiJson(Map<String, dynamic>.from(item));
          if (pkg.id.isNotEmpty) packages.add(pkg);
        }
      }
    }
    await _db.upsertMobilePackages(packages);
    return await _db.getMobilePackages();
  }

  Future<List<MobilePackage>> getCachedPackages() => _db.getMobilePackages();

  /// Downloads, verifies SHA-256 checksum, extracts `.zip` into `basemaps/` or
  /// `imported_layers/`, and registers MBTiles/Vector/GeoPDF layers.
  Future<MobilePackage> downloadAndInstallPackage(
    MobilePackage pkg, {
    String? fallbackProjectId,
    void Function(int receivedBytes, int totalBytes)? onProgress,
  }) async {
    final targetProjectId =
        (pkg.projectId != null && pkg.projectId!.isNotEmpty)
        ? pkg.projectId!
        : (fallbackProjectId ?? Project.defaultProjectId);

    // 1. Get presigned download URL
    final urlResp = await _apiClient.getJson(
      '/mobile-packages/${pkg.id}/download-url',
    );
    final urlData = urlResp['data'] is Map
        ? Map<String, dynamic>.from(urlResp['data'] as Map)
        : urlResp;

    final downloadUrlStr = (urlData['download_url'] ??
            urlData['url'] ??
            urlData['presigned_url'] ??
            '')
        .toString();
    if (downloadUrlStr.isEmpty) {
      throw const ApiException(
        message: 'Respons download-url paket tidak valid.',
      );
    }

    final expectedChecksum = (urlData['checksum_sha256'] ??
            urlData['checksum'] ??
            pkg.checksumSha256)
        ?.toString()
        .trim()
        .toLowerCase();

    final packagesDir = await _resolveSubDir('packages');
    final safePkgId = pkg.id.replaceAll(RegExp(r'[^\w\-]'), '_');
    final zipPath = p.join(packagesDir, '$safePkgId.zip');
    final tmpZipFile = File('$zipPath.part');
    if (tmpZipFile.existsSync()) await tmpZipFile.delete();

    await _db.saveMobilePackageState(pkg.copyWith(status: 'downloading'));

    try {
      await _downloadTransport(
        downloadUrl: Uri.parse(downloadUrlStr),
        targetFile: tmpZipFile,
        onProgress: onProgress,
      );

      if (expectedChecksum != null && expectedChecksum.isNotEmpty) {
        final actualChecksum = await _computeSha256Hex(tmpZipFile);
        if (actualChecksum.toLowerCase() != expectedChecksum) {
          throw FormatException(
            'Checksum paket tidak cocok (expected $expectedChecksum, got $actualChecksum).',
          );
        }
      }

      final finalZipFile = File(zipPath);
      if (finalZipFile.existsSync()) await finalZipFile.delete();
      await tmpZipFile.rename(zipPath);

      final extractedPaths = await _extractAndRegisterZip(
        zipFile: finalZipFile,
        packageId: pkg.id,
        projectId: targetProjectId,
      );

      final installed = pkg.copyWith(
        localPath: zipPath,
        extractedPaths: extractedPaths,
        checksumSha256: expectedChecksum ?? pkg.checksumSha256,
        status: 'ready',
        downloadedAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await _db.saveMobilePackageState(installed);
      return installed;
    } catch (e) {
      if (tmpZipFile.existsSync()) {
        try {
          await tmpZipFile.delete();
        } catch (_) {}
      }
      await _db.saveMobilePackageState(pkg.copyWith(status: 'error'));
      rethrow;
    }
  }

  Future<String> _computeSha256Hex(File file) async {
    final sink = _PkgDigestSink();
    final conv = sha256.startChunkedConversion(sink);
    await for (final chunk in file.openRead()) {
      conv.add(chunk);
    }
    conv.close();
    return sink.value.toString();
  }

  Future<List<String>> _extractAndRegisterZip({
    required File zipFile,
    required String packageId,
    required String projectId,
  }) async {
    final bytes = await zipFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    final basemapsDir = await _resolveSubDir('basemaps');
    final layersDir = await _resolveSubDir('imported_layers');
    final extractedPaths = <String>[];

    // Group shapefile sidecars if zip contains raw .shp/.dbf/.shx/.prj/.cpg files
    final shapefileGroups = <String, List<ArchiveFile>>{};
    final standaloneFiles = <ArchiveFile>[];

    for (final entry in archive) {
      if (!entry.isFile) continue;
      final entryName = entry.name;
      if (entryName.contains('..') ||
          entryName.startsWith('/') ||
          entryName.startsWith('\\')) {
        throw const FormatException('Paket ZIP mengandung path traversal yang tidak aman.');
      }
      final ext = p.extension(entryName).toLowerCase();
      if ({'.shp', '.shx', '.dbf', '.prj', '.cpg'}.contains(ext)) {
        final baseKey = p.join(
          p.dirname(entryName),
          p.basenameWithoutExtension(entryName),
        );
        shapefileGroups.putIfAbsent(baseKey, () => []).add(entry);
      } else {
        standaloneFiles.add(entry);
      }
    }

    // 1. Handle standalone MBTiles, Vector, and GeoPDF files
    for (final entry in standaloneFiles) {
      final fileName = p.basename(entry.name);
      final ext = p.extension(fileName).toLowerCase();
      final data = entry.content as List<int>;
      final safeBase = fileName.replaceAll(RegExp(r'[^\w\.\-]'), '_');

      if (ext == '.mbtiles') {
        final targetPath = p.join(
          basemapsDir,
          'pkg_${packageId.replaceAll(RegExp(r'[^\w\-]'), '_')}_$safeBase',
        );
        await File(targetPath).writeAsBytes(data, flush: true);
        extractedPaths.add(targetPath);

        await _registerMbtiles(
          path: targetPath,
          fallbackName: p.basenameWithoutExtension(fileName),
          projectId: projectId,
        );
      } else if ({
        '.geojson',
        '.json',
        '.kml',
        '.kmz',
        '.gpx',
        '.gpkg',
        '.zip',
        '.pdf',
      }.contains(ext)) {
        final uniqueName =
            '${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(0x100000000).toRadixString(16)}_$safeBase';
        final targetPath = p.join(layersDir, uniqueName);
        await File(targetPath).writeAsBytes(data, flush: true);
        extractedPaths.add(targetPath);

        await _registerImportedLayer(
          filePath: targetPath,
          originalName: fileName,
          projectId: projectId,
        );
      }
    }

    // 2. Repack any raw shapefile sidecar groups into .zip and register
    for (final group in shapefileGroups.entries) {
      final hasShp = group.value.any(
        (f) => p.extension(f.name).toLowerCase() == '.shp',
      );
      if (!hasShp) continue;
      final subArchive = Archive();
      for (final f in group.value) {
        final content = f.content as List<int>;
        subArchive.addFile(
          ArchiveFile(p.basename(f.name), content.length, content),
        );
      }
      final zipBytes = ZipEncoder().encode(subArchive);
      if (zipBytes == null) continue;
      final baseName = p.basename(group.key).replaceAll(RegExp(r'[^\w\-]'), '_');
      final targetPath = p.join(
        layersDir,
        '${DateTime.now().microsecondsSinceEpoch}_$baseName.zip',
      );
      await File(targetPath).writeAsBytes(zipBytes, flush: true);
      extractedPaths.add(targetPath);

      await _registerImportedLayer(
        filePath: targetPath,
        originalName: '$baseName.zip',
        projectId: projectId,
      );
    }

    return extractedPaths;
  }

  Future<void> _registerMbtiles({
    required String path,
    required String fallbackName,
    required String projectId,
  }) async {
    final reader = MBTilesReader(path);
    try {
      await reader.open();
      final bounds = await reader.getBounds();
      final minZ = await reader.getMinZoom();
      final maxZ = await reader.getMaxZoom();
      final metaName = await reader.getName();
      final format = await reader.getFormat();
      final size = File(path).lengthSync();
      final id =
          'mb_${sha256.convert(('$projectId:${p.normalize(p.absolute(path))}').codeUnits)}';

      await _basemapRegistry.save(
        OfflineBasemapMeta(
          id: id,
          projectId: projectId,
          name: (metaName != null && metaName.trim().isNotEmpty)
              ? metaName.trim()
              : fallbackName,
          source: 'Paket Server',
          filePath: path,
          bounds: bounds,
          minZoom: minZ ?? 0,
          maxZoom: maxZ ?? 22,
          tileCount: 0,
          fileSize: size,
          format: format ?? 'png',
          createdAt: DateTime.now(),
        ),
      );
    } finally {
      await reader.close();
    }
  }

  Future<void> _registerImportedLayer({
    required String filePath,
    required String originalName,
    required String projectId,
  }) async {
    final ext = p.extension(filePath).toLowerCase().replaceAll('.', '');
    final fileSize = File(filePath).lengthSync();
    final layerName = p.basenameWithoutExtension(originalName);

    if (ext == 'pdf') {
      try {
        final georef = await GeoPdfService.parseGeoreference(filePath);
        if (!georef.isValid) return;
        await _db.insertImportedLayer(
          ImportedMapLayer(
            projectId: projectId,
            name: layerName,
            originalFileName: originalName,
            filePath: filePath,
            fileType: 'geopdf',
            rendererType: 'geoPdf',
            pageIndex: 0,
            crs: georef.crs,
            fileSize: fileSize,
            featureCount: 1,
            bounds: georef.bounds,
            createdAt: DateTime.now(),
          ),
        );
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[MobilePackage] Skipping invalid GeoPDF $originalName: $e');
        }
      }
      return;
    }

    try {
      final features = await VectorImportService.importVectorFile(
        filePath,
        fileType: ext,
      );
      final bounds = ImportedMapLayer.computeBoundsFromFeatures(features);
      final count =
          features.markers.length +
          features.polylines.length +
          (features.polygons.isNotEmpty
              ? features.polygons.length
              : features.polygonItems.length);
      await _db.insertImportedLayer(
        ImportedMapLayer(
          projectId: projectId,
          name: layerName,
          originalFileName: originalName,
          filePath: filePath,
          fileType: ext == 'zip' ? 'shp' : ext,
          fileSize: fileSize,
          featureCount: count,
          bounds: bounds,
          createdAt: DateTime.now(),
          features: features,
        ),
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[MobilePackage] Skipping unreadable vector layer $originalName: $e');
      }
    }
  }
}

class _PkgDigestSink implements Sink<Digest> {
  Digest? _value;
  Digest get value => _value!;

  @override
  void add(Digest data) {
    _value = data;
  }

  @override
  void close() {}
}
