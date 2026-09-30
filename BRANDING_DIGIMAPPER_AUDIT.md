# BRANDING DIGIMAPPER — ARCHITECTURAL AUDIT & IMPLEMENTATION PLAN

**Target Product Name:** DigiMapper  
**Target Tagline:** Offline Mobile GIS & Field Mapping  
**Current Baseline:** GeoTrack / Mobile GIS (`avenza_style`) — Phase 3D Complete  
**Audit Mode:** READ-ONLY AUDIT & IMPLEMENTATION PLAN ONLY  

---

## 1. Current Branding Overview

Saat ini aplikasi menggunakan identitas visual dan penamaan warisan (*legacy*) dari fase prototipe:
- **Nama Tampilan Aplikasi (*App Display Name*):** `geotrack` (Android launcher label), `GeoTrack GIS` (`MaterialApp.title`), `GeoTrack Prototype` / `GeoTrack Mobile GIS` (Header, Ekspor KML/GPX/GeoJSON, About Dialog).
- **Icon Aplikasi:** Default Flutter placeholder icon (`ic_launcher.png`) di seluruh direktori `mipmap-hdpi/mdpi/xhdpi/xxhdpi/xxxhdpi`.
- **Splash Screen:** Menggunakan default Android `LaunchTheme` dengan `launch_background.xml` (blank white / standard Android window background tanpa logo/branding).
- **Tema & Warna:**
  - `AppTheme.darkTheme` berpusat pada palette hijau generic Material 2 (`#2E7D32`, `#66BB6A`, `#1B5E20`) dan `#0F0F0F` / `#1E1E1E`.
  - Berbagai komponen UI (Data Hub, Inspector, Layer Manager, Bottom Bar) menggunakan hardcoded `Colors.tealAccent`, `Colors.teal`, `Color(0xFF0F172A)`, `Color(0xFF141F2C)`.
- **Target Branding Baru:**
  - **Nama:** **DigiMapper**
  - **Tagline:** **Offline Mobile GIS & Field Mapping**
  - **Logo Reference:** Bentuk huruf **D**, geometri bidang/peta (*field geometry*), pin lokasi di bagian tengah, aksen warna *Primary Dark Green*, *Vivid Green*, *Lime Accent*, dan *Earth/Soil Tone*.

---

## 2. Application Name Sources Audit

Hasil pencarian menyeluruh terhadap seluruh file konfigurasi dan UI:

| No | Lokasi Konfigurasi / File | Nilai Saat Ini | Tipe Nilai | Status Rencana Rebranding |
|---|---|---|---|---|
| 1 | [`android/app/src/main/AndroidManifest.xml`](file:///d:/Project_Apps/avenza_style/android/app/src/main/AndroidManifest.xml#L14) | `android:label="geotrack"` | Hardcoded String (Manifest) | **Ubah ke `"DigiMapper"`** |
| 2 | [`lib/main.dart`](file:///d:/Project_Apps/avenza_style/lib/main.dart#L26) | `title: 'GeoTrack GIS'` | Hardcoded String (Flutter Widget) | **Ubah ke `'DigiMapper'`** |
| 3 | [`lib/features/settings/presentation/screens/settings_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/settings/presentation/screens/settings_screen.dart#L137) | `subtitle: Text('GeoTrack Mobile GIS Team')` | UI Display String | **Ubah ke `'DigiMapper Field GIS Team'`** |
| 4 | [`lib/features/gis/domain/services/gis_export_service.dart`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/services/gis_export_service.dart#L338) | `'generator': 'GeoTrack Mobile GIS (Phase 3D)'`, `<description>Diekspor menggunakan GeoTrack Mobile GIS</description>` | Metadata Generator String | **Ubah ke `'DigiMapper - Offline Mobile GIS & Field Mapping'`** |
| 5 | [`lib/features/gis/domain/services/geojson_service.dart`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/services/geojson_service.dart#L567) | `'generator': 'GeoTrack Offline GIS (Phase 7)'` | Metadata Generator String | **Ubah ke `'DigiMapper Engine'`** |
| 6 | [`lib/features/tracking/domain/services/background_tracking_service.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/domain/services/background_tracking_service.dart#L18) | `channelName = 'GeoTrack Tracking'`, `initialNotificationTitle: 'GeoTrack Tracking'`, `notifTitle = "GeoTrack Recording"` | OS Notification String | **Ubah ke `'DigiMapper Tracking'`, `'DigiMapper Recording'`** |
| 7 | [`lib/features/tracking/data/kml_exporter.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/data/kml_exporter.dart#L17) | `<description>Recorded with GeoTrack Prototype</description>` | Export Metadata String | **Ubah ke `'Recorded with DigiMapper'`** |
| 8 | [`lib/features/tracking/data/gpx_exporter.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/data/gpx_exporter.dart#L12) | `creator="GeoTrack Prototype"` | Export Metadata String | **Ubah ke `creator="DigiMapper"`** |
| 9 | [`lib/features/gis/presentation/widgets/export_gis_dialog.dart`](file:///d:/Project_Apps/avenza_style/lib/features/gis/presentation/widgets/export_gis_dialog.dart#L222) | `subject: 'Data GIS GeoTrack - ...'` | OS Share Sheet Subject | **Ubah ke `'Data GIS DigiMapper - ...'`** |
| 10 | [`pubspec.yaml`](file:///d:/Project_Apps/avenza_style/pubspec.yaml#L1) | `name: geotrack`, `description: "A new Flutter project."` | Package Name / Metadata | **TETAPKAN `name: geotrack` (Internal Dart Package)**; Ubah deskripsi ke `"DigiMapper - Offline Mobile GIS & Field Mapping"` |
| 11 | [`android/app/build.gradle.kts`](file:///d:/Project_Apps/avenza_style/android/app/build.gradle.kts#L25) | `applicationId = "com.ichsan.geotrack"` | Android OS Package Identifier | **TETAP `com.ichsan.geotrack` (STABIL - Jangan Ubah)** |
| 12 | [`windows/runner/Runner.rc`](file:///d:/Project_Apps/avenza_style/windows/runner/Runner.rc#L98), [`web/manifest.json`](file:///d:/Project_Apps/avenza_style/web/manifest.json#L2) | `"ProductName", "geotrack"` | Desktop/Web Metadata | **Ubah ke `"DigiMapper"` jika relevan untuk metadata** |

---

## 3. Application Icon Audit

### A. Kondisi Asset Icon Saat Ini
- **Lokasi Icon Android:**
  - `android/app/src/main/res/mipmap-mdpi/ic_launcher.png` (48x48 px, default Flutter logo)
  - `android/app/src/main/res/mipmap-hdpi/ic_launcher.png` (72x72 px, default Flutter logo)
  - `android/app/src/main/res/mipmap-xhdpi/ic_launcher.png` (96x96 px, default Flutter logo)
  - `android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png` (144x144 px, default Flutter logo)
  - `android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png` (192x192 px, default Flutter logo)
- **Mekanisme Icon:** Manual bitmap launcher icon, belum menggunakan Android Adaptive Icon (`res/mipmap-anydpi-v26/ic_launcher.xml` foreground/background).
- **Dependency Generator:** Belum ada `flutter_launcher_icons` di `dev_dependencies` `pubspec.yaml`.

### B. Target Brand Icon DigiMapper
- **Karakteristik Visual:**
  - Huruf **D** tebal dan modern dengan sudut melengkung halus.
  - Bidang poligon/grid spasial terintegrasi pada kontur huruf D.
  - Pin penanda lokasi (*location pin*) di pusat logo.
  - Nuansa warna: *Primary Dark Green* (`#0F5132`), *Vivid Green* (`#16A34A`), dengan aksen *Lime* (`#84CC16`).
- **Rekomendasi Arsitektur Icon:**
  - Siapkan master asset resolusi tinggi: `assets/branding/digimapper_logo.png` (1024x1024) dan `assets/branding/digimapper_icon_foreground.png`.
  - Tambahkan konfigurasi `flutter_launcher_icons` pada `dev_dependencies` untuk menghasilkan set lengkap adaptive icon (Android 8.0+ & legacy mipmap).

---

## 4. Splash Screen Audit

### A. Implementasi Splash Saat Ini
- **Mekanisme:** Default Android OS cold-start splash via `LaunchTheme` (`styles.xml`).
- **Drawable:** `android/app/src/main/res/drawable/launch_background.xml` dan `drawable-v21/launch_background.xml` hanya mendefinisikan background layer putih/warna dasar tanpa logo atau text.
- **Flutter Layer Splash:** Belum ada custom widget splash screen atau `flutter_native_splash`. Aplikasi langsung merender `MainScreen` di `lib/main.dart`.

### B. Target Brand Splash DigiMapper
- **Native Splash (Cold Start):**
  - Background: Dark Brand Surface (`#0F172A` atau `#0F5132`).
  - Center Logo: DigiMapper vector/bitmap logo.
- **In-App Splash Screen (Opsional / Micro-transition):**
  - Tampilan elegan: Logo DigiMapper + Teks "DigiMapper" + Tagline "Offline Mobile GIS & Field Mapping" + Indikator inisialisasi modul database/lokasi.

---

## 5. Current Color System & Inventory

### A. Inventaris Warna Eksisting

```mermaid
graph TD
    subgraph "Global Theme (AppTheme)"
        P1["primaryGreen: #2E7D32"]
        P2["lightGreen: #66BB6A"]
        P3["darkGreen: #1B5E20"]
        P4["accentColor: #81C784"]
        N1["darkGrey: #121212"]
        N2["surfaceGrey: #1E1E1E"]
        N3["backgroundGrey: #0F0F0F"]
    end
    subgraph "Hardcoded UI Colors (Active across Components)"
        H1["Teal Accent: Colors.tealAccent / #00BFA5"]
        H2["Slate Dark Bg: #0F172A / #141F2C / #1E293B"]
        H3["Active GPS Track: #1E88E5 (Blue)"]
        H4["Polygon Defaults: #3300E676 / #00E676 (Green)"]
        H5["Line Defaults: #2196F3 / #00E5FF (Cyan/Blue)"]
    end
```

### B. Kategorisasi & Mapping ke Brand DigiMapper

| Kategori | Warna Eksisting | Karakter / Penggunaan | Mapping ke DigiMapper Palette | Kode Warna Baru |
|---|---|---|---|---|
| **Primary Brand** | `#2E7D32` (Generic Green) | Primary buttons, active states, FAB | **Primary Dark Green & Vivid Green** | `#0F5132` (Dark) & `#16A34A` (Vivid) |
| **Brand Accent** | `#81C784` / `Colors.tealAccent` | Highlight, chips, active border, icons | **Accent Lime & Tech Teal** | `#84CC16` (Lime Accent) / `#10B981` (Teal Sub-accent) |
| **Earth / Field** | *Belum ada standar* | Sektor pertanian, survei batas, poligon lahan | **Earth / Field Accent** | `#8B5E3C` (Warm Soil / Field Accent) |
| **Dark Canvas** | `#0F0F0F`, `#0F172A` | Background scaffold aplikasi | **Dark Slate Obsidian** | `#0B131E` / `#0F172A` |
| **Dark Surface** | `#1E1E1E`, `#141F2C` | Card, Sheet modal, Dialog container | **Dark Surface Neutral** | `#152232` / `#1E293B` |
| **Light Canvas** | `#FFFFFF` | Export background, PDF render canvas | **Light Crisp Cream** | `#F8FAF5` |
| **Status: Success** | `Colors.green`, `Colors.teal` | Indikator GNSS fix 3D/DGPS, sync selesai | **Semantic Success Green** (Tetap Fungsional) | `#22C55E` |
| **Status: Warning** | `Colors.amberAccent`, `Colors.orange` | GPS 2D fix, akurasi sedang, safety interlock | **Semantic Warning Amber** (Tetap Fungsional) | `#F59E0B` |
| **Status: Error** | `Colors.redAccent` | Self-intersection geometry, delete confirmation | **Semantic Error Red** (Tetap Fungsional) | `#EF4444` |
| **Status: Info** | `Colors.blueAccent` | Active GPS Track live polyline, info dialog | **Semantic Navigation Blue** (Tetap Fungsional) | `#3B82F6` |

---

## 6. Typography & Brand Text Audit

- **Font Family Saat Ini:** Default System Sans-Serif (`Roboto` di Android) dengan hierarki teks Material 3 pada `AppTheme`.
- **Daftar Teks & Istilah Brand yang Harus Diselaraskan:**
  - `GeoTrack` → `DigiMapper`
  - `GeoTrack GIS` → `DigiMapper`
  - `GeoTrack Mobile GIS` → `DigiMapper - Offline Mobile GIS & Field Mapping`
  - `GeoTrack Tracking` → `DigiMapper Tracking`
  - `GeoTrack Recording` → `DigiMapper Recording`
  - `Data GIS GeoTrack` → `Data GIS DigiMapper`
  - `GeoTrack Mobile GIS Team` → `DigiMapper Field GIS Team`
  - `Recorded with GeoTrack Prototype` → `Recorded with DigiMapper`

---

## 7. Audit Screens & UI Touchpoints

| Screen / UI Component | File Path | Elemen Branding yang Ditemukan | Rencana Tindakan |
|---|---|---|---|
| **App Entry Point** | [`lib/main.dart`](file:///d:/Project_Apps/avenza_style/lib/main.dart) | `GeoTrackApp`, `title: 'GeoTrack GIS'` | Ganti class name & title ke DigiMapper |
| **Global Theme** | [`lib/core/theme/app_theme.dart`](file:///d:/Project_Apps/avenza_style/lib/core/theme/app_theme.dart) | Theme tokens & color palette | Konsolidasikan ke centralized DigiMapper Color Palette |
| **Pengaturan (Settings)** | [`lib/features/settings/presentation/screens/settings_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/settings/presentation/screens/settings_screen.dart) | Section "TENTANG APLIKASI", Pengembang | Update nama tim, versi, deskripsi brand DigiMapper |
| **Export GIS Dialog** | [`lib/features/gis/presentation/widgets/export_gis_dialog.dart`](file:///d:/Project_Apps/avenza_style/lib/features/gis/presentation/widgets/export_gis_dialog.dart) | Subject email/share `"Data GIS GeoTrack - ..."` | Update ke `"Data GIS DigiMapper - ..."` |
| **GIS Export Service** | [`lib/features/gis/domain/services/gis_export_service.dart`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/services/gis_export_service.dart) | Generator metadata GeoJSON, KML description | Update metadata ke generator DigiMapper |
| **Background Tracking** | [`lib/features/tracking/domain/services/background_tracking_service.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/domain/services/background_tracking_service.dart) | Notifikasi Foreground Android | Update channel name & title notifikasi ke DigiMapper |
| **Map Screen Tiles** | [`lib/features/map/presentation/screens/map_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/screens/map_screen.dart) | `userAgentPackageName: 'com.example.geotrack'` | Pertahankan untuk OSM tile policy atau sinkronkan dengan appId |
| **Map Top Bar** | [`lib/features/map/presentation/widgets/map_top_bar.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/map_top_bar.dart) | Project active indicator | Terapkan palette hijau/lime DigiMapper |
| **Data Hub Screen** | [`lib/features/data_hub/presentation/screens/data_hub_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/data_hub/presentation/screens/data_hub_screen.dart) | Button "EKSPOR GIS", App bar header | Selaraskan styling dengan tema DigiMapper |

---

## 8. Package & Technical Identity Safety Audit

> [!IMPORTANT]
> **BATASAN KEAMANAN TEKNIS (CRITICAL SAFETY CONSTRAINTS):**
> 1. **Application ID (`applicationId`):** `com.ichsan.geotrack` pada [`android/app/build.gradle.kts`](file:///d:/Project_Apps/avenza_style/android/app/build.gradle.kts) **TIDAK BOLEH DIUBAH**. Mengubah `applicationId` akan merusak data SQLite yang telah terinstall di perangkat pengguna, membatalkan grant runtime permissions OS, dan membuat instalasi baru terpisah.
> 2. **Database Identifiers & File Names:** File database `tracks.db` dan `tree_mapping.db` tetap beroperasi normal tanpa perubahan nama fisik SQLite.
> 3. **Internal Dart Imports:** Namespace package Dart `package:geotrack/...` di `pubspec.yaml` tetap dipertahankan guna menghindari churn refactor pada 200+ file test dan library.
> 4. **Scope Perubahan:** Seluruh perubahan brand murni ditujukan pada **USER-FACING DISPLAY LAYER** (App Name, Icon, Splash, UI Text, Metadata Export, Notification Title, Color Palette).

---

## 9. Asset Structure Inventory

```
assets/
├── fixed_geojson_socfindo.geojson   (Data layer sample - Tetap digunakan)
├── models/                          (Model AI TFLite - Tetap digunakan)
│   ├── best_float32.tflite
│   └── yolov8n.tflite
└── test_image.jpg                   (Test asset - Tetap digunakan)

android/app/src/main/res/
├── mipmap-mdpi/ic_launcher.png      (Legacy icon 48x48 - Perlu diganti icon DigiMapper)
├── mipmap-hdpi/ic_launcher.png      (Legacy icon 72x72 - Perlu diganti icon DigiMapper)
├── mipmap-xhdpi/ic_launcher.png     (Legacy icon 96x96 - Perlu diganti icon DigiMapper)
├── mipmap-xxhdpi/ic_launcher.png    (Legacy icon 144x144 - Perlu diganti icon DigiMapper)
├── mipmap-xxxhdpi/ic_launcher.png   (Legacy icon 192x192 - Perlu diganti icon DigiMapper)
├── drawable/launch_background.xml   (Legacy splash XML - Perlu diupdate ke DigiMapper branding)
└── drawable-v21/launch_background.xml (Legacy splash v21 - Perlu diupdate ke DigiMapper branding)
```

**Rencana Penambahan Asset Baru (Pada Tahap Implementasi):**
- `assets/branding/digimapper_logo.png` (Logo utama aplikasi resolusi tinggi)
- `assets/branding/digimapper_icon.png` (Master launcher icon 1024x1024)
- `assets/branding/digimapper_splash_logo.png` (Logo untuk splash screen)

---

## 10. Potential Risks & Mitigation

| No | Potensi Risiko | Tingkat Dampak | Strategi Mitigasi |
|---|---|---|---|
| 1 | Hilangnya kejelasan visual status peta (misal garis tracking tertukar dengan brand theme) | Sedang | Tetapkan aturan tegas: Warna semantik GIS (jalur tracking aktif biru `#1E88E5`, area hijau `#00E676`, garis cyan `#00E5FF`) dipertahankan terpisah dari warna tema aplikasi. |
| 2 | Crash saat generate icon jika resource path salah | Rendah | Validasi path asset di `pubspec.yaml`, uji build APK debug setelah update icon. |
| 3 | Regresi pada automated test yang memeriksa string nama generator export | Rendah | Pastikan unit test export (`phase3d_advanced_gis_test.dart`) disinkronkan dengan string generator baru. |
| 4 | Background tracking notification hilang atau crash pada Android 13/14 | Tinggi | Pertahankan notification `channelId` (`geotrack_tracking`), hanya ubah user-facing `channelName` dan `notificationTitle`. |

---

## 11. Recommended Design System Architecture (`DigiMapperColors`)

Untuk mencegah hardcoded color yang tercecer di masa depan, disarankan membuat satu file token warna terpusat:
`lib/core/theme/digimapper_colors.dart`

```dart
class DigiMapperColors {
  // Brand Core
  static const Color darkGreen = Color(0xFF0F5132);  // Primary Dark
  static const Color green = Color(0xFF16A34A);      // Primary Vivid
  static const Color lime = Color(0xFF84CC16);       // Accent Lime
  static const Color teal = Color(0xFF10B981);       // Supporting Tech Accent
  static const Color soil = Color(0xFF8B5E3C);       // Earth / Field Tone

  // Canvas & Surfaces (Dark First Modern GIS)
  static const Color bgDark = Color(0xFF0B131E);
  static const Color surfaceDark = Color(0xFF152232);
  static const Color cardDark = Color(0xFF1B2A3D);
  static const Color borderDark = Color(0xFF263A52);

  // Text
  static const Color textPrimary = Color(0xFFF8FAF5);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF64748B);

  // Semantic Functionals (Unchanged for safety)
  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);
  static const Color info = Color(0xFF3B82F6);
}
```

---

## 12. Implementation Plan (10-Step Incremental Roadmap)

```mermaid
graph LR
    S1["Step 1: App Name"] --> S2["Step 2: Launcher Icon"]
    S2 --> S3["Step 3: Splash Screen"]
    S3 --> S4["Step 4: Color System Tokens"]
    S4 --> S5["Step 5: UI Alignment"]
    S5 --> S6["Step 6: Settings & Touchpoints"]
    S6 --> S7["Step 7: Legacy Cleanups"]
    S7 --> S8["Step 8: Test Regression"]
    S8 --> S9["Step 9: Build APK"]
    S9 --> S10["Step 10: Physical QA"]
```

### **STEP 1 — Rename Display Name → DigiMapper**
- **File:**
  - [`android/app/src/main/AndroidManifest.xml`](file:///d:/Project_Apps/avenza_style/android/app/src/main/AndroidManifest.xml) (`android:label="DigiMapper"`)
  - [`lib/main.dart`](file:///d:/Project_Apps/avenza_style/lib/main.dart) (`title: 'DigiMapper'`)
- **Perubahan:** Ganti string label aplikasi di manifest Android dan root widget Flutter.
- **Dependency Impact:** None.
- **Risk:** Sangat Rendah.
- **Verification:** `flutter test`, cek nama aplikasi di judul window/task switcher.
- **Rollback:** Revert string label ke `geotrack` / `GeoTrack GIS`.

### **STEP 2 — Replace Launcher Icon with Approved DigiMapper Icon**
- **File:**
  - `assets/branding/digimapper_icon.png` (New master icon)
  - `android/app/src/main/res/mipmap-*/ic_launcher.png`
- **Perubahan:** Generate / tempatkan set lengkap icon DigiMapper resolusi mdpi, hdpi, xhdpi, xxhdpi, xxxhdpi.
- **Dependency Impact:** `flutter_launcher_icons` (dev_dependencies).
- **Risk:** Rendah.
- **Verification:** Inspect file PNG icon, build dan cek icon di home screen Android.
- **Rollback:** Restore file `ic_launcher.png` default.

### **STEP 3 — Update Splash Screen with DigiMapper Branding**
- **File:**
  - `android/app/src/main/res/drawable/launch_background.xml`
  - `android/app/src/main/res/drawable-v21/launch_background.xml`
  - `android/app/src/main/res/values/styles.xml`
- **Perubahan:** Pasang background dark green/slate dengan logo DigiMapper terpusat pada native launch background layer-list.
- **Dependency Impact:** None.
- **Risk:** Rendah.
- **Verification:** Cold boot app dan verifikasi launch theme.
- **Rollback:** Revert `launch_background.xml` ke warna standar.

### **STEP 4 — Consolidate Brand Colors into Centralized DigiMapper System**
- **File:**
  - `lib/core/theme/digimapper_colors.dart` (New)
  - [`lib/core/theme/app_theme.dart`](file:///d:/Project_Apps/avenza_style/lib/core/theme/app_theme.dart)
- **Perubahan:** Definisikan token warna resmi DigiMapper (`#0F5132`, `#16A34A`, `#84CC16`, `#8B5E3C`) dan update `AppTheme.darkTheme`.
- **Dependency Impact:** None.
- **Risk:** Rendah.
- **Verification:** `flutter analyze`, inspeksi kontras teks & button.
- **Rollback:** Kembalikan nilai hex color di `app_theme.dart`.

### **STEP 5 — Align Primary UI Components with DigiMapper Palette**
- **File:**
  - [`lib/features/map/presentation/widgets/map_top_bar.dart`](file:///d:/Project_Apps/avenza_style/lib/features/map/presentation/widgets/map_top_bar.dart)
  - [`lib/features/data_hub/presentation/screens/data_hub_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/data_hub/presentation/screens/data_hub_screen.dart)
  - [`lib/features/gis/presentation/widgets/unified_feature_inspector_sheet.dart`](file:///d:/Project_Apps/avenza_style/lib/features/gis/presentation/widgets/unified_feature_inspector_sheet.dart)
  - [`lib/features/projects/presentation/widgets/project_selector_sheet.dart`](file:///d:/Project_Apps/avenza_style/lib/features/projects/presentation/widgets/project_selector_sheet.dart)
- **Perubahan:** Ganti hardcoded teal generic dengan token `DigiMapperColors.green` / `DigiMapperColors.lime` secara proporsional.
- **Dependency Impact:** None.
- **Risk:** Rendah (hanya perubahan styling visual).
- **Verification:** `flutter test`, visual sanity check.
- **Rollback:** Revert file widget terkait.

### **STEP 6 — Align Branding on Settings, About & Notification Touchpoints**
- **File:**
  - [`lib/features/settings/presentation/screens/settings_screen.dart`](file:///d:/Project_Apps/avenza_style/lib/features/settings/presentation/screens/settings_screen.dart)
  - [`lib/features/tracking/domain/services/background_tracking_service.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/domain/services/background_tracking_service.dart)
  - [`lib/features/gis/presentation/widgets/export_gis_dialog.dart`](file:///d:/Project_Apps/avenza_style/lib/features/gis/presentation/widgets/export_gis_dialog.dart)
- **Perubahan:** Update nama tim "DigiMapper Field GIS Team", judul notifikasi background tracking "DigiMapper Tracking", dan subjek share "Data GIS DigiMapper".
- **Dependency Impact:** None.
- **Risk:** Rendah.
- **Verification:** Jalankan background tracking dan cek status bar notification.
- **Rollback:** Revert teks notifikasi dan settings.

### **STEP 7 — Remove Obsolete Visible GeoTrack Branding in Exporters**
- **File:**
  - [`lib/features/gis/domain/services/gis_export_service.dart`](file:///d:/Project_Apps/avenza_style/lib/features/gis/domain/services/gis_export_service.dart)
  - [`lib/features/tracking/data/kml_exporter.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/data/kml_exporter.dart)
  - [`lib/features/tracking/data/gpx_exporter.dart`](file:///d:/Project_Apps/avenza_style/lib/features/tracking/data/gpx_exporter.dart)
- **Perubahan:** Ganti string header metadata generator dari `GeoTrack` ke `DigiMapper`.
- **Dependency Impact:** None.
- **Risk:** Rendah.
- **Verification:** Jalankan export unit test dan cek string output.
- **Rollback:** Revert file exporter.

### **STEP 8 — Automated Test Suite & Regression**
- **File:** Seluruh test suite `test/phase*.dart`.
- **Perubahan:** Update string assertions pada test yang secara eksplisit memverifikasi header export (jika ada).
- **Dependency Impact:** None.
- **Risk:** Rendah.
- **Verification:** Jalankan `flutter test` untuk seluruh 94+ skenario test.
- **Rollback:** Fix mismatch assert string.

### **STEP 9 — Build APK Debug & Verification**
- **Perubahan:** Eksekusi `flutter build apk --debug`.
- **Verification:** Pastikan build selesai dengan Exit Code 0 tanpa warning/error resource manifest.

### **STEP 10 — Physical QA Sign-off**
- **Perubahan:** Pengujian langsung pada perangkat fisik Android (Icon launcher, Splash, Map, Settings, Data Hub, Notifikasi).

---

## 13. Acceptance Criteria

Rebranding dinyatakan **PASS & SELESAI** jika memenuhi 16 kriteria berikut:

1. **Display Name:** Nama aplikasi yang tampil di Android Home Screen / App Drawer adalah **DigiMapper**.
2. **MaterialApp Title:** Window title / Recent apps title menampilkan **DigiMapper**.
3. **Launcher Icon:** Menggunakan icon resmi logo DigiMapper (huruf D dengan field contour dan location pin).
4. **Splash Screen:** Splash screen menampilkan latar bertema DigiMapper dengan logo DigiMapper terpusat.
5. **Zero Visible Legacy Text:** Tidak ada teks `GeoTrack` yang tampil pada antarmuka pengguna (Settings, Dialogs, Notifikasi, Data Hub).
6. **Consistent Brand Palette:** Warna tema aplikasi konsisten menggunakan palet DigiMapper (`#0F5132`, `#16A34A`, `#84CC16`, `#8B5E3C`).
7. **Semantic Status Preserved:** Warna fungsional (*Success Green*, *Warning Amber*, *Error Red*, *Info Blue*) tetap bekerja tanpa tertukar warna brand.
8. **GIS Visuals Intact:** Warna rendering peta spasial (garis ukur, area, polygon vertex, live GPS track) tidak rusak.
9. **Zero GIS Logic Regression:** Seluruh fungsi GIS (Point creator, Geometry editor, Dynamic attributes, Layer manager, Export) berfungsi 100% normal.
10. **Project Isolation Intact:** Sistem isolasi data proyek aktif dan *ProjectSafetyInterlock* tetap bekerja 100%.
11. **Offline Mode Unaffected:** Seluruh fitur offline-first tetap berjalan tanpa jaringan.
12. **Database Schema v11 Intact:** Tidak ada database migration atau perubahan schema SQLite.
13. **Technical Safety Preserved:** `applicationId` tetap `com.ichsan.geotrack` untuk menjaga kontinuitas data lokal perangkat.
14. **Automated Tests 100% Pass:** Seluruh automated test suite (Phase 2A s/d Phase 3D) lulus 100%.
15. **Zero Analyze Error:** `flutter analyze` menghasilkan **0 errors**.
16. **APK Build Success:** `flutter build apk --debug` berhasil dibuat (*Exit code 0*).

---

## 14. Audit Conclusion & Stop Notice

Audit menyeluruh untuk persiapan rebranding **DigiMapper (Offline Mobile GIS & Field Mapping)** telah selesai. 

> [!NOTE]
> Sesuai batasan **READ-ONLY AUDIT**, tidak ada file yang dimodifikasi atau diubah pada tahap ini. Kode aplikasi, konfigurasi package, dan asset tetap berada pada kondisi baseline Phase 3D. 

**STATUS: AUDIT COMPLETE — AWAITING PM APPROVAL TO EXECUTE IMPLEMENTATION PLAN**
