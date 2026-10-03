# PHASE 27.7 — HISTORICAL BASEMAP ARCHITECTURE AUDIT

**Mode:** Read-Only Historical / Git Archaeology Audit  
**Scope:** Inception (Phase 1 / Earliest Baseline) $\rightarrow$ Phase 13 $\rightarrow$ Phase 14 $\rightarrow$ Phase 15 $\rightarrow$ Phase 26 $\rightarrow$ Phase 27.1–27.6  
**Date:** 2026-10-02 22:45 WIB  
**Repository:** `d:\Project_Apps\digi_mapper`  

---

## 1. Executive Summary

This historical architecture audit traces the complete evolution of basemap rendering, tile caching, network HTTP requests, and offline MBTiles handling in DigiMapper from the earliest initial codebase through the current Phase 27.6 state.

### Key Conclusions
1. **Earliest Working Baseline (Phases 1–12):** Originally used standard `flutter_map` `TileLayer` with `urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'` and `userAgentPackageName: 'com.example.geotrack'`. No custom HTTP client, no disk caching, and ephemeral in-memory MBTiles reader (`mapReaderProvider`).
2. **MBTiles Introduction (Phase 13):** Added `MBTilesReader` and `MBTilesTileProvider` with an in-memory 200-tile LRU cache (`TileCacheManager`). Online OSM remained on standard `flutter_map` `TileLayer`.
3. **Offline Map Download Introduction (Phase 14):** Introduced `MapDownloadService` and `MBTilesBuilder` for downloading bounding boxes of raster tiles to local MBTiles SQLite databases.
4. **Persistent Two-Level Tile Cache (Phase 15):** Introduced `PersistentTileCacheStore` (`tile_cache.db`), `FallbackTileProvider`, and `FallbackTileImage`. Added passive SQLite caching of online tiles and safe 1x1 transparent PNG fallback on offline/failure.
5. **Phase 27.1–27.6 Hardening:**
   - Phase 27.1: Hardened User-Agent and headers.
   - Phase 27.2: Discovered legacy poisoned 200-OK blocked tiles in `tile_cache.db` and added one-time startup cache sanitization.
   - Phase 27.3: Captured runtime HTTP traffic confirming `x-blocked: Access denied` from OSM Singapore Varnish POP.
   - Phase 27.4: Multi-layer rejection of deceptive 200-OK responses with `x-blocked` headers; fixed SQLite WAL initialization for MBTiles.
   - Phase 27.5: Added provider credential validation (preventing empty 0-tile packages) and explicit `ValueKey` on `TileLayer`.
   - Phase 27.6: Proved zero regression against Pre-Phase 27 baseline.

---

## 2. Chronological Basemap Timeline

```mermaid
timeline
    title DigiMapper Basemap Evolution
    section Prototype & Early GIS
      Phase 1-12 (Early 2026) : Standard flutter_map TileLayer
                             : Default NetworkTileProvider
                             : urlTemplate osm.org
                             : Ephemeral in-memory MBTiles
    section Offline-First Architecture
      Phase 13 (2026-09-30) : Persistent MBTiles Reader
                            : LayerManager Basemap Selector
                            : In-memory 200-tile LRU cache
      Phase 14 (2026-10-01) : Offline Map Download Engine
                            : MapDownloadService & MBTilesBuilder
                            : Bounding box tile calculation
      Phase 15 (2026-10-01) : Persistent SQLite tile_cache.db
                            : FallbackTileProvider introduced
                            : Multi-layer L1 RAM + L2 SQLite
                            : Transparent 1x1 fallback on miss
    section Hardening & Resilience
      Phase 27.1 (2026-10-02) : Canonical User-Agent & Cooldown
      Phase 27.2 (2026-10-02) : Legacy Poisoned Cache Sanitization
      Phase 27.3 (2026-10-02) : Runtime OSM Traffic Capture (x-blocked)
      Phase 27.4 (2026-10-02) : Multi-layer blocked tile rejection
                              : Android MBTiles WAL Fix
      Phase 27.5 (2026-10-02) : Provider API Key Validation
                              : Zero-Tile Empty Package Prevention
                              : TileLayer ValueKey Grid Rebuild
      Phase 27.6 (2026-10-02) : Pre-Phase 27 Regression Audit (No Regression)
```

---

## 3. Detailed Milestone Analysis

### Milestone A: Earliest Basemap Implementation (Phases 1–12)
- **Files:** `lib/features/map/presentation/screens/map_screen.dart`
- **TileLayer Configuration:**
  ```dart
  if (layerState.showBaseMap)
    Opacity(
      opacity: layerState.baseMapOpacity,
      child: reader != null
          ? TileLayer(tileProvider: MBTilesTileProvider(reader), maxZoom: 22)
          : TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.example.geotrack',
            ),
    ),
  ```
