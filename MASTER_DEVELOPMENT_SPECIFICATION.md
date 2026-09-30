# MASTER DEVELOPMENT SPECIFICATION

## GeoTrack — Offline Field GIS & High Accuracy GNSS Tracker

### 1. Visi Produk

GeoTrack dikembangkan sebagai aplikasi Android berbasis Flutter yang berfungsi sebagai **offline field mapping, GNSS tracking, navigation, measurement, geospatial data collection, dan field documentation application**.

Aplikasi harus tetap dapat digunakan pada area tanpa koneksi internet untuk aktivitas utama seperti:

* melihat peta;
* menentukan posisi;
* merekam perjalanan;
* melihat kualitas GPS/GNSS;
* melihat satelit;
* membuat waypoint;
* melakukan marking lokasi;
* mengambil foto lokasi;
* memberikan catatan pada lokasi;
* menggambar line dan polygon;
* navigasi ke titik;
* mengukur jarak dan luas;
* menggunakan contour/hillshade;
* membuka layer geospatial;
* melihat history;
* export data.

Internet menjadi fitur tambahan, bukan dependency utama.

---

# 2. Prinsip Arsitektur Utama

## 2.1 Offline First

Seluruh fungsi operasional lapangan harus bekerja dari storage lokal.

```text
Android Device
│
├── Offline Map
├── Vector Data
├── Track Database
├── Waypoints
├── Geo Photos
├── Field Notes
├── Navigation
├── GNSS
├── Compass
├── Measurements
└── Export
```

Tidak boleh ada fungsi inti yang gagal hanya karena internet tidak tersedia.

---

## 2.2 Single Source of Truth untuk Tracking

Audit menemukan saat ini terdapat dua stream GPS yang dapat melakukan recording bersamaan dan berpotensi menghasilkan track ganda.

Arsitektur baru:

```text
                   GPS / GNSS
                       │
                       ▼
              Background Tracking
                    Service
                       │
          ┌────────────┼────────────┐
          │            │            │
          ▼            ▼            ▼
       Database       Events       GNSS Status
          │            │            │
          │            ▼            ▼
          │         Riverpod       UI
          │
          ▼
       Track
```

`BackgroundTrackingService` menjadi satu-satunya komponen yang bertanggung jawab terhadap recording.

`TrackingStatsNotifier` tidak lagi membuat recorder kedua.

Tugas UI hanya:

* menampilkan status;
* menerima event;
* menampilkan statistik;
* mengontrol Start/Pause/Resume/Stop;
* membuat marking/field observation melalui tracking service.

---

# 3. Target GPS/GNSS Engine

## 3.1 Pipeline

```text
GNSS / GPS
     │
     ▼
Raw Position
     │
     ▼
GNSS Quality Check
     │
     ▼
Accuracy Filter
     │
     ▼
Outlier / Suspicious Fix Filter
     │
     ▼
Kalman Filter
     │
     ▼
Movement Analyzer
     │
     ├── Speed
     ├── Heading
     ├── Distance
     ├── Accuracy
     └── Turn Detection
            │
            ▼
     Adaptive Sampling
            │
            ▼
      Track Processor
        │          │
        ▼          ▼
   Raw Storage  Display Track
```

---

# 4. High Accuracy Tracking

GeoTrack tidak boleh mengejar akurasi hanya dengan meningkatkan frekuensi GPS.

Sistem harus menggunakan kombinasi:

* accuracy threshold;
* distance threshold;
* time threshold;
* suspicious-fix detection;
* Kalman filtering;
* adaptive sampling;
* turn detection;
* speed-aware sampling.

### Target perilaku

#### Kondisi diam

```text
Sampling: Low Power
```

#### Jalan normal

```text
Sampling: Normal
```

#### Kecepatan meningkat

```text
Sampling: High
```

#### Mendekati/masuk tikungan

```text
Sampling: Turn Mode
```

#### GPS buruk

```text
Filtering lebih agresif
```

---

# 5. Track Smoothness

Tujuan utama:

> Jalur pada peta harus mengikuti bentuk perjalanan sebenarnya dan tidak terlihat patah-patah, terutama pada tikungan.

Track tidak boleh langsung di-smooth secara agresif karena dapat memotong tikungan.

