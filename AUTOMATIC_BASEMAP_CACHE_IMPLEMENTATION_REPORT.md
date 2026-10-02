# DigiMapper — Automatic Persistent Basemap Cache & Offline Fallback Implementation Report

**Product:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Feature:** Automatic Persistent Basemap Cache & Offline Fallback  
**Status:** IMPLEMENTATION COMPLETE — READY FOR PHYSICAL QA  
**Date:** October 2026  

---

## 1. Summary

In accordance with PM approval and the baseline audit architecture, DigiMapper has been equipped with an **Automatic Persistent Basemap Cache & Offline Fallback** engine. 

Every online basemap tile (OSM, MapTiler, OpenTopoMap, custom XYZ) rendered and validated on the Map Canvas is passively stored to a dedicated SQLite persistent disk cache (`app_documents/tile_cache/tile_cache.db`). When offline (or in Airplane Mode), the Map Canvas immediately fulfills tile requests from the persistent local cache or safely renders transparent empty tiles without triggering repeated HTTP retries, timeouts, or network socket storms.

Existing offline MBTiles capabilities (importing, offline map downloads, and registry management) remain completely untouched and operate side-by-side with the new automatic cache.

---

## 2. Problem Solved

| Previous Behavior (Audit Findings) | New Behavior (Implemented) |
| :--- | :--- |
| **In-Memory Only:** `TileCacheManager` was limited to an in-memory RAM cache of ~200 tiles that vanished upon app exit. | **Two-Level Persistence:** Integrated L1 in-memory RAM cache (hot tiles) + L2 SQLite database cache (`tile_cache.db`) that survives app restarts. |
| **Offline Canvas Blank:** In offline conditions, `TileLayer` continued making direct HTTP requests, causing connection timeouts, frame drops, and blank canvas. | **Offline Fallback:** `FallbackTileProvider` checks L1 RAM $\rightarrow$ L2 Disk SQLite $\rightarrow$ Safe 1x1 transparent PNG fallback with cooldown. Zero HTTP sockets opened offline. |
| **Source Collisions:** No source isolation existed between basemaps. | **Strict Source Isolation:** Every tile is keyed by `source_id/z/x/y`, preventing OSM tiles from ever mixing with satellite or MBTiles data. |
| **Manual Friction:** Users previously had to manually trigger MBTiles downloads for any offline basemap coverage. | **Passive Zero-Touch Caching:** Tiles viewed during normal online panning/zooming are saved automatically. No user intervention or manual downloads required. |

---

## 3. Architecture

```mermaid
flowchart TD
    subgraph MapCanvas ["Map Canvas (FlutterMap 8.3.0)"]
        TC[Tile Coordinates: z, x, y]
    end

    subgraph Provider ["FallbackTileProvider (Active Source)"]
        ActiveCheck{Active Basemap Type?}
        MBCheck{MBTiles Selected?}
    end

    subgraph MBEngine ["MBTiles Storage (Project-Scoped)"]
        MBReader[MBTilesReader.getTileBlob]
    end

    subgraph CacheSystem ["Automatic Persistent Tile Cache (Global)"]
        L1[L1 RAM Cache: In-Memory Map]
        L2[L2 Persistent SQLite: tile_cache.db]
    end

    subgraph NetworkEngine ["Online Network Client"]
        NetReq[HTTP GET with DigiMapper User-Agent]
        Validate[Validate Decodable Image Bytes & Headers]
    end

    subgraph CanvasRender ["Rendering & Fallback"]
        RenderTile[Decode & Paint Tile Frame]
        EmptyTile[Safe Transparent 1x1 PNG Tile]
    end

    TC --> ActiveCheck
    ActiveCheck -- "MBTiles Active" --> MBCheck
    MBCheck -- "Tile in MBTiles" --> MBReader --> RenderTile
    MBCheck -- "Tile Not in MBTiles" --> EmptyTile

    ActiveCheck -- "Online Active (OSM / XYZ)" --> L1
    L1 -- "L1 RAM HIT" --> RenderTile
    L1 -- "L1 RAM MISS" --> L2
    L2 -- "L2 Disk HIT" --> RenderTile
    L2 -- "L2 Disk MISS" --> NetReq

    NetReq -- "Online + Valid HTTP 200" --> Validate
    Validate -- "Valid Image" --> RenderTile
    Validate -- "Save to Cache" --> L1 & L2
    NetReq -- "Offline / Timeout / Error" --> EmptyTile
```

