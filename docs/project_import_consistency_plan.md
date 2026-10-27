# Audit Existing dan Rencana Konsistensi Impor per Proyek

Tanggal: 27 Oktober 2026
Status: implementasi impor selesai dan tes otomatis terkait lulus. Belum diverifikasi pada data/perangkat pengguna; belum commit atau deploy. Bagian existing di bawah merupakan baseline sebelum perubahan.

## 1. Perilaku existing yang ditemukan

| Area | Perilaku kode saat ini |
| --- | --- |
| Proyek aktif | activeProjectProvider menyimpan proyek pilihan; ID dipersistensikan untuk startup berikutnya. Saat belum tersedia, activeProjectIdProvider memberikan ID Default. |
| Tombol impor | Ada jalur di layar peta, Layer Manager, dan Data Hub. Umumnya FilePicker ditunggu terlebih dahulu, kemudian notifier dibaca dari proyek yang aktif pada saat itu. |
| KML/KMZ/GeoJSON/JSON | Salinan file masuk folder imported_layers milik aplikasi. Metadata disimpan di SQLite dengan project_id milik notifier. Daftar dimuat berdasarkan project_id. |
| Shapefile | Jalur impor layer menerima arsip ZIP Shapefile, bukan sembarang ZIP atau SHP tunggal. Mengikuti penyimpanan layer per proyek. |
| GeoPDF | PDF harus memiliki georeferensi yang kompatibel. Salinan PDF, hasil render, serta metadata layer dicatat dengan ID proyek. |
| GeoPackage | Parser tingkat service tersedia, tetapi importFile pada provider layer belum menerima ekstensi .gpkg dan pemilih pada layar peta tidak meneruskannya. Belum dapat disebut didukung penuh melalui jalur impor UI. |
| MBTiles impor manual | File disalin ke folder basemaps, divalidasi, lalu dibuka sebagai basemap aktif. Preferensi path disimpan per proyek dan global. Tidak membuat catatan OfflineBasemapMeta untuk file yang baru diimpor. |
| Daftar MBTiles proyek | Membaca registry JSON yang difilter menurut projectId. loadMbtiles hanya memuat ulang registry; tidak mendaftarkan hasil impor. Inilah penyebab basemap aktif tetapi daftar proyek kosong. |
| MBTiles unduhan | Job menyimpan projectId saat download dimulai, lalu hasilnya didaftarkan ke registry proyek tersebut. Namun auto-activate membaca basemapProvider proyek aktif saat unduhan selesai, tanpa membandingkan proyek job. |
| Startup/pergantian proyek | Notifier dibuat mengikuti ID proyek. Namun MBTiles bisa dibuka dari preferensi global jika preferensi proyek belum ada. Basemap aktif dari proyek lain karena fallback tidak berarti tercatat sebagai milik proyek baru. |
| Perlindungan pergantian proyek | Interlock mencakup tracking, pengukuran/polygon, dan edit geometri. Impor/download tidak termasuk aktivitas yang dijaga oleh interlock tersebut. |
| Hapus offline basemap | Registry menghapus file berdasarkan catatan target tanpa memeriksa referensi proyek lain; notifier tidak memverifikasi target yang tidak ditemukan sebelum memanggil registry.delete(id). |
| Hapus layer | deleteLayer memakai fallback currentList.first ketika ID target tidak ditemukan, lalu mencoba menghapus file sebelum penghapusan metadata scoped. Ini berisiko memilih file yang salah; perlu guard target tepat untuk operasi terkait impor. |

Penyimpanan fisik saat ini memakai folder bersama aplikasi, bukan folder terpisah tiap proyek. Pemisahan proyek pada layer dilakukan oleh metadata/ID, bukan nama folder. Folder bersama sendiri bukan kesalahan jika referensi dan penghapusan ditangani dengan benar.

### Batas pernyataan sebelumnya

Layer vektor/GeoPDF sudah memiliki pencatatan per proyek, tetapi belum terbukti seluruh proses aman terhadap pergantian proyek pada semua titik async. Proyek belum dikunci sebelum FilePicker dibuka. Tidak semua jenis file didukung oleh UI meskipun parser service-nya ada. Jangan menyimpulkan "semua file sudah melekat sejak awal impor" dari keberadaan kolom project_id saja.

## 2. Kontrak perilaku yang dituju

