# PHASE 2B IMPLEMENTATION REPORT: PROJECT REPOSITORY & ACTIVE PROJECT STATE

**Application:** GeoTrack (`avenza_style`)  
**Scope:** Sub-Phase 2B (Project Repository, Active Project State, Persistence, & Lifecycle Management)  
**Date:** 2026-09-29  
**Status:** COMPLETED & VERIFIED  

---

## 1. Objective

Sub-Phase 2B establishes the single source of truth for the application's active workspace:
1. Creating `ProjectRepository` wrapping `tracks.db` v10 `projects` table CRUD operations.
2. Implementing `activeProjectProvider` (`StateNotifierProvider<ActiveProjectNotifier, AsyncValue<Project>>`) as the single source of truth across all features.
3. Implementing derived `activeProjectIdProvider` for lightweight, non-redundant ID subscriptions.
4. Persisting the active project selection in `SharedPreferences` (`active_project_id`).
5. Providing resilient fallback to the deterministic Default Project (`00000000-0000-0000-0000-000000000001`) during cold start, invalid ID lookups, or missing records.
6. Zero UI modifications and zero data filtering (reserved for Sub-Phases 2C–2E).

---

## 2. Existing Architecture

- **Database:** `tracks.db` version 10 (created in Phase 2A with `projects` table and `project_id` foreign keys).
- **State Management:** Riverpod 2.6.1 `StateNotifierProvider` pattern matching `settingsProvider` and `importedLayersProvider`.
- **Local Preferences:** `SharedPreferences` for user configurations and persistent app state.

---

## 3. Project Repository

Implemented in `lib/features/projects/data/project_repository.dart`:

```dart
class ProjectRepository {
  static const String activeProjectIdKey = 'active_project_id';
  
  Future<List<Project>> getAllProjects();
  Future<Project?> getProjectById(String id);
  Future<Project> getDefaultProject();
  Future<void> insertProject(Project project);
  Future<int> updateProject(Project project);
  Future<void> deleteProject(String id);
  
  Future<String?> getPersistedActiveProjectId();
  Future<void> persistActiveProjectId(String projectId);
  Future<void> clearPersistedActiveProjectId();
  Future<Project> resolveInitialActiveProject();
}
```

- **Reuses `TrackDatabase.instance`:** No new database or table was created.
- **Default Project Deletion Guard:** Prevents accidental deletion of `00000000-0000-0000-0000-000000000001`.

---

## 4. Active Project Provider & State

Implemented in `lib/features/projects/domain/providers/project_providers.dart`:

### A. `activeProjectProvider`
- `StateNotifierProvider<ActiveProjectNotifier, AsyncValue<Project>>`
- Single source of truth for the active project entity.
- Guarantees crash-free recovery on missing or invalid project IDs.
- Core methods:
  - `Future<void> reload()`: Re-resolves project from disk/DB.
  - `Future<bool> setActiveProject(String projectId)`: Validates existence, verifies status (`!= archived`), updates state, persists ID, and returns success boolean.
  - `Future<Project> createProject({required String name, ... bool setAsActive = false})`: Inserts new project into repository, optionally switching active project.
  - `Future<bool> updateProject(Project project)`: Updates repository and keeps active state in sync.
  - `Future<bool> deleteProject(String projectId)`: Prevents deleting Default Project; falls back to Default Project if deleting the currently active project.

### B. `activeProjectIdProvider` (Derived)
- `Provider<String>((ref) => ref.watch(activeProjectProvider).valueOrNull?.id ?? Project.defaultProjectId)`
- Zero duplicated state; directly derived from `activeProjectProvider`.

---

## 5. Persistence Mechanism

- Key: `active_project_id` in `SharedPreferences`.
- Written immediately on project switch or initial fallback resolution.
- Read during cold start to restore the user's active workspace session.

---

## 6. Default Project Handling & Startup Fallback Lifecycle

```
           App Startup / Provider Init
                       │
                       ▼
        Read persisted 'active_project_id'
                       │
           ┌───────────┴───────────┐
           │                       │
      Found & Valid           Not Found / Invalid
           │                       │
           ▼                       ▼
    Query from DB          Fetch Default Project
           │               ('00000000-0000-0000-0000-000000000001')
           │                       │
      ┌────┴────┐                  │
      │         │                  │
    Exists    Missing              │
      │         │                  │
      ▼         └─────────┬────────┘
Active Project            │
(Persisted ID)            ▼
                   Active Project
                  (Default Project)
                          │
                          ▼
              Persist 'active_project_id'
```

---

## 7. State Lifecycle & Switch Behavior

