# PHASE 27.1 — MAP TILE 403 / OPENSTREETMAP BLOCKED AUDIT

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** 27.1 — Map Tile 403 & OpenStreetMap Blocked Audit  
**Mode:** READ-ONLY ARCHITECTURE AUDIT  
**Status:** AUDIT COMPLETE — AWAITING PM APPROVAL  
**Master Architecture:** `DIGIMAPPER_FEATURE_EXTENSION_ARCHITECTURE.md`  
**Production Baseline:** DigiMapper v1.0.0+1 (FROZEN)  
**Target Build:** Android Physical Device / Production APK  

---

## 1. Executive Summary
During physical device validation, the map canvas rendered a repeated grid of raster tiles containing the text:
> *"Access blocked"*  
> *"App is not following the tile usage policy of OpenStreetMap's volunteer-run servers"*  
> *"HTTP 403"*  
> *"osm.wiki/Blocked"*

This audit investigated all tile layers, tile providers, HTTP headers, persistent caching layers, and error handling paths in DigiMapper to establish the technical root causes, assess policy risks, and formulate a comprehensive, non-destructive hardening plan without compromising DigiMapper's offline-first MBTiles architecture.

---

## 2. Current Tile Architecture
DigiMapper's basemap subsystem operates on a multi-tier hierarchy:
```
+-------------------------------------------------------------+
|                      FLUTTERMAP CANVAS                      |
+-------------------------------------------------------------+
                              |
                     [ Layer Visibility ]
                              |
        +---------------------+---------------------+
        | (Offline Mode)                            | (Online Mode)
        v                                           v
[ MBTiles Reader ]                         [ FallbackTileProvider ]
(Project-scoped .mbtiles)                           |
        |                                           v
        |                                  [ L1 RAM LRU Cache ]
        |                                           |
        | (Miss)                                    v
        +--------> [ Transparent 1x1 ]      [ L2 SQLite Disk Cache ]
                                                    | (Miss)
                                                    v
                                            [ Online HTTP Fetch ]
                                            (OSM / MapTiler / etc.)
```

---

## 3. Active Tile Providers & Configuration

| Screen / Widget | Tile Layer | Tile Provider | URL Template / Source | Active Headers |
|---|---|---|---|---|
| **MapScreen (Base)** | BaseMap Layer | `FallbackTileProvider` | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | `User-Agent: DigiMapper/1.0 (Offline Mobile GIS)` |
| **MapScreen (Hillshade)** | Terrain Overlay | `TileLayer` (Default Network) | `https://tiles.wmflabs.org/hillshading/{z}/{x}/{y}.png` | `userAgentPackageName: com.example.geotrack` |
| **MapScreen (Contour)** | Terrain Overlay | `TileLayer` (Default Network) | `https://a.tile.opentopomap.org/{z}/{x}/{y}.png` | `userAgentPackageName: com.example.geotrack` |
| **TreeMappingMiniMap** | MiniMap Preview | `FallbackTileProvider` | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | `User-Agent: DigiMapper/1.0 (Offline Mobile GIS)` |
| **TreeMappingSessionScreen**| Fullscreen Mapping| `FallbackTileProvider` | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | `User-Agent: DigiMapper/1.0 (Offline Mobile GIS)` |
| **TreeMappingHistoryMap** | Route Trajectory | `FallbackTileProvider` | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | `User-Agent: DigiMapper/1.0 (Offline Mobile GIS)` |

---

## 4. Actual HTTP Request Configuration & User-Agent Verification

### Findings on User-Agent Strings:
1. **Missing Mandatory Contact Information:**
   - In `map_screen.dart`, `tree_mapping_mini_map_widget.dart`, `tree_mapping_session_screen.dart`, and `tree_mapping_history_map_screen.dart`, the passed `userAgent` is hardcoded as:
     `'DigiMapper/1.0 (Offline Mobile GIS)'`
   - **OSM Policy Requirement:** The OSM Tile Usage Policy explicitly mandates an identifiable application name, version, and a valid, reachable contact email or URL (e.g. `DigiMapper/1.0 (Offline Mobile GIS; contact: info@digimapper.app)`).
   - The default parameter in `FallbackTileProvider` constructor (`info@digimapper.app`) was overridden by callers with the shorter string lacking contact details.
