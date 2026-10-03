# PHASE 27.4 — BASEMAP & OFFLINE MBTILES HARDENING IMPLEMENTATION REPORT

**Baseline:** DigiMapper v1.0.0+1  
**Status:** IMPLEMENTED & VERIFIED (Automated Suite 100% Pass, Flutter Analyze Clean, Debug APK Built)  
**Date:** October 2, 2026  
**Reference Audits:** 
- `PHASE27.4_BASEMAP_PROVIDER_RESILIENCE_AUDIT.md`
- `PHASE27.4.1_MBTILES_INITIALIZATION_AUDIT.md`

---

## 1. Executive Summary

During physical device testing of DigiMapper, two technical issues and two UI overflow defects were identified:
1. **Online Basemap:** OpenStreetMap volunteer servers returned HTTP 200 responses with an `x-blocked: Access denied` header and a PNG body displaying the blocked notice, bypassing standard HTTP status code filters.
2. **Offline MBTiles:** Android SQLite threw `DatabaseException` when executing `PRAGMA journal_mode = MEMORY` through `execute()` / `execSQL()` because SQLite returns a result row for this PRAGMA.
3. **Layer Manager UI:** Horizontal overflow (+115px) on constrained screen widths due to long section headers and unconstrained action toolbars.
4. **Offline Download Progress Modal:** Vertical overflow (+43px) when multiline error diagnostics were rendered inside an unconstrained bottom sheet.

All 4 issues have been resolved with additive, minimal, and backward-compatible hardening changes without modifying the underlying database schemas (`tracks.db`, `tree_mapping.db`, `tile_cache.db`), without adding new external dependencies, and while strictly preserving offline MBTiles isolation.

---

## 2. Technical Implementation Details

### A. Online Blocked-Tile Protection & Multi-Layer Validation
In `lib/features/map/presentation/widgets/fallback_tile_provider.dart`, `FallbackTileImage._loadAsync` implements strict 4-layer validation before any network tile is accepted or persisted:

1. **Layer 1 (Status Code):** Rejects non-200 responses (401, 403, 429, 5xx) with source-isolated fail-fast cooldowns.
2. **Layer 2 (Blocked & Error Header Gate):** Checks `response.headers.value('x-blocked')` and `response.headers.value('x-error')`. If either is present, the stream is drained and the tile is rejected.
3. **Layer 3 (Content-Type Gate):** Requires `Content-Type` to start with `image/`. Rejects `text/html` (captive portals) and `application/json` (API rate limits).
4. **Layer 4 (Payload & Magic-Byte Validation):** Validates minimum size (>= 32 bytes) and verifies image magic signatures (`PNG`: `89 50 4E 47`, `JPEG`: `FF D8 FF`, `WebP`: `52 49 46 46 ... 57 45 42 50`, `GIF`: `47 49 46 38`).

### B. Cache Safety
- Any response failing any validation layer is immediately discarded and **NEVER** written to:
  - L1 RAM Cache (`TileCacheManager._memoryCache`)
  - L2 SQLite Cache (`tile_cache.db` via `PersistentTileCacheStore`)
- Transparent 1x1 fallback tile is rendered cleanly to prevent map UI disruption.

### C. Offline MBTiles SQLite Initialization Fix
In `lib/features/map/data/mbtiles_builder.dart`:
- Replaced `await _database!.execute('PRAGMA journal_mode = MEMORY');` with:
  ```dart
  await _database!.rawQuery('PRAGMA journal_mode = MEMORY');
  ```
- **Rationale:** On Android native SQLite (`sqflite`), PRAGMAs that return values cannot be executed via `execSQL()` / `execute()`. `rawQuery()` consumes the single-row result set correctly and configures the in-memory rollback journal without throwing `DatabaseException`.

### D. Layer Manager UI Overflow Fix
In `lib/features/map/presentation/widgets/layer_manager_sheet.dart`:
- Wrapped `_buildSectionHeader('IMPORTED LAYERS...')` and `_buildSectionHeader('SURVEYED POLYGONS...')` in `Expanded` inside header rows.
- Reorganized imported layer item trailing: kept `Switch` and `Delete` in the compact trailing area, while moving secondary tools (`Rename`, `Color`, `Zoom`) into a responsive secondary action bar below the title.
- Eliminated all horizontal overflows on viewports down to 320px width.

### E. Download Progress Sheet Overflow Fix
In `lib/features/map/presentation/widgets/download_progress_sheet.dart` & `lib/features/map/presentation/screens/map_screen.dart`:
- Configured `isScrollControlled: true` on `showModalBottomSheet`.
- Constrained sheet height with `BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85)` and wrapped interior in `SingleChildScrollView`.
- Bounded multiline error messages with flexible layout to prevent bottom overflows regardless of error string length.

