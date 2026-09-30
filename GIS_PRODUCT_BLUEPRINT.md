# GIS PRODUCT BLUEPRINT — AUDIT & DESIGN BASELINE
**Application:** GeoTrack (avenza_style)  
**System Type:** Offline-First Mobile GIS & Field Digitizing System  
**Mode:** READ-ONLY / AUDIT & ARCHITECTURE BLUEPRINT  
**Version:** 1.0.0-Baseline  
**Date:** September 2026  

---

## 1. EXECUTIVE SUMMARY

GeoTrack (`avenza_style`) dikembangkan sebagai aplikasi mobile GIS berbasis Flutter yang beroperasi secara *offline-first* di perangkat mobile lapangan (Android). Aplikasi ini ditargetkan untuk kebutuhan pemetaan lapangan, survei batas blok perkebunan/kehutanan, perekaman jejak GNSS berakurasi tinggi, digitasi titik/garis/poligon, pengukuran spasial, pembacaan peta GeoPDF/MBTiles, dan sensus pokok berbasis *computer vision* (AI Tree Mapping).

Dokumen **GIS Product Blueprint** ini disusun sebagai *design baseline* resmi untuk memahami seluruh arsitektur data, alur kerja digitasi, navigasi menu, dan model relasi spasial yang benar-benar terimplementasi saat ini di *source code*, sekaligus mengidentifikasi *gaps* struktural dan merumuskan arsitektur produk GIS mobile masa depan yang konsisten, berorientasi standar spasial, dan ramah pengguna lapangan (*field-friendly*).

---

## 2. EXISTING APPLICATION AUDIT

Berdasarkan audit langsung pada basis kode, setiap fungsionalitas diklasifikasikan ke dalam 4 status baku:
- **`EXISTING`**: Fitur benar-benar tersedia, terhubung ke UI, dan memiliki implementasi penuh di kode sumber.
- **`PARTIAL`**: Fitur sudah ada tetapi fungsionalitasnya terbatas atau belum menyeluruh.
- **`MISSING`**: Fitur belum tersedia sama sekali dalam arsitektur maupun basis kode.
- **`NEED REVIEW`**: Ada indikasi implementasi namun memerlukan tinjauan lebih lanjut.

### Matriks Audit Fitur & Implementasi Kode

| Area / Modul | Implementasi Kode Sumber | Status | Catatan Teknis Audit |
|:---|:---|:---:|:---|
| **A. Map Canvas** | `lib/features/map/presentation/screens/map_screen.dart` (`FlutterMap`, `MapController`) | **`EXISTING`** | Menggunakan FlutterMap v7. Interaksi tap, double-tap zoom, long-press context menu, map rotation, dan camera animation berjalan mulus. |
| **B. Base Map / MBTiles** | `lib/features/map/data/mbtiles_reader.dart`, `mbtiles_tile_provider.dart` | **`EXISTING`** | Mendukung pembacaan SQLite MBTiles offline murni dan fallback ke tile OSM online jika file mbtiles tidak dimuat. Slider opacity 20–100%. |
| **C. Terrain / Overlay** | `layer_manager_sheet.dart` (Contour 5m/10m, Hillshade WMS) | **`EXISTING`** | TileLayer transparan dengan opsi blend filter shaded relief (hillshade) dan garis kontur isoline elevasi. |
| **D. Vector Layer** | `lib/features/map/domain/services/` (KML, KMZ, GeoJSON, Shapefile ZIP parser) | **`EXISTING`** | Multi-format parser memetakan geometri Polygon, Polyline, Point, dan atribut tabel ke SQLite `imported_layers`. |
| **E. GeoPDF** | `lib/features/geopdf/domain/services/geopdf_parser_service.dart`, `geopdf_renderer_service.dart` | **`EXISTING`** | Parsing kamus PDF/LGIDict/VP/Measure ISO 32000, mengekstraksi bounding box WGS84, merender raster page ke PNG lokal, dan overlay via `OverlayImageLayer`. |
| **F. Layer Manager** | `lib/features/map/presentation/widgets/layer_manager_sheet.dart`, `layer_manager_provider.dart` | **`EXISTING`** | Modal bottom sheet komprehensif untuk kontrol visibility, opacity slider, color palette picker, zoom-to-bounds, delete layer, dan attribute label switch. |
| **G. Feature Inspector** | `map_screen.dart` (`_showFeatureDetailSheet`, `_showGeoPdfDetailSheet`) | **`EXISTING`** | Tap interaktif pada poligon vektor atau raster GeoPDF membuka bottom sheet berisikan dynamic key-value attribute table & CRS metadata. |
| **H. Point / Marks / Waypoint** | `lib/features/markers/` (`quick_mark_dialog.dart`, `waypoint_dialog.dart`, `field_marking_detail_sheet.dart`) | **`EXISTING`** | Menyimpan point dengan metadata koordinat, akurasi, altitude, heading, kategori, dan foto kamera dengan stempel watermark (*PhotoWatermarkService*). |
| **I. Line Feature** | `lib/features/gis/domain/models/line_feature.dart`, `save_feature_dialog.dart` | **`EXISTING`** | Geometri polyline tersimpan di SQLite tabel `lines` via format JSON koordinat dan metrik panjang (meter). |
| **J. Polygon Feature** | `lib/features/gis/domain/models/polygon_feature.dart`, `save_polygon_dialog.dart`, `polygon_marking_hud.dart` | **`EXISTING`** | Digitasi checkpoint (START-CP-END) dengan vertex drag-editing, hitung luas (Ha) & keliling, serta penyimpanan ke tabel `areas`. |
| **K. Measurement Tool** | `lib/features/gis/domain/services/gis_calculator.dart`, `measurement_hud.dart` | **`EXISTING`** | Menghitung jarak geodesic (Haversine/Vincenty), luas poligon (Shoelace formula), dan keliling secara realtime. Opsi simpan ke Line/Area. |
| **L. GPS / GNSS Engine** | `lib/features/gnss/`, `lib/core/services/gps_service.dart` | **`EXISTING`** | Menampilkan akurasi horizontal, rasio satelit, status fix (2D/3D), Sky View radar chart, dan SNR bar chart per konstelasi. |
| **M. Tracking Engine** | `lib/features/tracking/domain/services/background_tracking_service.dart` | **`EXISTING`** | Foreground service background recording dengan Kalman filter, adaptive velocity sampling, dan outlier suppression. Single source of truth. |
| **N. Track History** | `lib/features/tracking/presentation/screens/track_list_screen.dart` | **`EXISTING`** | ListView track tersimpan di database `tracks.db`, preview di peta (`View on Map`), dan kalkulasi total durasi & jarak. |
| **O. Export Engine** | `lib/features/tracking/data/gpx_exporter.dart`, `kml_exporter.dart` | **`PARTIAL`** | Export hanya tersedia untuk entitas Track ke format GPX, KML, dan KMZ. Belum ada export untuk Waypoint, Poligon, Line, atau Bulk Project. |
| **P. AI Tree Mapping** | `lib/features/tree_mapping/` (YOLOv8 TFLite, Session, Simulator, History) | **`EXISTING`** | Modul kamera deteksi pohon kelapa sawit otomatis, estimasi ray tracing jarak/sudut pohon, dan database terpisah `tree_mapping.db`. |
| **Q. Settings Module** | `lib/features/settings/presentation/screens/settings_screen.dart` | **`EXISTING`** | Konfigurasi minimum accuracy threshold, distance filter, deviation tolerance, cache clearing, dan radius deteksi pohon. |
| **R. SQLite Storage** | `lib/features/tracking/data/track_database.dart` (v9), `tree_mapping_database.dart` (v1) | **`EXISTING`** | 8 tabel di `tracks.db` dan 3 tabel di `tree_mapping.db`. Seluruh data tersimpan secara lokal dan persisten. |
| **S. Project / Workspace** | Tidak ada entity/tabel/provider Project | **`MISSING`** | Seluruh data titik, garis, poligon, layer, dan track disimpan secara global tanpa isolasi kontainer proyek. |
| **T. Post-Save Geometry Edit** | Tidak ada interaksi vertex editing pasca-simpan | **`MISSING`** | Poligon yang sudah masuk ke database tidak dapat diedit ulang simpul atau bentuknya. |

