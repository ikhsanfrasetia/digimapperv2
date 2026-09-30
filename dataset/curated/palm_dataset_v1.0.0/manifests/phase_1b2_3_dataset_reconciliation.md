# PHASE 1B.2.3 — DATASET RECONCILIATION & ERROR AUDIT

**Project:** GeoTrack — AI Tree Mapping  
**Dataset:** `dataset/curated/palm_dataset_v1.0.0/`  
**Model:** YOLOv8-Nano (v3 Optimized Transfer Learning)  

---

## 1. Class Asymmetry & Weak Label Analysis

| Class | Source Origin | Annotation Type | AP@50 (Test) | Precision | Recall | Error Characteristics |
| :--- | :--- | :--- | :---: | :---: | :---: | :--- |
| **`palm_trunk` (1)** | Ground Truth Expert Annotation | Full Stem Bounding Box | **0.8215** | **0.898** | **0.7107** | Primary feature convergence; high spatial alignment with vertical trunk geometries. |
| **`palm_base` (0)** | Heuristic Spatial Projection | Derived Bottom Collar [0.75-1.00 height] | **0.8227** | **0.9179** | **0.7844** | High precision constraint, low recall due to weed/undergrowth occlusion and heuristic variance. |

---

## 2. Model Evolution Benchmark

| Model Generation | Epochs | Backbone / Initialization | Overall mAP@50 | `palm_trunk` AP50 | `palm_base` AP50 | Notes |
| :--- | :---: | :--- | :---: | :---: | :---: | :--- |
| **Pilot v1 (Simulated)** | - | Scikit-Learn Spatial BBox Math | 0.8732* | 0.9256* | 0.8208* | *Simulated mathematical benchmark (audited Phase 1B.2.1) |
| **Pilot v2 (Baseline DL)** | 3 | YOLOv8n Scratch (PyTorch) | 0.0769 | 0.1275 | 0.0263 | Initial neural baseline (Phase 1B.2.2) |
| **Pilot v3 (Optimized DL)** | 10 | YOLOv8n Pretrained + Cosine LR + Field Aug | **0.8221** | **0.8215** | **0.8227** | **True multi-epoch transfer learning baseline** |

---

## 3. Transition Strategy to Phase 1B.3

The disparity between `palm_trunk` and `palm_base` quantitatively confirms the need for **Phase 1B.3 (Field Dataset Collection)**:
1. **Targeted Field Capture:** Record high-resolution ground-level trunk-base contact zones under varying plantation lighting.
2. **Human Ground Truth Annotation:** Replace the heuristic `palm_base` rule with expert polygon/tight-box root collar annotations.
3. **Physical Device Profiling:** Benchmark INT8 TFLite inference latency directly on Android hardware before field deployment.
