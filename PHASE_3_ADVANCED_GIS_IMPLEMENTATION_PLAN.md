# PHASE 3: ADVANCED GIS AUDIT & IMPLEMENTATION PLAN

**Application:** GeoTrack (`avenza_style`)  
**Date:** 2026-09-29  
**Status:** DRAFT / PENDING PM APPROVAL  
**Mode:** AUDIT & IMPLEMENTATION PLANNING ONLY (ZERO CODE CHANGES)  

---

## 1. Executive Summary

With the successful completion and verification of **Phase 2 (Project / Workspace Architecture)** across Sub-Phases 2A through 2E, GeoTrack possesses a resilient, project-scoped domain foundation. Every spatial entity, background tracking stream, AI tree detection session, and imported vector layer is strictly bound to an active project with zero cross-project data leakage and 100% offline persistence.

**Phase 3 (Advanced GIS)** elevates GeoTrack from a structured survey collection tool into a comprehensive, professional-grade **Mobile GIS Digitizing & Spatial Analysis Platform**.

### Core Pillars of Phase 3:
1. **Unified Feature Abstraction & Consolidated Point Workflow:** Eliminate architectural fragmentation between `Waypoint`, `FieldMarking`, `LineFeature`, and `PolygonFeature` while preserving domain specifics (e.g., photo watermarking).
2. **Post-Save Geometry & Vertex Editing:** Enable true in-field CAD/GIS geometry modification (select saved feature -> edit vertices -> add/drag/delete vertex -> undo/redo -> save/cancel).
3. **Dynamic Attribute Management & Unified Feature Inspector:** Support user-defined key-value attributes and deep inspection of both native digitized features and imported GIS vector properties.
4. **Advanced Layer Management & Visual Styling:** Implement layer re-ordering, group management, visibility toggling, custom color palettes, and attribute label styling.
5. **Multi-Format GIS Export Engine:** Extend export capabilities beyond tracks to include native KML, KMZ, GeoJSON, and GPX exports per layer, per project, and per feature.
6. **Round-Trip GIS Workflow:** Guarantee seamless `Import -> Render -> Inspect -> Edit -> Save -> Export` cycles.
7. **Strict Separation between Measurement & Digitizing:** Formalize temporary spatial calculations (Measurement HUD) vs permanent GIS records (Digitizing HUD).

---

## 2. Phase 2 Baseline & Context

Phase 2 established the following operational baseline:
- **`tracks.db` (Schema v10):** All tables (`projects`, `waypoints`, `field_markings`, `lines`, `areas`, `tracks`, `track_points`, `imported_layers`) have foreign key `project_id`.
- **`tree_mapping.db` (Schema v2):** `tree_mapping_sessions` has `project_id`.
- **Single Source of Truth:** `activeProjectProvider` controls project context across Riverpod providers.
- **Safety Interlock:** `ProjectSafetyInterlock` blocks project switching during active tracking, AI census, and polygon drawing.
- **Automated Validation:** 41/41 automated tests pass; `flutter analyze lib/` has 0 errors; APK debug build compiles cleanly in 34.8s.

> [!IMPORTANT]
> Phase 3 will strictly build upon the Phase 2 project isolation architecture. All new GIS features, editing sessions, attribute updates, and layer configurations **must** retain `project_id` scoping at the database query level.

---

## 3. Existing GIS Feature Inventory

