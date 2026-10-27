# Implementation Plan — Paket Layanan DigiMapper

Tanggal: 27 Oktober 2026
Status: rencana untuk ditinjau. Belum ada implementasi, perubahan data produksi, commit, atau deployment untuk fitur paket layanan.

## Catatan kelanjutan pekerjaan

- Arahan pengguna pada 27 Oktober 2026 (Asia/Jakarta): simpan rencana ini sebagai acuan; jangan mengerjakan implementasi paket layanan hari ini.
- Target kelanjutan: hari berikutnya, 28 Oktober 2026. Ini target pekerjaan, bukan jadwal eksekusi otomatis atau pengingat.
- Saat pengguna meminta melanjutkan, baca dokumen ini terlebih dahulu dan gunakan sebagai dasar implementasi. Mulai dari keputusan kontrak/aturan yang masih terbuka pada bagian 13, lalu ikuti urutan bagian 11.
- Pembayaran tetap dilakukan di luar aplikasi. Fokus fitur: aktivasi/perpanjangan durasi paket oleh admin, paket berjangka dalam bulan, dan lifetime, sambil mempertahankan alur trial.
- Perubahan Flutter yang sudah ada berasal dari implementasi trial sebelumnya; bukan implementasi paket komersial. Pembersihan file dan perubahan trial belum di-commit pada saat catatan ini dibuat. Jangan menganggap perubahan tersebut sebagai pekerjaan paket baru atau memulihkannya tanpa instruksi.
- Belum ada izin untuk deployment atau perubahan data pelanggan produksi. Penundaan ini tidak memulai pekerjaan secara otomatis pada tanggal target.

## 1. Tujuan dan batas pekerjaan

Tambahkan aktivasi paket layanan oleh admin untuk pembayaran yang diproses di luar DigiMapper:

| Paket | Durasi | Ketika masa layanan habis |
| --- | --- | --- |
| Trial | Hari, mengikuti alur saat ini | Fitur utama diblokir; pengguna mengajukan trial baru |
| Berjangka | Jumlah bulan yang ditentukan admin; tahunan = 12 bulan | Fitur utama diblokir; pengguna menghubungi admin untuk perpanjangan |
| Lifetime | Tanpa tanggal kedaluwarsa layanan | Tetap aktif selama tidak dicabut/dinonaktifkan; validasi offline tetap memiliki batas |

Semua paket menggunakan fitur aplikasi dan aturan akun/perangkat yang sudah ada. Tidak menambah tingkatan fitur, jumlah perangkat, pembayaran dalam aplikasi, penagihan otomatis, pencatatan transaksi pembayaran, atau perubahan data GIS pengguna.

Pertahankan alur pendaftaran, verifikasi email, trial, pengajuan ulang trial, notifikasi trial, dan approval yang sudah tersedia. Perubahan backend GAS diperlukan untuk paket baru dan perpanjangan; tidak membangun backend lain.

## 2. Temuan kode yang menentukan desain

1. `WebApp.handleApproveAction` selalu menerbitkan `type: TRIAL`, durasi hari, dan expiresAt. Validasi hari trial maksimal 90 tidak boleh dipakai untuk membatasi paket bulanan.
2. `ReviewPage.html` menerima token permohonan trial dan hanya memiliki pilihan durasi hari. Token yang sudah dipakai tidak boleh dijadikan akses pengelolaan pelanggan secara permanen.
3. Pengaitan ulang perangkat saat ini menolak pemindahan dari lisensi aktif. Konversi trial aktif sebaiknya memperbarui lisensi yang sama, bukan membuat lisensi baru yang berbenturan dengan pengaitan tersebut.
4. `LicenseModel` mengenal type TRIAL/COMMERCIAL, tetapi belum memiliki kontrak paket berjangka/lifetime yang lengkap.
5. Canonical serializer dan model attestation saat ini mewajibkan expiresAt berupa angka dan belum menyimpan jenis paket. Offline entitlement yang dihidrasi kembali memakai default TRIAL.
6. Backend validasi seat mengganti expiresAt kosong dengan tanggal 30 hari kemudian. Perilaku itu tidak boleh dipakai untuk lifetime.
7. Batas layanan tracking yang baru diimplementasikan masih khusus trial. Paket berjangka juga memerlukan pembatasan saat habis.
8. Endpoint/kunci attestation pada aplikasi masih berupa konfigurasi contoh dan layanannya belum menjadi bagian penuh dari alur akses. Tidak boleh mengklaim verifikasi server bertanda tangan sudah aktif.

