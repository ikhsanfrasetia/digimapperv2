# PHASE 2 — PROJECT / WORKSPACE ARCHITECTURE IMPLEMENTATION PLAN

**Aplikasi:** GeoTrack (`avenza_style`)  
**Target Milestone:** Phase 2 (Project / Workspace Architecture & Isolation Engine)  
**Mode:** AUDIT + IMPLEMENTATION PLANNING ONLY (ZERO CODE CHANGE)  
**Baseline Dokumen:** `GIS_PRODUCT_BLUEPRINT.md`, `PHASE_1_IA_MENU_IMPLEMENTATION_PLAN.md`, `PHASE_1_IMPLEMENTATION_REPORT.md`  
**Status Baseline Phase 1:** CLOSED / PASS (211/211 Automated Tests Pass, 0 Analyze Errors)  
**Tanggal:** 29 September 2026  

---

## 1. OBJECTIVE

Tujuan utama **Phase 2 — Project / Workspace Architecture** adalah membangun fondasi multi-proyek (*workspace partitioning*) yang kuat, aman, dan 100% *offline-first* pada aplikasi Mobile GIS GeoTrack.

Arsitektur ini memastikan setiap pekerjaan survei lapangan memiliki ruang kerja (*workspace*) terisolasi:

```text
                        ┌─────────────────────────────────────────┐
                        │             PROJECT ENTITY              │
                        │    (id, name, desc, bounds, metadata)   │
                        └────────────────────┬────────────────────┘
                                             │
             ┌───────────────────┬───────────┴───────┬───────────────────┐
             │                   │                   │                   │
             ▼                   ▼                   ▼                   ▼
    ┌─────────────────┐ ┌─────────────────┐ ┌─────────────────┐ ┌─────────────────┐
    │  SPATIAL DATA   │ │ TRACKING ENGINE │ │   AI SURVEY     │ │  MAP & LAYERS   │
    │  - Field Marks  │ │ - Tracks        │ │ - Sessions      │ │ - Vector Layers │
    │  - Waypoints    │ │ - Track Points  │ │ - Tree Records  │ │ - MBTiles Base  │
    │  - Lines        │ │                 │ │ - Sync Queue    │ │ - GeoPDF Raster │
    │  - Polygons     │ │                 │ │                 │ │ - Camera State  │
    └─────────────────┘ └─────────────────┘ └─────────────────┘ └─────────────────┘
```

**Prinsip Arsitektur Phase 2:**
1. **Total Isolation:** Data spasial, layer impor, rekaman track, dan riwayat sensus AI pada Proyek A **tidak boleh bercampur** dengan Proyek B.
2. **Zero Data Loss (Legacy Protection):** Seluruh data survei existing yang sudah dibuat pada Phase 1 otomatis dimigrasikan ke *Default Project* ("Proyek Default / Warisan") tanpa ada data yang terhapus atau menjadi *orphan*.
3. **Strict Offline-First:** Seluruh operasi proyek (buat, buka, ganti, arsip, ekspor) berjalan 100% lokal tanpa ketergantungan koneksi internet atau server pusat.
4. **Engine Preservation:** Engine digitasi poligon, kalkulasi geodesi, filter GPS adaptif, dan adapter kamera AI visual dipertahankan secara utuh tanpa penulisan ulang (*zero engine rewrite*).

---

## 2. EXISTING STORAGE & DATABASE AUDIT

Aplikasi GeoTrack saat ini menggunakan dua file database SQLite (`sqflite`) yang berjalan mandiri:
1. **`tracks.db`** (Database versi saat ini: **v9**) — Mengelola titik survei, waypoints, foto bertanda air, garis spasial, poligon/area spasial, jejak GNSS, dan metadata layer impor.
2. **`tree_mapping.db`** (Database versi saat ini: **v1**) — Mengelola sesi sensus visual AI pohon kelapa sawit, rekaman koordinat pohon terdeteksi (*confirmed tree records*), dan antrean sinkronisasi (*sync queue*).

### Tabel Inventaris Entitas Spasial & Database

| Entity | Database | Table | Primary Key | Foreign Key Existing | Project Relation Saat Ini | Repository / Helper Class | Riverpod Provider Utama |
|---|---|---|---|---|---|---|---|
| **Waypoint** | `tracks.db` | `waypoints` | `id` (INTEGER AUTO) | *None* | Global (Belum ada) | `TrackDatabase` | `waypointsProvider`, `filteredWaypointsProvider` |
| **Field Mark** | `tracks.db` | `field_markings` | `id` (INTEGER AUTO) | `track_id -> tracks(id)` | Global / Opsional Track | `TrackDatabase` | `fieldMarkingsProvider`, `filteredFieldMarkingsProvider` |
| **Mark Photo** | `tracks.db` | `field_marking_photos` | `id` (INTEGER AUTO) | `marking_id -> field_markings(id)` | Transitive via Field Mark | `TrackDatabase` | `markingPhotosProvider(markingId)` |
| **Line Feature** | `tracks.db` | `lines` | `id` (INTEGER AUTO) | *None* | Global (Belum ada) | `TrackDatabase` | `linesProvider` |
| **Area Feature** | `tracks.db` | `areas` | `id` (INTEGER AUTO) | *None* | Global (Belum ada) | `TrackDatabase` | `areasProvider` |
| **Track** | `tracks.db` | `tracks` | `id` (INTEGER AUTO) | *None* | Global (Belum ada) | `TrackDatabase` | `tracksProvider`, `selectedTrackProvider` |
| **Track Point** | `tracks.db` | `track_points` | `id` (INTEGER AUTO) | `track_id -> tracks(id)` | Transitive via Track | `TrackDatabase` | Internal to `BackgroundTrackingService` |
| **Imported Layer** | `tracks.db` | `imported_layers` | `id` (INTEGER AUTO) | *None* | Global (Belum ada) | `TrackDatabase` | `importedLayersProvider` |
| **AI Session** | `tree_mapping.db` | `tree_mapping_sessions` | `id` (TEXT UUID) | *None* | Global (Belum ada) | `TreeMappingRepository` | `treeMappingRepositoryProvider` |
| **AI Tree Record**| `tree_mapping.db` | `tree_mapping_records` | `id` (INTEGER AUTO) | `session_id -> sessions(id)` | Transitive via Session | `TreeMappingRepository` | `confirmedTreesListProvider` |
| **AI Sync Queue** | `tree_mapping.db` | `tree_mapping_sync_queue` | `id` (INTEGER AUTO) | `record_id -> records(id)` | Transitive via Record | `TreeMappingRepository` | `syncStatsProvider` |
| **Measurement** | Memori (Transient) | *None* | *None* | *None* | Transient Session | StateNotifier | `measurementProvider` |