---

## 3. GIS PRODUCT CONCEPT

Arsitektur produk GeoTrack dibangun di atas hierarki standar Sistem Informasi Geografis (GIS) spasial:

```text
PROJECT (Workspace Container)
 │
 ├── PROJECT METADATA (CRS, Extent, CreatedAt, Boundary)
 │
 ├── BASEMAP CONFIG (Offline MBTiles, TMS Online, Vector Tile)
 │
 ├── TERRAIN OVERLAYS (Contour Isolines, Hillshade Shaded Relief)
 │
 └── LAYERS (Koleksi Layer Spasial Terorganisir)
      │
      ├── VECTOR LAYERS (User Survey & Imported Files)
      │    │
      │    └── FEATURES (Entitas Geometri Spasial Tunggal)
      │         │
      │         ├── GEOMETRY (Point / MultiPoint / LineString / Polygon)
      │         │
      │         └── ATTRIBUTES (Tabel Atribut Standar & Custom)
      │              ├── System Attributes (ID, UUID, CreatedAt, UpdatedAt, Length/Area)
      │              ├── Standard Attributes (Name, Category, Description, Photos)
      │              └── Dynamic Custom Fields (Key-Value Schema dari KML/GeoJSON)
      │
      ├── RASTER LAYERS (GeoPDF Georeferensi & GeoTIFF)
      │
      ├── TRACK LAYERS (Sesi Perekaman Jejak GPS/GNSS)
      │
      └── SENSUS / AI LAYERS (Hasil Pemetaan Pokok Tanaman)
```

### Relasi Antar-Komponen Sistem:
1. **Project ↔ Layer:** Project bertindak sebagai *master container*. Setiap layer (baik yang diimpor maupun dibuat oleh user) terikat pada `project_id`.
2. **Layer ↔ Feature:** Layer mengelompokkan feature dengan tema atau sumber yang sama (misal: Layer "Batas Blok Divisi 1" memuat sekumpulan Polygon Feature).
3. **Feature ↔ Geometry & Attribute:** Setiap feature memiliki tepat satu geometri koordinat WGS84 (Point, LineString, atau Polygon) dan sekumpulan atribut terstruktur.
4. **GPS/GNSS ↔ Digitizing:** Posisi GNSS terkini dapat digunakan langsung sebagai sumber vertex digitasi secara *realtime* di lapangan tanpa perlu mengetuk layar peta.
5. **GPS/GNSS ↔ Tracking:** Engine GNSS memasok stream posisi berakurasi tinggi ke `BackgroundTrackingService` yang menghasilkan entitas `Track` (jalur) dan `TrackPoints`.
6. **Measurement ↔ Feature:** Tool pengukuran (Measure) adalah alat kalkulasi interaktif *transient*. Hasil ukur dapat secara eksplisit dikonversi menjadi *GIS Feature* permanen melalui aksi *Save*.
7. **AI Tree Mapping ↔ Point Features:** Sensus pohon menghasilkan sekumpulan *Point Features* berstempel posisi, sudut deviasi, dan foto yang dapat diagregasikan ke dalam Layer Proyek.

---

## 4. PROJECT / WORKSPACE ARCHITECTURE

### Audit Kondisi Saat Ini (Existing Gap Analysis)
* **Project Entity:** **`MISSING`**. Tidak ada model atau tabel database `projects`.
* **Data Isolation:** **Global**. Semua data `waypoints`, `field_markings`, `lines`, `areas`, `imported_layers`, dan `tracks` berada dalam satu *flat namespace*.
* **Status Ikatan Entitas:**
  * Layer terikat ke Project: **TIDAK** (Global)
  * Feature terikat ke Project: **TIDAK** (Global)
  * Track terikat ke Project: **TIDAK** (Hanya memiliki relasi opsional `field_marking.track_id`)
  * AI Sensus terikat ke Project: **TIDAK** (Tersimpan di `tree_mapping.db` terpisah)
* **Siklus Hidup Proyek:** `Create`, `Open`, `Close`, `Switch`, `Export`, `Archive` **BELUM TERSEDIA**.

### Rekomendasi Model Project Baseline

```text
PROJECT ENTITY (Conceptual Model)
┌────────────────────────────────────────────────────────┐
│ id: String (UUID)                                      │
│ name: String ("Kebun Sei Liput - Afdeling 3")          │
│ description: String? ("Survei Batas Blok & Replanting")│
│ crs: String ("EPSG:4326 - WGS84")                      │
│ bounding_box: LatLngBounds?                            │
│ basemap_id: String?                                    │
│ created_at: DateTime                                   │
│ updated_at: DateTime                                   │
│ is_active: Boolean (Active Workspace Flag)             │
│ is_archived: Boolean                                   │
└────────────────────────────────────────────────────────┘
```

---

## 5. LAYER MODEL ARCHITECTURE

### Audit Tipe Layer Existing di GeoTrack

| Tipe Layer | Sumber Data (Source) | Representasi di Database | Kontrol Visual Tersedia |
|:---|:---|:---|:---|
| **Base Map** | File MBTiles lokal atau URL OSM Raster | Provider State (`mapReaderProvider`) | Visibility, Opacity (0.2–1.0) |
| **Terrain Overlay** | WMS / TMS Tile Layer | `layerManagerProvider` | Visibility, Opacity, Hillshade Filter |
| **Imported Vector** | KML, KMZ, GeoJSON, Shapefile ZIP | Tabel `imported_layers` | Visibility, Opacity, Custom Color, Label Switch, Zoom-to-Layer, Delete |
| **GeoPDF Raster** | PDF Tergeoreferensi (ISO 32000) | Tabel `imported_layers` (`isGeoPdf=1`) | Visibility, Opacity, Metadata Viewer, Delete |
| **Surveyed Areas** | Digitasi Poligon Pengguna | Tabel `areas` | Visibility Toggle Global, Delete Individual |
| **Surveyed Lines** | Hasil Ukur Garis Pengguna | Tabel `lines` | Visibility Toggle Global |
| **Observations** | Field Marks & Waypoints Pengguna | Tabel `field_markings`, `waypoints` | Visibility Toggle Global, GeoPhoto Badge Toggle |
| **Active/Saved Track**| Perekaman GNSS Background | Tabel `tracks`, `track_points` | Visibility Toggle, Realtime Polyline Stream |

### Rekomendasi Layer Model Masa Depan
1. **Layer Hierarchy:** Setiap layer harus memiliki `id`, `project_id`, `name`, `layer_type` (*vector, raster_mbtiles, raster_geopdf, tracking, sensus*), `geometry_type` (*point, line, polygon, mixed*), `z_index` (*urutan tumpukan gambar*), `opacity`, `is_visible`, `style_json`, dan `is_locked`.
2. **Layer Ordering (Z-Index):** Pengguna dapat mengubah urutan rendering layer secara *drag-and-drop* di Layer Manager untuk mencegah layer poligon menutupi layer garis atau titik.
3. **User-Created Vector Layers:** Pengguna dapat membuat layer baru secara manual (misal: Layer "Jalan Kebun", Layer "Pohon Sakit", Layer "Batas Parit") dan memilih layer target sebelum memulai digitasi.

---

## 6. FEATURE MODEL ARCHITECTURE

### Standar Geometri & Atribut Spasial Baseline

