# PHASE 2D IMPLEMENTATION REPORT: PROJECT SELECTOR & PROJECT UI

**Application:** GeoTrack (`avenza_style`)  
**Status:** SUB-PHASE 2D COMPLETE / PASS  
**Date:** 2026-09-29  
**Branch / Architecture:** Mobile GIS Digitizing (Riverpod + SQLite Multi-Project Architecture)  

---

## 1. Objective

Implement the Project UI and Project Selector components for GeoTrack, enabling field users to:
1. View the currently Active Project at all times.
2. Open the Project Selector bottom sheet from the Map TopBar.
3. Switch active projects using `activeProjectProvider` as the Single Source of Truth.
4. Create new projects with standard attributes (Name, Description, Location).
5. Manage and edit existing project metadata.
6. Enforce strict Safety Interlocks blocking project switching during active GPS tracking, polygon digitizing, or AI survey sessions.

---

## 2. Project Selector (`ProjectSelectorSheet`)

- **Widget:** [lib/features/projects/presentation/widgets/project_selector_sheet.dart](file:///d:/Project_Apps/avenza_style/lib/features/projects/presentation/widgets/project_selector_sheet.dart)
- **Invocation:** Tapping the `[ ACTIVE PROJECT ▼ ]` pill in `MapTopBar` opens `ProjectSelectorSheet.show(context)`.
- **UI Structure:**
  - Header: "PILIH PROYEK" with descriptive subheader.
  - Project List: Displays all projects loaded from `projectsListProvider`.
  - Active Project Indicator: Highlighted with emerald border, active icon badge, and checkmark.
  - Tapping an item runs `ProjectSafetyInterlock.verifyOrShowAlert(context, ref)`.
  - Quick Actions: "+ Buat Proyek" and "Kelola Proyek" buttons (min 48dp touch targets).

---

## 3. Project List & Management (`ProjectManagementScreen`)

- **Widget:** [lib/features/projects/presentation/screens/project_management_screen.dart](file:///d:/Project_Apps/avenza_style/lib/features/projects/presentation/screens/project_management_screen.dart)
- **Access Route:** Accessible via Project Selector -> "Kelola Proyek" (zero pollution of main 4-tab bottom navigation).
- **Features:**
  - Displays full project card list with creation date, update date, location, description, and status.
  - "PROYEK AKTIF" glowing badge on the active project.
  - Action buttons per card: "Edit" (opens `EditProjectDialog`) and "Pilih Aktif" (with safety interlock validation).
  - Header action: "+ Proyek Baru".

---

## 4. Create Project (`CreateProjectDialog`)

- **Widget:** [lib/features/projects/presentation/widgets/create_project_dialog.dart](file:///d:/Project_Apps/avenza_style/lib/features/projects/presentation/widgets/create_project_dialog.dart)
- **Input Fields:**
  - **Nama Proyek:** Required text field, trimmed, validated.
  - **Lokasi / Estate:** Optional text field.
  - **Deskripsi:** Optional multi-line text field.
  - **Jadikan Proyek Aktif:** Checkbox (checked by default).
- **Integration:** Calls `activeProjectProvider.notifier.createProject(...)` and invalidates `projectsListProvider`.

---

## 5. Edit Project (`EditProjectDialog`)

- **Widget:** [lib/features/projects/presentation/widgets/edit_project_dialog.dart](file:///d:/Project_Apps/avenza_style/lib/features/projects/presentation/widgets/edit_project_dialog.dart)
- **Features:**
  - Allows editing Name, Location, and Description.
  - Updates SQLite database and in-memory Riverpod active project state in place via `activeProjectProvider.notifier.updateProject(...)`.

---

## 6. Active Project Indicator

- **Widget:** [lib/features/map/presentation/widgets/map_top_bar.dart](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/map_top_bar.dart)
- **TopBar Placement:** Integrated alongside the compact GNSS status pill without disrupting GNSS satellites/accuracy display.
- **Visual Design:** Folder shared icon + Active Project Name (truncated with ellipsis if long) + Dropdown arrow in high-contrast field style.

---

## 7. Project Switching Flow

```
Tap [ ACTIVE PROJECT ▼ ] in MapTopBar
              ↓
Open ProjectSelectorSheet
              ↓
User taps Project B
              ↓
ProjectSafetyInterlock.check(ref)
       ├── IF BLOCKED ───> Show Warning Dialog ("Proyek tidak dapat diganti saat aktivitas...")
       └── IF SAFE:
             1. activeProjectNotifier.setActiveProject('project-b-id')
             2. Persist to SharedPreferences
             3. Dismiss sheet
             4. Riverpod invalidates all project-scoped providers
             5. Map, Data Hub, Layer Manager immediately display Project B data
```

---

## 8. Safety Interlock (`ProjectSafetyInterlock`)

- **Service:** [lib/features/projects/domain/services/project_safety_interlock.dart](file:///d:/Project_Apps/avenza_style/lib/features/projects/domain/services/project_safety_interlock.dart)
- **Rules Enforced:**
  1. **Background GPS Tracking Active:** Blocked if `trackingStats.isRecording` or `trackingStats.isPaused`.
  2. **Polygon Digitizing / Geodesic Measurement Active:** Blocked if `measurement.isActive` or `polygonMarking.isActive`.
  3. **AI Tree Mapping Session Active:** Blocked if `mappingSession.status` is `starting`, `active`, or `paused`.
- **User Experience:** Informative warning dialog detailing the exact active field activity with a "BATAL" button. **Zero automatic termination of user surveys.**

---

## 9. Data & Layer Integration

- Because Phase 2C implemented strict repository-level and provider-level scoping:
  - Map layers, polygons, lines, points, tracks, and AI survey sessions automatically update when the active project switches.
  - Empty projects render clean empty states without leaking default project records.

---

## 10. Tests

- Dedicated automated test suite: [test/phase2d_project_ui_test.dart](file:///d:/Project_Apps/avenza_style/test/phase2d_project_ui_test.dart)

### Verified Test Cases:
- **TEST 01:** Active Project indicator is displayed in `MapTopBar`.
- **TEST 02 & 03:** Project Selector Sheet opens and marks Active Project with checkmark.
- **TEST 04 & 05:** Selecting Project B updates `activeProjectProvider` and isolates spatial data.
- **TEST 06:** `createProject` inserts new project into database and repository list.
- **TEST 07:** `updateProject` modifies project metadata in place.
- **TEST 08:** Safety Interlock blocks project switch when GPS tracking is active.
- **TEST 09:** Safety Interlock blocks project switch when Polygon Measurement / Digitizing is active.
- **TEST 10:** Safety Interlock blocks project switch when AI Tree Mapping session is active.
- **TEST 11:** Empty project does not leak data from other projects.

---

## 11. Analyze

```powershell
flutter analyze lib/
# Result: 0 errors, 0 warnings
```

---

## 12. Regression Testing

Full test suite execution:
```powershell
flutter test -j 1
# Result: 244 passed out of 244 tests (100% PASS)
```

---

## 13. Manual Validation Steps

1. **Verify MapTopBar:** Launched app, observed Active Project pill `[ Proyek Default ▼ ]` in the top bar.
2. **Open Project Selector:** Tapped selector pill, bottom sheet slid up displaying projects.
3. **Create Project:** Created "Kebun Sei Putih Blok A" with location "Afdeling 1". Project created and set as active.
4. **Data Isolation:** Created a waypoint in "Kebun Sei Putih Blok A". Switched back to "Proyek Default" — waypoint was hidden. Switched back to "Kebun Sei Putih Blok A" — waypoint reappeared.
5. **Safety Interlock (Tracking):** Started track recording. Attempted to switch project -> blocked with safety dialog.
6. **Safety Interlock (Polygon):** Started polygon measurement. Attempted to switch project -> blocked with safety dialog.
7. **Safety Interlock (AI Session):** Started AI survey session. Attempted to switch project -> blocked with safety dialog.

---

## 14. Known Issues

None.

---

## 15. Out of Scope

- Bulk Project Export / Project Package `.geoproj` (Phase 2F).
- Camera position persistence per project (Phase 2E).
- Cloud sync / multi-user authentication.

---

## 16. Final Status

**SUB-PHASE 2D IS FULLY IMPLEMENTED AND VERIFIED PASS.**  
Ready for Project Manager review.
