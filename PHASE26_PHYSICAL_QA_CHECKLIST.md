# PHASE 26 — PHYSICAL QA CHECKLIST

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Feature:** Phase 26 — Project Template & Domain Mode Selector  
**Target Build:** Debug Build (`build/app/outputs/flutter-apk/app-debug.apk`)  
**Status:** READY FOR PHYSICAL EXECUTION  

---

## Physical QA Test Scenarios Matrix

| Scenario ID | Scenario Name | Test Steps | Expected Result | Result |
|:---|:---|:---|:---|:---:|
| **QA-01** | Create General GIS Project | 1. Tap "+ Buat Proyek"<br>2. Enter name "Survei Batas Wilayah"<br>3. Verify General GIS is selected by default<br>4. Tap "SIMPAN" | Project created with General GIS mode; Plantation hierarchy tab in DataHub remains hidden. | `PENDING` |
| **QA-02** | Create Plantation Oil Palm Project | 1. Tap "+ Buat Proyek"<br>2. Enter name "Kebun Sawit Blok A"<br>3. Tap "Perkebunan"<br>4. Select "Kelapa Sawit"<br>5. Tap "SIMPAN" | Project created with Plantation mode (Oil Palm); Estate/Afdeling/Block hierarchy & infrastructure presets active. | `PENDING` |
| **QA-03** | Create Plantation Rubber Project | 1. Tap "+ Buat Proyek"<br>2. Enter name "Kebun Karet Sektor 3"<br>3. Tap "Perkebunan"<br>4. Select "Karet"<br>5. Tap "SIMPAN" | Project created with Plantation mode (Rubber); Rubber domain active. | `PENDING` |
| **QA-04** | Plantation Validation | 1. Open create dialog<br>2. Tap "Perkebunan"<br>3. Ensure crop is selected or clear selection<br>4. Tap "SIMPAN" | If no crop selected, save blocked with error warning; if crop selected, save succeeds. | `PENDING` |
| **QA-05** | Switch General &harr; Plantation | 1. Open create dialog<br>2. Tap "Perkebunan" &rarr; crop selector appears<br>3. Tap "General GIS" &rarr; crop selector disappears | Crop selector dynamically shows/hides without UI glitches; crop reset to null when in General mode. | `PENDING` |
| **QA-06** | Cancel Flow | 1. Open create dialog<br>2. Type temporary project name<br>3. Select Perkebunan<br>4. Tap "BATAL" | Dialog closes cleanly; no project is created; active project remains unchanged. | `PENDING` |
| **QA-07** | Make Active Checked | 1. Create project with "Jadikan Proyek Aktif Sekarang" checked<br>2. Save | New project immediately becomes active project; map and DataHub update to new project context. | `PENDING` |
| **QA-08** | Make Active Unchecked | 1. Create project with "Jadikan Proyek Aktif Sekarang" unchecked<br>2. Save | New project appears in project list, but currently active project does not change. | `PENDING` |
| **QA-09** | Existing Legacy Project | 1. Open legacy project with `metadata_json = null`<br>2. Inspect capabilities | Legacy project opens cleanly as General GIS with zero error or data loss. | `PENDING` |
| **QA-10** | Project Switching | 1. Switch from General GIS project to Plantation project<br>2. Switch back to General GIS project | UI capabilities (Plantation tabs, presets) toggle instantly without requiring app restart. | `PENDING` |
| **QA-11** | Offline Creation | 1. Enable Airplane Mode<br>2. Create General and Plantation projects<br>3. Verify persistence | Projects create and save to SQLite locally with 100% offline autonomy. | `PENDING` |
| **QA-12** | App Restart Persistence | 1. Create Plantation project<br>2. Force-close and restart DigiMapper<br>3. Check active project configuration | Project domain (Plantation / Crop) is preserved across cold restart. | `PENDING` |
| **QA-13** | Capability Gating | 1. In General GIS project &rarr; verify Plantation tools hidden<br>2. In Plantation project &rarr; verify Plantation tools visible | Features gated strictly according to active project domain. | `PENDING` |
| **QA-14** | Name Validation | 1. Open create dialog<br>2. Leave project name blank<br>3. Tap "SIMPAN" | Inline validation error "Nama proyek wajib diisi" displays; form submission blocked. | `PENDING` |
| **QA-15** | UI State Reset | 1. Open create dialog &rarr; select Perkebunan &rarr; tap BATAL<br>2. Re-open create dialog | Dialog resets to default state (General GIS selected, crop selector hidden). | `PENDING` |
| **QA-16** | Phase 18 Regression | 1. In Plantation project, create Estate &rarr; Afdeling &rarr; Block<br>2. Digitize block polygon | Plantation hierarchy and GIS polygon linkage operate with 100% fidelity. | `PENDING` |
| **QA-17** | Phase 19 Regression | 1. In Plantation project, digitize road and canal using presets | Standardized infrastructure presets populate attributes and styles correctly. | `PENDING` |
| **QA-18** | Phase 20 Snapping Regression | 1. Enable Snapping in both General and Plantation projects<br>2. Test vertex-to-vertex and vertex-to-edge | Snapping engine operates smoothly in all project domains. | `PENDING` |

---

## Instructions for Physical QA Execution

1. Install `build/app/outputs/flutter-apk/app-debug.apk` onto test device.
2. Execute scenarios QA-01 through QA-18 sequentially.
3. Record observations and document actual results in `PHASE26_PHYSICAL_QA_REPORT.md`.
