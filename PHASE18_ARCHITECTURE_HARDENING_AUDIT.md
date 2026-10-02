# PHASE 18 ARCHITECTURE HARDENING & FINAL VERIFICATION AUDIT

**Product:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** 18 — Plantation Hierarchy & Schema V12  
**Audit Mode:** READ-ONLY AUDIT  
**Audit Date:** 2026-10-02  
**Auditor:** Antigravity Architecture & Code Review Subsystem  

---

## 1. Audit Summary

This read-only audit reviews the Phase 18 implementation for the **Plantation Hierarchy & Schema V12** in DigiMapper (`geotrack`). The audit focuses on verifying adherence to the architectural rules established for domain extensions:
1. Plantation domain as a non-breaking layer on top of Core GIS.
2. Single source of truth for geometry and spatial data.
3. Additive, idempotent Schema V12 migration in `tracks.db`.
4. Strict project isolation and referential integrity across the hierarchy.
5. Zero regression on protected core GIS, GPS tracking, and offline basemap engines.

---

## 2. Files Audited

| File Path | Role | Status |
|:---|:---|:---|
| `lib/features/plantation/domain/models/block.dart` | Block domain model | Audited |
| `lib/features/plantation/domain/models/estate.dart` | Estate domain model | Audited |
| `lib/features/plantation/domain/models/afdeling.dart` | Afdeling domain model | Audited |
| `lib/features/projects/domain/models/project_configuration.dart` | Domain & Capability config | Audited |
| `lib/features/tracking/data/track_database.dart` | SQLite Schema V12 & CRUD | Audited |
| `lib/features/plantation/data/plantation_repository.dart` | Plantation hierarchy repository | Audited |
| `lib/features/plantation/domain/providers/plantation_providers.dart` | Riverpod state providers | Audited |
| `lib/features/projects/domain/models/project.dart` | Core Project entity | Audited |
| `lib/features/projects/domain/providers/project_providers.dart` | Active Project state | Audited |
| `lib/features/projects/presentation/widgets/create_project_dialog.dart` | Project creation UI | Audited |
| `test/phase18_plantation_hierarchy_test.dart` | Phase 18 automated tests | Audited |
| `test/phase3c_dynamic_attributes_test.dart` | Dynamic attributes regression test | Audited |

---

## 3. Block Geometry Audit (Critical)

### Current Implementation Trace
In `lib/features/plantation/domain/models/block.dart` and `tracks.db` (`blocks` table):
- **`areaFeatureId` (`area_feature_id` INTEGER)**: Present. Designed as the foreign key reference to the existing `areas` table (`PolygonFeature`) in Core GIS.
- **`boundaryPointsJson` (`boundary_points_json` TEXT)**: Present. Stored as an inline JSON string representation of `[[lon, lat], ...]` coordinates, with a helper getter `boundaryPoints`.

### Analysis against Approved Architecture
| Architectural Question | Codebase Reality | Assessment |
|:---|:---|:---|
| **1. Does Block store geometry directly?** | Yes, `boundary_points_json` column and field exist on `Block`. | **DUAL GEOMETRY SURFACE** |
| **2. Is `boundaryPointsJson` used in rendering?** | No. Map Canvas and Geometry Editor render exclusively from Core GIS `areas` table (`PolygonFeature`). | Unused by renderers |
| **3. Is `areaFeatureId` the primary geometry reference?** | Yes, `areaFeatureId` points to `areas.id` in `tracks.db`. | Compliant |
| **4. Does geometry point to a Core GIS record?** | Yes, when `areaFeatureId` is populated. | Compliant |
| **5. Is there a code path reading `boundaryPointsJson` as primary?** | No active canvas code path reads `boundaryPointsJson`; only unit tests test serialization. | Safe |
| **6. Is there duplicate geometry persistence risk?** | **YES.** If a Block has both `areaFeatureId` AND `boundaryPointsJson`, or if an external tool sets `boundary_points_json` without creating an `areas` row, two competing representations exist. | **HIGH RISK** |
| **7. Is naming consistent?** | Named `areaFeatureId` (referencing `areas` table). | Compliant |
| **8. Can geometry reference cross projects?** | At SQLite level, `area_feature_id` is a bare INTEGER without compound FK on `(area_feature_id, project_id)`. | Potential Integrity Gap |
| **9. Does deleting Core GIS geometry leave orphan Block?** | The `blocks.area_feature_id` does not have an `ON DELETE SET NULL` FK constraint in SQLite; deleting an `areas` record leaves a dangling integer reference. | Potential Integrity Gap |
| **10. Does deleting Block delete Core GIS geometry?** | No. Deleting a Block only removes the `blocks` row. The polygon in `areas` is preserved. | Compliant |

