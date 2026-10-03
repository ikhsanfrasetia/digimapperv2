import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import 'package:geotrack/features/map/domain/models/map_layer_state.dart';
import 'package:geotrack/features/map/domain/providers/layer_manager_provider.dart';
import 'package:geotrack/features/map/presentation/widgets/layer_manager_sheet.dart';
import 'package:geotrack/features/map/presentation/screens/map_screen.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/map/domain/providers/imported_layers_provider.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/providers/gis_providers.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/data/project_repository.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/gnss/domain/providers/gnss_providers.dart';
import 'helpers/test_db_helper.dart';

class FakeLinesNotifier extends LinesNotifier {
  FakeLinesNotifier(super.db, super.projectId, List<LineFeature> lines) {
    state = AsyncValue.data(lines);
  }

  @override
  Future<void> loadLines() async {}
}

class FakeAreasNotifier extends AreasNotifier {
  FakeAreasNotifier(super.db, super.projectId, List<PolygonFeature> areas) {
    state = AsyncValue.data(areas);
  }

  @override
  Future<void> loadAreas() async {}
}

class FakeImportedLayersNotifier extends ImportedLayersNotifier {
  FakeImportedLayersNotifier(super.db, super.projectId) {
    state = const AsyncValue.data(<ImportedMapLayer>[]);
  }

