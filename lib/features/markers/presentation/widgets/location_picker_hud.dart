import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geotrack/features/markers/domain/providers/location_picker_provider.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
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
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE2E8F0), width: 1.0),
            boxShadow: const [
              BoxShadow(
                color: Color(0x180F172A),
                blurRadius: 14,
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
                    decoration: const BoxDecoration(
                      color: Color(0xFFEFF6FF),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.touch_app,
                      color: Color(0xFF2563EB),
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
                            color: Color(0xFF0F172A),
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            letterSpacing: 0.5,
                          ),
                        ),
                        Text(
                          point != null
                              ? 'Tap pada peta untuk memindahkan posisi titik'
                              : 'Tap pada peta untuk menentukan posisi titik survei',
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w400,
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
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: point != null ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
                    width: 1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      point != null ? Icons.check_circle : Icons.gps_not_fixed,
                      size: 14,
                      color: point != null ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        point != null
                            ? '${point.latitude.toStringAsFixed(6)}, ${point.longitude.toStringAsFixed(6)}'
                            : 'Belum ada lokasi dipilih (Tap Peta)',
                        style: TextStyle(
                          color: point != null ? const Color(0xFF0F172A) : const Color(0xFF94A3B8),
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          fontWeight: point != null ? FontWeight.w700 : FontWeight.normal,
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
                          foregroundColor: const Color(0xFF64748B),
                          side: const BorderSide(color: Color(0xFFCBD5E1)),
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
                          backgroundColor: point != null ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
                          foregroundColor: point != null ? Colors.white : const Color(0xFF94A3B8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          elevation: 0,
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
                            ? () async {
                                final confirmedPoint = point;
                                ref.read(locationPickerProvider.notifier).confirm();
                                final result = await WaypointDialog.show(
                                  context,
                                  latitude: confirmedPoint.latitude,
                                  longitude: confirmedPoint.longitude,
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