---

## 4. Project Capabilities Audit (Critical)

### Capabilities Declared in `project_configuration.dart`
```dart
class ProjectCapabilities {
  final bool enablePlantationHierarchy;    // Active (Phase 18)
  final bool enableInfrastructurePresets;  // Future (Phase 19)
  final bool enableTreeCensus;             // Future (Phase 19)
  final bool enableSnapping;               // Future (Phase 20 - Core GIS)
}
```

### Analysis of Scope & Defaults
1. **`enablePlantationHierarchy`**: Default `false` for `general`, `true` for `plantation`. Actively used to gate plantation UI and providers.
2. **`enableInfrastructurePresets`**: Default `false` for `general`, `true` for `plantation`. Forward-looking flag for Phase 19.
3. **`enableTreeCensus`**: Default `false` for `general`, `true` for `plantation`. Forward-looking flag for Phase 19 tree census presets.
4. **`enableSnapping`**: Default `false` for all projects. Hardcoded to `false` in `ProjectCapabilities.plantation()` with explicit comment `// Phase 20`.
5. **Other capabilities mentioned in roadmap** (`enableRoadQuality`, `enableHarvestTracking`, `enableDrainageMapping`, `enableGeopackageSync`): **Not declared in code**. They have not been added prematurely, keeping the class lean.

---

## 5. Schema V12 Audit

### Schema Definition in `track_database.dart`
- **`databaseVersion`**: `12`
- **Upgrade trigger**: `if (oldVersion < 12) { await _upgradeToV12(db); }`
- **Tables Created**:
  1. `estates` (`id TEXT PRIMARY KEY`, `project_id TEXT NOT NULL`, `code TEXT NOT NULL`, `name TEXT NOT NULL`, `created_at TEXT NOT NULL`, `updated_at TEXT NOT NULL`, `metadata_json TEXT`, `FOREIGN KEY (project_id) REFERENCES projects (id) ON DELETE CASCADE`)
  2. `afdelings` (`id TEXT PRIMARY KEY`, `estate_id TEXT NOT NULL`, `project_id TEXT NOT NULL`, `code TEXT NOT NULL`, `name TEXT NOT NULL`, `created_at TEXT NOT NULL`, `updated_at TEXT NOT NULL`, `FOREIGN KEY (estate_id) REFERENCES estates (id) ON DELETE CASCADE`)
  3. `blocks` (`id TEXT PRIMARY KEY`, `afdeling_id TEXT NOT NULL`, `project_id TEXT NOT NULL`, `code TEXT NOT NULL`, `planting_year INTEGER`, `crop_type TEXT`, `area_feature_id INTEGER`, `boundary_points_json TEXT`, `area_ha REAL`, `sph_target INTEGER`, `created_at TEXT NOT NULL`, `updated_at TEXT NOT NULL`, `attributes_json TEXT`, `FOREIGN KEY (afdeling_id) REFERENCES afdelings (id) ON DELETE CASCADE`)
- **Indexes Created**:
  - `idx_estates_project ON estates (project_id)`
  - `idx_afdelings_project ON afdelings (project_id)`
  - `idx_afdelings_estate ON afdelings (estate_id)`
  - `idx_blocks_project ON blocks (project_id)`
  - `idx_blocks_afdeling ON blocks (afdeling_id)`

