# DIGIMAPPER — PROJECT STRUCTURE & ARCHITECTURE AUDIT REPORT

**Product:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Inspection Date:** October 2, 2026  
**Auditor:** Antigravity AI Engineering Architecture Subagent  
**Scope:** Full Codebase Inspection (`lib/`, `test/`, `pubspec.yaml`, `assets/`, `android/`)  
**Audit Mode:** Strictly Read-Only (Zero code mutations, zero refactoring)  
**Status:** **AUDIT COMPLETE — ARCHITECTURE REPORT READY — AWAITING PM REVIEW**

---

## 1. Executive Summary

A comprehensive architectural audit of the **DigiMapper** codebase was performed to evaluate modularization, state management, map rendering, geospatial storage, digitization engines, dynamic attributes, business hierarchy, import/export subsystems, project isolation, and test infrastructure.

### Summary Assessment
- **Modularization:** **Partially Modular / Hybrid Feature-First**. Code is segmented into 12 functional feature modules under `lib/features/`, but core coupling hotspots remain in presentation (`map_screen.dart`) and persistence (`track_database.dart`).
- **State Management:** **Flutter Riverpod 2.6.1 (`StateNotifierProvider`, `StreamProvider`, `Provider`)**. UI reactive state is well-isolated from background isolates, with dedicated providers per feature.
- **Map & Rendering Engine:** **`flutter_map: 8.3.0`** (Leaflet-inspired raster/vector canvas) running on `latlong2: ^0.9.1`.
- **Geospatial Storage:** **Standard SQLite (`sqflite` / `sqflite_common_ffi` + `sqlite3_flutter_libs`)**. Geometries are stored as explicit coordinate numbers (`REAL`), JSON strings (`points_json`, `attributes_json`), or raw tile BLOBs. Neither SpatiaLite nor OGC GeoPackage (`.gpkg`) is currently used.
- **Geometry Abstraction:** **Hybrid Polymorphic Adapter Pattern (`GisFeature`)** successfully unifies Point (`Waypoint`, `FieldMarking`), Line (`LineFeature`), Polygon (`PolygonFeature`), and Imported Vectors without requiring breaking SQLite schema rewrites.
- **Digitization & Editing:** Full interactive post-save vertex editor (`GeometryEditorState` / `GeometryEditorNotifier`) with midpoint insertion, drag-and-drop handles, undo/redo stack, and self-intersection validation (`PolygonValidator`). **Snapping is currently NOT implemented**.
- **Business Hierarchy:** **NO relational hierarchy** (`Estate -> Afdeling -> Block`) exists in the database schema. Location is represented purely as project metadata strings or dynamic attributes.
- **Import/Export:** Centralized export engine (`GisExportService`) supporting GeoJSON, KML, KMZ (with photos), and CSV+WKT. Import supports GeoJSON, KML, KMZ, GeoPDF, and MBTiles. **Shapefile (`.shp`/`.zip`) import is currently a STUB**.

---

## 2. Project Directory Overview

### 2.1 Directory Layout Tree

```
d:/Project_Apps/digi_mapper/
├── android/                             # Android native host configuration (Foreground Service, permissions)
├── assets/
│   ├── branding/                        # App icons and logos
│   ├── models/                          # TFLite models for tree counting
│   └── test_image.jpg                   # Asset fixtures
├── lib/
│   ├── core/                            # Shared core utilities (partially populated)
│   │   ├── constants/                   # [Empty Directory]
│   │   ├── services/                    # Core GPS, Storage, Watermark services
│   │   ├── theme/                       # AppTheme and DigiMapper color palette
│   │   └── utils/                       # [Empty Directory]
│   ├── features/                        # 12 Domain Feature Modules
│   │   ├── data_hub/                    # Tabbed Data Management & Bulk Operations
│   │   ├── geopdf/                      # ISO 32000 & OGC/TerraGo GeoPDF Parser & Georeferencing
│   │   ├── gis/                         # GisFeature Abstraction, Attributes, Geometry Editor, Export
│   │   ├── gnss/                        # SkyView, Constellations, NMEA Satellite Diagnostics
│   │   ├── map/                         # Main Map Canvas, MBTiles, Tile Cache, Fallback Engine
│   │   ├── markers/                     # Waypoints, Field Markings, GeoPhotos
│   │   ├── navigation/                  # Compass, Bearing, Geodesic Distance, Arrival HUD
│   │   ├── projects/                    # Project / Workspace CRUD, Isolation & Safety Interlock
│   │   ├── settings/                    # App Configuration & Preferences
│   │   ├── splash/                      # Splash screen & initialization flow
│   │   ├── tracking/                    # GPS Tracking, Background Service, TrackQualityEngine
│   │   └── tree_mapping/                # Palm Tree Detection, Pass Detector, Counting Engine
│   ├── shared/
│   │   └── widgets/                     # [Empty Directory]
│   └── main.dart                        # Root Entry Point, Riverpod ProviderScope, App Navigation
├── test/                                # 39 Comprehensive Unit, Widget & Phase Test Suites (300+ tests)
├── pubspec.yaml                         # Dependency manifest (Package name: geotrack)
└── analysis_options.yaml                # Static linting rules (flutter_lints)
```

### 2.2 Root Package Metadata
- **Package Name:** `geotrack` (declared in `pubspec.yaml` line 1)
- **Product Display Name:** `DigiMapper`
- **Dart SDK:** `^3.11.4`
- **Flutter Version:** Flutter 3.x (Null-Safe)

