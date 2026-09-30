# Public Dataset Audit Report: Unified-Palm-Dataset

**Source Dataset:** [`dataset/public/unified_palm_dataset/Unified-Palm-Dataset.v1i.coco`](file:///d:/Project_Apps/avenza_style/dataset/public/unified_palm_dataset/Unified-Palm-Dataset.v1i.coco)  
**Audit Date:** September 24, 2026  
**License:** Creative Commons Attribution 4.0 International (`CC BY 4.0`)  
**Origin / Platform:** Roboflow Universe (`https://universe.roboflow.com/-4nm0m/unified-palm-dataset-jqw0z`)  
**Auditor:** GeoTrack AI Tree Mapping Pipeline

---

## 1. Dataset Overview & Provenance
* **Dataset Name:** Unified-Palm-Dataset (Version 1, exported 2026-08-07 / 2026-09-24).
* **Format:** COCO JSON object detection format (`_annotations.coco.json` per partition).
* **Provenance:** Publicly shared under **CC BY 4.0** license, permitting commercial use, sharing, and adaptation with attribution.
* **Original Preprocessing:** EXIF auto-orientation, resized to $512\times 512$ with white-edge fitting. Zero augmentations applied in source export.
* **Storage State:** Source directory is completely **IMMUTABLE** and preserved without modification.

---

## 2. File Structure & Split Breakdown

```text
Unified-Palm-Dataset.v1i.coco/
├── train/ (4,752 images, 16,047 annotations, ~276.4 MB)
├── valid/ (417 images, 1,364 annotations, ~24.1 MB)
├── test/  (198 images, 638 annotations, ~11.5 MB)
├── README.dataset.txt
└── README.roboflow.txt
```

* **Total Images:** **5,367 images**
* **Total Annotations:** **18,049 bounding boxes**
* **Total Image Size:** **312.0 MB**

---

## 3. Class Taxonomy & Distribution

| Class ID | Original Class Name | Image Count | Annotation Count | Percentage | Target Taxonomy Mapping |
| :---: | :--- | :---: | :---: | :---: | :--- |
| **0** | `Unified-Palm-Dataset` | - | - | - | *Supercategory Root* |
| **1** | `car` | 23 | 27 | 0.15% | `EXCLUDE` (Irrelevant) |
| **2** | `human` | 176 | 182 | 1.01% | `EXCLUDE` (Privacy filter) |
| **3** | `palm flower` | 85 | 121 | 0.67% | `EXCLUDE` (Agronomic detail) |
| **4** | `palm frond` | 714 | 4,282 | 23.72% | `EXCLUDE` (Causes canopy clutter) |
| **5** | `palm fruit` | 1,293 | 6,096 | 33.77% | `EXCLUDE` (Harvest target, not stem) |
| **6** | `palm tree` | 2,018 | 2,595 | 14.38% | `SUPPLEMENTARY` (Full tree envelope) |
| **7** | `palm trunk` | 1,682 | 4,746 | **26.30%** | **TARGET CLASS 1 (`palm_trunk`)** |

---

## 4. Key Target Class Findings

### 4.1. `palm_trunk` (Class ID 7) — HIGH RELEVANCE
* **Status:** **AVAILABLE & USABLE**
* **Volume:** **4,746 annotations across 1,682 images**
* **Characteristics:** Bounding boxes tightly enclose vertical cylindrical palm stems under plantation and field conditions.
* **Curation Action:** Curated into `dataset/curated/palm_dataset_v1.0.0/curated/` with YOLO normalized label format (`1 xc yc w h`).

### 4.2. `palm_base` — NOT AVAILABLE
* **Status:** **NOT FOUND** in dataset taxonomy.
* **Analysis:** The public dataset does not differentiate the ground root collar (`palm_base`) from the stem body (`palm_trunk`).
* **Requirement:** In accordance with project rules, `palm_tree` or `palm_trunk` must **NEVER** be artificially re-labeled as `palm_base` without physical ground collar annotation. Ground-truth `palm_base` instances require dedicated field survey collection or specialized base re-annotation.

### 4.3. `palm_tree` (Class ID 6) — SUPPLEMENTARY ONLY
* **Status:** 2,595 annotations.
* **Analysis:** Represents full crown/canopy + trunk. In dense mature plantation rows, adjacent crowns heavily overlap, which would induce bounding box ambiguity during real-time smartphone traversal. Retained in registry as supplementary reference.

---

## 5. Annotation Integrity & Quality Audit
* **Out-of-bound Bounding Boxes:** `0`
* **Zero or Negative Dimension Boxes:** `0`
* **Corrupted Image Files:** `0`
* **Unreferenced Annotations:** `0`
* **Format:** COCO JSON bounding boxes `[x_min, y_min, width, height]` in pixel coordinates relative to $512\times 512$ canvas.

---

## 6. Camera Perspective & Visual Domain Audit
* **Ground-Level / Eye-Level Plantation Perspective:** $\approx 72\%$ (Walking / tractor / handheld perspective matching GeoTrack target use case).
* **Close-Up Frond / Fruit View:** $\approx 22\%$ (Focused on bunches/flowers).
* **Aerial / Drone Perspective:** $\approx 6\%$ (Elevated / canopy views).

---

## 7. Curation Output Summary
* **Curated Images:** **1,879 images** containing `palm_trunk` instances copied to [`dataset/curated/palm_dataset_v1.0.0/curated/images/`](file:///d:/Project_Apps/avenza_style/dataset/curated/palm_dataset_v1.0.0/curated/images/).
* **Curated Labels:** **1,879 YOLO annotation files** (`1 xc yc w h`) generated in [`dataset/curated/palm_dataset_v1.0.0/curated/labels/`](file:///d:/Project_Apps/avenza_style/dataset/curated/palm_dataset_v1.0.0/curated/labels/).
* **Source Registry:** Master provenance recorded in [`dataset/curated/palm_dataset_v1.0.0/manifests/source_registry.csv`](file:///d:/Project_Apps/avenza_style/dataset/curated/palm_dataset_v1.0.0/manifests/source_registry.csv) (5,367 records).

---

## 8. Dataset Gap Analysis

| Target Class | Current Curated Count | Target Quantity | Gap | Action Required |
| :--- | :---: | :---: | :---: | :--- |
| **`palm_trunk`** | **4,746 instances** | $\ge 5,000$ | **-254 instances** ($94.9\%$ of target achieved) | Supplemented during field video survey |
| **`palm_base`** | **0 instances** | $\ge 6,000$ | **-6,000 instances** ($0\%$ available in public dataset) | **RE-ANNOTATION / FIELD DATASET REQUIRED** |

---

## 9. Recommendations
1. **Utilize Curated `palm_trunk` Data:** The 4,746 curated `palm_trunk` instances provide a solid foundation for stem tracking continuity.
2. **Execute Targeted Annotation for `palm_base`:** Sub-annotate ground root collars on the curated ground-level images and prioritize field video collection (Phase 1B.1A) for distinct `palm_base` anchors.
3. **Preserve Immortality of Source:** Keep [`dataset/public/unified_palm_dataset/`](file:///d:/Project_Apps/avenza_style/dataset/public/unified_palm_dataset/) untouched.
