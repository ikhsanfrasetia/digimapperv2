# OFFLINE MAP DOWNLOAD IMPLEMENTATION REPORT

**Feature:** Offline Map Download → Local MBTiles Pipeline  
**Application:** DigiMapper (Mobile GIS & Field Mapping)  
**Date:** September 30, 2026  
**Status:** **IMPLEMENTATION COMPLETE — READY FOR PHYSICAL QA**  

---

## 1. Summary
Fitur **Offline Map Download** telah diimplementasikan secara penuh pada DigiMapper. Fitur ini memungkinkan surveyor/pengguna memilih area survei (berdasarkan *bounding box / viewport* peta aktif), memilih rentang zoom detail, melihat estimasi jumlah tile dan estimasi ukuran storage secara *real-time*, mengunduh raster tile secara konkuren (*concurrency pool* dengan *rate limiting* dan *exponential backoff*), menyusunnya menjadi file **SQLite `.mbtiles` v1.3** standar industri, dan secara otomatis mendaftarkannya ke dalam `BasemapProvider` dengan isolasi proyek (*project-scoped*).

Semua format dan penyimpanan offline tetap mempertahankan **MBTiles** sebagai *storage engine* utama, kompatibel 100% dengan `MBTilesReader` dan `MBTilesTileProvider` yang sudah ada, tanpa merusak schema `tracks.db`, dan tanpa melakukan *bulk request* ke `tile.openstreetmap.org`.

---

## 2. Architecture Implemented

```
+-----------------------------------------------------------------------------------+
|                                  DIGIMAPPER UI                                    |
|  [MapScreen Viewport] ---> [OfflineMapDownloadDialog] ---> [DownloadProgressSheet]|
|                                  |                                                |
|                                  v                                                |
|                   [MapDownloadNotifier (Riverpod)]                                |
+----------------------------------+------------------------------------------------+
                                   |
                                   v
+-----------------------------------------------------------------------------------+
|                             MAP DOWNLOAD ENGINE                                   |
|  1. TileMathService: Lat/Lon <-> Tile X/Y, Tile Estimations, Area in Ha           |
|  2. TileSourceConfig: DownloadableTileSource (MapTiler, OpenTopoMap, Custom XYZ)   |
|  3. MapDownloadService: Concurrency Pool (4 workers), 25ms delay, 3x Retry        |
|  4. Pause / Resume / Cancel with cancellation-safe cleanup                        |
+----------------------------------+------------------------------------------------+
                                   |
                                   v (Batch inserts with XYZ -> TMS conversion)
+-----------------------------------------------------------------------------------+
|                              MBTILES BUILDER                                      |
|  - Native SQLite (sqflite / sqflite_common_ffi)                                   |
|  - Creates metadata & tiles schema                                                |
|  - Writes to temporary *.mbtiles.tmp                                              |
|  - Atomic commit & rename to /basemaps/project_<id>_<timestamp>_<name>.mbtiles    |
+----------------------------------+------------------------------------------------+
                                   |
                                   v
+-----------------------------------------------------------------------------------+
|                        REGISTRY & BASEMAP PROVIDER                                |
|  - OfflineBasemapRegistry (/basemaps/basemap_meta_index.json)                     |
|  - Project Isolation via activeProjectId                                         |
|  - BasemapProvider: registers, activates, and auto-restores on cold restart       |
+----------------------------------+------------------------------------------------+
                                   |
                                   v
+-----------------------------------------------------------------------------------+
|                             OFFLINE MAP CANVAS                                    |
|  MBTilesReader ---> MBTilesTileProvider (LRU Tile Cache) ---> FlutterMap Canvas   |
|  Overlays: GPS, Tracking Line, Waypoint, Line, Polygon, GeoPDF, AI Tree Marker    |
+-----------------------------------------------------------------------------------+
```

---

