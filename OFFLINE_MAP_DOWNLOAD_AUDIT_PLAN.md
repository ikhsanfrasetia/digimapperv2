# AUDIT & IMPLEMENTATION PLAN: OFFLINE MAP DOWNLOAD → LOCAL MBTILES

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Inspection Date:** 2026-09-30  
**Audit Scope:** In-App Area Selection, Compliant Tile Download Pipeline, Native MBTiles Generation, Lifecycle & Map Canvas Integration  
**Status:** `AUDIT COMPLETE — IMPLEMENTATION PLAN READY — AWAITING PM APPROVAL`  

---

## 1. Executive Summary

DigiMapper saat ini telah memiliki fondasi **Offline Basemap berbasis MBTiles** yang beroperasi secara persisten, terisolasi per-proyek, dan teruji 100% pada Map Canvas serta layar Sensus Pohon (AI Tree Mini-Map). 

Tujuan dari enhancement ini adalah menambahkan kapabilitas mandiri bagi surveyor/user:
1. **Online**: Memilih batas wilayah (Bounding Box / Poligon Blok Perkebunan) dan rentang Zoom Level pada peta.
2. **Estimasi & Validasi**: Menghitung estimasi jumlah tile dan ukuran penyimpanan (MB) sebelum proses unduh.
3. **Download Engine**: Mengunduh raster tiles secara batch dengan kontrol *Concurrency*, *Rate Limiting*, *Pause/Resume*, dan *Cancel* tanpa melanggar kebijakan lisensi tile provider.
4. **Native MBTiles Builder**: Mengemas tile yang terunduh langsung ke dalam file format standar `.mbtiles` (SQLite) secara atomik di direktori `/basemaps/`.
5. **Auto-Registration**: Mendaftarkan hasil download ke `BasemapProvider` sehingga seketika tersedia untuk digunakan secara offline tanpa koneksi internet.
6. **Zero Regression**: Mempertahankan seluruh fitur yang sudah berjalan (Tracking, GNSS, GIS feature digitizing, GeoPDF overlay, project isolation, dan manual MBTiles file import).

---

## 2. Audit Current Basemap & GIS Architecture

### 2.1 File & Component Relationship Matrix

```mermaid
graph TD
    subgraph UI Presentation
        MS[MapScreen] --> LMS[LayerManagerSheet]
        MS --> MTop[MapTopBar]
        MS --> TMM[TreeMappingMiniMapWidget]
    end

    subgraph State Management Riverpod
        BP[basemapProvider / BasemapNotifier]
        LMP[layerManagerProvider / LayerManagerNotifier]
        AP[activeProjectIdProvider]
        ILP[importedLayersProvider]
    end

    subgraph Storage & Persistence
        SP[(SharedPreferences)]
        AppStorage[(App Storage: /basemaps/)]
        TrackDB[(SQLite: tracks.db)]
    end

    subgraph MBTiles Engine Read-Only
        MTR[MBTilesReader]
        TCM[TileCacheManager]
        MTP[MBTilesTileProvider]
    end

    AP -->|Project Scope| BP
    SP <-->|Load/Save Path & Source| BP
    BP -->|Active Reader| MS
    BP -->|Active Reader| TMM
    BP <-->|Load/Toggle| LMS
    AppStorage -->|Read .mbtiles| MTR
    MTR --> TCM
    TCM --> MTP
    MTP -->|Offline Tiles| MS
```

### 2.2 Detailed Architecture Audit

