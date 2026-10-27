import 'package:path/path.dart' as p;
import '../../../projects/data/project_repository.dart';
import '../../../projects/domain/models/project.dart';
import '../../../tracking/data/track_database.dart';
import '../models/imported_map_layer.dart';
import '../models/offline_basemap_meta.dart';
import '../providers/basemap_provider.dart';
import '../providers/imported_layers_provider.dart';
import 'offline_basemap_registry.dart';

class ProjectFileImportResult {
  final Project project;
  final ImportedMapLayer? layer;
  final OfflineBasemapMeta? basemap;
  const ProjectFileImportResult(this.project, {this.layer, this.basemap});
  String get name => layer?.name ?? basemap!.name;
}

/// Captured before the file picker. Its workers are not disposed by switching
/// the active project, and never read the new active project during persistence.
class ProjectFileImportSession {
  final Project project;
  final ProjectRepository repository;
  final TrackDatabase database;
  final OfflineBasemapRegistry registry;

  ProjectFileImportSession(
    this.project, {
    required this.repository,
    TrackDatabase? database,
    OfflineBasemapRegistry? registry,
  }) : database = database ?? TrackDatabase.instance,
       registry = registry ?? OfflineBasemapRegistry.instance;

  Future<void> validateProject() async {
    final latest = await repository.getProjectById(project.id);
    if (latest == null || latest.status == ProjectStatus.archived) {
      throw StateError(
        'Proyek tujuan "${project.name}" sudah dihapus atau diarsipkan.',
      );
    }
  }

  Future<ProjectFileImportResult> importFile(String sourcePath) async {
    await validateProject();
    if (p.extension(sourcePath).toLowerCase() == '.mbtiles') {
      final worker = BasemapNotifier(project.id, null, null, registry);
      try {
        await worker.initialization;
        final success = await worker.loadMbtiles(
          sourcePath,
          validateProject: validateProject,
        );
        if (!success) {
          throw StateError(
            worker.snapshot.errorMessage ?? 'Gagal mengimpor MBTiles.',
          );
        }
        final meta = worker.snapshot.projectOfflineMaps.firstWhere(
          (m) => p.equals(m.filePath, worker.snapshot.activeMbtilesPath!),
        );
        return ProjectFileImportResult(project, basemap: meta);
      } finally {
        await worker.close();
      }
    }
    final worker = ImportedLayersNotifier(database, project.id);
    try {
      final layer = await worker.importFile(
        sourcePath,
        validateProject: validateProject,
      );
      return ProjectFileImportResult(project, layer: layer);
    } finally {
      worker.dispose();
    }
  }
}
