import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Core GIS Models
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/domain/models/project_configuration.dart';

// Plantation Infrastructure Models
import 'package:geotrack/features/plantation/domain/models/infrastructure_preset.dart';
import 'package:geotrack/features/plantation/domain/models/estate.dart';
import 'package:geotrack/features/plantation/domain/models/afdeling.dart';
import 'package:geotrack/features/plantation/domain/models/block.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestDbHelper.initTestSqflite();

  // ==================== SECTION 1: PRESET CATALOG & SCHEMA TESTS ====================

  group('Phase 19 — Infrastructure Preset Catalog & Schemas', () {
    test('1. All 7 standard plantation infrastructure presets are registered', () {
      final presets = PlantationInfrastructureCatalog.presets;
      expect(presets.length, 7);

      final types = presets.map((p) => p.type).toSet();
      expect(types, contains(InfrastructureType.roadMain));
      expect(types, contains(InfrastructureType.roadCollection));
      expect(types, contains(InfrastructureType.bridge));
      expect(types, contains(InfrastructureType.culvert));
      expect(types, contains(InfrastructureType.drainPrimary));
      expect(types, contains(InfrastructureType.drainSecondary));
      expect(types, contains(InfrastructureType.tpb));
    });

    test('2. Indonesian labels and descriptions are properly configured', () {
      final roadMain = PlantationInfrastructureCatalog.getPreset(InfrastructureType.roadMain);
      expect(roadMain.label, 'Jalan Utama');

      final roadCol = PlantationInfrastructureCatalog.getPreset(InfrastructureType.roadCollection);
      expect(roadCol.label, 'Jalan Koleksi');

      final bridge = PlantationInfrastructureCatalog.getPreset(InfrastructureType.bridge);
      expect(bridge.label, 'Jembatan');

      final culvert = PlantationInfrastructureCatalog.getPreset(InfrastructureType.culvert);
      expect(culvert.label, 'Gorong-gorong');

      final drainPri = PlantationInfrastructureCatalog.getPreset(InfrastructureType.drainPrimary);
      expect(drainPri.label, 'Parit Primer');

      final drainSec = PlantationInfrastructureCatalog.getPreset(InfrastructureType.drainSecondary);
      expect(drainSec.label, 'Parit Sekunder');

      final tpb = PlantationInfrastructureCatalog.getPreset(InfrastructureType.tpb);
      expect(tpb.label, 'TPB');
    });

    test('3. Correct geometry type mapping (Line vs Point)', () {
      expect(InfrastructureType.roadMain.geometryType, GisGeometryType.lineString);
      expect(InfrastructureType.roadCollection.geometryType, GisGeometryType.lineString);
      expect(InfrastructureType.drainPrimary.geometryType, GisGeometryType.lineString);
      expect(InfrastructureType.drainSecondary.geometryType, GisGeometryType.lineString);

      expect(InfrastructureType.bridge.geometryType, GisGeometryType.point);
      expect(InfrastructureType.culvert.geometryType, GisGeometryType.point);
      expect(InfrastructureType.tpb.geometryType, GisGeometryType.point);
    });

    test('4. Road Main field schema contains required attributes', () {
      final preset = PlantationInfrastructureCatalog.getPreset(InfrastructureType.roadMain);
      final keys = preset.fields.map((f) => f.key).toSet();

      expect(keys, contains(PlantationInfrastructureKeys.code));
      expect(keys, contains(PlantationInfrastructureKeys.name));
      expect(keys, contains(PlantationInfrastructureKeys.surface));
      expect(keys, contains(PlantationInfrastructureKeys.width));
      expect(keys, contains(PlantationInfrastructureKeys.condition));
      expect(keys, contains(PlantationInfrastructureKeys.status));
    });

    test('5. Bridge field schema contains required attributes', () {
      final preset = PlantationInfrastructureCatalog.getPreset(InfrastructureType.bridge);
      final keys = preset.fields.map((f) => f.key).toSet();

      expect(keys, contains(PlantationInfrastructureKeys.code));
      expect(keys, contains(PlantationInfrastructureKeys.name));
      expect(keys, contains(PlantationInfrastructureKeys.material));
      expect(keys, contains(PlantationInfrastructureKeys.length));
      expect(keys, contains(PlantationInfrastructureKeys.condition));
      expect(keys, contains(PlantationInfrastructureKeys.status));
    });

    test('6. Culvert field schema contains required attributes', () {
      final preset = PlantationInfrastructureCatalog.getPreset(InfrastructureType.culvert);
      final keys = preset.fields.map((f) => f.key).toSet();

      expect(keys, contains(PlantationInfrastructureKeys.code));
      expect(keys, contains(PlantationInfrastructureKeys.culvertType));
      expect(keys, contains(PlantationInfrastructureKeys.diameter));
      expect(keys, contains(PlantationInfrastructureKeys.condition));
      expect(keys, contains(PlantationInfrastructureKeys.status));
    });

    test('7. Drain Primary & Secondary field schemas contain required attributes', () {
      final primary = PlantationInfrastructureCatalog.getPreset(InfrastructureType.drainPrimary);
      final secondary = PlantationInfrastructureCatalog.getPreset(InfrastructureType.drainSecondary);

      for (final p in [primary, secondary]) {
        final keys = p.fields.map((f) => f.key).toSet();
        expect(keys, contains(PlantationInfrastructureKeys.code));
        expect(keys, contains(PlantationInfrastructureKeys.width));
        expect(keys, contains(PlantationInfrastructureKeys.depth));
        expect(keys, contains(PlantationInfrastructureKeys.condition));
      }
    });

    test('8. TPB field schema contains required attributes', () {
      final preset = PlantationInfrastructureCatalog.getPreset(InfrastructureType.tpb);
      final keys = preset.fields.map((f) => f.key).toSet();

      expect(keys, contains(PlantationInfrastructureKeys.code));
      expect(keys, contains(PlantationInfrastructureKeys.name));
      expect(keys, contains(PlantationInfrastructureKeys.capacity));
      expect(keys, contains(PlantationInfrastructureKeys.platformType));
      expect(keys, contains(PlantationInfrastructureKeys.condition));
      expect(keys, contains(PlantationInfrastructureKeys.status));
    });

    test('9. Tagged attributes builder injects canonical category and type', () {
      final tagged = PlantationInfrastructureCatalog.buildTaggedAttributes(
        type: InfrastructureType.roadMain,
        fieldValues: {
          'code': 'MR-01',
          'surface': 'Aspal',
          'width_m': 6.0,
        },
      );

      expect(tagged[PlantationInfrastructureKeys.featureCategoryKey], 'plantation_infrastructure');
      expect(tagged[PlantationInfrastructureKeys.infrastructureTypeKey], 'road_main');
      expect(tagged['code'], 'MR-01');
      expect(tagged['surface'], 'Aspal');

      expect(PlantationInfrastructureCatalog.isPlantationInfrastructure(tagged), isTrue);
      expect(PlantationInfrastructureCatalog.getTypeFromAttributes(tagged), InfrastructureType.roadMain);
    });
  });

  // ==================== SECTION 2: DATABASE PERSISTENCE & CRUD TESTS ====================

  group('Phase 19 — Core GIS Persistence & Scoping', () {
    late Database db;
    final testProjectId = 'proj-plant-001';

    setUp(() async {
      db = await openDatabase(
        inMemoryDatabasePath,
        version: 12,
        onCreate: (db, version) async {
          // Projects table
          await db.execute('''
            CREATE TABLE IF NOT EXISTS projects (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              description TEXT,
              location_description TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              status TEXT NOT NULL DEFAULT 'active',
              last_camera_lat REAL,
              last_camera_lon REAL,
              last_camera_zoom REAL,
              metadata_json TEXT
            )
          ''');

          // Lines table (Core GIS)
          await db.execute('''
            CREATE TABLE IF NOT EXISTS lines (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              project_id TEXT NOT NULL DEFAULT '${Project.defaultProjectId}',
              name TEXT NOT NULL,
              category TEXT NOT NULL,
              description TEXT,
              points_json TEXT NOT NULL,
              length_meters REAL NOT NULL,
              color_value INTEGER NOT NULL,
              stroke_width REAL NOT NULL,
              created_at TEXT NOT NULL,
              updated_at TEXT,
              attributes_json TEXT
            )
          ''');

          // Waypoints table (Core GIS)
          await db.execute('''
            CREATE TABLE IF NOT EXISTS waypoints (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              project_id TEXT NOT NULL DEFAULT '${Project.defaultProjectId}',
              name TEXT NOT NULL,
              description TEXT,
              category TEXT NOT NULL,
              latitude REAL NOT NULL,
              longitude REAL NOT NULL,
              altitude REAL,
              accuracy REAL,
              created_at TEXT NOT NULL,
              updated_at TEXT,
              attributes_json TEXT
            )
          ''');

          // Estates / Afdelings / Blocks (Phase 18)
          await db.execute('''
            CREATE TABLE IF NOT EXISTS estates (
              id TEXT PRIMARY KEY,
              project_id TEXT NOT NULL,
              code TEXT NOT NULL,
              name TEXT NOT NULL,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              metadata_json TEXT
            )
          ''');

          await db.execute('''
            CREATE TABLE IF NOT EXISTS afdelings (
              id TEXT PRIMARY KEY,
              estate_id TEXT NOT NULL,
              project_id TEXT NOT NULL,
              code TEXT NOT NULL,
              name TEXT NOT NULL,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');

          await db.execute('''
            CREATE TABLE IF NOT EXISTS blocks (
              id TEXT PRIMARY KEY,
              afdeling_id TEXT NOT NULL,
              project_id TEXT NOT NULL,
              code TEXT NOT NULL,
              planting_year INTEGER,
              crop_type TEXT,
              area_feature_id INTEGER,
              area_ha REAL,
              sph_target INTEGER,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              attributes_json TEXT
            )
          ''');
        },
      );

      // Insert plantation project
      await db.insert('projects', {
        'id': testProjectId,
        'name': 'Kebun Kelapa Sawit Sei Putih',
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
        'metadata_json': jsonEncode({'domain': 'plantation', 'crop_type': 'oilPalm'}),
      });
    });

    tearDown(() async {
      await db.close();
    });

    test('10. Road Main LineFeature persists into lines table with dynamic attributes', () async {
      final points = [
        const LatLng(3.595196, 98.672226),
        const LatLng(3.596000, 98.673000),
        const LatLng(3.597500, 98.674500),
      ];

      final taggedAttrs = PlantationInfrastructureCatalog.buildTaggedAttributes(
        type: InfrastructureType.roadMain,
        fieldValues: {
          'code': 'MR-01',
          'name': 'Main Road Barat',
          'surface': 'Kerikil / Batu Pecah',
          'width_m': 6.0,
          'condition': 'Baik',
          'status': 'Aktif',
        },
      );

      final line = LineFeature.fromPoints(
        projectId: testProjectId,
        name: 'MR-01 - Main Road Barat',
        category: 'Jalan Utama',
        points: points,
        colorValue: InfrastructureType.roadMain.colorValue,
        strokeWidth: InfrastructureType.roadMain.strokeWidth,
        customAttributes: taggedAttrs,
      );

      final insertedId = await db.insert('lines', line.toMap());
      expect(insertedId, greaterThan(0));

      final rows = await db.query('lines', where: 'id = ?', whereArgs: [insertedId]);
      expect(rows.length, 1);

      final restored = LineFeature.fromMap(rows.first);
      expect(restored.name, 'MR-01 - Main Road Barat');
      expect(restored.category, 'Jalan Utama');
      expect(restored.points.length, 3);
      expect(restored.customAttributes['feature_category'], 'plantation_infrastructure');
      expect(restored.customAttributes['infrastructure_type'], 'road_main');
      expect(restored.customAttributes['surface'], 'Kerikil / Batu Pecah');
      expect(restored.customAttributes['width_m'], 6.0);
    });

    test('11. Bridge Waypoint persists into waypoints table with dynamic attributes', () async {
      final taggedAttrs = PlantationInfrastructureCatalog.buildTaggedAttributes(
        type: InfrastructureType.bridge,
        fieldValues: {
          'code': 'JMB-01',
          'name': 'Jembatan Divisi 1',
          'material': 'Beton Bertulang',
          'length_m': 10.5,
          'condition': 'Baik / Kuat',
        },
      );

      final waypoint = Waypoint(
        projectId: testProjectId,
        name: 'JMB-01 - Jembatan Divisi 1',
        category: 'Jembatan',
        latitude: 3.596500,
        longitude: 98.673500,
        createdAt: DateTime.now(),
        customAttributes: taggedAttrs,
      );

      final insertedId = await db.insert('waypoints', waypoint.toMap());
      expect(insertedId, greaterThan(0));

      final rows = await db.query('waypoints', where: 'id = ?', whereArgs: [insertedId]);
      final restored = Waypoint.fromMap(rows.first);

      expect(restored.name, 'JMB-01 - Jembatan Divisi 1');
      expect(restored.category, 'Jembatan');
      expect(restored.latitude, 3.596500);
      expect(restored.longitude, 98.673500);
      expect(restored.customAttributes['material'], 'Beton Bertulang');
      expect(restored.customAttributes['length_m'], 10.5);
    });

    test('12. TPB Waypoint persists into waypoints table with harvest capacity', () async {
      final taggedAttrs = PlantationInfrastructureCatalog.buildTaggedAttributes(
        type: InfrastructureType.tpb,
        fieldValues: {
          'code': 'TPB-12',
          'name': 'Pos Muat Blok B4',
          'capacity_tbs': 600,
          'platform_type': 'Lantai Beton Panggung',
          'condition': 'Baik / Bersih',
        },
      );

      final waypoint = Waypoint(
        projectId: testProjectId,
        name: 'TPB-12 - Pos Muat Blok B4',
        category: 'TPB',
        latitude: 3.597000,
        longitude: 98.674000,
        createdAt: DateTime.now(),
        customAttributes: taggedAttrs,
      );

      final insertedId = await db.insert('waypoints', waypoint.toMap());
      final rows = await db.query('waypoints', where: 'id = ?', whereArgs: [insertedId]);
      final restored = Waypoint.fromMap(rows.first);

      expect(restored.name, 'TPB-12 - Pos Muat Blok B4');
      expect(restored.customAttributes['capacity_tbs'], 600);
      expect(restored.customAttributes['platform_type'], 'Lantai Beton Panggung');
    });

    test('13. Drain Primary LineFeature persists with width and depth parameters', () async {
      final points = [
        const LatLng(3.598000, 98.675000),
        const LatLng(3.599000, 98.676000),
      ];

      final taggedAttrs = PlantationInfrastructureCatalog.buildTaggedAttributes(
        type: InfrastructureType.drainPrimary,
        fieldValues: {
          'code': 'DP-01',
          'width_m': 3.5,
          'depth_m': 2.0,
          'condition': 'Mengalir Lancar',
        },
      );

      final line = LineFeature.fromPoints(
        projectId: testProjectId,
        name: 'DP-01',
        category: 'Parit Primer',
        points: points,
        colorValue: InfrastructureType.drainPrimary.colorValue,
        strokeWidth: InfrastructureType.drainPrimary.strokeWidth,
        customAttributes: taggedAttrs,
      );

      final insertedId = await db.insert('lines', line.toMap());
      final rows = await db.query('lines', where: 'id = ?', whereArgs: [insertedId]);
      final restored = LineFeature.fromMap(rows.first);

      expect(restored.customAttributes['width_m'], 3.5);
      expect(restored.customAttributes['depth_m'], 2.0);
      expect(restored.customAttributes['condition'], 'Mengalir Lancar');
    });

    test('14. Project isolation: features in Project A are invisible in Project B', () async {
      const otherProjectId = 'proj-plant-002';

      // Insert line in testProjectId
      await db.insert('lines', LineFeature.fromPoints(
        projectId: testProjectId,
        name: 'Project A Road',
        category: 'Jalan Utama',
        points: [const LatLng(1.0, 1.0), const LatLng(1.1, 1.1)],
      ).toMap());

      // Insert line in otherProjectId
      await db.insert('lines', LineFeature.fromPoints(
        projectId: otherProjectId,
        name: 'Project B Road',
        category: 'Jalan Utama',
        points: [const LatLng(2.0, 2.0), const LatLng(2.1, 2.1)],
      ).toMap());

      final linesA = await db.query('lines', where: 'project_id = ?', whereArgs: [testProjectId]);
      final linesB = await db.query('lines', where: 'project_id = ?', whereArgs: [otherProjectId]);

      expect(linesA.length, 1);
      expect(linesA.first['name'], 'Project A Road');

      expect(linesB.length, 1);
      expect(linesB.first['name'], 'Project B Road');
    });
  });

  // ==================== SECTION 3: CAPABILITY GATING & REGRESSION TESTS ====================

  group('Phase 19 — Capability Gating & Phase 18 Regression', () {
    test('15. ProjectCapabilities gating: enableInfrastructurePresets', () {
      final generalCaps = ProjectCapabilities.general();
      expect(generalCaps.enableInfrastructurePresets, isFalse);

      final plantationCaps = ProjectCapabilities.plantation();
      expect(plantationCaps.enableInfrastructurePresets, isTrue);
    });

    test('16. ProjectConfiguration derived capabilities match domain configuration', () {
      final genConfig = ProjectConfiguration.general();
      expect(genConfig.toCapabilities().enableInfrastructurePresets, isFalse);

      final plantConfig = ProjectConfiguration.plantation(cropType: PlantationCropType.oilPalm);
      expect(plantConfig.toCapabilities().enableInfrastructurePresets, isTrue);
    });

    test('17. Phase 18 Plantation hierarchy and infrastructure features coexist seamlessly', () {
      final estate = Estate(
        id: 'est-001',
        projectId: 'proj-001',
        code: 'EST-1',
        name: 'Estate 1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final afd = Afdeling(
        id: 'afd-001',
        estateId: 'est-001',
        projectId: 'proj-001',
        code: 'AFD-1',
        name: 'Afdeling 1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final block = Block(
        id: 'blk-001',
        afdelingId: 'afd-001',
        projectId: 'proj-001',
        code: 'B-01',
        areaFeatureId: 10,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // Infrastructure tagged with block info in dynamic attributes
      final tpbAttributes = PlantationInfrastructureCatalog.buildTaggedAttributes(
        type: InfrastructureType.tpb,
        fieldValues: {
          'code': 'TPB-01',
          'estate_id': estate.id,
          'afdeling_id': afd.id,
          'block_id': block.id,
          'capacity_tbs': 500,
        },
      );

      final tpbWaypoint = Waypoint(
        projectId: 'proj-001',
        name: 'TPB-01',
        category: 'TPB',
        latitude: 3.5,
        longitude: 98.6,
        createdAt: DateTime.now(),
        customAttributes: tpbAttributes,
      );

      expect(tpbWaypoint.customAttributes['estate_id'], 'est-001');
      expect(tpbWaypoint.customAttributes['afdeling_id'], 'afd-001');
      expect(tpbWaypoint.customAttributes['block_id'], 'blk-001');
      expect(tpbWaypoint.customAttributes['infrastructure_type'], 'tpb');
    });

    test('18. GisFeature adapter integration: PointGisFeature & LineGisFeature expose custom attributes', () {
      final roadAttrs = PlantationInfrastructureCatalog.buildTaggedAttributes(
        type: InfrastructureType.roadCollection,
        fieldValues: {'code': 'CR-05', 'width_m': 4.0},
      );

      final line = LineFeature.fromPoints(
        name: 'CR-05',
        category: 'Jalan Koleksi',
        points: [const LatLng(1.0, 1.0), const LatLng(1.2, 1.2)],
        customAttributes: roadAttrs,
      );

      final lineGis = LineGisFeature.fromLine(line);
      expect(lineGis.customAttributes['infrastructure_type'], 'road_collection');
      expect(lineGis.customAttributes['width_m'], 4.0);
      expect(lineGis.attributes['width_m'], 4.0);
    });
  });
}