| No | Komponen | Lokasi File | Status Kemampuan Saat Ini | Gap Terhadap Download Fitur |
|---|---|---|---|---|
| 1 | **Basemap State & Provider** | [`basemap_provider.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/providers/basemap_provider.dart) | Mengelola state `onlineOsm` vs `offlineMbtiles`, auto-restore dari SharedPreferences, auto-copy MBTiles ke `/basemaps/`. | Belum memiliki method untuk mendaftarkan MBTiles hasil download in-app (saat ini hanya lewat file picker). |
| 2 | **MBTiles Reader** | [`mbtiles_reader.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/data/mbtiles_reader.dart) | Buka SQLite read-only, query `tiles` via TMS `(2^z - 1 - y)`, parse metadata (`bounds`, `minzoom`, `maxzoom`, `format`). | Murni **READ-ONLY**. Belum memiliki logic untuk membuat/menulis file `.mbtiles` baru. |
| 3 | **MBTiles Tile Provider** | [`mbtiles_tile_provider.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/mbtiles_tile_provider.dart) | Implementasi `flutter_map` `TileProvider` dengan in-memory LRU cache 200 tiles. | Siap pakai untuk membaca file MBTiles baru hasil unduhan tanpa perlu modifikasi. |
| 4 | **Layer Manager Sheet** | [`layer_manager_sheet.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/layer_manager_sheet.dart) | Menyediakan radio selector (Online vs Offline), MBTiles info card, tombol ganti/hapus file. | Belum memiliki entry point / tombol *"Unduh Peta Offline Baru"*. |
| 5 | **MapScreen Layer Stack** | [`map_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart) | Render `TileLayer` kondisional (MBTiles vs OSM), GeoPDF overlay, Vector layer, Tracking lines, Waypoint markers, GPS marker. | Stacking order sudah ideal. Basemap berada di layer paling bawah sehingga tidak mengganggu layer lain. |
| 6 | **Mini-Map (AI Tree)** | [`tree_mapping_mini_map_widget.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart) | Mengamati `basemapProvider` dan merender MBTiles otomatis saat offline. | Siap pakai untuk MBTiles hasil unduhan. |
| 7 | **Project Isolation** | `activeProjectIdProvider` | Preferensi dan path MBTiles diisolasi per ID proyek (`basemap_mbtiles_path_<projectId>`). | Perlu dipastikan file hasil download diberi metadata `projectId` agar tidak tercampur antar proyek. |
| 8 | **Existing Geometry / Bounds** | `gis_calculator.dart`, `polygon_feature.dart` | Tersedia perhitungan bounds LatLng, luas poligon, dan konversi WGS84. | Siap digunakan untuk kalkulasi tile bounding box dan estimasi ukuran unduh. |
| 9 | **Background Service** | `background_tracking_service.dart` | Khusus untuk perekaman background GPS tracking. | **TIDAK BOLEH** dicampur dengan download basemap agar GPS tracking tetap ringan dan presisi. Download engine harus berupa dedicated background/isolate queue. |
| 10 | **Network Detection** | Belum ada dedicated listener | Saat ini aplikasi mengandalkan fallback state di provider. | Perlu network guard sederhana sebelum memulai batch download. |

---

## 3. MBTiles Write & Generation Capability Audit

### 3.1 Apakah Codebase Saat Ini Bisa Menulis MBTiles?
**Saat ini codebase HANYA memiliki kapabilitas BACA (Read-Only)** pada `MBTilesReader`. Namun, dependensi `sqflite` (Android/iOS) dan `sqflite_common_ffi` (Desktop/Test) yang sudah terpasang di `pubspec.yaml` **100% mampu melakukan pembuatan dan penulisan file SQLite MBTiles native** tanpa library tambahan.

### 3.2 Spesifikasi MBTiles v1.3 Standard Schema
Untuk membuat file `.mbtiles` valid yang kompatibel dengan `MBTilesReader` yang ada, skema SQLite berikut wajib dibuat:

```sql
-- 1. Metadata Table (Key-Value)
CREATE TABLE metadata (
    name TEXT NOT NULL,
    value TEXT NOT NULL
);

-- 2. Tiles Table (Raw Raster BLOB)
CREATE TABLE tiles (
    zoom_level INTEGER NOT NULL,
    tile_column INTEGER NOT NULL,
    tile_row INTEGER NOT NULL,
    tile_data BLOB NOT NULL
);

-- 3. Standard Unique Index
CREATE UNIQUE INDEX tile_index ON tiles (zoom_level, tile_column, tile_row);
```

### 3.3 Formula Transformasi Koordinat (Slippy Map XYZ → TMS MBTiles)
OpenStreetMap dan provider XYZ standard menggunakan skema koordinat Y dari atas ke bawah (North to South). Spesifikasi MBTiles (berdasarkan OSGeo TMS standard) menghitung Y dari bawah ke atas (South to North).

Formula konversi:
$$\text{tile\_row (TMS)} = (2^{\text{zoom}} - 1) - \text{y (XYZ)}$$

