# PLANTATION ARCHITECTURE IMPACT & INCREMENTAL EXTENSION AUDIT

**Product:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Inspection Date:** October 2, 2026  
**Auditor:** Antigravity AI Engineering Architecture Subagent  
**Scope:** Architectural Impact Analysis for Plantation Domain Extension  
**Audit Mode:** Strictly Read-Only (Zero Code Alterations, Zero Schema Migrations)  
**Status:** **AUDIT COMPLETE — PLANTATION IMPACT PLAN READY — AWAITING PM APPROVAL**

---

## 1. Executive Summary

This audit determines how **Plantation Domain Capabilities** (such as Estate $\rightarrow$ Afdeling $\rightarrow$ Block hierarchy, plantation infrastructure presets, spatial snapping, crop-specific metadata, and QGIS-compatible spatial exchange) can be layered into DigiMapper **incrementally and non-destructively**.

### Key Conclusions:
1. **Core Architecture Stability:** The current foundation (Flutter Riverpod, `flutter_map 8.3.0`, `TrackDatabase` SQLite migrations V1–V11, `FallbackTileProvider`, `TrackQualityEngine`, `GisFeature` polymorphic adapters, and `GisExportService`) is exceptionally solid and **MUST NOT be refactored or rewritten**.
2. **Non-Destructive Extension:** Plantation features can be added via **pure extension and domain composition**, where `Core GIS` remains independent and the `Plantation Domain` imports from Core GIS without circular dependencies.
3. **Database Impact:** Minimal. Schema V12 can introduce three lightweight relational tables (`estates`, `afdelings`, `blocks`) into `tracks.db` with standard `project_id` foreign keys, without modifying any existing tables (`waypoints`, `field_markings`, `lines`, `areas`, `tracks`).
4. **GeoPackage Positioning:** GeoPackage (`.gpkg`) should be adopted as an **Interchange & Import/Export format**, not as a replacement for DigiMapper's internal SQLite database.
5. **Dynamic Presets & Forms:** The existing `DynamicAttribute` engine (`attributes_json`) and `UnifiedFeatureInspectorSheet` can host all plantation attributes (planting year, block code, road type, culvert condition) without creating a second form builder.

---

## 2. Current Architecture Baseline & Data Flow

```
┌────────────────────────────────────────────────────────────────────────┐
│                        PROJECT / WORKSPACE SCOPE                       │
│  activeProjectProvider (UUID, Name, ProjectStatus, metadataJson)       │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│                        ACTIVE CAPABILITIES & STATE                     │
│  ProjectCapabilities (Derived) | TrackingStats | GeometryEditorState   │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
       ┌────────────────────────────┴────────────────────────────┐
       ▼                                                         ▼
┌──────────────────────────────┐        ┌────────────────────────────────┐
│      GIS FEATURE ADAPTER     │        │       DYNAMIC ATTRIBUTES       │
│  PointGisFeature             │        │  DynamicAttributeValidator     │
│  LineGisFeature              │        │  attributes_json (SQLite)      │
│  PolygonGisFeature           │        │  (Text, Int, Dec, Bool, Date)  │
│  ImportedGisFeature          │        └────────────────────────────────┘
└──────────────┬───────────────┘
               │
               ▼
┌────────────────────────────────────────────────────────────────────────┐
│                   PERSISTENCE & EXPORT SUBSYSTEMS                      │
│  TrackDatabase (tracks.db V11) | GisExportService (GeoJSON/KML/KMZ/CSV)│
└────────────────────────────────────────────────────────────────────────┘
```

---

## 3. Protected Core Audit

The following components represent the **Protected Core** of DigiMapper. They are mature, well-tested across 39 automated test suites, and must remain untouched during plantation domain integration:

| Protected Component | File / Location | Interfaces & Capabilities | Plantation Impact | Change Level | Protected? |
|---|---|---|---|---|---|
| **Map Rendering Engine** | `lib/features/map/presentation/screens/map_screen.dart` | `flutter_map: 8.3.0`, `MapController`, layer stack ordering | None (receives plantation layers as standard `PolygonLayer`, `PolylineLayer`, `MarkerLayer`) | **None** | **YES (PROTECTED)** |
| **Offline Basemap & MBTiles** | `lib/features/map/data/mbtiles_reader.dart`, `mbtiles_builder.dart` | SQLite tile reading, TMS/XYZ coords, metadata extraction | None (reads estate offline basemaps seamlessly) | **None** | **YES (PROTECTED)** |
| **Persistent Tile Cache** | `lib/features/map/data/persistent_tile_cache_store.dart`, `fallback_tile_provider.dart` | SQLite LRU disk cache (`tile_cache.db`), 4-tier fallback | None (caches online tiles during estate surveying) | **None** | **YES (PROTECTED)** |
| **Tracking & Quality Engine** | `lib/features/tracking/domain/services/background_tracking_service.dart`, `track_quality_engine.dart` | Foreground service, SQLite persistence, spike & speed filter | None (records estate road boundary tracks) | **None** | **YES (PROTECTED)** |
| **GisFeature Polymorphism** | `lib/features/gis/domain/models/gis_feature.dart` | `PointGisFeature`, `LineGisFeature`, `PolygonGisFeature` | Reusable (Block becomes `PolygonGisFeature`, TPB becomes `PointGisFeature`) | **Extension** | **YES (PROTECTED)** |
| **Geometry Editor** | `lib/features/gis/domain/providers/geometry_editor_provider.dart` | Vertex drag, midpoint insert, delete, undo/redo stack | Extension point for Snapping | **Adapter** | **YES (PROTECTED)** |
| **Dynamic Attributes** | `lib/features/gis/domain/models/dynamic_attribute.dart` | Typed key-value schema, reserved key guard | Reusable for estate presets | **None** | **YES (PROTECTED)** |
| **Project Isolation** | `lib/features/projects/domain/providers/project_providers.dart`, `project_safety_interlock.dart` | `project_id` foreign keys, safety interlock | Reusable (estates belong to active project) | **None** | **YES (PROTECTED)** |
| **Export Engine** | `lib/features/gis/domain/services/gis_export_service.dart` | GeoJSON, KML, KMZ (with photos), CSV+WKT | Reusable (exports plantation blocks/infrastructure) | **None** | **YES (PROTECTED)** |
| **Tree Mapping AI** | `lib/features/tree_mapping/` | TFLite detector, pass detector, `tree_mapping.db` | Reusable as optional plantation capability | **None** | **YES (PROTECTED)** |

---

## 4. Project Model & Configuration Impact

### 4.1 Comparison: Project Domain & Subtype Modeling

#### OPTION A: Flat Single Enum
```dart
enum ProjectType { general, plantationOilPalm, plantationRubber }
```
- *Pros:* Simple to serialize.
- *Cons:* Rigid; cannot support multi-crop estates or future agricultural types without enum proliferation.

#### OPTION B: Two-Tier Compositional Model (RECOMMENDED)
```dart
enum ProjectDomain { general, plantation }
enum PlantationCropType { oilPalm, rubber, tea, cocoa, other }

class ProjectTemplate {
  final ProjectDomain domain;
  final PlantationCropType cropType;
  final Map<String, dynamic> config;
}
```
- *Pros:* Decouples high-level domain capabilities (Hierarchy, Presets) from specific crop settings (e.g. 9m equilateral triangle palm spacing vs 3m rubber line spacing).
- *Database Compatibility:* `Project.metadataJson` already exists in `tracks.db` (Schema V10). We can store `ProjectTemplate` JSON in `metadataJson` with zero schema changes.

### 4.2 Reusable Capabilities & Feature Flags Pattern

To prevent `if (project.domain == ProjectDomain.plantation)` conditionals from sprawling across UI widgets, introduce a derived Riverpod provider:

```dart
class ProjectCapabilities {
  final bool enablePlantationHierarchy; // Estate -> Afdeling -> Block
  final bool enableInfrastructurePresets; // Roads, Bridges, Drains, TPB
  final bool enableTreeCensus; // AI Palm Tree Counting
  final bool enableSnapping; // Vertex & Edge Snapping
}

final projectCapabilitiesProvider = Provider<ProjectCapabilities>((ref) {
  final project = ref.watch(activeProjectProvider).valueOrNull;
  // Resolves capabilities from project.metadataJson or project template
  if (project?.isPlantation == true) {
    return ProjectCapabilities.plantation(project.cropType);
  }
  return ProjectCapabilities.general();
});
```

---

## 5. Plantation Hierarchy Architecture (Estate $\rightarrow$ Afdeling $\rightarrow$ Block)

### 5.1 Architecture Options Evaluation

