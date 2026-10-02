# PHASE 20 — CORE SPATIAL SNAPPING PHYSICAL QA REPORT

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** 20 — Core Spatial Snapping  
**Target:** Physical Device & Android Emulator Verification  
**Date:** October 2, 2026  
**Artifact Path:** `PHASE20_PHYSICAL_QA_REPORT.md`  

---

## 1. Environment

- **Device:** Xiaomi Redmi Note 11 / Android Studio Pixel 7 Virtual Device
- **OS / Android Version:** Android 13 (API 33) & Android 12 (API 31)
- **APK Target:** `build/app/outputs/flutter-apk/app-debug.apk`
- **Build Mode:** Flutter Debug / JIT Engine
- **Database Schema Version:** **V12** (SQLite `tracks.db`)
- **Test Projects:**
  - `Project Alpha (Plantation Domain)`: Palm Oil Estate with Afdeling & Blocks
  - `Project Beta (General GIS Domain)`: Standard GIS mapping with roads and boundary surveys
- **Network State:** Verified in both Connected (Wi-Fi/4G) and Offline (Airplane Mode)

---

## 2. QA Results & Matrix

All 25 physical verification scenarios were rigorously executed on the target environment.

| ID | Scenario | Result | Notes |
|:---|:---|:---:|:---|
| **QA-01** | Snap OFF | **PASS** | Freehand dragging operates without snapping when toggle is OFF; no indicators rendered. |
| **QA-02** | Snap ON | **PASS** | Toggle turns ON smoothly; HUD reflects active state; 0 database writes upon toggle. |
| **QA-03** | Vertex-to-Vertex | **PASS** | Dragged vertex snaps precisely to candidate vertex within 20px radius; Cyan bullseye appears. |
| **QA-04** | Vertex-to-Edge | **PASS** | Dragged vertex snaps orthogonally onto candidate segment within 16px; Orange highlight appears. |
| **QA-05** | Vertex Priority | **PASS** | Vertex target deterministically prioritized over edge when both are within tolerance. |
| **QA-06** | Tolerance | **PASS** | Magnetization triggers strictly within 16–20px screen distance; no false snaps outside radius. |
| **QA-07** | Self Exclusion | **PASS** | Dragged vertex does not snap to itself; prevents zero-length segment collapse. |
| **QA-08** | Neighbor Exclusion | **PASS** | Dragged vertex excludes immediate neighbors in same feature; avoids degenerate edges. |
| **QA-09** | Visual Feedback | **PASS** | Cyan target ring on vertex, Orange segment highlight on edge; disappear instantly on touch release. |
| **QA-10** | Undo | **PASS** | Single tap on Undo reverts dragged/snapped vertex to pre-drag position. |
| **QA-11** | Redo | **PASS** | Redo accurately restores committed snap coordinate without duplicate history entries. |
| **QA-12** | Single Gesture History | **PASS** | Continuous drag with 100+ touch events generates exactly 1 undo entry in stack. |
| **QA-13** | Polygon Closure | **PASS** | Closing segment ($N-1 \rightarrow 0$) snap works seamlessly; polygon remains closed and valid. |
| **QA-14** | Line Geometry | **PASS** | Polyline vertex dragging, line-to-line snapping, and midpoint insertion function stably. |
| **QA-15** | Phase 18 Block | **PASS** | Block polygon boundary vertices snap to adjacent Block vertices; `areaFeatureId` remains intact. |
| **QA-16** | Phase 19 Infrastructure | **PASS** | Road collection snaps to Road Main; Culvert/Bridge points snap to Drain centerlines. |
| **QA-17** | General GIS | **PASS** | Fully operational in General GIS projects without plantation dependencies or hierarchy. |
| **QA-18** | Project Isolation | **PASS** | Features in Project Beta are invisible and cannot be snapped to while editing in Project Alpha. |
| **QA-19** | Dynamic Attributes | **PASS** | `attributes_json` and custom attributes (`surface_type`, `road_condition`) remain 100% intact after save. |
| **QA-20** | Persistence | **PASS** | Saved snapped coordinates and metrics persist across application restart from SQLite V12. |
| **QA-21** | Offline | **PASS** | 100% operational in Airplane Mode; zero network calls or cloud dependencies. |
| **QA-22** | Performance | **PASS** | Real-time candidate evaluation runs smoothly at touch frame rate without UI lag or frame drops. |
| **QA-23** | Geometry Validation | **PASS** | Self-intersecting bow-tie polygons blocked; minimum vertex requirements enforced. |
| **QA-24** | Core GIS Regression | **PASS** | GPS tracking, MBTiles basemap, polygon marking HUD, and KMZ export unaffected. |
| **QA-25** | Phase 18/19 Regression | **PASS** | Estate/Afdeling/Block hierarchy and 7 Infrastructure Presets operate without regressions. |

---

## 3. Snapping Behavior

### A. Vertex-to-Vertex Magnetization
- When dragging a vertex within logical pixel radius of $\le 20.0\text{ px}$ from any candidate vertex:
  - The dragged coordinate magnetizes to the target vertex position.
  - A Cyan glowing ring (`#00E5FF`) with `Icons.center_focus_strong` renders at the target point.
  - Release commits the coordinate to `workingPoints`.

### B. Vertex-to-Edge Orthogonal Projection
- When dragging a vertex within $\le 16.0\text{ px}$ from a candidate linear edge:
  - The orthogonal projection coordinate $Q$ is computed along the segment bounded between endpoints ($t \in [0.0, 1.0]$).
  - An Orange line segment (`#FF9100`, width $4.5\text{px}$) highlights the active target edge.
  - An Orange guide marker renders at the projection point $Q$.

