import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../../auth/domain/services/device_identity_service.dart';

/// Additive, idempotent SQLite schema migration from v13 to v14 for `tracks.db`.
///
/// Preserves all existing integer PKs, FKs, and survey data while adding:
/// - Sync columns (`uuid`, `version`, `updated_at`, `deleted_at`, `sync_status`)
/// - Cross-device UUID FKs (`track_uuid`, `marking_uuid`, `area_uuid`)
/// - Media upload columns on `field_marking_photos` + normalized `waypoint_photos`
/// - Sync tables (`sync_outbox`, `sync_state`, `sync_conflicts`, `mobile_packages`)
class TrackDatabaseV14Migration {
  TrackDatabaseV14Migration._();

  static const List<String> syncEntitiesTables = [
    'projects',
    'estates',
    'afdelings',
    'blocks',
    'tracks',
    'track_points',
    'track_events',
    'waypoints',
    'field_markings',
    'field_marking_photos',
    'lines',
    'areas',
    'imported_layers',
  ];

  static const Set<String> _uuidPkTables = {
    'projects',
    'estates',
    'afdelings',
    'blocks',
  };

  /// Reads SQLite header `user_version` (offset 60..63, big-endian) without
  /// acquiring a database connection or triggering `onUpgrade`.
  static int? readSqliteUserVersion(File dbFile) {
    try {
      if (!dbFile.existsSync() || dbFile.lengthSync() < 68) return null;
      final raf = dbFile.openSync(mode: FileMode.read);
      try {
        raf.setPositionSync(60);
        final bytes = raf.readSync(4);
        if (bytes.length < 4) return null;
        return (bytes[0] << 24) |
            (bytes[1] << 16) |
            (bytes[2] << 8) |
            bytes[3];
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return null;
    }
  }

  /// Creates a pre-v14 backup file next to `backup/` before SQLite runs `onUpgrade`.
  static Future<File?> backupPreV14IfNeeded(String dbPath) async {
    if (dbPath == inMemoryDatabasePath) return null;
    final file = File(dbPath);
    if (!file.existsSync()) return null;

    final currentVer = readSqliteUserVersion(file);
    if (currentVer == null || currentVer >= 14) return null;

    try {
      final dbDir = p.dirname(dbPath);
      final backupDir = Directory(p.join(dbDir, 'backup'));
      if (!backupDir.existsSync()) {
        await backupDir.create(recursive: true);
      }
      final baseName = p.basenameWithoutExtension(dbPath);
      final ts = DateTime.now().millisecondsSinceEpoch;
      final backupPath = p.join(
        backupDir.path,
        '${baseName}_v${currentVer}_pre_v14_$ts.db',
      );
      return await file.copy(backupPath);
    } catch (_) {
      return null;
    }
  }

  /// Applies v14 schema additions and backfills cleanly inside `onCreate` or `onUpgrade`.
  static Future<void> apply(Database db) async {
    final nowIso = DateTime.now().toIso8601String();

    Future<bool> tableExists(String table) async {
      final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
        [table],
      );
      return rows.isNotEmpty;
    }

    Future<Set<String>> columnNames(String table) async {
      final info = await db.rawQuery('PRAGMA table_info($table)');
      return info.map((c) => c['name']?.toString() ?? '').toSet();
    }

    Future<void> addColumnIfMissing(
      String table,
      Set<String> cols,
      String colName,
      String definition,
    ) async {
      if (!cols.contains(colName)) {
        await db.execute('ALTER TABLE $table ADD COLUMN $colName $definition');
        cols.add(colName);
      }
    }

    // 1. Add sync columns to all 13 survey & hierarchy tables + backfill
    for (final table in syncEntitiesTables) {
      if (!await tableExists(table)) continue;
      final cols = await columnNames(table);

      await addColumnIfMissing(table, cols, 'uuid', 'TEXT');
      await addColumnIfMissing(
        table,
        cols,
        'version',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await addColumnIfMissing(table, cols, 'updated_at', 'TEXT');
      await addColumnIfMissing(table, cols, 'deleted_at', 'TEXT');
      await addColumnIfMissing(
        table,
        cols,
        'sync_status',
        "TEXT NOT NULL DEFAULT 'pending'",
      );
      await addColumnIfMissing(table, cols, 'synced_at', 'TEXT');

      // Backfill updated_at where missing
      String fallbackExpr = "'$nowIso'";
      if (cols.contains('created_at')) {
        fallbackExpr = "COALESCE(created_at, '$nowIso')";
      } else if (cols.contains('start_time')) {
        fallbackExpr = "COALESCE(start_time, '$nowIso')";
      } else if (cols.contains('timestamp')) {
        fallbackExpr = "COALESCE(timestamp, '$nowIso')";
      }
      await db.execute(
        "UPDATE $table SET updated_at = $fallbackExpr WHERE updated_at IS NULL OR updated_at = ''",
      );

      // Backfill uuid
      if (_uuidPkTables.contains(table)) {
        await db.execute(
          "UPDATE $table SET uuid = id WHERE uuid IS NULL OR uuid = ''",
        );
      } else {
        final rows = await db.query(
          table,
          columns: ['id'],
          where: "uuid IS NULL OR uuid = ''",
        );
        for (final row in rows) {
          final rowId = row['id'];
          await db.update(
            table,
            {'uuid': DeviceIdentityService.generateUuidV4()},
            where: 'id = ?',
            whereArgs: [rowId],
          );
        }
      }

      await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_${table}_uuid ON $table (uuid)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_${table}_sync_status ON $table (sync_status)',
      );
    }

    // 2. Cross-device UUID foreign key columns + backfill
    if (await tableExists('track_points')) {
      final cols = await columnNames('track_points');
      await addColumnIfMissing('track_points', cols, 'track_uuid', 'TEXT');
      await db.execute('''
        UPDATE track_points
        SET track_uuid = (SELECT t.uuid FROM tracks t WHERE t.id = track_points.track_id)
        WHERE track_uuid IS NULL OR track_uuid = ''
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_track_points_track_uuid ON track_points (track_uuid)',
      );
    }

    if (await tableExists('track_events')) {
      final cols = await columnNames('track_events');
      await addColumnIfMissing('track_events', cols, 'track_uuid', 'TEXT');
      await db.execute('''
        UPDATE track_events
        SET track_uuid = (SELECT t.uuid FROM tracks t WHERE t.id = track_events.track_id)
        WHERE track_uuid IS NULL OR track_uuid = ''
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_track_events_track_uuid ON track_events (track_uuid)',
      );
    }

    if (await tableExists('field_markings')) {
      final cols = await columnNames('field_markings');
      await addColumnIfMissing('field_markings', cols, 'track_uuid', 'TEXT');
      await db.execute('''
        UPDATE field_markings
        SET track_uuid = (SELECT t.uuid FROM tracks t WHERE t.id = field_markings.track_id)
        WHERE track_id IS NOT NULL AND (track_uuid IS NULL OR track_uuid = '')
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_field_markings_track_uuid ON field_markings (track_uuid)',
      );
    }

    if (await tableExists('blocks')) {
      final cols = await columnNames('blocks');
      await addColumnIfMissing('blocks', cols, 'area_uuid', 'TEXT');
      final refCol = cols.contains('area_feature_id')
          ? 'area_feature_id'
          : (cols.contains('area_id') ? 'area_id' : null);
      if (refCol != null) {
        await db.execute('''
          UPDATE blocks
          SET area_uuid = (SELECT a.uuid FROM areas a WHERE a.id = blocks.$refCol)
          WHERE $refCol IS NOT NULL AND (area_uuid IS NULL OR area_uuid = '')
        ''');
      }
    }

    // 3. Media upload columns on field_marking_photos
    if (await tableExists('field_marking_photos')) {
      final cols = await columnNames('field_marking_photos');
      await addColumnIfMissing(
        'field_marking_photos',
        cols,
        'marking_uuid',
        'TEXT',
      );
      await addColumnIfMissing(
        'field_marking_photos',
        cols,
        'storage_object_id',
        'TEXT',
      );
      await addColumnIfMissing(
        'field_marking_photos',
        cols,
        'remote_url',
        'TEXT',
      );
      await addColumnIfMissing(
        'field_marking_photos',
        cols,
        'upload_status',
        "TEXT NOT NULL DEFAULT 'pending'",
      );
      await addColumnIfMissing(
        'field_marking_photos',
        cols,
        'checksum_sha256',
        'TEXT',
      );
      await addColumnIfMissing(
        'field_marking_photos',
        cols,
        'file_size',
        'INTEGER',
      );
      await addColumnIfMissing(
        'field_marking_photos',
        cols,
        'mime_type',
        'TEXT',
      );

      await db.execute('''
        UPDATE field_marking_photos
        SET marking_uuid = (SELECT m.uuid FROM field_markings m WHERE m.id = field_marking_photos.marking_id)
        WHERE marking_uuid IS NULL OR marking_uuid = ''
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_fmp_marking_uuid ON field_marking_photos (marking_uuid)',
      );
    }

    // 4. Create waypoint_photos table and migrate attributes_json['photos'] non-destructively
    await db.execute('''
      CREATE TABLE IF NOT EXISTS waypoint_photos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT,
        waypoint_id INTEGER NOT NULL,
        waypoint_uuid TEXT,
        file_path TEXT NOT NULL,
        original_file_path TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT,
        deleted_at TEXT,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        altitude REAL,
        accuracy REAL,
        heading REAL,
        speed REAL,
        has_timestamp_overlay INTEGER DEFAULT 1,
        storage_object_id TEXT,
        remote_url TEXT,
        upload_status TEXT NOT NULL DEFAULT 'pending',
        checksum_sha256 TEXT,
        file_size INTEGER,
        mime_type TEXT,
        version INTEGER NOT NULL DEFAULT 0,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        FOREIGN KEY (waypoint_id) REFERENCES waypoints (id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_waypoint_photos_uuid ON waypoint_photos (uuid)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_waypoint_photos_waypoint ON waypoint_photos (waypoint_id)',
    );

    if (await tableExists('waypoints')) {
      final wpRows = await db.query(
        'waypoints',
        columns: [
          'id',
          'uuid',
          'latitude',
          'longitude',
          'altitude',
          'accuracy',
          'created_at',
          'attributes_json',
        ],
        where: 'attributes_json IS NOT NULL',
      );
      for (final wp in wpRows) {
        final rawAttr = wp['attributes_json']?.toString();
        if (rawAttr == null || rawAttr.trim().isEmpty) continue;
        try {
          final decoded = jsonDecode(rawAttr);
          if (decoded is! Map) continue;
          final photosRaw = decoded['photos'];
          if (photosRaw is! List) continue;
          final wpId = wp['id'] as int;
          final wpUuid = wp['uuid']?.toString();

          for (final item in photosRaw) {
            if (item is! Map) continue;
            final filePath = item['file_path']?.toString();
            if (filePath == null || filePath.isEmpty) continue;

            // Idempotency: skip if already migrated for this waypoint + file_path
            final existing = await db.query(
              'waypoint_photos',
              columns: ['id'],
              where: 'waypoint_id = ? AND file_path = ?',
              whereArgs: [wpId, filePath],
              limit: 1,
            );
            if (existing.isNotEmpty) continue;

            final createdStr =
                item['created_at']?.toString() ??
                wp['created_at']?.toString() ??
                nowIso;
            await db.insert('waypoint_photos', {
              'uuid': DeviceIdentityService.generateUuidV4(),
              'waypoint_id': wpId,
              'waypoint_uuid': wpUuid,
              'file_path': filePath,
              'original_file_path': item['original_file_path']?.toString(),
              'created_at': createdStr,
              'updated_at': createdStr,
              'latitude':
                  (item['latitude'] as num?)?.toDouble() ??
                  (wp['latitude'] as num).toDouble(),
              'longitude':
                  (item['longitude'] as num?)?.toDouble() ??
                  (wp['longitude'] as num).toDouble(),
              'altitude':
                  (item['altitude'] as num?)?.toDouble() ??
                  (wp['altitude'] as num?)?.toDouble(),
              'accuracy':
                  (item['accuracy'] as num?)?.toDouble() ??
                  (wp['accuracy'] as num?)?.toDouble(),
              'heading': (item['heading'] as num?)?.toDouble(),
              'speed': (item['speed'] as num?)?.toDouble(),
              'has_timestamp_overlay':
                  (item['has_timestamp_overlay'] as int?) ?? 1,
              'upload_status': 'pending',
              'version': 0,
              'sync_status': 'pending',
            });
          }
        } catch (_) {
          // Malformed JSON never aborts migration.
        }
      }
    }

    // 5. Create sync_outbox, sync_state, sync_conflicts, mobile_packages
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_outbox (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        operation_id TEXT NOT NULL UNIQUE,
        entity_kind TEXT NOT NULL,
        local_table TEXT NOT NULL,
        local_id INTEGER,
        client_uuid TEXT NOT NULL,
        operation TEXT NOT NULL,
        base_version INTEGER NOT NULL DEFAULT 0,
        payload_json TEXT,
        status TEXT NOT NULL DEFAULT 'pending',
        attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        last_attempt_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sync_outbox_status ON sync_outbox (status, created_at)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sync_outbox_uuid ON sync_outbox (client_uuid)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_state (
        key TEXT PRIMARY KEY,
        value TEXT,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_conflicts (
        id TEXT PRIMARY KEY,
        entity_kind TEXT NOT NULL,
        client_uuid TEXT NOT NULL,
        server_version INTEGER,
        client_version INTEGER,
        server_payload_json TEXT,
        client_payload_json TEXT,
        reason TEXT,
        status TEXT NOT NULL DEFAULT 'OPEN',
        created_at TEXT NOT NULL,
        resolved_at TEXT
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sync_conflicts_status ON sync_conflicts (status)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS mobile_packages (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT,
        package_type TEXT NOT NULL,
        version TEXT,
        checksum_sha256 TEXT,
        file_size INTEGER,
        project_id TEXT,
        local_path TEXT,
        extracted_paths_json TEXT,
        status TEXT NOT NULL DEFAULT 'available',
        downloaded_at TEXT,
        updated_at TEXT NOT NULL,
        metadata_json TEXT
      )
    ''');

    // 6. Seed sync_outbox for pre-existing local survey data that has never been synced
    // so existing survey tracks/waypoints/markings/lines/areas are queued cleanly!
    Future<void> seedOutboxForTable(
      String table,
      String entityKind, {
      String extraWhere = '',
    }) async {
      if (!await tableExists(table)) return;
      final rows = await db.query(
        table,
        columns: ['id', 'uuid', 'version', 'deleted_at'],
        where:
            "sync_status = 'pending' AND deleted_at IS NULL${extraWhere.isNotEmpty ? ' AND $extraWhere' : ''}",
      );
      for (final r in rows) {
        final clientUuid = r['uuid']?.toString();
        if (clientUuid == null || clientUuid.isEmpty) continue;
        final existing = await db.query(
          'sync_outbox',
          columns: ['id'],
          where: "client_uuid = ? AND status = 'pending'",
          whereArgs: [clientUuid],
          limit: 1,
        );
        if (existing.isNotEmpty) continue;
        final ver = (r['version'] as int?) ?? 0;
        await db.insert('sync_outbox', {
          'operation_id': DeviceIdentityService.generateUuidV4(),
          'entity_kind': entityKind,
          'local_table': table,
          'local_id': r['id'] as int?,
          'client_uuid': clientUuid,
          'operation': ver == 0 ? 'CREATE' : 'UPDATE',
          'base_version': ver,
          'status': 'pending',
          'attempts': 0,
          'created_at': nowIso,
          'updated_at': nowIso,
        });
      }
    }

    await seedOutboxForTable('tracks', 'TRACK', extraWhere: 'end_time IS NOT NULL');
    await seedOutboxForTable('waypoints', 'WAYPOINT');
    await seedOutboxForTable('field_markings', 'FIELD_MARKING');
    await seedOutboxForTable('lines', 'LINE');
    await seedOutboxForTable('areas', 'POLYGON');
  }
}
