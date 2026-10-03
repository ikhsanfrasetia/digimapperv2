import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/field_marking_photo.dart';
import 'package:geotrack/features/markers/presentation/widgets/point_creator_sheet.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/data/project_repository.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/map/domain/models/map_vector_features.dart';

import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String projectAId = '3a-project-a-uuid-0001';
  const String projectBId = '3a-project-b-uuid-0002';

  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('phase3a_unified_point');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({'active_project_id': projectAId});
    final now = DateTime.now();

    final repo = ProjectRepository();
    try { await repo.deleteProject(projectAId); } catch (_) {}
    try { await repo.deleteProject(projectBId); } catch (_) {}
    try { await TrackDatabase.instance.deleteWaypoint(9501); } catch (_) {}
    try { await TrackDatabase.instance.deleteFieldMarking(9502); } catch (_) {}

    await repo.insertProject(Project(
      id: projectAId,
      name: 'Project 3A Alpha',
      createdAt: now,
      updatedAt: now,
    ));
    await repo.insertProject(Project(
      id: projectBId,
      name: 'Project 3A Beta',
      createdAt: now,
      updatedAt: now,
    ));
  });

  tearDown(() async {
    final repo = ProjectRepository();
    try { await repo.deleteProject(projectAId); } catch (_) {}
    try { await repo.deleteProject(projectBId); } catch (_) {}
    try { await TrackDatabase.instance.deleteWaypoint(9501); } catch (_) {}
    try { await TrackDatabase.instance.deleteFieldMarking(9502); } catch (_) {}
  });

  group('Phase 3A — Hybrid GisFeature Abstraction Tests', () {
    test('1. PointGisFeature correctly wraps Waypoint and extracts properties', () {
      final now = DateTime.now();
      final wp = Waypoint(
        id: 9101,
        projectId: projectAId,
        name: 'Patok Batas Utama',
        category: 'Boundary',
        description: 'Batas barat afdeling 1',
        latitude: 3.5812,
        longitude: 98.6715,
        altitude: 45.0,
        accuracy: 1.5,
        createdAt: now,
      );

      final gisFeature = PointGisFeature.fromWaypoint(wp, customAttributes: {'kondisi': 'Baik'});

      expect(gisFeature.id, equals('wp_9101'));
      expect(gisFeature.projectId, equals(projectAId));
      expect(gisFeature.geometryType, equals(GisGeometryType.point));
      expect(gisFeature.name, equals('Patok Batas Utama'));
      expect(gisFeature.category, equals('Boundary'));
      expect(gisFeature.description, equals('Batas barat afdeling 1'));
      expect(gisFeature.latitude, equals(3.5812));
      expect(gisFeature.longitude, equals(98.6715));
      expect(gisFeature.coordinates.first, equals(const LatLng(3.5812, 98.6715)));
      expect(gisFeature.attributes['kondisi'], equals('Baik'));
      expect(gisFeature.attributes['altitude'], equals(45.0));
      expect(gisFeature.isWaypoint, isTrue);
      expect(gisFeature.isFieldMarking, isFalse);
    });

    test('2. PointGisFeature correctly wraps FieldMarking with attached photos', () {
      final now = DateTime.now();
      final fm = FieldMarking(
        id: 9201,
        projectId: projectAId,
        title: 'Pohon Sawit Abnormal',
        category: 'Penyakit',
        note: 'Gejala ganoderma pada pokok 12',
        latitude: 3.5830,
        longitude: 98.6740,
        altitude: 48.0,
        accuracy: 2.0,
        heading: 180.0,
        createdAt: now,
      );

      final photos = [
        FieldMarkingPhoto(
          id: 1,
          markingId: 9201,
          filePath: '/data/user/0/app/photo1.jpg',
          latitude: 3.5830,
          longitude: 98.6740,
          createdAt: now,
        ),
      ];

      final gisFeature = PointGisFeature.fromFieldMarking(fm, photos: photos);

      expect(gisFeature.id, equals('fm_9201'));
      expect(gisFeature.projectId, equals(projectAId));
      expect(gisFeature.geometryType, equals(GisGeometryType.point));
      expect(gisFeature.name, equals('Pohon Sawit Abnormal'));
      expect(gisFeature.category, equals('Penyakit'));
      expect(gisFeature.photos.length, equals(1));
      expect(gisFeature.attributes['photo_count'], equals(1));
      expect(gisFeature.attributes['heading'], equals(180.0));
      expect(gisFeature.isFieldMarking, isTrue);
      expect(gisFeature.isWaypoint, isFalse);
    });

    test('3. LineGisFeature correctly wraps LineFeature and computes length', () {
      final line = LineFeature.fromPoints(
        id: 9301,
        projectId: projectAId,
        name: 'Saluran Drainase Primer',
        category: 'Canal',
        points: const [LatLng(3.5800, 98.6700), LatLng(3.5850, 98.6750)],
        strokeWidth: 3.0,
      );

      final gisFeature = LineGisFeature.fromLine(line, customAttributes: {'lebar_m': 4.0});

      expect(gisFeature.id, equals('line_9301'));
      expect(gisFeature.projectId, equals(projectAId));
      expect(gisFeature.geometryType, equals(GisGeometryType.lineString));
      expect(gisFeature.name, equals('Saluran Drainase Primer'));
      expect(gisFeature.coordinates.length, equals(2));
      expect(gisFeature.lengthMeters, greaterThan(0));
      expect(gisFeature.bounds, isNotNull);
      expect(gisFeature.attributes['lebar_m'], equals(4.0));
    });

    test('4. PolygonGisFeature correctly wraps PolygonFeature and computes area in hectares', () {
      final poly = PolygonFeature.fromPoints(
        id: 9401,
        projectId: projectAId,
        name: 'Blok Tanam 2018 A',
        category: 'Estate Block',
        points: const [
          LatLng(3.5800, 98.6700),
          LatLng(3.5850, 98.6700),
          LatLng(3.5850, 98.6750),
          LatLng(3.5800, 98.6750),
        ],
      );

      final gisFeature = PolygonGisFeature.fromPolygon(poly, customAttributes: {'sph': 136});

      expect(gisFeature.id, equals('poly_9401'));
      expect(gisFeature.projectId, equals(projectAId));
      expect(gisFeature.geometryType, equals(GisGeometryType.polygon));
      expect(gisFeature.name, equals('Blok Tanam 2018 A'));
      expect(gisFeature.areaHectares, greaterThan(0));
      expect(gisFeature.perimeterMeters, greaterThan(0));
      expect(gisFeature.bounds, isNotNull);
      expect(gisFeature.attributes['sph'], equals(136));
    });

    test('5. ImportedGisFeature wraps vector polygon with raw properties', () {
      final vectorItem = MapVectorPolygon(
        polygon: Polygon(points: const [LatLng(3.58, 98.67), LatLng(3.59, 98.67), LatLng(3.58, 98.68)]),
        centroid: const LatLng(3.585, 98.675),
        label: 'Afdeling II Parcel',
        properties: const {'kode': 'AFD-02', 'luas_ha': 15.5},
      );

      final gisFeature = ImportedGisFeature.fromVectorPolygon(
        layerId: 'layer-import-001',
        projectId: projectAId,
        polygonItem: vectorItem,
      );

      expect(gisFeature.id, contains('imp_layer-import-001'));
      expect(gisFeature.projectId, equals(projectAId));
      expect(gisFeature.geometryType, equals(GisGeometryType.polygon));
      expect(gisFeature.name, equals('Afdeling II Parcel'));
      expect(gisFeature.attributes['kode'], equals('AFD-02'));
      expect(gisFeature.attributes['luas_ha'], equals(15.5));
    });
  });

  group('Phase 3A — Consolidated + TITIK Workflow & Widget Tests', () {
    testWidgets('6. PointCreatorSheet renders all 4 creation modes in Indonesian', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: PointCreatorSheet(),
            ),
          ),
        ),
      );

      expect(find.text('TAMBAH TITIK SURVEI (+ TITIK)'), findsOneWidget);
      expect(find.text('1. Titik GPS Cepat'), findsOneWidget);
      expect(find.text('2. Titik Koordinat Manual'), findsOneWidget);
      expect(find.text('3. Titik + Foto Lapangan'), findsOneWidget);
      expect(find.text('4. Titik dari Peta (Pilih di Peta)'), findsOneWidget);
    });

    test('7. Point Creation strictly enforces Active Project context in database', () async {
      final trackDb = TrackDatabase.instance;
      final now = DateTime.now();

      // Create Waypoint in Project A
      final wpA = Waypoint(
        id: 9501,
        projectId: projectAId,
        name: 'WP Alpha Stamped',
        latitude: 3.581,
        longitude: 98.671,
        createdAt: now,
      );
      await trackDb.insertWaypoint(wpA);

      // Create FieldMarking in Project B
      final fmB = FieldMarking(
        id: 9502,
        projectId: projectBId,
        title: 'FM Beta Stamped',
        latitude: 3.582,
        longitude: 98.672,
        createdAt: now,
      );
      await trackDb.insertFieldMarking(fmB);

      // Verify Project A gets only wpA
      final wpsA = await trackDb.getWaypointsByProject(projectAId);
      final fmsA = await trackDb.getFieldMarkingsByProject(projectAId);
      expect(wpsA.any((w) => w.id == 9501), isTrue);
      expect(fmsA.any((f) => f.id == 9502), isFalse);

      // Verify Project B gets only fmB
      final wpsB = await trackDb.getWaypointsByProject(projectBId);
      final fmsB = await trackDb.getFieldMarkingsByProject(projectBId);
      expect(wpsB.any((w) => w.id == 9501), isFalse);
      expect(fmsB.any((f) => f.id == 9502), isTrue);

      // Clean up
      try { await trackDb.deleteWaypoint(9501); } catch (_) {}
      try { await trackDb.deleteFieldMarking(9502); } catch (_) {}
    });
  });
}
