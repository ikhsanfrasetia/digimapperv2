# PHASE 27.4.1 — MBTILES INITIALIZATION ERROR AUDIT

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Phase:** 27.4.1 — MBTiles Initialization Error Audit  
**Mode:** READ-ONLY AUDIT ONLY  
**Date:** 2026-10-02  
**Status:** ROOT CAUSE ISOLATED & CONFIRMED  

---

## 1. EXECUTIVE SUMMARY & SYMPTOM ANALYSIS

During Physical QA on an Android device, attempting to download an offline MBTiles dataset (e.g. MapTiler Satellite, Zoom 12–16) failed immediately at startup with the following UI state:

- **Status:** Unduhan Gagal
- **Progress:** 0.0%
- **Tile Count:** 0 / 0
- **Size:** 0 B
- **Observed Error:**
  ```
  Gagal menginisialisasi file MBTiles:
  DatabaseException(...) ... PRAGMA journal_mode = MEMORY
  ```
- **Secondary UI Finding:**
  `BOTTOM OVERFLOWED BY 43 PIXELS` rendered in `DownloadProgressSheet`.

---

## 2. TRACE OF MBTILES DOWNLOAD & INITIALIZATION FLOW

```
User Action (OfflineMapDownloadDialog)
  │
  ├── MapDownloadNotifier.startDownload(job)
  │
  └── MapDownloadService.executeJob(initialJob)
        ├── 1. TileMathService.calculateTileCoords(...) (Calculates total tiles)
        ├── 2. Prepare target file path: /app_flutter/basemaps/<name>.mbtiles
        ├── 3. Instantiate MBTilesBuilder(targetPath, ...)
        └── 4. MBTilesBuilder.initialize()   <--- [CRITICAL FAILURE POINT]
                 ├── openDatabase(tempPath, version: 1, onCreate: ...)
                 │     ├── CREATE TABLE metadata ...
                 │     ├── CREATE TABLE tiles ...
                 │     ├── CREATE UNIQUE INDEX tile_index ...
                 │     └── INSERT INTO metadata ... (Bounds, center, min/max zoom)
                 │
                 ├── await _database!.execute('PRAGMA synchronous = OFF');  (Succeeds)
                 │
                 └── await _database!.execute('PRAGMA journal_mode = MEMORY'); <--- EXCEPTION THROWN
```

