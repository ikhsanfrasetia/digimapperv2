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
import '../../../sync/presentation/widgets/sync_status_badge.dart';
import 'package:geotrack/main.dart';

final tracksProvider = FutureProvider.autoDispose<List<Track>>((ref) async {
  final activeProjectId = ref.watch(activeProjectIdProvider);
  return await TrackDatabase.instance.getTracksByProject(activeProjectId);
});

class TrackListScreen extends ConsumerWidget {
  /// Optional filter from the Data screen (search / date range).
  final bool Function(Track track)? filter;

  const TrackListScreen({super.key, this.filter});

  static const Color _surfaceCard = Colors.white;
  static const Color _textPrimary = Color(0xFF0F172A);
  static const Color _textSecondary = Color(0xFF64748B);
  static const Color _borderSlate = Color(0xFFE2E8F0);
  static const Color _primaryEmerald = Color(0xFF10B981);
  static const Color _darkEmerald = Color(0xFF047857);
  static const Color _dangerRed = Color(0xFFEF4444);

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
      data: (allTracks) {
        final tracks = filter == null ? allTracks : allTracks.where(filter!).toList();
        if (allTracks.isNotEmpty && tracks.isEmpty) {
          return const Center(
            child: Text(
              'Tidak ada track yang cocok dengan filter',
              style: TextStyle(color: _textSecondary, fontSize: 13, fontWeight: FontWeight.w500),
            ),
          );
        }
        return tracks.isEmpty
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.route_outlined, size: 48, color: Color(0xFF94A3B8)),
                  SizedBox(height: 12),
                  Text(
                    'Belum ada jejak track tersimpan',
                    style: TextStyle(color: _textSecondary, fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Mulai rekaman rute dari menu Peta untuk menyimpan jejak.',
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                  ),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: tracks.length,
              itemBuilder: (context, index) {
                final track = tracks[index];
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: _surfaceCard,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _borderSlate),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x04000000),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    leading: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: _primaryEmerald.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: _primaryEmerald.withValues(alpha: 0.25)),
                      ),
                      child: const Icon(Icons.route, color: _primaryEmerald, size: 18),
                    ),
                    title: Text(
                      track.name,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _textPrimary),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              DateFormat('dd MMM yyyy • HH:mm').format(track.startTime),
                              style: const TextStyle(fontSize: 10.5, color: _textSecondary),
                            ),
                            SyncStatusBadge(
                              syncStatus: track.syncStatus,
                              syncedAt: track.syncedAt,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 12,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.straighten, size: 13, color: _darkEmerald),
                                const SizedBox(width: 4),
                                Text(
                                  '${(track.distance / 1000).toStringAsFixed(2)} km',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: _darkEmerald,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.timer_outlined, size: 13, color: _textSecondary),
                                const SizedBox(width: 4),
                                Text(
                                  _formatDuration(track.duration),
                                  style: const TextStyle(fontSize: 11, color: _textSecondary),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                    trailing: PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert, color: _textSecondary, size: 20),
                      color: Colors.white,
                      elevation: 4,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      onSelected: (value) async {
                        if (value == 'view_on_map') {
                          final points = await TrackDatabase.instance.getPointsForTrack(track.id!);
                          final events = await TrackDatabase.instance.getEventsForTrack(track.id!);
                          final trackWithPoints = Track(
                            id: track.id,
                            name: track.name,
                            startTime: track.startTime,
                            endTime: track.endTime,
                            distance: track.distance,
                            duration: track.duration,
                            points: points,
                            events: events,
                          );
                          ref.read(selectedTrackProvider.notifier).state = trackWithPoints;
                          ref.read(navigationTabIndexProvider.notifier).state = 0; // Switch to Map
                        } else if (value == 'export_gpx' || value == 'export_kml' || value == 'export_kmz') {
                          final messenger = ScaffoldMessenger.of(context);
                          try {
                            final points = await TrackDatabase.instance.getPointsForTrack(track.id!);
                            final events = await TrackDatabase.instance.getEventsForTrack(track.id!);
                            final file = value == 'export_gpx'
                                ? await GPXExporter.export(track, points, events: events)
                                : await KMLExporter.export(track, points, isKmz: value == 'export_kmz', events: events);
                            messenger.showSnackBar(SnackBar(
                              content: Text('Tersimpan di Download/DigiMapper/…/exports/${file.uri.pathSegments.last}'),
                              duration: const Duration(seconds: 3),
                            ));
                            await Share.shareXFiles([XFile(file.path)], text: 'Exported track: ${track.name}');
                          } catch (e) {
                            // Previously errors were swallowed and nothing happened.
                            messenger.showSnackBar(SnackBar(
                              content: Text('Ekspor gagal: $e'),
                              backgroundColor: Colors.redAccent,
                              duration: const Duration(seconds: 6),
                            ));
                          }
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
                              Icon(Icons.map_outlined, size: 18, color: _primaryEmerald),
                              SizedBox(width: 8),
                              Text('Lihat di Peta', style: TextStyle(fontSize: 12.5, color: _textPrimary)),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'export_gpx',
                          child: Row(
                            children: [
                              Icon(Icons.share_outlined, size: 18, color: _textSecondary),
                              SizedBox(width: 8),
                              Text('Ekspor GPX', style: TextStyle(fontSize: 12.5, color: _textPrimary)),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'export_kml',
                          child: Row(
                            children: [
                              Icon(Icons.file_download_outlined, size: 18, color: _textSecondary),
                              SizedBox(width: 8),
                              Text('Ekspor KML', style: TextStyle(fontSize: 12.5, color: _textPrimary)),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'export_kmz',
                          child: Row(
                            children: [
                              Icon(Icons.archive_outlined, size: 18, color: _textSecondary),
                              SizedBox(width: 8),
                              Text('Ekspor KMZ', style: TextStyle(fontSize: 12.5, color: _textPrimary)),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(Icons.delete_outline, size: 18, color: _dangerRed),
                              SizedBox(width: 8),
                              Text('Hapus Jejak', style: TextStyle(fontSize: 12.5, color: _dangerRed)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
      },
      loading: () => const Center(child: CircularProgressIndicator(color: _primaryEmerald)),
      error: (e, s) => Center(child: Text('Error: $e', style: const TextStyle(color: _dangerRed))),
    );
  }
}
