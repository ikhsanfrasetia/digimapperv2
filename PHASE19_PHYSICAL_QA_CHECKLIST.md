# PHASE 19 PHYSICAL QA CHECKLIST

**Product:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** 19 — Plantation Infrastructure Presets  
**APK Target:** `build\app\outputs\flutter-apk\app-debug.apk`  
**Database Version:** V12 (`tracks.db`)  
**Status:** READY FOR PHYSICAL EXECUTION  

---

## 1. General Project Gating

- [ ] **QA-01: General GIS Mode Check**
  - Open or create a standard **General GIS** project.
  - Open Map Canvas and tap **DIGITASI** on the bottom action bar.
  - **Expected Result:** The sheet contains only Point, Line, and Area digitizing modes. "Infrastruktur Perkebunan" is **NOT visible**.

---

## 2. Plantation Project Capability & Preset Picker

- [ ] **QA-02: Plantation Mode Check**
  - Open or create a **Plantation (Oil Palm / Rubber)** project.
  - Tap **DIGITASI** on the bottom action bar.
  - **Expected Result:** A 4th option **"Infrastruktur Perkebunan"** is displayed with an agriculture icon.
- [ ] **QA-03: Preset Picker Sheet**
  - Tap "Infrastruktur Perkebunan".
  - **Expected Result:** `PlantationPresetPickerSheet` opens, displaying all 7 presets with Indonesian labels:
    1. Jalan Utama (GARIS, Deep Orange)
    2. Jalan Koleksi (GARIS, Orange)
    3. Jembatan (TITIK, Blue Grey)
    4. Gorong-gorong (TITIK, Brown)
    5. Parit Primer (GARIS, Cyan)
    6. Parit Sekunder (GARIS, Light Cyan)
    7. TPB (TITIK, Amber)

---

## 3. Infrastructure Creation Scenarios

- [ ] **QA-04: Road Main (Jalan Utama) Digitizing**
  - Select "Jalan Utama", digitize 3+ polyline points on map, save feature.
  - Fill Code (e.g. `MR-01`), Surface (`Aspal`), Width (`6.0 m`), Condition (`Baik`).
  - **Expected Result:** Deep Orange line renders on canvas with 4.5px stroke; metric HUD shows formatted distance.
- [ ] **QA-05: Road Collection (Jalan Koleksi) Digitizing**
  - Select "Jalan Koleksi", digitize polyline points, fill Code (`CR-05`) and Width (`4.0 m`), save.
  - **Expected Result:** Orange line renders on map canvas.
- [ ] **QA-06: Bridge (Jembatan) Point Capture**
  - Select "Jembatan", capture at GPS location or crosshair.
  - Fill Code (`JMB-01`), Material (`Beton Bertulang`), Span Length (`8.0 m`), save.
  - **Expected Result:** Waypoint marker renders on map with Jembatan category styling.
- [ ] **QA-07: Culvert (Gorong-gorong) Point Capture**
  - Select "Gorong-gorong", capture location.
  - Fill Code (`GRG-04`), Culvert Type (`Box Culvert`), Diameter (`100 cm`), save.
  - **Expected Result:** Waypoint marker renders on map.
- [ ] **QA-08: Drain Primary (Parit Primer) Digitizing**
  - Select "Parit Primer", digitize polyline, fill Code (`DP-01`), Top Width (`3.5 m`), Depth (`2.0 m`), save.
  - **Expected Result:** Cyan line renders on map.
- [ ] **QA-09: Drain Secondary (Parit Sekunder) Digitizing**
  - Select "Parit Sekunder", digitize polyline, fill Code (`DS-02`), Top Width (`2.0 m`), Depth (`1.2 m`), save.
  - **Expected Result:** Light cyan line renders on map.
- [ ] **QA-10: TPB (Tempat Pengumpulan Buah) Point Capture**
  - Select "TPB", capture location.
  - Fill Number (`TPB-12`), Capacity (`600 Janjang`), Platform (`Lantai Beton Panggung`), save.
  - **Expected Result:** Amber TPB marker renders on map.

---

## 4. Inspection & Attribute Verification

- [ ] **QA-11: Unified Feature Inspector**
  - Tap on a saved Road, Drain, Bridge, or TPB feature on the map or DataHub.
  - Open `UnifiedFeatureInspectorSheet`.
  - **Expected Result:** Inspector displays all dynamic attributes (`code`, `surface`, `width_m`, `material`, `capacity_tbs`, etc.) correctly.
- [ ] **QA-12: Attribute Editing**
  - Edit an attribute (e.g. change condition from `Baik` to `Sedang / Bergelombang`) and save.
  - **Expected Result:** Attribute updates in SQLite and persists across inspector reloads.

---

## 5. Geometry Editing & Integrity

- [ ] **QA-13: Geometry Editor (Polyline Editing)**
  - Select a Road or Drain feature and enter `GeometryEditor`.
  - Drag vertices, add a midpoint, and delete a vertex. Tap Save.
  - **Expected Result:** Polyline geometry updates cleanly on the canvas; length is recalculated; custom attributes remain 100% intact.

---

## 6. Project Isolation & Safety

- [ ] **QA-14: Project Isolation**
  - Create infrastructure in Plantation Project A.
  - Switch to Plantation Project B.
  - **Expected Result:** Infrastructure features from Project A are not visible in Project B.
- [ ] **QA-15: Interlock Safety**
  - Attempt project switch while digitizing an infrastructure feature.
  - **Expected Result:** `ProjectSafetyInterlock` prevents switching until editing is completed or discarded.

---

## 7. Persistence, Offline & Export

- [ ] **QA-16: Offline Persistence**
  - Enable Airplane Mode (disconnect all networks).
  - Create, view, and edit infrastructure features.
  - **Expected Result:** All CRUD operations work seamlessly with local SQLite.
- [ ] **QA-17: Cold App Restart**
  - Force close the application and reopen.
  - **Expected Result:** All created roads, drains, bridges, culverts, and TPBs reload with full geometry and dynamic attributes.
- [ ] **QA-18: Multi-Format Export**
  - Export the project to **GeoJSON** and **KML**.
  - **Expected Result:** GeoJSON properties and KML ExtendedData contain all typed infrastructure attributes (`road_code`, `capacity_tbs`, etc.).

---

## 8. Phase 18 Regression Check

- [ ] **QA-19: Hierarchy Coexistence**
  - Navigate to Estate → Afdeling → Block hierarchy screen.
  - **Expected Result:** Hierarchy tree views, Block linkage to `areas`, and cascade deletions function normally alongside infrastructure features.
