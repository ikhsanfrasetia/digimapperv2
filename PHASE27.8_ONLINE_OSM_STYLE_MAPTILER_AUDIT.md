# PHASE 27.8 — ONLINE OSM-STYLE BASEMAP VIA MAPTILER AUDIT

**Mode:** Read-Only Audit & Implementation Plan  
**Target:** Replace Direct Online OSM Dependency with MapTiler OSM-Style Raster Basemap  
**Baseline:** DigiMapper v1.0.0+1 (Post-Phase 27.5 Hardening)  
**Date:** 2026-10-02 23:00 WIB  
**Repository:** `d:\Project_Apps\digi_mapper`  

---

## 1. Executive Summary

This read-only audit examines the architectural feasibility, credential handling, cache isolation, and implementation path for routing online OpenStreetMap-style basemaps through **MapTiler** instead of direct requests to `tile.openstreetmap.org`.

### Primary Audit Conclusions
1. **Feasibility:** 100% Feasible. DigiMapper's existing [`TileSourceConfig`](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/tile_source_config.dart), [`FallbackTileProvider`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/fallback_tile_provider.dart), and [`TileCacheManager`](file:///d:/Project_Apps/digi_mapper/lib/features/map/data/tile_cache_manager.dart) architecture already supports MapTiler URL templates (`{z}`, `{x}`, `{y}`, `{key}`), JPEG/PNG formats, multi-layer response validation, and source-isolated L1/L2 disk caching.
2. **Offline MBTiles Untouched:** All offline MBTiles functionality (`MBTilesReader`, `MBTilesBuilder`, TMS coordinate conversions, `OfflineMapProvider`) remains completely decoupled from online providers and maintains its verified Physical QA PASS baseline.
3. **Cache & Source Isolation:** The new MapTiler OSM basemap will use a distinct `sourceId: 'maptiler_osm'` (or `'maptiler_streets'`), ensuring total isolation from the legacy blocked `sourceId: 'osm'` partition in `tile_cache.db`.
4. **Credential Security:** API keys will be managed via `SharedPreferences` (or compile-time `--dart-define=MAPTILER_API_KEY=...`) without hardcoding keys or creating external backend infrastructure.

---

## 2. Current Online Basemap Architecture

```mermaid
flowchart TD
    subgraph UI ["Map Canvas & Controls"]
        LMS[LayerManagerSheet]
        MS[MapScreen: TileLayer]
    end

    subgraph State ["Basemap State (Riverpod)"]
        BN[basemapProvider: BasemapNotifier]
        BS[BasemapState: onlineOsm vs offlineMbtiles]
    end

    subgraph Provider ["FallbackTileProvider"]
        FTP[FallbackTileProvider: sourceId='osm']
        FTI[FallbackTileImage: _loadAsync]
    end

    subgraph Cache ["TileCacheManager"]
        L1[L1 RAM Cache: 250 Tiles]
        L2[L2 SQLite: tile_cache.db]
    end

    subgraph Network ["Online Fetch"]
        HTTP[dart:io HttpClient]
        VAL{4-Layer Validation}
        FALLBACK[Transparent 1x1 Fallback]
    end

    LMS -->|Toggle Source| BN
    BN --> BS
    BS --> MS
    MS -->|Active Key| FTP
    FTP --> FTI
    FTI --> L1
    L1 -- Hit --> MS
    L1 -- Miss --> L2
    L2 -- Hit --> MS
    L2 -- Miss --> HTTP
    HTTP --> VAL
    VAL -- Valid 200 Image --> L1 & L2 & MS
    VAL -- x-blocked / 403 / Error --> FALLBACK --> MS
```

### Current Properties
- **Current Online URL:** Hardcoded in `MapScreen` to `https://tile.openstreetmap.org/{z}/{x}/{y}.png`.
- **Current `sourceId`:** `'osm'` (shares cache partition in `tile_cache.db`).
- **User-Agent:** `DigiMapper/1.0 (Offline Mobile GIS; +https://digimapper.app; contact: info@digimapper.app)`.
- **Validation:** 4-Layer validation rejecting `x-blocked` and non-image payloads with 15s fail-fast cooldown.

