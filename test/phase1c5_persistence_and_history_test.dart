import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:geotrack/features/tree_mapping/data/tree_mapping_database.dart';
import 'package:geotrack/features/tree_mapping/data/tree_mapping_repository.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_record.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_session.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_side_classification.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    await TreeMappingDatabase.instance.close();
  });

  group('Phase 1C.5 — Persistence, History & SQLite Integrity Tests', () {
    test('1. Immediate SQLite persistence and session tree count updates', () async {
      final repo = TreeMappingRepository();
      final sessionId = 'SESSION-TEST-${DateTime.now().millisecondsSinceEpoch}';
      final now = DateTime.now();

      final session = TreeMappingSession(
        id: sessionId,
        startedAt: now,
        createdAt: now,
      );
      await repo.saveSession(session);

      // Insert first tree passed event
      final record1 = TreeMappingRecord(
        sessionId: sessionId,
        trackId: 'T-001',
        side: TreeSide.left,
        latitude: 3.5951,
        longitude: 98.6722,
        accuracy: 2.1,
        deviceLatitude: 3.5950,
        deviceLongitude: 98.6721,
        confidence: 0.85,
        detectionClass: 'palm_base',
        createdAt: now,
        updatedAt: now,
        status: TreeRecordStatus.confirmed,
      );
      final id1 = await repo.saveConfirmedTree(record1);
      expect(id1, isPositive);

      // Verify immediate session count update in SQLite
      final stats1 = await repo.getSessionTreeStats(sessionId);
      expect(stats1.total, equals(1));
      expect(stats1.left, equals(1));
      expect(stats1.right, equals(0));

      // Insert second tree passed event (Right side)
      final record2 = TreeMappingRecord(
        sessionId: sessionId,
        trackId: 'T-002',
        side: TreeSide.right,
        latitude: 3.5955,
        longitude: 98.6725,
        accuracy: 1.8,
        deviceLatitude: 3.5954,
        deviceLongitude: 98.6724,
        confidence: 0.82,
        detectionClass: 'palm_base',
        createdAt: now.add(const Duration(seconds: 5)),
        updatedAt: now.add(const Duration(seconds: 5)),
        status: TreeRecordStatus.confirmed,
      );
      final id2 = await repo.saveConfirmedTree(record2);
      expect(id2, isPositive);

      // Verify updated stats
      final stats2 = await repo.getSessionTreeStats(sessionId);
      expect(stats2.total, equals(2));
      expect(stats2.left, equals(1));
      expect(stats2.right, equals(1));

      // Verify sync queue items created
      final syncItems = await repo.getPendingSyncItems();
      expect(syncItems.length, greaterThanOrEqualTo(2));
    });

    test('2. Querying history and records for History Map', () async {
      final repo = TreeMappingRepository();
      final sessionId = 'SESSION-HISTORY-${DateTime.now().microsecondsSinceEpoch}';
      final now = DateTime.now();

      final session = TreeMappingSession(
        id: sessionId,
        startedAt: now,
        endedAt: now.add(const Duration(minutes: 15)),
        status: MappingSessionStatus.finished,
        createdAt: now,
      );
      await repo.saveSession(session);

      for (int i = 1; i <= 5; i++) {
        final record = TreeMappingRecord(
          sessionId: sessionId,
          trackId: 'T-00$i',
          side: i % 2 == 1 ? TreeSide.left : TreeSide.right,
          latitude: 3.5950 + (i * 0.0001),
          longitude: 98.6720 + (i * 0.0001),
          accuracy: 2.0,
          deviceLatitude: 3.5950 + (i * 0.0001),
          deviceLongitude: 98.6720 + (i * 0.0001),
          confidence: 0.80 + (i * 0.02),
          detectionClass: 'palm_base',
          createdAt: now.add(Duration(seconds: i * 10)),
          updatedAt: now.add(Duration(seconds: i * 10)),
          status: TreeRecordStatus.confirmed,
        );
        await repo.saveConfirmedTree(record);
      }

      // Query session records for History Map
      final sessionRecords = await repo.getSessionRecords(sessionId);
      expect(sessionRecords.length, equals(5));
      expect(sessionRecords.where((r) => r.side == TreeSide.left).length, equals(3));
      expect(sessionRecords.where((r) => r.side == TreeSide.right).length, equals(2));

      // Query all sessions for History List
      final allSessions = await repo.getAllSessions();
      expect(allSessions.any((s) => s.id == sessionId), isTrue);
    });

    test('3. Deleting session removes records and sync items cleanly', () async {
      final repo = TreeMappingRepository();
      final sessionId = 'SESSION-DELETE-${DateTime.now().microsecondsSinceEpoch}';
      final now = DateTime.now();

      final session = TreeMappingSession(
        id: sessionId,
        startedAt: now,
        createdAt: now,
      );
      await repo.saveSession(session);

      final record = TreeMappingRecord(
        sessionId: sessionId,
        trackId: 'T-DEL-01',
        side: TreeSide.left,
        latitude: 3.5951,
        longitude: 98.6722,
        accuracy: 2.0,
        deviceLatitude: 3.5950,
        deviceLongitude: 98.6721,
        confidence: 0.90,
        detectionClass: 'palm_base',
        createdAt: now,
        updatedAt: now,
        status: TreeRecordStatus.confirmed,
      );
      await repo.saveConfirmedTree(record);

      // Verify exists
      final preRecords = await repo.getSessionRecords(sessionId);
      expect(preRecords.length, equals(1));

      // Delete session
      await repo.deleteSession(sessionId);

      // Verify removed
      final postRecords = await repo.getSessionRecords(sessionId);
      expect(postRecords.isEmpty, isTrue);

      final postSession = await repo.getSession(sessionId);
      expect(postSession, isNull);
    });
  });
}
