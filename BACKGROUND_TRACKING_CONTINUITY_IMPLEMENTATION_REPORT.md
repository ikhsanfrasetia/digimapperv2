# DigiMapper — Background Tracking Continuity & Polyline Reconstruction Implementation Report

**Product:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Feature:** Background Tracking Continuity & Polyline Reconstruction  
**Status:** IMPLEMENTATION COMPLETE — READY FOR PHYSICAL QA  
**Date:** October 2026  

---

## 1. Problem

During physical QA of background GPS tracking, when the smartphone screen turned off (device locked/idle):
- GPS tracking continued recording data in the background service.
- However, when the user unlocked the device or viewed the track on the Map Canvas, the polyline appeared as a **straight chord connecting the last point before sleep directly to the first point after wake-up**.
- Intermediate curves, turns, and movements traversed during the idle period were completely ignored on the live canvas.

---

## 2. Root Cause

1. **IPC Stream Disconnection During Device Sleep:** When the screen turned off, the Android OS suspended the main Flutter UI isolate to save battery. Location broadcast events (`service.invoke('update', {'new_point': ...})`) emitted by the background isolate were not queued or delivered to the sleeping UI isolate.
2. **In-Memory Tracking State Desynchronization:** `TrackingStatsNotifier` (`trackingStatsProvider`) stored track points exclusively in an in-memory `List<TrackPoint>`.
3. **Absence of SQLite Resynchronization on Resume:** When the screen woke up, `TrackingStatsNotifier` never queried the SQLite database (`track_points` in `tracks.db`). When the next live point arrived after wake-up, it was appended directly to the pre-sleep in-memory list (e.g., `[P5, P50]`).
4. **Unflushed Buffer Points:** Points accumulated in the background service's memory buffer (`pointBuffer`) were only flushed to SQLite every 20 points, leaving the latest points unpersisted until a batch threshold was reached.

---

## 3. Changes Implemented

