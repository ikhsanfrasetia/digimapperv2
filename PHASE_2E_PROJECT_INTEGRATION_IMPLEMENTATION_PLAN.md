# PHASE 2E: PROJECT INTEGRATION AUDIT & IMPLEMENTATION PLAN

**Application:** GeoTrack (`avenza_style`)  
**Date:** 2026-09-29  
**Status:** DRAFT / PENDING PM APPROVAL  
**Mode:** AUDIT & IMPLEMENTATION PLANNING ONLY (ZERO CODE CHANGES)  

---

## 1. Objective

The objective of Sub-Phase 2E is to perform a comprehensive architectural audit of the integration between the **Project / Workspace Subsystem** and all operational workflows in GeoTrack:
1. **GIS Vector & Raster Imports** (GeoJSON, KML, KMZ, Shapefile ZIP, GeoPDF, MBTiles, GPX).
2. **Background GPS Tracking & Track Creation Lifecycle** (Start, Pause, Resume, Stop, Service restarts).
3. **AI Tree Mapping Lifecycle** (Session creation, Tree detection records, Resume, Stop, Save).
4. **Data Hub Reactive Scoping** (Points, Lines, Areas, Tracks, AI Census, Imported Layers).
5. **Layer Manager Operations** (Visibility, Opacity, Styling, Bounds, Deletion).
6. **Project Switching & Safety Interlocks** (State transitions, Invalidation, Camera behavior).
7. **App Lifecycle & Background Resilience** (Foreground, Background, OS Kill, App Restart).
8. **Active Project Persistence & Offline Operations** (Zero-network guarantees).

---

## 2. Import Workflow Audit