---

## 3. CURRENT DATA OWNERSHIP AUDIT & TARGET RELATION

| Entitas | Kepemilikan Saat Ini (Phase 1) | Target Kepemilikan (Phase 2) | Kebutuhan Kolom `project_id` | Alasan & Justifikasi GIS |
|---|---|---|---|---|
| **Waypoints** | Global | Project-owned | **`project_id TEXT NOT NULL`** | Titik koordinat survei harus terisolasi sesuai blok/divisi kerja proyek. |
| **Field Markings** | Global (bisa terkait track) | Project-owned | **`project_id TEXT NOT NULL`** | Titik survei lapangan tidak boleh bercampur antar blok perkebunan. |
| **Marking Photos** | FieldMarking-owned | Transitive via Marking | *TIDAK PERLU* | Kepemilikan foto mengikuti `field_markings.id` (`ON DELETE CASCADE`). |
| **Lines** | Global | Project-owned | **`project_id TEXT NOT NULL`** | Garis batas, jalan, rorak, atau parit harus menjadi bagian dari proyek tertentu. |
| **Areas / Polygons** | Global | Project-owned | **`project_id TEXT NOT NULL`** | Batas blok kebun, afdeling, atau tutupan lahan adalah aset spasial per proyek. |
| **Tracks** | Global | Project-owned | **`project_id TEXT NOT NULL`** | Rute patroli, survei jalan, atau jelajah GNSS terikat pada proyek aktif. |
| **Track Points** | Track-owned | Transitive via Track | *TIDAK PERLU* | Titik GNSS mengikuti `tracks.id` (`ON DELETE CASCADE`). |
| **Imported Layers**| Global | Project-owned | **`project_id TEXT NOT NULL`** | File GeoJSON, Shapefile, MBTiles, atau GeoPDF diimpor untuk kebutuhan proyek spesifik. |
| **AI Tree Sessions**| Global | Project-owned | **`project_id TEXT NOT NULL`** | Sensus visual baris pohon sawit dilakukan untuk blok/proyek kebun tertentu. |
| **AI Tree Records**| Session-owned | Transitive via Session | *TIDAK PERLU (Opsional)*| Mengikuti `session_id`. Namun penambahan `project_id` mempercepat query spasial proyek. |
| **AI Sync Queue** | Record-owned | Transitive via Record | *TIDAK PERLU* | Mengikuti `record_id` sinkronisasi lokal. |
| **Map Camera State**| In-memory Global | Project-owned | In `projects.metadata` | Posisi senter (lat, lon, zoom) disimpan agar saat membuka proyek, peta langsung ke lokasi proyek. |

---

## 4. PROJECT ENTITY DESIGN

Entitas **`Project`** dirancang secara modular dan ringkas untuk kebutuhan operasional survei lapangan:

```dart
class Project {
  final String id;                    // UUID v4 unik
  final String name;                  // Nama proyek (misal: "Kebun Sei Putih - Blok 14A")
  final String? description;          // Catatan / tujuan survei
  final String? locationDescription;  // Lokasi administratif / nama kebun / afdeling
  final DateTime createdAt;           // Waktu inisiasi proyek
  final DateTime updatedAt;           // Waktu modifikasi terakhir
  final ProjectStatus status;         // active, archived, completed
  final double? lastCameraLat;        // Latitude senter peta terakhir
  final double? lastCameraLon;        // Longitude senter peta terakhir
  final double? lastCameraZoom;       // Zoom level peta terakhir (misal: 16.5)
  final String? metadataJson;         // JSON string extensible (CRS default, survey type, client)
}

enum ProjectStatus { active, archived, completed }
```

### Justifikasi Atribut:
- **`id` (TEXT UUID):** Memastikan keunikan saat ekspor/impor antar perangkat tanpa benturan auto-increment.
- **`locationDescription`:** Membantu surveyor lapangan membedakan proyek berdasarkan divisi/estate.
- **`lastCameraLat / Lon / Zoom`:** Menyimpan *spatial bounding context* proyek sehingga saat beralih proyek, kamera peta langsung terbang (*fly-to*) ke lokasi kebun yang bersangkutan.
- **`status` (Active / Archived):** Mengizinkan pengarsipan proyek yang telah selesai tanpa harus menghapusnya dari database.

---

## 5. PROJECT LIFECYCLE & STATE MACHINE