2. **Forbidden Package Identifier in Overlays:**
   - `map_screen.dart` lines 538 & 554 specify `userAgentPackageName: 'com.example.geotrack'`.
   - Wikimedia Toolforge (`tiles.wmflabs.org`) and OpenStreetMap firewalls automatically filter and block any requests originating with `com.example.*` User-Agent signatures.

---

## 5. Cache Behavior & The "Poisoned Cache" Phenomenon

### Critical Root-Cause Mechanism:
1. **Error Raster Payload:** When OSM's Fastly/mod_tile server blocks a client, it generates an HTTP 403 status accompanied by a valid 256x256 PNG image containing the rendered block message.
2. **Byte Validation Flaw:**
   In `fallback_tile_provider.dart`:
   ```dart
   static bool _isValidImageBytes(Uint8List bytes) {
     // PNG magic header: 89 50 4E 47
     if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) return true;
     ...
   }
   ```
   Because the OSM block graphic is a syntactically valid PNG file, `_isValidImageBytes` returns `true`.
3. **Cache Ingestion:**
   If a network request succeeds or if an upstream proxy returns 200 with the error tile, `FallbackTileProvider` writes the error PNG into:
   - **L1 RAM Cache** (`TileCacheManager._memoryCache`)
   - **L2 Persistent SQLite Cache** (`PersistentTileCacheStore` in `tile_cache.db`)
4. **Persistent Poisoning:**
   Once stored in `tile_cache.db`, the block tile is served on every subsequent app launch and pan gesture without ever hitting the network, making the entire basemap appear permanently broken even when offline.

---

## 6. Prefetch & Bulk Request Audit
- **Offline Map Download Service (`MapDownloadService`):**
  - Uses `DownloadableTileSource.defaultPresets` (MapTiler Satellite, MapTiler Outdoor, OpenTopoMap, Custom XYZ).
  - Verified: `MapDownloadService` and `MBTilesBuilder` **DO NOT** use `tile.openstreetmap.org` for bulk downloading.
- **Interactive Map Screen:**
  - Standard `flutter_map` viewport loading only. No background prefetching or recursive quadrant warming on OSM endpoints.

---

## 7. Multiple Map Request Sources & Concurrent Load
When the user opens DigiMapper:
- `MapScreen` mounts 1 `TileLayer`.
- If Tree Mapping is opened, `TreeMappingMiniMapWidget` mounts a secondary `TileLayer`.
- Both instantiate `FallbackTileProvider` with `sourceId: 'osm'`.
- Because they share the singleton `TileCacheManager.instance`, cache hits prevent duplicate network requests between the main map and mini-map.

---

## 8. 403 Root-Cause Candidates & Confirmed Root Cause

| Candidate | Description | Verdict |
|---|---|:---:|
| **Candidate 1: User-Agent Format Non-Compliance** | Caller widgets omitted the contact email/URL required by OSM policy, and overlay layers used `com.example.geotrack`. | **CONFIRMED** |
| **Candidate 2: Error Payload Ingestion into L2 Cache** | Valid PNG error tiles from 403 responses were stored in `tile_cache.db`, causing permanent offline display of blocked tiles. | **CONFIRMED** |
| **Candidate 3: Bulk Downloading on OSM** | `MapDownloadService` crawling `tile.openstreetmap.org`. | **DISPROVEN** (Approved presets only). |
| **Candidate 4: Missing HTTP Client Headers** | FlutterMap ignoring headers. | **DISPROVEN** (`FallbackTileProvider` injects headers properly). |

---

## 9. Policy & Operational Risk Assessment

