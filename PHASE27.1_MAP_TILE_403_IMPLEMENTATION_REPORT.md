# PHASE 27.1 — MAP TILE 403 / OPENSTREETMAP BLOCKED HARDENING
## Implementation & Verification Report

**Status:** IMPLEMENTATION COMPLETE & AUTOMATED VERIFICATION PASSED  
**Physical QA Status:** PENDING PHYSICAL QA (NOT CLAIMED)  
**Reference Document:** `PHASE27.1_MAP_TILE_403_AUDIT.md`  
**Master Architecture:** `DIGIMAPPER_FEATURE_EXTENSION_ARCHITECTURE.md`  
**Production Baseline:** DigiMapper v1.0.0+1 (Frozen)  

---

### 1. Executive Summary

Phase 27.1 resolved the physical map rendering failure where OpenStreetMap blocked tile requests with HTTP 403 and returned an error graphic ("Access blocked ... HTTP 403"). Prior to this fix, the tile provider only checked PNG magic bytes (`0x89 0x50 0x4E 0x47`), causing the error graphic to be accepted as a valid tile and persistently saved to `tile_cache.db`, rendering repetitive block banners across the map even in offline mode.

All requirements from the audit have been implemented, strictly preserving offline-first guarantees, source isolation, and database schema stability.

---

### 2. Files Modified

| File | Change Scope |
|---|---|
| `lib/features/map/presentation/widgets/fallback_tile_provider.dart` | - Centralized `canonicalUserAgent`<br>- Strict HTTP response validation (`statusCode == 200` requirement)<br>- Cooldown tracker per source (`_sourceCooldowns`) with fail-fast (15s for 401/403, 10s for 429, 3s for 5xx/network errors)<br>- Draining non-200 HTTP response streams before closing<br>- Return `transparent1x1TileBytes` on block/error |
| `lib/features/map/data/tile_cache_manager.dart` | - Added `sanitizeNetworkCache({String sourceId = 'osm'})` to safely purge L1 RAM and L2 SQLite network cache without touching MBTiles or GIS databases |
| `lib/features/map/domain/models/tile_source_config.dart` | - Updated `DownloadableTileSource` default User-Agent header to canonical identity |
| `lib/features/map/presentation/screens/map_screen.dart` | - Replaced hardcoded User-Agent variants with `FallbackTileProvider.canonicalUserAgent`<br>- Replaced raw `TileLayer` using `com.example.geotrack` with `FallbackTileProvider` for Hillshade and Contours layers |
| `lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart` | - Replaced hardcoded User-Agent with `FallbackTileProvider.canonicalUserAgent` |
| `lib/features/tree_mapping/presentation/screens/tree_mapping_session_screen.dart` | - Replaced hardcoded User-Agent with `FallbackTileProvider.canonicalUserAgent` |
| `lib/features/tree_mapping/presentation/screens/tree_mapping_history_map_screen.dart` | - Replaced hardcoded User-Agent with `FallbackTileProvider.canonicalUserAgent` |
| `lib/features/map/domain/services/map_download_service.dart` | - Added fail-fast drain and abort on 401/403 to prevent retry storms |
| `test/phase27_1_tile_hardening_test.dart` | - New automated test suite covering User-Agent, HTTP status rejection, poisoned cache rejection, cooldowns, cache sanitization, and offline isolation |
| `test/phase27_hybrid_auto_snapping_test.dart` | - Cleaned unused import for 0-issue static analysis |

---

### 3. Exact Network Tile Handling Changes

1. **Canonical Identity Applied**:
   ```
   DigiMapper/1.0 (Offline Mobile GIS; +https://digimapper.app; contact: info@digimapper.app)
   ```
   All traces of `com.example.geotrack` and legacy identity variants omitting contact details have been removed.

2. **HTTP Response Code Gate**:
   - HTTP tile responses are validated strictly by HTTP status code before attempting image decoding or disk persistence.
   - Only `response.statusCode == 200` with valid image bytes is allowed to enter L1 RAM cache and L2 SQLite disk cache.
   - For `401`, `403`, `429`, `5xx`:
     - Response stream is drained.
     - Payload is **NEVER** stored in L1 cache.
     - Payload is **NEVER** written to `tile_cache.db`.
     - `transparent1x1TileBytes` is returned for seamless rendering without broken tiles.

3. **Source-Isolated Fail-Fast Cooldown**:
   - HTTP 401 / 403: 15,000 ms fail-fast cooldown for the affected source.
   - HTTP 429: 10,000 ms backoff cooldown.
   - HTTP 5xx / Network error: 3,000 ms cooldown.
   - Subsequent tile requests within cooldown window return `transparent1x1TileBytes` immediately with 0 socket churn.
   - Other sources (e.g. MapTiler, MBTiles) operate in isolated namespaces and are not blocked.

4. **Cache Sanitization**:
   - `TileCacheManager.sanitizeNetworkCache(sourceId: 'osm')` purges L1 in-memory entries and deletes matching rows in `tile_cache.db`.
   - Leaves MBTiles files, `tracks.db` (V12), and `tree_mapping.db` (V2) 100% untouched.

---

### 4. Verification Results

#### A. Targeted Test Suite (`test/phase27_1_tile_hardening_test.dart`)
```
00:00 +11: All tests passed!
- 1. Canonical User-Agent includes app name, URL, contact info (PASS)
- 2. FallbackTileProvider sends canonical User-Agent by default (PASS)
- 3. DownloadableTileSource default configuration contains canonical User-Agent (PASS)
- 4. HTTP 200 with valid tile data enters L1 and L2 persistent cache (PASS)
- 5. Poisoned Cache Rejection: HTTP 403 with valid PNG error payload is NEVER cached (PASS)
- 6. HTTP 401, 429, and 5xx responses are NEVER cached in L1 or L2 (PASS)
- 7. Transparent fallback tile bytes are valid 1x1 PNG (PASS)
- 8. Offline-only mode returns fallback immediately with zero HTTP requests (PASS)
- 9. sanitizeNetworkCache purges specified source without touching others (PASS)
- 10. sanitizeNetworkCache does NOT delete or modify offline MBTiles files (PASS)
- 11. MBTiles reader miss never queries network or OSM cache (Strict Isolation) (PASS)
```

#### B. Full Regression Test Suite (`flutter test --concurrency=1`)
```
00:48 +544: All tests passed! (544 / 544 tests passed across all 45 test files)
```

#### C. Static Analysis (`flutter analyze`)
```
Analyzing digi_mapper...
No issues found! (0 errors, 0 warnings, 0 lints)
```

#### D. Android Debug APK Build (`flutter build apk --debug`)
```
Running Gradle task 'assembleDebug'...                             56.0s
√ Built build\app\outputs\flutter-apk\app-debug.apk
```

---

### 5. Architectural & Offline-First Guarantees

- **No Schema Changes**: `tracks.db` (V12), `tree_mapping.db` (V2), and `tile_cache.db` (V1) remain completely unmodified.
- **Source Isolation**: Local MBTiles files and network XYZ tiles remain strictly decoupled.
- **Zero Socket Churn**: Fail-fast cooldown prevents repetitive HTTP request loops on blocked or rate-limited endpoints.
- **Physical QA Compliance**: Physical QA has **not** been claimed and requires physical device validation.
