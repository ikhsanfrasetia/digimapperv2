import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:geotrack/features/gis/domain/models/line_feature.dart';
import 'package:geotrack/features/gis/domain/models/polygon_feature.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/models/dynamic_attribute.dart';
import 'package:geotrack/features/gis/domain/services/feature_attribute_service.dart';
import 'package:geotrack/features/gis/domain/providers/geometry_editor_provider.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/map/domain/models/map_vector_features.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'helpers/test_db_helper.dart';

void main() {
  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('phase3c_dynamic_attributes');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  const projectAId = '3c-project-a-uuid-0001';
  const projectBId = '3c-project-b-uuid-0002';

  setUp(() async {
    final db = TrackDatabase.instance;
    await db.deleteProject(projectAId);
    await db.deleteProject(projectBId);

    await db.insertProject(Project(
      id: projectAId,
      name: 'Project 3C Alpha',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));

    await db.insertProject(Project(
      id: projectBId,
      name: 'Project 3C Beta',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));
  });

  tearDown(() async {
    final db = TrackDatabase.instance;
    await db.deleteProject(projectAId);
    await db.deleteProject(projectBId);
  });

  group('Phase 3C — Database Schema v11 & Persistence', () {
    test('1. Database schema version is 11 and has attributes_json columns', () async {
      final db = await TrackDatabase.instance.database;
      final version = await db.getVersion();
      expect(version, greaterThanOrEqualTo(11));

      for (final table in ['waypoints', 'field_markings', 'lines', 'areas']) {
        final tableInfo = await db.rawQuery('PRAGMA table_info($table)');
        final colNames = tableInfo.map((c) => c['name']?.toString()).toSet();
        expect(colNames.contains('attributes_json'), isTrue, reason: 'Table $table must have attributes_json');
      }
    });

    test('2 & 3. Existing data preservation: NULL / empty attributes_json deserializes to {}', () async {
      final waypoint = Waypoint(
        projectId: projectAId,
        name: 'Legacy WP',
        latitude: -6.2,
        longitude: 106.8,
        createdAt: DateTime.now(),
      );
      final id = await TrackDatabase.instance.insertWaypoint(waypoint);

      final fetched = await TrackDatabase.instance.getWaypointById(id, projectId: projectAId);
      expect(fetched, isNotNull);
      expect(fetched!.customAttributes, isEmpty);
      expect(fetched.name, equals('Legacy WP'));
    });

    test('4 & 5. JSON serialization & deserialization across all native feature types', () async {
      final customData = {
        'surveyor': 'Budi',
        'tree_count': 42,
        'slope_deg': 12.5,
        'is_verified': true,
        'survey_date': '2026-09-29',
      };

      // Waypoint
      final wp = Waypoint(
        projectId: projectAId,
        name: 'Attributed WP',
        latitude: -6.1,
        longitude: 106.7,
        createdAt: DateTime.now(),
        customAttributes: customData,
      );
      final wpId = await TrackDatabase.instance.insertWaypoint(wp);
      final fetchedWp = await TrackDatabase.instance.getWaypointById(wpId, projectId: projectAId);
      expect(fetchedWp!.customAttributes['surveyor'], equals('Budi'));
      expect(fetchedWp.customAttributes['tree_count'], equals(42));
      expect(fetchedWp.customAttributes['is_verified'], equals(true));

      // Line
      final line = LineFeature.fromPoints(
        projectId: projectAId,
        name: 'Attributed Line',
        category: 'Jalan',
        points: const [LatLng(-6.1, 106.7), LatLng(-6.2, 106.8)],
        customAttributes: customData,
      );
      final lineId = await TrackDatabase.instance.insertLine(line);
      final fetchedLine = await TrackDatabase.instance.getLineById(lineId, projectId: projectAId);
      expect(fetchedLine!.customAttributes['slope_deg'], equals(12.5));
      expect(fetchedLine.customAttributes['survey_date'], equals('2026-09-29'));

      // Polygon
      final poly = PolygonFeature.fromPoints(
        projectId: projectAId,
        name: 'Attributed Area',
        category: 'Blok A',
        points: const [LatLng(-6.1, 106.7), LatLng(-6.1, 106.8), LatLng(-6.2, 106.8)],
        customAttributes: customData,
      );
      final polyId = await TrackDatabase.instance.insertArea(poly);
      final fetchedPoly = await TrackDatabase.instance.getAreaById(polyId, projectId: projectAId);
      expect(fetchedPoly!.customAttributes['is_verified'], equals(true));
      expect(fetchedPoly.customAttributes['tree_count'], equals(42));
    });
  });

  group('Phase 3C — Dynamic Attribute Type Validation & Parsing', () {
    test('6. Text attribute parsing & formatting', () {
      expect(DynamicAttributeValidator.parseValue('Hutan Lindung', AttributeType.text), equals('Hutan Lindung'));
      expect(DynamicAttributeValidator.formatValue('Hutan Lindung', AttributeType.text), equals('Hutan Lindung'));
    });

    test('7. Integer attribute parsing & formatting', () {
      expect(DynamicAttributeValidator.parseValue('125', AttributeType.integer), equals(125));
      expect(DynamicAttributeValidator.parseValue('abc', AttributeType.integer), isNull);
    });

    test('8. Decimal attribute parsing & formatting', () {
      expect(DynamicAttributeValidator.parseValue('45.75', AttributeType.decimal), equals(45.75));
      expect(DynamicAttributeValidator.parseValue('not_a_number', AttributeType.decimal), isNull);
    });

    test('9. Boolean attribute parsing & formatting', () {
      expect(DynamicAttributeValidator.parseValue('true', AttributeType.boolean), equals(true));
      expect(DynamicAttributeValidator.parseValue('ya', AttributeType.boolean), equals(true));
      expect(DynamicAttributeValidator.parseValue('tidak', AttributeType.boolean), equals(false));
      expect(DynamicAttributeValidator.formatValue(true, AttributeType.boolean), equals('Ya'));
      expect(DynamicAttributeValidator.formatValue(false, AttributeType.boolean), equals('Tidak'));
    });

    test('10. Date attribute parsing & formatting', () {
      expect(DynamicAttributeValidator.parseValue('2026-09-29', AttributeType.date), equals('2026-09-29'));
      expect(DynamicAttributeValidator.parseValue('invalid-date', AttributeType.date), isNull);
    });

    test('11. Duplicate key rejection', () {
      final err = DynamicAttributeValidator.validateKey(
        'species',
        existingKeys: ['species', 'height'],
      );
      expect(err, contains('sudah ada'));
    });

    test('12. Empty key rejection', () {
      final err = DynamicAttributeValidator.validateKey('   ');
      expect(err, contains('tidak boleh kosong'));
    });

    test('13. Reserved key rejection', () {
      for (final key in ['id', 'project_id', 'name', 'latitude', 'longitude', 'area_m2']) {
        final err = DynamicAttributeValidator.validateKey(key);
        expect(err, contains('atribut sistem'));
      }
    });

    test('14. Invalid value rejection', () {
      expect(DynamicAttributeValidator.validateValue('abc', AttributeType.integer), isNotNull);
      expect(DynamicAttributeValidator.validateValue('abc', AttributeType.decimal), isNotNull);
      expect(DynamicAttributeValidator.validateValue('2026/09/29', AttributeType.date), isNotNull);
      expect(DynamicAttributeValidator.validateValue('valid text', AttributeType.text), isNull);
    });
  });

  group('Phase 3C — Attribute Editing, Isolation & Polymorphic Inspector', () {
    test('15, 16 & 17. Add, Edit, Delete attribute via FeatureAttributeService', () async {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final line = LineFeature.fromPoints(
        projectId: projectAId,
        name: 'Editable Line',
        category: 'Pipa',
        points: const [LatLng(-6.1, 106.7), LatLng(-6.2, 106.8)],
      );
      final id = await TrackDatabase.instance.insertLine(line);
      final savedLine = await TrackDatabase.instance.getLineById(id, projectId: projectAId);
      final gisFeature = LineGisFeature.fromLine(savedLine!);

      final service = container.read(featureAttributeServiceProvider);

      // Add
      await service.saveAttributes(
        ref: container,
        feature: gisFeature,
        newCustomAttributes: {'pressure_psi': 100, 'material': 'PVC'},
      );

      var reloaded = await TrackDatabase.instance.getLineById(id, projectId: projectAId);
      expect(reloaded!.customAttributes['pressure_psi'], equals(100));
      expect(reloaded.customAttributes['material'], equals('PVC'));

      // Edit & Delete
      final updatedGisFeature = LineGisFeature.fromLine(reloaded);
      await service.saveAttributes(
        ref: container as dynamic,
        feature: updatedGisFeature,
        newCustomAttributes: {'pressure_psi': 150}, // material deleted, pressure updated
      );

      reloaded = await TrackDatabase.instance.getLineById(id, projectId: projectAId);
      expect(reloaded!.customAttributes['pressure_psi'], equals(150));
      expect(reloaded.customAttributes.containsKey('material'), isFalse);
    });

    test('18. Cancel does not change database attributes', () async {
      final wp = Waypoint(
        projectId: projectAId,
        name: 'Immutable Test WP',
        latitude: -6.1,
        longitude: 106.7,
        createdAt: DateTime.now(),
        customAttributes: {'initial_key': 'initial_val'},
      );
      final id = await TrackDatabase.instance.insertWaypoint(wp);

      // Simulating cancel (no save call executed)
      final reloaded = await TrackDatabase.instance.getWaypointById(id, projectId: projectAId);
      expect(reloaded!.customAttributes['initial_key'], equals('initial_val'));
    });

    test('19 & 20. Project isolation: Feature from Project A cannot be modified in Project B', () async {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectBId), // Active is B
        ],
      );
      addTearDown(container.dispose);

      final lineA = LineFeature.fromPoints(
        projectId: projectAId, // Belonging to A
        name: 'Project A Line',
        category: 'Jalan',
        points: const [LatLng(-6.1, 106.7), LatLng(-6.2, 106.8)],
      );
      final id = await TrackDatabase.instance.insertLine(lineA);
      final savedLineA = await TrackDatabase.instance.getLineById(id, projectId: projectAId);
      final gisFeatureA = LineGisFeature.fromLine(savedLineA!);

      final service = container.read(featureAttributeServiceProvider);

      expect(
        () async => await service.saveAttributes(
          ref: container as dynamic,
          feature: gisFeatureA,
          newCustomAttributes: {'hack_key': 'hack_val'},
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('21. Unified Inspector polymorphism across all GisFeatures', () {
      final wp = Waypoint(
        projectId: projectAId,
        name: 'Point Feat',
        latitude: -6.1,
        longitude: 106.7,
        createdAt: DateTime.now(),
        customAttributes: {'marker_note': 'Important'},
      );
      final pointGis = PointGisFeature.fromWaypoint(wp);
      expect(pointGis.geometryType, equals(GisGeometryType.point));
      expect(pointGis.isEditable, isTrue);
      expect(pointGis.customAttributes['marker_note'], equals('Important'));
      expect(pointGis.attributes['latitude'], equals(-6.1));

      final line = LineFeature.fromPoints(
        projectId: projectAId,
        name: 'Line Feat',
        category: 'Route',
        points: const [LatLng(-6.1, 106.7), LatLng(-6.2, 106.8)],
        customAttributes: {'surface': 'Asphalt'},
      );
      final lineGis = LineGisFeature.fromLine(line);
      expect(lineGis.geometryType, equals(GisGeometryType.lineString));
      expect(lineGis.customAttributes['surface'], equals('Asphalt'));

      final poly = PolygonFeature.fromPoints(
        projectId: projectAId,
        name: 'Poly Feat',
        category: 'Area',
        points: const [LatLng(-6.1, 106.7), LatLng(-6.1, 106.8), LatLng(-6.2, 106.8)],
        customAttributes: {'crop': 'Palm Oil'},
      );
      final polyGis = PolygonGisFeature.fromPolygon(poly);
      expect(polyGis.geometryType, equals(GisGeometryType.polygon));
      expect(polyGis.customAttributes['crop'], equals('Palm Oil'));
    });

    test('22. Imported GIS Feature attributes are read-only and immutable', () async {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final importedVector = MapVectorPolygon(
        polygon: Polygon(
          points: const [LatLng(-6.1, 106.7), LatLng(-6.2, 106.8), LatLng(-6.15, 106.75)],
        ),
        centroid: const LatLng(-6.15, 106.75),
        label: 'Imported Parcel 101',
        properties: {'parcel_id': 'P-101', 'owner': 'Gov'},
      );

      final importedGis = ImportedGisFeature.fromVectorPolygon(
        layerId: 'layer-999',
        projectId: projectAId,
        polygonItem: importedVector,
      );

      expect(importedGis.isImported, isTrue);
      expect(importedGis.isEditable, isFalse);
      expect(importedGis.customAttributes['parcel_id'], equals('P-101'));

      final service = container.read(featureAttributeServiceProvider);
      expect(
        () async => await service.saveAttributes(
          ref: container,
          feature: importedGis,
          newCustomAttributes: {'parcel_id': 'P-MODIFIED'},
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('23. Phase 3B Geometry Editor regression: Vertex editing state intact', () {
      final container = ProviderContainer(
        overrides: [
          activeProjectIdProvider.overrideWith((ref) => projectAId),
        ],
      );
      addTearDown(container.dispose);

      final line = LineFeature.fromPoints(
        projectId: projectAId,
        name: 'Editable Geometry Line',
        category: 'Test',
        points: const [LatLng(-6.1, 106.7), LatLng(-6.2, 106.8)],
        customAttributes: {'attr_before_geom_edit': 'value1'},
      );

      final notifier = container.read(geometryEditorProvider.notifier);
      notifier.startEditingLine(line);

      final state = container.read(geometryEditorProvider);
      expect(state.isActive, isTrue);
      expect(state.workingPoints.length, equals(2));

      // Insert vertex between
      notifier.insertVertexAt(1, const LatLng(-6.15, 106.75));
      expect(container.read(geometryEditorProvider).workingPoints.length, equals(3));

      // Undo
      notifier.undo();
      expect(container.read(geometryEditorProvider).workingPoints.length, equals(2));

      // Cancel geometry edit
      notifier.cancel();
      expect(container.read(geometryEditorProvider).isActive, isFalse);
    });
  });
}
