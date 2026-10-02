# DIGIMAPPER — PRODUCTION SUPPORT & INCIDENT TRIAGE GUIDE

**Application:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Release Version:** `1.0.0+1`  
**Document Purpose:** Standard Operating Procedure for Field Issue Intake, Triage, and Support Governance  

---

## 1. Issue Severity Classification & Response SLA

Production issues encountered during field operations are categorized into five distinct severity tiers:

| Severity | Definition & Impact | Response SLA | Target Resolution SLA |
|:---:|:---|:---:|:---:|
| **P0 — BLOCKER** | Unrecoverable data loss, database corruption, cross-project data leakage, or continuous app crash on startup. | 2 Hours | Emergency Hotfix within 24 Hours |
| **P1 — CRITICAL** | Core operational workflow blocked (inability to save geometry, failure in background tracking, or export failure). | 4 Hours | Hotfix Patch within 48 Hours |
| **P2 — MAJOR** | Major functional degradation with an available manual workaround (e.g. specific attribute type display glitch). | 1 Business Day | Next Scheduled Release Sprint |
| **P3 — MINOR** | Non-blocking functional defect, minor snapping edge-case, or non-critical UI alignment issue. | 2 Business Days | Normal Product Backlog |
| **P4 — COSMETIC** | Visual polish, typo, translation refinement, or ergonomic enhancement suggestion. | 5 Business Days | Backlog Review |

---

## 2. Standard Issue Intake Package

To ensure rapid debugging without requesting sensitive user personal data, all reported field issues must include:

### Required Support Intake Fields:
1. **Application Build Information:**
   - App Version: `1.0.0`
   - Build Number: `1`
   - APK Checksum (SHA-256): `db53c743...`
2. **Device Hardware Information:**
   - Device Model Name (e.g., *Samsung Galaxy Tab Active3 / Xiaomi Redmi Note 12*)
   - Android OS Version (e.g., *Android 13 / API 33*)
   - Available RAM and Internal Storage free space
3. **Operational Context:**
   - Active Module (e.g., *General GIS / Plantation Block / Infrastructure / Tracking / DataHub*)
   - Approximate Feature Count in Project (< 100, 100–1000, 1000+)
   - Network State (*Online / Offline / Airplane Mode*)
4. **Issue Reproduction Sequence:**
   - Step-by-step description of user actions prior to the issue.
   - Expected Result vs. Actual Observed Behavior.
5. **Supporting Diagnostic Evidence:**
   - Screenshot or screen video demonstrating the unexpected behavior.
   - Sample exported file (GeoPackage or Shapefile) that triggered the issue.

---

## 3. Support Governance & Escalation Workflow

```
[Field User / Surveyor Logs Issue]
                |
                v
[Tier 1: Field Support Specialist]
 - Validate reproduction steps
 - Assess severity (P0 - P4)
 - Check if existing workaround exists
                |
       (If P0 / P1 / Unresolved P2)
                |
                v
[Tier 2: Mobile GIS Engineering Team]
 - Root cause analysis in test harness
 - Automated regression test reproduction
 - Implement corrective fix
 - Execute 509 test verification suite
                |
                v
[Tier 3: Release Manager Sign-off]
 - Increment versionCode (e.g. 1.0.1+2)
 - Build & sign hotfix APK
 - Distribute hotfix to affected field units
```
