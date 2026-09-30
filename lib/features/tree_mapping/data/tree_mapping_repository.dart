import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'tree_mapping_database.dart';
import '../domain/models/tree_mapping_record.dart';
import '../domain/models/tree_mapping_session.dart';

/// Repository layer for tree mapping persistence and sync queue management.
class TreeMappingRepository {
  final TreeMappingDatabase _db;

  TreeMappingRepository({TreeMappingDatabase? db})
      : _db = db ?? TreeMappingDatabase.instance;

  // ==================== SESSION ====================

  Future<void> saveSession(TreeMappingSession session) =>
      _db.insertSession(session);

  Future<void> updateSession(TreeMappingSession session) =>
      _db.updateSession(session);

  Future<TreeMappingSession?> getSession(String id) => _db.getSession(id);

  Future<TreeMappingSession?> getSessionScoped(String id, String projectId) =>
      _db.getSessionScoped(id, projectId);

  Future<List<TreeMappingSession>> getAllSessions() => _db.getAllSessions();

  Future<List<TreeMappingSession>> getSessionsByProject(String projectId) =>
      _db.getSessionsByProject(projectId);
  
  Future<void> deleteSession(String sessionId) => _db.deleteSession(sessionId);

  Future<int> deleteSessionScoped(String sessionId, String projectId) =>
      _db.deleteSessionScoped(sessionId, projectId);

  Future<({int total, int left, int right})> getSessionTreeStats(String sessionId) =>
      _db.getSessionTreeStats(sessionId);

  // ==================== RECORDS ====================

  /// Saves a confirmed tree record and enqueues it for server sync.
  Future<int> saveConfirmedTree(TreeMappingRecord record) async {
    final recordId = await _db.insertRecord(record);

    // Also add to sync queue
    final payload = jsonEncode(record.toSyncPayload());
    await _db.enqueueSync(recordId, payload);

    // Update session tree count
    final treeCount = await _db.getTreeCountForSession(record.sessionId);
    final session = await _db.getSession(record.sessionId);
    if (session != null) {
      await _db.updateSession(session.copyWith(treeCount: treeCount));
    }

    debugPrint('[TreeMappingRepo] Saved confirmed tree $recordId (${record.trackId}) and enqueued sync.');
    return recordId;
  }

  Future<List<TreeMappingRecord>> getSessionRecords(String sessionId) =>
      _db.getRecordsBySession(sessionId);

  Future<List<TreeMappingRecord>> getConfirmedRecords() =>
      _db.getConfirmedRecords();

  Future<List<TreeMappingRecord>> getConfirmedRecordsByProject(String projectId) =>
      _db.getConfirmedRecordsByProject(projectId);

  // ==================== SYNC ====================

  Future<({int synced, int pending, int failed})> getSyncStats() =>
      _db.getSyncStats();

  Future<List<Map<String, dynamic>>> getPendingSyncItems({int limit = 50}) =>
      _db.getPendingSyncItems(limit: limit);

  Future<void> markSynced(int queueId) => _db.markSynced(queueId);

  Future<void> markSyncFailed(int queueId) => _db.markSyncFailed(queueId);
}