### Verification
- Migration is purely additive (`CREATE TABLE IF NOT EXISTS` and `CREATE INDEX IF NOT EXISTS`).
- Zero destructive operations (no `DROP TABLE`, `ALTER TABLE ... DROP COLUMN`).
- Existing tables (`tracks`, `track_points`, `waypoints`, `field_markings`, `lines`, `areas`, `imported_layers`, `projects`) remain completely intact.

---

## 6. Referential Integrity Audit

1. **Project → Estate**: Foreign key `FOREIGN KEY (project_id) REFERENCES projects (id) ON DELETE CASCADE` ensures deleting a Project removes all its Estates.
2. **Estate → Afdeling**: Foreign key `FOREIGN KEY (estate_id) REFERENCES estates (id) ON DELETE CASCADE` ensures deleting an Estate removes all its Afdelings.
3. **Afdeling → Block**: Foreign key `FOREIGN KEY (afdeling_id) REFERENCES afdelings (id) ON DELETE CASCADE` ensures deleting an Afdeling removes all its Blocks.
4. **Denormalized `project_id`**: Both `afdelings` and `blocks` include `project_id`. This accelerates project-scoped queries without multi-table JOINs.
5. **Cross-Project Protection**: While SQLite does not enforce compound foreign keys `(afdeling_id, project_id)`, queries in `PlantationRepository` strictly filter by `where project_id = ?`.

---

## 7. Repository Audit (`PlantationRepository`)

1. **Project Isolation**: All batch and list retrieval methods (`getEstatesByProject`, `getAfdelingsByProject`, `getBlocksByProject`) are scoped by `projectId`.
2. **Hierarchy Query (`getHierarchyByProject`)**:
   - Executes exactly **3 queries** (`getEstatesByProject`, `getAfdelingsByProject`, `getBlocksByProject`).
   - Reconstructs `EstateWithChildren` and `AfdelingWithBlocks` tree in memory via `O(N)` grouping with HashMaps.
   - **Zero N+1 query overhead**.
3. **Transaction Boundaries**: Standard single-row inserts and updates. Batch operations use SQLite batch API.

---

## 8. Riverpod Providers Audit (`plantation_providers.dart`)

1. **Provider Structure**:
   - `plantationRepositoryProvider`: Global repository instance.
   - `projectConfigurationProvider`: Derived reactively from `activeProjectProvider`.
   - `projectCapabilitiesProvider`: Derived reactively from `projectConfigurationProvider`.
   - `estatesProvider`: Scoped to `activeProjectIdProvider`.
   - `afdelingsByEstateProvider`: Family provider scoped by `estateId`.
   - `blocksByAfdelingProvider`: Family provider scoped by `afdelingId`.
   - `plantationHierarchyProvider`: Scoped to `activeProjectIdProvider`.
2. **Linter Finding**:
   - `lib/features/plantation/domain/providers/plantation_providers.dart:2:8`: `unused_import: '../../../projects/domain/models/project.dart'`.

---

## 9. Project Configuration & Backward Compatibility Audit

1. **Storage Mechanism**: Encoded into `Project.metadataJson` TEXT field. Requires zero modifications to the `projects` table schema.
2. **Fallback Behavior**:
   - `null` or empty string `metadataJson` -> `ProjectConfiguration.general()` with `enablePlantationHierarchy = false`.
   - Malformed JSON -> caught by `try-catch` and gracefully returns `ProjectConfiguration.general()`.
3. **Existing Projects**: Legacy projects and `Proyek Default` automatically behave as general GIS projects without migration scripts or data mutation.

---

## 10. Project Creation Flow Audit

1. **Current UI (`CreateProjectDialog`)**:
   - Form fields: `name`, `locationDescription`, `description`, `setAsActive`.
   - Creates project with standard defaults (`domain: general`).
   - Does not force plantation options on general users.
   - Domain selection picker (General GIS vs Oil Palm / Rubber Plantation) is cleanly decoupled and ready for presentation integration in Phase 19.

