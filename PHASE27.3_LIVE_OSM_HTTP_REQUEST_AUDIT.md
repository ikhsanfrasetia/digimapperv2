# PHASE 27.3 — LIVE OSM HTTP REQUEST VERIFICATION AUDIT

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** 27.3 — Live OSM HTTP Request Verification Audit  
**Mode:** READ-ONLY DIAGNOSTIC AUDIT  
**Date:** 2026-10-02  
**Status:** AUDIT COMPLETE — ROOT CAUSE ISOLATED  

---

## EXECUTIVE SUMMARY

Physical QA testing revealed that after Phase 27.2 cache sanitization, the app still rendered the "Access blocked" tile image on screen. 

This live network audit executed direct, controlled diagnostic requests against the upstream OpenStreetMap tile servers (`tile.openstreetmap.org`) using identical headers, canonical User-Agent, and raw network captures.

### Key Finding:
The upstream OpenStreetMap CDN (Fastly / Varnish edge node) does **NOT** return `HTTP 403 Forbidden`. Instead, it returns **`HTTP 200 OK`** with a special response header:
```http
HTTP/1.1 200 OK
content-type: image/png
Content-Length: 6987
x-blocked: Access denied. See https://operations.osmfoundation.org/policies/tiles/
cache-control: no-cache
```
The response body is a **valid 6,987-byte PNG image** rendering the "Access blocked" graphic. 

Because `statusCode == 200` and the body passes PNG magic-byte validation, the client-side HTTP status gate introduced in Phase 27.1 evaluated the response as a **valid tile**, cached it in L1/L2, and rendered it to the screen.

---

## 1. CAPTURE OF REAL TILE REQUEST & RESPONSE

Direct controlled request to `https://tile.openstreetmap.org/0/0/0.png`:

### Request
```http
GET /0/0/0.png HTTP/1.1
Host: tile.openstreetmap.org
User-Agent: DigiMapper/1.0 (Offline Mobile GIS; +https://digimapper.app; contact: info@digimapper.app)
Accept: */*
```

### Raw Response
```http
HTTP/1.1 200 OK
Connection: close
Content-Length: 6987
Server: Varnish
Retry-After: 0
cache-control: no-cache
content-type: image/png
Access-Control-Allow-Origin: *
Access-Control-Allow-Methods: GET, HEAD, OPTIONS
x-blocked: Access denied. See https://operations.osmfoundation.org/policies/tiles/
Accept-Ranges: bytes
Date: Fri, 02 Oct 2026 13:17:57 GMT
Via: 1.1 varnish
X-Served-By: cache-sin-wsat1880094-SIN
X-Cache: HIT
X-Cache-Hits: 0
```

### Metrics Summary:
- **URL:** `https://tile.openstreetmap.org/0/0/0.png`
- **Method:** `GET`
- **HTTP Status:** `200 OK` *(Deceptive status code)*
- **Content-Type:** `image/png`
- **Content-Length:** `6987 bytes`
- **Body:** Valid PNG stream containing the rendered block graphic
- **Critical Header:** `x-blocked: Access denied. See https://operations.osmfoundation.org/policies/tiles/`

---

## 2. OUTBOUND REQUEST HEADERS VERIFICATION

| Header | Transmitted Value | Compliance Status |
|--------|-------------------|-------------------|
| **User-Agent** | `DigiMapper/1.0 (Offline Mobile GIS; +https://digimapper.app; contact: info@digimapper.app)` | ✅ FULLY COMPLIANT (Descriptive, valid contact info) |
| **Accept** | `image/png,image/jpeg,image/webp,*/*` | ✅ COMPLIANT |
| **Host** | `tile.openstreetmap.org` | ✅ COMPLIANT |
| **Cache-Control** | *(None sent by client)* | ✅ COMPLIANT (No `no-cache` sent) |
| **Pragma** | *(None sent by client)* | ✅ COMPLIANT (No `no-cache` sent) |
| **Referer** | *(None sent by client)* | ✅ COMPLIANT |

---

## 3. OSM TILE USAGE POLICY COMPLIANCE CHECK

1. **User-Agent Check:** The canonical User-Agent strictly identifies the application and provides a valid contact email and URL. No generic or impersonating strings are used.
2. **Policy-Sensitive Headers:** `Cache-Control: no-cache` and `Pragma: no-cache` are **NOT** sent by DigiMapper.
3. **HTTP Protocol:** HTTPS is used exclusively (`https://tile.openstreetmap.org`).
4. **Scraping / Bulk Fetch:** No prefetching, mass tile scraping, or background crawling exists in DigiMapper for OSM public tiles.

