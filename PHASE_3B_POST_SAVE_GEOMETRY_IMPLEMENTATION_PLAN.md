# PHASE 3B — POST-SAVE GEOMETRY & VERTEX EDITING IMPLEMENTATION PLAN

**Application:** GeoTrack (`avenza_style`)  
**Status:** **PLANNING & AUDIT ONLY — PENDING PM APPROVAL**  
**Database Schema Version:** `v10` (Zero Migration Required)  
**Target Sub-Phase:** Phase 3B (Advanced GIS — Post-Save Geometry Editing)  
**Date:** September 29, 2026  

---

## 1. Executive Summary

Phase 3B expands the GeoTrack GIS engine to support **Post-Save Geometry & Vertex Editing** for previously saved native GIS features (`LineFeature` and `PolygonFeature`). 

### Core Objectives:
1. Enable selection and inspection of saved lines and polygons from the map canvas and Data Hub.
2. Provide an in-place interactive Vertex Editor on the map with:
   - Vertex handle dragging with finger occlusion prevention and haptic feedback.
   - Midpoint handle tapping for inserting new vertices.
   - Vertex deletion with minimum point protection ($\ge 2$ for Line, $\ge 3$ for Polygon).
   - In-session multi-level Undo & Redo.
3. Enforce real-time topological validation (self-intersection prevention for polygons via `PolygonValidator`).
4. Commit changes in a single SQLite `UPDATE` transaction with automatic geodesic metric recalculation (`lengthMeters`, `areaSquareMeters`, `perimeterMeters`).
5. Maintain strict Active Project isolation and lock project switching via `ProjectSafetyInterlock` while an edit session is active.
6. **Zero database schema migration** (Schema remains `v10`).

---

## 2. Existing Line Architecture Audit

### 2.1 Model & Persistence
- **Model:** [`LineFeature`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/models/line_feature.dart)
  - Coordinates stored in `points` (`List<LatLng>`), serialized to SQLite table `lines` in column `points_json` as JSON array `[[lon, lat], [lon, lat], ...]`.
  - Properties: `id` (int?), `projectId` (String), `name` (String), `category` (String), `description` (String?), `lengthMeters` (double), `colorValue` (int), `strokeWidth` (double), `createdAt` (DateTime), `updatedAt` (DateTime?).
  - Metric computation: `GisCalculator.calculatePolylineDistance(points).totalDistance`.
