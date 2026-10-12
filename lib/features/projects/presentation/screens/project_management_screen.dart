import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/providers/project_providers.dart';
import '../../domain/services/project_safety_interlock.dart';
import '../widgets/create_project_dialog.dart';
import '../widgets/edit_project_dialog.dart';

class ProjectManagementScreen extends ConsumerWidget {
  const ProjectManagementScreen({super.key});

  static Future<void> show(BuildContext context) {
    return Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => const ProjectManagementScreen(),
      ),
    );
  }

  String _formatDate(DateTime dt) {
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProject = ref.watch(activeProjectProvider).valueOrNull;
    final projectsAsync = ref.watch(projectsListProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        title: const Text(
          'Kelola Proyek',
          style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 18),
        ),
        iconTheme: const IconThemeData(color: Color(0xFF0F172A)),
        actions: [
          IconButton(
            icon: const Icon(Icons.add, color: Color(0xFF10B981)),
            tooltip: 'Buat Proyek Baru',
            onPressed: () => CreateProjectDialog.show(context),
          ),
        ],
      ),
      body: projectsAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: Color(0xFF10B981)),
        ),
        error: (err, stack) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Colors.redAccent, size: 40),
              const SizedBox(height: 8),
              Text('Gagal memuat proyek: $err', style: const TextStyle(color: Color(0xFF64748B))),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () => ref.refresh(projectsListProvider),
                child: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
        data: (projects) {
          if (projects.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.folder_open, color: Color(0xFFCBD5E1), size: 64),
                  const SizedBox(height: 12),
                  const Text(
                    'Belum ada proyek survey',
                    style: TextStyle(color: Color(0xFF0F172A), fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: () => CreateProjectDialog.show(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Buat Proyek'),
                    style: ElevatedButton.styleFrom(backgroundColor: Color(0xFF10B981), foregroundColor: Colors.white),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: projects.length,
            itemBuilder: (context, index) {
              final project = projects[index];
              final isActive = activeProject != null && activeProject.id == project.id;

              return Container(
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isActive ? Color(0xFF10B981) : Color(0xFFE2E8F0),
                    width: isActive ? 2 : 1,
                  ),
                  boxShadow: [
                    if (isActive)
                      BoxShadow(
                        color: Color(0xFF10B981).withValues(alpha: 0.15),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Row: Title & Active Badge
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            project.isDefault ? Icons.bookmark_outlined : Icons.folder_outlined,
                            color: isActive ? Color(0xFF10B981) : Color(0xFF64748B),
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  project.name,
                                  style: const TextStyle(
                                    color: Color(0xFF0F172A),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                if (project.locationDescription != null &&
                                    project.locationDescription!.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      const Icon(Icons.location_on_outlined, color: Color(0xFF059669), size: 13),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          project.locationDescription!,
                                          style: const TextStyle(color: Color(0xFF059669), fontSize: 12),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (isActive)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: Color(0xFF10B981), width: 1),
                              ),
                              child: const Text(
                                'PROYEK AKTIF',
                                style: TextStyle(
                                  color: Color(0xFF059669),
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                        ],
                      ),

                      if (project.description != null && project.description!.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          project.description!,
                          style: const TextStyle(color: Color(0xFF475569), fontSize: 13, height: 1.3),
                        ),
                      ],

                      const SizedBox(height: 12),
                      const Divider(color: Color(0xFFE2E8F0), height: 1),
                      const SizedBox(height: 10),

                      // Timestamps
                      Row(
                        children: [
                          const Icon(Icons.schedule, color: Color(0xFF94A3B8), size: 13),
                          const SizedBox(width: 4),
                          Text(
                            'Dibuat: ${_formatDate(project.createdAt)}',
                            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                          ),
                          const Spacer(),
                          Text(
                            'Diperbarui: ${_formatDate(project.updatedAt)}',
                            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      // Actions Row (Min 48dp touch targets)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => EditProjectDialog.show(context, project),
                            icon: const Icon(Icons.edit, size: 16),
                            label: const Text('Edit'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(80, 48),
                              foregroundColor: Color(0xFF475569),
                              side: const BorderSide(color: Color(0xFFCBD5E1)),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          if (!isActive)
                            ElevatedButton.icon(
                              onPressed: () async {
                                final isSafe = ProjectSafetyInterlock.verifyOrShowAlert(context, ref);
                                if (!isSafe) return;

                                final success = await ref
                                    .read(activeProjectProvider.notifier)
                                    .setActiveProject(project.id);
                                if (success && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Proyek aktif: ${project.name}'),
                                      backgroundColor: Colors.teal[800],
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.check_circle_outline, size: 16),
                              label: const Text('Pilih Aktif'),
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size(110, 48),
                                backgroundColor: Color(0xFF10B981),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