---

## 4. Persistent Cache Storage

- **Database Path:** `app_documents/tile_cache/tile_cache.db` (separated entirely from `tracks.db`).
- **Database Engine:** `sqflite` (with `sqflite_common_ffi` on desktop/tests).
- **Concurrency & Resilience:** Async writes, `Completer`-guarded single-instance initialization, automatic directory creation, and non-blocking background persistence.

### SQLite Schema

```sql
CREATE TABLE IF NOT EXISTS tile_cache (
    source_id TEXT NOT NULL,
    z INTEGER NOT NULL,
    x INTEGER NOT NULL,
    y INTEGER NOT NULL,
    tile_data BLOB NOT NULL,
    data_length INTEGER NOT NULL,
    etag TEXT,
    last_modified TEXT,
    cache_control TEXT,
    created_at INTEGER NOT NULL,
    last_accessed_at INTEGER NOT NULL,
    expires_at INTEGER,
    PRIMARY KEY (source_id, z, x, y)
);

CREATE INDEX IF NOT EXISTS idx_tile_cache_lru ON tile_cache (last_accessed_at ASC);
CREATE INDEX IF NOT EXISTS idx_tile_cache_source ON tile_cache (source_id);
```

---

## 5. Cache Lookup Hierarchy

When a tile is requested by the Map Canvas:

1. **For Online Sources (OSM, MapTiler, OpenTopoMap):**
   - **Level 1 (L1 RAM Cache):** Instant in-memory RAM lookup ($\approx 0\text{ ms}$).
   - **Level 2 (L2 Disk SQLite):** Query `tile_cache.db` with composite primary key `(source_id, z, x, y)`. Updates `last_accessed_at`.
   - **Level 3 (Online HTTP):** If not found and internet is available, perform HTTP GET with `DigiMapper/1.0` User-Agent. Upon receiving valid image bytes, save to L1 & L2 asynchronously.
   - **Level 4 (Safe Fallback):** If offline, timed out, or HTTP error occurs, immediately serve valid 1x1 transparent RGBA PNG bytes with a failure cooldown timer.

2. **For Offline MBTiles Sources:**
   - Query the active project's `MBTilesReader`.
   - If missing from MBTiles, serve the safe 1x1 transparent PNG tile.
   - **Never** fallback to OSM or other online tile caches when MBTiles is active.

---

## 6. Source Isolation

Cache isolation is enforced across all operations:
- **Composite Key Structure:** `source_id/z/x/y` (e.g., `osm/15/26500/17200` vs `maptiler_sat/15/26500/17200` vs `opentopo/15/26500/17200`).
- **Boundary Guarantee:** Tiles from OpenStreetMap are isolated from Satellite, OpenTopoMap, or user MBTiles layers.
- **Project Independence:** Persistent tile cache is global across projects, but all tiles remain partitioned by their source identifier namespace.

---

## 7. Connectivity Behavior

- **Online Mode:** Requests missing tiles over HTTP, decodes and displays them, and persists them to SQLite in the background.
- **Offline / Airplane Mode:** Immediately serves cached tiles from SQLite. Uncached coordinates instantly resolve to transparent empty tiles with **zero network socket requests** and **zero retry storms**.
- **Network Lost $\rightarrow$ Restored:** When connectivity returns, the provider seamlessly resumes downloading missing tiles without requiring app restart or manual reload.

---

## 8. OSM Policy Compliance

- **No Bulk Prefetching:** Does **not** crawl or prefetch viewport tiles recursively or at high zoom levels on `tile.openstreetmap.org`.
- **Demand-Driven Only:** Only tiles actually requested by the FlutterMap viewport during user panning and zooming are cached.
- **Application User-Agent:** All HTTP requests identify with:
  `DigiMapper/1.0 (Offline Mobile GIS; contact: info@digimapper.app)`

---

