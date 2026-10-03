import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/data/project_repository.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/gnss/domain/providers/gnss_providers.dart';
import 'package:geotrack/features/gnss/domain/models/gnss_status_data.dart';
import 'package:geotrack/features/map/presentation/screens/map_screen.dart';
import 'package:geotrack/features/map/presentation/widgets/map_top_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final testProject = Project(
    id: 'proj-p03-01',
    name: 'Proyek Perkebunan Sawit',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  Position createTestPosition({required double lat, required double lon, double acc = 4.2}) {
    return Position(
      latitude: lat,
      longitude: lon,
      timestamp: DateTime.now(),
      accuracy: acc,
      altitude: 25.0,
      altitudeAccuracy: 1.0,
      heading: 0.0,
      headingAccuracy: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
    );
  }

  Widget createTestWidget({
    Position? position,
    bool emitPosition = true,
    GnssStatusData? gnssData,
    VoidCallback? onOpenMenu,
    VoidCallback? onPickMap,
  }) {
    return ProviderScope(
      overrides: [
        currentLocationProvider.overrideWith(
          (ref) => emitPosition && position != null
              ? Stream.value(position)
              : const Stream.empty(),
        ),
        gnssStatusProvider.overrideWith(
          (ref) => gnssData != null ? Stream.value(gnssData) : const Stream.empty(),
        ),
        trackingStatsProvider.overrideWith(
          (ref) => TrackingStatsNotifier(initListeners: false),
        ),
        activeProjectProvider.overrideWith(
          (ref) => ActiveProjectNotifier(ProjectRepository())
            ..state = AsyncValue.data(testProject),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: MapTopBar(
            onOpenMenu: onOpenMenu ?? () {},
            onPickMap: onPickMap ?? () {},
          ),
        ),
      ),
    );
  }

  group('P0.3: Coordinate Clipboard Copy Tests', () {
    String? capturedClipboard;

    setUp(() {
      capturedClipboard = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall methodCall) async {
          if (methodCall.method == 'Clipboard.setData') {
            capturedClipboard = (methodCall.arguments as Map)['text'] as String?;
            return null;
          } else if (methodCall.method == 'Clipboard.getData') {
            return {'text': capturedClipboard};
          }
          return null;
        },
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    testWidgets('TEST 01: Coordinate Pill is displayed in MapTopBar with live coordinates', (tester) async {
      final pos = createTestPosition(lat: -6.1753924, lon: 106.8271528);

      await tester.pumpWidget(createTestWidget(position: pos));
      await tester.pump();

      expect(find.byIcon(Icons.copy), findsOneWidget);
      expect(find.text('-6.17539, 106.82715'), findsOneWidget);
    });

    testWidgets('TEST 02 & TEST 03 & TEST 04: Tapping Coordinate Pill copies 6 decimal WGS84 coordinates to Clipboard', (tester) async {
      final pos = createTestPosition(lat: -6.1753924, lon: 106.8271528);

      await tester.pumpWidget(createTestWidget(position: pos));
      await tester.pump();

      final pillFinder = find.byIcon(Icons.copy);
      expect(pillFinder, findsOneWidget);

      await tester.tap(pillFinder);
      await tester.pump();

      // Expected format: 6 decimal places
      const expectedText = '-6.175392, 106.827153';
      expect(capturedClipboard, equals(expectedText));
    });

    testWidgets('TEST 05: Success SnackBar is displayed after successful copy', (tester) async {
      final pos = createTestPosition(lat: 3.595195, lon: 98.672223);

      await tester.pumpWidget(createTestWidget(position: pos));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.copy));
      await tester.pump();

      const expectedText = '3.595195, 98.672223';
      expect(find.text('Koordinat disalin: $expectedText'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('TEST 06 & TEST 07: When coordinate is not available, clipboard is untouched and warning SnackBar is shown', (tester) async {
      capturedClipboard = 'PREVIOUS_UNTOUCHED_CLIPBOARD';

      await tester.pumpWidget(createTestWidget(emitPosition: false));
      await tester.pump();

      expect(find.text('No GPS'), findsOneWidget);

      // Tap the pill
      await tester.tap(find.text('No GPS'));
      await tester.pump();

      // Clipboard must remain unchanged
      expect(capturedClipboard, equals('PREVIOUS_UNTOUCHED_CLIPBOARD'));

      // Warning message is displayed
      expect(find.text('Lokasi GPS belum tersedia'), findsOneWidget);
    });

    testWidgets('TEST 08 & TEST 09: MapTopBar elements (project selector, GNSS, buttons) remain interactive and non-regressive', (tester) async {
      bool menuTapped = false;
      bool pickMapTapped = false;

      final pos = createTestPosition(lat: -6.175392, lon: 106.827153);

      await tester.pumpWidget(createTestWidget(
        position: pos,
        onOpenMenu: () => menuTapped = true,
        onPickMap: () => pickMapTapped = true,
      ));
      await tester.pump();

      // Check project selector is visible
      expect(find.text('Proyek Perkebunan Sawit'), findsOneWidget);
      expect(find.byIcon(Icons.folder_shared_outlined), findsOneWidget);

      // Check GNSS badge is visible
      expect(find.text('±4.2m'), findsOneWidget);

      // Tap action buttons
      await tester.tap(find.byIcon(Icons.folder_open));
      await tester.pump();
      expect(pickMapTapped, isTrue);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      expect(menuTapped, isTrue);
    });
  });
}