| File Path | Description of Changes |
| :--- | :--- |
| [`lib/features/tracking/domain/services/background_tracking_service.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/tracking/domain/services/background_tracking_service.dart) | 1. Added `BackgroundTrackingService.requestFlush()` to trigger eager SQLite writes.<br>2. Added eager `await flushBuffer()` on `get_status`, `flush_buffer`, and `resync_request` event handlers. |
| [`lib/features/tracking/domain/providers/tracking_providers.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/tracking/domain/providers/tracking_providers.dart) | 1. Implemented `resyncPointsFromDatabase([int? targetTrackId])` to hydrate `state.points` from SQLite.<br>2. Implemented lightweight desync detection in `_updateSubscription` (gaps where `pointCount > state.points.length + 1` or empty initial state).<br>3. Implemented timestamp-based deduplication and race-condition-safe merging.<br>4. Added mutex/completer protection against concurrent duplicate resync operations. |
| [`lib/features/map/presentation/screens/map_screen.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/screens/map_screen.dart) | Added `WidgetsBindingObserver` to `_MapScreenState` so that on `AppLifecycleState.resumed`, if tracking is active, it triggers `ref.read(trackingStatsProvider.notifier).resyncPointsFromDatabase()`. |
| [`test/phase16_background_tracking_continuity_test.dart`](file:///d:/Project_Apps/digi_mapper/test/phase16_background_tracking_continuity_test.dart) | Created comprehensive 20-test automated suite covering background recording, IPC drops, SQLite hydration, deduplication, timestamp sorting, lifecycle resume, and curve reconstruction. |

---

## 4. Data Flow Before vs. After

### Before (Defective Flow)

```
[Screen ON]  Point 1 -> Point 2 -> Point 3 -> Point 4 -> Point 5
                                                             │
════════════════════════ SCREEN OFF (IDLE) ══════════════════╡ (UI Isolate Asleep)
  Background writes P6..P49 to SQLite                         │ IPC events dropped
═════════════════════════════════════════════════════════════╡
                                                             ▼
[Screen ON]  Point 5 ──────────────────────────────────> Point 50 -> Point 51
                               (STRAIGHT CHORD)
```

### After (Implemented Resilient Flow)

```
[Screen ON]  Point 1 -> Point 2 -> Point 3 -> Point 4 -> Point 5
                                                             │
════════════════════════ SCREEN OFF (IDLE) ══════════════════╡ (UI Isolate Asleep)
  Background writes P6..P49 to SQLite                         │ IPC events dropped
═════════════════════════════════════════════════════════════╡
                                                             ▼
[Screen ON / Resume]
  1. Trigger Flush Request -> Background Service writes pointBuffer -> SQLite
  2. TrackingStatsNotifier queries SQLite: SELECT * FROM track_points ORDER BY timestamp ASC
  3. Hydrates state.points with [P1, P2, P3 ... P49]
  4. Merges live P50
  
[Map Canvas] Point 1 -> P2 -> ... -> P5 -> P6 -> ... -> P49 -> P50 -> P51
                               (CONTINUOUS CURVED TRACK)
```

---

## 5. Resync Mechanism & Race Safety

When `resyncPointsFromDatabase(trackId)` is executed:
1. **Concurrency Lock:** Checked via `_isResyncing` and `_activeResyncFuture` to merge simultaneous triggers (e.g. lifecycle resume + gap detection event) into a single atomic execution.
2. **Eager Flush:** Invokes `BackgroundTrackingService.requestFlush()` to ensure any pending in-memory `pointBuffer` in the background isolate is committed to SQLite.
3. **Database Retrieval:** Queries `TrackDatabase.instance.getPointsForTrack(trackId)` sorted chronologically (`ORDER BY timestamp ASC`).
4. **Deduplication & Stream Reconciliation:** Merges persisted points with any points currently in memory or arriving during query execution using a compound key:
   `"${lat.toStringAsFixed(7)}_${lon.toStringAsFixed(7)}_${timestamp.millisecondsSinceEpoch}"`
5. **State Update:** Updates `TrackingStats.points` and `pointCount`, triggering `PolylineLayer` in `MapScreen` to paint the full, smooth curve.

---

## 6. Project & Session Isolation

- All track operations strictly enforce `activeProjectId` and `trackId` namespaces.
- `resyncPointsFromDatabase(trackId)` operates specifically on the active session ID, preventing cross-project or cross-track contamination.
- Project switching retains the safety interlocks implemented in Phase 2.

---

## 7. Automated Test Results

### Phase 16 Test Suite (`test/phase16_background_tracking_continuity_test.dart`)

```
01. Tracking state initializes correctly ................................. [PASS]
02. Live point append works while screen active ........................... [PASS]
03. Background points persisted to SQLite ................................ [PASS]
04. UI state simulates losing IPC points during device sleep ............. [PASS]
05. SQLite contains intermediate points recorded during sleep ............ [PASS]
06. resyncPointsFromDatabase restores all missing points ................. [PASS]
07. No duplicate points after resync ..................................... [PASS]
08. Point order preserved strictly by timestamp .......................... [PASS]
09. Track identity preserved during resync ............................... [PASS]
10. Project identity preserved across tracks ............................. [PASS]
11. Resume triggers resync safely ........................................ [PASS]
12. Duplicate concurrent resync calls merged without race condition ...... [PASS]
13. New point arriving during resync is not lost ......................... [PASS]
14. Active polyline contains all restored points .......................... [PASS]
15. Historical track contains identical point sequence as active track ... [PASS]
16. Screen OFF -> ON scenario reproduces curved path without chord ....... [PASS]
17. Complete route polyline reconstructed from database points ........... [PASS]
18. Resync exits safely when no active track ............................. [PASS]
19. Retain existing safe state if query returns empty .................... [PASS]
20. Background service unavailable: safe fallback to SQLite .............. [PASS]

Result: 20 / 20 Tests Passed (100% PASS)
```

---

## 8. Full Regression Suite Results

| Test Suite | Total Tests | Result | Status |
| :--- | :---: | :---: | :---: |
| **Phase 16 (Background Tracking Continuity)** | 20 | 20 Passed | **100% PASS** |
| **Phase 15 (Automatic Persistent Basemap Cache)** | 23 | 23 Passed | **100% PASS** |
| **Phase 14 (Offline Map Download & Downloader)** | 13 | 13 Passed | **100% PASS** |
| **Phase 13 (Offline Basemap MBTiles)** | 10 | 10 Passed | **100% PASS** |
| **Combined Total** | **66** | **66 Passed** | **100% PASS** |

- **`flutter analyze`:** `0 errors` (clean compilation).
- **`flutter build apk --debug`:** `√ Built build\app\outputs\flutter-apk\app-debug.apk` (`80.3s`, Exit Code 0).

---

## 9. Physical QA Checklist

> [!NOTE]
> Physical QA must be conducted on an actual physical Android smartphone in an open field setting.

| Step | Scenario | Procedure | Expected Result | Verified |
| :--- | :--- | :--- | :--- | :--- |
| **01** | Start Active Tracking | Open Map Canvas $\rightarrow$ Tap Start Track. Walk 20m straight. | Live blue polyline follows user position smoothly. | [ ] |
| **02** | Screen OFF / Sleep | Turn **Screen OFF** (phone locked). Walk a curved path with at least 3 distinct $90^\circ$ turns for 100 meters. | Device is idle; foreground notification indicates recording. | [ ] |
| **03** | Screen ON / Wake | Turn **Screen ON** and unlock device while still walking. | Map Canvas reloads within milliseconds; polyline displays all 3 turns with **zero straight chords**. | [ ] |
| **04** | Extended Idle Test | Turn Screen OFF for 2–3 minutes while walking. Unlock phone. | Entire walked route is completely hydrated and visible. | [ ] |
| **05** | Stop Tracking | Tap Stop Track $\rightarrow$ Open Track History $\rightarrow$ Tap "View on Map". | Historical track displays exact same curved geometry. | [ ] |
| **06** | App Reopening | Start tracking $\rightarrow$ Lock phone $\rightarrow$ Walk $\rightarrow$ Force close app $\rightarrow$ Reopen app. | Active track session re-attaches and restores all points from SQLite. | [ ] |

---

## 10. Final Status

**IMPLEMENTATION COMPLETE — READY FOR PHYSICAL QA**