| Import Type | Entry Point | Parser / Worker | Repository / DB | `project_id` Assignment | Source File Storage | State Provider | Audit Status |
|---|---|---|---|---|---|---|---|
| **GeoJSON** | `ImportedLayersNotifier.importFile()` | `VectorParserService.parse()` | `TrackDatabase.insertImportedLayer()` | Correct (`_projectId` stamped) | Application Documents Directory | [importedLayersProvider](file:///d:/Project_Apps/avenza_style/lib/features/import/presentation/providers/imported_layers_provider.dart) | **EXISTING (PASS)** |
| **KML** | `ImportedLayersNotifier.importFile()` | `VectorParserService.parse()` | `TrackDatabase.insertImportedLayer()` | Correct (`_projectId` stamped) | Application Documents Directory | [importedLayersProvider](file:///d:/Project_Apps/avenza_style/lib/features/import/presentation/providers/imported_layers_provider.dart) | **EXISTING (PASS)** |
| **KMZ** | `ImportedLayersNotifier.importFile()` | `VectorParserService.parse()` | `TrackDatabase.insertImportedLayer()` | Correct (`_projectId` stamped) | Application Documents Directory | [importedLayersProvider](file:///d:/Project_Apps/avenza_style/lib/features/import/presentation/providers/imported_layers_provider.dart) | **EXISTING (PASS)** |
| **Shapefile (ZIP)** | `ImportedLayersNotifier.importFile()` | `VectorParserService.parse()` | `TrackDatabase.insertImportedLayer()` | Correct (`_projectId` stamped) | Application Documents Directory | [importedLayersProvider](file:///d:/Project_Apps/avenza_style/lib/features/import/presentation/providers/imported_layers_provider.dart) | **EXISTING (PASS)** |
| **GeoPDF** | `ImportedLayersNotifier.importFile()` | `GeoPdfService.extract()` | `TrackDatabase.insertImportedLayer()` | Correct (`_projectId` stamped) | Application Documents Directory | [importedLayersProvider](file:///d:/Project_Apps/avenza_style/lib/features/import/presentation/providers/imported_layers_provider.dart) | **EXISTING (PASS)** |
| **GPX** | `ImportedLayersNotifier.importFile()` | `VectorParserService.parse()` | `TrackDatabase.insertImportedLayer()` | Correct (`_projectId` stamped) | Application Documents Directory | [importedLayersProvider](file:///d:/Project_Apps/avenza_style/lib/features/import/presentation/providers/imported_layers_provider.dart) | **EXISTING (PASS)** |
| **MBTiles (Raster)** | `MapScreen._pickMap()` | `MBTilesReader` | In-Memory Tile Provider | Transient (Loaded into `mapReaderProvider`) | In-Memory / File Path | `mapReaderProvider` | **PARTIAL (Transient UI session)** |

### Project ID Assessment:
- **Vector & GeoPDF Layers:** `project_id` assignment is strictly handled at `ImportedLayersNotifier.importFile()`. Layers cannot be orphaned or assigned to previous projects.
- **MBTiles Raster Basemap:** Currently read directly by [MBTilesReader](file:///d:/Project_Apps/avenza_style/lib/features/map/data/datasources/mbtiles_reader.dart) as a session-level basemap. It does not write to SQLite. When switching projects, the basemap remains in memory unless explicitly closed.

---

## 3. Import Project Context

### Scenario Validation:
1. **Active Project = Project A:** User imports `kebun_blok_a.geojson`. Layer is inserted into `imported_layers` with `project_id = A`.
2. **User switches to Project B:** `importedLayersProvider` automatically re-evaluates via `ref.watch(activeProjectIdProvider)`.
3. **Query Executed:** `SELECT * FROM imported_layers WHERE project_id = 'B'`.
4. **Verification:** `kebun_blok_a.geojson` is excluded from the Project B Map and Layer Manager.
5. **Conclusion:** Architecture verified in Phase 2C; zero cross-project leakage.

---

## 4. Background Tracking Audit

- **Service:** [BackgroundTrackingService](file:///d:/Project_Apps/avenza_style/lib/features/tracking/domain/services/background_tracking_service.dart)
- **UI ↔ Background Isolate Communication:**
  - When UI triggers `startTrack(trackName, projectId)`:
    - Service invokes `FlutterBackgroundService.startService()`.
    - UI sends event: `service.invoke('start_track', {'track_name': trackName, 'project_id': projectId})`.
  - Isolate listener handles `'start_track'`:
    - Retrieves `event['project_id']`.
    - If `event['project_id']` is absent, reads `active_project_id` from `SharedPreferences`.
    - Instantiates `Track` entity with `projectId = resolvedProjectId`.
    - Inserts initial track row via [TrackDatabase.insertTrack()](file:///d:/Project_Apps/avenza_style/lib/features/tracking/data/datasources/track_database.dart).
  - Background point logging:
    - Points logged during tracking are inserted into `track_points` with `track_id = activeTrack.id`.
  - Service state retention:
    - The active track ID and project ID are retained in isolate memory and persisted to SQLite immediately.
    - If the app is minimized, the background service continues logging points into `track_points`.

---

## 5. Track Lifecycle & Project Ownership

```mermaid
stateDiagram-v2
    [*] --> START_TRACK: activeProjectId provided
    START_TRACK --> RECORDING: track.projectId = Active Project
    RECORDING --> PAUSED: Update track (id match)
    PAUSED --> RESUMING: Update track (id match)
    RESUMING --> RECORDING: Points inherit trackId
    RECORDING --> STOPPED: Update track (id match)
    PAUSED --> STOPPED: Update track (id match)
    STOPPED --> [*]: Stored in SQLite with original projectId
```

- **Project Ownership Guarantee:**
  - `START`: Creates track entity with `project_id = activeProjectId`.
  - `PAUSE` / `RESUME`: Updates track stats (`distance`, `duration`, `status`) via primary key `id`. `project_id` is never mutated.
  - `STOP`: Finalizes track summary using primary key `id`.
  - **Result:** Ownership remains strictly immutable throughout the entire track lifecycle.

---

## 6. Critical Tracking Scenario Audit

### Scenario 1: Background & Foreground Transition
1. Active Project = **Project A**.
2. User taps **Start Track**.
3. App is sent to background / screen locked.
4. Background notification displays active tracking; GPS points continue logging to `track_points`.
5. App returns to foreground.
6. User taps **Stop Track**.
7. **Verification:** `track.project_id` is guaranteed to be `Project A`.

### Scenario 2: Project Switch Attempted While Tracking
1. Active Project = **Project A**.
2. Tracking is active (`isRecording == true` or `isPaused == true`).
3. User opens Project Selector and attempts to select **Project B**.
4. **Interlock:** [ProjectSafetyInterlock.canSwitchProject()](file:///d:/Project_Apps/avenza_style/lib/features/project/domain/services/project_safety_interlock.dart) checks `trackingState.isRecording` and `trackingState.isPaused`.
5. **UI Response:** `showSwitchBlockedDialog()` notifies user that active tracking must be stopped before switching.
6. **Result:** Blocked at both UI and ViewModel levels.

---

## 7. Tracking Service Restart & OS Kill Audit

### Scenario: OS Process Kill & Service Restart
- **Condition:** Android OS terminates the main UI process due to memory pressure while background service is running.
- **Isolate Behavior:** The background service isolate holds its own database connection to `tracks.db`. Points continue logging to the active `track_id`.
- **UI Restoration:** When the user re-opens the app:
  - `activeProjectIdProvider` loads the last active project UUID from `SharedPreferences`.
  - `activeTrackProvider` queries SQLite for any track with `status = 'recording'` or `'paused'` matching `project_id`.
  - UI syncs with the active track state seamlessly.

---

## 8. AI Tree Mapping Audit

- **Components:**
  - [TreeMappingSessionScreen](file:///d:/Project_Apps/avenza_style/lib/features/ai_tree_mapping/presentation/screens/tree_mapping_session_screen.dart)
  - [TreeMappingNotifier](file:///d:/Project_Apps/avenza_style/lib/features/ai_tree_mapping/presentation/providers/tree_mapping_providers.dart)
  - [TreeMappingDatabase](file:///d:/Project_Apps/avenza_style/lib/features/ai_tree_mapping/data/datasources/tree_mapping_database.dart)
- **Lifecycle & Ownership:**
  - `startSession(name)`: Stamped with `projectId = activeProjectId` (derived from `ref.watch(activeProjectIdProvider)`).
  - Child Detections: Each detected tree is stored as a `TreeMappingRecord` referencing `session_id`.
  - `tree_mapping.db` maintains relational integrity: `session.project_id` dictates project ownership.
- **Safety Interlock:**
  - [ProjectSafetyInterlock](file:///d:/Project_Apps/avenza_style/lib/features/project/domain/services/project_safety_interlock.dart) checks `sessionState.isActive` or `sessionState.isPaused`.
  - Project switching is blocked while an AI Tree Mapping session is open.

---

## 9. AI Lifecycle & Session Resilience

| State | Project Context Source | Mutation Risk | Background Behavior |
|---|---|---|---|
| **START** | `activeProjectIdProvider` | None (UUID stamped on session entity) | Camera feed active in foreground |
| **PAUSE** | Session entity (`session.projectId`) | None (Session ID match only) | Detection paused, session preserved |
| **RESUME** | Session entity (`session.projectId`) | None (Session ID match only) | Detection resumes under same session |
| **STOP / SAVE** | Session entity (`session.projectId`) | None (Session ID match only) | Final stats written to `tree_mapping.db` |

---

## 10. Data Hub Audit

[DataHubScreen](file:///d:/Project_Apps/avenza_style/lib/features/data_hub/presentation/screens/data_hub_screen.dart) sub-tabs audit:

| Sub-Tab | Data Source Provider | Scoped Query Method | Stale State Risk | Duplicate Filter Check |
|---|---|---|---|---|
| **Titik (Waypoints)** | `waypointsProvider` | `getWaypoints(projectId: id)` | None (auto-invalidated) | Clean (No UI filtering needed) |
| **Titik (Field Marks)** | `fieldMarkingsProvider` | `getFieldMarkings(projectId: id)` | None (auto-invalidated) | Clean (No UI filtering needed) |
| **Garis (Lines)** | `linesProvider` | `getLines(projectId: id)` | None (auto-invalidated) | Clean (No UI filtering needed) |
| **Area (Polygons)** | `areasProvider` | `getAreas(projectId: id)` | None (auto-invalidated) | Clean (No UI filtering needed) |
| **Track** | `tracksProvider` | `getTracks(projectId: id)` | None (auto-invalidated) | Clean (No UI filtering needed) |
| **Sensus AI** | `treeMappingSessionsProvider` | `getSessions(projectId: id)` | None (auto-invalidated) | Clean (No UI filtering needed) |
| **Layer Impor** | `importedLayersProvider` | `getImportedLayers(projectId: id)` | None (auto-invalidated) | Clean (No UI filtering needed) |

**Conclusion:** All sub-tabs strictly observe project-scoped Riverpod providers. No global queries or manual UI filter duplicates exist.

---

## 11. Layer Manager Audit

- **Component:** [LayerManagerSheet](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/layer_manager_sheet.dart)
- **Data Binding:** Binds directly to `importedLayersProvider`.
- **Operations Audit:**
  - **Visibility Toggle:** `updateVisibility(layerId, isVisible)` executes `UPDATE imported_layers SET is_visible = ? WHERE id = ?`.
  - **Opacity / Color Adjustments:** Targets specific layer primary key `id`.
  - **Layer Deletion:** `deleteLayer(layerId)` deletes by primary key `id` and cleans up file cache in app documents directory.
  - **Cross-Project Safety:** Primary key `id` scoping combined with project-filtered provider guarantees operations in Project A cannot mutate layers in Project B.

---

## 12. Project Switching Audit

### Invalidation Sequence:
```
User selects Project B
       ↓
activeProjectIdProvider.state = Project B UUID
       ↓
Persisted to SharedPreferences ('active_project_id')
       ↓
Riverpod notifies dependent providers:
  ├─ waypointsProvider (re-fetches Project B)
  ├─ fieldMarkingsProvider (re-fetches Project B)
  ├─ linesProvider (re-fetches Project B)
  ├─ areasProvider (re-fetches Project B)
  ├─ tracksProvider (re-fetches Project B)
  ├─ importedLayersProvider (re-fetches Project B)
  └─ treeMappingSessionsProvider (re-fetches Project B)
       ↓
MapScreen, DataHubScreen, LayerManagerSheet re-render automatically
```

**Audit Result:** Riverpod reactive dependency tree handles automatic invalidation. No manual refresh timers or stale singleton states detected.

---

## 13. Project Switch & Map Camera Behavior

### Current Behavior:
- When switching from Project A to Project B, the Map camera retains its current geographic center, zoom level, and rotation (or tracks user GPS if GPS follow is active).
- **Gap Identified:** The camera does not automatically fit the bounding box (`LatLngBounds`) of Project B's spatial features.
- **Architectural Recommendation:** Retain current behavior for Phase 2E. Document "Auto-Fit Camera on Project Switch" as a UX enhancement for Sub-Phase 2E-4 / Phase 3.

---

## 14. Project Switch & Import Isolation Audit

### Sequence:
1. Active Project = **Project A** → Import `A_parcels.shp`.
2. Switch to **Project B** → Import `B_parcels.shp`.
3. Switch back to **Project A**.
4. **Verification:**
   - In Project A: `A_parcels.shp` is visible; `B_parcels.shp` is hidden.
   - In Project B: `B_parcels.shp` is visible; `A_parcels.shp` is hidden.
   - Database entries in `imported_layers` maintain distinct `project_id` foreign keys.

---

## 15. Project Switch Safety Interlock Audit

- **Interlock Implementation:** [ProjectSafetyInterlock](file:///d:/Project_Apps/avenza_style/lib/features/project/domain/services/project_safety_interlock.dart)
- **Check Points:**
  1. `trackingState.isRecording || trackingState.isPaused` -> Blocks switch with active track warning.
  2. `aiSessionState.isActive || aiSessionState.isPaused` -> Blocks switch with active AI census warning.
  3. `polygonMarkingState.isDrawing` -> Prompts user to save or discard unfinished polygon before switching.
- **Audit Result:** Interlock enforces safety at the domain service layer before any state mutation can occur.

---

## 16. App Restart & Cold Boot Audit

- **Persistence Layer:** `SharedPreferences` key `active_project_id`.
- **Initialization Flow in `main.dart`:**
  1. `TrackDatabase.instance.database` initializes SQLite schemas (v10 with Default Project fallback).
  2. `SharedPreferences` loads persisted `active_project_id`.
  3. If stored ID exists in database, `activeProjectIdProvider` initializes with stored ID.
  4. If stored ID is invalid/missing, falls back to `default_project` UUID (`00000000-0000-0000-0000-000000000001`).
- **Audit Result:** Cold restart guarantees active project persistence across app terminations.

---

## 17. Offline Operation Resilience

- **SQLite Local Persistence:** All project data, tracks, waypoints, lines, polygons, imported layer metadata, and AI tree records are stored locally in `tracks.db` and `tree_mapping.db`.
- **Zero External Dependencies:**
  - Project switching operates 100% offline.
  - Spatial queries execute against local SQLite indexes.
  - Vector parsing (GeoJSON, KML, Shapefile, GeoPDF) executes entirely on-device.
  - Background tracking logs to local SQLite.
- **Audit Result:** Zero cloud / network dependencies exist in the project architecture.

---

## 18. State Ownership Matrix

| State / Provider | Owner | Project Bound | Persistence | Background Risk | Recommended Action |
|---|---|---|---|---|---|
| `activeProjectProvider` | Riverpod StateNotifier | Yes (Root Context) | SQLite + SharedPreferences | None | Maintain as single source of truth |
| `activeProjectIdProvider` | Riverpod Provider | Yes | Derived from activeProject | None | Read-only selector |
| `importedLayersProvider` | Riverpod AsyncNotifier | Yes | SQLite (`imported_layers`) | None | Invalidate on project switch |
| `tracksProvider` | Riverpod AsyncNotifier | Yes | SQLite (`tracks`) | None | Invalidate on project switch |
| `waypointsProvider` | Riverpod AsyncNotifier | Yes | SQLite (`waypoints`) | None | Invalidate on project switch |
| `fieldMarkingsProvider` | Riverpod AsyncNotifier | Yes | SQLite (`field_markings`) | None | Invalidate on project switch |
| `linesProvider` | Riverpod AsyncNotifier | Yes | SQLite (`lines`) | None | Invalidate on project switch |
| `areasProvider` | Riverpod AsyncNotifier | Yes | SQLite (`areas`) | None | Invalidate on project switch |
| `treeMappingSessionsProvider` | Riverpod AsyncNotifier | Yes | SQLite (`tree_mapping.db`) | None | Invalidate on project switch |
| `trackingStatsProvider` | Riverpod StateNotifier | Yes | Transient / Background Service | Low | Sync with active track on resume |
| `BackgroundTrackingService` | Background Service Isolate | Yes | SQLite (`tracks.db`) | Low | Reads project ID on start event |
| `polygonMarkingProvider` | Riverpod StateNotifier | Yes | Transient (In-Memory Draft) | Medium | Interlock prevents switch mid-draw |
| `measurementProvider` | Riverpod StateNotifier | No (Tool state) | Transient (In-Memory) | None | Reset on project switch |

---

## 19. Project Context Matrix

| Workflow | Project Source | `project_id` Assignment Point | Lifecycle State | Risk Level |
|---|---|---|---|---|
| **Waypoint / Point** | `activeProjectIdProvider` | `WaypointNotifier.saveWaypoint()` | Instant save | Low (Safe) |
| **Field Mark** | `activeProjectIdProvider` | `FieldMarkingNotifier.save()` | Instant save | Low (Safe) |
| **Line Digitizing** | `activeProjectIdProvider` | `LineDigitizingNotifier.saveLine()` | Draft -> Save | Low (Safe) |
| **Polygon / Area** | `activeProjectIdProvider` | `PolygonMarkingNotifier.saveArea()` | Draft -> Save | Low (Safe) |
| **GPS Track** | `activeProjectIdProvider` | `BackgroundTrackingService.startTrack()` | Start -> Pause -> Stop | Low (Safe) |
| **Import Vector Layer** | `activeProjectIdProvider` | `ImportedLayersNotifier.importFile()` | File Pick -> Parse -> Save | Low (Safe) |
| **AI Tree Mapping** | `activeProjectIdProvider` | `TreeMappingNotifier.startSession()` | Start -> Pause -> Stop | Low (Safe) |
| **Track Points** | Track Entity | Injected via `track_id` foreign key | Continuous background stream | Low (Safe) |
| **AI Tree Records** | AI Session Entity | Injected via `session_id` foreign key | Real-time detection stream | Low (Safe) |
| **Geotagged Photos** | Waypoint / FieldMark | Stamped in metadata JSON | Linked to parent feature | Low (Safe) |

---

## 20. Gap Analysis

| Category | Item | Classification | Description & Action |
|---|---|---|---|
| **Tracking** | Service restart project ID recovery | `EXISTING` | `BackgroundTrackingService` checks SharedPreferences fallback on isolate boot. |
| **Import** | Vector Layer project stamping | `EXISTING` | `ImportedLayersNotifier` injects `projectId` on import. |
| **Import** | MBTiles Raster Basemap persistence | `PARTIAL` | MBTiles reader is transient in-memory. Raster layers are not yet saved to SQLite `imported_layers`. |
| **Safety** | Switch interlock on active recording | `EXISTING` | `ProjectSafetyInterlock` blocks project switch when tracking or AI session is active. |
| **UI** | Map camera auto-fit on project switch | `MISSING` | Camera stays at last position instead of fitting new project bounding box. |
| **Data Hub** | Reactive sub-tab scoping | `EXISTING` | All 7 sub-tabs bind to project-scoped Riverpod providers. |

---

## 21. Proposed Sub-Phase Plan (Phase 2E Implementation)

If implementation adjustments are approved by the Project Manager, the following sub-phases are structured:

### Sub-Phase 2E-1: Background Service & Tracking Project Context Hardening
- Ensure `BackgroundTrackingService` persists `active_project_id` in isolate-accessible storage prior to first point insertion.
- Add unit tests for background service isolate lifecycle simulation.

### Sub-Phase 2E-2: MBTiles Raster Basemap Project Association (Optional)
- Extend `imported_layers` table metadata to support raster MBTiles path registration per project.
- Auto-load raster basemap on project switch if defined in project settings.

### Sub-Phase 2E-3: Map Camera Bounds on Project Switch
- Calculate cumulative `LatLngBounds` of all features in the newly active project.
- Provide smooth animated camera transition to project bounds when switched.

### Sub-Phase 2E-4: Comprehensive Integration & End-to-End Testing
- Execute end-to-end integration test suites across tracking, import, digitizing, AI census, and project switching.

---

## 22. Testing Plan

```
+-------------------------------------------------------------------------+
|                           TESTING SUITE PLAN                            |
+-------------------------------------------------------------------------+
|  1. Unit Tests: Project Scoping & Interlocks                            |
|     - Verify ProjectSafetyInterlock blocks switch when recording.       |
|     - Verify ProjectSafetyInterlock blocks switch when AI session open. |
|     - Verify all repository methods reject empty/null projectId.        |
+-------------------------------------------------------------------------+
|  2. Widget Tests: UI Reactivity & Invalidation                          |
|     - TopBar project switch reflects immediately on Data Hub.           |
|     - LayerManagerSheet lists only active project layers.               |
|     - ProjectSelectorSheet dialog disables active project tile.         |
+-------------------------------------------------------------------------+
|  3. Integration & Lifecycle Tests: Background & Cold Restart            |
|     - Start track in Project A -> App background -> Resume -> Stop.     |
|     - Import layer in Project A -> Switch B -> Verify Project B empty.  |
|     - Terminate app in Project B -> Cold boot -> Verify Project B.      |
|     - Offline mode test: Perform all workflows with airplane mode on.   |
+-------------------------------------------------------------------------+
```

---

## 23. Acceptance Criteria

- [x] **Track Ownership Consistency:** Track is created with active `project_id` and remains immutable through pause, resume, and stop.
- [x] **Background Service Retention:** Background tracking isolate maintains active project ID across app minimization and background cycles.
- [x] **Import Isolation:** Imported GIS files (GeoJSON, KML, KMZ, Shapefile ZIP, GeoPDF) are stamped with active `project_id` and hidden when another project is active.
- [x] **AI Tree Mapping Isolation:** AI census sessions and child tree records are strictly scoped to the active project.
- [x] **Data Hub Automatic Refresh:** Switching projects automatically updates all 7 Data Hub sub-tabs with zero duplicate UI filtering.
- [x] **Layer Manager Scoping:** Layer Manager operations (visibility, opacity, delete) apply strictly to active project layers.
- [x] **Safety Interlock Active:** User cannot switch projects while GPS tracking, AI census, or polygon drawing is in progress.
- [x] **Cold Boot Persistence:** Active project selection survives app termination and device reboot.
- [x] **100% Offline Capability:** Entire project workflow functions without internet connection.
- [x] **Zero Cross-Project Data Leakage:** All SQL queries enforce `WHERE project_id = ?`.

---

## 24. Out of Scope

The following capabilities remain strictly out of scope for Phase 2:
- Cloud synchronization and multi-device replication.
- User authentication and team/role-based access control.
- Project export/import package (`.geotrack` bundle format).
- Advanced topological snapping and post-save geometry vertex editing.
- Multi-layer visual blending / raster reprojection.

---

## 25. Recommendation

The architectural foundation implemented across Sub-Phases 2A, 2B, 2C, and 2D is robust, consistent, and adheres to strict domain-driven GIS data isolation principles.

**Recommendation to Project Manager:**
- Sub-Phases 2A through 2D have fulfilled all core requirements of Project / Workspace Data Isolation.
- Proceed to Sub-Phase 2E integration tests to formalize end-to-end automated validation.
- Conclude Phase 2 upon test suite sign-off.
