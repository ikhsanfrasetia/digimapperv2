# Implementation Plan — Satu Akun Trial, Satu Perangkat Terdaftar

Tanggal: 27 Oktober 2026  
Status: rencana untuk ditinjau. Belum ada perubahan kode, data, deployment, atau kebijakan akses dari dokumen ini.

## 1. Tujuan dan keputusan desain

Satu akun dengan lisensi **TRIAL aktif** hanya boleh memakai satu instalasi perangkat yang disetujui admin. Login ulang di instalasi itu tetap boleh. Login dengan akun yang sama di perangkat kedua **tidak mengeluarkan perangkat pertama**; perangkat kedua berhenti pada layar pembatasan akses. Logout biasa tidak membebaskan ikatan perangkat. Pindah HP, instal ulang, atau hapus data aplikasi ditangani lewat permintaan pemindahan yang disetujui admin.

Pembatasan ini berlaku untuk trial saja. Paket komersial, pembayaran, jumlah akun dalam customer, alur pendaftaran, dan masa berlaku trial tidak diubah dalam pekerjaan ini. Istilah “satu perangkat” berarti satu `installationId` aplikasi, bukan nomor IMEI atau identitas fisik HP. Karena ID tersimpan dalam data aplikasi, instal ulang/hapus data dapat menghasilkan ID baru dan perlu pemindahan.

## 2. Temuan pada implementasi sekarang

- Permohonan trial mengirim `installationId` UUID. Saat approval, GAS membuat `devices/{dev_<installationId>}` dan menyimpan `activeDeviceId`, `activeInstallationId`, serta `seatBindingVersion` pada lisensi.
- Firebase Auth tetap menerima kredensial akun di HP kedua. Pembatasan dilakukan **sesudah autentikasi** pada gerbang akses aplikasi; teks UI harus menyatakan “akun berhasil dikenali, perangkat belum diizinkan”, bukan “kata sandi salah”.
- `appGateStatusProvider` saat ini memeriksa perangkat hanya jika dokumen perangkat berhasil terbaca. Hasil `null`, loading, dan error masih dapat berakhir di `licenseActive` bila lisensi valid. `LicenseModel` juga belum memuat field ikatan perangkat dari Firestore.
- Cache offline sekarang dibuat ketika lisensi online valid, sebelum ada bukti seat yang diwajibkan. Cache memuat `installationId` lokal, tetapi belum memuat versi ikatan yang diverifikasi server. Layanan attestation sudah memiliki kerangka dan GAS memiliki `VALIDATE_DEVICE_SEAT`, tetapi URL dan public key bawaan di aplikasi masih contoh; belum dapat dijadikan dasar produksi tanpa konfigurasi nyata dan pengujian ujung ke ujung.
- Belum ditemukan aksi admin khusus untuk memindahkan seat trial dari instalasi lama ke yang baru. Token approval trial sekali pakai tidak boleh dipakai sebagai hak kelola perangkat permanen.

## 3. Perilaku yang diharapkan

| Kejadian | Hasil |
| --- | --- |
| Trial disetujui untuk HP A | Ikatan A dicatat. A bisa memakai aplikasi setelah verifikasi lisensi dan perangkat. |
| A logout lalu login lagi | A tetap diizinkan setelah verifikasi; tidak perlu admin. |
| Akun yang sama login di HP B | Firebase dapat login, tetapi fitur utama B diblokir. A tidak dikeluarkan. B menampilkan petunjuk meminta pemindahan perangkat. |
| A logout, lalu akun login di B | B tetap diblokir sampai admin menyetujui pemindahan. Logout bukan pelepas seat. |
| HP A hilang/rusak atau aplikasi dipasang ulang | Pengguna mengirim permintaan dari instalasi baru; admin memverifikasi pemilik akun dan memindahkan seat. Data proyek lokal di A tidak terhapus oleh operasi server. |
| Admin menyetujui pemindahan A ke B | Backend memindahkan ikatan secara atomik, membatalkan A pada pemeriksaan online berikutnya, lalu B memperoleh akses setelah verifikasi baru. |
| Trial kedaluwarsa | Alur pengajuan trial ulang yang sudah ada tetap berlaku; persetujuan baru mengikat perangkat yang mengajukan permohonan baru. |
| Server tidak tersedia | Perangkat yang sebelumnya telah diverifikasi boleh memakai grant offline yang masih sah pada instalasi yang sama. Perangkat baru tidak mendapat akses offline. |

## 4. Lingkup implementasi

### A. Kontrak ikatan dan pemeriksaan akses di aplikasi

