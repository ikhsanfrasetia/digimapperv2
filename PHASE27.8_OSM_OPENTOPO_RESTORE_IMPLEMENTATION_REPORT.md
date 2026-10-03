# Phase 27.8 — Restore Online OpenStreetMap & Offline OpenTopoMap Architecture Report

## 1. Executive Summary

Per revised Phase 27.8 direction, the primary basemap architecture has been definitively restored to:
- **ONLINE BASEMAP:** OpenStreetMap Standard Raster (`https://tile.openstreetmap.org/{z}/{x}/{y}.png`) with canonical User-Agent, Phase 27.4 multi-layer response validation, strict cache isolation (`sourceId = 'osm'`), and full compliance with OpenStreetMap Tile Usage Policies (no bulk downloading or prefetching).
- **OFFLINE BASEMAP:** OpenTopoMap Raster (`https://a.tile.opentopomap.org/{z}/{x}/{y}.png`) as the default approved source for offline download $\rightarrow$ SQLite MBTiles.
- **OPTIONAL BASEMAPS:** MapTiler Satellite, MapTiler OSM, MapTiler Outdoors remain available as optional/future providers.

All offline MBTiles physical baseline components (`MBTilesReader`, `MBTilesBuilder`, `OfflineMapProvider`, TMS conversion, and offline download services) remain **100% untouched and functional**.

---

## 2. Configuration & Architecture Overview

