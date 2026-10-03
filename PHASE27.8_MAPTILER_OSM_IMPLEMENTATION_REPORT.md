# PHASE 27.8 — ONLINE OSM-STYLE BASEMAP VIA MAPTILER IMPLEMENTATION REPORT

**Product:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** 27.8 — Online OSM-Style Basemap via MapTiler  
**Status:** IMPLEMENTATION COMPLETE & VERIFIED — READY FOR PHYSICAL QA  
**Baseline:** DigiMapper v1.0.0+1 (Post-Phase 27.5 Hardening)  
**Date:** 2026-10-02 23:15 WIB  
**Repository:** `d:\Project_Apps\digi_mapper`  

---

## 1. Summary of Changes

Phase 27.8 replaces the direct upstream dependency on `tile.openstreetmap.org` with an OpenStreetMap-derived raster basemap delivered through the hardened **MapTiler** provider architecture.

### Key Deliverables Implemented:
1. **Dedicated MapTiler OSM Provider:**
   - **Source ID:** `maptiler_osm` (completely isolated from legacy `osm`).
   - **Display Name:** `MapTiler OSM (Streets)`.
   - **Endpoint:** `https://api.maptiler.com/maps/openstreetmap/256/{z}/{x}/{y}.jpg?key={key}` (Official 256x256 raster XYZ endpoint matching FlutterMap tile geometry).
   - **Format:** `jpg` (high compression, optimal mobile performance).
   - **Attribution:** `© MapTiler © OpenStreetMap contributors`.
   - **Zoom Range:** Zoom 0–19.
2. **Prototype API Key Management:**
   - Managed locally via `SharedPreferences` (`maptiler_api_key`) with optional build-time injection (`--dart-define=MAPTILER_API_KEY=...`).
   - **Zero hardcoded keys** in repository source.
   - Missing key triggers immediate fail-fast without emitting `{key}` or opening network sockets.
3. **Cache Partition Isolation:**
   - Partitioned in `tile_cache.db` under `source_id = 'maptiler_osm'`.
   - L1 RAM LRU cache keyed by `'maptiler_osm/z/x/y'`.
   - Completely isolated from legacy blocked `osm` cache entries.
4. **Data-Driven `TileLayer` & Rebuild:**
   - [`MapScreen`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/screens/map_screen.dart) now builds `TileLayer` from `basemap.resolvedOnlineUrlTemplate` and `basemap.onlineSourceId`.
   - Dynamic `ValueKey('basemap_online_${basemap.onlineSourceId}')` guarantees immediate tile grid rebuild when switching online styles or toggling to offline MBTiles.
5. **Layer Manager UI Extension:**
   - Added Online basemap style picker dropdown (MapTiler OSM, MapTiler Satellite, OpenTopoMap).
   - Added masked API key status chip (`Key: sk_••••••••5544`) and configuration modal dialog with save and clear actions.
   - Preserved active attribution display.
6. **Offline MBTiles Protection:**
   - `MBTilesReader`, `MBTilesBuilder`, `MapDownloadService`, and offline physical QA PASS baseline remained 100% untouched.

---

## 2. Files Modified & Created

| File Path | Status | Role & Modifications |
| :--- | :--- | :--- |
| [`lib/features/map/domain/models/tile_source_config.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/tile_source_config.dart) | **MODIFIED** | Added `maptiler_osm` preset, `resolvedUrlTemplate` getter, and `getSourceById` lookup helper. |
| [`lib/features/map/domain/models/basemap_state.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/basemap_state.dart) | **MODIFIED** | Added `onlineSourceId`, `onlineSourceName`, `onlineUrlTemplate`, `onlineAttribution`, `maptilerApiKey`, `isOnlineConfigured`, and `maskedMaptilerApiKey`. |
| [`lib/features/map/domain/providers/basemap_provider.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/providers/basemap_provider.dart) | **MODIFIED** | Added `setOnlineSource()`, `setMaptilerApiKey()`, and `clearMaptilerApiKey()`, with automatic key persistence in `SharedPreferences`. |
| [`lib/features/map/presentation/widgets/fallback_tile_provider.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/fallback_tile_provider.dart) | **MODIFIED** | Guarded against unresolved `{key}` templates, immediately returning 1x1 transparent fallback without opening HTTP sockets. |
| [`lib/features/map/presentation/screens/map_screen.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/screens/map_screen.dart) | **MODIFIED** | Replaced hardcoded OSM `TileLayer` with data-driven `basemap.resolvedOnlineUrlTemplate` and dynamic `ValueKey`. |
| [`lib/features/map/presentation/widgets/layer_manager_sheet.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/layer_manager_sheet.dart) | **MODIFIED** | Added online style selector dropdown, API key configuration chip/dialog, and attribution display. |
| [`test/phase27_8_maptiler_osm_test.dart`](file:///d:/Project_Apps/digi_mapper/test/phase27_8_maptiler_osm_test.dart) | **NEW** | 9-test targeted automated verification suite. |

---

## 3. Automated Verification Results

| Verification Step | Command | Result |
| :--- | :--- | :--- |
| **Phase 27.8 Targeted Tests** | `flutter test test/phase27_8_maptiler_osm_test.dart` | **9 / 9 PASSED** |
| **Basemap Regression Suite** | `flutter test test/phase27_*.dart test/phase13_*.dart test/phase15_*.dart` | **80 / 80 PASSED** |
| **Full Regression Suite** | `flutter test --concurrency=1` | **589 / 589 PASSED** (0 failures, 0 errors) |
| **Static Code Analysis** | `flutter analyze` | **No issues found!** (0 errors / 0 warnings) |
| **Debug APK Build** | `flutter build apk --debug` | **Built `build\app\outputs\flutter-apk\app-debug.apk` in 36.7s** |

---

## 4. Physical QA Protocol

> [!IMPORTANT]
> Do not claim physical QA PASS until verified on the physical test device using a valid MapTiler API key.

### Physical Verification Steps:
1. **Test A — Unconfigured State:**
   - Launch DigiMapper on the device.
   - Verify that with no API key entered, the map cleanly displays transparent empty state (no crash, no uncaught socket errors).
   - Open Layer Manager $\rightarrow$ verify amber banner: `"Provider memerlukan API key. Konfigurasi provider terlebih dahulu."`.
2. **Test B — API Key Entry & Online Rendering:**
   - In Layer Manager, tap `"Konfigurasi API Key"`.
   - Enter/paste a valid MapTiler API key and tap `"Simpan"`.
   - Verify that MapTiler OSM (Streets) tiles immediately render cleanly on the Map Canvas.
3. **Test C — Online Style Switching:**
   - In Layer Manager, switch between:
     - 🗺️ *MapTiler OSM (Streets)*
     - 🛰️ *MapTiler Satellite (Hybrid)*
     - ⛰️ *OpenTopoMap*
   - Verify instant grid rebuild via `ValueKey` without stale tile artifacts.
4. **Test D — Online $\leftrightarrow$ Offline MBTiles Switching:**
   - Switch to an existing Offline MBTiles file.
   - Verify offline raster tiles render immediately.
   - Switch back to Online (Web) $\rightarrow$ verify clean return to online rendering without cache collisions.
