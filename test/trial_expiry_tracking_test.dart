import 'dart:async';
import 'dart:convert';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/domain/services/background_tracking_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'helpers/test_db_helper.dart';

class TestTrackingService extends Fake implements ServiceInstance {
  final events = <String, StreamController<Map<String, dynamic>?>>{};
  final messages = <String, List<Map<String, dynamic>?>>{};
  final ready = Completer<void>();
  final stopped = Completer<void>();

  @override
  Stream<Map<String, dynamic>?> on(String method) => events
      .putIfAbsent(
        method,
        () => StreamController<Map<String, dynamic>?>.broadcast(),
      )
      .stream;

  @override
  void invoke(String method, [Map<String, dynamic>? args]) {
    messages.putIfAbsent(method, () => []).add(args);
    events[method]?.add(args);
    if (method == 'service_ready' && !ready.isCompleted) ready.complete();
  }

  @override
  Future<void> stopSelf() async {
    if (!stopped.isCompleted) stopped.complete();
  }

  Future<void> close() async {
    for (final stream in events.values) {
      await stream.close();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final failFirst in [false, true]) {
    test(
      'expired recovery finalizes safely; database failure=$failFirst',
      () async {
        final database = await TestDbHelper.setupIsolatedTrackDatabase(
          'trial_expiry_$failFirst',
        );
        final service = TestTrackingService();
        final end = DateTime.now().subtract(const Duration(minutes: 1));
        final start = end.subtract(const Duration(minutes: 10));
        final id = await database.insertTrack(
          Track(name: 'Preserved survey', startTime: start),
        );
        final pointTime = end.subtract(const Duration(seconds: 2));
        SharedPreferences.setMockInitialValues({
          BackgroundTrackingService.trialDeadlineKey:
              end.millisecondsSinceEpoch,
          BackgroundTrackingService.checkpointKey: jsonEncode({
            'version': 1,
            'track_id': id,
            'track_name': 'Preserved survey',
            'status': 'recording',
            'start_time': start.toIso8601String(),
            'last_resume_time': start.toIso8601String(),
            'trial_deadline_ms': end.millisecondsSinceEpoch,
            'total_points_count': 1,
            'pending_points': [
              {
                'track_id': id,
                'latitude': -6.2,
                'longitude': 106.8,
                'timestamp': pointTime.toIso8601String(),
              },
            ],
          }),
        });
        final db = await database.database;
        if (failFirst) {
          await db.execute(
            "CREATE TRIGGER fail_trial_insert BEFORE INSERT ON track_points BEGIN SELECT RAISE(FAIL, 'test disk failure'); END",
          );
        }
        try {
          onStart(service);
          await service.ready.future.timeout(const Duration(seconds: 5));
          final prefs = await SharedPreferences.getInstance();
          if (failFirst) {
            expect(service.messages['track_stopped'], isNull);
            expect(service.messages['track_stop_failed'], isNotEmpty);
            final checkpoint = jsonDecode(
              prefs.getString(BackgroundTrackingService.checkpointKey)!,
            );
            expect(checkpoint['finalization_pending'], isTrue);
            expect(checkpoint['pending_points'], hasLength(1));
            expect((await database.getTrackById(id))!.endTime, isNull);
            await db.execute('DROP TRIGGER fail_trial_insert');
            service.invoke('stop_track');
            await service.stopped.future.timeout(const Duration(seconds: 5));
          }
          final saved = (await database.getTrackById(id))!;
          expect(
            saved.endTime!.millisecondsSinceEpoch,
            end.millisecondsSinceEpoch,
          );
          expect(await database.getPointsForTrack(id), hasLength(1));
          expect(
            prefs.getString(BackgroundTrackingService.checkpointKey),
            isNull,
          );
          expect(service.messages['track_started'], isNull);
          expect(service.messages['track_stopped'], hasLength(1));
        } finally {
          await service.close();
          await TestDbHelper.cleanupIsolatedTrackDatabase();
        }
      },
    );
  }
}
