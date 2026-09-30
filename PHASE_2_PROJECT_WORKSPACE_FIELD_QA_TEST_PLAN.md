# PHASE 2: PROJECT WORKSPACE FIELD QA & END-TO-END VALIDATION TEST PLAN

**Application:** GeoTrack (`avenza_style`)  
**Date:** 2026-09-29  
**Status:** READY FOR FIELD QA EXECUTION  
**Mode:** AUDIT & FIELD TEST PLAN ONLY (ZERO CODE CHANGES)  

---

## 1. Purpose

This document provides the official **Field QA & End-to-End Test Plan** for validating the **Project / Workspace Subsystem** (Sub-Phases 2A through 2E) on Android physical devices in real-world plantation and field surveying environments.

The primary objective is to verify that the **Active Project** serves as an absolute, immutable context across all operational workflows:
- Project creation, editing, switching, and fallback.
- Spatial digitizing (Waypoints, Field Marks, Lines, Polygons).
- GIS Vector & GeoPDF layer imports.
- Background GPS tracking & Track lifecycle.
- AI Tree Mapping census & record detection.
- Data Hub reactive sub-tab scoping and Layer Manager operations.
- App backgrounding, OS termination, cold boot recovery, and 100% offline field resilience.

---

## 2. Scope

### In-Scope:
- Physical device testing on Android (ARM64 / x86_64, Android 10+).
- Manual test cases PRJ-FQA-001 through PRJ-FQA-042.
- Field testing under real GPS reception, motion, screen lock, and network disconnection (Airplane Mode).
- Validation of Safety Interlocks preventing accidental mid-activity project switching.
- Defect severity classification, regression gates, and QA evidence collection.

### Out-of-Scope:
- Cloud sync / multi-device synchronization (Phase 3+).
- User authentication and team collaboration roles.
- Proprietary `.geotrack` package export/import.
- Modifying application source code or running database schema changes during this phase.

---

## 3. Current Implementation Baseline

| Sub-Phase | Component / Scope | Automated Test Suite | Status |
|---|---|---|---|
| **Phase 2A** | Database Schema Migration (`tracks.db` v10, `tree_mapping.db` v2) | `test/phase2a_database_migration_test.dart` (5/5) | **PASS** |
| **Phase 2B** | Project Repository & `activeProjectProvider` State | `test/phase2b_project_provider_test.dart` (12/12) | **PASS** |
| **Phase 2C** | Spatial Data Isolation (7 GIS entities filtered by `project_id`) | `test/phase2c_project_isolation_test.dart` (7/7) | **PASS** |
| **Phase 2D** | Project Selector, TopBar UI, Management & Safety Interlock | `test/phase2d_project_ui_test.dart` (9/9) | **PASS** |
| **Phase 2E** | Project Integration & Background/Lifecycle Hardening | `test/phase2e_project_integration_test.dart` (8/8) | **PASS** |
| **Regression** | Full Test Suite (41/41 Phase 2 Tests) & Static Analysis | `flutter analyze lib/` (0 errors) | **PASS** |
| **Packaging** | Android Debug APK Compilation | `flutter build apk --debug` (Built successfully) | **PASS** |

---

## 4. Feature Inventory

### A. Project Management
- **Create Project:** Name, description, plantation estate name, boundary/notes.
- **Edit Project:** In-place metadata updates.
- **Active Project Indicator:** Visual display in `MapTopBar` with estate badge.
- **Project Selector Sheet:** Modal bottom sheet listing projects with radio selection and creation trigger.
- **Project Management Screen:** Full-screen management with create/edit/delete triggers.
- **Persistence & Fallback:** Stored in `SharedPreferences` (`active_project_id`), fallback to `Project.defaultProjectId`.

### B. Spatial Data Entities
- **Point / Waypoint:** Standard GPS points stored in `waypoints` (`project_id`).
- **Field Mark:** Geotagged field markings with photo paths in `field_markings` (`project_id`).
- **Line Feature:** Multi-vertex path lines in `lines` (`project_id`).
- **Polygon / Area:** Parcel / block polygons in `areas` (`project_id`).
- **Imported Layer:** Vector (GeoJSON, KML, KMZ, Shapefile ZIP) & GeoPDF in `imported_layers` (`project_id`).
- **GPS Track:** Continuous tracks in `tracks` (`project_id`) and `track_points` (`track_id`).
- **AI Tree Census:** AI mapping sessions in `tree_mapping_sessions` (`project_id`) and trees in `tree_mapping_records`.

### C. Data Hub
- Unified multi-tab view filtering by `activeProjectId`:
  1. **Titik (Points):** Waypoints & Field Markings.
  2. **Garis (Lines):** Digitized lines.
  3. **Area (Polygons):** Digitized boundary blocks.
  4. **Track:** Recorded GPS tracks.
  5. **Sensus AI:** Tree mapping census sessions.
  6. **Layer Impor:** Imported GIS layers.

