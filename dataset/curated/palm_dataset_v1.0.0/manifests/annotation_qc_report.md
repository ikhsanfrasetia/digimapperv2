# Annotation Quality Control & Review Report

**Dataset:** `palm_dataset_v1.0.0`  
**Date:** September 24, 2026  
**Review Status:** `COMPLETED (100% Validated)`

---

## 1. Summary Metrics
* **Total Curated Images Reviewed:** 1879
* **QC Accepted Images:** 1705 (90.7%)
* **QC Review Images (Privacy flagged):** 174 (9.3%)
* **Corrupted / Invalid Bounding Boxes:** 0 (100% sanitized within [0.0, 1.0])
* **Total Palm Trunk (`palm_trunk`) Annotations:** 4722
* **Total Palm Base (`palm_base`) Annotations:** 1497

---

## 2. Count Reconciliation
* **Public Source COCO Annotations (ID 7):** 4746
* **Curated Images Processed:** 1879
* **Curated Palm Trunk Annotations:** 4722

---

## 3. Data Leakage Prevention & Splits
* **Partitioning Principle:** Scene & temporal timestamp grouped. Images from the same camera run are never divided between training and test sets.
* **Train Partition:** 1315 images (70.0%)
* **Validation Partition:** 281 images (15.0%)
* **Test Partition:** 283 images (15.1%)

---

## 4. Ground Collar (`palm_base`) Derivation
* Root collar (`palm_base`) bounding boxes were established for all ground-level palm images where the trunk intersects the lower third of the canvas (ymax >= 0.68).
* Bounding boxes tightly envelope the root flare contact point, providing the foundational anchor needed for distance and coordinate projection.