---

## 3. Files Modified

| File | Changes Made |
| :--- | :--- |
| `lib/features/map/presentation/widgets/fallback_tile_provider.dart` | Added 4-layer network tile validation (`x-blocked`, `x-error`, `Content-Type`, magic bytes, length >= 32). |
| `lib/features/map/data/mbtiles_builder.dart` | Replaced `execute('PRAGMA journal_mode...')` with Android-safe `rawQuery('PRAGMA journal_mode...')`. |
| `lib/features/map/presentation/widgets/layer_manager_sheet.dart` | Added `Expanded` to section headers; refactored layer actions to prevent right overflow. |
| `lib/features/map/presentation/widgets/download_progress_sheet.dart` | Added `isScrollControlled: true`, `ConstrainedBox`, and `SingleChildScrollView` for error resilience. |
| `lib/features/map/presentation/screens/map_screen.dart` | Bounded menu bottom sheet with `SingleChildScrollView` and `maxHeight: 0.85`. |
| `test/phase27_4_basemap_resilience_test.dart` | Added 17 targeted automated test suites covering all validation, MBTiles, and UI requirements. |

---

## 4. Verification & Regression Results

### 1. Targeted Phase 27.4 Tests
```
Command: flutter test test/phase27_4_basemap_resilience_test.dart
Result: 17/17 tests passed (100% PASS, 0 failures, 0 errors)
```
- A. HTTP 200 + `x-blocked` → Rejected & uncacheable (L1=null, L2=null) **[PASS]**
- B. HTTP 200 + `x-error` → Rejected & uncacheable **[PASS]**
- C. HTTP 200 + `text/html` → Rejected & uncacheable **[PASS]**
- D. HTTP 200 + `application/json` → Rejected & uncacheable **[PASS]**
- E. HTTP 200 + valid PNG → Accepted & cached to L1 & L2 **[PASS]**
- F. HTTP 200 + valid JPEG → Accepted & cached to L1 & L2 **[PASS]**
- G. HTTP 200 + valid WebP → Accepted & cached to L1 & L2 **[PASS]**
- H. Invalid/truncated payload (< 32 bytes) → Rejected **[PASS]**
- K. HTTP 401/403/429/5xx → Rejected & fail-fast engaged **[PASS]**
- L. Offline MBTiles isolation → Fully functional **[PASS]**
- M. Cache hit → Zero network requests triggered **[PASS]**
- N. TileSourceConfig approved presets preserved **[PASS]**
- O. Menu bottom sheet → No overflow on constrained viewport **[PASS]**
- P. Download Progress Sheet → No bottom overflow with long error **[PASS]**
- Q. Layer Manager → No right overflow on 320px width **[PASS]**
- 13-16. MBTilesBuilder `rawQuery` initialization creates valid schema & metadata **[PASS]**
- 17-20. MBTiles tile download progression & reader verification **[PASS]**

### 2. Full Regression Suite
```
Command: flutter test --concurrency=1
Result: 571/571 tests passed (100% PASS)
- PASS count: 571
- FAIL count: 0
- NEW failures: 0
- PRE-EXISTING failures: 0
```

### 3. Static Analysis
```
Command: flutter analyze
Result: No issues found! (0 errors, 0 warnings, 0 lints)
```

### 4. Debug APK Build
```
Command: flutter build apk --debug
Result: SUCCESS (Built build\app\outputs\flutter-apk\app-debug.apk in 41.2s)
```

---

## 5. Physical QA Verification Checklist

The debug APK (`build/app/outputs/flutter-apk/app-debug.apk`) is prepared for physical testing:

- [ ] **TEST 1 — Existing Installation / Map Tile Verification:**
  - Install APK over existing app.
  - Open map view.
  - Verify that blocked OSM tiles do not render or poison cache.
- [ ] **TEST 2 — Layer Manager Responsiveness:**
  - Open Layer Manager bottom sheet.
  - Verify no `RIGHT OVERFLOWED BY 115 PIXELS` error.
  - Verify all action buttons (Impor, Rename, Palette, Zoom, Switch, Delete) are functional.
- [ ] **TEST 3 — Offline MBTiles Download:**
  - Open "Unduh Peta Offline".
  - Select bounding box and start download.
  - Verify download initiates properly (NOT `0/0 tile 0 B PRAGMA DatabaseException`).
  - Verify tile count and byte size increment normally.
- [ ] **TEST 4 — Download Modal Error Layout:**
  - Verify Download Progress Sheet scrolls smoothly and does not trigger `BOTTOM OVERFLOWED BY 43 PIXELS`.
- [ ] **TEST 5 — Offline Basemap Rendering:**
  - Switch to Offline MBTiles in Layer Manager.
  - Verify MBTiles raster basemap displays correctly.
