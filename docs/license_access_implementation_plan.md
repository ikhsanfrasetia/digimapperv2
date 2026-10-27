# Rencana Penyesuaian Kedaluwarsa dan Pengajuan Ulang Trial

Tanggal: 27 Oktober 2026
Status: implementasi aplikasi selesai; verifikasi otomatis tercatat di bagian akhir. Belum commit atau deploy.

## Tujuan

Fokus hanya pada lisensi TRIAL. Setelah masa berlaku habis, fitur utama aplikasi tidak dapat digunakan kembali sampai pengguna mengajukan permohonan trial baru, admin menyetujuinya, dan lisensi baru terverifikasi valid.

Tidak ada mode baca atau ekspor setelah kedaluwarsa. Data lama tidak dihapus.

## Alur yang dituju

Trial aktif -> masa berlaku habis -> blokir fitur utama -> halaman trial berakhir -> ajukan permohonan baru -> menunggu admin -> disetujui dan lisensi baru valid -> fitur utama kembali tersedia.

Mengirim permohonan baru atau status APPROVED saja tidak membuka akses. Penolakan atau kegagalan pengajuan tetap mempertahankan pemblokiran.

## Lingkup 1 — Validasi lisensi trial yang konsisten

- Pertahankan pembacaan activeLicenseId dari profil.
- Bila profil belum memiliki activeLicenseId tetapi permohonan APPROVED memiliki licenseId, baca lisensi tersebut dan periksa status serta masa berlakunya sebelum memberikan akses.
- Jangan menganggap APPROVED sebagai bukti bahwa trial masih berlaku.
- Bedakan trial habis dari trial belum diajukan, pending, dan ditolak agar layar yang tepat dapat ditampilkan.
- Saat permohonan ulang disetujui, evaluasi ulang lisensi baru yang ditautkan backend ke profil. Referensi lisensi lama yang kedaluwarsa tidak boleh mengunci pengguna setelah lisensi baru valid.
- Kebijakan lisensi non-trial tidak diubah.

## Lingkup 2 — Pemeriksaan kedaluwarsa otomatis

- Periksa saat startup, kembali aktif dari background, dan ketika batas masa berlaku tercapai.
- Perbarui atau batalkan jadwal pemeriksaan ketika lisensi/akun berubah.
- Gunakan mekanisme verifikasi offline yang ada; grace tidak boleh memperpanjang expiresAt trial.
- Periksa batas waktu dalam layanan tracking juga, termasuk sebelum pemulihan sesi, agar rekaman tidak berlanjut hanya karena layar aplikasi sedang tidak aktif.
- Timer OS bisa tertunda; evaluasi ulang pada callback/resume berikutnya harus memblokir penggunaan setelah batas terdeteksi.

## Lingkup 3 — Pemblokiran dan permohonan trial ulang

- Setelah trial habis, tutup akses peta, data, ekspor, dan seluruh fitur utama. Layar permohonan/status trial, pemeriksaan status lisensi, dan logout tetap tersedia.
- Tampilkan pesan bahwa masa trial habis dan pengguna harus mengajukan permohonan lagi.
- Buat dokumen permohonan baru melalui repository dan skema yang sudah digunakan; jangan mengubah permohonan APPROVED lama menjadi pending.
- Setelah pengiriman berhasil, tampilkan status pending dari permohonan baru dan jangan terus menawarkan pengiriman ulang selama pending yang sama.
- Pastikan pemilihan permohonan terbaru benar. Query saat ini memakai limit(5) tanpa urutan waktu lalu mengambil elemen pertama; ini perlu disesuaikan agar permohonan lama tidak menutupi pengajuan ulang. Pilih pendekatan yang sesuai Firestore saat implementasi; bila memerlukan indeks, catat kebutuhan tersebut, tanpa mengubah alur bisnis backend.
- Saat ditolak, tombol pengajuan baru harus benar-benar membuka formulir, bukan hanya membangun ulang layar status ditolak.
- Saat disetujui, akses dibuka hanya setelah lisensi baru terbaca dan valid.
- Backend sudah memiliki penanganan pengaitan ulang perangkat untuk lisensi lama yang habis; jalur ini wajib diuji dengan akun/perangkat/customer yang sama. Jangan menjanjikan keberhasilan untuk customer berbeda karena backend memiliki pemeriksaan kepemilikan.

## Perlindungan data selama pemblokiran

- Hentikan pengambilan titik baru ketika kedaluwarsa terdeteksi.
- Simpan buffer dan finalisasi tracking yang sudah berlangsung sebagai operasi internal penyelamatan, bukan izin melanjutkan penggunaan fitur.
- Tunggu hasil penyimpanan. Bila gagal, pertahankan checkpoint/buffer pemulihan yang ada; jangan menyatakan berhasil atau menghapus data pemulihan.
- Jangan menghapus database/foto atau otomatis menerapkan perubahan edit yang belum disimpan. Hindari pembuangan draft hanya karena pergantian layar; tidak menambahkan sistem draft permanen baru dalam pekerjaan ini.
- Setelah trial baru aktif, data lama tetap tersedia sesuai mekanisme penyimpanan yang ada. Tracking tidak dimulai ulang otomatis.

## Batas perubahan

Targetnya penyesuaian aplikasi menggunakan backend yang ada. Alur daftar, verifikasi email, pengajuan, notifikasi admin, persetujuan, penerbitan, dan aktivasi tetap dipertahankan. Tidak menambah endpoint, mengubah Firestore Rules/skema dokumen, atau mengintegrasikan attestation.