## 3. Usulan kontrak paket

Gunakan field yang sudah ada dengan tambahan eksplisit, untuk membatasi perubahan:

| Field | Trial | Berjangka | Lifetime |
| --- | --- | --- | --- |
| type | TRIAL | COMMERCIAL | COMMERCIAL |
| servicePlan | TRIAL | TERM | LIFETIME |
| status | Mengikuti status yang ada | Mengikuti status yang ada | Mengikuti status yang ada |
| durationDays | Durasi trial | Tidak menjadi dasar perhitungan bulan | Tidak menjadi dasar validitas |
| durationMonths | Tidak diperlukan | Bilangan bulat positif | Tidak diperlukan |
| startsAt | Waktu penerbitan | Waktu aktivasi komersial | Waktu aktivasi lifetime |
| expiresAt | Wajib terisi dan valid | Wajib terisi dan valid | Null secara eksplisit |
| lastVerifiedAt | Verifikasi server terakhir | Verifikasi server terakhir | Verifikasi server terakhir |
| offlineGraceDays | Kebijakan sekarang | Kebijakan sekarang | Kebijakan sekarang |

Nama field baru merupakan usulan implementasi. Tidak mengubah arti field lama diam-diam.

Aturan validasi:

- Lifetime hanya diakui jika kombinasi type dan servicePlan menyatakannya secara eksplisit; expiresAt kosong saja bukan bukti lifetime.
- Trial dan TERM tanpa tanggal berakhir yang valid ditolak, bukan dianggap tanpa batas.
- Status revoked/suspended tetap menolak akses, termasuk lifetime.
- Bulan wajib bilangan bulat positif dengan batas maksimum konfigurasi admin; nilai maksimum ditetapkan sebelum implementasi, bukan tanpa batas atau dipotong diam-diam.
- Trial lama tanpa servicePlan tetap dibaca sebagai trial. Inventarisasi record COMMERCIAL lama sebelum menentukan migrasinya; record ambigu tidak otomatis diubah menjadi lifetime.

## 4. Aturan durasi dan perpanjangan yang diusulkan

1. Backend menghitung waktu, jenis paket, dan tanggal akhir; aplikasi pengguna tidak mengirim nilai akhir yang dipercaya begitu saja.
2. Hitung bulan sebagai bulan kalender di UTC, bukan 30 hari per bulan. Tampilan mengikuti zona waktu pengguna.
3. Aktivasi TERM pertama: tanggal akhir = waktu aktivasi + jumlah bulan.
4. Perpanjangan TERM yang masih aktif: tanggal akhir = tanggal akhir lama + jumlah bulan.
5. TERM yang sudah habis: tanggal akhir = waktu perpanjangan + jumlah bulan. Tidak mengurangi jatah baru karena keterlambatan pembayaran di luar aplikasi.
6. Tanggal yang tidak tersedia dijepit ke akhir bulan tujuan, misalnya 31 Januari + 1 bulan = akhir Februari. Penambahan 12 bulan pada 29 Februari menuju 28 Februari jika tahun tujuan bukan kabisat.
7. Konversi trial ke paket komersial dimulai saat admin mengaktifkan paket. Sisa trial tidak otomatis ditambahkan sebagai bonus durasi.
8. Lifetime tidak memiliki aksi tambah bulan. Perubahan lifetime ke TERM/TRIAL tidak termasuk aksi rutin tahap ini.
9. Pengguna tidak dapat memilih atau memperpanjang paket sendiri melalui aplikasi; admin melakukannya setelah proses pembayaran eksternal selesai.