```text
FEATURE
 ├── ID: Unique Identifier (UUID / Int)
 ├── LayerID: Foreign Key ke Layer Induk
 ├── ProjectID: Foreign Key ke Project Induk
 ├── Geometry:
 │    ├── Type: Point | LineString | Polygon
 │    ├── Coordinates: List<LatLng> (WGS84 Desimal)
 │    ├── AltitudeValues: List<Double>?
 │    └── AccuracyValues: List<Double>?
 └── Attributes:
      ├── standard:
      │    ├── name: String
      │    ├── category: String
      │    ├── description: String?
      │    ├── created_at: DateTime
      │    └── updated_at: DateTime
      ├── media:
      │    └── photos: List<FieldPhoto> (Watermarked Path, Lat/Lon, Heading)
      └── properties: Map<String, Dynamic> (Dynamic JSON Schema)
```

### Audit Kesesuaian Kode Existing:
* **Point (Field Mark & Waypoint):** Menggunakan tabel `field_markings` dan `waypoints`. Sudah memuat koordinat, altitude, akurasi, timestamp, dan relasi foto di `field_marking_photos`.
* **Line Feature:** Menggunakan tabel `lines` dengan atribut `length_meters`, `color_value`, `stroke_width`, dan koordinat `points_json`.
* **Polygon Feature:** Menggunakan tabel `areas` dengan atribut `area_square_meters`, `perimeter_meters`, `fill_color_value`, `stroke_color_value`, `stroke_width`, dan koordinat `points_json`.
* **Imported Features:** Atribut KML/GeoJSON diparsing ke dalam `MapVectorPolygon` dengan properti dinamis `Map<String, dynamic> properties` yang dapat diinspeksi secara detail pada `FeatureDetailSheet`.

---

## 7. DIGITIZING WORKFLOW ARCHITECTURE

### Audit Perbandingan Workflow Saat Ini:

```text
TIPE FITUR     ENTRY POINT                    METODE INPUT               EDITING SEBELUM SIMPAN      STATUS POST-SAVE
───────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
POINT (Mark)   Bottom Action Bar [MARK]       GPS Saat Ini               Form Nama, Kategori, Foto   Bisa Edit Atribut
POINT (WP)     Long-Press Peta / FAB List     Input Manual / Tap Peta    Form Koordinat Lat/Lon      Bisa Edit Koordinat
LINE           Floating Measure FAB           Tap Multi-titik di Peta    Undo Titik Terakhir         Hanya Hapus
POLYGON (A)    TopBar Menu / Layer Manager    Tap Peta / Mark GPS Fix    Undo, Clear, Drag Vertex    Hanya Hapus
POLYGON (B)    Measure Area (Floating FAB)    Tap Multi-titik di Peta    Undo, Clear                 Hanya Hapus
```

### Isu dan Rekomendasi Standardisasi Digitizing:

```text
[MASALAH UTAMA 1: DUALISME TITIK (Field Mark vs Waypoint)]
Status Saat Ini: Terpisah dalam 2 tabel dan 2 dialog berbeda.
Rekomendasi: Satukan menjadi "Point Feature" tunggal dengan opsi flag "Ambil Lokasi GPS" atau "Pilih di Peta", serta field foto kamera terintegrasi.

[MASALAH UTAMA 2: DUALISME POLIGON (Polygon Digitizer vs Measurement Area)]
Status Saat Ini: Pengguna dapat membuat poligon via modul ukur atau modul checkpoint.
Rekomendasi: Tegaskan peran "Measurement" sebagai alat ukur instan (tanpa kewajiban simpan), dan "Digitize Polygon" sebagai workflow resmi pemetaan batas lahan.

[MASALAH UTAMA 3: KETIADAAN POST-SAVE EDITING]
Status Saat Ini: MISSING. Simpul poligon yang tersimpan di DB tidak dapat diedit kembali.
Rekomendasi: Tambahkan mode "Edit Geometry" saat fitur poligon di-tap di peta (menampilkan kembali drag handle pada setiap simpul).

[MASALAH UTAMA 4: REDO & CLEAR PROTECTION]
Status Saat Ini: Undo tersedia; Redo belum tersedia.
Rekomendasi: Implementasikan stack StateNotifier (UndoStack & RedoStack) pada engine digitasi.
```

---

## 8. DATA MANAGEMENT & UNIFIED DATA HUB

### Audit Kondisi Akses Data Existing:
Saat ini data pengguna terpecah di berbagai sudut antarmuka:
* Tab 1 (`Marks`): Hanya menampilkan *Field Markings* dan *Waypoints*.
* Tab 2 (`Tracks`): Hanya menampilkan rekaman *Tracks*.
* Layer Manager: Menampilkan daftar *Imported Layers* dan *Surveyed Areas (Polygons)*.
* Settings Screen: Memuat shortcut *Riwayat Sensus Pokok (AI)*.
* Tidak ada screen untuk mengelola *Lines* hasil pengukuran.

### Desain Konseptual UNIFIED DATA HUB

```text
DATA HUB (Screen Terpadu - Tab Navigation Bar "DATA")
 ├── Header: Project Selector ("Kebun Sei Liput") & Universal Search Bar
 ├── Sub-Navigation Bar / Filter Tabs:
 │    ├── TAB 1: POINTS (Field Marks, Waypoints, Geo-Photos) ──► Search, Filter Kategori, Photo Gallery
 │    ├── TAB 2: LINES (Batas Garis, Jalan Kebun, Parit, Koridor) ──► Panjang Total, Warna, Preview
 │    ├── TAB 3: POLYGONS (Batas Blok, Plot Sensus, Area Terbuka) ──► Luas Ha, Keliling, Styling
 │    ├── TAB 4: TRACKS (Jejak GNSS, Statistik Lapangan) ──► GPX/KML Export, Detail Elevasi
 │    ├── TAB 5: AI CENSUS (Peta & Database Pohon Kelapa Sawit) ──► Jumlah Pokok, Deviasi Baris
 │    └── TAB 6: LAYERS (Katalog Layer KML/KMZ/GeoJSON/GeoPDF/MBTiles) ──► Visibility, Styling, File Manager
 └── Floating Action Hub: [BULK EXPORT] (Export All Project Data to GeoJSON/SHP/KML Package)
```

