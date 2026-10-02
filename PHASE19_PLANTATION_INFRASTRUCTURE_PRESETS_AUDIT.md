# PHASE 19 — PLANTATION INFRASTRUCTURE PRESETS AUDIT

**Product:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** 19 — Plantation Infrastructure Presets  
**Audit Mode:** READ-ONLY ARCHITECTURE AUDIT  
**Date:** 2026-10-02  
**Auditor:** Antigravity Architecture & Code Review Subsystem  

---

## 1. Executive Summary

This audit evaluates the architectural readiness of DigiMapper (`geotrack`) for **Phase 19: Plantation Infrastructure Presets**.

The objective of Phase 19 is to provide specialized field infrastructure templates (**Road Main, Road Collection, Bridge, Culvert, Drain Primary, Drain Secondary, TPB**) as domain presets running directly on top of the existing, stable Core GIS engine:
```
Core GIS Engine (Stable)
  ├── GisFeature (Polymorphic Adapter)
  ├── Geometry Editor (Point & Polyline Drawing)
  ├── Dynamic Attributes Engine (Phase 3C JSON Schema)
  └── SQLite Persistence (tracks.db: waypoints, lines, areas)
        ↓
Plantation Infrastructure Presets (Phase 19 Extension)
  ├── Predefined Geometry Types (Point / Line)
  ├── Domain Specific Color & Stroke Styling
  ├── Predefined Business Attributes (Condition, Width, Material, Capacity)
  └── Hierarchy Association (Optional Estate / Afdeling / Block Linkage)
```

**Key Architectural Conclusion:**  
DigiMapper's existing polymorphic GIS architecture, Dynamic Attributes engine (Phase 3C), and Project Capabilities system (Phase 18) are **100% prepared** to support Phase 19 **without any database schema changes, new tables, or alterations to the Core GIS geometry engine**.

---

## 2. Current Architecture

| System Component | Existing Implementation | Phase 19 Role |
|:---|:---|:---|
| **Core Entity System** | `GisFeature` (`PointGisFeature`, `LineGisFeature`, `PolygonGisFeature`) | Wraps infrastructure records seamlessly. |
| **Attribute Engine** | `FeatureAttributeService` + `attributes_json` | Stores preset key-value attributes. |
| **Geometry Creation** | `PointCreatorSheet` (Points) & `MeasurementNotifier` / `PolygonMarkingProvider` (Lines/Polygons) | Captures GPS / canvas coordinates for presets. |
| **Geometry Editing** | `GeometryEditorNotifier` | Enables vertex editing, midpoint insertion, and undo/redo for infrastructure polylines. |
| **Persistence** | SQLite `tracks.db` (`waypoints`, `lines`, `areas` tables) | Stores geometry and metadata with `project_id` scoping. |
| **State Management** | Riverpod (`projectCapabilitiesProvider.enableInfrastructurePresets`) | Activates infrastructure UI exclusively for Plantation projects. |
| **Export Service** | `GisExportService` (GeoJSON, KML, KMZ, CSV) | Serializes dynamic infrastructure attributes into export files automatically. |

---

## 3. Core GIS Feature Type Mapping

Each infrastructure type is mapped to an existing Core GIS geometry classification:

| Infrastructure Preset | Target Core GIS Type | Geometry Classification | Underlying Table | Default Styling |
|:---|:---|:---|:---|:---|
| **1. Road Main (Jalan Utama)** | `LineFeature` | `GisGeometryType.lineString` | `lines` | `#E65100` (Deep Orange), `strokeWidth: 4.5` |
| **2. Road Collection (Jalan Koleksi)** | `LineFeature` | `GisGeometryType.lineString` | `lines` | `#FF9800` (Orange), `strokeWidth: 3.0` |
| **3. Bridge (Jembatan)** | `Waypoint` / `LineFeature` | `GisGeometryType.point` (Standard) | `waypoints` | `#607D8B` (Blue Grey), `icon: straighten` |
| **4. Culvert (Gorong-gorong)** | `Waypoint` | `GisGeometryType.point` | `waypoints` | `#795548` (Brown), `icon: radio_button_checked` |
| **5. Drain Primary (Parit Utama)** | `LineFeature` | `GisGeometryType.lineString` | `lines` | `#00BCD4` (Cyan), `strokeWidth: 3.5` |
| **6. Drain Secondary (Parit Sekunder)** | `LineFeature` | `GisGeometryType.lineString` | `lines` | `#4DD0E1` (Light Cyan), `strokeWidth: 2.5` |
| **7. TPB (Tempat Pengumpulan Buah)** | `Waypoint` | `GisGeometryType.point` | `waypoints` | `#FFC107` (Amber), `icon: inventory_2` |

