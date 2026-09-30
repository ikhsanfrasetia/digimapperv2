# PHASE 3: ADVANCED GIS ARCHITECTURE REFINEMENT

**Application:** GeoTrack (`avenza_style`)  
**Date:** 2026-09-29  
**Status:** DRAFT / ARCHITECTURE REFINEMENT REVIEW  
**Mode:** READ-ONLY / DESIGN SPECIFICATION ONLY (ZERO CODE CHANGES)  

---

## 1. Context & Architectural Rationale

Following the audit of Phase 3 and the complete verification of the Phase 2 Project/Workspace baseline (Phase 2A through 2E PASS with 41/41 automated tests), this document establishes the **formal architecture decisions** for Phase 3 (Advanced GIS).

The primary architectural mandate is:
> **Preserve the integrity of Phase 2 Project Isolation.**  
> Advanced GIS capabilities must build seamlessly on top of existing project-scoped SQLite repositories without breaking existing entities, introducing destructive database rewrites, or degrading offline reliability.

---

## 2. Existing Architecture Audit Findings

### Core Data Models & Persistence:
1. **Point Entities:** Split into [Waypoint](file:///d:/Project_Apps/avenza_style/lib/features/markers/domain/models/waypoint.dart) (`waypoints` table) and [FieldMarking](file:///d:/Project_Apps/avenza_style/lib/features/markers/domain/models/field_marking.dart) (`field_markings` & `field_marking_photos` tables). Both store latitude, longitude, category, and metadata with `project_id`.
2. **Linear Entities:** [LineFeature](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/models/line_feature.dart) (`lines` table) stores point coordinates encoded as comma-separated or JSON strings.
3. **Polygon Entities:** [PolygonFeature](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/models/polygon_feature.dart) (`areas` table) stores boundary coordinates and hole arrays.
4. **Imported GIS Layers:** [ImportedMapLayer](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/models/imported_map_layer.dart) (`imported_layers` table) stores layer metadata and file paths; vector geometries (`MapVectorFeatures`) and attributes are parsed on demand.
5. **GPS Tracks:** [Track](file:///d:/Project_Apps/avenza_style/lib/features/tracking/domain/models/track.dart) (`tracks` and `track_points` tables) stores continuous movement breadcrumbs.

---

## 3. Decision A — GisFeature Abstraction

### Evaluated Options:
- **Option A (Pure Domain Interface / Adapter):** Wrap existing models in a runtime interface without altering any database tables.
- **Option B (Canonical Replacement):** Deprecate `Waypoint`, `FieldMarking`, `LineFeature`, `PolygonFeature` and replace them with a single monolithic `GisFeature` table and class.
- **Option C (Hybrid Polymorphic Adapter Pattern — RECOMMENDED):** Keep existing specialized SQLite tables and models intact, but introduce a polymorphic domain layer `GisFeature` with concrete wrappers (`PointGisFeature`, `LineGisFeature`, `PolygonGisFeature`, `ImportedGisFeature`).

### Decision: **OPTION C (HYBRID POLYMORPHIC ADAPTER)**

```mermaid
classDiagram
    class GisFeature {
        <<interface>>
        +String id
        +String projectId
        +GisGeometryType geometryType
        +String name
        +String? category
        +String? description
        +DateTime createdAt
        +DateTime? updatedAt
        +Map<String, dynamic> attributes
        +GisFeatureStyle style
        +List<LatLng> getCoordinates()
        +LatLngBounds getBounds()
    }

    class PointGisFeature {
        -Waypoint? waypointRef
        -FieldMarking? fieldMarkingRef
        +List<String> photoPaths
    }

    class LineGisFeature {
        -LineFeature lineRef
        +double lengthMeters
    }

    class PolygonGisFeature {
        -PolygonFeature polygonRef
        +double areaHectares
        +double perimeterMeters
    }

    class ImportedGisFeature {
        -MapVectorPolygon? polygonItemRef
        -String sourceLayerId
        +Map<String, dynamic> rawProperties
    }

    GisFeature <|.. PointGisFeature
    GisFeature <|.. LineGisFeature
    GisFeature <|.. PolygonGisFeature
    GisFeature <|.. ImportedGisFeature
```

### Rationale & Impact:
- **Zero Risk of Data Loss:** Existing tables (`waypoints`, `field_markings`, `lines`, `areas`) remain 100% untouched in structure.
- **No Monolithic Migration:** Eliminates the catastrophic risk of migrating millions of field survey records into a single raw table.
- **Unified UI Operation:** The **Feature Inspector**, **Geometry Editor**, and **Export Engine** interact exclusively with `GisFeature`, achieving 100% UI consistency.
- **Project Isolation:** Every wrapper inherits `projectId` from its underlying model.

---

## 4. Decision B — Dynamic Attribute Architecture

### Design Specifications:

1. **Storage Location:** Stored directly inside the feature table as a non-breaking `attributes TEXT DEFAULT '{}'` JSON column in `tracks.db` (Schema v11).
2. **Feature vs Layer Ownership:**
   - **Feature-level:** Attributes are stored per feature instance (`Map<String, dynamic>`).
   - **Layer-level Schema (Optional Template):** Layers can define an optional `AttributeSchema` containing field definitions (name, type, options, default value).
3. **Data Types Supported:**
   - `string`: Free text.
   - `number`: Integer or double (e.g., pH tanah, jumlah pohon).
   - `boolean`: Yes/No checkbox.
   - `date`: ISO-8601 Date picker.
   - `dropdown`: Selectable enum from predefined options.
4. **Imported Layer Attribute Preservation:**
   - Imported GeoJSON properties, Shapefile DBF fields, and KML ExtendedData are loaded as read-only attribute maps in `ImportedGisFeature`.
5. **Inspector Display & Editing:**
   - Feature Inspector renders attributes in a structured key-value grid.
   - Tapping an editable attribute opens the `EditAttributeDialog` with type-safe input controls.
6. **Export Mapping:** Serialized directly into GeoJSON `properties`, KML `<ExtendedData>`, and Shapefile DBF fields.

---

## 5. Decision C — Imported Feature → Native Feature Conversion

### Evaluated Approaches:
- `MOVE` (Destructive): Deletes the feature from the imported file and creates a native feature. *(REJECTED: Destructive, risks corrupting read-only files).*
- `COPY` (Non-destructive — **RECOMMENDED**): Extracts the geometry and attributes from the imported layer, stamps `project_id = activeProjectId`, and writes a new row into `areas`, `lines`, or `waypoints`.

### Decision: **COPY (NON-DESTRUCTIVE)**

```
CONVERSION TRANSACTION WORKFLOW
[Imported Vector Layer]
       ↓ User selects feature on map
[Feature Inspector] -> Tap [Konversi ke Fitur Proyek]
       ↓
[Conversion Engine]
  ├─ 1. Reads LatLng geometry from ImportedMapLayer features
  ├─ 2. Extracts all properties -> maps to native attributes JSON
  ├─ 3. Injects activeProjectId
  ├─ 4. Generates unique feature ID (e.g., 'poly-conv-1719820000')
  ├─ 5. Executes SQLite INSERT inside atomic transaction
       ↓
[Native Table] -> Inserted into 'areas' / 'lines' / 'waypoints'
       ↓
[State Update] -> Invalidate areasProvider / linesProvider
       ↓
[UI Refresh] -> Converted feature appears as editable native asset
       (Original Imported Layer remains completely unaltered)
```

### Rollback & Safety:
- If insertion fails, the SQLite transaction is rolled back; the imported layer remains intact.
- A metadata property `converted_from_layer_id` is stamped in the attributes for provenance tracking.

---

## 6. Decision D — GIS Export Strategy

### Architecture & Format Matrix

| Export Scope | GeoJSON (`.geojson`) | KML (`.kml`) | KMZ (`.kmz`) | GPX (`.gpx`) |
|---|---|---|---|---|
| **Single Feature** | Single Feature JSON | Single Placemark KML | Placemark + Photos ZIP | Single Waypoint / Track |
| **Layer Level** | FeatureCollection | Document with Folders | Bundled Layer + Media | Route / Track GPX |
| **Active Project** | Full Project GeoJSON | Multi-Folder KML | Full Project KMZ + Photos | All Project Waypoints/Tracks |

### Export Engine Design:
1. **Engine Architecture:** Centralized domain service `GisExportService` consuming `List<GisFeature>` and producing raw string or byte streams.
2. **Coordinate Reference System:** Always exported in **WGS84 (EPSG:4326)** coordinates (`[longitude, latitude, altitude]`).
3. **Styling Support:**
   - KML/KMZ: Encodes `<Style><LineStyle><color>` (AABBGGRR) and `<PolyStyle><fill>`.
   - GeoJSON: Encodes standard `stroke`, `stroke-width`, `fill`, `fill-opacity` properties.
4. **Photo Bundling in KMZ:**
   - Reads image paths from `field_marking_photos`.
   - Compresses photos to 1080p in a background isolate.
   - Archives KML doc + `files/photo_xxx.jpg` into `.kmz` using `package:archive`.
5. **100% Offline Generation:** Files are written to device `Downloads` or `Documents/GeoTrack/Exports/` directory without network calls.

---

## 7. Post-Save Geometry Editing Architecture

```mermaid
stateDiagram-v2
    [*] --> IDLE: Map in Navigation Mode
    IDLE --> FEATURE_SELECTED: Tap Line or Polygon
    FEATURE_SELECTED --> INSPECTING: Open Feature Inspector
    FEATURE_SELECTED --> GEOMETRY_EDIT_MODE: Tap [Edit Geometri]
    
    state GEOMETRY_EDIT_MODE {
        [*] --> BUFFER_LOADED: Clone coordinates to buffer
        BUFFER_LOADED --> VERTEX_DRAGGING: Drag handle
        VERTEX_DRAGGING --> BUFFER_LOADED: Release & recalculate
        BUFFER_LOADED --> VERTEX_ADDED: Tap midpoint '+'
        BUFFER_LOADED --> VERTEX_DELETED: Long press vertex
        BUFFER_LOADED --> UNDO_EXECUTED: Tap Undo
        BUFFER_LOADED --> REDO_EXECUTED: Tap Redo
    }

    GEOMETRY_EDIT_MODE --> VALIDATION: Tap [Simpan Perubahan]
    VALIDATION --> SAVED: PolygonValidator.isSimple() == true
    VALIDATION --> INVALID: Self-intersection detected (Show error)
    INVALID --> BUFFER_LOADED: Correct geometry
    
    SAVED --> IDLE: SQLite UPDATE & Invalidate Providers
    GEOMETRY_EDIT_MODE --> IDLE: Tap [Batal] (Discard buffer)
```

### Safety & Concurrency Rules:
- **Map Gesture Disabling:** When a vertex handle is being dragged, `MapOptions.interactionOptions` sets `flags = InteractiveFlag.none` to prevent accidental canvas panning.
- **Self-Intersection Guard:** If a polygon vertex move causes self-intersection, the boundary stroke turns **Red**, area calculation displays `INVALID`, and the Save button is disabled.
- **Interlock Protection:** `ProjectSafetyInterlock` blocks project switching while `GeometryEditorState.isActive` is true.

---

## 8. Feature Inspector Architecture

### Modal Bottom Sheet Layout (`GisFeatureInspectorSheet`)

```
+-------------------------------------------------------------------+
|  [Icon]  BLOK TANAM A-12                     [Badge: AFDELING I]  |
|  Proyek: Kebun Sei Putih • Tipe: Poligon Area                     |
+-------------------------------------------------------------------+
|  SPATIAL METRICS:                                                 |
|  Luas: 24.50 Ha (245,000 m²)       Keliling: 2,140 m              |
|  Centroid: 3.582100° N, 98.672300° E  |  Jumlah Titik: 14 Vertices|
+-------------------------------------------------------------------+
|  ATRIBUT FITUR:                                     [+ Tambah]    |
|  • Tahun Tanam    : 2018                                          |
|  • Varietas       : Marihat DxP                                   |
|  • Status Lahan   : Menghasilkan (TM-6)                           |
|  • Catatan        : Drainase perlu pembersihan di sisi barat     |
+-------------------------------------------------------------------+
|  FOTO DOKUMENTASI (2 Foto):                                       |
|  [ Foto 1 Thumb ]   [ Foto 2 Thumb ]                              |
+-------------------------------------------------------------------+
|  [ Edit Geometri ]  [ Edit Atribut ]  [ Fokus ]  [ Navigasi ]     |
|  [ Ekspor Feature ] [ Hapus Fitur  ]                              |
+-------------------------------------------------------------------+
```

---

## 9. Layer Architecture & Z-Index Persistence

### Storage Specification:
- Add `z_index INTEGER DEFAULT 0` column to `imported_layers` table in `tracks.db`.
- Vector and GeoPDF layers are queried sorted by `ORDER BY z_index ASC, id ASC`.

### Layer Stacking Rules:
1. **Base Tiles:** Always rendered at the bottom (Z: 0).
2. **Terrain Shaded Relief & Contours:** Rendered above base tiles (Z: 100-200).
3. **GeoPDF Raster Overlays:** Rendered above terrain (Z: 300-399).
4. **Imported Vector Layers:** Rendered according to user `z_index` order (Z: 400-599).
5. **Native Digitized Features:** Rendered above imported vectors (Z: 600-699).
6. **GPS Tracks & Waypoints:** Rendered on top (Z: 700-800).
7. **Interactive HUDs & Location Marker:** Always on top (Z: 900+).

---

## 10. Project Isolation Matrix

| Operation | Project Context Source | Enforcement Point | Safety Interlock Rule |
|---|---|---|---|
| **Point Creation (+ TITIK)** | `activeProjectIdProvider` | Injected into `Waypoint` / `FieldMarking` | Guarded |
| **Geometry Edit (Line/Poly)** | Active feature `projectId` | Verified against `activeProjectId` | **Blocks project switch during edit** |
| **Attribute Edit** | Active feature `projectId` | Scoped SQLite `UPDATE` | Guarded |
| **Feature Deletion** | Active feature `projectId` | `deleteAreaScoped(id, projectId)` | Verified |
| **Layer Reorder (Z-Index)** | `activeProjectIdProvider` | `UPDATE imported_layers SET z_index = ? WHERE project_id = ?` | Scoped to active project |
| **Layer Conversion (Copy)** | `activeProjectIdProvider` | Destination stamped with active `projectId` | Atomic SQLite transaction |
| **GIS Export** | `activeProjectIdProvider` | Queries features `WHERE project_id = ?` | Strict isolation (No leak) |

---

## 11. Database Impact Analysis

| Sub-Phase | DB Change? | Table Affected | Column Added / Altered | Migration Required? | Risk Level |
|---|---|---|---|---|---|
| **Phase 3A** | **NO** | None | None | No migration needed | **Zero** |
| **Phase 3B** | **NO** | `lines`, `areas` | Uses existing `points` column updates | No migration needed | **Low** |
| **Phase 3C** | **YES** | `waypoints`, `field_markings`, `lines`, `areas` | `attributes TEXT DEFAULT '{}'` | `tracks.db` v10 -> v11 | **Low (Additive)** |
| **Phase 3D** | **YES** | `imported_layers` | `z_index INTEGER DEFAULT 0` | Included in v11 | **Low (Additive)** |
| **Phase 3E** | **NO** | None (Export reads existing DB) | None | No migration needed | **Zero** |
| **Phase 3F** | **NO** | Uses native tables | None | No migration needed | **Zero** |

---

## 12. Backward Compatibility Guarantees

1. **Existing Legacy Data:** All rows created in Phase 1, Phase 2A, 2B, 2C, 2D, and 2E will load seamlessly. When `attributes` column is null or empty, it defaults to `{}`.
2. **Schema Upgrade Safety:** Upgrading `tracks.db` from v10 to v11 uses non-destructive `ALTER TABLE ADD COLUMN` statements. No tables will be dropped or recreated.
3. **Automated Migration Test:** An automated test will verify that existing waypoints, markings, lines, polygons, and tracks maintain identical values after v11 migration.

---

## 13. Testing Architecture

```
+-------------------------------------------------------------------------------+
|                       PHASE 3 TEST ARCHITECTURE SUITE                         |
+-------------------------------------------------------------------------------+
| 1. Unit Tests:                                                                |
|    - GisFeature polymorphic model serialization & coordinate extraction.      |
|    - Dynamic attribute JSON parser with type checking.                        |
|    - Geodesic vertex insertion, dragging, and area recalculation.            |
|    - PolygonValidator self-intersection detection under vertex edits.         |
|    - KML/KMZ and GeoJSON export XML/JSON syntax compliance.                   |
+-------------------------------------------------------------------------------+
| 2. Widget Tests:                                                              |
|    - PointCreatorSheet rendering all 4 creation modes.                        |
|    - GisFeatureInspectorSheet rendering spatial metrics & attributes grid.   |
|    - GeometryEditorHud button states (Undo, Redo, Save, Cancel).              |
|    - LayerManagerSheet ReorderableListView drag operations.                   |
+-------------------------------------------------------------------------------+
| 3. Integration & Round-Trip Tests:                                           |
|    - Create Polygon -> Save -> Re-open in Editor -> Drag vertex -> Save.     |
|    - Import GeoJSON -> Convert polygon to native -> Edit vertices -> Export.  |
|    - Database Migration test (v10 -> v11) with data preservation.             |
|    - Project Isolation test: Export Project A excludes Project B data.        |
+-------------------------------------------------------------------------------+
```

---

## 14. Risk Matrix

| Risk Item | Likelihood | Impact | Mitigation Strategy | Detection | Rollback Plan |
|---|---|---|---|---|---|
| **Gesture Clash during Drag** | Medium | High | Lock map canvas (`InteractiveFlag.none`) on pointer down over handle. | Widget gesture tests | Re-enable canvas pan on pointer up |
| **Self-Intersecting Polygon** | Medium | High | Validate geometry on every drag frame; block Save button if invalid. | `PolygonValidator` unit tests | Revert vertex to last valid position |
| **Migration Failure (v10->v11)**| Low | Critical | Use `ALTER TABLE ADD COLUMN` inside transaction; test on old v10 fixture. | Migration test suite | SQLite transaction rollback |
| **Export Memory Overhead** | Low | Medium | Compress KMZ photos in background isolate with downscaled resolutions. | KMZ export test | Export KML without photos fallback |

---

## 15. Final Scope for Sub-Phase 3A

To guarantee safety and prevent scope overload, **Sub-Phase 3A** is deliberately scoped to:

### Sub-Phase 3A Scope:
1. **`GisFeature` Domain Abstraction:** Implement polymorphic interfaces and adapters (`PointGisFeature`, `LineGisFeature`, `PolygonGisFeature`, `ImportedGisFeature`).
2. **Consolidated Point Workflow (`+ TITIK`):** Implement the 4-in-1 modal point creation sheet (`PointCreatorSheet`):
   - Titik GPS Cepat (Instant GNSS capture).
   - Titik Koordinat Manual (Lat/Lon or UTM input).
   - Titik + Foto Lapangan (Camera with GPS watermark).
   - Titik dari Peta (Crosshair tap).
3. **Zero Database Changes in 3A:** Uses existing `waypoints` and `field_markings` tables.
4. **Comprehensive Automated Tests:** 100% test coverage for 3A models and widgets.

---

## 16. Final Architecture Decisions

```
=================================================================================
                          FINAL ARCHITECTURE DECISIONS
=================================================================================

A. GisFeature Abstraction:
   DECISION: OPTION C (HYBRID POLYMORPHIC ADAPTER).
   Rationale: Keeps existing Phase 2 tables and models intact while providing
   a uniform polymorphic interface for Inspector, Geometry Editor, and Export.

B. Dynamic Attributes:
   DECISION: Non-destructive JSON column ('attributes TEXT DEFAULT {}') in v11.
   Rationale: Allows flexible schema-less key-value fields per feature without
   complex EAV tables or breaking migrations.

C. Imported Feature -> Native Feature Conversion:
   DECISION: NON-DESTRUCTIVE COPY.
   Rationale: Preserves imported source file integrity while creating an
   independent, editable native asset stamped with activeProjectId.

D. GIS Export Engine:
   DECISION: Multi-format (GeoJSON, KML, KMZ with photos, GPX) generated 100% offline.
   Rationale: Supports desktop GIS interop (QGIS, ArcGIS, Google Earth) and field sharing.

E. Post-Save Geometry Editing:
   DECISION: Full interactive vertex editor with map pan lock & self-intersection guard.
   Rationale: Gives mobile users CAD-level boundary correction capability in the field.

F. Layer Ordering:
   DECISION: Persistent z_index column in imported_layers table (tracks.db v11).
   Rationale: Guarantees user-configured layer stacking order survives app restarts.

G. Phase 3A Final Scope:
   DECISION: GisFeature Abstraction + Consolidated Point Creator (+ TITIK).
   Rationale: Safe, modular starting point with zero database schema changes.
=================================================================================
```

---

## 17. Acceptance Criteria for Phase 3A

- [ ] `GisFeature` interface and wrappers (`PointGisFeature`, `LineGisFeature`, `PolygonGisFeature`, `ImportedGisFeature`) implemented and unit tested.
- [ ] Tapping `+ TITIK` on Map Bottom Dock opens the 4-in-1 `PointCreatorSheet`.
- [ ] All 4 point modes (GPS Cepat, Koordinat Manual, Foto Lapangan, Titik Peta) save successfully with active `project_id`.
- [ ] Existing `Waypoint` and `FieldMarking` records remain 100% functional and backward-compatible.
- [ ] 100% of Phase 1 and Phase 2 test suites pass with 0 regressions.
- [ ] `flutter analyze lib/` returns 0 errors.

---

**Execution Status:** STOPPED. Zero code modifications performed. Ready for Project Manager review and approval.