---

## 3. Core Architecture & Modularization Audit

### 3.1 Modularization Assessment: **Partially Modular (Hybrid Feature-First)**

The codebase is organized by functional domain modules inside `lib/features/`. Each feature module generally follows an internal separation of:
- `data/` (Datasources, SQLite repositories, exporters)
- `domain/models/` (Data classes, state entities)
- `domain/services/` (Pure algorithms, calculators, parsers)
- `domain/providers/` (Riverpod `StateNotifier` / `Provider` bindings)
- `presentation/screens/` & `presentation/widgets/` (Flutter UI widgets, sheets, dialogs)

### 3.2 Feature Module Breakdown

| Feature Module | Path | Primary Purpose | Primary Classes | Key Dependencies | Reusability |
|---|---|---|---|---|---|
| **map** | `lib/features/map` | Map rendering, tile providers, MBTiles reading/building, persistent tile cache, layer management | `MapScreen`, `FallbackTileProvider`, `MBTilesReader`, `PersistentTileCacheStore`, `TileCacheManager` | `flutter_map`, `latlong2`, `sqflite`, `tracking`, `gis` | High (services/providers), Low (`map_screen.dart`) |
| **tracking** | `lib/features/tracking` | GPS tracking, foreground background isolate service, track SQLite database, quality filter | `BackgroundTrackingService`, `TrackQualityEngine`, `TrackingStatsNotifier`, `TrackDatabase` | `geolocator`, `flutter_background_service`, `sqflite`, `latlong2` | High (Engine & Quality layer) |
| **gis** | `lib/features/gis` | Unified GIS polymorphic model, dynamic attributes, geometry editor, GeoJSON service, GIS export | `GisFeature`, `PointGisFeature`, `LineGisFeature`, `PolygonGisFeature`, `GeometryEditorNotifier`, `GisExportService`, `GeoJsonService` | `latlong2`, `flutter_map`, `projects`, `markers`, `tracking` | Very High |
| **projects** | `lib/features/projects` | Workspace/Project isolation, project CRUD, safety interlock against accidental deletion | `Project`, `ProjectRepository`, `ActiveProjectNotifier`, `ProjectSafetyInterlock` | `sqflite`, `shared_preferences`, `tracking` | High |
| **markers** | `lib/features/markers` | Waypoints, field markings with custom categories, geotagged photos with timestamps | `Waypoint`, `FieldMarking`, `FieldMarkingPhoto`, `MarkersNotifier` | `sqflite`, `image_picker`, `tracking` | High |
| **geopdf** | `lib/features/geopdf` | ISO 32000 & TerraGo GeoPDF parsing, affine transformation, neatline bounding | `GeoPdfParser`, `GeoPdfService`, `CoordinateSystems`, `GeoPdfGeoreference` | `latlong2`, `flutter_map` | Very High |
| **gnss** | `lib/features/gnss` | Satellite constellation display, sky view polar radar, SNR bar charts, DOP metrics | `GnssService`, `SatelliteInfo`, `SkyViewWidget`, `GnssDashboardScreen` | `geolocator` | High |
| **navigation** | `lib/features/navigation` | Geodesic bearing, direct navigation target, arrival radius detection, compass HUD | `NavigationCalculator`, `NavigationSession`, `NavigationNotifier` | `latlong2`, `flutter_compass`, `geolocator` | High |
| **tree_mapping**| `lib/features/tree_mapping` | AI palm tree counting, camera stream inference, pass detector, bounding box tracker | `TreePassDetector`, `PalmTfliteModelAdapter`, `TreeMappingDatabase`, `TreeDetectorNotifier` | `tflite_flutter`, `camera`, `sqflite` | High |
| **data_hub** | `lib/features/data_hub` | Unified inventory browser, multi-tab search/filtering, bulk feature selection and export | `DataHubScreen` | `gis`, `projects`, `markers`, `tracking` | Medium |
| **settings** | `lib/features/settings` | App settings, metric units, GPS accuracy preferences | `SettingsScreen`, `AppSettings`, `SettingsNotifier` | `shared_preferences` | High |
| **splash** | `lib/features/splash` | Application boot, permission validation, initial project resolution | `DigiMapperSplashScreen` | `projects`, `geolocator` | High |

### 3.3 Architectural Coupling Hotspots & Monolithic Areas

1. **`MapScreen` Monolith (`lib/features/map/presentation/screens/map_screen.dart`):**
   - **Size:** 1,630 lines (76 KB).
   - **Issue:** It acts as a massive orchestrator directly handling FlutterMap configuration, basemap layers, hillshade tiles, contour tiles, GeoPDF image overlays, imported KML/KMZ/GeoJSON vectors, GIS lines/polygons, waypoints, field markings, active tracking polylines, historical track polylines, navigation guide arrows, interactive measurement HUD, polygon marking checkpoint gestures, and geometry editor drag handles.
2. **`TrackDatabase` God Class (`lib/features/tracking/data/track_database.dart`):**
   - **Size:** 1,131 lines (36.8 KB).
   - **Issue:** Located inside `features/tracking/`, but owns the schema and CRUD operations for `tracks`, `track_points`, `waypoints`, `field_markings`, `field_marking_photos`, `lines`, `areas`, `imported_layers`, and `projects`.
3. **Empty Core/Shared Directories:**
   - `lib/core/constants/` (0 files)
   - `lib/core/utils/` (0 files)
   - `lib/shared/widgets/` (0 files)
   - Code that belongs in shared/core is instead duplicated or embedded in feature-level services.