```text
               ┌───────────────┐
               │ CREATE PROJECT│
               └───────┬───────┘
                       │ (Auto Activate)
                       ▼
               ┌───────────────┐
               │ ACTIVE PROJECT│ ◄────────┐
               └───────┬───────┘          │
                       │                  │ (Switch)
       ┌───────────────┼──────────────┐   │
       ▼               ▼              ▼   │
┌──────────────┐┌──────────────┐┌─────────┴────┐
│ RENAME/EDIT  ││CLOSE PROJECT ││SWITCH PROJECT│
└──────────────┘└──────┬───────┘└──────────────┘
                       │
       ┌───────────────┴──────────────┐
       ▼                              ▼
┌──────────────┐              ┌──────────────┐
│ARCHIVE PROJ. │              │DELETE PROJECT│
└──────────────┘              └──────────────┘
```

| Lifecycle Action | Scope Phase 2 | Deskripsi & Aturan Sistem |
|---|---|---|
| **CREATE PROJECT** | **Wajib (Phase 2)** | Membuat record proyek baru, menginisialisasi folder berkas lokal, dan langsung menjadikannya proyek aktif. |
| **OPEN / ACTIVE** | **Wajib (Phase 2)** | Memuat seluruh dataset, layer, track, dan posisi kamera proyek ke dalam state aplikasi. |
| **SWITCH PROJECT** | **Wajib (Phase 2)** | Berpindah dari Proyek A ke Proyek B dengan validasi keamanan sesi aktif (Tracking / Digitasi). |
| **RENAME / EDIT** | **Wajib (Phase 2)** | Mengubah nama, deskripsi, dan metadata proyek tanpa memutus relasi data spasial. |
| **CLOSE PROJECT** | **Wajib (Phase 2)** | Menutup proyek aktif dan kembali ke Default Project atau antarmuka pemilih proyek. |
| **ARCHIVE PROJECT** | **Wajib (Phase 2)** | Menandai `status = 'archived'`. Proyek disembunyikan dari selector utama tetapi tetap utuh. |
| **DELETE PROJECT** | **Wajib (Phase 2)** | Menghapus record proyek beserta seluruh data turunannya secara kaskade (*Cascade Delete*) dan membersihkan file terkait. |

---

## 6. ACTIVE PROJECT ARCHITECTURE

Konsep **`activeProjectProvider`** menjadi *single source of truth* untuk seluruh modul aplikasi:

```dart
// State holder proyek aktif
final activeProjectProvider = StateNotifierProvider<ActiveProjectNotifier, Project?>((ref) {
  return ActiveProjectNotifier(ref);
});
```

### Mekanisme Propagasi State:
1. **Map Engine (`MapScreen`):** Memantau `activeProjectProvider`. Ketika ID proyek berubah:
   - Peta mereset layer vector di layar.
   - Peta memuat layer impor milik proyek aktif (`importedLayersProvider`).
   - Peta melakukan animasi kamera ke `(lastCameraLat, lastCameraLon, lastCameraZoom)` proyek aktif.
2. **Unified Data Hub (`DataHubScreen`):**
   - Sub-tab **TITIK**: Query `WHERE project_id = ?`
   - Sub-tab **GARIS**: Query `WHERE project_id = ?`
   - Sub-tab **AREA**: Query `WHERE project_id = ?`
   - Sub-tab **TRACK**: Query `WHERE project_id = ?`
   - Sub-tab **SENSUS AI**: Query `WHERE project_id = ?`
   - Sub-tab **LAYER IMPOR**: Query `WHERE project_id = ?`
3. **Background Tracking (`BackgroundTrackingService`):**
   - Membawa `project_id` aktif saat `startTrack(name: name, projectId: activeProjectId)`.
4. **Visual AI Tree Engine (`TreeMappingSession`):**
   - Mengaitkan setiap `TreeMappingSession` baru dengan `projectId` aktif.

---

## 7. PROJECT ISOLATION RULES (ISOLASI KETAT)

Untuk mencegah kebocoran data antar proyek:
1. **Query Filtering Mandatory:** Seluruh query SELECT pada `TrackDatabase` dan `TreeMappingDatabase` **wajib** menyertakan klausul `WHERE project_id = ?`.
2. **Layer Rendering Isolation:** Hanya layer impor dan fitur vektor dengan `project_id == activeProject.id` yang di-render ke dalam `FlutterMap`.
3. **Tracking Confinement:** Titik jejak (`track_points`) yang direkam secara eksklusif diasosiasikan dengan track milik proyek aktif.
4. **Cache & Assets Partitioning:** File raster GeoPDF hasil render dan cache MBTiles disimpan di subfolder proyek:
   `app_documents/projects/{project_id}/layers/...`

---

## 8. EXISTING DATA MIGRATION & LEGACY DATA STRATEGY

### Masalah Baseline:
Seluruh data yang telah dibuat pada Phase 1 dan database existing (v9) belum memiliki kolom `project_id`.

### Opsi Solusi yang Dievaluasi:
- **Opsi A: Hapus data lama (Reset)** $\rightarrow$ **DITOLAK** (Risiko fatal kehilangan data survei pengguna).
- **Opsi B: User dipaksa memilih proyek saat upgrade** $\rightarrow$ **DITOLAK** (Mengganggu workflow lapangan yang membutuhkan booting instan).
- **Opsi C: Automatic Migration ke "Default Project" (Recommended)** $\rightarrow$ **DISETUJUI (APPROVED)**.

