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
            top: 70,
            left: 16,
            right: 16,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Main HUD Card
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF101820).withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: hasError ? Colors.redAccent : Colors.tealAccent,
                      width: 1.5,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black54,
                        blurRadius: 8,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: (hasError ? Colors.redAccent : Colors.tealAccent).withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          editor.isLine ? Icons.timeline_rounded : Icons.crop_square_rounded,
                          color: hasError ? Colors.redAccent : Colors.tealAccent,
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
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$metricLabel • ${editor.vertexCount} Titik Vertex',
                              style: TextStyle(
                                color: hasError ? Colors.redAccent.shade100 : Colors.tealAccent,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Mode indicator badge
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.amberAccent, width: 1),
                        ),
                        child: const Text(
                          'EDIT GEOMETRI',
                          style: TextStyle(
                            color: Colors.amberAccent,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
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
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.red.shade900.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.redAccent, width: 1),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            editor.validationError!,
                            style: const TextStyle(
                              color: Colors.white,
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
            bottom: 24,
            left: 16,
            right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF101820).withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white12),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black87,
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  // Cancel button
                  IconButton(
                    onPressed: () => _confirmCancel(context, ref),
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    tooltip: 'Batal',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  const SizedBox(width: 6),

                  // Snap Toggle button
                  IconButton(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      ref.read(geometryEditorProvider.notifier).toggleSnapping();
                    },
                    icon: Icon(
                      editor.isSnappingEnabled ? Icons.near_me_rounded : Icons.near_me_disabled_rounded,
                      size: 20,
                    ),
                    color: editor.isSnappingEnabled ? Colors.tealAccent : Colors.white38,
                    tooltip: editor.isSnappingEnabled ? 'Snapping: AKTIF' : 'Snapping: NONAKTIF',
                    style: IconButton.styleFrom(
                      backgroundColor: editor.isSnappingEnabled
                          ? Colors.tealAccent.withValues(alpha: 0.18)
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  const SizedBox(width: 6),

                  // Undo button
                  IconButton(
                    onPressed: editor.canUndo
                        ? () {
                            HapticFeedback.lightImpact();
                            ref.read(geometryEditorProvider.notifier).undo();
                          }
                        : null,
                    icon: const Icon(Icons.undo_rounded),
                    color: Colors.tealAccent,
                    disabledColor: Colors.white24,
                    tooltip: 'Undo',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  const SizedBox(width: 6),

                  // Redo button
                  IconButton(
                    onPressed: editor.canRedo
                        ? () {
                            HapticFeedback.lightImpact();
                            ref.read(geometryEditorProvider.notifier).redo();
                          }
                        : null,
                    icon: const Icon(Icons.redo_rounded),
                    color: Colors.tealAccent,
                    disabledColor: Colors.white24,
                    tooltip: 'Redo',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  const SizedBox(width: 6),

                  // Delete selected vertex button (if a vertex is selected)
                  if (editor.selectedVertexIndex != null) ...[
                    IconButton(
                      onPressed: () {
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
                              backgroundColor: Colors.redAccent,
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.delete_sweep_rounded, color: Colors.redAccent),
                      tooltip: 'Hapus Titik Terpilih',
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.red.withValues(alpha: 0.15),
                      ),
                    ),
                    const SizedBox(width: 6),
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
                                    backgroundColor: Color(0xFF2E7D32),
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(editor.validationError ?? 'Gagal menyimpan geometri.'),
                                    backgroundColor: Colors.redAccent,
                                  ),
                                );
                              }
                            }
                          }
                        : null,
                    icon: editor.isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.check_circle_outline_rounded, size: 18),
                    label: Text(
                      editor.isSaving ? 'MENYIMPAN...' : 'SIMPAN',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.tealAccent.shade700,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.grey.shade800,
                      disabledForegroundColor: Colors.white30,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 3,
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

  Future<void> _confirmCancel(BuildContext context, WidgetRef ref) async {
    final editor = ref.read(geometryEditorProvider);
    if (!editor.isDirty) {
      ref.read(geometryEditorProvider.notifier).cancel();
      return;
    }

    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101820),
        title: const Text('Batalkan Perubahan?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'Perubahan geometri yang belum disimpan akan dibuang dan kembali ke bentuk semula.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('LANJUTKAN EDIT'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('BUANG PERUBAHAN'),
          ),
        ],
      ),
    );

    if (discard == true) {
      ref.read(geometryEditorProvider.notifier).cancel();
    }
  }
}