---

## 11. Phase Scope Audit

| Scope Item | Status in Phase 18 | Assessment |
|:---|:---|:---|
| Plantation Hierarchy (Estate/Afdeling/Block) | Implemented | In Scope |
| Schema V12 Migration | Implemented | In Scope |
| ProjectConfiguration / Capabilities | Implemented | In Scope |
| Core Spatial Snapping Engine | Deferred (flagged false) | In Scope (No Scope Creep) |
| Infrastructure Presets (Road/Drain) | Deferred (Phase 19) | In Scope (No Scope Creep) |
| GeoPackage Sync / Export | Deferred (Phase 21) | In Scope (No Scope Creep) |
| Binary Shapefile Parser | Deferred (Phase 21) | In Scope (No Scope Creep) |
| Tracking Engine Changes | Untouched | In Scope (Zero Modification) |

---

## 12. Protected Core Regression Audit

The following protected systems were audited for unintended modifications:
- `lib/features/tracking/` (GPS recording, background service, TrackQualityEngine) -> **Unmodified** (except additive V12 upgrade in `track_database.dart`).
- `lib/features/map/` (TileCacheManager, FallbackTileProvider, MBTilesReader) -> **Unmodified**.
- `lib/features/gis/` (GeometryEditor, GisFeature, PolygonFeature, LineFeature) -> **Unmodified**.
- `lib/features/markers/` (Waypoint, FieldMarking) -> **Unmodified**.
- `lib/features/tree_mapping/` (AI detector, simulator) -> **Unmodified**.

---

## 13. Automated Verification Evidence

| Verification Target | Command Executed | Result | Notes |
|:---|:---|:---|:---|
| **Phase 18 Test Suite** | `flutter test test/phase18_plantation_hierarchy_test.dart` | **36/36 PASSED** | All hierarchy, config, and migration tests pass. |
| **Major Regression Suite** | `flutter test test/phase18_... test/phase17_... test/phase16_... test/phase15_... test/phase11_... test/phase3c_... test/phase3d_... --concurrency=1` | **188/188 PASSED** | Zero regression across existing phases. |
| **Flutter Analyze (Phase 18)** | `flutter analyze lib/features/plantation/ lib/features/projects/domain/models/project_configuration.dart` | **1 Warning** | `unused_import: project.dart` in `plantation_providers.dart:2:8`. |
| **Flutter Analyze (Full Repo)** | `flutter analyze` | **89 Issues** | Pre-existing lint warnings in legacy tests and tree mapping; 0 errors in Phase 18 logic. |
| **APK Build** | `flutter build apk` | **NOT VERIFIED** | Not executed during Phase 18 audit. |

---

## 14. Findings

### Finding 1: Dual Geometry Representation on `Block` (Severity: HIGH)
- **Description:** `Block` model contains both `areaFeatureId` (FK to `areas` table) and `boundaryPointsJson` (inline coordinate array).
- **Architectural Impact:** Violates the single-source-of-truth principle for spatial features. Core GIS should be the sole manager of geometry via the `areas` table.
- **Risk:** If data is imported or populated with `boundary_points_json` without creating a corresponding `areas` record, geometry will be invisible on the map canvas.

### Finding 2: Missing `ON DELETE SET NULL` on `blocks.area_feature_id` (Severity: MEDIUM)
- **Description:** In `TrackDatabase._upgradeToV12`, the `blocks` table does not define `FOREIGN KEY (area_feature_id) REFERENCES areas (id) ON DELETE SET NULL`.
- **Architectural Impact:** If a user deletes a polygon directly in Core GIS, the linked `Block` row retains a dangling `area_feature_id`.

### Finding 3: Unused Import in `plantation_providers.dart` (Severity: LOW)
- **Description:** Line 2 imports `project.dart`, which is not referenced in `plantation_providers.dart`.

---

## 15. Severity Classification