- **Saat Download**: Mengambil tile dari HTTP URL menggunakan `(z, x, y_xyz)`.
- **Saat Simpan ke SQLite**: Menyimpan `tile_row = (2^z - 1) - y_xyz`.
- **Saat Dibaca oleh MBTilesReader**: Mengambil kembali `y_tms = (2^z - 1) - y_xyz` → **100% Selaras**.

### 3.4 Atomic File Creation & Integrity Protection
Untuk mencegah file `.mbtiles` korup akibat koneksi terputus atau force-close aplikasi di tengah proses unduh:
1. File ditulis ke temporary file: `/basemaps/downloading_<job_id>.mbtiles.tmp`.
2. Penulisan tile menggunakan SQLite Transaction batch (`batch.insert(...)` setiap 50 - 100 tiles).
3. Mengaktifkan `PRAGMA synchronous = OFF` dan `PRAGMA journal_mode = MEMORY` saat proses download untuk kecepatan tulis disk, lalu dikembalikan ke standard sebelum commit.
4. Setelah seluruh tile selesai diunduh dan diverifikasi (tile count match), file di-rename secara atomik menjadi `/basemaps/<sanitized_name>.mbtiles`.

---

## 4. Audit Tile Provider & Legal/Policy Compliance

### 4.1 Strict Audit: Kebijakan OpenStreetMap Tile Usage Policy
> ⚠️ **CRITICAL FINDING — OSM POLICY PROHIBITION**:  
> Server publik OpenStreetMap (`https://tile.openstreetmap.org/`) secara eksplisit menyatakan dalam **OSM Tile Usage Policy**:  
> *"Bulk downloading is strongly discouraged and will result in a permanent ban. Automated tile downloading or scraping of large tile sets without prior permission is strictly prohibited."*  
> 
> **Keputusan Audit**: DigiMapper **DILARANG KERAS** menggunakan `tile.openstreetmap.org` untuk batch download / offline map generation. Pelanggaran akan menyebabkan pemblokiran IP dan User-Agent aplikasi.

### 4.2 Analisis 3 Opsi Penyedia Peta Resmi untuk Offline Map

| Parameter | OPSI A: Commercial Compliant Raster Tile API (Contoh: MapTiler / Stadia Maps) | OPSI B: Mapbox / MapLibre Offline Region API | OPSI C: Self-Hosted Tile Server / OpenMapTiles Package (Docker/Server Perusahaan) |
|---|---|---|---|
| **Jenis Data** | Raster Tiles (PNG/JPG/WEBP) | Vector Tiles (MVT / PBF) | Raster Tiles (PNG) atau Pre-rendered MBTiles |
| **Dukungan Offline Resmi** | ✅ Resmi didukung sesuai paket API / Custom License (Terms mengizinkan mobile caching/prefetch) | ✅ Resmi via SDK OfflineRegion API | ✅ 100% Legal & Bebas Kuota Eksternal |
| **Format Output Download** | Standard XYZ Raster Tiles (Dapat langsung ditulis ke SQLite MBTiles) | Proprietary Database Cache / MVT Offline Pack | Standard MBTiles File / XYZ Tiles |
| **Kompatibilitas MBTilesReader DigiMapper** | **100% Sesuai Langsung** (Raster PNG/JPG) | ❌ Tidak Kompatibel (Butuh vector rendering engine baru) | **100% Sesuai Langsung** |
| **Kebutuhan API Key / Auth** | Ya (API Key via URL parameter) | Ya (Access Token) | Tidak (atau Basic Auth / Token internal) |
| **Kebutuhan Dependency Tambahan** | Minimal (Hanya HTTP download client standard) | Berat (Memerlukan library `mapbox_gl` / `maplibre_gl` native) | Minimal (HTTP client / file downloader) |
| **Estimasi Kompleksitas** | **Rendah - Menengah** (Memanfaatkan arsitektur `flutter_map` + `MBTilesReader` yang ada) | **Sangat Tinggi** (Perlu refactor total MapScreen ke Vector Renderer) | **Rendah** (Langsung download file `.mbtiles` dari server) |
| **Biaya / Rate Limit** | Free tier tersedia (misal 100k requests/bulan) / Berbayar untuk skala enterprise | Berbayar per Monthly Active User (MAU) | Biaya hosting server sendiri |
| **Risiko Teknis** | Ketergantungan kuota API key | Vendor lock-in, ukuran binary APK bertambah besar | Memerlukan setup server infrastruktur backend |