### A. Online Basemap: OpenStreetMap Standard
| Parameter | Value |
|---|---|
| **Source ID** | `osm` |
| **Name** | OpenStreetMap Standard |
| **URL Template** | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` |
| **Format** | `png` |
| **Zoom Range** | `0 – 19` |
| **User-Agent** | `DigiMapper/1.0 (Offline Mobile GIS; +https://digimapper.app; contact: info@digimapper.app)` |
| **Attribution** | `© OpenStreetMap contributors` |
| **Tile Usage Policy** | Strictly passive caching of viewed tiles only. Bulk download / prefetch strictly disallowed (`osm` excluded from `TileSourceConfig.approvedSources`). |

### B. Offline Basemap: OpenTopoMap $\rightarrow$ MBTiles
| Parameter | Value |
|---|---|
| **Source ID** | `opentopomap` |
| **Name** | OpenTopoMap (Contours & Relief) |
| **URL Template** | `https://a.tile.opentopomap.org/{z}/{x}/{y}.png` |
| **Format** | `png` |
| **Zoom Range** | `0 – 17` |
| **Attribution** | `Kartendaten: © OpenStreetMap-Mitwirkende, SRTM \| Kartendarstellung: © OpenTopoMap (CC-BY-SA)` |
| **Target Storage** | Standard SQLite `.mbtiles` schema with TMS coordinates |

---

## 3. Implementation Details

### A. Data-Driven Basemap & Tile Source Abstraction
- **[tile_source_config.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/tile_source_config.dart):**
  - Configured `opentopomap` as the first / default preset in `DownloadableTileSource.defaultPresets`.
  - Configured `osm` (OpenStreetMap Standard) as the primary online preset.
  - `TileSourceConfig.approvedSources` strictly filters out raw `osm` to prevent accidental bulk downloading, guaranteeing 100% compliance with upstream OSM Tile Usage Policy.
- **[basemap_state.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/basemap_state.dart):**
  - Default `onlineSourceId`: `'osm'`.
  - Default `onlineSourceName`: `'OpenStreetMap Standard'`.
  - Default `onlineUrlTemplate`: `'https://tile.openstreetmap.org/{z}/{x}/{y}.png'`.
  - Default `onlineAttribution`: `'© OpenStreetMap contributors'`.
  - `activeAttribution` resolves dynamically between Online OSM and Offline OpenTopoMap metadata.
- **[basemap_provider.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/providers/basemap_provider.dart):**
  - Default online source restored to `'osm'`.
  - Manages seamless switching between `BasemapSourceType.onlineOsm` and `BasemapSourceType.offlineMbtiles`.

### B. Multi-Layer Network Hardening & Fail-Safe Fallback
- **[fallback_tile_provider.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/fallback_tile_provider.dart):**
  - Layer 1: Strict HTTP status `200` verification.
  - Layer 2: Deceptive `200` detection via `x-blocked` / `x-error` header checks $\rightarrow$ activates 15-second cooldown and drops response.
  - Layer 3: Strict `Content-Type` validation (`image/*`).
  - Layer 4: Magic-byte image validation (PNG `89 50 4E 47`, JPEG `FF D8 FF`, WebP `RIFF...WEBP`).
  - Layer 5: Rejected tiles never enter L1 RAM or L2 SQLite disk cache (`tile_cache.db`), rendering a 1x1 transparent safe fallback tile without crashing the map canvas.

### C. Layer Manager UI
- **[layer_manager_sheet.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/layer_manager_sheet.dart):**
  - Subtitle dynamically reflects current state: `Online: OpenStreetMap Standard` vs `MBTiles: [Filename]`.
  - Basemap source selector offers clear, modern dual options:
    - **Online (OSM)** $\rightarrow$ OpenStreetMap Standard
    - **Offline (MBTiles)** $\rightarrow$ OpenTopoMap MBTiles
  - Shows clear visible attribution on screen.

### D. MapScreen & Widget Rebuilds
- **[map_screen.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/screens/map_screen.dart):**
  - `TileLayer` keys utilize Phase 27.5 `ValueKey`:
    - Online: `ValueKey('basemap_online_${basemap.onlineSourceId}')`
    - Offline: `ValueKey('basemap_offline_${basemap.activeMbtilesPath ?? 'default'}')`
  - Toggling between Online OSM and Offline MBTiles completely disposes the prior tile grid and mounts a clean tile layer with zero ghosting or cross-partition cache pollution.

---

## 4. Verification Results

### A. Targeted Automated Tests
- **Test File:** [test/phase27_8_maptiler_osm_test.dart](file:///d:/Project_Apps/digi_mapper/test/phase27_8_maptiler_osm_test.dart)
- **Result:** `9/9 PASSED`
  1. Online OSM source configuration and verified URL template.
  2. Canonical User-Agent verification.
  3. Phase 27.4 multi-layer validation (x-blocked, x-error, 403, corrupt bytes rejection).
  4. Disk cache source isolation (`osm` $\neq$ `maptiler_osm` $\neq$ `opentopomap`).
  5. Strict exclusion of `osm` from bulk download paths.
  6. OSM & OpenTopoMap attribution formatting.
  7. OpenTopoMap default offline download source preset.
  8. MBTiles generation, TMS reading, and offline source isolation.
  9. BasemapNotifier Online $\leftrightarrow$ Offline state switching & ValueKey generation.

### B. Full Test Suite Regression
```powershell
flutter test --concurrency=1
```
- **Result:** `589/589 PASSED` (0 failures, 0 errors across entire workspace).

### C. Static Analysis
```powershell
flutter analyze
```
- **Result:** `No issues found! (0 errors, 0 warnings)`.

### D. Debug APK Compilation
```powershell
flutter build apk --debug
```
- **Result:** Built [build\app\outputs\flutter-apk\app-debug.apk](file:///d:/Project_Apps/digi_mapper/build/app/outputs/flutter-apk/app-debug.apk) successfully (24.6s).

---

## 5. Summary Table of Changed Files

| File | Change Summary |
|---|---|
| [tile_source_config.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/tile_source_config.dart) | Set OpenTopoMap as default offline preset; set OSM Standard as primary online source; filtered OSM from bulk download list. |
| [basemap_state.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/basemap_state.dart) | Restored default online provider to `osm` (`OpenStreetMap Standard`) with official attribution. |
| [basemap_provider.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/providers/basemap_provider.dart) | Restored default online source ID to `osm` and synced state initialization. |
| [layer_manager_sheet.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/layer_manager_sheet.dart) | Updated basemap labels to emphasize Online OSM and Offline OpenTopoMap MBTiles. |
| [phase27_8_maptiler_osm_test.dart](file:///d:/Project_Apps/digi_mapper/test/phase27_8_maptiler_osm_test.dart) | Added comprehensive unit & integration tests covering the 22 Phase 27.8 requirements. |

---

## 6. Physical QA Target Protocol

> [!NOTE]
> Physical QA PASS is **not claimed** until verified by PM on physical test hardware.

### Physical QA Test Scenarios:
1. **Test A (Online OSM on Unblocked Network):**
   - When running on a standard network without upstream blocking, DigiMapper connects to `https://tile.openstreetmap.org/{z}/{x}/{y}.png` with canonical User-Agent and renders crisp OSM tiles.
2. **Test B (Current Blocked Network Simulation):**
   - If upstream network returns HTTP 200 with `x-blocked: Access denied`, FallbackTileProvider rejects the payload, avoids poisoning `tile_cache.db`, engages 15s cooldown, and displays transparent empty grid without error popups.
3. **Test C (Offline Download with OpenTopoMap):**
   - Open Layer Manager $\rightarrow$ Download Offline Basemap $\rightarrow$ OpenTopoMap is selected by default $\rightarrow$ Download 24 tiles $\rightarrow$ MBTiles generated (~976 KB).
4. **Test D (Offline MBTiles Rendering):**
   - Select generated MBTiles in Layer Manager $\rightarrow$ OpenTopoMap contours and relief render immediately.
5. **Test E (Online $\leftrightarrow$ Offline Switching):**
   - Switch back and forth between Online (OSM) and Offline (MBTiles) $\rightarrow$ `ValueKey` triggers clean TileLayer rebuild without stale tile bleed or cache pollution.
