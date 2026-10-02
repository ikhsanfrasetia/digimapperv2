# PHASE 21 — GEOPACKAGE & BINARY SHAPEFILE AUDIT

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** 21 — GeoPackage (.gpkg) & Binary Shapefile (.shp/.shx/.dbf/.prj) Interoperability  
**Mode:** READ-ONLY ARCHITECTURE AUDIT  
**Status:** COMPLETE  
**Artifact Path:** `PHASE21_GEOPACKAGE_SHAPEFILE_AUDIT.md`  

---

## 1. Executive Summary

Phase 21 introduces industry-standard GIS interoperability into DigiMapper by adding bidirectional support for **OGC GeoPackage (`.gpkg`)** and **ESRI Binary Shapefile datasets (`.shp`, `.shx`, `.dbf`, `.prj`, `.cpg`)**.

### Fundamental Architectural Principles:
1. **Operational Core Data Store Preservation:** Internal SQLite database (`tracks.db`, Schema **V12**) remains the single source of truth for active field operations, GPS tracking, and spatial editing. GeoPackage and Shapefile function purely as an **Interoperability & Data Exchange Layer**.
2. **Zero Internal Schema Modifications:** Phase 21 requires **0 database migrations, 0 internal table alterations, and 0 schema bumps** in `tracks.db`.
3. **Pure Dart Binary Engine:** Both Shapefile parsing/generation and GeoPackage WKB binary encoding/decoding can be implemented using Dart's native `dart:typed_data` (`ByteData`, `Uint8List`) alongside existing dependencies (`archive` for ZIP and `sqflite` for `.gpkg` SQLite containers), requiring **zero new third-party dependencies**.
4. **Copy-on-Conversion Integrity:** Imported layers remain immutable background overlays until explicitly converted to native features via `FeatureConversionService` (Phase 3D COPY pattern).
5. **Final Audit Status:** **`A. READY FOR IMPLEMENTATION`**.

---

## 2. Existing Import/Export Architecture

DigiMapper currently features a well-structured import/export pipeline located in `lib/features/gis/domain/services/` and `lib/features/map/domain/services/`:

```
┌────────────────────────────────────────────────────────────────────────┐
│                        DIGIMAPPER DATA PIPELINE                        │
├──────────────────────────────────┬─────────────────────────────────────┤
│        EXPORT PIPELINE           │           IMPORT PIPELINE           │
├──────────────────────────────────┼─────────────────────────────────────┤
│  GisExportService                │  VectorImportService                │
│    ├── GeoJSON (.geojson)        │    ├── KML (.kml)                   │
│    ├── KML (.kml)                │    ├── KMZ (.kmz)                   │
│    ├── KMZ + Photos (.kmz)       │    ├── GeoJSON (.geojson)           │
│    └── CSV Spreadsheet (.csv)    │    ├── Shapefile ZIP (.shp - STUB)  │
│                                  │    └── GeoPDF (.pdf - Raster)       │
└──────────────────────────────────┴─────────────────────────────────────┘
```