### 4.3 Rekomendasi Penyedia Tile (Factual Justification)
1. **Pilihan Utama (Universal Offline Raster Pipeline)**:
   Gunakan **Compliant XYZ Raster Tile URL Template Engine** yang mendukung:
   - **Provider Resmi Berlisensi** (misal MapTiler Raster Cloud API / Stadia Maps dengan API Key yang dapat dikonfigurasi di Settings).
   - **Self-Hosted Tile Server Perusahaan** (misal server internal GIS perkebunan berbasis TileServer GL / GeoServer).
2. **Abstraksi `TileSourceConfig`**:
   Sediakan konfigurator endpoint URL di aplikasi:
   `https://api.maptiler.com/maps/satellite/{z}/{x}/{y}.jpg?key={key}` atau `https://tiles.perusahaan.co.id/{z}/{x}/{y}.png`.

---

## 5. Target UX & Product Flow

```mermaid
sequenceDiagram
    autonumber
    actor User as Surveyor / User
    participant UI as LayerManagerSheet / OfflineMapDialog
    participant Sel as AreaSelectorWidget
    participant Est as TileEstimatorService
    participant DL as MapDownloadService
    participant BLD as MBTilesBuilder (SQLite)
    participant BP as BasemapProvider
    participant MAP as MapScreen Canvas

    User->>UI: Buka Layer Manager -> "Unduh Peta Offline"
    UI->>Sel: Tampilkan Area Selector Overlay (Bounding Box / Poligon)
    User->>Sel: Tentukan Area di Peta & Pilih Rentang Zoom (misal 12 - 17)
    Sel->>Est: Hitung jumlah tile & estimasi storage (MB)
    Est-->>UI: Tampilkan: "1.450 tiles • Est. 28.5 MB"
    User->>UI: Konfirmasi "Mulai Unduh" (Input Nama: "Blok A Sei Putih")
    UI->>DL: Start Download Job(bounds, minZoom, maxZoom, tileSource)
    
    loop Batch Downloading
        DL->>DL: HTTP Fetch Tile (Concurrently with Rate Limit)
        DL->>BLD: Write tile buffer to temporary SQLite database
        DL-->>UI: Update Progress (35% • 507/1.450 tiles)
    end
    
    DL->>BLD: Finalize & Insert Metadata (bounds, minzoom, maxzoom)
    BLD->>BLD: Rename .tmp -> /basemaps/blok_a_sei_putih.mbtiles
    DL->>BP: Register new offline basemap
    BP->>MAP: Set as active offline basemap & auto-render
    MAP-->>User: Peta offline siap digunakan!
```

---

## 6. Area & Zoom Selection Strategy

### 6.1 Mode Pemilihan Area yang Kompatibel
1. **Mode 1: Current Map Viewport (Default & Termudah)**:
   - Mengambil `_mapController.camera.visibleBounds`.
   - Surveyor cukup mengarahkan posisi peta ke area kerja, lalu membuka dialog unduh.
2. **Mode 2: Bounding Box Rectangle Selector (Interaktif)**:
   - Overlay kotak semi-transparan yang dapat digeser dan diubah ukurannya di atas peta.
3. **Mode 3: From Existing GIS Features (Perkebunan)**:
   - Surveyor dapat memilih poligon batas estate/blok yang sudah ada di database (`PolygonFeature` atau `ImportedMapLayer` GeoJSON/KML) untuk langsung dijadikan batas area unduhan.

### 6.2 Perhitungan Matematika Jumlah Tile
Berdasarkan formula koordinat Mercator:
$$x = \left\lfloor \frac{\text{lon} + 180}{360} \times 2^z \right\rfloor$$
$$y = \left\lfloor \left(1 - \frac{\ln(\tan(\text{lat}_{\text{rad}}) + \sec(\text{lat}_{\text{rad}}))}{\pi}\right) \times 2^{z-1} \right\rfloor$$

Total tile pada rentang $z_{\min}$ hingga $z_{\max}$:
$$\text{Total Tiles} = \sum_{z = z_{\min}}^{z_{\max}} (x_{\max}(z) - x_{\min}(z) + 1) \times (y_{\max}(z) - y_{\min}(z) + 1)$$

---

