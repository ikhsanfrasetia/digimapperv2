import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geotrack/features/map/domain/models/basemap_state.dart';
import 'package:geotrack/features/map/data/tile_cache_manager.dart';
import 'package:geotrack/features/map/domain/models/offline_basemap_meta.dart';
import 'package:geotrack/features/map/domain/providers/basemap_provider.dart';
import 'package:geotrack/features/map/domain/providers/imported_layers_provider.dart';
import 'package:geotrack/features/map/domain/models/imported_map_layer.dart';
import 'package:geotrack/features/map/domain/services/offline_basemap_registry.dart';
import 'package:geotrack/features/map/domain/services/project_file_import_session.dart';
import 'package:geotrack/features/map/presentation/services/project_file_import.dart';
import 'package:geotrack/features/map/presentation/widgets/layer_manager_sheet.dart';
import 'package:geotrack/features/gis/domain/services/shapefile/shapefile_service.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/projects/data/project_repository.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'helpers/test_db_helper.dart';
import 'phase13_offline_basemap_test.dart' show createTestMBTiles;

class RejectingPreferences extends Fake implements SharedPreferences {
  final values = <String, String>{};
  bool rejectPath = false;
  @override
  String? getString(String key) => values[key];
  @override
  Future<bool> setString(String key, String value) async {
    if (rejectPath && key.startsWith('basemap_mbtiles_path_')) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory workspace;
  late Directory basemaps;
  late TrackDatabase db;
  late SharedPreferences prefs;
  late ProjectRepository repository;
  late OfflineBasemapRegistry registry;
  late Project projectA;
  late Project projectB;

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('project_import_test_');
    basemaps = await Directory(p.join(workspace.path, 'basemaps')).create();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => workspace.path,
        );
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = await TestDbHelper.setupIsolatedTrackDatabase('project_import');
    projectA = Project(
      id: 'import-project-a',
      name: 'A',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    projectB = Project(
      id: 'import-project-b',
      name: 'B',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await db.insertProject(projectA);
    await db.insertProject(projectB);
    repository = ProjectRepository(db: db, prefs: prefs);
    await repository.persistActiveProjectId(projectA.id);
    registry = OfflineBasemapRegistry(baseDirectoryPath: basemaps.path);
  });

  tearDown(() async {
    await TileCacheManager.instance.store.close();
    await TestDbHelper.cleanupIsolatedTrackDatabase();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await workspace.delete(recursive: true);
  });

  OfflineBasemapMeta meta(String id, String project, String path) =>
      OfflineBasemapMeta(
        id: id,
        projectId: project,
        name: id,
        source: 'Test',
        filePath: path,
        bounds: null,
        minZoom: 0,
        maxZoom: 2,
        tileCount: 1,
        fileSize: 3,
        createdAt: DateTime.now(),
      );

  test(
    'MBTiles import registers to A, survives restart, and cannot leak to B',
    () async {
      final path = await createTestMBTiles(
        dir: workspace,
        filename: 'source.mbtiles',
      );
      final session = ProjectFileImportSession(
        projectA,
        repository: repository,
        database: db,
        registry: registry,
      );
      final imported = (await session.importFile(path)).basemap!;
      expect(imported.projectId, projectA.id);
      expect(imported.filePath, isNot(path));
      expect(File(path).existsSync(), isTrue);
      final a = BasemapNotifier(projectA.id, prefs, null, registry);
      await a.initialization;
      try {
        expect(a.snapshot.isOffline, isTrue);
        expect(a.snapshot.projectOfflineMaps, hasLength(1));
        expect(await a.selectOfflineBasemap(imported), isTrue);
        expect(await registry.loadByProject(projectA.id), hasLength(1));
        await prefs.setString('basemap_mbtiles_path_global', imported.filePath);
        await prefs.setString('basemap_source_type_global', 'offlineMbtiles');
        final b = BasemapNotifier(projectB.id, prefs, null, registry);
        await b.initialization;
        try {
          expect(b.snapshot.sourceType, BasemapSourceType.onlineOsm);
          expect(b.snapshot.activeMbtilesPath, isNull);
          expect(b.snapshot.projectOfflineMaps, isEmpty);
          expect(await b.selectOfflineBasemap(imported), isFalse);
          expect(await b.deleteOfflineBasemap(imported.id), isFalse);
          expect(File(imported.filePath).existsSync(), isTrue);
        } finally {
          await b.close();
        }
      } finally {
        await a.close();
      }
    },
  );

