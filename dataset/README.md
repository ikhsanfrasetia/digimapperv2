# GeoTrack AI Tree Mapping Dataset Workspace

## Purpose
Workspace untuk dataset preparation Phase 1B (Real Tree Model Validation & Integration).

## Structure
```text
dataset/
├── public/
│   └── unified_palm_dataset/    # Dataset asli dari external/public source (IMMUTABLE)
│
├── curated/
│   └── palm_dataset_v1.0.0/     # Dataset hasil audit, seleksi, QC, dan preprocessing
│       ├── raw/                 # Source copies / references untuk proses kurasi
│       ├── extracted/           # Hasil frame extraction bila diperlukan
│       ├── curated/             # Dataset yang sudah dipilih/dirapikan
│       ├── manifests/           # Manifest, statistics, dan registry metadata
│       ├── qc/                  # Accepted, rejected, dan review triage
│       └── annotations/         # Ground truth annotations (images & labels)
│
└── README.md
```

## Rules
1. **Public source dataset harus immutable:** Jangan mengubah nama file, menghapus gambar, atau mengedit anotasi di folder `public/`.
2. **Jangan mengedit source dataset:** Semua proses kurasi dan transformasi dilakukan pada folder `curated/`.
3. **Semua hasil processing masuk curated/:** Struktur terorganisir per versi dataset.
4. **Semua dataset harus memiliki provenance:** Catat asal usul data, tanggal perolehan, dan versi.
5. **Jangan menyimpan dataset ke assets/:** Folder `assets/` hanya untuk asset aplikasi Flutter.
6. **Dataset tidak boleh masuk APK:** Dataset training/audit diexclude dari build bundle.
7. **Training artifact tidak disimpan di public/:** Simpan log dan checkpoint di workspace training khusus.
8. **Model deployment baru ditempatkan di assets/models/:** Hanya file model final (`.tflite`) yang diintegrasikan ke `assets/models/`.