Di luar lingkup: mode baca/ekspor setelah habis, kebijakan lisensi komersial, pengetatan perangkat, perubahan grace offline, refactor besar, AI, dan sinkronisasi.

## Urutan dan pengujian

1. Perbaiki evaluasi trial/APPROVED dan uji lisensi valid, habis, hilang, loading, serta error.
2. Tambahkan pemicu waktu/lifecycle dan pemeriksaan tracking background; uji sebelum, tepat, dan sesudah batas waktu.
3. Implementasikan layar trial habis, pemilihan permohonan terbaru, pengajuan ulang, pending, penolakan, dan pembukaan akses setelah persetujuan baru.
4. Uji penyimpanan tracking saat kedaluwarsa, kegagalan simpan, restart, serta tidak adanya akses fitur utama melalui layar/dialog lama.
5. Uji siklus penuh dengan data uji: trial pertama -> habis -> pengajuan kedua -> pending -> approval -> lisensi baru aktif. Verifikasi juga regresi pendaftaran dan aktivasi pertama.
6. Jalankan analisis kode, tes relevan, build Android, dan QA perangkat untuk layar mati/background. Jangan menyatakan lulus untuk pemeriksaan yang belum dijalankan.

Kriteria selesai: trial yang habis tidak memberi akses fitur utama, permohonan baru dapat diproses lewat jalur yang ada, hanya lisensi baru yang valid membuka akses kembali, dan data lama tidak dihapus.

## Hasil verifikasi implementasi

- 119 tes terarah/regresi lulus ketika dijalankan berurutan, mencakup trial, lisensi/offline, pemblokiran route yang sudah terbuka, pengajuan ulang setelah penolakan, tracking, foto, dan snapping. Verifikasi juga mencakup penggunaan cache lisensi yang baru disimpan ketika koneksi kemudian terputus.
- Tes baru menjalankan keputusan gate sebenarnya, timer kedaluwarsa, serta pemulihan tracking menggunakan SQLite. Kegagalan insert disimulasikan untuk membuktikan checkpoint tetap tersedia dan retry menyimpan titik tanpa duplikasi.
- Pengujian seluruh project secara paralel menghasilkan 746 lulus dan 13 gagal. Tujuh kegagalan terkait database terkunci lulus pada pengujian ulang berurutan. Enam lainnya terkait ekspektasi tampilan cache (4), tampilan pilihan titik (1), dan interlock AI (1); tidak diperbaiki dalam lingkup trial.
- Analisis kode menyisakan satu peringatan import tidak digunakan pada tree_mapping_history_map_screen.dart, yang juga ditemukan sebelum implementasi.
- Build APK Android debug berhasil. Hasil ini bukan deployment atau pengujian di perangkat nyata.
- Tidak ada perubahan pada kode backend, Firestore Rules, atau skema permohonan. Pemilihan permohonan terbaru diurutkan di aplikasi tanpa membutuhkan indeks gabungan baru.
- Uji siklus approval melalui backend nyata dan QA background/lifecycle pada perangkat Android belum dijalankan; tes lokal tidak menggantikan kedua pemeriksaan tersebut.

## Koreksi logout/login ulang — 27 Oktober 2026

- Log dari perangkat Android yang tersambung mengonfirmasi penolakan listener dokumen devices, kemudian exception AsyncError.value pada evaluateLicense. Saat sign-out, listener lisensi/permohonan juga menerima permission-denied. Tidak menyimpan identitas akun/perangkat atau token dari log ke dokumen ini.
- Penyebab aplikasi: akses AsyncValue.value dapat melempar saat stream error; listener perangkat sebelumnya hanya mengikuti installationId sehingga tidak otomatis dibentuk ulang pada sesi autentikasi berikutnya.
- Pembacaan status terkait autentikasi/lisensi diganti ke valueOrNull pada provider, boundary, layar akun/verifikasi/trial, dan pembacaan lisensi tracking. Device dan license stream diikat ke sesi autentikasi, dan penyimpanan cache asinkron memeriksa sesi sebelum menulis.
- Kebijakan pemeriksaan perangkat tetap mengikuti perilaku sebelum perubahan trial: hasil perangkat yang dapat dibaca tetapi tidak aktif/tidak cocok tetap menolak akses; error pembacaan opsional tidak dilempar sebagai exception gate. Pengetatan kebijakan perangkat tetap pekerjaan terpisah. Lisensi valid tetap wajib; aturan Firestore dan backend tidak dilonggarkan.
- Layar loading yang belum selesai setelah 15 detik menawarkan Coba lagi dan Keluar akun. Timeout tidak membuka akses atau menganggap lisensi valid.
- 72 tes terkait/regresi lulus, termasuk reproduksi device permission error, logout/login akun yang sama, pergantian akun, fallback offline dengan license stream error, pemulihan loading, trial, dan impor proyek.
- Analisis kode hanya menyisakan peringatan import tidak digunakan yang sudah ada sebelumnya di fitur tree mapping. APK perbaikan perlu dipasang sebelum perilaku baru dapat diuji ulang pada HP; belum ada pemasangan, perubahan akun produksi, commit, atau deploy backend dalam koreksi ini.
- Build APK Android debug dengan koreksi login berhasil. Artefak: build/app/outputs/flutter-apk/app-debug.apk.
