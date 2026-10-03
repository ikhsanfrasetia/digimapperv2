# PHASE 27.4 — BASEMAP PROVIDER RESILIENCE & BLOCKED TILE PROTECTION
## Implementation Report

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** 27.4 — Basemap Provider Resilience & Blocked Tile Protection  
**Status:** ✅ IMPLEMENTATION COMPLETE — AUTOMATED VERIFICATION PASS  
**Date:** 2026-10-02  
**Baseline:** DigiMapper v1.0.0+1 (Frozen baseline preserved)  

---

## 1. EXECUTIVE SUMMARY

In Phase 27.3, live network diagnostics proved that upstream OpenStreetMap Varnish CDN servers return **`HTTP 200 OK`** with an **`x-blocked: Access denied`** header and a 6,987-byte PNG image when an IP-level block is enforced. Because previous client code only validated `statusCode == 200` and PNG magic bytes, it accepted and cached this block graphic as valid map imagery.

In Phase 27.4, we implemented a 4-layer validation gate in `FallbackTileImage._loadAsync` and fixed the physical QA UI overflow finding in "MENU PETA & ALAT".

---

## 2. FILES MODIFIED

| File | Changes Made |
|---|---|
| [`lib/features/map/presentation/widgets/fallback_tile_provider.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/fallback_tile_provider.dart) | Implemented 4-layer network tile validation (`statusCode == 200`, `x-blocked`/`x-error` header rejection, `image/*` `Content-Type` validation, payload >= 32B & magic byte check) with fail-fast cooldown and stream draining. |
| [`lib/features/map/presentation/screens/map_screen.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/screens/map_screen.dart) | Wrapped "MENU PETA & ALAT" modal bottom sheet in `SingleChildScrollView` with `isScrollControlled: true` and `ConstrainedBox(maxHeight: 0.85 * height)`, eliminating the 120px overflow on smaller viewports. |
| [`test/phase27_2_legacy_cache_sanitization_test.dart`](file:///d:/Project_Apps/digi_mapper/test/phase27_2_legacy_cache_sanitization_test.dart) | Cleaned unused/unnecessary imports for `flutter analyze` compliance. |
| [`test/phase27_4_basemap_resilience_test.dart`](file:///d:/Project_Apps/digi_mapper/test/phase27_4_basemap_resilience_test.dart) | Added 13 automated tests covering header block rejection, non-image Content-Type rejection, valid PNG/JPEG/WebP ingestion, payload validation, cache protection, MBTiles isolation, and bottom-sheet overflow prevention. |

---

## 3. MULTI-LAYER VALIDATION FLOW

```
HTTP Response Received
  │
  ├── Layer 1: statusCode == 200?
  │     ├── NO  → Drain stream, engage cooldown, return transparent 1x1 (NO CACHE)
  │     └── YES → Proceed to Layer 2
  │
  ├── Layer 2: x-blocked == null && x-error == null?
  │     ├── NO  → Drain stream, engage 15s cooldown, return transparent 1x1 (NO CACHE)
  │     └── YES → Proceed to Layer 3
  │
  ├── Layer 3: Content-Type starts with "image/"?
  │     ├── NO  → Drain stream, engage 3s cooldown, return transparent 1x1 (NO CACHE)
  │     └── YES → Read response payload chunks
  │
  └── Layer 4: Payload length >= 32 && valid image magic bytes (PNG/JPEG/WebP/GIF)?
        ├── NO  → Engage 3s cooldown, return transparent 1x1 (NO CACHE)
        └── YES → ALL PASS:
                   • Reset failure cooldown
                   • Persist asynchronously to L1 RAM + L2 SQLite (TileCacheManager.putAsync)
                   • Decode and render valid map tile
```

---

## 4. BLOCKED TILE & CACHE PROTECTION MATRIX

| Scenario | HTTP Status | Response Header | Content-Type | Payload | Validation Result | L1 / L2 Cached? | Rendered Output |
|---|---|---|---|---|---|---|---|
| **OSM Blocked Tile** | `200 OK` | `x-blocked: Access denied` | `image/png` | 6,987 B PNG | ❌ **REJECTED** (Layer 2) | **NO** | Transparent 1x1 tile |
| **Quota Error** | `200 OK` | `x-error: Quota exceeded` | `image/png` | 1,024 B PNG | ❌ **REJECTED** (Layer 2) | **NO** | Transparent 1x1 tile |
| **Captive Portal** | `200 OK` | *(None)* | `text/html` | 2,048 B HTML | ❌ **REJECTED** (Layer 3) | **NO** | Transparent 1x1 tile |
| **JSON Error** | `200 OK` | *(None)* | `application/json` | 128 B JSON | ❌ **REJECTED** (Layer 3) | **NO** | Transparent 1x1 tile |
| **Truncated Data** | `200 OK` | *(None)* | `image/png` | 6 B bytes | ❌ **REJECTED** (Layer 4) | **NO** | Transparent 1x1 tile |
| **Access Forbidden**| `403 Forbidden` | *(Any)* | *(Any)* | *(Any)* | ❌ **REJECTED** (Layer 1) | **NO** | Transparent 1x1 tile |
| **Valid Tile (PNG)**| `200 OK` | *(Clean)* | `image/png` | Valid PNG | ✅ **ACCEPTED** | **YES** | Valid map tile |
| **Valid Tile (JPG)**| `200 OK` | *(Clean)* | `image/jpeg` | Valid JPEG | ✅ **ACCEPTED** | **YES** | Valid map tile |
| **Valid Tile (WebP)**| `200 OK` | *(Clean)* | `image/webp` | Valid WebP | ✅ **ACCEPTED** | **YES** | Valid map tile |

---

## 5. UI OVERFLOW REMEDIATION

- **Widget:** "MENU PETA & ALAT" modal bottom sheet (`MapScreen` top bar menu button).
- **Issue:** Fixed-height `Column` containing 6 `ListTile` items caused `BOTTOM OVERFLOWED BY 120 PIXELS` on physical screens.
- **Fix:** Added `isScrollControlled: true` to `showModalBottomSheet`, wrapped content in `ConstrainedBox(maxHeight: 0.85 * height)` and `SingleChildScrollView`.
- **Automated Verification:** Verified in widget test with a constrained 360x400 viewport — zero overflow exceptions.

---

## 6. AUTOMATED VERIFICATION RESULTS

### A. Targeted Phase 27 Test Suite
```
flutter test test/phase27_1_tile_hardening_test.dart test/phase27_2_legacy_cache_sanitization_test.dart test/phase27_4_basemap_resilience_test.dart
```
- **Phase 27.1 Tests:** 11/11 PASSED
- **Phase 27.2 Tests:** 10/10 PASSED
- **Phase 27.4 Tests:** 13/13 PASSED
- **Total:** **34/34 PASSED (100%)**

### B. Static Analysis
```
flutter analyze
No issues found! (ran in 2.9s)
```

### C. Debug APK Build
```
flutter build apk --debug
Running Gradle task 'assembleDebug'... 31.0s
√ Built build\app\outputs\flutter-apk\app-debug.apk
```

---

## 7. PHYSICAL QA READINESS & GATE STATUS

- **Offline MBTiles:** Verified fully functional and 100% source-isolated.
- **Poisoned Cache Elimination:** Header-level block protection guarantees deceptive 200 OK responses will never enter L1/L2 cache.
- **Phase 27 Physical QA Status:** **STOPPED — Awaiting PM Physical Validation on Device**.

---
*Report generated automatically. All changes strictly adhere to the frozen baseline and audited specifications.*
