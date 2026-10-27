# DIGIMAPPER — PRODUCTION ROLLBACK & HOTFIX PROCEDURE

**Application:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Release Version:** `1.0.0+1`  
**Document Purpose:** Standard Operating Procedure for Executing Emergency Rollback and Hotfix Release Cycles  

---

## 1. Rollback Trigger Criteria

An emergency rollback or release hold is triggered when any of the following conditions occur post-GA distribution:
1. **Critical P0 Blocker:** Widespread application crash on launch affecting > 5% of field devices.
2. **Data Integrity Violation:** Irreversible corruption of SQLite databases (`tracks.db` / `tree_mapping.db`).
3. **Security / Signing Breach:** Discovery of an unauthorized or compromised signing key.

---

## 2. Emergency Operational Rollback Procedure

Because Android prevents direct package downgrading (installing an APK with a lower `versionCode` over a higher `versionCode` without uninstallation), direct file downgrades must follow this protocol:

### Step 1: Immediate Distribution Halt
- **Action:** Release Manager immediately suspends active distribution of the affected APK build across all deployment channels.

### Step 2: Field Data Preservation (Mandatory)
- **Action:** Instruct field operators to perform an immediate **GeoPackage Export** of all active project data (`DataHub` &rarr; `Export Project Data` &rarr; `GeoPackage`).
- **Destination:** Verify the `.gpkg` file exists in `Internal Storage/DigiMapper/exports/`.

### Step 3: Fast-Forward Hotfix (Preferred Industry Standard)
Rather than forcing a manual uninstall/reinstall cycle across the fleet, the engineering team executes a fast-forward patch:
1. Fix the targeted defect on a dedicated hotfix branch.
2. Increment version: `version: 1.0.1+2` (`versionName = 1.0.1`, `versionCode = 2`).
3. Run full automated regression (`flutter test --concurrency=1` &rarr; 509 tests).
4. Build signed hotfix APK with identical release keystore.
5. Distribute hotfix APK &rarr; devices perform a clean in-place update without data loss.

### Step 4: Clean Reinstall Rollback (Alternative / Extreme Scenarios)
If an immediate rollback to an older baseline (e.g. `v0.9.x`) is unavoidable:
1. Confirm all local field data has been exported to external storage.
2. Uninstall the defective DigiMapper app.
3. Install the previous verified baseline APK.
4. Import the backup `.gpkg` file into a new project to restore surveying records.

---

## 3. Governance Authority & Decision Ownership

- **Rollback Decision Authority:** `OWNER = TBD` (Designated Release Manager / Product Owner).
- **Technical Hotfix Lead:** Lead Mobile Architect.
- **Verification Authority:** QA Lead.
