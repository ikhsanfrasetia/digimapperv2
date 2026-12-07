import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geotrack/features/data_hub/presentation/screens/data_hub_screen.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/providers/gis_providers.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/map/domain/models/map_layer_state.dart';
import 'package:geotrack/features/map/domain/providers/imported_layers_provider.dart';
import 'package:geotrack/features/map/domain/providers/layer_manager_provider.dart';
import 'package:geotrack/features/map/presentation/widgets/layer_manager_sheet.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/projects/data/project_repository.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/sync/domain/models/sync_models.dart';
import 'package:geotrack/features/sync/domain/providers/sync_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/main.dart';
import 'package:latlong2/latlong.dart';

import 'helpers/test_db_helper.dart';

class _TestLinesNotifier extends LinesNotifier {
  _TestLinesNotifier(List<LineFeature> initial)
      : super(TrackDatabase.instance, Project.defaultProjectId) {
    state = AsyncValue.data(initial);
  }

  @override
  Future<void> loadLines() async {}
}

class _TestAreasNotifier extends AreasNotifier {
  _TestAreasNotifier(List<PolygonFeature> initial)
      : super(TrackDatabase.instance, Project.defaultProjectId) {
    state = AsyncValue.data(initial);
  }

  @override
  Future<void> loadAreas() async {}
}

class _TestImportedLayersNotifier extends ImportedLayersNotifier {
  _TestImportedLayersNotifier(List<ImportedMapLayer> initial)
      : super(TrackDatabase.instance, Project.defaultProjectId) {
    state = AsyncValue.data(initial);
  }

  @override
  Future<void> loadLayers() async {}

  @override
  Future<void> toggleVisibility(int id) async {
    final list = state.valueOrNull ?? const <ImportedMapLayer>[];
    state = AsyncValue.data([
      for (final l in list)
        if (l.id == id) l.copyWith(isVisible: !l.isVisible) else l,
    ]);
  }

  @override
  Future<void> setLayerVisibility(int id, bool visible) async {
    final list = state.valueOrNull ?? const <ImportedMapLayer>[];
    state = AsyncValue.data([
      for (final l in list)
        if (l.id == id) l.copyWith(isVisible: visible) else l,
    ]);
  }

  @override
  Future<void> setAllLayersVisibility(bool visible) async {
    final list = state.valueOrNull ?? const <ImportedMapLayer>[];
    state = AsyncValue.data([
      for (final l in list) l.copyWith(isVisible: visible),
    ]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDbHelper.initTestSqflite();
  });

  group('LayerManagerNotifier selective multi-layer state', () {
    test('defaults to unfiltered visibility with empty selective sets', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final state = container.read(layerManagerProvider);
      expect(state.useSelectiveFilter, isFalse);
      expect(state.selectiveItemCount, 0);
      expect(state.shouldRenderItem(LayerItemType.line, 10), isTrue);
      expect(state.shouldRenderItem(LayerItemType.area, 20), isTrue);
      expect(state.shouldRenderItem(LayerItemType.waypoint, 30), isTrue);
      expect(state.shouldRenderItem(LayerItemType.fieldMarking, 40), isTrue);
      expect(state.shouldRenderItem(LayerItemType.track, 50), isFalse);
    });

    test('toggleItem enables selective mode and parent category on add', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(layerManagerProvider.notifier);
      // Simulate user previously turning off lines category
      notifier.toggleLines();
      expect(container.read(layerManagerProvider).showLines, isFalse);

      notifier.toggleItem(LayerItemType.line, 7);
      var state = container.read(layerManagerProvider);
      expect(state.useSelectiveFilter, isTrue);
      expect(state.showLines, isTrue);
      expect(state.visibleLineIds, equals({7}));
      expect(state.shouldRenderItem(LayerItemType.line, 7), isTrue);
      expect(state.shouldRenderItem(LayerItemType.line, 8), isFalse);
      // Unchecked categories must not render in selective mode
      expect(state.shouldRenderItem(LayerItemType.area, 1), isFalse);

      // Add track alongside line (multi-layer combination)
      notifier.toggleItem(LayerItemType.track, 99);
      state = container.read(layerManagerProvider);
      expect(state.selectiveItemCount, 2);
      expect(state.shouldRenderItem(LayerItemType.line, 7), isTrue);
      expect(state.shouldRenderItem(LayerItemType.track, 99), isTrue);

      // Untoggle line
      notifier.toggleItem(LayerItemType.line, 7);
      state = container.read(layerManagerProvider);
      expect(state.visibleLineIds, isEmpty);
      expect(state.visibleTrackIds, equals({99}));
    });

