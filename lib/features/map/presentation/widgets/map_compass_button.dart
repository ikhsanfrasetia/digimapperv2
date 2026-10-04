import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/map_orientation_mode.dart';
import '../../domain/providers/map_orientation_provider.dart';

class MapCompassButton extends ConsumerWidget {
  final VoidCallback onResetNorth;
  final ValueChanged<MapOrientationMode> onSelectMode;

  const MapCompassButton({
    super.key,
    required this.onResetNorth,
    required this.onSelectMode,
  });

  void _showModeSelector(BuildContext context, WidgetRef ref) {
    final currentMode = ref.read(mapOrientationModeProvider);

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
              const Row(
                children: [
                  Icon(Icons.explore, color: Color(0xFF10B981), size: 22),
                  SizedBox(width: 8),
                  Text(
                    'MODE ORIENTASI PETA',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF0F172A)),
                  ),
                ],
              ),
              const Divider(height: 20, color: Color(0xFFE2E8F0)),
              ...MapOrientationMode.values.map((mode) {
                final isSelected = mode == currentMode;
                return ListTile(
                  dense: true,
                  leading: Icon(
                    mode == MapOrientationMode.northUp
                        ? Icons.navigation
                        : mode == MapOrientationMode.follow
                            ? Icons.my_location
                            : mode == MapOrientationMode.courseUp
                                ? Icons.directions
                                : mode == MapOrientationMode.compass
                                    ? Icons.explore
                                    : Icons.rotate_right,
                    color: isSelected ? const Color(0xFF10B981) : const Color(0xFF64748B),
                  ),
                  title: Text(
                    mode.label,
                    style: TextStyle(
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      color: isSelected ? const Color(0xFF10B981) : const Color(0xFF0F172A),
                    ),
                  ),
                  subtitle: Text(
                    mode.description,
                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                  ),
                  trailing: isSelected
                      ? const Icon(Icons.check, color: Color(0xFF10B981), size: 20)
                      : null,
                  onTap: () {
                    Navigator.pop(ctx);
                    onSelectMode(mode);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rotation = ref.watch(mapRotationDegreesProvider);
    final mode = ref.watch(mapOrientationModeProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onResetNorth,
          onLongPress: () => _showModeSelector(context, ref),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(
                color: mode != MapOrientationMode.northUp
                    ? const Color(0xFF10B981)
                    : const Color(0xFFE2E8F0),
                width: 1.5,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x18000000),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Rotating needle pointing to North
                Transform.rotate(
                  angle: -rotation * (pi / 180.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 4,
                        height: 12,
                        decoration: const BoxDecoration(
                          color: Color(0xFFEF4444),
                          borderRadius: BorderRadius.vertical(top: Radius.circular(2)),
                        ),
                      ),
                      Container(
                        width: 4,
                        height: 12,
                        decoration: const BoxDecoration(
                          color: Color(0xFF94A3B8),
                          borderRadius: BorderRadius.vertical(bottom: Radius.circular(2)),
                        ),
                      ),
                    ],
                  ),
                ),
                // Mode indicator text on top
                Positioned(
                  top: 2,
                  child: Text(
                    mode == MapOrientationMode.northUp
                        ? 'N'
                        : mode == MapOrientationMode.courseUp
                            ? 'C'
                            : mode == MapOrientationMode.compass
                                ? 'M'
                                : 'F',
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.bold,
                      color: mode != MapOrientationMode.northUp
                          ? const Color(0xFF10B981)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
