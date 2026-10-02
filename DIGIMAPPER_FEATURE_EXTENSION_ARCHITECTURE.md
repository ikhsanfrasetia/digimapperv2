# DIGIMAPPER FEATURE EXTENSION ARCHITECTURE
**Master Architectural Framework & Governance Ruleset for Post-v1.0.0+1 Development**

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Document Type:** Master Architecture Specification & Extension Ruleset  
**Effective Date:** October 2, 2026  
**Status:** APPROVED ARCHITECTURAL BASELINE  

---

## 1. Purpose

This document serves as the **Master Architecture Ruleset** governing all future feature development, domain extensions, subsystem integrations, and database evolutions for DigiMapper following the completion and freezing of the **Production Baseline (v1.0.0+1)**.

### Core Objectives:
1. **Preserve Core Stability:** Guarantee that Core GIS, spatial geometry engines, and offline navigation remain 100% domain-agnostic, stable, and immune to regression.
2. **Strict Layer Boundary Enforcement:** Enforce clean unidirectional dependency flows (`Presentation` &rarr; `Application/Providers` &rarr; `Domain Extensions` &rarr; `Core GIS` &rarr; `Persistence/Platform`).
3. **Reuse over Duplication:** Mandate standard decision trees preventing redundant engines, duplicate services, or overlapping repositories.
4. **Controlled Schema Evolution:** Define clear boundaries distinguishing between JSON-based metadata expansion and dedicated relational SQLite migrations.
5. **Standardized Development Lifecycle:** Establish the mandatory phase-gate methodology required for all subsequent engineering agents and contributors.

---

## 2. Frozen Production Baseline

The **DigiMapper v1.0.0+1** release candidate represents the immutable production foundation:

```
================================================================================
FROZEN PRODUCTION BASELINE: DIGIMAPPER v1.0.0+1 (BUILD 1)
SHA-256: db53c743ecab4b286ca86b094c8f0becb6c4f4c0fda8c5728ebc07e040fa56a4
================================================================================
```

### Baseline Capabilities:
- **Core Vector GIS:** Native Point, Polyline, and Polygon digitizing, geodesic calculation (haversine distance, perimeter, area in Ha/m²), dynamic attribute schemas, and layer manager.
- **Geometry Editor & Snapping:** Interactive vertex dragging, insertion, deletion, multi-level undo/redo, and Core Spatial Snapping (Vertex-to-Vertex & Vertex-to-Edge).
- **Tracking & Quality Engine:** Continuous background GPS tracking foreground service, batch SQLite buffering, and `TrackQualityEngine` multipath filtering.
- **Offline Basemap Subsystem:** Persistent LRU raster tile caching (`PersistentTileCacheStore`), direct MBTiles reading, and `FallbackTileProvider`.
- **Vector Interoperability:** High-fidelity ESRI Shapefile (`.shp/.shx/.dbf/.prj`), OGC GeoPackage (`.gpkg`), GeoJSON, KML/KMZ, and CSV import/export.
- **Plantation Domain (Schema V12):** 4-level hierarchy (Project &rarr; Estate &rarr; Afdeling &rarr; Block), `areaFeatureId` GIS polygon linkage, and 7 infrastructure presets.
- **AI Tree Census (Schema V2):** Edge vision detection, Kalman temporal tracking, and offline sync queuing.

---

## 3. Architecture Layers & Dependency Direction

DigiMapper follows a strict **Layered Clean Architecture**. Unidirectional dependency flow is mandatory:

```
┌────────────────────────────────────────────────────────────────────────────┐
│ 1. PRESENTATION LAYER (UI, Widgets, Screens, Dialogs, HUD Overlays)        │
└─────────────────────────────────────┬──────────────────────────────────────┘
                                      │ depends on
                                      v
┌────────────────────────────────────────────────────────────────────────────┐
│ 2. APPLICATION / ORCHESTRATION LAYER (Riverpod Providers, StateNotifiers)  │
└─────────────────────────────────────┬──────────────────────────────────────┘
                                      │ depends on
                                      v
┌────────────────────────────────────────────────────────────────────────────┐
│ 3. DOMAIN EXTENSION LAYER (Plantation, Weather, Terrain, Geofencing)       │
└─────────────────────────────────────┬──────────────────────────────────────┘
                                      │ depends on
                                      v
┌────────────────────────────────────────────────────────────────────────────┐
│ 4. CORE GIS CAPABILITIES (Geometry, Snapping, GisFeature, Attributes)      │
└─────────────────────────────────────┬──────────────────────────────────────┘
                                      │ depends on
                                      v
┌────────────────────────────────────────────────────────────────────────────┐
│ 5. PERSISTENCE & PLATFORM LAYER (SQLite, SharedPreferences, File System)  │
└────────────────────────────────────────────────────────────────────────────┘
```

### Prohibited Cross-Layer Inversions:
- **Rule 3.1:** `Core GIS` MUST NEVER import or reference any `Domain Extension` (e.g., `gis_feature.dart` cannot import `block.dart` or `weather_model.dart`).
- **Rule 3.2:** `Domain Extensions` MUST NOT communicate with each other directly; orchestration occurs solely at the `Application / Provider` layer.
- **Rule 3.3:** `Presentation` MUST NOT directly invoke `Database / DAO` instances; all mutations pass through StateNotifiers and Repositories.

---

## 4. Protected Core Catalog

The following modules represent the **Protected Core** of DigiMapper. Any modification to these files requires an explicit architecture audit and stage-gate approval:

| Component | Path / Location | Architectural Responsibility | Protection Level |
|:---|:---|:---|:---:|
| **Geometry Engine** | `lib/features/gis/domain/models/` | `GisFeature`, `GisGeometry`, `Coordinate`, Geodesic Math | **LOCKED CORE** |
| **Spatial Snap Engine**| `lib/features/gis/domain/services/spatial_snap_engine.dart` | Vertex/Edge Snap decision matrix & candidate search | **LOCKED CORE** |
| **Geometry Editor** | `lib/features/gis/domain/providers/geometry_editor_provider.dart` | Active working vertex state, undo/redo stack | **LOCKED CORE** |
| **Project Isolation** | `lib/features/projects/domain/providers/project_providers.dart` | `activeProjectIdProvider` scope enforcement | **LOCKED CORE** |
| **Background Tracking**| `lib/features/tracking/domain/services/background_tracking_service.dart` | Native Android foreground location service | **LOCKED CORE** |
| **Track Quality** | `lib/features/tracking/domain/services/track_quality_engine.dart` | Multipath suppression & stationary drift filter | **LOCKED CORE** |
| **Tile Cache Store** | `lib/features/map/data/persistent_tile_cache_store.dart` | LRU tile caching SQLite engine | **LOCKED CORE** |
| **Vector Codecs** | `lib/features/gis/domain/services/shapefile/` & `geopackage/` | ESRI Shapefile & OGC GeoPackage binary parsers | **LOCKED CORE** |
| **Database Gateway** | `lib/features/tracking/data/track_database.dart` | `tracks.db` V12 SQLite connection & migrations | **LOCKED CORE** |

---

## 5. Extensible Core Catalog

The following subsystems are designed specifically to be extended with new capabilities without modifying core algorithms:

| Subsystem | Extension Mechanism | Extension Purpose |
|:---|:---|:---|
| **Dynamic Attributes** | `attributes_json` key-value pairs & `DynamicAttribute` type extensions | Custom domain property schemas |
| **Layer Manager** | `LayerItem` polymorphic rendering in `layer_manager_sheet.dart` | Adding domain vector & raster overlays |
| **Project Configuration**| `ProjectCapabilities` flags & `metadata_json` templates | Activating domain-specific features |
| **Infrastructure Presets**| Category definitions & custom attribute templates | Expanding asset inventory catalogs |
| **Vector Importers/Exporters**| `VectorImportService` & `GisExportService` format handlers | Supporting additional GIS formats |

---

## 6. Domain Extensions Architecture

Domain extensions encapsulate specialized business logic. Each domain resides in its own isolated feature module following standard package boundaries:

```
lib/features/<domain_name>/
├── data/           # DAOs, Repositories, SQLite adapters, Cache stores
├── domain/         # Pure Dart models, value objects, business calculators
├── presentation/   # Dedicated screens, bottom sheets, dialogs, map painters
└── providers/      # Riverpod StateNotifiers and computed providers
```

### Established & Future Domain Namespaces:
1. `lib/features/plantation/` (Established — Estates, Afdelings, Blocks, Presets)
2. `lib/features/tree_mapping/` (Established — Palm counting, Kalman census)
3. `lib/features/weather/` (Future — Open-Meteo offline cache, spraying windows)
4. `lib/features/terrain/` (Future — DEM raster tiles, contours, hillshade, elevation profiles)
5. `lib/features/geofencing/` (Future — Boundary intrusion & proximity alerting)
6. `lib/features/attachments/` (Future — Voice notes, document linkages)

---

## 7. Capability vs. Domain Separation

To avoid architectural confusion, features must be classified as either a **Core Capability** or a **Domain Extension**:

| Classification | Definition | Examples | Placement Rule |
|:---|:---|:---|:---|
| **Core Capability** | Domain-agnostic spatial, mapping, or hardware feature usable across any GIS context. | Spatial Snapping, Elevation Profile, Geofencing Engine, Layer Opacity. | `lib/features/gis/` or `lib/features/map/` |
| **Domain Extension** | Business-specific logic, terminology, workflows, or specialized agronomic rules. | Estate Hierarchy, Spraying Window, Oil Palm Census, TPB Harvesting Point. | `lib/features/<domain>/` |

---

## 8. Feature Flag & Capability Strategy

Feature enablement is driven strictly through **`ProjectCapabilities`** derived from **`ProjectConfiguration`**:

```dart
class ProjectCapabilities {
  final bool enablePlantationHierarchy;
  final bool enableInfrastructurePresets;
  final bool enableTreeCensus;
  final bool enableSnapping;
  final bool enableWeather;     // Future
  final bool enableTerrain;     // Future
  final bool enableGeofencing;  // Future
  final bool enableVoiceNotes;  // Future
}
```

### Capability Governance Rules:
- **Rule 8.1:** UI widgets must check `ref.watch(projectCapabilitiesProvider).enableFeatureX` rather than inspecting raw project domain strings.
- **Rule 8.2:** Core features (Map rendering, Point/Line/Polygon capture, GPS position, Layer Manager) are NEVER gated behind feature flags.
- **Rule 8.3:** Naming convention for all capabilities is strictly `enable<FeatureName>`.

---

## 9. Database Extension Policy

To prevent schema bloat while ensuring high performance, database extensions must follow this strict decision framework:

```
                            [New Data Requirement]
                                       |
                                       v
                     / Is data relational with foreign keys \
                    <  OR high-volume (>10k rows/project)   > --- NO ---> [Store in attributes_json]
                     \ OR requires standalone SQL indexing? /             (Zero Migration Required)
                                       |
                                     YES
                                       |
                                       v
                     / Is data an extension of GisFeature \
                    <  (e.g. standard geometry property)? > --- YES ---> [Store in attributes_json]
                     \                                    /
                                       |
                                       NO
                                       |
                                       v
                     [Create New SQLite Table via Migration]
                     (Requires Migration Test & Architecture Audit)
```

---

## 10. Database Versioning & Migration Policy

- **Current Version Baseline:** `tracks.db` = **V12**, `tree_mapping.db` = **V2**.
- **Rule 10.1 (Strict Additivity):** Migrations must be purely additive (`CREATE TABLE IF NOT EXISTS`, `ALTER TABLE ADD COLUMN`).
- **Rule 10.2 (No Destructive Upgrades):** `DROP TABLE` or destructive column alters are strictly prohibited in production migrations.
- **Rule 10.3 (Idempotency):** Every migration must query `sqlite_master` or `PRAGMA table_info` before executing DDL to prevent crashing on repeated runs.
- **Rule 10.4 (Sequential Version Increment):** Future migrations increment sequentially: V13 &rarr; V14 &rarr; V15.

