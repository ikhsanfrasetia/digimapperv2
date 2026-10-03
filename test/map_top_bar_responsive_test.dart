import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/data/project_repository.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/gnss/domain/models/gnss_status_data.dart';
import 'package:geotrack/features/gnss/domain/providers/gnss_providers.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/map/presentation/screens/map_screen.dart';
import 'package:geotrack/features/map/presentation/widgets/map_top_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final testProject = Project(
    id: 'proj-responsive-01',
    name: 'Proyek Kelapa Sawit Afdeling Tiga Barat Daya',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final testPosition = Position(
    latitude: -3.595214,
    longitude: 98.672218,
    accuracy: 2.1,
    altitude: 45.0,
    altitudeAccuracy: 1.0,
    heading: 90.0,
    headingAccuracy: 1.0,
    speed: 1.2,
    speedAccuracy: 0.2,
    timestamp: DateTime.now(),
  );

  final testGnssData = GnssStatusData(
    satellitesVisible: 24,
    satellitesUsedInFix: 16,
    averageCn0: 32.0,
    timestamp: DateTime.now(),
    satellites: const [],
  );

  Widget createTestWidget({
    required double width,
    required double height,
    VoidCallback? onPickMap,
    VoidCallback? onOpenMenu,
  }) {
    return ProviderScope(
      overrides: [
        activeProjectProvider.overrideWith(
          (ref) => ActiveProjectNotifier(ProjectRepository())
            ..state = AsyncValue.data(testProject),
        ),
        currentLocationProvider.overrideWith(
          (ref) => Stream.value(testPosition),
        ),
        gnssStatusProvider.overrideWith(
          (ref) => Stream.value(testGnssData),
        ),
        trackingStatsProvider.overrideWith(
          (ref) => TrackingStatsNotifier(initListeners: false),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              height: height,
              child: MapTopBar(
                onPickMap: onPickMap ?? () {},
                onOpenMenu: onOpenMenu ?? () {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  group('MapTopBar Responsive Layout Tests', () {
    testWidgets('TEST 01: Narrow Mobile Viewport (320dp) renders without RenderFlex overflow', (tester) async {
      await tester.pumpWidget(createTestWidget(width: 320, height: 120));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Proyek Kelapa Sawit'), findsOneWidget);
      expect(find.text('16/24'), findsOneWidget);
      expect(find.text('±2.1m'), findsOneWidget);
      expect(find.byIcon(Icons.folder_open), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsOneWidget);
    });

    testWidgets('TEST 02: Standard Mobile Viewport (360dp) renders without RenderFlex overflow', (tester) async {
      await tester.pumpWidget(createTestWidget(width: 360, height: 120));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Proyek Kelapa Sawit'), findsOneWidget);
      expect(find.text('-3.59521, 98.67222'), findsOneWidget);
      expect(find.byIcon(Icons.folder_open), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsOneWidget);
    });

    testWidgets('TEST 03: Tablet / Landscape Viewport (640dp) renders in single-row layout without overflow', (tester) async {
      await tester.pumpWidget(createTestWidget(width: 640, height: 60));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Proyek Kelapa Sawit'), findsOneWidget);
      expect(find.text('16/24'), findsOneWidget);
      expect(find.text('±2.1m'), findsOneWidget);
      expect(find.text('-3.59521, 98.67222'), findsOneWidget);
      expect(find.byIcon(Icons.folder_open), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsOneWidget);
    });

    testWidgets('TEST 04: Touch interaction triggers onPickMap and onOpenMenu callbacks', (tester) async {
      bool pickMapTriggered = false;
      bool openMenuTriggered = false;

      await tester.pumpWidget(
        createTestWidget(
          width: 360,
          height: 120,
          onPickMap: () => pickMapTriggered = true,
          onOpenMenu: () => openMenuTriggered = true,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.folder_open));
      await tester.pumpAndSettle();
      expect(pickMapTriggered, isTrue);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(openMenuTriggered, isTrue);
    });

    testWidgets('TEST 05: Tap coordinate pill copies coordinates and shows SnackBar', (tester) async {
      await tester.pumpWidget(createTestWidget(width: 360, height: 120));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.copy));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('Koordinat disalin'), findsOneWidget);
    });
  });
}
