# PHASE 27.5 — BASEMAP PROVIDER CONFIGURATION & MBTILES DOWNLOAD HARDENING IMPLEMENTATION REPORT

**Baseline:** DigiMapper v1.0.0+1  
**Status:** IMPLEMENTED & VERIFIED (Automated Suite 100% Pass, Flutter Analyze Clean, Debug APK Built)  
**Date:** October 2, 2026  
**Reference Audit:** `PHASE27.5_BASEMAP_RENDERING_FALLBACK_AUDIT.md`  

---

## 1. Executive Summary

Phase 27.5 addresses the physical QA finding where downloading MapTiler Satellite (Hybrid) produced an empty ~24 KB `.mbtiles` file with 0 tile rows due to an unpopulated `{key}` template parameter, causing MapTiler to respond with HTTP 403 Forbidden.

The following hardening has been implemented:
1. **Provider Credential Validation:** `DownloadableTileSource` now inspects whether an API key is required (`requiresApiKey`), verifies whether credentials exist (`isConfigured`), provides user-facing validation errors (`validateConfiguration()`), and prevents generating URLs with unpopulated `{key}` placeholders.
2. **Download Fail-Fast & Empty MBTiles Prevention:** `MapDownloadService` pre-validates provider configuration before job start. If all tile requests fail (or `downloadedCount == 0`), the job is marked as `DownloadStatus.failed`, temporary files are cleaned up, and the empty database is **never finalized or registered** as an available offline basemap.
3. **Partial Download Reporting:** If some tiles succeed (`downloadedCount > 0`) while others fail (`failedTiles > 0`), the partial dataset is saved with exact tile counts and transparently reported to the user.
4. **TileLayer ValueKey Distinction:** Added explicit `ValueKey('basemap_online_osm')` and `ValueKey('basemap_offline_${path}')` to `TileLayer` in `MapScreen` to force complete tile grid cache rebuilding when switching between Online and Offline sources.
5. **Preserved Foundations:** Offline source isolation, TMS conversions, database schemas, and Phase 27.4 blocked-tile protections remain 100% intact.

---

## 2. Implementation Details

### A. Provider Credential Validation ([tile_source_config.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/tile_source_config.dart))
- Added `bool get requiresApiKey => urlTemplate.contains('{key}') || urlTemplate.contains('{apiKey}');`
- Added `bool get isConfigured` checking whether custom URLs are filled and required API keys are populated.
- Added `String? validateConfiguration()` returning `'Provider memerlukan API key. Konfigurasi provider terlebih dahulu.'` when key is missing.
- Hardened `getTileUrl(z, x, y)` to throw `StateError` if invoked on an unconfigured provider, preventing outbound HTTP requests with literal `{key}` strings.

### B. MBTiles Download Fail-Fast & Empty File Prevention ([map_download_service.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/services/map_download_service.dart))
- **Pre-execution Gate:** `executeJob` runs `currentJob.source.validateConfiguration()`. If invalid, fails immediately before allocating files or workers.
- **Post-download Gate:** If `downloadedCount == 0`:
  ```dart
  if (downloadedCount == 0) {
    await builder.cancelAndCleanup();
    currentJob = currentJob.copyWith(
      status: DownloadStatus.failed,
      downloadedTiles: 0,
      failedTiles: failedCount,
      bytesWritten: 0,
      errorMessage: 'Unduhan gagal: 0 tile berhasil diunduh. Periksa koneksi internet atau kredensial provider.',
    );
    onProgress?.call(currentJob);
    if (_customHttpClient == null) client.close(force: true);
    return null;
  }
  ```
- Eliminates the generation of ghost/empty ~24 KB MBTiles files.

### C. Download Dialog Warning Box & Safety ([offline_map_download_dialog.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/offline_map_download_dialog.dart))
- Displays an inline warning box beneath the source dropdown if the chosen provider requires an unconfigured API key.
- Guards `_startDownload()` against unconfigured sources.

### D. MapScreen TileLayer Explicit ValueKey ([map_screen.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/screens/map_screen.dart))
- Configured:
  - Online OSM: `key: const ValueKey('basemap_online_osm')`
  - Offline MBTiles: `key: ValueKey('basemap_offline_${basemap.activeMbtilesPath ?? 'default'}')`
