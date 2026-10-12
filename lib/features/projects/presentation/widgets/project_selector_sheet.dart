import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/providers/project_providers.dart';
import '../../domain/services/project_safety_interlock.dart';
import 'create_project_dialog.dart';
import '../screens/project_management_screen.dart';

class ProjectSelectorSheet extends ConsumerWidget {
  const ProjectSelectorSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: Color(0xFFE2E8F0)),
      ),
      builder: (ctx) => const ProjectSelectorSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProject = ref.watch(activeProjectProvider).valueOrNull;
    final projectsAsync = ref.watch(projectsListProvider);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Sheet Header
              Row(
                children: [
                  const Icon(Icons.workspaces_outlined, color: Color(0xFF10B981), size: 22),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'PILIH PROYEK',
                      style: TextStyle(
                        color: Color(0xFF0F172A),
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Color(0xFF64748B), size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Data spasial, layer, track, dan sensus AI difilter otomatis berdasarkan proyek yang aktif.',
                style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
              ),
              const SizedBox(height: 12),
              const Divider(color: Color(0xFFE2E8F0), height: 1),
              const SizedBox(height: 8),

              // Project List
              Flexible(
                child: projectsAsync.when(
                  loading: () => const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24.0),
                      child: CircularProgressIndicator(color: Color(0xFF10B981)),
                    ),
                  ),
                  error: (err, _) => Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Center(
                      child: Text('Gagal memuat proyek: $err', style: const TextStyle(color: Color(0xFF64748B))),
                    ),
                  ),
                  data: (projects) {
                    if (projects.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(24.0),
                        child: Center(
                          child: Text('Tidak ada proyek tersedia', style: TextStyle(color: Color(0xFF94A3B8))),
                        ),
                      );
                    }

                    return ListView.builder(
                      shrinkWrap: true,
                      itemCount: projects.length,
                      itemBuilder: (ctx, index) {
                        final project = projects[index];
                        final isActive = activeProject != null && activeProject.id == project.id;

                        return Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: isActive ? Color(0xFFECFDF5) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isActive ? Color(0xFF10B981) : Color(0xFFE2E8F0),
                              width: isActive ? 1.5 : 1,
                            ),
                          ),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                            minVerticalPadding: 10,
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isActive
                                    ? Color(0xFF10B981).withValues(alpha: 0.15)
                                    : Color(0xFFF1F5F9),
                              ),
                              child: Icon(
                                project.isDefault ? Icons.bookmark : Icons.folder,
                                color: isActive ? Color(0xFF10B981) : Color(0xFF64748B),
                                size: 20,
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    project.name,
                                    style: TextStyle(
                                      color: Color(0xFF0F172A),
                                      fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                if (project.isDefault)
                                  Container(
                                    margin: const EdgeInsets.only(left: 6),
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Text(
                                      'DEFAULT',
                                      style: TextStyle(color: Color(0xFF64748B), fontSize: 9, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: project.locationDescription != null && project.locationDescription!.isNotEmpty
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      project.locationDescription!,
                                      style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  )
                                : null,
                            trailing: isActive
                                ? const Icon(Icons.check_circle, color: Color(0xFF10B981), size: 22)
                                : const Icon(Icons.radio_button_unchecked, color: Color(0xFFCBD5E1), size: 20),
                            onTap: () async {
                              if (isActive) {
                                Navigator.pop(context);
                                return;
                              }

                              final isSafe = ProjectSafetyInterlock.verifyOrShowAlert(context, ref);
                              if (!isSafe) return;

                              final success = await ref
                                  .read(activeProjectProvider.notifier)
                                  .setActiveProject(project.id);

                              if (success && context.mounted) {
                                Navigator.pop(context);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Proyek aktif: ${project.name}'),
                                    backgroundColor: Colors.teal[800],
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                            },
                          ),
                        );
                      },
                    );
                  },
                ),
              ),

              const SizedBox(height: 12),
              const Divider(color: Color(0xFFE2E8F0), height: 1),
              const SizedBox(height: 12),

              // Bottom Action Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        ProjectManagementScreen.show(context);
                      },
                      icon: const Icon(Icons.settings_outlined, size: 16),
                      label: const Text('Kelola Proyek'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        foregroundColor: Color(0xFF0F172A),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        CreateProjectDialog.show(context);
                      },
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Buat Proyek'),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        backgroundColor: Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
