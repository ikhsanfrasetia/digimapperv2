import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../tracking/domain/providers/tracking_providers.dart';
import '../../../tracking/domain/models/track.dart';
import '../../../markers/presentation/widgets/point_creator_sheet.dart';
import '../../../gis/domain/providers/gis_providers.dart';
import '../../../gis/domain/models/measurement_state.dart';
import '../../../gis/domain/providers/polygon_marking_provider.dart';
import '../../../plantation/domain/providers/infrastructure_providers.dart';
import '../../../plantation/presentation/widgets/plantation_preset_picker_sheet.dart';

class MapBottomActionBar extends ConsumerWidget {
  final VoidCallback onLocate;

  const MapBottomActionBar({
    super.key,
    required this.onLocate,
  });

  String _formatDuration(int totalSeconds) {
    final int hours = totalSeconds ~/ 3600;
    final int minutes = (totalSeconds % 3600) ~/ 60;
    final int seconds = totalSeconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  void _showAddPointActionSheet(BuildContext context, WidgetRef ref) {
    PointCreatorSheet.show(context, ref);
  }

  void _showDigitizingActionSheet(BuildContext context, WidgetRef ref) {
    final isPlantationInfraAvailable = ref.watch(isInfrastructurePresetAvailableProvider);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          decoration: const BoxDecoration(
            color: Color(0xFF101820),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(top: BorderSide(color: Colors.tealAccent, width: 1.2)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const Text(
                  'PILIH MODE DIGITASI',
                  style: TextStyle(color: Colors.tealAccent, fontWeight: FontWeight.bold, fontSize: 14, letterSpacing: 0.8),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: Colors.amber.withValues(alpha: 0.2), shape: BoxShape.circle),
                    child: const Icon(Icons.add_location_alt, color: Colors.amberAccent, size: 20),
                  ),
                  title: const Text('Digitasi Titik (Point)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: const Text('Ambil titik survei lokasi GPS atau koordinat waypoint', style: TextStyle(color: Colors.white60, fontSize: 11)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showAddPointActionSheet(context, ref);
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: Colors.blue.withValues(alpha: 0.2), shape: BoxShape.circle),
                    child: const Icon(Icons.show_chart, color: Colors.lightBlueAccent, size: 20),
                  ),
                  title: const Text('Digitasi Garis (Line / Jalan / Parit)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: const Text('Gambar polyline multi-titik dan simpan ke layer garis', style: TextStyle(color: Colors.white60, fontSize: 11)),
                  onTap: () {
                    Navigator.pop(ctx);
                    ref.read(measurementProvider.notifier).startMode(MeasurementMode.distance);
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: Colors.teal.withValues(alpha: 0.2), shape: BoxShape.circle),
                    child: const Icon(Icons.polyline, color: Colors.tealAccent, size: 20),
                  ),
                  title: const Text('Digitasi Area / Poligon (Batas Plot / Blok)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: const Text('Gambar poligon START-CP-END dengan hitung luas realtime', style: TextStyle(color: Colors.white60, fontSize: 11)),
                  onTap: () {
                    Navigator.pop(ctx);
                    ref.read(polygonMarkingProvider.notifier).startMarking();
                  },
                ),
                if (isPlantationInfraAvailable)
                  ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.2), shape: BoxShape.circle),
                      child: const Icon(Icons.agriculture, color: Colors.orangeAccent, size: 20),
                    ),
                    title: const Text('Infrastruktur Perkebunan', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: const Text('Preset Jalan Utama, Koleksi, Parit, Jembatan, Gorong-gorong, TPB', style: TextStyle(color: Colors.white60, fontSize: 11)),
                    onTap: () {
                      Navigator.pop(ctx);
                      PlantationPresetPickerSheet.show(
                        context,
                        onPresetSelected: (preset) {
                          if (preset.isLine) {
                            ref.read(measurementProvider.notifier).startMode(MeasurementMode.distance);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Mode Digitasi ${preset.label} Aktif. Gambar titik garis pada peta.'),
                                backgroundColor: preset.color,
                                behavior: SnackBarBehavior.floating,
                                duration: const Duration(seconds: 3),
                              ),
                            );
                          } else {
                            _showAddPointActionSheet(context, ref);
                          }
                        },
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showStartTrackDialog(BuildContext context, WidgetRef ref) {
    final controller = TextEditingController(
      text: 'Jejak ${DateFormat('dd MMM HH:mm').format(DateTime.now())}',
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101820),
        title: const Text('Mulai Perekaman Jejak', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'Nama Jejak / Track',
            labelStyle: TextStyle(color: Colors.tealAccent),
            border: OutlineInputBorder(),
            isDense: true,
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('BATAL', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2E7D32), foregroundColor: Colors.white),
            onPressed: () async {
              final name = controller.text.trim().isEmpty
                  ? 'Jejak ${DateFormat('dd MMM HH:mm').format(DateTime.now())}'
                  : controller.text.trim();
              Navigator.pop(ctx);
              await ref.read(trackingStatsProvider.notifier).start(name);
            },
            child: const Text('MULAI REKAM'),
          ),
        ],
      ),
    );
  }

  void _confirmStopTrack(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101820),
        title: const Text('Hentikan Perekaman?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: const Text('Apakah Anda ingin menyimpan dan menyelesaikan rekaman jejak ini?', style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('BATAL', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red[700]),
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(trackingStatsProvider.notifier).stop();
            },
            child: const Text('SIMPAN JEJAK', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showStatsDetailSheet(BuildContext context, TrackingStats stats) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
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
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    stats.trackName.isNotEmpty ? stats.trackName : 'Statistik Jejak',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: stats.isRecording
                          ? Colors.green.withValues(alpha: 0.2)
                          : Colors.orange.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      stats.status == TrackingStatus.recording ? 'MEREKAM' : (stats.status == TrackingStatus.paused ? 'JEDA' : 'IDLE'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: stats.isRecording ? Colors.greenAccent : Colors.orangeAccent,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _StatBox(
                      label: 'Total Jarak',
                      value: '${(stats.distance / 1000).toStringAsFixed(2)} km',
                      icon: Icons.straighten,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatBox(
                      label: 'Total Waktu',
                      value: _formatDuration(stats.duration.inSeconds),
                      icon: Icons.timer,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _StatBox(
                      label: 'Waktu Bergerak',
                      value: _formatDuration(stats.movingTime.inSeconds),
                      icon: Icons.directions_walk,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatBox(
                      label: 'Kecepatan Rata-rata',
                      value: '${stats.avgSpeed.toStringAsFixed(1)} km/h',
                      icon: Icons.speed,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _StatBox(
                      label: 'Kecepatan Saat Ini',
                      value: '${stats.currentSpeed.toStringAsFixed(1)} km/h',
                      icon: Icons.navigation,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatBox(
                      label: 'Titik Terfilter',
                      value: '${stats.pointCount}',
                      icon: Icons.scatter_plot,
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(trackingStatsProvider);
    final isRecording = stats.status == TrackingStatus.recording;
    final isPaused = stats.status == TrackingStatus.paused;
    final isIdle = stats.status == TrackingStatus.idle;

    final distanceKm = (stats.distance / 1000).toStringAsFixed(2);
    final durationStr = _formatDuration(stats.duration.inSeconds);
    final speedStr = '${stats.currentSpeed.toStringAsFixed(1)} km/h';
    final accStr = stats.currentAccuracy > 0 ? '±${stats.currentAccuracy.toStringAsFixed(1)}m' : '--';

    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.88),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: const Border(top: BorderSide(color: Colors.white12)),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, -2)),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Compact Statistics Bar (Clickable for detail sheet)
            GestureDetector(
              onTap: () => _showStatsDetailSheet(context, stats),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Colors.white10)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _CompactStat(label: 'JARAK', value: '$distanceKm km'),
                    _CompactStat(label: 'WAKTU', value: durationStr),
                    _CompactStat(label: 'KEC', value: speedStr),
                    _CompactStat(label: 'GNSS', value: accStr),
                    const Icon(Icons.keyboard_arrow_up, size: 16, color: Colors.grey),
                  ],
                ),
              ),
            ),

            // Primary One-Hand Field Action Dock: [ LOKASI ] [ + TITIK ] [ DIGITASI ] [ TRACK ]
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Row(
                children: [
                  // 1. LOKASI
                  Expanded(
                    child: _ActionButton(
                      icon: Icons.my_location,
                      label: 'LOKASI',
                      onPressed: onLocate,
                      color: Colors.white70,
                    ),
                  ),
                  const SizedBox(width: 6),

                  // 2. + TITIK
                  Expanded(
                    child: _ActionButton(
                      icon: Icons.add_location_alt,
                      label: '+ TITIK',
                      onPressed: () => _showAddPointActionSheet(context, ref),
                      color: Colors.amberAccent,
                    ),
                  ),
                  const SizedBox(width: 6),

                  // 3. DIGITASI
                  Expanded(
                    child: _ActionButton(
                      icon: Icons.polyline,
                      label: 'DIGITASI',
                      onPressed: () => _showDigitizingActionSheet(context, ref),
                      color: Colors.tealAccent,
                    ),
                  ),
                  const SizedBox(width: 6),

                  // 4. TRACK CONTROLS
                  if (isIdle)
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 52,
                        child: ElevatedButton.icon(
                          onPressed: () => _showStartTrackDialog(context, ref),
                          icon: const Icon(Icons.play_arrow, size: 20),
                          label: const Text(
                            'MULAI JEJAK',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF2E7D32),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    )
                  else if (isRecording) ...[
                    Expanded(
                      child: _ActionButton(
                        icon: Icons.pause,
                        label: 'JEDA',
                        onPressed: () => ref.read(trackingStatsProvider.notifier).pause(),
                        color: Colors.orangeAccent,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _ActionButton(
                        icon: Icons.stop,
                        label: 'BERHENTI',
                        onPressed: () => _confirmStopTrack(context, ref),
                        color: Colors.redAccent,
                      ),
                    ),
                  ] else if (isPaused) ...[
                    Expanded(
                      child: _ActionButton(
                        icon: Icons.play_arrow,
                        label: 'LANJUTKAN',
                        onPressed: () => ref.read(trackingStatsProvider.notifier).resume(),
                        color: Colors.greenAccent,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _ActionButton(
                        icon: Icons.stop,
                        label: 'BERHENTI',
                        onPressed: () => _confirmStopTrack(context, ref),
                        color: Colors.redAccent,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactStat extends StatelessWidget {
  final String label;
  final String value;

  const _CompactStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 9, color: Colors.grey, fontWeight: FontWeight.bold)),
        Text(value, style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.bold)),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color color;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: Material(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _StatBox({
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: Colors.lightBlueAccent),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
              const SizedBox(height: 2),
              Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            ],
          ),
        ],
      ),
    );
  }
}