---

## 9. IMPORT / EXPORT ARCHITECTURE

### Matriks Kemampuan Import & Export Saat Ini

| Format Spasial | Import Status | Export Status | Catatan Teknis & Gap |
|:---|:---:|:---:|:---|
| **GeoJSON (`.geojson`, `.json`)** | **`EXISTING`** | **`MISSING`** | Import membaca Polygon, Polyline, Point & Atribut. Export belum ada. |
| **KML (`.kml`)** | **`EXISTING`** | **`PARTIAL`** | Import parsing placemark multi-geometri. Export hanya untuk Track. |
| **KMZ (`.kmz`)** | **`EXISTING`** | **`PARTIAL`** | Import auto-unzip `doc.kml`. Export hanya untuk Track via KMLExporter. |
| **Shapefile ZIP (`.zip`)** | **`EXISTING`** | **`MISSING`** | Import membaca `.shp`, `.dbf`, `.prj`. Export shapefile belum didukung. |
| **GeoPDF Raster (`.pdf`)** | **`EXISTING`** | **`MISSING`** | Import parsing dictionary ISO 32000. Export GeoPDF tidak direncanakan. |
| **Offline MBTiles (`.mbtiles`)** | **`EXISTING`** | **`MISSING`** | Import via SQLite direct connection. Export MBTiles tidak diperlukan. |
| **GPX (`.gpx`)** | **`NEED REVIEW`** | **`EXISTING`** | Export track berjalan sempurna via `GPXExporter`. Import GPX belum ada. |
| **CSV Koordinat (`.csv`)** | **`MISSING`** | **`MISSING`** | Belum ada fitur import/export point data tabular CSV. |
| **Project Archive (`.gtproj/.zip`)** | **`MISSING`** | **`MISSING`** | Belum ada paket bundel data proyek lengkap. |

---

## 10. GPS / GNSS & POSITIONING ENGINE

### Pipeline Aliran Data Spasial

```text
NATIVE GNSS HARDWARE
        │ (NMEA / Android Location API)
        ▼
RAW LOCATION STREAM (Geolocator)
        │
        ├──► GNSS STATUS ANALYZER (Satellites in Fix, Constellations, SNR, SkyView)
        │
        ▼
ACCURACY & OUTLIER FILTER (Threshold Check: minAccuracy, speed/heading sanity)
        │
        ▼
KALMAN FILTER ENGINE (Smoothing noise koordinat & mitigasi multipath)
        │
        ▼
FILTERED POSITION STREAM (Single Source of Truth)
        │
        ├──► MAP CANVAS (User Marker, Heading Cone, Accuracy Circle)
        ├──► COMPASS NAVIGATION ENGINE (Bearing, Course, Distance to Waypoint)
        ├──► FIELD DIGITIZING ENGINE (Mark GPS Vertex for Point/Polygon)
        └──► BACKGROUND TRACKING SERVICE (Adaptive Velocity Sampling & SQLite Storage)
```

* **Evaluasi Arsitektur:** Arsitektur GNSS saat ini sudah menerapkan *Single Source of Truth* melalui `BackgroundTrackingService` dan `currentLocationProvider`, mencegah duplikasi konsumsi baterai dan *dual-stream conflict*.

---

## 11. MEASUREMENT ENGINE

### Pemisahan Konseptual: MEASURE vs DIGITIZE

```text
┌────────────────────────────────────────────────────────────────────────┐
│ MODUL PENGUKURAN (MEASURE)                                             │
│ - Bersifat interaktif, cepat, dan sementara (transient).               │
│ - Tujuannya untuk mengetahui dimensi objek di lapangan (jarak/luas).   │
│ - Tidak mengubah database layer sebelum ada instruksi simpan.          │
│ - Menampilkan: Jarak Tiap Segmen, Total Jarak (m/km), Luas (Ha/m²).    │
└────────────────────────────────────────────────────────────────────────┘
                                   │
                 [Aksi: "SIMPAN KE LAYER PROYEK"]
                                   │
                                   ▼
┌────────────────────────────────────────────────────────────────────────┐
│ MODUL DIGITASI GIS (DIGITIZE)                                          │
│ - Bersifat terstruktur, permanen, dan memiliki integritas topologi.    │
│ - Terikat pada Layer dan Project tertentu.                             │
│ - Memiliki tabel atribut (Nama, Kategori, Deskripsi, Metadata).        │
│ - Mendukung vertex dragging, checkpoint label (START-CP-END), styling. │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 12. AI TREE MAPPING POSITIONING

### Audit Posisi AI Tree Mapping terhadap Core GIS
1. **Klasifikasi Fitur:** AI Tree Mapping adalah **Specialized Field Survey Tool** (Perkakas Survei Lapangan Spesifik Sektor Agro/Perkebunan), bukan pengganti Core GIS.
2. **Output Data:** Menghasilkan entitas titik (*Point Features*) pohon sawit berstempel koordinat latitude/longitude, nomor baris, estimasi jarak ray tracing, dan tingkat keyakinan (*confidence level*).
3. **Penyimpanan:** Saat ini tersimpan pada database terpisah `tree_mapping.db`.
4. **Rekomendasi Integrasi:** Pada arsitektur target, hasil sensus pohon dapat diekspor atau dikonversi menjadi *Point Layer* standar di dalam *Unified Data Hub* sehingga dapat dianalisis bersama layer GIS lainnya.

---

## 13. NAVIGATION & MENU ARCHITECTURE

### Rekomendasi Struktur Navigasi Utama (4 Bottom Tabs)

```text
MAIN APP NAVIGATION
 ├── [TAB 1] PETA (Map Canvas & One-Thumb Field Operations)
 ├── [TAB 2] DATA (Unified Data Hub: Points, Polygons, Lines, Tracks, Sensus, Layers)
 ├── [TAB 3] GNSS / SENSOR (Sky View, Satelit, Status Akurasi, Kompas Navigasi)
 └── [TAB 4] PROYEK & PENGATURAN (Workspace Selector, Backup, Konfigurasi GPS/Map)