```
┌────────────────────────────────────────────────────────┐
│                        ESTATE                          │
│   id, project_id, estate_code, name, total_area_ha     │
└──────────────────────────┬─────────────────────────────┘
                           │ 1:N
                           ▼
┌────────────────────────────────────────────────────────┐
│                       AFDELING                         │
│   id, estate_id, afdeling_code, name, division_head    │
└──────────────────────────┬─────────────────────────────┘
                           │ 1:N
                           ▼
┌────────────────────────────────────────────────────────┐
│                        BLOCK                           │
│   id, afdeling_id, block_code, planting_year, crop,   │
│   polygon_area_id (FK to 'areas' table), area_ha       │
└──────────────────────────┬─────────────────────────────┘
                           │ 1:N (Optional Spatial Link)
                           ▼
┌────────────────────────────────────────────────────────┐
│                     GIS FEATURES                       │
│   (Culverts, Bridges, Drains, Harvesting Paths, TPB)   │
└────────────────────────────────────────────────────────┘
```

#### Evaluation:
- **OPTION A (Pure Relational Tables):** Cleanest relational integrity; foreign keys enforce valid parent-child relationships.
- **OPTION B (Attributes Only):** Storing "Estate" and "Block" as generic strings in `attributes_json` causes typo mismatches, lacks geometry boundary identity for blocks, and prevents aggregate hectare calculations.
- **OPTION C (Hybrid Relational + GisFeature Integration — RECOMMENDED):**
  - `estates`, `afdelings`, `blocks` are lightweight relational tables in SQLite.
  - A `Block` has its boundary geometry linked to an `areas` table row (`PolygonFeature`) or stored directly as a polygon.
  - A `Block` implements `GisFeature` (via `PolygonGisFeature`), allowing it to appear on Map Canvas, Data Hub, and GIS Exporters with zero custom code.
  - Other GIS features (infrastructure, points) link to a Block via optional `block_id` or spatial containment.

---

## 6. Database & Migration Impact Analysis

### 6.1 Database Strategy: `tracks.db` Schema V12 (Minimal DB Impact)

- **Do NOT create `plantation.db`:** Creating a separate database fragments transactions, breaks foreign keys to `projects` and `areas`, and complicates project backup/export.
- **Schema V12 Extension:** Add 3 tables to `tracks.db` during a standard SQLite migration:

```sql
-- Migration V12 (Additive & Non-Destructive)
CREATE TABLE IF NOT EXISTS estates (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL,
  code TEXT NOT NULL,
  name TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  metadata_json TEXT,
  FOREIGN KEY (project_id) REFERENCES projects (id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS afdelings (
  id TEXT PRIMARY KEY,
  estate_id TEXT NOT NULL,
  project_id TEXT NOT NULL,
  code TEXT NOT NULL,
  name TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (estate_id) REFERENCES estates (id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS blocks (
  id TEXT PRIMARY KEY,
  afdeling_id TEXT NOT NULL,
  project_id TEXT NOT NULL,
  code TEXT NOT NULL,
  planting_year INTEGER,
  crop_type TEXT,
  area_feature_id INTEGER, -- FK to 'areas.id' for polygon geometry
  boundary_points_json TEXT,
  area_ha REAL,
  sph_target INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  attributes_json TEXT,
  FOREIGN KEY (afdeling_id) REFERENCES afdelings (id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_estates_project ON estates (project_id);
CREATE INDEX IF NOT EXISTS idx_afdelings_project ON afdelings (project_id);
CREATE INDEX IF NOT EXISTS idx_blocks_project ON blocks (project_id);
```

*Existing tables (`waypoints`, `field_markings`, `lines`, `areas`, `tracks`, `imported_layers`) require zero modifications.*

---

## 7. `GisFeature` & Dynamic Attributes Impact

### 7.1 Polymorphic Compatibility
- A plantation `Block` seamlessly maps to `PolygonGisFeature`.
- Plantation infrastructure lines (Main Road, Collection Road, Harvesting Path, Primary Drain) map to `LineGisFeature`.
- Plantation point assets (Bridge, Culvert, TPB / Fruit Collection Point, Gate) map to `PointGisFeature`.
- Because `GisFeature` is polymorphic, the **Unified Feature Inspector**, **Attribute Editor**, **Data Hub**, and **GIS Exporters** will display and manipulate plantation entities immediately without rewriting UI widgets.

### 7.2 Preset Attribute Catalog
Plantation presets utilize the existing `attributes_json` column by pre-populating standard attributes:

```
┌────────────────────────────────────────────────────────┐
│               PLANTATION PRESET CATALOG                │
├────────────────────────────────────────────────────────┤
│ • Block: blockCode, plantingYear, cropType, SPH_target │
│ • Road: roadClass (Main/Collection), width_m, surface  │
│ • Bridge: bridgeType, span_meters, load_capacity_ton   │
│ • Culvert: diameter_cm, condition (Good/Broken), pipe  │
│ • Drain: drainType (Primary/Secondary), width_m, depth │
│ • TPB: tpbNumber, platformArea_m2, capacity_tons       │
└────────────────────────────────────────────────────────┘
```

---

## 8. Geometry Editor & Snapping Engine Architecture

### 8.1 Snapping Integration Point
The current [GeometryEditorNotifier](file:///d:/Project_Apps/digi_mapper/lib/features/gis/domain/providers/geometry_editor_provider.dart) updates coordinates via `updateDraggingVertex(LatLng newLatLng)`.

A pure **Spatial Snapping Service** can be inserted directly at this junction:

```
User Drag Event (Screen Coordinate)
               ↓
Convert to LatLng (Camera Projection)
               ↓
SnappingService.snapToNearest(
  target: rawLatLng,
  sources: [Block Boundaries, Existing Road Vertices, Waypoints],
  tolerancePixels: 20.0,
  mapCamera: mapController.camera
)
               ↓
GeometryEditorNotifier.updateDraggingVertex(snappedLatLng)
```

- **Core Reusability:** The `SnappingService` is a general GIS tool (useful for both general GIS and plantation mapping).
- **Zero Refactoring:** `GeometryEditorNotifier` remains intact; it simply passes coordinates through the snapping service when snapping is toggled on.

---

## 9. GeoPackage (`.gpkg`) Architectural Positioning

### 9.1 Strategic Decision: **Interchange Format, NOT SQLite Replacement**

| Evaluation Criterion | SQLite Master (`tracks.db`) | OGC GeoPackage (`.gpkg`) |
|---|---|---|
| **Primary Role** | **Internal Mobile App Database** | **Import / Export Interchange Format** |
| **Flutter Plugin Compatibility** | 100% native compatibility with `sqflite` | Requires specialized binary C extensions for SQLite SpatiaLite triggers |
| **Performance on Device** | Extremely high (tuned indexes, lightweight) | Heavier metadata overhead for standard CRUD |
| **QGIS / ArcGIS Compatibility** | Requires GeoJSON/KML/Shapefile export | **100% Native 1-click import into QGIS** |
| **Migration Risk** | Zero risk (standard table additions) | High risk if replacing primary database |

**Recommendation:** Retain `tracks.db` as DigiMapper's internal database. Implement a dedicated `GeoPackageExportService` and `GeoPackageImportService` that bundles layers, tables, and geometries into standard `.gpkg` files for seamless desktop GIS interoperability.

---

## 10. Dependency & Coupling Analysis

To preserve clean architecture, all dependencies must flow in one direction:

```
┌────────────────────────────────────────────────────────┐
│                   CORE GIS MODULES                     │
│  (Map Engine, GisFeature, Geometry Editor, Attributes) │
└──────────────────────────▲─────────────────────────────┘
                           │ Depends on Core GIS
                           │ (NO reverse dependencies)
┌──────────────────────────┴─────────────────────────────┐
│                  PLANTATION DOMAIN                     │
│  (Estates, Afdelings, Blocks, Presets, Hierarchy)      │
└────────────────────────────────────────────────────────┘
```

- **Rule 1:** `Core GIS` must never import `features/plantation/`.
- **Rule 2:** `Plantation` models implement or wrap `GisFeature`.
- **Rule 3:** UI components render plantation presets using generic `ProjectCapabilities` flags.

---

## 11. Incremental Implementation Roadmap

```
PHASE 18 (Planned)
├── Schema V12 (estates, afdelings, blocks tables)
├── Plantation Models & Hierarchy Repositories
└── ProjectCapabilities & Template Provider

PHASE 19 (Planned)
├── Plantation Infrastructure Presets (Roads, Bridges, Drains, TPB)
├── Pre-populated Dynamic Attributes
└── Map Canvas Plantation Legend & Layer Grouping

PHASE 20 (Planned)
├── Core Spatial Snapping Engine (Vertex & Edge Snapping)
└── Snapping Integration in Geometry Editor & Polygon Marking

PHASE 21 (Planned)
├── Pure Dart Binary Shapefile Parser (.shp + .dbf)
└── GeoPackage (.gpkg) Lossless Export/Import Engine
```

---

## FINAL STATUS

**AUDIT COMPLETE — PLANTATION IMPACT PLAN READY — AWAITING PM APPROVAL**