  test(
    'legacy project preference is registered once; global-only remains unassigned',
    () async {
      final path = await createTestMBTiles(
        dir: workspace,
        filename: 'legacy.mbtiles',
      );
      await prefs.setString('basemap_mbtiles_path_${projectA.id}', path);
      await prefs.setString(
        'basemap_source_type_${projectA.id}',
        'offlineMbtiles',
      );
      await prefs.setString('basemap_mbtiles_path_global', path);
      final first = BasemapNotifier(projectA.id, prefs, null, registry);
      await first.initialization;
      await first.close();
      final again = BasemapNotifier(projectA.id, prefs, null, registry);
      await again.initialization;
      try {
        expect(again.snapshot.projectOfflineMaps, hasLength(1));
        expect(await registry.loadByProject(projectB.id), isEmpty);
        expect(
          await again.deleteOfflineBasemap(
            again.snapshot.projectOfflineMaps.single.id,
          ),
          isTrue,
        );
        // The legacy source is outside managed basemaps and is never deleted.
        expect(File(path).existsSync(), isTrue);
        expect(prefs.getString('basemap_mbtiles_path_global'), isNull);
      } finally {
        await again.close();
      }
    },
  );

  test(
    'concurrent registry instances preserve entries and corrupted index is never overwritten',
    () async {
      final other = OfflineBasemapRegistry(baseDirectoryPath: basemaps.path);
      final file = await File(
        p.join(basemaps.path, 'shared.mbtiles'),
      ).writeAsString('abc');
      await Future.wait(
        List.generate(
          20,
          (i) => (i.isEven ? registry : other).save(
            meta('m$i', 'project$i', file.path),
          ),
        ),
      );
      expect(await registry.loadAll(), hasLength(20));
      // Missing-file references must not vanish during unrelated mutations.
      await registry.save(
        meta('missing', projectA.id, p.join(basemaps.path, 'missing.mbtiles')),
      );
      await registry.save(meta('extra', projectB.id, file.path));
      final index = File(p.join(basemaps.path, 'basemap_meta_index.json'));
      expect(jsonDecode(await index.readAsString()), hasLength(22));
      await index.writeAsString('{broken');
      await expectLater(
        registry.save(meta('new', projectA.id, file.path)),
        throwsFormatException,
      );
      expect(await index.readAsString(), '{broken');
    },
  );

  test(
    'deleting one shared reference keeps the file; wrong project cannot delete',
    () async {
      final file = await File(
        p.join(basemaps.path, 'shared.mbtiles'),
      ).writeAsString('abc');
      await registry.save(meta('a', projectA.id, file.path));
      await registry.save(meta('b', projectB.id, file.path));
      expect(await registry.delete('a', projectId: projectB.id), isFalse);
      expect(await registry.delete('a', projectId: projectA.id), isTrue);
      expect(file.existsSync(), isTrue);
      expect(await registry.delete('b', projectId: projectB.id), isTrue);
      expect(file.existsSync(), isFalse);
    },
  );

  test(
    'failed registration preserves active reader and removes only the new copy',
    () async {
      final path = await createTestMBTiles(
        dir: workspace,
        filename: 'old.mbtiles',
      );
      final second = await createTestMBTiles(
        dir: workspace,
        filename: 'new.mbtiles',
      );
      final notifier = BasemapNotifier(projectA.id, prefs, null, registry);
      await notifier.initialization;
      try {
        expect(await notifier.loadMbtiles(path), isTrue);
        final old = notifier.snapshot;
        final filesBefore = basemaps
            .listSync()
            .whereType<File>()
            .map((f) => f.path)
            .toSet();
        await File(
          p.join(basemaps.path, 'basemap_meta_index.json'),
        ).writeAsString('{broken');
        expect(await notifier.loadMbtiles(second), isFalse);
        expect(notifier.snapshot.activeMbtilesPath, old.activeMbtilesPath);
        expect(old.reader!.isOpen, isTrue);
        expect(File(path).existsSync(), isTrue);
        expect(File(second).existsSync(), isTrue);
        expect(
          basemaps.listSync().whereType<File>().map((f) => f.path).toSet(),
          filesBefore,
        );
      } finally {
        await notifier.close();
      }
    },
  );