1. Tambahkan `activeDeviceId`, `activeInstallationId`, dan `seatBindingVersion` ke model lisensi; jangan mengubah makna `expiresAt` atau status trial.
2. Buat satu keputusan akses trial yang memerlukan kesesuaian akun, lisensi aktif, masa trial, ID instalasi lokal, field seat pada lisensi, serta dokumen perangkat aktif yang menunjuk ke akun/customer/lisensi yang sama. Bedakan hasil **cocok**, **perangkat lain**, **belum terdaftar**, **perlu koneksi**, dan **data lama perlu penanganan**.
3. Pada data online, hanya hasil cocok yang membuka akses dan mengizinkan penerbitan cache offline. Dokumen tidak ada, mismatch, loading, dan error tidak boleh lagi diam-diam menjadi `licenseActive`. Beri batas waktu pemeriksaan yang jelas; bila jaringan tidak menjawab, gunakan grant offline yang **telah diverifikasi sebelumnya** dan masih berlaku atau tampilkan tombol coba lagi, bukan spinner tanpa akhir. Jangan membuat grant baru dari lisensi yang kebetulan terbaca.
4. Terapkan keputusan pada gerbang global yang sudah menutup route aktif, saat startup/resume, dan sebelum tracking dimulai/dilanjutkan. Bila seat dicabut saat aplikasi terbuka dan koneksi tersedia, hentikan tracking dengan mekanisme simpan aman yang sudah ada. Pertahankan penanganan error listener saat logout/login ulang agar tidak kembali ke layar loading tanpa akhir.
5. Bersihkan cache entitlement saat logout seperti sekarang. Jangan hapus database proyek, peta, layer, foto, atau track lokal sebagai efek penolakan perangkat/pemindahan.

### B. Grant offline khusus trial

1. Cache baru hanya disimpan setelah pemeriksaan seat online yang berhasil. Ikat grant pada `userId`, `licenseId`, `installationId`, `seatBindingVersion`, waktu validasi, dan `expiresAt` trial. Cache format lama yang tidak membuktikan seat harus meminta verifikasi online satu kali sebelum dipakai setelah fitur diaktifkan.
2. Untuk ketahanan yang lebih kuat, selesaikan integrasi `VALIDATE_DEVICE_SEAT`: konfigurasi endpoint GAS yang benar, public key produksi, verifikasi tanda tangan/nonce, dan masukkan versi seat ke payload yang ditandatangani. Jangan mengaktifkan jalur attestation dengan endpoint/key contoh. Tidak ada rahasia server di APK.
3. Saat offline, grant berlaku hanya sampai batas yang lebih awal antara kedaluwarsa trial dan jendela validasi offline. Saat kembali online, lakukan verifikasi seat lagi; hasil dicabut/mismatch menghapus grant lama dan memblokir fitur. Perubahan jam lokal tetap mengikuti pemeriksaan jam yang ada.
4. **Batas penting:** HP A yang sepenuhnya offline tidak bisa menerima pencabutan seketika setelah seat dipindahkan ke B. A dapat memakai grant lama sampai jendela offline berakhir. Masa offline trial saat ini dapat mencapai 14 hari; durasi operasional yang dapat diterima harus diputuskan sebelum rollout. Jika batas “maksimal 10 perangkat pada setiap saat” harus ketat, pemindahan baru efektif aman setelah A mengonfirmasi pencabutan online atau grant A berakhir. Tanpa itu, klaim batas tersebut tidak boleh dibuat.

### C. Pemindahan perangkat yang mudah untuk pengguna

1. Tambahkan layar pembatasan sederhana di HP B: alasan yang jelas, nama/identitas singkat perangkat terdaftar bila aman ditampilkan, tombol **Ajukan pindah perangkat**, **Coba lagi**, dan **Keluar**. Pengguna tidak diminta menghapus aplikasi, membuat akun baru, atau mengajukan trial baru hanya untuk pindah HP.
2. Permintaan pindah berisi UID, lisensi trial aktif, `installationId` baru, waktu, dan informasi perangkat seperlunya. Batasi satu permintaan aktif per akun; ulang kirim aman/idempotent. Pengguna dapat melihat status menunggu, disetujui, atau ditolak. Jangan sertakan kata sandi atau token Firebase dalam dokumen yang bisa dibaca pengguna lain.
3. Tambahkan aksi admin khusus **Pindahkan perangkat** dengan autentikasi admin tersendiri. Admin memeriksa kepemilikan akun, alasan, identitas perangkat lama/baru, dan peringatan masa offline A yang tersisa. Approval memindahkan `licenses.activeDeviceId/activeInstallationId`, menaikkan `seatBindingVersion`, menandai perangkat lama `REVOKED`, mengaktifkan/membuat perangkat baru, memperbarui status permintaan, dan menulis audit dalam satu transaksi/precondition yang aman dari dua approval bersamaan. Retry dengan operation ID yang sama tidak boleh memindahkan seat dua kali.
4. Akun/perangkat baru tidak boleh menulis sendiri field lisensi/perangkat. Pertahankan Firestore Rules yang menolak mutasi klien untuk kedua koleksi; perluas rules hanya untuk koleksi permintaan pindah dengan owner create/read dan backend-only status update, atau gunakan endpoint backend terautentikasi dengan perlindungan setara.
5. Sediakan penolakan dan pembatalan permintaan. Tidak ada pemindahan otomatis saat seseorang mengetahui email/kata sandi. Jika A masih aktif dan online, tampilkan opsi operasional bagi admin untuk menunggu A tersinkron sebelum menyetujui.