- Forces FlutterMap to flush and rebuild its tile grid on source transition.

---

## 3. Files Modified

| File | Changes Made |
| :--- | :--- |
| [tile_source_config.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/tile_source_config.dart) | Added `requiresApiKey`, `isConfigured`, `validateConfiguration()`, and `getTileUrl` safety. |
| [map_download_service.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/services/map_download_service.dart) | Added pre-validation gate and fail-fast abort on 0 downloaded tiles with automatic cleanup. |
| [offline_map_download_dialog.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/offline_map_download_dialog.dart) | Added unconfigured provider warning UI and guarded `_startDownload`. |
| [map_screen.dart](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/screens/map_screen.dart) | Added explicit `ValueKey` to `TileLayer` widgets. |
| [phase27_5_basemap_provider_hardening_test.dart](file:///d:/Project_Apps/digi_mapper/test/phase27_5_basemap_provider_hardening_test.dart) | Added 9 targeted automated tests covering all scenarios. |

---

## 4. Automated Verification Results

### 1. Targeted Phase 27.5 Tests
```
Command: flutter test test/phase27_5_basemap_provider_hardening_test.dart
Result: 9/9 tests passed (100% PASS)
```
- A. Missing API key $\rightarrow$ marked unconfigured **[PASS]**
- B. Unresolved `{key}` $\rightarrow$ rejected before request **[PASS]**
- C. Valid configuration (key supplied / keyless) $\rightarrow$ correct URL generated **[PASS]**
- D & E. 100% HTTP 403 failure $\rightarrow$ download fails fast and does NOT register empty MBTiles **[PASS]**
- F. Partial tile failure $\rightarrow$ finalizes MBTiles with downloaded count and reports failed count **[PASS]**
- G & H. Valid tile download $\rightarrow$ populated MBTiles created and reader retrieves tiles **[PASS]**
- I, J, K. ValueKeys change across Online OSM, Offline MBTiles, and alternate MBTiles files **[PASS]**
- L. MBTiles TMS coordinate math is consistent between builder and reader **[PASS]**
- M. Blocked OSM tiles with `x-blocked` header remain rejected and uncacheable **[PASS]**

### 2. Phase 27.4 Tests
```
Command: flutter test test/phase27_4_basemap_resilience_test.dart
Result: 17/17 tests passed (100% PASS)
```

### 3. Full Regression Suite
```
Command: flutter test --concurrency=1
Result: 580/580 tests passed (100% PASS)
- PASS count: 580
- FAIL count: 0
- NEW failures: 0
- PRE-EXISTING failures: 0
```

### 4. Static Analysis
```
Command: flutter analyze
Result: No issues found! (0 errors, 0 warnings, 0 lints)
```

### 5. Debug APK Build
```
Command: flutter build apk --debug
Result: SUCCESS (Built build\app\outputs\flutter-apk\app-debug.apk in 51.1s)
```

---

## 5. Physical QA Targets

The debug APK (`build/app/outputs/flutter-apk/app-debug.apk`) is ready for physical verification:

1. **TEST A (Unconfigured Provider):**
   - Open "Unduh Peta Offline".
   - Select "MapTiler Satellite (Hybrid)" (without API key).
   - Verify that warning "Provider memerlukan API key. Konfigurasi provider terlebih dahulu." appears.
   - Verify that attempting download is prevented.
2. **TEST B (Configured / Open Provider):**
   - Select "OpenTopoMap (Contours & Relief)" (keyless approved source).
   - Start offline download for a bounding box.
   - Verify tile count increases and MBTiles is created with valid size ($> 24\text{ KB}$).
3. **TEST C (Offline Basemap Rendering):**
   - In Layer Manager, switch to the downloaded OpenTopoMap offline basemap.
   - Verify raster basemap renders visibly on screen.
4. **TEST D (Online $\leftrightarrow$ Offline Switching):**
   - Switch between Online OSM and Offline MBTiles.
   - Verify clean tile grid transition via `ValueKey`.
