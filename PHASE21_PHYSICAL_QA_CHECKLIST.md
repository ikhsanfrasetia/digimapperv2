# PHASE 21 — PHYSICAL QA CHECKLIST: GEOPACKAGE & BINARY SHAPEFILE

## Preparation
- **Device**: Android physical phone or emulator with DigiMapper Debug APK installed (`app-debug.apk`).
- **External Tools**: QGIS 3.x on Desktop for cross-software dataset validation.
- **Pre-loaded Files**: Sample test Shapefile ZIP archives and GeoPackage `.gpkg` files.

---

## A. SHAPEFILE IMPORT

### QA-01: Point Shapefile Import
1. Open DigiMapper, go to Layer Manager, tap **+ Tambah Layer**.
2. Select a `.zip` archive containing `points.shp`, `points.shx`, `points.dbf`, `points.prj`.
3. Verify points appear as markers on the map at the correct coordinates.
- [ ] PASS / [ ] FAIL | Notes:

### QA-02: PolyLine Shapefile Import
1. In Layer Manager, import a Line Shapefile ZIP (`roads.zip`).
2. Verify polylines render smoothly with accurate vertex sequences.
- [ ] PASS / [ ] FAIL | Notes:

### QA-03: Polygon Shapefile Import
1. In Layer Manager, import a Polygon Shapefile ZIP (`blocks.zip`).
2. Verify polygon boundary and fill render, and block label markers are displayed at centroids.
- [ ] PASS / [ ] FAIL | Notes:

### QA-04: Multipart Shapefile Import
1. Import a Shapefile ZIP containing multi-part geometries (e.g. non-contiguous concession blocks).
2. Verify all decomposed polygon parts render without crashing or geometry merging.
- [ ] PASS / [ ] FAIL | Notes:

### QA-05: DBF Attributes Inspection
1. Tap a polygon or point feature from the imported Shapefile layer.
2. Open Feature Inspector and verify DBF fields (Text, Numeric, Boolean, Date) are displayed.
- [ ] PASS / [ ] FAIL | Notes:

### QA-06: PRJ & CRS Handling
1. Import a Shapefile with standard WGS84 (`.prj`).
2. Verify coordinates align perfectly with basemap imagery.
- [ ] PASS / [ ] FAIL | Notes:

### QA-07: Corrupted / Incomplete ZIP Validation
1. Attempt to import a ZIP missing `.shp` or containing path traversal `../../`.
2. Verify an informative error SnackBar appears without crashing the application.
- [ ] PASS / [ ] FAIL | Notes:

### QA-08: Layer Manager Controls
1. Toggle visibility ON/OFF for the imported Shapefile layer.
2. Adjust layer opacity slider and verify visual response.
- [ ] PASS / [ ] FAIL | Notes:

### QA-09: Project Isolation on Import
1. Import Shapefile while in Project Alpha. Switch to Project Beta.
2. Verify the imported layer is hidden or scoped appropriately. Switch back to Project Alpha and verify restoration.
- [ ] PASS / [ ] FAIL | Notes:

### QA-10: Offline Import
1. Turn on Airplane Mode.
2. Import a local Shapefile ZIP from internal storage. Verify 100% offline completion.
- [ ] PASS / [ ] FAIL | Notes:

---

## B. SHAPEFILE EXPORT

### QA-11: Export All to Shapefile ZIP
1. In a project with points, lines, and polygons, open Export Dialog.
2. Select **ESRI Shapefile ZIP (.zip)** and tap **BAGIKAN / SIMPAN**.
3. Verify ZIP is generated and native share sheet appears.
- [ ] PASS / [ ] FAIL | Notes:

### QA-12: Export Selected Features to Shapefile ZIP
1. Use bulk selection on map to select 3 specific features.
2. Export as Shapefile ZIP. Verify only the selected 3 features are contained in the output.
- [ ] PASS / [ ] FAIL | Notes:

### QA-13: SHP/SHX/DBF/PRJ File Synchronization
1. Extract the exported `.zip` archive on a PC.
2. Verify `.shp`, `.shx`, `.dbf`, `.prj`, and `.cpg` exist with matching base names and valid file sizes.
- [ ] PASS / [ ] FAIL | Notes:

### QA-14: DBF Column Formatting
1. Inspect the exported `.dbf` file in a DBF viewer or spreadsheet tool.
2. Verify sanitized 10-character column headers and correctly formatted values.
- [ ] PASS / [ ] FAIL | Notes:

### QA-15: PRJ Specification
1. Inspect `.prj` content in text editor. Verify WGS84 coordinate reference system WKT definition.
- [ ] PASS / [ ] FAIL | Notes:

### QA-16: QGIS Interoperability (Shapefile)
1. Open QGIS on desktop. Drag and drop the exported `.shp` files.
2. Verify geometry renders accurately, attribute table displays all columns, and CRS is detected as `EPSG:4326`.
- [ ] PASS / [ ] FAIL | Notes:

---

## C. GEOPACKAGE IMPORT

### QA-17: Open Standalone .gpkg
1. In Layer Manager, tap **+ Tambah Layer** and pick a `.gpkg` file.
2. Verify file is opened and layer is added successfully.
- [ ] PASS / [ ] FAIL | Notes:

### QA-18: Feature Tables Discovery
1. Import a GeoPackage containing multiple tables (`points`, `lines`, `polygons`).
2. Verify all feature tables are parsed into map vector elements.
- [ ] PASS / [ ] FAIL | Notes:

### QA-19: GeoPackage Geometry Parsing
1. Verify point markers, polylines, and polygons render at their exact coordinates.
- [ ] PASS / [ ] FAIL | Notes:

### QA-20: Attributes Inspection (.gpkg)
1. Tap an imported GeoPackage feature. Verify dynamic attributes table matches source SQLite columns.
- [ ] PASS / [ ] FAIL | Notes:

### QA-21: GeoPackage CRS Handling
1. Verify `srs_id` 4326 is mapped to WGS84 coordinates on the map.
- [ ] PASS / [ ] FAIL | Notes:

### QA-22: Project Isolation on GPKG Import
1. Verify imported GPKG layer is scoped to the active project.
- [ ] PASS / [ ] FAIL | Notes:

---

## D. GEOPACKAGE EXPORT

### QA-23: Export All to GeoPackage (.gpkg)
1. In active project with GIS data, select **OGC GeoPackage (.gpkg)** in Export Dialog.
2. Complete export. Verify `.gpkg` file is generated.
- [ ] PASS / [ ] FAIL | Notes:

### QA-24: Export Selected to GeoPackage
1. Select 2 lines and 1 polygon. Export to GeoPackage.
2. Verify output contains only the chosen features.
- [ ] PASS / [ ] FAIL | Notes:

### QA-25: OGC Metadata Tables Structure
1. Open exported `.gpkg` in SQLite viewer or QGIS.
2. Verify existence and validity of `gpkg_spatial_ref_sys`, `gpkg_contents`, and `gpkg_geometry_columns`.
- [ ] PASS / [ ] FAIL | Notes:

### QA-26: Geometry Blob Validity
1. Verify geometry blobs start with magic bytes `GP` (0x47, 0x50) and valid WKB payloads.
- [ ] PASS / [ ] FAIL | Notes:

### QA-27: QGIS Interoperability (GeoPackage)
1. Drag and drop exported `.gpkg` into QGIS.
2. Verify all layers load seamlessly, geometries render, and attribute table is complete.
- [ ] PASS / [ ] FAIL | Notes:

---

## E. ROUNDTRIP & COMPATIBILITY

### QA-28: DigiMapper -> Shapefile -> DigiMapper Roundtrip
1. Export project features to Shapefile ZIP.
2. Import the resulting ZIP back into DigiMapper as a new layer.
3. Verify geometry boundaries and attributes match the original native features.
- [ ] PASS / [ ] FAIL | Notes:

### QA-29: DigiMapper -> GeoPackage -> DigiMapper Roundtrip
1. Export project features to `.gpkg`.
2. Import the resulting `.gpkg` back into DigiMapper as a new layer.
3. Verify feature counts, geometries, and attribute keys match.
- [ ] PASS / [ ] FAIL | Notes:

### QA-30: Phase 18 Block Compatibility
1. In a Plantation Project with Estate -> Afdeling -> Block hierarchy, export to Shapefile and GeoPackage.
2. Verify Block polygon boundaries and `block_code`, `sph` attributes survive the roundtrip.
- [ ] PASS / [ ] FAIL | Notes:

### QA-31: Phase 19 Infrastructure Compatibility
1. In a project containing Road Main, Road Collection, Bridge, Culvert, Drain Primary/Secondary, and TPB, export to Shapefile and GeoPackage.
2. Verify all 7 preset types retain their canonical attributes (`infrastructure_type`, `surface`, `width_m`, etc.).
- [ ] PASS / [ ] FAIL | Notes:

### QA-32: Phase 20 Spatial Snapping Compatibility
1. Convert an imported GeoPackage/Shapefile feature to native geometry.
2. Edit geometry with Spatial Snapping enabled. Verify snapping to vertices/edges works smoothly.
- [ ] PASS / [ ] FAIL | Notes:

### QA-33: Existing Formats Regression (GeoJSON, KML, KMZ, CSV)
1. Perform GeoJSON, KML, KMZ, and CSV exports.
2. Verify each format continues to export without regression.
- [ ] PASS / [ ] FAIL | Notes:
