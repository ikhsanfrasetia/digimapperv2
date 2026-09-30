# OFFLINE-FIRST BASEMAP & MBTILES IMPLEMENTATION REPORT

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Implementation Date:** 2026-09-30  
**Status:** `IMPLEMENTATION COMPLETE — READY FOR PHYSICAL QA`  
**Reference Audit:** `OFFLINE_BASEMAP_AUDIT.md`  

---

## 1. Root Cause Analysis Summary

Berdasarkan audit teknis mendalam sebelumnya, ketiadaan basemap saat smartphone offline disebabkan oleh empat faktor utama:
1. **Hardcoded Online Fallback**: `mapReaderProvider` berstatus `null` secara default pada startup, sehingga `MapScreen` selalu mengeksekusi `TileLayer(urlTemplate: 'https://tile.openstreetmap.org/...')`. Saat offline, request HTTP gagal dan menghasilkan kanvas kosong / transparan.
2. **Ketiadaan Persistensi MBTiles**: Ketika pengguna memilih file `.mbtiles` melalui file picker, objek reader hanya disimpan pada in-memory state ephemeral. Saat aplikasi di-restart atau berpindah halaman/proyek, referensi MBTiles hilang dan kembali `null`.
3. **Ketiadaan Integrasi di Layer Manager**: UI Layer Manager hanya memiliki switch `showBaseMap` (on/off) tanpa opsi pemilihan sumber basemap (Online OSM vs Offline MBTiles) dan tanpa manajemen file MBTiles aktif.
4. **Ketiadaan Validasi & Safe Error Fallback**: Jika MBTiles korup atau tidak valid, aplikasi tidak memiliki mekanisme validasi tabel `tiles` dan format metadata.

---

## 2. Architecture Changes

Arsitektur basemap telah ditingkatkan menjadi **Offline-First & Project-Scoped Basemap System** tanpa merusak skema database inti maupun pipeline GNSS/Tracking.

```mermaid
flowchart TD
    subgraph UI Layer
        LMS[LayerManagerSheet]
        MS[MapScreen Canvas]
        MM[TreeMappingMiniMapWidget]
    end

    subgraph State Management [Riverpod Providers]
        BP[basemapProvider: BasemapNotifier]
        AP[activeProjectIdProvider]
        LMP[layerManagerProvider: LayerManagerNotifier]
    end

    subgraph Persistence
        SP[(SharedPreferences)]
        AppDoc[(App Storage: /basemaps/)]
    end

    subgraph MBTiles Engine
        MTR[MBTilesReader: SQLite Direct Read]
        TCM[TileCacheManager: LRU 200 Tiles]
        MTP[MBTilesTileProvider: TileProvider]
    end

    AP -->|Project Scoping| BP
    SP -->|Auto-Restore on Boot| BP
    BP -->|Active BasemapState| LMS
    BP -->|Active BasemapState| MS
    BP -->|Active BasemapState| MM

    BP -->|Validates & Opens| MTR
    MTR --> TCM
    TCM --> MTP
    MTP -->|Offline Render| MS
```

---

## 3. Files Changed / Created