Data dipisahkan menjadi tiga level:

```text
RAW GPS
   │
   ▼
FILTERED GPS
   │
   ▼
DISPLAY TRACK
```

### RAW GPS

Data asli dari receiver.

Digunakan untuk:

* audit;
* troubleshooting;
* analisis;
* recovery.

### FILTERED GPS

Data yang sudah melalui quality filtering dan Kalman Filter.

Digunakan sebagai sumber utama data tracking.

### DISPLAY TRACK

Geometry yang dioptimalkan untuk visualisasi map tanpa mengubah data pengukuran utama.

---

# 6. Turn Detection

Engine perlu mendeteksi perubahan heading.

Contoh:

```text
178°
176°
173°
168°
150°
128°
110°
```

Jika perubahan heading dan pergerakan menunjukkan kendaraan/pejalan sedang berbelok, sampling otomatis dinaikkan.

```text
STRAIGHT
   │
   ▼
NORMAL SAMPLING
   │
   ▼
TURN DETECTED
   │
   ▼
HIGH RESOLUTION
   │
   ▼
TURN COMPLETE
   │
   ▼
NORMAL SAMPLING
```

Dengan demikian track lurus hemat energi, tetapi tikungan tetap detail.

---

# 7. Battery & Thermal Strategy

Prioritas:

```text
Accuracy
   +
Smooth Track
   +
Low Battery
   +
Low Heat
```

## 7.1 GPS

Jangan menggunakan polling 1 detik terus-menerus.

Gunakan adaptive sampling.

## 7.2 Database

Jangan melakukan SQLite insert untuk setiap callback GPS.

Gunakan buffer:

```text
GPS Point
   ↓
Memory Buffer
   ↓
20–50 points
   ↓
Batch Insert
```

## 7.3 Rendering

Map tidak boleh rebuild seluruh polyline setiap GPS update.

Gunakan incremental update.

```text
Existing Track
      +
New Segment
      ↓
Map Update
```

## 7.4 UI

UI diagnostik seperti jumlah satelit dan signal tidak perlu rebuild seluruh map.

---

# 8. GNSS Status

GeoTrack harus memiliki halaman dan indikator GNSS.

Informasi minimum:

```text
Fix Status
Accuracy
Altitude
Speed
Heading
Satellites Visible
Satellites Used
```

Informasi lanjutan:

```text
GPS
Galileo
BeiDou
GLONASS
QZSS
SBAS
Average C/N0
Multi-band capability
```

Perbedaan penting:

```text
Visible Satellites
≠
Used in Fix
```

UI harus menampilkan keduanya.

---

# 9. GNSS Dashboard

Contoh tampilan:

```text
GPS / GNSS

● FIXED

Accuracy             2.4 m
Altitude             128.6 m
Speed                 4.7 km/h
Heading                   183°

SATELLITES

Visible                    27
Used in Fix                18

GPS                         8
Galileo                     5
BeiDou                      4
GLONASS                     1
QZSS                        0

Avg Signal            36 dB-Hz

Multi-band                  YES
```

Status kualitas:

```text
EXCELLENT
GOOD
FAIR
POOR
NO FIX
```

Kategori tersebut merupakan indikator aplikasi dan tidak boleh diperlakukan sebagai jaminan akurasi absolut.

---

# 10. Satellite Sky View

Tambahkan halaman:

```text
GNSS
├── Overview
├── Satellite List
├── Sky View
└── Signal
```

Sky View:

```text
               N
            0°

       ●             ●


  W              DEVICE             E


       ●       ●        ●

            180°
               S
```

Setiap satellite dapat menampilkan:

```text
Satellite ID
Constellation
Elevation
Azimuth
C/N0
Used In Fix
Frequency
```

---

# 11. Map Engine

Map Screen menjadi pusat aplikasi.

Struktur:

```text
                    MAP
                     │
        ┌────────────┼────────────┐
        │            │            │
     Base Map     Layers       GPS
        │            │            │
     MBTiles      Vector       Position
                    │
            ┌───────┼────────┐
            │       │        │
         Track   Waypoint   Area
                    │
               Geo-Photo
                    │
                 Notes
```

---

# 12. Map Display Modes

