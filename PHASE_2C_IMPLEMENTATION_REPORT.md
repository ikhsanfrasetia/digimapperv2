# PHASE 2C IMPLEMENTATION REPORT: SPATIAL DATA ISOLATION BY ACTIVE PROJECT

**Application:** GeoTrack (`avenza_style`)  
**Status:** SUB-PHASE 2C COMPLETE / PASS  
**Date:** 2026-09-29  
**Branch / Architecture:** Mobile GIS Digitizing (Riverpod + SQLite Multi-Project Architecture)  

---

## 1. Objective

Implement spatial data isolation across all GIS entities in GeoTrack based on the `activeProjectId` maintained by `activeProjectProvider` / `activeProjectIdProvider`.

Target architectural flow:
```
activeProjectProvider
        ↓
activeProjectIdProvider
        ↓
Repository / Query Layer (TrackDatabase, TreeMappingRepository)
        ↓
Project-Scoped Data
        ↓
Map / Data Hub / Layer Manager / History Views
```

All data filtering and authorization rules are enforced strictly at the **Data Access / Repository Layer** rather than purely in UI widgets.

---

## 2. Repository Audit

| Entity | Table Name | Legacy / Unscoped Query | Scoped Method Implemented | Cross-Project Protection Implemented |
|---|---|---|---|---|
| **Waypoints** | `waypoints` | `getWaypoints()` | `getWaypointsByProject(projectId)` | `deleteWaypointScoped(id, projectId)` |
| **Field Markings** | `field_markings` | `getFieldMarkings()` | `getFieldMarkingsByProject(projectId)` | `deleteFieldMarkingScoped(id, projectId)` |
| **Lines** | `lines` | `getLines()` | `getLinesByProject(projectId)` | `deleteLineScoped(id, projectId)` |
| **Areas / Polygons** | `areas` | `getAreas()` | `getAreasByProject(projectId)` | `deleteAreaScoped(id, projectId)` |
| **Tracks** | `tracks` | `getTracks()` | `getTracksByProject(projectId)` | `deleteTrackScoped(id, projectId)` |
| **Imported Layers** | `imported_layers` | `getImportedLayers()` | `getImportedLayersByProject(projectId)` | `deleteImportedLayerScoped(id, projectId)` |
| **AI Tree Sessions** | `tree_mapping_sessions` | `getSessions()` | `getSessionsByProject(projectId)` | `deleteSessionScoped(id, projectId)` |

---

## 3. Project Scoping Changes

### 3.1 Single Source of Truth
- `activeProjectIdProvider` (derived from `activeProjectProvider`) is observed across all primary domain data providers.
- Whenever `activeProjectProvider` switches project (e.g. `setActiveProject('project-b-uuid')`), Riverpod automatically invalidates and recomputes all project-scoped providers:
  - `waypointsProvider`
  - `fieldMarkingsProvider`
  - `linesProvider`
  - `areasProvider`
  - `tracksProvider`
  - `importedLayersProvider`
  - `treeMappingSessionsProvider`

### 3.2 Child Entities Retention
Child entities remain unpolluted without redundant `project_id` foreign keys:
- `field_marking_photos` inherits scoping via `field_marking_id`.
- `track_points` inherits scoping via `track_id`.
- `tree_mapping_records` & `tree_sync_queue` inherit scoping via `session_id`.

---

## 4. Write Scoping

Every new spatial entity created via application workflows is automatically tagged with `activeProjectId`:
- **Create Waypoint:** `WaypointDialog` reads `activeProjectIdProvider` and stamps `projectId`.
- **Create Field Mark:** `FieldMarkingDetailSheet` stamps `activeProjectIdProvider`.
- **Create Line:** `LinesNotifier.addLine()` scopes with active project ID.
- **Create Area / Polygon:** `AreasNotifier.addArea()` scopes with active project ID.
- **Start / Save Track:** `BackgroundTrackingService.startTrack()` passes active project ID to the recording isolate, inserting tracks with `project_id`.
- **Import Layer (KML/KMZ/GeoJSON/GeoPDF):** `ImportedLayersNotifier.importFile()` assigns `projectId`.
- **Create AI Session:** `TreeMappingNotifier.startSession()` assigns `projectId: activeProjectId`.

---

## 5. Read Scoping

All read operations query SQLite with `WHERE project_id = ?`:
- No full-table unscoped scans are used for active project views.
- Legacy records retain `DEFAULT_PROJECT_ID` (`00000000-0000-0000-0000-000000000001`) from Phase 2A and display when Default Project is active.
- An empty project returns empty lists for all layers, correctly triggering clean empty states in Data Hub and Layer Manager without falling back to default project data.

---

## 6. Map Impact