### D. Map View & Layer Manager
- **Map Rendering:** Renders active project features and visible imported layers.
- **Layer Manager Sheet:** Layer visibility toggle, opacity slider, attribute table, deletion.

### E. Background Tracking
- **Lifecycle:** Start -> Pause -> Resume -> Stop.
- **Foreground Service:** Persistent notification with real-time distance and duration.
- **Isolate Persistence:** Retains `currentTrackProjectId` in memory.

### F. AI Tree Mapping
- **Detection Pipeline:** Live camera inference with oil palm tree bounding boxes.
- **Session Lifecycle:** Start -> Active -> Pause -> Resume -> Finish.
- **Duplicate Prevention:** Project-scoped spatial deduplication.

### G. App Lifecycle
- Background minimization, OS memory trim, foreground resumption, cold boot.

### H. Safety Interlock
- Domain barrier preventing project switching when tracking, AI census, or polygon digitizing is active.

---

## 5. Project Context & Traceability Matrix

| Feature | Source / Provider / Repository | Project Ownership Mechanism | Lifecycle State | Field QA Test ID | Expected Result |
|---|---|---|---|---|---|
| **Project Creation** | `ProjectRepository.insertProject()` | Unique UUID Primary Key | Persistent | PRJ-FQA-001, PRJ-FQA-002 | Project stored in SQLite and selectable |
| **Project Switch** | `activeProjectProvider.selectProject()` | State update + SharedPreferences | Reactive Invalidation | PRJ-FQA-004 | UI immediately refreshes to target project |
| **Waypoint** | `WaypointNotifier` / `TrackDatabase` | Stamped with `activeProjectId` | Created & Persisted | PRJ-FQA-006, PRJ-FQA-007 | Visible only in parent project |
| **Field Mark** | `FieldMarkingNotifier` / `TrackDatabase` | Stamped with `activeProjectId` | Created & Persisted | PRJ-FQA-008, PRJ-FQA-009 | Photos and marks isolated to project |
| **Line Digitizing** | `LineDigitizingNotifier` / `TrackDatabase` | Stamped with `activeProjectId` | Draft -> Saved | PRJ-FQA-010 | Line geometry scoped to project |
| **Polygon / Area** | `PolygonMarkingNotifier` / `TrackDatabase` | Stamped with `activeProjectId` | Draft -> Saved | PRJ-FQA-011 | Area polygons scoped to project |
| **GIS Import** | `ImportedLayersNotifier` / `TrackDatabase` | Stamped with `activeProjectId` | Parsed & Saved | PRJ-FQA-012 to PRJ-FQA-016 | Imported layer isolated to project |
| **GPS Track** | `TrackingStatsNotifier` / `BackgroundTrackingService` | Stamped at `START_TRACK` in isolate | Start -> Pause -> Resume -> Stop | PRJ-FQA-017 to PRJ-FQA-021 | Track belongs to project where started |
| **AI Tree Census** | `TreeMappingNotifier` / `TreeMappingRepository` | Stamped at `startSession()` | Start -> Finish -> Sync | PRJ-FQA-024 to PRJ-FQA-029 | Sessions & tree records isolated |
| **Cold Boot** | `main.dart` / `ActiveProjectNotifier` | Loaded from `SharedPreferences` | Boot -> Rehydrate | PRJ-FQA-005, PRJ-FQA-036 | Restores last active project |
| **Offline Mode** | SQLite / Local Parsers | Pure local queries | Zero Network | PRJ-FQA-038 to PRJ-FQA-042 | All features work without network |
| **Safety Interlock** | `ProjectSafetyInterlock.check()` | Evaluates active providers | Guard condition | PRJ-FQA-022, PRJ-FQA-023, PRJ-FQA-026 | Blocks project switch with alert dialog |

---

## 6. Safety Interlock Matrix

| Active Operation | Switch Allowed? | Expected UI Behavior | Warning Dialog Content | How to Release Lock |
|---|---|---|---|---|
| **GPS Tracking: RECORDING** | **BLOCKED** | Switch disabled, Alert Dialog displayed | *"Perekaman GPS Track sedang berjalan. Hentikan atau simpan track terlebih dahulu."* | Tap **Stop Track** or save current track |
| **GPS Tracking: PAUSED** | **BLOCKED** | Switch disabled, Alert Dialog displayed | *"Perekaman GPS Track sedang berjalan. Hentikan atau simpan track terlebih dahulu."* | Tap **Stop Track** or finalize recording |
| **Polygon Digitizing: DRAWING** | **BLOCKED** | Switch disabled, Alert Dialog displayed | *"Sesi digitasi atau pengukuran geometri sedang aktif di peta."* | Tap **Simpan** or **Batal** on polygon toolbar |
| **Geodesic Measurement: ACTIVE** | **BLOCKED** | Switch disabled, Alert Dialog displayed | *"Sesi digitasi atau pengukuran geometri sedang aktif di peta."* | Tap **Reset** / **Tutup** on measurement tool |
| **AI Tree Census: ACTIVE** | **BLOCKED** | Switch disabled, Alert Dialog displayed | *"Sesi sensus dan deteksi AI pohon kelapa sawit sedang aktif. Selesaikan sesi terlebih dahulu."* | Tap **Selesai** or **Simpan Sensus** |
| **AI Tree Census: PAUSED** | **BLOCKED** | Switch disabled, Alert Dialog displayed | *"Sesi sensus dan deteksi AI pohon kelapa sawit sedang aktif. Selesaikan sesi terlebih dahulu."* | Tap **Selesai** or **Batal** |
| **AI Tree Census: STARTING** | **BLOCKED** | Switch disabled, Alert Dialog displayed | *"Sesi sensus dan deteksi AI pohon kelapa sawit sedang aktif."* | Wait for camera init or cancel |
| **All Idle / No Active Jobs** | **ALLOWED** | Project switches immediately | None (Smooth transition) | N/A |