Aturan ini rekomendasi awal yang perlu disepakati sebelum pengkodean perhitungan tanggal.

## 5. Tahap A — Baseline dan kontrak kompatibilitas

- Simpan baseline implementasi trial yang sekarang dan tes regresinya.
- Inventarisasi lisensi lama, status, tipe, format tanggal, perangkat, dan versi aplikasi yang digunakan. Jangan menyalin secret atau data pelanggan ke laporan.
- Petakan seluruh pemakai expiresAt/type, termasuk gate, tampilan pengaturan, offline entitlement, attestation, tracking, dan pesan penolakan backend.
- Tetapkan kontrak field, versi payload offline baru, aturan durasi, dan batas bulan.
- Siapkan data uji terpisah. Tidak mencoba aktivasi/perpanjangan pada akun pelanggan produksi.

Hasil: kontrak paket dan matriks kompatibilitas yang dapat diuji sebelum UI atau backend diubah.

## 6. Tahap B — Mesin aktivasi dan perpanjangan GAS

- Pisahkan validasi/perhitungan paket ke fungsi teruji, misalnya `LicensePackageService.gs`, agar handler approval tidak menjadi satu-satunya tempat logika lisensi.
- Pertahankan approval trial dengan durasi hari dan format permohonan saat ini.
- Untuk pelanggan yang sudah memiliki lisensi, konversi/perpanjangan memperbarui lisensi yang sama secara default, mempertahankan userId, customerId, dan pengaitan perangkat. Tidak menggandakan customer atau memindahkan perangkat.
- Untuk pengguna terverifikasi yang belum mempunyai lisensi, aktivasi komersial membuat lisensi serta pengaitan akun/perangkat yang diperlukan secara atomik. Identitas perangkat harus berasal dari data terikat yang dapat diverifikasi melalui mekanisme pendaftaran/permohonan yang ada; jangan menebak installationId dari admin.
- Validasi seluruh kepemilikan dan status sebelum perubahan. Lisensi revoked/suspended tidak otomatis diaktifkan kembali oleh tombol perpanjang.
- Gunakan commit atomik dan precondition updateTime untuk perubahan lisensi, profil/perangkat bila perlu, catatan operasi, dan audit. Bila terjadi konflik, minta admin memuat ulang preview, bukan menimpa hasil admin lain.
- Setiap aksi memiliki operationId unik yang ikut dicatat dalam commit. Retry operasi yang sama mengembalikan hasil yang sama, bukan menambah bulan lagi. Penggunaan operationId sama dengan payload berbeda harus ditolak.
- Catat aksi aktivasi, konversi, perpanjangan, dan penonaktifan beserta nilai sebelum/sesudah, waktu server, serta identitas admin jika tersedia. Bila otorisasi tetap berbasis passkey bersama, audit hanya dapat menyatakan sesi admin terotorisasi; jangan mengarang identitas personal.
- Tidak mengizinkan perubahan owner/customer/perangkat melalui aksi paket biasa.

Selesai bila: double-click, retry, konflik dua admin, dan kegagalan salah satu penulisan tidak menghasilkan lisensi ganda atau penambahan durasi ganda.

## 7. Tahap C — Portal admin paket layanan

