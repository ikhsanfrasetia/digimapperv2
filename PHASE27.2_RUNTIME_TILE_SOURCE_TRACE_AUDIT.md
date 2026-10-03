# PHASE 27.2 — RUNTIME TILE SOURCE TRACE AUDIT
## Diagnostic Root-Cause Analysis: Physical 403 Block Artifact Persistence

**Audit Mode:** READ-ONLY DIAGNOSTIC AUDIT  
**Status:** COMPLETED — ROOT CAUSE DEFINITIVELY IDENTIFIED  
**Production Baseline:** DigiMapper v1.0.0+1 (Frozen)  
**Reference Implementations:** Phase 27.1 Hardening & Phase 15 Tile Cache  

---

### EXECUTIVE SUMMARY & KEY FINDINGS

| Question | Audit Result | Evidence |
|---|---|---|
| **Why is the 403 graphic still rendering physically?** | **L2 SQLite Disk Cache Hit (`tile_cache.db`)** | Tile coordinates viewed during pre-Phase 27.1 test runs were permanently stored in SQLite as valid PNG blobs and are served immediately before any HTTP request occurs. |
| **Is an HTTP 403 currently happening?** | **NO (on cached tiles)** | For all previously viewed tile coordinates, `FallbackTileImage._loadAsync` returns early on Step 2 from L2 SQLite disk cache. Network fetch is completely bypassed. |
| **Did the User-Agent fix work?** | **YES (for fresh requests), but unreached on cache hit** | Canonical User-Agent is correctly configured on `FallbackTileProvider`, but because existing poisoned tiles in `tile_cache.db` satisfy the cache check, no HTTP request is made. |
| **Why didn't Phase 27.1 sanitize the cache?** | **`sanitizeNetworkCache()` was never invoked at runtime** | The method was implemented in `TileCacheManager` and validated in unit tests, but was **never hooked into application startup, project initialization, or map load**. |

---

### 1. INVENTORY OF ALL TILE PROVIDERS & TILE LAYERS

A full repository grep for all tile providers, tile layers, and network image loaders confirms the following runtime inventory:

| Location / File | Tile Source / ID | Provider Class | URL Template | Cache Layer | User-Agent Sent |
|---|---|---|---|---|---|
| `map_screen.dart:512` | Offline MBTiles (`basemap.id`) | `FallbackTileProvider` | `null` | L1 RAM only (isolated) | `N/A` (Offline only) |
| `map_screen.dart:522` | Default Online (`osm`) | `FallbackTileProvider` | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | L1 RAM + L2 SQLite (`tile_cache.db`) | Canonical User-Agent |
| `map_screen.dart:536` | Hillshade (`wmflabs_hillshade`) | `FallbackTileProvider` | `https://tiles.wmflabs.org/hillshading/{z}/{x}/{y}.png` | L1 RAM + L2 SQLite | Canonical User-Agent |
| `map_screen.dart:555` | Contours (`opentopomap_contours`) | `FallbackTileProvider` | `https://a.tile.opentopomap.org/{z}/{x}/{y}.png` | L1 RAM + L2 SQLite | Canonical User-Agent |
| `tree_mapping_mini_map_widget.dart:105` | MBTiles (`activeBasemap.id`) | `FallbackTileProvider` | `null` | L1 RAM only | `N/A` (Offline only) |
| `tree_mapping_mini_map_widget.dart:115` | MiniMap Online (`osm`) | `FallbackTileProvider` | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | L1 RAM + L2 SQLite | Canonical User-Agent |
| `tree_mapping_session_screen.dart:684` | Session Map (`osm`) | `FallbackTileProvider` | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | L1 RAM + L2 SQLite | Canonical User-Agent |
| `tree_mapping_history_map_screen.dart:132` | History Map (`osm`) | `FallbackTileProvider` | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | L1 RAM + L2 SQLite | Canonical User-Agent |

**Confirmation:**
- Zero instances of `NetworkTileProvider` or raw `flutter_map` unmanaged tile loaders exist.
- Zero secondary unmanaged HTTP tile download pipelines exist.
- All 4 `FlutterMap` instances in the entire application strictly route through `FallbackTileProvider`.

---

### 2. MAP_SCREEN RUNTIME LAYER STACK TRACE

In `MapScreen` (`lib/features/map/presentation/screens/map_screen.dart:505-570`), the TileLayer stack is structured as follows:

```
FlutterMap
 ├── TileLayer (Base Map) [ACTIVE]
 │    └── FallbackTileProvider (sourceId: 'osm' OR basemap.id)
 │
 ├── If layerState.showHillshade == true:
 │    └── Opacity -> TileLayer (Hillshade) [DEFAULT: FALSE / INACTIVE]
 │         └── FallbackTileProvider (sourceId: 'wmflabs_hillshade')
 │
 ├── If layerState.showContour == true:
 │    └── Opacity -> TileLayer (Contours) [DEFAULT: FALSE / INACTIVE]
 │         └── FallbackTileProvider (sourceId: 'opentopomap_contours')
 │
 └── OverlayImageLayer (GeoPDF / Raster Overlays if present)
```

**Verification:**
- Only **one** base raster `TileLayer` is rendered at default startup (`layerState.showHillshade` and `layerState.showContour` default to `false` in `MapLayerState`).
- The base `TileLayer` is directly attached to `FallbackTileProvider`.

---

### 3. ACTUAL OSM URL & REQUEST DEFINITION

- **URL Template:** `https://tile.openstreetmap.org/{z}/{x}/{y}.png`
- **Source ID:** `osm`
- **TileProvider:** `FallbackTileProvider` (wrapping `FallbackTileImage`)
- **HTTP Client:** `dart:io HttpClient` with timeout 8s connection / 10s request.
- **Headers:** `User-Agent: DigiMapper/1.0 (Offline Mobile GIS; +https://digimapper.app; contact: info@digimapper.app)`, `Accept: image/png,image/jpeg,image/webp,*/*`

---

### 4. USER-AGENT RUNTIME VERIFICATION

In `FallbackTileImage._loadAsync` (lines 205-209):
```dart
final request = await client.getUrl(Uri.parse(url));
request.headers.set('User-Agent', userAgent);
request.headers.set('Accept', 'image/png,image/jpeg,image/webp,*/*');
headers.forEach((k, v) => request.headers.set(k, v));
```
- `dart:io HttpClientRequest.headers.set('User-Agent', userAgent)` sets the exact header on the TCP socket.
- When an HTTP request actually occurs, the canonical User-Agent **is** transmitted.
- **Why it didn't unblock the physical emulator:** The physical emulator **never executed this block** because the poisoned tiles were loaded from disk cache before reaching line 196.

---

### 5. DETAILED CACHE READ & EXECUTION FLOW

Trace of `FallbackTileImage._loadAsync(key, decode)`:

```
[ Step 1: Offline MBTiles Check ]
  │  mbtilesReader is null? -> Proceed to Step 2
  ▼
[ Step 2: Cache Lookup ] ───► cacheManager.getAsync('osm', z, x, y)
  │                            ├── 1. Check L1 RAM cache (_memoryCache)
  │                            └── 2. Check L2 SQLite disk cache (tile_cache.db)
  │
  ├─► [DISK CACHE HIT] (Row exists from pre-Phase 27.1 run)
  │    │
  │    ├── Evaluates: _isValidImageBytes(cachedTile)
  │    │    └── PNG Magic Bytes [0x89, 0x50, 0x4E, 0x47] match!
  │    │    └── Returns TRUE (The OSM 403 error banner IS a valid 256x256 PNG file!)
  │    │
  │    └── Returns: _decodeBytes(cachedTile, decode)
  │         └── [CRITICAL RETURN]: Decodes and displays "Access blocked HTTP 403" graphic!
  │         └── [TERMINATES HERE — Step 3 and Step 4 NEVER EXECUTE]
  │
  └─► [CACHE MISS] (Only reached for fresh coordinates never viewed before)
       │
       ▼
[ Step 3: Offline Mode Check & Fail-Fast Cooldown Check ]
       │
       ▼
[ Step 4: Online HTTP Fetch with Canonical User-Agent & HTTP 200 Gate ]
```

#### Diagnostic Answers to Section 5:
1. **Does L2 SQLite return a tile before HTTP?**  
   **YES.** Lines 173-176 of `fallback_tile_provider.dart` return any valid image bytes found in L2 SQLite immediately before any network check.
2. **Can poisoned 403 PNG already stored in L2 still render?**  
   **YES.** Because the OSM 403 banner is a valid PNG image format, it passes `_isValidImageBytes` and is rendered directly to the screen.