## 3. Files Changed
1. [`lib/features/map/domain/models/basemap_state.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/models/basemap_state.dart) — Ditambahkan `projectOfflineMaps` list dan helper `hasActiveMbtiles`.
2. [`lib/features/map/domain/providers/basemap_provider.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/providers/basemap_provider.dart) — Ditambahkan integrasi `OfflineBasemapRegistry`, `selectOfflineBasemap()`, `deleteOfflineBasemap()`, dan `reloadProjectOfflineMaps()`.
3. [`lib/features/map/presentation/widgets/layer_manager_sheet.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/layer_manager_sheet.dart) — Ditambahkan kontrol unduh peta offline, indikator job aktif, dan katalog daftar peta offline per proyek dengan seleksi radio & tombol hapus.
4. [`lib/features/map/presentation/screens/map_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart) — Ditambahkan menu *Unduh Peta Offline (MBTiles)* dan *Kelola Layer & Basemap* pada menu top bar.

---

## 4. New Classes / Services
1. [`TileMathService`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/services/tile_math_service.dart): Layanan matematika Web Mercator (Spherical Mercator EPSG:3857), konversi lat/lon ke Tile X/Y/Z, kalkulasi tile bounds, estimasi jumlah tile, estimasi ukuran file, dan luas area (Hektar).
2. [`DownloadableTileSource` & `TileSourceConfig`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/models/tile_source_config.dart): Abstraksi sumber tile raster resmi dengan preset (MapTiler Satellite Hybrid, MapTiler Topo Outdoors, OpenTopoMap, Custom Server GIS) tanpa hardcoded credentials.
3. [`MBTilesBuilder`](file:///d:/Project_Apps/avenza_style/lib/features/map/data/mbtiles_builder.dart): Native SQLite MBTiles v1.3 builder, pembuatan tabel `metadata` dan `tiles`, konversi koordinat XYZ ke TMS (`y_tms = 2^z - 1 - y`), batch transaction inserts, atomic rename (`*.tmp` -> `.mbtiles`), dan safe abort/cleanup.
4. [`OfflineBasemapMeta`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/models/offline_basemap_meta.dart): Model metadata basemap offline (id, projectId, name, source, filePath, bounds, minZoom, maxZoom, tileCount, fileSize, createdAt).
5. [`OfflineDownloadJob`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/models/offline_download_job.dart): Model state & progres unduhan (status, totalTiles, downloadedTiles, failedTiles, bytesWritten, progressPercentage, formattedBytes).
6. [`OfflineBasemapRegistry`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/services/offline_basemap_registry.dart): Manajemen katalog metadata offline basemap berbasis file JSON (`/basemaps/basemap_meta_index.json`) dengan isolasi proyek tanpa migration ke `tracks.db`.
7. [`MapDownloadService`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/services/map_download_service.dart): Mesin unduh tile multi-threaded (worker pool 4 thread, rate limiting 25ms delay, 3x exponential backoff, pause, resume, cancel, dan HTTP error handling).
8. [`mapDownloadProvider`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/providers/map_download_provider.dart): Riverpod StateNotifierProvider untuk orkestrasi unduhan dan auto-registrasi ke `basemapProvider`.
9. [`OfflineMapDownloadDialog`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/offline_map_download_dialog.dart): Dialog pemilihan area viewport, provider, rentang zoom slider, live estimation card (tile count, disk size, area Ha), dan konfirmasi unduhan.
10. [`DownloadProgressSheet`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/download_progress_sheet.dart): Modal bottom sheet real-time progres unduhan dengan bar persentase, penghitung tile berhasil/gagal, ukuran data, serta kontrol Pause, Resume, dan Batal.

---

## 5. Provider / Source Used
Sesuai kepatuhan kebijakan (Policy Compliance):
- **Bukan `tile.openstreetmap.org`**: Aplikasi TIDAK menggunakan `tile.openstreetmap.org` untuk pengunduhan massal (bulk download/prefetch).
- **Abstraksi Multi-Provider**: Menggunakan interface `DownloadableTileSource` yang mendukung:
  1. *MapTiler Satellite Hybrid* (`https://api.maptiler.com/maps/hybrid/{z}/{x}/{y}.jpg`)
  2. *MapTiler Topo Outdoors* (`https://api.maptiler.com/maps/outdoor-v2/{z}/{x}/{y}.png`)
  3. *OpenTopoMap* (`https://a.tile.opentopomap.org/{z}/{x}/{y}.png`)
  4. *Custom Server GIS / Enterprise Tile Server* (XYZ template)

---

## 6. MBTiles Output Verification
- Output file berupa database SQLite standar spesifikasi MBTiles v1.3.
- Tabel `metadata` memuat: `name`, `type`, `version`, `description`, `format`, `minzoom`, `maxzoom`, `bounds`, `attribution`.
- Tabel `tiles` memiliki index `(zoom_level, tile_column, tile_row)`.
- Konversi koordinat: Tile Y XYZ dikonversi ke format TMS saat penyimpanan (`y_tms = (2^z - 1) - y_xyz`).
- Kompatibilitas pembacaan: Diverifikasi 100% menggunakan `MBTilesReader` bawaan aplikasi; pengujian unit membuktikan seluruh tile terbaca kembali dengan koordinat XYZ yang identik.

---

## 7. Download Engine
- **Worker Pool**: 4 worker asinkron paralel.
- **Rate Limiting**: Jeda 25ms antar request untuk menjaga stabilitas jaringan dan mencegah throttling.
- **Exponential Backoff**: Retry otomatis hingga 3 kali dengan backoff bertingkat (500ms, 1000ms, 2000ms).
- **Error Handling**: Menangani status HTTP 404 (tile tidak ada), 429 (rate limit), socket timeout, dan disk error secara elegan tanpa crash.
- **Kontrol Pengguna**: Dukungan penuh untuk *Pause*, *Resume*, dan *Cancel*. Saat dibatalkan, file sementara `*.mbtiles.tmp` langsung dihapus secara bersih.

---

## 8. Persistence
- Direktori penyimpanan: `<AppDocumentsDir>/basemaps/`.
- Penamaan file aman: `<projectId>_<timestamp>_<sanitized_name>.mbtiles`.
- Metadata disimpan pada: `<AppDocumentsDir>/basemaps/basemap_meta_index.json`.
- State preferensi aktif disimpan di `SharedPreferences` (`basemap_active_path_<projectId>` dan `basemap_source_type_<projectId>`).
- Database `tracks.db` sama sekali tidak diubah schemanya (Zero Migration Risk).

---

## 9. Project Isolation
- Setiap basemap yang diunduh atau diimpor terasosiasi secara ketat dengan `activeProjectId`.
- `OfflineBasemapRegistry.getByProject(projectId)` hanya mengembalikan daftar peta milik proyek yang sedang aktif.
- Saat berganti proyek (*switch project*), daftar peta offline pada `LayerManagerSheet` dan basemap aktif berganti secara otomatis ke konfigurasi proyek tujuan tanpa ada kebocoran lintas proyek.

---

## 10. Map Canvas Integration
- Peta offline yang aktif dirender melalui `MBTilesReader` → `MBTilesTileProvider` (didukung cache in-memory 512-tile LRU).
- Ketika basemap offline aktif, seluruh layer GIS, GPS marker, tracking line, poligon marking, dan AI tree detection marker tetap tampil di atas basemap dengan urutan layer yang benar.
- Saat offline tanpa koneksi internet dan tanpa MBTiles aktif, canvas merender *safe empty background* tanpa melakukan HTTP retry berulang atau mengalami crash.

---

## 11. Automated Tests
Dibuat test suite terdedikasi: [`test/phase14_offline_map_download_test.dart`](file:///d:/Project_Apps/avenza_style/test/phase14_offline_map_download_test.dart)

| No | Test Case | Status |
|---|---|:---:|
| 1 | `TileMathService`: konversi lon2tileX & lat2tileY matematis presisi | **PASS** |
| 2 | `TileMathService`: kalkulasi koordinat tile bounds mencakup rentang zoom | **PASS** |
| 3 | `TileMathService`: estimasi jumlah tile dan ukuran storage konsisten | **PASS** |
| 4 | `TileMathService`: kalkulasi luas area dalam Hektar akurat | **PASS** |
| 5 | `TileSourceConfig`: tidak menggunakan URL raw openstreetmap.org untuk bulk download | **PASS** |
| 6 | `TileSourceConfig`: konstruksi URL template getTileUrl(z, x, y) presisi | **PASS** |
| 7 | `MBTilesBuilder`: membuat file SQLite MBTiles valid & terbaca oleh `MBTilesReader` | **PASS** |
| 8 | `MBTilesBuilder`: pembersihan file sementara `*.tmp` saat pembatalan | **PASS** |
| 9 | `OfflineBasemapRegistry`: registrasi & isolasi metadata per `projectId` | **PASS** |
| 10 | `OfflineBasemapRegistry`: penghapusan basemap menghapus metadata & file fisik di disk | **PASS** |
| 11 | `OfflineBasemapRegistry`: persistensi index JSON dan pemulihan saat cold restart | **PASS** |
| 12 | `MapDownloadService`: kontrol state pause, resume, cancel berjalan aman | **PASS** |
| 13 | `MapDownloadService`: end-to-end download dari server lokal, build MBTiles, & registrasi | **PASS** |

Hasil: **13 / 13 PASS (100%)**

---

## 12. Regression Tests
Seluruh test suite existing dijalankan:
- `test/phase13_offline_basemap_test.dart` (10/10 Tests) — **PASS**
- `test/phase2c_project_isolation_test.dart` (7/7 Tests) — **PASS**
- `test/phase3d_advanced_gis_test.dart` — **PASS**
- `test/tracking_phase1_test.dart` — **PASS**

Hasil: **0 REGRESSION**

---

## 13. Flutter Analyze
Perintah: `flutter analyze lib/`  
Hasil: **0 Errors / 0 Warnings baru** (42 info lint/deprecations umum pada UI lama).

---

## 14. APK Build
Perintah: `flutter build apk --debug`  
Hasil: **SUCCESS (Built build\app\outputs\flutter-apk\app-debug.apk in 19.7s)**

---

## 15. Known Limitations
1. Kecepatan download bergantung pada bandwidth jaringan dan responsivitas server penyedia tile.
2. Area download yang sangat luas (>15.000 tile) akan memicu peringatan pada dialog untuk menyarankan surveyor mempersempit area atau rentang zoom agar efisien.

---

## 16. Physical QA Checklist
Siap untuk diuji pada perangkat fisik oleh tim QA/PM:

- [ ] 1. Buka aplikasi dalam keadaan online, pastikan basemap online (OSM) tampil.
- [ ] 2. Buka menu peta top bar atau *Layer Manager* → Pilih *Unduh Peta Offline*.
- [ ] 3. Periksa tampilan nama peta, pilihan provider raster, dan area viewport.
- [ ] 4. Geser rentang zoom (misal z12 - z15), verifikasi estimasi jumlah tile dan ukuran storage berubah secara dinamis.
- [ ] 5. Tekan *Mulai Unduh*, periksa *Download Progress Sheet* muncul dan progres berjalan (persentase & counter tile bertambah).
- [ ] 6. Uji tombol *Pause* (unduhan terhenti sementara), lalu tekan *Lanjutkan* (unduhan berlanjut).
- [ ] 7. Tunggu hingga unduhan selesai 100%, verifikasi peta otomatis terpasang sebagai basemap offline aktif.
- [ ] 8. Tutup aplikasi secara paksa (*kill app*), lalu buka kembali (*cold restart*).
- [ ] 9. Aktifkan *Airplane Mode* (offline total tanpa internet).
- [ ] 10. Geser dan zoom peta pada area yang telah diunduh, pastikan gambar tile tampil jelas dari MBTiles lokal.
- [ ] 11. Mulai *Tracking GPS*, berjalan beberapa meter, pastikan garis tracking dan penanda lokasi tetap tampil di atas basemap.
- [ ] 12. Tambahkan Waypoint / Poligon marking, pastikan geometri GIS tetap terlihat di atas basemap.
- [ ] 13. Buka *Project Selector*, ganti ke Proyek B. Pastikan peta offline Proyek A tidak muncul pada Proyek B (*project isolation*).
- [ ] 14. Buka *Layer Manager* pada Proyek A, hapus salah satu peta offline yang tidak digunakan, pastikan file fisik terhapus dan state tetap konsisten.

---

**FINAL STATUS:**  
**IMPLEMENTATION COMPLETE — READY FOR PHYSICAL QA**