- Pertahankan halaman review trial. Tambahkan halaman pengelolaan lisensi pelanggan yang terdaftar untuk aktivasi, konversi, perpanjangan, dan penonaktifan.
- Halaman baru harus memiliki otorisasi admin yang berlaku untuk pengelolaan lisensi; tidak memakai ulang token approval trial yang telah dikonsumsi.
- Terapkan pemeriksaan passkey admin, nonce terikat sesi/aksi dan masa berlaku, pembatasan percobaan, serta validasi ulang di GAS untuk setiap mutasi. Mengetahui userId/licenseId atau membuka halaman saja tidak memberi hak perubahan.
- Akses GET tetap hanya membaca. Jangan memasukkan passkey, private key, atau token mentah ke URL/log/hasil halaman.
- Cari pelanggan menggunakan identitas yang tepat. Tampilkan akun, customer, perangkat, paket sekarang, status, serta akhir masa layanan sebelum admin memilih aksi.
- Pilihan paket: Trial (alur hari yang ada), Berjangka (preset 1/3/6/12 dan bulan kustom), Lifetime.
- Tampilkan preview perhitungan dari server: paket baru, jumlah bulan, waktu dasar perpanjangan, dan tanggal akhir. Konfirmasi akhir terikat preview dan revisi data yang sama.
- Untuk lifetime, sembunyikan input durasi dan tampilkan bahwa masa layanan tidak berakhir, tetapi masih tunduk pada status lisensi dan validasi ulang offline.
- Tampilkan hasil operasi dan ID referensinya. Tombol ulang saat jaringan gagal menggunakan operationId yang sama.

Tidak membuat dashboard pembayaran atau pembelian dalam aplikasi.

## 8. Tahap D — Validasi online dan offline

- Perbarui validasi GAS: TERM/TRIAL membutuhkan tanggal valid; LIFETIME memakai expiresAt null tanpa tanggal pengganti 30 hari atau angka tanggal jauh di masa depan.
- Paket baru harus membawa type, servicePlan, status, identitas akun/perangkat, tanggal nullable, waktu validasi server, batas offline, dan versi payload yang jelas.
- Gunakan versi baru untuk payload/canonical JSON yang berubah. GAS dan Dart harus memiliki fixture byte/tanda tangan yang sama; jangan mengubah format versi lama tanpa menaikkan versi.
- Cache trial lama tetap dapat diverifikasi memakai format lama. Cache lama tidak boleh ditafsirkan menjadi lifetime. Aktivasi pertama paket komersial baru memerlukan validasi online untuk membuat bukti baru.
- Batas offline TERM/TRIAL = yang lebih awal antara expiresAt dan lastValidatedAt + offlineGraceDays.
- Batas offline LIFETIME = lastValidatedAt + offlineGraceDays. Ketika batas ini habis, minta pengguna terhubung untuk verifikasi, bukan menyebut layanan lifetime kedaluwarsa.
- Jangan memperbarui lastValidatedAt dari cache Firestore atau pembacaan cache lokal. Pembaruan batas offline hanya sesudah validasi server baru berhasil.
- Pertahankan perlindungan integritas, binding akun/perangkat, dan deteksi jam mundur. Data GIS lokal tidak dihapus ketika lisensi ditolak.

### Dependensi keamanan yang harus dinyatakan jelas

Sebelum rilis paket komersial offline, konfigurasi endpoint dan public key produksi serta integrasikan jalur attestation server yang saat ini masih belum aktif penuh. Paket baru memerlukan bukti server yang diverifikasi, bukan sekadar payload yang ditandatangani ulang dengan secret buatan aplikasi. Kegagalan validasi tidak boleh diam-diam diturunkan menjadi cache komersial tanpa bukti server.

Integrasi ini dibatasi pada penerbitan/verifikasi bukti akses paket dan pembaruan batas offline; tidak mencakup perombakan seluruh sistem perangkat atau model administrator. Paket trial lama tetap mengikuti kompatibilitas yang sudah diuji.

Pencabutan lisensi tidak dapat diketahui seketika oleh perangkat yang benar-benar offline. Efek lokalnya dibatasi jendela offline yang ditetapkan, kecuali perangkat lebih dahulu tersambung dan menerima status baru. Ini berlaku juga untuk lifetime.

## 9. Tahap E — Aplikasi Flutter dan tracking