1. Untuk semua format yang didukung UI, proyek tujuan adalah proyek yang sudah selesai dimuat dan aktif ketika pengguna menekan tombol impor, sebelum pemilih file dibuka.
2. Jika proyek masih loading/error atau sedang tidak dapat menerima impor, tampilkan status yang sesuai; jangan diam-diam mengimpor ke Default karena fallback provider.
3. Proyek tujuan tetap sama sampai operasi selesai. Pergantian proyek tidak memindahkan hasil impor atau otomatis mengaktifkannya pada proyek baru.
4. File sumber pengguna tidak dipindahkan/dihapus. Aplikasi menggunakan salinan internal dan metadata miliknya.
5. Sukses berarti validasi, penyimpanan salinan, dan pencatatan proyek telah berhasil. File gagal diproses tidak boleh tampil seolah-olah berhasil.
6. Membuka/memilih file yang sudah terdaftar adalah aktivasi, bukan impor baru. Tidak membuat entri tambahan hanya karena dipilih ulang.
7. Daftar peta/layer dan basemap aktif harus konsisten dengan proyek. Preferensi global tidak boleh diam-diam membuat file seolah-olah milik proyek baru.

## 3. Rencana penyesuaian

### A. Kunci konteks impor di semua pintu masuk

- Tangkap projectId dan nama proyek sebelum await FilePicker pada layar peta, Layer Manager, serta Data Hub.
- Teruskan konteks tersebut ke operasi impor yang tidak bergantung pada membaca ulang proyek aktif setelah await.
- Jangan menahan notifier yang akan di-dispose karena proyek berubah lalu menulis state padanya. Persistensi harus tetap diarahkan ke ID tujuan yang ditangkap; refresh UI hanya bila proyek tersebut masih aktif dan widget/notifier masih hidup.
- Jika proyek tujuan dihapus/diarsipkan saat operasi berlangsung, hentikan secara jelas dan bersihkan hanya salinan sementara operasi itu. Jangan beralih otomatis ke proyek lain.
- Setelah impor selesai pada proyek yang tidak sedang aktif, beri informasi nama proyek tujuan; jangan zoom/fokus atau mengganti basemap proyek yang sedang dibuka.

### B. Lengkapi transaksi impor MBTiles

- Pisahkan operasi impor baru, aktivasi peta terdaftar, dan pengaitan file lama. Helper pembacaan MBTiles dapat tetap dipakai bersama.
- Untuk impor baru: validasi raster dan metadata -> simpan salinan internal -> register metadata dengan projectId tujuan -> simpan preferensi proyek -> aktifkan jika proyek tujuan masih aktif -> refresh daftar.
- Metadata memakai model OfflineBasemapMeta yang ada. Jika metadata bounds tidak ada tetapi reader dapat menampilkan tile, tentukan fallback yang sah dari tile atau dukungan bounds opsional sebelum pencatatan; jangan mengarang cakupan atau menolak file yang sebelumnya dapat ditampilkan tanpa alasan yang jelas.
- Deduplikasi aktivasi/pengaitan berdasarkan proyek dan path internal yang dinormalisasi. Jangan deduplikasi hanya berdasarkan nama file. Untuk impor ulang sumber yang sama, jangan menjanjikan deduplikasi isi file tanpa mekanisme identitas yang diuji.
- Preserve metadata unduhan yang sudah ada ketika file tersebut dipilih, termasuk sumber, ID, dan nama.
- Jangan menutup reader/peta lama sebelum calon file dan pencatatannya siap. Pada kegagalan, jangan hapus file sumber atau file lama yang masih dipakai.
- Karena filesystem, registry, dan preferences bukan satu transaksi database, gunakan urutan commit/kompensasi eksplisit: jangan menghapus salinan yang sudah direferensikan registry, atau meninggalkan entri yang menunjuk file yang dibuang saat rollback.

### C. Jadikan kegagalan registry terdeteksi

- Registry.save saat ini menangkap error tanpa meneruskannya, dan loadAll dapat mengembalikan daftar kosong ketika index rusak. Untuk operasi tulis, bedakan index belum ada dari index gagal dibaca; jangan menimpa index rusak dengan daftar baru seolah-olah kosong.
- Operasi simpan harus mengembalikan hasil gagal/throw yang dapat ditangani pemanggil.
- Serialisasikan mutasi registry dan gunakan penulisan pengganti yang aman agar dua operasi tidak saling menimpa atau memotong index lama.
- Uji dampak kontrak hasil simpan pada download dan delete. Jangan membuat alur unduh melaporkan sukses jika pendaftaran gagal.

### D. Preferensi proyek dan file lama