---

## 7. Field QA Test Cases

### Category 1: Project Management (PRJ-FQA-001 to 005)

#### PRJ-FQA-001: Create Project A
- **Objective:** Verify user can create a new project with metadata.
- **Preconditions:** GeoTrack installed and opened.
- **Test Data:** Name: `Proyek Sei Putih`, Description: `Survei Tanaman Ulang Blok A`.
- **Steps:**
  1. Open TopBar Project Selector -> Tap `+ Proyek Baru`.
  2. Input Name & Description.
  3. Tap `Simpan`.
- **Expected Result:** Project created, set as Active Project, displayed on TopBar.
- **Evidence Required:** Screenshot of TopBar with `Proyek Sei Putih`.
- **Severity if Failed:** Critical.

#### PRJ-FQA-002: Create Project B
- **Objective:** Verify creating a second project.
- **Preconditions:** Project A exists.
- **Test Data:** Name: `Proyek Dolok Ilir`, Description: `Survei Infrastruktur Blok C`.
- **Steps:**
  1. Open Project Selector -> Tap `+ Proyek Baru`.
  2. Input Name & Description -> Tap `Simpan`.
- **Expected Result:** Project B created and set as active. Project A remains in project list.
- **Evidence Required:** Screenshot of Project Selector showing both projects.
- **Severity if Failed:** Critical.

#### PRJ-FQA-003: Edit Project Metadata
- **Objective:** Verify editing project name and description.
- **Preconditions:** Project A exists.
- **Test Data:** Updated Name: `Proyek Sei Putih Replanting 2026`.
- **Steps:**
  1. Open `Pengaturan` -> `Manajemen Proyek`.
  2. Tap Edit icon on Project A -> Update Name -> Tap `Simpan`.
- **Expected Result:** Metadata updated in SQLite, reflected in UI without affecting data.
- **Evidence Required:** Screenshot of updated project card.
- **Severity if Failed:** Medium.

#### PRJ-FQA-004: Project Switching (A -> B -> A)
- **Objective:** Verify seamless switching between projects.
- **Preconditions:** Project A and Project B exist.
- **Steps:**
  1. Select Project A -> Verify TopBar shows Project A.
  2. Select Project B -> Verify TopBar shows Project B.
  3. Select Project A again -> Verify TopBar returns to Project A.
- **Expected Result:** Active project switches cleanly with zero lag or errors.
- **Evidence Required:** Screenshot after each switch.
- **Severity if Failed:** Critical.

#### PRJ-FQA-005: Persist Active Project After App Restart
- **Objective:** Verify active project persistence across application cold restarts.
- **Preconditions:** Project B is currently active.
- **Steps:**
  1. Ensure Project B is active.
  2. Close app from Android Recent Apps (force kill).
  3. Re-open GeoTrack.
- **Expected Result:** App opens directly with Project B active.
- **Evidence Required:** Screenshot of Map screen immediately after cold boot.
- **Severity if Failed:** High.

---

### Category 2: Spatial Data Isolation (PRJ-FQA-006 to 011)

#### PRJ-FQA-006: Create Waypoint in Project A
- **Objective:** Create a waypoint in Project A.
- **Preconditions:** Project A is active.
- **Steps:**
  1. Tap Quick Mark / Add Waypoint -> Name: `WP-Alpha-01`.
  2. Tap `Simpan`.
- **Expected Result:** Waypoint appears on map and Data Hub > Titik.
- **Evidence Required:** Screenshot of Data Hub Titik tab in Project A.
- **Severity if Failed:** High.

#### PRJ-FQA-007: Create Waypoint in Project B
- **Objective:** Create a waypoint in Project B.
- **Preconditions:** Project B is active.
- **Steps:**
  1. Switch to Project B.
  2. Create Waypoint -> Name: `WP-Beta-01` -> Tap `Simpan`.
