# DigiMapper Mobile (`digimapperv2`)

**DigiMapper Mobile** (package: `geotrack`, versi `1.0.2+3`) adalah aplikasi pemetaan lapangan dan Sistem Informasi Geografis (GIS) **offline-first** berbasis Flutter untuk kebutuhan survei kebun dan lapangan. Aplikasi mendukung perekaman data spasial secara offline penuh dan sinkronisasi dua arah dengan **DigiMapper Central Backend** (`/api/v1`).

---

## Fitur Utama

### 1. Pemetaan Lapangan & GIS Offline-First
- **GPS Tracking & Background Service:** Perekaman lintasan (`Track`) secara kontinu di latar depan maupun latar belakang (`flutter_background_service` + `geolocator`), lengkap dengan event **Jeda / Lanjut** (`track_events`), perhitungan jarak, dan durasi.
- **Data Survei Lengkap (`DataHubScreen`):** Pengelolaan data dalam 4 tab utama — **TITIK** (`waypoints` & `field_markings`), **GARIS** (`lines`), **AREA** (`areas`), dan **TRACK** (`tracks`) — termasuk manajemen proyek serta hierarki perkebunan (`projects`, `estates`, `afdelings`, `blocks`).
- **Foto Lapangan:** Pengambilan dan penyimpanan foto marking maupun waypoint (`camera` / `image_picker`) beserta metadata spasial.
- **Layer Impor & Paket Peta Offline:** Dukungan peta `flutter_map` dengan layer vektor impor, GeoPDF, dan basemap offline **MBTiles**.

### 2. Integrasi DigiMapper Central Backend (`https://api.digimapper.my.id/api/v1`)
- **Autentikasi & Lisensi:** Registrasi, login, refresh token JWT single-flight (`POST /auth/refresh`), verifikasi email, lupa/reset password, penyimpanan sesi aman (`flutter_secure_storage`), pengajuan trial dinamis dari `/public/trial-packages` & `/trial-requests`, serta validasi workspace & entitlement offline (`OfflineEntitlementService`).
- **Identitas & Metadata Perangkat:** Setiap request ke Central API menyertakan `X-Device-Installation-Id` (UUID v4) serta metadata perangkat (`X-Device-Platform`, `X-Device-Brand`, `X-Device-Model`, `X-Device-Os-Version`, `X-Device-App-Version`, `X-Device-Serial`) dan payload opsional `device_info` pada login/refresh.
- **Sync Engine Dua Arah & Badge Status:**
  - Push & pull perubahan berbasis `sync_outbox` (`/sync/push`, `/sync/pull`) dengan *soft-delete* (`deleted_at`) untuk item yang sudah tersinkron.
  - Resolusi konflik sinkronisasi melalui `SyncConflictsScreen`.
  - Setiap kartu data survei (`TITIK`, `GARIS`, `AREA`, `TRACK`) menampilkan `SyncStatusBadge` beserta timestamp sinkronisasi (`Sync · dd/MM HH:mm`, `Belum sync`, atau `Konflik`).
- **Upload Media S3 (3 Tahap):** Presign upload (`POST /storage/presign-upload`), streaming `PUT` langsung ke SeaweedFS S3, dan konfirmasi objek (`POST /storage/objects/:id/confirm`).
- **Paket GIS Offline (`/mobile-packages`):** Mengunduh paket ZIP dari Central Backend, memverifikasi checksum SHA-256, mengekstrak aset, serta mendaftarkan layer MBTiles dan GeoJSON ke proyek aktif (`MobilePackagesScreen`).

---

## Struktur Proyek & Arsitektur Ringkas

### Dependensi Utama (`pubspec.yaml`)
- **State Management:** `flutter_riverpod`
- **Peta, GNSS & Background:** `flutter_map`, `latlong2`, `geolocator`, `flutter_compass`, `flutter_background_service`, `flutter_local_notifications`, `permission_handler`
- **Penyimpanan Lokal & Keamanan:** `sqflite`, `sqflite_common_ffi`, `sqlite3_flutter_libs`, `shared_preferences`, `flutter_secure_storage`, `path_provider`, `crypto`
- **Media, File & Utilitas:** `camera`, `image_picker`, `file_picker`, `archive`, `xml`, `share_plus`, `intl`, `device_info_plus`, `package_info_plus`
- **Kompatibilitas Legacy:** `firebase_core`, `firebase_auth`, `cloud_firestore` *(untuk deteksi/migrasi workspace lama)*

### Struktur Direktori `lib/`
```text
lib/
├── core/
│   ├── network/
│   │   ├── api_config.dart             # Konfigurasi baseUrl Central API & override
│   │   └── central_api_client.dart     # HTTP client, auth bearer, refresh & header device
│   ├── services/
│   │   └── user_storage.dart           # Isolasi storage per user & migrasi workspace lama
│   └── theme/
└── features/
    ├── auth/                           # Login, Register, Verifikasi Email, Trial, AppGate, DeviceMetadata
    ├── data_hub/                       # DataHubScreen (tab TITIK, GARIS, AREA, TRACK)
    ├── geopdf/                         # Pemrosesan layer GeoPDF
    ├── gis/                            # Model & editor fitur Garis & Area/Poligon
    ├── gnss/                           # Utilitas & indikator GNSS
    ├── map/                            # Peta utama, MBTiles reader, layer impor & basemap
    ├── markers/                        # Waypoint, FieldMarking, dan foto lapangan
    ├── navigation/                     # Navigasi lapangan
    ├── plantation/                     # Hierarki Estate, Afdeling, Block
    ├── projects/                       # Manajemen Proyek survei
    ├── settings/                       # Pengaturan aplikasi, akun, perangkat & status API
    ├── splash/                         # Layar awal aplikasi
    ├── sync/                           # CentralSyncEngine, MediaUploadService, MobilePackageService, UI konflik & badge
    ├── tracking/                       # TrackDatabase (tracks.db), part sync, migrasi & background service
    └── tree_mapping/                   # Modul tree mapping (terpisah dari sync Central Backend)
```

