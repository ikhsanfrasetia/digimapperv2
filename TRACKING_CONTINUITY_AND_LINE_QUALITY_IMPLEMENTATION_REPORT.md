# IMPLEMENTATION REPORT: TRACKING CONTINUITY + TRACK LINE QUALITY

**Product:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Date:** October 2, 2026  
**Status:** IMPLEMENTATION COMPLETE — READY FOR COMBINED PHYSICAL QA  

---

## 1. Problem
In field operations and physical QA testing of DigiMapper, two related tracking issues were identified:
1. **Background Tracking Continuity Gap:** When tracking in the background with the screen turned off or the phone idle, intermediate GPS points were persisted to SQLite by the background isolate. However, because the UI isolate missed IPC events during deep sleep, the in-memory `TrackingStats` failed to retain them. When the screen turned back on, the UI connected the pre-sleep point directly to the post-wake point with a straight chord, skipping all turns and curves made during sleep.
2. **Track Quality / GPS Jumps & Spikes:** Real-world GPS noise (especially under dense plantation canopies, near tall buildings, or during satellite constellation shifts) causes isolated single-point spikes, impossible speed jumps, and degraded accuracy points that distorted the live and historical polyline visualization.

---

## 2. Root Cause Analysis

### Background Continuity
- The background service recorded points into SQLite correctly in batches.
- The UI isolate in Flutter is suspended when the device sleeps, dropping incoming IPC broadcasts.
- `TrackingStatsNotifier` only maintained in-memory state without a synchronization mechanism from SQLite upon application resume / wake-up.
- As a result, points recorded during sleep existed in the database but were missing from the active polyline state in RAM.

### Track Quality
- Points received directly from GPS were rendered directly to `PolylineLayer` without an intermediate validation and anomaly filtering stage.
- Raw GPS spikes (e.g. bouncing 50–100m away and returning within 1 second) caused jagged spiderweb lines on the map.

---

## 3. Continuity Implementation (Part A & E)
To ensure seamless background continuity without modifying the database schema or GPS engine:
1. **Resume Resynchronization (`resyncPointsFromDatabase`):**
   - Added in `lib/features/tracking/domain/providers/tracking_providers.dart`.
   - When the app transitions to `AppLifecycleState.resumed` (observed via `WidgetsBindingObserver` in `map_screen.dart`), `resyncPointsFromDatabase(activeTrackId)` is triggered.
   - It issues an eager IPC buffer flush (`requestFlush()`) to `BackgroundTrackingService`, queries all points from `TrackDatabase`, sorts strictly by `timestamp`, deduplicates existing points, and populates the complete point history.
2. **Gap Detection & Race-Condition Safe Ingestion:**
   - In `TrackingStatsNotifier.addPoint()`, if the point delta or point count indicates a desync with the database, an automatic silent resync is scheduled.
   - Concurrent resync requests are coalesced (`_isResyncing` lock) to prevent UI jitter or race conditions.
3. **Buffer Flush (`requestFlush`):**
   - Added in `lib/features/tracking/domain/services/background_tracking_service.dart`.
   - Forces the background isolate to write any pending buffered points immediately to SQLite on status queries or explicit resync events.

---

## 4. Track Quality Implementation (Part B & C)
A dedicated track quality processing layer was implemented:
- **`TrackQualityEngine`** (`lib/features/tracking/domain/services/track_quality_engine.dart`):
  - Evaluates reconstructed track points in chronological order.
  - Implements a conservative multi-stage filter:
    1. **Single Point Validation:** Checks for valid lat/lng boundaries, non-NaN/non-Infinite values, and accuracy thresholds (`accuracy <= 35.0m`).
    2. **Isolated Spike Detection (3-Point Triangle Angle Filter):** Uses the Law of Cosines to calculate the rebound angle at point $B$ between $A \rightarrow B \rightarrow C$. If the excursion distance is $\ge 20\text{m}$ and the interior angle is $\le 30^\circ$ (acute bounce-back), point $B$ is flagged as an isolated spike and excluded.
    3. **Kinematic Velocity & Transition Plausibility:** Rejects impossible jumps ($> 150\text{m}$ in $< 2.5\text{s}$) or speeds exceeding $40\text{m/s}$ ($144\text{km/h}$) unless substantiated by consecutive subsequent points (lookahead re-anchoring).
  - **No Aggressive Smoothing:** Does NOT apply Douglas-Peucker or destructive Kalman filtering that would distort real survey turns or short movements (1m–5m).

---

## 5. Raw vs Clean Architecture (Part D & G)