- Tambahkan pembacaan kontrak paket eksplisit pada model lisensi dan hasil verifikasi offline; jangan mengandalkan default TRIAL untuk data komersial baru.
- Gunakan satu keputusan akses berdasarkan paket, status, waktu, dan bukti yang valid. APPROVED tetap bukan pengganti lisensi yang valid.
- Trial habis: alur pengajuan trial ulang tetap seperti hasil implementasi sebelumnya.
- TERM habis: blokir fitur utama dan tampilkan "Masa layanan berakhir. Hubungi admin untuk perpanjangan." Tidak otomatis mengarahkan pelanggan komersial ke permohonan trial.
- Lifetime aktif: tampilkan "Lifetime" tanpa sisa hari palsu. Jika batas offline habis, minta verifikasi online.
- Tampilkan jenis paket, tanggal akhir jika ada, dan status validasi offline pada informasi akun/lisensi. Tidak menampilkan tombol pembayaran.
- Perluas pemicu startup/resume/deadline dan perlindungan seluruh route yang sudah ada untuk paket berjangka.
- Perluas batas tracking menjadi batas akses efektif paket. TERM/TRIAL berhenti pada batas efektifnya; lifetime tidak berhenti karena tanggal layanan, tetapi tetap mengikuti habisnya izin offline yang relevan.
- Pertahankan penyimpanan buffer, checkpoint, retry, dan finalisasi aman. Baca checkpoint lama secara kompatibel; jangan menghapus rekaman sebagai cara migrasi.
- Perpanjangan/konversi yang sudah tervalidasi memperbarui akses dan jadwal batas waktu. Tracking yang telah ditutup tidak dimulai kembali otomatis.
- Sesi tracking yang masih berjalan dan lisensinya diperpanjang perlu menerima pembaruan grant terverifikasi untuk sesi yang sama; pesan terlambat atau grant akun/lisensi lain tidak boleh menimpa batasnya.

## 10. Pengujian wajib

| Area | Skenario utama |
| --- | --- |
| Trial | Approval pertama, kedaluwarsa, pending ulang, penolakan, approval baru; seluruh regresi trial tetap lulus |
| Durasi TERM | 1/3/6/12 dan bulan kustom; akhir bulan, kabisat, sebelum/tepat/sesudah expiresAt |
| Perpanjangan | Sebelum habis, setelah habis, konversi dari trial aktif, tanpa perpindahan perangkat |
| Lifetime | Aktif tanpa expiresAt; tetap ditolak saat revoked/suspended; null pada TERM tidak berubah menjadi lifetime |
| Otorisasi admin | Tanpa kredensial, passkey salah, nonce basi/tidak cocok, GET tidak menulis, token trial lama tidak dapat dipakai ulang |
| Konsistensi backend | Retry/double-click tidak menambah bulan dua kali, operationId dengan payload berbeda ditolak, konflik revisi, commit gagal tanpa hasil parsial |
| Offline | Bukti valid, batas grace habis, cache lama, tipe tidak dikenal, tanda tangan rusak, jam mundur, akun/perangkat berbeda, snapshot cache tidak memperpanjang grace |
| Attestation | Canonical GAS/Dart identik; skema lama/baru; key tidak dipercaya; replay dan perubahan isi ditolak |
| UI | TERM habis meminta hubungi admin; trial habis meminta pengajuan ulang; lifetime menampilkan status tepat; route lama tetap tertutup ketika akses ditolak |
| Tracking | Foreground/background, pause/resume, deadline yang diperbarui, grant lama/tidak cocok, database gagal, restart dan pemulihan checkpoint |
| Kompatibilitas | Aplikasi baru dengan trial lama; cache lama; aplikasi lama tidak dijadikan klien untuk paket baru sebelum kompatibilitasnya terbukti |

Tes aturan keamanan harus memakai Firestore Emulator untuk membuktikan pengguna biasa tidak dapat mengubah paket, tanggal, status, audit, atau catatan operasi. Tes JavaScript yang hanya meniru aturan bukan pengganti emulator.

Jalankan tes unit GAS dengan stub layanan, tes integrasi di lingkungan/data uji, tes Flutter, build Android, lalu QA pada perangkat Android nyata. Tes cloud tidak boleh mengirim notifikasi atau mengubah lisensi pelanggan produksi.

