# AUDIT OFFLINE BASEMAP & MBTILES PIPELINE — READ ONLY
**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Inspection Date:** 2026-09-30  
**Audit Type:** Technical Architecture, Data Pipeline, & Root-Cause Analysis (Strictly Read-Only)  
**Status:** `AUDIT COMPLETE — AWAITING PM APPROVAL`

---

## 1. Executive Summary

### The Issue
Saat smartphone/perangkat berada di lapangan tanpa koneksi internet (offline):
- **Hardware GNSS & GPS tracking** tetap berfungsi normal (stream koordinat independen dari seluler).
- **Fitur offline lainnya** (rekam track, waypoint, field marking, digitasi poligon/garis, impor GeoJSON/KML/GeoPDF) tetap berfungsi normal.
- **Namun Basemap / Peta Utama tidak tampil (blank canvas / transparan)**.

### Primary Root Cause
1. **Default Source Hardcoded to Online OSM with No Auto-Initialization of MBTiles**:
   Pada [`MapScreen`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L47), state `mapReaderProvider` diinisialisasi dengan nilai `null`. Oleh karena itu, percabangan basemap pada [`MapScreen`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L458-L463) secara default selalu mengeksekusi `TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png')`.
2. **Ketiadaan Dataset MBTiles Lokal (Asset / Seed / Storage)**:
   Tidak terdapat file `.mbtiles` di dalam folder `assets/`, direktori aplikasi, maupun seeding otomatis saat startup.
3. **Ketiadaan Mekanisme Persistensi & Auto-Fallback**:
   Bahkan jika pengguna memuat file `.mbtiles` melalui file picker (`_pickMap()`), path MBTiles reader tersebut hanya disimpan dalam ephemeral in-memory state (`mapReaderProvider`), tanpa persistensi ke SQLite database (`TrackDatabase`) atau SharedPreferences. Saat aplikasi ditutup atau berganti halaman/proyek, referensi MBTiles hilang dan kembali `null`.