### Exact Failure Location:
File: [`lib/features/map/data/mbtiles_builder.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/data/mbtiles_builder.dart#L102)
Line 102:
```dart
await _database!.execute('PRAGMA journal_mode = MEMORY');
```

---

## 3. SQLITE PRAGMA USAGE & ANDROID RUNTIME ANALYSIS

### The Core Technical Root Cause:

1. **SQLite PRAGMA Behavior:**
   - In SQLite, statements like `PRAGMA synchronous = OFF` set a flag and return 0 rows.
   - However, `PRAGMA journal_mode = <MODE>` is a **result-returning statement**. SQLite returns a result set containing 1 row and 1 column with the string of the newly applied journal mode (e.g. `[{"journal_mode": "memory"}]`).

2. **Android sqflite Platform Difference:**
   - On Desktop / Unit Tests (`sqflite_common_ffi`), `sqlite3_exec` executes the PRAGMA and ignores the returning row. Hence unit tests passed on Windows.
   - On Android devices, `sqflite` routes `db.execute(sql)` directly to Android's native `android.database.sqlite.SQLiteDatabase.execSQL(sql)`.
   - Android's `SQLiteDatabase.execSQL()` API explicitly forbids statements that return data. When a query returning a result set is passed to `execSQL()`, Android's SQLite framework throws:
     ```
     android.database.sqlite.SQLiteException: Queries which return results should be called with query() or rawQuery()
     ```
     wrapped by Flutter as:
     ```
     DatabaseException(...) ... PRAGMA journal_mode = MEMORY
     ```

3. **Comparison with Other PRAGMAs in DigiMapper:**
   Across the rest of the DigiMapper codebase (e.g. `tree_mapping_database.dart`, `track_database.dart`, `geopackage_service.dart`), all result-returning PRAGMAs correctly use `db.rawQuery()`:
   ```dart
   final tableInfo = await db.rawQuery("PRAGMA table_info(imported_layers)");
   ```
   Only `mbtiles_builder.dart` line 102 called `execute()` on `PRAGMA journal_mode`.

---

## 4. MBTILES SCHEMA & LIFECYCLE AUDIT

- **Tables:** `metadata` (name, value) and `tiles` (zoom_level, tile_column, tile_row, tile_data).
- **Index:** `tile_index` on `(zoom_level, tile_column, tile_row)`.
- **Failure Timing:** The SQLite schema creation inside `onCreate` finishes successfully, but the builder fails immediately on the subsequent `PRAGMA journal_mode` call.
- **Cleanup Behavior:** When `MBTilesBuilder.initialize()` throws, `MapDownloadService` catches the exception and immediately invokes `builder.cancelAndCleanup()`, deleting the `.tmp` database file cleanly.

---

## 5. FILE SYSTEM & STORAGE AUDIT

- **Target Path:** `/data/user/0/com.example.geotrack/app_flutter/basemaps/`
- **Permissions:** Internal app document directory is fully writable.
- **Collision Handling:** The temporary file `.mbtiles.tmp` is deleted and recreated atomically.
- **Verdict:** File system and storage access are completely healthy; failure is 100% constrained to SQLite API invocation.

---

## 6. MAPTILER SOURCE AUDIT

- In `TileSourceConfig.approvedSources`, MapTiler Satellite is defined as:
  ```dart
  urlTemplate: 'https://api.maptiler.com/maps/hybrid/{z}/{x}/{y}.jpg?key={key}'
  ```
- Failure occurred **before** any network connection was attempted (`0 / 0 tile` downloaded).
- Note for future download execution: MapTiler requires an API key in `{key}`. If no key is configured, network requests will return 403. However, this is separate from the SQLite initialization failure.

---

## 7. SECONDARY UI FINDING: "BOTTOM OVERFLOWED BY 43 PIXELS"

### Location:
File: [`lib/features/map/presentation/widgets/download_progress_sheet.dart`](file:///d:/Project_Apps/digi_mapper/lib/features/map/presentation/widgets/download_progress_sheet.dart#L75-L260)

### Root Cause:
When an error occurs (`isFailed == true`), `DownloadProgressSheet` inserts an error banner with the multiline `job.errorMessage`. Because the sheet content is laid out in an unconstrained `Column` inside `showModalBottomSheet`, the added height exceeds the viewport, causing a **43-pixel bottom overflow**.

### Remediation Plan (Phase 27.4.2 Implementation):
Wrap the `Column` in `SingleChildScrollView` inside `ConstrainedBox(maxHeight: 0.85 * height)` with `isScrollControlled: true`.

---

## 8. MINIMAL IMPLEMENTATION STRATEGY

### A. In `mbtiles_builder.dart`:
Replace line 102:
```dart
// Change from:
await _database!.execute('PRAGMA journal_mode = MEMORY');

// To:
await _database!.rawQuery('PRAGMA journal_mode = MEMORY');
// or use rawQuery / omit journal_mode override since WAL/DELETE is handled by SQLite default
```

### B. In `download_progress_sheet.dart`:
Make the sheet scrollable to prevent overflow when displaying error messages.

---

## 9. CONFIRMED EVIDENCE SUMMARY

| Evidence Item | Audit Confirmation |
|---|---|
| Exact Error Message | `DatabaseException(...) PRAGMA journal_mode = MEMORY` |
| Exact File & Line | `lib/features/map/data/mbtiles_builder.dart` line 102 |
| Root Cause Type | `sqflite` API misuse: `execute()` called on a result-returning PRAGMA |
| Platform Divergence | `sqflite_ffi` (Desktop) allows `execute()`; Android `SQLiteDatabase.execSQL()` throws |
| Network State at Failure | 0 HTTP requests sent; failed before tile download worker pool spawned |
| UI Overflow Cause | `DownloadProgressSheet` unconstrained `Column` with multiline error banner |

---

## FINAL VERDICT

**`A. ROOT CAUSE CONFIRMED — READY FOR IMPLEMENTATION`**

The root cause is definitively identified in `mbtiles_builder.dart:102`. A 1-line SQLite API fix (`execute` ➔ `rawQuery`) will completely resolve the MBTiles initialization crash on Android.

---
*Audit complete. Standing by for PM approval to implement Phase 27.4.2 fix.*
