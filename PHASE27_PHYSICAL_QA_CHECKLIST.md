# PHASE 27 — PHYSICAL QA CHECKLIST
# HYBRID AUTO-SNAPPING & TOPOLOGY ASSISTANCE

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Target Build:** `build/app/outputs/flutter-apk/app-debug.apk`  
**Database Schemas:** `tracks.db` Schema V12, `tree_mapping.db` Schema V2  

---

## Physical QA Scenarios

| ID | Scenario | Verification Procedure | Expected Result |
|:---|:---|:---|:---|
| **QA-01** | Manual Polygon Digitizing | In Polygon Marking mode, toggle `MANUAL`. Tap points near existing features. | Taps place points at exact finger positions without snapping. |
| **QA-02** | Auto-Snap Vertex Attraction | In Polygon Marking mode, toggle `SNAP ON`. Tap within $20\text{ px}$ of an existing block vertex. | Vertex snaps cleanly to the existing vertex with Cyan feedback and haptic pulse. |
| **QA-03** | Auto-Snap Edge Attraction | In Polygon Marking mode, tap within $16\text{ px}$ of a line/polygon segment. | Vertex projects orthogonally onto the edge with Orange feedback. |
| **QA-04** | Polygon Auto-Closure | Digitize 3+ vertices. Tap within $20\text{ px}$ of the starting vertex (START). | Polygon automatically closes to START and updates state to END. |
| **QA-05** | Checkpoint Dragging Snap | Long-press and drag a non-start checkpoint near an existing vertex/edge. | Checkpoint snaps in real-time with visual halo and commits on release. |
| **QA-06** | Polyline Auto-Snapping | Open Measure/Line mode with `SNAP`. Tap near road endpoints/corners. | Line nodes snap seamlessly to existing vertices and intersections. |
| **QA-07** | Shared Block Boundary | In Plantation mode, digitize Block B sharing boundary segments with Block A. | Vertices align perfectly along Block A's edge without gaps. |
| **QA-08** | Gap Prevention | Zoom in closely on adjacent blocks drawn with Auto-Snap. | Zero micro-gaps detected between vertices and shared boundary. |
| **QA-09** | Mode Toggle Mid-Flight | Start a polygon with `SNAP ON`, toggle to `MANUAL`, add a vertex, toggle back. | Mode switches immediately without losing draft checkpoints. |
| **QA-10** | Undo / Redo Integrity | Place snapped checkpoints, press Undo, then add new points. | History rolls back accurately without orphan snap highlights. |
| **QA-11** | Cancel Digitizing | Tap Cancel/Close on HUD during active auto-snapped polygon. | Draft discarded completely, no database records created. |
| **QA-12** | Save Snapped Polygon | Complete and save snapped polygon via `SavePolygonDialog`. | Polygon persisted into SQLite with exact snapped coordinates. |
| **QA-13** | General GIS Compatibility | Switch to General GIS project. Digitize polylines and polygons with Auto-Snap. | Snapping functions identically across General GIS layers. |
| **QA-14** | Plantation Hierarchy Gating | Verify Block snapping within Estate/Afdeling structure. | Snapping operates smoothly alongside Phase 18 hierarchy. |
| **QA-15** | Infrastructure Presets | Snapping road network presets (`Jalan Koleksi` to `Jalan Utama`). | Presets snap cleanly at T-junctions and culvert points. |
| **QA-16** | Spatial Snapping (Phase 20) | Post-save vertex editing with snapping via Geometry Editor. | Phase 20 post-save geometry editor remains 100% operational. |
| **QA-17** | Project Isolation | In Project A, verify no snapping occurs against features in Project B. | Candidate pool strictly respects active project boundary. |
| **QA-18** | Offline Operation | Turn on Airplane Mode. Digitize and snap multiple features. | 100% offline functionality with zero network dependencies. |
| **QA-19** | Cold Restart Persistence | Save snapped features, kill app, relaunch. | Snapped features load from database intact. |
| **QA-20** | Core GIS Regression | Verify GPS tracking, Waypoints, Dynamic Attributes, and DataHub. | Zero regressions across Core GIS toolsets. |