### D. Data lama dan rilis bertahap

1. Audit lisensi trial aktif yang belum memiliki field seat, dokumen perangkat yang tidak cocok, dan instalasi dengan cache lama. Backfill hanya pasangan akun/lisensi/perangkat yang dapat dibuktikan; kasus ambigu masuk daftar tinjauan admin. Jangan otomatis mengikat HP pertama yang kebetulan login.
2. Siapkan backend, rules, kunci tanda tangan, indeks yang dibutuhkan, dan proses admin terlebih dahulu. Jalankan uji end-to-end di lingkungan uji dengan dua HP dan koneksi offline.
3. Beri pemberitahuan agar pengguna trial membuka aplikasi sekali saat online sebelum kewajiban seat diaktifkan, sehingga grant lama dapat diperbarui tanpa mengganggu pekerjaan offline. Rilis aplikasi yang memahami status seat dan migrasi cache; aktifkan kewajiban seat trial secara bertahap setelah data valid. Sediakan penghentian rollout atau rollback kebijakan jika pengguna sah massal terblokir. Rollback tidak boleh menghapus catatan audit/pemindahan yang sudah terjadi.
4. Migrasi data lama dan aktivasi produksi dilakukan pada tahap pelaksanaan tersendiri dengan daftar akun terdampak yang sudah diperiksa.

## 5. Pengujian yang wajib sebelum rilis

- Unit/provider: trial valid pada A; login B; logout/login ulang A; listener null/loading/error; lisensi/device milik akun lain; trial habis; approval ulang trial; cache lama; grant offline salah instalasi/versi; pembacaan Firestore setelah logout/login.
- Backend: dua permintaan pindah bersamaan, retry, admin tidak sah, token approval trial yang telah dipakai, data baru gagal ditulis, rollback transaksi, dan audit. Uji GAS dengan data uji tanpa menyentuh lisensi produksi.
- Perangkat nyata: A dan B online; A offline sebelum pindah; A kembali online setelah pindah; A hilang; instal ulang; jaringan putus saat pemeriksaan; tracking berjalan ketika pencabutan terdeteksi. Pastikan data lokal dan checkpoint tracking selamat.
- Regresi: pendaftaran, verifikasi email, pengajuan trial pertama/ulang, approval, login ulang pada HP yang sama, serta akses offline yang sah. Analisis kode, tes terarah, dan build Android.

## 6. Kriteria selesai dan batas klaim

Fitur selesai bila HP kedua tidak dapat membuka fitur utama sebelum pemindahan disetujui; HP pertama tetap bekerja saat login B ditolak; login ulang A tidak memerlukan bantuan admin; pemindahan yang sah membuat B aktif tanpa menghapus data GIS; dan penolakan/pemindahan tidak menyebabkan spinner tanpa akhir atau tracking terus berjalan setelah pencabutan terdeteksi.

Aturan ini mengendalikan **akses aplikasi trial**, bukan menolak autentikasi Firebase secara mutlak. Selama grant offline masih berlaku, pencabutan jarak jauh tidak seketika pada perangkat yang tidak tersambung. Selain itu, `installationId` adalah identitas instalasi yang tersimpan lokal, bukan bukti unik perangkat fisik yang mustahil disalin. Batas keamanan ini harus dijelaskan pada keputusan masa offline dan penerimaan rilis.

## 7. Keputusan operasional sebelum implementasi/rollout

1. Lama maksimum kerja offline untuk trial yang masih nyaman bagi tim lapangan. Nilai saat ini hingga 14 hari berarti potensi tumpang tindih setelah transfer juga hingga batas itu.
2. Siapa admin yang boleh memindahkan perangkat dan cara verifikasi pemilik akun. Tentukan pula apakah admin boleh menyetujui saat HP lama masih offline, dengan risiko tumpang tindih yang dijelaskan di atas.
3. Penanganan lisensi trial lama yang ikatan perangkatnya ambigu: verifikasi manual atau penundaan aktivasi aturan untuk akun tersebut.

Rencana ini tidak menjalankan implementasi atau mengubah alur paket layanan komersial yang direncanakan terpisah.