```

### Layout Ergonomis Map Screen:

```text
┌────────────────────────────────────────────────────────────────────────┐
│ [● GeoTrack]  [Proyek: Sei Liput]  [±1.2m GNSS]         [Layer] [Search]│ ◄── Top Bar
│                                                                        │
│ ┌────────────────────────────────────────────────────────────────────┐ │
│ │ CONDITIONAL HUD (Digitize Mode / Measure Mode / Navigation Mode)   │ │ ◄── Mode Indicator
│ └────────────────────────────────────────────────────────────────────┘ │
│                                                                        │
│                                                            [ Compass ] │ ◄── Floating Tools
│                                                            [ AI Cam  ] │
│                                                            [ Measure ] │
│                                                            [  + / -  ] │
│                                                                        │
│                        ▲ (GPS User Position)                           │
│                                                                        │
│ ┌────────────────────────────────────────────────────────────────────┐ │
│ │ DIST: 1.42 km | TIME: 00:18:24 | SPD: 4.8 km/h | GNSS: 18/24 Fix   │ │ ◄── Stats Strip
│ ├──────────────┬──────────────┬───────────────────────┬──────────────┤ │
│ │    LOCATE    │   + TITIK    │       + POLIGON       │    TRACK     │ │ ◄── Bottom Dock
│ │  (Re-center) │ (Quick Mark) │     (Digitasi Plot)   │ (Start/Stop) │ │
│ └──────────────┴──────────────┴───────────────────────┴──────────────┘ │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 14. UI TERMINOLOGY STANDARDIZATION

| Istilah Saat Ini (Campuran) | Istilah Standar Rekomendasi (Bahasa Indonesia GIS Baku) | Konteks Penggunaan |
|:---|:---|:---|
| `Field Mark` / `Waypoint` / `Mark` | **Titik Survei** (*Point Feature*) | Objek koordinat tunggal dengan catatan/foto |
| `Areas` / `Polygon Marking` / `Buat Polygon` | **Poligon Area** (*Polygon Feature*) | Objek bidang tertutup (Batas blok, plot, kebun) |
| `Lines` / `Survey Line` | **Garis Survei** (*LineString Feature*) | Objek linear (Jalan, parit, batas koridor) |
| `Track` / `Saved Tracks` | **Jejak GNSS** (*GNSS Track*) | Riwayat pergerakan surveyor |
| `Layer Manager` | **Pengelola Layer** (*Layer Manager*) | Pengaturan katalog layer spasial |
| `Measurement` / `Measure` | **Ukur Spasial** (*Measure Tool*) | Alat hitung jarak dan luas interaktif |
| `Digitize` / `Marking Mode` | **Mode Digitasi** (*Digitizing Mode*) | Sesi menggambar objek spasial baru |
| `Project / Workspace` | **Proyek Survei** (*Survey Project*) | Kontainer pemisah data kerja |

---

## 15. USER EXPERIENCE & FIELD USABILITY STANDARDS

1. **One-Hand Operation (Operasi Satu Jempol):** Seluruh tombol pemicu aksi kritis (Locate, Buat Titik, Digitasi Poligon, dan Kontrol Tracking) diposisikan di 25% area terbawah layar (*Bottom Dock*).
2. **Ukuran Target Sentuh:** Semua elemen interaktif wajib memiliki dimensi minimum **48 × 48 dp** untuk meminimalkan salah ketuk saat surveyor bergerak di medan bergelombang.
3. **High Contrast Outdoor Theme:** Menggunakan latar belakang gelap (*Deep Slate/Charcoal*) dengan aksen warna fungsional kontras tinggi (*Emerald Green, Electric Cyan, Vivid Amber, Signal Red*) untuk menjamin keterbacaan di bawah terik matahari.
4. **Accidental Action Safeguards:** Penghentian perekaman jejak, penghapusan layer, pembatalan digitasi, dan penghapusan data wajib memiliki dialog konfirmasi eksplisit.
5. **Clear State Indicators:** Saat berada dalam sub-mode (misal: Digitasi Poligon atau Pengukuran), antarmuka wajib menampilkan banner indikator mode yang mencolok disertai instruksi langkah berikutnya.