- **Expected Result:** Waypoint appears on map and Data Hub in Project B.
- **Evidence Required:** Screenshot of Data Hub Titik tab in Project B.
- **Severity if Failed:** High.

#### PRJ-FQA-008: Verify Project A Cannot See Project B Waypoints
- **Objective:** Verify cross-project isolation from Project A perspective.
- **Preconditions:** `WP-Alpha-01` (Project A) and `WP-Beta-01` (Project B) created.
- **Steps:**
  1. Switch to Project A.
  2. Open Map and Data Hub > Titik.
- **Expected Result:** `WP-Alpha-01` is visible; `WP-Beta-01` is strictly absent.
- **Evidence Required:** Screenshot of Data Hub Titik tab in Project A.
- **Severity if Failed:** Critical.

#### PRJ-FQA-009: Verify Project B Cannot See Project A Waypoints
- **Objective:** Verify cross-project isolation from Project B perspective.
- **Steps:**
  1. Switch to Project B.
  2. Open Map and Data Hub > Titik.
- **Expected Result:** `WP-Beta-01` is visible; `WP-Alpha-01` is strictly absent.
- **Evidence Required:** Screenshot of Data Hub Titik tab in Project B.
- **Severity if Failed:** Critical.

#### PRJ-FQA-010: Verify Line Feature Isolation
- **Objective:** Verify digitized lines are strictly isolated.
- **Steps:**
  1. In Project A, draw line `Saluran-Alpha` -> Save.
  2. In Project B, draw line `Jalan-Beta` -> Save.
  3. Switch between A and B and inspect Data Hub > Garis and Map.
- **Expected Result:** Each project only displays its own line feature.
- **Evidence Required:** Screenshots of Data Hub > Garis in Project A and B.
- **Severity if Failed:** Critical.

#### PRJ-FQA-011: Verify Polygon / Area Feature Isolation
- **Objective:** Verify digitized area polygons are strictly isolated.
- **Steps:**
  1. In Project A, draw polygon `Blok-A1` -> Save.
  2. In Project B, draw polygon `Blok-B1` -> Save.
  3. Switch between A and B and inspect Data Hub > Area and Map.
- **Expected Result:** Each project only displays its own area polygon.
- **Evidence Required:** Screenshots of Data Hub > Area in Project A and B.
- **Severity if Failed:** Critical.

---

### Category 3: GIS Layer Import Isolation (PRJ-FQA-012 to 016)

#### PRJ-FQA-012: Import GeoJSON into Project A
- **Objective:** Verify GeoJSON vector import is scoped to Project A.
- **Steps:**
  1. In Project A, tap `+ Impor Layer` -> Select `.geojson` file.
  2. Complete import.
- **Expected Result:** Layer renders on map and lists in Data Hub > Layer Impor.
- **Evidence Required:** Screenshot of Layer Manager in Project A.
- **Severity if Failed:** High.

#### PRJ-FQA-013: Import KML/KMZ into Project A
- **Objective:** Verify KML/KMZ import is scoped to Project A.
- **Steps:**
  1. In Project A, tap `+ Impor Layer` -> Select `.kml` or `.kmz` file.
- **Expected Result:** Layer renders on map and lists in Layer Manager.
- **Evidence Required:** Screenshot of Layer Manager in Project A.
- **Severity if Failed:** High.

#### PRJ-FQA-014: Import Shapefile ZIP into Project A
- **Objective:** Verify Shapefile (ZIP) import is scoped to Project A.
- **Steps:**
  1. In Project A, tap `+ Impor Layer` -> Select `.zip` Shapefile bundle.
- **Expected Result:** Layer parsed and displayed in Project A.
- **Evidence Required:** Screenshot of Layer Manager.
- **Severity if Failed:** High.

#### PRJ-FQA-015: Import GeoPDF into Project A
- **Objective:** Verify GeoPDF raster layer import is scoped to Project A.
- **Steps:**
  1. In Project A, tap `+ Impor Layer` -> Select `.pdf` GeoPDF document.
- **Expected Result:** GeoPDF georeferenced page rendered on map in Project A.
- **Evidence Required:** Screenshot of Map showing GeoPDF overlay.
- **Severity if Failed:** High.

#### PRJ-FQA-016: Switch Project and Verify Layer Isolation
- **Objective:** Verify imported layers from Project A do not leak into Project B.
- **Steps:**
  1. With layers imported in Project A, switch to Project B.
  2. Open Layer Manager and Data Hub > Layer Impor in Project B.
  3. Switch back to Project A.
- **Expected Result:** Project B shows 0 layers from Project A. Switching back to Project A fully restores all layers.
- **Evidence Required:** Side-by-side screenshots of Layer Manager in Project B vs Project A.
- **Severity if Failed:** Critical.

---

### Category 4: GPS Tracking & Background Service (PRJ-FQA-017 to 023)