---

## 4. State Management & Data Flow Architecture

### 4.1 Actual Pattern: **Layered Reactive Architecture with Riverpod 2.6.1**

DigiMapper uses **Flutter Riverpod** as its central state management library. The application does **NOT** use Bloc, Cubit, MobX, or Redux. It uses a combination of:
- `StateNotifierProvider` for mutable feature state machines (e.g. `GeometryEditorNotifier`, `TrackingStatsNotifier`, `PolygonMarkingNotifier`, `BasemapNotifier`, `ActiveProjectNotifier`).
- `StreamProvider` for realtime asynchronous hardware streams (e.g. `currentLocationProvider`, `compassHeadingStreamProvider`).
- `FutureProvider` / `Provider` for read-only computational caches and database queries (e.g. `waypointsProvider`, `fieldMarkingsProvider`, `linesProvider`, `areasProvider`, `projectsListProvider`).

### 4.2 End-to-End Data Flow Diagram

```
┌────────────────────────────────────────────────────────────────────────┐
│                        PRESENTATION (UI WIDGETS)                       │
│  MapScreen | DataHubScreen | UnifiedFeatureInspectorSheet | Dialogs    │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │ ref.watch() / ref.read()
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│                        FEATURE STATE (RIVERPOD)                        │
│  ActiveProjectNotifier | TrackingStatsNotifier | GeometryEditorNotifier│
│  BasemapNotifier       | PolygonMarkingNotifier| ImportedLayersNotifier│
└───────────┬───────────────────────────────────────────┬────────────────┘
            │                                           │
            │ Invokes Business Logic                    │ Ingests / Transforms
            ▼                                           ▼
┌──────────────────────────────┐        ┌────────────────────────────────┐
│       DOMAIN SERVICES        │        │      POLYMORPHIC ADAPTERS      │
│  TrackQualityEngine          │        │  PointGisFeature               │
│  GisExportService            │        │  LineGisFeature                │
│  GeoJsonService / KmlParser  │        │  PolygonGisFeature             │
│  PolygonValidator            │        │  ImportedGisFeature            │
│  GeoPdfParser / Navigation   │        └───────────────┬────────────────┘
└───────────┬──────────────────┘                        │
            │                                           │ Persists
            ▼                                           ▼
┌────────────────────────────────────────────────────────────────────────┐
│                   PERSISTENCE / DATA ACCESS LAYER                      │
│  TrackDatabase (tracks.db) | TreeMappingDatabase (tree_mapping.db)     │
│  PersistentTileCacheStore (tile_cache.db) | MBTilesReader (.mbtiles)   │
│  SharedPreferences (Active Project ID, App Settings)                  │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 5. Map & Rendering Engine Module

### 5.1 Rendering Engine Identification
- **Engine Package:** `flutter_map: 8.3.0` (Evidence: `pubspec.yaml` line 37, `map_screen.dart` line 4).
- **Coordinate Math Library:** `latlong2: ^0.9.1` (Evidence: `pubspec.yaml` line 41).
- **Controller:** `MapController` from `flutter_map`.

### 5.2 Map Screens in Codebase

| Screen / Widget | File Location | Map Engine | Primary Rendered Content |
|---|---|---|---|
| **Main Map Canvas** | `lib/features/map/presentation/screens/map_screen.dart` | `flutter_map` | Basemap, Vector Layers, GeoPDF Overlays, GIS Features, Tracking, Geometry Editor |
| **Tree History Map** | `lib/features/tree_mapping/presentation/screens/tree_mapping_history_map_screen.dart` | `flutter_map` | Counted palm tree markers (Left/Right side color coded) + GPS path trajectory |
| **Tree Session Screen** | `lib/features/tree_mapping/presentation/screens/tree_mapping_session_screen.dart` | `flutter_map` (Mini-map HUD) | Live position HUD + realtime counted tree dots over camera view |
| **Mini Map Widget** | `lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart` | `flutter_map` | Compact circular/rectangular overlay during field camera surveying |

### 5.3 Layer Ordering in `MapScreen` (Bottom to Top)
1. `TileLayer` (Basemap: Online OSM or Offline MBTiles via `FallbackTileProvider`)
2. `TileLayer` (Hillshade Shaded Relief, optional opacity overlay)
3. `TileLayer` (Contour 5m/10m elevation lines, optional overlay)
4. `OverlayImageLayer` (Georeferenced GeoPDF raster page image)
5. `PolygonLayer` & `PolylineLayer` & `MarkerLayer` (Imported Vector Layers: KML / KMZ / GeoJSON)
6. `PolylineLayer` (Saved GIS Lines)
7. `PolygonLayer` (Saved GIS Polygon Areas)
8. `MarkerLayer` (Saved Waypoints & Field Markings)
9. `PolylineLayer` (Active Tracking Path & Historical Viewed Track via `TrackQualityEngine`)
10. `PolylineLayer` & `MarkerLayer` (Navigation Guide Line & Target Marker)
11. `PolylineLayer` & `PolygonLayer` & `MarkerLayer` (Interactive Measurement HUD)
12. `CurrentLocationLayer` (GPS Location Marker, Accuracy Circle, Compass Heading Cone)
13. `PolygonLayer` & `PolylineLayer` & `MarkerLayer` (Polygon Checkpoint Marking HUD)
14. `PolygonLayer` & `PolylineLayer` & `MarkerLayer` (Active Post-Save Geometry Editor Drag Handles)

---

## 6. Offline Raster & Basemap Architecture

### 6.1 Architectural Summary
The offline raster module is **fully modular and decoupled** into dedicated services:
- **`MBTilesReader`** (`lib/features/map/data/mbtiles_reader.dart`): Opens `.mbtiles` SQLite files, queries `tiles` or `images` tables, handles TMS to XYZ Y-coordinate flipping (`(1 << z) - 1 - y`), reads metadata, and extracts geographic bounds.
- **`MBTilesBuilder`** (`lib/features/map/data/mbtiles_builder.dart`): Creates and populates custom `.mbtiles` databases on device for offline area downloads.
- **`PersistentTileCacheStore`** (`lib/features/map/data/persistent_tile_cache_store.dart`): High-performance SQLite disk cache (`tile_cache.db`) for online basemaps (OSM / MapTiler / OpenTopoMap) with LRU eviction and quota enforcement (default 250MB).
- **`FallbackTileProvider`** (`lib/features/map/presentation/widgets/fallback_tile_provider.dart`): Centralized `TileProvider` implementing the 4-tier fallback: (1) MBTiles -> (2) Persistent Tile Cache -> (3) Online HTTP Network -> (4) Safe transparent 1x1 empty tile (preventing network loops or blank screen crashes when offline).
- **`GeoPdfParser`** (`lib/features/geopdf/domain/services/geo_pdf_parser.dart`): Parses ISO 32000 & TerraGo GeoPDF dictionaries, calculates affine transformations (`MediaBox`, `CropBox`, `BBox`), converts projected coordinates (UTM / Web Mercator) to WGS84, and projects raster images as `OverlayImageLayer`.

### 6.2 Key Answers
1. *Is offline raster modular?* **YES**. Dedicated data and domain classes exist for MBTiles, Tile Cache, and GeoPDF.
2. *Is MBTiles read/write separated?* **YES**. `MBTilesReader` (read-only SQLite connection) and `MBTilesBuilder` (creation & batch write).
3. *Is basemap fallback centralized?* **YES**. Centralized inside `FallbackTileProvider`.

---

## 7. Geospatial Database & Local Storage

### 7.1 Storage Engine Identification

| Storage Engine | Physical File | Schema Owner | Tables / Collections | Scope |
|---|---|---|---|---|
| **SQLite (Master)** | `tracks.db` | `TrackDatabase` | `tracks`, `track_points`, `waypoints`, `field_markings`, `field_marking_photos`, `lines`, `areas`, `imported_layers`, `projects` | Project-Scoped (via `project_id`) |
| **SQLite (Tile Cache)**| `tile_cache.db` | `PersistentTileCacheStore`| `tile_cache` (with LRU index) | Global |
| **SQLite (Tree Mapping)**| `tree_mapping.db` | `TreeMappingDatabase`| `tree_mapping_sessions`, `tree_mapping_records`, `tree_mapping_sync_queue` | Project-Scoped (via `project_id`) |
| **SQLite (MBTiles)** | `*.mbtiles` | `MBTilesReader` / `MBTilesBuilder` | `metadata`, `tiles` (or `map` + `images`) | Project / File |
| **SharedPreferences** | XML / Plist | `ProjectRepository` / `SettingsNotifier` | `active_project_id`, app preferences | Global |

### 7.2 Key Answers
1. *Does the project use standard SQLite?* **YES** (`sqflite: ^2.4.1` and `sqflite_common_ffi: ^2.4.0`).
2. *Is a spatial database engine (SpatiaLite) used?* **NO**. Standard SQLite is used without the SpatiaLite C extension.
3. *Is OGC GeoPackage (`.gpkg`) supported?* **NO**. Neither reading nor writing `.gpkg` is implemented.
4. *How is geometry stored?* Stored as plain `REAL` numbers (`latitude`, `longitude`), JSON string arrays (`points_json`), or raw image BLOBs.

---

## 8. Geometry Models & Abstraction Layer

### 8.1 Unified Geometry Abstraction: **`GisFeature` (Hybrid Polymorphic Adapter)**

In `lib/features/gis/domain/models/gis_feature.dart`, DigiMapper implements a polymorphic abstraction that wraps existing models:

```
                          ┌──────────────────────┐
                          │   abstract class     │
                          │     GisFeature       │
                          └──────────┬───────────┘
                                     │
       ┌─────────────────────────────┼─────────────────────────────┐
       ▼                             ▼                             ▼