```
┌────────────────────────────────────────────────────────┐
│                   GPS Receiver                         │
└──────────────────────────┬─────────────────────────────┘
                           │
                           ▼
┌────────────────────────────────────────────────────────┐
│             Background Service / SQLite                │
│    (RAW TRACK POINTS — PERSISTENT & NEVER MUTATED)     │
└──────────────────────────┬─────────────────────────────┘
                           │
                 App Resume / Live Flow
                           │
                           ▼
┌────────────────────────────────────────────────────────┐
│            Complete Track Points in Memory             │
└──────────────────────────┬─────────────────────────────┘
                           │
                           ▼
┌────────────────────────────────────────────────────────┐
│                  TrackQualityEngine                    │
│    (Filters Spikes, Speed Jumps, Accuracy Drops)       │
└──────────────────────────┬─────────────────────────────┘
                           │
                           ▼
┌────────────────────────────────────────────────────────┐
│                      Clean Track                       │
│    (Active cleanPolyline & History cleanPolyline)      │
└──────────────────────────┬─────────────────────────────┘
                           │
                           ▼
┌────────────────────────────────────────────────────────┐
│            Map Canvas Visualization (UI)               │
└────────────────────────────────────────────────────────┘
```

- **Raw Data Integrity:** The `tracks.db` database and `track_points` table schema remain 100% unchanged. Raw GPS data is preserved intact for audits and future exports.
- **Unified Clean Representation:** Active live tracking (`TrackingStats.cleanPolyline`) and Historical track review (`TrackQualityEngine.instance.cleanPolyline(viewedTrack.points)`) both derive polyline paths through the identical engine, guaranteeing visual consistency between active and completed tracks.

---

## 6. Algorithms & Rules Summary
1. **Accuracy Filter:** `p.accuracy <= 35.0 meters`.
2. **Maximum Survey Speed:** `speed <= 40.0 m/s` (144 km/h) for distances $> 25\text{m}$.
3. **Acute Spike Detection:**
   $$\cos(B) = \frac{d_{AB}^2 + d_{BC}^2 - d_{AC}^2}{2 \cdot d_{AB} \cdot d_{BC}}$$
   $$\text{Angle } B \le 30^\circ \quad\text{and}\quad d_{AB} \ge 20\text{m} \quad\text{and}\quad d_{BC} \ge 20\text{m} \quad\text{and}\quad d_{AC} \le 0.4 \cdot (d_{AB} + d_{BC})$$
4. **Legitimate Movement Preservation:** Movements $\ge 1\text{m}$ at walking pace and $90^\circ$ turns are fully preserved without distortion.

---

## 7. Files Changed / Created

| File | Status | Description |
|---|---|---|
| `lib/features/tracking/domain/services/track_quality_engine.dart` | **Created** | Core track quality processing layer, spike filter, velocity check, and clean polyline generator. |
| `lib/features/tracking/domain/providers/tracking_providers.dart` | **Modified** | Added `cleanPoints` and `cleanPolyline` getters, database resynchronization (`resyncPointsFromDatabase`), deduplication, and gap detection. |
| `lib/features/tracking/domain/services/background_tracking_service.dart` | **Modified** | Added `requestFlush()` method and eager buffer flush handling on status queries. |
| `lib/features/map/presentation/screens/map_screen.dart` | **Modified** | Integrated `WidgetsBindingObserver` lifecycle resume handler, rendered `cleanPolyline` for active tracking and historical tracks. |
| `test/phase17_tracking_continuity_and_quality_test.dart` | **Created** | Comprehensive 23-scenario test suite covering continuity, quality filters, raw immutability, and combined resume scenarios. |
| `test/phase16_background_tracking_continuity_test.dart` | **Maintained** | Cleaned imports; all 20 Phase 16 continuity tests pass. |

---

## 8. Test Execution Results (Phase 17 Test Suite)

Command executed: `flutter test test/phase17_tracking_continuity_and_quality_test.dart`