---

## 16. CONCEPTUAL ENTITY RELATIONSHIP (TEXT-BASED)

```text
[PROJECT] (Workspace Container)
   │ 1
   ├─── N ─── [LAYER] (Koleksi Layer Spasial)
   │            │ 1
   │            ├─── N ─── [FEATURE] (Entitas Spasial)
   │            │            │ 1
   │            │            ├─── 1 ─── [GEOMETRY] (Point / LineString / Polygon)
   │            │            ├─── 1 ─── [ATTRIBUTES] (Key-Value Schema & Metadata)
   │            │            └─── N ─── [FEATURE_PHOTO] (Foto Lapangan + Watermark)
   │            │
   │            └─── 1 ─── [LAYER_STYLE] (Color, Opacity, StrokeWidth, FillAlpha)
   │
   ├─── N ─── [TRACK] (Rekaman Jejak GNSS)
   │            │ 1
   │            └─── N ─── [TRACK_POINT] (Latitude, Longitude, Altitude, Accuracy, Speed)
   │
   ├─── N ─── [AI_TREE_SESSION] (Sesi Sensus Kamera AI)
   │            │ 1
   │            └─── N ─── [TREE_RECORD] (Pohon Terdeteksi, Posisi, Deviasi, Confidence)
   │
   └─── 1 ─── [BASEMAP_CONFIG] (Peta MBTiles Terpilih, Bounding Box, Tile Range)
```

---

## 17. GAP ANALYSIS MATRIX

| Area | Kondisi Existing di Kode | Status | Identifikasi Gap | Rekomendasi Solusi |
|:---|:---|:---:|:---|:---|
| **Project** | Tidak ada entity/tabel proyek | **`MISSING`** | Data tercampur global | Buat tabel `projects` dan relasikan semua layer/fitur ke `project_id` aktif. |
| **Layer** | Tabel `imported_layers` & hardcoded UI layers | **`PARTIAL`** | Z-Index statis, user tidak bisa buat layer baru | Tambahkan fitur pembuatan layer kustom dan *drag-and-drop layer reordering*. |
| **Point** | Terpisah jadi `field_markings` & `waypoints` | **`PARTIAL`** | Dualisme konsep titik membingungkan user | Satukan model menjadi `PointFeature` dengan opsi foto survei terpadu. |
| **Line** | Tabel `lines` via Measure HUD | **`EXISTING`** | Belum ada mode digitasi garis mandiri | Tambahkan opsi "Digitasi Garis" pada menu utama digitasi. |
| **Polygon** | Tabel `areas` via Polygon HUD & Measure HUD | **`EXISTING`** | Dualisme pembuatan poligon (Measure vs Digitize) | Standarkan modul digitasi poligon sebagai alur resmi pemetaan plot. |
| **Editing** | Hanya bisa drag simpul sebelum disimpan | **`MISSING`** | Geometri tersimpan tidak bisa di-edit ulang | Implementasikan *Post-Save Vertex Editing* saat poligon di-tap di peta. |
| **Undo/Redo**| Hanya tombol Undo | **`PARTIAL`** | Redo belum tersedia jika salah undo | Tambahkan stack `RedoStack` pada state notifier digitasi. |
| **Measurement**| Jarak & Luas realtime | **`EXISTING`** | Tercampur dengan menu digitasi | Posisikan Measure murni sebagai tool ukur kalkulatif di Floating Side Bar. |
| **Data Hub** | Tab Marks & Tracks terpisah | **`PARTIAL`** | Poligon & Garis tidak punya screen manajer | Satukan seluruh entitas ke dalam screen `Unified Data Hub` (Tab DATA). |
| **Export** | Hanya export Track ke GPX/KML/KMZ | **`PARTIAL`** | Tidak bisa export Poligon/Point/Layer ke GeoJSON/SHP | Buat modul *Bulk Exporter* (GeoJSON, KML, CSV, Shapefile ZIP). |
| **Terminology**| Campuran ID & EN ("Buat Polygon", "LOCATE") | **`PARTIAL`** | Inkonsistensi bahasa di UI | Standardisasi ke Bahasa Indonesia baku dengan terminologi spasial presisi. |

---

## 18. PRODUCT ROADMAP (PHASE 1 — 4)

