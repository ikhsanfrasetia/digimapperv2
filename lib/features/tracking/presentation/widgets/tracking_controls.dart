import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:io';
import 'package:geotrack/features/tracking/domain/models/track.dart';
import 'package:geotrack/features/tracking/domain/providers/tracking_providers.dart';
import 'package:geotrack/features/markers/presentation/widgets/quick_mark_dialog.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/core/services/gps_service.dart';

final currentTrackNameProvider = StateProvider<String>((ref) => "My Track");

class TrackingControls extends ConsumerWidget {
  const TrackingControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(trackingStatsProvider);
    final trackName = ref.watch(currentTrackNameProvider);

    String formatDuration(Duration d) {
      String twoDigits(int n) => n.toString().padLeft(2, "0");
      return "${twoDigits(d.inHours)}:${twoDigits(d.inMinutes.remainder(60))}:${twoDigits(d.inSeconds.remainder(60))}";
    }

    String getStatusText() {
      switch (stats.status) {
        case TrackingStatus.recording:
          return 'RECORDING';
        case TrackingStatus.paused:
          return 'PAUSED';
        case TrackingStatus.idle:
          return 'READY TO TRACK';
      }
    }

    Color getStatusColor() {
      switch (stats.status) {
        case TrackingStatus.recording:
          return Colors.redAccent;
        case TrackingStatus.paused:
          return Colors.orangeAccent;
        case TrackingStatus.idle:
          return Colors.green;
      }
    }

    void showNameEditDialog() {
      final controller = TextEditingController(text: trackName);
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Edit Track Name'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Enter track name',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final newName = controller.text.trim();
                if (newName.isNotEmpty) {
                  ref.read(currentTrackNameProvider.notifier).state = newName;
                }
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
    }

    Future<void> handleQuickMark({
      required double latitude,
      required double longitude,
      double? altitude,
      double? accuracy,
      double? speed,
      double? heading,
      int? trackId,
    }) async {
      final result = await QuickMarkDialog.show(
        context,
        latitude: latitude,
        longitude: longitude,
        altitude: altitude,
        accuracy: accuracy,
        speed: speed,
        heading: heading,
        trackId: trackId,
      );
      if (result != null && context.mounted) {
        ref.invalidate(fieldMarkingsProvider);
        final photoCountText = result.photoCount > 0
            ? ' with ${result.photoCount} photo${result.photoCount > 1 ? "s" : ""}'
            : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Field Mark "${result.title}" saved$photoCountText'),
            duration: const Duration(seconds: 2),
            backgroundColor: Colors.green[800],
          ),
        );
      }
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.95),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: getStatusColor(),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          getStatusText(),
                          style: TextStyle(
                            color: getStatusColor(),
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      stats.isIdle ? trackName : stats.trackName,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
                if (stats.isIdle)
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: showNameEditDialog,
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Expanded(
                  child: _StatItem(
                    label: 'Distance',
                    value: '${(stats.distance / 1000).toStringAsFixed(2)} km',
                  ),
                ),
                Expanded(
                  child: _StatItem(
                    label: 'Duration',
                    value: formatDuration(stats.duration),
                  ),
                ),
                Expanded(
                  child: _StatItem(
                    label: 'Avg Speed',
                    value: '${stats.avgSpeed.toStringAsFixed(1)} km/h',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (stats.isIdle)
              Row(
                children: [
                  SizedBox(
                    height: 54,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final pos = await GPSService().getCurrentLocation();
                        if (context.mounted && pos != null) {
                          await handleQuickMark(
                            latitude: pos.latitude,
                            longitude: pos.longitude,
                            altitude: pos.altitude,
                            accuracy: pos.accuracy,
                            speed: pos.speed,
                            heading: pos.heading,
                            trackId: null,
                          );
                        }
                      },
                      icon: const Icon(Icons.add_location, color: Colors.lightBlueAccent),
                      label: const Text(
                        'MARK',
                        style: TextStyle(
                          color: Colors.lightBlueAccent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.lightBlueAccent, width: 1.5),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          if (Platform.isAndroid) {
                            if (await Permission.notification.isDenied) {
                              await Permission.notification.request();
                            }
                          }
                          await ref.read(trackingStatsProvider.notifier).start(trackName);
                        },
                        icon: const Icon(Icons.play_arrow),
                        label: const Text(
                          'START TRACKING',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green[700],
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ),
                ],
              )
            else if (stats.isRecording)
              Row(
                children: [
                  SizedBox(
                    height: 54,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        final lastPt = stats.points.isNotEmpty ? stats.points.last : null;
                        if (lastPt != null) {
                          await handleQuickMark(
                            latitude: lastPt.latitude,
                            longitude: lastPt.longitude,
                            altitude: lastPt.altitude,
                            accuracy: lastPt.accuracy,
                            speed: lastPt.speed,
                            trackId: stats.trackId,
                          );
                        } else {
                          final pos = await GPSService().getCurrentLocation();
                          if (context.mounted && pos != null) {
                            await handleQuickMark(
                              latitude: pos.latitude,
                              longitude: pos.longitude,
                              altitude: pos.altitude,
                              accuracy: pos.accuracy,
                              speed: pos.speed,
                              heading: pos.heading,
                              trackId: stats.trackId,
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.add_location, size: 20),
                      label: const Text(
                        'MARK',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.lightBlue[800],
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          ref.read(trackingStatsProvider.notifier).pause();
                        },
                        icon: const Icon(Icons.pause, color: Colors.orangeAccent),
                        label: const Text(
                          'PAUSE',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Colors.orangeAccent,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Colors.orangeAccent, width: 1.5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          ref.read(trackingStatsProvider.notifier).stop();
                        },
                        icon: const Icon(Icons.stop),
                        label: const Text(
                          'STOP',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red[700],
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ),
                ],
              )
            else if (stats.isPaused)
              Row(
                children: [
                  SizedBox(
                    height: 54,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        final lastPt = stats.points.isNotEmpty ? stats.points.last : null;
                        if (lastPt != null) {
                          await handleQuickMark(
                            latitude: lastPt.latitude,
                            longitude: lastPt.longitude,
                            altitude: lastPt.altitude,
                            accuracy: lastPt.accuracy,
                            speed: lastPt.speed,
                            trackId: stats.trackId,
                          );
                        } else {
                          final pos = await GPSService().getCurrentLocation();
                          if (context.mounted && pos != null) {
                            await handleQuickMark(
                              latitude: pos.latitude,
                              longitude: pos.longitude,
                              altitude: pos.altitude,
                              accuracy: pos.accuracy,
                              speed: pos.speed,
                              heading: pos.heading,
                              trackId: stats.trackId,
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.add_location, size: 20),
                      label: const Text(
                        'MARK',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.lightBlue[800],
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          ref.read(trackingStatsProvider.notifier).resume();
                        },
                        icon: const Icon(Icons.play_arrow),
                        label: const Text(
                          'RESUME',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green[700],
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          ref.read(trackingStatsProvider.notifier).stop();
                        },
                        icon: const Icon(Icons.stop),
                        label: const Text(
                          'STOP',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red[700],
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _StatItem extends StatelessWidget {
  final String label;
  final String value;

  const _StatItem({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      ],
    );
  }
}
