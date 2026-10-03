import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geotrack/features/projects/domain/models/project.dart';
import 'package:geotrack/features/projects/data/project_repository.dart';
import 'package:geotrack/features/projects/domain/providers/project_providers.dart';
import 'helpers/test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    TestDbHelper.initTestSqflite();
    await TestDbHelper.setupIsolatedTrackDatabase('phase2b_project_provider');
  });

  tearDownAll(() async {
    await TestDbHelper.cleanupIsolatedTrackDatabase();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    final repo = ProjectRepository();
    for (final id in [
      'new-project-001',
      'update-project-001',
      'project-b-777',
      'project-c-999',
    ]) {
      try {
        await repo.deleteProject(id);
      } catch (_) {}
    }
  });

  group('PHASE 2B — Project Repository & Persistence Unit Tests', () {
    test('TEST 01: Load Default Project from repository', () async {
      final repo = ProjectRepository();
      final defaultProj = await repo.getDefaultProject();

      expect(defaultProj.id, equals(Project.defaultProjectId));
      expect(defaultProj.name, equals('Proyek Default'));
      expect(defaultProj.isDefault, isTrue);
    });

    test('TEST 02: Load all Projects from repository', () async {
      final repo = ProjectRepository();
      final projects = await repo.getAllProjects();

      expect(projects.isNotEmpty, isTrue);
      expect(projects.any((p) => p.id == Project.defaultProjectId), isTrue);
    });

    test('TEST 03: Load Project by ID', () async {
      final repo = ProjectRepository();
      final project = await repo.getProjectById(Project.defaultProjectId);

      expect(project, isNotNull);
      expect(project!.id, equals(Project.defaultProjectId));
    });

    test('TEST 04: Persist active project ID to SharedPreferences', () async {
      final repo = ProjectRepository();
      const testId = 'test-proj-456';
      await repo.persistActiveProjectId(testId);

      final persistedId = await repo.getPersistedActiveProjectId();
      expect(persistedId, equals(testId));
    });

    test('TEST 08: Missing persisted Project falls back to Default Project', () async {
      SharedPreferences.setMockInitialValues({'active_project_id': 'non-existent-uuid-999'});
      final repo = ProjectRepository();
      final initialProject = await repo.resolveInitialActiveProject();

      expect(initialProject.id, equals(Project.defaultProjectId));
      expect(initialProject.name, equals('Proyek Default'));
    });

    test('TEST 09: Create Project via repository and verify in list', () async {
      final repo = ProjectRepository();
      final now = DateTime.now();
      final newProj = Project(
        id: 'new-project-001',
        name: 'Survei Kelapa Sawit Blok B',
        description: 'Proyek survei afdeling 3',
        createdAt: now,
        updatedAt: now,
      );

      await repo.insertProject(newProj);
      final retrieved = await repo.getProjectById('new-project-001');

      expect(retrieved, isNotNull);
      expect(retrieved!.name, equals('Survei Kelapa Sawit Blok B'));
    });

    test('TEST 10: Update Project metadata', () async {
      final repo = ProjectRepository();
      final now = DateTime.now();
      final newProj = Project(
        id: 'update-project-001',
        name: 'Proyek Lama',
        description: 'Deskripsi lama',
        createdAt: now,
        updatedAt: now,
      );
      await repo.insertProject(newProj);

      final updatedProj = newProj.copyWith(
        name: 'Proyek Baru Diperbarui',
        description: 'Deskripsi baru',
      );
      await repo.updateProject(updatedProj);

      final retrieved = await repo.getProjectById('update-project-001');
      expect(retrieved!.name, equals('Proyek Baru Diperbarui'));
      expect(retrieved.description, equals('Deskripsi baru'));
    });
  });

  group('PHASE 2B — Active Project StateNotifier & Riverpod Tests', () {
    test('TEST 05: Reload provider preserves active project', () async {
      SharedPreferences.setMockInitialValues({'active_project_id': Project.defaultProjectId});

      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Await initialization
      await container.read(activeProjectProvider.notifier).initialization;
      final activeProj = container.read(activeProjectProvider).valueOrNull;

      expect(activeProj, isNotNull);
      expect(activeProj!.id, equals(Project.defaultProjectId));

      // Reload
      await container.read(activeProjectProvider.notifier).reload();
      final reloaded = container.read(activeProjectProvider).valueOrNull;
      expect(reloaded!.id, equals(Project.defaultProjectId));
    });

    test('TEST 06: Switch Project A -> Project B updates activeProjectProvider and activeProjectIdProvider', () async {
      final repo = ProjectRepository();
      final now = DateTime.now();
      final projectB = Project(
        id: 'project-b-777',
        name: 'Proyek Kebun Raya',
        createdAt: now,
        updatedAt: now,
      );
      await repo.insertProject(projectB);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(activeProjectProvider.notifier).initialization;

      // Switch to Project B
      final success = await container.read(activeProjectProvider.notifier).setActiveProject('project-b-777');
      expect(success, isTrue);

      final active = container.read(activeProjectProvider).valueOrNull;
      expect(active, isNotNull);
      expect(active!.id, equals('project-b-777'));
      expect(active.name, equals('Proyek Kebun Raya'));

      // Verify derived provider
      final activeId = container.read(activeProjectIdProvider);
      expect(activeId, equals('project-b-777'));

      // Verify persistence
      final persisted = await repo.getPersistedActiveProjectId();
      expect(persisted, equals('project-b-777'));
    });

    test('TEST 07: Invalid Project ID does not crash and leaves active project unchanged', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(activeProjectProvider.notifier).initialization;
      final initialId = container.read(activeProjectIdProvider);

      final success = await container.read(activeProjectProvider.notifier).setActiveProject('invalid-non-existent-uuid');
      expect(success, isFalse);

      final currentId = container.read(activeProjectIdProvider);
      expect(currentId, equals(initialId));
    });

    test('TEST 11: Restart provider restores persisted active project', () async {
      final repo = ProjectRepository();
      final now = DateTime.now();
      final projectC = Project(
        id: 'project-c-999',
        name: 'Proyek Hutan Lindung',
        createdAt: now,
        updatedAt: now,
      );
      await repo.insertProject(projectC);
      await repo.persistActiveProjectId('project-c-999');

      // Create new ProviderContainer simulating app restart
      final newContainer = ProviderContainer();
      addTearDown(newContainer.dispose);

      await newContainer.read(activeProjectProvider.notifier).initialization;

      final active = newContainer.read(activeProjectProvider).valueOrNull;
      expect(active, isNotNull);
      expect(active!.id, equals('project-c-999'));
      expect(active.name, equals('Proyek Hutan Lindung'));
      expect(newContainer.read(activeProjectIdProvider), equals('project-c-999'));
    });

    test('Creation via notifier allows optional activation', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(activeProjectProvider.notifier).initialization;

      final created = await container.read(activeProjectProvider.notifier).createProject(
        name: 'Survei Batas Wilayah',
        description: 'Survei pilar batas',
        setAsActive: true,
      );

      expect(created.name, equals('Survei Batas Wilayah'));
      final activeId = container.read(activeProjectIdProvider);
      expect(activeId, equals(created.id));

      // Cleanup
      final repo = ProjectRepository();
      await repo.deleteProject(created.id);
    });
  });
}