GeoTrack menyediakan:

### North Up

Utara selalu di atas.

### Follow

Posisi user diikuti kamera.

### Course Up

Map mengikuti arah pergerakan.

### Compass

Map mengikuti heading perangkat.

### Free Rotate

User dapat memutar map secara manual.

---

# 13. Map Styles

Sediakan preset:

```text
MAP STYLE

○ Standard
○ Topographic
○ Satellite
○ Terrain
○ Dark
```

Semua map yang diperlukan untuk operasi offline disimpan lokal.

---

# 14. Contour

Tambahkan layer:

```text
CONTOUR

☐ Contour 5 m
☐ Contour 10 m
```

Contour berasal dari dataset elevation/DEM atau dataset contour yang disediakan untuk perangkat.

Jangan membuat contour dari altitude GPS setiap callback.

---

# 15. Hillshade

Tambahkan:

```text
☐ Hillshade
```

Hillshade dapat ditempatkan sebagai overlay di bawah vector layer.

Contoh:

```text
Base Map
   ↓
Hillshade
   ↓
Contour
   ↓
Estate Boundary
   ↓
Track
   ↓
Waypoint
   ↓
Geo-Photo
   ↓
GPS Position
```

---

# 16. Layer Manager

UI layer harus sederhana.

Contoh:

```text
LAYERS

MAP
☑ Base Map

GPS
☑ Current Position
☑ Accuracy Circle
☑ Heading

TRACK
☑ Active Track

FEATURES
☑ Waypoints
☐ Lines
☐ Areas
☐ Geo-Photos

GIS
☐ Estate Boundary
☐ Road
☐ Block
☐ Drainage

TERRAIN
☐ Contour
☐ Hillshade
```

Setiap layer dapat:

* show/hide;
* rename;
* reorder;
* delete;
* inspect.

---

# 17. Waypoint & Field Marking

Waypoint dikembangkan menjadi fitur **Field Marking** agar user dapat menandai lokasi saat sedang tracking tanpa menghentikan recording.

## 17.1 Prinsip Utama

Saat tracking:

```text
TRACKING
   │
   ├── Continue recording
   │
   └── MARK LOCATION
```

Marking tidak menghentikan atau me-restart tracking.

---

# 18. Quick Marking

Pada Map Screen harus tersedia tombol:

```text
[ MARK ]
```

Ketika ditekan:

```text
CURRENT POSITION
       │
       ▼
CREATE FIELD MARK
```

Koordinat otomatis diambil dari posisi GNSS terbaru.

Sistem harus menyimpan:

```text
Latitude
Longitude
Altitude
Accuracy
Heading
Speed
Timestamp
Track ID
```

Jika user sedang melakukan tracking, marking harus otomatis memiliki relasi ke `track_id`.

Dengan demikian nanti dapat diketahui:

> marking ini dibuat ketika user sedang berada pada track perjalanan tertentu.

---

# 19. Foto Camera pada Marking

Setiap marking dapat memiliki foto langsung dari camera perangkat.

Flow:

```text
MARK LOCATION
      │
      ▼
Capture Photo
      │
      ▼
Photo Preview
      │
      ▼
Add Note
      │
      ▼
SAVE MARKING
```

User tidak perlu keluar dari workflow tracking.

---

# 20. Timestamp Foto

Setiap foto marking harus mempunyai **timestamp otomatis**.

Minimal:

```text
Tanggal
Jam
```

Timestamp berasal dari waktu device saat foto dibuat.

Informasi timestamp juga harus disimpan sebagai metadata database:

```text
photo_created_at
```

Selain metadata aplikasi, GeoTrack direkomendasikan mempunyai **timestamp overlay pada foto** agar informasi tetap terlihat ketika foto dibagikan di luar aplikasi.

Contoh:

```text
┌──────────────────────────────┐
│                              │
│          FOTO LOKASI         │
│                              │
│                              │
│                              │
│  24 Sep 2026 • 13:42:18     │
└──────────────────────────────┘
```

Timestamp overlay dibuat oleh aplikasi setelah pengambilan foto.

---

# 21. Geo-Photo Information

Untuk setiap foto marking, simpan:

```text
photo_id
marking_id
file_path
created_at
latitude
longitude
altitude
accuracy
heading
speed
```

