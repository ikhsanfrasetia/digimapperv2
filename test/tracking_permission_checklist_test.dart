import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/auth/domain/providers/auth_providers.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/tracking/presentation/widgets/tracking_permission_checklist_sheet.dart';
import 'package:permission_handler/permission_handler.dart';

class _FakePermissionAdapter implements TrackingPermissionAdapter {
  bool gpsEnabled = true;
  bool locationWhenInUse = false;
  bool locationWhenInUsePermDenied = false;
  bool locationAlways = false;
  bool locationAlwaysPermDenied = false;
  bool notification = false;
  bool notificationPermDenied = false;
  bool battery = false;
  bool batteryPermDenied = false;
  bool activity = false;
  bool activityPermDenied = false;

  bool grantAlwaysOnRequest = false;
  bool grantNotificationOnRequest = false;
  int requestWhenInUseCalls = 0;
  int requestAlwaysCalls = 0;
  int requestNotificationCalls = 0;
  int requestBatteryCalls = 0;
  int requestActivityCalls = 0;
  int openAppSettingsCalls = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => gpsEnabled;

  @override
  Future<TrackingPermissionSnapshot> checkSnapshot() async {
    return TrackingPermissionSnapshot(
      locationWhenInUse: locationWhenInUse,
      locationWhenInUsePermanentlyDenied: locationWhenInUsePermDenied,
      locationAlways: locationAlways,
      locationAlwaysPermanentlyDenied: locationAlwaysPermDenied,
      notification: notification,
      notificationPermanentlyDenied: notificationPermDenied,
      ignoreBatteryOptimizations: battery,
      ignoreBatteryPermanentlyDenied: batteryPermDenied,
      activityRecognition: activity,
      activityRecognitionPermanentlyDenied: activityPermDenied,
    );
  }

  @override
  Future<PermissionStatus> requestLocationWhenInUse() async {
    requestWhenInUseCalls++;
    return locationWhenInUse
        ? PermissionStatus.granted
        : (locationWhenInUsePermDenied
              ? PermissionStatus.permanentlyDenied
              : PermissionStatus.denied);
  }

  @override
  Future<PermissionStatus> requestLocationAlways() async {
    requestAlwaysCalls++;
    if (grantAlwaysOnRequest) locationAlways = true;
    return locationAlways
        ? PermissionStatus.granted
        : (locationAlwaysPermDenied
              ? PermissionStatus.permanentlyDenied
              : PermissionStatus.denied);
  }

  @override
  Future<PermissionStatus> requestNotification() async {
    requestNotificationCalls++;
    if (grantNotificationOnRequest) notification = true;
    return notification
        ? PermissionStatus.granted
        : (notificationPermDenied
              ? PermissionStatus.permanentlyDenied
              : PermissionStatus.denied);
  }

  @override
  Future<PermissionStatus> requestIgnoreBatteryOptimizations() async {
    requestBatteryCalls++;
    return battery
        ? PermissionStatus.granted
        : (batteryPermDenied
              ? PermissionStatus.permanentlyDenied
              : PermissionStatus.denied);
  }

  @override
  Future<PermissionStatus> requestActivityRecognition() async {
    requestActivityCalls++;
    return activity
        ? PermissionStatus.granted
        : (activityPermDenied
              ? PermissionStatus.permanentlyDenied
              : PermissionStatus.denied);
  }

  @override
  Future<bool> openSystemAppSettings() async {
    openAppSettingsCalls++;
    return true;
  }
}

class _FakeTrackingStatsNotifier extends TrackingStatsNotifier {
  int startCalls = 0;
  String? lastTrackName;
  bool? lastPromptOptionalActivity;

  _FakeTrackingStatsNotifier(Ref ref) : super(ref: ref, initListeners: false);