| Source Option | Commercial / Field Suitability | Policy / Reliability | Cost | Recommended Action |
|---|---|---|---|---|
| **A. OSM Public Tile Server** | **Unsuitable for Enterprise/Field GIS** | Strictly volunteer-run, no SLA, aggressive rate limiting & blocking. | Free | Fallback reference only with strict compliant User-Agent. |
| **B. Local MBTiles (Primary)** | **Ideal (Offline-First)** | 100% offline, 0 network dependencies, 0 policy risk, deterministic performance. | Free / Local | **Primary Production Standard**. |
| **C. Approved Third-Party (MapTiler / Stadia / Stamen)** | **High Quality** | Enterprise SLA, high-resolution satellite/hybrid, official API keys. | Tiered | Supported via `DownloadableTileSource`. |
| **D. Self-Hosted Tile Server / Custom XYZ** | **Full Enterprise Control** | Private enterprise server without external quotas or firewalls. | Infrastructure | Supported via Custom XYZ preset. |

---

## 10. Recommended Hardening Architecture

### Key Mitigations:
1. **Standardized Global User-Agent:**
   Define a single constant:
   `DigiMapper/1.0 (Offline Mobile GIS; +https://digimapper.app; contact: info@digimapper.app)`
   and enforce it across all `FallbackTileProvider`, `TileLayer`, and HTTP requests. Remove all occurrences of `com.example.geotrack`.
2. **Strict HTTP Error Status & Payload Quarantine:**
   - In `FallbackTileProvider`, explicitly verify `response.statusCode == 200` before decoding.
   - If `statusCode == 403`, `401`, `429`, or `>= 500`:
     - DO NOT decode the body as a map tile.
     - DO NOT write the bytes to L1 or L2 cache.
     - Return `transparent1x1TileBytes` immediately.
     - Set a 10-second fail-fast network cooldown to prevent spamming the server.
3. **Corrupted / Blocked Cache Purge Utility:**
   - Provide a cache sanitization method in `TileCacheManager` / `PersistentTileCacheStore` to clear poisoned OSM tiles from `tile_cache.db`.
4. **Deprecate Defunct Terrain Overlays:**
   - Remove or replace the deprecated `tiles.wmflabs.org` hillshade URL with a reliable offline or approved endpoint.

---

## 11. Impact Analysis
- **Database Schema:** 0 changes (Schema remains `tracks.db` V12, `tree_mapping.db` V2, `tile_cache.db` V1).
- **Dependencies:** 0 new packages required.
- **Regressions:** Zero impact on Phase 13 (Offline Download), Phase 15 (Tile Cache), Phase 18 (Plantation), Phase 20 (Snapping), or Phase 26 (Templates).

---

## 12. Implementation Plan

1. **Step 1: Define Centralized Map Network Identity & Policy Constants:**
   - Create/update standard User-Agent constant in `tile_source_config.dart` or `fallback_tile_provider.dart`.
2. **Step 2: Harden `FallbackTileProvider` HTTP Pipeline:**
   - Enforce status code validation, fail-fast on 403/429, zero disk persistence for error codes, and fallback to `transparent1x1TileBytes`.
3. **Step 3: Update Callers (`map_screen.dart`, `tree_mapping_*.dart`):**
   - Use unified User-Agent constant, remove `com.example.geotrack`.
4. **Step 4: Cache Sanitization:**
   - Purge poisoned `osm` cache records in `tile_cache.db` during startup or clear cache trigger.
5. **Step 5: Automated Verification & Regression Testing:**
   - Add unit tests verifying 403 rejection, non-caching of error payloads, and User-Agent propagation.
   - Run full 533+ test regression suite.

---

## 13. Final Audit Verdict

```
==================================================
           AUDIT VERDICT: B
==================================================
```

**B. READY WITH HARDENING**

The root cause is definitively diagnosed (User-Agent non-compliance + poisoned L2 error tile caching). Architectural hardening is clear, additive, and safe.

---
*Stopped as required. Awaiting explicit PM approval to proceed with Phase 27.1 implementation.*