Sehingga foto bukan hanya file gambar, tetapi menjadi **georeferenced field observation**.

Contoh:

```text
Photo
   +
Coordinate
   +
Timestamp
   +
Track
   +
Note
```

---

# 22. Catatan pada Marking

Saat membuat marking, user dapat memberikan catatan.

Contoh:

```text
MARK LOCATION

Kategori
[ Jalan Rusak       ▼ ]

Foto
[ CAMERA ]

Catatan
"Jalan berlubang sepanjang ±20 meter.
Perlu dilakukan perbaikan."

[ SAVE MARKING ]
```

Catatan harus bisa diberikan tanpa harus mengisi banyak field.

Text area:

```text
Catatan / Observasi
```

harus menjadi field utama.

---

# 23. Kategori Marking

Marking dapat mempunyai kategori.

Default:

```text
Boundary
Road
Bridge
Drainage
Tree
Pest
Disease
Facility
Sample
Damage
Maintenance
Other
```

Kategori sebaiknya dapat dikonfigurasi di Settings.

Untuk kebutuhan perkebunan dapat ditambahkan:

```text
Blok
Pokok Sampel
Hama
Penyakit
Jalan
Parit
Jembatan
Patok
Kerusakan
Replanting
Areal Kerja
Fasilitas
Other
```

---

# 24. Marking UI

Saat tracking aktif, jangan membuka form besar.

Quick flow:

```text
[ MARK ]
   │
   ▼
┌─────────────────────────┐
│ MARK LOCATION           │
│                         │
│ GPS   2.4 m             │
│ 3°45'12.1"S             │
│ 98°40'22.3"E            │
│                         │
│ [ TAKE PHOTO ]          │
│                         │
│ Category                │
│ [ Road             ▼ ]  │
│                         │
│ Note                    │
│ [.....................] │
│                         │
│ [ SAVE ]                │
└─────────────────────────┘
```

Setelah `SAVE`, user langsung kembali ke map dan tracking tetap berjalan.

---

# 25. Marking dari Kamera

Selain tombol `MARK`, aplikasi dapat menyediakan:

```text
Quick Camera Mark
```

Flow:

```text
CAMERA
  │
  ▼
Capture
  │
  ▼
Auto Attach GPS
  │
  ▼
Add Note
  │
  ▼
Save Geo-Photo
```

Ini berguna ketika operator melihat objek penting secara tiba-tiba.

---

# 26. Accuracy Lock untuk Marking

Untuk marking yang membutuhkan akurasi lebih tinggi, aplikasi dapat mempunyai opsi:

```text
WAIT FOR BETTER GPS
```

Contoh:

```text
Current Accuracy: 8.7 m

Waiting...

Accuracy: 4.3 m
Accuracy: 2.8 m
Accuracy: 2.1 m

[ SAVE MARK ]
```

User tidak wajib menunggu jika kebutuhan lapangan tidak memerlukan akurasi tinggi.

Mode dapat:

```text
Quick Mark
Precision Mark
```

---

# 27. Marking Detail

Setelah disimpan:

```text
FIELD MARKING

Patok Batas Blok A12

24 Sep 2026
13:42:18

Accuracy       2.1 m
Altitude       128.4 m

Location
3°45'12.1"S
98°40'22.3"E

Note
"Patok batas ditemukan dalam kondisi miring."

[ PHOTO ]
[ NAVIGATE ]
[ EDIT ]
```

---

# 28. Geo-Photo Layer

Foto marking menjadi layer tersendiri:

```text
FEATURES

☑ Waypoints
☑ Geo-Photos
☐ Lines
☐ Areas
```

Pada map:

```text
       📷
       │
───────●─────── Track
```

Tap icon kamera:

```text
PHOTO
Patok Batas A12
24 Sep 2026 13:42
```

---

# 29. Photo Gallery

Sediakan halaman:

```text
FIELD RECORDS
```

Mode:

```text
Map
List
Gallery
```

Gallery:

```text
┌──────┐ ┌──────┐ ┌──────┐
│ FOTO │ │ FOTO │ │ FOTO │
└──────┘ └──────┘ └──────┘

Patok A12
Jalan Rusak
Parit 03
```

