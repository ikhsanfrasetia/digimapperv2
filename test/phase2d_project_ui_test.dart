import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:latlong2/latlong.dart';

import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/data/project_repository.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/projects/domain/services/project_safety_interlock.dart';
import 'package:geotrack/features/projects/presentation/widgets/project_selector_sheet.dart';
import 'package:geotrack/features/projects/presentation/screens/project_management_screen.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/gis/domain/models/measurement_state.dart';
import 'package:geotrack/features/gis/domain/providers/gis_providers.dart';
import 'package:geotrack/features/gis/domain/providers/polygon_marking_provider.dart';
import 'package:geotrack/features/tree_mapping/presentation/providers/tree_mapping_providers.dart';
import 'package:geotrack/features/tree_mapping/domain/models/tree_mapping_session.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geotrack/features/gnss/domain/providers/gnss_providers.dart';
import 'package:geotrack/features/map/presentation/screens/map_screen.dart';
import 'package:geotrack/features/map/presentation/widgets/map_top_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String projectAId = 'project-ui-a-0001';
  const String projectBId = 'project-ui-b-0002';
  const String projectCId = 'project-ui-c-0003';

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({'active_project_id': projectAId});
    final now = DateTime.now();

    final repo = ProjectRepository();
    final trackDb = TrackDatabase.instance;

    // Clean test IDs
    for (final id in [projectAId, projectBId, projectCId, 'test-created-proj-01']) {
      try { await repo.deleteProject(id); } catch (_) {}
    }
    for (final id in [8101, 8102, 8103]) {
      try { await trackDb.deleteWaypoint(id); } catch (_) {}
    }

    // Seed test projects
    await repo.insertProject(Project(
      id: projectAId,
      name: 'Proyek Kebun A (Sei Putih)',
      locationDescription: 'Afdeling 1',
      description: 'Survei TM 2026',
      createdAt: now,
      updatedAt: now,
    ));
    await repo.insertProject(Project(
      id: projectBId,
      name: 'Proyek Kebun B (Dolok Ilir)',
      locationDescription: 'Afdeling 4',
      description: 'Sensus Sawit Pokok',
      createdAt: now,
      updatedAt: now,
    ));

    // Seed data in Project A
    await trackDb.insertWaypoint(Waypoint(
      id: 8101,
      projectId: projectAId,
      name: 'WP-A-01',
      latitude: 3.581,
      longitude: 98.671,
      createdAt: now,
    ));
  });

  tearDown(() async {
    final repo = ProjectRepository();
    final trackDb = TrackDatabase.instance;

    for (final id in [projectAId, projectBId, projectCId, 'test-created-proj-01']) {
      try { await repo.deleteProject(id); } catch (_) {}
    }
    for (final id in [8101, 8102, 8103]) {
      try { await trackDb.deleteWaypoint(id); } catch (_) {}
    }
  });

  group('PHASE 2D — Project Selector & UI Unit & Widget Tests', () {
    testWidgets('TEST 01: Active Project indicator is displayed in MapTopBar', (tester) async {
      final testProject = Project(
        id: projectAId,
        name: 'Proyek Kebun A (Sei Putih)',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentLocationProvider.overrideWith((ref) => const Stream.empty()),
            gnssStatusProvider.overrideWith((ref) => const Stream.empty()),
            trackingStatsProvider.overrideWith((ref) => TrackingStatsNotifier(initListeners: false)),
            activeProjectProvider.overrideWith((ref) => ActiveProjectNotifier(ProjectRepository())..state = AsyncValue.data(testProject)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: MapTopBar(
                onOpenMenu: () {},
                onPickMap: () {},
              ),
            ),
          ),
        ),
      );

      await tester.pump();

      expect(find.text('Proyek Kebun A (Sei Putih)'), findsOneWidget);
      expect(find.byIcon(Icons.folder_shared_outlined), findsOneWidget);
      expect(find.byIcon(Icons.arrow_drop_down), findsOneWidget);
    });

    testWidgets('TEST 02 & 03: Project Selector Sheet opens and marks Active Project', (tester) async {
      final now = DateTime.now();
      final projectA = Project(id: projectAId, name: 'Proyek Kebun A (Sei Putih)', createdAt: now, updatedAt: now);
      final projectB = Project(id: projectBId, name: 'Proyek Kebun B (Dolok Ilir)', createdAt: now, updatedAt: now);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentLocationProvider.overrideWith((ref) => const Stream.empty()),
            gnssStatusProvider.overrideWith((ref) => const Stream.empty()),
            trackingStatsProvider.overrideWith((ref) => TrackingStatsNotifier(initListeners: false)),
            activeProjectProvider.overrideWith((ref) => ActiveProjectNotifier(ProjectRepository())..state = AsyncValue.data(projectA)),
            projectsListProvider.overrideWith((ref) async => [projectA, projectB]),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => ProjectSelectorSheet.show(context),
                  child: const Text('OPEN'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();

      expect(find.text('PILIH PROYEK'), findsOneWidget);
      expect(find.text('Proyek Kebun A (Sei Putih)'), findsOneWidget);
      expect(find.text('Proyek Kebun B (Dolok Ilir)'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('Buat Proyek'), findsOneWidget);
      expect(find.text('Kelola Proyek'), findsOneWidget);
    });

    test('TEST 04 & 05: Selecting Project B switches activeProjectProvider and updates data', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(activeProjectProvider.notifier).initialization;
      await container.read(activeProjectProvider.notifier).setActiveProject(projectAId);

      // Verify Project A data
      final waypointsA = await container.read(waypointsProvider.future);
      expect(waypointsA.length, equals(1));
      expect(waypointsA.first.name, equals('WP-A-01'));

      // Switch to Project B
      final switched = await container.read(activeProjectProvider.notifier).setActiveProject(projectBId);
      expect(switched, isTrue);
      expect(container.read(activeProjectIdProvider), equals(projectBId));

      // Verify Project B has 0 waypoints (isolated)
      final waypointsB = await container.read(waypointsProvider.future);
      expect(waypointsB.isEmpty, isTrue);
    });

    test('TEST 06: Create Project via notifier creates record and adds to list', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(activeProjectProvider.notifier).initialization;

      final created = await container.read(activeProjectProvider.notifier).createProject(
        name: 'Proyek Baru Test C',
        locationDescription: 'Kebun C',
        description: 'Deskripsi C',
        setAsActive: true,
      );

      expect(created.name, equals('Proyek Baru Test C'));
      expect(container.read(activeProjectIdProvider), equals(created.id));

      final allProjects = await container.read(projectRepositoryProvider).getAllProjects();
      expect(allProjects.any((p) => p.id == created.id), isTrue);

      // Cleanup
      await container.read(projectRepositoryProvider).deleteProject(created.id);
    });

    test('TEST 07: Edit Project updates metadata in place', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(activeProjectProvider.notifier).initialization;
      await container.read(activeProjectProvider.notifier).setActiveProject(projectAId);

      final repo = container.read(projectRepositoryProvider);
      final current = await repo.getProjectById(projectAId);
      expect(current, isNotNull);

      final updated = current!.copyWith(
        name: 'Proyek Kebun A (Updated)',
        locationDescription: 'Afdeling 99',
      );

      final success = await container.read(activeProjectProvider.notifier).updateProject(updated);
      expect(success, isTrue);

      final active = container.read(activeProjectProvider).valueOrNull;
      expect(active?.name, equals('Proyek Kebun A (Updated)'));
      expect(active?.locationDescription, equals('Afdeling 99'));
    });

    test('TEST 08: SafetyInterlock blocks project switch when GPS tracking is active', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Set tracking status to recording
      container.read(trackingStatsProvider.notifier).state = TrackingStats(
        status: TrackingStatus.recording,
        trackId: 999,
        trackName: 'Active Survey Track',
      );

      final result = ProjectSafetyInterlock.check(container);
      expect(result.isBlocked, isTrue);
      expect(result.activityTitle, contains('Perekaman Jalur / Track Aktif'));
    });

    test('TEST 09: SafetyInterlock blocks project switch when Polygon Measurement is active', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(measurementProvider.notifier).startMode(MeasurementMode.area);
      container.read(measurementProvider.notifier).addPoint(const LatLng(3.5, 98.5));

      final result = ProjectSafetyInterlock.check(container);
      expect(result.isBlocked, isTrue);
      expect(result.activityTitle, contains('Digitasi / Pengukuran Poligon Aktif'));
    });

    test('TEST 10: SafetyInterlock blocks project switch when AI Tree Mapping session is active', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(mappingSessionProvider.notifier).state = const MappingSessionState(
        status: MappingStatus.active,
        confirmedTreeCount: 5,
      );

      final result = ProjectSafetyInterlock.check(container);
      expect(result.isBlocked, isTrue);
      expect(result.activityTitle, contains('Sesi Sensus AI Aktif'));
    });

    test('TEST 11: Empty Project does not leak data from Default or other Projects', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(activeProjectProvider.notifier).initialization;
      await container.read(activeProjectProvider.notifier).setActiveProject(projectBId);

      // Verify empty state in Project B
      final waypoints = await container.read(waypointsProvider.future);
      expect(waypoints.isEmpty, isTrue);

      final markings = await container.read(fieldMarkingsProvider.future);
      expect(markings.isEmpty, isTrue);

      final lines = container.read(linesProvider).valueOrNull ?? [];
      expect(lines.isEmpty, isTrue);

      final areas = container.read(areasProvider).valueOrNull ?? [];
      expect(areas.isEmpty, isTrue);
    });
  });
}