    test('focusExclusiveItem isolates a single item and hides other overlays', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(layerManagerProvider.notifier);
      notifier.selectAllInCategory(LayerItemType.line, [1, 2]);
      notifier.selectAllInCategory(LayerItemType.area, [3]);
      notifier.toggleContour();

      notifier.focusExclusiveItem(LayerItemType.area, 3);
      final state = container.read(layerManagerProvider);
      expect(state.useSelectiveFilter, isTrue);
      expect(state.visibleAreaIds, equals({3}));
      expect(state.visibleLineIds, isEmpty);
      expect(state.visibleTrackIds, isEmpty);
      expect(state.visibleWaypointIds, isEmpty);
      expect(state.visibleFieldMarkingIds, isEmpty);
      expect(state.showAreas, isTrue);
      expect(state.showLines, isFalse);
      expect(state.showWaypoints, isFalse);
      expect(state.showFieldMarkings, isFalse);
      expect(state.showViewedTrack, isFalse);
      expect(state.showImportedVectors, isFalse);
      expect(state.showGeoJson, isFalse);
      expect(state.showContour, isFalse);
    });

    test('selectAllInCategory, clearCategory, and clearAllSelections work consistently', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(layerManagerProvider.notifier);
      notifier.selectAllInCategory(LayerItemType.waypoint, [11, 12, 13]);
      notifier.selectAllInCategory(LayerItemType.track, [21, 22]);

      var state = container.read(layerManagerProvider);
      expect(state.visibleWaypointIds, equals({11, 12, 13}));
      expect(state.visibleTrackIds, equals({21, 22}));
      expect(state.selectiveItemCount, 5);

      notifier.clearCategory(LayerItemType.waypoint);
      state = container.read(layerManagerProvider);
      expect(state.visibleWaypointIds, isEmpty);
      expect(state.visibleTrackIds, equals({21, 22}));
      expect(state.useSelectiveFilter, isTrue);

      notifier.clearAllSelections();
      state = container.read(layerManagerProvider);
      expect(state.useSelectiveFilter, isFalse);
      expect(state.selectiveItemCount, 0);
      expect(state.showWaypoints, isTrue);
      expect(state.showLines, isTrue);
      expect(state.showAreas, isTrue);
      expect(state.showImportedVectors, isTrue);
    });

    test('hideDataOverlays clears selective selections for reset canvas consistency', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(layerManagerProvider.notifier);
      notifier.toggleItem(LayerItemType.fieldMarking, 5);
      notifier.toggleItem(LayerItemType.track, 9);
      expect(container.read(layerManagerProvider).selectiveItemCount, 2);

      notifier.hideDataOverlays();
      final state = container.read(layerManagerProvider);
      expect(state.useSelectiveFilter, isFalse);
      expect(state.selectiveItemCount, 0);
      expect(state.showFieldMarkings, isFalse);
      expect(state.showViewedTrack, isFalse);
    });
  });

  group('Multi-layer checklist UI & integration', () {
    testWidgets('DataHub shows floating bar for multi-layer selection and focuses on single item', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime(2026, 12, 8, 9, 0);
      final lines = [
        LineFeature(
          id: 101,
          name: 'Jalan Utama A',
          category: 'Jalan',
          points: const [LatLng(3.595, 98.672), LatLng(3.596, 98.673)],
          lengthMeters: 150,
          createdAt: now,
        ),
        LineFeature(
          id: 102,
          name: 'Drainase B',
          category: 'Drainase',
          points: const [LatLng(3.597, 98.674), LatLng(3.598, 98.675)],
          lengthMeters: 140,
          createdAt: now,
        ),
      ];
      final areas = [
        PolygonFeature(
          id: 201,
          name: 'Blok Kebun 1',
          category: 'Kebun',
          points: const [
            LatLng(3.595, 98.672),
            LatLng(3.596, 98.672),
            LatLng(3.596, 98.673),
          ],
          areaSquareMeters: 5000,
          perimeterMeters: 300,
          createdAt: now,
        ),
      ];
      final tracks = [
        Track(
          id: 301,
          name: 'Patroli Pagi',
          startTime: now,
          distance: 1200,
          duration: const Duration(minutes: 15),
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWithValue(Project.defaultProjectId),
          activeProjectProvider.overrideWith((ref) => _StaticProjectNotifier()),
          syncSummaryProvider.overrideWith((ref) => _StaticSyncNotifier(ref)),
          fieldMarkingsProvider.overrideWith((ref) async => <FieldMarking>[
                FieldMarking(
                  id: 1,
                  title: 'Titik A',
                  latitude: 3.595,
                  longitude: 98.672,
                  createdAt: now,
                ),
              ]),
          waypointsProvider.overrideWith((ref) async => <Waypoint>[]),
          linesProvider.overrideWith((ref) => _TestLinesNotifier(lines)),
          areasProvider.overrideWith((ref) => _TestAreasNotifier(areas)),
          tracksProvider.overrideWith((ref) async => tracks),
          importedLayersProvider.overrideWith(
            (ref) => _TestImportedLayersNotifier(const <ImportedMapLayer>[]),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: DataHubScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to GARIS tab and tap "Pilih Semua"
      await tester.tap(find.text('GARIS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilih Semua'));
      await tester.pumpAndSettle();

      expect(container.read(layerManagerProvider).visibleLineIds, equals({101, 102}));
      expect(find.text('Tampilkan di Peta (2 Layer)'), findsOneWidget);

      // Tap "Lihat di Peta" on first line -> exclusive focus + switches to Map tab (0)
      await tester.tap(find.byTooltip('Lihat di Peta').first);
      await tester.pumpAndSettle();

      final afterFocus = container.read(layerManagerProvider);
      expect(afterFocus.visibleLineIds, equals({101}));
      expect(afterFocus.selectiveItemCount, 1);
      expect(container.read(navigationTabIndexProvider), 0);
      expect(container.read(mapFocusRequestProvider), isNotNull);

      // Reset selections via floating bar close icon after selecting again
      container.read(layerManagerProvider.notifier).selectAllInCategory(LayerItemType.area, [201]);
      await tester.pumpAndSettle();
      expect(find.text('Tampilkan di Peta (2 Layer)'), findsOneWidget);

      await tester.tap(find.byTooltip('Reset Centang'));
      await tester.pumpAndSettle();
      expect(container.read(layerManagerProvider).selectiveItemCount, 0);
      expect(container.read(layerManagerProvider).useSelectiveFilter, isFalse);
    });

    testWidgets('LayerManagerSheet shows selective banner and resets on Tampilkan Semua', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(layerManagerProvider.notifier).toggleItem(LayerItemType.track, 88);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: LayerManagerSheet()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Filter selektif aktif (1 item terpilih)'), findsOneWidget);
      await tester.tap(find.text('Tampilkan Semua'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(container.read(layerManagerProvider).useSelectiveFilter, isFalse);
      expect(container.read(layerManagerProvider).selectiveItemCount, 0);
      await tester.pump(const Duration(seconds: 12));
    });
  });
}

class _StaticProjectNotifier extends ActiveProjectNotifier {
  _StaticProjectNotifier() : super(_NoopProjectRepo()) {
    state = AsyncValue.data(Project.createDefault());
  }
}

class _NoopProjectRepo extends ProjectRepository {
  @override
  Future<Project> resolveInitialActiveProject() async => Project.createDefault();
}

class _StaticSyncNotifier extends SyncSummaryNotifier {
  _StaticSyncNotifier(super.ref) {
    state = const SyncSummary();
  }

  @override
  Future<void> refreshCounts() async {}
}
