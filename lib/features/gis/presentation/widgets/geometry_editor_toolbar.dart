import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/gis/domain/providers/geometry_editor_provider.dart';

/// Floating HUD and action controls for the active post-save geometry vertex editing session.
class GeometryEditorToolbar extends ConsumerWidget {
  const GeometryEditorToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editor = ref.watch(geometryEditorProvider);
    if (!editor.isActive) return const SizedBox.shrink();

    final metricLabel = editor.isLine ? editor.formattedLength : editor.formattedAreaHa;
    final hasError = editor.validationError != null;

    return SafeArea(
      child: Stack(
        children: [
          // 1. TOP FLOATING HUD
          Positioned(
            top: 60,
            left: 12,
            right: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Main HUD Card
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: hasError ? const Color(0xFFEF4444) : const Color(0xFFE2E8F0),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: (hasError ? const Color(0xFFEF4444) : const Color(0xFF10B981)).withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          editor.isLine ? Icons.timeline_rounded : Icons.crop_square_rounded,
                          color: hasError ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              editor.featureName,
                              style: const TextStyle(
                                color: Color(0xFF0F172A),
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$metricLabel • ${editor.vertexCount} Titik Vertex',
                              style: TextStyle(
                                color: hasError ? const Color(0xFFEF4444) : const Color(0xFF64748B),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Mode indicator badge
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFFDE68A), width: 1),
                        ),
                        child: const Text(
                          'EDIT GEOMETRI',
                          style: TextStyle(
                            color: Color(0xFFB45309),
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Validation Error Banner (e.g. self-intersecting polygon)
                if (hasError) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFECACA), width: 1),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            editor.validationError!,
                            style: const TextStyle(
                              color: Color(0xFF991B1B),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // 2. BOTTOM FLOATING ACTION CONTROLS
          Positioned(
            bottom: 16,
            left: 12,
            right: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  // Cancel button
                  _buildCompactIconButton(
                    onTap: () => _confirmCancel(context, ref),
                    icon: Icons.close_rounded,
                    iconColor: const Color(0xFF475569),
                    bgColor: const Color(0xFFF1F5F9),
                    tooltip: 'Batal',
                  ),
                  const SizedBox(width: 6),

                  // Snap Toggle button
                  _buildCompactIconButton(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      ref.read(geometryEditorProvider.notifier).toggleSnapping();
                    },
                    icon: editor.isSnappingEnabled ? Icons.near_me_rounded : Icons.near_me_disabled_rounded,
                    iconColor: editor.isSnappingEnabled ? const Color(0xFF059669) : const Color(0xFF94A3B8),
                    bgColor: editor.isSnappingEnabled ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9),
                    tooltip: editor.isSnappingEnabled ? 'Snapping: AKTIF' : 'Snapping: NONAKTIF',
                  ),
                  const SizedBox(width: 6),

                  // Undo button
                  _buildCompactIconButton(
                    onTap: editor.canUndo
                        ? () {
                            HapticFeedback.lightImpact();
                            ref.read(geometryEditorProvider.notifier).undo();
                          }
                        : null,
                    icon: Icons.undo_rounded,
                    iconColor: editor.canUndo ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                    bgColor: editor.canUndo ? const Color(0xFFF1F5F9) : const Color(0xFFF8FAFC),
                    tooltip: 'Undo',
                  ),
                  const SizedBox(width: 6),

                  // Redo button
                  _buildCompactIconButton(
                    onTap: editor.canRedo
                        ? () {
                            HapticFeedback.lightImpact();
                            ref.read(geometryEditorProvider.notifier).redo();
                          }
                        : null,
                    icon: Icons.redo_rounded,
                    iconColor: editor.canRedo ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                    bgColor: editor.canRedo ? const Color(0xFFF1F5F9) : const Color(0xFFF8FAFC),
                    tooltip: 'Redo',
                  ),

                  // Delete selected vertex button (if a vertex is selected)
                  if (editor.selectedVertexIndex != null) ...[
                    const SizedBox(width: 6),
                    _buildCompactIconButton(
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        final deleted = ref.read(geometryEditorProvider.notifier).deleteVertex();
                        if (!deleted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                editor.isLine
                                    ? 'Garis membutuhkan minimal 2 titik.'
                                    : 'Polygon membutuhkan minimal 3 titik.',
                              ),
                              backgroundColor: const Color(0xFFEF4444),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                      icon: Icons.delete_outline_rounded,
                      iconColor: const Color(0xFFEF4444),
                      bgColor: const Color(0xFFFEE2E2),
                      tooltip: 'Hapus Titik Terpilih',
                    ),
                  ],

                  const Spacer(),

                  // Save button
                  ElevatedButton.icon(
                    onPressed: editor.isValid && !editor.isSaving
                        ? () async {
                            HapticFeedback.mediumImpact();
                            final success = await ref.read(geometryEditorProvider.notifier).save();
                            if (context.mounted) {
                              if (success) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Geometri fitur berhasil diperbarui.'),
                                    backgroundColor: Color(0xFF059669),
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(editor.validationError ?? 'Gagal menyimpan geometri.'),
                                    backgroundColor: const Color(0xFFEF4444),
                                  ),
                                );
                              }
                            }
                          }
                        : null,
                    icon: editor.isSaving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.check_rounded, size: 16),
                    label: Text(
                      editor.isSaving ? 'MENYIMPAN...' : 'SIMPAN',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: const Color(0xFFE2E8F0),
                      disabledForegroundColor: const Color(0xFF94A3B8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      minimumSize: const Size(0, 36),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      elevation: 0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactIconButton({
    required VoidCallback? onTap,
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    required String tooltip,
  }) {
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 36,
        height: 36,
        child: Material(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Center(
              child: Icon(
                icon,
                color: iconColor,
                size: 18,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmCancel(BuildContext context, WidgetRef ref) async {
    final editor = ref.read(geometryEditorProvider);
    if (!editor.isDirty) {
      ref.read(geometryEditorProvider.notifier).cancel();
      return;
    }

    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Batalkan Perubahan?',
          style: TextStyle(
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
        ),
        content: const Text(
          'Perubahan geometri yang belum disimpan akan dibuang dan kembali ke bentuk semula.',
          style: TextStyle(
            color: Color(0xFF64748B),
            fontSize: 13,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF64748B),
            ),
            child: const Text(
              'LANJUTKAN EDIT',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'BUANG PERUBAHAN',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            ),
          ),
        ],
      ),
    );

    if (discard == true) {
      ref.read(geometryEditorProvider.notifier).cancel();
    }
  }
}