---

## 11. Feature Reuse Policy

Before introducing any new service, repository, or calculator, engineering agents must evaluate the **Reuse Hierarchy**:

```
1. REUSE (Use existing class / service as-is)
      ↓
2. EXTEND (Add optional parameters or polymorphic interface to existing class)
      ↓
3. COMPOSE (Combine existing services in a new provider)
      ↓
4. CREATE NEW (Create new service ONLY when no existing abstraction fits)
```

*Strictly Prohibited:* Creating duplicate math calculators (e.g. Haversine distance), redundant geometry serializers, or secondary layer managers.

---

## 12. UI Extension & Component Policy

All domain extensions must reuse the established **DigiMapper UI Design System**:
- **Design Tokens:** `AppTheme.darkTheme`, emerald accents (`#00C853` / `#10B981`), surface dark cards (`#1E293B` / `#0F172A`).
- **Inspector Sheets:** Domain features must extend `UnifiedFeatureInspectorSheet` rather than creating separate full-screen detail viewers.
- **Map Overlays:** Interactive map widgets must dock into `MapScreen` stack overlays without obstructing primary GNSS or GPS tracking controls.
- **DataHub Integration:** All tabular domain data must be viewable and searchable within the unified `DataHubScreen`.

---

## 13. Map Layer Extension Policy

All map visualizations operate under the single unified **`LayerManager`** subsystem:

```
[Layer Stack Order - Top to Bottom]
--------------------------------------------------------------------------------
1. Interactive Working Geometry Layer (Active Drawing / Editing Vertices)
2. Snapping Target Overlay & HUD Indicators
3. Native GIS Vector Layers (Points, Lines, Polygons)
4. Domain Layers (Plantation Blocks, Infrastructure, Geofences)
5. Analysis Overlays (Contour Lines, Elevation Grid, Hillshade)
6. Imported Vector Datasets (GeoPackage, Shapefile, GeoJSON)
7. Basemap Tile Layer (Cached Raster Tiles / Local MBTiles)
```

*Rule 13.1:* No domain extension may bypass the Layer Manager or inject unmanaged `flutter_map` layers directly into the widget tree.

---

## 14. Geometry Extension Policy

- **Primary Primitive Rule:** All spatial features must map to standard OGC primitives (`GisPoint`, `GisLineString`, `GisPolygon`).
- **Compound Types:** Multipart geometries (e.g., `MultiPolygon` for complex island blocks) must be evaluated via architectural audit before introducing new domain models.
- **Coordinate System:** WGS84 (EPSG:4326) is the mandatory internal standard for all geometry coordinates.

---

## 15. Dynamic Attributes Policy

- **Attribute Keys:** Must use snake_case strings (e.g., `lebar_jalan`, `kedalaman_parit`, `kondisi_fisik`).
- **Supported Primitive Types:** `String`, `int`, `double`, `bool`, `DateTime` (ISO-8601).
- **Storage:** Dynamic attributes are serialized to a clean JSON map stored inside the SQLite `attributes_json` column.

---

## 16. Offline-First Architecture Policy

Every feature introduced to DigiMapper must be designed with **100% Offline Autonomy**:
1. **Zero Runtime Network Dependency:** Core editing, snapping, tracking, and spatial calculations must never make network requests on the UI thread.
2. **Local Caching for Remote Services:** Any feature fetching external data (e.g., Weather forecasts, satellite DEM elevation) must implement local SQLite/file caching with an explicit TTL (Time-To-Live).
3. **Graceful Network Degradation:** When offline, remote-backed features must display cached data with a clear "Offline / Last Updated" indicator without throwing unhandled exceptions.

---

## 17. Weather Domain Extension Architecture

```
[Open-Meteo API / HTTP Client] (Optional Online)
              │
              v
     [WeatherRemoteService]
              │
              v
     [WeatherCacheStore] ───> SQLite `weather_cache` (V13)
              │
              v
     [WeatherRepository]
              │
              v
[WeatherNotifier / SprayingCalculator]
              │
              v
[WeatherHUDWidget / SprayingWindowSheet]
```