#### PRJ-FQA-017: Start Track in Project A
- **Objective:** Start GPS tracking in Project A.
- **Steps:**
  1. In Project A, tap `Mulai Track` -> Name: `Track-SeiPutih-01`.
- **Expected Result:** Tracking panel expands, status displays RECORDING, points accumulate.
- **Evidence Required:** Screenshot of active tracking panel.
- **Severity if Failed:** High.

#### PRJ-FQA-018: Pause and Resume Track
- **Objective:** Verify pause/resume preserves track metrics and project ownership.
- **Steps:**
  1. Tap `Jeda` -> Walk 20 meters (distance should freeze).
  2. Tap `Lanjut` -> Walk 30 meters (distance increments).
- **Expected Result:** Track statistics update correctly without resetting.
- **Evidence Required:** Screenshot of resumed tracking HUD.
- **Severity if Failed:** High.

#### PRJ-FQA-019: Background Tracking Under Screen Lock
- **Objective:** Verify background GPS logging while screen is off.
- **Steps:**
  1. Start Track in Project A -> Lock phone screen.
  2. Walk 100 meters physically in plantation / open field (approx. 2 minutes).
  3. Unlock phone.
- **Expected Result:** Persistent notification was visible on lock screen. Track distance increased by ~100m.
- **Evidence Required:** Screenshot of lock screen notification and map trail on unlock.
- **Severity if Failed:** Critical.

#### PRJ-FQA-020: Foreground Resumption
- **Objective:** Verify UI syncs with background isolate stats on app return.
- **Steps:**
  1. Minimize app while tracking -> Open another app (e.g. Camera).
  2. Re-open GeoTrack from app drawer.
- **Expected Result:** Tracking panel immediately reflects latest distance, time, and track points.
- **Evidence Required:** Screenshot of restored tracking screen.
- **Severity if Failed:** High.

#### PRJ-FQA-021: Stop Track and Verify Ownership
- **Objective:** Verify finalized track is saved strictly to Project A.
- **Steps:**
  1. Tap `Selesai` -> Confirm track save.
  2. Open Data Hub > Track in Project A.
  3. Switch to Project B -> Open Data Hub > Track.
- **Expected Result:** Track is visible in Project A and completely absent in Project B.
- **Evidence Required:** Screenshots of Data Hub > Track in Project A and Project B.
- **Severity if Failed:** Critical.

#### PRJ-FQA-022: Attempt Project Switch While Tracking RUNNING
- **Objective:** Verify Safety Interlock blocks project switch during active recording.
- **Steps:**
  1. Start tracking -> Tap Project Selector on TopBar -> Tap Project B.
- **Expected Result:** Switch blocked. Dialog alert: *"Perekaman GPS Track sedang berjalan. Hentikan atau simpan track terlebih dahulu."*
- **Evidence Required:** Screenshot of safety alert dialog.
- **Severity if Failed:** Critical.

#### PRJ-FQA-023: Attempt Project Switch While Tracking PAUSED
- **Objective:** Verify Safety Interlock blocks project switch while tracking is paused.
- **Steps:**
  1. Pause tracking -> Tap Project Selector -> Tap Project B.
- **Expected Result:** Switch blocked with alert dialog.
- **Evidence Required:** Screenshot of safety alert dialog.
- **Severity if Failed:** Critical.

---

### Category 5: AI Tree Mapping (PRJ-FQA-024 to 029)

#### PRJ-FQA-024: Start AI Tree Census in Project A
- **Objective:** Start AI tree detection session in Project A.
- **Steps:**
  1. In Project A, navigate to AI Tree Mapping -> Tap `Mulai Sensus`.
- **Expected Result:** Camera feed opens with HUD, session ID generated with `project_id = A`.
- **Evidence Required:** Screenshot of live AI camera screen.
- **Severity if Failed:** High.

#### PRJ-FQA-025: Verify AI Tree Detection & Counting
- **Objective:** Verify live palm tree detection and tree count accumulation.
- **Steps:**
  1. Point camera at palm trees -> Observe bounding box and count increment.
- **Expected Result:** Detected trees registered in session stats.
- **Evidence Required:** Screenshot of detected tree bounding box and counter.
- **Severity if Failed:** High.

#### PRJ-FQA-026: Attempt Project Switch While AI Active
- **Objective:** Verify Safety Interlock blocks project switch during active AI census.
- **Steps:**
  1. While AI session is active, attempt to switch project.
- **Expected Result:** Switch blocked with alert dialog: *"Sesi sensus dan deteksi AI pohon kelapa sawit sedang aktif."*
- **Evidence Required:** Screenshot of safety alert dialog.
- **Severity if Failed:** Critical.

#### PRJ-FQA-027: Complete AI Session in Project A
- **Objective:** Complete and save AI session.
- **Steps:**
  1. Tap `Selesai Sensus` -> Confirm.
- **Expected Result:** Session saved to SQLite; appears in Data Hub > Sensus AI in Project A.
- **Evidence Required:** Screenshot of Data Hub > Sensus AI in Project A.
- **Severity if Failed:** High.

