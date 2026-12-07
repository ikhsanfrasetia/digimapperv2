import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../auth/domain/services/device_identity_service.dart';
import '../../../core/network/central_api_client.dart';
import '../../tracking/data/track_database.dart';
import '../domain/models/sync_models.dart';
import 'media_upload_service.dart';

/// Offline-first synchronization engine bridging local SQLite (`tracks.db` v14)
/// and Central Backend API (`/api/v1/sync/*`).
///
/// Order of a sync cycle:
/// 1. Upload pending watermarked photos (`MediaUploadService`) for dirty
///    `FIELD_MARKING` and `WAYPOINT` items before pushing metadata.
/// 2. Batch push `sync_outbox` mutations to `POST /api/v1/sync/push` with
///    `Idempotency-Key`.
/// 3. Pull delta changes from `GET /api/v1/sync/pull?since=<iso>&limit=200`
///    without overwriting locally dirty (`pending`) records.
/// 4. Refresh unresolved conflicts from `GET /api/v1/sync/conflicts`.
class CentralSyncEngine {
  static const String _lastPullCursorKey = 'last_pull_cursor';
  static const String _lastSyncedAtKey = 'last_synced_at';
  static const int _pushBatchSize = 50;
  static const int _pullPageLimit = 200;

  final CentralApiClient _apiClient;
  final MediaUploadService _mediaUploadService;
  final TrackDatabase _db;
  final Future<String> Function() _installationIdResolver;

  CentralSyncEngine({
    required CentralApiClient apiClient,
    required MediaUploadService mediaUploadService,
    required Future<String> Function() installationIdResolver,
    TrackDatabase? db,
  }) : _apiClient = apiClient,
       _mediaUploadService = mediaUploadService,
       _installationIdResolver = installationIdResolver,
       _db = db ?? TrackDatabase.instance;

  Future<SyncSummary> getSummary({
    bool isSyncing = false,
    String? lastError,
  }) async {
    final pending = await _db.getPendingSyncCount();
    final conflicts = await _db.getOpenConflictCount();
    final lastSyncedRaw = await _db.getSyncState(_lastSyncedAtKey);
    return SyncSummary(
      pendingCount: pending,
      conflictCount: conflicts,
      lastSyncedAt: lastSyncedRaw != null
          ? DateTime.tryParse(lastSyncedRaw)
          : null,
      isSyncing: isSyncing,
      lastError: lastError,
    );
  }

  /// Runs a full push -> pull -> conflict refresh cycle.
  Future<SyncExecutionResult> syncNow() async {
    final installationId = await _installationIdResolver();

    var uploadedPhotos = 0;
    var pushedCount = 0;
    var pulledCount = 0;
    var conflictCount = 0;

    // 1 + 2. Push pending outbox batches (uploading photos before item push)
    final seenBatchKeys = <String>{};
    while (true) {
      final batch = await _db.getPendingOutboxItems(limit: _pushBatchSize);
      if (batch.isEmpty) break;

      final batchSignature = batch
          .map((e) => '${e.id}:${e.operationId}:${e.updatedAt.toIso8601String()}')
          .join('|');
      if (!seenBatchKeys.add(batchSignature)) {
        // Prevent infinite loop if items stay pending after error handling.
        break;
      }

      // Upload pending photos for waypoints/field markings in this batch
      for (final item in batch) {
        if (item.operation == 'DELETE' || item.localId == null) continue;
        if (item.entityKind == 'FIELD_MARKING') {
          uploadedPhotos += await _mediaUploadService.uploadPhotosForFieldMarking(
            item.localId!,
          );
        } else if (item.entityKind == 'WAYPOINT') {
          uploadedPhotos += await _mediaUploadService.uploadPhotosForWaypoint(
            item.localId!,
          );
        }
      }

      final payloadItems = <Map<String, dynamic>>[];
      final activeOutboxItems = <SyncOutboxItem>[];

      for (final item in batch) {
        final payload = await _buildPushItemPayload(item);
        if (payload != null) {
          payloadItems.add(payload);
          activeOutboxItems.add(item);
        } else if (item.id != null) {
          await _db.markOutboxItemFailed(
            item.id!,
            'Record lokal (${item.localTable}#${item.localId}) tidak ditemukan.',
          );
        }
      }

      if (payloadItems.isEmpty) break;

      final idempotencyKey = DeviceIdentityService.generateUuidV4();
      final response = await _apiClient.postJson(
        '/sync/push',
        extraHeaders: {'Idempotency-Key': idempotencyKey},
        body: {
          'device_installation_id': installationId,
          'items': payloadItems,
        },
      );

      final outcome = await _reconcilePushResponse(
        sentItems: activeOutboxItems,
        sentPayloads: payloadItems,
        response: response,
      );
      pushedCount += outcome.pushed;
      conflictCount += outcome.conflicts;

      if (batch.length < _pushBatchSize) break;
    }

    // 3. Pull delta updates
    pulledCount = await _pullAllDeltaPages();

    // 4. Refresh conflict list from server
    final serverConflicts = await fetchConflicts();
    if (serverConflicts.length > conflictCount) {
      conflictCount = serverConflicts.length;
    }

    await _db.setSyncState(
      _lastSyncedAtKey,
      DateTime.now().toUtc().toIso8601String(),
    );

    return SyncExecutionResult(
      pushedCount: pushedCount,
      pulledCount: pulledCount,
      conflictCount: conflictCount,
      uploadedPhotosCount: uploadedPhotos,
    );
  }

  /// Returns locally cached open conflicts without making a network request.
  Future<List<SyncConflict>> getCachedOpenConflicts() async {
    return await _db.getOpenConflicts();
  }

  /// Fetches open conflicts from `GET /api/v1/sync/conflicts` and caches them.
  Future<List<SyncConflict>> fetchConflicts() async {
    try {
      final response = await _apiClient.getJson('/sync/conflicts');
      final rawList =
          response['conflicts'] ?? response['items'] ?? response['data'];
      if (rawList is List) {
        for (final entry in rawList) {
          if (entry is Map) {
            final conflict = SyncConflict.fromApiJson(
              Map<String, dynamic>.from(entry),
            );
            if (conflict.id.isNotEmpty) {
              await _db.upsertConflict(conflict);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('CentralSyncEngine.fetchConflicts error: $e');
    }
    return await _db.getOpenConflicts();
  }

  /// Resolves a sync conflict using `'KEEP_SERVER'` or `'KEEP_CLIENT'`.
  Future<void> resolveConflict(
    SyncConflict conflict,
    String resolution,
  ) async {
    final normalized = resolution.toUpperCase();
    if (normalized != 'KEEP_SERVER' && normalized != 'KEEP_CLIENT') {
      throw ArgumentError('Unsupported conflict resolution: $resolution');
    }

    final response = await _apiClient.postJson(
      '/sync/conflicts/${conflict.id}/resolve',
      body: {'resolution': normalized},
    );

    if (normalized == 'KEEP_SERVER') {
      final serverEntity = response['entity'] ?? response['item'];
      final updatedConflict = serverEntity is Map
          ? SyncConflict(
              id: conflict.id,
              entityKind: conflict.entityKind,
              clientUuid: conflict.clientUuid,
              serverVersion:
                  (response['version'] as num?)?.toInt() ??
                  (serverEntity['version'] as num?)?.toInt() ??
                  conflict.serverVersion,
              clientVersion: conflict.clientVersion,
              serverPayload: Map<String, dynamic>.from(serverEntity),
              clientPayload: conflict.clientPayload,
              reason: conflict.reason,
              status: 'RESOLVED',
              createdAt: conflict.createdAt,
              resolvedAt: DateTime.now(),
            )
          : conflict;
      await _db.applyKeepServerConflictResolution(updatedConflict);
    } else {
      final serverEntity = response['entity'] ?? response['item'];
      final resolvedVer =
          (response['version'] as num?)?.toInt() ??
          (response['server_version'] as num?)?.toInt() ??
          (serverEntity is Map
              ? (serverEntity['version'] as num?)?.toInt()
              : null);
      await _db.applyKeepClientConflictResolution(
        conflict,
        resolvedVersion: resolvedVer,
      );
    }
  }

  // ==================== PUSH PAYLOAD BUILDERS ====================

  Future<Map<String, dynamic>?> _buildPushItemPayload(
    SyncOutboxItem item,
  ) async {
    if (item.operation == 'DELETE') {
      return {
        'operation_id': item.operationId,
        'entity_kind': item.entityKind,
        'client_uuid': item.clientUuid,
        'operation': 'DELETE',
        'base_version': item.baseVersion,
        'source_srid': 4326,
      };
    }

    final localId = item.localId;
    if (localId == null) {
      if (item.payloadJson != null && item.payloadJson!.trim().isNotEmpty) {
        try {
          final parsed = jsonDecode(item.payloadJson!);
          if (parsed is Map) {
            return {
              ...Map<String, dynamic>.from(parsed),
              'operation_id': item.operationId,
              'entity_kind': item.entityKind,
              'client_uuid': item.clientUuid,
              'operation': item.operation,
              'base_version': item.baseVersion,
              'source_srid': 4326,
            };
          }
        } catch (_) {}
      }
      return null;
    }

    switch (item.entityKind.toUpperCase()) {
      case 'TRACK':
        final track = await _db.getTrackById(localId);
        if (track == null) return null;
        final points = await _db.getPointsForTrack(localId);
        final events = await _db.getEventsForTrack(localId);

        Map<String, dynamic>? geometry;
        if (points.length >= 2) {
          geometry = {
            'type': 'LineString',
            'coordinates': points
                .map(
                  (pt) => [
                    pt.longitude,
                    pt.latitude,
                    if (pt.altitude != null) pt.altitude!,
                  ],
                )
                .toList(),
          };
        } else if (points.length == 1) {
          final pt = points.first;
          geometry = {
            'type': 'Point',
            'coordinates': [
              pt.longitude,
              pt.latitude,
              if (pt.altitude != null) pt.altitude!,
            ],
          };
        }

        return {
          'operation_id': item.operationId,
          'entity_kind': 'TRACK',
          'client_uuid': item.clientUuid,
          'operation': item.operation,
          'base_version': item.baseVersion,
          'name': track.name,
          'category': 'TRACK',
          'notes': null,
          'geometry': ?geometry,
          'source_srid': 4326,
          'attributes_json': {
            'project_id': track.projectId,
            'track_events': events
                .map(
                  (e) => {
                    'uuid': e.uuid,
                    'type': e.type.name,
                    'timestamp': e.timestamp.toIso8601String(),
                    'latitude': e.latitude,
                    'longitude': e.longitude,
                  },
                )
                .toList(),
            'points_timestamps': points
                .map((pt) => pt.timestamp.toIso8601String())
                .toList(),
            'points_metadata': points
                .map(
                  (pt) => {
                    'timestamp': pt.timestamp.toIso8601String(),
                    'event_type': pt.eventType,
                    if (pt.heading != null) 'heading': pt.heading,
                  },
                )
                .toList(),
          },
          'started_at': track.startTime.toIso8601String(),
          'ended_at': track.endTime?.toIso8601String(),
          'distance_meters': track.distance,
          'duration_seconds': track.duration.inSeconds,
          'point_count': points.length,
        };

      case 'WAYPOINT':
        final wp = await _db.getWaypointById(localId);
        if (wp == null) return null;
        final wpPhotos = await _db.getPhotosForWaypoint(localId);
        final photosMeta = wpPhotos.isNotEmpty
            ? wpPhotos
                  .map(
                    (p) => {
                      'uuid': p.uuid,
                      'file_path': p.filePath,
                      if (p.originalFilePath != null)
                        'original_file_path': p.originalFilePath,
                      if (p.storageObjectId != null)
                        'storage_object_id': p.storageObjectId,
                      if (p.remoteUrl != null) 'remote_url': p.remoteUrl,
                      if (p.checksumSha256 != null)
                        'checksum_sha256': p.checksumSha256,
                      if (p.fileSize != null) 'file_size': p.fileSize,
                      if (p.mimeType != null) 'mime_type': p.mimeType,
                      'latitude': p.latitude,
                      'longitude': p.longitude,
                      if (p.altitude != null) 'altitude': p.altitude,
                      if (p.accuracy != null) 'accuracy': p.accuracy,
                      if (p.heading != null) 'heading': p.heading,
                      if (p.speed != null) 'speed': p.speed,
                      'has_timestamp_overlay': p.hasTimestampOverlay ? 1 : 0,
                      'created_at': p.createdAt.toIso8601String(),
                    },
                  )
                  .toList()
            : wp.photos;

        final attrs = <String, dynamic>{
          ...wp.customAttributes,
          'project_id': wp.projectId,
          if (wp.altitude != null) 'altitude': wp.altitude,
          if (wp.accuracy != null) 'accuracy': wp.accuracy,
          'photos': photosMeta,
        };

        return {
          'operation_id': item.operationId,
          'entity_kind': 'WAYPOINT',
          'client_uuid': item.clientUuid,
          'operation': item.operation,
          'base_version': item.baseVersion,
          'name': wp.name,
          'category': wp.category,
          'notes': wp.description,
          'geometry': {
            'type': 'Point',
            'coordinates': [
              wp.longitude,
              wp.latitude,
              if (wp.altitude != null) wp.altitude!,
            ],
          },
          'source_srid': 4326,
          'attributes_json': attrs,
          'started_at': wp.createdAt.toIso8601String(),
          'ended_at': null,
          'distance_meters': 0,
          'duration_seconds': 0,
          'point_count': 1,
        };

      case 'FIELD_MARKING':
        final marking = await _db.getFieldMarkingById(localId);
        if (marking == null) return null;
        final markingPhotos = await _db.getPhotosForMarking(localId);
        final photosMeta = markingPhotos
            .map(
              (p) => {
                'uuid': p.uuid,
                'file_path': p.filePath,
                if (p.originalFilePath != null)
                  'original_file_path': p.originalFilePath,
                if (p.storageObjectId != null)
                  'storage_object_id': p.storageObjectId,
                if (p.remoteUrl != null) 'remote_url': p.remoteUrl,
                if (p.checksumSha256 != null)
                  'checksum_sha256': p.checksumSha256,
                if (p.fileSize != null) 'file_size': p.fileSize,
                if (p.mimeType != null) 'mime_type': p.mimeType,
                'latitude': p.latitude,
                'longitude': p.longitude,
                if (p.altitude != null) 'altitude': p.altitude,
                if (p.accuracy != null) 'accuracy': p.accuracy,
                if (p.heading != null) 'heading': p.heading,
                if (p.speed != null) 'speed': p.speed,
                'has_timestamp_overlay': p.hasTimestampOverlay ? 1 : 0,
                'created_at': p.createdAt.toIso8601String(),
              },
            )
            .toList();

        final attrs = <String, dynamic>{
          ...marking.customAttributes,
          'project_id': marking.projectId,
          if (marking.trackId != null) 'track_id': marking.trackId,
          if (marking.trackUuid != null) 'track_uuid': marking.trackUuid,
          if (marking.altitude != null) 'altitude': marking.altitude,
          if (marking.accuracy != null) 'accuracy': marking.accuracy,
          if (marking.heading != null) 'heading': marking.heading,
          if (marking.speed != null) 'speed': marking.speed,
          'photos': photosMeta,
        };

        return {
          'operation_id': item.operationId,
          'entity_kind': 'FIELD_MARKING',
          'client_uuid': item.clientUuid,
          'operation': item.operation,
          'base_version': item.baseVersion,
          'name': marking.title,
          'category': marking.category,
          'notes': marking.note,
          'geometry': {
            'type': 'Point',
            'coordinates': [
              marking.longitude,
              marking.latitude,
              if (marking.altitude != null) marking.altitude!,
            ],
          },
          'source_srid': 4326,
          'attributes_json': attrs,
          'started_at': marking.createdAt.toIso8601String(),
          'ended_at': null,
          'distance_meters': 0,
          'duration_seconds': 0,
          'point_count': 1,
        };

      case 'LINE':
        final line = await _db.getLineById(localId);
        if (line == null) return null;
        final coords = line.points
            .map((pt) => [pt.longitude, pt.latitude])
            .toList();
        final Map<String, dynamic>? geometry;
        if (coords.length >= 2) {
          geometry = {'type': 'LineString', 'coordinates': coords};
        } else if (coords.length == 1) {
          geometry = {'type': 'Point', 'coordinates': coords.first};
        } else {
          geometry = null;
        }
        return {
          'operation_id': item.operationId,
          'entity_kind': 'LINE',
          'client_uuid': item.clientUuid,
          'operation': item.operation,
          'base_version': item.baseVersion,
          'name': line.name,
          'category': line.category,
          'notes': line.description,
          'geometry': ?geometry,
          'source_srid': 4326,
          'attributes_json': {
            ...line.customAttributes,
            'project_id': line.projectId,
            'color_value': line.colorValue,
            'stroke_width': line.strokeWidth,
            'length_meters': line.lengthMeters,
          },
          'started_at': line.createdAt.toIso8601String(),
          'ended_at': null,
          'distance_meters': line.lengthMeters,
          'duration_seconds': 0,
          'point_count': line.points.length,
        };

      case 'POLYGON':
        final area = await _db.getAreaById(localId);
        if (area == null) return null;
        final ring = area.points
            .map((pt) => [pt.longitude, pt.latitude])
            .toList();
        if (ring.length >= 3) {
          final first = ring.first;
          final last = ring.last;
          if (first[0] != last[0] || first[1] != last[1]) {
            ring.add([first[0], first[1]]);
          }
        }
        final Map<String, dynamic>? geometry = ring.length >= 4
            ? {
                'type': 'Polygon',
                'coordinates': [ring],
              }
            : null;
        return {
          'operation_id': item.operationId,
          'entity_kind': 'POLYGON',
          'client_uuid': item.clientUuid,
          'operation': item.operation,
          'base_version': item.baseVersion,
          'name': area.name,
          'category': area.category,
          'notes': area.description,
          'geometry': ?geometry,
          'source_srid': 4326,
          'attributes_json': {
            ...area.customAttributes,
            'project_id': area.projectId,
            'area_square_meters': area.areaSquareMeters,
            'perimeter_meters': area.perimeterMeters,
            'fill_color_value': area.fillColorValue,
            'stroke_color_value': area.strokeColorValue,
            'stroke_width': area.strokeWidth,
          },
          'started_at': area.createdAt.toIso8601String(),
          'ended_at': null,
          'distance_meters': area.perimeterMeters,
          'duration_seconds': 0,
          'point_count': area.points.length,
        };

      default:
        return null;
    }
  }

  // ==================== PUSH RECONCILIATION & PULL ====================

  Future<({int pushed, int conflicts})> _reconcilePushResponse({
    required List<SyncOutboxItem> sentItems,
    required List<Map<String, dynamic>> sentPayloads,
    required Map<String, dynamic> response,
  }) async {
    var pushed = 0;
    var conflicts = 0;

    final byOpId = <String, SyncOutboxItem>{};
    final payloadByUuid = <String, Map<String, dynamic>>{};
    for (var i = 0; i < sentItems.length; i++) {
      final item = sentItems[i];
      byOpId[item.operationId] = item;
      payloadByUuid[item.clientUuid] = sentPayloads[i];
    }

    final rawResults =
        response['results'] ?? response['items'] ?? response['applied'];
    final handledOpIds = <String>{};

    if (rawResults is List) {
      for (final rawEntry in rawResults) {
        if (rawEntry is! Map) continue;
        final entry = Map<String, dynamic>.from(rawEntry);
        final opId =
            (entry['operation_id'] ?? entry['operationId'] ?? '').toString();
        final uuid =
            (entry['client_uuid'] ?? entry['clientUuid'] ?? '').toString();
        final matched =
            byOpId[opId] ??
            sentItems.cast<SyncOutboxItem?>().firstWhere(
              (it) => it?.clientUuid == uuid,
              orElse: () => null,
            );
        if (matched == null) continue;
        handledOpIds.add(matched.operationId);

        final status = (entry['status'] ?? 'APPLIED').toString().toUpperCase();
        if (status == 'CONFLICT') {
          conflicts++;
          final conflictPayload = entry['conflict'] is Map
              ? Map<String, dynamic>.from(entry['conflict'] as Map)
              : <String, dynamic>{
                  'id':
                      (entry['conflict_id'] ??
                              entry['id'] ??
                              DeviceIdentityService.generateUuidV4())
                          .toString(),
                  'entity_kind': matched.entityKind,
                  'client_uuid': matched.clientUuid,
                  'server_version': entry['server_version'] ?? entry['version'],
                  'client_version': matched.baseVersion,
                  'server_payload': entry['server_payload'] ?? const {},
                  'client_payload':
                      payloadByUuid[matched.clientUuid] ?? const {},
                  'reason': entry['reason'] ?? entry['message'] ?? 'Konflik versi',
                  'status': 'OPEN',
                };
          final conflict = SyncConflict.fromApiJson(conflictPayload);
          await _db.upsertConflict(conflict);
          if (matched.id != null) {
            await _db.markOutboxItemConflict(
              matched.id!,
              conflict.reason ?? 'Konflik versi server',
            );
          }
        } else if (status == 'ERROR' || status == 'FAILED' || status == 'REJECTED') {
          if (matched.id != null) {
            await _db.markOutboxItemFailed(
              matched.id!,
              (entry['error'] ?? entry['message'] ?? 'Push ditolak').toString(),
            );
          }
        } else {
          final nextVersion =
              (entry['version'] as num?)?.toInt() ??
              (entry['server_version'] as num?)?.toInt() ??
              (matched.baseVersion + 1);
          final syncedAtIso =
              (entry['synced_at'] ??
                      entry['updated_at'] ??
                      response['server_time'] ??
                      response['synced_at'])
                  ?.toString();
          await _db.markOutboxItemSynced(
            item: matched,
            newVersion: nextVersion,
            syncedAtIso: syncedAtIso,
          );
          pushed++;
        }
      }
    }

    // Handle explicit top-level `conflicts` array if returned separately
    final rawConflicts = response['conflicts'];
    if (rawConflicts is List) {
      for (final rawEntry in rawConflicts) {
        if (rawEntry is! Map) continue;
        final conflict = SyncConflict.fromApiJson(
          Map<String, dynamic>.from(rawEntry),
        );
        if (conflict.id.isEmpty) continue;
        await _db.upsertConflict(conflict);
        final matched = sentItems.cast<SyncOutboxItem?>().firstWhere(
          (it) => it?.clientUuid == conflict.clientUuid,
          orElse: () => null,
        );
        if (matched != null) {
          handledOpIds.add(matched.operationId);
          if (matched.id != null) {
            await _db.markOutboxItemConflict(
              matched.id!,
              conflict.reason ?? 'Konflik versi server',
            );
          }
          conflicts++;
        }
      }
    }

    // If backend returned minimal acknowledgement `{ok: true, applied_count: N}` without per-item array
    if (handledOpIds.isEmpty && response['ok'] != false) {
      final serverSyncedIso =
          (response['server_time'] ?? response['synced_at'])?.toString();
      for (final item in sentItems) {
        await _db.markOutboxItemSynced(
          item: item,
          newVersion: item.baseVersion + 1,
          syncedAtIso: serverSyncedIso,
        );
        pushed++;
      }
    }

    return (pushed: pushed, conflicts: conflicts);
  }

  Future<int> _pullAllDeltaPages() async {
    var cursor = await _db.getSyncState(_lastPullCursorKey);
    var pulledTotal = 0;

    for (var page = 0; page < 50; page++) {
      final query = <String, String>{
        'limit': _pullPageLimit.toString(),
        if (cursor != null && cursor.isNotEmpty) 'since': cursor,
      };
      final response = await _apiClient.getJson(
        '/sync/pull',
        queryParameters: query,
      );

      final rawItems = response['items'] ?? response['data'] ?? const [];
      if (rawItems is! List || rawItems.isEmpty) {
        final nextCursor = _extractPullCursor(response);
        if (nextCursor != null && nextCursor.isNotEmpty) {
          await _db.setSyncState(_lastPullCursorKey, nextCursor);
        }
        break;
      }

      String? lastUpdatedInBatch;
      final batchSyncedIso =
          (response['server_time'] ?? response['synced_at'])?.toString();
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        final applied = await _db.upsertPulledEntity(
          item,
          syncedAtIso:
              (item['synced_at'] ?? batchSyncedIso)?.toString(),
        );
        if (applied) pulledTotal++;
        final upd = item['updated_at']?.toString();
        if (upd != null && upd.isNotEmpty) {
          lastUpdatedInBatch = upd;
        }
      }

      final nextCursor = _extractPullCursor(response) ?? lastUpdatedInBatch;
      if (nextCursor != null && nextCursor.isNotEmpty) {
        cursor = nextCursor;
        await _db.setSyncState(_lastPullCursorKey, cursor);
      }

      final hasMore =
          response['has_more'] == true ||
          response['hasMore'] == true ||
          rawItems.length >= _pullPageLimit;
      if (!hasMore) break;
    }

    return pulledTotal;
  }

  String? _extractPullCursor(Map<String, dynamic> response) {
    return (response['next_since'] ??
            response['nextSince'] ??
            response['next_cursor'] ??
            response['server_time'] ??
            response['synced_at'])
        ?.toString();
  }
}
