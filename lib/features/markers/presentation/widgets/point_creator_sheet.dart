import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../../../map/presentation/screens/map_screen.dart';
import 'package:geotrack/features/markers/domain/providers/location_picker_provider.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'quick_mark_dialog.dart';
import 'waypoint_dialog.dart';

/// Actions that can be selected from the PointCreatorSheet.
enum PointCreatorAction {
  quickGpsMark,
  manualWaypoint,
  markWithPhoto,
  pickFromMap,
}

/// Consolidated 4-in-1 Action Sheet for creating Point GIS features (+ TITIK).
class PointCreatorSheet extends ConsumerWidget {
  final Position? currentPosition;
  final LatLng? mapCenter;
  final VoidCallback? onSelectFromMap;

  const PointCreatorSheet({
    super.key,
    this.currentPosition,
    this.mapCenter,
    this.onSelectFromMap,
  });

  /// Displays the modal bottom sheet and handles the selected action cleanly from parent context.
  static Future<void> show(
    BuildContext context,
    WidgetRef ref, {
    LatLng? mapCenter,
    VoidCallback? onSelectFromMap,
  }) async {
    final currentLocationAsync = ref.read(currentLocationProvider);
    final pos = currentLocationAsync.valueOrNull;

    final action = await showModalBottomSheet<PointCreatorAction>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => PointCreatorSheet(
        currentPosition: pos,
        mapCenter: mapCenter,
        onSelectFromMap: onSelectFromMap,
      ),
    );

    if (action == null || !context.mounted) return;

    switch (action) {
      case PointCreatorAction.quickGpsMark:
      case PointCreatorAction.markWithPhoto:
        if (pos != null) {
          final result = await QuickMarkDialog.show(
            context,
            latitude: pos.latitude,
            longitude: pos.longitude,
            altitude: pos.altitude,
            accuracy: pos.accuracy,
            heading: pos.heading >= 0 ? pos.heading : null,
            speed: pos.speed >= 0 ? pos.speed : null,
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
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Menunggu sinyal GPS fix... Harap pastikan GPS aktif.'),
              backgroundColor: Color(0xFFF59E0B),
            ),
          );
        }
        break;

      case PointCreatorAction.manualWaypoint:
        final result = await WaypointDialog.show(
          context,
          latitude: pos?.latitude ?? mapCenter?.latitude ?? 0.0,
          longitude: pos?.longitude ?? mapCenter?.longitude ?? 0.0,
          altitude: pos?.altitude,
          accuracy: pos?.accuracy,
        );
        if (result != null && context.mounted) {
          ref.invalidate(waypointsProvider);
          final photoCountText = result.photoCount > 0 ? ' dengan ${result.photoCount} foto' : '';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Waypoint "${result.name}" berhasil disimpan$photoCountText'),
              backgroundColor: const Color(0xFF059669),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        break;

      case PointCreatorAction.pickFromMap:
        if (onSelectFromMap != null) {
          onSelectFromMap();
        } else {
          ref.read(locationPickerProvider.notifier).startPicking();
        }
        break;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0), width: 1.0)),
        boxShadow: [
          BoxShadow(
            color: Color(0x1A0F172A),
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Handle Bar
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.add_location_alt, color: Color(0xFF0F172A), size: 20),
                    SizedBox(width: 8),
                    Text(
                      'TAMBAH TITIK SURVEI (+ TITIK)',
                      style: TextStyle(
                        color: Color(0xFF0F172A),
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Color(0xFF64748B), size: 20),
                  onPressed: () => Navigator.pop(context),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Option 1: Titik GPS Cepat
            _buildOptionCard(
              context: context,
              icon: Icons.my_location,
              iconColor: const Color(0xFF059669),
              bgColor: const Color(0xFFDCFCE7),
              title: '1. Titik GPS Cepat',
              subtitle: currentPosition != null
                  ? 'Akurasi GPS: ±${currentPosition!.accuracy.toStringAsFixed(1)}m'
                  : 'Ambil titik dari posisi GPS saat ini secara akurat',
              onTap: () {
                Navigator.pop(context, PointCreatorAction.quickGpsMark);
              },
            ),
            const SizedBox(height: 8),

            // Option 2: Titik Koordinat Manual
            _buildOptionCard(
              context: context,
              icon: Icons.edit_location_alt,
              iconColor: const Color(0xFF0D9488),
              bgColor: const Color(0xFFCCFBF1),
              title: '2. Titik Koordinat Manual',
              subtitle: 'Input nilai Latitude & Longitude / UTM secara presisi',
              onTap: () {
                Navigator.pop(context, PointCreatorAction.manualWaypoint);
              },
            ),
            const SizedBox(height: 8),

            // Option 3: Titik + Foto Lapangan
            _buildOptionCard(
              context: context,
              icon: Icons.camera_alt,
              iconColor: const Color(0xFF0284C7),
              bgColor: const Color(0xFFE0F2FE),
              title: '3. Titik + Foto Lapangan',
              subtitle: 'Ambil titik GPS & lampirkan foto ber-watermark otomatis',
              onTap: () {
                Navigator.pop(context, PointCreatorAction.markWithPhoto);
              },
            ),
            const SizedBox(height: 8),

            // Option 4: Titik dari Peta (Tap Map Picker)
            _buildOptionCard(
              context: context,
              icon: Icons.touch_app,
              iconColor: const Color(0xFF2563EB),
              bgColor: const Color(0xFFEFF6FF),
              title: '4. Titik dari Peta (Pilih di Peta)',
              subtitle: 'Pilih dan tentukan posisi titik langsung dengan tap pada peta',
              onTap: () {
                Navigator.pop(context, PointCreatorAction.pickFromMap);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOptionCard({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        splashColor: iconColor.withValues(alpha: 0.12),
        highlightColor: iconColor.withValues(alpha: 0.06),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0), width: 1.0),
            boxShadow: const [
              BoxShadow(
                color: Color(0x060F172A),
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: bgColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Color(0xFF94A3B8), size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