  test(
    'vector validation failure cleans its copy; unknown delete keeps existing layer',
    () async {
      final source = await File(p.join(workspace.path, 'point.geojson'))
          .writeAsString(
            '{"type":"FeatureCollection","features":[{"type":"Feature","properties":{},"geometry":{"type":"Point","coordinates":[98.6,3.5]}}]}',
          );
      final worker = ImportedLayersNotifier(db, projectA.id);
      await worker.initialization;
      var checks = 0;
      try {
        await expectLater(
          worker.importFile(
            source.path,
            validateProject: () async {
              if (++checks == 2) throw StateError('Project archived');
            },
          ),
          throwsStateError,
        );
        expect(await db.getImportedLayersByProject(projectA.id), isEmpty);
        expect(
          Directory(p.join(workspace.path, 'imported_layers')).listSync(),
          isEmpty,
        );
        final saved = await worker.importFile(source.path);
        await worker.deleteLayer(999999);
        expect(File(saved.filePath).existsSync(), isTrue);
        expect(await db.getImportedLayersByProject(projectA.id), hasLength(1));
        expect(File(source.path).existsSync(), isTrue);
      } finally {
        worker.dispose();
      }
    },
  );

  test(
    'preference failure compensates registration and keeps the old map',
    () async {
      final old = await createTestMBTiles(
        dir: workspace,
        filename: 'before.mbtiles',
      );
      final next = await createTestMBTiles(
        dir: workspace,
        filename: 'after.mbtiles',
      );
      final failing = RejectingPreferences();
      final worker = BasemapNotifier(projectA.id, failing, null, registry);
      await worker.initialization;
      try {
        expect(await worker.loadMbtiles(old), isTrue);
        final oldPath = worker.snapshot.activeMbtilesPath;
        failing.rejectPath = true;
        expect(await worker.loadMbtiles(next), isFalse);
        expect(worker.snapshot.activeMbtilesPath, oldPath);
        expect(worker.snapshot.reader!.isOpen, isTrue);
        expect(await registry.loadByProject(projectA.id), hasLength(1));
        expect(
          basemaps.listSync().whereType<File>().where(
            (f) => f.path.endsWith('.mbtiles'),
          ),
          hasLength(1),
        );
        expect(File(next).existsSync(), isTrue);
      } finally {
        await worker.close();
      }
    },
  );

  test(
    'vector imports keep the captured project; GeoPDF cannot fake a desktop render',
    () async {
      final kml =
          '<kml xmlns="http://www.opengis.net/kml/2.2"><Document><Placemark><name>Point</name><Point><coordinates>98.6,3.5,0</coordinates></Point></Placemark></Document></kml>';
      final kmlFile = await File(
        p.join(workspace.path, 'sample.kml'),
      ).writeAsString(kml);
      final archive = Archive()
        ..addFile(
          ArchiveFile('doc.kml', utf8.encode(kml).length, utf8.encode(kml)),
        );
      final kmz = await File(
        p.join(workspace.path, 'sample.kmz'),
      ).writeAsBytes(ZipEncoder().encode(archive)!);
      final geojson =
          '{"type":"FeatureCollection","features":[{"type":"Feature","properties":{},"geometry":{"type":"Point","coordinates":[98.6,3.5]}}]}';
      final jsonFile = await File(
        p.join(workspace.path, 'sample.json'),
      ).writeAsString(geojson);
      final geojsonFile = await File(
        p.join(workspace.path, 'sample.geojson'),
      ).writeAsString(geojson);
      final shape = await ShapefileService.exportFeaturesToZip(
        features: [
          PointGisFeature.fromWaypoint(
            Waypoint(
              name: 'Point',
              latitude: 3.5,
              longitude: 98.6,
              createdAt: DateTime.now(),
            ),
          ),
        ],
        baseName: 'sample',
        targetZipPath: p.join(workspace.path, 'sample.zip'),
      );
      final pdf = await File(p.join(workspace.path, 'sample.pdf'))
          .writeAsString('''%PDF-1.7
1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj
3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792]
/VP [ << /Type /Viewport /BBox [0 0 612 792]
/Measure << /Type /Measure /Subtype /GEO /Bounds [0 1 0 0 1 0 1 1]
/GPTS [3.5 98.6 3.5 98.7 3.6 98.7 3.6 98.6] /LPTS [0 1 0 0 1 0 1 1]
/GCS << /Type /PROJCS /EPSG 4326 >> >> >> ] >> endobj
trailer << /Root 1 0 R >>
%%EOF''');
      final session = ProjectFileImportSession(
        projectA,
        repository: repository,
        database: db,
        registry: registry,
      );
      await repository.persistActiveProjectId(projectB.id);
      for (final source in [kmlFile, kmz, jsonFile, geojsonFile, shape]) {
        final imported = await session.importFile(source.path);
        expect(imported.layer!.projectId, projectA.id);
        expect(imported.layer!.filePath, isNot(source.path));
        expect(source.existsSync(), isTrue);
      }
      await expectLater(
        session.importFile(pdf.path),
        throwsA(isA<UnsupportedError>()),
      );
      expect(pdf.existsSync(), isTrue);
      expect(await db.getImportedLayersByProject(projectA.id), hasLength(5));
      expect(await db.getImportedLayersByProject(projectB.id), isEmpty);
    },
  );

