# PHASE 26 — PROJECT TEMPLATE & DOMAIN MODE SELECTOR AUDIT

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** Phase 26 — Project Template & Domain Mode Selector  
**Mode:** Read-Only Architectural Audit  
**Master Architecture Reference:** [DIGIMAPPER_FEATURE_EXTENSION_ARCHITECTURE.md](file:///d:/Project_Apps/digi_mapper/DIGIMAPPER_FEATURE_EXTENSION_ARCHITECTURE.md)  
**Production Baseline:** DigiMapper v1.0.0+1 (FROZEN)  
**Evaluation Date:** October 2, 2026  
**Status:** AUDIT COMPLETE — READY FOR IMPLEMENTATION  

---

## 1. Executive Summary

Phase 26 establishes the user-facing **Project Template & Domain Mode Selector** during the project creation and configuration workflow. This capability enables surveyors and field engineers to choose between **General GIS Mode** (standard domain-agnostic spatial survey) and **Plantation Mode** (with dedicated crop selection: *Oil Palm* or *Rubber*), dynamically configuring workspace capabilities, hierarchy panels, and infrastructure preset catalogs.

### Key Audit Findings:
1. **Foundation Ready in Domain Model:** `ProjectConfiguration`, `ProjectDomain`, `PlantationCropType`, and `ProjectCapabilities` are already cleanly implemented in `lib/features/projects/domain/models/project_configuration.dart`.
2. **Zero Schema Modification Required:** Project configuration serializes to structured JSON stored within the existing SQLite column `projects.metadata_json` in `tracks.db` Schema V12. No database migration is required.
3. **Clean Capability Gating:** `projectCapabilitiesProvider` in `lib/features/plantation/domain/providers/plantation_providers.dart` is already reactive and dynamically derives capabilities from `activeProjectProvider`.
4. **Isolated UI Integration:** The project creation dialog (`CreateProjectDialog`) and project edit dialog (`EditProjectDialog`) can be extended with segmented domain cards and crop radio selectors without altering Core GIS or navigation foundations.

**Final Verdict:** **A. READY FOR IMPLEMENTATION**

---

## 2. Current Project Architecture

DigiMapper organizes spatial data, tracks, markers, layers, and plantation entities under a project-isolated architecture:

```
[Project Entity (SQLite `projects` table)]
  ├── id: String (UUID/Hex Timestamp)
  ├── name: String
  ├── description: String?
  ├── locationDescription: String?
  ├── status: ProjectStatus (active / archived)
  ├── createdAt / updatedAt: DateTime
  └── metadataJson: String? <── Holds serialized ProjectConfiguration
```

### Configuration Parsing & Fallback:
- `ProjectConfiguration.fromJsonString(project.metadataJson)` deserializes configuration safely.
- If `metadataJson` is `null`, empty, or malformed, it gracefully returns `ProjectConfiguration.general()`, ensuring 100% backward compatibility for legacy projects.

---

## 3. Project Creation Flow

### Current Flow:
```
[User taps "+ Create Project"]
             │
             v
[CreateProjectDialog]
 - Text Field: Project Name (Required)
 - Text Field: Location Description (Optional)
 - Text Field: Description (Optional)
 - Checkbox: "Set as active project"
             │
             v
[Save] ───> `ActiveProjectNotifier.createProject()` (metadataJson: null)
```

### Proposed Phase 26 UX Flow:
```
[User taps "+ Create Project"]
             │
             v
[CreateProjectDialog — Enhanced]
 ├── Step 1: Project Identity (Name, Location, Description)
 ├── Step 2: Domain Selection Cards
 │     ├── [ General GIS ] (Standard boundary, line, point surveying)
 │     └── [ Plantation  ] (Hierarchical estate, block, infrastructure mapping)
 │
 ├── Step 3: Crop Type Selection (Visible ONLY if Plantation selected)
 │     ├── (●) Kelapa Sawit (Oil Palm)
 │     └── (○) Karet (Rubber)
 │
 └── Step 4: Checkbox "Jadikan Proyek Aktif Sekarang"
             │
             v
[Save] ───> `ActiveProjectNotifier.createProject(metadataJson: config.toJsonString())`
             │
             v
[Invalidate `projectsListProvider` & `activeProjectProvider`]
             │
             v
[Workspace automatically configures tools according to `ProjectCapabilities`]
```

---

## 4. Project Configuration Model

The existing domain model `ProjectConfiguration` cleanly encapsulates domain settings:

```dart
class ProjectConfiguration {
  final ProjectDomain domain;          // general | plantation
  final PlantationCropType? cropType;  // oilPalm | rubber | tea | cocoa | other
  final Map<String, dynamic> config;   // arbitrary extensible key-values
}
```

- **General GIS Serialization:** `{"domain": "general"}`
- **Plantation Oil Palm Serialization:** `{"domain": "plantation", "crop_type": "oilPalm"}`
- **Plantation Rubber Serialization:** `{"domain": "plantation", "crop_type": "rubber"}`

---

## 5. General GIS Mode Behavior

When a project is created with `ProjectDomain.general`:
- `ProjectCapabilities.general()` activates:
  - `enablePlantationHierarchy = false` &rarr; Plantation management menu and drawer tabs are completely hidden.
  - `enableInfrastructurePresets = false` &rarr; Standard GIS line and point categories are displayed instead of estate road/drain presets.
  - `enableTreeCensus = false` &rarr; AI Palm tree counting HUD is hidden.
  - `enableSnapping = true` &rarr; Core spatial snapping remains 100% functional.

---

## 6. Plantation Mode Behavior

When a project is created with `ProjectDomain.plantation`:
- `ProjectCapabilities.plantation(cropType: selectedCrop)` activates:
  - `enablePlantationHierarchy = true` &rarr; Estate &rarr; Afdeling &rarr; Block hierarchy navigator active in DataHub and Map bottom sheets.
  - `enableInfrastructurePresets = true` &rarr; Standardized plantation infrastructure presets (Jalan Utama, Jalan Koleksi, Jembatan, Gorong-gorong, Parit Primer, Parit Sekunder, TPB) available in category dropdowns.
  - `enableTreeCensus = true` &rarr; AI Tree detection session screen accessible.
  - `enableSnapping = true` &rarr; Snapping active for precision block boundary alignment.

---

## 7. Crop Selection Audit

Crop selection is relevant specifically when `ProjectDomain.plantation` is selected:
- **Oil Palm (`oilPalm`):** Standard oil palm presets, SPH targets (~136–143 trees/Ha), and TPB harvesting collection points.
- **Rubber (`rubber`):** Standard rubber presets, latex collection points, and specific ditch configurations.

*UX Rule:* The crop selector widget is rendered conditionally only when `_selectedDomain == ProjectDomain.plantation`.

---

## 8. Capability Gating Across Subsystems

The application currently gates features reactively through `projectCapabilitiesProvider`:

| UI / Feature Component | Watched Capability | General GIS Mode | Plantation Mode |
|:---|:---|:---:|:---:|
| **Plantation Tab in DataHub** | `caps.enablePlantationHierarchy` | **HIDDEN** | **VISIBLE** |
| **Block Polygon Linkage Dialog**| `caps.enablePlantationHierarchy` | **HIDDEN** | **VISIBLE** |
| **Infrastructure Category Presets**| `caps.enableInfrastructurePresets`| **HIDDEN** | **VISIBLE** |
| **AI Tree Mapping Action** | `caps.enableTreeCensus` | **HIDDEN** | **VISIBLE** |
| **Core Spatial Snapping** | `caps.enableSnapping` | **VISIBLE** | **VISIBLE** |
| **Vector Import / Export** | Universal Core GIS | **VISIBLE** | **VISIBLE** |
| **Background GPS Tracking** | Universal Core GIS | **VISIBLE** | **VISIBLE** |

---

## 9. UI / UX Design & Entry Point

The selector will be embedded directly into `CreateProjectDialog` and `EditProjectDialog`:

### Visual Component Hierarchy:
1. **Header & Title:** Clean dark theme dialog with emerald accent (`#10B981`).
2. **Name & Details Form Fields:** Standard text input controllers with validator.
3. **Domain Selection Cards (Segmented Grid):**
   - **General GIS Card:** Icon `Icons.map_outlined`, Label: *General GIS*, Subtitle: *Survei pemetaan umum & digitasi batas*.
   - **Plantation Card:** Icon `Icons.nature_outlined`, Label: *Perkebunan*, Subtitle: *Hierarki Estate, Afdeling, Blok & Aset*.
4. **Conditional Crop Dropdown / Radio Tiles:**
   - Appears below domain selector with smooth expansion.
   - Segmented buttons for *Kelapa Sawit* and *Karet*.
5. **Active Project Toggle:** Standard checkbox.

---

## 10. Input Validation Rules

- **Project Name:** Required (Must not be empty or whitespace only).
- **Domain Selection:** Required (Defaults to `ProjectDomain.general`).
- **Crop Selection:** Required ONLY if `domain == ProjectDomain.plantation` (Defaults to `PlantationCropType.oilPalm`).
- **Description / Location:** Optional.

---

## 11. Edit Project Configuration Policy

- **Editing Project Metadata:** Users can edit project name, description, and location in `EditProjectDialog`.
- **Domain Modification Rule:**
  - Editing allows switching between General and Plantation, or changing crop types.
  - Existing database records (e.g. previously created Estates or Blocks) are never destroyed upon switching to General; they simply become hidden from view. If switched back to Plantation, existing hierarchy records immediately reappear with 100% integrity.

---

## 12. Project Switching & Isolation Safety

- Switching between a General GIS project and a Plantation project operates cleanly through `activeProjectProvider.notifier.setActiveProject(projectId)`.
- `activeProjectIdProvider` triggers immediate invalidation of `projectConfigurationProvider` and `projectCapabilitiesProvider`.
- All DAOs and UI views update synchronously with zero cross-project leakage.

---

## 13. Legacy Project & Backward Compatibility

- Existing projects created in Phase 1 through Phase 24 have `metadata_json = NULL` or arbitrary legacy strings.
- `ProjectConfiguration.fromJsonString(null)` defaults to `ProjectDomain.general`.
- Legacy projects open safely with standard General GIS capabilities.

---

## 14. Database Impact Assessment

```
================================================================================
DATABASE MIGRATION VERDICT: NO MIGRATION REQUIRED (0 DDL CHANGES)
================================================================================
```
- The `metadata_json` column in SQLite table `projects` was provisioned in Schema V10 and hardened in Schema V12.
- `ProjectRepository.insertProject()` and `updateProject()` already persist `project.metadataJson`.

---

## 15. State Management & Provider Graph

```
                        [activeProjectProvider]
                                  │
                                  v
                    [projectConfigurationProvider]
                                  │
                                  v
                    [projectCapabilitiesProvider]
                                  │
           ┌──────────────────────┼──────────────────────┐
           v                      v                      v
[DataHubScreen]          [MapScreen Layers]     [GeometryEditorToolbar]
```

- Zero new global state providers needed; the existing provider pipeline is fully verified.

---

## 16. Navigation & Routing

- Upon saving a new project in `CreateProjectDialog`:
  1. Project is inserted into SQLite.
  2. If `setAsActive == true`, `activeProjectProvider` is updated.
  3. `projectsListProvider` is invalidated.
  4. Dialog closes &rarr; Map screen or Project screen immediately reflects active project context.

---

## 17. Offline-First Assurance

- Project template selection and serialization are executed entirely in-memory and persisted to local SQLite.
- Zero network latency, zero remote calls, 100% autonomous offline execution in Airplane Mode.

---

## 18. Error Handling & Edge Cases

| Edge Case | Handling Strategy |
|:---|:---|
| **Empty Project Name** | Form validator blocks submission with inline error message. |
| **Corrupted `metadata_json`** | `ProjectConfiguration.fromJsonString()` catches parse error & returns General configuration. |
| **Rapid Double Tap on Save** | `_isSaving` state boolean disables submit button immediately. |
| **Dialog Dismissal / Cancel** | Discards working form state; active project remains unchanged. |

---

## 19. Future Domain Extensibility

The `ProjectDomain` enum and `ProjectConfiguration` mapping allow future domains (e.g., `forestry`, `mining`, `agriculture`) to be added effortlessly by registering new enum values without restructuring existing project persistence tables.

---

## 20. Data Model Boundaries

- `ProjectConfiguration`: Project workspace configuration (Stored in `projects.metadata_json`).
- `Plantation Entities` (`Estate`, `Afdeling`, `Block`): Domain business entities (Stored in `estates`, `afdelings`, `blocks` tables).
- `GisFeature`: Universal spatial geometry entity (Stored in `gis_features` / `areas` tables).
- *Strict boundary observed with zero model leakage.*

---

## 21. Protected Core Modules

The implementation of Phase 26 will touch ONLY presentation widgets in `lib/features/projects/presentation/`. The following core files remain untouched:
- `lib/features/gis/domain/models/gis_feature.dart`
- `lib/features/gis/domain/services/spatial_snap_engine.dart`
- `lib/features/tracking/data/track_database.dart`
- `lib/features/map/presentation/screens/map_screen.dart`

---

## 22. Test Strategy

Following approval, Phase 26 will introduce a dedicated test suite `test/phase26_project_template_selector_test.dart`:
1. `ProjectConfiguration` JSON serialization & deserialization.
2. `ProjectCapabilities` derivation for General vs. Plantation (Oil Palm & Rubber).
3. Legacy `null` and malformed `metadata_json` fallback.
4. Active project switching capability reactivity.
5. Create project persistence with domain configuration in repository.

---

## 23. Physical QA Plan

| Test ID | Scenario | Expected Result |
|:---|:---|:---|
| **QA-01** | Create General GIS Project | General domain saved; Plantation tabs hidden. |
| **QA-02** | Create Plantation Oil Palm Project | Plantation domain saved with `oilPalm`; hierarchy active. |
| **QA-03** | Create Plantation Rubber Project | Plantation domain saved with `rubber`; hierarchy active. |
| **QA-04** | Existing Legacy Project Compatibility | Legacy project opens cleanly in General GIS mode. |
| **QA-05** | App Restart Persistence | Restarting app preserves configured project domain. |
| **QA-06** | Project Switching | Switching between General and Plantation updates UI tabs instantly. |
| **QA-07** | Offline Creation | Create projects in Airplane Mode successfully. |
| **QA-08** | Edit Project Configuration | Updating domain in Edit dialog updates capabilities. |
| **QA-09** | Form Validation | Empty name prevents saving. |

---

## 24. Audit Findings

1. **Model Architecture Complete:** All necessary domain models (`ProjectConfiguration`, `ProjectDomain`, `PlantationCropType`, `ProjectCapabilities`) exist and are 100% unit-tested.
2. **Database Ready:** `projects.metadata_json` is already present in `tracks.db` Schema V12.
3. **Only UI Layer Extension Required:** Implementation requires updating `CreateProjectDialog` and `EditProjectDialog` to present interactive domain selector cards and crop selectors.

---

## 25. Risk Matrix

| Risk | Severity | Mitigation |
|:---|:---:|:---|
| UI clutter in dialog | Low | Use compact card tiles with clean iconography. |
| Legacy project confusion | Low | Automated fallback to General GIS ensures zero disruption. |

---

## 26. Recommended Implementation Architecture

```
lib/features/projects/
├── domain/models/project_configuration.dart (Already complete)
└── presentation/widgets/
    ├── create_project_dialog.dart (Add Domain & Crop Selector cards)
    └── edit_project_dialog.dart (Add Domain & Crop Selector cards)
```

---

## 27. Detailed Implementation Plan

### Step 1: Enhance `CreateProjectDialog`
- Add state variables: `ProjectDomain _selectedDomain = ProjectDomain.general`, `PlantationCropType _selectedCrop = PlantationCropType.oilPalm`.
- Insert Domain Selection Cards (General GIS vs. Plantation).
- Insert conditional Crop Selector (Oil Palm vs. Rubber).
- Serialize `ProjectConfiguration` and pass to `createProject(metadataJson: ...)`.

### Step 2: Enhance `EditProjectDialog`
- Load initial `ProjectConfiguration` from `widget.project.metadataJson`.
- Allow editing domain and crop type.
- Update `metadataJson` during `updateProject()`.

### Step 3: Automated Test Verification
- Create `test/phase26_project_template_selector_test.dart` verifying serialization, capability gating, and project switching.
- Run full regression suite (`flutter test --concurrency=1`).

---

## 28. Acceptance Criteria

- [x] Architecture audit completed with zero source code changes.
- [ ] `CreateProjectDialog` provides interactive selection for General GIS vs. Plantation.
- [ ] Crop selection (Oil Palm / Rubber) active when Plantation domain is selected.
- [ ] `metadata_json` persists domain configuration accurately in SQLite.
- [ ] `projectCapabilitiesProvider` reactively toggles plantation features based on active project.
- [ ] 100% backward compatibility for legacy projects.
- [ ] Full regression suite passes (**509+ tests**, 0 failures).
- [ ] `flutter analyze` reports 0 issues.

---

## 29. Final Audit Status

```
================================================================================
FINAL AUDIT VERDICT: A. READY FOR IMPLEMENTATION
================================================================================
```

### Statement of Readiness:
The architectural foundation for **Phase 26 — Project Template & Domain Mode Selector** is fully prepared, verified, and risk-free. No database migrations, core GIS modifications, or breaking changes are required. Implementation may proceed immediately upon explicit PM approval.
