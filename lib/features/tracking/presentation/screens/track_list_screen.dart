import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../../data/track_database.dart';
import '../../data/gpx_exporter.dart';
import '../../data/kml_exporter.dart';
import '../../domain/models/track.dart';
import '../../domain/providers/tracking_providers.dart';
import '../../../projects/domain/providers/project_providers.dart';
import 'package:geotrack/main.dart';

final tracksProvider = FutureProvider.autoDispose<List<Track>>((ref) async {
  final activeProjectId = ref.watch(activeProjectIdProvider);
  return await TrackDatabase.instance.getTracksByProject(activeProjectId);
});

class TrackListScreen extends ConsumerWidget {
  const TrackListScreen({super.key});

  String _formatDuration(Duration d) {
    String twoDigits(int n) => n.toString().padLeft(2, "0");
    String twoDigitMinutes = twoDigits(d.inMinutes.remainder(60));
    String twoDigitSeconds = twoDigits(d.inSeconds.remainder(60));
    return "${twoDigits(d.inHours)}:$twoDigitMinutes:$twoDigitSeconds";
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracksAsync = ref.watch(tracksProvider);

    return tracksAsync.when(
      data: (tracks) => tracks.isEmpty
            ? const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.route_outlined, size: 64, color: Colors.grey),
                    SizedBox(height: 16),
                    Text('No tracks recorded yet', style: TextStyle(color: Colors.grey)),
                  ],
                ),
              )
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: tracks.length,
                itemBuilder: (context, index) {
                  final track = tracks[index];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      title: Text(track.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          Text(DateFormat('MMM dd, yyyy • HH:mm').format(track.startTime)),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(Icons.straighten, size: 14, color: Colors.grey),
                              const SizedBox(width: 4),
                              Text('${(track.distance / 1000).toStringAsFixed(2)} km'),
                              const SizedBox(width: 16),
                              const Icon(Icons.timer_outlined, size: 14, color: Colors.grey),
                              const SizedBox(width: 4),
                              Text(_formatDuration(track.duration)),
                            ],
                          ),
                        ],
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) async {
                          if (value == 'view_on_map') {
                            final points = await TrackDatabase.instance.getPointsForTrack(track.id!);
                            final trackWithPoints = Track(
                              id: track.id,
                              name: track.name,
                              startTime: track.startTime,
                              endTime: track.endTime,
                              distance: track.distance,
                              duration: track.duration,
                              points: points,
                            );
                            ref.read(selectedTrackProvider.notifier).state = trackWithPoints;
                            ref.read(navigationTabIndexProvider.notifier).state = 0; // Switch to Map
                          } else if (value == 'export_gpx' || value == 'export_kml' || value == 'export_kmz') {
                            final points = await TrackDatabase.instance.getPointsForTrack(track.id!);
                            final file = value == 'export_gpx' 
                                ? await GPXExporter.export(track, points)
                                : await KMLExporter.export(track, points, isKmz: value == 'export_kmz');
                            await Share.shareXFiles([XFile(file.path)], text: 'Exported track: ${track.name}');
                          } else if (value == 'delete') {
                            final activeProjectId = ref.read(activeProjectIdProvider);
                            await TrackDatabase.instance.deleteTrackScoped(track.id!, activeProjectId);
                            ref.invalidate(tracksProvider);
                          }
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: 'view_on_map',
                            child: Row(
                              children: [
                                Icon(Icons.map_outlined, size: 20, color: Colors.blue),
                                SizedBox(width: 8),
                                Text('View on Map', style: TextStyle(color: Colors.blue)),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'export_gpx',
                            child: Row(
                              children: [
                                Icon(Icons.share_outlined, size: 20),
                                SizedBox(width: 8),
                                Text('Export GPX'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'export_kml',
                            child: Row(
                              children: [
                                Icon(Icons.map_outlined, size: 20),
                                SizedBox(width: 8),
                                Text('Export KML'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'export_kmz',
                            child: Row(
                              children: [
                                Icon(Icons.archive_outlined, size: 20),
                                SizedBox(width: 8),
                                Text('Export KMZ'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'delete',
                            child: Row(
                              children: [
                                Icon(Icons.delete_outline, size: 20, color: Colors.red),
                                SizedBox(width: 8),
                                Text('Delete', style: TextStyle(color: Colors.red)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) => Center(child: Text('Error: $e')),
      );
  }
}
