import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../projects/domain/models/project.dart';
import '../../../projects/domain/providers/project_providers.dart';
import '../../domain/providers/basemap_provider.dart';
import '../../domain/providers/imported_layers_provider.dart';
import '../../domain/services/project_file_import_session.dart';

/// One entry point for every file picker. Capture before the first await.
Future<ProjectFileImportResult?> pickProjectFile(
  BuildContext context,
  WidgetRef ref, {
  bool mbtilesOnly = false,
  String? existingPath,
  Future<String?> Function()? chooseFile,
}) async {
  final active = ref.read(activeProjectProvider);
  final project = active.valueOrNull;
  if (active.isLoading ||
      active.hasError ||
      project == null ||
      project.status == ProjectStatus.archived) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Tunggu proyek aktif selesai dimuat sebelum impor.'),
      ),
    );
    return null;
  }
  final container = ProviderScope.containerOf(context, listen: false);
  final session = ProjectFileImportSession(
    project,
    repository: ref.read(projectRepositoryProvider),
  );
  try {
    final path =
        existingPath ??
        (chooseFile != null
            ? await chooseFile()
            : (await FilePicker.pickFiles(
                type: FileType.any,
              ))?.files.single.path);
    if (path == null) return null;
    if (mbtilesOnly && !path.toLowerCase().endsWith('.mbtiles')) {
      throw const FormatException('Pilih file .mbtiles raster.');
    }
    final result = await session.importFile(path);
    // Reading the container is independent of the initiating sheet's lifetime.
    if (container.read(activeProjectProvider).valueOrNull?.id == project.id) {
      if (result.basemap != null) {
        final notifier = container.read(basemapProvider.notifier);
        final activated = await notifier.selectOfflineBasemap(result.basemap!);
        if (!activated) {
          container.invalidate(basemapProvider);
        }
      } else {
        container.invalidate(importedLayersProvider);
      }
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF10B981),
          content: Text(
            'Berhasil mengimpor "${result.name}" ke proyek "${project.name}".',
          ),
        ),
      );
    }
    return result;
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFEF4444),
          content: Text('Gagal impor ke proyek "${project.name}": $error'),
        ),
      );
    }
    return null;
  }
}