- **HTTP Mechanism:** FlutterMap default `NetworkTileProvider` using standard Dart `NetworkImage`.
- **Headers Sent:** `User-Agent: com.example.geotrack` (via `userAgentPackageName`).
- **Caching:** Only Flutter engine's built-in ephemeral image cache (cleared on app close).
- **Behavior on Offline / Error:** FlutterMap dropped failed tile frames, showing a blank background; console output logged uncaught `SocketException` / `HttpException`.

---

### Milestone B: Phase 13 — Offline MBTiles & Basemap Selection (2026-09-30)
- **Files Created/Modified:**
  - `lib/features/map/domain/models/basemap_state.dart`
  - `lib/features/map/domain/providers/basemap_provider.dart`
  - `lib/features/map/data/mbtiles_reader.dart`
  - `lib/features/map/presentation/widgets/mbtiles_tile_provider.dart`
  - `lib/features/map/presentation/widgets/layer_manager_sheet.dart`
- **Changes:**
  - MBTiles files stored in `<appDocumentsDir>/basemaps/<timestamp>_<file>.mbtiles`.
  - State persisted via `SharedPreferences` keys `basemap_source_type_<projectId>` and `basemap_mbtiles_path_<projectId>`.
  - Introduced `TileCacheManager` with a 200-tile in-memory `LinkedHashMap` exclusively for active MBTiles reading.
  - Layer Manager equipped with UI radio options: `🟢 Online (OSM)` vs `📁 Offline MBTiles`.

---

### Milestone C: Phase 14 — Offline Map Download Engine (2026-10-01)
- **Files Created/Modified:**
  - `lib/features/map/domain/services/map_download_service.dart`
  - `lib/features/map/data/mbtiles_builder.dart`
  - `lib/features/map/domain/models/tile_source_config.dart`
  - `lib/features/map/presentation/widgets/offline_map_download_dialog.dart`
- **Changes:**
  - Supported downloading bounding box tiles into standard `.mbtiles` SQLite files.
  - Introduced approved tile source definitions (MapTiler Satellite, OpenTopoMap, OSM).
  - Provided progress streaming, tile count estimation, and disk quota monitoring.

---

### Milestone D: Phase 15 — Automatic Persistent Basemap Cache (2026-10-01)
- **Files Created/Modified:**
  - `lib/features/map/data/persistent_tile_cache_store.dart`
  - `lib/features/map/data/tile_cache_manager.dart`
  - `lib/features/map/presentation/widgets/fallback_tile_provider.dart`
- **Changes:**
  - Replaced flutter_map's default `NetworkTileProvider` with `FallbackTileProvider`.
  - Created `tile_cache.db` (SQLite) with schema: `(source_id, z, x, y, tile_data BLOB, data_length, etag, last_modified, cache_control, created_at, last_accessed_at)`.
  - Introduced 4-tier lookup: `L1 RAM` $\rightarrow$ `L2 SQLite` $\rightarrow$ `HTTP GET` $\rightarrow$ `1x1 Transparent Fallback`.
  - Fail-fast cooldown of 3000ms on network failures to prevent socket exhaustion.
  - Offline mode completely isolates tile requests (zero HTTP sockets opened).

---

### Milestone E: Phase 27.1–27.5 — Hardening & Protection (2026-10-02)
- **Changes:**
  - **Phase 27.1:** Added `canonicalUserAgent` with project website and contact email; added explicit MIME `Accept` header; source-isolated failure cooldowns (15s for blocked, 10s for 429).
  - **Phase 27.2:** Discovered that Phase 15 stored deceptive HTTP 200 blocked images into `tile_cache.db`. Implemented `ensureInitialized()` with one-time migration sanitizing `tile_cache.db`.
  - **Phase 27.3:** Captured live network traffic confirming OSM Varnish edge node (`cache-sin-wsat-SIN`) returns `x-blocked: Access denied` to the developer's public IP address.
  - **Phase 27.4:** Multi-layer validation in `FallbackTileImage`: Layer 1 (`statusCode == 200`), Layer 2 (reject `x-blocked`/`x-error`), Layer 3 (`Content-Type: image/*`), Layer 4 (image magic bytes). Fixed Android SQLite `PRAGMA journal_mode = MEMORY` on MBTiles downloads.
  - **Phase 27.5:** Pre-flight credential validation in `TileSourceConfig` and `MapDownloadService` to fail-fast on unconfigured `{key}` templates; prevented registration of 0-tile packages; added explicit `ValueKey` to `TileLayer`.
  - **Phase 27.6:** Read-only regression audit proved current implementation does not cause or contribute to the upstream block.

