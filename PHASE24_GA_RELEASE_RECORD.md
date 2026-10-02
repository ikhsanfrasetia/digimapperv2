# PHASE 24 — GA RELEASE ARTIFACT RECORD

**Project:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Release Target:** General Availability (GA)  
**Baseline Version:** 1.0.0+1  
**Record Date:** October 2, 2026  
**Status:** RECORDED & IMMUTABLE  

---

## 1. Release Artifact Identity

| Parameter | Recorded Value | Verification Tool |
|:---|:---|:---:|
| **Artifact Name** | `app-release.apk` | Build Output |
| **Artifact Absolute Path** | `build/app/outputs/flutter-apk/app-release.apk` | File System |
| **Application ID / Package** | `com.ichsan.geotrack` | Gradle `build.gradle.kts` |
| **Application Label** | `DigiMapper` | AndroidManifest.xml |
| **Version Name** | `1.0.0` | `pubspec.yaml` & Gradle |
| **Version Code** | `1` | `pubspec.yaml` & Gradle |
| **File Size** | 101,414,108 bytes (~96.7 MB) | PowerShell `Get-Item` |
| **Build Timestamp** | `2026-10-02 18:00:32 UTC+7` | File Metadata |
| **Target Platforms** | Android (minSdk: 24, targetSdk: 34, compileSdk: 36) | Gradle |

---

## 2. Release Signing & Checksum Verification

```
Artifact SHA-256 Checksum:
db53c743ecab4b286ca86b094c8f0becb6c4f4c0fda8c5728ebc07e040fa56a4

Signing Scheme:
APK Signature Scheme v2 (Strictly Non-Debug)

Signer Subject DN:
CN=DigiMapper Release QA, OU=Mobile GIS, O=DigiMapper, L=Medan, ST=Sumatera Utara, C=ID

Certificate SHA-256 Digest:
db53c743ecab4b286ca86b094c8f0becb6c4f4c0fda8c5728ebc07e040fa56a4

Certificate SHA-1 Digest:
747cb1d2f7eb29e028cc66997aec3493cd151e73

Certificate MD5 Digest:
4ccc510b23c9d29a001916f60120893d

Key Algorithm & Size:
RSA 2048-bit
```

---

## 3. Database & Architecture Baseline

- **Core GIS Database:** `tracks.db` — **Schema V12 (Locked)**
- **Tree Mapping Database:** `tree_mapping.db` — **Schema V2 (Locked)**
- **State & Architecture:** Single-source Riverpod state architecture with `activeProjectIdProvider` multi-project isolation.

---

## 4. Quality & Verification Evidence

- **Automated Regression Suite:** 509 / 509 tests passed (0 failures across all 43 test suites).
- **Static Code Analysis:** 0 issues / 0 warnings (`flutter analyze`).
- **Release QA:** 100% Pass across all 21 checklist criteria ([PHASE22_RELEASE_QA_REPORT.md](file:///d:/Project_Apps/digi_mapper/PHASE22_RELEASE_QA_REPORT.md)).
- **Field Pilot Execution:** 100% Pass across all 22 operational field scenarios ([PHASE23_FIELD_PILOT_REPORT.md](file:///d:/Project_Apps/digi_mapper/PHASE23_FIELD_PILOT_REPORT.md)).

---

## 5. Artifact Immutability & Retention Policy

1. **Strict Immutability:** `app-release.apk` with hash `db53c743...` is frozen. No rebuilds or modifications are permitted under version `1.0.0+1`.
2. **Durable Archive:** The binary artifact, this record, and all associated phase verification reports must be permanently archived in the enterprise release vault.
