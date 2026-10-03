import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/providers/gis_providers.dart';
import '../../domain/models/measurement_state.dart';
import 'save_feature_dialog.dart';

class MeasurementHud extends ConsumerWidget {
  const MeasurementHud({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(measurementProvider);
    final notifier = ref.read(measurementProvider.notifier);

    if (!state.isActive) return const SizedBox.shrink();

    final isDistance = state.mode == MeasurementMode.distance;

    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 68, 16, 0),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.6), width: 1.5),
            boxShadow: const [
              BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(
                        isDistance ? Icons.straighten : Icons.square_foot,
                        color: Colors.tealAccent,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        state.mode.label,
                        style: const TextStyle(
                          color: Colors.tealAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      // Phase 27: Auto-Snap Toggle Badge
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          HapticFeedback.lightImpact();
                          notifier.toggleAutoSnap();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: state.isAutoSnapEnabled
                                ? Colors.tealAccent.withValues(alpha: 0.2)
                                : Colors.white10,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: state.isAutoSnapEnabled
                                  ? Colors.tealAccent
                                  : Colors.white24,
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                state.isAutoSnapEnabled
                                    ? Icons.near_me_rounded
                                    : Icons.near_me_disabled_rounded,
                                size: 13,
                                color: state.isAutoSnapEnabled
                                    ? Colors.tealAccent
                                    : Colors.white38,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                state.isAutoSnapEnabled ? 'SNAP' : 'MANUAL',
                                style: TextStyle(
                                  color: state.isAutoSnapEnabled
                                      ? Colors.tealAccent
                                      : Colors.white60,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${state.pointCount} ${state.pointCount == 1 ? "point" : "points"}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Metrics Row
              if (isDistance) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _MetricDisplay(
                      label: 'TOTAL DISTANCE',
                      value: state.formattedDistance,
                      highlight: true,
                    ),
                    if (state.segmentDistances.isNotEmpty)
                      _MetricDisplay(
                        label: 'LAST SEGMENT',
                        value: '${state.segmentDistances.last.toStringAsFixed(1)} m',
                        highlight: false,
                      ),
                  ],
                ),
              ] else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _MetricDisplay(
                      label: 'AREA',
                      value: state.formattedAreaHa,
                      highlight: true,
                    ),
                    _MetricDisplay(
                      label: 'PERIMETER',
                      value: state.formattedPerimeter,
                      highlight: false,
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),

              // Action Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Undo / Clear
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.undo, color: Colors.white70, size: 20),
                        tooltip: 'Undo last point',
                        visualDensity: VisualDensity.compact,
                        onPressed: state.pointCount > 0 ? () => notifier.undoPoint() : null,
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.orangeAccent, size: 20),
                        tooltip: 'Clear all points',
                        visualDensity: VisualDensity.compact,
                        onPressed: state.pointCount > 0 ? () => notifier.clear() : null,
                      ),
                    ],
                  ),

                  // Save / Finish buttons
                  Row(
                    children: [
                      if (isDistance && state.pointCount >= 2)
                        ElevatedButton.icon(
                          icon: const Icon(Icons.save, size: 16),
                          label: const Text('SIMPAN GARIS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blueAccent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          onPressed: () => SaveFeatureDialog.showSaveLine(context, state.points),
                        ),
                      if (!isDistance && state.pointCount >= 3)
                        ElevatedButton.icon(
                          icon: const Icon(Icons.save, size: 16),
                          label: const Text('SIMPAN AREA', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          onPressed: () => SaveFeatureDialog.showSaveArea(context, state.points),
                        ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white70, size: 20),
                        tooltip: 'Exit measurement',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => notifier.stop(),
                      ),
                    ],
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

class _MetricDisplay extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _MetricDisplay({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: Colors.grey, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: highlight ? 18 : 14,
            fontWeight: FontWeight.bold,
            color: highlight ? Colors.tealAccent : Colors.white,
          ),
        ),
      ],
    );
  }
}