- Gunakan preferensi khusus proyek sebagai sumber aktivasi otomatis MBTiles proyek. Preferensi sumber online global dapat dipertahankan; yang dibatasi adalah fallback file offline lintas proyek.
- Jika ada path khusus proyek yang valid tetapi belum masuk registry, daftarkan dengan proyek pemilik preferensi itu setelah validasi. Jangan menambah entri pada setiap startup.
- Jika referensi hanya global dan pemiliknya tidak dapat dibuktikan, jangan otomatis mendaftarkan/menampilkannya sebagai peta proyek. Tawarkan tindakan eksplisit "Tambahkan ke proyek ini" untuk referensi lama tersebut.
- Tindakan pengaitan harus memakai konteks proyek yang jelas. Jangan membuat fitur berbagi file umum lintas proyek tanpa kebutuhan; jika file lama memang direferensikan beberapa proyek, hormati referensi itu saat penghapusan.
- Membersihkan pilihan MBTiles proyek juga harus mencegah path global lama mengaktifkannya lagi setelah restart. Jangan menghapus file sebagai cara membersihkan preferensi.

### E. Jaga unduhan dan penghapusan

- Hasil download tetap terdaftar pada projectId job. Auto-activate hanya jika proyek aktif masih sama; jika berbeda, hasil tetap tersedia pada proyek asal tanpa mengganti basemap proyek baru.
- Penghapusan wajib menemukan ID target yang tepat pada proyek pemilik. ID tidak dikenal tidak boleh jatuh ke item pertama atau menghapus file dari proyek lain.
- Lepaskan metadata/referensi target dengan hasil operasi yang jelas. Hapus fisik hanya jika file berada dalam penyimpanan yang dikelola aplikasi dan tidak lagi direferensikan catatan lain.
- Pertahankan reader aktif sampai transisi aman; tutup reader yang mengunci file sebelum penghapusan fisik jika diperlukan. Jangan menyatakan file berhasil dihapus jika operasi gagal.
- Tidak mengubah penghapusan seluruh proyek atau menambah pembersihan massal file dalam pekerjaan ini. Perilaku penghapusan proyek dicatat sebagai area terpisah bila diperlukan nanti.

## 4. Batas UI dan lingkup

- Pertahankan desain kartu, tombol impor, daftar offline, daftar layer, opacity, dan pilihan proyek.
- Setelah berhasil, MBTiles impor muncul pada "Daftar Peta Offline Proyek Ini" dan dapat dipilih seperti peta unduhan.
- Pesan sukses/gagal dapat menyebut proyek tujuan; tindakan pengaitan hanya untuk referensi lama yang belum jelas pemiliknya.
- Tidak mengubah pembaca/render tile, perhitungan koordinat, parser format, lisensi/trial/backend, atau menerapkan fitur paket layanan.
- Tidak menambah dukungan GeoPackage UI, format baru, folder per proyek, atau berbagi file lintas proyek pada tahap ini. Dukungan parser GeoPackage yang belum tersambung ke UI dicatat terpisah.

## 5. Pengujian penerimaan

1. Dari setiap pintu impor: pilih Proyek A, impor format yang didukung, dan pastikan metadata mengarah ke A.
2. Impor MBTiles valid: aktif, muncul pada daftar proyek, dapat dipilih ulang tanpa duplikasi, tetap ada setelah restart.
3. Impor minimal satu fixture KML/KMZ/GeoJSON, ZIP Shapefile, dan GeoPDF bergeoreferensi; pastikan alur existing tetap berjalan dan file sumber tidak berubah.
4. Ubah proyek saat picker terbuka, saat copy/parse, dan saat download berlangsung: hasil tetap pada proyek tujuan awal; proyek baru tidak mendapatkan aktivasi/zoom yang keliru.
5. Proyek belum selesai loading, proyek diarsipkan/dihapus, notifier di-dispose, dan operasi dibatalkan tidak menyebabkan fallback ke proyek salah atau crash.
6. Peta A tidak otomatis aktif di B dari path global. Kembali ke A memulihkan pilihan A sendiri.
7. File lama dengan path khusus proyek dipulihkan sekali; file global-only hanya ditambahkan lewat tindakan eksplisit.
8. Simulasikan copy gagal, MBTiles kosong/vector/rusak, metadata tidak lengkap, registry gagal/rusak, preferences gagal, dan dua penulisan registry bersamaan. Peta lama serta index lama tetap aman.
9. Hapus ID salah dan file bersama: tidak ada file lain yang terhapus. Hapus peta aktif/nonaktif, restart sesudah hapus, dan kegagalan penghapusan file menghasilkan keadaan yang konsisten.
10. Basemap online, peta unduhan, opacity, auto-focus, serta fungsi tampil/sembunyi layer tetap lulus regresi.

Jalankan tes unit/provider/widget yang relevan, analisis kode, build Android, lalu QA file picker, MBTiles nyata, restart, dan perpindahan proyek di perangkat. Audit ini belum menjalankan tes runtime baru dan belum membaca registry pada perangkat pengguna.

## 6. Urutan implementasi