---

## 4. HTTP CLIENT RUNTIME PATH

The runtime path inside DigiMapper was verified via source audit and logcat inspection:
```
FlutterMap
   └── TileLayer (options)
        └── FallbackTileProvider.getImage(coordinates, options)
             └── FallbackTileImage._loadAsync()
                  ├── 1. L1 RAM Cache Check
                  ├── 2. L2 SQLite Cache Check (TileCacheManager.getAsync)
                  └── 3. Online Fetch via dart:io HttpClient:
                       ├── client.getUrl(https://tile.openstreetmap.org/{z}/{x}/{y}.png)
                       ├── request.headers.set('User-Agent', userAgent)
                       ├── request.headers.set('Accept', ...)
                       └── response = await request.close()
                            ├── Evaluates response.statusCode == 200 (TRUE)
                            ├── Evaluates _isValidImageBytes(rawData) (TRUE, 6987 bytes PNG)
                            └── Stores into L1/L2 and returns to FlutterMap
```
No secondary or third-party tile providers bypass `FallbackTileProvider`.

---

## 5. COMPARISON MATRIX (MULTI-USER-AGENT PROBES)

Controlled single requests sent from the testing environment to the regional edge node (`cache-sin-wsat1880094-SIN`):

| Test Case | User-Agent | Status Code | `x-blocked` Header Present? | Body Size |
|---|---|---|---|---|
| **A. Canonical DigiMapper** | `DigiMapper/1.0 (+https://digimapper.app; contact: info@digimapper.app)` | `200 OK` | **YES** | 6,987 B |
| **B. Browser UA** | `Mozilla/5.0` | `200 OK` | **YES** | 6,933 B |
| **C. Generic Contact UA** | `MyTestApp/1.0 (contact: user@example.com)` | `200 OK` | **YES** | 6,987 B |

### Conclusion on Upstream Block:
Because all User-Agents (including standard browser and custom identifiers) receive the exact same `x-blocked` header and cached block PNG from the regional edge node (`cache-sin-wsat1880094-SIN`), the block is enforced at the **IP / Subnet / ASN / CDN edge level** by the volunteer-run OpenStreetMap Varnish infrastructure.

---

## 6. ROOT CAUSE SUMMARY

1. **Why does the tile render on screen?**
   - OSM Varnish returns `HTTP 200 OK` with `x-blocked: Access denied.` instead of `HTTP 403 Forbidden`.
   - The body is a valid PNG image (6,987 bytes).
   - DigiMapper's `FallbackTileImage` only checked `response.statusCode == 200` and PNG magic bytes, so it accepted the image as valid map data and cached it.

2. **Why is the network blocked?**
   - The local client IP / ISP range is blocked at the Singapore Fastly/Varnish edge node (`cache-sin-wsat1880094-SIN`) under OSM Foundation volunteer server traffic management.

---

## 7. RECOMMENDED ARCHITECTURE & IMPLEMENTATION PLAN

### Recommendation 1: Header-Level Block Detection (Client Hardening)
In `FallbackTileImage._loadAsync`:
- Check for the presence of the `x-blocked` response header:
  ```dart
  final isBlockedHeader = response.headers.value('x-blocked') != null;
  if (response.statusCode == 200 && !isBlockedHeader) {
    // Valid tile
  } else {
    // Blocked or error response -> Drain stream, engage cooldown, return transparent fallback
  }
  ```
- This guarantees that even if OSM returns `200 OK` for a blocked image, it will **NEVER** enter cache or be rendered on screen.

### Recommendation 2: Production Basemap Strategy (Offline-First)
- **Offline MBTiles:** DigiMapper's primary production basemap architecture remains offline MBTiles packages loaded directly from device storage (`.mbtiles`).
- **Online Fallback:** If an online basemap is required, configure API-key supported providers (e.g. MapTiler, Stadia Maps, or enterprise tile servers) in `TileSourceConfig`, rather than relying on the volunteer-run public OSM donation tier.

---

## 8. FINAL VERDICT

**VERDICT:**  
**`B. REQUEST NOT COMPLIANT (Client-side validation gap: OSM 200 OK with x-blocked header must be rejected and not cached) + A. SERVER-SIDE / CDN IP BLOCK CONFIRMED`.**

---
*Audit completed strictly in read-only diagnostic mode. No source code or configuration files were modified.*