Tap foto → detail georeference dan catatan.

---

# 30. Database Model — Field Marking

Tambahkan entity:

```text
field_markings
```

Contoh field:

```text
id
track_id
category_id
title
note
latitude
longitude
altitude
accuracy
heading
speed
created_at
updated_at
```

Photo:

```text
field_marking_photos

id
marking_id
file_path
original_file_name
created_at
latitude
longitude
altitude
accuracy
timestamp_overlay
```

Dengan struktur ini satu marking dapat mempunyai lebih dari satu foto.

```text
Field Marking
      │
      ├── Photo 1
      ├── Photo 2
      └── Photo 3
```

---

# 31. Data Relationship

```text
TRACK
 │
 ├── TRACK POINTS
 │
 ├── FIELD MARKING
 │      ├── PHOTO
 │      ├── NOTE
 │      └── CATEGORY
 │
 ├── WAYPOINT
 │
 ├── LINE
 │
 └── AREA
```

Ini membuat hasil tracking dapat menjadi **field survey record**, bukan hanya garis perjalanan.

---

# 32. Export Field Marking

Export harus mempertahankan:

```text
Coordinate
Timestamp
Category
Note
Photo reference
Track relation
```

Format yang dapat digunakan:

```text
GeoJSON
KML
KMZ
CSV
```

Untuk KML/KMZ, foto dapat dikaitkan sebagai description/attachment sesuai format export yang diterapkan.

---

# 33. Tracking Screen

Tracking harus mempunyai dua level.

## Compact

Untuk penggunaan sehari-hari:

```text
TRACKING

● RECORDING

03.42 km
01:24:17

4.7 km/h
2.4 m

[ MARK ]
[ PAUSE ]
```

Tombol `MARK` harus memiliki posisi yang mudah dijangkau dengan satu tangan.

## Detailed

Untuk pemeriksaan:

```text
TRACK

Distance       03.42 km
Duration       01:24:17
Moving Time    01:13:08
Avg Speed      04.1 km/h
Max Speed      08.8 km/h
Altitude       128.6 m
Min Altitude    91.2 m
Max Altitude   142.5 m
GPS Accuracy    2.4 m
Points          1,274
Markings            7
Photos              5
```

---

# 34. UI/UX Philosophy

UI jangan dibuat seperti dashboard enterprise yang penuh card.

Untuk field application, prioritas:

```text
MAP
 ↓
POSITION
 ↓
PRIMARY ACTION
 ↓
STATUS
```

Bukan:

```text
Dashboard
30 cards
10 charts
20 buttons
```

---

# 35. Map Screen — Layout Utama

```text
┌─────────────────────────────────────────┐
│  ← MAP NAME              18/27 ● 2.4m  │
├─────────────────────────────────────────┤
│                                         │
│                                         │
│                  MAP                    │
│                                         │
│                    ▲                    │
│                  TRACK                  │
│                                         │
│                              📷         │
│                                         │
│          ┌────┐                         │
│          │ 🧭 │                         │
│          └────┘                         │
│                                         │
├─────────────────────────────────────────┤
│ Distance    Speed    Accuracy           │
│ 03.42 km    4.7 km/h   2.4 m            │
├─────────────────────────────────────────┤
│ [LOCATE] [MARK] [TRACK] [LAYERS]       │
└─────────────────────────────────────────┘
```

`MARK` menjadi primary field action saat tracking.

---

# 36. Floating Action

Primary actions:

```text
Locate
Mark
Track
Layers
```

Ketika `Mark` ditekan saat tidak tracking:

```text
MARK LOCATION

● Current Position
● Select Position on Map
```

Ketika tracking aktif:

```text
MARK CURRENT LOCATION
```

Ini membuat workflow berbeda sesuai konteks.

---

# 37. Tracking Button

### Idle

```text
● START TRACKING
```

### Recording

```text
■ STOP
Ⅱ PAUSE
📍 MARK
```

### Paused

```text
▶ RESUME
■ STOP
📍 MARK
```

Marking tetap tersedia selama tracking berjalan.

---

# 38. GNSS Indicator

Top bar:

```text
● 18/27
2.4 m
```

Tap:

```text
GNSS STATUS
```

