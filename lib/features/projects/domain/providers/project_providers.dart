import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/project.dart';
import '../../data/project_repository.dart';

/// Provider for the ProjectRepository instance.
final projectRepositoryProvider = Provider<ProjectRepository>((ref) {
  return ProjectRepository();
});

/// Provider for retrieving all projects in the database.
final projectsListProvider = FutureProvider<List<Project>>((ref) async {
  final repository = ref.watch(projectRepositoryProvider);
  return await repository.getAllProjects();
});

/// StateNotifier for the single source of truth of the Active Project.
class ActiveProjectNotifier extends StateNotifier<AsyncValue<Project>> {
  final ProjectRepository _repository;
  late final Future<void> initialization;

  ActiveProjectNotifier(this._repository) : super(const AsyncValue.loading()) {
    initialization = _initialize();
  }

  Future<void> _initialize() async {
    try {
      final activeProject = await _repository.resolveInitialActiveProject();
      if (!mounted) return;
      state = AsyncValue.data(activeProject);
    } catch (e) {
      debugPrint('[ActiveProjectNotifier] Error resolving initial project: $e');
      if (!mounted) return;
      // Fallback to static default in memory if database initialization fails
      state = AsyncValue.data(Project.createDefault());
    }
  }

  /// Reloads the active project from persistence and database.
  Future<void> reload() async {
    state = const AsyncValue.loading();
    try {
      final activeProject = await _repository.resolveInitialActiveProject();
      if (!mounted) return;
      state = AsyncValue.data(activeProject);
    } catch (e, st) {
      debugPrint('[ActiveProjectNotifier] Error reloading active project: $e');
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  /// Switches the active project to the one matching [projectId].
  ///
  /// Returns `true` if successful, or `false` if the project does not exist
  /// or cannot be set as active (e.g. invalid ID or archived).
  /// Guarantees that active state will NOT crash or become corrupted on invalid ID.
  Future<bool> setActiveProject(String projectId) async {
    try {
      final project = await _repository.getProjectById(projectId);
      if (project == null) {
        debugPrint('[ActiveProjectNotifier] Cannot switch: Project with ID "$projectId" not found.');
        return false;
      }

      if (project.status == ProjectStatus.archived) {
        debugPrint('[ActiveProjectNotifier] Cannot switch to archived project: "${project.name}" ($projectId).');
        return false;
      }

      state = AsyncValue.data(project);
      await _repository.persistActiveProjectId(projectId);
      debugPrint('[ActiveProjectNotifier] Active project successfully switched to "${project.name}" ($projectId).');
      return true;
    } catch (e) {
      debugPrint('[ActiveProjectNotifier] Error setting active project: $e');
      return false;
    }
  }

  /// Creates a new project in the repository.
  ///
  /// By default, does NOT automatically switch the active project unless [setAsActive] is true.
  Future<Project> createProject({
    required String name,
    String? description,
    String? locationDescription,
    ProjectStatus status = ProjectStatus.active,
    String? metadataJson,
    bool setAsActive = false,
  }) async {
    final now = DateTime.now();
    // Generate simple UUID-like identifier based on timestamp and random suffix
    final id = '${now.millisecondsSinceEpoch.toRadixString(16)}-${DateTime.now().microsecond.toRadixString(16)}';

    final project = Project(
      id: id,
      name: name,
      description: description,
      locationDescription: locationDescription,
      status: status,
      createdAt: now,
      updatedAt: now,
      metadataJson: metadataJson,
    );

    await _repository.insertProject(project);

    if (setAsActive) {
      await setActiveProject(project.id);
    }

    return project;
  }

  /// Updates an existing project's metadata.
  ///
  /// If the updated project is the currently active project, updates the state in place.
  Future<bool> updateProject(Project project) async {
    try {
      await _repository.updateProject(project);
      final current = state.valueOrNull;
      if (current != null && current.id == project.id) {
        state = AsyncValue.data(project);
      }
      return true;
    } catch (e) {
      debugPrint('[ActiveProjectNotifier] Error updating project: $e');
      return false;
    }
  }

  /// Deletes a project from the repository.
  ///
  /// If deleting the currently active project, switches back to Default Project first.
  Future<bool> deleteProject(String projectId) async {
    if (projectId == Project.defaultProjectId) {
      debugPrint('[ActiveProjectNotifier] Cannot delete Default Project.');
      return false;
    }

    try {
      final current = state.valueOrNull;
      if (current != null && current.id == projectId) {
        final defaultProject = await _repository.getDefaultProject();
        state = AsyncValue.data(defaultProject);
        await _repository.persistActiveProjectId(defaultProject.id);
      }
      await _repository.deleteProject(projectId);
      return true;
    } catch (e) {
      debugPrint('[ActiveProjectNotifier] Error deleting project: $e');
      return false;
    }
  }
}

/// Single Source of Truth for the Active Project.
final activeProjectProvider =
    StateNotifierProvider<ActiveProjectNotifier, AsyncValue<Project>>((ref) {
  final repository = ref.watch(projectRepositoryProvider);
  return ActiveProjectNotifier(repository);
});

/// Derived provider returning the active project's ID.
///
/// Guaranteed to always return a valid Project ID (falling back to Default Project ID).
final activeProjectIdProvider = Provider<String>((ref) {
  final activeProjectAsync = ref.watch(activeProjectProvider);
  return activeProjectAsync.valueOrNull?.id ?? Project.defaultProjectId;
});