- `setActiveProject(validId)` $\rightarrow$ Validates against SQLite $\rightarrow$ Sets `state = AsyncValue.data(project)` $\rightarrow$ Updates `SharedPreferences` $\rightarrow$ Notifies all listeners.
- `setActiveProject(invalidId)` $\rightarrow$ Logs warning $\rightarrow$ Returns `false` $\rightarrow$ Current active project state remains unchanged and uncorrupted.

---

## 8. Files Created / Modified

| File | Action | Purpose |
| :--- | :---: | :--- |
| `lib/features/projects/data/project_repository.dart` | **CREATED** | Project persistence and active project preference handling |
| `lib/features/projects/domain/providers/project_providers.dart` | **CREATED** | Riverpod providers: `projectRepositoryProvider`, `projectsListProvider`, `activeProjectProvider`, `activeProjectIdProvider` |
| `test/phase2b_project_provider_test.dart` | **CREATED** | 12 dedicated unit and state tests covering all Phase 2B scenarios |
| `PHASE_2B_IMPLEMENTATION_REPORT.md` | **CREATED** | Formal Sub-Phase 2B implementation report |

---

## 9. Test Execution & Results

### Dedicated Test Suite (`test/phase2b_project_provider_test.dart`):
- `[PASS]` TEST 01: Load Default Project from repository
- `[PASS]` TEST 02: Load all Projects from repository
- `[PASS]` TEST 03: Load Project by ID
- `[PASS]` TEST 04: Persist active project ID to SharedPreferences
- `[PASS]` TEST 05: Reload provider preserves active project
- `[PASS]` TEST 06: Switch Project A $\rightarrow$ Project B updates activeProjectProvider and activeProjectIdProvider
- `[PASS]` TEST 07: Invalid Project ID does not crash and leaves active project unchanged
- `[PASS]` TEST 08: Missing persisted Project falls back to Default Project
- `[PASS]` TEST 09: Create Project via repository and verify in list
- `[PASS]` TEST 10: Update Project metadata
- `[PASS]` TEST 11: Restart provider restores persisted active project
- `[PASS]` TEST 12: Creation via notifier allows optional activation

### Full Test Suite:
```
flutter test
228 / 228 tests passed. Exit code: 0.
```

---

## 10. Static Analysis

```
flutter analyze lib/
36 issues found (0 errors, 0 warnings in new/modified code, 36 legacy info notices).
```

---

## 11. Regression Verification

- **Map Engine:** Unchanged (`MapScreen`, `FlutterMap`, `LayerManager`).
- **Tracking Service:** Unchanged (`BackgroundTrackingService`, GPS streams).
- **GNSS Dashboard:** Unchanged (`GnssDashboardScreen`, NMEA parser).
- **Tree Mapping:** Unchanged (`TreeMappingSessionScreen`, camera stream, pass detector).
- **Existing Tests:** 100% pass rate (228/228 tests).

---

## 12. Known Issues

- None.

---

## 13. Out of Scope (Deferred to Sub-Phases 2C–2G)

- Project Selector / Switcher UI (Phase 2C)
- Project List & Detail UI (Phase 2C)
- Project Creation & Edit Dialogs (Phase 2C)
- Data Isolation & Filtering across Data Hub & Layer Manager (Phase 2D)
- Tracking & Tree Mapping Active Project Scoping (Phase 2E)
- Camera Viewport Project Persistence (Phase 2F)
- Project Archive & Package Export/Import (Phase 2G)

---

## 14. Acceptance Criteria Checklist

| Requirement | Status |
| :--- | :---: |
| Project repository available | ✅ PASS |
| Project CRUD access existing utilized | ✅ PASS |
| `activeProjectProvider` available | ✅ PASS |
| Active Project has single source of truth | ✅ PASS |
| Default Project used as fallback | ✅ PASS |
| Active Project ID persisted to `SharedPreferences` | ✅ PASS |
| App restart preserves Active Project | ✅ PASS |
| Invalid Project ID does not cause crash | ✅ PASS |
| Zero duplicate Default Project creation | ✅ PASS |
| Zero database schema changes / migrations | ✅ PASS |
| Zero cross-database foreign keys | ✅ PASS |
| Map, Tracking, GNSS, AI remain intact | ✅ PASS |
| Existing tests PASS | ✅ PASS |
| Phase 2B tests PASS (12/12) | ✅ PASS |
| `flutter analyze lib/` = 0 errors | ✅ PASS |

---

## 15. Final Status

**SUB-PHASE 2B IS COMPLETE AND READY FOR REVIEW.**  
Awaiting Project Manager approval before proceeding to Sub-Phase 2C (Data Isolation / UI Integration).