┌──────────────────┐       ┌──────────────────┐          ┌───────────────────┐
│ PointGisFeature  │       │ LineGisFeature   │          │ PolygonGisFeature │
│ (Wraps Waypoint/ │       │ (Wraps           │          │ (Wraps            │
│  FieldMarking)   │       │  LineFeature)    │          │  PolygonFeature)  │
└──────────────────┘       └──────────────────┘          └───────────────────┘
```

### 8.2 Geometry Classifications

| Geometry Type | Underlying Entity | Geometry Storage Format | Coordinate Reference System |
|---|---|---|---|
| **Point** | `Waypoint` / `FieldMarking` | `latitude`, `longitude` (`REAL`) | WGS 84 (EPSG:4326) |
| **LineString** | `LineFeature` | `points_json` (`List<LatLng>` serialized to JSON string) | WGS 84 (EPSG:4326) |
| **Polygon** | `PolygonFeature` | `points_json` (`List<LatLng>` serialized to JSON string) | WGS 84 (EPSG:4326) |
| **Imported Vector**| `MapVectorFeatures` | In-memory `List<Polyline>`, `List<Polygon>`, `List<MapVectorPolygon>` | WGS 84 (EPSG:4326) |
| **Track** | `Track` + `TrackPoint` | Sequential rows in `track_points` table linked by `track_id` | WGS 84 (EPSG:4326) |

---

## 9. Digitization & Geometry Editing Package

### 9.1 Drawing Tools & Digitization State Machines
1. **Live GPS / Manual Point Creation:** Handled via `PointCreatorSheet`, `WaypointDialog`, and `QuickMarkDialog`.
2. **Interactive Polygon Marking:** Handled via `PolygonMarkingNotifier` (`lib/features/gis/domain/providers/polygon_marking_provider.dart`), supporting realtime GPS checkpoint capture, manual coordinate taps, checkpoint dragging, and perimeter/area calculation.
3. **Interactive Map Measurement:** Handled via `MeasurementNotifier` (`lib/features/gis/domain/models/measurement_state.dart`), calculating geodesic distances (Haversine/Vincenty) and geodesic polygon area.

### 9.2 Post-Save Vertex Editing (`GeometryEditorNotifier`)

The post-save vertex editing engine (`lib/features/gis/domain/providers/geometry_editor_provider.dart`):
- **Select Vertex:** Tap any existing vertex handle to highlight.
- **Drag Vertex:** Realtime vertex dragging across the map with haptic feedback.
- **Midpoint Insertion:** Computes dynamic midpoints $(P_i + P_{i+1})/2$ on every segment; tapping the `(+)` handle inserts a new vertex.
- **Delete Vertex:** Removes selected vertex while enforcing minimum vertices (2 for lines, 3 for polygons).
- **Undo / Redo Stack:** Full multi-level undo/redo history stack (`undoStack`, `redoStack`).
- **Topology Validation:** Integrated with `PolygonValidator.hasSelfIntersection()` to prevent creating self-intersecting "figure-8" degenerate polygons.

### 9.3 Key Answers
- *Vertex editing available?* **YES**.
- *Midpoint insertion available?* **YES**.
- *Delete vertex available?* **YES**.
- *Undo / Redo available?* **YES**.
- *Topology / Self-intersection validation available?* **YES**.
- *Snapping (edge/vertex snapping) available?* **NO (Gap)**.

---

## 10. Business Logic, Dynamic Attributes & Hierarchy

### 10.1 Dynamic Attributes System
- **Implementation:** `lib/features/gis/domain/models/dynamic_attribute.dart` & `lib/features/gis/domain/services/feature_attribute_service.dart`.
- **Supported Data Types:** `Text`, `Integer`, `Decimal`, `Boolean`, `Date` (`YYYY-MM-DD`).
- **Schema Mechanism:** Schema-less key-value mapping serialized into the `attributes_json` `TEXT` column in SQLite across `waypoints`, `field_markings`, `lines`, and `areas`.
- **Reserved Keys Protection:** `DynamicAttributeValidator.reservedKeys` protects system fields (`id`, `project_id`, `name`, `latitude`, `longitude`, `area_ha`, `length_meters`, etc.) from being overwritten.
- *Can GIS objects have dynamic attributes without database schema migrations?* **YES**.

### 10.2 Business Hierarchy: **NO Relational Hierarchy**
- **Audit Result:** Codebase search for `Estate`, `Afdeling`, `Division`, `Block` confirms there are **NO relational tables** or entities for plantation organizational hierarchies.
- **Evidence:** `locationDescription` in `Project` is a single nullable text column (`lib/features/projects/domain/models/project.dart` line 8). UI hints in `create_project_dialog.dart` line 132 use text placeholders ("Divisi I, Afdeling 2").

---

## 11. Import & Export Subsystems

### 11.1 Import Capabilities

| Format | File Extensions | Parser / Service | Status | Capabilities & Constraints |
|---|---|---|---|---|
| **GeoJSON** | `.geojson`, `.json` | `GeoJsonService` | **Full** | Points, LineStrings, Polygons, MultiPolygons, feature properties, block labels |
| **KML** | `.kml` | `VectorImportService.parseKmlContent` | **Full** | Placemarks, MultiGeometry, ExtendedData, SchemaData, custom styles |
| **KMZ** | `.kmz` | `VectorImportService.importKmz` | **Full** | ZIP extraction + multi-KML parsing |
| **GeoPDF** | `.pdf` | `GeoPdfParser` | **Full** | ISO 32000 & TerraGo dictionaries, affine transformation, neatline bounding, raster overlay |
| **MBTiles** | `.mbtiles` | `MBTilesReader` | **Full** | SQLite raster tiles, PNG/JPEG decompression, TMS/XYZ coordinates |
| **Shapefile** | `.zip`, `.shp` | `VectorImportService.importShapefileZip` | **STUB ONLY** | Extracts ZIP archive but returns empty features (`MapVectorFeatures.empty()`) |
| **GeoTIFF** | `.tif`, `.tiff` | N/A | **Unsupported** | No GDAL/GeoTIFF parser present |
| **GPX** | `.gpx` | N/A | **Import Unsupported** | (Export only) |

### 11.2 Export Capabilities

| Format | Extension | Exporter Class | Status | Scope & Output Details |
|---|---|---|---|---|
| **GeoJSON** | `.geojson` | `GisExportService` | **Full** | Full project export & selected features export; outputs GeoJSON FeatureCollection with dynamic attributes & styling |
| **KML** | `.kml` | `GisExportService` | **Full** | Full project & selected features; generates Placemarks, styles, coordinates, and ExtendedData |
| **KMZ** | `.kmz` | `GisExportService` | **Full** | Bundles KML document + geotagged photos (`.jpg`) into a single ZIP archive |
| **CSV + WKT** | `.csv` | `GisExportService` | **Full** | Tabular CSV with WKT (`POINT`, `LINESTRING`, `POLYGON`), geometry measurements, and dynamic attributes |
| **GPX** | `.gpx` | `GpxExporter` | **Partial** | Dedicated track-only export (`lib/features/tracking/data/gpx_exporter.dart`) |

---

## 12. Cross-Module Dependency Matrix

```
┌──────────────────┬───────────────────────────────────────────────────────────────────┐
│ Module           │ Direct Outgoing Dependencies                                      │
├──────────────────┼───────────────────────────────────────────────────────────────────┤
│ map              │ latlong2, flutter_map, tracking, gis, projects, markers, geopdf   │
│ gis              │ latlong2, flutter_map, markers, tracking, projects                │
│ tracking         │ geolocator, flutter_background_service, sqflite, projects         │
│ projects         │ sqflite, shared_preferences, tracking (TrackDatabase)             │
│ markers          │ sqflite, image_picker, tracking (TrackDatabase)                   │
│ geopdf           │ latlong2, flutter_map                                             │
│ gnss             │ geolocator                                                        │
│ navigation       │ latlong2, flutter_compass, geolocator                             │
│ tree_mapping     │ tflite_flutter, camera, sqflite, map (FallbackTileProvider)       │
│ data_hub         │ gis, markers, tracking, projects, tree_mapping                    │
└──────────────────┴───────────────────────────────────────────────────────────────────┘
```

### Dependency Findings
1. **Circular Dependency Risk:** `projects` depends on `TrackDatabase` (located in `features/tracking`), while `tracking` points depend on `Project` (located in `features/projects`).
2. **UI-to-Database Leakage:** Some presentation widgets (e.g. `DataHubScreen`, `LayerManagerSheet`) access `TrackDatabase.instance` directly instead of passing through dedicated domain repositories.

---

## 13. Project / Workspace Isolation Architecture

### 13.1 Architecture Assessment: **True Application Scope**
Project isolation is enforced across all primary data layers:
1. **Database Schema:** Every feature table (`tracks`, `waypoints`, `field_markings`, `lines`, `areas`, `imported_layers`, `tree_mapping_sessions`) has a `project_id TEXT NOT NULL` column with dedicated SQLite indexes (`idx_*_project`).
2. **Provider Scope:** `activeProjectIdProvider` and `activeProjectProvider` (`lib/features/projects/domain/providers/project_providers.dart`) serve as the single source of truth for the active workspace.
3. **Cascade Filtering:** When the user switches active projects:
   - Data Hub inventory immediately re-queries and clears bulk selections.
   - Map Canvas re-filters visible vector layers, lines, areas, and waypoints.
   - Geometry Editor cancels any active session if the edited feature belongs to another project.
   - Basemap settings and tile cache remain global (device-wide), while MBTiles can be selected per project.

---

## 14. Test Architecture & Quality Audit

### 14.1 Test Organization (39 Test Files in `test/`)

| Test Domain | Test Files | Primary Scope Verified |
|---|---|---|
| **Tracking & Continuity** | `phase16_background_tracking_continuity_test.dart`, `phase17_tracking_continuity_and_quality_test.dart`, `tracking_phase1_test.dart` | SQLite background persistence, IPC desync recovery, TrackQualityEngine spike filtering, velocity checks |
| **Basemap & Offline Cache** | `phase13_offline_basemap_test.dart`, `phase14_offline_map_download_test.dart`, `phase15_tile_cache_offline_fallback_test.dart` | MBTilesReader, MBTilesBuilder, PersistentTileCacheStore LRU, FallbackTileProvider |
| **GIS & Geometry Editor** | `phase3a_unified_point_test.dart`, `phase3b_geometry_editor_test.dart`, `phase3c_dynamic_attributes_test.dart`, `phase3d_advanced_gis_test.dart`, `phase7_terrain_measurement_test.dart` | Polymorphic adapter, vertex dragging, midpoint insertion, undo/redo, dynamic attributes, geodesic calculations |
| **Import & Export** | `phase11_kml_kmz_polygon_marking_test.dart`, `phase12_geopdf_test.dart` | KML/KMZ parsers, GeoPDF affine georeferencing, GeoJSON import/export, CSV+WKT export |
| **Project Isolation** | `phase2a_database_migration_test.dart`, `phase2b_project_provider_test.dart`, `phase2c_project_isolation_test.dart`, `phase2d_project_ui_test.dart`, `phase2e_project_integration_test.dart` | Database migrations V1->V11, project isolation across all tables, safety interlock |
| **Tree Mapping AI** | `phase1c1` to `phase1c8` test suites, `tree_mapping_mini_map_test.dart` | TFLite inference pipeline, pass detector, coordinate estimation, tracker performance |
| **GNSS & Navigation** | `phase4_gnss_engine_test.dart`, `phase6_gnss_test.dart`, `phase8_navigation_test.dart` | NMEA parser, SNR metrics, geodesic bearing, arrival detection |

---

## 15. Architecture Maturity Assessment

| Architecture Domain | Maturity Level | Evaluation Notes |
|---|---|---|
| **1. Core Architecture** | **Adequate** | Feature-first organization is clean, but `lib/core/` is underutilized. |
| **2. State Management** | **Strong / Well-structured** | Consistent Riverpod implementation with strong separation between async streams and state machines. |
| **3. Map Rendering Engine** | **Adequate** | `flutter_map` is stable and performant, but `map_screen.dart` is monolithic. |
| **4. Offline Raster** | **Strong / Well-structured** | Robust MBTiles, GeoPDF, and 4-tier `FallbackTileProvider` with persistent SQLite cache. |
| **5. Storage / Database** | **Adequate** | Reliable SQLite migrations (V1->V11) and project isolation, but lacks spatial indexing (R-Tree/SpatiaLite). |
| **6. Geometry Model** | **Strong / Well-structured** | `GisFeature` polymorphic adapter cleanly abstracts multiple entity types. |
| **7. Digitization & Editing** | **Adequate** | Full vertex editing and undo/redo; lacks snapping engine. |
| **8. Dynamic Attributes** | **Strong / Well-structured** | Schema-less JSON attributes with type validation and reserved key guards. |
| **9. Business Hierarchy** | **Architectural Gap** | No relational Estate $\rightarrow$ Afdeling $\rightarrow$ Block tables exist. |
| **10. Import Subsystem** | **Adequate** | GeoJSON, KML, KMZ, GeoPDF, MBTiles working; Shapefile is a stub. |
| **11. Export Subsystem** | **Strong / Well-structured** | Centralized `GisExportService` supporting GeoJSON, KML, KMZ (photos), and CSV. |
| **12. Project Isolation** | **Strong / Well-structured** | Thorough database foreign keys/indexes and provider filtering. |
| **13. Testing** | **Strong / Well-structured** | 39 test suites covering regression across all 17 phases. |

---

## 16. Key Findings & Architectural Debt

| ID | Area | Current State | Evidence | Architectural Impact | Recommendation | Priority |
|---|---|---|---|---|---|---|
| **F-01** | **Map Presentation** | `map_screen.dart` is 1,630 lines orchestrating 14+ UI layers directly. | `lib/features/map/presentation/screens/map_screen.dart` | High maintenance overhead; hard to test individual layers in isolation. | Extract discrete sub-layers into standalone composable widgets (e.g. `GisVectorLayers`, `ActiveTrackingLayer`, `GeometryEditorOverlay`). | **P1** |
| **F-02** | **Persistence Placement** | `TrackDatabase` (1,131 lines) owns all app tables but resides inside `features/tracking/`. | `lib/features/tracking/data/track_database.dart` | Architectural misplacement; causes circular imports between `projects` and `tracking`. | Relocate to `lib/core/database/app_database.dart` or extract domain-specific DAOs. | **P1** |
| **F-03** | **Shapefile Import** | `VectorImportService.importShapefileZip()` accepts ZIP files but returns empty features. | `lib/features/map/domain/services/vector_import_service.dart:136-155` | Users cannot import Shapefiles despite UI options. | Implement pure Dart binary parser for `.shp` + `.dbf` or document limitation. | **P1** |
| **F-04** | **Snapping Engine** | No vertex-to-vertex, vertex-to-edge, or road snapping during digitization. | `lib/features/gis/domain/providers/geometry_editor_provider.dart` | Field digitizing requires manual precision; boundaries can have accidental micro-gaps. | Implement a spatial snapping service using candidate bounding boxes. | **P2** |
| **F-05** | **Business Hierarchy** | Estate $\rightarrow$ Afdeling $\rightarrow$ Block hierarchy is only free-text. | `lib/features/projects/domain/models/project.dart:8` | Cannot aggregate tree counts or GIS features by operational estate units relational-wise. | Introduce `Estate`, `Afdeling`, `Block` relational tables in future phase. | **P2** |
| **F-06** | **Spatial Indexing** | Geometries stored as plain JSON strings in SQLite; bounding box queries done in Dart memory. | `lib/features/tracking/data/track_database.dart:172` | Querying millions of vertices could become memory-heavy. | Evaluate SQLite R-Tree module (`CREATE VIRTUAL TABLE USING rtree`) for large datasets. | **P3** |
| **F-07** | **Empty Core Folders** | `lib/core/constants/`, `lib/core/utils/`, `lib/shared/widgets/` are empty. | Directory inspection | Inconsistent project structure. | Consolidate common constants, formatting utils, and base buttons into core/shared. | **P3** |
| **F-08** | **Package Naming** | `pubspec.yaml` name is `geotrack` while product is `DigiMapper`. | `pubspec.yaml:1` | Inconsistency in imports and build logs. | Plan clean package name synchronization when scheduling major version upgrade. | **P3** |

---

## 17. Recommended Target Architecture

```
                                  PRESENTATION LAYER
   ┌───────────────────────────────────────────────────────────────────────────────┐
   │  Map Canvas | Data Hub | GNSS Dashboard | Settings | Tree Mapping Inspection  │
   │  Composable Overlays: BasemapLayer, GisVectorLayer, TrackingLayer, EditorLayer│
   └───────────────────────────────────────┬───────────────────────────────────────┘
                                           │
                                  STATE NOTIFIERS & PROVIDERS
   ┌───────────────────────────────────────────────────────────────────────────────┐
   │  ActiveProjectNotifier | TrackingNotifier | GeometryEditorNotifier | Basemap  │
   └───────────────────────────────────────┬───────────────────────────────────────┘
                                           │
                                     DOMAIN SERVICES
   ┌───────────────────────────────────────────────────────────────────────────────┐
   │  TrackQualityEngine | GisCalculator | PolygonValidator | SnappingEngine (New) │
   │  GisExportService   | GeoJsonService | GeoPdfParser    | VectorImportService  │
   └───────────────────────────────────────┬───────────────────────────────────────┘
                                           │
                                    REPOSITORY LAYER
   ┌───────────────────────────────────────────────────────────────────────────────┐
   │  ProjectRepository | GisRepository | TrackingRepository | TreeMappingRepo     │
   └───────────────────────────────────────┬───────────────────────────────────────┘
                                           │
                                PERSISTENCE & GIS STORAGE
   ┌───────────────────────────────────────────────────────────────────────────────┐
   │  AppDatabase (SQLite Master) | TileCacheStore (SQLite LRU) | MBTilesReader    │
   │  Future Spatial Index: SQLite R-Tree Module                                   │
   └───────────────────────────────────────────────────────────────────────────────┘