### Strategi Migrasi Otomatis (Opsi C):
1. **Default Project UUID:** Ditentukan konstanta unik `DEFAULT_PROJECT_ID = "00000000-0000-0000-0000-000000000001"`.
2. **Inisialisasi Project:** SQLite migration menyisipkan baris di tabel `projects`:
   - `id`: `00000000-0000-0000-0000-000000000001`
   - `name`: `"Proyek Default"`
   - `description`: `"Proyek utama berisi data survei sebelum migrasi workspace."`
   - `status`: `"active"`
3. **Backfill Kolom `project_id`:** Seluruh baris di tabel `waypoints`, `field_markings`, `lines`, `areas`, `tracks`, `imported_layers`, dan `tree_mapping_sessions` diisi dengan `DEFAULT_PROJECT_ID`.
4. **Seamless Transition:** Pengguna yang memperbarui aplikasi langsung mendapati seluruh data lamanya berada di dalam "Proyek Default" tanpa ada yang hilang atau error.

---

## 9. DATABASE MIGRATION STRATEGY

### A. Migrasi `tracks.db` (v9 $\rightarrow$ v10)
Tambahkan tabel `projects` dan kolom `project_id` pada seluruh entitas:

```sql
-- 1. Buat tabel projects
CREATE TABLE IF NOT EXISTS projects (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  description TEXT,
  location_description TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active',
  last_camera_lat REAL,
  last_camera_lon REAL,
  last_camera_zoom REAL,
  metadata_json TEXT
);

-- 2. Sisipkan Default Project
INSERT OR IGNORE INTO projects (id, name, description, created_at, updated_at, status)
VALUES ('00000000-0000-0000-0000-000000000001', 'Proyek Default', 'Data survei sebelum pemisahan proyek', datetime('now'), datetime('now'), 'active');

-- 3. Tambahkan kolom project_id pada tabel existing
ALTER TABLE waypoints ADD COLUMN project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001';
ALTER TABLE field_markings ADD COLUMN project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001';
ALTER TABLE lines ADD COLUMN project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001';
ALTER TABLE areas ADD COLUMN project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001';
ALTER TABLE tracks ADD COLUMN project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001';
ALTER TABLE imported_layers ADD COLUMN project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001';

-- 4. Buat Indeks Performa Spasial Proyek
CREATE INDEX IF NOT EXISTS idx_waypoints_project ON waypoints(project_id);
CREATE INDEX IF NOT EXISTS idx_field_markings_project ON field_markings(project_id);
CREATE INDEX IF NOT EXISTS idx_lines_project ON lines(project_id);
CREATE INDEX IF NOT EXISTS idx_areas_project ON areas(project_id);
CREATE INDEX IF NOT EXISTS idx_tracks_project ON tracks(project_id);
CREATE INDEX IF NOT EXISTS idx_imported_layers_project ON imported_layers(project_id);
```

### B. Migrasi `tree_mapping.db` (v1 $\rightarrow$ v2)
```sql
-- 1. Tambahkan kolom project_id pada tree_mapping_sessions
ALTER TABLE tree_mapping_sessions ADD COLUMN project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001';

-- 2. Tambahkan kolom project_id pada tree_mapping_records (opsional untuk fast filtering)
ALTER TABLE tree_mapping_records ADD COLUMN project_id TEXT NOT NULL DEFAULT '00000000-0000-0000-0000-000000000001';

-- 3. Buat Indeks
CREATE INDEX IF NOT EXISTS idx_tree_sessions_project ON tree_mapping_sessions(project_id);
CREATE INDEX IF NOT EXISTS idx_tree_records_project ON tree_mapping_records(project_id);
```

---

## 10. DATABASE IMPACT ANALYSIS TABLE

| Database | Table | Required Schema Change | Reason & Functional Need | Migration Risk | Mitigation Strategy |
|---|---|---|---|---|---|
| `tracks.db` | `projects` | **CREATE TABLE** | Master entity ruang kerja survei | Low | Eksekusi `CREATE TABLE IF NOT EXISTS`. |
| `tracks.db` | `waypoints` | **ADD COLUMN `project_id`** | Isolasi titik koordinat | Very Low | Gunakan `DEFAULT '00000000-...'`. |
| `tracks.db` | `field_markings`| **ADD COLUMN `project_id`** | Isolasi titik survei | Very Low | Gunakan `DEFAULT '00000000-...'`. |
| `tracks.db` | `lines` | **ADD COLUMN `project_id`** | Isolasi garis spasial | Very Low | Gunakan `DEFAULT '00000000-...'`. |
| `tracks.db` | `areas` | **ADD COLUMN `project_id`** | Isolasi poligon area | Very Low | Gunakan `DEFAULT '00000000-...'`. |
| `tracks.db` | `tracks` | **ADD COLUMN `project_id`** | Isolasi rute jejak | Very Low | Gunakan `DEFAULT '00000000-...'`. |
| `tracks.db` | `imported_layers`| **ADD COLUMN `project_id`**| Isolasi peta & layer impor | Very Low | Gunakan `DEFAULT '00000000-...'`. |
| `tree_mapping.db`| `tree_mapping_sessions`| **ADD COLUMN `project_id`**| Isolasi sesi sensus pohon | Very Low | Gunakan `DEFAULT '00000000-...'`. |
| `tree_mapping.db`| `tree_mapping_records`| **ADD COLUMN `project_id`**| Fast lookup pohon per proyek | Very Low | Gunakan `DEFAULT '00000000-...'`. |

---

## 11. IMPORT WORKFLOW INTEGRATION