- **Database Table:** `lines` in [`TrackDatabase`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/data/track_database.dart#L717-L775).
  - Existing CRUD methods: `insertLine`, `updateLine`, `deleteLine`, `deleteLineScoped`, `getLinesByProject`, `getLineById`.
- **State & Provider:** [`LinesNotifier`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/providers/gis_providers.dart#L50-L87) (`linesProvider`).
  - Scoped to `activeProjectIdProvider`. Already provides `updateLine(LineFeature line)`.

### 2.2 Map Rendering & Selection Gaps
- **Rendering:** [`map_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L590-L604) renders polylines inside `linesAsync.when(...)` via `PolylineLayer`.
- **Audit Findings & Gaps:**
  - `PolylineLayer` does not provide native tap event handlers.
  - `map_screen.dart` `onTap` does not perform line hit-testing.
  - Data Hub (`data_hub_screen.dart`) only provides line deletion, lacking an "Edit Geometri" entry point.

---

## 3. Existing Polygon / Area Architecture Audit

### 3.1 Model & Persistence
- **Model:** [`PolygonFeature`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/models/polygon_feature.dart)
  - Coordinates stored in `points` (`List<LatLng>`), serialized to SQLite table `areas` in column `points_json`.
  - Properties: `id` (int?), `projectId` (String), `name` (String), `category` (String), `description` (String?), `areaSquareMeters` (double), `perimeterMeters` (double), `fillColorValue` (int), `strokeColorValue` (int), `strokeWidth` (double), `createdAt` (DateTime), `updatedAt` (DateTime?).
  - Metric computation: `GisCalculator.calculatePolygonAreaAndPerimeter(points)`.
- **Database Table:** `areas` in [`TrackDatabase`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/data/track_database.dart#L780-L835).
  - Existing CRUD methods: `insertArea`, `updateArea`, `deleteArea`, `deleteAreaScoped`, `getAreasByProject`, `getAreaById`.
- **State & Provider:** [`AreasNotifier`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/providers/gis_providers.dart#L96-L138) (`areasProvider`).
  - Scoped to `activeProjectIdProvider`. Already provides `updateArea(PolygonFeature area)`.

### 3.2 Pre-Save Digitization vs. Post-Save Reusability
- [`PolygonMarkingNotifier`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/providers/polygon_marking_provider.dart) & [`PolygonMarkingState`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/models/polygon_marking_state.dart) contain pre-save vertex manipulation logic:
  - `startDraggingCheckpoint`, `updateDraggingCheckpoint`, `finishDraggingCheckpoint`.
  - Geodesic recalculation and validation.
- **Reusability Matrix:**
  | Capability | Pre-Save Engine (`PolygonMarking`) | Post-Save Engine (`GeometryEditor`) | Reusability Approach |
  | :--- | :--- | :--- | :--- |
  | Target Features | Unsaved polygon drafts | Saved `LineFeature` & `PolygonFeature` | Dedicated `GeometryEditorNotifier` |
  | Vertex Drag | Yes (CPs except START) | Yes (All vertices in Line/Polygon) | Reuse gesture & coordinate conversion |
  | Add Vertex | Append only at end | Midpoint insertion at any segment | New Midpoint calculation |
  | Delete Vertex | Undo last point only | Delete selected vertex handle | New delete with min-point check |
  | Undo / Redo | Pop history stack | Bidirectional Undo/Redo stacks | Session-scoped Snapshot Stack |
  | Validation | `PolygonValidator.validatePolygon` | `PolygonValidator` + Line min points | 100% Reused |
  | Save | Insert dialog (`SavePolygonDialog`) | Single `UPDATE` DB transaction | Reuses `updateLine` / `updateArea` |

---

## 4. Coordinate Conversion Audit & Drift Prevention

### 4.1 flutter_map Architecture
- **Version:** `^7.0.2`
- **Controller:** [`MapController`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L71)
- **Viewport RenderBox Context:** `_mapKey.currentContext?.findRenderObject() as RenderBox?`

### 4.2 Mathematical Conversion Pipelines
1. **Screen Pixel to Geographic Coordinate (Drag & Hit-test):**
   $$\text{Global Position} \xrightarrow{\text{renderBox.globalToLocal}} \text{Local Offset} \xrightarrow{\text{camera.screenOffsetToLatLng}} \text{LatLng}(\text{lat}, \text{lon})$$
2. **Geographic Coordinate to Screen Pixel (Handle Placement):**
   $$\text{LatLng}(\text{lat}, \text{lon}) \xrightarrow{\text{camera.latLngToScreenOffset}} \text{Local Offset} \xrightarrow{\text{renderBox.localToGlobal}} \text{Global Screen Position}$$

### 4.3 Coordinate Drift Mitigation
- All calculations occur strictly in WGS84 double-precision degrees (`EPSG:4326`).
- No intermediate projection distortion or rounding during active drag sessions.
- Geometry metrics are recomputed geodesically via [`GisCalculator`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/services/gis_calculator.dart) only upon state update.

---

## 5. Map Feature Selection & Hit-Testing Design

### 5.1 Hit-Testing Algorithms
1. **Polygon Hit-Testing:**
   - Evaluated via Ray Casting algorithm (`_isPointInPolygon`) checking whether the tapped point falls inside the closed polygon boundary ring.
2. **Line Hit-Testing:**
   - Evaluated by calculating the minimum perpendicular distance from tap coordinate $P$ to each line segment $S_i = (A_i, B_i)$.
   - Converted to screen pixel distance via `camera.latLngToScreenOffset`:
     $$\text{dist}_{px} \le 24\text{ px (touch target tolerance)}$$

### 5.2 Selection Flow
```
User Taps Map
     │
     ├── 1. Check if Point Feature (Marker Layer) -> Show WaypointDetailSheet / QuickMark
     ├── 2. Check if Line Feature (Polyline Hit-test) -> Show FeatureInspectorSheet (Line)
     ├── 3. Check if Polygon Feature (Polygon Hit-test) -> Show FeatureInspectorSheet (Polygon)
     └── 4. Check if Imported Layer Feature -> Show _showFeatureDetailSheet
```

---

## 6. Post-Save Editing State Machine

```
                                 [IDLE]
                                   │
               Select Line/Polygon from Map or Data Hub
                                   ▼
                          [FEATURE_SELECTED]
                                   │
                            Tap "Edit Geometri"
                                   │
        ┌──────────────────────────▼──────────────────────────┐
        │                                                     │
        │               [GEOMETRY_EDITING_ACTIVE]             │
        │                                                     │
        │  • Drag Vertex ───► [DRAGGING_VERTEX] ───► [ACTIVE] │
        │  • Tap Midpoint ──► [ADD_VERTEX]      ───► [ACTIVE] │
        │  • Delete Handle ─► [DELETE_VERTEX]   ───► [ACTIVE] │
        │  • Undo / Redo  ──► [RESTORE_STATE]   ───► [ACTIVE] │
        │                                                     │
        └──────────────────────────┬──────────────────────────┘
                                   │
                 ┌─────────────────┴─────────────────┐
                 │                                   │
            Tap "Batal"                         Tap "Simpan"
                 │                                   │
                 ▼                                   ▼
        [CANCEL_CONFIRM]                     [VALIDATING_TOPOLOGY]
                 │                                   │
         Discard Working Copy                        ├── Valid: Execute DB UPDATE
                 │                                   └── Invalid: Block & Show Alert
                 ▼                                   ▼
               [IDLE]                              [IDLE]
```

### State Fields in `GeometryEditorState`:
- `isActive`: bool
- `featureId`: int?
- `featureType`: `GisFeatureType` (line | polygon)
- `projectId`: String
- `featureName`: String
- `originalPoints`: `List<LatLng>`
- `workingPoints`: `List<LatLng>`
- `selectedVertexIndex`: int?
- `draggingVertexIndex`: int?
- `undoStack`: `List<List<LatLng>>`
- `redoStack`: `List<List<LatLng>>`
- `validationError`: String?
- `isDirty`: bool (`workingPoints != originalPoints`)

---

## 7. Undo & Redo Architecture

- **Session-Scoped Snapshots:**
  - Before applying any mutation (`moveVertex`, `insertVertexAt`, `deleteVertexAt`), the current `workingPoints` snapshot is pushed onto `undoStack`.
  - `redoStack` is cleared on new user actions.
- **Undo Operation:**
  - If `undoStack` is not empty:
    - Push current `workingPoints` to `redoStack`.
    - Pop latest snapshot from `undoStack` $\rightarrow$ set as `workingPoints`.
    - Recompute metrics and revalidate topology.
- **Redo Operation:**
  - If `redoStack` is not empty:
    - Push current `workingPoints` to `undoStack`.
    - Pop latest snapshot from `redoStack` $\rightarrow$ set as `workingPoints`.
    - Recompute metrics and revalidate topology.
- **Zero Database Versioning:** Stacks are kept entirely in memory and discarded upon session completion (Save/Cancel).

---

## 8. Add Vertex (Midpoint Insertion) Architecture

1. **Midpoint Generation:**
   - For every segment $(P_i, P_{i+1})$:
     $$M_i = \text{LatLng}\left(\frac{P_i.\text{lat} + P_{i+1}.\text{lat}}{2}, \frac{P_i.\text{lon} + P_{i+1}.\text{lon}}{2}\right)$$
   - Line: $i \in [0, N-2]$ ($N-1$ midpoints).
   - Polygon: $i \in [0, N-1]$ with closing segment $(P_{N-1}, P_0)$ ($N$ midpoints).
2. **Visual Presentation:**
   - Rendered as translucent teal/amber circular plus markers (`+`) at $M_i$.
3. **Interaction:**
   - Tapping or dragging $M_i$:
     1. Pushes current snapshot to `undoStack`.
     2. Inserts $M_i$ into `workingPoints` at index $i+1$.
     3. Sets `draggingVertexIndex = i + 1` so the user can immediately position the new vertex in a continuous gesture.

---

## 9. Delete Vertex Architecture

1. **Constraint Check:**
   - **Line Minimum:** 2 vertices.
   - **Polygon Minimum:** 3 vertices.
2. **Execution Flow:**
   - When user taps a vertex handle $\rightarrow$ selection highlight + Delete icon appears.
   - If `workingPoints.length <= minRequired`:
     - Deletion blocked.
     - Toast / Warning: `"Garis membutuhkan minimal 2 titik"` / `"Polygon membutuhkan minimal 3 titik"`.
   - If `workingPoints.length > minRequired`:
     - Push snapshot to `undoStack`.
     - Remove vertex at index.
     - Reset `selectedVertexIndex = null`.
     - Recompute metrics and validate topology.

---

## 10. Polygon Topology Validation

- Uses existing [`PolygonValidator.validatePolygon`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/services/polygon_validator.dart#L11-L37).
- Real-time feedback during editing:
  - **Valid Topology:** Boundary renders in active theme color (Teal/Amber), "Simpan" button enabled.
  - **Self-Intersecting / Invalid Topology:**
    - Boundary and fill turn warning red (`#EF4444`).
    - Banner displays: `"Polygon tidak valid karena garis saling berpotongan"`.
    - "Simpan" button is disabled.

---

## 11. Gesture Conflict & Map Lock

- In [`map_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L367-L369):
  ```dart
  interactionOptions: InteractionOptions(
    flags: (polygonMarking.isDragging || geometryEditor.isDragging)
        ? InteractiveFlag.none
        : InteractiveFlag.all,
  ),
  ```
- While dragging a vertex handle:
  - Map pan, pinch-to-zoom, and rotation are completely locked.
  - Finger movement only updates vertex geographic coordinates.
- Map interactions are restored immediately upon finger release (`onLongPressEnd` / `onPanEnd`).

---

## 12. Project Isolation & Safety Interlock

### 12.1 Project Isolation
- Features can only be loaded into the editor if `feature.projectId == activeProjectId`.
- In `data_hub_screen.dart` and `map_screen.dart`, queries are filtered by `activeProjectIdProvider`.
- Database updates use scoped `updateLine` / `updateArea` ensuring `projectId` remains unmodified.

### 12.2 Project Safety Interlock Integration
Extend [`ProjectSafetyInterlock.check(ref)`](file:///d:/Project_Apps/avenza_style/lib/features/projects/domain/services/project_safety_interlock.dart#L28-L62):
```dart
// 4. Check Post-Save Geometry Editor Session
final geometryEditor = ref.read(geometryEditorProvider);
if (geometryEditor.isActive) {
  return const SafetyInterlockResult(
    isBlocked: true,
    activityTitle: 'Edit Geometri Sedang Aktif',
    reason: 'Sesi pengeditan geometri garis/poligon sedang berlangsung di peta. Simpan atau batalkan perubahan sebelum berpindah proyek.',
  );
}
```
Project switching is strictly **BLOCKED** while an editing session is active.

---

## 13. Concurrency & Stale State Mitigation

- **Verification on Save:**
  1. Confirm `featureId` still exists in SQLite database via `getLineById` or `getAreaById`.
  2. Confirm `feature.projectId == activeProjectId`.
  3. Recompute `lengthMeters` (Line) or `areaSquareMeters` & `perimeterMeters` (Polygon) from final `workingPoints`.
  4. Update `updated_at = DateTime.now()`.
  5. Refresh Riverpod providers (`linesProvider` / `areasProvider`).

---

## 14. Database Impact

- **ZERO SCHEMA MIGRATION**: Database remains at schema version **`v10`**.
- Uses existing columns in `lines` and `areas`:
  - `points_json`
  - `length_meters`
  - `area_square_meters`
  - `perimeter_meters`
  - `updated_at`
- **NO** new tables, **NO** column alterations, **NO** database version bump.

---

## 15. Feature Type Matrix

| Feature Type | Selectable | Vertex Drag | Midpoint Add | Vertex Delete | Undo / Redo | Topology Validation | Save Method |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Line** (`LineFeature`) | Yes | Yes (All vertices) | Yes ($N-1$ segments) | Yes ($\ge 2$ pts) | Yes | Length $\ge 0$ | `updateLine` |
| **Polygon** (`PolygonFeature`) | Yes | Yes (All vertices) | Yes ($N$ segments) | Yes ($\ge 3$ pts) | Yes | `PolygonValidator` | `updateArea` |

---

## 16. UX Architecture & Physical Field Considerations

### 16.1 Editing UI Layout
1. **Top HUD (Floating Banner):**
   - Feature Name & Category.
   - Live Metric Display (Length for Line, Area in ha/m² for Polygon).
   - Validation Error pill (if self-intersecting).
2. **Map Canvas Overlay:**
   - High-contrast vertex handles (White border, 48px touch target).
   - Draggable active handle: Enlarged (64px), cyan glow aura, coordinate offset tooltip above thumb.
   - Midpoint insertion handles (`+`).
3. **Bottom Floating Toolbar:**
   - `[BATAL]` (Cancel with unsaved changes dialog if dirty).
   - `[UNDO]` (Disabled when `undoStack.isEmpty`).
   - `[REDO]` (Disabled when `redoStack.isEmpty`).
   - `[HAPUS TITIK]` (Visible when a vertex is selected).
   - `[SIMPAN]` (Save button with loading indicator, disabled when invalid).

### 16.2 Field QA & Ergonomics
- Minimum touch target: 48x48 dp.
- Vertex label/tooltip rendered with 24 dp vertical offset to prevent finger occlusion during drag.
- Haptic feedback on drag start (`HapticFeedback.mediumImpact()`), midpoint spawn, and vertex deletion.

---

## 17. Testing Strategy

### 17.1 Unit Tests (`test/phase3b_geometry_editor_test.dart`)
1. `GeometryEditorNotifier` initialization from `LineFeature` and `PolygonFeature`.
2. Vertex drag updates `workingPoints` and recomputes live distance/area.
3. Midpoint vertex insertion creates correct index and geometry sequence.
4. Vertex deletion removes correct point and preserves minimum point constraints ($\ge 2$ line, $\ge 3$ polygon).
5. Multi-step Undo and Redo restores state sequences accurately.
6. Polygon self-intersection triggers validation error and blocks saving.
7. Cancel discards changes and resets editor to idle.
8. Save executes `updateLine` / `updateArea` with recalculated metrics and updated timestamp.
9. Active Project isolation prevents editing features belonging to other projects.
10. `ProjectSafetyInterlock` blocks project switching while `geometryEditor.isActive == true`.

### 17.2 Regression Tests
- Verify all Phase 2 tests (`phase2a`, `phase2b`, `phase2c`, `phase2d`, `phase2e`).
- Verify Phase 3A unified point test suite (`phase3a_unified_point_test.dart`).

---

## 18. Acceptance Criteria

1. Saved `LineFeature` and `PolygonFeature` can be tapped on the map to open the Feature Inspector.
2. Saved `LineFeature` and `PolygonFeature` in Data Hub have an "Edit Geometri" action.
3. Tapping "Edit Geometri" activates the Geometry Editor mode on the map canvas.
4. All vertices display interactive drag handles with $\ge 48\text{ dp}$ hit targets.
5. Dragging a vertex updates its position in real time with haptic feedback.
6. Midpoint handles allow inserting new vertices along any segment.
7. Vertices can be deleted with safeguards preventing fewer than 2 points for lines or 3 points for polygons.
8. Undo and Redo buttons function correctly throughout the editing session.
9. Polygons with self-intersecting boundaries show visual warnings and disable saving.
10. Cancelling an edit session restores original geometry with 0 database changes.
11. Saving writes the updated geometry to SQLite via a single `UPDATE` query.
12. Metric calculations (`lengthMeters`, `areaSquareMeters`, `perimeterMeters`) update automatically.
13. `projectId` and `id` remain immutable throughout the edit session.
14. Project switching is strictly blocked while editing geometry.
15. Map panning and vertex dragging do not experience gesture conflicts.
16. Zero database schema migrations (Schema v10 unchanged).
17. Full regression suite (Phase 2 & Phase 3A) passes with 0 failures.
18. `flutter analyze lib/` returns 0 errors and 0 warnings.
19. APK debug build succeeds.

---

## 19. Files Likely Affected / Created in Phase 3B

| File Path | Action | Description |
| :--- | :---: | :--- |
| `lib/features/gis/domain/models/geometry_editor_state.dart` | **NEW** | Editor state model (working points, stacks, handles). |
| `lib/features/gis/domain/providers/geometry_editor_provider.dart` | **NEW** | StateNotifier managing editing lifecycle, undo/redo, save. |
| `lib/features/gis/presentation/widgets/geometry_editor_toolbar.dart` | **NEW** | Floating top HUD and bottom toolbar with Undo/Redo/Save. |
| `lib/features/gis/presentation/widgets/feature_inspector_sheet.dart` | **NEW** | Unified bottom inspector sheet for Line & Polygon features. |
| `lib/features/map/presentation/screens/map_screen.dart` | **MODIFY** | Add hit-testing on tap, render editor handles layer & gesture lock. |
| `lib/features/data_hub/presentation/screens/data_hub_screen.dart` | **MODIFY** | Add "Edit Geometri" button in Line and Area tabs. |
| `lib/features/projects/domain/services/project_safety_interlock.dart` | **MODIFY** | Add `geometryEditor.isActive` check to block project switching. |
| `test/phase3b_geometry_editor_test.dart` | **NEW** | Automated test suite for Phase 3B validation. |

---

## 20. Risk Analysis & Mitigation

| Risk | Likelihood | Impact | Mitigation Strategy |
| :--- | :---: | :---: | :--- |
| **Gesture conflict between map pan & vertex drag** | High | High | Explicitly lock map gestures via `InteractiveFlag.none` when `isDragging == true`. |
| **Finger occlusion obscuring vertex position** | Medium | Medium | Render coordinate tooltip/callout 24dp above touch center. |
| **Accidental vertex deletion** | Low | Medium | Require vertex selection before showing delete button + Undo stack recovery. |
| **Coordinate drift during multiple edits** | Low | High | Compute all operations in WGS84 double precision degrees without intermediate projection conversion. |
| **Cross-project contamination** | Low | High | Enforce `activeProjectId` check in repository and interlock against project switching. |

---

## 21. Implementation Order

1. **Step 3B-1:** Create `GeometryEditorState` & `GeometryEditorNotifier` with Undo/Redo and midpoint logic.
2. **Step 3B-2:** Create `FeatureInspectorSheet` for native Line and Polygon features.
3. **Step 3B-3:** Implement Line & Polygon map hit-testing and wire to `FeatureInspectorSheet`.
4. **Step 3B-4:** Implement Editor Overlay in `map_screen.dart` (vertex handles, midpoints, drag gestures, gesture lock).
5. **Step 3B-5:** Implement `GeometryEditorToolbar` with top HUD and bottom action controls.
6. **Step 3B-6:** Integrate "Edit Geometri" action into Data Hub.
7. **Step 3B-7:** Update `ProjectSafetyInterlock` to block project switching during editing.
8. **Step 3B-8:** Create comprehensive automated test suite (`test/phase3b_geometry_editor_test.dart`).
9. **Step 3B-9:** Run full regression suite, `flutter analyze`, and APK build.

---

## 22. Rollback Strategy

If critical issues or regressions occur during Phase 3B:
1. Revert newly added widget overlays in `map_screen.dart`.
2. Existing models (`LineFeature`, `PolygonFeature`), SQLite tables, and Phase 3A adapters remain completely intact since no schema migrations were introduced.
3. `GeometryEditorNotifier` is decoupled and can be safely disabled without impacting existing viewing or creation workflows.