Ini lebih ringkas daripada menampilkan semua diagnostik sepanjang waktu.

---

# 39. Bottom Sheet

Detail objek sebaiknya muncul dalam bottom sheet.

Contoh:

```text
FIELD MARKING

Patok Batas 12

📷 2 Photos

Accuracy      2.3 m
Altitude      127.4 m
Created       24 Sep 2026

"Patok dalam kondisi miring."

[EDIT]      [NAVIGATE]
```

---

# 40. One-Hand Operation

Untuk field use:

* primary controls berada di area bawah;
* tombol penting memiliki target sentuh besar;
* action yang sering digunakan tidak berada di pojok atas;
* map tetap bisa digunakan tanpa membuka banyak menu;
* swipe/bottom-sheet digunakan untuk detail;
* long press digunakan untuk contextual map action;
* `MARK` dapat diakses tanpa meninggalkan tracking screen;
* foto dan catatan harus dapat dibuat dalam sedikit langkah.

---

# 41. Visual Design

Aplikasi menggunakan gaya:

**Professional Field GIS**

Karakter:

* dark map-friendly interface;
* typography sederhana;
* kontras tinggi;
* data numerik mudah dibaca;
* iconografi sederhana;
* tidak menggunakan dekorasi berlebihan;
* card seminimal mungkin;
* spacing rapat tetapi tetap touch-friendly.

Map tetap menjadi visual utama.

---

# 42. Database Model

Recommended entities:

```text
maps
map_layers

tracks
track_points_raw
track_points_filtered

waypoints
field_markings
field_marking_photos
lines
areas

vector_layers
vector_features

track_statistics
navigation_sessions

app_settings
gps_settings
map_settings
marking_settings
```

Untuk tahap awal, `sqflite` dapat dipertahankan karena implementasi saat ini sudah berjalan; migrasi ORM tidak perlu menjadi prioritas sebelum kebutuhan data benar-benar meningkat.

---

# 43. Import / Export

### Import

```text
GPX
KML
KMZ
SHP
GeoJSON
GeoPackage
```

### Export

```text
GPX
KML
KMZ
GeoJSON
CSV
```

Selain track, export juga harus dapat mencakup field markings.

---

# 44. Map Cache

`Clear Tile Cache` harus benar-benar membersihkan:

```text
Memory Cache
+
Disk Cache
```

---

# 45. Lifecycle

Background tracking tidak boleh bergantung pada lifecycle UI.

Model:

```text
Flutter UI
    │
    │ command
    ▼
Background Service
    │
    ├── GPS
    ├── Recording
    ├── Database
    ├── Field Marking
    └── Notification
```

Jika UI mati:

```text
Background Tracking
       ↓
    CONTINUE
```

---

# 46. Development Phases

## Phase 1 — Tracking Core Stabilization

```text
1. Remove dual recording
2. Single GPS stream
3. Background service menjadi recorder utama
4. Pause / Resume
5. Batch database write
6. Lifecycle hardening
```

## Phase 2 — High Accuracy GNSS

```text
1. GPS quality filtering
2. Outlier detection
3. Kalman Filter
4. Adaptive sampling
5. Turn detection
6. Raw / Filtered track separation
```

## Phase 3 — GNSS Diagnostics

```text
1. Satellite count
2. Used in Fix
3. Constellation
4. C/N0
5. Sky View
6. GNSS capability
```

## Phase 4 — Map UX

```text
1. North Up
2. Follow
3. Course Up
4. Compass
5. Layer Manager
6. Better toolbar
7. Bottom sheets
8. Field-friendly controls
```

## Phase 5 — Field Marking & Geo-Photo

```text
1. Waypoint model
2. Field Marking model
3. Quick Mark
4. Camera integration
5. Photo timestamp overlay
6. Photo metadata
7. Field notes
8. Categories
9. Geo-Photo layer
10. Photo gallery
11. Precision Mark mode
```

## Phase 6 — Geospatial Features

```text
1. Line
2. Polygon
3. Measurement
4. Photo feature
```

## Phase 7 — Terrain

```text
1. Contour
2. Hillshade
3. Terrain layer
```

## Phase 8 — Navigation

```text
1. Navigate to coordinate
2. Navigate to waypoint
3. Bearing
4. Distance
5. Direction
```

