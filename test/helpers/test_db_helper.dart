import 'dart:io';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tree_mapping/data/tree_mapping_database.dart';

/// Centralized test helper for SQLite FFI initialization and isolated test databases.
class TestDbHelper {
  static bool _sqfliteInitialized = false;

  /// Initializes SQLite FFI and sets the database factory once per process/isolate.
  static void initTestSqflite() {
    if (!_sqfliteInitialized) {
      if (Platform.isWindows || Platform.isLinux) {
        sqfliteFfiInit();
        try {
          if (databaseFactory != databaseFactoryFfi) {
            databaseFactory = databaseFactoryFfi;
          }
        } catch (_) {
          databaseFactory = databaseFactoryFfi;
        }
      }
      _sqfliteInitialized = true;
    }
  }

  /// Sets up an isolated test database for [TrackDatabase] with a unique filename.
  /// This prevents cross-process lock contention on shared tracks.db files.
  static Future<TrackDatabase> setupIsolatedTrackDatabase(String suiteName) async {
    initTestSqflite();
    await TrackDatabase.resetForTesting();

    final sanitizedSuiteName = suiteName.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    final uniqueName = 'tracks_test_${sanitizedSuiteName}_${DateTime.now().microsecondsSinceEpoch}.db';
    final dbDir = await getDatabasesPath();
    final dbPath = join(dbDir, uniqueName);

    try {
      await databaseFactory.deleteDatabase(dbPath);
    } catch (_) {}

    TrackDatabase.testDatabasePath = dbPath;
    return TrackDatabase.instance;
  }

  /// Cleans up and deletes the isolated test database for [TrackDatabase].
  static Future<void> cleanupIsolatedTrackDatabase() async {
    final customPath = TrackDatabase.testDatabasePath;
    await TrackDatabase.resetForTesting();
    if (customPath != null && customPath != inMemoryDatabasePath) {
      try {
        await databaseFactory.deleteDatabase(customPath);
      } catch (_) {}
    }
  }

  /// Sets up an isolated test database for [TreeMappingDatabase].
  static Future<TreeMappingDatabase> setupIsolatedTreeMappingDatabase(String suiteName) async {
    initTestSqflite();
    await TreeMappingDatabase.resetForTesting();

    final sanitizedSuiteName = suiteName.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    final uniqueName = 'tree_test_${sanitizedSuiteName}_${DateTime.now().microsecondsSinceEpoch}.db';
    final dbDir = await getDatabasesPath();
    final dbPath = join(dbDir, uniqueName);

    try {
      await databaseFactory.deleteDatabase(dbPath);
    } catch (_) {}

    TreeMappingDatabase.testDatabasePath = dbPath;
    return TreeMappingDatabase.instance;
  }

  /// Cleans up and deletes the isolated test database for [TreeMappingDatabase].
  static Future<void> cleanupIsolatedTreeMappingDatabase() async {
    final customPath = TreeMappingDatabase.testDatabasePath;
    await TreeMappingDatabase.resetForTesting();
    if (customPath != null && customPath != inMemoryDatabasePath) {
      try {
        await databaseFactory.deleteDatabase(customPath);
      } catch (_) {}
    }
  }
}
