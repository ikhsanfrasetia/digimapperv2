import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../tracking/data/track_database.dart';
import '../domain/models/project.dart';

/// Repository responsible for Project CRUD operations and active project persistence.
class ProjectRepository {
  static const String activeProjectIdKey = 'active_project_id';

  final TrackDatabase _db;
  final SharedPreferences? _prefs;

  ProjectRepository({
    TrackDatabase? db,
    SharedPreferences? prefs,
  })  : _db = db ?? TrackDatabase.instance,
        _prefs = prefs;

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ?? await SharedPreferences.getInstance();
  }

  // ==================== PROJECT CRUD ====================

  /// Retrieves all projects ordered by creation time (newest first).
  Future<List<Project>> getAllProjects() async {
    return await _db.getAllProjects();
  }

  /// Retrieves a specific project by its UUID.
  Future<Project?> getProjectById(String id) async {
    return await _db.getProjectById(id);
  }

  /// Retrieves the default system project, creating it if it does not already exist.
  Future<Project> getDefaultProject() async {
    return await _db.getDefaultProject();
  }

  /// Inserts a new project into the database.
  Future<void> insertProject(Project project) async {
    await _db.insertProject(project);
    debugPrint('[ProjectRepository] Inserted project: ${project.id} (${project.name})');
  }

  /// Updates an existing project's metadata in the database.
  Future<int> updateProject(Project project) async {
    final updated = project.copyWith(updatedAt: DateTime.now());
    final count = await _db.updateProject(updated);
    debugPrint('[ProjectRepository] Updated project: ${project.id}, affected rows: $count');
    return count;
  }

  /// Deletes a project from the database by ID.
  Future<void> deleteProject(String id) async {
    if (id == Project.defaultProjectId) {
      debugPrint('[ProjectRepository] Cannot delete Default Project.');
      return;
    }
    await _db.deleteProject(id);
    debugPrint('[ProjectRepository] Deleted project: $id');
  }

  // ==================== ACTIVE PROJECT PERSISTENCE ====================

  /// Retrieves the persisted active project ID from SharedPreferences.
  Future<String?> getPersistedActiveProjectId() async {
    final prefs = await _getPrefs();
    return prefs.getString(activeProjectIdKey);
  }

  /// Persists the active project ID in SharedPreferences.
  Future<void> persistActiveProjectId(String projectId) async {
    final prefs = await _getPrefs();
    await prefs.setString(activeProjectIdKey, projectId);
    debugPrint('[ProjectRepository] Persisted active project ID: $projectId');
  }

  /// Clears the persisted active project ID.
  Future<void> clearPersistedActiveProjectId() async {
    final prefs = await _getPrefs();
    await prefs.remove(activeProjectIdKey);
  }

  /// Resolves the active project on app startup or provider initialization:
  /// 1. Reads persisted ID if available.
  /// 2. If valid and exists in DB -> returns it.
  /// 3. Otherwise -> returns the Default Project and persists its ID.
  Future<Project> resolveInitialActiveProject() async {
    final persistedId = await getPersistedActiveProjectId();
    if (persistedId != null && persistedId.isNotEmpty) {
      final existingProject = await getProjectById(persistedId);
      if (existingProject != null && existingProject.status != ProjectStatus.archived) {
        return existingProject;
      }
    }

    // Fallback to Default Project
    final defaultProject = await getDefaultProject();
    await persistActiveProjectId(defaultProject.id);
    return defaultProject;
  }
}
