import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../../../map/presentation/screens/map_screen.dart';
import 'quick_mark_dialog.dart';
import 'waypoint_dialog.dart';

/// Consolidated 4-in-1 Action Sheet for creating Point GIS features (+ TITIK).
class PointCreatorSheet extends StatelessWidget {
  final Position? currentPosition;
  final LatLng? mapCenter;
  final VoidCallback? onSelectFromMap;

  const PointCreatorSheet({
    super.key,
    this.currentPosition,
    this.mapCenter,
    this.onSelectFromMap,
  });

  /// Displays the modal bottom sheet.
  static Future<void> show(
    BuildContext context,
    WidgetRef ref, {
    LatLng? mapCenter,
    VoidCallback? onSelectFromMap,
  }) {
    final currentLocationAsync = ref.read(currentLocationProvider);
    final pos = currentLocationAsync.valueOrNull;

    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => PointCreatorSheet(
        currentPosition: pos,
        mapCenter: mapCenter,
        onSelectFromMap: onSelectFromMap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      decoration: const BoxDecoration(
        color: Color(0xFF101820),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: Colors.amberAccent, width: 1.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 10,
            offset: Offset(0, -3),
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
                  color: Colors.white24,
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
                    Icon(Icons.add_location_alt, color: Colors.amberAccent, size: 20),
                    SizedBox(width: 8),
                    Text(
                      'TAMBAH TITIK SURVEI (+ TITIK)',
                      style: TextStyle(
                        color: Colors.amberAccent,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white60, size: 20),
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
              iconColor: Colors.amberAccent,
              bgColor: Colors.amber.withValues(alpha: 0.15),
              title: '1. Titik GPS Cepat',
              subtitle: currentPosition != null
                  ? 'Akurasi GPS: ±${currentPosition!.accuracy.toStringAsFixed(1)}m'
                  : 'Ambil titik dari posisi GPS saat ini secara akurat',
              onTap: () {
                Navigator.pop(context);
                if (currentPosition != null) {
                  QuickMarkDialog.show(
                    context,
                    latitude: currentPosition!.latitude,
                    longitude: currentPosition!.longitude,
                    altitude: currentPosition!.altitude,
                    accuracy: currentPosition!.accuracy,
                    heading: currentPosition!.heading >= 0 ? currentPosition!.heading : null,
                    speed: currentPosition!.speed >= 0 ? currentPosition!.speed : null,
                  );
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Menunggu sinyal GPS fix... Harap pastikan GPS aktif.'),
                      backgroundColor: Colors.orangeAccent,
                    ),
                  );
                }
              },
            ),
            const SizedBox(height: 8),

            // Option 2: Titik Koordinat Manual
            _buildOptionCard(
              context: context,
              icon: Icons.edit_location_alt,
              iconColor: Colors.greenAccent,
              bgColor: Colors.green.withValues(alpha: 0.15),
              title: '2. Titik Koordinat Manual',
              subtitle: 'Input nilai Latitude & Longitude / UTM secara presisi',
              onTap: () {
                Navigator.pop(context);
                WaypointDialog.show(
                  context,
                  latitude: currentPosition?.latitude ?? mapCenter?.latitude ?? 0.0,
                  longitude: currentPosition?.longitude ?? mapCenter?.longitude ?? 0.0,
                  altitude: currentPosition?.altitude,
                  accuracy: currentPosition?.accuracy,
                );
              },
            ),
            const SizedBox(height: 8),

            // Option 3: Titik + Foto Lapangan
            _buildOptionCard(
              context: context,
              icon: Icons.camera_alt,
              iconColor: Colors.tealAccent,
              bgColor: Colors.teal.withValues(alpha: 0.15),
              title: '3. Titik + Foto Lapangan',
              subtitle: 'Ambil titik GPS & lampirkan foto ber-watermark otomatis',
              onTap: () {
                Navigator.pop(context);
                if (currentPosition != null) {
                  QuickMarkDialog.show(
                    context,
                    latitude: currentPosition!.latitude,
                    longitude: currentPosition!.longitude,
                    altitude: currentPosition!.altitude,
                    accuracy: currentPosition!.accuracy,
                    heading: currentPosition!.heading >= 0 ? currentPosition!.heading : null,
                    speed: currentPosition!.speed >= 0 ? currentPosition!.speed : null,
                  );
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Menunggu sinyal GPS untuk foto geotagged...'),
                      backgroundColor: Colors.teal,
                    ),
                  );
                }
              },
            ),
            const SizedBox(height: 8),

            // Option 4: Titik dari Peta
            _buildOptionCard(
              context: context,
              icon: Icons.touch_app,
              iconColor: Colors.lightBlueAccent,
              bgColor: Colors.blue.withValues(alpha: 0.15),
              title: '4. Titik dari Peta',
              subtitle: 'Tempatkan titik survei langsung pada posisi tengah peta',
              onTap: () {
                Navigator.pop(context);
                final effectiveLat = mapCenter?.latitude ?? currentPosition?.latitude ?? 0.0;
                final effectiveLon = mapCenter?.longitude ?? currentPosition?.longitude ?? 0.0;
                WaypointDialog.show(
                  context,
                  latitude: effectiveLat,
                  longitude: effectiveLon,
                  altitude: currentPosition?.altitude,
                  accuracy: currentPosition?.accuracy,
                );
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
        splashColor: iconColor.withValues(alpha: 0.2),
        highlightColor: iconColor.withValues(alpha: 0.1),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF1E2832),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white12),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: bgColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white38, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