| Issue ID | Item | Severity |
|:---|:---|:---|
| **F-01** | Dual geometry fields (`boundaryPointsJson` alongside `areaFeatureId`) in `Block` | **HIGH** |
| **F-02** | Absence of foreign key handling for `area_feature_id` on area deletion | **MEDIUM** |
| **F-03** | Unused import in `plantation_providers.dart` | **LOW** |

---

## 16. Corrective Action Required

To make Phase 18 fully architecture-compliant and eliminate dual geometry risks before physical QA:
1. **Deprecate or remove `boundaryPointsJson` from `Block`**: Standardize on `areaFeatureId` as the sole geometry pointer to Core GIS `areas` table.
2. **Remove unused import** in `plantation_providers.dart`.
3. **Ensure cross-project validation** in `PlantationRepository` when linking a block to an `areaFeatureId`.

---

## 17. Implementation Plan for Corrective Action

### Step 1: Refactor `Block` Model (`lib/features/plantation/domain/models/block.dart`)
- **Changes:**
  - Remove `boundaryPointsJson` field, constructor parameter, getter, and serialization.
  - Retain `areaFeatureId` as the sole geometry link.
- **Backward Compatibility:** `blocks` table in SQLite can keep `boundary_points_json TEXT` as nullable or ignore it, ensuring zero migration breakages.
- **Impact:** Eliminates duplicate geometry storage.

### Step 2: Clean Lints (`lib/features/plantation/domain/providers/plantation_providers.dart`)
- **Changes:**
  - Remove unused `import '../../../projects/domain/models/project.dart';`.

### Step 3: Update Test Suite (`test/phase18_plantation_hierarchy_test.dart`)
- **Changes:**
  - Update `Block` instantiation tests to verify `areaFeatureId` as the single geometry source.
- **Impact:** 36/36 tests continue to pass with strict architectural compliance.

---

## 18. Physical QA Readiness Checklist

| QA Scenario | Description | Readiness Status |
|:---|:---|:---|
| **1. Create General Project** | Create default project; verify `isPlantation == false` | READY |
| **2. Create Plantation Project** | Create project with `ProjectConfiguration.plantation()`; verify capabilities | READY |
| **3. Crop Selection** | Verify `oilPalm` vs `rubber` configuration in metadata | READY |
| **4. Backward Compatibility** | Open existing projects; verify zero crashes and default general GIS state | READY |
| **5. Estate Hierarchy CRUD** | Create, view, update, delete Estate | READY |
| **6. Afdeling Hierarchy CRUD** | Create, view, update, delete Afdeling under Estate | READY |
| **7. Block Hierarchy CRUD** | Create, view, update, delete Block under Afdeling | READY |
| **8. Tree View Aggregation** | View full Estate → Afdeling → Block tree via `getHierarchyByProject` | READY |
| **9. Geometry Linking** | Link Block to existing `PolygonFeature` via `areaFeatureId` | READY |
| **10. Project Isolation** | Verify Estate/Afdeling/Block in Project A are invisible in Project B | READY |
| **11. Cascade Deletion** | Delete Estate; verify all child Afdelings and Blocks are removed | READY |
| **12. Offline SQLite Persistence**| Verify hierarchy data persists across offline app restarts | READY |
| **13. Core GIS Functionality** | Verify tracking, waypoints, lines, polygons, and offline maps work unchanged | READY |

---

## 19. Final Audit Status

**Status: C. CORRECTIVE IMPLEMENTATION REQUIRED**

**Rationale:**
The overall hierarchy architecture, Schema V12 migration, repository aggregation, and provider setup are well implemented with 36/36 tests passing and zero core GIS regressions. However, the presence of `boundaryPointsJson` on the `Block` model creates a dual geometry storage mechanism that contradicts the single-source-of-truth principle (Core GIS `areas` table). A minimal, non-breaking corrective cleanup is required to solidify the geometry reference model before proceeding to Physical QA and Phase 19.

---
*End of Audit Report. Awaiting explicit user authorization before executing corrective actions.*