## 7. Storage, Lifecycle, & Project Isolation

### 7.1 Struktur Folder & Format File
```text
<ApplicationDocumentsDirectory>/basemaps/
├── basemap_meta_index.json                (Registry index offline maps)
├── proj_alpha_20260930_sei_putih.mbtiles   (File MBTiles final)
├── proj_alpha_20260930_blok_b.mbtiles
└── downloading_temp_job_123.mbtiles.tmp    (File temporer saat unduh)
```

### 7.2 Model Metadata Offline Basemap
```dart
class OfflineBasemapMeta {
  final String id;              // UUID
  final String projectId;       // Isolasi Proyek Phase 2
  final String name;            // "Citra Satelit Kebun Sei Putih"
  final String filePath;        // /basemaps/proj_xxx.mbtiles
  final int fileSize;          // Bytes
  final int tileCount;         // misal 2.450 tiles
  final int minZoom;           // 12
  final int maxZoom;           // 18
  final LatLngBounds bounds;   // Cakupan geografis
  final String format;         // 'png' / 'jpg'
  final DateTime createdAt;
  final String sourceProvider; // "MapTiler Satellite" / "Custom Server"
}
```

### 7.3 Project Isolation Rule
- Setiap file MBTiles yang diunduh terikat dengan `activeProjectId`.
- Saat proyek aktif berganti dari Proyek A ke Proyek B:
  - Layer Manager **hanya menampilkan daftar MBTiles milik Proyek B**.
  - `BasemapProvider` secara ketat mengaktifkan MBTiles yang terasosiasi dengan Proyek B.

---

## 8. Download Engine Architecture

### 8.1 Spesifikasi Teknis Engine

| Komponen | Spesifikasi & Desain |
|---|---|
| **Concurreny Pool** | 4 - 6 worker simultaneous HTTP requests (mencegah bottleneck koneksi tanpa membebani thread). |
| **Rate Limiter** | Jeda adaptif 20ms - 50ms antar request untuk mematuhi kebijakan provider. |
| **Retry & Backoff** | 3x retry otomatis dengan *Exponential Backoff* (1s, 2s, 4s) pada kegagalan socket / HTTP 5xx / 429. |
| **Progress Stream** | Stream reaktif (`Stream<DownloadProgress>`) memancarkan persentase, kecepatan (tiles/detik), dan sisa waktu. |
| **Pause & Resume** | Menyimpan checkpoint index tile terakhir yang berhasil di-insert ke database SQLite temporer. |
| **Disk Space Guard** | Cek sisa ruang penyimpanan perangkat sebelum download dimulai (minimal $1.5 \times$ estimasi MB). |
| **Network Loss Guard** | Jika koneksi terputus di tengah proses, status beralih ke `Paused (Waiting for Network)` secara anggun. |

---

## 9. Map Canvas Integration & Hierarchy

### 9.1 Rendering Stack Verification
Stack rendering pada [`MapScreen`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L455-L550) tetap mempertahankan urutan:

```text
Layer 0 (Paling Bawah): BASE MAP LAYER (Offline MBTiles atau Online OSM)
Layer 1: Terrain Hillshade Overlay (Opsional)
Layer 2: Terrain Contours Overlay (Opsional)
Layer 3: GeoPDF Georeferenced Raster Overlays
Layer 4: Imported Vector Layers (KML / KMZ / GeoJSON / Shapefile)
Layer 5: GIS Polygon Features (Batas Blok Kebun)
Layer 6: GIS Line Features (Jalan / Parit)
Layer 7: Active & Viewed GPS Tracking Polyline
Layer 8: Waypoints & Field Markings Markers
Layer 9: AI Tree Census Palm Markers (Jika aktif)
Layer 10: Current Location GPS Marker & Heading Cone
Layer 11 (Paling Atas): Measurement & Polygon Digitizing HUDs
```

Hasil unduhan MBTiles akan langsung merender pada **Layer 0**, menjamin seluruh layer vektor, tracking line, marker waypoint, dan GPS marker tetap tampil utuh di atasnya.

---

## 10. Performance & Scalability Strategy