---

## 4. Key Historical Comparisons Table

| Era / Milestone | Basemap Provider | HTTP Client | User-Agent | Disk Cache | Error / Block Fallback | MBTiles Engine |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Phases 1–12 (Earliest)** | `flutter_map` Default | Dart `NetworkImage` | `com.example.geotrack` | None (RAM only) | Silent tile drop (uncaught SocketException) | Ephemeral in-memory |
| **Phase 13** | Default + `MBTilesTileProvider` | Dart `NetworkImage` | `com.example.geotrack` | None for OSM (200 RAM for MBTiles) | Silent tile drop | Persistent file + SharedPreferences |
| **Phase 14** | Default + Download Service | Dart `HttpClient` | `DigiMapper/1.0 (Offline GIS)` | None for OSM | Download retry | `MBTilesBuilder` SQLite |
| **Phase 15** | `FallbackTileProvider` | Dart `HttpClient` | `DigiMapper/1.0 (Offline Mobile GIS; contact: ...)` | Two-Level: L1 RAM + L2 SQLite `tile_cache.db` | Transparent 1x1 PNG (cached 200 OK without block check) | Integrated reader + source isolation |
| **Pre-Phase 27 (`ee1056b`)** | `FallbackTileProvider` | Dart `HttpClient` | `DigiMapper/1.0 (Offline Mobile GIS)` | L1 RAM + L2 SQLite | Transparent 1x1 PNG on network exception | Full offline support |
| **Current (Phase 27.6)** | `FallbackTileProvider` | Dart `HttpClient` | `DigiMapper/1.0 (Offline Mobile GIS; +https://digimapper.app; contact: ...)` | L1 RAM + L2 SQLite (Sanitized) | 4-layer validation: rejects `x-blocked`, drains socket, 15s cooldown, safe 1x1 transparent fallback | Hardened builder, API key check, 0-tile abort, ValueKey grid rebuild |

---

## 5. Architectural Answers to Core Questions

### Q1: Was there ever a historical DigiMapper implementation that directly rendered genuine OSM raster tiles?
**YES.** During Phases 1–12, DigiMapper rendered genuine OpenStreetMap tiles via FlutterMap's default `NetworkTileProvider` whenever connected to a network with an unblocked IP address.

### Q2: Did any later implementation change request behavior in a way that could plausibly trigger an OSM block?
- **Standard Map Panning/Zooming:** No. Request behavior remained standard XYZ tile requests triggered by viewport bounding box changes.
- **Phase 14 Offline Map Download:** Bounding-box bulk tile downloads (`MapDownloadService`) directly download dozens or hundreds of tiles in sequence. The OpenStreetMap Foundation Tile Usage Policy explicitly states: *"Bulk downloading is strongly discouraged and will result in an IP block"*. If bulk downloads were executed against `tile.openstreetmap.org`, this may have triggered automated IP rate-limiting by OSM Operations.
- **Phase 15 Passive Cache:** Reduced overall network request volume by serving previously viewed tiles from `tile_cache.db`.

### Q3: Did persistent tile caching increase request volume or change headers?
**NO.** Persistent tile caching strictly **decreased** request volume by satisfying repeat tile requests from local SQLite storage.

### Q4: Did `FallbackTileProvider` change request semantics?
`FallbackTileProvider` formalized the User-Agent, added standard image MIME negotiation (`Accept: image/png,image/jpeg,image/webp,*/*`), and provided non-crashing 1x1 transparent fallbacks.

### Q5: Is the current OSM behavior caused by DigiMapper code or an external network/IP block?
**External network/IP block.** Direct HTTP requests from external command-line tools (`curl`), standard browsers, and the app from this development IP address all receive `x-blocked: Access denied` from OSM's Singapore Varnish CDN edge node (`cache-sin-wsat-SIN`).

### Q6: What is the recommended reference architecture for future online basemaps?
The current **Phase 27.5 / 27.6 architecture (`FallbackTileProvider` + `TileCacheManager` + `TileSourceConfig`)** is the correct, hardened reference architecture. For reliable production online basemaps:
- Configure a commercial or dedicated tile provider (e.g. MapTiler, Stadia Maps, Mapbox, or private XYZ/Vector tile server) with a valid API key.
- Avoid using `tile.openstreetmap.org` for production or bulk downloads, in strict compliance with the OSM Foundation Tile Usage Policy.

---

## 6. Final Verdict

```
FINAL VERDICT:
A. HISTORICAL BASELINE CONFIRMED
```

The entire architectural lineage of basemap handling from Phase 1 through Phase 27.6 has been fully identified, documented, and verified against Git history, source code, and historical implementation reports.