3. **Is `sanitizeNetworkCache()` ever called automatically?**  
   **NO.** It is only present in `tile_cache_manager.dart` and called in `test/phase27_1_tile_hardening_test.dart`.
4. **Does app startup, project opening, or basemap change invoke sanitization?**  
   **NO.** No callers exist anywhere in `lib/`.

---

### 6. POISONED CACHE DIAGNOSTIC DETAIL (`tile_cache.db`)

- **Database Path on Physical Device:**  
  `/data/user/0/com.example.geotrack/app_flutter/tile_cache/tile_cache.db`
- **Table Name:** `tile_cache`
- **Primary Key:** `(source_id, z, x, y)`
- **Payload Column:** `tile_data BLOB NOT NULL`
- **Cause of Persistence:**  
  Before Phase 27.1, whenever OpenStreetMap returned an HTTP 403, the volunteer servers returned a valid 256x256 PNG image file depicting the block message. The Phase 15 tile cache saved this BLOB into `tile_cache.db` under `source_id = 'osm'`. Because SQLite databases persist across hot reloads, app restarts, and debug APK reinstalls (unless app data is wiped), these rows remained in `tile_cache.db`.

---

### 7. MBTILES SOURCE ISOLATION VERIFICATION

- Could the observed 403 tile come from MBTiles?
- **NO.**
  1. Default project basemap uses `sourceId = 'osm'` and `mbtilesReader = null`.
  2. When an MBTiles basemap is active, `mbtilesReader` queries a distinct `.mbtiles` SQLite database and scopes memory cache under `sourceId = basemap.id`.
  3. `MBTilesReader` reads only local SQLite `tiles` table (`zoom_level`, `tile_column`, `tile_row`, `tile_data`). It never touches `tile_cache.db` and never initiates network requests.

---

### 8. TERRAIN / HILLSHADE / CONTOURS VERIFICATION

1. **WMFLabs Hillshade:**
   - URL: `https://tiles.wmflabs.org/hillshading/{z}/{x}/{y}.png`
   - Source ID: `wmflabs_hillshade`
   - Default State: **Disabled** (`showHillshade = false`)
2. **OpenTopoMap Contours:**
   - URL: `https://a.tile.opentopomap.org/{z}/{x}/{y}.png`
   - Source ID: `opentopomap_contours`
   - Default State: **Disabled** (`showContour5m = false`, `showContour10m = false`)
3. **Conclusion:** Terrain layers are not the source of the default map's 403 graphic.

---

### 9. SUMMARY OF RUNTIME DIAGNOSTICS (A – G)

| Diagnostic Item | Direct Answer |
|---|---|
| **A. Is an HTTP 403 currently happening?** | **NO.** On the affected viewport, L2 disk cache hits prevent any network requests. |
| **B. Is the tile served from L1?** | **YES**, after initial load from L2 into L1 RAM. |
| **C. Is the tile served from L2?** | **YES.** SQLite `tile_cache.db` contains pre-Phase 27.1 poisoned OSM rows. |
| **D. Is the tile coming from MBTiles?** | **NO.** Default basemap is online OSM; MBTiles is isolated. |
| **E. Which TileProvider supplied it?** | `FallbackTileProvider` via `FallbackTileImage`. |
| **F. Which URL was requested?** | None for cached tiles; URL template is `https://tile.openstreetmap.org/{z}/{x}/{y}.png`. |
| **G. Which User-Agent path was used?** | Canonical User-Agent configured on `FallbackTileProvider`, but bypassed due to L2 cache hit. |

---

### 10. CONCLUSION & IMPLEMENTATION GAP IDENTIFIED

1. **Phase 27.1 Hardening Logic is Fully Sound**:
   - The canonical User-Agent is correctly set.
   - The HTTP 200 gate prevents *future* poisoned tiles from entering the cache.
   - The cooldown mechanism prevents *future* socket storms.
2. **The Missing Link**:
   - Existing physical devices/emulators already possess a populated `tile_cache.db` containing poisoned tiles written prior to Phase 27.1.
   - `TileCacheManager.sanitizeNetworkCache(sourceId: 'osm')` was created but **never executed automatically on application startup or initial map load**.
   - Consequently, the app continues to read and render the previously poisoned tiles directly from the device's persistent SQLite storage.