## 9. Map Canvas Integration

The following screens and widgets have been updated to use the unified `FallbackTileProvider`:
1. [MapScreen](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/screens/map_screen.dart) — Main GIS & Field Mapping Canvas.
2. [TreeMappingMiniMapWidget](file:///d:/Project_Apps/digi_mapper/lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart) — Live Viewfinder Mini-Map overlay.
3. [TreeMappingSessionScreen](file:///d:/Project_Apps/digi_mapper/lib/features/tree_mapping/presentation/screens/tree_mapping_session_screen.dart) — AI Palm Tree Mapping Session Screen.
4. [TreeMappingHistoryMapScreen](file:///d:/Project_Apps/digi_mapper/lib/features/tree_mapping/presentation/screens/tree_mapping_history_map_screen.dart) — Historical Palm Tree Mapping Survey Map.

---

## 10. MBTiles Coexistence & Layer Manager UI

- **Layer Manager Sheet:** Added a dedicated **"Penyimpanan Cache Basemap"** card in [LayerManagerSheet](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/layer_manager_sheet.dart) displaying:
  - Total cached tile count.
  - Total persistent cache storage size (in KB / MB).
  - Clear Cache action (`Hapus Cache Basemap`) with a confirmation dialog.
- **Safety Boundary:** Clearing the basemap cache **only** truncates `tile_cache.db`. It never modifies or deletes imported or downloaded Offline MBTiles packages.

---

## 11. Files Changed

### New Files Created
1. [`lib/features/map/data/persistent_tile_cache_store.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/data/persistent_tile_cache_store.dart) — SQLite persistent tile database engine with LRU eviction and quota enforcement.
2. [`lib/features/map/presentation/widgets/fallback_tile_provider.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/fallback_tile_provider.dart) — Unified `TileProvider` and `FallbackTileImage` cascading across MBTiles, L1/L2 cache, HTTP fetch, and safe transparent fallback.
3. [`test/phase15_tile_cache_offline_fallback_test.dart`](file:///d:/Project_Apps/digi_mapper/test/phase15_tile_cache_offline_fallback_test.dart) — 23-test automated verification suite for Phase 15.

### Upgraded Files
1. [`lib/features/map/data/tile_cache_manager.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/data/tile_cache_manager.dart) — Upgraded two-level (L1 RAM + L2 Persistent SQLite) cache manager.
2. [`lib/features/map/domain/models/basemap_state.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/basemap_state.dart) — Added cache size in bytes, tile counts, and formatted size accessors.
3. [`lib/features/map/domain/providers/basemap_provider.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/providers/basemap_provider.dart) — Added cache initialization, `refreshCacheStats()`, and `clearTileCache()`.
4. [`lib/features/map/presentation/screens/map_screen.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/screens/map_screen.dart) — Integrated `FallbackTileProvider` on main canvas.
5. [`lib/features/map/presentation/widgets/layer_manager_sheet.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/layer_manager_sheet.dart) — Added Automatic Basemap Cache storage card and clear action.
6. [`lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart) — Integrated `FallbackTileProvider`.
7. [`lib/features/tree_mapping/presentation/screens/tree_mapping_session_screen.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/tree_mapping/presentation/screens/tree_mapping_session_screen.dart) — Integrated `FallbackTileProvider`.
8. [`lib/features/tree_mapping/presentation/screens/tree_mapping_history_map_screen.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/tree_mapping/presentation/screens/tree_mapping_history_map_screen.dart) — Integrated `FallbackTileProvider`.

---

## 12. Automated Test Results

### Phase 15 Test Suite (`test/phase15_tile_cache_offline_fallback_test.dart`)

```
01. Cache key source isolation ....................................... [PASS]
02. Cache insert stores valid tile in SQLite ......................... [PASS]
03. Cache read retrieves stored tile data ............................ [PASS]
04. Cache hit returns valid bytes from L1 RAM & L2 Disk .............. [PASS]
05. Cache miss returns null safely ................................... [PASS]
06. Persistent cache survives manager re-instantiation (App Restart) . [PASS]
07. LRU eviction removes oldest accessed tiles when quota exceeded ... [PASS]
08. Cache quota accurately sums total tile bytes ..................... [PASS]
09. Valid tile persistence accepts standard PNG and JPEG formats ..... [PASS]
10. Invalid tile rejection ignores empty data or corrupt fragments ... [PASS]
11. OSM online provider creates FallbackTileProvider and caches ...... [PASS]
12. OSM offline mode serves cached tile when available ............... [PASS]
13. OSM offline mode returns safe empty tile without HTTP request .... [PASS]
14. Strict Source Isolation between OSM and MapTiler Satellite ....... [PASS]
15. Online provider X (OpenTopoMap) operates with isolated namespace . [PASS]
16. Network restoration allows online requests to resume normally .... [PASS]
17. Clear cache removes online cached tiles and resets stats to 0 .... [PASS]
18. Clear cache does NOT delete or affect Offline MBTiles files ...... [PASS]
19. Project switching preserves global tile cache and isolated MBTiles [PASS]
20. Existing MBTiles operates cleanly through FallbackTileProvider ... [PASS]
21. Existing Offline Map Download and Registry persist alongside ..... [PASS]
22. GPS Tracking line coordinates remain independent of basemap ...... [PASS]
23. BasemapNotifier updates cache statistics on init and refresh ..... [PASS]

Result: 23 / 23 Tests Passed (100% PASS)
```

---

## 13. Regression & Static Analysis Results

- **Phase 13 (Offline Basemap MBTiles):** `15 / 15 Tests Passed (100% PASS)`
- **Phase 14 (Offline Map Download & Downloader):** `20 / 20 Tests Passed (100% PASS)`
- **Tree Mapping Mini-Map Suite:** `2 / 2 Tests Passed (100% PASS)`
- **`flutter analyze`:** `0 errors` (all codebase and tests compile cleanly).
- **`flutter build apk --debug`:** `√ Built build\app\outputs\flutter-apk\app-debug.apk` (`157.5s`, Exit Code 0).

---

## 14. Physical QA Checklist

> [!NOTE]
> Physical QA must be conducted on an actual physical Android device under real field conditions.

| Step | Scenario | Procedure | Expected Result | Verified |
| :--- | :--- | :--- | :--- | :--- |
| **01** | Online Normal Cache | Enable WiFi/Data. Open Map Canvas. Pan & zoom across a survey block. | Basemap renders normally. Tiles enter `tile_cache.db` passively. | [ ] |
| **02** | Offline Cache Verification | Turn on **Airplane Mode**. Return to Map Canvas in the same block. | Basemap renders from local persistent cache without internet. | [ ] |
| **03** | Uncached Offline Area | In Airplane Mode, pan map to an area never viewed before. | Map displays empty background; no freeze, no infinite HTTP loops. | [ ] |
| **04** | App Restart Offline | Force close DigiMapper while in Airplane Mode, then reopen app. | Previously cached area still renders immediately from SQLite. | [ ] |
| **05** | Offline GPS Tracking | In Airplane Mode, start GPS tracking and walk 20 meters. | GPS point and blue tracking line render smoothly over cached tiles. | [ ] |
| **06** | Offline GIS Overlays | In Airplane Mode, add Waypoints, Points, Lines, and Polygons. | All vector GIS overlays render and edit normally without network. | [ ] |
| **07** | MBTiles Coexistence | Open Layer Manager $\rightarrow$ Select imported Offline MBTiles. | MBTiles basemap renders. OSM cache is not cross-used. | [ ] |
| **08** | Network Restoration | Disable Airplane Mode. Pan to new unvisited area. | Online tiles load immediately and are saved to persistent cache. | [ ] |
| **09** | Layer Manager Stats | Open Layer Manager $\rightarrow$ Check "Penyimpanan Cache Basemap". | Shows active tile count and cache size (e.g. `245 KB (35 tile)`). | [ ] |
| **10** | Clear Cache Safety | Press "Hapus Cache" $\rightarrow$ Confirm deletion. | Cache resets to 0 B. Offline MBTiles packages remain intact. | [ ] |

---

## 15. Final Status

**IMPLEMENTATION COMPLETE — READY FOR PHYSICAL QA**