1. **Batas Praktis Zoom**:
   - Untuk area perkebunan seluas 5.000 Ha:
     - Zoom 12 - 16: $\approx 1.200 - 3.500$ tiles ($\approx 30 - 70$ MB). Ideal dan cepat diunduh (< 3 menit).
     - Zoom 17 - 18 (Ultra High Res): $\approx 10.000 - 25.000$ tiles ($\approx 200 - 500$ MB). Perlu konfirmasi peringatan ukuran storage pada UI.
2. **SQLite Write Batching**:
   - Eksekusi `db.batch()` per 50 tiles untuk mengurangi I/O disk Android.
3. **Memory Pressure**:
   - Tile image buffer langsung di-write ke SQLite disk dan dibebaskan dari RAM (Garbage Collector friendly).

---

## 11. Database & Persistence Audit

- **Apakah Memerlukan Migrasi Database SQLite `tracks.db`?**
  **TIDAK PERLU**. Metadata daftar MBTiles hasil unduhan dapat disimpan menggunakan:
  - `SharedPreferences` (untuk active basemap path per-project), dan
  - File JSON terdedikasi: `/basemaps/basemap_meta_index.json` (untuk katalog offline maps).
- **Keuntungan**:
  - Nol risiko merusak tabel inti `tracks`, `track_points`, `waypoints`, dan `field_markings`.
  - Tidak memerlukan migrasi skema database SQLite V12.

---

## 12. Comprehensive Test Plan (Future Implementation)

### 12.1 Automated Unit & Integration Tests
1. **TEST-DL-01 (Tile Math)**: Perhitungan tile coordinates bounding box menghasilkan jumlah baris/kolom XYZ yang akurat.
2. **TEST-DL-02 (MBTiles Builder)**: Membuat file `.mbtiles` baru, menulis tabel `metadata` dan `tiles`, serta memverifikasi query tile via TMS.
3. **TEST-DL-03 (Download Queue & Concurrency)**: Mock HTTP server mengembalikan status 200 untuk tile requests, engine mengunduh dengan concurrency yang benar.
4. **TEST-DL-04 (Retry on HTTP 500 / 429)**: Engine melakukan retry dengan exponential backoff saat menerima error server.
5. **TEST-DL-05 (Pause & Resume Checkpoint)**: Proses unduh dijeda di tile ke-50, lalu di-resume dan melanjutkan dari tile ke-51 tanpa menduplikasi data.
6. **TEST-DL-06 (Corrupt Stream Handling)**: Tile buffer kosong / corrupt ditolak dan di-retry tanpa merusak struktur file SQLite.
7. **TEST-DL-07 (Atomic File Finalization)**: File `.tmp` berhasil di-rename menjadi `.mbtiles` dan terbaca valid oleh `MBTilesReader`.
8. **TEST-DL-08 (Basemap Registration & Auto-Switch)**: Hasil unduhan langsung terdaftar di `BasemapProvider` dan diaktifkan.
9. **TEST-DL-09 (Project Isolation Validation)**: MBTiles Proyek A tidak muncul di katalog Proyek B.
10. **TEST-DL-10 (Offline Canvas Rendering)**: Map Canvas merender tile dari MBTiles hasil unduhan saat network offline.

### 12.2 Physical QA Checklist (Field Protocol)
1. **QA-DL-01**: Buka dialog "Unduh Peta", pilih area kebun via Viewport, pilih Zoom 12 - 16.
2. **QA-DL-02**: Verifikasi estimasi tile dan size akurat.
3. **QA-DL-03**: Jalankan unduhan, amati progress bar dan counter realtime.
4. **QA-DL-04**: Test Pause dan Resume di tengah proses.
5. **QA-DL-05**: Tunggu unduhan selesai 100%, verifikasi notifikasi sukses.
6. **QA-DL-06**: Matikan koneksi internet (Airplane Mode ON).
7. **QA-DL-07**: Buka `MapScreen`, verifikasi citra basemap tampil tajam.
8. **QA-DL-08**: Jalankan GPS Tracking di lapangan, pastikan jalur track merah digambar presisi di atas basemap offline baru.

---

## 13. File-by-File Implementation Plan

### 13.1 Files That WILL Change / Be Created

