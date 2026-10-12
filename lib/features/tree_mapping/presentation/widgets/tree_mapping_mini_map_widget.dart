import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../providers/tree_mapping_providers.dart';
import '../../../map/domain/providers/basemap_provider.dart';
import '../../../map/presentation/widgets/fallback_tile_provider.dart';

/// Compact realtime Mini Map overlay displayed in the bottom-right corner of the Camera Viewport.
///
/// Features:
/// 1. Follows realtime GPS user position (with heading arrow if available).
/// 2. Renders only COUNTED / Persisted trees as small green markers (1 Tree ID = 1 Marker).
/// 3. Does not display raw AI detections or unconfirmed active targets.
/// 4. Remains active and visible even when GPS accuracy > 5.0m (COUNTING PAUSED).
/// 5. Non-interactive overlay to avoid intercepting camera viewfinder gestures.
class TreeMappingMiniMapWidget extends ConsumerStatefulWidget {
  final double width;
  final double height;

  const TreeMappingMiniMapWidget({
    super.key,
    this.width = 78,
    this.height = 96,
  });

  @override
  ConsumerState<TreeMappingMiniMapWidget> createState() => _TreeMappingMiniMapWidgetState();
}

class _TreeMappingMiniMapWidgetState extends ConsumerState<TreeMappingMiniMapWidget> {
  final MapController _miniMapController = MapController();
  LatLng? _lastCenter;

  @override
  Widget build(BuildContext context) {
    final positionFix = ref.watch(currentPositionFixProvider);
    final confirmedTrees = ref.watch(confirmedTreesListProvider);

    final LatLng userLatLng = positionFix != null && positionFix.isValid
        ? LatLng(positionFix.latitude, positionFix.longitude)
        : (confirmedTrees.isNotEmpty
            ? LatLng(confirmedTrees.last.latitude, confirmedTrees.last.longitude)
            : const LatLng(3.5951, 98.6722));

    // Smoothly auto-center map when user position moves
    if (_lastCenter != null &&
        (_lastCenter!.latitude != userLatLng.latitude ||
            _lastCenter!.longitude != userLatLng.longitude)) {
      _lastCenter = userLatLng;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          try {
            _miniMapController.move(userLatLng, 18.5);
          } catch (_) {}
        }
      });
    } else {
      _lastCenter ??= userLatLng;
    }

    final double heading = positionFix?.heading ?? 0.0;
    final bool isGpsPaused = positionFix != null && positionFix.accuracy > 5.0;

    final basemap = ref.watch(basemapProvider);

    return Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: const Color(0xEE0A121D),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.tealAccent.withValues(alpha: 0.6),
          width: 1.5,
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black87,
            blurRadius: 10,
            spreadRadius: 1,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          children: [
            // 1. Map Canvas
            FlutterMap(
              mapController: _miniMapController,
              options: MapOptions(
                initialCenter: userLatLng,
                initialZoom: 18.5,
                minZoom: 15.0,
                maxZoom: 22.0,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.none, // Disable touch gestures to prioritize viewfinder
                ),
              ),
              children: [
                // OpenStreetMap under an offline MBTiles basemap, so the area
                // outside the file still shows a map (when there is internet).
                if (basemap.isOffline)
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.ichsan.geotrack',
                    maxZoom: 22,
                  ),
                if (basemap.isOffline)
                  (basemap.reader != null
                      ? TileLayer(
                          userAgentPackageName: 'com.ichsan.geotrack',
                          tileProvider: FallbackTileProvider(
                            sourceId: 'mbtiles_${basemap.activeMbtilesName ?? 'default'}',
                            mbtilesReader: basemap.reader,
                            isOfflineOnly: true,
                          ),
                          maxZoom: 22,
                        )
                      : const SizedBox.shrink())
                else
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.ichsan.geotrack',
                    maxZoom: 22,
                  ),
                MarkerLayer(
                  markers: [
                    // Counted / Persisted Palm Tree Markers
                    ...confirmedTrees.map((tree) {
                      return Marker(
                        point: LatLng(tree.latitude, tree.longitude),
                        width: 12,
                        height: 12,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF00E676),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.black87, width: 1.2),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x8800E676),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                        ),
                      );
                    }),

                    // Live User Location Marker
                    Marker(
                      point: userLatLng,
                      width: 20,
                      height: 20,
                      child: Transform.rotate(
                        angle: heading * (3.141592653589793 / 180.0),
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF00B0FF),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2.0),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x9900B0FF),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.navigation,
                            color: Colors.white,
                            size: 11,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),

            // 2. Top Header Overlay Badge
            Positioned(
              top: 4,
              left: 4,
              right: 4,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: const Color(0xDD0A1420),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: Colors.white24, width: 0.8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.park, color: Color(0xFF00E676), size: 9),
                        const SizedBox(width: 2),
                        Text(
                          '${confirmedTrees.length}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isGpsPaused)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: const Color(0xDD3A2800),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.amberAccent, width: 0.8),
                      ),
                      child: Text(
                        '${positionFix.accuracy.toStringAsFixed(0)}m',
                        style: const TextStyle(
                          color: Colors.amberAccent,
                          fontSize: 8,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
