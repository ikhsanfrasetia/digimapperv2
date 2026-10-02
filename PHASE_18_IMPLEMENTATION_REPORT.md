# PHASE 18 IMPLEMENTATION REPORT: PLANTATION HIERARCHY & SCHEMA V12

**Product:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Date:** 2026-10-02  
**Status:** COMPLETE & VERIFIED (36/36 Phase 18 Tests Passed, Zero Regressions)

---

## 1. Summary of Deliverables

Phase 18 adds the plantation domain hierarchy (**Estate → Afdeling → Block**) as a non-breaking domain extension on top of DigiMapper's Core GIS engine:

```
Project (Core GIS)
  └── metadataJson: ProjectConfiguration (flags & crop type)
        └── Estate (Plantation Domain)
              └── Afdeling
                    └── Block ──[area_feature_id FK]──> areas (Core GIS Polygon)
```

---

## 2. Implemented Architecture & Files

### A. Domain Models & Configuration
1. **`lib/features/projects/domain/models/project_configuration.dart`**
   - `ProjectDomain`: `general`, `plantation`, `forestry`, `mining`
   - `PlantationCropType`: `oilPalm`, `rubber`, `tea`, `coffee`, `sugarcane`, `other`
   - `ProjectCapabilities`: dynamic feature toggles (`enablePlantationHierarchy`, `enableTreeCounting`, `enableRoadQuality`, `enableHarvestTracking`, `enableDrainageMapping`, `enableBlockSnapping`, `enableGeopackageSync`)
   - `ProjectConfiguration`: serialized to/from existing `Project.metadataJson` TEXT field.

2. **`lib/features/plantation/domain/models/estate.dart`**
   - `Estate`: `id`, `projectId`, `code`, `name`, `company`, `totalAreaHa`, `attributesJson`, `createdAt`, `updatedAt`

3. **`lib/features/plantation/domain/models/afdeling.dart`**
   - `Afdeling`: `id`, `estateId`, `projectId` (denormalized for fast project-scoped queries), `code`, `name`, `assistantName`, `totalAreaHa`, `attributesJson`, `createdAt`, `updatedAt`

4. **`lib/features/plantation/domain/models/block.dart`**
   - `Block`: `id`, `afdelingId`, `estateId`, `projectId`, `code`, `name`, `plantingYear`, `cropType`, `variety`, `sphTarget`, `plantCount`, `areaHa`, `boundaryPointsJson`, `areaFeatureId` (FK to `areas.id`), `attributesJson`, `createdAt`, `updatedAt`

### B. Database Schema V12 Migration
5. **`lib/features/tracking/data/track_database.dart`**
   - Bumped `databaseVersion` from 11 to 12.
   - Added `_createV12Tables` and `_upgradeToV12` with `CREATE TABLE IF NOT EXISTS`:
     - `estates` table + `idx_estates_project`
     - `afdelings` table + `idx_afdelings_estate`, `idx_afdelings_project` (ON DELETE CASCADE)
     - `blocks` table + `idx_blocks_afdeling`, `idx_blocks_estate`, `idx_blocks_project`, `idx_blocks_area_feature` (ON DELETE CASCADE)
   - Added full CRUD operations for `Estate`, `Afdeling`, and `Block`.

### C. Repository & Tree Aggregation
6. **`lib/features/plantation/data/plantation_repository.dart`**
   - `PlantationRepository`: CRUD methods with cascade handling and SQLite batching.
   - `EstateWithChildren` and `AfdelingWithBlocks` tree data structures.
   - `getHierarchyByProject(projectId)`: High-performance 3-query hierarchy fetch and in-memory grouping without N+1 query overhead.

### D. Riverpod State Management
7. **`lib/features/plantation/domain/providers/plantation_providers.dart`**
   - `plantationRepositoryProvider`
   - `projectConfigurationProvider(project)`
   - `projectCapabilitiesProvider(project)`
   - `estatesProvider(projectId)`
   - `afdelingsByEstateProvider(estateId)`
   - `blocksByAfdelingProvider(afdelingId)`
   - `plantationHierarchyProvider(projectId)`

---

## 3. Test Verification & Results

- **`test/phase18_plantation_hierarchy_test.dart`**: **36/36 tests passed**
  - Domain Model Serialization & copyWith (Estate, Afdeling, Block)
  - ProjectConfiguration & ProjectCapabilities integration with `metadataJson`
  - Schema V12 Migration & Table/Index verification
  - CRUD operations across Estate, Afdeling, Block
  - Cascade Deletions (Estate -> Afdelings & Blocks)
  - Foreign key linking between Block and Core GIS `areas` table
  - Idempotent migration & backward compatibility with prior versions
  - Multi-tier hierarchy aggregation (`getHierarchyByProject`)
- **Regression Suite**: **188+ tests across major phases (Phase 2A, 3C, 3D, 11, 15, 16, 17) passed with zero regressions.**