Saat pengguna mengimpor file spasial (GeoJSON, KML, KMZ, Shapefile ZIP, GeoPDF, atau MBTiles):
1. **Target Project Assignment:** File otomatis diasosiasikan dengan `activeProject.id`.
2. **Local Storage Sandboxing:** Berkas yang diimpor disalin ke direktori proyek khusus:
   `{app_documents}/projects/{active_project_id}/imported_layers/{filename}`
3. **Database Insertion:** Baris metadata baru pada `imported_layers` mencatat `project_id: activeProject.id`.
4. **Immediate Visibility:** Layer langsung muncul pada peta dan sub-tab **LAYER IMPOR** pada Proyek Aktif tanpa mengotori proyek lain.

---

## 12. EXPORT WORKFLOW INTEGRATION

### A. Feature-Level Export (Existing Enhancements):
- Ekspor per item (misal: satu Track ke GPX/KML, atau satu Poligon ke GeoJSON) tetap berjalan normal dengan menyertakan nama proyek pada metadata header.

### B. Project-Level Export (Project Package Plan):
- **Format:** File arsip terkompresi `.geotrack` atau `.zip`.
- **Kandungan Project Package:**
  - `project.json` (Metadata proyek, tanggal, CRS, posisi kamera terakhir)
  - `features.geojson` (Seluruh Waypoints, Field Markings, Lines, Areas)
  - `tracks/` (Seluruh file GPX untuk tiap track proyek)
  - `ai_survey/` (Data sensus pokok, GeoJSON sebaran pohon, rekap CSV)
  - `photos/` (Foto-foto survei lapangan yang terhubung ke titik)
  - `imported_layers/` (File layer sumber asli)

---

## 13. DATA HUB IMPACT