## Phase 9 — GIS Import / Export

```text
1. GPX
2. KML
3. KMZ
4. GeoJSON
5. Shapefile
6. GeoPackage
```

---

# 47. Acceptance Criteria

## Tracking

```text
✅ Tidak ada dual recording
✅ Tidak ada duplicate track
✅ Start / Pause / Resume / Stop stabil
✅ Tracking tetap berjalan ketika UI tidak aktif
✅ Marking dapat dibuat ketika tracking aktif
✅ Marking tidak menghentikan tracking
```

## Accuracy

```text
✅ GPS outlier terfilter
✅ Track lebih stabil
✅ Tikungan tetap mengikuti pergerakan
✅ Tidak memotong tikungan secara berlebihan
✅ Marking menggunakan posisi GNSS terbaru
✅ Precision Mark dapat menunggu accuracy yang lebih baik
```

## Battery

```text
✅ Adaptive sampling aktif
✅ Database menggunakan batching
✅ Map tidak full rebuild setiap GPS update
✅ CPU/GPU workload terkontrol
✅ Camera hanya aktif ketika dibutuhkan
```

## GNSS

```text
✅ Visible satellites
✅ Used-in-fix
✅ Constellation
✅ Signal data
✅ Accuracy
✅ Sky View
```

## Field Marking

```text
✅ Mark current location
✅ Camera capture
✅ Automatic timestamp
✅ Timestamp overlay pada foto
✅ GPS coordinate tersimpan
✅ Accuracy tersimpan
✅ Altitude tersimpan
✅ Heading tersimpan
✅ Speed tersimpan
✅ Note tersimpan
✅ Category tersimpan
✅ Foto dapat dibuka kembali
✅ Satu marking dapat mempunyai beberapa foto
✅ Marking dapat ditampilkan sebagai layer
✅ Marking dapat diedit
✅ Marking dapat dihapus
✅ Marking dapat dinavigasikan kembali
```

## Offline

```text
✅ Map
✅ GPS
✅ Tracking
✅ Field Marking
✅ Camera
✅ Photo
✅ Notes
✅ Navigation
✅ Measurement
✅ Contour
✅ History
✅ Export
```

## UI

```text
✅ Map menjadi pusat interface
✅ One-hand operation
✅ Primary action jelas
✅ MARK mudah dijangkau
✅ Detail menggunakan bottom sheet
✅ Diagnostik tersedia tanpa memenuhi layar
✅ Proses marking tidak mengganggu tracking
```

---

# 48. Prinsip Akhir Produk

GeoTrack tidak boleh terasa seperti:

> "aplikasi database yang memiliki peta."

GeoTrack harus terasa seperti:

> **"alat kerja lapangan yang dapat merekam perjalanan sekaligus mendokumentasikan apa yang ditemukan di sepanjang perjalanan."**

Urutan prioritas UI:

```text
1. SEE
2. KNOW WHERE I AM
3. RECORD
4. MARK
5. PHOTOGRAPH
6. NOTE
7. NAVIGATE
8. MEASURE
9. ANALYZE
```

Urutan prioritas engine:

```text
Accuracy
   ↓
Reliability
   ↓
Battery
   ↓
Performance
   ↓
UX
```

## Target akhir

Seorang operator dapat:

```text
START TRACKING
      │
      ▼
Berjalan / berkendara
      │
      ├───────────────┐
      │               │
      ▼               ▼
   Track            Temukan objek
      │               │
      │               ▼
      │            MARK
      │               │
      │          TAKE PHOTO
      │               │
      │          ADD NOTE
      │               │
      │          SAVE LOCATION
      │               │
      └───────┬───────┘
              ▼
        CONTINUE TRACKING
              │
              ▼
             STOP
              │
              ▼
     Track + Markings + Photos
```

Hasil akhir bukan hanya:

```text
"User berjalan 3.4 km"
```

tetapi:

```text
Track 3.4 km

├── 7 Field Markings
├── 5 Photos
├── 7 Notes
├── 4 Categories
└── seluruh data terikat pada koordinat dan timestamp
```

Dengan demikian GeoTrack menjadi **offline field data collection tool**, bukan hanya GPS tracker.