## 11. Urutan implementasi dan rilis

1. Finalisasi kontrak paket, aturan tanggal, otorisasi portal pengelolaan, serta baseline trial.
2. Implementasikan dan uji fungsi paket, operasi atomik/idempotent, serta otorisasi GAS.
3. Implementasikan portal admin dan preview; belum mengaktifkan paket baru untuk pengguna produksi.
4. Implementasikan format bukti offline baru dan integrasi attestation produksi pada lingkungan uji.
5. Implementasikan model/gate/UI/tracking Flutter dan migrasi kompatibel cache/checkpoint.
6. Uji siklus penuh: trial -> TERM -> perpanjangan -> habis -> aktif kembali; kemudian trial/TERM -> lifetime -> validasi ulang -> pencabutan.
7. Siapkan deployment GAS kompatibel trial lama terlebih dahulu dengan fitur paket baru dinonaktifkan. Siapkan aplikasi baru dan verifikasi klien pilot sebelum penerbitan paket komersial.
8. Setelah QA dan persetujuan rilis, aktifkan paket baru untuk pilot terbatas. Pantau konflik operasi, kegagalan verifikasi, dan status perangkat tanpa mencatat secret.

Aktivasi paket baru tidak boleh dilakukan hanya karena backend sudah terdeploy sementara aplikasi/offline verifier belum mendukungnya. Pemeriksaan minimum versi aplikasi membantu operasional, tetapi string versi dari klien bukan bukti keamanan.

Simpan snapshot data lisensi yang terdampak dan referensi deployment sebelum rilis. Jika ada masalah, nonaktifkan operasi paket baru terlebih dahulu; pertahankan validator yang dapat membaca paket yang sudah terbit. Jangan rollback ke backend/aplikasi lama yang tidak memahami lifetime atau mereset expiresAt/data pengguna secara massal.

## 12. Kriteria selesai

- Admin dapat mengaktifkan TERM berdasarkan bulan dan lifetime, serta memperpanjang TERM, tanpa mengubah proses pembayaran eksternal.
- Semua perubahan hanya melalui aksi admin yang diotorisasi backend dan memiliki catatan operasi/audit.
- Durasi, null expiry lifetime, retry, dan perpanjangan memiliki hasil yang deterministik.
- Trial serta pengajuan ulang yang sekarang tetap berfungsi.
- Pelanggan TERM yang habis tidak salah diarahkan ke trial; lifetime tidak mendapat tanggal akhir buatan.
- Paket baru konsisten pada gate online/offline dan tracking, dengan bukti server yang benar-benar terintegrasi.
- Data lapangan tetap tersimpan ketika akses berakhir atau penyimpanan perlu diulang.
- Tes, build, QA perangkat, dan siklus admin di lingkungan uji tercatat. Bagian yang belum diuji disebutkan; belum dianggap siap produksi hanya berdasarkan tes lokal.

## 13. Keputusan yang perlu ditetapkan sebelum pengkodean

- Setujui atau revisi aturan kalender/perpanjangan pada bagian 4.
- Tetapkan batas bulan kustom dan konfirmasi apakah kebijakan offline saat ini dipertahankan; lifetime tidak berarti offline selamanya.
- Tetapkan cara admin mengakses halaman pengelolaan lisensi yang baru, termasuk apakah tetap memakai passkey bersama atau identitas admin individual. Rencana dasar mempertahankan mekanisme admin yang ada dengan sesi/nonce yang sesuai untuk aksi pengelolaan.
- Tentukan apakah pelanggan tanpa lisensi komersial pertama wajib mempunyai permohonan/identitas perangkat terdaftar dahulu. Rekomendasi awal: gunakan identitas terverifikasi yang sudah ada, tanpa menambah alur pendaftaran perangkat baru pada tahap ini.

Dokumen ini belum mengeksekusi keputusan, memperbarui data pelanggan, atau memberikan izin deployment. Pekerjaan di luar paket layanan dicatat dan dibahas terpisah.