### Skema Database Lokal (`tracks.db` v15)
- `tracks.db` disimpan pada direktori workspace masing-masing pengguna melalui `UserStorage` (dengan migrasi aman dari folder Firebase lama ke `central_user_id` tanpa menimpa data yang sudah ada).
- Migrasi aditif & idempoten (`TrackDatabaseV14Migration` pada `tracks.db` v15) melakukan backup otomatis sebelum upgrade dari versi `< 14` dan mempertahankan PK `INTEGER PRIMARY KEY AUTOINCREMENT` serta FK integer lokal agar perekaman offline & background service tetap stabil.
- Seluruh 13 tabel survei & hierarki (`projects`, `estates`, `afdelings`, `blocks`, `tracks`, `track_points`, `track_events`, `waypoints`, `field_markings`, `field_marking_photos`, `lines`, `areas`, `imported_layers`) dilengkapi kolom sync:
  - `uuid` (UUID v4 unik lintas perangkat), `version`, `updated_at`, `deleted_at`, `sync_status`, `synced_at`
  - FK UUID lintas perangkat (`track_uuid`, `marking_uuid`, `area_uuid`)
- Tabel pendukung sinkronisasi: `waypoint_photos`, `sync_outbox`, `sync_state`, `sync_conflicts`, dan `mobile_packages`.
- Fitur `tree_mapping` dikecualikan dari migrasi dan sinkronisasi Central Backend.

### Mode Debug vs Release (`ApiConfig` & UI)
Urutan prioritas `baseUrl` di `lib/core/network/api_config.dart`:
1. Override runtime QA/developer di `SharedPreferences` (`central_api_base_url`)
2. Compile-time `--dart-define=API_BASE_URL=...`
3. Default production: `https://api.digimapper.my.id/api/v1`

Perilaku tampilan berdasarkan `kDebugMode`:
- **Mode Debug (`kDebugMode == true`):** Badge/pill URL server tampil di layar Login (dapat diketuk untuk mengubah atau mereset URL server sementara) dan baris **Server Central API** tampil di layar Pengaturan.
- **Mode Release / Profile (`!kDebugMode`):** Badge URL pada layar Login dan URL server di layar Pengaturan disembunyikan sepenuhnya agar endpoint tidak terekspos ke pengguna akhir.

---

## Panduan Menjalankan, Pengujian & Build

### Prasyarat
- **Dart SDK:** `^3.11.4` (lihat `environment.sdk` di `pubspec.yaml`)
- **Flutter SDK** yang kompatibel dengan Dart `3.11.x`
- **Android SDK & JDK** untuk menjalankan atau mem-build APK/AAB Android

### 1. Instalasi Dependensi
```bash
flutter pub get
```

### 2. Menjalankan Aplikasi
- **Debug (default mengarah ke `https://api.digimapper.my.id/api/v1`):**
  ```bash
  flutter run
  ```
- **Debug dengan override API lokal / staging:**
  ```bash
  # Android Emulator -> backend lokal port 3000
  flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000/api/v1

  # Perangkat fisik / desktop -> alamat server LAN atau localhost
  flutter run --dart-define=API_BASE_URL=http://localhost:3000/api/v1
  ```
- **Mode Release:**
  ```bash
  flutter run --release
  ```

### 3. Analisis Kode & Pengujian
- **Static analysis:**
  ```bash
  flutter analyze
  ```
- **Menjalankan unit & widget test inti (sesuai checklist `pre-commit`):**
  ```bash
  flutter test \
    test/central_auth_onboarding_test.dart \
    test/v14_migration_and_sync_test.dart \
    test/widget_test.dart \
    test/app_gate_test.dart \
    test/auth_relogin_regression_test.dart \
    test/trial_expiry_access_test.dart
  ```

### 4. Build Release APK / Android App Bundle (AAB)
```bash
# Build APK release
flutter build apk --release

# Build AAB release (Play Store)
flutter build appbundle --release
```
*(Jika perlu membekukan URL khusus saat build, tambahkan `--dart-define=API_BASE_URL=https://...` pada perintah build di atas.)*

---

## Aturan Git & Keamanan

Proyek ini dilengkapi `.gitignore` dan hook `.git/hooks/pre-commit` untuk mencegah kebocoran kredensial maupun data lokal ke repositori:
- **Pemblokiran File Sensitif & DB:** `pre-commit` menolak commit apabila mendeteksi file berikut di staging:
  - `.env`, `.env.*`
  - `*.jks`, `*.keystore`, `*.p12`
  - `*.db`, `*.sqlite`
  *(Selain itu `.gitignore` juga mengecualikan `key.properties`, `android/key.properties`, `*.sqlite3`, dan `.fvm/`.)*
- **Pengecekan Otomatis Pra-Commit:** Setiap kali file `.dart` di-commit, hook menjalankan `flutter analyze` pada file Dart yang di-stage dan menjalankan 6 suite `flutter test` inti.
- **Praktik Aman:**
  - Simpan file signing Android (`key.properties`, `*.jks`, `*.keystore`), `.env`, maupun salinan `tracks.db` hanya di mesin lokal/secret manager dan **jangan pernah** mem-bypass hook dengan `--no-verify`.
  - Jangan menuliskan password, API secret, atau token akses di dalam kode sumber maupun dokumentasi.
