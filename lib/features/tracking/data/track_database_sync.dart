part of 'track_database.dart';

extension TrackDatabaseSyncOps on TrackDatabase {
  // ==================== INTERNAL OUTBOX & SOFT DELETE HELPERS ====================

  Future<Map<String, dynamic>?> _rowMetaById(
    Database db,
    String table,
    int id, {
    String? projectId,
  }) async {
    final rows = await db.query(
      table,
      columns: ['id', 'uuid', 'version', 'sync_status', 'deleted_at'],
      where: projectId != null ? 'id = ? AND project_id = ?' : 'id = ?',
      whereArgs: projectId != null ? [id, projectId] : [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<String?> _uuidForId(Database db, String table, int id) async {
    final rows = await db.query(
      table,
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['uuid']?.toString();
  }

  Future<void> _enqueueSyncMutation(
    Database db, {
    required String entityKind,
    required String localTable,
    required int? localId,
    required String clientUuid,
    required String operation,
    required int baseVersion,
    String? payloadJson,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final existing = await db.query(
      'sync_outbox',
      columns: ['id', 'operation'],
      where: "client_uuid = ? AND status = 'pending'",
      whereArgs: [clientUuid],
      orderBy: 'id DESC',
      limit: 1,
    );

    if (existing.isNotEmpty) {
      final outboxId = existing.first['id'] as int;
      final existingOp = existing.first['operation']?.toString();
      // Preserve CREATE if an unsynced item was created and then edited locally before push.
      final nextOp = (existingOp == 'CREATE' && operation == 'UPDATE')
          ? 'CREATE'
          : operation;
      await db.update(
        'sync_outbox',
        {
          'operation': nextOp,
          'base_version': baseVersion,
          'payload_json': ?payloadJson,
          'updated_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [outboxId],
      );
      return;
    }

    await db.insert('sync_outbox', {
      'operation_id': DeviceIdentityService.generateUuidV4(),
      'entity_kind': entityKind,
      'local_table': localTable,
      'local_id': localId,
      'client_uuid': clientUuid,
      'operation': operation,
      'base_version': baseVersion,
      'payload_json': payloadJson,
      'status': 'pending',
      'attempts': 0,
      'created_at': nowIso,
      'updated_at': nowIso,
    });
  }

  /// Returns:
  /// - `0` if row not found
  /// - `1` if soft-deleted (synced record -> queued DELETE in outbox)
  /// - `2` if hard-deleted locally (never synced)
  Future<int> _deleteOrSoftDeleteEntity(
    Database db, {
    required String table,
    required String entityKind,
    required int id,
    String? projectId,
  }) async {
    final meta = await _rowMetaById(db, table, id, projectId: projectId);
    if (meta == null) return 0;

    final uuid = meta['uuid']?.toString();
    final version = (meta['version'] as int?) ?? 0;
    final syncStatus = meta['sync_status']?.toString() ?? 'pending';
    final alreadySynced = version > 0 || syncStatus == 'synced';

    if (alreadySynced && uuid != null && uuid.isNotEmpty) {
      final nowIso = DateTime.now().toIso8601String();
      await db.update(
        table,
        {
          'deleted_at': nowIso,
          'updated_at': nowIso,
          'sync_status': 'pending',
        },
        where: projectId != null ? 'id = ? AND project_id = ?' : 'id = ?',
        whereArgs: projectId != null ? [id, projectId] : [id],
      );
      await _enqueueSyncMutation(
        db,
        entityKind: entityKind,
        localTable: table,
        localId: id,
        clientUuid: uuid,
        operation: 'DELETE',
        baseVersion: version,
      );
      return 1;
    }

    if (uuid != null && uuid.isNotEmpty) {
      await db.delete(
        'sync_outbox',
        where: "client_uuid = ? AND status = 'pending'",
        whereArgs: [uuid],
      );
    }
    await db.delete(
      table,
      where: projectId != null ? 'id = ? AND project_id = ?' : 'id = ?',
      whereArgs: projectId != null ? [id, projectId] : [id],
    );
    return 2;
  }

  Future<void> _syncWaypointPhotosFromAttributes(
    Database db, {
    required int waypointId,
    required String waypointUuid,
    required Waypoint waypoint,
    required String nowIso,
  }) async {
    final photos = waypoint.photos;
    if (photos.isEmpty) return;

    for (final item in photos) {
      final filePath = item['file_path']?.toString();
      if (filePath == null || filePath.isEmpty) continue;

      final existing = await db.query(
        'waypoint_photos',
        columns: ['id'],
        where: 'waypoint_id = ? AND file_path = ?',
        whereArgs: [waypointId, filePath],
        limit: 1,
      );
      if (existing.isNotEmpty) continue;

      await db.insert('waypoint_photos', {
        'uuid': DeviceIdentityService.generateUuidV4(),
        'waypoint_id': waypointId,
        'waypoint_uuid': waypointUuid,
        'file_path': filePath,
        'original_file_path': item['original_file_path']?.toString(),
        'created_at': item['created_at']?.toString() ?? nowIso,
        'updated_at': nowIso,
        'latitude':
            (item['latitude'] as num?)?.toDouble() ?? waypoint.latitude,
        'longitude':
            (item['longitude'] as num?)?.toDouble() ?? waypoint.longitude,
        'altitude':
            (item['altitude'] as num?)?.toDouble() ?? waypoint.altitude,
        'accuracy':
            (item['accuracy'] as num?)?.toDouble() ?? waypoint.accuracy,
        'heading': (item['heading'] as num?)?.toDouble(),
        'speed': (item['speed'] as num?)?.toDouble(),
        'has_timestamp_overlay': (item['has_timestamp_overlay'] as int?) ?? 1,
        'storage_object_id': item['storage_object_id']?.toString(),
        'remote_url': item['remote_url']?.toString(),
        'upload_status':
            (item['storage_object_id'] != null &&
                item['storage_object_id'].toString().isNotEmpty)
            ? 'uploaded'
            : 'pending',
        'version': 0,
        'sync_status': 'pending',
      });
    }
  }

  // ==================== WAYPOINT PHOTOS & MEDIA UPLOAD ====================

  Future<List<WaypointPhoto>> getPhotosForWaypoint(int waypointId) async {
    final db = await TrackDatabase.instance.database;
    final rows = await db.query(
      'waypoint_photos',
      where: 'waypoint_id = ? AND deleted_at IS NULL',
      whereArgs: [waypointId],
      orderBy: 'created_at ASC',
    );
    return rows.map(WaypointPhoto.fromMap).toList();
  }

  Future<List<FieldMarkingPhoto>> getPendingUploadMarkingPhotos({
    int? markingId,
  }) async {
    final db = await TrackDatabase.instance.database;
    final rows = await db.query(
      'field_marking_photos',
      where: markingId != null
          ? "marking_id = ? AND deleted_at IS NULL AND upload_status != 'uploaded'"
          : "deleted_at IS NULL AND upload_status != 'uploaded'",
      whereArgs: markingId != null ? [markingId] : null,
      orderBy: 'created_at ASC',
    );
    return rows.map(FieldMarkingPhoto.fromMap).toList();
  }

  Future<List<WaypointPhoto>> getPendingUploadWaypointPhotos({
    int? waypointId,
  }) async {
    final db = await TrackDatabase.instance.database;
    final rows = await db.query(
      'waypoint_photos',
      where: waypointId != null
          ? "waypoint_id = ? AND deleted_at IS NULL AND upload_status != 'uploaded'"
          : "deleted_at IS NULL AND upload_status != 'uploaded'",
      whereArgs: waypointId != null ? [waypointId] : null,
      orderBy: 'created_at ASC',
    );
    return rows.map(WaypointPhoto.fromMap).toList();
  }

  Future<void> markFieldMarkingPhotoUploaded({
    required int photoId,
    required String storageObjectId,
    String? remoteUrl,
    required String checksumSha256,
    required int fileSize,
    required String mimeType,
  }) async {
    final db = await TrackDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();
    await db.update(
      'field_marking_photos',
      {
        'storage_object_id': storageObjectId,
        'remote_url': remoteUrl,
        'upload_status': 'uploaded',
        'checksum_sha256': checksumSha256,
        'file_size': fileSize,
        'mime_type': mimeType,
        'updated_at': nowIso,
      },
      where: 'id = ?',
      whereArgs: [photoId],
    );
  }

  Future<void> markWaypointPhotoUploaded({
    required int photoId,
    required String storageObjectId,
    String? remoteUrl,
    required String checksumSha256,
    required int fileSize,
    required String mimeType,
  }) async {
    final db = await TrackDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();
    await db.update(
      'waypoint_photos',
      {
        'storage_object_id': storageObjectId,
        'remote_url': remoteUrl,
        'upload_status': 'uploaded',
        'checksum_sha256': checksumSha256,
        'file_size': fileSize,
        'mime_type': mimeType,
        'updated_at': nowIso,
      },
      where: 'id = ?',
      whereArgs: [photoId],
    );
  }

  // ==================== SYNC OUTBOX & STATE ====================

  Future<List<SyncOutboxItem>> getPendingOutboxItems({int limit = 50}) async {
    final db = await TrackDatabase.instance.database;
    final rows = await db.query(
      'sync_outbox',
      where: "status = 'pending'",
      orderBy: 'id ASC',
      limit: limit,
    );
    return rows.map(SyncOutboxItem.fromMap).toList();
  }

  Future<int> getPendingSyncCount() async {
    final db = await TrackDatabase.instance.database;
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM sync_outbox WHERE status = 'pending'",
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }

  Future<bool> hasPendingOutboxForUuid(String clientUuid) async {
    final db = await TrackDatabase.instance.database;
    final rows = await db.query(
      'sync_outbox',
      columns: ['id'],
      where: "client_uuid = ? AND status IN ('pending', 'conflict')",
      whereArgs: [clientUuid],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> markOutboxItemSynced({
    required SyncOutboxItem item,
    required int newVersion,
    String? syncedAtIso,
  }) async {
    final db = await TrackDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();
    final syncedIso = (syncedAtIso != null && syncedAtIso.trim().isNotEmpty)
        ? syncedAtIso.trim()
        : nowIso;
    await db.transaction((txn) async {
      await txn.update(
        'sync_outbox',
        {
          'status': 'synced',
          'last_attempt_at': nowIso,
          'updated_at': nowIso,
          'last_error': null,
        },
        where: 'id = ?',
        whereArgs: [item.id],
      );

      await txn.update(
        item.localTable,
        {
          'version': newVersion,
          'sync_status': 'synced',
          'synced_at': syncedIso,
          'updated_at': nowIso,
        },
        where: 'uuid = ?',
        whereArgs: [item.clientUuid],
      );

      if (item.operation == 'DELETE' && item.localId != null) {
        if (item.localTable == 'field_markings') {
          final photos = await txn.query(
            'field_marking_photos',
            where: 'marking_id = ?',
            whereArgs: [item.localId],
          );
          for (final p in photos) {
            final fp = p['file_path']?.toString();
            final op = p['original_file_path']?.toString();
            if (fp != null) _deletePhysicalFile(fp);
            if (op != null) _deletePhysicalFile(op);
          }
          await txn.delete(
            'field_markings',
            where: 'id = ?',
            whereArgs: [item.localId],
          );
        } else if (item.localTable == 'waypoints') {
          final photos = await txn.query(
            'waypoint_photos',
            where: 'waypoint_id = ?',
            whereArgs: [item.localId],
          );
          for (final p in photos) {
            final fp = p['file_path']?.toString();
            final op = p['original_file_path']?.toString();
            if (fp != null) _deletePhysicalFile(fp);
            if (op != null) _deletePhysicalFile(op);
          }
          await txn.delete(
            'waypoints',
            where: 'id = ?',
            whereArgs: [item.localId],
          );
        } else {
          await txn.delete(
            item.localTable,
            where: 'id = ?',
            whereArgs: [item.localId],
          );
        }
      }
    });
  }

  Future<void> markOutboxItemFailed(int outboxId, String error) async {
    final db = await TrackDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();
    await db.rawUpdate(
      '''
      UPDATE sync_outbox
      SET attempts = attempts + 1,
          last_error = ?,
          last_attempt_at = ?,
          updated_at = ?
      WHERE id = ?
      ''',
      [error, nowIso, nowIso, outboxId],
    );
  }

  Future<void> markOutboxItemConflict(int outboxId, String reason) async {
    final db = await TrackDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      final rows = await txn.query(
        'sync_outbox',
        columns: ['local_table', 'client_uuid'],
        where: 'id = ?',
        whereArgs: [outboxId],
        limit: 1,
      );
      await txn.update(
        'sync_outbox',
        {
          'status': 'conflict',
          'last_error': reason,
          'last_attempt_at': nowIso,
          'updated_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [outboxId],
      );
      if (rows.isNotEmpty) {
        final localTable = rows.first['local_table']?.toString();
        final clientUuid = rows.first['client_uuid']?.toString();
        if (localTable != null &&
            localTable.isNotEmpty &&
            clientUuid != null &&
            clientUuid.isNotEmpty) {
          await txn.update(
            localTable,
            {'sync_status': 'conflict', 'updated_at': nowIso},
            where: 'uuid = ?',
            whereArgs: [clientUuid],
          );
        }
      }
    });
  }

  Future<String?> getSyncState(String key) async {
    final db = await TrackDatabase.instance.database;
    final rows = await db.query(
      'sync_state',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value']?.toString();
  }

  Future<void> setSyncState(String key, String? value) async {
    final db = await TrackDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();
    await db.insert(
      'sync_state',
      {'key': key, 'value': value, 'updated_at': nowIso},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ==================== CONFLICTS ====================

  Future<void> upsertConflict(SyncConflict conflict) async {
    final db = await TrackDatabase.instance.database;
    await db.insert(
      'sync_conflicts',
      conflict.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<SyncConflict>> getOpenConflicts() async {
    final db = await TrackDatabase.instance.database;
    final rows = await db.query(
      'sync_conflicts',
      where: "status = 'OPEN'",
      orderBy: 'created_at DESC',
    );
    return rows.map(SyncConflict.fromMap).toList();
  }

  Future<int> getOpenConflictCount() async {
    final db = await TrackDatabase.instance.database;
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM sync_conflicts WHERE status = 'OPEN'",
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }

  Future<void> markConflictResolved(String conflictId) async {
    final db = await TrackDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();
    await db.update(
      'sync_conflicts',
      {'status': 'RESOLVED', 'resolved_at': nowIso},
      where: 'id = ?',
      whereArgs: [conflictId],
    );
  }

  // ==================== PULL UPSERT (NON-DESTRUCTIVE FOR DIRTY LOCAL) ====================

  /// Upserts a server-pulled entity into the local SQLite database.
  /// Returns `true` if applied, `false` if skipped due to pending local outbox edits.
  Future<bool> upsertPulledEntity(
    Map<String, dynamic> serverItem, {
    bool forceOverwrite = false,
    String? syncedAtIso,
  }) async {
    final db = await TrackDatabase.instance.database;
    final clientUuid =
        (serverItem['client_uuid'] ?? serverItem['uuid'] ?? '').toString();
    final kind = (serverItem['entity_kind'] ?? '').toString().toUpperCase();
    if (clientUuid.isEmpty || kind.isEmpty) return false;

    if (!forceOverwrite && await hasPendingOutboxForUuid(clientUuid)) {
      return false;
    }

    final table = _tableForEntityKind(kind);
    if (table == null) return false;

    final deletedAt = serverItem['deleted_at']?.toString();
    final isDeleted =
        (deletedAt != null && deletedAt.isNotEmpty) ||
        serverItem['operation']?.toString().toUpperCase() == 'DELETE';

    if (isDeleted) {
      await db.delete(table, where: 'uuid = ?', whereArgs: [clientUuid]);
      return true;
    }

    final attrsRaw = serverItem['attributes_json'];
    final attrs = attrsRaw is Map
        ? Map<String, dynamic>.from(attrsRaw)
        : (attrsRaw is String && attrsRaw.trim().isNotEmpty
            ? Map<String, dynamic>.from(jsonDecode(attrsRaw) as Map)
            : <String, dynamic>{});

    final projectId =
        (attrs['project_id'] ??
                serverItem['project_id'] ??
                Project.defaultProjectId)
            .toString();

    // Ensure project exists locally to satisfy hierarchy expectations.
    final projExists = await db.query(
      'projects',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [projectId],
      limit: 1,
    );
    if (projExists.isEmpty) {
      final nowIso = DateTime.now().toIso8601String();
      await db.insert('projects', {
        'id': projectId,
        'uuid': projectId,
        'name': attrs['project_name']?.toString() ?? 'Proyek Workspace',
        'created_at': nowIso,
        'updated_at': nowIso,
        'status': 'active',
        'version': 1,
        'sync_status': 'synced',
      });
    }

    final existingRows = await db.query(
      table,
      columns: ['id'],
      where: 'uuid = ?',
      whereArgs: [clientUuid],
      limit: 1,
    );
    final existingId = existingRows.isNotEmpty ? existingRows.first['id'] as int : null;

    final serverVersion =
        (serverItem['version'] as num?)?.toInt() ??
        (serverItem['server_version'] as num?)?.toInt() ??
        1;
    final nowIso = DateTime.now().toIso8601String();
    final syncedIso = (syncedAtIso != null && syncedAtIso.trim().isNotEmpty)
        ? syncedAtIso.trim()
        : (serverItem['synced_at']?.toString() ?? nowIso);
    final updatedAt = serverItem['updated_at']?.toString() ?? nowIso;
    final createdAt = serverItem['created_at']?.toString() ?? updatedAt;

    final geom = serverItem['geometry'] is Map
        ? Map<String, dynamic>.from(serverItem['geometry'] as Map)
        : const <String, dynamic>{};
    final coords = geom['coordinates'];

    switch (kind) {
      case 'TRACK':
        final trackValues = {
          'uuid': clientUuid,
          'project_id': projectId,
          'name': (serverItem['name'] ?? 'Track').toString(),
          'start_time':
              serverItem['started_at']?.toString() ?? createdAt,
          'end_time': serverItem['ended_at']?.toString(),
          'distance':
              (serverItem['distance_meters'] as num?)?.toDouble() ?? 0.0,
          'duration_seconds':
              (serverItem['duration_seconds'] as num?)?.toInt() ?? 0,
          'version': serverVersion,
          'updated_at': updatedAt,
          'deleted_at': null,
          'sync_status': 'synced',
          'synced_at': syncedIso,
        };
        int trackId;
        if (existingId != null) {
          trackId = existingId;
          await db.update('tracks', trackValues, where: 'id = ?', whereArgs: [trackId]);
        } else {
          trackId = await db.insert('tracks', trackValues);
        }

        // Replace track_points from LineString coordinates if provided
        if (coords is List && coords.isNotEmpty) {
          await db.delete('track_points', where: 'track_id = ?', whereArgs: [trackId]);
          final batch = db.batch();
          final baseTime = DateTime.tryParse(trackValues['start_time'].toString()) ?? DateTime.now();
          for (var i = 0; i < coords.length; i++) {
            final pt = coords[i];
            if (pt is! List || pt.length < 2) continue;
            final lon = (pt[0] as num).toDouble();
            final lat = (pt[1] as num).toDouble();
            final alt = pt.length >= 3 ? (pt[2] as num?)?.toDouble() : null;
            batch.insert('track_points', {
              'uuid': DeviceIdentityService.generateUuidV4(),
              'track_id': trackId,
              'track_uuid': clientUuid,
              'latitude': lat,
              'longitude': lon,
              'altitude': alt,
              'event_type': 'FRI',
              'timestamp': baseTime.add(Duration(seconds: i)).toIso8601String(),
              'updated_at': updatedAt,
              'sync_status': 'synced',
            });
          }
          await batch.commit(noResult: true);
        }

        final eventsRaw = attrs['track_events'];
        if (eventsRaw is List) {
          await db.delete('track_events', where: 'track_id = ?', whereArgs: [trackId]);
          for (final ev in eventsRaw) {
            if (ev is! Map) continue;
            await db.insert('track_events', {
              'uuid': ev['uuid']?.toString() ?? DeviceIdentityService.generateUuidV4(),
              'track_id': trackId,
              'track_uuid': clientUuid,
              'type': (ev['type'] ?? 'pause').toString(),
              'timestamp': ev['timestamp']?.toString() ?? updatedAt,
              'latitude': (ev['latitude'] as num?)?.toDouble(),
              'longitude': (ev['longitude'] as num?)?.toDouble(),
              'updated_at': updatedAt,
              'sync_status': 'synced',
            });
          }
        }
        return true;

      case 'WAYPOINT':
        final ptCoords = coords is List ? coords : const [0.0, 0.0];
        final lon = ptCoords.isNotEmpty ? (ptCoords[0] as num).toDouble() : 0.0;
        final lat = ptCoords.length > 1 ? (ptCoords[1] as num).toDouble() : 0.0;
        final alt = ptCoords.length > 2
            ? (ptCoords[2] as num?)?.toDouble()
            : (attrs['altitude'] as num?)?.toDouble();

        final cleanAttrs = Map<String, dynamic>.from(attrs)
          ..remove('project_id')
          ..remove('project_name')
          ..remove('altitude')
          ..remove('accuracy');

        final wpValues = {
          'uuid': clientUuid,
          'project_id': projectId,
          'name': (serverItem['name'] ?? 'Waypoint').toString(),
          'description': serverItem['notes']?.toString(),
          'category': (serverItem['category'] ?? 'Other').toString(),
          'latitude': lat,
          'longitude': lon,
          'altitude': alt,
          'accuracy': (attrs['accuracy'] as num?)?.toDouble(),
          'created_at': createdAt,
          'updated_at': updatedAt,
          'deleted_at': null,
          'attributes_json': cleanAttrs.isNotEmpty ? jsonEncode(cleanAttrs) : null,
          'version': serverVersion,
          'sync_status': 'synced',
          'synced_at': syncedIso,
        };
        if (existingId != null) {
          await db.update('waypoints', wpValues, where: 'id = ?', whereArgs: [existingId]);
        } else {
          await db.insert('waypoints', wpValues);
        }
        return true;

      case 'FIELD_MARKING':
        final ptCoords = coords is List ? coords : const [0.0, 0.0];
        final lon = ptCoords.isNotEmpty ? (ptCoords[0] as num).toDouble() : 0.0;
        final lat = ptCoords.length > 1 ? (ptCoords[1] as num).toDouble() : 0.0;
        final alt = ptCoords.length > 2
            ? (ptCoords[2] as num?)?.toDouble()
            : (attrs['altitude'] as num?)?.toDouble();

        int? localTrackId;
        final trackUuid = attrs['track_uuid']?.toString();
        if (trackUuid != null && trackUuid.isNotEmpty) {
          final tRows = await db.query(
            'tracks',
            columns: ['id'],
            where: 'uuid = ?',
            whereArgs: [trackUuid],
            limit: 1,
          );
          if (tRows.isNotEmpty) localTrackId = tRows.first['id'] as int;
        }

        final cleanAttrs = Map<String, dynamic>.from(attrs)
          ..remove('project_id')
          ..remove('project_name')
          ..remove('track_uuid')
          ..remove('altitude')
          ..remove('accuracy')
          ..remove('heading')
          ..remove('speed');

        final fmValues = {
          'uuid': clientUuid,
          'project_id': projectId,
          'track_id': localTrackId,
          'track_uuid': trackUuid,
          'title': (serverItem['name'] ?? 'Field Marking').toString(),
          'category': (serverItem['category'] ?? 'Other').toString(),
          'note': serverItem['notes']?.toString(),
          'latitude': lat,
          'longitude': lon,
          'altitude': alt,
          'accuracy': (attrs['accuracy'] as num?)?.toDouble(),
          'heading': (attrs['heading'] as num?)?.toDouble(),
          'speed': (attrs['speed'] as num?)?.toDouble(),
          'created_at': createdAt,
          'updated_at': updatedAt,
          'deleted_at': null,
          'attributes_json': cleanAttrs.isNotEmpty ? jsonEncode(cleanAttrs) : null,
          'version': serverVersion,
          'sync_status': 'synced',
          'synced_at': syncedIso,
        };
        if (existingId != null) {
          await db.update('field_markings', fmValues, where: 'id = ?', whereArgs: [existingId]);
        } else {
          await db.insert('field_markings', fmValues);
        }
        return true;

      case 'LINE':
        final lineCoords = coords is List ? coords : const [];
        final cleanAttrs = Map<String, dynamic>.from(attrs)
          ..remove('project_id')
          ..remove('project_name')
          ..remove('color_value')
          ..remove('stroke_width');

        final lineValues = {
          'uuid': clientUuid,
          'project_id': projectId,
          'name': (serverItem['name'] ?? 'Line').toString(),
          'category': (serverItem['category'] ?? 'Other').toString(),
          'description': serverItem['notes']?.toString(),
          'points_json': jsonEncode(lineCoords),
          'length_meters':
              (serverItem['distance_meters'] as num?)?.toDouble() ?? 0.0,
          'color_value': (attrs['color_value'] as num?)?.toInt() ?? 0xFF2196F3,
          'stroke_width': (attrs['stroke_width'] as num?)?.toDouble() ?? 3.0,
          'created_at': createdAt,
          'updated_at': updatedAt,
          'deleted_at': null,
          'attributes_json': cleanAttrs.isNotEmpty ? jsonEncode(cleanAttrs) : null,
          'version': serverVersion,
          'sync_status': 'synced',
          'synced_at': syncedIso,
        };
        if (existingId != null) {
          await db.update('lines', lineValues, where: 'id = ?', whereArgs: [existingId]);
        } else {
          await db.insert('lines', lineValues);
        }
        return true;

      case 'POLYGON':
        final ringCoords = (coords is List && coords.isNotEmpty && coords.first is List)
            ? (coords.first as List)
            : (coords is List ? coords : const []);
        final cleanAttrs = Map<String, dynamic>.from(attrs)
          ..remove('project_id')
          ..remove('project_name')
          ..remove('area_square_meters')
          ..remove('perimeter_meters')
          ..remove('fill_color_value')
          ..remove('stroke_color_value')
          ..remove('stroke_width');

        final areaValues = {
          'uuid': clientUuid,
          'project_id': projectId,
          'name': (serverItem['name'] ?? 'Area').toString(),
          'category': (serverItem['category'] ?? 'Other').toString(),
          'description': serverItem['notes']?.toString(),
          'points_json': jsonEncode(ringCoords),
          'area_square_meters':
              (attrs['area_square_meters'] as num?)?.toDouble() ?? 0.0,
          'perimeter_meters':
              (attrs['perimeter_meters'] as num?)?.toDouble() ??
              (serverItem['distance_meters'] as num?)?.toDouble() ??
              0.0,
          'fill_color_value':
              (attrs['fill_color_value'] as num?)?.toInt() ?? 0x334CAF50,
          'stroke_color_value':
              (attrs['stroke_color_value'] as num?)?.toInt() ?? 0xFF4CAF50,
          'stroke_width': (attrs['stroke_width'] as num?)?.toDouble() ?? 2.0,
          'created_at': createdAt,
          'updated_at': updatedAt,
          'deleted_at': null,
          'attributes_json': cleanAttrs.isNotEmpty ? jsonEncode(cleanAttrs) : null,
          'version': serverVersion,
          'sync_status': 'synced',
          'synced_at': syncedIso,
        };
        if (existingId != null) {
          await db.update('areas', areaValues, where: 'id = ?', whereArgs: [existingId]);
        } else {
          await db.insert('areas', areaValues);
        }
        return true;
    }
    return false;
  }

  Future<void> applyKeepServerConflictResolution(SyncConflict conflict) async {
    final db = await TrackDatabase.instance.database;
    await db.delete(
      'sync_outbox',
      where: 'client_uuid = ?',
      whereArgs: [conflict.clientUuid],
    );
    if (conflict.serverPayload.isNotEmpty) {
      await upsertPulledEntity(
        {
          ...conflict.serverPayload,
          'entity_kind': conflict.entityKind,
          'client_uuid': conflict.clientUuid,
          if (conflict.serverVersion != null) 'version': conflict.serverVersion,
        },
        forceOverwrite: true,
      );
    }
    await markConflictResolved(conflict.id);
  }

  Future<void> applyKeepClientConflictResolution(
    SyncConflict conflict, {
    int? resolvedVersion,
  }) async {
    final db = await TrackDatabase.instance.database;
    final table = _tableForEntityKind(conflict.entityKind);
    final nowIso = DateTime.now().toIso8601String();
    if (resolvedVersion != null && table != null) {
      await db.update(
        table,
        {
          'version': resolvedVersion,
          'sync_status': 'synced',
          'synced_at': nowIso,
          'updated_at': nowIso,
        },
        where: 'uuid = ?',
        whereArgs: [conflict.clientUuid],
      );
      await db.delete(
        'sync_outbox',
        where: 'client_uuid = ?',
        whereArgs: [conflict.clientUuid],
      );
    } else if (table != null) {
      // Re-enqueue local mutation using serverVersion as base_version so next push succeeds.
      final rows = await db.query(
        table,
        columns: ['id', 'deleted_at'],
        where: 'uuid = ?',
        whereArgs: [conflict.clientUuid],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final localId = rows.first['id'] as int;
        final isDeleted = rows.first['deleted_at'] != null;
        final nextBase = conflict.serverVersion ?? conflict.clientVersion ?? 0;
        await db.update(
          table,
          {'sync_status': 'pending', 'synced_at': null, 'updated_at': nowIso},
          where: 'id = ?',
          whereArgs: [localId],
        );
        await db.delete(
          'sync_outbox',
          where: 'client_uuid = ?',
          whereArgs: [conflict.clientUuid],
        );
        await _enqueueSyncMutation(
          db,
          entityKind: conflict.entityKind,
          localTable: table,
          localId: localId,
          clientUuid: conflict.clientUuid,
          operation: isDeleted ? 'DELETE' : 'UPDATE',
          baseVersion: nextBase,
        );
      }
    }
    await markConflictResolved(conflict.id);
  }

  static String? _tableForEntityKind(String entityKind) {
    switch (entityKind.toUpperCase()) {
      case 'TRACK':
        return 'tracks';
      case 'WAYPOINT':
        return 'waypoints';
      case 'FIELD_MARKING':
        return 'field_markings';
      case 'LINE':
        return 'lines';
      case 'POLYGON':
        return 'areas';
      default:
        return null;
    }
  }

  // ==================== MOBILE PACKAGES PERSISTENCE ====================

  Future<void> upsertMobilePackages(List<MobilePackage> packages) async {
    final db = await TrackDatabase.instance.database;
    for (final pkg in packages) {
      final existing = await getMobilePackageById(pkg.id);
      if (existing != null) {
        final sameVersion =
            (pkg.version != null && pkg.version == existing.version) ||
            (pkg.checksumSha256 != null &&
                pkg.checksumSha256 == existing.checksumSha256);
        final nextStatus = existing.isDownloaded
            ? (sameVersion ? 'ready' : 'update_available')
            : pkg.status;
        await db.update(
          'mobile_packages',
          pkg
              .copyWith(
                localPath: existing.localPath,
                extractedPaths: existing.extractedPaths,
                downloadedAt: existing.downloadedAt,
                status: nextStatus,
              )
              .toMap(),
          where: 'id = ?',
          whereArgs: [pkg.id],
        );
      } else {
        await db.insert(
          'mobile_packages',
          pkg.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    }
  }

  Future<List<MobilePackage>> getMobilePackages() async {
    final db = await TrackDatabase.instance.database;
    final rows = await db.query(
      'mobile_packages',
      orderBy: 'updated_at DESC',
    );
    return rows.map(MobilePackage.fromMap).toList();
  }

  Future<MobilePackage?> getMobilePackageById(String id) async {
    final db = await TrackDatabase.instance.database;
    final rows = await db.query(
      'mobile_packages',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return MobilePackage.fromMap(rows.first);
  }

  Future<void> saveMobilePackageState(MobilePackage pkg) async {
    final db = await TrackDatabase.instance.database;
    await db.insert(
      'mobile_packages',
      pkg.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