| GIS Feature | Source Path | Model Class | Storage / DB Table | Provider | CRUD Capabilities | Known Limitations |
|---|---|---|---|---|---|---|
| **Waypoint** | `lib/features/markers/` | [Waypoint](file:///d:/Project_Apps/avenza_style/lib/features/markers/domain/models/waypoint.dart) | `waypoints` (`tracks.db`) | `waypointsProvider` | Create, Read, Update, Delete | No custom dynamic attributes; separate from Field Markings. |
| **Field Mark** | `lib/features/markers/` | [FieldMarking](file:///d:/Project_Apps/avenza_style/lib/features/markers/domain/models/field_marking.dart) | `field_markings`, `field_marking_photos` | `fieldMarkingsProvider` | Create, Read, Update, Delete | Separate UI and model from Waypoints despite both being Point geometries. |
| **Line Feature** | `lib/features/gis/` | [LineFeature](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/models/line_feature.dart) | `lines` (`tracks.db`) | `linesProvider` | Create, Read, Delete | **No post-save vertex editing**; limited to static name/category/color. |
| **Polygon / Area** | `lib/features/gis/` | [PolygonFeature](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/models/polygon_feature.dart) | `areas` (`tracks.db`) | `areasProvider`, `polygonMarkingProvider` | Create, Read, Delete | **No post-save vertex editing**; vertex editing only exists in pre-save draft mode. |
| **Measurement (Distance/Area)** | `lib/features/gis/` | [MeasurementState](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/models/measurement_state.dart) | In-Memory Transient | `measurementProvider` | Temporary calculation | Does not save to database (by design). |
| **Imported Vector (GeoJSON/KML/KMZ/SHP)** | `lib/features/map/`, `lib/features/import/` | [ImportedMapLayer](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/models/imported_map_layer.dart) | `imported_layers` (`tracks.db`) + local file | `importedLayersProvider` | Create, Read, Delete, Style Update | Read-only geometries; **cannot edit individual vertices of imported layers**. |
| **Imported GeoPDF** | `lib/features/geopdf/` | [ImportedMapLayer](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/models/imported_map_layer.dart) | `imported_layers` (`tracks.db`) + local PDF | `importedLayersProvider` | Create, Read, Delete | Raster georeferenced page; immutable geometry. |
| **GPS Track** | `lib/features/tracking/` | [Track](file:///d:/Project_Apps/avenza_style/lib/features/tracking/domain/models/track.dart) | `tracks`, `track_points` (`tracks.db`) | `tracksProvider`, `trackingStatsProvider` | Create, Read, Update, Delete | Linear stream; post-save vertex editing not supported. |
| **AI Tree Census** | `lib/features/tree_mapping/` | `TreeMappingSession`, `TreeMappingRecord` | `tree_mapping_sessions`, `tree_mapping_records` | `treeMappingSessionsProvider` | Create, Read, Delete | AI detections are point observations linked to sessions. |

---

## 4. Current Architecture Breakdown

```mermaid
graph TD
    subgraph UI_Presentation [Presentation Layer]
        MapScreen[MapScreen / FlutterMap Canvas]
        DataHub[DataHubScreen]
        LayerManager[LayerManagerSheet]
        PointDialogs[WaypointDialog / QuickMarkDialog]
        DigitizingHUD[PolygonMarkingHud / SaveFeatureDialog]
        MeasurementHUD[MeasurementHud]
    end

    subgraph State_Providers [State Management Layer - Riverpod]
        ActiveProj[activeProjectIdProvider]
        PMProvider[polygonMarkingProvider]
        MeasProvider[measurementProvider]
        GISProv[linesProvider / areasProvider]
        MarkerProv[waypointsProvider / fieldMarkingsProvider]
        LayerProv[importedLayersProvider]
    end

    subgraph Domain_Services [Domain & GIS Engine]
        GeoJsonServ[GeoJsonService (Parser & Exporter)]
        PolyVal[PolygonValidator]
        GisCalc[GisCalculator / Geodesy]
        SafetyInterlock[ProjectSafetyInterlock]
    end

    subgraph Data_Storage [SQLite Persistence - tracks.db v10]
        T_Projects[(projects)]
        T_Waypoints[(waypoints)]
        T_FieldMarks[(field_markings)]
        T_Lines[(lines)]
        T_Areas[(areas)]
        T_Imported[(imported_layers)]
        T_Tracks[(tracks & track_points)]
    end

    ActiveProj --> GISProv
    ActiveProj --> MarkerProv
    ActiveProj --> LayerProv
    GISProv --> T_Lines & T_Areas
    MarkerProv --> T_Waypoints & T_FieldMarks
    LayerProv --> T_Imported
```

---

## 5. Feature Model Audit & Unification Strategy

### Existing Model Matrix

| Feature Type | Model Class | Geometry Representation | Static Attributes | Custom Dynamic Attributes | Style Properties | Photo Support | Project ID Scoped |
|---|---|---|---|---|---|---|---|
| **Point (Waypoint)** | `Waypoint` | `latitude`, `longitude`, `altitude` | `name`, `description`, `category` | No | Color & Icon via `MarkerCategory` | No | Yes (`project_id`) |
| **Point (FieldMark)** | `FieldMarking` | `latitude`, `longitude`, `altitude` | `title`, `note`, `category`, `heading` | No | Color & Icon via `MarkerCategory` | Yes (`FieldMarkingPhoto`) | Yes (`project_id`) |
| **LineString** | `LineFeature` | `List<LatLng> points` | `name`, `category`, `description` | No | `colorValue`, `strokeWidth` | No | Yes (`project_id`) |
| **Polygon** | `PolygonFeature` | `List<LatLng> points`, `holes` | `name`, `category`, `note` | No | `colorValue`, `borderColorValue`, `strokeWidth`, `opacity` | No | Yes (`project_id`) |
| **Imported Vector** | `MapVectorPolygon` / `Polyline` | `LatLng` list / GeoJSON geometry | Injected from source attributes map | Yes (read-only `Map<String, dynamic>`) | Layer-level or source-level | No | Yes (`project_id`) |

### Architectural Recommendation:
- **Do NOT execute a risky table merge** that collapses all 4 separate tables into a single raw feature table.
- **Implement a Unified Domain Abstraction:** Create a polymorphic `GisFeature` domain interface / wrapper class:
  ```dart
  abstract class GisFeature {
    String get featureId;
    String get projectId;
    GisGeometryType get geometryType; // point, lineString, polygon
    String get name;
    String? get category;
    String? get description;
    DateTime get createdAt;
    DateTime? get updatedAt;
    Map<String, dynamic> get dynamicAttributes;
    GisFeatureStyle get style;
  }
  ```
- This maintains backward compatibility with existing SQLite schemas while allowing the **Feature Inspector**, **Post-Save Geometry Editor**, and **Export Engine** to operate uniformly on all features.

---

## 6. Point Workflow Audit

### Current Fragmentation
Currently, points are split into two completely separate concepts:
1. **Waypoint (`WaypointDialog` / `WaypointDetailSheet`):** Simple navigation landmark without photo capability.
2. **Field Marking (`QuickMarkDialog` / `FieldMarkingDetailSheet`):** Field survey mark with mandatory/optional camera photos and watermarking.

### Target Consolidated Workflow: "+ TITIK"
Unify the entry point under the single button **`+ TITIK`** in the Map Bottom Dock:
```
+ TITIK (Modal Bottom Sheet)
   ├── [1] Titik GPS Cepat (Capture current GNSS fix instantly)
   ├── [2] Titik Koordinat Manual (Input Lat/Lon or UTM manually)
   ├── [3] Titik + Foto Lapangan (Open camera -> geotag & watermark -> capture)
   └── [4] Titik dari Peta (Tap anywhere on map crosshair)
```
- Standardize all point outputs into a unified creation sheet where photo attachments and custom attributes can be added optionally to *any* point.

---

## 7. Line Digitizing Workflow Audit

### Current Capabilities:
- Map tap vertex creation via [MapScreen](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart) when digitizing mode is active.
- Real-time geodesic length calculation (meters/kilometers) via [GisCalculator](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/services/gis_calculator.dart).
- Save dialog with Name, Category, Color selection, and Stroke width.

### Identified Gaps:
- **No Drag Vertex during Line Creation:** Vertices can only be appended at the end or removed with Undo; individual vertices cannot be dragged on the fly.
- **No GPS Vertex Capture:** Cannot drop a vertex at the exact current GNSS position while walking along a canal or road.
- **No Post-Save Vertex Editing:** Once saved, line geometry is permanently locked.

---

## 8. Polygon / Area Digitizing Workflow Audit

### Current Capabilities:
- Checkpoint-based digitizing via [PolygonMarkingNotifier](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/providers/polygon_marking_provider.dart).
- Start, Checkpoint (`CP-01`, `CP-02`), and End marker rendering.
- Pre-save vertex dragging via `dragCheckpoint(index, newLatLng)`.
- Self-intersection validation via [PolygonValidator](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/services/polygon_validator.dart).
- Geodesic area calculation (m² / Hectares) and perimeter calculation.
- Auto-closing polygon capability.

### Identified Gaps:
- **Post-Save Vertex Editing Missing:** Once saved via [SavePolygonDialog](file:///d:/Project_Apps/avenza_style/lib/features/gis/presentation/widgets/save_polygon_dialog.dart), users cannot re-enter the checkpoint editing mode to adjust parcel boundaries.
- **No Vertex Insertion on Existing Edge:** Cannot tap between CP-02 and CP-03 to insert a new vertex.
- **No Hole / Enclave Creation UI:** Inner rings (holes) are supported in data structure but cannot be digitized via UI.

---

## 9. Post-Save Geometry Editing Audit

### Gap Matrix

| Feature Type | Select on Map | Open Detail | Enter Edit Mode | Drag Vertex | Add Vertex on Edge | Delete Vertex | Undo / Redo | Save Geometry | Cancel Changes |
|---|---|---|---|---|---|---|---|---|---|
| **Waypoint / Field Mark** | **YES** | **YES** | **PARTIAL** (Metadata only) | **NO** (Cannot drag coordinate) | N/A | N/A | **NO** | **NO** | **NO** |
| **LineFeature** | **NO** (Not selectable) | In Data Hub only | **NO** | **NO** | **NO** | **NO** | **NO** | **NO** | **NO** |
| **PolygonFeature** | **NO** (Not selectable) | In Data Hub only | **NO** | **NO** | **NO** | **NO** | **NO** | **NO** | **NO** |
| **Imported Vector** | **YES** (Polygon detail) | **YES** | **NO** (Read-only) | **NO** | **NO** | **NO** | **NO** | **NO** | **NO** |

### Target Architecture for Post-Save Editing:
1. **Selection:** Tapping any native Line or Polygon on the map enters **Feature Selected** state.
2. **Action Sheet:** Bottom sheet offers `[Edit Geometri]`, `[Edit Atribut]`, `[Navigasi]`, `[Hapus]`.
3. **Geometry Edit Mode:**
   - Loads feature coordinates into `GeometryEditorNotifier`.
   - Renders interactive draggable vertex markers and mid-point "+" ghost markers along edges.
   - Live HUD displays updated distance/area and self-intersection warnings.
   - `[Batal]` discards changes; `[Simpan Perubahan]` executes `UPDATE` in SQLite.

---

## 10. Attribute Management Audit

### Native Features vs Imported GIS Layers

```
FEATURE ATTRIBUTES ARCHITECTURE
├── 1. Core Metadata (Fixed Schema):
│    ├── id, project_id, name, category, description/note, created_at, updated_at
│
├── 2. Spatial Metrics (Computed):
│    ├── Length / Perimeter (m/km), Area (m²/ha), Centroid, Bounding Box
│
├── 3. Dynamic Custom Attributes (Schema-less Key-Value):
│    ├── Stored as JSON string in 'attributes' column
│    ├── Supported types: String, Number, Boolean, Date, Dropdown Option
│    └── Example: {"blok": "A12", "tahun_tanam": 2018, "kondisi_jalan": "Baik"}
│
└── 4. Imported GIS Layer Attributes:
     ├── Preserved exactly from source GeoJSON properties / Shapefile DBF / KML ExtendedData
     └── Displayed dynamically in Feature Inspector table
```

---

## 11. Feature Inspector Audit

### Current State:
- `FieldMarkingDetailSheet`: Displays photo gallery, note, category, GPS coordinates, watermarked metadata.
- `WaypointDetailSheet`: Displays name, description, category, coordinates.
- `MapScreen._showFeatureDetailSheet`: Displays attributes for imported GeoJSON polygons.

### Phase 3 Target: Unified Feature Inspector Sheet
A standardized modal bottom sheet (`GisFeatureInspectorSheet`) featuring:
1. **Header:** Feature Name, Category badge, Geometry Type icon (Point/Line/Polygon), Project Name.
2. **Primary Spatial Metrics:** Coordinates / Centroid, Length / Perimeter, Area.
3. **Attributes Table:** Key-Value grid supporting both native dynamic fields and imported DBF attributes.
4. **Photo Carousel (if attached):** Geotagged photos with full-screen zoom viewer.
5. **Action Toolbar:**
   - `[Edit Geometri]` -> Launches Geometry Editor on map.
   - `[Edit Atribut]` -> Opens Attribute Editor dialog.
   - `[Fokus / Zoom]` -> Smooth animated zoom to feature bounds.
   - `[Navigasi]` -> Sets feature as target in navigation engine.
   - `[Ekspor]` -> Exports single feature to GeoJSON/KML.
   - `[Hapus]` -> Confirms and executes scoped deletion.

---

## 12. Layer Manager Audit

### Current Capabilities in `LayerManagerSheet`:
- List all imported vector and GeoPDF layers for the active project.
- Toggle layer visibility (`is_visible`).
- Adjust layer opacity slider (`0.0` to `1.0`).
- Select custom layer color override.
- Toggle attribute labels overlay on map.
- Delete layer from SQLite and clean local cache files.

### Identified Gaps:
- **No Layer Reordering (Z-Index):** Layers render in database insertion order; user cannot drag layers up or down to adjust visual stacking.
- **No Layer Grouping:** Cannot group multiple vector layers into folders (e.g., "Batas Afdeling", "Jaringan Jalan", "Blok Tanam").
- **No Native Feature Layers Control:** Cannot toggle visibility of all Lines or all Polygons independently from imported layers within the same sheet.

---

## 13. Map Layer Render Order Audit

```mermaid
graph TD
    L1[Layer 1: Base Tile Layer - MBTiles / OSM] --> L2[Layer 2: Terrain Shaded Relief - Hillshade]
    L2 --> L3[Layer 3: Elevation Contours - 5m / 10m]
    L3 --> L4[Layer 4: GeoPDF Raster Overlays - Georeferenced]
    L4 --> L5[Layer 5: Imported Vector GIS - Polygons / Polylines / Labels]
    L5 --> L6[Layer 6: Native GIS Digitized Lines & Polygons]
    L6 --> L7[Layer 7: Saved Tracks & Active Track Polyline]
    L7 --> L8[Layer 8: Waypoints & Geotagged Field Markings]
    L8 --> L9[Layer 9: Navigation Guide Line & Destination Marker]
    L9 --> L10[Layer 10: Temporary Measurement / Digitizing HUD Overlay]
    L10 --> L11[Layer 11: Current GNSS Location Marker, Accuracy & Heading Cone]
    L11 --> L12[Layer 12: Top/Bottom Floating Controls & Status Overlays]
```

**Audit Result:** The current 12-tier rendering stack in `map_screen.dart` is clean, logical, and prevents visual occlusions. Phase 3 will maintain this stack while enabling user-controlled Z-index ordering within Layer 5 and Layer 6.

---

## 14. Measurement vs Digitizing Separation Audit

| Dimension | Temporary Measurement (`MeasurementHud`) | Persistent Digitizing (`PolygonMarkingHud`) |
|---|---|---|
| **User Intent** | Quick calculation of distance or land parcel area. | Creating permanent GIS asset for estate inventory. |
| **Storage** | Purely in-memory transient state. | Stored in SQLite (`lines` / `areas` table) with `project_id`. |
| **Actions Available** | Add point, Clear, Switch Mode (Distance / Area). | Add vertex, Drag vertex, Snap, Save with Attributes, Cancel. |
| **Project Switch Safety** | Safety Interlock prompts reset/close before switch. | Safety Interlock blocks switch until saved or discarded. |
| **Persistence on Close** | Cleared immediately when tool is closed. | Retained in draft until user explicitly discards. |

---

## 15. GIS Import & Export Audit

### Current Format Support Matrix

| Format | Import Supported? | Export Supported? | Parser / Exporter Location |
|---|---|---|---|
| **GeoJSON** | **YES** (Vector) | **YES** (Batch via `GeoJsonService`) | `lib/features/gis/domain/services/geojson_service.dart` |
| **KML** | **YES** (Vector) | **PARTIAL** (Track export only) | `lib/features/import/domain/services/vector_parser_service.dart` |
| **KMZ** | **YES** (Zipped KML) | **NO** | `lib/features/import/domain/services/vector_parser_service.dart` |
| **Shapefile (ZIP)** | **YES** (SHP, SHX, DBF, PRJ) | **NO** | `lib/features/import/domain/services/vector_parser_service.dart` |
| **GeoPDF** | **YES** (Raster Page) | **NO** (Raster generation out of scope) | `lib/features/geopdf/domain/services/geo_pdf_service.dart` |
| **GPX** | **YES** (Via vector parser) | **YES** (Track export via `GpxService`) | `lib/features/tracking/domain/services/gpx_service.dart` |

---

## 16. Round-Trip GIS Workflow Audit

```
ROUND-TRIP VALIDATION PIPELINE
[1. IMPORT]   User imports 'blok_tanam.geojson' into Project A.
      ↓
[2. DISPLAY]  Polygons and attribute labels render on map with project styling.
      ↓
[3. SELECT]   User taps a polygon -> Inspector sheet opens showing DBF/GeoJSON properties.
      ↓
[4. CONVERT]  User taps [Konversi ke Fitur Proyek] -> copies geometry into 'areas' table.
      ↓
[5. EDIT]     User enters Geometry Edit Mode -> drags boundary vertices to match new survey.
      ↓
[6. SAVE]     Updated vertices and modified attributes saved to SQLite.
      ↓
[7. EXPORT]   User exports Project A layers -> generates updated 'blok_tanam_revised.geojson' / '.kml'.
```

---

## 17. Offline GIS Guarantees

- **Vector Processing:** Geodesy calculations, polygon clipping, and parsing execute 100% on-device CPU.
- **Tile Rendering:** MBTiles local raster tiles and device-cached maps operate with zero internet connectivity.
- **Exporting:** GeoJSON, KML, and GPX generation produces files written to device storage without cloud APIs.

---

## 18. Project Integration Guarantees

- Every GIS feature created or modified in Phase 3 retains `project_id` foreign key.
- Export operations are strictly scoped: `exportProject(activeProjectId)` guarantees no cross-project data leakage.
- Safety interlock guards all active editing sessions against accidental mid-edit project switching.

---

## 19. UX / IA Preservation

- **Main Navigation (4 Tabs):** Retained (`PETA`, `DATA`, `GNSS`, `PENGATURAN`).
- **Map Bottom Dock (4 Actions):**
  1. `LOKASI` (Center/Follow GNSS)
  2. `+ TITIK` (Consolidated Point Creator Sheet)
  3. `DIGITASI` (Unified Line & Polygon Digitizer Toolbar)
  4. `TRACK` (GPS Tracking Panel)
- **Layer Manager & Measurement:** Accessible via floating action buttons on Map canvas.

---

## 20. Gap Analysis & Summary Matrix

| Domain | Finding / Gap | Classification | Target Sub-Phase |
|---|---|---|---|
| **Point Digitizing** | Waypoint and FieldMarking are separate tools and models. | `PARTIAL` | **3A** |
| **Geometry Editing** | Post-save vertex editing (drag/add/delete vertex) is missing for saved lines and polygons. | `MISSING` | **3B** |
| **Attributes** | Saved features only support fixed static schema; no custom dynamic key-value fields. | `MISSING` | **3C** |
| **Inspector** | No unified feature inspector sheet for native lines and polygons. | `PARTIAL` | **3C** |
| **Layer Manager** | No Z-index drag-reordering or grouping in Layer Manager. | `PARTIAL` | **3D** |
| **GIS Export** | KML/KMZ and GeoJSON export are limited to tracks and basic features. | `PARTIAL` | **3E** |
| **Round-Trip** | Cannot convert imported vector features to editable native features. | `MISSING` | **3F** |

---

## 21. Proposed Phase 3 Sub-Phases

```
+-------------------------------------------------------------------------------+
|                       PHASE 3: ADVANCED GIS SUB-PHASES                        |
+-------------------------------------------------------------------------------+
| PHASE 3A: Unified Feature Abstraction & Consolidated Point Workflow           |
|           - Create GisFeature domain abstraction                              |
|           - Consolidate + TITIK into 4-in-1 modal creator                      |
|           - Unified point creation sheet with optional photos & attributes    |
+-------------------------------------------------------------------------------+
| PHASE 3B: Post-Save Geometry & Vertex Editing                                 |
|           - Feature selection on map canvas (Line & Polygon tap targets)      |
|           - Interactive vertex editor with draggable handles & midpoint adds  |
|           - Undo/Redo buffer for vertex edits with live spatial metrics       |
+-------------------------------------------------------------------------------+
| PHASE 3C: Dynamic Attributes & Unified Feature Inspector                      |
|           - Add 'attributes' JSON column to lines, areas, and waypoints       |
|           - Build GisFeatureInspectorSheet with attributes grid & photo viewer|
|           - In-place attribute editor dialog with data type validation        |
+-------------------------------------------------------------------------------+
| PHASE 3D: Advanced Layer Manager & Visual Styling                             |
|           - Z-Index drag & drop layer reordering                              |
|           - Layer grouping & category toggles                                 |
|           - Vector style customization (stroke color, fill opacity, width)    |
+-------------------------------------------------------------------------------+
| PHASE 3E: Multi-Format GIS Export Engine                                      |
|           - Complete KML & KMZ generator with styles and photo bundling       |
|           - Enhanced GeoJSON FeatureCollection export with custom attributes  |
|           - GPX route and waypoint exporter                                   |
|           - Single feature, layer-level, and project-level export triggers    |
+-------------------------------------------------------------------------------+
| PHASE 3F: Round-Trip Workflow & Field QA Hardening                            |
|           - "Convert Imported to Native Feature" pipeline                     |
|           - Comprehensive automated test suite & offline field QA             |
+-------------------------------------------------------------------------------+
```

---

## 22. Database Impact & Schema Strategy

### Schema Evolution: `tracks.db` (v10 -> v11)
To support dynamic custom attributes without altering existing foreign keys or breaking backward compatibility:

1. **Add `attributes` column to `waypoints`:**
   ```sql
   ALTER TABLE waypoints ADD COLUMN attributes TEXT DEFAULT '{}';
   ```
2. **Add `attributes` column to `field_markings`:**
   ```sql
   ALTER TABLE field_markings ADD COLUMN attributes TEXT DEFAULT '{}';
   ```
3. **Add `attributes` column to `lines`:**
   ```sql
   ALTER TABLE lines ADD COLUMN attributes TEXT DEFAULT '{}';
   ```
4. **Add `attributes` column to `areas`:**
   ```sql
   ALTER TABLE areas ADD COLUMN attributes TEXT DEFAULT '{}';
   ```
5. **Add `z_index` column to `imported_layers`:**
   ```sql
   ALTER TABLE imported_layers ADD COLUMN z_index INTEGER DEFAULT 0;
   ```

*All migrations will be backward-compatible with automatic migration handler in `TrackDatabase`.*

---

## 23. File & Provider Impact Analysis

| File / Component | Role in Phase 3 | Anticipated Changes |
|---|---|---|
| `lib/features/gis/domain/models/gis_feature.dart` | Unified Domain Interface | New polymorphic interface definition |
| `lib/features/markers/presentation/widgets/point_creator_sheet.dart` | Consolidated Point Creator | New 4-in-1 entry point bottom sheet |
| `lib/features/gis/domain/providers/geometry_editor_provider.dart` | Geometry Editing State | New state notifier for vertex manipulation |
| `lib/features/gis/presentation/widgets/geometry_editor_hud.dart` | Geometry Editor Controls | Floating HUD for undo, redo, save, cancel |
| `lib/features/gis/presentation/widgets/feature_inspector_sheet.dart` | Unified Feature Inspector | Full inspection bottom sheet for all features |
| `lib/features/gis/domain/services/kml_export_service.dart` | KML/KMZ Export Engine | Standardized KML/KMZ XML serializer |
| `lib/features/map/presentation/widgets/layer_manager_sheet.dart` | Layer Manager | Add ReorderableListView for Z-index |
| `lib/features/map/presentation/screens/map_screen.dart` | Map Canvas | Add feature tap selection & vertex overlay |

---

## 24. Dependency Evaluation

- **No New Heavy Binary Dependencies Required:**
  - `latlong2`: Already present (coordinates and geodesy).
  - `archive`: Already present (ZIP/KMZ extraction & compression).
  - `xml`: Already present (KML generation & parsing).
  - `flutter_riverpod`: Already present (state management).
  - `sqflite`: Already present (database).

---

## 25. Risk Analysis & Mitigations

| Risk | Impact | Likelihood | Mitigation Strategy |
|---|---|---|---|
| **Vertex Drag Gesture Conflict:** Dragging vertex marker conflicts with map panning gesture. | High | Medium | Disable `InteractiveFlag.all` during active dragging; restore immediately upon finger release. |
| **Self-Intersecting Polygon Edits:** User drags vertex creating bowtie polygon. | High | Low | Real-time validation via `PolygonValidator.isSimple()`; highlight invalid edge in red and block save. |
| **Database Migration Data Loss:** Migration to v11 alters existing data. | Critical | Very Low | Automated migration test verifying all existing v10 rows retain exact values. |
| **Memory Bloat on Large KML Export:** Bundling hundreds of high-res photos into KMZ. | Medium | Medium | Downscale photos to 1080p during KMZ compression using isolate background worker. |

---

## 26. Testing Strategy

1. **Unit Tests:**
   - Geodesic vertex insertion and area recalculation.
   - Dynamic attribute JSON serialization/deserialization.
   - KML / KMZ / GeoJSON export validity against GIS parsers.
2. **Widget Tests:**
   - `PointCreatorSheet` renders all 4 creation modes.
   - `GisFeatureInspectorSheet` displays correct attributes grid.
   - `GeometryEditorHud` triggers undo/redo correctly.
3. **Integration Tests:**
   - Create polygon -> Save -> Select -> Edit vertices -> Save -> Verify SQLite updated.
   - Import GeoJSON -> Convert to native feature -> Edit geometry -> Export to KML.
4. **Offline & Performance Tests:**
   - Measure 60fps canvas performance with 100+ vertex polygon editing on mid-range Android device.

---

## 27. Acceptance Criteria (Phase 3 Overall)

- [ ] **Unified Point Creator:** Single `+ TITIK` sheet supports GPS quick mark, coordinate input, geotagged photo mark, and map tap.
- [ ] **Post-Save Geometry Editing:** Users can select any saved Line or Polygon and drag, add, or delete vertices with Undo/Redo and Save/Cancel.
- [ ] **Dynamic Attributes:** Users can add and modify custom key-value attributes on any native feature.
- [ ] **Unified Feature Inspector:** Tapping any feature displays a rich detail sheet with spatial metrics, attributes table, and action buttons.
- [ ] **Layer Reordering:** Users can re-order layers in Layer Manager with visual updates on map canvas.
- [ ] **Multi-Format Export:** Export any project or layer to GeoJSON, KML, KMZ, or GPX with 100% offline generation.
- [ ] **100% Project Scoped:** Zero cross-project data leakage across all new Phase 3 features.
- [ ] **Zero Regressions:** 100% of Phase 1 and Phase 2 test suites remain green.

---

## 28. Recommendation & Implementation Order

**Recommended Execution Sequence:**
1. **Approval of Plan:** PM reviews and approves `PHASE_3_ADVANCED_GIS_IMPLEMENTATION_PLAN.md`.
2. **Sub-Phase 3A:** Unified Feature Abstraction & Consolidated Point Creator.
3. **Sub-Phase 3B:** Post-Save Geometry & Vertex Editing.
4. **Sub-Phase 3C:** Dynamic Attributes & Unified Feature Inspector.
5. **Sub-Phase 3D:** Layer Manager Z-Index & Visual Styling.
6. **Sub-Phase 3E:** GIS Export Engine (KML, KMZ, GeoJSON).
7. **Sub-Phase 3F:** Round-Trip GIS Workflow & Final Hardening.
