import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:geotrack/features/markers/domain/models/waypoint.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/markers/presentation/widgets/waypoint_dialog.dart';
import 'package:geotrack/features/markers/presentation/widgets/photo_viewer_dialog.dart';
import 'package:geotrack/features/tracking/data/track_database.dart';
import 'package:geotrack/features/navigation/domain/models/navigation_target.dart';
import 'package:geotrack/features/navigation/domain/providers/navigation_providers.dart';

class WaypointDetailSheet extends ConsumerWidget {
  final Waypoint waypoint;

  const WaypointDetailSheet({super.key, required this.waypoint});

  static void show(BuildContext context, Waypoint waypoint) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => WaypointDetailSheet(waypoint: waypoint),
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Waypoint'),
        content: Text('Are you sure you want to delete "${waypoint.name}"?'),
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
              if (waypoint.id != null) {
                await TrackDatabase.instance.deleteWaypoint(waypoint.id!);
                ref.invalidate(waypointsProvider);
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
    final cat = waypoint.markerCategory;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm:ss').format(waypoint.createdAt);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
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
                      const SizedBox(height: 8),
                      Text(
                        waypoint.name,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    Navigator.pop(context);
                    final result = await WaypointDialog.show(
                      context,
                      latitude: waypoint.latitude,
                      longitude: waypoint.longitude,
                      existingWaypoint: waypoint,
                    );
                    if (result != null) {
                      ref.invalidate(waypointsProvider);
                      final photoCountText = result.photoCount > 0 ? ' dengan ${result.photoCount} foto' : '';
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text('Waypoint "${result.name}" berhasil diperbarui$photoCountText'),
                          backgroundColor: const Color(0xFF059669),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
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
            if (waypoint.description != null && waypoint.description!.isNotEmpty) ...[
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
                    const Text('DESCRIPTION', style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(waypoint.description!, style: const TextStyle(fontSize: 14)),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black12,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Coordinates', style: TextStyle(fontSize: 11, color: Colors.grey)),
                        const SizedBox(height: 2),
                        Text(
                          '${waypoint.latitude.toStringAsFixed(6)}, ${waypoint.longitude.toStringAsFixed(6)}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (waypoint.photos.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'FOTO LAPANGAN (${waypoint.photos.length})',
                style: const TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 76,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: waypoint.photos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (ctx, i) {
                    final photo = waypoint.photos[i];
                    final filePath = photo['file_path'] as String?;
                    final file = filePath != null ? File(filePath) : null;
                    final exists = file != null && file.existsSync();

                    return GestureDetector(
                      onTap: () {
                        if (filePath != null) {
                          PhotoViewerDialog.show(context, localFilePath: filePath);
                        }
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: 76,
                          height: 76,
                          color: Colors.black26,
                          child: exists
                              ? Image.file(file, fit: BoxFit.cover)
                              : const Center(
                                  child: Icon(Icons.broken_image, size: 24, color: Colors.grey),
                                ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: () {
                  final messenger = ScaffoldMessenger.of(context);
                  ref.read(navigationSessionProvider.notifier).startNavigation(
                    NavigationTarget.fromWaypoint(waypoint),
                  );
                  Navigator.pop(context);
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text('Navigating to waypoint "${waypoint.name}"'),
                      backgroundColor: Colors.teal,
                    ),
                  );
                },
                icon: const Icon(Icons.navigation_outlined),
                label: const Text('NAVIGATE TO WAYPOINT'),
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
    );
  }
}
