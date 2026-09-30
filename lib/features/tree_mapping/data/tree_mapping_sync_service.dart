import 'package:flutter/foundation.dart';
import 'tree_mapping_database.dart';

/// Manages offline-first synchronization of tree mapping records to the server.
///
/// Flow: SQLite → PENDING → network available → POST sync → SYNCED / FAILED
///
/// If no backend endpoint exists, records remain as PENDING
/// and the UI displays "SYNC PENDING".
class TreeMappingSyncService {
  final TreeMappingDatabase _db;

  /// Base URL for the tree mapping API endpoint.
  /// Set to null or empty when no backend is available yet.
  final String? apiBaseUrl;

  TreeMappingSyncService({
    TreeMappingDatabase? db,
    this.apiBaseUrl,
  }) : _db = db ?? TreeMappingDatabase.instance;

  /// Attempts to sync all pending items.
  ///
  /// Returns the count of successfully synced items.
  Future<int> syncPendingItems() async {
    if (apiBaseUrl == null || apiBaseUrl!.isEmpty) {
      debugPrint('[TreeMappingSync] No API endpoint configured. Records remain PENDING.');
      return 0;
    }

    final pendingItems = await _db.getPendingSyncItems();
    int syncedCount = 0;

    for (final item in pendingItems) {
      final queueId = item['id'] as int;
      final payloadJson = item['payload_json'] as String;

      try {
        // NOTE: When a real backend endpoint is available, replace this
        // with actual HTTP POST using the project's existing HTTP client.
        debugPrint('[TreeMappingSync] Queue $queueId (len: ${payloadJson.length}): No backend endpoint. Remains PENDING.');
      } catch (e) {
        debugPrint('[TreeMappingSync] Queue $queueId sync error: $e');
        await _db.markSyncFailed(queueId);
      }
    }

    return syncedCount;
  }

  /// Gets current sync statistics.
  Future<({int synced, int pending, int failed})> getStats() =>
      _db.getSyncStats();
}
