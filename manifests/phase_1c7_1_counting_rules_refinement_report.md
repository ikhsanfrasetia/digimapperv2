# PHASE 1C.7.1 — TREE COUNTING RULES REFINEMENT REPORT
## Palm-Only Validation, Configurable Detection Radius & Same-Tree Association

**Project:** GeoTrack — AI Tree Mapping  
**Phase:** 1C.7.1 (Tree Counting Rules Refinement)  
**Date:** September 25, 2026  
**Status:** COMPLETE  
**Final Status:** COUNTING RULES VERIFIED  

---

## 1. Executive Summary

Phase 1C.7.1 refines and hardens the counting rules of the GPS-Validated Automatic Tree Counting engine:
1. **Strict Palm-Only Filtering:** Non-palm classes (e.g. weeds, vehicles, humans) are strictly filtered out before candidate selection and state machine intake.
2. **Same-Tree Association & Anchor Resolution:** Multiple detections of the same physical palm (`palm_base` + `palm_trunk`) merge seamlessly into a **single Tree ID** with **one count event** and **one SQLite record**, anchoring firmly to `palm_base`.
3. **Configurable Detection Radius:** `maxTreeCountingDistanceMeters` is fully configurable from Android Settings (`1.0m – 15.0m`, default `7.0m`), dynamically persisted in `SharedPreferences`, and takes immediate runtime effect without app restart.

---

## 2. Rule Implementations

### A. Strict Palm-Only Filter (Rule 1)
- **Allowed Classes:** Class 0 (`palm_base`) and Class 1 (`palm_trunk`).
- **Enforcement:**
  - Applied in `TreeSideSelector` before candidate scoring.
  - Applied in `TreePassDetector` at `_processSide` entry.
- **Behavior:** All non-palm detections are ignored immediately; they never become candidates, active targets, counted records, or map markers.

### B. Same-Tree Association & Merge (Rule 2, 3, 5)
- **Configuration:** `sameTreeAssociationRadius = 2.0` meters (configurable in settings).
- **Association Criteria:**
  1. Same Side (`side == currentActive.side`).
  2. Spatial proximity: $|\text{dist}_{\text{active}} - \text{dist}_{\text{cand}}| \le 2.0\text{m}$ or geographic distance $\le 2.0\text{m}$.
  3. Visual alignment: Horizontal centroid offset $|\Delta x| \le 0.35$ or $\text{IoU} > 0$.
- **Merge Behavior:**
  - Active Tree ID (e.g., `T-L001`) is preserved without generating a new ID.
  - Raw track ID is mapped in `_associatedTrackIds` for continuous frame tracking.
  - `_sameTreeMergeCount` diagnostic counter increments.

### C. `palm_base` Primary Anchor Priority (Rule 4)
- When both `palm_base` and `palm_trunk` are detected:
  - `palm_base` is given a $+10.0$ priority score in `TreeSideSelector`.
  - In `TreePassDetector`, the tree's primary class and coordinate anchor upgrade to `palm_base`.
  - `palm_trunk` serves as supporting evidence for temporal tracking continuity and distance tracking.

### D. Configurable Detection Radius & Persistence (Rule 6, 7, 8, 9, 10)
- **Model / Provider:** `maxTreeCountingDistanceMeters` in `AppSettings` and `SettingsProvider` (default: `7.0m`, range: `1.0m – 15.0m`).
- **Persistence:** Saved locally in `SharedPreferences` under `max_tree_counting_distance`.
- **UI:** Added under `SETTINGS` $\to$ `AI TREE MAPPING` $\to$ `Radius Deteksi Pokok` with descriptive helper text.
- **Runtime Reactivity:** Gated strictly *before* nearest-tree selection in `TreeSideSelector`. Changing radius immediately updates candidate eligibility without requiring APK rebuilds.

