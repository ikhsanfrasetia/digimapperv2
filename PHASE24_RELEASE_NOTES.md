# DIGIMAPPER v1.0.0 — OFFICIAL RELEASE NOTES

**Application:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Release Version:** `1.0.0+1` (Version Name: 1.0.0, Build Number: 1)  
**Release Date:** October 2, 2026  
**Target Platform:** Android (API Level 24+ / Android 7.0 to Android 14)  
**Release Channel:** General Availability (GA) Candidate  

---

## 1. Overview

DigiMapper is an enterprise-grade, offline-first mobile GIS and spatial field mapping application purpose-built for forestry, plantation management (Oil Palm / Rubber), infrastructure surveying, and general GIS field data capture. Operating with 100% autonomy without cloud or internet dependencies, DigiMapper provides high-precision vector digitizing, spatial snapping, background GPS tracking, and seamless vector interoperability with desktop GIS (QGIS).

---

## 2. Key Capabilities & Features

### 2.1 Core Offline GIS Engine
- **Native Geometry Types:** Full capture and editing of Points, Polyline strings, and Polygons.
- **Geodesic Calculations:** High-precision real-time calculation of haversine distances, cumulative polyline lengths, perimeter, and geodesic enclosed parcel area (Hectares / m²).
- **Interactive Geometry Editor:** Touch-optimized vertex dragging, midpoint vertex insertion, vertex deletion, and real-time visual coordinate feedback.
- **Multi-Level Undo / Redo:** Full transformation history tracking across all digitizing sessions.
- **Dynamic Attributes Engine:** Extensible schema supporting String, Integer, Double, Boolean, and Date attributes with custom form fields.

### 2.2 Core Spatial Snapping Engine
- **Vertex-to-Vertex Snapping:** Real-time geometric locking onto nearby target vertices within a dynamic pixel tolerance radius.
- **Vertex-to-Edge Snapping:** Perpendicular geometric projection locking onto adjacent line or polygon boundaries to eliminate slivers and overlap errors.
- **Visual Feedback:** Instant HUD radius circle and snap indicator highlights during vertex translation.
- **Snapping Control:** Real-time toolbar toggle with persistent user preference.

### 2.3 Plantation Management & Hierarchy (Schema V12)
- **4-Level Structured Hierarchy:** Project &rarr; Estate &rarr; Afdeling &rarr; Block.
- **Block-to-GIS Linkage:** Direct bidirectional linkage between plantation blocks and native GIS polygon features via `areaFeatureId`.
- **Plantation Metadata:** Stand per Hectare (SPH) target calculation, planting year, topography logging, and crop variety classification.
- **Cascade Integrity:** Enforced SQLite foreign keys and cascade deletion to prevent orphan records.

### 2.4 Standardized Infrastructure Presets
- **Preset Asset Categories:**
  - *Jalan Utama* & *Jalan Koleksi* (Road categories with surface type, width, and condition).
  - *Jembatan* & *Gorong-gorong* (Bridge & Culvert assets with structural condition).
  - *Parit Primer* & *Parit Sekunder* (Drainage canals with depth and width dimensions).
  - *TPB / Tempat Pengumpulan Hasil* (Harvesting collection points with numbering).

### 2.5 GPS Navigation & Background Tracking
- **Continuous Tracking:** Native Android foreground service recording continuous GPS track points even when screen is locked or app is minimized.
- **Track Quality Engine:** Intelligent filtering of stationary GPS multipath jitter, noise suppression, and speed calculation.
- **Live GNSS HUD:** Display of latitude, longitude, altitude, speed, bearing, accuracy (m), and satellite constellation telemetry.

### 2.6 Vector Interoperability & Desktop GIS Exchange
- **Binary ESRI Shapefile:** Import and export of `.shp`, `.shx`, `.dbf`, and `.prj` datasets (WGS84 EPSG:4326).
- **OGC GeoPackage (.gpkg):** Direct import and export adhering strictly to OGC standards (`gpkg_contents`, `gpkg_geometry_columns`, binary geometry headers).
- **Universal Formats:** Import/export for GeoJSON (`.geojson`), Google Earth KML/KMZ (`.kml`, `.kmz`), and CSV (`.csv`).
- **QGIS Compatibility:** 100% bidirectional verification with desktop QGIS 3.34 LTR.

### 2.7 Offline Basemap Subsystem
- **Persistent Tile Cache:** LRU SQLite-backed raster tile cache (`PersistentTileCacheStore`) preserving online-acquired tiles for offline reuse.
- **MBTiles Support:** Direct loading of offline `.mbtiles` packages.
- **Fallback Tile Provider:** Graceful placeholder rendering for missing zoom levels without application network retry lag.

### 2.8 Edge AI Tree Detection (Schema V2)
- **Edge Vision Adapter:** On-device camera tree detection with Kalman temporal tracking and offline inventory logging in `tree_mapping.db`.

---

## 3. System Requirements & Compatibility

| Requirement | Minimum Specification | Recommended Specification |
|:---|:---|:---|
| **Operating System** | Android 7.0 (Nougat, API 24) | Android 11.0 to Android 14.0 |
| **Processor** | Quad-Core 1.8 GHz ARM64 | Octa-Core 2.4+ GHz ARM64 |
| **RAM** | 3 GB RAM | 6 GB to 8 GB RAM |
| **Storage** | 500 MB free internal storage | 4 GB+ free (for large raster/MBTiles) |
| **GNSS / GPS** | Standard GPS receiver | Multi-band GNSS (L1 + L5) |
| **Display** | 720p Display | 1080p Sunlight-readable display |

---

## 4. Known Limitations & Operating Guidance

1. **Local Storage Backup Responsibility:** Because DigiMapper operates 100% offline without cloud sync, users must routinely export project datasets to `.gpkg` or `.zip` Shapefile in `DigiMapper/exports` to prevent data loss upon app uninstallation or phone replacement.
2. **OEM Battery Optimization:** Users on devices with aggressive OEM background task killers (e.g. Xiaomi, Huawei, Samsung) should disable "Battery Optimization" for DigiMapper to ensure uninterrupted multi-hour background GPS tracking.
3. **Shapefile 10-Character Field Limit:** In compliance with the ESRI DBF specification, attribute column names exported to Shapefile are truncated to 10 characters. GeoPackage format is recommended for preserving full dynamic attribute column names.

---

## 5. Build Identification

- **Release Binary:** `app-release.apk` (101.4 MB)
- **SHA-256 Checksum:** `db53c743ecab4b286ca86b094c8f0becb6c4f4c0fda8c5728ebc07e040fa56a4`
- **Signing Scheme:** APK Signature Scheme v2 (`CN=DigiMapper Release QA`)