  test('GPX import stays with selected project and reloads as a visible layer', () async {
    final source = await File(p.join(workspace.path, 'survey.gpx')).writeAsString('''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="DigiMapper" xmlns="http://www.topografix.com/GPX/1/1">
  <wpt lat="3.50" lon="98.60"><name>Base</name></wpt>
  <trk><name>Survey</name><trkseg>
    <trkpt lat="3.51" lon="98.61"><time>2026-11-05T00:00:00Z</time></trkpt>
    <trkpt lat="3.52" lon="98.62"><time>2026-11-05T00:01:00Z</time></trkpt>
  </trkseg></trk>
</gpx>''');
    final session = ProjectFileImportSession(projectA, repository: repository, database: db);
    await repository.persistActiveProjectId(projectB.id);

    final imported = (await session.importFile(source.path)).layer!;
    expect(imported.projectId, projectA.id);
    expect(imported.fileType, 'gpx');
    expect(imported.isVisible, isTrue);
    expect(imported.features.markers, hasLength(1));
    expect(imported.features.polylines, hasLength(1));
    expect(imported.filePath, isNot(source.path));
    expect(source.existsSync(), isTrue);
    expect(await db.getImportedLayersByProject(projectB.id), isEmpty);

    final reloaded = ImportedLayersNotifier(db, projectA.id);
    await reloaded.initialization;
    expect(reloaded.state.valueOrNull!.single.features.polylines, hasLength(1));
    reloaded.dispose();
  });

  test('stored GeoPDF bounds are repaired when layers reload', () async {
    final pdf = await File(p.join(workspace.path, 'arcmap.pdf')).writeAsString('''%PDF-1.6
1 0 obj << /Type /Page /MediaBox [0 0 841.49 1190.24]
/VP [<< /Type /Viewport /Measure 2 0 R >>] >> endobj
2 0 obj << /Type /Measure /Subtype /GEO
/GPTS [4.29026 98.09586 4.29872 98.09585 4.29873 98.10169 4.29027 98.1017]
/GCS 3 0 R >> endobj
3 0 obj << /WKT (PROJCS["WGS_1984_UTM_Zone_47N",PROJECTION["Transverse_Mercator"]]) >> endobj
%%EOF''');
    final id = await db.insertImportedLayer(ImportedMapLayer(
      projectId: projectA.id,
      name: 'ArcMap',
      filePath: pdf.path,
      fileType: 'geopdf',
      rendererType: 'geoPdf',
      isVisible: false,
      bounds: LatLngBounds(const LatLng(0.0008, 0.00003), const LatLng(0.0009, 0.00004)),
      createdAt: DateTime.now(),
    ));

    final notifier = ImportedLayersNotifier(db, projectA.id);
    await notifier.initialization;
    notifier.dispose();

    final stored = (await db.getImportedLayersByProject(projectA.id))
        .singleWhere((layer) => layer.id == id);
    expect(stored.bounds!.center.latitude, closeTo(4.2945, 0.0001));
    expect(stored.bounds!.center.longitude, closeTo(98.0988, 0.0001));
  });