#### PRJ-FQA-028: Create AI Session in Project B
- **Objective:** Create AI session in Project B.
- **Steps:**
  1. Switch to Project B -> Start and finish AI session.
- **Expected Result:** Session saved with `project_id = B`.
- **Evidence Required:** Screenshot of Data Hub > Sensus AI in Project B.
- **Severity if Failed:** High.

#### PRJ-FQA-029: Verify AI History Isolation
- **Objective:** Verify AI census history is isolated per project.
- **Steps:**
  1. Compare Data Hub > Sensus AI between Project A and Project B.
- **Expected Result:** Sessions from Project A do not appear in Project B.
- **Evidence Required:** Side-by-side screenshots of Data Hub > Sensus AI in Project A and B.
- **Severity if Failed:** Critical.

---

### Category 6: Data Hub & Layer Manager Refresh (PRJ-FQA-030 to 033)

#### PRJ-FQA-030: Data Hub Dynamic Refresh on Project Switch
- **Objective:** Verify all 6 Data Hub tabs refresh immediately when project changes.
- **Steps:**
  1. Open Data Hub in Project A (verify non-empty lists).
  2. Switch to empty Project C -> Open Data Hub.
- **Expected Result:** All sub-tabs immediately display empty state without caching lag.
- **Evidence Required:** Screenshots of Data Hub tabs in Project C.
- **Severity if Failed:** High.

#### PRJ-FQA-031: Layer Manager Dynamic Refresh
- **Objective:** Verify Layer Manager sheet updates on project switch.
- **Steps:**
  1. Open Layer Manager in Project A -> Switch to Project B -> Open Layer Manager.
- **Expected Result:** Layer list updates to match Project B.
- **Evidence Required:** Screenshots of Layer Manager in Project A and B.
- **Severity if Failed:** High.

#### PRJ-FQA-032: Map View Dynamic Refresh
- **Objective:** Verify Map view clears and re-renders vector layers on project switch.
- **Steps:**
  1. View Map in Project A -> Switch to Project B -> Return to Map.
- **Expected Result:** Project A markers/polygons/layers removed; Project B features rendered.
- **Evidence Required:** Screenshots of Map view in Project A and B.
- **Severity if Failed:** High.

#### PRJ-FQA-033: Verify No Stale Data Leakage
- **Objective:** Ensure memory cache does not retain stale project features.
- **Steps:**
  1. Cycle switch: A -> B -> C -> A.
- **Expected Result:** Data counts match SQLite database exactly on each cycle.
- **Evidence Required:** Test log record.
- **Severity if Failed:** Critical.

---

### Category 7: App Lifecycle & Recovery (PRJ-FQA-034 to 037)

#### PRJ-FQA-034: Background to Foreground Transition
- **Objective:** Verify state integrity when app is minimized and restored.
- **Steps:**
  1. Set Project B as active -> Minimize app for 1 minute -> Re-open.
- **Expected Result:** Project B remains active; map and data state intact.
- **Evidence Required:** Screenshot upon foregrounding.
- **Severity if Failed:** Medium.

#### PRJ-FQA-035: App Close and Reopen
- **Objective:** Verify state after swipe-closing app from recent tasks.
- **Steps:**
  1. Set Project B as active -> Swipe close app -> Tap app icon to launch.
- **Expected Result:** App boots with Project B active.
- **Evidence Required:** Screenshot of TopBar.
- **Severity if Failed:** High.

#### PRJ-FQA-036: Device Cold Boot with Active Project
- **Objective:** Verify active project persistence after device reboot.
- **Steps:**
  1. Set Project B as active -> Restart Android device -> Launch GeoTrack.
- **Expected Result:** Project B restored as active project.
- **Evidence Required:** Screenshot of TopBar after device reboot.
- **Severity if Failed:** High.

#### PRJ-FQA-037: Invalid Persisted Project ID Fallback
- **Objective:** Verify fallback mechanism when stored project UUID does not exist.
- **Steps:**
  1. Delete Project C via management screen while another project is active.
- **Expected Result:** Active project remains valid or falls back safely to Default Project without crashing.
- **Evidence Required:** App log / screen capture.
- **Severity if Failed:** Critical.

---

### Category 8: Offline Field Workflows (PRJ-FQA-038 to 042)

#### PRJ-FQA-038: Project Creation in Airplane Mode
- **Objective:** Verify project creation works 100% offline.
- **Preconditions:** Android Airplane Mode ENABLED (Wi-Fi OFF, Mobile Data OFF).
- **Steps:**
  1. Enable Airplane Mode.
  2. Create Project `Offline-Project-01` -> Tap `Simpan`.
- **Expected Result:** Project created and activated without network errors.
- **Evidence Required:** Screenshot with Airplane Mode icon visible in status bar.
- **Severity if Failed:** Critical.