> **Audit Finding:** All 7 infrastructure presets map directly to existing `LineFeature` (lines) and `Waypoint` (points). No custom or unsupported geometry types are required.

---

## 4. Feature Creation Flow Audit

### Current Workflow
1. **Points:** `MapBottomActionBar` -> `PointCreatorSheet` -> `QuickMarkDialog` / `WaypointDialog` -> `_db.insertWaypoint`.
2. **Lines:** `MapBottomActionBar` -> `measurementProvider.startMode(distance)` -> polyline digitizing HUD -> `SaveFeatureDialog.showSaveLine` -> `_db.insertLine`.
3. **Polygons:** `MapBottomActionBar` -> `polygonMarkingProvider.startMarking()` -> polygon digitizing HUD -> `SaveFeatureDialog.showSaveArea` -> `_db.insertArea`.

### Phase 19 Recommended Flow
```
User on Map Canvas (Plantation Project)
  └── Taps "DIGITASI" on MapBottomActionBar
        └── Selects "Infrastruktur Perkebunan"
              └── Selects Preset (e.g. "Jalan Utama", "Parit Primer", "TPB")
                    ├── IF Line Preset: Launches Polyline Digitizer with Preset Styling & Name
                    └── IF Point Preset: Launches Point Creator with Preset Category & Fields
                          └── On Save: Prepopulates Preset Attributes into `attributes_json`
```

---

## 5. Dynamic Attributes Audit

The Phase 3C Dynamic Attributes engine serializes typed key-value pairs to JSON in SQLite (`attributes_json`). Phase 19 will leverage this with predefined schemas:

### Standard Preset Attribute Definitions

#### A. Road Presets (Main & Collection)
- `road_code` (String): e.g. "MR-01", "CR-14"
- `road_name` (String): e.g. "Main Road Divisi I"
- `surface_type` (Enum): `asphalt`, `gravel`, `dirt`, `hardened_soil`
- `condition` (Enum): `good`, `fair`, `poor`, `impassable`
- `width_meters` (Double): e.g. `6.0`, `4.0`
- `drainage_flank` (Boolean): `true`/`false`
- `status` (Enum): `active`, `under_repair`, `abandoned`

#### B. Bridge Preset
- `bridge_code` (String): e.g. "BR-03"
- `bridge_name` (String): e.g. "Jembatan Sei Merah"
- `material` (Enum): `concrete`, `steel`, `timber`, `composite`
- `span_length_m` (Double): e.g. `12.5`
- `load_capacity_tons` (Double): e.g. `20.0`
- `condition` (Enum): `good`, `moderate_defect`, `critical_damage`

#### C. Culvert Preset
- `culvert_code` (String): e.g. "CV-102"
- `pipe_type` (Enum): `concrete_pipe`, `corrugated_steel`, `box_culvert`, `hdpe`
- `diameter_cm` (Integer): e.g. `80`, `100`, `120`
- `siltation_percent` (Integer): `0` to `100`%
- `condition` (Enum): `clear`, `partially_blocked`, `collapsed`

#### D. Drain Presets (Primary & Secondary)
- `drain_code` (String): e.g. "DP-01", "DS-04"
- `width_top_m` (Double): e.g. `3.0`
- `width_bottom_m` (Double): e.g. `1.5`
- `depth_m` (Double): e.g. `2.0`
- `water_flow_status` (Enum): `flowing`, `stagnant`, `dry`, `overflowing`
- `condition` (Enum): `normal`, `weed_infestation`, `silted`, `eroded_bank`