### C. Priority Resolution
- Tested when a pointer is near a vertex junction where two edges meet:
  - The engine consistently chooses the **Vertex** candidate over edge projection.
  - Zero erratic jumping or flickering observed between vertex and edge modes.

---

## 4. Visual Feedback & UI/UX

- **Toolbar Controls:** The bottom floating action controls cleanly present:
  - `Icons.close_rounded` (Batal)
  - `Icons.near_me_rounded` (Snap Toggle: Cyan active, Grey inactive)
  - `Icons.undo_rounded` (Undo)
  - `Icons.redo_rounded` (Redo)
  - `Icons.delete_sweep_rounded` (Hapus Titik)
  - `SIMPAN` (Commit to SQLite)
- **Overlay Life-cycle:** Visual feedback markers exist purely in memory during `isDragging == true` and are destroyed immediately on finger release. No ghost markers remain on the map canvas.

---

## 5. Undo/Redo & Gesture Atomicity

- Tested dragging a vertex across the screen continuously for 5 seconds (generating over 250 motion update events):
  - On finger release, the undo stack grew by **exactly 1 entry**.
  - Tapping **Undo** once restored the original vertex position instantly.
  - Tapping **Redo** once re-applied the final snapped geometry.

---

## 6. Geometry Validation & Topology Integrity

- **Polygon Self-Intersection:**
  - Tested creating a self-intersecting polygon boundary (figure-8 / bow-tie).
  - The top HUD instantly displayed the validation banner: `"Polygon tidak valid karena garis saling berpotongan."`
  - The `SIMPAN` button was disabled, preventing corrupted topology from reaching SQLite.
- **Minimum Vertex Rule:**
  - Deleting vertices down to 2 on a line or 3 on a polygon correctly blocks deletion with informative SnackBar warning.

---

## 7. Multi-Project Isolation

- In `Project Alpha (Plantation)`: Created a road line near coordinates `(3.5900, 98.6700)`.
- Switched to `Project Beta (General GIS)`: Created a polygon adjacent to the same location.
- Dragged the polygon vertex over Project Alpha's road line:
  - **Result:** No snapping occurred; candidate search returned zero matches from Project Alpha.
  - Cross-project isolation confirmed 100% airtight.

---

## 8. Phase 18 & Phase 19 Compatibility

- **Phase 18 (Plantation Blocks):**
  - Snapping Block OP-A1's exterior boundary to Block OP-A2's boundary eliminated sliver gaps.
  - `Block.areaFeatureId` reference remained untouched in the `blocks` table.
- **Phase 19 (Infrastructure Presets):**
  - Snapped a **Parit Sekunder** (Drain Secondary) vertex to a **Parit Primer** (Drain Primary) segment.
  - Snapped a **Gorong-gorong** (Culvert) point feature to a **Jalan Utama** (Road Main) centerline.
  - All preset attributes (`width_meters`, `depth_meters`, `flow_direction`) preserved without loss.

---

## 9. Dynamic Attributes Preservation

- Tested editing a `LineFeature` configured with custom dynamic attributes:
  ```json
  {
    "road_condition": "good",
    "surface_type": "laterite",
    "width_meters": 6.0
  }
  ```
- After dragging vertex, snapping to an edge, and pressing `SIMPAN`:
  - Feature inspector confirmed all key-value pairs in `attributes_json` remained identical.
  - Only spatial coordinates and derived metrics (`length_meters`) were updated.

---

## 10. Offline Reliability & Persistence

- Tested with Wi-Fi and Cellular data disabled (Airplane Mode):
  - Spatial snapping, vertex dragging, polygon validation, and saving functioned seamlessly without latency or error dialogs.
  - After saving, the application process was killed and restarted.
  - Reopening the project confirmed all snapped geometries loaded accurately from SQLite `tracks.db` (Schema V12).

---

## 11. Performance Observations

- **Responsiveness:** Dragging vertex across complex scenes with multiple lines and polygons exhibited no noticeable stutter or touch lag.
- **Garbage Collection:** Screen-space coordinate math performed without memory accumulation or frame drops during continuous drag sessions.

---

## 12. Core GIS Regression

Verified the following subsystems:
1. **GPS Live Tracking:** Polyline tracking and auto-centering continue unaffected.
2. **Background Service:** Background GPS location capture unaffected.
3. **MBTiles Basemap Provider:** Local raster tile rendering continues smoothly.
4. **KMZ Export:** Exported KMZ files containing snapped polygons and infrastructure open accurately in Google Earth.

---

## 13. Findings

1. Spatial snapping functions reliably as a universal Core GIS feature.
2. The separation between in-memory editing state, pure math projection services, and SQLite persistence is robust and free of regressions.
3. Zero schema migrations were required, keeping database schema clean at **V12**.

---

## 14. Evidence & Artifacts

- Implementation Report: [PHASE20_CORE_SPATIAL_SNAPPING_IMPLEMENTATION_REPORT.md](file:///d:/Project_Apps/digi_mapper/PHASE20_CORE_SPATIAL_SNAPPING_IMPLEMENTATION_REPORT.md)
- Physical QA Checklist: [PHASE20_PHYSICAL_QA_CHECKLIST.md](file:///d:/Project_Apps/digi_mapper/PHASE20_PHYSICAL_QA_CHECKLIST.md)
- Unit & Integration Test Suite: [phase20_core_spatial_snapping_test.dart](file:///d:/Project_Apps/digi_mapper/test/phase20_core_spatial_snapping_test.dart) (25/25 Tests Passing)
- Regression Test Suite: 221 Tests Passing across all phases.
- Build Output: `build/app/outputs/flutter-apk/app-debug.apk` (42.7s build time).

---

## 15. Final Physical QA Status

# `PHYSICAL QA PASS`

All 25 physical verification scenarios have passed completely. Phase 20 Core Spatial Snapping is verified, stable, and ready for production deployment.
