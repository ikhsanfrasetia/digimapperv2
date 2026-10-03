import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/markers/domain/providers/location_picker_provider.dart';
import 'package:geotrack/features/markers/presentation/widgets/waypoint_dialog.dart';

/// Floating, compact responsive HUD panel displayed above the bottom action bar
/// when Map Tap Location Picker mode is active.
class LocationPickerHud extends ConsumerWidget {
  const LocationPickerHud({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pickerState = ref.watch(locationPickerProvider);
    if (!pickerState.isActive) return const SizedBox.shrink();

    final point = pickerState.selectedPoint;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF101820).withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.amberAccent, width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: Colors.black87,
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Compact Header & Guide Row
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.touch_app,
                      color: Colors.amberAccent,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'MODE PILIH LOKASI TITIK',
                          style: TextStyle(
                            color: Colors.amberAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5,
                            letterSpacing: 0.6,
                          ),
                        ),
                        Text(
                          point != null
                              ? 'Tap pada peta untuk memindahkan posisi titik'
                              : 'Tap pada peta untuk menentukan posisi titik survei',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // 2. Monospace Coordinate Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E2832),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: point != null ? Colors.tealAccent.withValues(alpha: 0.6) : Colors.white12,
                    width: 1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      point != null ? Icons.check_circle : Icons.gps_not_fixed,
                      size: 14,
                      color: point != null ? Colors.tealAccent : Colors.grey,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        point != null
                            ? '${point.latitude.toStringAsFixed(6)}, ${point.longitude.toStringAsFixed(6)}'
                            : 'Belum ada lokasi dipilih (Tap Peta)',
                        style: TextStyle(
                          color: point != null ? Colors.white : Colors.grey,
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          fontWeight: point != null ? FontWeight.bold : FontWeight.normal,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // 3. Action Buttons Row (Height 38px)
              Row(
                children: [
                  // Button: BATAL
                  Expanded(
                    flex: 1,
                    child: SizedBox(
                      height: 38,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white70,
                          side: const BorderSide(color: Colors.white24),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: const Icon(Icons.close, size: 14),
                        label: const Text(
                          'BATAL',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                        onPressed: () {
                          ref.read(locationPickerProvider.notifier).cancel();
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Button: GUNAKAN LOKASI INI
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 38,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: point != null ? const Color(0xFF2E7D32) : Colors.grey[800],
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          elevation: point != null ? 2 : 0,
                        ),
                        icon: const Icon(Icons.check, size: 16),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'GUNAKAN LOKASI INI',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                        onPressed: point != null
                            ? () {
                                final confirmedPoint = point;
                                ref.read(locationPickerProvider.notifier).confirm();
                                WaypointDialog.show(
                                  context,
                                  latitude: confirmedPoint.latitude,
                                  longitude: confirmedPoint.longitude,
                                );
                              }
                            : null,
                      ),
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
}
