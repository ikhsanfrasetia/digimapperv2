import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/domain/services/clock_watchdog_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ClockWatchdogService Tests', () {
    late SharedPreferences prefs;
    late ClockWatchdogService watchdog;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      watchdog = ClockWatchdogService(customPrefs: prefs);
    });

    test('1. Validates normal progressing time and advances high-water mark', () async {
      final now = DateTime.now();
      final lastValidatedMs = now.subtract(const Duration(days: 1)).millisecondsSinceEpoch;

      final result = await watchdog.validateSystemTime(
        lastValidatedAtMs: lastValidatedMs,
        customCurrentTime: now,
      );

      expect(result.isValid, isTrue);
      expect(result.status, equals(ClockValidationStatus.valid));

      final highWater = await watchdog.getHighWaterMark();
      expect(highWater, equals(now.millisecondsSinceEpoch));
    });

    test('2. Tier 1: Detects clock rollback before lastValidatedAt anchor', () async {
      final anchor = DateTime.now();
      final anchorMs = anchor.millisecondsSinceEpoch;

      // Simulate system clock set to 2 hours before server anchor
      final rolledBackTime = anchor.subtract(const Duration(hours: 2));

      final result = await watchdog.validateSystemTime(
        lastValidatedAtMs: anchorMs,
        customCurrentTime: rolledBackTime,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(ClockValidationStatus.serverAnchorRollback));
    });

    test('3. Tier 2: Detects clock rollback before local high-water mark', () async {
      final day1 = DateTime.now();
      final day2 = day1.add(const Duration(days: 2));

      // Advance high-water mark to day 2
      await watchdog.updateHighWaterMark(customTimeMs: day2.millisecondsSinceEpoch);

      // Now set current time back to day 1 (which is after server anchor, but before high-water)
      final result = await watchdog.validateSystemTime(
        lastValidatedAtMs: day1.subtract(const Duration(days: 5)).millisecondsSinceEpoch,
        customCurrentTime: day1,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(ClockValidationStatus.highWaterRollback));
    });

    test('4. Tier 4: Detects significant GNSS satellite time deviation', () async {
      final now = DateTime.now();
      final lastValidatedMs = now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch;

      // GNSS satellite reports time 2 hours ahead of device system clock
      final gnssTime = now.add(const Duration(hours: 2));

      final result = await watchdog.validateSystemTime(
        lastValidatedAtMs: lastValidatedMs,
        customCurrentTime: now,
        gnssUtcTime: gnssTime,
      );

      expect(result.isValid, isFalse);
      expect(result.status, equals(ClockValidationStatus.gnssDrift));
    });
  });
}
