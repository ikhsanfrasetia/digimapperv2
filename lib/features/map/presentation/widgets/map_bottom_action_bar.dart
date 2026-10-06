import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../tracking/domain/providers/tracking_providers.dart';
import '../../../tracking/domain/models/track.dart';
import '../../../tracking/presentation/widgets/tracking_start_feedback.dart';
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
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(top: BorderSide(color: Color(0xFFE2E8F0), width: 1.0)),
            boxShadow: [
              BoxShadow(color: Color(0x18000000), blurRadius: 16, offset: Offset(0, -4)),
            ],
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
                    decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const Text(
                  'PILIH MODE DIGITASI',
                  style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 14, letterSpacing: 0.8),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: const Color(0xFFFEF3C7), shape: BoxShape.circle),
                    child: const Icon(Icons.add_location_alt, color: Color(0xFFD97706), size: 20),
                  ),
                  title: const Text('Digitasi Titik (Point)', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: const Text('Ambil titik survei lokasi GPS atau koordinat waypoint', style: TextStyle(color: Color(0xFF64748B), fontSize: 11)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showAddPointActionSheet(context, ref);
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: const Color(0xFFE0F2FE), shape: BoxShape.circle),
                    child: const Icon(Icons.show_chart, color: Color(0xFF0284C7), size: 20),
                  ),
                  title: const Text('Digitasi Garis (Line / Jalan / Parit)', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: const Text('Gambar polyline multi-titik dan simpan ke layer garis', style: TextStyle(color: Color(0xFF64748B), fontSize: 11)),
                  onTap: () {
                    Navigator.pop(ctx);
                    ref.read(measurementProvider.notifier).startMode(MeasurementMode.distance);
                  },
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: const Color(0xFFECFDF5), shape: BoxShape.circle),
                    child: const Icon(Icons.polyline, color: Color(0xFF10B981), size: 20),
                  ),
                  title: const Text('Digitasi Area / Poligon (Batas Plot / Blok)', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: const Text('Gambar poligon START-CP-END dengan hitung luas realtime', style: TextStyle(color: Color(0xFF64748B), fontSize: 11)),
                  onTap: () {
                    Navigator.pop(ctx);
                    ref.read(polygonMarkingProvider.notifier).startMarking();
                  },
                ),
                if (isPlantationInfraAvailable)
                  ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: const Color(0xFFFFF7ED), shape: BoxShape.circle),
                      child: const Icon(Icons.agriculture, color: Color(0xFFEA580C), size: 20),
                    ),
                    title: const Text('Infrastruktur Perkebunan', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: const Text('Preset Jalan Utama, Koleksi, Parit, Jembatan, Gorong-gorong, TPB', style: TextStyle(color: Color(0xFF64748B), fontSize: 11)),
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
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Mulai Perekaman Jejak', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 16)),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'Nama Jejak / Track',
            labelStyle: TextStyle(color: Color(0xFF64748B)),
            border: OutlineInputBorder(),
            isDense: true,
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('BATAL', style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () async {
              final name = controller.text.trim().isEmpty
                  ? 'Jejak ${DateFormat('dd MMM HH:mm').format(DateTime.now())}'
                  : controller.text.trim();
              Navigator.pop(ctx);
              final result = await ref.read(trackingStatsProvider.notifier).start(name);
              if (!result.isStarted && context.mounted) {
                showTrackingStartFailure(context, result);
              }
            },
            child: const Text('MULAI REKAM', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _confirmStopTrack(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Hentikan Perekaman?', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 16)),
        content: const Text('Apakah Anda ingin menyimpan dan menyelesaikan rekaman jejak ini?', style: TextStyle(color: Color(0xFF64748B), fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('BATAL', style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(trackingStatsProvider.notifier).stop();
            },
            child: const Text('SIMPAN JEJAK', style: TextStyle(fontWeight: FontWeight.bold)),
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
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(color: Color(0x18000000), blurRadius: 16, offset: Offset(0, -4)),
          ],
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
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    stats.trackName.isNotEmpty ? stats.trackName : 'Statistik Jejak',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0F172A)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: stats.isRecording
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      stats.status == TrackingStatus.recording ? 'MEREKAM' : (stats.status == TrackingStatus.paused ? 'JEDA' : 'IDLE'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: stats.isRecording ? const Color(0xFF15803D) : const Color(0xFFB45309),
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20, color: Color(0xFFE2E8F0)),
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
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
        boxShadow: [
          BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, -2)),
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
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _CompactStat(label: 'JARAK', value: '$distanceKm km'),
                    _CompactStat(label: 'WAKTU', value: durationStr),
                    _CompactStat(label: 'KEC', value: speedStr),
                    _CompactStat(label: 'GNSS', value: accStr),
                    const Icon(Icons.keyboard_arrow_up, size: 14, color: Color(0xFF94A3B8)),
                  ],
                ),
              ),
            ),

            // Primary One-Hand Field Action Dock: [ LOKASI ] [ + TITIK ] [ DIGITASI ] [ TRACK ]
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              child: Row(
                children: [
                  // 1. LOKASI
                  Expanded(
                    child: _ActionButton(
                      icon: Icons.my_location,
                      label: 'LOKASI',
                      onPressed: onLocate,
                      iconColor: const Color(0xFF475569),
                      textColor: const Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(width: 5),

                  // 2. + TITIK
                  Expanded(
                    child: _ActionButton(
                      icon: Icons.add_location_alt,
                      label: '+ TITIK',
                      onPressed: () => _showAddPointActionSheet(context, ref),
                      iconColor: const Color(0xFFD97706),
                      textColor: const Color(0xFFB45309),
                    ),
                  ),
                  const SizedBox(width: 5),

                  // 3. DIGITASI
                  Expanded(
                    child: _ActionButton(
                      icon: Icons.polyline,
                      label: 'DIGITASI',
                      onPressed: () => _showDigitizingActionSheet(context, ref),
                      iconColor: const Color(0xFF0284C7),
                      textColor: const Color(0xFF0369A1),
                    ),
                  ),
                  const SizedBox(width: 5),

                  // 4. TRACK CONTROLS
                  if (isIdle)
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 42,
                        child: ElevatedButton.icon(
                          onPressed: () => _showStartTrackDialog(context, ref),
                          icon: const Icon(Icons.play_arrow, size: 18),
                          label: const Text(
                            'MULAI JEJAK',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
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
                        iconColor: const Color(0xFFD97706),
                        textColor: const Color(0xFFB45309),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: _ActionButton(
                        icon: Icons.stop,
                        label: 'BERHENTI',
                        onPressed: () => _confirmStopTrack(context, ref),
                        iconColor: const Color(0xFFEF4444),
                        textColor: const Color(0xFFDC2626),
                      ),
                    ),
                  ] else if (isPaused) ...[
                    Expanded(
                      child: _ActionButton(
                        icon: Icons.play_arrow,
                        label: 'LANJUTKAN',
                        onPressed: () => ref.read(trackingStatsProvider.notifier).resume(),
                        iconColor: const Color(0xFF10B981),
                        textColor: const Color(0xFF059669),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: _ActionButton(
                        icon: Icons.stop,
                        label: 'BERHENTI',
                        onPressed: () => _confirmStopTrack(context, ref),
                        iconColor: const Color(0xFFEF4444),
                        textColor: const Color(0xFFDC2626),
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
        Text(
          label,
          style: const TextStyle(
            fontSize: 8.5,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          style: const TextStyle(
            fontSize: 11.5,
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color iconColor;
  final Color textColor;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.iconColor,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: Material(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: iconColor, size: 18),
                const SizedBox(height: 1.5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: textColor,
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
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: const Color(0xFF10B981)),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
              const SizedBox(height: 2),
              Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
            ],
          ),
        ],
      ),
    );
  }
}
