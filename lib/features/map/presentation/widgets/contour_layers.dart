import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../domain/providers/contour_provider.dart';
import '../../domain/providers/layer_manager_provider.dart';
import '../../domain/services/contour_engine.dart';

/// Polylines for a contour result. Colour runs from green (low) to orange
/// (high); every [indexEvery]-th level is drawn as a thicker index line.
List<Polyline> contourPolylines(
  ContourResult result, {
  double interval = 2.5,
  int indexEvery = 5,
  double opacity = 0.9,
}) {
  final range = (result.maxElevation - result.minElevation).abs() < 1e-9
      ? 1.0
      : result.maxElevation - result.minElevation;
  return result.lines.map((line) {
    final fraction =
        ((line.elevation - result.minElevation) / range)
            .clamp(0.0, 1.0)
            .toDouble();
    final isIndex = ((line.elevation / interval).round() % indexEvery) == 0;
    final color = Color.lerp(
      const Color(0xFF2E7D32),
      const Color(0xFFD84315),
      fraction,
    )!;
    return Polyline(
      points: line.points
          .map((point) => LatLng(point[0], point[1]))
          .toList(growable: false),
      strokeWidth: isIndex ? 2.2 : 1.1,
      color: color.withValues(alpha: isIndex ? opacity : opacity * 0.72),
    );
  }).toList(growable: false);
}

/// Elevation labels on the index lines, thinned to at most [maxLabels].
List<Marker> contourLabels(
  ContourResult result, {
  double interval = 2.5,
  int indexEvery = 5,
  int maxLabels = 40,
}) {
  final candidates = result.lines
      .where((line) =>
          ((line.elevation / interval).round() % indexEvery) == 0 &&
          line.points.length > 12)
      .toList(growable: false);
  if (candidates.isEmpty) return const <Marker>[];

  final step = math.max(1, (candidates.length / maxLabels).ceil());
  final markers = <Marker>[];
  for (var index = 0; index < candidates.length; index += step) {
    final line = candidates[index];
    final midpoint = line.points[line.points.length ~/ 2];
    final isWholeMeter = (line.elevation - line.elevation.roundToDouble()).abs() < 1e-6;
    final label = isWholeMeter
        ? '${line.elevation.round()} m'
        : '${line.elevation.toStringAsFixed(1)} m';
    markers.add(Marker(
      point: LatLng(midpoint[0], midpoint[1]),
      width: 52,
      height: 18,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w700,
            color: Color(0xFF3E2723),
          ),
        ),
      ),
    ));
  }
  return markers;
}

/// Map layer with the contour lines of the last build. The polylines are
/// rebuilt only when a new result arrives, not on every map rebuild.
class ContourLinesLayer extends ConsumerStatefulWidget {
  const ContourLinesLayer({super.key});

  @override
  ConsumerState<ContourLinesLayer> createState() => _ContourLinesLayerState();
}

class _ContourLinesLayerState extends ConsumerState<ContourLinesLayer> {
  ContourResult? _source;
  List<Polyline> _polylines = const <Polyline>[];

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(contourProvider.select((state) => state.result));
    if (result == null || result.isEmpty) return const SizedBox.shrink();
    if (!identical(result, _source)) {
      _source = result;
      _polylines = contourPolylines(
        result,
        interval: ref.read(contourProvider).interval,
      );
    }
    return PolylineLayer(polylines: _polylines);
  }
}

/// Map layer with the elevation labels of the last build.
class ContourLabelsLayer extends ConsumerStatefulWidget {
  const ContourLabelsLayer({super.key});

  @override
  ConsumerState<ContourLabelsLayer> createState() => _ContourLabelsLayerState();
}

class _ContourLabelsLayerState extends ConsumerState<ContourLabelsLayer> {
  ContourResult? _source;
  List<Marker> _labels = const <Marker>[];

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(contourProvider.select((state) => state.result));
    if (result == null || result.isEmpty) return const SizedBox.shrink();
    if (!identical(result, _source)) {
      _source = result;
      _labels = contourLabels(
        result,
        interval: ref.read(contourProvider).interval,
      );
    }
    if (_labels.isEmpty) return const SizedBox.shrink();
    return MarkerLayer(markers: _labels);
  }
}

/// Map buttons for the contour layer: one shows or hides the lines, a second
/// one (only while the layer is on) rebuilds them for the area now on screen.
///
/// Contours are never refetched on their own while the map moves, because
/// every area that is not cached yet costs requests against a daily limit.
class ContourMapButton extends ConsumerWidget {
  const ContourMapButton({super.key, required this.onRefresh});

  /// Rebuild the contours for the current map view.
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible =
        ref.watch(layerManagerProvider.select((state) => state.showContour));
    final contour = ref.watch(contourProvider);
    final loading = visible && contour.isLoading;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton.small(
          heroTag: 'contour_btn',
          backgroundColor: visible ? const Color(0xFF10B981) : Colors.white,
          foregroundColor: visible ? Colors.white : const Color(0xFF475569),
          elevation: 2,
          shape: const CircleBorder(side: BorderSide(color: Color(0xFFE2E8F0))),
          tooltip: loading
              ? (contour.progressLabel ?? 'Memuat kontur')
              : (visible ? 'Sembunyikan garis kontur' : 'Tampilkan garis kontur'),
          onPressed: () =>
              ref.read(layerManagerProvider.notifier).setContour(!visible),
          child: loading
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: Colors.white,
                    backgroundColor: Colors.white24,
                    // Fills up as elevation batches arrive.
                    value: contour.progress,
                  ),
                )
              : const Icon(Icons.terrain, size: 20),
        ),
        if (visible) ...[
          const SizedBox(height: 8),
          FloatingActionButton.small(
            heroTag: 'contour_refresh_btn',
            backgroundColor: Colors.white,
            foregroundColor: const Color(0xFF475569),
            elevation: 2,
            shape: const CircleBorder(side: BorderSide(color: Color(0xFFE2E8F0))),
            tooltip: 'Perbarui kontur untuk area ini',
            onPressed: contour.isLoading ? null : onRefresh,
            child: const Icon(Icons.refresh, size: 20),
          ),
        ],
      ],
    );
  }
}