#### E. TPB Preset
- `tpb_code` (String): e.g. "TPB-24"
- `afdeling_code` (String): e.g. "AFD-02"
- `block_code` (String): e.g. "B-12"
- `capacity_tbs_bunches` (Integer): e.g. `500`
- `platform_type` (Enum): `raised_concrete`, `wooden_skid`, `ground_clearing`
- `roof_condition` (Enum): `roofed_good`, `roofed_damaged`, `unroofed`

---

## 6. Plantation Hierarchy Integration

In plantation field operations, an infrastructure asset may span multiple blocks or belong to a division:
- **Road Main / Primary Drain:** Usually spans across the whole **Estate** or multiple **Afdelings**.
- **Road Collection / Secondary Drain / TPB:** Usually localized to a specific **Afdeling** or **Block**.

**Recommendation:**
- All infrastructure features remain project-scoped (`projectId`).
- Include optional hierarchy linkage fields inside `attributes_json`:
  - `estate_id` (String UUID) & `estate_code` (String)
  - `afdeling_id` (String UUID) & `afdeling_code` (String)
  - `block_id` (String UUID) & `block_code` (String)
- **Zero schema changes needed** — hierarchy linkage is stored dynamically without rigid multi-column foreign key constraints that would break cross-boundary linear infrastructure (such as main roads crossing multiple afdelings).

---

## 7. Infrastructure Preset Model Definition

Proposed clean domain model in `lib/features/plantation/domain/models/infrastructure_preset.dart`:

```dart
enum InfrastructureCategory {
  roadMain,
  roadCollection,
  bridge,
  culvert,
  drainPrimary,
  drainSecondary,
  tpb,
}

class InfrastructurePreset {
  final InfrastructureCategory category;
  final String id;
  final String label;
  final String description;
  final GisGeometryType geometryType;
  final IconData icon;
  final Color color;
  final double strokeWidth;
  final List<PresetFieldDefinition> fields;

  const InfrastructurePreset({
    required this.category,
    required this.id,
    required this.label,
    required this.description,
    required this.geometryType,
    required this.icon,
    required this.color,
    this.strokeWidth = 3.0,
    required this.fields,
  });
}
```

---

## 8. UI / UX Entry Point Audit

### Map Canvas Entry Points
1. **Digitasi Sheet (`MapBottomActionBar._showDigitizingActionSheet`)**:
   - When `projectCapabilities.enableInfrastructurePresets == true`, show a 4th option:  
     `"Infrastruktur Kebun (Jalan, Jembatan, Parit, TPB)"`.
2. **Preset Picker Sheet (`PlantationPresetPickerSheet`)**:
   - Grid or list displaying the 7 infrastructure presets with clear visual icons and color badges.
   - Tapping a preset starts the corresponding digitizer (Point capture for TPB/Culvert/Bridge, Polyline digitizer for Roads/Drains).
3. **Preset Save Form (`SaveInfrastructureFeatureDialog`)**:
   - Pre-populated form showing the preset's specific attributes with typed inputs (dropdowns for condition/material, number inputs for width/length).

---

## 9. Symbol & Styling Audit

The existing `GisFeatureStyle` and `MarkerCategory` architecture supports dynamic rendering:
- **Lines (`LineFeature`):** Uses native `colorValue` and `strokeWidth`.
- **Points (`Waypoint`):** Uses `markerCategory` (`MarkerCategory.road`, `bridge`, `drainage`, `facility`) or custom icon color styling.
- **Unified Feature Inspector:** Automatically reads and displays custom attributes from `attributes_json` via `UnifiedFeatureInspectorSheet`.

---

## 10. Layer Manager Audit

In `lib/features/map/presentation/widgets/layer_manager_sheet.dart`:
- Native features are grouped into standard vector layers: `Waypoints`, `Lines`, `Areas`, and `Tracks`.
- Infrastructure lines appear under `Lines Layer` and infrastructure points appear under `Waypoints Layer`.
- Features maintain full visibility toggling, z-index ordering, and project isolation.