- **Database Table (Proposed V13):** `weather_cache` (lat_grid, lon_grid, temperature, humidity, wind_speed, rainfall_prob, fetched_at).
- **Offline Behavior:** Uses closest spatial grid cached record; falls back to manual entry if cache expired.

---

## 18. Terrain & Elevation Architecture

```
[Local DEM File (.tif / .mbtiles) / SRTM Cache]
                       │
                       v
            [ElevationRasterReader]
                       │
                       v
            [ElevationService]
         ┌─────────────┼─────────────┐
         v             v             v
  [Point Elevation] [Profile Graph] [Contour Vectorizer]
```

- **Core Capability Classification:** Elevation is a **Core GIS Capability** (`lib/features/gis/domain/services/elevation_service.dart`).
- **Rendering:** Generates dynamic vector polylines for contours or raster hillshade overlays rendered through the standard Layer Manager.

---

## 19. Geofencing Domain Architecture

- **Core Foundation:** Built directly on existing `GisFeature` Polygon boundaries and `BackgroundTrackingService` GPS stream.
- **Engine Logic:** `GeofenceEngine` performs real-time point-in-polygon (Ray Casting algorithm) and point-to-edge distance calculations during live tracking.
- **Alert Dispatcher:** Dispatches local Android notifications and audible HUD alerts when crossing defined boundary buffers.

---

## 20. Attachment & Media Architecture

- **File Storage Principle:** Media binary data (Audio `.m4a`, Photos `.jpg`, Documents `.pdf`) MUST NEVER be stored directly as BLOBs in SQLite.
- **Storage Path:** Files are saved to `Internal Storage/DigiMapper/media/<project_id>/`.
- **Database Model (Proposed V14):** `attachments` table recording `id`, `project_id`, `feature_id`, `file_path`, `file_type`, `created_at`, `metadata_json`.

---

## 21. Weather Snapshot Architecture

- **Integration Pattern:** When saving a GIS feature, field marking, or tree census record, a snapshot of the current weather is captured.
- **Storage:** Weather snapshot properties (temp, humidity, wind, rainfall condition) are embedded directly into the feature's `attributes_json` (e.g. `{"_weather_temp": 28.5, "_weather_condition": "cloudy"}`).
- **Zero Schema Change:** Preserves database simplicity without requiring new relational tables.

---

## 22. Versioning Strategy (Post-v1.0.0+1)

DigiMapper follows strict **Semantic Versioning (SemVer)**:

| Version Increment | Scenario | Example Transition |
|:---|:---|:---|
| **Patch (1.0.x)** | Bug fixes, performance optimizations, and corrective QA patches with zero schema alterations. | `1.0.0` &rarr; `1.0.1` |
| **Minor (1.x.0)** | Backward-compatible feature extensions, additive database migrations (e.g. V13, V14), new domain modules. | `1.0.0` &rarr; `1.1.0` |
| **Major (2.0.0)** | Major architectural overhaul, breaking API/storage transitions, complete UI redesign. | `1.x.x` &rarr; `2.0.0` |

---

## 23. Release Branch & Baseline Strategy

```
  main (Frozen Production v1.0.0+1 Baseline)
    │
    ├── release/1.0.0 (Production Release Tag)
    │
    └── develop (Active Feature Extension Integration)
          │
          ├── feature/phase-26-project-templates
          ├── feature/phase-27-hybrid-snapping
          └── feature/phase-28-layer-switcher
```

- **Rule 23.1:** No feature branch may merge into `develop` without 100% automated test pass and clean static analysis.
- **Rule 23.2:** Direct commits to `main` are strictly prohibited.

---

## 24. Standard Feature Development Lifecycle

Every subsequent engineering phase must strictly execute the **12-Step Stage-Gate Lifecycle**:

```
[1. AUDIT (Read-Only Architecture & Impact Analysis)]
                         │
                         v
           [2. IMPLEMENTATION PLAN PROPOSAL]
                         │
                         v
            [3. EXPLICIT PM / USER APPROVAL]
                         │
                         v
                 [4. IMPLEMENTATION]
                         │
                         v
       [5. UNIT & INTEGRATION TEST CREATION]
                         │
                         v
         [6. FULL AUTOMATED REGRESSION SUITE]
                         │
                         v
          [7. STATIC ANALYSIS (0 ISSUES)]
                         │
                         v
             [8. RELEASE APK COMPILATION]
                         │
                         v
             [9. PHYSICAL QA VALIDATION]
                         │
                         v
            [10. RELEASE QA VERIFICATION]
                         │
                         v
         [11. PHASE IMPLEMENTATION REPORT]
                         │
                         v
           [12. PHASE CLOSURE & FREEZE]
```

---

## 25. Rollback & Isolation Strategy

Every new domain extension must support **Clean Operational Isolation**:
1. **Feature Disable Switch:** Disabling a feature capability via `ProjectCapabilities` must completely hide the UI and bypass service execution with zero side effects on Core GIS.
2. **Schema Rollback Safety:** Additive SQLite tables must not lock or corrupt previous database versions if an older APK version is reinstalled.

---

## 26. Performance Extension Policy

- **Frame Rate Guarantee:** Interactive map operations (pan, zoom, vertex drag) must maintain a minimum of **50–60 FPS**.
- **Query Optimization:** No database queries may execute inside map rendering painters (`CustomPainter.paint`).
- **Candidate Caching:** Spatial search algorithms (snapping, geofencing) must utilize spatial bounding box pre-filtering before executing complex vertex-level math.

---

## 27. Security & File Safety Policy

- **Path Traversal Protection:** All file imports (Shapefile ZIPs, GeoPackages) must validate extraction paths using `StorageService.sanitizePath()`.
- **Automatic Garbage Collection:** Temporary extraction folders (`temp_shp_*`, `temp_gpkg_*`) must be wrapped in `try ... finally` blocks to ensure 100% cleanup post-processing.
- **Credential Hygiene:** No API tokens, keys, or secrets may be hardcoded in client source files.

---

## 28. Project Isolation Policy

- **Global Scope Rule:** Every database query, entity creation, map layer, and export must explicitly include `project_id`.
- **Active Project Context:** All Riverpod DAOs must bind queries to `ref.watch(activeProjectIdProvider)`.
- **Zero Cross-Contamination:** Entity IDs must never leak across project boundaries.

---

## 29. Testing Policy

Every newly introduced feature must be accompanied by comprehensive test suites covering:
1. **Unit Tests:** Model serialization, domain math calculations, state transitions.
2. **Integration Tests:** SQLite database CRUD, migration lifecycle, project isolation.
3. **Negative & Resilience Tests:** Corrupted inputs, missing files, permission denial, boundary out-of-range values.
4. **Regression Standard:** The existing baseline of **509 automated tests** must maintain a 100% pass rate at all times.

---

## 30. Observability & Logging Policy

- **Structured Logging:** Use standardized logging tags (e.g. `[WeatherService]`, `[GeofenceEngine]`, `[ElevationService]`).
- **Crash Prevention:** All file I/O and external device sensors must be encapsulated in structured `try-catch` blocks with user-friendly error banners (via `SnackBar` / `Dialog`).
- **Telemetry Rule:** In accordance with DigiMapper's offline privacy principles, no remote tracking telemetry is collected.

---

## 31. Documentation Policy

Every engineering phase deliverable must provide:
1. `PHASE<X>_<NAME>_AUDIT.md` (Read-only architectural audit).
2. `PHASE<X>_<NAME>_IMPLEMENTATION_REPORT.md` (Technical implementation details).
3. `PHASE<X>_PHYSICAL_QA_REPORT.md` (Physical test results).

---

## 32. Feature Gap Analysis & Matrix

| Category | Feature Name | Current Status | Reuse Strategy | New Arch Required? | Database Requirement | Risk Tier | Recommended Phase |
|:---|:---|:---:|:---|:---:|:---|:---:|:---:|
| **Spatial** | **Project Template / Mode Selector** | `PARTIAL` | Reuses `ProjectConfiguration` | No | None (`metadata_json`) | **Low** | **Phase 26** |
| **Spatial** | **Hybrid Auto-Snap Engine** | `READY` | Extends `SpatialSnapEngine` | No | None | **Low** | **Phase 27** |
| **UI** | **Advanced Layer Switcher** | `PARTIAL` | Refactors `LayerManagerSheet` | No | None | **Low** | **Phase 28** |
| **Terrain** | **Elevation / DEM Foundation** | `NEW` | Reuses `GisCalculator` math | **Yes** | None (File based) | **Medium**| **Phase 29** |
| **Terrain** | **Contour, Hillshade & Inspector** | `NEW` | Extends `ElevationService` | **Yes** | None (Raster cache) | **Medium**| **Phase 30** |
| **Weather** | **Weather Service & Offline Cache** | `NEW` | New `WeatherService` | **Yes** | **New Table (V13)** | **Medium**| **Phase 31** |
| **Weather** | **Spraying Window & Snapshot** | `NEW` | Reuses `DynamicAttributes` | No | None (`attributes_json`)| **Low** | **Phase 32** |
| **Field** | **Geofencing & Boundary Warning**| `PARTIAL` | Reuses `GisFeature` & Tracking | No | None (`attributes_json`)| **Low** | **Phase 33** |
| **Field** | **Voice Notes & Attachments** | `NEW` | Extends `PhotoService` | **Yes** | **New Table (V14)** | **Medium**| **Phase 34** |
| **Field** | **Rainfall Daily Logging** | `NEW` | Extends `PlantationRepository` | **Yes** | **New Table (V15)** | **Low** | **Phase 35** |

---

## 33. Recommended Feature Extension Roadmap

```
PHASE 25: Master Feature Extension Architecture (Approved Baseline)
   │
   ├── [FOUNDATION SPRINT]
   │    ├── PHASE 26: Project Template & Domain Mode Selector
   │    ├── PHASE 27: Hybrid Auto-Snapping Enhancements
   │    └── PHASE 28: Advanced Map Layer Switcher & Reordering
   │
   ├── [TERRAIN & ELEVATION SPRINT]
   │    ├── PHASE 29: Elevation & DEM Subsystem Foundation
   │    └── PHASE 30: Contour Generation, Hillshade & Elevation Profile
   │
   ├── [AGRONOMIC WEATHER SPRINT]
   │    ├── PHASE 31: Open-Meteo Weather Service & Offline Spatial Cache
   │    └── PHASE 32: Agricultural Spraying Window & Feature Weather Snapshots
   │
   └── [FIELD INTELLIGENCE SPRINT]
        ├── PHASE 33: Boundary Geofencing & Proximity Intrusion Alerts
        ├── PHASE 34: Voice Notes & Multi-Media File Attachments
        └── PHASE 35: Afdeling Daily Rainfall Logging Subsystem
```

---

## 34. Architectural Decision Rules Summary

1. **Rule of Stability:** Never modify Core GIS abstractions (`GisFeature`, `Coordinate`, `SpatialSnapEngine`) to accommodate domain-specific requirements.
2. **Rule of Scope:** Every entity, layer, and transaction must be scoped to an explicit `project_id`.
3. **Rule of Storage:** Use `attributes_json` for dynamic properties; create new SQLite tables only for relational, query-heavy entities.
4. **Rule of Autonomy:** Every feature must function 100% offline without mandatory internet connectivity.
5. **Rule of Lifecycle:** Follow the 12-step stage-gate development lifecycle for every phase.

---

## 35. Final Architecture Status

```
================================================================================
FINAL ARCHITECTURE VERDICT: A. READY FOR FEATURE EXTENSION
================================================================================
```

### Architectural Statement:
The architecture of DigiMapper is clean, modular, domain-agnostic, and thoroughly hardened. The boundaries between Core GIS and Domain Extensions are clearly established. DigiMapper is officially certified and **READY FOR FEATURE EXTENSION** starting with **Phase 26 (Project Template & Domain Mode Selector)**.
