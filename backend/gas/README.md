# DigiMapper License Engine — Google Apps Script Backend (Phase 2A, 2B, & 2C)

Project backend serverless zero-cost untuk orkestrasi permohonan lisensi trial, notifikasi Gmail, dan portal persetujuan / penerbitan lisensi (*Admin Review Web App*) DigiMapper.

---

## 1. Persiapan Service Account (Google Cloud Console)

1. Buka [Google Cloud Console](https://console.cloud.google.com/) dan pilih project `digimapper-15f39`.
2. Masuk ke menu **IAM & Admin > Service Accounts**.
3. Buat Service Account baru:
   - Name: `digimapper-license-engine`
   - Role: **Cloud Datastore User** (`roles/datastore.user`)
4. Buat kunci baru bertipe **JSON** dan unduh file tersebut secara aman.

---

## 2. Struktur File Project Google Apps Script

Salin file-file script berikut dari folder `backend/gas/` ke editor Google Apps Script:

1. `Config.gs` — Konstanta & helper konfigurasi sistem.
2. `FirestoreAuth.gs` — Generator RS256 JWT & OAuth2 token exchanger.
3. `FirestoreClient.gs` — REST API wrapper (`runQuery`, `getDocument`, `commit` atomic batch).
4. `EmailService.gs` — Pembuat template HTML tersanitasi & pengirim notifikasi Gmail.
5. `PollerService.gs` — State machine poller, validator skema, generator token, & penanganan retry/stale timeout.
6. `WebApp.gs` — Web App handler (`doGet`/`doPost`), HMAC-SHA256 review nonce, timing-hardened passkey auth, customer binding, license provisioning, device binding, & atomic batch commit.
7. `ReviewPage.html` — Antarmuka web review responsif dengan Dark Slate & Emerald Teal styling, zero-cache meta tags, dan zero-leakage security.
8. `TestConnection.gs` — Suite pengujian & diagnosa komponen Phase 2A, 2B, & 2C.
9. `TestE2EVerification.gs` — Runner pengujian End-to-End simulasi runtime.

---

## 3. Konfigurasi Script Properties

Buka **Project Settings** (ikon gerigi) > scroll ke **Script Properties** > tambahkan konfigurasi berikut:

| Property Key | Value Sumber | Deskripsi |
|---|---|---|
| `SA_CLIENT_EMAIL` | Field `client_email` dari file JSON Service Account | Email identitas Service Account Google Cloud |
| `SA_PRIVATE_KEY` | Field `private_key` dari file JSON Service Account | RSA Private Key PEM (termasuk header BEGIN/END) |
| `ADMIN_PASSKEY` | Passkey acak kuat yang ditentukan Admin (misal 16+ karakter) | Password otorisasi saat eksekusi approval di Web App |
| `ADMIN_NOTIFICATION_EMAIL` | Alamat Gmail Admin | Tujuan pengiriman email notifikasi permohonan baru |
| `REVIEW_NONCE_SECRET` | String acak berkekuatan tinggi (misal 32+ hex/karakter) | Kunci rahasia HMAC-SHA256 untuk penandatanganan Review Nonce (terpisah dari passkey) |
| `WEBAPP_URL` | URL deployment Web App Apps Script (setelah deploy) | Tautan portal review yang disematkan pada tombol notifikasi email |

---

## 4. Deployment Web App (Phase 2C Portal)

Untuk mengaktifkan portal peninjauan lisensi:

1. Di editor Apps Script, klik tombol **Deploy** di pojok kanan atas > pilih **New deployment**.
2. Klik ikon gerigi (Select type) > pilih **Web app**.
3. Masukkan konfigurasi deployment:
   - **Description**: `DigiMapper License Review Web App v1.0`
   - **Execute as**: `Me (<email-anda>@gmail.com)` *(Service Account token diakses melalui script context pemilik)*
   - **Who has access**: `Anyone` *(Otorisasi dilindungi secara mandiri oleh Opaque Approval Token + HMAC Review Nonce + Admin Passkey)*
4. Klik **Deploy** dan berikan izin otorisasi jika diminta.
5. Salin **Web app URL** yang dihasilkan (contoh: `https://script.google.com/macros/s/.../exec`).
6. Masukkan URL tersebut ke dalam Script Properties dengan key `WEBAPP_URL`.

---

## 5. Setup Time-Driven Trigger (Cron Poller 10 Menit)

Untuk menjalankan pemeriksaan permohonan baru secara berkala:

1. Di editor Apps Script, buka menu **Triggers** (ikon jam di sisi kiri).
2. Klik tombol **+ Add Trigger** di pojok kanan bawah:
   - **Choose which function to run:** `PollerService.checkPendingRequests`
   - **Choose which deployment should run:** `Head`
   - **Select event source:** `Time-driven`
   - **Select type of time based trigger:** `Minutes timer`
   - **Select minute interval:** `Every 10 minutes`
3. Klik **Save**.

---

## 6. Menjalankan Smoke Test

Di editor Apps Script, pilih fungsi pada toolbar dan klik **Run**:

1. `testAllPhase2CUnits` — Menjalankan 8 rangkaian uji unit menyeluruh (Auth, Read, Validation, Token Gen, Email HTML, HMAC Nonce, Timing-Hardened Passkey, Zero Token Leakage).
2. `testFirestoreAuthConnection` — Memverifikasi pembuatan OAuth2 token via RS256 JWT.
3. `testHmacTimeBoundNonce` — Memverifikasi kriptografi HMAC-SHA256 review nonce, proteksi kadaluarsa, tamper resistance, dan timestamp skew.
4. `testTimingHardenedPasskey` — Memverifikasi fixed-length 32-byte XOR constant-time comparison passkey.
5. `testTokenFingerprintSecurity` — Memverifikasi bahwa audit log hanya menyimpan masked SHA-256 fingerprint dan bebas dari plaintext bearer token.

---

## 7. Arsitektur Keamanan & Prinsip Zero-Cost

- **Pure Read-Only `doGet`**: Akses GET tidak melakukan mutasi database apa pun (0 writes). Peninjauan multi-tab atau pembacaan link pre-fetcher tidak membatalkan sesi admin yang sedang aktif.
- **Time-Bound Signed Review Nonce (HMAC-SHA256)**: Mencegah serangan CSRF dan replay attack dengan jendela waktu 30 menit serta penandatanganan menggunakan secret terpisah (`REVIEW_NONCE_SECRET`).
- **Atomic 7-Write Commit**: Persetujuan lisensi mengupdate status token, request, customer, license, device, user, dan audit log dalam 1 transaksi REST API Firestore all-or-nothing.
- **Zero Raw Bearer Token Leakage**: Log audit (`approval_logs`) hanya merekam fingerprint hash (`sha256Hex(token).substring(0, 16) + '...'`).
- **Brute-Force Guard**: 5 kali kesalahan input admin passkey akan mengunci token approval secara permanen (`status: 'LOCKED'`).
- **Zero-Cost Baseline**: Rp 0,- / bulan dengan memanfaatkan kuota gratis Google Apps Script, Gmail, dan Firebase Spark.

---

## 8. Monitoring Perangkat & Deteksi Multi-Device (DeviceMonitoringService)

Sistem pemantauan serverless *read-only* untuk memonitor perangkat aktif dan mendeteksi apakah 1 akun digunakan di lebih dari 1 perangkat fisik:

1. **File Script Tambahan:**
   - `DeviceMonitoringService.gs` — Service agregasi data, deteksi multi-device, dan sinkronisasi Google Sheets.
   - `TestDeviceMonitoring.gs` — Pengujian unit logika deteksi akun & dry-run penarikan data Firestore.

2. **Cara Menggunakan di Google Apps Script Editor:**
   - Untuk melihat ringkasan cepat di log: pilih fungsi `previewDeviceMonitoringSummary` lalu klik **Run**.
   - Untuk membuat/memperbarui Google Spreadsheet monitoring: pilih fungsi `syncDeviceMonitoringToSheet` lalu klik **Run**.
     *(Jika Script Property `MONITORING_SPREADSHEET_ID` belum diisi, script akan otomatis membuat Spreadsheet baru di Google Drive Anda dan mencetak link-nya di Execution Log).*

3. **Cara Setup Trigger Harian Otomatis:**
   - Masuk ke menu **Triggers** (ikon jam) > **Add Trigger**.
   - Function: `syncDeviceMonitoringToSheet`.
   - Event Source: `Time-driven` > `Day timer` (misal pukul 07:00 s.d. 08:00).
   - Spreadsheet akan otomatis terisi data terbaru setiap pagi tanpa menyentuh atau mengganggu HP pengguna.