#### PRJ-FQA-039: Spatial Digitizing Offline
- **Objective:** Verify Point, Line, and Polygon digitizing offline.
- **Preconditions:** Airplane Mode ENABLED.
- **Steps:**
  1. Add Waypoint, draw Line, and draw Area Polygon.
- **Expected Result:** All features saved to SQLite and rendered on offline basemap.
- **Evidence Required:** Screenshot of Map and Data Hub in Airplane Mode.
- **Severity if Failed:** Critical.

#### PRJ-FQA-040: GIS Layer Import Offline
- **Objective:** Verify importing local GeoJSON/KML/Shapefile while offline.
- **Preconditions:** Airplane Mode ENABLED, sample files stored in device storage.
- **Steps:**
  1. Import local `.geojson` file.
- **Expected Result:** File parsed and rendered offline.
- **Evidence Required:** Screenshot of imported layer in Airplane Mode.
- **Severity if Failed:** High.

#### PRJ-FQA-041: Background GPS Tracking Offline
- **Objective:** Verify GPS tracking without network assistance.
- **Preconditions:** Airplane Mode ENABLED, Device GPS ON.
- **Steps:**
  1. Start Track -> Walk 100 meters -> Stop Track -> Save.
- **Expected Result:** GPS track recorded with valid coordinates and distance.
- **Evidence Required:** Screenshot of recorded track detail in Airplane Mode.
- **Severity if Failed:** Critical.

#### PRJ-FQA-042: AI Tree Census Offline
- **Objective:** Verify on-device AI inference without cloud API calls.
- **Preconditions:** Airplane Mode ENABLED.
- **Steps:**
  1. Start AI Tree Mapping session -> Detect trees -> Finish session.
- **Expected Result:** TFLite model runs locally on device CPU/NPU; detections saved to SQLite.
- **Evidence Required:** Screenshot of completed offline AI census session.
- **Severity if Failed:** Critical.

---

## 8. Offline Field Test Sequence

```
+-----------------------------------------------------------------------------+
|                     OFFLINE FIELD VALIDATION SEQUENCE                       |
+-----------------------------------------------------------------------------+
| 1. PREPARATION (Online / Office):                                           |
|    - Install latest GeoTrack APK (build\app\outputs\flutter-apk\app-debug). |
|    - Pre-load sample vector files (GeoJSON, KML, Shapefile) in Downloads.  |
|    - Pre-load offline MBTiles raster basemap.                               |
+-----------------------------------------------------------------------------+
| 2. DISCONNECT NETWORK:                                                      |
|    - Turn ON Airplane Mode (Disable Wi-Fi, 4G/5G, Bluetooth).               |
|    - Ensure Android Location (GNSS) remains ON.                             |
+-----------------------------------------------------------------------------+
| 3. FIELD SURVEY EXECUTION (In Plantation / Outdoor field):                  |
|    - Create Project "Kebun Percobaan Blok A".                               |
|    - Import "blok_a_parcels.geojson" from device storage.                   |
|    - Walk boundary and record GPS Track "Track Batas Utara".                |
|    - Take 3 Field Markings with geotagged camera photos.                    |
|    - Run AI Tree Mapping census along row 1 to row 5.                       |
|    - Digitize 1 inspection canal line and 1 harvested parcel polygon.       |
+-----------------------------------------------------------------------------+
| 4. VERIFICATION & SWITCH:                                                   |
|    - Switch to "Kebun Percobaan Blok B" -> Verify Blok A data is hidden.    |
|    - Switch back to "Kebun Percobaan Blok A" -> Verify all data restored.   |
|    - Terminate app -> Reopen -> Verify persistence.                         |
+-----------------------------------------------------------------------------+
```

---

## 9. Background Tracking Field Procedure

```
+-----------------------------------------------------------------------------+
|                   BACKGROUND TRACKING PHYSICAL TEST FLOW                    |
+-----------------------------------------------------------------------------+
| STEP 1: Select Project "Proyek Tracking Lapangan".                          |
| STEP 2: Tap "Mulai Track" -> Name: "Track-Bg-Test-01".                      |
| STEP 3: Verify Tracking HUD starts at 0.0m.                                 |
| STEP 4: Press Power button to lock screen.                                  |
| STEP 5: Walk physically along plantation path for 5 minutes (> 250m).       |
| STEP 6: Check lock screen: Verify persistent notification distance updates. |
| STEP 7: Unlock phone: Verify map trail matches physical walking path.      |
| STEP 8: Tap "Jeda" -> Wait 1 minute -> Tap "Lanjut".                        |
| STEP 9: Walk additional 100m -> Tap "Selesai" -> Save.                      |
| STEP 10: Switch to another project -> Verify Track is NOT visible.          |
+-----------------------------------------------------------------------------+
```

---

## 10. Evidence Requirements