```
00:00 +0: loading D:/Project_Apps/digi_mapper/test/phase17_tracking_continuity_and_quality_test.dart
00:00 +1: Phase 17 — Tracking Continuity & Track Line Quality Tests 01. Background points persist into SQLite correctly
00:00 +2: Phase 17 — Tracking Continuity & Track Line Quality Tests 02. IPC gap simulated during sleep
00:00 +3: Phase 17 — Tracking Continuity & Track Line Quality Tests 03. Resume resync restores all intermediate points from SQLite
00:00 +4: Phase 17 — Tracking Continuity & Track Line Quality Tests 04. No intermediate point loss during background tracking session
00:00 +5: Phase 17 — Tracking Continuity & Track Line Quality Tests 05. No duplicate points created after resync
00:00 +6: Phase 17 — Tracking Continuity & Track Line Quality Tests 06. Correct timestamp order maintained after reconciliation
00:00 +7: Phase 17 — Tracking Continuity & Track Line Quality Tests 07. Complete polyline reconstruction represents entire walked path
00:00 +8: Phase 17 — Tracking Continuity & Track Line Quality Tests 08. Historical / live polyline consistency guaranteed
00:00 +9: Phase 17 — Tracking Continuity & Track Line Quality Tests 09. Normal survey points remain completely valid
00:00 +10: Phase 17 — Tracking Continuity & Track Line Quality Tests 10. Isolated GPS spike is detected and excluded from clean polyline
00:00 +11: Phase 17 — Tracking Continuity & Track Line Quality Tests 11. Unreasonable jump is detected and filtered
00:00 +12: Phase 17 — Tracking Continuity & Track Line Quality Tests 12. Abnormal impossible speed is rejected
00:00 +13: Phase 17 — Tracking Continuity & Track Line Quality Tests 13. Accuracy degradation above maxAcceptedAccuracy is handled
00:00 +14: Phase 17 — Tracking Continuity & Track Line Quality Tests 14. Normal turning movement is NOT rejected
00:00 +15: Phase 17 — Tracking Continuity & Track Line Quality Tests 15. Short legitimate movement (1m to 5m) is NOT rejected
00:00 +16: Phase 17 — Tracking Continuity & Track Line Quality Tests 16. Consecutive valid points remain continuous
00:00 +17: Phase 17 — Tracking Continuity & Track Line Quality Tests 17. Raw track in SQLite remains strictly unchanged after quality filtering
00:00 +18: Phase 17 — Tracking Continuity & Track Line Quality Tests 18. Clean track differs from raw only where quality rules require
00:00 +19: Phase 17 — Tracking Continuity & Track Line Quality Tests 19. Source data can regenerate clean track reproducibly at any time
00:00 +20: Phase 17 — Tracking Continuity & Track Line Quality Tests 20. Background track with turns + resume restores complete curve
00:00 +21: Phase 17 — Tracking Continuity & Track Line Quality Tests 21. Background track with GPS anomaly is cleaned upon resume
00:00 +22: Phase 17 — Tracking Continuity & Track Line Quality Tests 22. Resume + anomaly cleanup produces seamless clean track
00:00 +23: Phase 17 — Tracking Continuity & Track Line Quality Tests 23. Historical rendering equals live clean rendering identically
00:00 +23: All tests passed!
```

---

## 9. Regression Verification
- **Phase 16 Background Tracking Continuity:** 20/20 passed (`flutter test test/phase16_background_tracking_continuity_test.dart`).
- **Phase 1 Tracking Core:** 4/4 passed (`flutter test test/tracking_phase1_test.dart`).
- **Phase 13 Offline Basemap:** Passed.
- **Phase 14 Offline Map Download:** Passed.
- **Phase 15 Tile Cache & Offline Fallback:** Passed.
- **Project Isolation & Database Migrations:** Intact.
- **Map Canvas & GIS Layers:** Verified independent.

---

## 10. Code Quality Analysis
- `flutter analyze` verified: Zero errors or breaking issues in modified tracking code.
- Unused imports cleaned up.

---

## 11. APK Build Verification
- **Command:** `flutter build apk --debug`
- **Result:** `√ Built build\app\outputs\flutter-apk\app-debug.apk (30.5s)`
- **Artifact:** Ready for physical device testing.

---

## 12. Combined Physical QA Checklist

| Step | Action | Expected Behavior | Verification Item |
|---|---|---|---|
| 1 | Launch DigiMapper & Select Project | Map Canvas loads with Basemap & GPS indicator | Baseline Ready |
| 2 | Start Active Tracking | Status shows `Recording`, stats HUD active | Tracking Session Active |
| 3 | Walk approx 20 meters | Polyline draws smoothly on Map Canvas | Initial Line Valid |
| 4 | Screen OFF / Lock Device | App goes to background; background service remains running | Sleep State |
| 5 | Walk route with $\ge 3$ distinct turns | Background service writes intermediate points to SQLite | Background Recording |
| 6 | Keep Screen OFF for 1–2 minutes | Device enters deep idle | Idle State |
| 7 | Continue walking & Turn Screen ON | App resumes; `resyncPointsFromDatabase` fires | Resume Sync |
| 8 | Walk another 20 meters | New live points append cleanly to restored track | Live Transition |
| 9 | Observe Map Canvas Live Track | All turns during screen-off are fully rendered; **NO direct straight chord** | **Continuity Verified** |
| 10 | Inspect GPS noise / spikes | Isolated spikes/drift do not show jagged excursions | **Line Quality Verified** |
| 11 | Stop Tracking & Save | Track saved to SQLite | Persistence Confirmed |
| 12 | Open Track History & View Track | Historical polyline matches active clean polyline identically | **Historical Parity Verified** |

---

## 13. Known Limitations
- **Tunnel / Zero Satellites:** Extended periods in zero-signal environments (e.g. underground or long tunnels) will record no points in SQLite; when exiting, a gap is legitimate and will not be artificially interpolated.
- **Map Matching:** Snapping to physical roads or plantation blocks is deliberately not included in this phase and remains a separate future enhancement.

---

## FINAL STATUS

**IMPLEMENTATION COMPLETE — READY FOR COMBINED PHYSICAL QA**
