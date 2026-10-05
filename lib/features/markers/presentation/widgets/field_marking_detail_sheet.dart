import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:geotrack/features/markers/domain/models/field_marking.dart';
import 'package:geotrack/features/markers/domain/models/field_marking_photo.dart';
import 'package:geotrack/features/markers/domain/models/marker_category.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/core/services/photo_watermark_service.dart';
import 'package:geotrack/features/markers/presentation/widgets/photo_viewer_dialog.dart';
import 'package:geotrack/features/navigation/domain/models/navigation_target.dart';
import 'package:geotrack/features/navigation/domain/providers/navigation_providers.dart';

class FieldMarkingDetailSheet extends ConsumerWidget {
  final FieldMarking marking;

  const FieldMarkingDetailSheet({super.key, required this.marking});

  static void show(BuildContext context, FieldMarking marking) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FieldMarkingDetailSheet(marking: marking),
    );
  }

  Future<void> _addPhoto(BuildContext context, WidgetRef ref, {ImageSource source = ImageSource.camera}) async {
    if (marking.id == null) return;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        imageQuality: 90,
        maxWidth: 2400,
        maxHeight: 2400,
      );
      if (picked != null) {
        final processed = await PhotoWatermarkService.processAndSavePhoto(
          sourceFile: File(picked.path),
          markingId: marking.id!,
          latitude: marking.latitude,
          longitude: marking.longitude,
          altitude: marking.altitude,
          accuracy: marking.accuracy,
          heading: marking.heading,
          speed: marking.speed,
          timestamp: DateTime.now(),
        );
        await TrackDatabase.instance.insertFieldMarkingPhoto(processed);
        ref.invalidate(markingPhotosProvider(marking.id!));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Photo added to field mark'),
              backgroundColor: Colors.green,
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not capture photo: $e'),
            backgroundColor: Colors.orange[800],
          ),
        );
      }
    }
  }

  void _showEditDialog(BuildContext context, WidgetRef ref) {
    final titleController = TextEditingController(text: marking.title);
    final noteController = TextEditingController(text: marking.note ?? '');
    MarkerCategory category = marking.markerCategory;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Edit Field Mark'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<MarkerCategory>(
                  initialValue: category,
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: MarkerCategory.values.map((cat) {
                    return DropdownMenuItem(
                      value: cat,
                      child: Row(
                        children: [
                          Icon(cat.icon, color: cat.color, size: 18),
                          const SizedBox(width: 8),
                          Text(cat.label),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: (cat) {
                    if (cat != null) setState(() => category = cat);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Field Note',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final dialogNav = Navigator.of(ctx);
                final sheetNav = Navigator.of(context);
                final updated = marking.copyWith(
                  title: titleController.text.trim().isEmpty ? marking.title : titleController.text.trim(),
                  category: category.label,
                  note: noteController.text.trim().isEmpty ? null : noteController.text.trim(),
                  updatedAt: DateTime.now(),
                );
                await TrackDatabase.instance.updateFieldMarking(updated);
                ref.invalidate(fieldMarkingsProvider);
                dialogNav.pop();
                sheetNav.pop();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Field Mark'),
        content: Text('Are you sure you want to delete "${marking.title}" and its associated photos? The recorded track path will NOT be deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red[700]),
            onPressed: () async {
              final dialogNav = Navigator.of(ctx);
              final sheetNav = Navigator.of(context);
              if (marking.id != null) {
                await TrackDatabase.instance.deleteFieldMarking(marking.id!);
                ref.invalidate(fieldMarkingsProvider);
              }
              dialogNav.pop();
              sheetNav.pop();
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cat = marking.markerCategory;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm:ss').format(marking.createdAt);
    final photosAsync = marking.id != null
        ? ref.watch(markingPhotosProvider(marking.id!))
        : const AsyncValue<List<FieldMarkingPhoto>>.data([]);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.grey[600],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: cat.color.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: cat.color.withValues(alpha: 0.6)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(cat.icon, size: 14, color: cat.color),
                                  const SizedBox(width: 4),
                                  Text(
                                    cat.label.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: cat.color,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (marking.trackId != null) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.blueAccent.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Track #${marking.trackId}',
                                  style: const TextStyle(fontSize: 10, color: Colors.lightBlueAccent),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          marking.title,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _showEditDialog(context, ref),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                    onPressed: () => _confirmDelete(context, ref),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(dateStr, style: TextStyle(color: Colors.grey[400], fontSize: 13)),
              const Divider(height: 24),
              if (marking.note != null && marking.note!.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('FIELD NOTE', style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(marking.note!, style: const TextStyle(fontSize: 14)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  Expanded(
                    child: _DetailTile(
                      label: 'Coordinates',
                      value: '${marking.latitude.toStringAsFixed(6)}, ${marking.longitude.toStringAsFixed(6)}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _DetailTile(
                      label: 'GPS Accuracy',
                      value: marking.accuracy != null ? '±${marking.accuracy!.toStringAsFixed(1)} m' : 'N/A',
                    ),
                  ),
                  Expanded(
                    child: _DetailTile(
                      label: 'Altitude',
                      value: marking.altitude != null ? '${marking.altitude!.toStringAsFixed(1)} m' : 'N/A',
                    ),
                  ),
                  Expanded(
                    child: _DetailTile(
                      label: 'Speed',
                      value: marking.speed != null ? '${(marking.speed! * 3.6).toStringAsFixed(1)} km/h' : 'N/A',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // PHOTOS GALLERY SECTION
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  photosAsync.when(
                    data: (photos) => Text(
                      'PHOTOS (${photos.length})',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey[400]),
                    ),
                    loading: () => const Text('PHOTOS...', style: TextStyle(fontSize: 12, color: Colors.grey)),
                    error: (_, _) => const Text('PHOTOS', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  ),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: () => _addPhoto(context, ref, source: ImageSource.camera),
                        icon: const Icon(Icons.camera_alt, size: 16),
                        label: const Text('CAMERA', style: TextStyle(fontSize: 11)),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: Colors.tealAccent,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => _addPhoto(context, ref, source: ImageSource.gallery),
                        icon: const Icon(Icons.photo_library, size: 16),
                        label: const Text('GALLERY', style: TextStyle(fontSize: 11)),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: Colors.lightBlueAccent,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              photosAsync.when(
                data: (photos) {
                  if (photos.isEmpty) {
                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.03),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Center(
                        child: Text(
                          'No photos attached to this mark.',
                          style: TextStyle(color: Colors.grey[500], fontSize: 13),
                        ),
                      ),
                    );
                  }
                  return SizedBox(
                    height: 90,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: photos.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final photo = photos[index];
                        final file = File(photo.filePath);
                        return GestureDetector(
                          onTap: () async {
                            final deleted = await PhotoViewerDialog.show(
                              context,
                              photo: photo,
                              onDelete: () async {
                                if (photo.id != null) {
                                  await TrackDatabase.instance.deleteFieldMarkingPhoto(photo.id!);
                                }
                              },
                            );
                            if (deleted == true && marking.id != null) {
                              ref.invalidate(markingPhotosProvider(marking.id!));
                            }
                          },
                          child: Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: file.existsSync()
                                    ? Image.file(
                                        file,
                                        width: 90,
                                        height: 90,
                                        fit: BoxFit.cover,
                                      )
                                    : Container(
                                        width: 90,
                                        height: 90,
                                        color: Colors.grey[850],
                                        child: const Icon(Icons.image_not_supported, color: Colors.white30),
                                      ),
                              ),
                              if (photo.hasTimestampOverlay)
                                Positioned(
                                  bottom: 4,
                                  left: 4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.black87,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.pin_drop, size: 10, color: Colors.tealAccent),
                                        SizedBox(width: 2),
                                        Text('GEO', style: TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  );
                },
                loading: () => const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator())),
                error: (e, _) => Text('Error loading photos: $e', style: const TextStyle(color: Colors.redAccent)),
              ),

              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: () {
                    ref.read(navigationSessionProvider.notifier).startNavigation(
                      NavigationTarget.fromFieldMarking(marking),
                    );
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Navigating to field mark "${marking.title}"'),
                        backgroundColor: Colors.teal,
                      ),
                    );
                  },
                  icon: const Icon(Icons.navigation_outlined),
                  label: const Text('NAVIGATE TO POINT'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue[800],
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailTile extends StatelessWidget {
  final String label;
  final String value;

  const _DetailTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black12,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