  testWidgets('imported MBTiles is displayed in the project offline list', (
    tester,
  ) async {
    late ProviderContainer container;
    await tester.runAsync(() async {
      final source = await createTestMBTiles(
        dir: workspace,
        filename: 'visible.mbtiles',
        name: 'Visible project map',
      );
      await ProjectFileImportSession(
        projectA,
        repository: repository,
        database: db,
        registry: registry,
      ).importFile(source);
      container = ProviderContainer(
        overrides: [projectRepositoryProvider.overrideWithValue(repository)],
      );
      await container.read(activeProjectProvider.notifier).initialization;
      await container.read(basemapProvider.notifier).initialization;
    });
    await tester.binding.setSurfaceSize(const Size(430, 1000));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: LayerManagerSheet())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('DAFTAR PETA OFFLINE PROYEK INI:'), findsOneWidget);
    expect(find.text('Visible project map'), findsNWidgets(2));
    expect(
      find.textContaining('Belum ada peta offline untuk proyek ini.'),
      findsNothing,
    );
    await tester.runAsync(
      () =>
          container.read(basemapProvider.notifier).snapshot.reader?.close() ??
          Future<void>.value(),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.binding.setSurfaceSize(null);
  });

  test(
    'a legacy global file is offered only until its copy is linked to this project',
    () async {
      final source = await createTestMBTiles(
        dir: workspace,
        filename: 'global-only.mbtiles',
      );
      await prefs.setString('basemap_mbtiles_path_global', source);
      final worker = BasemapNotifier(projectA.id, prefs, null, registry);
      await worker.initialization;
      try {
        expect(await worker.legacyGlobalPath(), source);
        expect(await worker.loadMbtiles(source), isTrue);
        expect(
          worker.snapshot.projectOfflineMaps.single.importedFromPath,
          source,
        );
        expect(await worker.legacyGlobalPath(), isNull);
        final persisted = await registry.loadByProject(projectA.id);
        expect(persisted.single.importedFromPath, source);
        expect(File(source).existsSync(), isTrue);
      } finally {
        await worker.close();
      }
    },
  );

  test(
    'captured project archived before import is rejected without a copy',
    () async {
      final source = await File(
        p.join(workspace.path, 'point.geojson'),
      ).writeAsString('{"type":"FeatureCollection","features":[]}');
      final session = ProjectFileImportSession(
        projectA,
        repository: repository,
        database: db,
        registry: registry,
      );
      await repository.updateProject(
        projectA.copyWith(status: ProjectStatus.archived),
      );
      await expectLater(session.importFile(source.path), throwsStateError);
      expect(await db.getImportedLayersByProject(projectA.id), isEmpty);
      expect(
        Directory(p.join(workspace.path, 'imported_layers')).existsSync(),
        isFalse,
      );
      expect(source.existsSync(), isTrue);
    },
  );

  testWidgets(
    'file picker captures A before awaiting; switching to B does not move import',
    (tester) async {
      late BuildContext importContext;
      late WidgetRef importRef;
      final container = ProviderContainer(
        overrides: [projectRepositoryProvider.overrideWithValue(repository)],
      );
      await tester.runAsync(
        () => container.read(activeProjectProvider.notifier).initialization,
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                importContext = context;
                importRef = ref;
                return const Scaffold(body: Text('Import host'));
              },
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        final source = await File(p.join(workspace.path, 'point.geojson'))
            .writeAsString(
              '{"type":"FeatureCollection","features":[{"type":"Feature","properties":{},"geometry":{"type":"Point","coordinates":[98.6,3.5]}}]}',
            );
        final selection = Completer<String?>();
        final operation = pickProjectFile(
          importContext,
          importRef,
          chooseFile: () => selection.future,
        );
        await container
            .read(activeProjectProvider.notifier)
            .setActiveProject(projectB.id);
        selection.complete(source.path);
        final result = await operation.timeout(const Duration(seconds: 10));
        expect(result!.project.id, projectA.id);
        expect(await db.getImportedLayersByProject(projectA.id), hasLength(1));
        expect(await db.getImportedLayersByProject(projectB.id), isEmpty);
        expect(
          container.read(activeProjectProvider).valueOrNull?.id,
          projectB.id,
        );
      });
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );
}