4. **Ketiadaan Integrasi MBTiles pada Layer Manager**:
   [`LayerManagerSheet`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/layer_manager_sheet.dart#L86-L92) hanya menyediakan toggle `showBaseMap` (on/off) dan slider `opacity`, tanpa kontrol pemilihan sumber basemap (Online OSM vs Local MBTiles), tanpa daftar MBTiles yang terpasang, dan tanpa indikator status koneksi/offline.

---

## 2. Current Basemap Architecture

### Pipeline Diagram
```mermaid
flowchart TD
    AppStart[App Startup / MapScreen] --> InitReader[mapReaderProvider == null]
    InitReader --> BuildMap[FlutterMap Canvas Build]
    
    BuildMap --> CheckReader{reader != null?}
    
    CheckReader -- YES --> MBTilesLayer[TileLayer: MBTilesTileProvider]
    MBTilesLayer --> MBTileImage[MBTileImage._loadAsync]
    MBTileImage --> MemCacheCheck{In-Memory Cache hit?}
    MemCacheCheck -- YES --> ReturnCachedBytes[Decode Cached Uint8List]
    MemCacheCheck -- NO --> SQLiteQuery[MBTilesReader.getTile: SQLite Query]
    SQLiteQuery --> TMSConversion[y_tms = 2^z - 1 - y_xyz]
    TMSConversion --> QueryDB[SELECT tile_data FROM tiles]
    QueryDB --> ReturnTile[Decode Raster Image]
    
    CheckReader -- NO --> OSMLayer[TileLayer: OpenStreetMap HTTP]
    OSMLayer --> HTTPReq[Network Request to tile.openstreetmap.org]
    HTTPReq --> NetCheck{Internet Available?}
    NetCheck -- ONLINE --> RenderOSM[Render OSM Raster Tiles]
    NetCheck -- OFFLINE --> TimeoutSocketErr[SocketException / Silent Tile Drop]
    TimeoutSocketErr --> BlankGrid[Canvas Basemap Kosong / Blank]
```

### Trace Sumber Basemap Aktual di `MapScreen`
Berdasarkan file [`lib/features/map/presentation/screens/map_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L455-L491):
```dart
// Base Map Layer (Lines 455-464)
if (layerState.showBaseMap)
  Opacity(
    opacity: layerState.baseMapOpacity,
    child: reader != null
        ? TileLayer(tileProvider: MBTilesTileProvider(reader), maxZoom: 22)
        : TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.example.geotrack',
          ),
  ),

// Terrain: Hillshade Shaded Relief Layer (Lines 467-480)
if (layerState.showHillshade)
  Opacity(
    opacity: layerState.hillshadeOpacity,
    child: TileLayer(
      urlTemplate: 'https://tiles.wmflabs.org/hillshading/{z}/{x}/{y}.png',
      userAgentPackageName: 'com.example.geotrack',
      tileBuilder: (context, tileWidget, tile) {
        return ColorFiltered(
          colorFilter: const ColorFilter.mode(Colors.black38, BlendMode.dstOut),
          child: tileWidget,
        );
      },
    ),
  ),

// Terrain: Elevation Contours (Lines 483-490)
if (layerState.showContour5m || layerState.showContour10m)
  Opacity(
    opacity: layerState.contourOpacity,
    child: TileLayer(
      urlTemplate: 'https://a.tile.opentopomap.org/{z}/{x}/{y}.png',
      userAgentPackageName: 'com.example.geotrack',
    ),
  ),
```

---

## 3. Online Tile Source Audit

| Parameter | Current Code Value | File & Line |
|---|---|---|
| **Base URL** | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | [`map_screen.dart:461`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L461) |
| **Terrain Hillshade URL** | `https://tiles.wmflabs.org/hillshading/{z}/{x}/{y}.png` | [`map_screen.dart:471`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L471) |
| **Terrain Contour URL** | `https://a.tile.opentopomap.org/{z}/{x}/{y}.png` | [`map_screen.dart:487`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L487) |
| **AI Tree Mini-Map URL** | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | [`tree_mapping_mini_map_widget.dart:98`](file:///d:/Project_Apps/avenza_style/lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart#L98) |
| **AI Tree Session Map URL** | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | [`tree_mapping_session_screen.dart:684`](file:///d:/Project_Apps/avenza_style/lib/features/tree_mapping/presentation/screens/tree_mapping_session_screen.dart#L684) |
| **AI Tree History Map URL** | `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | [`tree_mapping_history_map_screen.dart:133`](file:///d:/Project_Apps/avenza_style/lib/features/tree_mapping/presentation/screens/tree_mapping_history_map_screen.dart#L133) |
| **User Agent** | `com.example.geotrack` | Seluruh TileLayer |
| **Behavior Saat Offline** | HTTP client timeout / SocketException. Tidak ada local fallback. | Canvas basemap kosong |

---

## 4. MBTiles Architecture & Pipeline Audit

Kode implementasi engine MBTiles berada pada 3 file utama:

### 1. `MBTilesReader` ([`lib/features/map/data/mbtiles_reader.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/data/mbtiles_reader.dart))
- **Database Connection**: `openDatabase(path, readOnly: true)`
- **Kalkulasi Koordinat TMS**:
  ```dart
  final int yTms = (pow(2, z).toInt() - 1) - y;
  ```
  *(Formula konversi koordinat XYZ standard ke TMS MBTiles `y_tms = 2^z - 1 - y` sudah benar).*
- **Query Tile Data**:
  ```sql
  SELECT tile_data FROM tiles WHERE zoom_level = ? AND tile_column = ? AND tile_row = ?
  ```
- **Metadata Query**:
  ```sql
  SELECT * FROM metadata
  ```

### 2. `TileCacheManager` ([`lib/features/map/data/tile_cache_manager.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/data/tile_cache_manager.dart))
- Struktur: In-memory `LinkedHashMap<String, Uint8List>` (LRU Cache).
- Batas maksimal: 200 tiles.
- **Keterbatasan**: Cache ini hanya aktif di RAM untuk session MBTiles aktif, **tidak menyimpan HTTP tiles OSM** dan **hilang saat aplikasi ditutup**.

### 3. `MBTilesTileProvider` & `MBTileImage` ([`lib/features/map/presentation/widgets/mbtiles_tile_provider.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/mbtiles_tile_provider.dart))
- Mengimplementasikan `TileProvider` dari library `flutter_map 8.3.0`.
- Membaca raw bytes dari `TileCacheManager` / `MBTilesReader`.
- Melakukan decode ke GPU texture via `ui.ImmutableBuffer.fromUint8List(data)`.
- Jika tile tidak ditemukan (`data == null`), melempar `Exception('Tile not found')` yang ditangkap secara internal oleh Flutter framework `ImageProvider`.

---

## 5. MBTiles Runtime & Device State Audit

| Check Point | Status | Bukti Kode / Sistem |
|---|---|---|
| **File `.mbtiles` lokal pada project** | **TIDAK ADA (0 File)** | Pencarian `*.mbtiles` pada root repo menghasilkan 0 file. |
| **Seed / Default Asset MBTiles** | **TIDAK ADA** | [`pubspec.yaml`](file:///d:/Project_Apps/avenza_style/pubspec.yaml#L83-L86) hanya mendaftarkan `assets/models/`, `assets/test_image.jpg`, `assets/branding/`. |
| **Auto-load MBTiles saat startup** | **TIDAK ADA** | [`mapReaderProvider`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L47) bernilai `null` secara default. |
| **MBTiles Registry / Storage Path di DB** | **TIDAK ADA** | Tabel `imported_layers` pada [`TrackDatabase`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/data/track_database.dart#L201-L225) hanya memproses vector (`kml`, `kmz`, `geojson`, `shp`) dan raster single-page `geopdf`. Ekstensi `.mbtiles` tidak dimasukkan ke dalam tabel database. |
| **Persistensi Pilihan User** | **TIDAK ADA** | Saat user memilih file MBTiles melalui [`_pickMap()`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L236-L248), file hanya di-load ke memory provider. Path tidak disimpan ke SharedPreferences maupun SQLite. |

---

## 6. Layer Manager Flow Audit

### Kontrol Saat Ini di `LayerManagerSheet`
Pada [`lib/features/map/presentation/widgets/layer_manager_sheet.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/layer_manager_sheet.dart#L84-L113):
```dart
// 1. BASE MAP
_buildSectionHeader('BASE MAP'),
_LayerTile(
  title: 'Offline Base Map / MBTiles',
  subtitle: 'Raster Tiles or OpenStreetMap Online',
  icon: Icons.map,
  value: layerState.showBaseMap,
  onChanged: (_) => notifier.toggleBaseMap(),
),
if (layerState.showBaseMap) ...[
  Slider(
    value: layerState.baseMapOpacity,
    onChanged: (val) => notifier.setBaseMapOpacity(val),
  ),
]
```

### Gap Teknis Layer Manager:
1. **Misleading Title**: Label tertulis `"Offline Base Map / MBTiles"`, namun secara fungsional switch tersebut hanya mematikan/menghidupkan layer canvas (`showBaseMap: true/false`).
2. **Tidak Ada Selector Sumber**: Tidak ada dropdown atau radio button untuk memilih antara **"OpenStreetMap (Online)"**, **"Default Offline Basemap (Local)"**, atau **"Custom Imported MBTiles"**.
3. **Tidak Terhubung ke File Picker MBTiles**: Tombol `Impor` pada Layer Manager memanggil `_pickAndImportFile` yang mengalir ke `ImportedLayersNotifier`, di mana ekstensi `.mbtiles` ditolak/diabaikan karena hanya mendukung KML/KMZ/GeoJSON/GeoPDF/Shapefile.
4. **State Scope**: `layerManagerProvider` adalah in-memory `StateNotifier<MapLayerState>`. Pengaturan opacity dan toggle tidak disimpan ke storage lokal/proyek.

---

## 7. Network Dependency & Offline Fallback Audit

### Mengapa GPS & Fitur Lain Berjalan, Tetapi Peta Mati?

```mermaid
graph LR
    subgraph Offline Device State
        GNSS[Hardware GNSS Receiver] -->|Native NMEA/Fix Stream| GPSProvider[currentLocationProvider]
        GPSProvider -->|Coordinate LatLng| MarkerLayer[CurrentLocationMarker]
        GPSProvider -->|Coordinate LatLng| NavEngine[NavigationSessionProvider]
        GPSProvider -->|Coordinate LatLng| TrackingEngine[TrackRecorder]
        
        LocalDB[(Local SQLite DB)] --> VectorProvider[ImportedLayers & GIS Providers]
        VectorProvider --> VectorLayers[PolygonLayer / PolylineLayer / MarkerLayer]
        
        TileLayerOSM[TileLayer: OSM HTTP] -->|Socket Connection Attempt| NoInternet[NO INTERNET CONNECTION]
        NoInternet -->|Drop Tile / Error| BlankBasemap[Blank / Grey Map Background]
    end
```

1. **GPS / Tracking Engine**: Beroperasi langsung dari chip hardware GNSS smartphone (`Geolocator.getPositionStream`) dan database SQLite lokal (`TrackDatabase`). Tidak membutuhkan akses internet.
2. **Vector Layers & GIS Tools**: Poligon, waypoint, marking, dan garis disimpan dalam SQLite lokal dan dirender sebagai canvas vektor di atas koordinat geografis.
3. **Basemap TileLayer**: Merupakan raster HTTP stream (`https://tile.openstreetmap.org`). Ketika perangkat tidak memiliki koneksi data/WiFi, HTTP request gagal sehingga tile tidak ter-download dan latar belakang peta menjadi kosong/gelap.
4. **Offline Fallback Matrix**:

| Kondisi | Target Ideal | Kode Saat Ini | Status |
|---|---|---|---|
| **Online** | OSM / Online TileLayer | OSM TileLayer | ✅ Berjalan |
| **Offline (Tanpa MBTiles dipilih manual)** | Default Offline MBTiles / Seeded Raster | OSM TileLayer (HTTP gagal) | ❌ **GAP BESAR (Blank Canvas)** |
| **Offline (Dengan MBTiles dipilih via Picker)** | MBTiles TileLayer | MBTiles TileLayer | ⚠️ Berjalan sementara (Hilang saat app restart) |

---

## 8. Map Cache Audit

| Jenis Cache | Status di Kode | Karakteristik |
|---|---|---|
| **HTTP Disk Tile Cache** | ❌ **TIDAK ADA** | `flutter_map: 8.3.0` menggunakan default image cache tanpa persistent disk cache (seperti `flutter_map_cache` / dio_cache). Tile online yang pernah dibuka tidak disimpan secara permanen di storage disk. |
| **HTTP Memory Tile Cache** | ⚠️ **Terbatas (Framework default)** | Disimpan sementara di Flutter `PaintingBinding.instance.imageCache` (RAM). Hilang seketika saat zoom out, pan jauh, atau app restart. |
| **MBTiles Memory Cache** | ✅ **ADA (`TileCacheManager`)** | 200 tiles LRU cache khusus untuk file `.mbtiles` yang sedang aktif dibuka. |
| **Offline Basemap Storage** | ❌ **TIDAK ADA** | Tidak ada folder penyimpanan terdedikasi untuk basemap MBTiles per proyek. |

---

## 9. Map Initialization & Error Handling Audit

### Lifecycle Startup
1. `main.dart` -> `DigiMapperSplashScreen` -> `MainScreen` -> `MapScreen`.
2. `MapScreen` membaca:
   - `final reader = ref.watch(mapReaderProvider);` -> menghasilkan `null`.
   - `final layerState = ref.watch(layerManagerProvider);` -> `showBaseMap: true`.
3. `FlutterMap` menginisialisasi kamera pada `LatLng(3.5951, 98.6722)` (Medan / Socfindo area).
4. `TileLayer` langsung memulai antrian HTTP request ke OpenStreetMap.
5. `currentLocationProvider` memancarkan posisi GPS fisik, memindahkan kamera ke posisi pengguna.

### Error Handling Path:
- **Pada `MBTilesReader.open()`**: [`mbtiles_reader.dart:11-13`](file:///d:/Project_Apps/avenza_style/lib/features/map/data/mbtiles_reader.dart#L11-L13) tidak dibungkus `try-catch`. Jika file SQLite korup atau di-lock OS, throw uncaught exception.
- **Pada `MBTileImage._loadAsync`**: [`mbtiles_tile_provider.dart:64`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/mbtiles_tile_provider.dart#L64) melempar `Exception('Tile not found')` jika tile koordinat tidak ada dalam database MBTiles. `flutter_map` menangani ini secara aman dengan mengosongkan grid tile tersebut.
- **Pada Online `TileLayer`**: Error kegagalan jaringan HTTP di-swallow oleh internal Flutter ImageProvider tanpa memicu crash, namun tidak memberikan feedback visual status offline kepada user.

---

## 10. Actual Root-Cause Matrix

| No | Area Audit | Current State | Bukti Kode | Root Cause Candidate | Severity |
|---|---|---|---|---|---|
| 1 | **Online Tile Provider** | Selalu menjadi basemap default saat app dibuka. | [`map_screen.dart:460`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L460) | Default provider hardcoded ke OSM HTTP. | **CRITICAL** |
| 2 | **Offline MBTiles Initializer** | `mapReaderProvider` selalu `null` saat startup. | [`map_screen.dart:47`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L47) | Tidak ada auto-discovery / auto-load MBTiles. | **CRITICAL** |
| 3 | **MBTiles Asset Availability** | 0 file `.mbtiles` pada asset/storage. | `pubspec.yaml:83`, filesystem check | Tidak ada seeded basemap offline yang disertakan. | **HIGH** |
| 4 | **MBTiles Persistence** | Pilihan MBTiles hanya di RAM (ephemeral). | [`map_screen.dart:247`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L247) | Path file MBTiles tidak disimpan di SQLite / SharedPreferences. | **CRITICAL** |
| 5 | **Layer Manager Integration** | Switch hanya `showBaseMap` bool. File import tidak menerima `.mbtiles`. | [`layer_manager_sheet.dart:86`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/layer_manager_sheet.dart#L86), [`imported_layers_provider.dart:125`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/providers/imported_layers_provider.dart#L125) | MBTiles terisolasi di luar manajemen layer resmi. | **HIGH** |
| 6 | **Offline Fallback Logic** | Tidak ada pengecekan konektivitas atau fallback otomatis ke local raster. | [`map_screen.dart:458`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart#L458) | Arsitektur basemap murni binary (`reader != null ? MBTiles : OSM`). | **CRITICAL** |
| 7 | **Tile Cache Engine** | Hanya in-memory RAM 200 tiles untuk MBTiles. 0 disk cache untuk OSM. | [`tile_cache_manager.dart:5`](file:///d:/Project_Apps/avenza_style/lib/features/map/data/tile_cache_manager.dart#L5) | Tidak ada persistent tile disk cache untuk online map. | **MEDIUM** |
| 8 | **Tree Mapping Screens** | Hardcoded TileLayer OSM tanpa opsi MBTiles sama sekali. | [`tree_mapping_mini_map_widget.dart:98`](file:///d:/Project_Apps/avenza_style/lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart#L98) | Layar AI Tree Mapping 100% bergantung pada koneksi internet. | **HIGH** |

---

## 11. Acceptance Target (Behavior yang Diinginkan)

1. **ONLINE MODE**:
   - Peta dapat menampilkan basemap OpenStreetMap / Satellite / Terrain secara lancar.
   - Pilihan untuk beralih ke basemap offline MBTiles tetap tersedia.
2. **OFFLINE MODE (Tanpa Internet)**:
   - Basemap **tetap tampil utuh** menggunakan MBTiles lokal yang telah di-seed atau dipilih sebelumnya.
   - Jika koneksi internet terputus, sistem secara anggun beralih/menggunakan basemap offline lokal tanpa layar blank/abu-abu.
3. **PERSISTENCE**:
   - Sumber basemap yang dipilih (apakah MBTiles Proyek A, MBTiles Kebun B, atau OSM) **tersimpan permanen** per-proyek atau per-aplikasi di database SQLite / SharedPreferences.
   - Saat aplikasi dibuka kembali di hutan/kebun tanpa sinyal, basemap langsung terbuka otomatis.
4. **INTEGRASI LAYER MANAGER**:
   - Layer Manager memiliki section **BASEMAP** dengan kontrol pemilihan:
     - `Online OpenStreetMap`
     - `Offline MBTiles (Pilih / Kelola File)`
     - Status indikator file MBTiles aktif (nama file, zoom range, bounds, ukuran file).
5. **ISOLASI & NON-DESTRUCTIVE**:
   - GPS stream, tracking engine, geometry editor, vector layers, AI Tree Mapping, dan project workspace tetap stabil dan tidak terganggu.

---

## 12. Implementation Plan (Architecture & Roadmap)

> **Catatan Penting**: Sesuai instruksi READ-ONLY, rencana ini disiapkan untuk disetujui PM sebelum implementasi dilakukan.

### 1. Perubahan Arsitektur & Model Data
- **Buat Service / Provider Manajemen Basemap Terpadu**:
  - `BasemapManagerProvider` / `BasemapConfig`:
    - Menyimpan tipe basemap aktif (`onlineOsm`, `offlineMbtiles`, `offlineBundled`).
    - Menyimpan path file MBTiles aktif per-proyek.
    - Persistensi menggunakan `SharedPreferences` (atau metadata proyek di `TrackDatabase`).
- **Integrasikan `.mbtiles` ke dalam Pipeline Impor Layer**:
  - Update `ImportedLayersNotifier` & `VectorImportService` agar mengenali ekstensi `.mbtiles`.
  - Simpan metadata MBTiles ke tabel `imported_layers` (dengan `renderer_type: 'mbtiles'`).
  - Salin file MBTiles ke folder penyimpanan aplikasi yang aman (`getApplicationDocumentsDirectory() / basemaps`).

### 2. Auto-Discovery & Seed Dataset Basemap
- Sediakan default starter MBTiles (misal: area boundary perkebunan / sample region skala kecil) atau auto-detect file `.mbtiles` di folder download/documents perangkat.
- Pada saat `MapScreen` dibuka pertama kali:
  - Cek apakah ada MBTiles yang terdaftar untuk proyek aktif.
  - Jika ada, otomatis buka via `MBTilesReader` dan pasang ke `MBTilesTileProvider`.

### 3. File yang Akan Dimodifikasi pada Tahap Implementasi:
1. [`lib/features/map/domain/providers/basemap_provider.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/providers/) *(File Baru)*: State notifier untuk basemap source selection, active MBTiles path, dan auto-fallback logic.
2. [`lib/features/map/domain/models/map_layer_state.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/domain/models/map_layer_state.dart): Tambahkan enum `BasemapSource { onlineOsm, offlineMbtiles, none }` dan `activeMbtilesPath`.
3. [`lib/features/map/presentation/screens/map_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart): Hubungkan TileLayer dengan `basemapProvider` yang reaktif dan persisten.
4. [`lib/features/map/presentation/widgets/layer_manager_sheet.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/layer_manager_sheet.dart): Tambahkan UI selector sumber basemap (Online vs MBTiles) dan MBTiles picker & info card.
5. [`lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tree_mapping/presentation/widgets/tree_mapping_mini_map_widget.dart) & screens terkait: Hubungkan TileLayer mini-map dengan basemap provider agar sensus pohon offline juga memiliki basemap.

---

## 13. Test Plan

| Test ID | Skenario | Langkah Pengujian | Target Hasil |
|---|---|---|---|
| **TC-BASE-01** | Initial Load Online | Buka aplikasi dengan WiFi/Data aktif | MapScreen menampilkan basemap OSM secara otomatis. |
| **TC-BASE-02** | Import MBTiles | Buka Layer Manager -> Pilih file `.mbtiles` | File berhasil di-parse, bounds & zoom terbaca, map berpindah ke MBTiles. |
| **TC-BASE-03** | Persistence Restart | Pilih MBTiles -> Tutup paksa aplikasi (Kill Process) -> Buka kembali | MBTiles tetap aktif tanpa perlu memilih ulang file. |
| **TC-BASE-04** | Full Offline Operation | Aktifkan Airplane Mode (No Data, No WiFi) -> Buka MapScreen | Basemap MBTiles tampil jernih, GPS tracking tetap bergerak di atas MBTiles. |
| **TC-BASE-05** | Vector Overlay Alignment | Buka layer KML / GeoJSON batas blok kebun bersamaan dengan MBTiles offline | Koordinat vektor pas dan sejajar persis dengan citra satelit MBTiles. |
| **TC-BASE-06** | AI Tree Mini-Map Offline | Masuk ke Sensus Pohon saat Airplane Mode | Mini-map tetap menampilkan latar belakang MBTiles offline. |

---

## 14. Physical QA Protocol

Pengujian lapangan fisik (Field QA):
1. **Device**: Smartphone Android fisik (bukan emulator).
2. **Kondisi Jaringan**: Airplane Mode ON, Lokasi / GNSS ON.
3. **Dataset Uji**: File sample MBTiles citra satelit resolusi tinggi perkebunan (Zoom level 14 - 19).
4. **Verifikasi Visual**:
   - Pan & zoom melintasi seluruh area kebun.
   - Pastikan tidak ada stuttering frame rate (< 50fps) saat render tiles dari SQLite.
   - Ambil titik Waypoint / Field Marking di tengah kebun dan pastikan marker berada di atas basemap offline yang benar.

---

## 15. Risks & Mitigation

| Risiko | Dampak | Mitigasi |
|---|---|---|
| **Ukuran File MBTiles Sangat Besar (>500MB)** | Penyimpanan perangkat penuh saat disalin ke direktori app. | Gunakan opsi *read in-place* dari external storage atau validasi sisa ruang disk sebelum menyalin. |
| **Format MBTiles Vector (PBF) vs Raster (PNG/JPEG)** | MBTilesReader saat ini didesain untuk raster tiles (PNG/JPG/WEBP). | Validasi format metadata MBTiles saat import; beri notifikasi jelas jika file adalah vector PBF (Mapbox Vector Tiles). |
| **Database Lock SQLite** | Konflik pembacaan multi-thread SQLite. | Pastikan `openDatabase` menggunakan flag `readOnly: true` dan koneksi dikelola secara singleton per file path. |

---

## 16. Rollback Strategy

1. Semua perubahan arsitektur basemap akan dipusatkan pada `basemapProvider` baru tanpa mengubah skema tabel inti SQLite `tracks`, `track_points`, `waypoints`, maupun `field_markings`.
2. Jika terjadi kendala pada MBTiles provider baru, fallback default dapat dengan mudah di-toggle kembali ke standard `NetworkTileProvider` via feature flag.

---

**FINAL AUDIT STATUS:**  
`AUDIT COMPLETE — AWAITING PM APPROVAL`