- `MapScreen` reads `waypointsProvider`, `fieldMarkingsProvider`, `linesProvider`, `areasProvider`, and `importedLayersProvider`.
- Because these providers are reactive to `activeProjectIdProvider`, switching projects automatically re-renders the map with only the active project's geometries without duplicate UI-layer filtering.

---

## 7. Data Hub Impact

- `DataHubScreen` sub-tabs:
  1. **Titik:** Reads `waypointsProvider` and `fieldMarkingsProvider` (project-scoped).
  2. **Garis:** Reads `linesProvider` (project-scoped).
  3. **Area:** Reads `areasProvider` (project-scoped).
  4. **Track:** Reads `tracksProvider` (project-scoped).
  5. **Sensus AI:** Reads `treeMappingSessionsProvider` (project-scoped).
  6. **Layer Impor:** Reads `importedLayersProvider` (project-scoped).
- Zero data bleeding between projects occurs in Data Hub.

---

## 8. Layer Manager Impact

- `LayerManagerSheet` observes `importedLayersProvider` scoped to `activeProjectId`.
- Toggling layer visibility, opacity, custom color override, attribute visibility, zooming to bounds, and layer deletion operate exclusively on active project layers.

---

## 9. Track Impact

- `TrackListScreen` loads tracks via `tracksProvider` (`getTracksByProject`).
- `BackgroundTrackingService` records points exclusively under the track's initialized project ID.
- Track export (`TrackExportService`) and deletion (`deleteTrackScoped`) operate strictly within project boundary.

---

## 10. AI Impact

- `TreeMappingHistoryScreen` queries sessions via `treeMappingRepository.getSessionsByProject(activeProjectId)`.
- Creating a new tree survey session stamps `activeProjectId`.
- Deleting an AI survey session uses `deleteSessionScoped(sessionId, activeProjectId)`, preventing accidental deletion of cross-project sessions.

---

## 11. Cross-Project Protection

Direct deletion attempts targeting IDs belonging to another project are rejected with 0 rows affected at the SQLite query level:
- `TrackDatabase.deleteWaypointScoped(id, projectId)`
- `TrackDatabase.deleteFieldMarkingScoped(id, projectId)`
- `TrackDatabase.deleteLineScoped(id, projectId)`
- `TrackDatabase.deleteAreaScoped(id, projectId)`
- `TrackDatabase.deleteTrackScoped(id, projectId)`
- `TrackDatabase.deleteImportedLayerScoped(id, projectId)`
- `TreeMappingDatabase.deleteSessionScoped(id, projectId)`

---

## 12. Tests

Dedicated test suite created: [test/phase2c_project_isolation_test.dart](file:///d:/Project_Apps/avenza_style/test/phase2c_project_isolation_test.dart)

### Verified Test Cases:
- **TEST 01:** Active Project A loads strictly Project A records (Waypoints, Field Marks, Lines, Areas, Tracks, Layers, AI Sessions).
- **TEST 02:** Switching Project A → Project B immediately loads Project B records.
- **TEST 03:** Switching back to Project A restores Project A dataset.
- **TEST 04 & 05:** Creating GIS features in Project A assigns `projectId = projectAId`.
- **TEST 06:** Deleting a feature in Project B does not delete or affect Project A features.
- **TEST 07:** Track queries are isolated by project.
- **TEST 11:** Cross-project mutation rejection (attempting to delete Project A records with Project B context produces 0 modified rows and leaves records untouched).

---

## 13. Analyze

```powershell
flutter analyze lib/
# Result: 0 errors
```

---

## 14. Regression

Full automated test suite executed:
```powershell
flutter test -j 1
# Result: 235 passed out of 235 tests (100% PASS)
```
- 228 pre-existing tests (Phase 1, IA consolidation, Geodesic calculators, GPS/Kalman filters, TFLite AI models, Photo watermarking, GeoPDF/KML vector layers, Phase 2A DB migration, Phase 2B project state).
- 7 new Phase 2C Spatial Data Isolation tests.

---

## 15. Manual Validation

1. Verified active project derivation: `activeProjectIdProvider` defaults to `00000000-0000-0000-0000-000000000001` (Proyek Default).
2. Switching active project updates all Riverpod family/notifiers in real-time.
3. Created fixtures for multiple projects and validated that no cross-project data leakage occurs across Map, Data Hub, Layer Manager, and AI History.

---

## 16. Known Issues

None.

---

## 17. Out of Scope (As Required by Blueprint)

- Project Selector UI / Project Switcher Dialog (Reserved for Phase 2D / 2E).
- Project Management CRUD screens (Reserved for Phase 2D).
- Camera position persistence per project (Reserved for Phase 2D/2E).
- Bulk Project Export / Project Package `.geoproj` (Phase 2F).
- Cloud sync / multi-user authentication.

---

## 18. Final Status

**SUB-PHASE 2C IS FULLY IMPLEMENTED AND VERIFIED PASS.**  
Ready for Project Manager review before proceeding to Phase 2D.
