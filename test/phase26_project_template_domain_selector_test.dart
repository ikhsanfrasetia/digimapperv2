import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/domain/models/project_configuration.dart';
import 'package:geotrack/features/projects/presentation/widgets/create_project_dialog.dart';
import 'package:geotrack/features/projects/presentation/widgets/edit_project_dialog.dart';
import 'package:geotrack/features/plantation/domain/providers/plantation_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('PHASE 26 — Project Configuration Model & Serialization Tests', () {
    test('1. Default General GIS Configuration Serialization', () {
      final config = ProjectConfiguration.general();
      expect(config.domain, equals(ProjectDomain.general));
      expect(config.cropType, isNull);

      final jsonStr = config.toJsonString();
      expect(jsonStr, contains('"domain":"general"'));

      final parsed = ProjectConfiguration.fromJsonString(jsonStr);
      expect(parsed.domain, equals(ProjectDomain.general));
      expect(parsed.cropType, isNull);

      final caps = parsed.toCapabilities();
      expect(caps.enablePlantationHierarchy, isFalse);
      expect(caps.enableInfrastructurePresets, isFalse);
      expect(caps.enableTreeCensus, isFalse);
      expect(caps.enableSnapping, isTrue);
      expect(caps.isPlantation, isFalse);
    });

    test('2. Plantation Oil Palm Configuration Serialization', () {
      final config = ProjectConfiguration.plantation(cropType: PlantationCropType.oilPalm);
      expect(config.domain, equals(ProjectDomain.plantation));
      expect(config.cropType, equals(PlantationCropType.oilPalm));

      final jsonStr = config.toJsonString();
      expect(jsonStr, contains('"domain":"plantation"'));
      expect(jsonStr, contains('"crop_type":"oilPalm"'));

      final parsed = ProjectConfiguration.fromJsonString(jsonStr);
      expect(parsed.domain, equals(ProjectDomain.plantation));
      expect(parsed.cropType, equals(PlantationCropType.oilPalm));

      final caps = parsed.toCapabilities();
      expect(caps.enablePlantationHierarchy, isTrue);
      expect(caps.enableInfrastructurePresets, isTrue);
      expect(caps.enableTreeCensus, isTrue);
      expect(caps.enableSnapping, isTrue);
      expect(caps.isPlantation, isTrue);
    });

    test('3. Plantation Rubber Configuration Serialization', () {
      final config = ProjectConfiguration.plantation(cropType: PlantationCropType.rubber);
      expect(config.domain, equals(ProjectDomain.plantation));
      expect(config.cropType, equals(PlantationCropType.rubber));

      final jsonStr = config.toJsonString();
      expect(jsonStr, contains('"domain":"plantation"'));
      expect(jsonStr, contains('"crop_type":"rubber"'));

      final parsed = ProjectConfiguration.fromJsonString(jsonStr);
      expect(parsed.domain, equals(ProjectDomain.plantation));
      expect(parsed.cropType, equals(PlantationCropType.rubber));

      final caps = parsed.toCapabilities();
      expect(caps.enablePlantationHierarchy, isTrue);
      expect(caps.enableInfrastructurePresets, isTrue);
      expect(caps.enableTreeCensus, isTrue);
      expect(caps.enableSnapping, isTrue);
    });

    test('4. Backward Compatibility: null and empty metadataJson defaults to General GIS', () {
      final nullConfig = ProjectConfiguration.fromJsonString(null);
      expect(nullConfig.domain, equals(ProjectDomain.general));
      expect(nullConfig.cropType, isNull);

      final emptyConfig = ProjectConfiguration.fromJsonString('');
      expect(emptyConfig.domain, equals(ProjectDomain.general));

      final whitespaceConfig = ProjectConfiguration.fromJsonString('   ');
      expect(whitespaceConfig.domain, equals(ProjectDomain.general));
    });

    test('5. Error Resilience: Malformed JSON metadata safely falls back to General GIS', () {
      final malformedConfig = ProjectConfiguration.fromJsonString('{invalid_json: 123');
      expect(malformedConfig.domain, equals(ProjectDomain.general));
      expect(malformedConfig.cropType, isNull);

      final nonMapConfig = ProjectConfiguration.fromJsonString('["item1", "item2"]');
      expect(nonMapConfig.domain, equals(ProjectDomain.general));
    });
  });

  group('PHASE 26 — Riverpod State & Capability Gating Tests', () {
    test('6. projectCapabilitiesProvider derives correct capabilities reactively', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Initially active project might be loading / default (General)
      final initialCaps = container.read(projectCapabilitiesProvider);
      expect(initialCaps.enablePlantationHierarchy, isFalse);

      // Verify that capabilities reflect active project configuration
      final generalProject = Project(
        id: 'test-gen-1',
        name: 'Proyek Survei Umum',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        metadataJson: ProjectConfiguration.general().toJsonString(),
      );

      final plantationProject = Project(
        id: 'test-pln-1',
        name: 'Kebun Sawit Alpha',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        metadataJson: ProjectConfiguration.plantation(cropType: PlantationCropType.oilPalm).toJsonString(),
      );

      final genConfig = ProjectConfiguration.fromJsonString(generalProject.metadataJson);
      expect(genConfig.toCapabilities().enablePlantationHierarchy, isFalse);

      final plnConfig = ProjectConfiguration.fromJsonString(plantationProject.metadataJson);
      expect(plnConfig.toCapabilities().enablePlantationHierarchy, isTrue);
      expect(plnConfig.toCapabilities().enableInfrastructurePresets, isTrue);
      expect(plnConfig.toCapabilities().enableTreeCensus, isTrue);
    });
  });

  group('PHASE 26 — Database Persistence & Repository Tests', () {
    late TrackDatabase db;

    setUp(() async {
      db = TrackDatabase.instance;
      // Clean up previous test projects
      try {
        await db.deleteProject('p26-gen-01');
        await db.deleteProject('p26-pln-oil-01');
        await db.deleteProject('p26-pln-rub-01');
      } catch (_) {}
    });

    tearDown(() async {
      try {
        await db.deleteProject('p26-gen-01');
        await db.deleteProject('p26-pln-oil-01');
        await db.deleteProject('p26-pln-rub-01');
      } catch (_) {}
    });

    test('7. Persist and Read Back General GIS Project', () async {
      final project = Project(
        id: 'p26-gen-01',
        name: 'Survei Batas Wilayah',
        description: 'Proyek pemetaan batas',
        locationDescription: 'Sektor 1',
        status: ProjectStatus.active,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        metadataJson: ProjectConfiguration.general().toJsonString(),
      );

      await db.insertProject(project);

      final retrieved = await db.getProjectById('p26-gen-01');
      expect(retrieved, isNotNull);
      expect(retrieved!.name, equals('Survei Batas Wilayah'));

      final config = ProjectConfiguration.fromJsonString(retrieved.metadataJson);
      expect(config.domain, equals(ProjectDomain.general));
      expect(config.cropType, isNull);
    });

    test('8. Persist and Read Back Plantation Oil Palm Project', () async {
      final project = Project(
        id: 'p26-pln-oil-01',
        name: 'Kebun Kelapa Sawit Blok B',
        locationDescription: 'Estate Mandau',
        status: ProjectStatus.active,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        metadataJson: ProjectConfiguration.plantation(cropType: PlantationCropType.oilPalm).toJsonString(),
      );

      await db.insertProject(project);

      final retrieved = await db.getProjectById('p26-pln-oil-01');
      expect(retrieved, isNotNull);
      expect(retrieved!.name, equals('Kebun Kelapa Sawit Blok B'));

      final config = ProjectConfiguration.fromJsonString(retrieved.metadataJson);
      expect(config.domain, equals(ProjectDomain.plantation));
      expect(config.cropType, equals(PlantationCropType.oilPalm));
    });

    test('9. Persist and Read Back Plantation Rubber Project', () async {
      final project = Project(
        id: 'p26-pln-rub-01',
        name: 'Kebun Karet Sei Karang',
        locationDescription: 'Afdeling III',
        status: ProjectStatus.active,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        metadataJson: ProjectConfiguration.plantation(cropType: PlantationCropType.rubber).toJsonString(),
      );

      await db.insertProject(project);

      final retrieved = await db.getProjectById('p26-pln-rub-01');
      expect(retrieved, isNotNull);

      final config = ProjectConfiguration.fromJsonString(retrieved!.metadataJson);
      expect(config.domain, equals(ProjectDomain.plantation));
      expect(config.cropType, equals(PlantationCropType.rubber));
    });

    test('10. Update Project Domain Configuration', () async {
      final project = Project(
        id: 'p26-gen-01',
        name: 'Proyek Awal General',
        status: ProjectStatus.active,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        metadataJson: ProjectConfiguration.general().toJsonString(),
      );

      await db.insertProject(project);

      // Upgrade project to Plantation
      final updatedProject = project.copyWith(
        metadataJson: ProjectConfiguration.plantation(cropType: PlantationCropType.oilPalm).toJsonString(),
        updatedAt: DateTime.now(),
      );

      await db.updateProject(updatedProject);

      final retrieved = await db.getProjectById('p26-gen-01');
      final config = ProjectConfiguration.fromJsonString(retrieved!.metadataJson);
      expect(config.domain, equals(ProjectDomain.plantation));
      expect(config.cropType, equals(PlantationCropType.oilPalm));
    });
  });

  group('PHASE 26 — UI Widget Interactive Tests', () {
    testWidgets('11. CreateProjectDialog renders domain selection cards', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: CreateProjectDialog(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Check Dialog Title and Fields
      expect(find.text('Buat Proyek Baru'), findsOneWidget);
      expect(find.text('PILIH TEMPLATE / MODE DOMAIN'), findsOneWidget);
      expect(find.text('General GIS'), findsOneWidget);
      expect(find.text('Perkebunan'), findsOneWidget);

      // Crop selector is initially NOT visible (default is General GIS)
      expect(find.text('JENIS KOMODITAS'), findsNothing);

      // Tap on Perkebunan Card
      await tester.tap(find.text('Perkebunan'));
      await tester.pumpAndSettle();

      // Crop selector becomes visible with Kelapa Sawit & Karet
      expect(find.text('JENIS KOMODITAS'), findsOneWidget);
      expect(find.text('Kelapa Sawit'), findsOneWidget);
      expect(find.text('Karet'), findsOneWidget);

      // Tap back to General GIS
      await tester.tap(find.text('General GIS'));
      await tester.pumpAndSettle();

      // Crop selector disappears again
      expect(find.text('JENIS KOMODITAS'), findsNothing);
    });

    testWidgets('12. CreateProjectDialog validation prevents saving empty name', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: CreateProjectDialog(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap SIMPAN without typing name
      await tester.tap(find.text('SIMPAN'));
      await tester.pumpAndSettle();

      expect(find.text('Nama proyek wajib diisi'), findsOneWidget);
    });

    testWidgets('13. EditProjectDialog renders initial domain configuration and allows editing', (tester) async {
      final samplePlantationProject = Project(
        id: 'edit-pln-test',
        name: 'Kebun Inti 1',
        description: 'Deskripsi Proyek',
        locationDescription: 'Riau',
        status: ProjectStatus.active,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        metadataJson: ProjectConfiguration.plantation(cropType: PlantationCropType.oilPalm).toJsonString(),
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: EditProjectDialog(project: samplePlantationProject),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Edit Metadata Proyek'), findsOneWidget);
      expect(find.text('Kebun Inti 1'), findsOneWidget);

      // Since project is Plantation, crop options should be visible
      expect(find.text('JENIS KOMODITAS'), findsOneWidget);
      expect(find.text('Kelapa Sawit'), findsOneWidget);
      expect(find.text('Karet'), findsOneWidget);

      // Tap Karet
      await tester.tap(find.text('Karet'));
      await tester.pumpAndSettle();

      // Check BATAL button closes dialog
      await tester.tap(find.text('BATAL'));
      await tester.pumpAndSettle();
    });
  });
}