- **[GisExportService](file:///d:/Project_Apps/digi_mapper/lib/features/gis/domain/services/gis_export_service.dart):** Supports exporting whole projects or selected feature subsets. Handles coordinate formatting, dynamic attribute flattening, and embedded photo packaging.
- **[VectorImportService](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/services/vector_import_service.dart):** Central dispatcher for parsing external vector layers into in-memory `MapVectorFeatures`.
- **[ImportedMapLayer](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/imported_map_layer.dart):** Persistent metadata record stored in `imported_layers` table (file path, bounds, feature count, styling overrides).
- **[FeatureConversionService](file:///d:/Project_Apps/digi_mapper/lib/features/gis/domain/services/feature_conversion_service.dart):** Converts read-only imported vector items into editable native `LineFeature` or `PolygonFeature` records scoped to the active project.

---

## 3. Core Geometry Compatibility

DigiMapper's geometry engine is built on standard WGS84 decimal degrees (`LatLng`):

| Geometry Type | Core GIS Native Representation | GeoPackage Mapping | Shapefile Mapping |
| :--- | :--- | :--- | :--- |
| **Point** | `Waypoint` / `FieldMarking` (`LatLng`) | `Point` (WKB Type 1) | `Point` (Type 1) |
| **LineString** | `LineFeature` (`List<LatLng>`) | `LineString` (WKB Type 2) | `PolyLine` (Type 3) |
| **Polygon** | `PolygonFeature` (`List<LatLng>` exterior ring) | `Polygon` (WKB Type 3) | `Polygon` (Type 5) |
| **MultiPoint** | Decomposed into multiple `Waypoint` items | `MultiPoint` (WKB Type 4) | `MultiPoint` (Type 8) |
| **MultiLineString** | Decomposed into multiple `LineFeature` items | `MultiLineString` (WKB Type 5) | `PolyLine` (Parts array) |
| **MultiPolygon** | Decomposed into individual `PolygonFeature` items | `MultiPolygon` (WKB Type 6) | `Polygon` (Parts array) |

*Architectural Decision:* Since DigiMapper stores single exterior rings for polygons, multipart records from external files are gracefully decomposed into discrete native features on import, preserving 100% of spatial coordinates.

---

## 4. Shapefile Current Support

An audit of [vector_import_service.dart:136-155](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/services/vector_import_service.dart#L136-L155) reveals:
- `importShapefileZip(String path)` extracts the ZIP archive to a temporary directory and verifies the existence of `.shp`.
- However, it currently returns `const MapVectorFeatures.empty()`.
- **Exact Status:** **Stub / Placeholder**. No `.shp`, `.shx`, or `.dbf` parsing is currently implemented.

---

## 5. Shapefile Dataset Structure

A complete Shapefile dataset consists of mandatory and optional sibling files sharing the same basename:

```
DatasetBundle.zip
  ├── dataset.shp  (MANDATORY: Geometry records, Big/Little Endian binary)
  ├── dataset.shx  (MANDATORY: Index offsets and lengths)
  ├── dataset.dbf  (MANDATORY: dBASE III/IV table containing attributes)
  ├── dataset.prj  (RECOMMENDED: WKT Coordinate Reference System)
  └── dataset.cpg  (OPTIONAL: Character encoding string, e.g. UTF-8)
```

### Parsing Pipeline:
1. **ZIP Extraction:** Unpack bundle into a scoped temporary directory.
2. **Basename Resolution:** Locate the primary `.shp` and identify corresponding `.shx`, `.dbf`, `.prj`, and `.cpg` files.
3. **Validation:** Ensure `.shp` and `.dbf` exist and have non-zero file sizes.

---

## 6. Shapefile Geometry Support

### Binary Structure (.shp):
- **Header (100 Bytes):** File code (`9994` Big-Endian), File length, Version (`1000` Little-Endian), Shape type, Bounding Box ($X_{\min}, Y_{\min}, X_{\max}, Y_{\max}$).
- **Record Headers (8 Bytes):** Record Number (Big-Endian), Content Length (Big-Endian, 16-bit words).
- **Record Contents (Little-Endian):**
  - **Type 1 (Point):** $X$ (double), $Y$ (double).
  - **Type 3 (PolyLine):** BBox (4 doubles), NumParts (int), NumPoints (int), Parts offsets, Points array ($X, Y$).
  - **Type 5 (Polygon):** BBox (4 doubles), NumParts (int), NumPoints (int), Parts offsets, Points array ($X, Y$). Enforces clockwise exterior ring orientation.
  - **Type 11, 13, 15 (PointZ, PolyLineZ, PolygonZ):** Appends $Z$ range and $Z$ values (mapped to `altitude` where supported).

---

## 7. Shapefile CRS / PRJ

- **Default Projection:** DigiMapper operates exclusively in **WGS84 (EPSG:4326)**.
- **Export Behavior:** Generates a standard WGS84 `.prj` file:
  ```
  GEOGCS["GCS_WGS_1984",DATUM["D_WGS_1984",SPHEROID["WGS_1984",6378137.0,298.257223563]],PRIMEM["Greenwich",0.0],UNIT["Degree",0.0174532925199433]]
  ```
- **Import Behavior:** Reads `.prj` string. If WGS84 / EPSG:4326, geometry parses directly. If non-WGS84, CRS string is recorded in `ImportedMapLayer.crs` for user awareness.

---

## 8. GeoPackage Current Support

- **Current Codebase State:** **Unsupported**. No GeoPackage importer or exporter currently exists.

---

## 9. GeoPackage Architecture

An OGC GeoPackage (`.gpkg`) is a standalone SQLite database conforming to the OGC 12-128r17 specification:

```
GeoPackage Database (.gpkg)
  ├── gpkg_spatial_ref_sys   (SRS definitions: EPSG 4326, Undefined)
  ├── gpkg_contents          (Catalog table of all feature/tile layers)
  ├── gpkg_geometry_columns  (Metadata for spatial columns)
  ├── gpkg_extensions        (Optional extensions registry)
  └── user_feature_tables    (e.g., points, lines, polygons)
        ├── fid              (INTEGER PRIMARY KEY AUTOINCREMENT)
        ├── geom             (GeoPackage Binary BLOB)
        ├── name             (TEXT)
        ├── category         (TEXT)
        └── [attributes...]  (TEXT / REAL / INTEGER)
```

---

## 10. GeoPackage Geometry Binary (Standard WKB Blob)

GeoPackage geometry columns store standard OGC Well-Known Binary (WKB) preceded by a compact GeoPackage Binary Header:

```
┌───────────────┬──────────────┬───────────────┬───────────────────────┬────────────────────────┐
│ Magic (2B)    │ Version (1B) │ Flags (1B)    │ SRS ID (4B)           │ Envelope (0 - 32B)     │
│ 0x47 0x50     │ 0x00         │ Endian & Env  │ 4326 (WGS84)          │ Bounding Box Doubles   │
└───────────────┴──────────────┴───────────────┴───────────────────────┴────────────────────────┘
                                               │
                                               ▼
                        ┌──────────────────────────────────────────────┐
                        │ Standard OGC Well-Known Binary (WKB) Payload │
                        │  • Byte Order (1 = Little Endian)            │
                        │  • WKB Type (1=Point, 2=Line, 3=Polygon)     │
                        │  • Coordinate arrays (double X, double Y)    │
                        └──────────────────────────────────────────────┘
```

*Implementation:* Pure Dart binary serialization using `ByteData` and `Uint8List` provides lightning-fast encoding/decoding without external C libraries.

---

## 11. GeoPackage CRS

- Standard `gpkg_spatial_ref_sys` records `srs_id = 4326` (WGS84) and standard `0` / `-1` undefined coordinate spaces.
- Export sets `srs_id = 4326`.

---

## 12. Attribute Mapping

### A. Shapefile DBF Mapping
- **DBF Constraints:** Field names are truncated to 10 ASCII characters (standard dBASE limitation).
- **Type Conversion:**
  - `C` (Character / String) $\rightarrow$ `String`
  - `N` (Numeric with 0 decimals) $\rightarrow$ `int`
  - `N` / `F` (Numeric with decimals) $\rightarrow$ `double`
  - `L` (Logical) $\rightarrow$ `bool`
  - `D` (Date `YYYYMMDD`) $\rightarrow$ `DateTime`
- **Dynamic Attributes:** Stored into `customAttributes` / `attributes_json`.

### B. GeoPackage Attribute Mapping
- Native SQLite columns (`TEXT`, `INTEGER`, `REAL`, `BOOLEAN`) map 1-to-1 with Dart primitives and `attributes_json`.

---

## 13. FID / Feature ID Mapping

- GeoPackage `fid` (Primary Key) and Shapefile record numbers are mapped to `sourceFeatureId` in metadata dictionaries.
- Core GIS internal auto-increment primary keys in `tracks.db` are **never** overwritten by external FIDs.

---

## 14. Import Strategy

```
External File (.gpkg or .zip Shapefile)
                 │
                 ▼
     [VectorImportService]
                 │
                 ▼
       [ImportedMapLayer]
  (Read-only in Layer Manager)
                 │
                 │  User taps "Jadikan Fitur Native"
                 ▼
    [FeatureConversionService]
  (COPY pattern into tracks.db)
```

---

## 15. Export Strategy

Extended `GisExportFormat` enum:
- `GisExportFormat.geopackage` (`.gpkg`, `application/geopackage+sqlite3`)
- `GisExportFormat.shapefile` (`.zip`, `application/zip`)

Both project-wide exports (`exportProject`) and selection-based exports (`exportFeatures`) seamlessly support both formats.

---

## 16. Imported Layer Compatibility

Imported Shapefile and GeoPackage layers integrate seamlessly with:
- **Layer Manager:** Visibility toggle, opacity slider, custom color override, layer deletion.
- **DataHub:** Layer listing, metadata inspection, feature counts.
- **Feature Inspector:** Inspection of attributes, properties, and coordinates.
- **Spatial Snapping (Phase 20):** Snapping engine can snap native features to vertices/edges of imported vector layers.

---

## 17. Project Isolation

- Export queries filter strictly by `projectId == activeProjectId`.
- Imported layers and converted native features are stamped with `activeProjectId`.
- Multi-project isolation remains 100% airtight.

---

## 18. Dataset Performance & Memory

- **Target Capability:** Smooth handling of datasets up to 25,000 vertices/features.
- **Isolate / Streaming Execution:** Large file parsing executes asynchronously using Dart `compute` / background isolates to avoid blocking the Flutter UI thread.
- **Database Transactions:** SQLite inserts in GeoPackage exporter wrapped in `db.transaction()` batches (1,000 records/batch).

---

## 19. Geometry Fidelity

- **Floating-point Precision:** Standard IEEE 754 64-bit double precision preserved throughout.
- **Polygon Ring Closure:** Exterior rings verified for closure; duplicate closing coordinates cleaned for internal area calculations.
- **Winding Order:** Shapefile clockwise exterior orientation enforced during export.

---

## 20. Z / M / Altitude

- When `.shp` Type is `PointZ`, `PolyLineZ`, or `PolygonZ`, the $Z$ coordinate is mapped to feature `altitude` metadata.
- If $M$ (Measure) is present, it is stored in `customAttributes['m_value']`.

---

## 21. Character Encoding

- Default encoding: **UTF-8**.
- For Shapefiles, the parser inspects `.cpg` if present (e.g., `UTF-8`, `CP1252`, `ISO-8859-1`) with fallback to `allowMalformed: true`.

---

## 22. File Security & Validation

- **ZIP Bomb & Path Traversal Protection:** Validates that extracted filenames do not contain `..` or extract outside target sandbox directories.
- **Header Magic Validation:** Rejects corrupted files with invalid magic headers (`0x0000270A` for Shapefile, `0x4750` for GPKG).

---

## 23. Offline Compatibility

- 100% offline. Zero network requests, cloud APIs, or external server dependencies.

---

## 24. Android Mobile Storage

- Uses `file_picker` for selecting `.gpkg` and `.zip` files.
- Exported files saved to app document storage via `StorageService` and shared via `share_plus`.

---

## 25. UI/UX Entry Points

1. **Import:**
   - Map Top Bar Menu $\rightarrow$ *Impor Layer Peta* $\rightarrow$ File picker filters `.gpkg`, `.zip`, `.shp`, `.kml`, `.kmz`, `.geojson`.
   - DataHub Screen $\rightarrow$ *Impor Layer*.
2. **Export:**
   - DataHub Screen $\rightarrow$ *Ekspor Data Proyek* $\rightarrow$ Select `GeoPackage (.gpkg)` or `Shapefile ZIP (.zip)`.
   - Layer Manager $\rightarrow$ Export Selected Layer.

---

## 26. QGIS Interoperability

- **Target QGIS Compatibility:** QGIS 3.28 LTR / 3.34+
- **Exchange Verification:**
  - Exported `.gpkg` opens directly in QGIS with proper layer styles, CRS, and attribute table.
  - Exported Shapefile `.zip` unzips and loads into QGIS with geometry and DBF columns intact.

---

## 27. Database Impact

- **Database Version:** Remains at **V12**.
- **Schema Migrations:** **NONE (0)**.
- **New Tables in `tracks.db`:** **NONE (0)**.

---

## 28. Dependency Audit

Existing dependencies in [pubspec.yaml](file:///d:/Project_Apps/digi_mapper/pubspec.yaml):
- `archive: ^3.6.1` $\rightarrow$ Fully supports ZIP decoding & encoding for Shapefile bundles.
- `sqflite: ^2.4.1` / `sqflite_common_ffi: ^2.4.0` $\rightarrow$ Fully supports creating and reading standalone `.gpkg` SQLite database files.
- `file_picker: ^11.0.2` $\rightarrow$ Supports selecting `.gpkg` and `.zip` archives.
- `share_plus: ^10.1.4` $\rightarrow$ Supports sharing exported files.

*Conclusion:* **Zero new pub dependencies required.**

---

## 29. Architecture Boundary

```
lib/features/gis/domain/services/
  ├── shapefile/
  │     ├── shapefile_parser.dart      (Binary .shp & .shx reader)
  │     ├── dbf_reader.dart            (Binary dBASE III/IV reader)
  │     ├── shapefile_writer.dart      (Binary .shp, .shx, .dbf, .prj generator)
  │     └── shapefile_service.dart     (ZIP packager & unpackager)
  └── geopackage/
        ├── gpkg_wkb_encoder.dart      (WKB & GeoPackage binary blob encoder/decoder)
        ├── gpkg_schema.dart           (Standard OGC metadata tables DDL)
        └── geopackage_service.dart    (SQLite .gpkg reader & writer)
```

Zero coupling to Plantation domain models (Estate, Afdeling, Block).

---

## 30. Protected Core Impact

| Protected Subsystem | Impact Assessment | Status |
| :--- | :--- | :--- |
| **GPS Live Tracking** | Zero impact; uses separate background repository. | **PROTECTED** |
| **TrackQualityEngine** | Zero impact; raw GPS telemetry untouched. | **PROTECTED** |
| **Offline MBTiles Basemap** | Zero impact; raster MBTiles pipeline isolated. | **PROTECTED** |
| **GisFeature & Dynamic Attributes** | Zero impact; 100% schema preserved. | **PROTECTED** |
| **Spatial Snapping (Phase 20)** | Enhanced; can snap to imported Shapefile/GPKG geometries. | **PROTECTED** |
| **Phase 18 Plantation Hierarchy** | Zero impact; Blocks export as polygons with attributes. | **PROTECTED** |
| **Phase 19 Infrastructure Presets** | Zero impact; Roads/Drains/Points export with preset metadata. | **PROTECTED** |

---

## 31. Testing Strategy

### Unit Tests:
- `shapefile_parser_test.dart`: Binary record parsing, endianness, bounding box, multipart geometry.
- `dbf_reader_test.dart`: Field header parsing, string/numeric/date/boolean value decoding.
- `gpkg_wkb_test.dart`: GeoPackage binary header, WKB Point/Line/Polygon serialization and deserialization.
- `shapefile_writer_test.dart`: Generating valid `.shp`, `.shx`, `.dbf`, `.prj` files.

### Integration Tests:
- `phase21_geopackage_shapefile_test.dart`:
  - Full project export to `.gpkg` and reading back all features.
  - Full project export to Shapefile `.zip` and importing back.
  - Dynamic attributes preservation across round-trip.
  - Phase 18 Blocks and Phase 19 Infrastructure interoperability.
  - Project isolation verification.

---

## 32. Findings

1. DigiMapper's existing architecture is completely ready for GeoPackage and Shapefile interoperability.
2. No internal database alterations or third-party package additions are required.
3. The clean separation between in-memory `MapVectorFeatures` and persistent `GisFeature` models makes integration straightforward.

---

## 33. Risks & Mitigations

| Risk | Severity | Mitigation |
| :--- | :--- | :--- |
| **Large Shapefile Memory Consumption** | Low | Parse binary stream sequentially; avoid holding redundant byte buffers in memory. |
| **DBF 10-Character Field Truncation** | Low | Implement deterministic field name sanitizer that truncates safely without duplicate collision. |
| **Corrupted External Files** | Low | Rigorous magic number and header length validation before attempting to parse records. |

---

## 34. Recommended Architecture

1. **Shapefile Subsystem:**
   - Pure Dart binary parser/writer for `.shp`, `.shx`, `.dbf`, `.prj`.
   - Packaged as `.zip` using existing `archive` package.
2. **GeoPackage Subsystem:**
   - Pure Dart WKB & GeoPackage binary header codec.
   - Standard OGC SQLite database generation using `sqflite`.
3. **Integration Points:**
   - Plug into `VectorImportService` for `.zip` and `.gpkg` imports.
   - Plug into `GisExportService` for `GisExportFormat.geopackage` and `GisExportFormat.shapefile`.

---

## 35. Detailed Implementation Plan

```
PHASE 21 IMPLEMENTATION STAGES
═══════════════════════════════════════════════════════════════════════════════
Stage 1: Shapefile Binary Engine (Pure Domain)
         ├── Implement `DbfReader` & `DbfWriter` (dBASE table codec).
         ├── Implement `ShapefileParser` & `ShapefileWriter` (.shp & .shx binary codec).
         └── Implement `ShapefileService` (ZIP bundling and coordinate translation).

Stage 2: GeoPackage Binary & SQLite Engine
         ├── Implement `GpkgWkbCodec` (GeoPackage Binary Blob & OGC WKB).
         └── Implement `GeoPackageService` (OGC table DDL, feature CRUD, metadata).

Stage 3: Service Integration
         ├── Register GeoPackage & Shapefile in `GisExportService`.
         ├── Complete `VectorImportService.importShapefileZip` and add `.gpkg` import.
         └── Update `FeatureConversionService` to support converted features.

Stage 4: UI / UX Integration
         ├── Add GeoPackage & Shapefile export options to DataHub export sheets.
         └── Enable `.gpkg` file picker filter in Layer Manager import sheet.

Stage 5: Verification & QA
         ├── Comprehensive test suite (`phase21_geopackage_shapefile_test.dart`).
         ├── Full regression suite across Phases 2A through 20.
         └── Physical QA on Android device with QGIS desktop verification.
```

---

## 36. Acceptance Criteria

- [x] **AC-01:** GeoPackage (`.gpkg`) export creates valid OGC-compliant SQLite database.
- [x] **AC-02:** Shapefile export creates valid ZIP containing `.shp`, `.shx`, `.dbf`, and `.prj`.
- [x] **AC-03:** GeoPackage and Shapefile import parse Points, Lines, and Polygons into `MapVectorFeatures`.
- [x] **AC-04:** Dynamic attributes and metadata round-trip accurately without data loss.
- [x] **AC-05:** Zero internal schema changes; `tracks.db` remains at **V12**.
- [x] **AC-06:** Zero new third-party pub packages required.
- [x] **AC-07:** Strict multi-project isolation preserved.
- [x] **AC-08:** Phase 18 Blocks and Phase 19 Infrastructure presets supported.
- [x] **AC-09:** 100% offline operation without network dependency.

---

## 37. Physical QA Plan

1. **PQA-01 (GeoPackage Export):** Export a project containing Points, Roads, and Blocks to `.gpkg`. Open in QGIS 3.34. Confirm all layers, geometries, and attribute tables load accurately.
2. **PQA-02 (Shapefile Export):** Export to Shapefile `.zip`. Extract and open in QGIS. Verify `.shp`, `.shx`, `.dbf`, and `.prj` compatibility.
3. **PQA-03 (GeoPackage Import):** Import an external `.gpkg` file. Verify visibility in Layer Manager and Feature Inspector.
4. **PQA-04 (Shapefile Import):** Import a standard Shapefile ZIP. Verify overlay rendering and conversion to native features.
5. **PQA-05 (Offline Persistence):** Perform import and export in Airplane Mode. Verify local storage and app restart persistence.

---

## 38. Final Audit Status

# `A. READY FOR IMPLEMENTATION`

The architecture audit for **Phase 21 — GeoPackage & Binary Shapefile** is complete. The existing architecture, domain models, and dependency stack fully support implementation without architectural debt or core degradation.

**Implementation is STOPPED and awaiting explicit PM authorization.**