| File Path | Action | Description |
|---|---|---|
| `lib/features/map/domain/services/tile_math_service.dart` | **NEW** | Kalkulasi koordinat bounding box ke rentang tile X/Y Slippy Map dan estimasi ukuran. |
| `lib/features/map/data/mbtiles_builder.dart` | **NEW** | Service pembuat file `.mbtiles` baru, batch tile inserter, dan metadata writer via SQLite. |
| `lib/features/map/domain/models/offline_download_job.dart` | **NEW** | Model data state unduhan (status, progress, totalTiles, downloadedTiles, error). |
| `lib/features/map/domain/services/map_download_service.dart` | **NEW** | Engine download HTTP multithreaded dengan concurrency, rate limiting, retry, pause/resume. |
| `lib/features/map/domain/providers/map_download_provider.dart` | **NEW** | StateNotifierProvider untuk mengontrol proses unduhan dan memancarkan progress ke UI. |
| `lib/features/map/presentation/widgets/offline_map_download_dialog.dart` | **NEW** | Dialog pemilihan area, rentang zoom, estimasi ukuran, dan kontrol download. |
| `lib/features/map/presentation/widgets/download_progress_sheet.dart` | **NEW** | Bottom sheet HUD untuk visualisasi progress unduhan, pause, resume, cancel. |
| `lib/features/map/presentation/widgets/layer_manager_sheet.dart` | **MODIFY** | Menambahkan tombol *"Unduh Area Peta Offline"* di section BASE MAP. |
| `lib/features/map/domain/providers/basemap_provider.dart` | **MODIFY** | Menambahkan method `registerDownloadedBasemap(OfflineBasemapMeta meta)`. |
| `test/phase14_map_download_test.dart` | **NEW** | Automated test suite untuk download engine dan MBTiles builder. |

### 13.2 Files That MUST NOT Change (Protected Scope)
- ❌ [`lib/features/tracking/domain/services/background_tracking_service.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/domain/services/background_tracking_service.dart) (Tracking GNSS engine)
- ❌ [`lib/features/tracking/data/track_database.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/data/track_database.dart) (Core database schema)
- ❌ [`lib/features/tree_mapping/`](file:///d:/Project_Apps/avenza_style/lib/features/tree_mapping/) (AI Tree Sensor & logic)
- ❌ [`lib/features/gnss/`](file:///d:/Project_Apps/avenza_style/lib/features/gnss/) (GNSS NMEA parser)
- ❌ [`lib/features/gis/`](file:///d:/Project_Apps/avenza_style/lib/features/gis/) (GIS Geometry editor & export)

---

## 14. Risk Register & Mitigation

| No | Risiko | Tingkat | Mitigasi |
|---|---|---|---|
| 1 | **Pelanggaran OSM Tile Policy** | CRITICAL | **Larangan mutlak download bulk dari tile.openstreetmap.org**. Gunakan endpoint resmi (MapTiler / Stadia / Server internal). |
| 2 | **Memori OOM saat download banyak tile** | HIGH | Tile buffer langsung ditulis ke SQLite disk via batching, tidak ditahan di RAM. |
| 3 | **Koneksi terputus di tengah jalan** | MEDIUM | Gunakan temporary file `.mbtiles.tmp` dengan mekanisme pause/resume checkpoint. |
| 4 | **Penyimpanan HP penuh** | MEDIUM | Pre-check kapasitas disk sebelum proses download dimulai. |
| 5 | **Regresi Fitur Basemap Eksisting** | HIGH | MBTiles hasil download menggunakan format standar yang 100% kompatibel dengan `MBTilesReader` yang ada saat ini. |

---

## 15. Definition of Done (DoD)

1. Surveyor dapat menentukan area dan zoom level pada peta.
2. Estimasi jumlah tile dan ukuran penyimpanan tampil akurat sebelum unduh.
3. Download engine mengunduh tile secara stabil dengan progress bar, pause, resume, cancel.
4. File `.mbtiles` valid terbuat secara atomik di folder `/basemaps/`.
5. Peta offline langsung terdaftar di `BasemapProvider` dan terisolasi pada proyek aktif.
6. Saat koneksi dimatikan (Airplane Mode), Map Canvas menampilkan basemap offline dengan lancar.
7. Tracking GPS, waypoint, poligon, dan GeoPDF tetap tampil presisi di atas basemap baru.
8. Seluruh automated tests PASS dan `flutter analyze` 0 issue.

---

**FINAL STATUS:**  
`AUDIT COMPLETE — IMPLEMENTATION PLAN READY — AWAITING PM APPROVAL`
