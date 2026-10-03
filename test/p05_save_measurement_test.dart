import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:latlong2/latlong.dart';

import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/models/measurement_state.dart';
import 'package:geotrack/features/gis/domain/providers/gis_providers.dart';
import 'package:geotrack/features/gis/domain/services/gis_calculator.dart';
import 'package:geotrack/features/gis/presentation/widgets/measurement_hud.dart';
import 'package:geotrack/features/gis/presentation/widgets/save_feature_dialog.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/data/project_repository.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String projectAId = 'p05-project-alpha-uuid';
  const String projectBId = 'p05-project-beta-uuid';

  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('p05_save_measurement');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({'active_project_id': projectAId});
    final now = DateTime.now();
    final repo = ProjectRepository();
    final trackDb = TrackDatabase.instance;

    for (final id in [9501, 9502, 9503, 9504]) {
      try { await trackDb.deleteLine(id); } catch (_) {}
      try { await trackDb.deleteArea(id); } catch (_) {}
    }

    try { await repo.deleteProject(projectAId); } catch (_) {}
    try { await repo.deleteProject(projectBId); } catch (_) {}

    await repo.insertProject(Project(
      id: projectAId,
      name: 'Project P05 Alpha',
      createdAt: now,
      updatedAt: now,
    ));

    await repo.insertProject(Project(
      id: projectBId,
      name: 'Project P05 Beta',
      createdAt: now,
      updatedAt: now,
    ));
  });

  group('P0.5 Measurement HUD & Save Flow Integration', () {
    testWidgets('TEST 01: Measurement Line with >=2 points displays SIMPAN GARIS and opens SaveFeatureDialog', (tester) async {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(measurementProvider.notifier);
      notifier.startMode(MeasurementMode.distance);
      notifier.addPoint(const LatLng(3.5952, 98.6722));
      notifier.addPoint(const LatLng(3.5960, 98.6730));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  MeasurementHud(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SIMPAN GARIS'), findsOneWidget);

      await tester.tap(find.text('SIMPAN GARIS'));
      await tester.pumpAndSettle();

      expect(find.text('SIMPAN SEBAGAI GARIS'), findsOneWidget);
      expect(find.textContaining('Garis Ukur'), findsOneWidget);
      expect(find.text('Simpan Fitur'), findsOneWidget);
    });

    testWidgets('TEST 02: Measurement Area with >=3 points displays SIMPAN AREA and opens SaveFeatureDialog', (tester) async {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(measurementProvider.notifier);
      notifier.startMode(MeasurementMode.area);
      notifier.addPoint(const LatLng(3.5950, 98.6720));
      notifier.addPoint(const LatLng(3.5960, 98.6720));
      notifier.addPoint(const LatLng(3.5960, 98.6730));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  MeasurementHud(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SIMPAN AREA'), findsOneWidget);

      await tester.tap(find.text('SIMPAN AREA'));
      await tester.pumpAndSettle();

      expect(find.text('SIMPAN SEBAGAI AREA'), findsOneWidget);
      expect(find.textContaining('Area Ukur'), findsOneWidget);
      expect(find.text('Simpan Fitur'), findsOneWidget);
    });

    test('TEST 03 - 07 & 10 - 12: Save Line preserves geometry 1:1, metric, projectId, stops measurement', () async {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(measurementProvider.notifier);
      notifier.startMode(MeasurementMode.distance);
      final p1 = const LatLng(3.5952, 98.6722);
      final p2 = const LatLng(3.5960, 98.6730);
      final p3 = const LatLng(3.5970, 98.6740);
      notifier.addPoint(p1);
      notifier.addPoint(p2);
      notifier.addPoint(p3);

      final measuredPoints = container.read(measurementProvider).points;
      final expectedLength = GisCalculator.calculatePolylineDistance(measuredPoints).totalDistance;

      final line = LineFeature.fromPoints(
        id: 9501,
        projectId: projectAId,
        name: 'Jalan Blok A1',
        category: 'Road / Path',
        points: measuredPoints,
      );

      final lineId = await container.read(linesProvider.notifier).addLine(line);
      expect(lineId, equals(9501));

      // Stop measurement
      container.read(measurementProvider.notifier).stop();
      expect(container.read(measurementProvider).isActive, isFalse);

      // Verify line in DB
      final db = TrackDatabase.instance;
      final savedLine = await db.getLineById(9501);
      expect(savedLine, isNotNull);
      expect(savedLine!.name, 'Jalan Blok A1');
      expect(savedLine.projectId, projectAId);
      expect(savedLine.points.length, 3);
      expect(savedLine.points[0].latitude, closeTo(p1.latitude, 0.000001));
      expect(savedLine.points[0].longitude, closeTo(p1.longitude, 0.000001));
      expect(savedLine.points[1].latitude, closeTo(p2.latitude, 0.000001));
      expect(savedLine.points[1].longitude, closeTo(p2.longitude, 0.000001));
      expect(savedLine.points[2].latitude, closeTo(p3.latitude, 0.000001));
      expect(savedLine.points[2].longitude, closeTo(p3.longitude, 0.000001));
      expect(savedLine.lengthMeters, closeTo(expectedLength, 0.01));

      // Verify linesProvider reactive state
      final lines = container.read(linesProvider).valueOrNull ?? [];
      expect(lines.any((l) => l.id == 9501), isTrue);
    });

    test('TEST 04 - 06, 08 - 09: Save Area preserves geometry 1:1, area & perimeter metrics, and projectId', () async {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(measurementProvider.notifier);
      notifier.startMode(MeasurementMode.area);
      final p1 = const LatLng(3.5950, 98.6720);
      final p2 = const LatLng(3.5960, 98.6720);
      final p3 = const LatLng(3.5960, 98.6730);
      final p4 = const LatLng(3.5950, 98.6730);
      notifier.addPoint(p1);
      notifier.addPoint(p2);
      notifier.addPoint(p3);
      notifier.addPoint(p4);

      final measuredPoints = container.read(measurementProvider).points;
      final expectedCalc = GisCalculator.calculatePolygonAreaAndPerimeter(measuredPoints);

      final area = PolygonFeature.fromPoints(
        id: 9502,
        projectId: projectAId,
        name: 'Blok Sawit Inti 2026',
        category: 'Plantation Block',
        points: measuredPoints,
      );

      final areaId = await container.read(areasProvider.notifier).addArea(area);
      expect(areaId, equals(9502));

      // Stop measurement
      container.read(measurementProvider.notifier).stop();
      expect(container.read(measurementProvider).isActive, isFalse);

      // Verify area in DB
      final db = TrackDatabase.instance;
      final savedArea = await db.getAreaById(9502);
      expect(savedArea, isNotNull);
      expect(savedArea!.name, 'Blok Sawit Inti 2026');
      expect(savedArea.projectId, projectAId);
      expect(savedArea.points.length, 4);
      expect(savedArea.points[0].latitude, closeTo(p1.latitude, 0.000001));
      expect(savedArea.points[1].latitude, closeTo(p2.latitude, 0.000001));
      expect(savedArea.points[2].latitude, closeTo(p3.latitude, 0.000001));
      expect(savedArea.points[3].latitude, closeTo(p4.latitude, 0.000001));
      expect(savedArea.areaSquareMeters, closeTo(expectedCalc.areaSquareMeters, 0.1));
      expect(savedArea.perimeterMeters, closeTo(expectedCalc.perimeterMeters, 0.1));

      // Verify areasProvider reactive state
      final areas = container.read(areasProvider).valueOrNull ?? [];
      expect(areas.any((a) => a.id == 9502), isTrue);
    });

    testWidgets('TEST 13: SaveFeatureDialog UI rendering, input validation and cancellation', (tester) async {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final points = [
        const LatLng(3.5952, 98.6722),
        const LatLng(3.5960, 98.6730),
      ];

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => SaveFeatureDialog.showSaveLine(context, points),
                  child: const Text('OPEN DIALOG'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('OPEN DIALOG'));
      await tester.pumpAndSettle();

      expect(find.text('SIMPAN SEBAGAI GARIS'), findsOneWidget);
      expect(find.text('Nama Fitur *'), findsOneWidget);
      expect(find.text('Kategori'), findsOneWidget);
      expect(find.text('Deskripsi / Catatan'), findsOneWidget);
      expect(find.text('Warna Tampilan'), findsOneWidget);
      expect(find.text('Batal'), findsOneWidget);
      expect(find.text('Simpan Fitur'), findsOneWidget);

      // Clear name field and test validation
      final nameField = find.byType(TextFormField).first;
      await tester.enterText(nameField, '');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Simpan Fitur'));
      await tester.pumpAndSettle();

      expect(find.text('Nama fitur wajib diisi'), findsOneWidget);

      // Cancel dialog
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();

      expect(find.text('SIMPAN SEBAGAI GARIS'), findsNothing);
    });

    test('TEST 14: Project isolation ensures Project A features do not leak to Project B', () async {
      final db = TrackDatabase.instance;
      await db.insertLine(LineFeature.fromPoints(
        id: 9503,
        projectId: projectAId,
        name: 'Line in A',
        category: 'Boundary',
        points: [const LatLng(3.5, 98.5), const LatLng(3.6, 98.6)],
      ));
      await db.insertArea(PolygonFeature.fromPoints(
        id: 9504,
        projectId: projectAId,
        name: 'Area in A',
        category: 'Block',
        points: [const LatLng(3.5, 98.5), const LatLng(3.6, 98.5), const LatLng(3.6, 98.6)],
      ));

      final linesInA = await db.getLinesByProject(projectAId);
      final linesInB = await db.getLinesByProject(projectBId);
      final areasInA = await db.getAreasByProject(projectAId);
      final areasInB = await db.getAreasByProject(projectBId);

      expect(linesInA.any((l) => l.projectId == projectAId), isTrue);
      expect(linesInB.any((l) => l.projectId == projectAId), isFalse);
      expect(areasInA.any((a) => a.projectId == projectAId), isTrue);
      expect(areasInB.any((a) => a.projectId == projectAId), isFalse);
    });
  });
}