Modul [`DataHubScreen`](file:///d:/Project_Apps/avenza_style/lib/features/data_hub/presentation/screens/data_hub_screen.dart) pada Phase 2 akan diperbarui agar seluruh sub-tab menerima filter `projectId`:

```text
DATA HUB (Active: "Kebun Sei Putih")
[ Titik (12) | Garis (3) | Area (2) | Track (5) | Sensus AI (4) | Layer Impor (1) ]
```

- **TITIK:** `ref.watch(projectWaypointsProvider(activeProjectId))` & `ref.watch(projectFieldMarkingsProvider(activeProjectId))`.
- **GARIS:** `ref.watch(projectLinesProvider(activeProjectId))`.
- **AREA:** `ref.watch(projectAreasProvider(activeProjectId))`.
- **TRACK:** `ref.watch(projectTracksProvider(activeProjectId))`.
- **SENSUS AI:** `ref.watch(projectTreeSessionsProvider(activeProjectId))`.
- **LAYER IMPOR:** `ref.watch(projectImportedLayersProvider(activeProjectId))`.

---

## 14. MAP & CAMERA IMPACT

1. **Layer Re-binding:** `MapScreen` secara reaktif memuat hanya data vektor dan raster milik proyek aktif.
2. **Camera State Persistence:**
   - Saat pengguna melakukan navigasi/panning di peta dan berpindah tab atau keluar aplikasi, posisi senter peta (`latitude`, `longitude`, `zoom`) secara otomatis diperbarui pada tabel `projects` untuk proyek aktif.
   - Saat berganti proyek, peta melakukan `animatedMapMove(LatLng(project.lastCameraLat, project.lastCameraLon), project.lastCameraZoom)`.

---

## 15. LAYER MANAGER IMPACT

- [`LayerManagerSheet`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/layer_manager_sheet.dart) hanya menampilkan layer yang terdaftar pada proyek aktif.
- Opsi *Add Layer* langsung menyematkan layer ke proyek aktif.
- Menghapus layer dari proyek aktif hanya menghapus asosiasi dan berkas lokal pada proyek tersebut tanpa mengganggu proyek lain.

---

## 16. TRACKING IMPACT

- **`startTrack(name)`**: Mengambil `activeProject.id` dan menyimpannya ke `tracks.project_id`.
- **Background Service**: Isolate latar belakang menerima payload:
  `{'name': name, 'project_id': activeProjectId}`.
- **Safety Interlock:** Jika pengguna mencoba mengganti proyek saat tracking aktif:
  **Sistem memblokir pergantian proyek** dan menampilkan notifikasi modal:
  *"Perekaman Jejak Sedang Berlangsung. Hentikan atau jeda jejak sebelum berpindah proyek."*

---

## 17. AI TREE MAPPING IMPACT

- Saat membuka sesi sensus kamera baru (`TreeMappingSessionScreen`), sesi otomatis dikaitkan dengan `activeProject.id`.
- Riwayat sensus di [`TreeMappingHistoryScreen`](file:///d:/Project_Apps/avenza_style/lib/features/tree_mapping/presentation/screens/tree_mapping_history_screen.dart) memfilter riwayat sesuai proyek aktif.
- Algoritma visual AI, TFLite adapter, dan gate geometri kamera tetap 100% tidak berubah (*untouched*).

---

## 18. PROJECT SWITCHING UX & SAFETY INTERLOCKS

### Aturan Pergantian Proyek:
```text
                          [ USER TEKAN GANTI PROYEK ]
                                       │
                    ┌──────────────────┴──────────────────┐
                    ▼                                     ▼
        [ Sesi Aktif Berjalan? ]              [ Tidak Ada Sesi Aktif ]
        (Tracking / Digitasi / AI)                        │
                    │                                     │
           ┌────────┴────────┐                            │
          YES                NO                           │
           │                  │                           │
           ▼                  └───────────────────────────┤
    [ BLOKIR / MODAL ]                                    ▼
 "Selesaikan Sesi Dahulu"                     [ SIMPAN KAMERA PROYEK LAMA ]
                                                          │
                                                          ▼
                                              [ AKTIFKAN PROYEK BARU ]
                                                          │
                                                          ▼
                                              [ RE-RENDER PETA & DATA ]
```

---

## 19. PROJECT UI ARCHITECTURE

### Komponen UI yang Dirancang:
1. **TopBar Project Pill Selector:**
   Terletak di header utama `MapTopBar`:
   `[ 📁 Kebun Sei Putih ▼ ]`
   Menampilkan bottom sheet ringkas untuk *quick switch* proyek atau *buat proyek baru*.
2. **Project List & Management Screen:**
   Dapat diakses via TopBar Pill atau menu Pengaturan:
   - Daftar Proyek (Aktif, Jumlah Fitur, Luas Area, Tanggal Terakhir)
   - Tombol *+ Buat Proyek Baru*
   - Opsi Proyek (Edit Nama/Deskripsi, Ekspor Paket Proyek, Arsipkan, Hapus)
3. **Create / Edit Project Dialog:**
   - Input: Nama Proyek (Wajib), Deskripsi (Opsional), Lokasi/Kebun (Opsional).

---

## 20. MAP TOP BAR IMPACT

Memperbarui [`MapTopBar`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/map_top_bar.dart) agar tombol indikator konteks (kiri atas) menjadi tombol interaktif pemilih proyek aktif:

```text
┌────────────────────────────────────────────────────────────┐
│ [ 📁 Kebun Blok A ▼ ]     [ GNSS 3D: 0.8m ]   [ ☰ Layer ] │
└────────────────────────────────────────────────────────────┘
```

---

## 21. SETTINGS TAB IMPACT

Pada tab **PENGATURAN** ([`SettingsScreen`](file:///d:/Project_Apps/avenza_style/lib/features/settings/presentation/screens/settings_screen.dart)), ditambahkan satu section baru di urutan teratas:
- **MANAJEMEN PROYEK (WORKSPACES)**
  - *Proyek Aktif Saat Ini:* [Nama Proyek Aktif]
  - *Kelola Semua Proyek:* Buka layar daftar proyek lengkap, arsip, dan backup.

---

## 22. OFFLINE-FIRST ARCHITECTURE

- **Zero Cloud Mandate:** Seluruh metadata proyek dan data spasial disimpan dalam SQLite lokal (`tracks.db` & `tree_mapping.db`).
- **SharedPreferences Caching:** ID Proyek aktif terakhir disimpan di `SharedPreferences` (`key: 'last_active_project_id'`). Saat aplikasi dibuka kembali secara *offline*, aplikasi langsung membuka proyek terakhir.

---

## 23. BACKUP / PROJECT PACKAGE ARCHITECTURE

Struktur arsip mandiri `.geotrack`:

```text
sample_project.geotrack (ZIP format)
├── manifest.json            # Version, export date, device info
├── project.json             # Project table dump
├── features.geojson         # All points, lines, polygons
├── tracks/
│   ├── track_1.gpx
│   └── track_2.gpx
├── tree_mapping/
│   ├── sessions.json
│   └── trees.geojson
├── layers/
│   └── estate_boundary.geojson
└── photos/
    ├── photo_001.jpg
    └── photo_002.jpg
```

---

## 24. PROJECT DELETE & ARCHIVE STRATEGY

### A. Archive Project:
- `projects.status = 'archived'`
- Data tetap tersimpan utuh di database, tetapi tidak muncul di selector cepat TopBar. Dapat dipulihkan kapan saja via menu Pengaturan.

### B. Delete Project (Hard Delete):
- **Safety Rule:** Proyek Default tidak dapat dihapus jika merupakan satu-satunya proyek.
- **Cascade Deletion:** Menghapus seluruh rekaman terkait di `waypoints`, `field_markings`, `field_marking_photos`, `lines`, `areas`, `tracks`, `track_points`, `imported_layers`, `tree_mapping_sessions`, dan `tree_mapping_records`.
- **File Clean-up:** Menghapus folder fisik `{app_documents}/projects/{deleted_project_id}/` untuk menghemat ruang memori HP.

---

## 25. STATE & RIVERPOD PROVIDER IMPACT TABLE

| Provider State | Current Owner | Project Relation (Phase 2) | Required Change | Risk |
|---|---|---|---|---|
| `activeProjectProvider` | *Baru* | Master Project State | Buat `StateNotifierProvider<ActiveProjectNotifier, Project?>` | Low |
| `projectsListProvider` | *Baru* | Daftar Proyek | Buat `FutureProvider<List<Project>>` | Low |
| `waypointsProvider` | `TrackDatabase` | Filtered by `activeProjectId` | Ubah query `getAllWaypoints(projectId)` | Low |
| `fieldMarkingsProvider` | `TrackDatabase` | Filtered by `activeProjectId` | Ubah query `getAllFieldMarkings(projectId)` | Low |
| `linesProvider` | `TrackDatabase` | Filtered by `activeProjectId` | Ubah query `getAllLines(projectId)` | Low |
| `areasProvider` | `TrackDatabase` | Filtered by `activeProjectId` | Ubah query `getAllAreas(projectId)` | Low |
| `tracksProvider` | `TrackDatabase` | Filtered by `activeProjectId` | Ubah query `getAllTracks(projectId)` | Low |
| `importedLayersProvider` | `TrackDatabase` | Filtered by `activeProjectId` | Ubah query `getAllImportedLayers(projectId)` | Low |
| `treeMappingHistoryProvider`| `TreeMappingRepo`| Filtered by `activeProjectId`| Ubah query `getAllSessions(projectId)` | Low |
| `trackingStatsProvider` | Service Isolate | Passes `projectId` | Teruskan `activeProjectId` saat start track | Low |
| `polygonMarkingProvider` | GIS StateNotifier| Injects `projectId` saat save | Teruskan `activeProjectId` ke `SavePolygonDialog` | Low |
| `measurementProvider` | Transient State | *Tetap Transient* | *Tidak Berubah* | Zero |

---

## 26. REPOSITORY & DATA ACCESS IMPACT

1. **`TrackDatabase` (`lib/features/tracking/data/track_database.dart`):**
   - Tambahkan method CRUD Proyek: `insertProject()`, `updateProject()`, `deleteProject()`, `getAllProjects()`, `getProjectById()`.
   - Perbarui seluruh method retrieval agar menerima parameter opsional/wajib `String? projectId`:
     - `getAllWaypoints({String? projectId})`
     - `getAllFieldMarkings({String? projectId})`
     - `getAllLines({String? projectId})`
     - `getAllAreas({String? projectId})`
     - `getAllTracks({String? projectId})`
     - `getAllImportedLayers({String? projectId})`
2. **`TreeMappingRepository` (`lib/features/tree_mapping/data/tree_mapping_repository.dart`):**
   - Perbarui method `getAllSessions({String? projectId})` dan `insertSession(session)`.

---

## 27. FILE IMPACT (FILES TO CREATE, MODIFY, DELETE)

### Files to CREATE:
1. `lib/features/projects/domain/models/project.dart` — Model entitas `Project`.
2. `lib/features/projects/domain/providers/project_providers.dart` — Provider `activeProjectProvider`, `projectsListProvider`.
3. `lib/features/projects/data/repositories/project_repository.dart` — Repository akses data proyek.
4. `lib/features/projects/presentation/widgets/project_selector_sheet.dart` — Modal pemilih proyek cepat di TopBar.
5. `lib/features/projects/presentation/screens/project_list_screen.dart` — Layar manajemen proyek lengkap.
6. `lib/features/projects/presentation/widgets/create_project_dialog.dart` — Dialog pembuatan proyek baru.

### Files to MODIFY:
1. `lib/features/tracking/data/track_database.dart` — Upgrade skema ke v10, tambah tabel `projects`, migrasi kolom `project_id`.
2. `lib/features/tree_mapping/data/tree_mapping_database.dart` — Upgrade skema ke v2, tambah kolom `project_id`.
3. `lib/features/tree_mapping/data/tree_mapping_repository.dart` — Dukungan filter `projectId`.
4. `lib/features/markers/domain/providers/markers_providers.dart` — Reaktif terhadap `activeProjectProvider`.
5. `lib/features/gis/domain/providers/gis_providers.dart` — Reaktif terhadap `activeProjectProvider`.
6. `lib/features/tracking/domain/providers/tracking_providers.dart` — Mengikat rekaman track ke `activeProjectProvider`.
7. `lib/features/tracking/domain/services/background_tracking_service.dart` — Menyimpan `project_id` saat start track.
8. `lib/features/map/domain/providers/imported_layers_provider.dart` — Reaktif memuat layer proyek aktif.
9. `lib/features/map/presentation/screens/map_screen.dart` — Integrasi ganti proyek, re-render layer, persistensi kamera.
10. `lib/features/map/presentation/widgets/map_top_bar.dart` — Mengaktifkan Project Selector Pill.
11. `lib/features/data_hub/presentation/screens/data_hub_screen.dart` — Filter seluruh 6 sub-tab berdasarkan `activeProjectId`.
12. `lib/features/settings/presentation/screens/settings_screen.dart` — Tambah section Manajemen Proyek.

### Files to DELETE:
- **TIDAK ADA (ZERO FILE DELETION)**.

---

## 28. MIGRATION RISKS & MITIGATION MATRIX

| Potensi Risiko | Tingkat Risiko | Dampak | Strategi Mitigasi Teruji |
|---|---|---|---|
| **Kehilangan data survei pengguna lama saat migrasi** | Kritis | Sangat Tinggi | Gunakan migrasi otomatis *Default Project* dengan nilai default pada `ALTER TABLE`. |
| **Gagal membuka database lama jika upgrade terputus** | Tinggi | Tinggi | Seluruh query migrasi diletakkan dalam blok transaksi SQLite terproteksi (*Atomic Migration*). |
| **Ganti proyek saat GPS tracking sedang merekam** | Sedang | Data terfragmentasi | Terapkan *Safety Interlock*: blokir pergantian proyek sebelum track dihentikan. |
| **Sesi digitasi poligon hilang saat switch proyek** | Sedang | Kerja ulang | Tampilkan dialog konfirmasi: *"Simpan atau batalkan digitasi poligon saat ini?"* |
| **File foto / layer orphan jika proyek dihapus** | Rendah | Memori penuh | Terapkan *Physical File Cleaner* rekursif pada direktori proyek saat hard delete. |

---

## 29. IMPLEMENTATION SUB-PHASES (ROADMAP STEP-BY-STEP)

```text
┌──────────────────────────────────────────────────────────────┐
│ PHASE 2A: Project Data Model & Database Migrations (v10 & v2)│
└──────────────────────────────┬───────────────────────────────┘
                               ▼
┌──────────────────────────────────────────────────────────────┐
│ PHASE 2B: Project Repository & Active Project State Notifier │
└──────────────────────────────┬───────────────────────────────┘
                               ▼
┌──────────────────────────────────────────────────────────────┐
│ PHASE 2C: Data Isolation Engine (Markers, Lines, Areas, Trk) │
└──────────────────────────────┬───────────────────────────────┘
                               ▼
┌──────────────────────────────────────────────────────────────┐
│ PHASE 2D: UI Components (Project Selector Sheet & TopBar)    │
└──────────────────────────────┬───────────────────────────────┘
                               ▼
┌──────────────────────────────────────────────────────────────┐
│ PHASE 2E: Integration (Data Hub, Background Tracking, AI)    │
└──────────────────────────────┬───────────────────────────────┘
                               ▼
┌──────────────────────────────────────────────────────────────┐
│ PHASE 2F: Project Management & Lifecycle (Create/Edit/Delete)│
└──────────────────────────────┬───────────────────────────────┘
                               ▼
┌──────────────────────────────────────────────────────────────┐
│ PHASE 2G: Automated & Regression Testing Suite Execution     │
└──────────────────────────────────────────────────────────────┘
```

---

## 30. TESTING & VALIDATION PLAN

### A. Unit & Database Migration Tests:
- `test_project_model_serialization.dart`: Verifikasi serialisasi/deserialisasi model `Project`.
- `test_database_migration_v10.dart`: Verifikasi migrasi otomatis data v9 ke v10 tanpa kehilangan baris.
- `test_tree_mapping_migration_v2.dart`: Verifikasi migrasi skema sesi sensus pohon.

### B. Project Isolation Widget & Integration Tests:
- `test_project_isolation.dart`:
  1. Buat Proyek A $\rightarrow$ Buat Titik & Poligon di Proyek A.
  2. Buat Proyek B $\rightarrow$ Verifikasi Proyek B kosong (0 Titik, 0 Poligon).
  3. Buat Track di Proyek B $\rightarrow$ Beralih ke Proyek A.
  4. Verifikasi Track Proyek B tidak muncul di Proyek A.
- `test_project_safety_interlocks.dart`:
  1. Mulai tracking di Proyek A.
  2. Coba ganti ke Proyek B $\rightarrow$ Verifikasi aksi diblokir dengan pesan peringatan.

### C. Offline & Persistence Tests:
- Restart aplikasi $\rightarrow$ Verifikasi aplikasi membuka proyek aktif terakhir beserta koordinat kamera yang sesuai.

---

## 31. ACCEPTANCE CRITERIA (CHECKLIST PHASE 2)

Proyek Phase 2 dinyatakan berhasil dan siap rilis jika memenuhi kriteria:

- [ ] Tabel `projects` berhasil dibuat di SQLite lokal.
- [ ] Seluruh data existing dari Phase 1 bermigrasi otomatis ke "Proyek Default" tanpa kehilangan satu pun record.
- [ ] Pengguna dapat membuat proyek baru dengan nama dan deskripsi.
- [ ] TopBar menampilkan Project Selector Pill yang interaktif.
- [ ] Peta hanya me-render data vektor dan layer raster milik proyek aktif.
- [ ] Beralih proyek mengubah seluruh tampilan data di Peta dan Data Hub secara instan.
- [ ] Pergantian proyek diblokir jika tracking GPS latar belakang sedang aktif.
- [ ] Pengguna dapat mengubah nama, deskripsi, atau mengarsipkan proyek.
- [ ] Seluruh alur kerja proyek berfungsi 100% secara offline tanpa internet.
- [ ] `flutter analyze` menghasilkan **0 error dan 0 warning**.
- [ ] Seluruh suite `flutter test` (termasuk 211 tes existing + tes baru Phase 2) berstatus **PASS**.

---

## 32. OUT OF SCOPE (BATASAN PHASE 2)

Fitur-fitur berikut secara tegas **tidak dikerjakan** pada Phase 2 (dialokasikan untuk Phase berikutnya):
- Sinkronisasi awan (*Cloud synchronization* / Supabase / Firebase).
- Multi-user collaboration / Role-based access control.
- Server GIS Online / GeoServer / WFS-T streaming.
- Post-save interactive vertex geometry mutation.
- Snapping to geometry engine.

---

## 33. DEPENDENCIES

Tidak ada package baru yang diperlukan. Seluruh fungsionalitas dibangun menggunakan dependency existing:
- `sqflite` & `path` (Penyimpanan database relasional)
- `flutter_riverpod` (State management & dependency injection)
- `uuid` (atau format UUID berbasis timestamp mandiri)
- `shared_preferences` (Penyimpanan ID proyek aktif terakhir)
- `flutter_map` & `latlong2` (Peta spasial)

---

## 34. REKOMENDASI & KESIMPULAN ARSITEKTUR

1. **Rekomendasi Arsitektur:** Struktur relasional dengan `project_id` pada level tabel SQLite adalah pendekatan paling efisien, tangguh, dan minim risiko migrasi untuk sistem GIS *offline-first*.
2. **Kesiapan Implementasi:** Rencana arsitektur Phase 2 ini telah sepenuhnya selaras dengan `GIS_PRODUCT_BLUEPRINT.md` dan siap diimplementasikan secara terstruktur ke dalam Sub-Phase 2A s/d 2G setelah mendapatkan persetujuan Project Manager.

---
**STATUS: PERENCANAAN PHASE 2 SELESAI — MENUNGGU PERSETUJUAN (APPROVAL) PROJECT MANAGER SEBELUM EKSEKUSI KODE.**
