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
              const Row(
                children: [
                  Icon(Icons.explore, color: Colors.tealAccent, size: 22),
                  SizedBox(width: 8),
                  Text(
                    'MAP ORIENTATION MODE',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ],
              ),
              const Divider(height: 20),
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
                    color: isSelected ? Colors.tealAccent : Colors.grey,
                  ),
                  title: Text(
                    mode.label,
                    style: TextStyle(
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      color: isSelected ? Colors.tealAccent : Colors.white,
                    ),
                  ),
                  subtitle: Text(
                    mode.description,
                    style: TextStyle(fontSize: 11, color: Colors.grey[400]),
                  ),
                  trailing: isSelected
                      ? const Icon(Icons.check, color: Colors.tealAccent, size: 20)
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
              color: Colors.black.withValues(alpha: 0.8),
              shape: BoxShape.circle,
              border: Border.all(
                color: mode != MapOrientationMode.northUp
                    ? Colors.tealAccent
                    : Colors.white24,
                width: 1.5,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black45,
                  blurRadius: 6,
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
                          color: Colors.redAccent,
                          borderRadius: BorderRadius.vertical(top: Radius.circular(2)),
                        ),
                      ),
                      Container(
                        width: 4,
                        height: 12,
                        decoration: const BoxDecoration(
                          color: Colors.white70,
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
                      fontSize: 8,
                      fontWeight: FontWeight.bold,
                      color: mode != MapOrientationMode.northUp
                          ? Colors.tealAccent
                          : Colors.white54,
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
