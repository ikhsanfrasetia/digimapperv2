# PHASE 1 — INFORMATION ARCHITECTURE & MENU CONSOLIDATION IMPLEMENTATION PLAN
**Application:** GeoTrack (`avenza_style`)  
**Target Milestone:** Phase 1 (Navigation Shell, Menu Consolidation, Unified Data Hub, Terminology Standardization)  
**Mode:** AUDIT + IMPLEMENTATION PLANNING ONLY (ZERO CODE CHANGE)  
**Baseline Reference:** [GIS_PRODUCT_BLUEPRINT.md](file:///d:/Project_Apps/avenza_style/GIS_PRODUCT_BLUEPRINT.md)  
**Date:** September 2026  

---

## 1. OBJECTIVE

Phase 1 bertujuan untuk merestrukturisasi arsitektur navigasi antarmuka (*Information Architecture*), mengonsolidasikan menu yang terfragmentasi, menghilangkan *duplicate entry points*, dan menstandarkan terminologi antarmuka ke Bahasa Indonesia baku tanpa merusak (*zero regression*) logika bisnis, layanan latar belakang (*background services*), engine spasial, maupun persistensi database yang sudah berjalan stabil di GeoTrack.

### Prinsip Utama Phase 1:
1. **Bukan Redesign Total:** Mempertahankan dan menggunakan kembali (*reuse*) seluruh widget, provider, repository, dan alur kerja existing yang valid.
2. **Preservasi State Map & Tracking:** Menjamin perpindahan tab navigasi tidak me-reset kamera peta, sesi digitasi aktif, maupun perekaman jejak GNSS latar belakang.
3. **Ergonomi Lapangan (One-Hand Field Readiness):** Menata ulang *Map Bottom Dock* agar aksi cepat lapangan (Locate, + Titik, + Poligon, Track) selalu berada dalam jangkauan satu jempol.
4. **Penyatuan Pusat Data (Unified Data Hub):** Menghubungkan seluruh entitas (Titik, Garis, Poligon, Track, Sensus AI, Layer Impor) ke dalam satu tab terpadu `DATA`.

---

## 2. BASELINE TARGET INFORMATION ARCHITECTURE

```text
GEO TRACK APP (Main Navigation Shell)
 │
 ├── [TAB 1] PETA (MapScreen)
 │    ├── Top Bar: GNSS Status Pill • Project Indicator • File/Layer Quick Button • Search
 │    ├── Map Canvas: Interactive Gestures (Tap Feature, Long-Press Context Menu)
 │    ├── Floating Tools: Compass • Measure Toggle • AI Tree Cam • Zoom In/Out
 │    ├── Conditional HUDs: Digitize HUD • Measure HUD • Compass Navigation HUD
 │    └── Bottom Dock: [LOKASI] • [CAPTURE / + TITIK] • [DIGITASI / + POLIGON] • [TRACK]
 │
 ├── [TAB 2] DATA (DataHubScreen)
 │    ├── Search & Filter Header
 │    └── Sub-Tabs:
 │         ├── 1. TITIK (Field Marks, Waypoints, Geo-Photos)
 │         ├── 2. GARIS (Surveyed Lines / Polylines)
 │         ├── 3. AREA / POLIGON (Surveyed Areas / Polygons)
 │         ├── 4. TRACK (Saved GNSS Tracks & GPX/KML Exporter)
 │         ├── 5. SENSUS AI (Riwayat Sesi Sensus Pokok & Peta Pohon)
 │         └── 6. LAYER IMPOR (Katalog Layer KML, KMZ, GeoJSON, GeoPDF)
 │
 ├── [TAB 3] GNSS (GnssDashboardScreen)
 │    ├── Positioning Summary (Fix Status, Latitude/Longitude, Altitude, Accuracy)
 │    ├── Sky View Radar (Visualisasi Distribusi Satelit 360°)
 │    ├── Satellites Table & Signal-to-Noise Ratio (SNR) per Konstelasi
 │    └── Compass Navigation & Target Bearing
 │
 └── [TAB 4] PENGATURAN (SettingsScreen)
      ├── Konfigurasi Tracking & Akurasi GPS (Min Accuracy, Distance Filter, Deviation)
      ├── Konfigurasi Peta (Clear Tile Cache, Basemap Info)
      ├── Konfigurasi AI Tree Mapping (Detection Radius)
      └── Informasi Aplikasi & Versi
```

---

## 3. AUDIT EXISTING NAVIGATION & COMPONENTS

### Trace Entry Point & Komponen Sumber

| No | Modul / Layar | File Sumber | Widget / Class | State / Provider | Status & Reusability |
|:---|:---|:---|:---|:---|:---|
| 1 | **Main Shell Navigation** | `lib/main.dart` | `MainScreen` (`IndexedStack`) | `navigationTabIndexProvider` | Reusable; ubah definisi 4 tab & destinasi. |
| 2 | **Map Screen Canvas** | `lib/features/map/presentation/screens/map_screen.dart` | `MapScreen` | `mapReaderProvider`, `importedLayersProvider`, `layerManagerProvider` | Reusable; rapikan Bottom Dock & More Menu. |
| 3 | **Map Top Bar** | `lib/features/map/presentation/widgets/map_top_bar.dart` | `MapTopBar` | `trackingStatsProvider`, `gnssStatusProvider`, `currentLocationProvider` | Reusable; hubungkan GNSS pill ke Tab 3. |
| 4 | **Map Bottom Action Bar** | `lib/features/map/presentation/widgets/map_bottom_action_bar.dart` | `MapBottomActionBar` | `trackingStatsProvider` | Reusable; transformasi menjadi *Map Bottom Dock*. |
| 5 | **Layer Manager Sheet** | `lib/features/map/presentation/widgets/layer_manager_sheet.dart` | `LayerManagerSheet` | `layerManagerProvider`, `importedLayersProvider`, `areasProvider` | Reusable; pertahankan sebagai modal sheet. |
| 6 | **Quick Field Mark Dialog** | `lib/features/markers/presentation/widgets/quick_mark_dialog.dart` | `QuickMarkDialog` | `fieldMarkingsProvider` | Reusable; aksi utama tombol `+ TITIK`. |
| 7 | **Waypoint Dialog** | `lib/features/markers/presentation/widgets/waypoint_dialog.dart` | `WaypointDialog` | `waypointsProvider` | Reusable; opsi koordinat manual. |
| 8 | **Marks List Screen** | `lib/features/markers/presentation/screens/markers_list_screen.dart` | `MarkersListScreen` | `filteredFieldMarkingsProvider`, `filteredWaypointsProvider` | Sub-komponen; dipindahkan ke Sub-Tab `Titik` di Data Hub. |
| 9 | **Track List Screen** | `lib/features/tracking/presentation/screens/track_list_screen.dart` | `TrackListScreen` | `tracksProvider`, `selectedTrackProvider` | Sub-komponen; dipindahkan ke Sub-Tab `Track` di Data Hub. |
| 10 | **Polygon Marking HUD** | `lib/features/map/presentation/widgets/polygon_marking_hud.dart` | `PolygonMarkingHud` | `polygonMarkingProvider` | Reusable; aksi utama tombol `+ POLIGON`. |
| 11 | **Measurement HUD** | `lib/features/gis/presentation/widgets/measurement_hud.dart` | `MeasurementHud` | `measurementProvider` | Reusable; floating tool pengukuran instan. |
| 12 | **Save Feature Dialogs** | `lib/features/gis/presentation/widgets/save_polygon_dialog.dart`, `save_feature_dialog.dart` | `SavePolygonDialog`, `SaveFeatureDialog` | `areasProvider`, `linesProvider` | Reusable; dialog penyimpanan hasil digitasi. |
| 13 | **GNSS Dashboard** | `lib/features/gnss/presentation/screens/gnss_dashboard_screen.dart` | `GnssDashboardScreen` | `gnssStatusProvider`, `gnssConstellationFilterProvider` | Reusable; dinaikkan menjadi Tab 3 Navigasi Utama. |
| 14 | **Compass Navigation** | `lib/features/navigation/presentation/screens/compass_navigation_screen.dart` | `CompassNavigationScreen` | `navigationSessionProvider`, `deviceCompassHeadingProvider` | Reusable; terhubung via GNSS Tab dan context menu. |
| 15 | **AI Tree Session** | `lib/features/tree_mapping/presentation/screens/tree_mapping_session_screen.dart` | `TreeMappingSessionScreen` | `mappingSessionProvider` | Reusable; floating tool AI Cam & TopBar. |
| 16 | **AI Tree History** | `lib/features/tree_mapping/presentation/screens/tree_mapping_history_screen.dart` | `TreeMappingHistoryScreen` | `treeMappingHistoryProvider` | Sub-komponen; dipindahkan ke Sub-Tab `Sensus AI` di Data Hub. |
| 17 | **Settings Screen** | `lib/features/settings/presentation/screens/settings_screen.dart` | `SettingsScreen` | `settingsProvider` | Reusable; disesuaikan pengelompokannya di Tab 4. |

---

## 4. TARGET FEATURE MAPPING & ENTRY POINT CONSOLIDATION

| Fitur / Modul | Lokasi Existing | Lokasi Target (Phase 1) | Entry Point Aksi | Komponen yang Digunakan Kembali | Tingkat Risiko |
|:---|:---|:---|:---|:---|:---:|
| **Pusat Peta (Map Canvas)** | Tab 0 (`Map`) | **Tab 1 (`PETA`)** | Bottom Nav Tab 1 | `MapScreen` | Rendah |
| **Pusat Data (Data Hub)** | Tersebar (Tab 1, Tab 2, Layer Manager, Settings) | **Tab 2 (`DATA`)** | Bottom Nav Tab 2 | `DataHubScreen` (menampung list Marks, Tracks, Lines, Areas, AI, Layers) | Sedang |
| **Status GNSS & Satelit** | Modal TopBar GNSS Pill | **Tab 3 (`GNSS`)** & Pill Tap | Bottom Nav Tab 3 & TopBar Pill | `GnssDashboardScreen` | Rendah |
| **Pengaturan Aplikasi** | Tab 3 (`Settings`) | **Tab 4 (`PENGATURAN`)**| Bottom Nav Tab 4 | `SettingsScreen` | Rendah |
| **Re-center Lokasi (Locate)**| Bottom Action Bar | **Map Bottom Dock [LOKASI]** | Tombol Dock Kiri 1 | `_locateUser()` di `map_screen.dart` | Sangat Rendah |
| **Quick Field Point** | Bottom Action Bar [MARK] | **Map Bottom Dock [+ TITIK]**| Tombol Dock Kiri 2 | `QuickMarkDialog.show()` | Sangat Rendah |
| **Digitasi Poligon** | TopBar More Menu & Layer Manager | **Map Bottom Dock [+ POLIGON]** | Tombol Dock Kanan 1 | `ref.read(polygonMarkingProvider.notifier).startMarking()` | Rendah |
| **Kontrol Tracking GNSS**| Bottom Action Bar [START/STOP]| **Map Bottom Dock [TRACK]** | Tombol Dock Kanan 2 | `trackingStatsProvider.notifier` lifecycle dialogs | Rendah |
| **Alat Ukur (Measurement)**| Side FAB & TopBar More Menu | **Floating Side Tool [Ukur]** | Floating Action Button | `MeasurementHud` (Jarak & Luas instan) | Sangat Rendah |
| **Katalog Layer** | Bottom Bar & TopBar More Menu | **TopBar Layer Icon & Data Hub**| Ikon Layer di TopBar | `LayerManagerSheet` | Rendah |
| **Import Vector/GeoPDF** | TopBar Folder & Layer Manager | **TopBar Folder & Data Hub** | Ikon Folder & Tombol Import | `_pickAndImportFile()` via `importedLayersProvider` | Rendah |
| **Export Track** | Tab 2 Tracks Popup Menu | **Data Hub (Sub-Tab Track)** | Popup Menu Track | `GPXExporter`, `KMLExporter` | Rendah |
| **AI Tree Mapping** | Side FAB, TopBar, Settings | **Floating Side Tool [AI Cam]** | Floating Action Button | `TreeMappingSessionScreen` | Sangat Rendah |

---

## 5. POINT TERMINOLOGY & MERGE STRATEGY

### Analisis Kondisi Existing:
Saat ini data titik terbagi menjadi 2 tabel:
1. `field_markings`: Titik survei cepat berbasis GPS + foto kamera ber-watermark.
2. `waypoints`: Titik koordinat umum (dapat diinput secara manual lat/long).

### Strategi Presentasi UI Phase 1:
* **Prinsip Backend:** **Tidak mengubah skema database SQLite.** Tabel `field_markings` dan `waypoints` tetap dipertahankan secara internal di `tracks.db`.
* **Prinsip UI:** Pada antarmuka pengguna (UI), keduanya dipresentasikan di bawah satu atap istilah baku: **`TITIK SURVEI` (Points)**.
* **Aksi Lapangan (Bottom Dock `+ TITIK`):** Membuka modal aksi cepat:
  1. *Ambil Titik Lokasi GPS (dengan Foto Lapangan)* ──► Meluncurkan `QuickMarkDialog`.
  2. *Input Koordinat Manual / Waypoint* ──► Meluncurkan `WaypointDialog`.
* **Pada Data Hub (Sub-Tab Titik):** Menampilkan segmented view atau toggle filter untuk melihat semua titik survei dan waypoint secara terpadu.

---

## 6. DIGITIZING VS MEASUREMENT STRATEGY

```text
┌──────────────────────────────────────────────────────────────────────────┐
│ MODUL PENGUKURAN (MEASURE) — FLOATING SIDE TOOL                          │
├──────────────────────────────────────────────────────────────────────────┤
│ • Icon: Icons.straighten (Floating Action Button di sisi kanan peta)     │
│ • Fungsi: Menghitung jarak multi-segmen (m/km) dan luas area instan (Ha).│
│ • Sifat: Transient (sementara). Hasil ukur dapat dibersihkan kapan saja. │
│ • Opsi Ekspor ke Fitur: Tombol "Simpan Garis" / "Simpan Area" di HUD.    │
└──────────────────────────────────────────────────────────────────────────┘

┌──────────────────────────────────────────────────────────────────────────┐
│ MODUL DIGITASI POLIGON (DIGITIZE) — MAP BOTTOM DOCK [+ POLIGON]          │
├──────────────────────────────────────────────────────────────────────────┤
│ • Icon: Icons.polyline (Tombol utama di Bottom Dock)                     │
│ • Fungsi: Menggambar batas blok/plot resmi dengan checkpoint START-CP-END│
│ • Sifat: Permanen (Dedicated GIS Digitizing Pipeline).                   │
│ • Fitur Interaktif: Dragging vertex, hitung luas realtime, validasi simpul│
│ • Output: Langsung memicu SavePolygonDialog dan tersimpan ke tabel areas. │
└──────────────────────────────────────────────────────────────────────────┘
```

---

## 7. TOPBAR MORE MENU SIMPLIFICATION STRATEGY

### Evaluasi Item More Menu Saat Ini (10 Item Terfragmentasi):

```text
ITEM EXISTING DI MORE MENU         STATUS PHASE 1          LOKASI BARU / ALASAN
───────────────────────────────────────────────────────────────────────────────────────────────────────
1. Track History                   DIELIMINASI DARI MORE   Dipusatkan di Tab 2 (DATA ──► Sub-Tab Track)
2. Layer Manager                   DIELIMINASI DARI MORE   Tersedia via ikon Layer di TopBar & Tab 2 (DATA)
3. Buat Polygon Manual (+ Polygon) DIELIMINASI DARI MORE   Dipusatkan di Bottom Dock [+ POLIGON]
4. Navigate to Coordinate          DIPERTAHANKAN           Aksi navigasi cepat ke titik koordinat
5. Measure Distance                DIELIMINASI DARI MORE   Dipusatkan di Floating Tool Ukur
6. Measure Area / Polygon          DIELIMINASI DARI MORE   Dipusatkan di Floating Tool Ukur
7. AI Tree Camera                  DIELIMINASI DARI MORE   Dipusatkan di Floating Tool AI Cam
8. AI Tree Simulator               DIPERTAHANKAN (DEBUG)   Alat uji/simulator pengembang
9. Real AI + Simulated GPS         DIPERTAHANKAN (DEBUG)   Alat uji/simulator pengembang
10. Riwayat Sensus Pokok           DIELIMINASI DARI MORE   Dipusatkan di Tab 2 (DATA ──► Sub-Tab Sensus)
11. Load File (MBTiles/Vector)     DIPERTAHANKAN           Aksi impor cepat via file picker
```

**Hasil:** *More Menu* diringkas drastis dari 10 item menjadi **4 item relevan** (Navigasi Koordinat, Impor File, dan 2 perkakas pengujian AI/Simulator).

---

## 8. UNIFIED DATA HUB ARCHITECTURE (TAB 2)

Layar `DataHubScreen` dibangun dengan memanfaatkan dan merangkai kembali widget-widget list existing:

```text
DATA HUB (DataHubScreen)
 ├── AppBar: Judul "DATA SURVEI" • Action: Universal Search Bar
 ├── TabBar (Scrollable / Segmented Tabs):
 │    ├── [Sub-Tab 1] TITIK
 │    │    └── Merangkai TabBarView dari MarkersListScreen (Field Marks & Waypoints)
 │    ├── [Sub-Tab 2] GARIS
 │    │    └── ListView `linesProvider` (Panjang m, Kategori, Warna, Opsi Hapus)
 │    ├── [Sub-Tab 3] AREA / POLIGON
 │    │    └── ListView `areasProvider` (Luas Ha, Keliling, Kategori, Warna, Opsi Hapus)
 │    ├── [Sub-Tab 4] TRACK
 │    │    └── ListView dari TrackListScreen (Durasi, Jarak, View on Map, Export GPX/KML/KMZ)
 │    ├── [Sub-Tab 5] SENSUS AI
 │    │    └── ListView dari TreeMappingHistoryScreen (Sesi Sensus, Jumlah Pokok, Peta Sensus)
 │    └── [Sub-Tab 6] LAYER IMPOR
 │         └── ListView dari LayerManagerSheet (Katalog Layer KML/KMZ/GeoJSON/GeoPDF)
```

---

## 9. TERMINOLOGY STANDARDIZATION MAPPING

| Label Existing (UI) | Label Target Phase 1 (Bahasa Indonesia Baku) | Cakupan (Scope) | Dampak Teknis |
|:---|:---|:---|:---|
| `Map` | **Peta** | Bottom Navigation Tab 1 | Hanya teks label navigation |
| `Marks` | **Data** (Unified Data Hub) | Bottom Navigation Tab 2 | Teks label navigation & AppBar |
| `Tracks` (Main Tab) | Dipindahkan ke Sub-Tab **Track** | Sub-Tab Data Hub | Struktur navigasi |
| `Settings` | **Pengaturan** | Bottom Navigation Tab 4 | Teks label navigation |
| `Field Mark` / `Field Marks` | **Titik Survei** | Tab & Header Form | Teks UI; model `FieldMarking` tetap |
| `Waypoints` | **Titik Koordinat (Waypoint)** | Tab & Header Form | Teks UI; model `Waypoint` tetap |
| `START TRACK` / `PAUSE` / `STOP` | **MULAI JEJAK** / **JEDA** / **BERHENTI** | Map Bottom Dock | Teks tombol dock |
| `LOCATE` | **LOKASI** | Map Bottom Dock | Teks tombol dock |
| `MARK` | **+ TITIK** | Map Bottom Dock | Teks tombol dock |
| `+ Polygon` / `Buat Polygon Manual` | **+ POLIGON** | Map Bottom Dock | Teks tombol dock |
| `Measure Distance` / `Measure Area` | **Ukur Jarak** / **Ukur Area** | Measurement HUD | Teks judul HUD |
| `Layer Manager` | **Pengelola Layer** | Sheet Title | Teks header sheet |
| `SAVED TRACKS` | **RIWAYAT JEJAK** | Header Sub-Tab Track | Teks header |

---

## 10. UI & ERGONOMIC CONSTRAINTS

1. **Map Bottom Dock Layout (One-Thumb Target):**
   * Tinggi dock: `64 dp` (di atas Safe Area).
   * 4 tombol aksi terbagi rata:
     1. `LOKASI` (Width: 22%, Icon: `my_location`, Color: `White70`)
     2. `+ TITIK` (Width: 24%, Icon: `add_location_alt`, Color: `AmberAccent`)
     3. `+ POLIGON` (Width: 26%, Icon: `polyline`, Color: `TealAccent`)
     4. `TRACK` (Width: 28%, Dynamic: `MULAI JEJAK` Hijau / `JEDA` Orange / `BERHENTI` Merah)
2. **Touch Target Size:** Seluruh tombol pada Bottom Dock, Floating Tools, dan Top Bar memiliki minimum touch area **48 × 48 dp**.
3. **Penyelarasan Warna Tema (Theme Alignment):**
   * Background Shell: `Color(0xFF0F172A)` (Deep Slate).
   * Aksen Lapangan: Emerald Green (`#00E676`), Cyan/Teal (`#00E5FF`), Amber (`#FFD600`), Red (`#FF5252`).

---

## 11. ROUTE & NAVIGATION PRESERVATION STRATEGY

### Arsitektur Preservasi State di `lib/main.dart`:

```dart
// Konseptual (IndexedStack Navigation Shell)
IndexedStack(
  index: selectedIndex,
  children: const [
    MapScreen(),            // Tab 0: PETA (Canvas & Gestures preserved)
    DataHubScreen(),        // Tab 1: DATA (Unified Hub)
    GnssDashboardScreen(),  // Tab 2: GNSS (SkyView & Status)
    SettingsScreen(),       // Tab 3: PENGATURAN (Settings)
  ],
)
```

* **Preservasi State Peta:** Karena menggunakan `IndexedStack`, widget `FlutterMap` di `MapScreen` tidak di-dispose saat berpindah ke tab `DATA`, `GNSS`, atau `PENGATURAN`. Posisi kamera peta, rotasi peta, layer aktif, sesi digitasi aktif, dan overlay pengukuran tetap terjaga utuh.
* **Preservasi Tracking Latar Belakang:** Perekaman jejak dijalankan oleh `BackgroundTrackingService` pada isolat independen sehingga perpindahan rute dan UI tidak memengaruhi stream GNSS.

---

## 12. STATE & PROVIDER IMPACT ANALYSIS

| State / Provider | Pemilik (Owner) | Konsumen (Used By) | Dampak Phase 1 | Tingkat Risiko | Mitigasi |
|:---|:---|:---|:---|:---:|:---|
| `navigationTabIndexProvider` | `lib/main.dart` | Main Navigation Shell | Index disesuaikan 0..3 | Sangat Rendah | Nilai default tetap `0` (Map). |
| `mapReaderProvider` | `map_screen.dart` | `MapScreen`, `LayerManager` | Tidak ada perubahan | Nol | Provider tetap utuh. |
| `layerManagerProvider` | `layer_manager_provider.dart`| Map layers, `LayerManager` | Tidak ada perubahan | Nol | State tetap reaktif. |
| `importedLayersProvider` | `imported_layers_provider.dart`| Map layers, Data Hub | Digunakan di Data Hub | Rendah | Auto-refresh saat layer dimodifikasi. |
| `currentLocationProvider` | `map_screen.dart` | Map, GNSS, Navigation | Digunakan bersama | Nol | Single source of truth. |
| `trackingStatsProvider` | `tracking_providers.dart` | Bottom Dock, Top Bar | Terhubung ke Bottom Dock | Rendah | Pertahankan method start/pause/resume/stop. |
| `polygonMarkingProvider` | `polygon_marking_provider.dart`| Bottom Dock, Polygon HUD| Pemicu start dari Bottom Dock | Rendah | Session state terjaga di IndexedStack. |
| `measurementProvider` | `gis_providers.dart` | Floating FAB, Measure HUD | Pemicu dari Floating FAB | Rendah | Tidak tercampur dengan digitasi. |
| `gnssStatusProvider` | `gnss_providers.dart` | TopBar, `GnssDashboard` | Menjadi sumber data Tab 3 | Sangat Rendah | Stream otomatis aktif saat tab dibuka. |

---

## 13. FILE IMPACT ANALYSIS

### A. Berkas yang Dimodifikasi (Files to Modify)
1. `lib/main.dart`:
   * Memperbarui daftar 4 tab: `MapScreen`, `DataHubScreen`, `GnssDashboardScreen`, `SettingsScreen`.
   * Menstandarkan label BottomNavigationBar: *Peta*, *Data*, *GNSS*, *Pengaturan*.
2. `lib/features/map/presentation/screens/map_screen.dart`:
   * Menata ulang More Menu (mengurangi dari 10 item menjadi 4 item relevan).
   * Memperbarui hook aksi Bottom Dock.
3. `lib/features/map/presentation/widgets/map_bottom_action_bar.dart`:
   * Mengonfigurasi tombol *LOKASI*, *+ TITIK*, *+ POLIGON*, dan *TRACK* berstandar touch target 48dp.
4. `lib/features/settings/presentation/screens/settings_screen.dart`:
   * Menstandarkan teks label pengelompokan ke Bahasa Indonesia.

### B. Berkas Baru yang Direncanakan (Files to Create)
1. `lib/features/data_hub/presentation/screens/data_hub_screen.dart`:
   * Layar wadah *Unified Data Hub* yang menaungi 6 sub-tab (*Titik*, *Garis*, *Area*, *Track*, *Sensus AI*, *Layer Impor*) dengan mereutilisasi komponen list yang sudah ada.

### C. Berkas yang Dihapus (Files to Delete)
* **TIDAK ADA.** Seluruh file model, provider, dan view existing dipertahankan untuk mencegah regresi dependensi.

---

## 14. IMPLEMENTATION ORDER (URUTAN IMPLEMENTASI AMAN)

```text
LANGKAH 1: PEMBUATAN DATA HUB SHELL
  └── Buat `lib/features/data_hub/presentation/screens/data_hub_screen.dart`
  └── Susun Sub-Tab: Titik, Garis, Area, Track, Sensus AI, Layer Impor dengan mengintegrasikan widget existing.

LANGKAH 2: PENYESUAIAN MAIN NAVIGATION SHELL
  └── Edit `lib/main.dart` untuk mengarahkan 4 Tab Navigasi: Peta, Data, GNSS, Pengaturan.
  └── Verifikasi IndexedStack agar tidak memicu re-render atau reset state.

LANGKAH 3: TRANSFORMASI MAP BOTTOM DOCK
  └── Update `map_bottom_action_bar.dart` dengan 4 tombol ergonomis: LOKASI, + TITIK, + POLIGON, TRACK.
  └── Hubungkan tombol `+ POLIGON` langsung ke `polygonMarkingProvider`.

LANGKAH 4: PENYEDERHANAAN MORE MENU & FLOATING TOOLS
  └── Hapus item duplikat di More Menu pada `map_screen.dart`.
  └── Pastikan Floating Tool Pengukuran dan AI Cam berfungsi independen.

LANGKAH 5: STANDARDISASI TERMINOLOGI UI
  └── Sesuaikan string label antarmuka ke Bahasa Indonesia baku di Main Shell, Map Screen, dan Settings.

LANGKAH 6: VERIFIKASI REGRESI & PENGUJIAN MENYELURUH
  └── Jalankan seluruh skenario pengujian fungsional dan pelestarian state.
```

---

## 15. COMPREHENSIVE TESTING PLAN

```text
┌────────────────────────────────────────────────────────────────────────────┐
│ SKENARIO UJI FUNGSIONAL PHASE 1                                            │
├────────────────────────────────────────────────────────────────────────────┤
│ 1. Uji Navigasi Shell 4 Tab:                                               │
│    • Berpindah antar-tab Peta ──► Data ──► GNSS ──► Pengaturan ──► Peta.   │
│    • Kriteria Lolos: Transisi instan tanpa flickering atau error state.    │
│                                                                            │
│ 2. Uji Preservasi State Kamera Peta & Layer:                               │
│    • Buka layer GeoPDF/KML, zoom ke lokasi tertentu, pindah ke Tab Data,   │
│      kembali ke Tab Peta.                                                  │
│    • Kriteria Lolos: Bounding box, zoom level, dan layer tetap persis sama.│
│                                                                            │
│ 3. Uji Preservasi Sesi Tracking Latar Belakang:                            │
│    • Tekan MULAI JEJAK, berjalan, pindah ke Tab GNSS dan Tab Pengaturan,   │
│      kembali ke Tab Peta.                                                  │
│    • Kriteria Lolos: Perekaman tidak terputus, polyline jejak bertambah.   │
│                                                                            │
│ 4. Uji Preservasi Sesi Digitasi Poligon:                                   │
│    • Tekan + POLIGON, buat START dan CP-01, buka Tab Data, kembali ke Peta.│
│    • Kriteria Lolos: Vertex polygon dan PolygonMarkingHUD tetap aktif.     │
│                                                                            │
│ 5. Uji Akses Data Hub:                                                     │
│    • Buka masing-masing sub-tab (Titik, Garis, Area, Track, Sensus, Layer) │
│    • Kriteria Lolos: Seluruh data di SQLite tampil lengkap dengan metriknya.│
│                                                                            │
│ 6. Uji Ekspor & Kompatibilitas File:                                       │
│    • Ekspor track ke format GPX dan KML/KMZ dari sub-tab Track di Data Hub.│
│    • Kriteria Lolos: File ter-generate dan share intent OS terbuka normal. │
└────────────────────────────────────────────────────────────────────────────┘
```

---

## 16. REGRESSION RISK & MITIGATION

| Potensi Risiko | Penyebab Teknis | Dampak | Strategi Mitigasi |
|:---|:---|:---|:---|
| **Tracking berhenti saat pindah tab** | Dispose `TrackingStatsNotifier` | Kehilangan rekaman jejak | `BackgroundTrackingService` beroperasi pada service foreground independen; `IndexedStack` mencegah dispose widget. |
| **Kamera Peta reset ke posisi awal** | Rebuild `MapController` | Surveyor kehilangan fokus kerja | Pertahankan `_mapController` di dalam `StatefulWidget` `MapScreen` yang diisolasi oleh `IndexedStack`. |
| **Sesi Digitasi hilang saat cek data** | Reset `polygonMarkingProvider` | Surveyor harus mengulang gambar poligon | `polygonMarkingProvider` bersifat global Riverpod state dan tidak terpengaruh perpindahan tab. |
| **Konflik GNSS stream di Tab 3** | Duplikasi stream `Geolocator` | Konsumsi baterai melonjak | `GnssDashboardScreen` hanya mengonsumsi provider yang sudah ada (`gnssStatusProvider`). |

---

## 17. ACCEPTANCE CRITERIA (KRITERIA KELULUSAN PHASE 1)

1. [ ] **Bottom Navigation Bar** memiliki tepat 4 entri utama: **Peta**, **Data**, **GNSS**, **Pengaturan**.
2. [ ] **Peta** tetap menjadi layar utama (*default entry screen*).
3. [ ] **Preservasi State:** Posisi kamera peta, layer aktif, sesi digitasi poligon, dan sesi pengukuran tidak hilang saat berpindah tab.
4. [ ] **Tracking Latar Belakang:** Perekaman jejak GNSS terus berjalan lancar saat pengguna menjelajahi menu lain.
5. [ ] **Map Bottom Dock:** Memuat 4 tombol aksi cepat (*LOKASI*, *+ TITIK*, *+ POLIGON*, *TRACK*) dengan touch target minimum 48dp.
6. [ ] **Unified Data Hub (Tab DATA):** Mengintegrasikan 6 kategori data (*Titik*, *Garis*, *Area/Poligon*, *Track*, *Sensus AI*, *Layer Impor*) dalam satu layar terpadu.
7. [ ] **More Menu:** Berhasil dirampingkan menjadi maksimal 4 opsi tanpa menghilangkan fitur penting.
8. [ ] **Integritas Spasial:** Seluruh pembacaan MBTiles, GeoPDF, Shapefile ZIP, KML, KMZ, dan GeoJSON tetap berjalan normal.
9. [ ] **Ekspor:** Fitur ekspor track GPX/KML/KMZ tetap berfungsi dengan baik.
10. [ ] **Standardisasi Bahasa:** Seluruh label navigasi dan tombol utama menggunakan Bahasa Indonesia baku yang konsisten.

---

## 18. DEPENDENCIES

* **Dependensi Eksternal:** Tidak ada penambahan paket dependency baru pada `pubspec.yaml`.
* **Dependensi Database:** Menggunakan skema SQLite `tracks.db` (v9) dan `tree_mapping.db` (v1) existing tanpa migrasi database.
* **Dependensi Modul:** Reutilisasi penuh terhadap modul `lib/features/map/`, `lib/features/markers/`, `lib/features/tracking/`, `lib/features/gis/`, `lib/features/gnss/`, `lib/features/navigation/`, `lib/features/tree_mapping/`, dan `lib/features/settings/`.

---

## 19. OPEN QUESTIONS / DECISIONS REQUIRED

Sebelum eksekusi implementasi dimulai, berikut beberapa keputusan teknis yang perlu dikonfirmasi oleh Project Manager:

1. **Struktur Sub-Tab pada Data Hub:** Apakah sub-tab pada layar Data Hub lebih disukai menggunakan **Scrollable TabBar** (Titik, Garis, Area, Track, Sensus AI, Layer Impor) atau menggunakan **Category Cards Grid** di layar utama Data Hub?  
   *(Rekomendasi teknis: Scrollable TabBar dengan badge jumlah item untuk navigasi cepat).*
2. **Opsi Dialog `+ TITIK`:** Apakah saat tombol `+ TITIK` ditekan sebaiknya langsung membuka dialog *Quick Mark* (kamera + GPS) sebagai default dengan opsi switch ke *Waypoint Manual*, atau menampilkan *Action Sheet Selector*?  
   *(Rekomendasi teknis: Langsung buka Quick Mark dengan tombol opsi "Input Koordinat Manual" di dalam form).*

---

## 20. KESIMPULAN & STATUS AKHIR

Dokumen **Phase 1 IA & Menu Consolidation Implementation Plan** ini telah memetakan seluruh langkah teknis secara presisi, terukur, dan aman dari risiko regresi, siap dieksekusi begitu mendapat persetujuan resmi.

---
> [!IMPORTANT]
> **ATURAN EKSEKUSI TAHAP PLANNING:**  
> Seluruh perencanaan telah diselesaikan dalam mode **AUDIT + PLANNING ONLY**. Tidak ada kode sumber, file implementasi, antarmuka, skema database, maupun konfigurasi yang diubah.  
> **STOP. Menunggu persetujuan (approval) resmi dari Project Manager sebelum eksekusi pengkodean Phase 1 dimulai.**
