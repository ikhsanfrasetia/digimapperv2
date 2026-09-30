# PHASE 3C — DYNAMIC ATTRIBUTES & UNIFIED FEATURE INSPECTOR
## ARCHITECTURAL AUDIT & IMPLEMENTATION PLAN

**Target System:** GeoTrack (`avenza_style`)  
**Status Baseline:** Phase 3B (Post-Save Geometry & Vertex Editing) = **PASS / CLOSED**  
**Phase 3C Mode:** **PLANNING ONLY (Zero Code/DB Changes Until PM Approval)**  

---

## 1. Objectives & Scope

### Primary Objectives
1. **Dynamic Custom Attributes:** Enable users to define, view, edit, and persist arbitrary key-value metadata attributes (text, numeric, boolean, date) on any native GIS feature (Point/Waypoint, FieldMarking, LineFeature, PolygonFeature).
2. **Unified Feature Inspector:** Consolidate fragmented inspection sheets into a single, cohesive, polymorphic `UnifiedFeatureInspectorSheet` powered by the `GisFeature` domain abstraction.
3. **Seamless Attribute Editing UX:** Provide an intuitive in-inspector and dialog-based attribute editor supporting key-value additions, value modifications, data-type validation, and deletion.
4. **Strict Backward Compatibility:** Ensure legacy features without custom attributes, legacy projects, and in-memory imported layers load seamlessly without crashes or data loss.
5. **Robust Active Project Isolation:** Guarantee that dynamic attributes strictly adhere to `activeProjectIdProvider` and `ProjectSafetyInterlock`.
6. **Zero Impact on Phase 3B:** Maintain 100% decoupling from `GeometryEditorNotifier` and `GeometryHitTester` while providing a unified entry point for both geometry editing and attribute editing.

### Scope Boundary
- **IN SCOPE:**
  - Dynamic key-value attribute data modeling on `GisFeature` and underlying domain models (`Waypoint`, `FieldMarking`, `LineFeature`, `PolygonFeature`).
  - Read-only attribute visualization for imported GIS layers (`ImportedGisFeature`).
  - Database persistence strategy for dynamic attributes.
  - Unified polymorphic inspector bottom sheet (`UnifiedFeatureInspectorSheet`).
  - Attribute Editor UI with basic type validation (Text, Integer, Decimal, Boolean, Date).
  - Safety interlock and Project isolation adherence.
- **OUT OF SCOPE:**
  - Layer Reordering & z-index manipulation $\rightarrow$ **Phase 3D**
  - Advanced Feature Styling & Symbology $\rightarrow$ **Phase 3D**
  - Full GIS Export schema serialization (Shapefile DBF / KML ExtendedData export) $\rightarrow$ **Phase 3E**
  - Converting Imported Vector features to Editable Native Features $\rightarrow$ **Phase 3F**
  - Modifying geometry editing algorithms $\rightarrow$ **Phase 3B (Closed)**

---

## 2. Existing Architecture Audit

### 2.1 Native Feature Models
| Feature | Domain Model | SQLite Table | Coordinates Storage | Existing Attributes | Project Isolation |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Waypoint** | [`Waypoint`](file:///d:/Project_Apps/avenza_style/lib/features/markers/domain/models/waypoint.dart) | `waypoints` | `latitude REAL`, `longitude REAL` | Static (`name`, `description`, `category`, `altitude`, `accuracy`) | `project_id TEXT` |
| **Field Marking** | [`FieldMarking`](file:///d:/Project_Apps/avenza_style/lib/features/markers/domain/models/field_marking.dart) | `field_markings` | `latitude REAL`, `longitude REAL` | Static (`title`, `category`, `note`, telemetry, photos) | `project_id TEXT` |
| **Line** | [`LineFeature`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/models/line_feature.dart) | `lines` | `points_json TEXT` (GeoJSON coordinates) | Static (`name`, `category`, `description`, `length_meters`, style) | `project_id TEXT` |
| **Polygon / Area** | [`PolygonFeature`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/models/polygon_feature.dart) | `areas` | `points_json TEXT` (GeoJSON coordinates) | Static (`name`, `category`, `description`, `area_m2`, `perimeter_m`, style) | `project_id TEXT` |
| **Imported Feature** | `MapVectorPolygon` / `ImportedGisFeature` | In-memory / `imported_layers` | Vector vertex list | **Dynamic** (`Map<String, dynamic> properties`) | `project_id TEXT` |

### 2.2 Domain Abstraction ([`GisFeature`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/models/gis_feature.dart))
Phase 3A introduced the Hybrid Polymorphic Adapter:
- `GisFeature` declares `Map<String, dynamic> get attributes;`.
- Currently, `PointGisFeature`, `LineGisFeature`, and `PolygonGisFeature` synthesize `attributes` from static fields (e.g. `latitude`, `length_meters`, `area_m2`) plus an in-memory `_customAttributes` dictionary.
- **Gap:** The underlying domain entities (`Waypoint`, `FieldMarking`, `LineFeature`, `PolygonFeature`) and database tables do not currently store `customAttributes` persistently.

---

## 3. Confirmed Architectural Gaps

1. **Fragmented Feature Detail Sheets:**
   - Waypoints use [`WaypointDetailSheet`](file:///d:/Project_Apps/avenza_style/lib/features/markers/presentation/widgets/waypoint_detail_sheet.dart).
   - Field Markings use [`FieldMarkingDetailSheet`](file:///d:/Project_Apps/avenza_style/lib/features/markers/presentation/widgets/field_marking_detail_sheet.dart).
   - Lines & Polygons use [`FeatureInspectorSheet`](file:///d:/Project_Apps/avenza_style/lib/features/gis/presentation/widgets/feature_inspector_sheet.dart).
   - Imported vector polygons use an ad-hoc bottom sheet in [`map_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L1405-L1450).
2. **Missing Custom Attribute Persistence:**
   - Native GIS features cannot store domain-specific attributes (e.g., `surveyor_name`, `parcel_id`, `tree_species`, `dbh_cm`, `condition_status`).
3. **No Attribute Editing UI:**
   - Users cannot add or modify attribute key-value pairs after creating or saving a feature.

---

## 4. Proposed Architecture

```
                               ┌────────────────────────┐
                               │  Map Tap / Hit Tester  │
                               └───────────┬────────────┘
                                           │
                                           ▼
                       ┌────────────────────────────────────────┐
                       │      UnifiedFeatureInspectorSheet      │
                       │   (Polymorphic for all GisFeatures)    │
                       └───────┬────────────────────────┬───────┘
                               │                        │
             [View/Edit Dynamic Attributes]    [Edit Geometry (Phase 3B)]
                               │                        │
                               ▼                        ▼
               ┌───────────────────────────────┐ ┌──────────────────────┐
               │     AttributeEditorDialog     │ │ GeometryEditorNotifier│
               │   (Key-Value Form & Types)    │ │   (Working Copy)     │
               └───────────────┬───────────────┘ └──────────────────────┘
                               │
                               ▼
               ┌───────────────────────────────┐
               │    GisRepository / DB Write   │
               │   (Nullable attributes_json)  │
               └───────────────────────────────┘
```

---

## 5. Dynamic Attribute Data Model

### 5.1 Dynamic Attribute Definition
Dynamic attributes are represented in Dart as a standard JSON-compatible structure:
```dart
typedef FeatureAttributes = Map<String, dynamic>;
```
Each attribute value is typed:
- **`String`**: Standard textual data (default)
- **`int` / `double`**: Numeric values (e.g. measurements, counts)
- **`bool`**: Boolean flags (e.g. `is_verified: true`)
- **`DateTime` (ISO-8601 String)**: Timestamp / date values

### 5.2 Reserved System Attributes vs User Custom Attributes
To prevent conflicts and data corruption:
- **System Reserved Keys (Read-Only in Inspector):**
  `id`, `project_id`, `name`, `category`, `description`, `created_at`, `updated_at`, `latitude`, `longitude`, `altitude`, `accuracy`, `length_meters`, `area_m2`, `perimeter_m`, `vertex_count`, `photo_count`.
- **User Dynamic Keys:**
  Any non-empty string not in the reserved list, sanitized for alphanumeric and underscore characters (e.g., `surveyor_id`, `blok_kebun`, `vegetation_type`).

---

## 6. Database Impact & Migration Evaluation

### 6.1 Database Options Evaluation

| Option | Schema Impact | Query Complexity | Performance | Backward Compatibility | Recommendation |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Option A: `attributes_json TEXT` Column** | Single nullable column per feature table | $O(1)$ directly mapped | Excellent (Zero JOINs) | 100% (Null for old rows) | **RECOMMENDED** |
| **Option B: Normalized `feature_attributes` Table** | New table + foreign keys | High (Requires JOINs / multi-queries) | Slower for batch map loads | Good | Not Recommended |
| **Option C: Embedded in `description` or In-Memory** | Zero migration | Parsing overhead, fragile | Poor / brittle | Risky for user notes | Not Recommended |

### 6.2 Schema Version Migration Strategy: Schema v11
- Current schema version in [`TrackDatabase`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/data/track_database.dart): **v10**.
- **Migration to v11:**
  - Execute idempotent `ALTER TABLE` statements:
    ```sql
    ALTER TABLE waypoints ADD COLUMN attributes_json TEXT;
    ALTER TABLE field_markings ADD COLUMN attributes_json TEXT;
    ALTER TABLE lines ADD COLUMN attributes_json TEXT;
    ALTER TABLE areas ADD COLUMN attributes_json TEXT;
    ```
  - Idempotent table check ensures existing databases migrate instantly without rewriting tables or locking SQLite.
  - Legacy rows default to `NULL`, deserialized cleanly as `{}` in Dart.

---

## 7. Unified Feature Inspector Design

### 7.1 Component Consolidation
Create [`UnifiedFeatureInspectorSheet`](file:///d:/Project_Apps/avenza_style/lib/features/gis/presentation/widgets/unified_feature_inspector_sheet.dart):
1. **Header Section:**
   - Polymorphic feature icon & color avatar (Point, Line, Polygon, Imported).
   - Feature Title & Category badge.
   - Project indicator badge (verifying active project ownership).
2. **Metrics & Geometry Card:**
   - Points: Coordinates, Altitude, Accuracy, GNSS telemetry.
   - Lines: Total Length, Number of Vertices.
   - Polygons: Total Area (ha / $m^2$), Perimeter.
   - Imported: Bounding box, Layer origin, Feature properties count.
3. **Dynamic Attributes Section (Interactive Key-Value Table):**
   - Renders all user attributes in a clean table format.
   - For native features: "TAMBAH ATRIBUT" and "EDIT ATRIBUT" action buttons.
   - For imported features: Display all GeoJSON/KML/Shapefile properties (read-only mode).
4. **Description & Photos Section:**
   - Displays textual notes and photo thumbnails (for FieldMarkings).
5. **Action Footer:**
   - **TUTUP**: Dismisses sheet.
   - **EDIT ATRIBUT**: Opens `AttributeEditorDialog`.
   - **EDIT GEOMETRI** (Lines & Polygons only): Closes sheet and invokes `ref.read(geometryEditorProvider.notifier).startEditing...`.

---

## 8. Attribute Editor Dialog Design & Validation

### 8.1 UI / UX Flow
1. User taps "EDIT ATRIBUT" in `UnifiedFeatureInspectorSheet`.
2. A bottom sheet or dialog (`AttributeEditorDialog`) opens with existing key-value pairs:
   - List of editable rows: `[Key Input] [Type Selector] [Value Input] [Delete Button]`.
   - "+ Tambah Atribut Baru" button.
3. User edits/adds pairs and taps "SIMPAN".
4. Validation runs:
   - Key cannot be empty or reserved.
   - Duplicate keys are rejected.
   - Values must conform to selected data type (e.g. Numeric parser check).
5. Updated model is saved to SQLite via Repository and Provider state is refreshed.

---

## 9. Integration with Phase 3B Geometry Editing

- **Decoupled State Management:**
  - Geometry editing uses `GeometryEditorNotifier` (in-memory working copy).
  - Attribute editing operates directly on the feature attributes payload.
- **Safety Interlock:**
  - Attribute editing cannot be opened while `geometryEditorProvider.isEditing == true`.
  - While editing attributes, `ProjectSafetyInterlock` prevents project switching.

---

## 10. Backward Compatibility & Project Isolation

1. **Legacy Feature Loading:**
   - If `attributes_json` is `NULL` or empty string, deserializes to empty `Map<String, dynamic>()`.
   - Existing GIS files, waypoints, lines, and areas load without error.
2. **Project Isolation:**
   - All attribute updates enforce `WHERE id = ? AND project_id = ?`.
   - Active project checks ensure features cannot be inspected or edited outside the active workspace.

---

## 11. Implementation Order (Phases 3C-1 to 3C-6)

1. **Phase 3C-1: Database Schema v11 & Domain Model Updates**
   - Add `attributes_json` column migration to [`TrackDatabase`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/data/track_database.dart).
   - Add `customAttributes` field to `Waypoint`, `FieldMarking`, `LineFeature`, `PolygonFeature`.
   - Update `toMap` and `fromMap` with JSON serialization.
2. **Phase 3C-2: Repository & GIS Provider Integration**
   - Implement repository methods for saving feature attributes.
   - Update `GisRepository` and `GisFeature` adapter classes.
3. **Phase 3C-3: Unified Feature Inspector Sheet**
   - Implement `UnifiedFeatureInspectorSheet` polymorphic UI.
   - Replace fragmented sheets across map click handlers and Data Hub.
4. **Phase 3C-4: Attribute Editor Dialog & Type Validation**
   - Implement `AttributeEditorDialog` with key-value form and validation rules.
5. **Phase 3C-5: Automated Unit & Regression Tests**
   - Create unit tests for attribute serialization, validation, schema v11 upgrade, and inspector polymorphism.
6. **Phase 3C-6: Physical QA & PM Verification**
   - Verify on physical device with live map interactions.

---

## 12. Risks & Rollback Strategy

| Risk | Mitigation |
| :--- | :--- |
| Schema v11 migration failure | Use idempotent `ALTER TABLE ADD COLUMN` queries wrapped in SQLite exception handlers. |
| Incompatible JSON formatting | Robust `jsonDecode` try-catch fallback to empty `{}`. |
| Collision with Phase 3B geometry editor | Feature Inspector cleanly delegates to `geometryEditorProvider` without sharing mutable state. |

**Rollback Plan:**
If Phase 3C encounters any critical blocker during execution, codebase can be reverted to the Phase 3B closed tag with zero data corruption, as `attributes_json` columns default to `NULL`.
