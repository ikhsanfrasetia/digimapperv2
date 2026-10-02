# PHASE 20 — CORE SPATIAL SNAPPING PHYSICAL QA CHECKLIST

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** 20 — Core Spatial Snapping  
**Target Build:** Android APK Debug / Emulator  
**Date:** October 2, 2026  
**Artifact Path:** `PHASE20_PHYSICAL_QA_CHECKLIST.md`  

---

## Instructions for QA Tester:
Perform each test scenario on physical Android device or emulator. Mark each item as **[PASS]** or **[FAIL]** with notes.

---

### Scenario 1: Snap Toggle Controls (ON / OFF)
- [ ] **PQA-01.1:** Open a saved Line or Polygon in Geometry Editor.
- [ ] **PQA-01.2:** Observe the bottom action bar. Confirm the presence of the **Magnetic Snap Toggle** button (`Icons.near_me_rounded`).
- [ ] **PQA-01.3:** Tap the Snap button to turn Snapping **OFF**. Icon should dim (`Icons.near_me_disabled_rounded`).
- [ ] **PQA-01.4:** Drag a vertex near another feature. Confirm freehand drag without snapping magnetization or snap overlay indicators.
- [ ] **PQA-01.5:** Tap the Snap button to turn Snapping **ON**. Icon should highlight in teal/cyan.

---

### Scenario 2: Vertex-to-Vertex Snapping
- [ ] **PQA-02.1:** Create Line A and Line B in the same project.
- [ ] **PQA-02.2:** Edit Line A. Long-press and drag an endpoint vertex close to a vertex of Line B (within ~20px of touch radius).
- [ ] **PQA-02.3:** Confirm the dragged vertex snaps exactly to Line B's vertex coordinate.
- [ ] **PQA-02.4:** Confirm a glowing **Cyan Target Ring** (`#00E5FF`) with a bullseye icon appears over the target vertex.
- [ ] **PQA-02.5:** Release touch. Confirm the snapped coordinate is committed to the working line.

---

### Scenario 3: Vertex-to-Edge Snapping
- [ ] **PQA-03.1:** Edit Line A. Long-press and drag a vertex near the middle of Line B's segment (far from endpoints, within ~16px).
- [ ] **PQA-03.2:** Confirm the dragged vertex snaps orthogonally onto Line B's edge.
- [ ] **PQA-03.3:** Confirm an **Orange Highlight Line** (`#FF9100`) illuminates the target segment and an orange dot marks the projection point.
- [ ] **PQA-03.4:** Release touch. Confirm the vertex sits exactly on the line segment.

---

### Scenario 4: Snap Priority (Vertex over Edge)
- [ ] **PQA-04.1:** Drag a vertex near a corner of a polygon where two edges meet at a vertex.
- [ ] **PQA-04.2:** Confirm the snapping engine prioritizes the **Vertex** (Cyan ring) rather than an edge projection.

---

### Scenario 5: Self-Exclusion & Geometry Topology
- [ ] **PQA-05.1:** Edit a multi-vertex Polygon. Drag Vertex 2 towards Vertex 1 (immediate neighbor).
- [ ] **PQA-05.2:** Confirm Vertex 2 does **NOT** collapse into Vertex 1 (adjacent neighbor exclusion).
- [ ] **PQA-05.3:** Drag Vertex 2 towards Vertex 4 (non-adjacent). Confirm snapping is permitted if non-self-intersecting.
- [ ] **PQA-05.4:** If dragging creates a self-intersecting bow-tie, confirm red validation error banner appears and Save is disabled.

---

### Scenario 6: Single-Gesture Undo & Redo
- [ ] **PQA-06.1:** Drag a vertex across the screen over 3 seconds (generating 100+ touch frames) and snap it to a target.
- [ ] **PQA-06.2:** Tap the **Undo** button (`Icons.undo_rounded`).
- [ ] **PQA-06.3:** Confirm the vertex reverts to its exact pre-drag position in **one single tap** (not 100 taps).
- [ ] **PQA-06.4:** Tap the **Redo** button (`Icons.redo_rounded`). Confirm the snapped position is restored.

---

### Scenario 7: Multi-Project Isolation
- [ ] **PQA-07.1:** In Project Alpha, create Line Alpha.
- [ ] **PQA-07.2:** Switch to Project Beta. Create Line Beta at the same approximate location.
- [ ] **PQA-07.3:** Edit Line Beta. Drag its vertex over Line Alpha's coordinate.
- [ ] **PQA-07.4:** Confirm Line Beta does **NOT** snap to Line Alpha (strict project isolation).

---

### Scenario 8: Plantation Hierarchy (Phase 18 Blocks)
- [ ] **PQA-08.1:** In a Plantation Project, open a Block polygon in Geometry Editor.
- [ ] **PQA-08.2:** Drag a Block corner vertex to an adjacent Block's corner vertex.
- [ ] **PQA-08.3:** Confirm seamless edge/vertex alignment without gap or overlap.
- [ ] **PQA-08.4:** Tap **SIMPAN**. Confirm area metric recalculates accurately.

---

### Scenario 9: Plantation Infrastructure Presets (Phase 19)
- [ ] **PQA-09.1:** Create a **Jalan Utama** (Road Main) and a **Jalan Koleksi** (Road Collection).
- [ ] **PQA-09.2:** Edit Jalan Koleksi and snap its start vertex directly to Jalan Utama centerline (Vertex-to-Edge).
- [ ] **PQA-09.3:** Tap **SIMPAN**.
- [ ] **PQA-09.4:** Inspect Jalan Koleksi in Feature Inspector. Confirm dynamic attributes (`road_condition`, `width_meters`, etc.) remain intact.

---

### Scenario 10: General GIS Compatibility
- [ ] **PQA-10.1:** Create a standard General GIS project (non-plantation).
- [ ] **PQA-10.2:** Create standard lines and polygons.
- [ ] **PQA-10.3:** Confirm spatial snapping and toolbar toggle function identically without errors.

---

### Scenario 11: Offline Mode & App Restart Persistence
- [ ] **PQA-11.1:** Turn device to Airplane Mode.
- [ ] **PQA-11.2:** Edit a polygon with snapping, then tap **SIMPAN**.
- [ ] **PQA-11.3:** Force close / restart the application.
- [ ] **PQA-11.4:** Reopen the project. Confirm the snapped geometry and metrics are accurately preserved from SQLite `tracks.db`.

---

### Scenario 12: GIS Engine Regression
- [ ] **PQA-12.1:** Verify GPS Tracking and Background Tracking still function normally.
- [ ] **PQA-12.2:** Verify MBTiles offline basemaps render correctly.
- [ ] **PQA-12.3:** Verify KMZ Export exports all snapped features with correct coordinates.

---

## QA Sign-off:
- **Tester Name:** _______________________
- **Device Model:** _______________________
- **OS Version:** Android _____
- **Overall Result:** [ ] PASS   [ ] FAIL