```

---

## 18. Explicit Answers to Audit Questions

1. **Apakah DigiMapper modular atau monolithic?**  
   **Partially Modular / Hybrid Feature-First**. Feature domains are well partitioned in `lib/features/`, but `map_screen.dart` and `track_database.dart` contain monolithic coupling hotspots.
2. **Pattern architecture apa yang benar-benar digunakan?**  
   **Feature-First Layered Architecture with Flutter Riverpod State Management and Hybrid Polymorphic Adapters**.
3. **Apa map rendering engine yang digunakan?**  
   **`flutter_map: 8.3.0`** on top of `latlong2: ^0.9.1`.
4. **Dimana main Map View berada?**  
   `lib/features/map/presentation/screens/map_screen.dart` (`MapScreen`).
5. **Dimana MBTiles/raster engine berada?**  
   `lib/features/map/data/mbtiles_reader.dart`, `mbtiles_builder.dart`, `persistent_tile_cache_store.dart`, and `fallback_tile_provider.dart`.
6. **Apakah GeoPackage/SpatiaLite sudah digunakan?**  
   **NO**. Standard SQLite (`sqflite`) is used without SpatiaLite or `.gpkg`.
7. **Apakah unified geometry model sudah ada?**  
   **YES**, via the `GisFeature` polymorphic adapter in `lib/features/gis/domain/models/gis_feature.dart`.
8. **Apakah geometry editor reusable?**  
   **YES**. `GeometryEditorNotifier` manages both LineString and Polygon editing with undo/redo, vertex dragging, and midpoint insertion.
9. **Apakah snapping sudah tersedia?**  
   **NO**. Snapping is not implemented.
10. **Apakah dynamic attributes sudah tersedia?**  
    **YES**, via `DynamicAttribute` and `attributes_json` SQLite columns across all vector feature tables.
11. **Apakah hierarchy Estate $\rightarrow$ Afdeling $\rightarrow$ Block sudah relational?**  
    **NO**. Location is currently stored only as free-text metadata strings.
12. **Format spatial apa saja yang sudah bisa di-import?**  
    **GeoJSON, KML, KMZ, GeoPDF, MBTiles**. (Shapefile is a stub).
13. **Format spatial apa saja yang sudah bisa di-export?**  
    **GeoJSON, KML, KMZ (with photos), CSV (+WKT), GPX**.
14. **Apakah export sudah centralized?**  
    **YES**, inside `GisExportService` (`lib/features/gis/domain/services/gis_export_service.dart`).
15. **Apakah project isolation berlaku lintas major features?**  
    **YES**, enforced at SQLite schema level (`project_id`) and Riverpod provider filtering.
16. **Apa architectural debt paling relevan?**  
    The 1,630-line `map_screen.dart` monolith, `TrackDatabase` god class placement, stubbed Shapefile import, and lack of snapping.
17. **Komponen mana yang sebaiknya jangan disentuh/refactor karena sudah stabil?**  
    `MBTilesReader`, `FallbackTileProvider`, `PersistentTileCacheStore`, `GeoPdfParser`, `TrackQualityEngine`, `PolygonValidator`, `GisExportService`, `GisFeature` adapters, and `TreeMappingDatabase`.
18. **Area mana yang paling perlu architectural improvement untuk roadmap DigiMapper?**  
    Modularizing `MapScreen` sub-layers, moving `TrackDatabase` to core database, implementing a Snapping Engine, and introducing relational Plantation Hierarchy tables.

---

## 19. Recommended Future Phases

- **Phase 18 — MapScreen Modularization & Presentation Refactor:** Decompose `map_screen.dart` into composable layer widgets without altering business logic.
- **Phase 19 — Core Database Architecture & Repository Consolidation:** Move `TrackDatabase` to `lib/core/database/app_database.dart` and establish formal repository interfaces.
- **Phase 20 — Spatial Snapping Engine:** Introduce vertex and edge snapping during manual digitization and vertex editing.
- **Phase 21 — Relational Plantation Hierarchy:** Introduce `estates`, `afdelings`, and `blocks` relational models and foreign key associations.
- **Phase 22 — Shapefile Binary Parser:** Complete pure Dart Shapefile `.shp` + `.dbf` reader to replace the current stub.

---

## FINAL STATUS

**AUDIT COMPLETE — ARCHITECTURE REPORT READY — AWAITING PM REVIEW**