```text
┌────────────────────────────────────────────────────────────────────────┐
│ PHASE 1: INFORMATION ARCHITECTURE & MENU CONSOLIDATION                 │
├────────────────────────────────────────────────────────────────────────┤
│ • Objective: Menyederhanakan navigasi dan menyatukan akses data.       │
│ • Key Features:                                                        │
│   - Restrukturisasi Bottom Navigation menjadi 4 Tab (Peta, Data, GNSS, │
│     Pengaturan).                                                       │
│   - Pembentukan Unified Data Hub (Sub-tab: Titik, Garis, Poligon,      │
│     Track, Sensus, Layer).                                             │
│   - Redesain Map Bottom Dock ergonomis (Locate, + Titik, + Poligon,    │
│     Track).                                                            │
│   - Standardisasi seluruh teks dan label UI ke bahasa baku.            │
│ • Priority: HIGH | Dependency: None | Impact: Peningkatan UX seketika. │
└────────────────────────────────────────────────────────────────────────┘
                                   │
                                   ▼
┌────────────────────────────────────────────────────────────────────────┐
│ PHASE 2: PROJECT & WORKSPACE MANAGEMENT SYSTEM                         │
├────────────────────────────────────────────────────────────────────────┤
│ • Objective: Memisahkan data kerja berdasarkan kontainer proyek.       │
│ • Key Features:                                                        │
│   - Schema migration penambahan tabel `projects` dan `project_id`.     │
│   - UI Project Switcher, Pembuatan Proyek Baru, Metadata & Extent.     │
│   - Filter otomatis seluruh data canvas & database sesuai active proj. │
│ • Priority: HIGH | Dependency: Phase 1 | Impact: Skalabilitas data.    │
└────────────────────────────────────────────────────────────────────────┘
                                   │
                                   ▼
┌────────────────────────────────────────────────────────────────────────┐
│ PHASE 3: ADVANCED GIS DIGITIZING & TOPOLOGY EDITING                    │
├────────────────────────────────────────────────────────────────────────┤
│ • Objective: Memberikan kapabilitas pengeditan spasial setara GIS Pro.│
│ • Key Features:                                                        │
│   - Post-save Geometry Editing (Pilih poligon eksisting & edit simpul).│
│   - Redo Action Stack pada proses digitasi.                            │
│   - Snapping Tool (Menempelkan simpul baru ke simpul/garis terdekat).  │
│   - Pembuatan Layer Vektor Kustom oleh Pengguna.                       │
│ • Priority: MEDIUM | Dependency: Phase 2 | Impact: Akurasi geometri.   │
└────────────────────────────────────────────────────────────────────────┘
                                   │
                                   ▼
┌────────────────────────────────────────────────────────────────────────┐
│ PHASE 4: BULK EXPORT, REPORTING & INTEROPERABILITY HUB                 │
├────────────────────────────────────────────────────────────────────────┤
│ • Objective: Integrasi data ke Desktop GIS (QGIS/ArcGIS) & Pelaporan.  │
│ • Key Features:                                                        │
│   - Export Poligon, Garis, Titik ke GeoJSON, KML, CSV, Shapefile ZIP.  │
│   - Export Full Project Archive (.gtproj package).                     │
│   - Pembuat Ringkasan Laporan Survei Lapangan format PDF.              │
│ • Priority: MEDIUM | Dependency: Phase 2 | Impact: Interoperabilitas.  │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 19. REKOMENDASI STRUKTUR FOLDER KODE TARGET (TARGET REFACTOR BLUEPRINT)

Sebagai acuan perencanaan berikutnya (tanpa melakukan perubahan kode saat ini):

```text
lib/
├── core/                        # Database, Theme, Services, Utilitas Spasial
│    ├── database/               # Unified SQLite Database (Projects, Layers, Features)
│    ├── services/               # GPS, Watermark, Storage Services
│    └── theme/                  # High-Contrast Outdoor Theme & Tokens
│
├── features/
│    ├── project/                # [Phase 2] Domain, Data & UI Project Workspace
│    │    ├── domain/models/     # Project Entity & Bounding Box
│    │    └── presentation/      # Project Selector & Project Card Dialogs
│    │
│    ├── map/                    # Core Map Canvas & Interactivity
│    │    ├── presentation/      # MapScreen, Bottom Dock, Top Bar, Compass Button
│    │    └── domain/            # Layer Manager & Orientation Providers
│    │
│    ├── digitizing/             # [Phase 3] Unified Spatial Digitizing Engine
│    │    ├── domain/            # Point, Line, Polygon Builders & Undo/Redo Stacks
│    │    └── presentation/      # Digitize HUD, Vertex Drag Controller, Save Dialogs
│    │
│    ├── data_hub/               # [Phase 1] Unified Data Management Screen
│    │    └── presentation/      # DataHubScreen (Sub-tabs: Points, Lines, Polygons, Tracks, Layers)
│    │
│    ├── gnss/                   # GNSS Status, Constellation, SkyView, Satellite Table
│    ├── tracking/               # Single Source of Truth Background Tracker & Exporters
│    ├── measurement/            # Spatial Calculator & Transient Measurement HUD
│    └── tree_mapping/           # AI Video/Camera Tree Census Module
│
└── main.dart                    # App Entry Point & 4-Tab Main Navigation Bar
```

---

## 20. KESIMPULAN & STATUS AKHIR

Dokumen **GIS Product Blueprint** ini telah memetakan kondisi teknis faktual aplikasi GeoTrack secara utuh, mencakup 8 tabel SQLite, 20 modul fitur, alur kerja digitasi, dan struktur navigasi. Dengan blueprint ini, arah pengembangan aplikasi menjadi sangat terukur, menghilangkan fragmentasi antarmuka, menstandardisasi terminologi spasial, dan meletakkan fondasi kuat untuk evolusi GeoTrack menjadi aplikasi *Mobile GIS & Field Digitizing* kelas industri.

---
> [!IMPORTANT]
> **ATURAN EKSEKUSI TAHAP AUDIT:**  
> Seluruh proses audit dan penyusunan blueprint telah diselesaikan dalam mode **READ-ONLY**. Tidak ada berkas implementasi, skema database, antarmuka, maupun kode sumber yang diubah.  
> **STOP. Menunggu persetujuan (approval) resmi dari Project Manager sebelum melangkah ke tahap Implementation Plan.**