1. Tetapkan konteks proyek sebelum picker pada seluruh pintu masuk dan tes perpindahan proyek.
2. Perbaiki kontrak tulis registry serta uji kegagalan/konkurensi.
3. Daftarkan impor MBTiles dan pisahkan aktivasi tanpa registrasi ulang.
4. Tangani preferensi khusus proyek, legacy global-only, serta auto-activate download.
5. Tambahkan guard penghapusan target/referensi yang terkait langsung.
6. Jalankan regresi dan QA sebelum menyatakan selesai. Jangan deploy tahap antara yang membuat MBTiles lama tidak dapat diakses tanpa jalur pemulihan yang tersedia.

Tidak ada commit atau deployment yang dilakukan oleh dokumen ini. Perubahan trial/pembersihan yang sudah ada tetap pekerjaan terpisah.

## 8. Implementasi dan hasil verifikasi

- Seluruh pemilih file pada layar peta, Layer Manager, dan Data Hub memakai satu jalur yang menangkap proyek tujuan sebelum pemilih dibuka. Worker persistensi tidak bergantung pada umur notifier proyek aktif. Proyek loading/error/diarsipkan tidak dialihkan diam-diam ke Default.
- MBTiles impor disalin, divalidasi, dan didaftarkan ke registry proyek. Aktivasi hanya dilakukan pada proyek yang sama; metadata peta terdaftar/unduhan dipertahankan saat dipilih ulang.
- Preferensi global tidak lagi mengaktifkan file pada proyek yang tidak memilikinya. Referensi khusus proyek lama dipulihkan ke registry. File global-only ditawarkan melalui tindakan eksplisit; provenance hasil impor mencegah penawaran peta lama yang sama berulang setelah salinannya ditambahkan.
- Bounds metadata offline mendukung null bila tidak dapat diperoleh, sehingga format registry tidak memaksa cakupan palsu. Reader raster/koordinat existing tidak diubah.
- Registry menserialisasikan operasi dalam isolate aplikasi, menyimpan index dengan file pengganti/backup, dan menolak penulisan atas index rusak. Referensi file hilang tidak dibuang oleh penulisan entri lain. Ini bukan jaminan lock antar-proses/isolate terpisah; jalur impor/unduhan yang digunakan sekarang berjalan pada isolate aplikasi yang sama.
- Kegagalan copy/validasi/registry/preferences melakukan kompensasi sebatas yang berhasil. Reader peta sebelumnya dipertahankan. Jika pemulihan preferences juga gagal dan masih menunjuk salinan baru, salinan dan metadata tersebut dipertahankan untuk mencegah dangling reference, bukan dihapus secara agresif.
- Penghapusan MBTiles dibatasi oleh pemilik proyek dan referensi file; penghapusan layer memakai target SQLite scoped yang tepat. Source di luar penyimpanan milik aplikasi tidak dihapus. Untuk layer, kegagalan pembersihan fisik setelah metadata dihapus meninggalkan salinan internal yang tidak direferensikan dan dicatat di log, bukan menghapus file lain.
- Unduhan tetap tercatat pada proyek job dan tidak otomatis mengaktifkan hasil pada proyek yang berbeda. Validasi proyek tujuan juga dijalankan sebelum finalisasi dan sesudah registrasi, dengan kompensasi bila proyek tidak lagi tersedia.
- 81 tes terarah/regresi lulus pada verifikasi akhir, termasuk trial yang sudah diimplementasikan sebelumnya. Tes mencakup daftar offline di widget, perpindahan proyek saat picker menunggu, semua format impor UI existing (KML, KMZ, GeoJSON/JSON, ZIP Shapefile, GeoPDF), pemulihan legacy, registry bersamaan/rusak, preferences gagal, target hapus salah, file bersama, serta proyek diarsipkan.
- Regresi seluruh project yang dijalankan selama implementasi menghasilkan 764 lulus dan 6 gagal. Keenamnya sama dengan hasil pemeriksaan sebelum pekerjaan impor: empat tes tampilan cache, satu interlock AI, dan satu tampilan pilihan titik. Setelah dua skenario legacy/proyek diarsipkan ditambahkan, keduanya dan seluruh tes terarah kembali lulus; suite penuh tidak diklaim seluruhnya hijau.
- Analisis kode menyisakan satu peringatan lama: import tidak digunakan pada tree_mapping_history_map_screen.dart. Tidak ada error atau peringatan baru pada perubahan impor.
- Build APK Android debug berhasil pada kode akhir. Artefak lokal: build/app/outputs/flutter-apk/app-debug.apk. APK belum dipasang pada perangkat atau dideploy.
- Uji Android nyata dengan file pengguna, file picker sistem, restart aplikasi, dan pergantian proyek tetap diperlukan sebelum rilis produksi. Tidak ada perubahan backend atau penerapan paket layanan berjangka/lifetime dalam pekerjaan ini.