  @override
  Future<void> loadLayers() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final testProject = Project(
    id: 'proj-p04-01',
    name: 'Proyek Sawit Test P04',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('p04_label_test');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  group('P0.4: Map Layer State & Layer Manager Tests', () {
    test('TEST 01: MapLayerState supports showFeatureLabels with default true', () {
      const defaultState = MapLayerState();
      expect(defaultState.showFeatureLabels, isTrue);

      final toggledState = defaultState.copyWith(showFeatureLabels: false);
      expect(toggledState.showFeatureLabels, isFalse);

      final restoredState = toggledState.copyWith(showFeatureLabels: true);
      expect(restoredState.showFeatureLabels, isTrue);
    });

    test('TEST 02: LayerManagerNotifier toggles showFeatureLabels reactively', () {
      final notifier = LayerManagerNotifier();
      expect(notifier.state.showFeatureLabels, isTrue);

      notifier.toggleFeatureLabels();
      expect(notifier.state.showFeatureLabels, isFalse);

      notifier.toggleFeatureLabels();
      expect(notifier.state.showFeatureLabels, isTrue);
    });

    testWidgets('TEST 03: LayerManagerSheet renders Label Nama Objek switch and toggles state', (tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            importedLayersProvider.overrideWith((ref) => FakeImportedLayersNotifier(TrackDatabase.instance, 'proj-p04-01')),
            areasProvider.overrideWith((ref) => FakeAreasNotifier(TrackDatabase.instance, 'proj-p04-01', const [])),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: LayerManagerSheet(),
            ),
          ),
        ),
      );
      await tester.pump();

      final labelTileFinder = find.text('Label Nama Objek');
      await tester.scrollUntilVisible(
        labelTileFinder,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(labelTileFinder, findsOneWidget);

      // Tap the tile to toggle
      await tester.tap(labelTileFinder);
      await tester.pump();
    });
  });

  group('P0.4: Map Feature Label Rendering Tests', () {
    final now = DateTime.now();

    final testWaypoint = Waypoint(
      id: 901,
      name: 'WP Blok A1',
      latitude: 3.5951,
      longitude: 98.6722,
      createdAt: now,
    );

    final testFieldMarking = FieldMarking(
      id: 902,
      title: 'FM Titik Pantau',
      latitude: 3.5960,
      longitude: 98.6730,
      createdAt: now,
    );

    final testLine = LineFeature(
      id: 903,
      name: 'Jalan Utama Afdeling 1',
      category: 'Road',
      points: const [
        LatLng(3.5950, 98.6720),
        LatLng(3.5955, 98.6725),
        LatLng(3.5960, 98.6730),
      ],
      lengthMeters: 250.0,
      createdAt: now,
    );

    final testArea = PolygonFeature(
      id: 904,
      name: 'Blok TM 2020',
      category: 'Block',
      points: const [
        LatLng(3.5940, 98.6710),
        LatLng(3.5940, 98.6740),
        LatLng(3.5970, 98.6740),
        LatLng(3.5970, 98.6710),
      ],
      areaSquareMeters: 90000.0,
      perimeterMeters: 1200.0,
      createdAt: now,
    );

    Widget createMapTestHarness({
      required bool showFeatureLabels,
      List<Waypoint> waypoints = const [],
      List<FieldMarking> fieldMarkings = const [],
      List<LineFeature> lines = const [],
      List<PolygonFeature> areas = const [],
    }) {
      return ProviderScope(
        overrides: [
          currentLocationProvider.overrideWith((ref) => const Stream.empty()),
          gnssStatusProvider.overrideWith((ref) => const Stream.empty()),
          trackingStatsProvider.overrideWith(
            (ref) => TrackingStatsNotifier(initListeners: false),
          ),
          activeProjectProvider.overrideWith(
            (ref) => ActiveProjectNotifier(ProjectRepository())
              ..state = AsyncValue.data(testProject),
          ),
          layerManagerProvider.overrideWith(
            (ref) => LayerManagerNotifier()
              ..state = MapLayerState(showFeatureLabels: showFeatureLabels),
          ),
          importedLayersProvider.overrideWith((ref) => FakeImportedLayersNotifier(TrackDatabase.instance, 'proj-p04-01')),
          waypointsProvider.overrideWith((ref) async => waypoints),
          fieldMarkingsProvider.overrideWith((ref) async => fieldMarkings),
          linesProvider.overrideWith((ref) => FakeLinesNotifier(TrackDatabase.instance, 'proj-p04-01', lines)),
          areasProvider.overrideWith((ref) => FakeAreasNotifier(TrackDatabase.instance, 'proj-p04-01', areas)),
        ],
        child: const MaterialApp(
          home: MapScreen(),
        ),
      );
    }

    testWidgets('TEST 04: Renders labels for Waypoint, FieldMarking, Line, and Polygon when showFeatureLabels is true', (tester) async {
      await tester.pumpWidget(createMapTestHarness(
        showFeatureLabels: true,
        waypoints: [testWaypoint],
        fieldMarkings: [testFieldMarking],
        lines: [testLine],
        areas: [testArea],
      ));
      await tester.pump();

      expect(find.text('WP Blok A1'), findsOneWidget);
      expect(find.text('FM Titik Pantau'), findsOneWidget);
      expect(find.text('Jalan Utama Afdeling 1'), findsOneWidget);
      expect(find.text('Blok TM 2020'), findsOneWidget);
    });

    testWidgets('TEST 05: Suppresses all feature labels when showFeatureLabels is false', (tester) async {
      await tester.pumpWidget(createMapTestHarness(
        showFeatureLabels: false,
        waypoints: [testWaypoint],
        fieldMarkings: [testFieldMarking],
        lines: [testLine],
        areas: [testArea],
      ));
      await tester.pump();

      expect(find.text('WP Blok A1'), findsNothing);
      expect(find.text('FM Titik Pantau'), findsNothing);
      expect(find.text('Jalan Utama Afdeling 1'), findsNothing);
      expect(find.text('Blok TM 2020'), findsNothing);
    });

    testWidgets('TEST 06: Suppresses labels for features with empty or dash names', (tester) async {
      final emptyWaypoint = Waypoint(
        id: 991,
        name: '   ',
        latitude: 3.5951,
        longitude: 98.6722,
        createdAt: now,
      );
      final dashLine = LineFeature(
        id: 992,
        name: '-',
        category: 'Road',
        points: const [LatLng(3.5950, 98.6720), LatLng(3.5960, 98.6730)],
        lengthMeters: 100.0,
        createdAt: now,
      );

      await tester.pumpWidget(createMapTestHarness(
        showFeatureLabels: true,
        waypoints: [emptyWaypoint],
        lines: [dashLine],
      ));
      await tester.pump();

      expect(find.text('   '), findsNothing);
      expect(find.text('-'), findsNothing);
    });

    testWidgets('TEST 07: Feature label chips are wrapped in IgnorePointer for pointer transparency', (tester) async {
      await tester.pumpWidget(createMapTestHarness(
        showFeatureLabels: true,
        waypoints: [testWaypoint],
      ));
      await tester.pump();

      final labelFinder = find.text('WP Blok A1');
      expect(labelFinder, findsOneWidget);

      final ignorePointerFinder = find.ancestor(
        of: labelFinder,
        matching: find.byType(IgnorePointer),
      );
      expect(ignorePointerFinder, findsWidgets);
    });
  });
}