| File Path | Type | Role & Description |
|---|---|---|
| [`lib/features/map/domain/models/basemap_state.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/models/basemap_state.dart) | **NEW** | Model data `BasemapState` dan enum `BasemapSourceType` (`onlineOsm`, `offlineMbtiles`, `none`). |
| [`lib/features/map/domain/providers/basemap_provider.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/providers/basemap_provider.dart) | **NEW** | `BasemapNotifier` & `basemapProvider` dengan persistent storage (SharedPreferences), auto-load, file copying, dan project isolation. |
| [`lib/features/map/data/mbtiles_reader.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/data/mbtiles_reader.dart) | **MODIFIED** | Peningkatan `MBTilesReader` dengan schema validation (`tiles` table check), parsing metadata (`bounds`, `minzoom`, `maxzoom`, `format`), dan safe error handling. |
| [`lib/features/map/presentation/widgets/layer_manager_sheet.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/layer_manager_sheet.dart) | **MODIFIED** | Menambahkan selector visual sumber Basemap (Online vs Offline), MBTiles card info, ganti file picker, dan routing import `.mbtiles`. |
| [`lib/features/map/presentation/screens/map_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart) | **MODIFIED** | Menghubungkan `TileLayer` dengan `basemapProvider`, auto-fit bounds MBTiles saat import, serta fallback aman tanpa request OSM jika offline. |
| [`lib/features/data_hub/presentation/screens/data_hub_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/data_hub/presentation/screens/data_hub_screen.dart) | **MODIFIED** | Integrasi import file `.mbtiles` dari Data Hub langsung ke `basemapProvider`. |
| [`lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart) | **MODIFIED** | Menghubungkan mini-map kamera sensus pohon dengan `basemapProvider` agar tetap menampilkan basemap saat sensus offline. |
| [`lib/features/map/domain/models/map_layer_state.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/models/map_layer_state.dart) | **MODIFIED** | Refactoring lint `prefer_if_null_operators` pada copyWith helper. |
| [`test/phase13_offline_basemap_test.dart`](file:///d:/Project_Apps/avenza_style/test/phase13_offline_basemap_test.dart) | **NEW** | Suite 10 automated unit & regression tests untuk arsitektur basemap offline. |

---

## 4. MBTiles Persistence Mechanism

1. **Penyimpanan File Fisik**:
   - Saat pengguna mengimpor file `.mbtiles` dari FilePicker (misal dari folder Downloads atau SD card), file disalin secara aman ke direktori internal aplikasi: `<appDocumentsDir>/basemaps/<timestamp>_<filename>.mbtiles`.
   - Hal ini mencegah hilangnya akses file jika file di folder Downloads dipindahkan/dihapus oleh pengguna.
2. **Penyimpanan Referensi**:
   - Path file MBTiles dan preferensi sumber basemap disimpan ke `SharedPreferences` menggunakan key:
     - `basemap_source_type_<projectId>` (dan fallback global `basemap_source_type_global`)
     - `basemap_mbtiles_path_<projectId>` (dan fallback global `basemap_mbtiles_path_global`)
3. **Siklus Hidup (Lifecycle) Booting**:
   - Saat aplikasi dibuka kembali (cold start), `BasemapNotifier` membaca path tersimpan dari `SharedPreferences`.
   - Jika file ada pada disk, `MBTilesReader` dibuka secara otomatis dan metadata/bounds di-parse ke RAM. Pengguna tidak perlu melakukan import ulang.

---

## 5. Basemap Selection in Layer Manager

Pada `LayerManagerSheet`, section `BASE MAP` kini menyediakan:
1. **Master Toggle**: Menampilkan atau menyembunyikan basemap (`showBaseMap: true/false`).
2. **Opacity Slider**: Mengatur transparansi basemap (20% - 100%).
3. **Sumber Peta Dasar (Basemap Selector)**:
   - **🟢 Online (OSM)**: Menggunakan OpenStreetMap HTTP tiles ketika terhubung ke internet.
   - **🔵 Offline (MBTiles)**: Menggunakan raster tiles lokal dari file MBTiles.
4. **Informasi & Kontrol MBTiles**:
   - Jika file MBTiles aktif: Menampilkan nama file, ukuran file format KB/MB, zoom level range (`Zoom: 10 - 19`), dan format citra (`PNG/JPG`), serta tombol **"Ganti File"** dan **"Hapus"**.
   - Jika belum ada MBTiles: Menampilkan banner informatif kuning serta tombol **"Pilih / Impor File .mbtiles"**.

---

## 6. Online Behavior

- Saat mode **Online (OSM)** dipilih:
  - `MapScreen` merender `TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', ...)` seperti arsitektur sebelumnya.
  - Pengguna dapat beralih ke mode Offline MBTiles kapan saja melalui Layer Manager.

---

## 7. Offline Behavior

- Saat mode **Offline (MBTiles)** dipilih dan file MBTiles aktif:
  - `MapScreen` merender `TileLayer(tileProvider: MBTilesTileProvider(reader), maxZoom: maxZoom, minZoom: minZoom)`.
  - **Sama sekali tidak ada HTTP request yang dikirimkan ke internet**. Seluruh tile dibaca dari database SQLite lokal via formula konversi TMS `y_tms = (2^z - 1) - y_xyz`.
  - Hardware GPS/GNSS, tracking recorder, waypoint, field marking, garis, poligon, dan GeoPDF overlay tetap beroperasi 100% lokal.
- Saat mode **Offline (MBTiles)** dipilih namun belum ada file MBTiles:
  - `MapScreen` merender `const SizedBox.shrink()` (tidak memicu network request timeout), dan Layer Manager menampilkan status bahwa offline basemap belum dipilih.

---

## 8. Error Handling & Validation

1. **Validasi File & Skema SQLite**:
   - `MBTilesReader.open()` memverifikasi keberadaan tabel/view `tiles` di SQLite database. Jika file SQLite bukan format MBTiles, melempar `FormatException` yang user-readable ("File SQLite bukan format MBTiles yang valid").
2. **File Missing / Corrupted**:
   - Jika file tidak ditemukan atau korup, `BasemapNotifier` menangkap exception, menyetel pesan error pada state, dan tidak menyebabkan aplikasi crash.
3. **Missing Tile Coordinates**:
   - Jika zoom level atau koordinat tile di luar jangkauan MBTiles, `MBTilesReader.getTile()` mengembalikan `null`, dan `MBTileImage` mengembalikan tile transparan tanpa mengganggu rendering layer lainnya.

---

## 9. Project Isolation Compliance

- Sesuai dengan arsitektur Phase 2:
  - `basemapProvider` mengamati `activeProjectIdProvider`.
  - Preferensi basemap dan path MBTiles diisolasi per-proyek (`basemap_source_type_<projectId>` dan `basemap_mbtiles_path_<projectId>`).
  - Ketika pengguna berpindah dari Proyek Alpha ke Proyek Beta, Riverpod meregenerasi notifier dan mengaktifkan basemap yang sesuai dengan Proyek Beta.

---

## 10. Automated Test Results

Test suite baru [`test/phase13_offline_basemap_test.dart`](file:///d:/Project_Apps/avenza_style/test/phase13_offline_basemap_test.dart) memvalidasi 10 skenario wajib:

| Test ID | Skenario Pengujian | Hasil |
|---|---|---|
| **TEST 01** | Default basemap state initializes as online OSM without crashing | **PASS** ✅ |
| **TEST 02** | MBTiles selection, opening, metadata parsing, and TMS query | **PASS** ✅ |
| **TEST 03** | MBTiles persistence saves active path and source in SharedPreferences | **PASS** ✅ |
| **TEST 04** | App restart / reload simulation automatically restores saved MBTiles | **PASS** ✅ |
| **TEST 05** | Offline mode selection activates MBTilesTileProvider with LRU Cache | **PASS** ✅ |
| **TEST 06** | Offline + no MBTiles renders safe fallback without crashing | **PASS** ✅ |
| **TEST 07** | Online mode toggles back to OSM cleanly | **PASS** ✅ |
| **TEST 08** | Invalid MBTiles (corrupted or missing "tiles" table) handled safely | **PASS** ✅ |
| **TEST 09** | Project Isolation ensures Basemap settings stay scoped to active project | **PASS** ✅ |
| **TEST 10** | Tracking engine and GPS models run seamlessly alongside Basemap | **PASS** ✅ |

**Total:** 10 Passed, 0 Failed.

---

## 11. Code Analysis (`flutter analyze`)

Hasil analisis statis pada seluruh modul `lib/features/map/` dan file pengujian:
```text
Analyzing 2 items...
No issues found! (ran in 3.9s)
```
- **0 Errors**
- **0 Warnings**
- **0 Lint Issues**

---

## 12. APK Build Verification

Kompilasi build biner Android:
```text
Running Gradle task 'assembleDebug'...                             85.3s
√ Built build\app\outputs\flutter-apk\app-debug.apk
```
- **Status:** `BUILD SUCCESSFUL`
- **Output Artifact:** `build\app\outputs\flutter-apk\app-debug.apk`

---

## 13. Known Limitations

1. **Raster Only**: `MBTilesReader` saat ini dikhususkan untuk raster tiles (PNG, JPG, WEBP). MBTiles berbasis vector Mapbox PBF (protobuf) membutuhkan vector tile renderer khusus.
2. **Kapasitas Penyimpanan**: File MBTiles citra satelit resolusi tinggi level perkebunan dapat berukuran 100MB - 1GB+. Aplikasi menyalin file ke app storage untuk menjamin ketersediaan permanen.

---

## 14. Physical QA Checklist (Field Protocol)

| Step | Aksi Pengujian Lapangan | Hasil yang Diharapkan | Status QA |
|---|---|---|---|
| **QA-OFFLINE-01** | Buka aplikasi saat online, masuk Layer Manager, impor file `.mbtiles`. | File terbaca, muncul nama file & ukuran di MBTiles card, basemap berganti ke citra offline. | 🔲 Ready for QA |
| **QA-OFFLINE-02** | Tutup paksa aplikasi (Kill Task / Force Stop), lalu buka kembali. | MBTiles tetap aktif sebagai basemap tanpa perlu memilih file ulang. | 🔲 Ready for QA |
| **QA-OFFLINE-03** | Aktifkan Airplane Mode (Matikan WiFi & Mobile Data), buka MapScreen. | Basemap MBTiles tampil jernih, zoom in/out lancar tanpa koneksi internet. | 🔲 Ready for QA |
| **QA-OFFLINE-04** | Saat Airplane Mode aktif, tekan tombol "Mulai Rekam Track". | GPS / GNSS merekam koordinat dengan akurat di atas basemap offline. | 🔲 Ready for QA |
| **QA-OFFLINE-05** | Ambil titik Waypoint / Field Marking di tengah area perkebunan. | Marker tersimpan di database lokal dan tampil tepat di atas basemap offline. | 🔲 Ready for QA |
| **QA-OFFLINE-06** | Buka Layer Manager, tampilkan batas blok perkebunan (GeoJSON / KML). | Poligon vektor blok sejajar presisi di atas citra satelit MBTiles. | 🔲 Ready for QA |
| **QA-OFFLINE-07** | Matikan Airplane Mode (Online), switch sumber ke "Online (OSM)". | Basemap beralih ke OpenStreetMap secara lancar. | 🔲 Ready for QA |
| **QA-OFFLINE-08** | Switch kembali ke "Offline (MBTiles)". | Basemap offline kembali aktif seketika dari file lokal. | 🔲 Ready for QA |

---

**FINAL STATUS:**  
`IMPLEMENTATION COMPLETE — READY FOR PHYSICAL QA`