---

## 11. Database & Schema Impact

- **Schema Migration Required:** **NONE (0 database changes)**.
- **Table Alterations:** **NONE**.
- **Storage:** All preset features persist into existing `lines` and `waypoints` tables with metadata encoded in `attributes_json`.
- **Database Version:** Remains at **V12**.

---

## 12. Geometry Editor Compatibility

- Polylines created from Road and Drain presets are native `LineFeature` records.
- They are **100% compatible with `GeometryEditorNotifier`** (Phase 3B):
  - Vertex dragging and snapping.
  - Midpoint insertion.
  - Vertex deletion.
  - Undo / Redo history.
  - Realtime distance calculation.

---

## 13. Import & Export Compatibility

- **`GisExportService`**: Automatically includes all key-value pairs from `attributes_json` in:
  - **GeoJSON:** Top-level `properties` in RFC 7946 output.
  - **KML:** `<ExtendedData><Data name="road_code"><value>MR-01</value></Data></ExtendedData>`.
  - **KMZ:** Preserves ExtendedData and embeds photos.
  - **CSV:** Generates dedicated columns for all custom preset fields.

---

## 14. Offline-First Compatibility

- Preset definitions and schemas reside locally in compiled Dart code (`lib/features/plantation/domain/models/infrastructure_presets.dart`).
- All CRUD and querying operations are executed against local SQLite (`tracks.db`).
- **Zero network requests required**; 100% offline functional.

---

## 15. Project Safety & Isolation

- All infrastructure inserts and queries are scoped to `activeProjectIdProvider`.
- `FeatureAttributeService` actively validates `feature.projectId == activeProjectId` before applying attribute changes, preventing cross-project mutation.

---

## 16. Phase 18 Integration

- Leverages `ProjectCapabilities.enableInfrastructurePresets` introduced in Phase 18.
- Reads `metadataJson` from the active project to verify if plantation presets are enabled.
- Fully compatible with `Estate`, `Afdeling`, and `Block` hierarchy queries.

---

## 17. Capability Configuration Audit

In `lib/features/projects/domain/models/project_configuration.dart`:
```dart
class ProjectCapabilities {
  final bool enablePlantationHierarchy;    // Phase 18
  final bool enableInfrastructurePresets;  // Phase 19 (READY)
  final bool enableTreeCensus;             // Phase 19/20
  final bool enableSnapping;               // Phase 20 (Core GIS)
}
```
- `enableInfrastructurePresets` is already declared and returns `true` for plantation projects (`ProjectCapabilities.plantation()`).
- No modifications needed for capability flags in Phase 19.

---

## 18. Performance Considerations

- **SQLite Performance:** All queries use existing indexes (`idx_lines_project`, `idx_waypoints_project`).
- **Map Canvas Rendering:** Lines and points render via existing lightweight FlutterMap vector layers without rendering overhead.
- **Memory Overhead:** Preset definitions are lightweight const models initialized once in memory.

---

## 19. Protected Core Impact

The following subsystems were verified to be **completely untouched and safe from regression**:
- Core GPS tracking & background isolate.
- TrackQualityEngine & polyline reconstruction.
- Offline MBTiles & Persistent Tile Cache.
- Core `GisFeature` model hierarchy.
- AI Tree Mapping detector & simulator.
- Project Safety Interlock.

---

## 20. Findings

1. **Architecture Synergy (Positive):** Phase 3C Dynamic Attributes + Phase 3D Multi-format Export + Phase 18 Capabilities provide an immediate, complete foundation for Phase 19.
2. **Zero Database Risk (Positive):** No SQLite migrations or table additions are needed.
3. **UX Entry Point Opportunity (Positive):** Integrating preset selection directly into `MapBottomActionBar._showDigitizingActionSheet` provides a natural, clean user experience for field surveyors.

---

## 21. Risks & Mitigations

| Risk | Likelihood | Impact | Mitigation Strategy |
|:---|:---|:---|:---|
| **Form attribute key collision** | Low | Low | Namespace preset attribute keys (`inf_road_code`, `inf_surface`, etc.) or use standard documented keys. |
| **Accidental General Project bloat** | Low | Medium | Gate all infrastructure UI strictly behind `caps.enableInfrastructurePresets`. |
| **Line styling inconsistency** | Low | Low | Define standard preset colors in a centralized catalog so map layers render consistently. |

---

## 22. Recommended Architecture

```
lib/features/plantation/
  ├── domain/
  │    └── models/
  │         ├── infrastructure_preset.dart      # Catalog & schemas for the 7 presets
  │         └── preset_field_definition.dart    # Typed field definitions (text, enum, number, bool)
  │    └── providers/
  │         └── infrastructure_providers.dart   # Riverpod providers for preset catalogs
  └── presentation/
       └── widgets/
            ├── plantation_preset_picker_sheet.dart  # Modal to choose preset
            └── save_infrastructure_dialog.dart     # Specialized attribute input dialog
```

---

## 23. Implementation Plan

### Step 1: Preset Models & Catalog
- Create `infrastructure_preset.dart` and `preset_field_definition.dart` with schemas for Road Main, Road Collection, Bridge, Culvert, Drain Primary, Drain Secondary, TPB.

### Step 2: Riverpod Providers
- Create `infrastructure_providers.dart` exposing available presets filtered by active project crop type / configuration.

### Step 3: UI Presentation Components
- Create `PlantationPresetPickerSheet` for quick infrastructure selection.
- Create `SaveInfrastructureDialog` pre-filled with preset fields and dynamic attribute validation.
- Update `MapBottomActionBar` to conditionally display the "Infrastruktur Perkebunan" option when `caps.enableInfrastructurePresets == true`.

### Step 4: Automated Test Suite
- Create `test/phase19_infrastructure_presets_test.dart` testing:
  1. Preset catalog definitions and schemas.
  2. Core GIS feature conversion (Road -> `LineFeature`, TPB -> `Waypoint`).
  3. Dynamic attribute serialization & roundtrip.
  4. Capability gating (General vs Plantation).
  5. GeoJSON / KML / CSV export compatibility.

---

## 24. Acceptance Criteria

- [ ] All 7 infrastructure presets (Road Main, Road Collection, Bridge, Culvert, Drain Primary, Drain Secondary, TPB) are defined.
- [ ] Presets use existing `LineFeature` and `Waypoint` without new tables or schema migrations.
- [ ] Dynamic attributes are serialized into `attributes_json`.
- [ ] Infrastructure presets are gated behind `caps.enableInfrastructurePresets`.
- [ ] Polylines created from presets are editable via `GeometryEditor`.
- [ ] Presets export accurately to GeoJSON, KML, and CSV.
- [ ] 100% offline operational.
- [ ] Zero regression on Core GIS and Phase 18 hierarchy.

---

## 25. Physical QA Plan

1. **General Project:** Verify infrastructure option is hidden in General GIS.
2. **Plantation Project:** Verify infrastructure option appears in digitizing menu.
3. **Road Main Digitizing:** Draw polyline, save with road code/width, verify line on map canvas.
4. **Bridge / Culvert / TPB Point Capture:** Capture point at GPS location, verify icon/color on map canvas.
5. **Dynamic Attribute Inspection:** Open `UnifiedFeatureInspectorSheet` on created feature, verify all preset fields.
6. **Geometry Editing:** Edit road vertices using `GeometryEditor`, verify updated length and shape.
7. **Export Verification:** Export project to GeoJSON and KML, verify preset properties are preserved.
8. **App Restart:** Restart app offline, verify infrastructure features persist intact.

---

## 26. Final Audit Status

**STATUS: A. READY FOR IMPLEMENTATION**

**Rationale:**  
The architecture of DigiMapper fully supports Phase 19 as a clean, non-breaking domain extension on top of Core GIS. No schema migrations or architectural rework are required.