  @override
  Future<TrackingStartResult> start(
    String trackName, {
    String? projectId,
    bool promptOptionalActivity = true,
  }) async {
    startCalls++;
    lastTrackName = trackName;
    lastPromptOptionalActivity = promptOptionalActivity;
    return const TrackingStartResult.started();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TrackingPermissionChecklistSheet', () {
    testWidgets(
      'Lanjutkan Tracking disabled until mandatory permissions granted; allows skipping recommended',
      (tester) async {
        final adapter = _FakePermissionAdapter()
          ..locationWhenInUse = true
          ..locationAlways = false
          ..notification = false
          ..battery = false
          ..activity = false;

        TrackingChecklistOutcome? outcome;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () async {
                    outcome = await TrackingPermissionChecklistSheet.show(
                      ctx,
                      isStartFlow: true,
                      adapter: adapter,
                    );
                  },
                  child: const Text('OPEN'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN'));
        await tester.pumpAndSettle();

        expect(find.text('Lokasi Sepanjang Waktu'), findsOneWidget);
        expect(find.text('Notifikasi Layanan'), findsOneWidget);
        expect(find.text('Bebas Pembatasan Baterai'), findsOneWidget);
        expect(find.text('Deteksi Aktivitas Fisik'), findsOneWidget);

        // Primary button disabled initially
        final btnBefore = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Lanjutkan Tracking'),
        );
        expect(btnBefore.onPressed, isNull);

        // Grant notification via button
        adapter.grantNotificationOnRequest = true;
        await tester.tap(find.widgetWithText(FilledButton, 'Aktifkan').at(1));
        await tester.pumpAndSettle();
        expect(adapter.requestNotificationCalls, equals(1));

        // Still disabled because locationAlways is false
        final btnMid = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Lanjutkan Tracking'),
        );
        expect(btnMid.onPressed, isNull);

        // Grant locationAlways via smart flow (shows rationale dialog first!)
        adapter.grantAlwaysOnRequest = true;
        await tester.tap(find.widgetWithText(FilledButton, 'Aktifkan').first);
        await tester.pumpAndSettle();
        expect(find.text('Pilih "Izinkan sepanjang waktu"'), findsOneWidget);

        await tester.tap(find.text('Buka Izin Lokasi'));
        await tester.pumpAndSettle();
        expect(adapter.requestAlwaysCalls, equals(1));

        // Even though battery & activity are still false, Lanjutkan Tracking is enabled!
        final btnAfter = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Lanjutkan Tracking'),
        );
        expect(btnAfter.onPressed, isNotNull);

        await tester.tap(find.text('Lanjutkan Tracking'));
        await tester.pumpAndSettle();
        expect(outcome?.proceed, isTrue);
      },
    );

    testWidgets(
      'Auto-refreshes all 4 permission states on AppLifecycleState.resumed',
      (tester) async {
        final adapter = _FakePermissionAdapter();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TrackingPermissionChecklistSheet(
                isStartFlow: false,
                adapter: adapter,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Lanjutkan Tracking'),
              )
              .onPressed,
          isNull,
        );

        // User enables permissions in Android Settings and returns to app
        adapter
          ..locationWhenInUse = true
          ..locationAlways = true
          ..notification = true
          ..battery = true
          ..activity = true;

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Lanjutkan Tracking'),
              )
              .onPressed,
          isNotNull,
        );
        expect(find.widgetWithText(FilledButton, 'Aktifkan'), findsNothing);
      },
    );

    testWidgets(
      'Smart locationAlways requests locationWhenInUse first and opens settings when permanentlyDenied',
      (tester) async {
        final adapter = _FakePermissionAdapter()
          ..locationWhenInUse = false
          ..locationAlways = false
          ..notificationPermDenied = true;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TrackingPermissionChecklistSheet(
                adapter: adapter,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tapping Aktifkan on Lokasi Sepanjang Waktu calls requestLocationWhenInUse first
        await tester.tap(find.widgetWithText(FilledButton, 'Aktifkan').first);
        await tester.pumpAndSettle();
        expect(adapter.requestWhenInUseCalls, equals(1));
        expect(adapter.requestAlwaysCalls, equals(0));

        // Notification is permanentlyDenied -> button says Pengaturan & calls openAppSettings
        await tester.tap(find.widgetWithText(FilledButton, 'Pengaturan').first);
        await tester.pumpAndSettle();
        expect(adapter.openAppSettingsCalls, equals(1));
      },
    );

    testWidgets(
      'startTrackingWithPermissionGate prompts once when mandatory missing and auto-starts on Lanjutkan Tracking',
      (tester) async {
        final adapter = _FakePermissionAdapter()
          ..gpsEnabled = true
          ..locationWhenInUse = true
          ..locationAlways = false
          ..grantAlwaysOnRequest = true
          ..notification = true
          ..battery = false
          ..activity = false;

        _FakeTrackingStatsNotifier? fakeNotifier;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appGateStatusProvider.overrideWithValue(AppGateStatus.licenseActive),
              trackingStatsProvider.overrideWith((ref) {
                fakeNotifier = _FakeTrackingStatsNotifier(ref);
                return fakeNotifier!;
              }),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (ctx, ref, _) => ElevatedButton(
                    onPressed: () {
                      startTrackingWithPermissionGate(
                        ctx,
                        ref,
                        trackName: 'Patroli Blok A',
                        adapter: adapter,
                        bypassPlatformCheck: true,
                      );
                    },
                    child: const Text('START'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('START'));
        await tester.pumpAndSettle();
        expect(find.text('Kesiapan Perekaman GPS'), findsOneWidget);
        expect(fakeNotifier?.startCalls ?? 0, equals(0));

        // Complete mandatory locationAlways and tap Lanjutkan Tracking
        await tester.tap(find.widgetWithText(FilledButton, 'Aktifkan').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Buka Izin Lokasi'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Lanjutkan Tracking'));
        await tester.pumpAndSettle();

        // Automatically started tracking & recorded skipped recommended permissions
        expect(fakeNotifier!.startCalls, equals(1));
        expect(fakeNotifier!.lastTrackName, equals('Patroli Blok A'));
        expect(fakeNotifier!.lastPromptOptionalActivity, isFalse);

        // Second start call skips checklist since mandatory granted & optional skipped
        await tester.tap(find.text('START'));
        await tester.pumpAndSettle();
        expect(find.text('Kesiapan Perekaman GPS'), findsNothing);
        expect(fakeNotifier!.startCalls, equals(2));
      },
    );
  });
}