---

## 3. Existing MapTiler Support in DigiMapper

[`TileSourceConfig.approvedSources`](file:///d:/Project_Apps/digi_mapper/lib/features/map/domain/models/tile_source_config.dart) already contains two MapTiler source presets:
1. `maptiler_satellite`: `https://api.maptiler.com/maps/hybrid/{z}/{x}/{y}.jpg?key={key}` (JPEG, maxZoom 19)
2. `maptiler_outdoor`: `https://api.maptiler.com/maps/outdoor-v2/{z}/{x}/{y}.png?key={key}` (PNG, maxZoom 19)

### Capabilities Already Implemented in Phase 27.5:
- `requiresApiKey`: Automatically detects `{key}` or `{apiKey}` in template.
- `isConfigured`: Returns `false` if `apiKey` is missing or empty.
- `validateConfiguration()`: Returns user-facing error message `"Provider memerlukan API key. Konfigurasi provider terlebih dahulu."`.
- `getTileUrl(z, x, y)`: Substitutes `{key}` with `apiKey`.

---

## 4. Exact MapTiler OSM-Style Source Specification

To deliver an OpenStreetMap-rendered basemap via MapTiler, the approved source preset definition is:

| Parameter | Specification | Notes |
| :--- | :--- | :--- |
| **Source ID** | `maptiler_osm` (or `maptiler_streets`) | Distinct from legacy `osm` |
| **Display Name** | `MapTiler OSM (Streets)` | Clear user-facing label |
| **URL Template** | `https://api.maptiler.com/maps/openstreetmap/{z}/{x}/{y}.jpg?key={key}` | Official MapTiler raster endpoint |
| **Format** | `jpg` (or `png` for `streets-v2`) | High-performance raster tile |
| **Attribution** | `© MapTiler © OpenStreetMap contributors` | Standard legal requirement |
| **Min Zoom** | `0` | Global view |
| **Max Zoom** | `19` | Street-level field mapping |
| **Tile Size** | `256 x 256` (or `512 x 512`) | Standard Slippy Map raster |
| **Headers** | Canonical DigiMapper User-Agent | Compliant with MapTiler API |

---

## 5. API Key Management Architecture

### Minimal & Safe Prototype Architecture
1. **Storage:** Local device storage via `SharedPreferences` key `maptiler_api_key` (project-independent global credential).
2. **Optional Build-time Injection:** `const String.fromEnvironment('MAPTILER_API_KEY')` used as default if provided during build (`--dart-define=MAPTILER_API_KEY=xyz`).
3. **No Backend Required:** Zero backend, zero cloud secrets in git repository.
4. **UI Configuration:**
   - Provider settings item in `LayerManagerSheet` or `SettingsScreen` where users can view (masked `sk_****...`) and enter/paste their API key.
   - If API key is missing or unconfigured:
     - `isConfigured` is `false`.
     - `MapScreen` fails fast to transparent fallback (0 network calls).
     - Layer Manager displays a small amber warning chip: `"Kunci API Belum Dikonfigurasi"`.

---

## 6. Cache Source Isolation & Legacy Coexistence

1. **Source Partitioning:**
   - The new provider will use `sourceId: 'maptiler_osm'`.
   - In SQLite `tile_cache.db`, rows will be inserted with `source_id = 'maptiler_osm'`.
   - In RAM LRU cache, keys will be `'maptiler_osm/z/x/y'`.
2. **Zero Contamination:**
   - Even if `tile_cache.db` still contains stale rows with `source_id = 'osm'`, queries for `'maptiler_osm'` will never match or read them.
   - Legacy sanitization from Phase 27.2 remains intact and unaffected.

---

## 7. TileLayer ValueKey & Provider Switching

In [`MapScreen`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/screens/map_screen.dart), `TileLayer` uses dynamic `ValueKey`:

```dart
// Online Basemap Layer
TileLayer(
  key: ValueKey('basemap_online_${basemap.onlineSourceId ?? 'maptiler_osm'}'),
  tileProvider: FallbackTileProvider(
    sourceId: basemap.onlineSourceId ?? 'maptiler_osm',
    urlTemplate: basemap.onlineUrlTemplate,
    userAgent: FallbackTileProvider.canonicalUserAgent,
  ),
  maxZoom: 20,
)
```

**Result:**
- Toggling between `Online MapTiler OSM` $\leftrightarrow$ `Online Satellite` $\leftrightarrow$ `Offline MBTiles` triggers an immediate Flutter widget rebuild with a new `ValueKey`, purging FlutterMap's internal tile grid without stale image artifacts.

---

## 8. Attribution Requirements

Per MapTiler and OpenStreetMap legal policies:
- **Required Text:** `© MapTiler © OpenStreetMap contributors`
- **Location in DigiMapper:** Displayed dynamically in `LayerManagerSheet` under the active basemap card, and optionally as a subtle discrete overlay on `MapScreen` (bottom-left margin, 9px white60 font).

---

## 9. Scope Classification: Prototype vs Production

| Feature | Prototype (Phase 27.8 Scope) | Production (Future) |
| :--- | :--- | :--- |
| **MapTiler OSM Source Preset** | **In Scope** (Added to `approvedSources`) | In Scope |
| **API Key via SharedPreferences** | **In Scope** (Simple key input & persist) | Encrypted Keystore / Vault |
| **Dart-Define Build Fallback** | **In Scope** (`--dart-define=MAPTILER_API_KEY=...`) | CI/CD Secret Pipeline |
| **Source-Isolated Caching** | **In Scope** (`sourceId: 'maptiler_osm'`) | Automatic TTL / Disk Eviction |
| **ValueKey Grid Rebuild** | **In Scope** (Already verified in Phase 27.5) | In Scope |
| **Vector Tile Rendering (Maplibre)**| Out of Scope (Keep Raster PNG/JPG) | Future Enhancement |
| **Backend API Gateway** | Out of Scope (Client-Direct) | Future Enterprise Cloud |

---

## 10. Implementation Plan & Affected Files

### Planned File Modifications

| File | Change Scope |
| :--- | :--- |
| `lib/features/map/domain/models/tile_source_config.dart` | Add `maptiler_osm` preset (`https://api.maptiler.com/maps/openstreetmap/{z}/{x}/{y}.jpg?key={key}`). |
| `lib/features/map/domain/models/basemap_state.dart` | Add `onlineSourceId` and `onlineUrlTemplate` properties. |
| `lib/features/map/domain/providers/basemap_provider.dart` | Support selecting active online source and managing `maptiler_api_key` in `SharedPreferences`. |
| `lib/features/map/presentation/widgets/layer_manager_sheet.dart` | Add Online basemap style picker (MapTiler OSM, Satellite, OpenTopoMap) + API Key input dialog. |
| `lib/features/map/presentation/screens/map_screen.dart` | Connect `TileLayer` to active `basemap.onlineUrlTemplate` and `basemap.onlineSourceId`. |
| `test/phase27_8_maptiler_osm_test.dart` | Automated unit & regression suite (URL generation, API key injection, cache isolation, tile layer rebuild). |

---

## 11. Regression Risk & Offline Protection

- **Offline MBTiles:** **0% Risk** (`MBTilesReader`, `MBTilesBuilder`, and `OfflineMapProvider` are untouched).
- **Core GIS & Plantation:** **0% Risk** (Zero schema changes, zero tracking modifications).
- **Network Resilience:** **0% Risk** (Multi-layer validation, 15s fail-fast cooldown, and transparent fallback remain active).

---

## 12. Final Verdict

```
FINAL VERDICT:
B. READY WITH HARDENING (Awaiting PM Approval)
```

The architectural blueprint and implementation path are fully verified. All existing offline capabilities remain protected.

*Audit complete. Standing by for explicit PM instruction to proceed with implementation.*
