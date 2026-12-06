import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Where DigiMapper keeps field data so it survives uninstall / reinstall.
///
/// ```
/// Download/DigiMapper/users/<firebase-uid>/
///   db/               tracks.db, tree_mapping.db, backup/
///   imported_layers/  GPX, KML, GeoJSON, SHP, GeoPDF (+ render)
///   basemaps/         MBTiles
///   field_photos/     photos of markings / waypoints
///   exports/          exported files
/// ```
///
/// Each signed-in user gets their own folder. The active user is kept in
/// SharedPreferences too, so the background tracking isolate (which has its
/// own memory) opens the same database.
class UserStorage {
  UserStorage._();

  static const _prefsUidKey = 'user_storage_active_uid';
  static const _prefsKnownCentralUidsKey = 'user_storage_known_central_uids';
  static const _prefsMigratedLegacyUidsKey = 'user_storage_migrated_legacy_uids';
  static const _appFolder = 'DigiMapper';
  static const _maxBackups = 5;

  static String? _activeUid;
  static String? _baseDirCache;

  /// Resolves or safely migrates a legacy Firebase UID workspace folder
  /// (`Download/DigiMapper/users/<firebase_uid>/`) into `users/<centralUid>/`
  /// without ever overwriting an existing `tracks.db`.
  static Future<String?> resolveOrMigrateWorkspace({
    required String centralUid,
    String? legacyUidHint,
    String? customBaseDir,
    SharedPreferences? customPrefs,
  }) async {
    final trimmedCentral = centralUid.trim();
    if (trimmedCentral.isEmpty) return null;

    final prefs = customPrefs ?? await SharedPreferences.getInstance();
    final knownCentral =
        (prefs.getStringList(_prefsKnownCentralUidsKey) ?? const []).toSet();
    final migratedLegacy =
        (prefs.getStringList(_prefsMigratedLegacyUidsKey) ?? const []).toSet();

    final baseDir = customBaseDir ?? await baseDirectory();
    final usersDir = Directory(p.join(baseDir, 'users'));
    final targetDir = Directory(p.join(usersDir.path, trimmedCentral));
    final targetDb = File(p.join(targetDir.path, 'db', 'tracks.db'));

    Future<void> markCentralKnown() async {
      if (!knownCentral.contains(trimmedCentral)) {
        knownCentral.add(trimmedCentral);
        await prefs.setStringList(
          _prefsKnownCentralUidsKey,
          knownCentral.toList(),
        );
      }
    }

    // Never overwrite an existing Central user's tracks.db.
    if (targetDb.existsSync()) {
      await markCentralKnown();
      return null;
    }

    if (!usersDir.existsSync()) {
      await markCentralKnown();
      return null;
    }

    String? findLegacyCandidate() {
      bool hasTracksDb(String uid) =>
          File(p.join(usersDir.path, uid, 'db', 'tracks.db')).existsSync();

      if (legacyUidHint != null &&
          legacyUidHint.trim().isNotEmpty &&
          legacyUidHint.trim() != trimmedCentral &&
          !knownCentral.contains(legacyUidHint.trim()) &&
          !migratedLegacy.contains(legacyUidHint.trim()) &&
          hasTracksDb(legacyUidHint.trim())) {
        return legacyUidHint.trim();
      }

      final prevActive = prefs.getString(_prefsUidKey)?.trim();
      if (prevActive != null &&
          prevActive.isNotEmpty &&
          prevActive != trimmedCentral &&
          !knownCentral.contains(prevActive) &&
          !migratedLegacy.contains(prevActive) &&
          hasTracksDb(prevActive)) {
        return prevActive;
      }

      final candidates = <String>[];
      for (final entity in usersDir.listSync()) {
        if (entity is! Directory) continue;
        final folderName = p.basename(entity.path);
        if (folderName == trimmedCentral) continue;
        if (knownCentral.contains(folderName)) continue;
        if (migratedLegacy.contains(folderName)) continue;
        if (hasTracksDb(folderName)) {
          candidates.add(folderName);
        }
      }
      if (candidates.length == 1) {
        return candidates.first;
      }
      return null;
    }

    final legacyUid = findLegacyCandidate();
    if (legacyUid == null) {
      await markCentralKnown();
      return null;
    }

    final legacyDir = Directory(p.join(usersDir.path, legacyUid));
    if (!legacyDir.existsSync()) {
      await markCentralKnown();
      return null;
    }

    // Move/merge legacy directory into target without overwriting tracks.db.
    if (!targetDir.existsSync()) {
      try {
        await legacyDir.rename(targetDir.path);
      } catch (_) {
        await _copyMergeDirectory(legacyDir, targetDir);
      }
    } else {
      await _copyMergeDirectory(legacyDir, targetDir);
    }

    await _repairWorkspacePaths(
      targetDir: targetDir,
      legacyUid: legacyUid,
      centralUid: trimmedCentral,
    );

    migratedLegacy.add(legacyUid);
    await prefs.setStringList(
      _prefsMigratedLegacyUidsKey,
      migratedLegacy.toList(),
    );
    await markCentralKnown();
    return legacyUid;
  }

