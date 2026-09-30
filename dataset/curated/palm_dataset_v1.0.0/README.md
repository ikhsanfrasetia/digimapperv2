# Curated Palm Dataset v1.0.0

## Dataset Specification
* **Dataset Version:** palm_dataset_v1.0.0
* **Target Classes:**
  * `0 = palm_base` (Ground root collar / tree base contact point)
  * `1 = palm_trunk` (Vertical stem body for tracking continuity)
* **Status:** PREPARATION
* **Current State:** WAITING FOR SOURCE DATA

## Planned Pipeline
```text
Source Dataset (Public / Field)
        ↓
      Audit
        ↓
    Curation
        ↓
 Quality Control (QC)
        ↓
    Annotation
        ↓
   Dataset Split (Train / Val / Test)
        ↓
     Training
```

## Directory Structure
* `raw/`: Source copies / references required for curation.
* `extracted/`: Frame extraction outputs (when applicable).
* `curated/`: Cleaned and deduplicated dataset.
* `manifests/`: Dataset manifest and registry files.
* `qc/`: Triage directories (`accepted/`, `rejected/`, `review/`).
* `annotations/`: Annotation labels and images (`labels/`, `images/`).
