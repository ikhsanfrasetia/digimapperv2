# DIGIMAPPER — INSTALLATION & DISTRIBUTION GUIDE

**Application:** DigiMapper — Offline Mobile GIS & Field Mapping  
**Release Version:** `1.0.0+1`  
**Target Platform:** Android (API 24+)  
**Document Purpose:** Standard Operating Procedure for Deploying and Installing DigiMapper  

---

## 1. Supported Android Baseline

DigiMapper supports Android devices running:
- **Minimum OS Version:** Android 7.0 (API Level 24, Nougat)
- **Target OS Version:** Android 14.0 (API Level 34, Upside Down Cake)
- **Supported Architecture:** ARM64 (`arm64-v8a`), ARM32 (`armeabi-v7a`), x86_64

---

## 2. Release Artifact Verification

Before installing on field devices, verify the integrity and authentic digital signature of the release binary:

### 2.1 File Name & Path
- **File Name:** `app-release.apk`
- **Standard Size:** 101,414,108 bytes (~96.7 MB)

### 2.2 SHA-256 Checksum Validation
Run in Windows PowerShell:
```powershell
Get-FileHash -Algorithm SHA256 app-release.apk
```
*Expected Output:*
```
db53c743ecab4b286ca86b094c8f0becb6c4f4c0fda8c5728ebc07e040fa56a4
```

### 2.3 Android Signature Verification
Using Android SDK build-tools `apksigner`:
```bash
apksigner verify --verbose --print-certs app-release.apk
```
*Verify that Signer DN equals:*
```
CN=DigiMapper Release QA, OU=Mobile GIS, O=DigiMapper, L=Medan, ST=Sumatera Utara, C=ID
```

---

## 3. Fresh Installation Procedure

### Step 1: Enable Unknown Sources / Sideloading
1. Open Android **Settings** &rarr; **Security** (or **Apps & notifications**).
2. Enable **Install unknown apps** for your file manager, browser, or USB transfer utility.

### Step 2: Transfer & Install APK
1. Copy `app-release.apk` to device storage via USB cable, OTG flash drive, or enterprise MDM.
2. Tap `app-release.apk` in the device file manager.
3. Select **Install**.

### Step 3: Grant Runtime Permissions on First Launch
Upon first launch, DigiMapper will request:
1. **Location Permission:** Select **While using the app** (and **Allow all the time** when prompted for Background Tracking).
2. **Camera Permission:** Select **While using the app** (required for photo attachments and AI Tree Mapping).
3. **Notification Permission:** Select **Allow** (required for background tracking persistent status banner).

---

## 4. Application Upgrade Procedure

### 4.1 In-Place Upgrade
To update an existing installation without losing data:
1. Ensure the new APK is signed with the **identical release signing certificate**.
2. Tap the new `app-release.apk` and tap **Update**.
3. Launch DigiMapper &rarr; SQLite migrations execute automatically, preserving all existing projects, tracks, and layers.

> [!CAUTION]
> **Signature Mismatch:** If the new APK is signed with a different key, Android will throw `App not installed as package conflicts with an existing package`. Do NOT uninstall the old app without first executing a full vector export to prevent local data loss!

---

## 5. Post-Installation Device Optimization

To ensure uninterrupted GPS background tracking during long field surveys:
1. Go to Android **Settings** &rarr; **Apps** &rarr; **DigiMapper** &rarr; **Battery**.
2. Change setting from *Optimized* to **Unrestricted** (or *Don't optimize*).
3. Lock DigiMapper in the Android Recent Apps / Multitasking tray (if supported by device OEM).
