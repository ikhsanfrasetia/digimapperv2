# DIGIMAPPER — BACKUP & DISASTER RECOVERY GUIDE

**Application:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Release Version:** `1.0.0+1`  
**Architecture:** 100% Offline-First / Zero Cloud Backend  
**Document Purpose:** Standard Operating Procedure for Safeguarding and Restoring Spatial Field Data  

---

## 1. Architectural Backup Principle

DigiMapper operates completely offline with internal SQLite storage (`tracks.db` and `tree_mapping.db`) stored in Android's private app directory (`/data/data/com.ichsan.geotrack/databases/`).

Because direct file access to `/data/data/` is restricted by Android security, **Vector Dataset Export** is the officially supported and verified operational backup and recovery mechanism.

---

## 2. Standard Field Backup Procedure

Surveyors and field supervisors must perform an export at the end of each field survey session or prior to any device upgrade:

### Step-by-Step Backup:
1. Open DigiMapper and switch to the **Active Project** you wish to backup.
2. Navigate to **DataHub** &rarr; tap the **Export** action button.
3. Select **GeoPackage (.gpkg)** as the primary backup format (recommended for full attribute fidelity) or **Shapefile (.zip)**.
4. Select layers to include:
   - Points / Waypoints
   - Polylines & Infrastructure
   - Polygons & Plantation Blocks
   - GPS Tracks
5. Tap **Export Project Data**.
6. The resulting file is saved to the public shared folder:  
   `Internal Storage/DigiMapper/exports/<project_name>_<timestamp>.gpkg`
7. Copy the exported `.gpkg` or `.zip` file from the device to an external laptop, USB OTG drive, or central office storage.

---

## 3. Disaster Recovery & Data Restoration

In the event of device loss, hardware damage, or a fresh device replacement:

### Step-by-Step Restoration:
1. Install DigiMapper `app-release.apk` on the new/replacement device.
2. Launch DigiMapper &rarr; navigate to **Project Manager** &rarr; tap **+ Create Project**.
3. Name the new project (e.g. `Estate Sentral - Restored`).
4. Copy the backup `.gpkg` or `.zip` Shapefile to the device storage.
5. In DigiMapper, open **DataHub** &rarr; tap **Import**.
6. Browse and select the backup file (`.gpkg` or `.zip`).
7. Confirm the import &rarr; DigiMapper will ingest all geometry features, layer styles, and dynamic attributes into the project database.
8. Open the **Map Screen** &rarr; verify all parcels, infrastructure, and waypoints are fully restored.

---

## 4. Routine Data Hygiene & Best Practices

| Frequency | Action | Recommended Format |
|:---|:---|:---|
| **Daily (Post-Survey)** | Export active project to device exports directory. | GeoPackage (`.gpkg`) |
| **Weekly (Office Camp)** | Offload all `DigiMapper/exports` to PC / server. | USB Cable / OTG Drive |
| **Pre-Upgrade** | Full export of all projects before updating APK. | GeoPackage (`.gpkg`) + Shapefile (`.zip`) |
| **Pre-Uninstall** | Mandatory full export (uninstall deletes SQLite DB). | GeoPackage (`.gpkg`) |
