import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../../gis/domain/models/polygon_marking_state.dart';
import '../../../gis/domain/providers/polygon_marking_provider.dart';
import '../../../gis/presentation/widgets/save_polygon_dialog.dart';
import '../screens/map_screen.dart';

class PolygonMarkingHud extends ConsumerWidget {
  final VoidCallback? onFitBounds;

  const PolygonMarkingHud({
    super.key,
    this.onFitBounds,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final markingState = ref.watch(polygonMarkingProvider);
    if (!markingState.isActive) return const SizedBox.shrink();

    final notifier = ref.read(polygonMarkingProvider.notifier);
    final posAsync = ref.watch(currentLocationProvider);
    final currentPos = posAsync.valueOrNull;

    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.only(top: 60, left: 12, right: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xEE0A121D),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: markingState.validationError != null
                  ? Colors.redAccent
                  : Colors.tealAccent.withValues(alpha: 0.6),
              width: 1.5,
            ),
            boxShadow: const [
              BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 4)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Header Bar: Mode Label + Snap Toggle + Clear/Cancel Button
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.teal.withValues(alpha: 0.3),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.edit_location_alt, color: Colors.tealAccent, size: 16),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'POLYGON MARKING MODE',
                        style: TextStyle(
                          color: Colors.tealAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      // Phase 27: Auto-Snap Mode Toggle
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          HapticFeedback.lightImpact();
                          notifier.toggleAutoSnap();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: markingState.isAutoSnapEnabled
                                ? Colors.tealAccent.withValues(alpha: 0.2)
                                : Colors.white10,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: markingState.isAutoSnapEnabled
                                  ? Colors.tealAccent
                                  : Colors.white24,
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                markingState.isAutoSnapEnabled
                                    ? Icons.near_me_rounded
                                    : Icons.near_me_disabled_rounded,
                                size: 14,
                                color: markingState.isAutoSnapEnabled
                                    ? Colors.tealAccent
                                    : Colors.white38,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                markingState.isAutoSnapEnabled ? 'SNAP ON' : 'MANUAL',
                                style: TextStyle(
                                  color: markingState.isAutoSnapEnabled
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
                      const SizedBox(width: 4),
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => notifier.cancel(),
                            child: const Center(
                              child: Icon(Icons.close, color: Colors.white, size: 20),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 8),

              // 2. Metric Strip: Area + Perimeter + Vertex Count
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF141F2C),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _metricCol('TITIK', '${markingState.pointCount}', Colors.white),
                    Container(height: 20, width: 1, color: Colors.white24),
                    _metricCol('LUAS AREA', markingState.formattedAreaHa, Colors.tealAccent),
                    Container(height: 20, width: 1, color: Colors.white24),
                    _metricCol('KELILING', markingState.formattedPerimeter, Colors.amberAccent),
                  ],
                ),
              ),

              // 3. Error Banner if invalid
              if (markingState.validationError != null) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.redAccent, width: 0.8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 14),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          markingState.validationError!,
                          style: const TextStyle(color: Colors.redAccent, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 8),

              // 4. State Instruction Guide
              _buildGuideText(markingState),

              const SizedBox(height: 8),

              // 5. Action Control Buttons
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  // Button A: Mark GPS Position
                  ElevatedButton.icon(
                    onPressed: () {
                      if (currentPos != null) {
                        notifier.addPoint(
                          LatLng(currentPos.latitude, currentPos.longitude),
                          accuracy: currentPos.accuracy,
                          altitude: currentPos.altitude,
                          heading: currentPos.heading >= 0 ? currentPos.heading : null,
                        );
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Menunggu sinyal GPS...')),
                        );
                      }
                    },
                    icon: const Icon(Icons.my_location, size: 14),
                    label: const Text('Mark GPS', style: TextStyle(fontSize: 11)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1E88E5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                  ),

                  // Button B: Undo Point
                  if (markingState.pointCount > 0)
                    OutlinedButton.icon(
                      onPressed: () => notifier.undoPoint(),
                      icon: const Icon(Icons.undo, size: 14),
                      label: const Text('Undo', style: TextStyle(fontSize: 11)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.amberAccent,
                        side: const BorderSide(color: Colors.amberAccent),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      ),
                    ),

                  // Button C: End / Close Polygon
                  if (markingState.pointCount >= 3 && !markingState.isClosed)
                    ElevatedButton.icon(
                      onPressed: () {
                        final ok = notifier.endAndClosePolygon();
                        if (!ok && ref.read(polygonMarkingProvider).validationError != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: Colors.redAccent,
                              content: Text(ref.read(polygonMarkingProvider).validationError!),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.done_all, size: 14),
                      label: const Text('End Polygon', style: TextStyle(fontSize: 11)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.teal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      ),
                    ),

                  // Button D: Save Polygon (when closed)
                  if (markingState.isClosed)
                    ElevatedButton.icon(
                      onPressed: () {
                        SavePolygonDialog.show(
                          context,
                          markingState: markingState,
                          onSaved: () => onFitBounds?.call(),
                        );
                      },
                      icon: const Icon(Icons.save, size: 14),
                      label: const Text('SIMPAN', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00E676),
                        foregroundColor: Colors.black87,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      ),
                    ),

                  // Button E: Clear All
                  if (markingState.pointCount > 0)
                    TextButton(
                      onPressed: () => notifier.clearAll(),
                      child: const Text('Clear', style: TextStyle(color: Colors.white54, fontSize: 11)),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metricCol(String label, String value, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 8, fontWeight: FontWeight.bold)),
        const SizedBox(height: 1),
        Text(value, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
      ],
    );
  }

  Widget _buildGuideText(PolygonMarkingState state) {
    String text;
    if (state.pointCount == 0) {
      text = 'Tap pada peta atau tekan "Mark GPS" untuk menentukan START POINT.';
    } else if (state.pointCount == 1) {
      text = 'START POINT telah diset. Tap titik berikutnya sebagai CHECK POINT 1 (CP-01).';
    } else if (state.pointCount == 2) {
      text = 'Tambahkan minimal 1 checkpoint lagi untuk melengkapi sudut polygon.';
    } else if (!state.isClosed) {
      text = 'Tambahkan checkpoint lain atau tekan "End Polygon" untuk menutup ke START.';
    } else {
      text = 'Polygon tertutup & valid! Tekan "SIMPAN" untuk menyimpan ke database.';
    }

    return Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: Colors.white70, fontSize: 10),
    );
  }
}