| Test Scenario Group | Evidence Required | Format | Mandatory / Optional |
|---|---|---|---|
| **Project Creation & Switch** | Screenshot of TopBar & Selector Sheet | PNG / JPG Image | **Mandatory** |
| **Spatial Data Isolation** | Side-by-side screenshots of Data Hub in Project A vs B | PNG / JPG Image | **Mandatory** |
| **GIS Import Isolation** | Layer Manager screenshots in Project A vs B | PNG / JPG Image | **Mandatory** |
| **Background Tracking** | Lock screen notification + final map track trail | PNG / JPG Image | **Mandatory** |
| **Safety Interlock** | Alert dialog screenshot when switch is attempted | PNG / JPG Image | **Mandatory** |
| **Offline Operation** | Status bar showing Airplane Mode with active feature | PNG / JPG Image | **Mandatory** |
| **Cold Boot Persistence** | TopBar screenshot immediately upon launch | PNG / JPG Image | **Mandatory** |
| **Full Workflow Video** | Screen recording of tracking & AI census | MP4 Video (max 2 min) | Optional |

---

## 11. Defect Severity Classification

| Severity Level | Definition | Field Example | Action Required |
|---|---|---|---|
| **CRITICAL** | Data corruption, cross-project data leak, app crash, or failure to save field survey data. | Waypoint saved in Project A appears in Project B; Track data lost on stop. | Block release immediately; fix before proceeding. |
| **HIGH** | Major functional defect with no immediate workaround. | Project switch permitted while tracking is active; background service killed without point logging. | Must be fixed before Phase 2 sign-off. |
| **MEDIUM** | Functional defect with a viable manual workaround. | UI list requires manual pull-to-refresh to show newly imported layer. | Target for patch in current or next sprint. |
| **LOW** | Minor cosmetic, alignment, or wording imperfection. | Slight badge padding offset or minor typo in dialog message. | Log in backlog for polish. |

---

## 12. Field QA Entry & Exit Criteria

### Entry Criteria:
- [x] All Phase 2 automated test suites passing (41/41 tests).
- [x] `flutter analyze lib/` reports 0 errors.
- [x] Debug APK built successfully (`app-debug.apk`).
- [x] Physical Android test devices prepared with GNSS sensor and test sample files.

### Exit Criteria:
- [ ] 100% of test cases PRJ-FQA-001 through PRJ-FQA-042 executed on physical device.
- [ ] 0 CRITICAL or HIGH severity defects open.
- [ ] Zero cross-project data leakage observed across all 7 GIS entities.
- [ ] Background tracking verified over a minimum 500-meter physical walk.
- [ ] Full offline operation validated under Airplane Mode.
- [ ] Sign-off signed by Project Manager and Lead QA Engineer.

---

## 13. Regression Gate

Before Phase 2 can be formally declared **CLOSED / PASS**:
1. **Automated Gate:** Full regression test suite (`flutter test`) must pass 100%.
2. **Analysis Gate:** `flutter analyze lib/` must have 0 errors.
3. **Build Gate:** Release and debug APK builds must compile cleanly.
4. **Field QA Gate:** All 42 manual field test cases must pass on physical device with mandatory evidence captured.

---

## 14. Known Limitations & Scope Boundaries

1. **Map Camera Auto-fit:** Map camera maintains center/zoom on project switch; auto-bounding box framing is slated for Phase 3.
2. **MBTiles Raster Registration:** MBTiles reader is session-based and does not yet persist to `imported_layers` SQLite table.
3. **Single Device Storage:** All projects and features reside on local SQLite; multi-device sync is out of scope for Phase 2.

---

## 15. Final QA Checklist

```
+-----------------------------------------------------------------------------+
|                      PHASE 2 FIELD QA SIGN-OFF CHECKLIST                    |
+-----------------------------------------------------------------------------+
| [ ] PRJ-FQA-001 to 005: Project Creation, Edit, Switch, Persistence  [   ]  |
| [ ] PRJ-FQA-006 to 011: Point, Line, Area Spatial Isolation          [   ]  |
| [ ] PRJ-FQA-012 to 016: GIS Import Isolation (GeoJSON, KML, Shp, PDF)[   ]  |
| [ ] PRJ-FQA-017 to 023: Background GPS Tracking & Safety Interlock   [   ]  |
| [ ] PRJ-FQA-024 to 029: AI Tree Mapping Census & History Isolation   [   ]  |
| [ ] PRJ-FQA-030 to 033: Data Hub & Layer Manager Dynamic Refresh     [   ]  |
| [ ] PRJ-FQA-034 to 037: App Lifecycle, Cold Boot, Fallback Recovery  [   ]  |
| [ ] PRJ-FQA-038 to 042: 100% Offline Field Workflow in Airplane Mode [   ]  |
+-----------------------------------------------------------------------------+
| QA Tester Name: _______________________   Date: ____________________       |
| PM Approval:    _______________________   Signature: _______________        |
+-----------------------------------------------------------------------------+
```