  static Future<void> _copyMergeDirectory(
    Directory source,
    Directory target,
  ) async {
    if (!target.existsSync()) {
      await target.create(recursive: true);
    }
    for (final entity in source.listSync(recursive: false)) {
      final name = p.basename(entity.path);
      final destPath = p.join(target.path, name);
      if (entity is Directory) {
        await _copyMergeDirectory(entity, Directory(destPath));
      } else if (entity is File) {
        final destFile = File(destPath);
        if (!destFile.existsSync()) {
          await entity.copy(destPath);
        }
      }
    }
  }

  static Future<void> _repairWorkspacePaths({
    required Directory targetDir,
    required String legacyUid,
    required String centralUid,
  }) async {
    final oldSegForward = '/users/$legacyUid/';
    final newSegForward = '/users/$centralUid/';
    final oldSegBack = '\\users\\$legacyUid\\';
    final newSegBack = '\\users\\$centralUid\\';

    // 1. Repair basemap_meta_index.json
    final basemapIndex = File(
      p.join(targetDir.path, 'basemaps', 'basemap_meta_index.json'),
    );
    if (basemapIndex.existsSync()) {
      try {
        final raw = await basemapIndex.readAsString();
        final updated = raw
            .replaceAll(oldSegForward, newSegForward)
            .replaceAll(oldSegBack, newSegBack)
            .replaceAll(
              jsonEncode(oldSegBack).replaceAll('"', ''),
              jsonEncode(newSegBack).replaceAll('"', ''),
            );
        if (updated != raw) {
          await basemapIndex.writeAsString(updated, flush: true);
        }
      } catch (e) {
        debugPrint('[UserStorage] Failed repairing basemap index paths: $e');
      }
    }

    // 2. Repair path columns in tracks.db
    final dbFile = File(p.join(targetDir.path, 'db', 'tracks.db'));
    if (!dbFile.existsSync()) return;

    sqflite.Database? db;
    try {
      if (Platform.isWindows || Platform.isLinux) {
        sqfliteFfiInit();
        sqflite.databaseFactory = databaseFactoryFfi;
      }
      db = await sqflite.openDatabase(dbFile.path, singleInstance: false);
      Future<void> replaceCol(String table, String col) async {
        final check = await db!.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
          [table],
        );
        if (check.isEmpty) return;
        final info = await db.rawQuery('PRAGMA table_info($table)');
        if (!info.any((c) => c['name']?.toString() == col)) return;
        await db.rawUpdate(
          'UPDATE $table SET $col = REPLACE(REPLACE($col, ?, ?), ?, ?) WHERE $col IS NOT NULL',
          [oldSegForward, newSegForward, oldSegBack, newSegBack],
        );
      }

      await replaceCol('field_marking_photos', 'file_path');
      await replaceCol('field_marking_photos', 'original_file_path');
      await replaceCol('waypoint_photos', 'file_path');
      await replaceCol('waypoint_photos', 'original_file_path');
      await replaceCol('imported_layers', 'file_path');
      await replaceCol('imported_layers', 'rendered_image_path');
      await replaceCol('waypoints', 'attributes_json');
    } catch (e) {
      debugPrint('[UserStorage] Failed repairing tracks.db paths: $e');
    } finally {
      await db?.close();
    }
  }

  // ---------------------------------------------------------------------------
  // Permission
  // ---------------------------------------------------------------------------

  static Future<int> _androidSdk() async {
    final info = await DeviceInfoPlugin().androidInfo;
    return info.version.sdkInt;
  }

  /// Whether the app may read/write `Download/DigiMapper` (also files left by
  /// a previous installation).
  static Future<bool> hasPermission() async {
    if (!Platform.isAndroid) return true;
    if (await _androidSdk() >= 30) {
      return Permission.manageExternalStorage.isGranted;
    }
    return Permission.storage.isGranted;
  }

  /// Asks for the permission. On Android 11+ this opens the system
  /// "All files access" page; the caller re-checks when the app resumes.
  static Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return true;
    if (await _androidSdk() >= 30) {
      return (await Permission.manageExternalStorage.request()).isGranted;
    }
    return (await Permission.storage.request()).isGranted;
  }

  // ---------------------------------------------------------------------------
  // Paths
  // ---------------------------------------------------------------------------

  /// `/storage/emulated/0/Download/DigiMapper` on Android.
  static Future<String> baseDirectory() async {
    if (_baseDirCache != null) return _baseDirCache!;
    String base;
    if (Platform.isAndroid) {
      // .../Android/data/<pkg>/files -> shared storage root (handles devices
      // whose primary storage is not /storage/emulated/0).
      var root = '/storage/emulated/0';
      try {
        final ext = await getExternalStorageDirectory();
        final idx = ext?.path.indexOf('/Android/') ?? -1;
        if (ext != null && idx > 0) root = ext.path.substring(0, idx);
      } catch (_) {}
      base = p.join(root, 'Download', _appFolder);
    } else {
      base = p.join((await getApplicationDocumentsDirectory()).path, _appFolder);
    }
    _baseDirCache = base;
    return base;
  }

  /// UID of the user whose folder is open. Reads SharedPreferences when this
  /// isolate has not been told yet (background tracking service).
  static Future<String?> activeUid() async {
    if (_activeUid != null) return _activeUid;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      _activeUid = prefs.getString(_prefsUidKey);
    } catch (_) {}
    return _activeUid;
  }

  /// Root folder of the active user. Throws when no user is active, so data
  /// is never written to the wrong place.
  static Future<Directory> userRoot() async {
    final uid = await activeUid();
    if (uid == null || uid.isEmpty) {
      throw StateError('Penyimpanan user belum aktif (belum login).');
    }
    final dir = Directory(p.join(await baseDirectory(), 'users', uid));
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  static Future<String> subDirectory(String name) async {
    final dir = Directory(p.join((await userRoot()).path, name));
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir.path;
  }

  static Future<String> databaseDirectory() => subDirectory('db');

  // ---------------------------------------------------------------------------
  // Activation
  // ---------------------------------------------------------------------------

  /// Re-reads the active uid from SharedPreferences (set by the UI isolate).
  /// Returns true when it changed, so the caller can reopen its database.
  static Future<bool> reloadActiveUid() async {
    final before = _activeUid;
    _activeUid = null;
    final now = await activeUid();
    return before != null && before != now;
  }

  /// The uid active in this isolate, without touching SharedPreferences.
  static String? get currentUidInMemory => _activeUid;

  /// Makes [uid]'s folder the active one. Returns true when a *different*
  /// user was active before (caller must close databases / reset state).
  static Future<bool> activate(String uid) async {
    final previous = _activeUid;
    _activeUid = uid;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsUidKey, uid);
    await userRoot();
    return previous != null && previous != uid;
  }

  // ---------------------------------------------------------------------------
  // One-time cleanup of data from versions that stored data internally
  // ---------------------------------------------------------------------------

  /// Removes data left by older versions in the app's private storage
  /// (databases, imported files, basemaps, photos, exports). Versions using
  /// the shared folder never create these, so this only ever deletes once.
  /// Never touches `Download/DigiMapper`.
  static Future<void> removeLegacyInternalData() async {
    try {
      final dbDir = await sqflite.getDatabasesPath();
      for (final name in ['tracks.db', 'tree_mapping.db']) {
        for (final suffix in ['', '-journal', '-wal', '-shm']) {
          final f = File(p.join(dbDir, '$name$suffix'));
          if (f.existsSync()) await f.delete();
        }
      }
    } catch (e) {
      debugPrint('[UserStorage] legacy db cleanup failed: $e');
    }
    try {
      final docs = await getApplicationDocumentsDirectory();
      for (final name in ['imported_layers', 'basemaps', 'field_photos', 'exports', 'maps', 'tracks']) {
        final d = Directory(p.join(docs.path, name));
        if (d.existsSync()) await d.delete(recursive: true);
      }
    } catch (e) {
      debugPrint('[UserStorage] legacy file cleanup failed: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Database safety
  // ---------------------------------------------------------------------------

  /// Settings applied when a database in the shared folder is opened: a
  /// rollback journal that is truncated after each commit (no -wal/-shm
  /// files lying around for a file manager to break).
  static Future<void> configureDatabase(sqflite.Database db) async {
    try {
      await db.rawQuery('PRAGMA journal_mode=TRUNCATE');
      await db.rawQuery('PRAGMA synchronous=FULL');
    } catch (e) {
      debugPrint('[UserStorage] pragma failed: $e');
    }
  }

  /// True when SQLite reports the database file as healthy.
  static Future<bool> isHealthy(sqflite.Database db) async {
    try {
      final rows = await db.rawQuery('PRAGMA quick_check');
      return rows.isNotEmpty && rows.first.values.first.toString().toLowerCase() == 'ok';
    } catch (_) {
      return false;
    }
  }

  /// Writes a consistent copy of [db] to `db/backup/<name>_<timestamp>.db`
  /// at most once per day, keeping the newest [_maxBackups].
  static Future<void> backupDatabase(sqflite.Database db, String name) async {
    try {
      final backupDir = Directory(p.join(await databaseDirectory(), 'backup'));
      if (!backupDir.existsSync()) await backupDir.create(recursive: true);

      final existing = backupDir
          .listSync()
          .whereType<File>()
          .where((f) => p.basename(f.path).startsWith('${name}_') && f.path.endsWith('.db'))
          .toList()
        ..sort((a, b) => b.path.compareTo(a.path)); // newest first (timestamped names)

      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final day = '${now.year}${two(now.month)}${two(now.day)}';
      if (existing.isNotEmpty && p.basename(existing.first.path).startsWith('${name}_$day')) {
        return; // already backed up today
      }

      final target = p.join(backupDir.path, '${name}_${day}_${two(now.hour)}${two(now.minute)}.db');
      try {
        // Consistent snapshot (SQLite 3.27+, Android 11+).
        await db.execute('VACUUM INTO ?', [target]);
      } catch (_) {
        // Older Android SQLite: plain copy of the file. Safe outside a write
        // transaction, which is the case right after the database is opened.
        await File(db.path).copy(target);
      }

      final all = [File(target), ...existing];
      for (final old in all.skip(_maxBackups)) {
        try {
          await old.delete();
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[UserStorage] backup of $name failed: $e');
    }
  }

  /// Newest backup file for database [name], if any.
  static Future<File?> latestBackup(String name) async {
    try {
      final backupDir = Directory(p.join(await databaseDirectory(), 'backup'));
      if (!backupDir.existsSync()) return null;
      final files = backupDir
          .listSync()
          .whereType<File>()
          .where((f) => p.basename(f.path).startsWith('${name}_') && f.path.endsWith('.db'))
          .toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      return files.isEmpty ? null : files.first;
    } catch (_) {
      return null;
    }
  }

  /// Replaces the (closed) database file [fileName] with its newest backup.
  static Future<bool> restoreLatestBackup(String fileName) async {
    final name = p.basenameWithoutExtension(fileName);
    final backup = await latestBackup(name);
    if (backup == null) return false;
    final dbPath = p.join(await databaseDirectory(), fileName);
    final damaged = File(dbPath);
    if (damaged.existsSync()) {
      await damaged.rename('$dbPath.rusak_${DateTime.now().millisecondsSinceEpoch}');
    }
    for (final suffix in ['-journal', '-wal', '-shm']) {
      final f = File('$dbPath$suffix');
      if (f.existsSync()) await f.delete();
    }
    await backup.copy(dbPath);
    return true;
  }
}
