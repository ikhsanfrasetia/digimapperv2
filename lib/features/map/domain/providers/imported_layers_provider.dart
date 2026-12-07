import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/core/services/user_storage.dart';
import 'package:path/path.dart' as p;
import '../models/imported_map_layer.dart';
import '../models/map_vector_features.dart';
import '../services/vector_import_service.dart';
import 'package:geotrack/features/geopdf/domain/services/geo_pdf_service.dart';
import 'package:geotrack/features/geopdf/domain/models/geo_pdf_georeference.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import '../../../tracking/data/track_database.dart';

class ImportedLayersNotifier
    extends StateNotifier<AsyncValue<List<ImportedMapLayer>>> {
  final TrackDatabase _db;
  final String _projectId;
  late final Future<void> initialization;

  ImportedLayersNotifier(this._db, this._projectId)
    : super(const AsyncValue.loading()) {
    initialization = loadLayers();
  }

  /// Loads all imported layers metadata for the active project from SQLite, then on-demand loads features / renders rasters.
  Future<void> loadLayers() async {
    try {
      final metadataList = await _db.getImportedLayersByProject(_projectId);
      final loadedLayers = <ImportedMapLayer>[];

      for (final meta in metadataList) {
        final file = File(meta.filePath);
        if (!file.existsSync()) {
          loadedLayers.add(
            meta.copyWith(
              hasMissingFile: true,
              features: const MapVectorFeatures(
                markers: [],
                polylines: [],
                polygons: [],
              ),
            ),
          );
          continue;
        }

        if (meta.isGeoPdf) {
          // GeoPDF raster layer
          GeoPdfGeoreference? georef;
          String? renderedPath = meta.renderedImagePath;

          try {
            georef = await GeoPdfService.parseGeoreference(
              meta.filePath,
              pageIndex: meta.pageIndex ?? 0,
            );

            // Ensure rendered image exists if layer is visible
            if (meta.isVisible) {
              if (!GeoPdfService.hasRenderedPage(renderedPath)) {
                final appDir = await UserStorage.userRoot();
                final safeBase = p.basenameWithoutExtension(meta.filePath);
                final targetImg = renderedPath ?? p.join(
                  appDir.path,
                  'imported_layers',
                  '${safeBase}_p${meta.pageIndex ?? 0}.png',
                );
                renderedPath = await GeoPdfService.renderPageToImage(
                  pdfPath: meta.filePath,
                  pageIndex: meta.pageIndex ?? 0,
                  outputPath: targetImg,
                );
              }
            }

            final corrected = meta.copyWith(
              // Repair persisted bounds from earlier projected-GPTS parsing.
              bounds: georef.bounds,
              crs: georef.crs,
              renderedImagePath: renderedPath,
              geoPdfGeoref: georef,
              hasMissingFile: false,
            );
            final oldBounds = meta.bounds;
            if (oldBounds == null ||
                oldBounds.southWest.latitude != georef.bounds.southWest.latitude ||
                oldBounds.southWest.longitude != georef.bounds.southWest.longitude ||
                oldBounds.northEast.latitude != georef.bounds.northEast.latitude ||
                oldBounds.northEast.longitude != georef.bounds.northEast.longitude ||
                meta.renderedImagePath != renderedPath ||
                meta.crs != georef.crs) {
              await _db.updateImportedLayer(corrected);
            }
            loadedLayers.add(corrected);
          } catch (e) {
            debugPrint(
              '[ImportedLayersNotifier] Error loading GeoPDF for ${meta.name}: $e',
            );
            final corrected = meta.copyWith(
              bounds: georef?.bounds,
              crs: georef?.crs,
              hasMissingFile: false,
            );
            if (georef != null) await _db.updateImportedLayer(corrected);
            loadedLayers.add(corrected);
          }
        } else {
          // Vector layer (KML, KMZ, GeoJSON, GPX, Shapefile)
          if (meta.isVisible) {
            try {
              final features = await VectorImportService.importVectorFile(
                meta.filePath,
                fileType: meta.fileType,
              );
              final bounds =
                  meta.bounds ??
                  ImportedMapLayer.computeBoundsFromFeatures(features);
              loadedLayers.add(
                meta.copyWith(
                  features: features,
                  bounds: bounds,
                  hasMissingFile: false,
                ),
              );
            } catch (e) {
              debugPrint(
                '[ImportedLayersNotifier] Error parsing vector file for ${meta.name}: $e',
              );
              loadedLayers.add(
                meta.copyWith(
                  hasMissingFile: false,
                  features: const MapVectorFeatures(
                    markers: [],
                    polylines: [],
                    polygons: [],
                  ),
                ),
              );
            }
          } else {
            // Keep features empty in memory until user toggles visibility
            loadedLayers.add(meta.copyWith(hasMissingFile: false));
          }
        }
      }

      if (mounted) state = AsyncValue.data(loadedLayers);
    } catch (e, st) {
      debugPrint(
        '[ImportedLayersNotifier] Error loading layers from database: $e',
      );
      if (mounted) {
        state = AsyncValue.error('Gagal membaca data layer lokal', st);
      }
    }
  }

  /// Imports a KML, KMZ, GeoJSON, GPX, or GeoPDF file, copies it to app storage, parses metadata/features,
  /// saves lightweight metadata to SQLite, and attaches features/raster in memory.
  Future<ImportedMapLayer> importFile(
    String sourcePath, {
    String? customName,
    int pageIndex = 0,
    Future<void> Function()? validateProject,
  }) async {
    await initialization;
    await validateProject?.call();
    final file = File(sourcePath);
    if (!file.existsSync()) {
      throw const FileSystemException('Source file layer tidak ditemukan');
    }

    final ext = p.extension(sourcePath).toLowerCase();
    final fileName = p.basename(sourcePath);
    final layerName = customName ?? p.basenameWithoutExtension(sourcePath);

    final appDir = await UserStorage.userRoot();
    final targetDir = Directory(p.join(appDir.path, 'imported_layers'));
    if (!targetDir.existsSync()) {
      await targetDir.create(recursive: true);
    }

    final safeBase = fileName.replaceAll(RegExp(r'[^\w\.\-]'), '_');
    final savedFileName =
        '${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(0x100000000).toRadixString(16)}_$safeBase';
    final savedPath = p.join(targetDir.path, savedFileName);
    final savedFile = File(savedPath);
    String? generatedImage;
    bool persisted = false;
    try {
      await file.copy(savedPath);
      final fileSize = savedFile.lengthSync();

      if (ext == '.pdf') {
        // 1. Parse and validate GeoPDF georeferencing
        final georef = await GeoPdfService.parseGeoreference(
          savedPath,
          pageIndex: pageIndex,
        );
        if (!georef.isValid) {
          // Clean up copied file
          try {
            savedFile.deleteSync();
          } catch (_) {}
          throw const FormatException(
            'File PDF tidak memiliki informasi georeferensi yang kompatibel dengan GeoTrack.',
          );
        }

        // 2. Render initial raster image for map display
        final renderedImgPath = p.join(
          targetDir.path,
          '${p.basenameWithoutExtension(savedFileName)}_p$pageIndex.png',
        );
        generatedImage = renderedImgPath;
        await GeoPdfService.renderPageToImage(
          pdfPath: savedPath,
          pageIndex: pageIndex,
          outputPath: renderedImgPath,
        );

        // 3. Create metadata model and save to SQLite
        final newLayer = ImportedMapLayer(
          projectId: _projectId,
          name: layerName,
          originalFileName: fileName,
          filePath: savedPath,
          fileType: 'geopdf',
          rendererType: 'geoPdf',
          pageIndex: pageIndex,
          crs: georef.crs,
          renderedImagePath: renderedImgPath,
          fileSize: fileSize,
          featureCount: 1,
          opacity: 1.0,
          isVisible: true,
          showAttributes: false,
          bounds: georef.bounds,
          createdAt: DateTime.now(),
          geoPdfGeoref: georef,
          hasMissingFile: false,
        );

        await validateProject?.call();
        final id = await _db.insertImportedLayer(newLayer);
        persisted = true;
        final persistedLayer = newLayer.copyWith(id: id);

        final currentList = state.valueOrNull ?? [];
        if (mounted) {
          state = AsyncValue.data([
            persistedLayer,
            ...currentList.where((l) => l.id != id),
          ]);
        }

        return persistedLayer;
      }

      // Determine normalized vector file type
      String fileType;
      if (ext == '.kml') {
        fileType = 'kml';
      } else if (ext == '.kmz') {
        fileType = 'kmz';
      } else if (ext == '.gpx') {
        fileType = 'gpx';
      } else if (ext == '.geojson' || ext == '.json') {
        fileType = 'geojson';
      } else if (ext == '.zip') {
        fileType = 'shp';
      } else {
        try {
          savedFile.deleteSync();
        } catch (_) {}
        throw FormatException('Format belum didukung: $ext');
      }

      // Parse vector features
      final features = await VectorImportService.importVectorFile(
        savedPath,
        fileType: fileType,
      );
      final totalCount =
          features.markers.length +
          features.polylines.length +
          features.polygons.length;
      final bounds = ImportedMapLayer.computeBoundsFromFeatures(features);

      final newLayer = ImportedMapLayer(
        projectId: _projectId,
        name: layerName,
        originalFileName: fileName,
        filePath: savedPath,
        fileType: fileType,
        rendererType: 'vector',
        fileSize: fileSize,
        featureCount: totalCount,
        opacity: 1.0,
        isVisible: true,
        showAttributes: true,
        bounds: bounds,
        createdAt: DateTime.now(),
        features: features,
        hasMissingFile: false,
      );

      await validateProject?.call();
      final id = await _db.insertImportedLayer(newLayer);
      persisted = true;
      final persistedLayer = newLayer.copyWith(id: id);

      final currentList = state.valueOrNull ?? [];
      if (mounted) {
        state = AsyncValue.data([
          persistedLayer,
          ...currentList.where((l) => l.id != id),
        ]);
      }

      return persistedLayer;
    } catch (_) {
      if (!persisted) {
        for (final path in [savedPath, ?generatedImage]) {
          try {
            if (await File(path).exists()) await File(path).delete();
          } catch (_) {}
        }
      }
      rethrow;
    }
  }

  /// Toggles visibility of a specific imported layer.
  Future<void> toggleVisibility(int id) async {
    final currentList = state.valueOrNull;
    if (currentList == null) return;

    final index = currentList.indexWhere((l) => l.id == id);
    if (index == -1) return;

    final layer = currentList[index];
    final newVisibility = !layer.isVisible;

    if (layer.isGeoPdf) {
      String? renderedPath = layer.renderedImagePath;
      if (newVisibility && !GeoPdfService.hasRenderedPage(renderedPath)) {
        final appDir = await UserStorage.userRoot();
        final safeBase = p.basenameWithoutExtension(layer.filePath);
        final targetImg = renderedPath ?? p.join(
          appDir.path,
          'imported_layers',
          '${safeBase}_p${layer.pageIndex ?? 0}.png',
        );
        renderedPath = await GeoPdfService.renderPageToImage(
          pdfPath: layer.filePath,
          pageIndex: layer.pageIndex ?? 0,
          outputPath: targetImg,
        );
      }

      final updated = layer.copyWith(
        isVisible: newVisibility,
        renderedImagePath: renderedPath,
      );

      await _db.updateImportedLayer(updated);

      final updatedList = List<ImportedMapLayer>.from(currentList);
      updatedList[index] = updated;
      state = AsyncValue.data(updatedList);
      return;
    }

    MapVectorFeatures features = layer.features;
    if (newVisibility && features.isEmpty && !layer.hasMissingFile) {
      try {
        features = await VectorImportService.importVectorFile(
          layer.filePath,
          fileType: layer.fileType,
        );
      } catch (e) {
        debugPrint(
          '[ImportedLayersNotifier] Error on-demand parsing for layer ${layer.name}: $e',
        );
      }
    }

    final updated = layer.copyWith(
      isVisible: newVisibility,
      features: features,
    );

    await _db.updateImportedLayer(updated);

    final updatedList = List<ImportedMapLayer>.from(currentList);
    updatedList[index] = updated;
    state = AsyncValue.data(updatedList);
  }

  /// Toggles visibility of feature attribute labels on the map without re-parsing geometry.
  Future<void> toggleShowAttributes(int id) async {
    final currentList = state.valueOrNull;
    if (currentList == null) return;

    final index = currentList.indexWhere((l) => l.id == id);
    if (index == -1) return;

    final layer = currentList[index];
    final updated = layer.copyWith(showAttributes: !layer.showAttributes);

    await _db.updateImportedLayer(updated);

    final updatedList = List<ImportedMapLayer>.from(currentList);
    updatedList[index] = updated;
    state = AsyncValue.data(updatedList);
  }

  /// Updates opacity for an imported layer.
  Future<void> setOpacity(int id, double opacity) async {
    final currentList = state.valueOrNull;
    if (currentList == null) return;

    final index = currentList.indexWhere((l) => l.id == id);
    if (index == -1) return;

    final layer = currentList[index];
    final updated = layer.copyWith(opacity: opacity.clamp(0.1, 1.0));

    await _db.updateImportedLayer(updated);

    final updatedList = List<ImportedMapLayer>.from(currentList);
    updatedList[index] = updated;
    state = AsyncValue.data(updatedList);
  }

  /// Updates custom override color for an imported layer.
  Future<void> setLayerColor(int id, Color? color) async {
    final currentList = state.valueOrNull;
    if (currentList == null) return;

    final index = currentList.indexWhere((l) => l.id == id);
    if (index == -1) return;

    final layer = currentList[index];
    final updated = layer.copyWith(color: color, clearColor: color == null);

    await _db.updateImportedLayer(updated);

    final updatedList = List<ImportedMapLayer>.from(currentList);
    updatedList[index] = updated;
    state = AsyncValue.data(updatedList);
  }

  /// Deletes an imported layer from database and cleans up physical files.
  Future<void> deleteLayer(int id) async {
    final db = await _db.database;
    final paths = await db.transaction((txn) async {
      final rows = await txn.query(
        'imported_layers',
        where: 'id = ? AND project_id = ?',
        whereArgs: [id, _projectId],
      );
      if (rows.isEmpty) return <String>[];
      final layer = ImportedMapLayer.fromMap(rows.single);
      final others = await txn.query(
        'imported_layers',
        columns: ['file_path', 'rendered_image_path'],
        where: 'id != ?',
        whereArgs: [id],
      );
      final candidates = {layer.filePath, ?layer.renderedImagePath};
      final unshared = candidates
          .where(
            (path) => !others.any(
              (row) =>
                  row['file_path'] == path ||
                  row['rendered_image_path'] == path,
            ),
          )
          .toList();
      await txn.delete(
        'imported_layers',
        where: 'id = ? AND project_id = ?',
        whereArgs: [id, _projectId],
      );
      return unshared;
    });
    if (mounted) {
      state = AsyncValue.data(
        (state.valueOrNull ?? []).where((l) => l.id != id).toList(),
      );
    }
    // Only application-owned, unreferenced copies may be removed. A cleanup
    // failure leaves an orphan copy, never a dangling live layer or source loss.
    if (paths.isNotEmpty) {
      try {
        final owned = p.normalize(
          p.absolute(
            p.join(
              (await UserStorage.userRoot()).path,
              'imported_layers',
            ),
          ),
        );
        for (final path in paths) {
          if (p.isWithin(owned, p.normalize(p.absolute(path))) &&
              await File(path).exists()) {
            await File(path).delete();
          }
        }
      } catch (error) {
        debugPrint(
          '[ImportedLayers] Layer removed; unused copy retained: $error',
        );
      }
    }
  }

  /// Reorders layer from [oldIndex] to [newIndex] and updates z_index in memory and SQLite.
  Future<void> reorderLayers(int oldIndex, int newIndex) async {
    final currentList = state.valueOrNull;
    if (currentList == null || currentList.length < 2) return;

    final list = List<ImportedMapLayer>.from(currentList);
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);

    // Reassign z_index sequentially (0 is lowest layer, top is highest)
    final idToZIndex = <int, int>{};
    final updatedList = <ImportedMapLayer>[];
    for (int i = 0; i < list.length; i++) {
      final updatedLayer = list[i].copyWith(zIndex: i);
      updatedList.add(updatedLayer);
      if (updatedLayer.id != null) {
        idToZIndex[updatedLayer.id!] = i;
      }
    }

    state = AsyncValue.data(updatedList);
    await _db.updateLayerZIndexes(idToZIndex);
  }

  /// Renames an imported layer.
  Future<void> renameLayer(int id, String newName) async {
    final currentList = state.valueOrNull;
    if (currentList == null) return;

    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;

    final index = currentList.indexWhere((l) => l.id == id);
    if (index == -1) return;

    final updated = currentList[index].copyWith(name: trimmed);
    final updatedList = List<ImportedMapLayer>.from(currentList);
    updatedList[index] = updated;

    state = AsyncValue.data(updatedList);
    await _db.updateImportedLayerName(id, trimmed, _projectId);
  }

  /// Sets visibility for a single imported layer (loading raster/vectors on demand when turning on).
  Future<void> setLayerVisibility(int id, bool visible) async {
    final currentList = state.valueOrNull;
    if (currentList == null) return;

    final index = currentList.indexWhere((l) => l.id == id);
    if (index == -1) return;

    final layer = currentList[index];
    if (layer.isVisible == visible) return;

    final updated = await _applyVisibility(layer, visible);
    final updatedList = List<ImportedMapLayer>.from(currentList);
    updatedList[index] = updated;
    state = AsyncValue.data(updatedList);
  }

  /// Shows ONLY [id] and hides all other imported layers in this project.
  Future<void> focusOnlyLayer(int id) async {
    final currentList = state.valueOrNull;
    if (currentList == null || currentList.isEmpty) return;

    final updatedList = <ImportedMapLayer>[];
    for (final layer in currentList) {
      final shouldShow = layer.id == id;
      if (layer.isVisible != shouldShow) {
        updatedList.add(await _applyVisibility(layer, shouldShow));
      } else {
        updatedList.add(layer);
      }
    }
    state = AsyncValue.data(updatedList);
  }

  Future<ImportedMapLayer> _applyVisibility(
    ImportedMapLayer layer,
    bool newVisibility,
  ) async {
    if (layer.isGeoPdf) {
      String? renderedPath = layer.renderedImagePath;
      if (newVisibility && !GeoPdfService.hasRenderedPage(renderedPath)) {
        final appDir = await UserStorage.userRoot();
        final safeBase = p.basenameWithoutExtension(layer.filePath);
        final targetImg = renderedPath ?? p.join(
          appDir.path,
          'imported_layers',
          '${safeBase}_p${layer.pageIndex ?? 0}.png',
        );
        renderedPath = await GeoPdfService.renderPageToImage(
          pdfPath: layer.filePath,
          pageIndex: layer.pageIndex ?? 0,
          outputPath: targetImg,
        );
      }
      final updated = layer.copyWith(
        isVisible: newVisibility,
        renderedImagePath: renderedPath,
      );
      await _db.updateImportedLayer(updated);
      return updated;
    }

    MapVectorFeatures features = layer.features;
    if (newVisibility && features.isEmpty && !layer.hasMissingFile) {
      try {
        features = await VectorImportService.importVectorFile(
          layer.filePath,
          fileType: layer.fileType,
        );
      } catch (e) {
        debugPrint(
          '[ImportedLayersNotifier] Error on-demand parsing for layer ${layer.name}: $e',
        );
      }
    }
    final updated = layer.copyWith(
      isVisible: newVisibility,
      features: features,
    );
    await _db.updateImportedLayer(updated);
    return updated;
  }

  /// Toggles visibility for all imported layers in the active project.
  Future<void> setAllLayersVisibility(bool visible) async {
    final currentList = state.valueOrNull;
    if (currentList == null || currentList.isEmpty) return;

    final updatedList = <ImportedMapLayer>[];
    for (final layer in currentList) {
      if (layer.isVisible != visible) {
        updatedList.add(await _applyVisibility(layer, visible));
      } else {
        updatedList.add(layer);
      }
    }

    state = AsyncValue.data(updatedList);
  }
}

final importedLayersProvider =
    StateNotifierProvider<
      ImportedLayersNotifier,
      AsyncValue<List<ImportedMapLayer>>
    >((ref) {
      final activeProjectId = ref.watch(activeProjectIdProvider);
      return ImportedLayersNotifier(TrackDatabase.instance, activeProjectId);
    });

/// Layer currently selected for focus or inspection.
final selectedImportedLayerProvider = StateProvider<ImportedMapLayer?>(
  (ref) => null,
);
