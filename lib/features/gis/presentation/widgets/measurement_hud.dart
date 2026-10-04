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
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0), width: 1.0),
            boxShadow: const [
              BoxShadow(
                color: Color(0x180F172A),
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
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
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: isDistance ? const Color(0xFFE0F2FE) : const Color(0xFFECFDF5),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isDistance ? Icons.straighten : Icons.square_foot,
                          color: isDistance ? const Color(0xFF0284C7) : const Color(0xFF10B981),
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        state.mode.label,
                        style: const TextStyle(
                          color: Color(0xFF0F172A),
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          letterSpacing: 0.5,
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
                                ? const Color(0xFFECFDF5)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: state.isAutoSnapEnabled
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFCBD5E1),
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
                                    ? const Color(0xFF059669)
                                    : const Color(0xFF64748B),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                state.isAutoSnapEnabled ? 'SNAP' : 'MANUAL',
                                style: TextStyle(
                                  color: state.isAutoSnapEnabled
                                      ? const Color(0xFF059669)
                                      : const Color(0xFF64748B),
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
                        style: const TextStyle(color: Color(0xFF64748B), fontSize: 12, fontWeight: FontWeight.w500),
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
                        icon: const Icon(Icons.undo, color: Color(0xFF475569), size: 20),
                        tooltip: 'Undo last point',
                        visualDensity: VisualDensity.compact,
                        onPressed: state.pointCount > 0 ? () => notifier.undoPoint() : null,
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Color(0xFFEF4444), size: 20),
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
                          icon: const Icon(Icons.save, size: 15),
                          label: const Text('SIMPAN GARIS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0284C7),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          onPressed: () => SaveFeatureDialog.showSaveLine(context, state.points),
                        ),
                      if (!isDistance && state.pointCount >= 3)
                        ElevatedButton.icon(
                          icon: const Icon(Icons.save, size: 15),
                          label: const Text('SIMPAN AREA', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          onPressed: () => SaveFeatureDialog.showSaveArea(context, state.points),
                        ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.close, color: Color(0xFF64748B), size: 20),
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
          style: const TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.bold, letterSpacing: 0.4),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: highlight ? 18 : 14,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }
}