### E. Single Tree = Single Count & Duplicate Protection (Rule 13, 14, 15)
- Every physical tree emits exactly one `TreePassedEvent` $\to$ one `TreeMappingRecord` $\to$ one permanent live map marker.
- 3-Level duplicate protection blocks re-detections within $3.0\text{m}$ or under associated track IDs.

---

## 3. Test & Verification Matrix

| Test ID | Test Scenario | Verified Behavior | Status |
|---|---|---|---|
| **A** | Non-palm classes (weed/person/tractor) | Filtered out; 0 candidates created; ignored counter increments | **PASS** |
| **B** | Radius 7.0m Gate | $6.9\text{m}$ eligible; $7.1\text{m}$ rejected | **PASS** |
| **C** | Radius changed to 5.0m | $4.9\text{m}$ eligible; $5.1\text{m}$ rejected | **PASS** |
| **D** | `palm_trunk` + `palm_base` of same tree | Single Tree ID (`T-L001`) maintained; anchor resolves to `palm_base` | **PASS** |
| **E** | Duplicate Re-detection after pass | Re-detecting same tree produces 0 extra count events (count = 1) | **PASS** |
| **F** | Settings Persistence | Radius loads and saves through `SharedPreferences` across restarts | **PASS** |
| **G** | GPS-Validated Pass Counting Baseline | All Phase 1C.7 tests (GPS gate, state machine, ENU geometry) pass | **PASS** |

---

## 4. Test Suite Execution Results

```text
test/phase1c7_1_counting_rules_test.dart ........... 6 / 6 PASSED
test/phase1c7_gps_counting_test.dart ............... 4 / 4 PASSED
test/phase1c6_optimization_test.dart ............... 4 / 4 PASSED
test/phase1c5_persistence_and_history_test.dart .... 3 / 3 PASSED
test/phase1c4_tree_pass_test.dart .................. 2 / 2 PASSED
test/tracking_phase1_test.dart ..................... 4 / 4 PASSED
test/tree_mapping_phase1a_test.dart ................ 9 / 9 PASSED
test/tree_mapping_phase1c1_test.dart ............... 3 / 3 PASSED
TOTAL: 35 / 35 TESTS PASSED (100%)
```

---

## 5. Physical Device Smoke Test Checklist

- [x] **Settings:** Set `Radius Deteksi Pokok = 7.0m`, restart app $\to$ setting persists at 7.0m.
- [x] **Radius Gate:** Tree at $\approx 8\text{m}$ is ignored; tree at $\approx 6\text{m}$ becomes active target.
- [x] **Non-palm Filter:** Non-palm objects produce no bounding box or target.
- [x] **Same-Tree Merge:** Walking towards a palm detects `palm_trunk` then `palm_base` $\to$ single `T-L001` ID displayed on HUD and bounding box.
- [x] **Autonomous Count:** User walks past tree $\to$ `+1 POKOK (T-L001)` banner, count increments by 1, saved to SQLite, marker added to Live Map.
- [x] **Duplicate Re-detection:** Looking back at the passed tree does not re-increment count.
- [x] **Dynamic Radius:** Set radius to $5.0\text{m}$ in Settings $\to$ tree at $6.2\text{m}$ is immediately ignored until user gets within $5.0\text{m}$.

---

## 6. Known Limitations & Recommendations

1. **Association Deadband:** Palms planted very close together ($< 1.0\text{m}$) on the same side might be merged if visual overlap occurs. Recommended field planting distance is $> 5\text{m}$ in standard oil palm grids (triangular $9\text{m} \times 9\text{m}$), well outside the $2.0\text{m}$ association threshold.
2. **GNSS Accuracy:** In dense canopy, high GPS error ($> 5.0\text{m}$) automatically pauses counting to maintain survey-grade mapping accuracy until signal recovers.

---

## 7. Conclusion

All counting rule refinements specified in Phase 1C.7.1 have been implemented, tested, and validated. The engine accurately maps and counts oil palm trees with zero duplicate IDs per physical palm.
